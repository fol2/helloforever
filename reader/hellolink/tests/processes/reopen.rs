//! The fall-back's reopen of the window's own stream (#651), round 1 of the review of #662: a
//! reopen prepared before a game start, a display stream that is kept when the reopen fails, a
//! display stream on a recalled place, the look at the window by the real capture tool, and the
//! pauses of the search's failed streams. Time is the test's clock only.

use crate::common::{executable, seq};
use hellolink::bitmap::Bitmap;
use hellolink::capture::{
    Colour, Found, LookUntil, NO_ROW_IN_WINDOW, WINDOW_FRAME, look_at_window_until,
};
use hellolink::follow::{Frames, Halt, NoProcess, World, follow, parse_watch};
use hellolink::frames::Orders;
use hellolink::strip1::read_row;
use std::cell::{Cell, RefCell};
use std::fs;
use std::io::{self, Write};
use std::path::{Path, PathBuf};
use std::rc::Rc;
use std::sync::Arc;

type Clock = Rc<Cell<f64>>;
type Item = Option<Result<Option<Bitmap>, Halt>>;
/// Each stream's start: the clock and the command.
type Starts = Rc<RefCell<Vec<(f64, Vec<String>)>>>;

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

impl Buf {
    fn text(&self) -> String {
        String::from_utf8_lossy(&self.0.borrow()).into_owned()
    }
}

/// A find run's world on `clock`: the k-th stream's n-th item is `step(k, n)`, and each item moves
/// the clock 1/60 s. The window is listed at 2560 x 4; each search finds the row on display 1 and
/// records what it waited for in `untils`; the game runs as process 1. A test changes the rest.
fn world(
    clock: &Clock,
    err: &Buf,
    starts: &Starts,
    untils: &Rc<RefCell<Vec<LookUntil>>>,
    step: impl FnMut(usize, usize) -> Item + 'static,
) -> World {
    let (c1, c2, c3) = (clock.clone(), clock.clone(), clock.clone());
    let step = Rc::new(RefCell::new(step));
    let (starts, untils) = (starts.clone(), untils.clone());
    World {
        now: Box::new(move || c1.get()),
        sleep: Box::new(move |s| {
            c2.set(c2.get() + s);
            if c2.get() > 600.0 {
                Err(Halt::Stop)
            } else {
                Ok(())
            }
        }),
        capture_tool: Box::new(|_| Ok(PathBuf::from("tool"))),
        locate: Box::new(move |_, until, _| {
            untils.borrow_mut().push(until);
            Ok(Ok(on_display()))
        }),
        window_look: Box::new(|_, _, _| Ok(Err(WINDOW_FRAME.into()))),
        stream: Box::new(move |command: &[String], _: f64| -> Frames {
            starts.borrow_mut().push((c3.get(), command.to_vec()));
            let (k, step, c) = (starts.borrow().len() - 1, step.clone(), c3.clone());
            let mut n = 0;
            Box::new(NoProcess(std::iter::from_fn(move || {
                c.set(c.get() + 1.0 / 60.0);
                n += 1;
                (step.borrow_mut())(k, n - 1)
            })))
        }),
        screencapture: Box::new(|_| Err(Halt::Stop)),
        out: Box::new(Buf::default()),
        err: Box::new(err.clone()),
        reader_left: || false,
        tell: Box::new(|_| {}),
        game: Box::new(|| Ok(Some(1))),
        frames: Arc::new(Orders::default()),
        trade: Box::new(|_, _, _| {}),
        window_size: Box::new(|_| Some((2560, 4))),
        find: true,
    }
}

/// The row of `seq(1)` on display 1, 2560 wide.
fn on_display() -> Found {
    (1, 2560, read_row(&seq(1), None).unwrap().grid.unwrap())
}

/// A frame with the row, as the window and the display give it here (2560 x 4).
fn row(n: usize) -> Item {
    Some(Ok(Some(seq(n as u32 + 1))))
}

fn interrupted() -> Item {
    Some(Err(Halt::Failed(
        "the capture tool: Failed during stream due to application connection being interrupted"
            .into(),
    )))
}

fn stop() -> Item {
    Some(Err(Halt::Stop))
}

fn watch(w: &mut World) {
    let words: Vec<String> = vec!["--json".into()];
    let _ = follow(&parse_watch(&words).unwrap(), w);
}

/// Whether a command streams the game's window whole with `--shots` (the window's own stream).
fn own(command: &[String]) -> bool {
    command.iter().any(|w| w == "--shots")
}

