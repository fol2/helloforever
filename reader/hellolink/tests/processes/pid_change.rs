//! `watch` at a new game process (review of #667, round 1): what the last process left starts
//! no stream, and a `--shots` tool that is left at a new process gets no `shots` again. A rig of
//! its own: tests/processes/follow.rs is locked by its red commit (7abc6e3).

use crate::common::*;
use hellolink::bitmap::{Bitmap, frames_from, render};
use hellolink::capture::{Found, GAME_WINDOW_INDEX};
use hellolink::follow::{Capture, Frames, Halt, NoProcess, World, follow, parse_watch};
use hellolink::frames::{Capability, Orders};
use hellolink::strip1::{read_row, row_colours};
use std::cell::{Cell, RefCell};
use std::io::{self, Write};
use std::path::PathBuf;
use std::rc::Rc;
use std::sync::Arc;

/// What the reader wrote.
#[derive(Clone, Default)]
struct Buf(Rc<RefCell<Vec<u8>>>);

impl Write for Buf {
    fn write(&mut self, data: &[u8]) -> io::Result<usize> {
        self.0.borrow_mut().extend_from_slice(data);
        Ok(data.len())
    }
    fn flush(&mut self) -> io::Result<()> {
        Ok(())
    }
}

/// A display of 1280 x 200 with the row of seq `seq` at its top, from x = 0.
fn display(seq: u32) -> Bitmap {
    let cells: String = row_colours(4711, 4, LEVELS, &frame(seq))
        .iter()
        .enumerate()
        .map(|(i, [r, g, b])| format!("{} 0 2 2 {r:.6} {g:.6} {b:.6}\n", i * 2))
        .collect();
    Bitmap::new(&render(&cells, 1.0, 0, 0, 1280, 200).unwrap()).unwrap()
}

/// What a search that finds the row on `source` gives.
fn found(source: i64) -> Found {
    (
        source,
        1280,
        read_row(&display(1), None).unwrap().grid.unwrap(),
    )
}

/// A world on the test's clock. The game's process is 1, then 2 once `restarted` is set.
fn world(clock: &Rc<Cell<f64>>, restarted: &Rc<Cell<bool>>) -> World {
    let (c1, c2, r) = (clock.clone(), clock.clone(), restarted.clone());
    World {
        now: Box::new(move || c1.get()),
        unix: Box::new(|| 0.0), // no aura block here: never read for one
        sleep: Box::new(move |s| {
            c2.set(c2.get() + s);
            if c2.get() > 600.0 {
                Err(Halt::Stop)
            } else {
                Ok(())
            }
        }),
        capture_tool: Box::new(|_| Ok(PathBuf::from("tool"))),
        locate: Box::new(|_, _| Err(Halt::Stop)),
        window_look: Box::new(|_, _, _, _| Ok(None)),
        stream: Box::new(|_, _| Box::new(NoProcess(std::iter::once(Err(Halt::Stop))))),
        screencapture: Box::new(|_| Err(Halt::Stop)),
        out: Box::new(Buf::default()),
        err: Box::new(Buf::default()),
        reader_left: || false,
        tell: Box::new(|_| {}),
        game: Box::new(move || Ok(Some(1 + u32::from(r.get())))),
        frames: Arc::new(Orders::default()),
        trade: Box::new(|_, _, _| {}),
        auras: Box::new(|_| {}),
        window_size: Box::new(|_| Ok(Some((1280, 200)))),
        restart_service: Box::new(|| Ok(())), // never a real replayd (#770)
        find: false,
    }
}

fn run(words: &[&str], w: &mut World) {
    let words: Vec<String> = words.iter().map(|s| s.to_string()).collect();
    let _ = follow(&parse_watch(&words).unwrap(), w);
}

#[test]
fn a_display_place_given_back_at_a_new_process_is_searched_again() {
    // review of #667, round 1, P1 1: a display is read while the window comes first; its look at
    // the window (#395) sees no row, and the game is a new process at that look. The display's
    // place is the last process's: the new process starts with a search (the window first), not
    // with that display's stream.
    let (clock, restarted) = (Rc::new(Cell::new(0.0)), Rc::new(Cell::new(false)));
    let mut w = world(&clock, &restarted);
    let searches = Rc::new(Cell::new(0));
    let s = searches.clone();
    w.locate = Box::new(move |_, _| {
        s.set(s.get() + 1);
        Ok(Ok(found(1)))
    });
    let r = restarted.clone();
    w.window_look = Box::new(move |_, _, _, _| {
        r.set(true);
        Ok(None)
    });
    let starts = Rc::new(RefCell::new(vec![]));
    let (st, c, s) = (starts.clone(), clock.clone(), searches.clone());
    w.stream = Box::new(move |_, _| {
        st.borrow_mut().push(s.get());
        let (c, mut n, first) = (c.clone(), 0u32, st.borrow().len() == 1);
        Box::new(NoProcess(std::iter::from_fn(move || {
            n += 1;
            if !first || n > 1000 {
                return Some(Err(Halt::Stop));
            }
            c.set(c.get() + 0.1);
            Some(Ok(Some(display(n + 1))))
        })))
    });
    run(&["--json"], &mut w);
    let starts = starts.borrow().clone();
    assert!(
        restarted.get() && starts == [1, 2],
        "each stream after a search of its own process: the searches before each stream \
         ({starts:?})"
    );
}