/// Whether a command streams display 1.
fn on_display_1(command: &[String]) -> bool {
    command.windows(2).any(|w| w[0] == "stream" && w[1] == "1")
}

/// The note when the window's own stream, opened again, fails before its first frame.
const REOPEN_FAILED: &str = "the game's window gave no frame on its own stream again: the search \
                             by one-frame looks, until the game's next start";

#[test]
fn a_reopen_prepared_before_a_game_start_is_dropped_and_the_new_window_is_listed() {
    // review of #662, P1 2: the display's look at the window gives a frame at 10 s and the window's
    // own stream is prepared (listed at 2560 x 4); the game's next check sees a new process. The
    // new game's window (1280 x 4) is listed, and its own stream takes that size
    let (clock, err, starts, untils) = (
        Rc::new(Cell::new(0.0)),
        Buf::default(),
        Starts::default(),
        Rc::default(),
    );
    let mut w = world(&clock, &err, &starts, &untils, |k, n| match k {
        0..=2 => interrupted(),
        3 => row(n),
        _ => stop(),
    });
    // the game's process: 1, and 2 from the second check after the 4th listing (the first is the
    // reopen's own check)
    let (pid, left, lists) = (
        Rc::new(Cell::new(1u32)),
        Rc::new(Cell::new(None::<u32>)),
        Rc::new(Cell::new(0)),
    );
    let (p, l) = (pid.clone(), left.clone());
    w.game = Box::new(move || {
        match l.get() {
            Some(0) => {
                p.set(2);
                l.set(None);
            }
            Some(n) => l.set(Some(n - 1)),
            None => {}
        }
        Ok(Some(p.get()))
    });
    let (l, ls) = (left.clone(), lists.clone());
    w.window_size = Box::new(move |_| {
        ls.set(ls.get() + 1);
        if ls.get() == 4 {
            l.set(Some(1));
        }
        Some(if ls.get() <= 4 { (2560, 4) } else { (1280, 4) })
    });
    watch(&mut w);
    let starts = starts.borrow().clone();
    let commands: Vec<&Vec<String>> = starts.iter().map(|(_, c)| c).collect();
    assert!(
        commands.len() == 5
            && commands[..3].iter().all(|c| own(c))
            && !own(commands[3])
            && own(commands[4])
            && commands[4].iter().any(|w| w == "1280")
            && lists.get() == 5,
        "3 failed window starts, the display, then the new game's window, listed again at its \
         own size ({starts:?}, {} listings)",
        lists.get()
    );
}

#[test]
fn a_failed_reopen_from_a_display_s_look_keeps_the_display_stream() {
    // review of #662, P1 1: the display reads the strip; its look at the window gives a frame; the
    // window's own stream fails before its first frame. The display is streamed again at once,
    // with no new search (a search for the row may wait up to 15 s for the whole window)
    let (clock, err, starts, untils) = (
        Rc::new(Cell::new(0.0)),
        Buf::default(),
        Starts::default(),
        Rc::default(),
    );
    let mut w = world(&clock, &err, &starts, &untils, |k, n| match k {
        0..=2 | 4 => interrupted(),
        3 => row(n),
        _ => stop(),
    });
    watch(&mut w);
    let starts = starts.borrow().clone();
    let untils = untils.borrow().clone();
    assert!(
        starts.len() == 6
            && own(&starts[4].1)
            && on_display_1(&starts[3].1)
            && on_display_1(&starts[5].1)
            && starts[5].0 - starts[4].0 < 1.0,
        "the display, the window's own stream, then the display again at once ({starts:?})"
    );
    assert_eq!(
        untils,
        [LookUntil::WindowFrame],
        "one search only: the display is kept"
    );
    let text = err.text();
    assert!(text.contains(REOPEN_FAILED), "the note ({text})");
}

#[test]
fn a_failed_reopen_from_a_display_on_its_kept_place_is_handled_as_a_reopen() {
    // review of #662, P1 4: the display's first look at the window gives no frame, so the display
    // is streamed again on its place (a recalled place); its second look gives a frame of the
    // window; the window's own stream fails before its first frame. That failure is the reopen's,
    // not the recalled place's
    let (clock, err, starts, untils) = (
        Rc::new(Cell::new(0.0)),
        Buf::default(),
        Starts::default(),
        Rc::default(),
    );
    let mut w = world(&clock, &err, &starts, &untils, |k, n| match k {
        0..=2 | 5 => interrupted(),
        3 | 4 => row(n),
        _ => stop(),
    });
    let looks = Rc::new(Cell::new(0));
    let l = looks.clone();
    w.window_look = Box::new(move |_, _, _| {
        l.set(l.get() + 1);
        Ok(Err(match l.get() {
            1 => "no frame of the game's window".into(),
            _ => WINDOW_FRAME.into(),
        }))
    });
    watch(&mut w);
    let starts = starts.borrow().clone();
    let text = err.text();
    assert!(
        starts.len() > 5 && own(&starts[5].1) && looks.get() == 2,
        "the display twice, then the window's own stream ({starts:?})"
    );
    assert!(
        text.contains(REOPEN_FAILED) && !text.contains("the remembered place gave no stream"),
        "the reopen's failure, not a recalled place's ({text})"
    );
}

#[test]
fn the_search_s_failed_display_streams_back_off_in_the_fall_back() {
    // review of #662, P2: the search's stream is not the window's own; each failure pauses 2, 4,
    // then 8 s, as before the fall-back
    let (clock, err, starts, untils) = (
        Rc::new(Cell::new(0.0)),
        Buf::default(),
        Starts::default(),
        Rc::default(),
    );
    let mut w = world(&clock, &err, &starts, &untils, |k, _| match k {
        0..=5 => interrupted(),
        _ => stop(),
    });
    watch(&mut w);
    let starts = starts.borrow().clone();
    let gaps: Vec<f64> = starts[3..].windows(2).map(|s| s[1].0 - s[0].0).collect();
    assert!(
        starts.len() == 7
            && [2.0, 4.0, 8.0]
                .iter()
                .zip(&gaps)
                .all(|(p, g)| (*p..p + 0.5).contains(g)),
        "the display streams after pauses of 2, 4 and 8 s ({gaps:?}, {starts:?})"
    );
}

/// A new empty folder for a capture tool.
fn folder(name: &str) -> PathBuf {
    let dir = Path::new(env!("CARGO_TARGET_TMPDIR")).join(format!("reopen-{name}"));
    let _ = fs::remove_dir_all(&dir);
    fs::create_dir_all(&dir).unwrap();
    dir
}

#[test]
fn the_look_from_a_display_ends_at_a_blank_frame_of_the_window() {
    // review of #662, P2: the real look at the window (#395) with LookUntil::WindowFrame: one
    // capture of a window whose frame shows no row gives WINDOW_FRAME
    let dir = folder("blank");
    let blank = dir.join("blank.bin");
    let mut data = b"HLC1".to_vec();
    data.extend(2560u32.to_le_bytes());
    data.extend(4u32.to_le_bytes());
    data.extend(vec![0u8; 2560 * 4 * 4]);
    fs::write(&blank, data).unwrap();
    let (tool, log) = (dir.join("tool"), dir.join("calls.log"));
    executable(
        &tool,
        &format!(
            "#!/bin/sh\necho \"$*\" >> '{}'\n[ \"$1\" = --window ] || exit 1\ncase \"$3\" in list) printf '0 2560 4\\n' ;; stream) cat '{}' ;; *) exit 1 ;; esac\n",
            log.display(),
            blank.display()
        ),
    );
    let got = look_at_window_until(&tool, Colour::Srgb, LookUntil::WindowFrame, &mut |_| {});
    assert!(
        matches!(&got, Ok(Err(why)) if why.starts_with(WINDOW_FRAME)),
        "a frame of the window with no row ({got:?})"
    );
    let calls = fs::read_to_string(&log).unwrap();
    assert_eq!(
        calls.lines().filter(|l| l.contains(" stream ")).count(),
        1,
        "one capture: {calls}"
    );
}

#[test]
fn a_tool_s_error_is_no_frame_of_the_window() {
    // review of #662, P1 3: a capture tool whose error text starts as a frame with no row does,
    // gave no frame: the look's reason must not read as one
    let dir = folder("forged");
    let tool = dir.join("tool");
    executable(
        &tool,
        // double quotes: the text has an apostrophe
        &format!("#!/bin/sh\necho \"{NO_ROW_IN_WINDOW}: from the tool\" >&2\nexit 3\n"),
    );
    let got = look_at_window_until(&tool, Colour::Srgb, LookUntil::WindowFrame, &mut |_| {});
    assert!(
        matches!(&got, Ok(Err(why))
            if why.contains("from the tool") && !why.starts_with(NO_ROW_IN_WINDOW)),
        "the tool's error is no frame of the window ({got:?})"
    );
}