/// A `--shots` tool: its control lines go to `lines`; it answers `shots` with `shots: ready`,
/// and the game is a new process at that answer. Its frames are `HLC2` with no row.
struct Shots {
    n: usize,
    lines: Rc<RefCell<Vec<String>>>,
    replies: Vec<String>,
    restarted: Rc<Cell<bool>>,
}

impl Iterator for Shots {
    type Item = Result<Option<Bitmap>, Halt>;
    fn next(&mut self) -> Option<Self::Item> {
        self.n += 1;
        if self.n > 20 {
            return Some(Err(Halt::Stop));
        }
        let mut record = b"HLC2".to_vec();
        record.extend(1280u32.to_le_bytes());
        record.extend(200u32.to_le_bytes());
        record.extend(0u32.to_le_bytes());
        record.extend(0u64.to_le_bytes());
        record.extend(0u64.to_le_bytes());
        record.extend(vec![0u8; 1280 * 200 * 4]);
        Some(Ok(Some(frames_from(&record[..]).next().unwrap().unwrap())))
    }
}

impl Capture for Shots {
    fn close(self: Box<Self>) -> Result<(), Halt> {
        Ok(())
    }
    fn control(&mut self, line: &str) -> bool {
        self.lines.borrow_mut().push(line.to_string());
        let words: Vec<&str> = line.split(' ').collect();
        if let ["shots", _, _, _, _, order, ..] = words[..] {
            self.replies.push(format!("shots: ready {order}"));
            self.restarted.set(true);
        }
        true
    }
    fn replies(&mut self) -> Vec<String> {
        std::mem::take(&mut self.replies)
    }
}

#[test]
fn a_tool_left_at_a_new_process_gets_no_shots_again() {
    // review of #667, round 1, P1 3: the game is a new process at `shots: ready`. The reader
    // says `shots off` and leaves the stream; the order ends (#409, section 4, step 3), and the
    // tool gets no second `shots`.
    let dir = std::env::temp_dir().join(format!("hl667-pid-change-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).unwrap();
    let orders = Orders::default().clock(Box::new(|| 0.0));
    orders.set_game(Box::new(|| true));
    orders.set_capability(Capability::On);
    orders
        .start(&format!("dir={}", dir.canonicalize().unwrap().display()))
        .unwrap();
    let (clock, restarted) = (Rc::new(Cell::new(0.0)), Rc::new(Cell::new(false)));
    let mut w = world(&clock, &restarted);
    w.frames = Arc::new(orders);
    w.locate = Box::new(|_, _| Ok(Ok(found(GAME_WINDOW_INDEX))));
    let (lines, tools) = (Rc::new(RefCell::new(vec![])), Rc::new(Cell::new(0)));
    let (l, t, r) = (lines.clone(), tools.clone(), restarted.clone());
    w.stream = Box::new(move |_, _| -> Frames {
        t.set(t.get() + 1);
        if t.get() > 1 {
            return Box::new(NoProcess(std::iter::once(Err(Halt::Stop))));
        }
        Box::new(Shots {
            n: 0,
            lines: l.clone(),
            replies: vec![],
            restarted: r.clone(),
        })
    });
    let frames = Arc::clone(&w.frames);
    run(&["--json", "--frames"], &mut w);
    let lines = lines.borrow().clone();
    let shots = lines
        .iter()
        .filter(|l| l.starts_with("shots ") && !l.starts_with("shots off"))
        .count();
    assert!(
        restarted.get()
            && shots == 1
            && lines.iter().any(|l| l.starts_with("shots off"))
            && !lines.iter().any(|l| l.starts_with("shots go")),
        "one `shots`, then `shots off` at the new process, and nothing more ({lines:?})"
    );
    assert_eq!(
        frames.status()["order"],
        serde_json::Value::Null,
        "the order ends"
    );
    let _ = std::fs::remove_dir_all(&dir);
}
