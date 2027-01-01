//! `watch` with a world the test gives (`follow` and its `World`): the checks of
//! tests/strip_waiting_test.py, strip_waiting_fallback_test.py, strip_stream_again_test.py,
//! strip_slow_stream_test.py, strip_replayd_hint_test.py, strip_stream_back_test.py (its first
//! four), strip_start_test.py, strip_fallback_test.py, strip_fallback_missing_test.py and the
//! command-line part of strip_record_test.py. Each assert's message is the Python check's
//! name. The Python tests replace the clock, the sleeps and the capture functions of the
//! module; here the World's are replaced, the same way. Time is the test's clock only.

use crate::common::*;
use hellolink::bitmap::{Bitmap, frames_kept, render};
use hellolink::capture::{Colour, Found, GAME_WINDOW_INDEX, NO_GAME, Screencapture, Unrun, look};
use hellolink::follow::{
    Args, Capture, Closed, Frames, Halt, NoProcess, Reap, TRADE_ON_DISPLAY, World, follow,
    parse_watch,
};
use hellolink::frames::{OLD_TOOL, Orders};
use hellolink::strip1::{read_row, row_colours};
use hellolink::watch::Watcher;
use serde_json::{Value, json};
use std::cell::{Cell, RefCell};
use std::collections::HashMap;
use std::fs;
use std::io::{self, Write};
use std::path::{Path, PathBuf};
use std::rc::Rc;
use std::sync::{Arc, Mutex};

/// What the reader wrote; `first_wait` gets "wait" when the first `waiting` line is written.
#[derive(Clone, Default)]
struct Buf(Rc<RefCell<Vec<u8>>>, Option<Rc<RefCell<Vec<&'static str>>>>);

impl Write for Buf {
    fn write(&mut self, data: &[u8]) -> io::Result<usize> {
        if let Some(order) = &self.1
            && String::from_utf8_lossy(data).contains("\"waiting\"")
            && !order.borrow().contains(&"wait")
        {
            order.borrow_mut().push("wait");
        }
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
    fn events(&self) -> Vec<Value> {
        self.text()
            .lines()
            .map(|l| serde_json::from_str(l).unwrap())
            .collect()
    }
}

fn kinds(events: &[Value]) -> Vec<String> {
    events
        .iter()
        .map(|e| e["kind"].as_str().unwrap().to_string())
        .collect()
}

fn whys(events: &[Value]) -> Vec<String> {
    events
        .iter()
        .filter(|e| e["kind"] == "waiting")
        .map(|e| e["why"].as_str().unwrap().to_string())
        .collect()
}

thread_local! {
    static DISPLAYS: RefCell<HashMap<(u32, bool), Vec<u8>>> = RefCell::new(HashMap::new());
}

/// A display's image as `screencapture` writes it, 1280 x 200 with noise all over; with
/// `row`, the row of seq `seq` on it from x = 0.
fn display_bmp(seq: u32, row: bool) -> Vec<u8> {
    DISPLAYS.with(|cache| {
        cache
            .borrow_mut()
            .entry((seq, row))
            .or_insert_with(|| {
                let cells: String = if row {
                    row_colours(4711, 4, LEVELS, &frame(seq))
                        .iter()
                        .enumerate()
                        .map(|(i, [r, g, b])| format!("{} 0 2 2 {r:.6} {g:.6} {b:.6}\n", i * 2))
                        .collect()
                } else {
                    String::new()
                };
                render(&cells, 1.0, 0, 0, 1280, 200).unwrap()
            })
            .clone()
    })
}

fn display(seq: u32, row: bool) -> Bitmap {
    Bitmap::new(&display_bmp(seq, row)).unwrap()
}

/// What a look at display 1 (1280 wide) that shows `image` finds.
fn found(display: i64, image: &Bitmap) -> Found {
    (display, 1280, read_row(image, None).unwrap().grid.unwrap())
}

type Clock = Rc<Cell<f64>>;

/// The system's clock in Unix seconds.
fn system_unix() -> f64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap()
        .as_secs_f64()
}

/// A stream's command without its `--pid N`, and that N: the game's process whose window it takes.
/// The tests of a command's other words read it so; `a_window_stream_names_the_game_s_process`
/// reads N, and tests/processes/cli.rs the whole command.
fn without_pid(command: &[String]) -> (Vec<String>, Option<u32>) {
    let mut words = command.to_vec();
    let Some(at) = words.iter().position(|w| w == "--pid") else {
        return (words, None);
    };
    let pair: Vec<String> = words.drain(at..at + 2).collect();
    (words, Some(pair[1].parse().unwrap()))
}

/// A world on the test's clock: sleeps move it; no capture tool part is there until the test
/// gives it (each ends the watch). Its Unix clock is the system's.
fn world(clock: &Clock, out: &Buf, err: &Buf) -> World {
    let (c1, c2) = (clock.clone(), clock.clone());
    World {
        now: Box::new(move || c1.get()),
        unix: Box::new(system_unix),
        sleep: Box::new(move |s| {
            c2.set(c2.get() + s);
            Ok(())
        }),
        capture_tool: Box::new(|_| Ok(PathBuf::from("tool"))),
        locate: Box::new(|_, _| Err(Halt::Stop)),
        window_look: Box::new(|_, _, _, _| Ok(None)),
        stream: Box::new(|_, _| Box::new(NoProcess(std::iter::once(Err(Halt::Stop))))),
        screencapture: Box::new(|_| Err(Halt::Stop)),
        out: Box::new(out.clone()),
        err: Box::new(err.clone()),
        reader_left: || false,
        tell: Box::new(|_| {}),
        game: Box::new(|| Ok(Some(1))),
        frames: Arc::new(Orders::default()),
        trade: Box::new(|_, _, _| {}),
        auras: Box::new(|_| {}),
        window_size: Box::new(|_| Ok(None)),
        restart_service: Box::new(|| Ok(())), // never a real replayd (#770)
        find: false, // the search by `locate`, as these tests were written (#651)
    }
}

fn args(words: &[&str]) -> Args {
    parse_watch(&words.iter().map(|s| s.to_string()).collect::<Vec<_>>()).unwrap()
}

/// A sleep that ends the watch once the clock is past `end`.
fn sleep_until(clock: &Clock, end: f64) -> Box<dyn FnMut(f64) -> Result<(), Halt>> {
    let c = clock.clone();
    Box::new(move |s| {
        c.set(c.get() + s);
        if c.get() > end {
            Err(Halt::Stop)
        } else {
            Ok(())
        }
    })
}

/// An iterator that runs `step(n)` for its n-th item, from 0; Python's generators, whose code
/// runs only when the next item is asked for.
/// A test's frames that note their close in `order` (review of #396: `waiting` before the close).
struct Closing(Frames, Rc<RefCell<Vec<&'static str>>>);

impl Iterator for Closing {
    type Item = Result<Option<Bitmap>, Halt>;
    fn next(&mut self) -> Option<Self::Item> {
        self.0.next()
    }
}

impl Capture for Closing {
    fn close(self: Box<Self>) -> Result<(), Halt> {
        self.1.borrow_mut().push("close");
        self.0.close()
    }
}

fn lazily(mut step: impl FnMut(usize) -> Option<Result<Option<Bitmap>, Halt>> + 'static) -> Frames {
    let mut n = 0;
    Box::new(NoProcess(std::iter::from_fn(move || {
        n += 1;
        step(n - 1)
    })))
}

// --- tests/strip_waiting_test.py: while no display shows the row, `waiting`, never `relocate` ---

#[test]
fn waiting_while_no_display_shows_the_row() {
    let (clock, out, err) = (Rc::new(Cell::new(1000.0)), Buf::default(), Buf::default());
    let mut w = world(&clock, &out, &err);
    w.sleep = sleep_until(&clock, 1150.0); // 150 s with no row
    w.locate = Box::new(|_, _| Ok(Err("no row on any display".into())));
    follow(&args(&["--json"]), &mut w).unwrap();
    let events = out.events();
    let kinds = kinds(&events);
    assert!(
        !kinds.contains(&"relocate".into()),
        "no row on any display: no `relocate` line"
    );
    assert_eq!(
        kinds.iter().filter(|k| *k == "waiting").count(),
        4,
        "`waiting` at the start (#80), then again once a minute: 4 lines in 150 s"
    );
    assert_eq!(
        whys(&events),
        [
            "looking for the row",
            "no row on any display",
            "no row on any display",
            "no row on any display"
        ],
        "every `waiting` line says why: looking at the start, then no row"
    );
}

// --- tests/strip_api_test.py: `watch --serve` tells the API what it prints ---

#[test]
fn every_event_printed_is_told() {
    let (clock, out, err) = (Rc::new(Cell::new(1000.0)), Buf::default(), Buf::default());
    let heard = Rc::new(RefCell::new(Vec::new()));
    let mut w = world(&clock, &out, &err);
    w.sleep = sleep_until(&clock, 1150.0);
    w.locate = Box::new(|_, _| Ok(Err("no row on any display".into())));
    let h = Rc::clone(&heard);
    w.tell = Box::new(move |e| h.borrow_mut().push(e.clone()));
    follow(&args(&["--json"]), &mut w).unwrap();
    let printed = out.events();
    assert_eq!(printed.len(), 4);
    assert_eq!(
        *heard.borrow(),
        printed,
        "it tells the API every event it prints (#80's `waiting` first)"
    );
}

// --- tests/strip_waiting_fallback_test.py: the same on the slow fall-back ---

#[test]
fn waiting_on_the_slow_fall_back() {
    let (clock, out, err) = (Rc::new(Cell::new(1000.0)), Buf::default(), Buf::default());
    let mut w = world(&clock, &out, &err);
    w.capture_tool = Box::new(|_| Err("no tool".into()));
    w.sleep = Box::new(|_| Ok(())); // Python's fake fall-back has no pause
    let (c, blank) = (clock.clone(), display(0, false));
    let mut turn = 0;
    // a display with no row, three images a second, for 150 s; every tenth turn no image
    w.screencapture = Box::new(move |_| {
        if turn > 0 {
            c.set(c.get() + 0.3);
        }
        if c.get() > 1150.0 {
            return Err(Halt::Stop);
        }
        turn += 1;
        Ok(if turn % 10 == 0 {
            None
        } else {
            Some(blank.clone())
        })
    });
    follow(&args(&["--json"]), &mut w).unwrap();
    let events = out.events();
    let kinds = kinds(&events);
    assert!(
        !kinds.contains(&"relocate".into()),
        "the fall-back, no row on the display: no `relocate` line"
    );
    assert_eq!(
        kinds.iter().filter(|k| *k == "waiting").count(),
        4,
        "the fall-back: `waiting` at the start (#80), then again once a minute: 4 lines in 150 s"
    );
    assert_eq!(
        whys(&events),
        [
            "looking for the row",
            "no row on any display",
            "no row on any display",
            "no row on any display"
        ],
        "the fall-back: every `waiting` line says why: looking at the start, then no row"
    );
}

// --- tests/strip_stream_again_test.py: a failed stream is tried again, never the fall-back ---

/// `watch` for `seconds` of the test's clock. `answers(n)`: the n-th look at the stream
/// answers (no row), or fails. The times of the looks and of the screencapture turns, and
/// what went to stderr.
fn again(tool: bool, answers: fn(usize) -> bool, seconds: f64) -> (Vec<f64>, Vec<f64>, String) {
    let (clock, out, err) = (Rc::new(Cell::new(0.0)), Buf::default(), Buf::default());
    let looks = Rc::new(RefCell::new(vec![]));
    let turns = Rc::new(RefCell::new(vec![]));
    let mut w = world(&clock, &out, &err);
    w.sleep = sleep_until(&clock, seconds);
    if !tool {
        w.capture_tool = Box::new(|_| Err("no tool".into()));
    }
    let (c, l) = (clock.clone(), looks.clone());
    w.locate = Box::new(move |_, _| {
        l.borrow_mut().push(c.get());
        if !answers(l.borrow().len()) {
            return Err(Halt::Failed("no frame in 3 s".into()));
        }
        Ok(Err("no row on any display".into()))
    });
    let (c, t, blank) = (clock.clone(), turns.clone(), display(0, false));
    w.screencapture = Box::new(move |_| {
        if !t.borrow().is_empty() {
            c.set(c.get() + 0.3);
        }
        if c.get() > seconds {
            return Err(Halt::Stop);
        }
        t.borrow_mut().push(c.get());
        Ok(Some(blank.clone()))
    });
    follow(&args(&["--json"]), &mut w).unwrap();
    let (looks, turns) = (looks.borrow().clone(), turns.borrow().clone());
    (looks, turns, err.text())
}

#[test]
fn a_failed_stream_is_tried_again() {
    let (once, once_turns, once_notes) = again(true, |n| n > 1, 200.0);
    let (never, never_turns, never_notes) = again(true, |_| false, 200.0);
    let (none, none_turns, _) = again(false, |_| true, 150.0);
    let gaps: Vec<i64> = never
        .windows(2)
        .map(|w| (w[1] - w[0]).round() as i64)
        .collect();
    assert!(
        once.len() > 1 && (1.5..=3.0).contains(&(once[1] - once[0])),
        "the stream failed once: it is tried again after 2 s (looks at {once:?})"
    );
    assert!(
        once_turns.is_empty() && never_turns.is_empty(),
        "no screencapture while there is a capture tool"
    );
    assert!(
        gaps[..5] == [2, 4, 8, 16, 30] && gaps[5..].iter().all(|g| *g == 30),
        "the stream fails every time: the pauses grow 2, 4, 8, 16, then 30 s each ({gaps:?})"
    );
    assert!(
        never.len() >= 9,
        "so it is tried again at most each 30 s, never left: {} looks in 200 s",
        never.len()
    );
    assert!(
        none.is_empty() && none_turns.len() > 100,
        "no capture tool: no look at a stream, and screencapture runs (got {} looks, {} turns)",
        none.len(),
        none_turns.len()
    );
    assert_eq!(
        never_notes.matches("killall replayd").count(),
        1,
        "a stream that keeps failing gets one note: restarting replayd helped once (#113)"
    );
    assert!(
        !once_notes.contains("killall replayd"),
        "a stream that failed once gets no such note"
    );
}

// --- tests/strip_slow_stream_test.py: a stream whose first frame is slow is waited for ---

struct Slow {
    looks: Vec<f64>,
    streams: Vec<f64>,
    events: Vec<Value>,
}

/// A stream that is silent for `silent_for` seconds, then gives frames. With `before`, a
/// first stream gives that many frames and then fails. With `jump`, the silence is one step:
/// the first frame itself comes late.
fn slow(silent_for: f64, before: u32, jump: bool) -> Slow {
    let (clock, out, err) = (Rc::new(Cell::new(0.0)), Buf::default(), Buf::default());
    let (seq, looks, streams) = (
        Rc::new(Cell::new(0)),
        Rc::new(RefCell::new(vec![])),
        Rc::new(RefCell::new(vec![])),
    );
    let mut w = world(&clock, &out, &err);
    let (c, s, l) = (clock.clone(), seq.clone(), looks.clone());
    w.locate = Box::new(move |_, _| {
        l.borrow_mut().push(c.get());
        if l.borrow().len() > 3 {
            return Err(Halt::Stop);
        }
        s.set(s.get() + 1);
        Ok(Ok(found(1, &display(s.get(), true))))
    });
    let (c, s, st) = (clock.clone(), seq.clone(), streams.clone());
    w.stream = Box::new(move |_, idle| {
        let (c, s, st) = (c.clone(), s.clone(), st.clone());
        let (mut given, mut start) = (0, 0.0);
        let mut frames = false;
        let mut first = true;
        lazily(move |n| {
            let image = |c: &Clock, s: &Rc<Cell<u32>>| {
                s.set(s.get() + 1);
                c.set(c.get() + 0.1);
                Some(Ok(Some(display(s.get(), true))))
            };
            if n == 0 {
                st.borrow_mut().push(c.get());
                start = c.get();
                first = st.borrow().len() == 1 && before > 0;
                if !first && jump {
                    c.set(c.get() + silent_for);
                }
            }
            if first {
                if given < before {
                    given += 1;
                    return image(&c, &s);
                }
                return (given == before).then(|| {
                    given += 1;
                    Err(Halt::Failed("the display went away".into()))
                });
            }
            if !frames && c.get() - start < silent_for {
                c.set(c.get() + idle);
                return Some(Ok(None));
            }
            frames = true;
            if given < 5 {
                given += 1;
                return image(&c, &s);
            }
            Some(Err(Halt::Stop))
        })
    });
    follow(&args(&["--json"]), &mut w).unwrap();
    let (looks, streams) = (looks.borrow().clone(), streams.borrow().clone());
    Slow {
        looks,
        streams,
        events: out.events(),
    }
}

#[test]
fn a_slow_first_frame_of_a_stream() {
    let r = slow(8.0, 0, false);
    assert!(
        r.looks.len() == 1 && r.streams.len() == 1,
        "a stream silent for 8 s is kept: one look, one stream ({} looks, {} streams)",
        r.looks.len(),
        r.streams.len()
    );
    assert!(
        kinds(&r.events).iter().filter(|k| *k == "state").count() >= 5,
        "... and its frames give states"
    );
    let r = slow(60.0, 0, false);
    assert!(
        r.streams.len() >= 2 && (30.0..=35.0).contains(&(r.streams[1] - r.streams[0])),
        "a stream silent for longer than the limit is given up after it, and tried again (streams at {:?})",
        r.streams
    );
    assert!(
        r.events.iter().any(|e| e["kind"] == "waiting"
            && e["why"].as_str().unwrap_or("").contains("does not answer")),
        "... with `waiting` and the reason"
    );
    let r = slow(8.0, 3, false);
    let k = kinds(&r.events);
    let at = |kind: &str| k.iter().position(|x| x == kind);
    assert!(
        at("stale").is_some() && at("stale") > at("state"),
        "while a new stream is silent, the state known before goes stale ({k:?})"
    );
    assert_eq!(
        r.streams.len(),
        2,
        "... and the new stream is still kept, not cut at 3 s"
    );
    let r = slow(31.0, 0, true);
    assert!(
        !kinds(&r.events).contains(&"state".into()) && r.streams.len() >= 2,
        "a first frame that comes after the limit is not taken: no state from it, the stream is tried again ({} streams)",
        r.streams.len()
    );
}

// --- tests/strip_replayd_hint_test.py: the note about replayd comes once a run ---

#[test]
fn the_note_about_replayd_comes_once() {
    let (clock, out, err) = (Rc::new(Cell::new(0.0)), Buf::default(), Buf::default());
    let streams = Rc::new(Cell::new(0));
    let mut w = world(&clock, &out, &err);
    w.locate = Box::new(|_, _| Ok(Ok(found(1, &display(1, true)))));
    let (c, st) = (clock.clone(), streams.clone());
    w.stream = Box::new(move |_, _| {
        let (c, st) = (c.clone(), st.clone());
        lazily(move |n| {
            if n == 0 {
                st.set(st.get() + 1);
            }
            Some(match (st.get(), n) {
                (1 | 2 | 3 | 5 | 6 | 7, _) => Err(Halt::Failed("no frame in 15 s".into())),
                (4, 0) => {
                    // the stream answers once, between the two series
                    c.set(c.get() + 0.1);
                    Ok(Some(display(2, true)))
                }
                (4, _) => Err(Halt::Failed("the display went away".into())),
                _ => Err(Halt::Stop),
            })
        })
    });
    follow(&args(&["--json"]), &mut w).unwrap();
    let count = err.text().matches("killall replayd").count();
    assert!(
        streams.get() >= 7 && count == 1,
        "three failures, an answer, three failures: one note, not two ({count} notes, {} streams)",
        streams.get()
    );
}

// --- tests/strip_stream_back_test.py: after a failure the reader follows the stream ---

#[test]
fn the_stream_answers_again() {
    let (clock, out, err) = (Rc::new(Cell::new(0.0)), Buf::default(), Buf::default());
    let seq = Rc::new(Cell::new(0));
    let source = Rc::new(RefCell::new(Vec::<&str>::new()));
    let streams = Rc::new(RefCell::new(Vec::<Vec<String>>::new()));
    let image = {
        let (seq, source) = (seq.clone(), source.clone());
        move |by: &'static str| {
            seq.set(seq.get() + 1);
            source.borrow_mut().push(by);
            display(seq.get(), true)
        }
    };
    let mut w = world(&clock, &out, &err);
    w.sleep = Box::new(|_| Ok(())); // Python's test left time.sleep alone: the clock stands
    let (looks, im) = (Rc::new(Cell::new(0)), image.clone());
    w.locate = Box::new(move |_, _| {
        looks.set(looks.get() + 1);
        if looks.get() == 1 {
            return Err(Halt::Failed("no frame in 3 s".into()));
        }
        Ok(Ok(found(0, &im("look"))))
    });
    let (c, im) = (clock.clone(), image.clone());
    w.screencapture = Box::new(move |_| {
        c.set(c.get() + 2.0);
        Ok(Some(im("screencapture")))
    });
    let (c, st) = (clock.clone(), streams.clone());
    w.stream = Box::new(move |command, _| {
        st.borrow_mut().push(command.to_vec());
        let (c, im) = (c.clone(), image.clone());
        lazily(move |n| {
            if n < 10 {
                c.set(c.get() + 0.1);
                return Some(Ok(Some(im("stream"))));
            }
            Some(Err(Halt::Stop))
        })
    });
    follow(&args(&["--json"]), &mut w).unwrap();
    let events = out.events();
    let mut kinds = kinds(&events);
    kinds.sort();
    kinds.dedup();
    let seqs: Vec<u64> = events
        .iter()
        .filter(|e| e["kind"] == "state")
        .map(|e| e["seq"].as_u64().unwrap())
        .collect();
    let source = source.borrow();
    let by_stream: Vec<u64> = (1..)
        .zip(source.iter())
        .filter(|(_, by)| **by == "stream")
        .map(|(n, _)| n)
        .collect();
    let streams = streams.borrow();
    assert!(
        streams.len() == 1 && streams[0].contains(&"stream".to_string()),
        "the stream answers again and is started once ({})",
        streams.len()
    );
    assert!(
        by_stream.len() == 10 && by_stream.iter().all(|n| seqs.contains(n)),
        "the ten images of the stream give ten states (seq {by_stream:?})"
    );
    let mut sorted = seqs.clone();
    sorted.sort();
    sorted.dedup();
    assert!(
        source.iter().all(|by| *by == "stream" || *by == "look") && seqs == sorted,
        "no screencapture: every state is the stream's, in order"
    );
    assert!(
        kinds == ["state", "waiting"]
            && whys(&events)
                == [
                    "looking for the row",
                    "the capture stream does not answer (no frame in 3 s)"
                ],
        "before it, `waiting` at the start and once with the stream's failure; then only `state` (got {kinds:?})"
    );
}

// --- tests/strip_start_test.py: `waiting` at once, and the place remembered (#80) ---

#[derive(Clone, Copy)]
enum StreamOf {
    Ten,
    NoRow,
    Fails,
    /// the first stream gives 100 s of frames with the row; a look at the window shows the row
    Long,
    /// as Long, but a look at the window shows no row
    LongNoWindow,
    /// as Long, but the game is not running for 10 s from the look's `waiting`
    LongGameEnds,
    /// the first five streams give 100 s of frames each; no look at the window shows the row
    LongNoWindowAll,
    /// as Long, but the window stream ends after 10 frames (a new search, on the display), and
    /// only the first look at the window shows the row
    WindowOnce,
    /// as WindowOnce, but the window stream ends before its first frame
    WindowEmpty,
}

struct Start {
    events: Vec<Value>,
    looks: usize,
    /// the clock at each look at the window only (#395)
    window_looks: Vec<f64>,
    streams: Vec<Vec<String>>,
    order: Vec<&'static str>,
    /// Each trade block handed on.
    told: Vec<Value>,
}

/// `start_in` as `watch --json --display` would: the displays only, as these checks were written.
fn start(remember: Option<&Path>, stream_of: StreamOf) -> Start {
    start_in(remember, stream_of, &["--json", "--display"])
}

fn start_in(remember: Option<&Path>, stream_of: StreamOf, words: &[&str]) -> Start {
    let (clock, err) = (Rc::new(Cell::new(0.0)), Buf::default());
    let order = Rc::new(RefCell::new(vec![]));
    let out = Buf(Rc::default(), Some(order.clone()));
    let (seq, looks, streams) = (
        Rc::new(Cell::new(0)),
        Rc::new(Cell::new(0)),
        Rc::new(RefCell::new(vec![])),
    );
    let frame = {
        let (clock, seq) = (clock.clone(), seq.clone());
        move |row: bool| {
            seq.set(seq.get() + 1);
            clock.set(clock.get() + 0.1);
            display(seq.get(), row)
        }
    };
    let mut w = world(&clock, &out, &err);
    let o = order.clone();
    w.capture_tool = Box::new(move |_| {
        o.borrow_mut().push("tool");
        Ok(PathBuf::from("tool"))
    });
    let (o, l, f) = (order.clone(), looks.clone(), frame.clone());
    w.locate = Box::new(move |_, _| {
        l.set(l.get() + 1);
        o.borrow_mut().push("look");
        if l.get() > 3 {
            return Err(Halt::Stop);
        }
        Ok(Ok(found(1, &f(true))))
    });
    let frame_for_window = frame.clone();
    let (o, st) = (order.clone(), streams.clone());
    w.stream = Box::new(move |command, _| {
        let (o, st, f) = (o.clone(), st.clone(), frame.clone());
        let (command, _) = without_pid(command);
        let closed = o.clone();
        let frames = lazily(move |n| {
            if n == 0 {
                st.borrow_mut().push(command.clone());
                o.borrow_mut().push("stream");
            }
            let which = st.borrow().len();
            let (count, row) = match (stream_of, which) {
                (StreamOf::NoRow, 1) => (60, false),
                (StreamOf::Fails, 1) => return Some(Err(Halt::Failed("no frame in 3 s".into()))),
                (
                    StreamOf::Long
                    | StreamOf::LongNoWindow
                    | StreamOf::LongGameEnds
                    | StreamOf::WindowOnce
                    | StreamOf::WindowEmpty,
                    1,
                ) => (1000, true),
                (StreamOf::LongNoWindowAll, n) if n <= 5 => (1000, true),
                (StreamOf::WindowOnce, 2) if n >= 10 => return None, // a new search
                (StreamOf::WindowEmpty, 2) => return None,           // no frame: a new search
                (StreamOf::WindowOnce | StreamOf::WindowEmpty, 3) => (1000, true),
                _ => (10, true),
            };
            Some(if n < count {
                Ok(Some(f(row)))
            } else {
                Err(Halt::Stop)
            })
        });
        Box::new(Closing(frames, closed))
    });
    // the look's `waiting` is noted in `order`; with LongGameEnds the game stops for 10 s from it
    let said_at = Rc::new(Cell::new(None));
    let (o, c, s) = (order.clone(), clock.clone(), said_at.clone());
    w.tell = Box::new(move |event| {
        if *event == json!({"kind": "waiting", "why": "looking at the game's window again"}) {
            o.borrow_mut().push("again");
            s.set(Some(c.get()));
        }
    });
    let (c, s) = (clock.clone(), said_at.clone());
    w.game = Box::new(move || {
        Ok(match (stream_of, s.get()) {
            (StreamOf::LongGameEnds, Some(at)) => c.get() >= at + 10.0,
            _ => true,
        }
        .then_some(1))
    });
    let window_looks = Rc::new(RefCell::new(vec![]));
    let (c, wl, f) = (clock.clone(), window_looks.clone(), frame_for_window);
    // a look from a display lists the window itself (#395): no size is given
    w.window_look = Box::new(move |_, listed, _, _| {
        assert!(listed.is_none(), "a look from a display lists the window");
        wl.borrow_mut().push(c.get());
        Ok(match stream_of {
            StreamOf::Long => Some(found(-1, &f(true))),
            StreamOf::WindowOnce | StreamOf::WindowEmpty if wl.borrow().len() == 1 => {
                Some(found(-1, &f(true)))
            }
            _ => None,
        })
    });
    let o = order.clone();
    w.screencapture = Box::new(move |_| {
        o.borrow_mut().push("fall-back");
        Err(Halt::Stop)
    });
    let told = Rc::new(RefCell::new(vec![]));
    let t = told.clone();
    w.trade = Box::new(move |block, _, _| t.borrow_mut().push(block));
    let mut a = args(words);
    a.remember = remember.map(Path::to_path_buf);
    follow(&a, &mut w).unwrap();
    let (looks, streams, order) = (
        looks.get(),
        streams.borrow().clone(),
        order.borrow().clone(),
    );
    Start {
        events: out.events(),
        looks,
        window_looks: window_looks.borrow().clone(),
        streams,
        order,
        told: told.take(),
    }
}

fn folder(name: &str) -> PathBuf {
    let dir = Path::new(env!("CARGO_TARGET_TMPDIR")).join(format!("follow-{name}"));
    let _ = fs::remove_dir_all(&dir);
    fs::create_dir_all(&dir).unwrap();
    dir
}

#[test]
fn with_the_window_first_a_remembered_display_is_not_taken_at_the_start() {
    // seen 23 Nov 2026: the first start after the install of #316 streamed a remembered display;
    // the start looks instead, the game's window first
    let dir = folder("start-window-first");
    let place = dir.join("place.json");
    fs::write(
        &place,
        r#"{"display": 1, "left": 0, "top": 0, "width": 100, "lines": 4}"#,
    )
    .unwrap();
    let r = start_in(Some(&place), StreamOf::Ten, &["--json"]);
    assert!(
        r.looks == 1,
        "with the window first a remembered display is not taken at the start ({} looks)",
        r.looks
    );
}

#[test]
fn the_stream_rectangle_is_in_whole_points() {
    // #392, 29 Nov 2026: on a MacBook Pro the row was found 5 pixels high, 2.5 points in the game's
    // window. ScreenCaptureKit took 3 points and kept their shape in the 5-pixel frame, so the
    // window filled 5/6 of its width and the row ran off the image; 4, 6 and 8 pixels read. The
    // rectangle grows to even pixels (whole points at 2 pixels a point; nothing changes at 1).
    let dir = folder("whole-points");
    let place = dir.join("place.json");
    for (kept, want) in [
        // the MacBook Pro's place
        (
            r#"{"display": -1, "left": 0, "top": 0, "width": 4112, "lines": 5}"#,
            ["0", "0", "0", "4112", "6"],
        ),
        // odd on every side
        (
            r#"{"display": -1, "left": 1, "top": 75, "width": 4110, "lines": 4}"#,
            ["0", "0", "74", "4112", "6"],
        ),
    ] {
        fs::write(&place, kept).unwrap();
        let r = start_in(Some(&place), StreamOf::Ten, &["--json"]);
        // the first stream; a second one is the trade area's band (docs/plans/414-T2.md, step 4)
        assert!(
            r.looks == 0 && r.streams.len() <= 2 && r.streams[0][4..9] == want,
            "{kept} is streamed grown to even pixels ({:?})",
            r.streams.first()
        );
    }
    // a display's band of 5 pixels read: a display's rectangle stays as it is
    fs::write(
        &place,
        r#"{"display": 1, "left": 1, "top": 75, "width": 4111, "lines": 5}"#,
    )
    .unwrap();
    let r = start(Some(&place), StreamOf::Ten);
    assert!(
        r.looks == 0 && r.streams.len() == 1 && r.streams[0][2..7] == ["1", "1", "75", "4111", "5"],
        "a display's rectangle is streamed as it is ({:?})",
        r.streams.first()
    );
}

#[test]
fn a_display_read_while_the_window_comes_first_is_left_to_look_again() {
    // #395, 29 Nov 2026: on the MacBook Pro the window stream gave no frame (during builds there,
    // cause not known), the search took display 0, and the reader stayed there until the next restart (the owner: "i
    // need window read not screen read"). After 60 s on a display the reader looks at the game's
    // window once, says `waiting` meanwhile, and streams the window when it shows the row.
    // #475: the first look comes 10 s after the display stream began, not 60 s
    let r = start_in(None, StreamOf::Long, &["--json"]);
    assert!(
        r.window_looks.len() == 1 && (10.0..11.0).contains(&r.window_looks[0]),
        "one look at the window, 10 s after the display stream began ({:?})",
        r.window_looks
    );
    assert!(
        r.looks == 1 && r.streams.len() == 2 && r.streams[1][1..4] == ["--window", "Wow", "stream"],
        "the window that shows the row is streamed, with no search ({} looks, {:?})",
        r.looks,
        r.streams.get(1)
    );
    let said = r.events.iter().position(|e| {
        *e == json!({"kind": "waiting", "why": "looking at the game's window again"})
    });
    assert!(
        said.is_some_and(|i| r.events[i + 1..].iter().any(|e| e["kind"] == "state")),
        "`waiting` says the look, and a state follows it ({:?})",
        said
    );
    let (again, close) = (
        r.order.iter().position(|o| *o == "again"),
        r.order.iter().position(|o| *o == "close"),
    );
    assert!(
        matches!((again, close), (Some(a), Some(c)) if a < c),
        "the look's `waiting` comes before the display's stream is closed ({:?})",
        r.order
    );
    // the game has ended by the look (#348): no picture of the window; the same display once it runs
    let r = start_in(None, StreamOf::LongGameEnds, &["--json"]);
    assert!(
        r.window_looks.is_empty()
            && r.looks == 1
            && r.streams.len() == 2
            && r.streams[1] == r.streams[0],
        "with no game the window is not looked at ({:?}, {} looks, {:?})",
        r.window_looks,
        r.looks,
        r.streams
    );
    // the window shows no row: the same display again, with no search
    let r = start_in(None, StreamOf::LongNoWindow, &["--json"]);
    assert!(
        r.window_looks.len() == 1
            && r.looks == 1
            && r.streams.len() == 2
            && r.streams[1] == r.streams[0],
        "with no row in the window the same display is streamed again ({} looks, {:?})",
        r.looks,
        r.streams
    );
    // the game's window itself is not left
    let dir = folder("window-again");
    let place = dir.join("place.json");
    fs::write(
        &place,
        r#"{"display": -1, "left": 0, "top": 0, "width": 4112, "lines": 6}"#,
    )
    .unwrap();
    let r = start_in(Some(&place), StreamOf::Long, &["--json"]);
    // its one resize to the trade area's band is the window again, not a display
    assert!(
        r.looks == 0
            && r.streams.len() <= 2
            && r.streams
                .iter()
                .all(|s| s[1..4] == ["--window", "Wow", "stream"]),
        "a window stream is not left ({} looks, {} streams)",
        r.looks,
        r.streams.len()
    );
    assert!(
        r.window_looks.is_empty(),
        "and the window is not looked at ({:?})",
        r.window_looks
    );
    // with --display the displays are all there is: the stream is not left
    let r = start_in(None, StreamOf::Long, &["--json", "--display"]);
    assert!(
        r.looks == 1 && r.streams.len() == 1,
        "with --display a display stream is not left ({} looks, {} streams)",
        r.looks,
        r.streams.len()
    );
    assert!(
        r.window_looks.is_empty(),
        "nor the window looked at ({:?})",
        r.window_looks
    );
}

#[test]
fn the_looks_at_the_window_back_off_to_60_s() {
    // #475: a look soon after a display stream begins finds a window that was not ready yet (a
    // restart); a window that stays unreadable (#395) is looked at less often: 10, 20, 40, 60 s,
    // and 60 s from then on, each from its display stream's start
    let r = start_in(None, StreamOf::LongNoWindowAll, &["--json"]);
    let gaps: Vec<f64> = r.window_looks.windows(2).map(|w| w[1] - w[0]).collect();
    let wanted = [20.0, 40.0, 60.0, 60.0];
    assert!(
        r.window_looks.len() == 5
            && (10.0..11.0).contains(&r.window_looks[0])
            && gaps
                .iter()
                .zip(wanted)
                .all(|(g, w)| (w..w + 1.5).contains(g)),
        "looks at 10 s, then 20, 40, 60 and 60 s apart ({:?})",
        r.window_looks
    );
}

#[test]
fn a_frame_from_the_window_starts_the_looks_again_at_10_s() {
    // #475: the window found and read, then lost (a new search takes the display): the next look
    // comes 10 s after that display's stream starts, not 20 s
    let r = start_in(None, StreamOf::WindowOnce, &["--json"]);
    let gap = r.window_looks.get(1).map(|l| l - r.window_looks[0]);
    assert!(
        r.window_looks.len() == 2 && gap.is_some_and(|g| (11.0..12.5).contains(&g)),
        "the second look 10 s into the next display stream ({:?})",
        r.window_looks
    );
}

#[test]
fn a_window_found_with_no_frame_keeps_the_longer_wait() {
    // review of #477, round 2: a look that finds the window, whose stream then gives no frame,
    // counts as a failed look: the next look comes 20 s into the next display stream
    let r = start_in(None, StreamOf::WindowEmpty, &["--json"]);
    let gap = r.window_looks.get(1).map(|l| l - r.window_looks[0]);
    assert!(
        r.window_looks.len() == 2 && gap.is_some_and(|g| (20.0..21.5).contains(&g)),
        "the second look 20 s into the next display stream ({:?})",
        r.window_looks
    );
}

#[test]
fn a_window_stream_clears_the_display_s_reason() {
    // #475, 2 Dec 2026: after a restart the reader read display 0 for a minute and /state kept
    // an old trade frame with nothing to say why. The display's stream gives the reason; the
    // window's stream that follows clears it to null, at its start
    let r = start_in(None, StreamOf::Long, &["--json"]);
    assert!(
        r.told.len() == 2
            && r.told[0]["why"] == TRADE_ON_DISPLAY
            && r.told[1].get("why") == Some(&Value::Null),
        "the reason on the display, null on the window ({:?})",
        r.told
    );
}

#[test]
fn the_start_and_the_remembered_place() {
    let dir = folder("start");
    let place = dir.join("place.json");

    // 1. no remembered place: `waiting` first, then a look, and the place is written
    let r = start(Some(&place), StreamOf::Ten);
    assert!(
        r.events.first() == Some(&json!({"kind": "waiting", "why": "looking for the row"}))
            && r.looks == 1,
        "the first event is `waiting`, with a reason, before any display is looked at"
    );
    assert_eq!(
        r.order[..3],
        ["wait", "tool", "look"],
        "it is written before the capture tool is asked for and before any look"
    );
    assert!(
        kinds(&r.events[1..])
            .iter()
            .filter(|k| *k == "state")
            .count()
            >= 10,
        "the states follow it"
    );
    let written: Value = serde_json::from_str(&fs::read_to_string(&place).unwrap()).unwrap();
    let keys: Vec<&String> = written.as_object().unwrap().keys().collect();
    assert!(
        keys == ["display", "left", "lines", "top", "width"]
            && written.as_object().unwrap().values().all(Value::is_i64)
            && written["display"] == 1,
        "the place that was found is written: five whole numbers ({written})"
    );
    let rectangle: Vec<String> = ["display", "left", "top", "width", "lines"]
        .iter()
        .map(|k| written[k].to_string())
        .collect();
    assert!(
        r.streams.len() == 1 && r.streams[0][1] == "stream" && r.streams[0][2..7] == rectangle,
        "the stream was started on that rectangle"
    );

    // 2. with the remembered place: the stream starts there and no display is looked at
    let r = start(Some(&place), StreamOf::Ten);
    assert!(
        r.looks == 0 && r.streams.len() == 1 && r.streams[0][2..7] == rectangle,
        "with a remembered place no display is looked at ({} looks) and the stream starts on it",
        r.looks
    );
    assert!(
        kinds(&r.events).iter().filter(|k| *k == "state").count() >= 10
            && r.events[0]["kind"] == "waiting",
        "and the states come"
    );

    // 3. the remembered place shows no row: the reader looks again
    let r = start(Some(&place), StreamOf::NoRow);
    assert!(
        r.looks >= 1 && r.streams.len() >= 2 && !r.order.contains(&"fall-back"),
        "a remembered place that shows no row is followed by a look at the displays ({:?})",
        &r.order[..5.min(r.order.len())]
    );

    // 4. the remembered place's stream fails: a look, not the fall-back
    let r = start(Some(&place), StreamOf::Fails);
    assert!(
        r.looks == 1 && !r.order.contains(&"fall-back") && r.streams.len() == 2,
        "a remembered place whose stream fails is followed by a look, not by the fall-back ({:?})",
        &r.order[..5.min(r.order.len())]
    );

    // 4b. a remembered place in the game's window (display -1, since 23 Nov 2026): the stream
    // starts in the window
    fs::write(
        &place,
        r#"{"display": -1, "left": 0, "top": 0, "width": 100, "lines": 4}"#,
    )
    .unwrap();
    let r = start_in(Some(&place), StreamOf::Ten, &["--json"]);
    assert!(
        r.looks == 0
            && !r.streams.is_empty()
            && r.streams
                .iter()
                .all(|s| s[1..4] == ["--window", "Wow", "stream"]),
        "a remembered place in the window streams the window, grown to the trade area's band at most once ({:?})",
        r.streams.first()
    );
    // ... but not with --display: a look
    let r = start(Some(&place), StreamOf::Ten);
    assert!(
        r.looks == 1,
        "with --display a remembered window is not taken ({} looks)",
        r.looks
    );
    // 5. a file that is no place is ignored
    for bad in [
        "",
        "{",
        "[1, 2, 3, 4, 5]",
        r#"{"display": 1}"#,
        r#"{"display": -2, "left": 0, "top": 0, "width": 100, "lines": 4}"#,
        r#"{"display": 1, "left": 0, "top": 0, "width": 0, "lines": 4}"#,
        r#"{"display": 1.5, "left": 0, "top": 0, "width": 100, "lines": 4}"#,
        r#"{"display": 1, "left": 0, "top": 0, "width": 99999999, "lines": 4}"#,
        r#"{"display": 1, "left": 0, "top": 0, "width": 100, "lines": 4, "extra": 6}"#,
        "null",
        r#""text""#,
        "5",
        r#"{"display": true, "left": 0, "top": 0, "width": 100, "lines": 4}"#,
    ] {
        fs::write(&place, bad).unwrap();
        let r = start(Some(&place), StreamOf::Ten);
        assert!(
            r.looks == 1 && r.streams.len() == 1,
            "a file that is no place is ignored, and the reader looks ({bad:?})"
        );
    }

    // 6. without --remember nothing is read or written
    fs::remove_file(&place).unwrap();
    let r = start(None, StreamOf::Ten);
    assert!(
        r.looks == 1 && !place.exists(),
        "without --remember the reader looks, and writes no file"
    );
    fs::remove_dir_all(&dir).unwrap();
}

// --- tests/strip_fallback_test.py and strip_fallback_missing_test.py: the slow fall-back ---

/// `turns` images from the fall-back with `count` displays, the row on display `shown`
/// (counted from 1), gone after `gone_after` captures; display `missing` writes no file.
/// The Watcher's events and the display each capture asked for (None: all of them).
fn fallback(
    count: usize,
    shown: usize,
    turns: usize,
    gone_after: Option<usize>,
    missing: Option<usize>,
) -> (Vec<Value>, Vec<Option<usize>>) {
    let asked = Rc::new(RefCell::new(vec![]));
    let a = asked.clone();
    let mut frames = Screencapture::new(Box::new(move |command: &[String]| {
        assert_eq!(command[0], "screencapture");
        let one = command
            .iter()
            .position(|w| w == "-D")
            .map(|i| command[i + 1].parse::<usize>().unwrap());
        a.borrow_mut().push(one);
        let n = a.borrow().len();
        let paths = command.iter().filter(|w| w.ends_with(".bmp"));
        let numbers: Vec<usize> = one.map_or((1..=count).collect(), |one| vec![one]);
        let there = gone_after.is_none_or(|g| n <= g);
        for (number, path) in numbers.into_iter().zip(paths) {
            if Some(number) != missing {
                fs::write(path, display_bmp(n as u32, number == shown && there)).unwrap();
            }
        }
        Ok(())
    }));
    let (mut watcher, mut events) = (Watcher::default(), vec![]);
    for turn in 0..turns {
        let now = turn as f64 * 0.3;
        events.extend(match frames.turn(&mut |_| {}).unwrap() {
            Some(frame) => watcher.feed(&frame, now),
            None => watcher.idle(now),
        });
    }
    let asked = asked.borrow().clone();
    (events, asked)
}

#[test]
fn the_slow_fall_back_follows_the_display_that_shows_the_row() {
    let (events, asked) = fallback(3, 2, 6, None, None);
    assert_eq!(
        kinds(&events),
        ["state"; 6],
        "the row on the second of three displays: six images give six states, and no 'no row' for the other displays"
    );
    assert!(
        asked[0].is_none() && asked.len() > 1 && asked[1..].iter().all(|a| *a == Some(2)),
        "after the first find only the display that shows the row is captured (asked for {asked:?})"
    );
    let (events, asked) = fallback(3, 3, 6, Some(3), None);
    assert!(
        asked[4..].contains(&None),
        "when the row leaves that display, every display is captured again (asked for {asked:?})"
    );
    assert!(
        kinds(&events).contains(&"relocate".into()),
        "... and the reader is told that the row is gone"
    );
}

#[test]
fn the_slow_fall_back_keeps_a_displays_number() {
    let (events, asked) = fallback(2, 2, 6, None, Some(1));
    assert!(
        kinds(&events) == ["state"; 6]
            && asked == [None, Some(2), Some(2), Some(2), Some(2), Some(2)],
        "no file for display 1, the row on display 2: display 2 is the one captured from then on (asked for {asked:?})"
    );
}

// --- review round 1 of #198: the fall-back's own failures ---

#[test]
fn a_screencapture_that_does_not_end_or_start() {
    let folders = Rc::new(RefCell::new(vec![]));
    let f = folders.clone();
    let mut frames = Screencapture::new(Box::new(move |command: &[String]| {
        let first = PathBuf::from(command.iter().find(|a| a.ends_with(".bmp")).unwrap());
        let folder = first.parent().unwrap().to_path_buf();
        use std::os::unix::fs::PermissionsExt;
        let mode = fs::metadata(&folder).unwrap().permissions().mode() & 0o777;
        f.borrow_mut().push((folder, mode));
        fs::write(&first, b"BM\x36").unwrap(); // a file cut short by the limit
        Err(Unrun::Late)
    }));
    let got = frames.turn(&mut |_| {});
    let (folder, mode) = folders.borrow()[0].clone();
    assert!(
        matches!(got, Err(Unrun::Late)) && !folder.exists(),
        "a screencapture that did not end in its limit is reported, and its files are not read but deleted ({got:?})"
    );
    assert_eq!(
        mode, 0o700,
        "the screenshots' folder is its owner's only (0700, as Python's mkdtemp)"
    );
    let mut frames = Screencapture::new(Box::new(|_: &[String]| {
        Err(Unrun::Start(
            "screencapture could not be started: not found".into(),
        ))
    }));
    assert!(
        matches!(frames.turn(&mut |_| {}), Err(Unrun::Start(_))),
        "a screencapture that cannot be started is reported, not taken for an empty screen"
    );
}

#[test]
fn a_turn_of_the_fall_back_that_failed_is_said_and_counted_as_a_miss() {
    let (clock, out, err) = (Rc::new(Cell::new(0.0)), Buf::default(), Buf::default());
    let mut w = world(&clock, &out, &err);
    w.capture_tool = Box::new(|_| Err("no tool".into()));
    w.sleep = sleep_until(&clock, 1.0);
    w.screencapture = Box::new(|_| Err(Halt::Failed("screencapture gave no image in 15 s".into())));
    follow(&args(&["--json"]), &mut w).unwrap();
    assert!(
        err.text().contains("screencapture gave no image in 15 s")
            && whys(&out.events()) == ["looking for the row", "no row on any display"],
        "a turn of the fall-back that failed is said, and counted as a turn with no row"
    );
}

// --- tests/strip_record_test.py, through the command line ---

/// A capture of the row, 2560 x 4, as tests/strip_record_test.py makes one.
fn shot(seq: u32) -> Bitmap {
    bitmap(&capture(4711, 4, LEVELS, &frame(seq), None, WIDE), WIDE)
}

fn lines(path: &Path) -> Vec<Value> {
    fs::read_to_string(path)
        .unwrap()
        .lines()
        .map(|l| serde_json::from_str(l).unwrap())
        .collect()
}

fn hex(data: &[u8]) -> String {
    data.iter().map(|b| format!("{b:02x}")).collect()
}

/// `watch <argv>` with the real look: the capture tool lists one display, 2560 x 4, and its
/// frames are given here: two looks find nothing, then the row.
fn watch_record(argv: &[&str]) {
    let (clock, out, err) = (Rc::new(Cell::new(5.0)), Buf::default(), Buf::default());
    let mut w = world(&clock, &out, &err);
    w.sleep = Box::new(|_| Ok(()));
    let c = clock.clone();
    let mut looks = vec![blank(), blank(), shot(1), shot(1)].into_iter();
    w.locate = Box::new(move |tool, note| {
        let c = c.clone();
        let mut one_frame = |_: &[String]| {
            c.set(c.get() + 0.1);
            Ok(looks.next())
        };
        look(
            tool,
            Colour::Srgb,
            &[(0, WIDE as i64, 4)],
            &mut one_frame,
            note,
        )
        .map_err(Halt::Failed)
    });
    let c = clock.clone();
    w.stream = Box::new(move |_, _| {
        let c = c.clone();
        lazily(move |n| {
            Some(if n < 2 {
                c.set(c.get() + 0.1);
                Ok(Some(shot(2 + n as u32)))
            } else {
                Err(Halt::Stop)
            })
        })
    });
    follow(&args(argv), &mut w).unwrap();
}

/// The bitmap as a 32-bit BMP file, as screencapture writes one.
fn image_bmp(image: &Bitmap) -> Vec<u8> {
    let (w, h) = (image.width, image.height);
    let mut rows = vec![];
    for y in (0..h).rev() {
        for x in 0..w {
            let [r, g, b] = image.rgb(x as f64, y as f64).unwrap();
            rows.extend([b, g, r, 255]);
        }
    }
    let mut out = b"BM".to_vec();
    for v in [54 + rows.len() as u32, 0, 54] {
        out.extend(v.to_le_bytes());
    }
    out.extend(40u32.to_le_bytes());
    out.extend((w as i32).to_le_bytes());
    out.extend((h as i32).to_le_bytes());
    out.extend(1u16.to_le_bytes());
    out.extend(32u16.to_le_bytes());
    for v in [0, rows.len() as u32, 2835, 2835, 0, 0] {
        out.extend(v.to_le_bytes());
    }
    out.extend(rows);
    out
}

#[test]
fn watch_with_a_record() {
    let dir = folder("record");
    let played = dir.join("watch.jsonl");
    watch_record(&["--json", "--record", &played.to_string_lossy()]);
    let mut got = lines(&played);
    // the first capture's anchor (docs/specs/398.md): the clock's Unix time, so only its presence
    assert!(
        got[1]["at"].is_f64(),
        "the first capture line has its anchor `at` ({})",
        got[1]
    );
    got[1].as_object_mut().unwrap().remove("at");
    let palette: Vec<Value> = (0..64)
        .map(|i| json!([85 * (i / 16), 85 * (i / 4 % 4), 85 * (i % 4)]))
        .collect();
    let want = [
        json!({"t": 0.0, "why": "no row"}),
        json!({"t": 0.1, "why": "no row"}),
        json!({"t": 0.2, "frame": hex(&frame(1)), "depth": 4, "levels": [76, 100, null, null], "palette": palette}),
        json!({"t": 0.3, "frame": hex(&frame(2))}),
        json!({"t": 0.4, "frame": hex(&frame(3))}),
    ];
    let header: Vec<&String> = got[0].as_object().unwrap().keys().collect();
    assert!(
        got.len() == 6 && header == ["colour", "record", "started"] && got[1..] == want,
        "watch --record FILE writes a header, every capture of the search, then each capture of the stream ({got:?})"
    );
    let before: Vec<_> = fs::read_dir(&dir)
        .unwrap()
        .map(|e| e.unwrap().path())
        .collect();
    watch_record(&["--json"]);
    let after: Vec<_> = fs::read_dir(&dir)
        .unwrap()
        .map(|e| e.unwrap().path())
        .collect();
    assert_eq!(before, after, "watch without --record writes no file");

    // the slow fall-back (no capture tool): every display's image is recorded once
    let slow = dir.join("slow.jsonl");
    let (clock, out, err) = (Rc::new(Cell::new(9.0)), Buf::default(), Buf::default());
    let mut w = world(&clock, &out, &err);
    w.capture_tool = Box::new(|_| Err("no swiftc".into()));
    // two displays, then only the one with the row
    let mut shots = vec![vec![blank(), shot(1)], vec![shot(2)]].into_iter();
    let mut frames = Screencapture::new(Box::new(move |command: &[String]| {
        let images = shots.next().unwrap_or_default();
        for (path, image) in command.iter().filter(|a| a.ends_with(".bmp")).zip(images) {
            fs::write(path, image_bmp(&image)).unwrap();
        }
        Ok(())
    }));
    w.screencapture =
        Box::new(move |note| frames.turn(note).map_err(|e| Halt::Fatal(format!("{e:?}"))));
    let c = clock.clone();
    w.sleep = Box::new(move |_| {
        c.set(c.get() + 0.1);
        if c.get() > 9.15 {
            Err(Halt::Stop)
        } else {
            Ok(())
        }
    });
    follow(
        &args(&["--json", "--record", &slow.to_string_lossy()]),
        &mut w,
    )
    .unwrap();
    let got = lines(&slow)[1..].to_vec();
    let keys: Vec<Vec<&String>> = got
        .iter()
        .map(|l| l.as_object().unwrap().keys().collect())
        .collect();
    assert!(
        keys == [
            vec!["at", "t", "why"], // the first capture has the run's anchor (docs/specs/398.md)
            vec!["depth", "frame", "levels", "palette", "t"],
            vec!["frame", "t"]
        ] && got[0]["why"] == "no row"
            && got[1]["frame"] == hex(&frame(1))
            && got[2]["frame"] == hex(&frame(2)),
        "the slow fall-back records the image of a display without the row, then the one with it, once each ({got:?})"
    );
    fs::remove_dir_all(&dir).unwrap();
}

/// Stderr that takes no line about the request for fewer bits (a full disk).
struct Refusing(Buf);

impl Write for Refusing {
    fn write(&mut self, data: &[u8]) -> io::Result<usize> {
        if String::from_utf8_lossy(data).contains("the strip of session") {
            return Err(io::Error::other("no space left"));
        }
        self.0.write(data)
    }
    fn flush(&mut self) -> io::Result<()> {
        Ok(())
    }
}

/// A request for fewer bits that fails, then is written a minute later, both with a stderr that cannot be
/// written: the reader reads on after each (review of #854).
#[test]
fn the_request_for_fewer_bits_never_stops_the_reader() {
    let addons = folder("ask-again");
    let slot = addons.join("HelloLink_S001");
    let (lock, inbox) = (slot.join(".lock"), slot.join("Inbox.lua"));
    fs::create_dir_all(&lock).unwrap(); // a folder: the lock cannot be opened
    fs::write(
        &inbox,
        hellolink::slots::inbox_file(0, "", 1, None, None, 0),
    )
    .unwrap();
    let (clock, out, err) = (Rc::new(Cell::new(1000.0)), Buf::default(), Buf::default());
    let mut w = world(&clock, &out, &err);
    w.err = Box::new(Refusing(err.clone()));
    w.locate = Box::new(|_, _| Ok(Ok(found(1, &display(1, true)))));
    let (c, i, n) = (clock.clone(), inbox.clone(), Rc::new(Cell::new(0u32)));
    w.stream = Box::new(move |_, _| {
        let (c, i, n, lock) = (c.clone(), i.clone(), n.clone(), lock.clone());
        lazily(move |_| {
            n.set(n.get() + 1);
            c.set(c.get() + 1.0);
            if n.get() == 30 {
                assert!(lock.is_dir(), "the first request failed");
                fs::remove_dir(&lock).unwrap(); // the next request can be written
            }
            let asked = fs::read_to_string(&i).unwrap().contains("strip = {");
            assert!(!asked || c.get() > 1060.0, "asked again before a minute");
            if n.get() > 200 {
                return Some(Err(Halt::Stop));
            }
            let bend: Option<fn([u8; 3]) -> [u8; 3]> = if asked { None } else { Some(crush) };
            Some(Ok(Some(crate::common::shot(Shot {
                seq: n.get(),
                bend,
                ..Shot::default()
            }))))
        })
    });
    let dir = addons.to_string_lossy().into_owned();
    follow(&args(&["--json", "--display", "--addons", &dir]), &mut w).unwrap();
    assert!(
        fs::read_to_string(&inbox)
            .unwrap()
            .contains("strip = { session = 4711, depth = 2 }"),
        "the second request is in the slot"
    );
    assert!(
        out.events()
            .iter()
            .any(|e| e["kind"] == "state" && e["seq"] == 200),
        "the reader reads on after it"
    );
}

// --- the flags of step 2c ---

#[test]
fn the_flags_of_step_2c() {
    let given = args(&["--serve", "8765", "--addons", "/tmp/AddOns"]);
    assert_eq!(given.serve, Some(8765));
    assert_eq!(given.addons, Some(PathBuf::from("/tmp/AddOns")));
    for bad in ["x", "-1", "65536"] {
        let got = parse_watch(&["--serve".to_string(), bad.to_string()]);
        assert!(
            got.is_err_and(|e| e.contains("argument --serve")),
            "--serve {bad}: refused before anything is done"
        );
    }
}

// --- docs/specs/232.md, part C: the capture stream in the display's colour space ---

#[test]
fn the_colour_reaches_every_capture_and_the_record() {
    let words = |w: &[&str]| -> Vec<String> { w.iter().map(|s| s.to_string()).collect() };
    let refused = parse_watch(&words(&["--colour", "p3"]));
    assert!(
        refused.is_err_and(|e| e.contains("argument --colour")),
        "--colour p3: refused before anything is done"
    );
    // the look's captures: `--colour display` before the command; sRGB adds nothing, so a
    // tool given with --capture that has no --colour still runs
    for (colour, extra) in [
        (Colour::Srgb, vec![]),
        (Colour::Display, vec!["--colour", "display"]),
    ] {
        let mut commands = vec![];
        let mut one_frame = |c: &[String]| {
            commands.push(c.to_vec());
            Ok(None)
        };
        let _ = look(
            Path::new("tool"),
            colour,
            &[(0, 2560, 4)],
            &mut one_frame,
            &mut |_| {},
        );
        let mut want = vec!["tool"];
        want.extend(&extra);
        want.extend(["stream", "0", "0", "0", "2560", "64", "30", "1"]);
        assert_eq!(
            commands[0],
            words(&want),
            "the look's capture in {colour:?}"
        );
    }
    // the stream's command and the record's header
    for (n, (argv, extra, name)) in [
        (vec![], vec![], "srgb"),
        (
            vec!["--colour", "display"],
            vec!["--colour", "display"],
            "display",
        ),
        (vec!["--colour=srgb"], vec![], "srgb"),
    ]
    .into_iter()
    .enumerate()
    {
        let record = folder(&format!("colour-{n}")).join("record.jsonl");
        let (clock, out, err) = (Rc::new(Cell::new(0.0)), Buf::default(), Buf::default());
        let mut w = world(&clock, &out, &err);
        let image = display(1, true);
        w.locate = Box::new(move |_, _| Ok(Ok(found(1, &image))));
        let streams = Rc::new(RefCell::new(vec![]));
        let s = streams.clone();
        w.stream = Box::new(move |command, _| {
            s.borrow_mut().push(command.to_vec());
            Box::new(NoProcess(std::iter::once(Err(Halt::Stop))))
        });
        let path = record.to_string_lossy().into_owned();
        let mut argv = argv;
        argv.extend(["--json", "--record", &path]);
        follow(&args(&argv), &mut w).unwrap();
        let mut want = extra;
        want.push("stream");
        assert_eq!(
            streams.borrow()[0][1..=want.len()],
            words(&want),
            "{argv:?}: the stream's command"
        );
        assert_eq!(
            lines(&record)[0]["colour"],
            name,
            "{argv:?}: the record's first line names the colour space"
        );
    }
}

/// `watch --record RECORD` of three good frames, after a search that notes two captures when `notes`; `before` runs
/// at the search. The seqs of the states, and stderr.
fn record_to(record: &Path, notes: bool, before: impl FnOnce() + 'static) -> (Vec<Value>, String) {
    let (clock, out, err) = (Rc::new(Cell::new(0.0)), Buf::default(), Buf::default());
    let mut w = world(&clock, &out, &err);
    let mut before = Some(before);
    w.locate = Box::new(move |_, note| {
        if let Some(before) = before.take() {
            before();
        }
        if notes {
            note(None);
            note(None);
        }
        Ok(Ok(found(1, &display(1, true))))
    });
    let c = clock.clone();
    w.stream = Box::new(move |_, _| {
        let c = c.clone();
        lazily(move |n| {
            c.set(c.get() + 0.1);
            Some(match u32::try_from(n) {
                Ok(n) if n < 3 => Ok(Some(display(n + 1, true))),
                _ => Err(Halt::Stop),
            })
        })
    });
    let got = follow(
        &args(&["--json", "--record", &record.to_string_lossy()]),
        &mut w,
    );
    assert_eq!(got, Ok(()), "the record never ends the watch");
    let seqs = out.events().into_iter().map(|e| e["seq"].clone());
    (seqs.filter(|s| !s.is_null()).collect(), err.text())
}

#[test]
fn a_record_that_cannot_be_written_does_not_stop_watch() {
    let dir = folder("record-fails");
    for (name, notes) in [("search", true), ("stream", false)] {
        // a pipe whose other end closes after the header: each later write fails
        let pipe = dir.join(name);
        let made = std::process::Command::new("mkfifo").arg(&pipe).status();
        assert!(made.unwrap().success());
        let end = pipe.clone();
        let header = std::thread::spawn(move || {
            let mut line = String::new();
            io::BufRead::read_line(
                &mut io::BufReader::new(fs::File::open(end).unwrap()),
                &mut line,
            )
            .unwrap();
            line
        });
        let other = pipe.clone();
        let (seqs, err) = record_to(&pipe, notes, move || {
            assert!(header.join().unwrap().contains("\"record\""));
            // closed in every process: one that another test starts holds a copy until its exec
            let flags = rustix::fs::OFlags::WRONLY | rustix::fs::OFlags::NONBLOCK;
            let end = std::time::Instant::now() + std::time::Duration::from_secs(5);
            while rustix::fs::open(&other, flags, rustix::fs::Mode::empty()).is_ok() {
                assert!(
                    std::time::Instant::now() < end,
                    "the pipe's other end stays open"
                );
                std::thread::sleep(std::time::Duration::from_millis(5));
            }
        });
        assert_eq!(seqs, [1, 2, 3], "{name}: the reader reads on");
        assert_eq!(
            err.matches("the record cannot be written").count(),
            1,
            "{name}: said once ({err})"
        );
    }
    // a folder: it cannot be opened
    let (seqs, err) = record_to(&dir, true, || {});
    assert_eq!(seqs, [1, 2, 3], "the reader starts with no record");
    assert_eq!(
        err.matches("the record cannot be written").count(),
        1,
        "said once ({err})"
    );
}

/// An output that takes nothing, as a full disk.
struct Full;

impl Write for Full {
    fn write(&mut self, _: &[u8]) -> io::Result<usize> {
        Err(io::Error::other("no space left"))
    }
    fn flush(&mut self) -> io::Result<()> {
        Err(io::Error::other("no space left"))
    }
}

#[test]
fn a_note_that_cannot_be_written_does_not_stop_watch_and_an_event_does() {
    let run = |full_out: bool| {
        let (clock, out, err) = (Rc::new(Cell::new(0.0)), Buf::default(), Buf::default());
        let mut w = world(&clock, &out, &err);
        match full_out {
            true => w.out = Box::new(Full),
            false => w.err = Box::new(Full),
        }
        w.capture_tool = Box::new(|_| Err("no tool".into())); // said on stderr
        w.sleep = sleep_until(&clock, 5.0);
        let mut seq = 0;
        w.screencapture = Box::new(move |_| {
            seq += 1;
            Ok(Some(display(seq, true)))
        });
        let got = follow(&args(&["--json"]), &mut w);
        (got, kinds(&out.events()))
    };
    let (got, kinds) = run(false);
    assert_eq!(got, Ok(()), "stderr is full: the reader reads on");
    assert!(kinds.iter().filter(|k| *k == "state").count() > 10);
    let (got, _) = run(true);
    assert!(got.is_err(), "stdout is full: the watch ends");
}

#[test]
fn the_slow_fall_back_tries_the_capture_tool_again() {
    let (clock, out, err) = (Rc::new(Cell::new(0.0)), Buf::default(), Buf::default());
    let mut w = world(&clock, &out, &err);
    w.sleep = sleep_until(&clock, 9000.0);
    let did = Rc::new(RefCell::new(vec![]));
    let (c, d) = (clock.clone(), did.clone());
    let mut tries = 0;
    w.capture_tool = Box::new(move |_| {
        d.borrow_mut().push(("build", c.get()));
        c.set(c.get() + 300.0); // a build cut at its limit
        tries += 1;
        match tries {
            3 => Ok(PathBuf::from("tool")),
            _ => Err("swiftc took more than 300 s".into()),
        }
    });
    let (c, d) = (clock.clone(), did.clone());
    w.game = Box::new(move || {
        d.borrow_mut().push(("game", c.get()));
        Ok(Some(1))
    });
    let (c, d) = (clock.clone(), did.clone());
    w.screencapture = Box::new(move |_| {
        d.borrow_mut().push(("shot", c.get()));
        c.set(c.get() + 0.8);
        Ok(None)
    });
    w.locate = Box::new(|_, _| Ok(Ok(found(1, &display(1, true)))));
    let d = did.clone();
    w.stream = Box::new(move |_, _| {
        d.borrow_mut().push(("stream", 0.0));
        lazily(|n| {
            Some(match n {
                0 => Ok(Some(display(1, true))),
                _ => Err(Halt::Stop),
            })
        })
    });
    follow(&args(&["--json"]), &mut w).unwrap();
    let did = did.borrow();
    let builds: Vec<f64> = did
        .iter()
        .filter(|(what, _)| *what == "build")
        .map(|(_, at)| *at)
        .collect();
    assert_eq!(builds.len(), 3, "tried until it is there ({builds:?})");
    assert!(
        builds
            .windows(2)
            .all(|b| (2100.0..2102.0).contains(&(b[1] - b[0]))),
        "half an hour after the end of the last try ({builds:?})"
    );
    let last = did.iter().rposition(|(what, _)| *what == "build").unwrap();
    assert!(
        did[last..].iter().any(|(what, _)| *what == "stream")
            && did[last..].iter().all(|(what, _)| *what != "shot"),
        "then the stream, and no screenshot"
    );
    assert!(
        did.windows(2)
            .all(|two| two[1].0 != "shot" || two[0].0 == "game"),
        "a game check right before each screenshot, after a build too"
    );
    assert!(kinds(&out.events()).contains(&"state".into()));
}

#[test]
fn a_row_lost_again_within_a_minute_says_waiting_again() {
    let rig = Rig::new();
    find_run(
        &rig,
        &["--json"],
        |t| (!(2.0..8.0).contains(&t) && !(20.0..30.0).contains(&t)).then_some(0),
        34.0,
        |_, _, _| {},
    );
    let told = rig.told.borrow();
    let at: Vec<f64> = told
        .iter()
        .filter(|(_, e)| e["why"] == "no row in the game's window yet")
        .map(|(at, _)| *at)
        .collect();
    assert!(
        at.len() == 2 && (2.0..8.0).contains(&at[0]) && (20.0..30.0).contains(&at[1]),
        "`waiting` once for each loss: the row was found between them ({at:?})"
    );
}

// review of #292: the hour of `--colour display` must be the stream's. With no capture tool,
// `watch --colour display` stops with an error; it never takes screenshots in its place.
#[test]
fn colour_display_with_no_stream_stops_and_takes_no_screenshot() {
    let (clock, out, err) = (Rc::new(Cell::new(1000.0)), Buf::default(), Buf::default());
    let mut w = world(&clock, &out, &err);
    w.capture_tool = Box::new(|_| Err("no swiftc".into()));
    let shots = Rc::new(Cell::new(0));
    let s = shots.clone();
    w.screencapture = Box::new(move |_| {
        s.set(s.get() + 1);
        Err(Halt::Stop)
    });
    let got = follow(&args(&["--colour", "display"]), &mut w);
    assert!(
        got.as_ref()
            .is_err_and(|e| e.contains("--colour display") && e.contains("no swiftc")),
        "{got:?}"
    );
    assert_eq!(shots.get(), 0, "no screenshot in place of the stream");
}

// review of #299: a place remembered by a reader of before the lanes is 3 lines high; started on
// it, the stream would miss lanes 3 and 4. The stream takes at least 6 lines.
#[test]
fn a_remembered_place_of_three_lines_streams_six() {
    let dir = folder("remembered-lines");
    let place = dir.join("place.json");
    fs::write(
        &place,
        r#"{"display": 1, "left": 0, "top": 0, "width": 2560, "lines": 3}"#,
    )
    .unwrap();
    let r = start(Some(&place), StreamOf::Ten);
    assert!(
        r.looks == 0 && r.streams.len() == 1 && r.streams[0][6] == "6",
        "the stream starts on the remembered place, 6 lines high: {:?}",
        r.streams
    );
}

// --- #348: no picture of any display or window while the game is not running (the owner,
// 24 Nov 2026: "if game is not on don't bother to read the screen. it's privacy issue") ---

/// Each capture the reader asks for, with the clock's time; a capture ends the watch, as in `world`.
type Asked = Rc<RefCell<Vec<(&'static str, f64)>>>;

fn counted(clock: &Clock, out: &Buf, err: &Buf, asked: &Asked) -> World {
    let mut w = world(clock, out, err);
    let (a, c) = (asked.clone(), clock.clone());
    w.locate = Box::new(move |_, _| {
        a.borrow_mut().push(("look", c.get()));
        Err(Halt::Stop)
    });
    let (a, c) = (asked.clone(), clock.clone());
    w.stream = Box::new(move |_, _| {
        a.borrow_mut().push(("stream", c.get()));
        Box::new(NoProcess(std::iter::once(Err(Halt::Stop))))
    });
    let (a, c) = (asked.clone(), clock.clone());
    w.screencapture = Box::new(move |_| {
        a.borrow_mut().push(("screencapture", c.get()));
        Err(Halt::Stop)
    });
    w
}

#[test]
fn no_picture_while_the_game_is_not_running() {
    let cases: [(Result<Option<u32>, String>, &str); 2] = [
        (Ok(None), "the game is not running"),
        (
            Err("pgrep: gone".into()),
            "the game is not running (its process could not be checked: pgrep: gone)",
        ),
    ];
    for (answer, why) in cases {
        let (clock, out, err) = (Rc::new(Cell::new(1000.0)), Buf::default(), Buf::default());
        let asked = Asked::default();
        let mut w = counted(&clock, &out, &err, &asked);
        w.sleep = sleep_until(&clock, 1150.0);
        let checks = Rc::new(Cell::new(0));
        let n = checks.clone();
        w.game = Box::new(move || {
            n.set(n.get() + 1);
            answer.clone()
        });
        follow(&args(&["--json"]), &mut w).unwrap();
        assert!(
            asked.borrow().is_empty(),
            "no game ({why}): no look, no stream, no screencapture (asked {:?})",
            asked.borrow()
        );
        assert_eq!(
            whys(&out.events()),
            ["looking for the row", why, why, why],
            "no game: `waiting` says why, again once a minute"
        );
        assert!(
            (70..=80).contains(&checks.get()),
            "no game: the process is looked at again every 2 s ({} checks in 150 s)",
            checks.get()
        );
    }
}

#[test]
fn a_remembered_place_waits_for_the_game() {
    let dir = folder("remembered-waits-for-the-game");
    let place = dir.join("place.json");
    fs::write(
        &place,
        r#"{"display": 1, "left": 0, "top": 0, "width": 100, "lines": 4}"#,
    )
    .unwrap();
    let (clock, out, err) = (Rc::new(Cell::new(1000.0)), Buf::default(), Buf::default());
    let asked = Asked::default();
    let mut w = counted(&clock, &out, &err, &asked);
    let c = clock.clone();
    w.game = Box::new(move || Ok((c.get() >= 1010.0).then_some(1)));
    let mut a = args(&["--json", "--display"]);
    a.remember = Some(place);
    follow(&a, &mut w).unwrap();
    let asked = asked.borrow();
    assert!(
        asked.len() == 1 && asked[0].0 == "stream" && asked[0].1 >= 1010.0,
        "the remembered place is streamed only once the game runs (asked {asked:?})"
    );
}

#[test]
fn a_stream_is_left_when_the_game_quits() {
    let (clock, out, err) = (Rc::new(Cell::new(1000.0)), Buf::default(), Buf::default());
    let asked = Asked::default();
    let mut w = counted(&clock, &out, &err, &asked);
    w.sleep = sleep_until(&clock, 1030.0);
    let c = clock.clone();
    w.game = Box::new(move || Ok((c.get() < 1010.0).then_some(1)));
    let (a, c) = (asked.clone(), clock.clone());
    w.locate = Box::new(move |_, _| {
        a.borrow_mut().push(("look", c.get()));
        Ok(Ok(found(1, &display(1, true))))
    });
    let (a, c) = (asked.clone(), clock.clone());
    let frames = Rc::new(RefCell::new(Vec::<f64>::new()));
    let f = frames.clone();
    w.stream = Box::new(move |_, _| {
        a.borrow_mut().push(("stream", c.get()));
        let (c, f) = (c.clone(), f.clone());
        // a frame each 0.1 s until 1030 s: a limit, so that a reader that never leaves the
        // stream fails the check below and does not hang (LESSONS: a limit on every wait)
        lazily(move |n| {
            if c.get() > 1030.0 {
                return Some(Err(Halt::Stop));
            }
            c.set(c.get() + 0.1);
            f.borrow_mut().push(c.get());
            Some(Ok(Some(display(n as u32 + 2, true))))
        })
    });
    follow(&args(&["--json"]), &mut w).unwrap();
    let asked = asked.borrow();
    assert_eq!(
        asked.iter().map(|(what, _)| *what).collect::<Vec<_>>(),
        ["look", "stream"],
        "one look and one stream while the game runs; none after it quits (asked {asked:?})"
    );
    let last = *frames.borrow().last().unwrap();
    assert!(
        last < 1012.0 + 0.15,
        "the stream is left within 2 s of the game's end (its last frame at {last})"
    );
    assert!(
        whys(&out.events()).contains(&"the game is not running".to_string()),
        "after the stream, `waiting` says the game is not running"
    );
}

#[test]
fn the_slow_fall_back_takes_no_screencapture_without_the_game() {
    let (clock, out, err) = (Rc::new(Cell::new(1000.0)), Buf::default(), Buf::default());
    let asked = Asked::default();
    let mut w = counted(&clock, &out, &err, &asked);
    w.capture_tool = Box::new(|_| Err("no tool".into()));
    w.sleep = sleep_until(&clock, 1150.0);
    w.game = Box::new(|| Ok(None));
    follow(&args(&["--json"]), &mut w).unwrap();
    assert!(
        asked.borrow().is_empty(),
        "the fall-back with no game: no screencapture (asked {:?})",
        asked.borrow()
    );
    assert!(
        whys(&out.events()).contains(&"the game is not running".to_string()),
        "the fall-back with no game: `waiting` says the game is not running"
    );
}

#[test]
fn a_row_found_as_the_game_ends_is_not_streamed() {
    // review of #349, round 2: the search found the row; the game ended meanwhile
    let (clock, out, err) = (Rc::new(Cell::new(1000.0)), Buf::default(), Buf::default());
    let asked = Asked::default();
    let mut w = counted(&clock, &out, &err, &asked);
    w.sleep = sleep_until(&clock, 1020.0);
    let (a, c) = (asked.clone(), clock.clone());
    w.locate = Box::new(move |_, _| {
        a.borrow_mut().push(("look", c.get()));
        Ok(Ok(found(1, &display(1, true))))
    });
    let checks = Rc::new(Cell::new(0));
    let n = checks.clone();
    w.game = Box::new(move || {
        n.set(n.get() + 1);
        Ok((n.get() == 1).then_some(1)) // runs at the search, then ends
    });
    follow(&args(&["--json"]), &mut w).unwrap();
    let asked = asked.borrow();
    assert_eq!(
        asked.iter().map(|(what, _)| *what).collect::<Vec<_>>(),
        ["look"],
        "the row found is not streamed once the game has ended (asked {asked:?})"
    );
}

// --- #409: frames of the game's window from the strip's own stream (docs/specs/409.md) ---

/// The clock of a #409 run, shared by the World and the order (section 11: `Orders` takes the
/// fake World's clock).
type Shared = Arc<Mutex<f64>>;

/// What the fake capture tools of a run saw and said (#409).
#[derive(Default)]
struct Tape {
    /// Each tool's command, without its `--pid N`.
    commands: Vec<Vec<String>>,
    /// Each command's `--pid N` (None: it has none).
    pids: Vec<Option<u32>>,
    /// Each tool's control lines.
    lines: Vec<Vec<String>>,
    /// Each tool's stderr lines not yet taken.
    replies: Vec<Vec<String>>,
    /// The tools answer as a tool that saves: `shots` gives ready, `shots go` on, `shots off` off.
    answer: bool,
    /// ... but never `shots: off` (a tool that does not confirm its stop).
    deaf_to_off: bool,
    /// Tries of the reap after a tool's close that fail before one succeeds (0: reaped at once).
    unreaped: usize,
    /// The next control lines that the tool refuses (its queue is full).
    refuse: usize,
    /// The clock when each tool's control line was taken.
    sent_at: Vec<Vec<f64>>,
    /// The exit code of a tool that ended by itself.
    exit: Option<i32>,
    /// Each tool's end, in order: `eof N` when its input was to end first, `close N` at its close.
    shut: Vec<String>,
    /// Each tool's band (x, y, w, h): its command's, then each `band` line it took (#651).
    bands: Vec<[i64; 4]>,
    /// `band` lines that the tools refuse, each once (#651).
    refuse_band: Vec<String>,
    /// The clock at each tool's start (#651).
    starts: Vec<f64>,
    /// Frames of a new band that come before its `band: on` (0: the answer comes at once, #651).
    ack_after: usize,
    /// The `band: on` answers not said yet: the tool, the frames still to come before it, the line.
    acks: Vec<(usize, usize, String)>,
    /// The clock when each `band: on` was said (#651).
    acked_at: Vec<f64>,
    /// Frames of the old band after a `band` line, before the new band is in use and answered
    /// (0: from the next frame; review of #669: a slow switch).
    switch_after: usize,
    /// The switches not made yet: the tool, the frames still to come before it, the band.
    switches: Vec<(usize, usize, [i64; 4])>,
    /// The tools do not know the `band` line: `control: not understood: <line>` (#651).
    no_band: bool,
    /// Lines that a tool prints right after its `shots: off`, in the same batch (#651).
    off_tail: Vec<String>,
}

type Taped = Rc<RefCell<Tape>>;

/// A tool's n-th item.
type Item = Option<Result<Option<Bitmap>, Halt>>;
type Steps = Rc<RefCell<Box<dyn FnMut(usize, usize) -> Item>>>;

/// A fake capture tool: `step(tool, n)` gives its n-th item; its control lines go on the tape.
struct Fake {
    tape: Taped,
    clock: Shared,
    tool: usize,
    n: usize,
    step: Steps,
}

impl Iterator for Fake {
    type Item = Result<Option<Bitmap>, Halt>;
    fn next(&mut self) -> Item {
        self.n += 1;
        let item = (self.step.borrow_mut())(self.tool, self.n - 1);
        // a late `band: on` (#651): said after `ack_after` frames of the new band
        let mut t = self.tape.borrow_mut();
        let at = *self.clock.lock().unwrap();
        let mut due = vec![];
        for (tool, left, line) in t.acks.iter_mut() {
            if *tool == self.tool {
                *left = left.saturating_sub(1);
                if *left == 0 {
                    due.push(line.clone());
                }
            }
        }
        t.acks
            .retain(|(tool, left, _)| *tool != self.tool || *left > 0);
        for line in due {
            t.replies[self.tool].push(line);
            t.acked_at.push(at);
        }
        // a slow switch (review of #669): the new band after `switch_after` frames of the old
        // one, and its answer with it; an item with no frame counts for nothing
        let frame = matches!(item, Some(Ok(Some(_))));
        let mut made = vec![];
        for (tool, left, band) in t.switches.iter_mut() {
            if *tool == self.tool && frame {
                *left = left.saturating_sub(1);
                if *left == 0 {
                    made.push(*band);
                }
            }
        }
        t.switches
            .retain(|(tool, left, _)| *tool != self.tool || *left > 0);
        for [x, y, w, h] in made {
            t.bands[self.tool] = [x, y, w, h];
            t.replies[self.tool].push(format!("band: on {x} {y} {w} {h}"));
            t.acked_at.push(at);
        }
        item
    }
}

impl Capture for Fake {
    fn close(self: Box<Self>) -> Result<(), Halt> {
        Ok(())
    }
    fn close_reaped(self: Box<Self>) -> Closed {
        let left = {
            let mut t = self.tape.borrow_mut();
            t.shut.push(format!("close {}", self.tool));
            std::mem::take(&mut t.replies[self.tool])
        };
        if self.tape.borrow().unreaped == 0 {
            return (Ok(()), None, left);
        }
        let tape = self.tape.clone();
        let reap: Reap = Box::new(move || {
            let mut t = tape.borrow_mut();
            t.unreaped -= 1;
            t.unreaped == 0
        });
        (Ok(()), Some(reap), left)
    }
    fn eof_first(&mut self) {
        let tool = self.tool;
        self.tape.borrow_mut().shut.push(format!("eof {tool}"));
    }
    fn control(&mut self, line: &str) -> bool {
        let mut t = self.tape.borrow_mut();
        if t.refuse > 0 {
            t.refuse -= 1;
            return false;
        }
        let at = *self.clock.lock().unwrap();
        t.lines[self.tool].push(line.to_string());
        t.sent_at[self.tool].push(at);
        // a `band` line (#651): answered as the tool answers it; the band is the next frame's
        let tool = self.tool;
        if line.starts_with("band ") && t.no_band {
            t.replies[tool].push(format!("control: not understood: {line}"));
            return true;
        }
        if let Some(rest) = line.strip_prefix("band ") {
            let n: Vec<i64> = rest.split(' ').filter_map(|w| w.parse().ok()).collect();
            if let [x, y, w, h] = n[..] {
                match t.refuse_band.iter().position(|l| l == line) {
                    Some(at) => {
                        t.refuse_band.remove(at);
                        let reply = format!("band: refused {x} {y} {w} {h} outside the window");
                        t.replies[tool].push(reply);
                    }
                    // the new band from the next frame on; its answer at once, or late
                    None if t.switch_after > 0 => {
                        let late = t.switch_after;
                        t.switches.push((tool, late, [x, y, w, h]));
                    }
                    None => {
                        t.bands[tool] = [x, y, w, h];
                        let reply = format!("band: on {x} {y} {w} {h}");
                        match t.ack_after {
                            0 => {
                                t.replies[tool].push(reply);
                                t.acked_at.push(at);
                            }
                            late => t.acks.push((tool, late, reply)),
                        }
                    }
                }
            }
            return true;
        }
        if t.answer {
            let words: Vec<&str> = line.split(' ').collect();
            let reply = match words[..] {
                ["shots", "go", order] => Some(format!("shots: on {order} 4242 1000")),
                ["shots", "off", order] if !t.deaf_to_off => Some(format!("shots: off {order}")),
                ["shots", "off", _] => None,
                ["shots", _, _, _, _, order, ..] => Some(format!("shots: ready {order}")),
                _ => None,
            };
            if let Some(reply) = reply {
                let off = reply.starts_with("shots: off ");
                t.replies[self.tool].push(reply);
                if off {
                    let tail = t.off_tail.clone();
                    t.replies[self.tool].extend(tail);
                }
            }
        }
        true
    }
    fn replies(&mut self) -> Vec<String> {
        std::mem::take(&mut self.tape.borrow_mut().replies[self.tool])
    }
    fn exit_code(&self) -> Option<i32> {
        self.tape.borrow().exit
    }
}

/// What a test's steps hold of the run.
#[derive(Clone)]
struct Hands {
    clock: Shared,
    orders: Arc<Orders>,
    tape: Taped,
    game: Rc<Cell<bool>>,
    /// The game runs again from this time on the clock.
    back: Rc<Cell<f64>>,
    /// The game does not run from this time on the clock until `back` (#651).
    gone: Rc<Cell<f64>>,
    /// The game's process cannot be checked from the first time on the clock until the second
    /// (review of #659: a check that timed out).
    unchecked: Rc<Cell<(f64, f64)>>,
    /// The game is a new process from this time on the clock, with no check between that saw
    /// it not running (review of #659: a restart during a pause of the search).
    restart: Rc<Cell<f64>>,
}

impl Hands {
    fn now(&self) -> f64 {
        *self.clock.lock().unwrap()
    }
    fn advance(&self, seconds: f64) {
        *self.clock.lock().unwrap() += seconds;
    }
    /// A line on tool `tool`'s stderr.
    fn reply(&self, tool: usize, line: &str) {
        self.tape.borrow_mut().replies[tool].push(line.to_string());
    }
    fn lines(&self, tool: usize) -> Vec<String> {
        self.tape.borrow().lines[tool].clone()
    }
    fn saving(&self) -> bool {
        self.orders.status()["saving"] == true
    }
    /// Tool `tool`'s band now (x, y, w, h) (#651).
    fn band(&self, tool: usize) -> [i64; 4] {
        self.tape.borrow().bands[tool]
    }
    /// Whether tool `tool` streams the game's window (#651).
    fn window(&self, tool: usize) -> bool {
        self.tape.borrow().commands[tool].contains(&"--window".to_string())
    }
    /// The game's process id at `now`, as a check that does not time out sees it: a new one
    /// after `back` and after `restart`.
    fn pid(&self, now: f64) -> Option<u32> {
        let runs = (self.game.get() && now < self.gone.get()) || now >= self.back.get();
        let pid = 1 + u32::from(now >= self.back.get()) + u32::from(now >= self.restart.get());
        runs.then_some(pid)
    }
}

/// A run of `watch` with fake tools on a shared clock (#409).
struct Rig {
    hands: Hands,
    /// The search's window width: each search takes the next, the last stays.
    widths: Rc<RefCell<Vec<i64>>>,
    /// The window's size in pixels, as the tool's list gives it.
    size: Rc<Cell<(i64, i64)>>,
    /// How many times the window was listed.
    lists: Rc<Cell<usize>>,
    out: Buf,
    err: Buf,
    /// World::find: the reader finds the row with its stream (#651).
    find: Cell<bool>,
    /// The window is listed from this time on the clock only (#651).
    listed_from: Cell<f64>,
    /// The search (`locate`) finds no row (#651).
    no_row: Cell<bool>,
    /// The clock at each search (#651).
    looks: Rc<RefCell<Vec<f64>>>,
    /// Each event told, with the clock (#651).
    told: Rc<RefCell<Vec<(f64, Value)>>>,
    /// The clock at each look at the game's window, and the size it was given (#651: a look of a
    /// game start gets the reader's listing; a look from a display, #395, gets none), the game's
    /// process then, and what the look gave.
    window_looks: WindowLooks,
    /// Each window look's `whole`, in the order of `window_looks`.
    wholes: Rc<RefCell<Vec<bool>>>,
    /// The line of the row in the game's window at a time on the clock, for a look at the window
    /// (#651; None: no row, as while the game loads). Each look with no row takes LOOK_TAKES s on
    /// the clock; a look that sees the row, SEEN_TAKES s.
    window_row: RefCell<Rc<dyn Fn(f64) -> Option<i64>>>,
    /// A look at the game's window at this time on the clock gives no frame, at once (#651,
    /// review of #665: a capture that fails at once).
    look_fails: RefCell<Rc<dyn Fn(f64) -> bool>>,
    /// Seconds a search (`locate`) takes on the clock (review of #666: the game may restart
    /// during it).
    search_takes: Cell<f64>,
    /// The game is a new process from the middle of the first look from a display that sees
    /// the row (review of #666).
    restart_in_display_look: Cell<bool>,
    /// The game does not run once this file is there (review of #666: the game ends during the
    /// write of `--remember`).
    gone_with: RefCell<Option<PathBuf>>,
    /// Seconds a listing of the window takes on the clock (#651: the looks note's times).
    list_takes: Cell<f64>,
    /// A listing before `listed_from` fails with this reason (World::window_size), instead of
    /// giving no window (#651: the waiting text says why).
    unlisted_why: RefCell<Option<String>>,
    /// A look that sees the row gives a row whose frame does not decode (#651: no state from
    /// it; the stream gives the first state).
    look_undecoded: Cell<bool>,
    /// Seconds each game check takes on the clock (review of #669: D is taken at the feed).
    check_takes: Cell<f64>,
    /// The game ends while the first state is told (review of #669: no stream after it).
    gone_at_state: Cell<bool>,
    /// The picture whose row a look that sees the row gives (None: `display_image(LOOK_SEQ)`;
    /// docs/specs/719.md: a row with object 32).
    look_image: RefCell<Option<Bitmap>>,
    /// Each aura block handed on, with the Unix time it was handed on (docs/specs/719.md).
    auras: Rc<RefCell<Vec<(f64, Value)>>>,
    /// Seconds a look that sees the row takes on the clock after it gave the row to its note
    /// (a record's write and the look's own end; redesign note 2 on #732).
    look_after_note: Cell<f64>,
    /// Seconds the system clock jumps once a look has given its row (review of #732 at cf3fc3c).
    unix_jump: Cell<f64>,
    /// The clock at each restart of macOS's capture service that the reader asked for (#770).
    restarts: Rc<RefCell<Vec<f64>>>,
    /// Each restart fails with this reason (#770).
    restart_refused: RefCell<Option<String>>,
    /// The run ends at this time on the clock at the latest.
    until: Cell<f64>,
}

/// The Rig's Unix clock at the test's time 0.
const RIG_UNIX: f64 = 1_800_000_000.0;

/// What a look at the game's window gave (#651).
#[derive(Clone, Copy, Debug, PartialEq)]
enum Gave {
    /// A frame with the row.
    Row,
    /// A frame with no row: a miss.
    NoRow,
    /// No frame: a failed look.
    NoFrame,
}

/// A look at the game's window: the clock, the listed size it was given, the game's process then,
/// and what it gave (#651).
type WindowLook = (f64, Option<(i64, i64)>, Option<u32>, Gave);

/// The looks at the game's window of a run (#651).
type WindowLooks = Rc<RefCell<Vec<WindowLook>>>;

/// At most this many looks at the game's window in a test: a loop of looks that does not move
/// the clock ends the run (#651).
const MOST_LOOKS: usize = 10_000;

/// Seconds a look at the game's window with no row takes on the test's clock (#651): its
/// captures' own wait, the only bound of the looks of a game start.
const LOOK_TAKES: f64 = 0.5;

/// Seconds a look at the game's window that sees the row takes on the test's clock (#651).
const SEEN_TAKES: f64 = 0.1;

/// The seq of the frame that a look at the game's window sees the row in (#651).
const LOOK_SEQ: u32 = 77;

impl Rig {
    fn new() -> Rig {
        Rig::with(|orders| orders)
    }

    /// With the order's own parts changed (a test's writer).
    fn with(change: impl FnOnce(Orders) -> Orders) -> Rig {
        let clock: Shared = Arc::new(Mutex::new(0.0));
        let c = Arc::clone(&clock);
        let orders = change(Orders::default().clock(Box::new(move || *c.lock().unwrap())));
        orders.set_game(Box::new(|| true)); // the game runs at each POST of these tests
        Rig {
            hands: Hands {
                clock,
                orders: Arc::new(orders),
                tape: Rc::default(),
                game: Rc::new(Cell::new(true)),
                back: Rc::new(Cell::new(f64::INFINITY)),
                gone: Rc::new(Cell::new(f64::INFINITY)),
                unchecked: Rc::new(Cell::new((f64::INFINITY, f64::INFINITY))),
                restart: Rc::new(Cell::new(f64::INFINITY)),
            },
            widths: Rc::new(RefCell::new(vec![1280])),
            size: Rc::new(Cell::new((1280, 800))),
            lists: Rc::default(),
            out: Buf::default(),
            err: Buf::default(),
            find: Cell::new(false),
            listed_from: Cell::new(0.0),
            no_row: Cell::new(false),
            looks: Rc::default(),
            told: Rc::default(),
            window_looks: Rc::default(),
            wholes: Rc::default(),
            window_row: RefCell::new(Rc::new(|_: f64| Some(0))),
            look_fails: RefCell::new(Rc::new(|_: f64| false)),
            search_takes: Cell::new(0.0),
            restart_in_display_look: Cell::new(false),
            gone_with: RefCell::new(None),
            list_takes: Cell::new(0.0),
            unlisted_why: RefCell::new(None),
            look_undecoded: Cell::new(false),
            check_takes: Cell::new(0.0),
            gone_at_state: Cell::new(false),
            look_image: RefCell::new(None),
            auras: Rc::default(),
            look_after_note: Cell::new(0.0),
            unix_jump: Cell::new(0.0),
            restarts: Rc::default(),
            restart_refused: RefCell::new(None),
            until: Cell::new(600.0),
        }
    }

    /// An order into a fresh folder, with `more` added to its query: its identity and its folder.
    /// The capability is turned on for it: the run turns it as its `--frames` says.
    fn order(&self, name: &str, more: &str) -> (u64, PathBuf) {
        let dir = fresh(name);
        self.hands
            .orders
            .set_capability(hellolink::frames::Capability::On);
        let given = self
            .hands
            .orders
            .start(&format!("dir={}&{more}", dir.display()))
            .unwrap();
        (given["order"]["order"].as_u64().unwrap(), dir)
    }

    /// `watch WORDS` on the game's window (`source` GAME_WINDOW_INDEX) or a display; the watch
    /// ends when a step says Halt::Stop, or at `until` on the clock.
    fn run(&self, words: &[&str], source: i64, step: impl FnMut(usize, usize) -> Item + 'static) {
        let mut w = world(&Rc::new(Cell::new(0.0)), &self.out, &self.err);
        let (c1, c2, c3) = (
            Arc::clone(&self.hands.clock),
            Arc::clone(&self.hands.clock),
            Arc::clone(&self.hands.clock),
        );
        w.now = Box::new(move || *c1.lock().unwrap());
        let until = self.until.get();
        w.sleep = Box::new(move |s| {
            let mut t = c2.lock().unwrap();
            *t += s;
            if *t > until { Err(Halt::Stop) } else { Ok(()) }
        });
        let (restarts, c9) = (self.restarts.clone(), Arc::clone(&self.hands.clock));
        let refused = self.restart_refused.borrow().clone();
        w.restart_service = Box::new(move || {
            restarts.borrow_mut().push(*c9.lock().unwrap());
            refused.clone().map_or(Ok(()), |why| Err(Halt::Failed(why)))
        });
        w.frames = Arc::clone(&self.hands.orders);
        // the game's process id: a new one after `back` and after `restart` (Hands::pid); none
        // once the file `gone_with` is there
        let (hands, gone_with) = (self.hands.clone(), self.gone_with.borrow().clone());
        let check_takes = self.check_takes.get();
        w.game = Box::new(move || {
            let now = {
                let mut clock = c3.lock().unwrap();
                *clock += check_takes;
                *clock
            };
            let (from, until) = hands.unchecked.get();
            if (from..until).contains(&now) {
                return Err("the check took more than 2 s (pgrep)".into());
            }
            if gone_with.as_ref().is_some_and(|file| file.exists()) {
                return Ok(None);
            }
            Ok(hands.pid(now))
        });
        let widths = self.widths.clone();
        let grid = read_row(&display_image(1), None).unwrap().grid.unwrap();
        let (looks, no_row, c4, takes) = (
            self.looks.clone(),
            self.no_row.get(),
            Arc::clone(&self.hands.clock),
            self.search_takes.get(),
        );
        w.locate = Box::new(move |_, _| {
            looks.borrow_mut().push(*c4.lock().unwrap());
            *c4.lock().unwrap() += takes;
            if no_row {
                return Ok(Err("no row on any display".into()));
            }
            let mut ws = widths.borrow_mut();
            let width = if ws.len() > 1 { ws.remove(0) } else { ws[0] };
            Ok(Ok((source, width, grid)))
        });
        let (size, lists) = (self.size.clone(), self.lists.clone());
        let (from, c5) = (self.listed_from.get(), Arc::clone(&self.hands.clock));
        let (takes, why) = (self.list_takes.get(), self.unlisted_why.borrow().clone());
        let tape = self.hands.tape.clone();
        w.window_size = Box::new(move |_| {
            {
                // a second capture tool that ends makes macOS end the stream of the first (1 Jan 2027)
                let t = tape.borrow();
                let closed = t.shut.iter().filter(|l| l.starts_with("close ")).count();
                assert_eq!(closed, t.commands.len(), "a listing beside a live stream");
            }
            lists.set(lists.get() + 1);
            let mut clock = c5.lock().unwrap();
            *clock += takes;
            match (*clock >= from, &why) {
                (true, _) => Ok(Some(size.get())),
                (false, Some(why)) => Err(Halt::Failed(why.clone())),
                (false, None) => Ok(None),
            }
        });
        // a look at the game's window: with a listed size (a game start, #651), it sees the row
        // as `window_row` says, or gives no frame at once as `look_fails` says; with none (a look
        // from a display, #395), it lists the window itself: no frame while it is not listed
        let (window_looks, c7) = (self.window_looks.clone(), Arc::clone(&self.hands.clock));
        let wholes = self.wholes.clone();
        let (window_row, look_fails) = (
            self.window_row.borrow().clone(),
            self.look_fails.borrow().clone(),
        );
        let mut seen = match self.look_image.borrow().as_ref() {
            Some(image) => read_row(image, None).unwrap(),
            None => read_row(&display_image(LOOK_SEQ), None).unwrap(),
        };
        // the Unix clock: the test's clock from RIG_UNIX, and the system clock's jump once the
        // look has given its row
        let (jump, jumped) = (self.unix_jump.get(), Rc::new(Cell::new(0.0)));
        let unix = {
            let (c8, jumped) = (Arc::clone(&self.hands.clock), jumped.clone());
            move || RIG_UNIX + *c8.lock().unwrap() + jumped.get()
        };
        w.unix = Box::new(unix.clone());
        let auras = self.auras.clone();
        w.auras = Box::new(move |block| auras.borrow_mut().push((unix(), block)));
        if self.look_undecoded.get() {
            seen.frame = None;
        }
        let hands = self.hands.clone();
        let (size, from) = (self.size.clone(), self.listed_from.get());
        let restart_in_display_look = self.restart_in_display_look.get();
        let after_note = self.look_after_note.get();
        w.window_look = Box::new(move |_, listed, whole, note| {
            let now = *c7.lock().unwrap();
            if now > until || window_looks.borrow().len() >= MOST_LOOKS {
                return Err(Halt::Stop);
            }
            wholes.borrow_mut().push(whole);
            let pid = hands.pid(now);
            let lists = listed.or_else(|| (now >= from).then(|| size.get()));
            let Some((width, _)) = lists.filter(|_| !look_fails(now)) else {
                window_looks
                    .borrow_mut()
                    .push((now, listed, pid, Gave::NoFrame));
                return Ok(None);
            };
            let row = window_row(now);
            // a new game process from the middle of a look from a display that sees the row
            if listed.is_none()
                && row.is_some()
                && restart_in_display_look
                && hands.restart.get().is_infinite()
            {
                hands.restart.set(now + SEEN_TAKES / 2.0);
            }
            let gave = match row {
                Some(_) => Gave::Row,
                None => Gave::NoRow,
            };
            window_looks.borrow_mut().push((now, listed, pid, gave));
            *c7.lock().unwrap() += match row {
                Some(_) => SEEN_TAKES,
                None => LOOK_TAKES,
            };
            // the clock's lock is let go: the note reads the clock
            match row {
                Some(_) => {
                    note(Some(&seen));
                    // the look's steps after the row came (a record's write, the rest)
                    *c7.lock().unwrap() += after_note;
                    jumped.set(jump);
                    Ok(Some((GAME_WINDOW_INDEX, width, seen.grid.unwrap())))
                }
                None => {
                    note(None);
                    Ok(None)
                }
            }
        });
        w.find = self.find.get();
        let (told, c6) = (self.told.clone(), Arc::clone(&self.hands.clock));
        let (gone_at_state, gone) = (self.gone_at_state.get(), self.hands.gone.clone());
        w.tell = Box::new(move |e| {
            let now = *c6.lock().unwrap();
            if gone_at_state && e["kind"] == "state" && gone.get().is_infinite() {
                gone.set(now); // the game ends while the state is told
            }
            told.borrow_mut().push((now, e.clone()));
        });
        let clock = Arc::clone(&self.hands.clock);
        let tape = self.hands.tape.clone();
        let boxed: Box<dyn FnMut(usize, usize) -> Item> = Box::new(step);
        let step: Steps = Rc::new(RefCell::new(boxed));
        w.stream = Box::new(move |command, _| {
            let tool = {
                let mut t = tape.borrow_mut();
                let (words, pid) = without_pid(command);
                t.commands.push(words);
                t.pids.push(pid);
                t.lines.push(vec![]);
                t.replies.push(vec![]);
                t.sent_at.push(vec![]);
                // the band of `... stream <index> <x> <y> <w> <h> <fps>`
                let n = command.len();
                let at = |i: usize| command[n - i].parse::<i64>().unwrap_or(0);
                t.bands.push([at(5), at(4), at(3), at(2)]);
                t.starts.push(*clock.lock().unwrap());
                t.commands.len() - 1
            };
            Box::new(Fake {
                tape: tape.clone(),
                clock: Arc::clone(&clock),
                tool,
                n: 0,
                step: step.clone(),
            })
        });
        let _ = follow(&args(words), &mut w);
    }

    fn commands(&self) -> Vec<Vec<String>> {
        self.hands.tape.borrow().commands.clone()
    }
}

/// A new empty folder outside any git checkout (an order refuses one inside).
fn fresh(name: &str) -> PathBuf {
    let dir = std::env::temp_dir().join(format!("hl409-follow-{name}-{}", std::process::id()));
    let _ = fs::remove_dir_all(&dir);
    fs::create_dir_all(&dir).unwrap();
    dir.canonicalize().unwrap()
}

/// The lines of `path` once it has `want` of them, waiting at most 5 s for the writer thread.
fn lines_of(path: &Path, want: usize) -> Vec<Value> {
    let end = std::time::Instant::now() + std::time::Duration::from_secs(5);
    loop {
        let text = fs::read_to_string(path).unwrap_or_default();
        if text.lines().count() >= want || std::time::Instant::now() >= end {
            return text
                .lines()
                .map(|l| serde_json::from_str(l).unwrap())
                .collect();
        }
        std::thread::sleep(std::time::Duration::from_millis(10));
    }
}

fn display_image(seq: u32) -> Bitmap {
    display(seq, true)
}

/// The window's pixels of `display_image(seq)`, blue green red alpha, as a tool sends them.
fn pixels(seq: u32) -> Vec<u8> {
    let image = display_image(seq);
    let mut out = Vec::with_capacity(image.width * image.height * 4);
    for y in 0..image.height {
        for x in 0..image.width {
            let [r, g, b] = image.rgb(x as f64, y as f64).unwrap();
            out.extend([b, g, r, 255]);
        }
    }
    out
}

/// One record of the pipe, 1280 x 200: HLC1, or HLC2 with (order, display_ns).
fn record_of(px: &[u8], hlc2: Option<(u64, u64)>) -> Vec<u8> {
    let mut out = match hlc2 {
        Some(_) => b"HLC2".to_vec(),
        None => b"HLC1".to_vec(),
    };
    out.extend(1280u32.to_le_bytes());
    out.extend(200u32.to_le_bytes());
    if let Some((order, display_ns)) = hlc2 {
        out.extend(0u32.to_le_bytes());
        out.extend(display_ns.to_le_bytes());
        out.extend(order.to_le_bytes());
    }
    out.extend(px);
    out
}

fn parsed(bytes: &[u8]) -> Bitmap {
    hellolink::bitmap::frames_from(bytes)
        .next()
        .unwrap()
        .unwrap()
}

/// A strip frame of seq `seq` from a `--shots` tool, selected for `order` (0: none) at
/// `display_ns` (0: none).
fn hlc2(seq: u32, order: u64, display_ns: u64) -> Item {
    Some(Ok(Some(parsed(&record_of(
        &pixels(seq),
        Some((order, display_ns)),
    )))))
}

/// A strip frame from a band-only tool.
fn hlc1(seq: u32) -> Item {
    Some(Ok(Some(parsed(&record_of(&pixels(seq), None)))))
}

/// A strip frame whose row does not decode.
fn torn(order: u64, display_ns: u64) -> Item {
    Some(Ok(Some(parsed(&record_of(
        &vec![0; 1280 * 200 * 4],
        Some((order, display_ns)),
    )))))
}

/// A layout record (section 5: flag bit 0, no pixels).
fn layout() -> Item {
    let mut out = b"HLC2".to_vec();
    out.extend([0u8; 8]);
    out.extend(1u32.to_le_bytes());
    out.extend([0u8; 16]);
    Some(Ok(Some(parsed(&out))))
}

fn stop() -> Item {
    Some(Err(Halt::Stop))
}

/// The words of a `shots` line: every, scale, ms left, cap, order.
fn shots_words(line: &str) -> (u64, String, u64, u64, u64) {
    let w: Vec<&str> = line.split(' ').collect();
    assert_eq!(w[0], "shots", "a shots line: {line}");
    (
        w[1].parse().unwrap(),
        w[2].to_string(),
        w[3].parse().unwrap(),
        w[4].parse().unwrap(),
        w[5].parse().unwrap(),
    )
}

/// (left, width) of a stream command: `... stream <display> <left> <top> <width> <lines> <fps>`.
fn left_and_width(command: &[String]) -> (i64, i64) {
    let n = command.len();
    (
        command[n - 5].parse().unwrap(),
        command[n - 3].parse().unwrap(),
    )
}

#[test]
fn the_capability_fixes_the_tools_layout_for_its_life() {
    let off = Rig::new();
    off.run(&["--json"], GAME_WINDOW_INDEX, |_, n| {
        if n < 2 { hlc1(n as u32 + 1) } else { stop() }
    });
    assert!(
        !off.commands()[0].contains(&"--shots".to_string()),
        "capability off: today's band-only tool ({:?})",
        off.commands()
    );
    assert_eq!(
        off.hands.orders.status()["capability"],
        false,
        "off by default"
    );

    let on = Rig::new();
    on.run(&["--json", "--frames"], GAME_WINDOW_INDEX, |_, n| {
        if n < 2 {
            hlc2(n as u32 + 1, 0, 0)
        } else {
            stop()
        }
    });
    assert_eq!(
        on.commands()[0][1..5],
        ["--window", "Wow", "--shots", "stream"],
        "capability on: the window's tool gets --shots ({:?})",
        on.commands()
    );
    assert_eq!(on.hands.orders.status()["capability"], true);

    let display = Rig::new();
    display.run(&["--json", "--frames"], 0, |_, n| {
        if n < 2 { hlc1(n as u32 + 1) } else { stop() }
    });
    assert!(
        !display.commands()[0].contains(&"--shots".to_string()),
        "a display's tool never gets --shots ({:?})",
        display.commands()
    );
}

#[test]
fn an_odd_width_window_at_1_pixel_a_point_gets_a_band_clamped_to_it() {
    let rect = |words: &[&str]| {
        let rig = Rig::new();
        *rig.widths.borrow_mut() = vec![1279];
        rig.size.set((1279, 800));
        rig.run(words, GAME_WINDOW_INDEX, |_, _| stop());
        left_and_width(&rig.commands()[0])
    };
    let (left, width) = rect(&["--json"]);
    assert_eq!(
        left + width,
        1280,
        "band-only: the band in whole points passes the window by 1 pixel, as before"
    );
    let (left, width) = rect(&["--json", "--frames"]);
    assert_eq!(
        left + width,
        1279,
        "capability on: the band is clamped to the window's size from the list"
    );
}

#[test]
fn layout_records_count_as_failed_reads_and_3_s_of_them_restart_the_tool_with_the_band_reset() {
    let rig = Rig::new();
    *rig.widths.borrow_mut() = vec![1280, 1000];
    let record = folder("409-layout").join("record.jsonl");
    let h = rig.hands.clone();
    rig.run(
        &["--json", "--frames", "--record", record.to_str().unwrap()],
        GAME_WINDOW_INDEX,
        move |tool, n| match (tool, n) {
            (0, 0) => hlc2(1, 0, 0),
            (0, _) => {
                h.advance(0.1);
                layout()
            }
            _ => stop(),
        },
    );
    let commands = rig.commands();
    assert_eq!(
        commands.len(),
        2,
        "one restart, by the existing path, after 3 s of layout records only"
    );
    assert_eq!(
        left_and_width(&commands[1]),
        (0, 1000),
        "with the band reset: the new search's band, not the old one's ({commands:?})"
    );
    let text = fs::read_to_string(&record).unwrap();
    let layouts = text
        .lines()
        .filter(|l| l.contains("\"why\":\"layout\""))
        .count();
    assert!(
        (29..=31).contains(&layouts),
        "each layout record is a failed read with the reason layout ({layouts})"
    );
    let states = rig
        .out
        .events()
        .iter()
        .filter(|e| e["kind"] == "state")
        .count();
    assert_eq!(
        states, 1,
        "a layout record gives no frame: the one state is the strip frame's"
    );
}

/// The numbers of a stream command: display, left, top, width, lines, fps.
fn numbers(command: &[String]) -> Vec<i64> {
    command[command.len() - 6..]
        .iter()
        .map(|w| w.parse().unwrap())
        .collect()
}

#[test]
fn a_tool_that_refuses_shots_turns_the_capability_off_and_runs_band_only() {
    // the band of a --shots tool, clamped to a window of an odd width: its top and lines
    let probe = Rig::new();
    *probe.widths.borrow_mut() = vec![1279];
    probe.size.set((1279, 800));
    probe.run(&["--json", "--frames"], GAME_WINDOW_INDEX, |_, _| stop());
    let probed = numbers(&probe.commands()[0]);
    let (top, lines) = (probed[2], probed[4]);
    for why in [
        "usage: strip_capture --window <application> list | stream 0 <x> <y> ...",
        "shots: band outside window",
    ] {
        let rig = Rig::new();
        let (_, dir) = rig.order("refuses", "");
        // review of #618, round 2: a window of an odd width and height clamps the band on both
        // axes; a new search would give another band: the band-only tool takes the same one
        *rig.widths.borrow_mut() = vec![1279, 1000];
        rig.size.set((1279, top + lines - 1));
        rig.hands.tape.borrow_mut().exit = Some(1);
        let text = why.to_string();
        rig.run(
            &["--json", "--frames"],
            GAME_WINDOW_INDEX,
            move |tool, n| match (tool, n) {
                (0, _) => Some(Err(Halt::Failed(text.clone()))),
                (_, 0) => hlc1(1),
                _ => stop(),
            },
        );
        let commands = rig.commands();
        assert!(
            commands.len() == 2
                && commands[0].contains(&"--shots".to_string())
                && !commands[1].contains(&"--shots".to_string()),
            "the next tool is band-only ({commands:?})"
        );
        let first = numbers(&commands[0]);
        assert!(
            first[3] % 2 == 1 && first[4] == lines - 1,
            "the --shots band was clamped on both axes ({first:?}, {lines} lines unclamped)"
        );
        assert_eq!(
            numbers(&commands[1]),
            first,
            "on the same source and rectangle: no new search, no rounding again ({commands:?})"
        );
        assert_eq!(
            rig.lists.get(),
            1,
            "the window is listed once, for the --shots tool only"
        );
        assert!(
            rig.out.events().iter().any(|e| e["kind"] == "state"),
            "and its strip frame is decoded"
        );
        let status = rig.hands.orders.status();
        assert_eq!(status["capability"], false, "off for the rest of the run");
        assert!(
            status["reason"].as_str().unwrap().contains(why),
            "the reason is kept, with the tool's stderr ({status})"
        );
        assert_eq!(status["order"], Value::Null, "the order in force ends");
        fs::remove_dir_all(&dir).unwrap();
    }
    // any other failure is a failed stream as before: the capability stays on
    let rig = Rig::new();
    rig.hands.tape.borrow_mut().exit = Some(1);
    rig.run(
        &["--json", "--frames"],
        GAME_WINDOW_INDEX,
        |tool, n| match (tool, n) {
            (0, _) => Some(Err(Halt::Failed("no display".into()))),
            _ => stop(),
        },
    );
    assert!(
        rig.commands()
            .iter()
            .all(|c| c.contains(&"--shots".to_string())),
        "another failure keeps --shots ({:?})",
        rig.commands()
    );
    assert_eq!(rig.hands.orders.status()["capability"], true);
}

#[test]
fn the_start_steps_of_an_order() {
    let rig = Rig::new();
    let (order, dir) = rig.order("steps", "");
    rig.hands.tape.borrow_mut().answer = true;
    let h = rig.hands.clone();
    let seen = Rc::new(RefCell::new(Vec::<(usize, bool)>::new()));
    let s = seen.clone();
    rig.run(&["--json", "--frames"], GAME_WINDOW_INDEX, move |_, n| {
        s.borrow_mut().push((h.lines(0).len(), h.saving()));
        match n {
            0 => Some(Ok(None)), // an idle turn before the first frame
            1 => layout(),       // a layout record opens no gate: it is no strip frame
            2..=4 => hlc2(n as u32, 0, 0),
            5 => hlc2(5, order, 1005),
            6 => hlc2(6, order, 0),           // no display time: no line
            7 => hlc2(7, order + 1000, 1007), // another order's: no line
            8 => torn(order, 1008),
            _ => stop(),
        }
    });
    let lines = rig.hands.lines(0);
    assert!(
        lines.len() == 2 && lines[1] == format!("shots go {order}"),
        "shots, then go after ready ({lines:?})"
    );
    assert_eq!(
        shots_words(&lines[0]),
        (20, "0.5".to_string(), 600000, 1800, order),
        "the order's every, scale, ms left, cap and identity"
    );
    assert!(
        rig.hands
            .tape
            .borrow()
            .lines
            .iter()
            .flatten()
            .all(|l| !l.starts_with("frames")),
        "a new reader never sends frames"
    );
    assert_eq!(
        seen.borrow()[..6],
        [
            (0, false),
            (0, false),
            (0, false), // no shots after the layout record: none before a pixel-bearing HLC2
            (1, false), // shots after it; ready not yet seen
            (2, false), // go after ready; on not yet seen
            (2, true),  // saving at on
        ],
        "each step in its turn"
    );
    rig.hands.orders.stop();
    let strip = lines_of(&dir.join("strip.jsonl"), 3);
    assert_eq!(
        strip,
        vec![
            json!({"tool": 4242, "on_ns": 1000}),
            json!({"display_ns": 1005, "session": 4711, "seq": 5, "time_ms": null}),
            json!({"display_ns": 1008, "session": null, "seq": null, "time_ms": null}),
        ],
        "the tool line at on, a line per strip frame of the order with a display time, nulls \
         for one that did not decode"
    );
    fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn a_game_that_ends_during_the_check_ends_the_order_for_good() {
    let rig = Rig::new();
    let (order, dir) = rig.order("game-check", "");
    rig.hands.tape.borrow_mut().answer = true;
    rig.hands.back.set(20.0);
    let h = rig.hands.clone();
    rig.run(
        &["--json", "--frames"],
        GAME_WINDOW_INDEX,
        move |tool, n| {
            match (tool, n) {
                (0, 0) => hlc2(1, 0, 0),
                (0, 1) => {
                    h.game.set(false); // the game ends before the reader sees ready
                    hlc2(2, 0, 0)
                }
                (0, _) => None,
                (_, n) if n < 4 => hlc2(n as u32 + 1, 0, 0),
                _ => stop(),
            }
        },
    );
    let tape = rig.hands.tape.borrow();
    assert!(
        tape.lines[0].len() == 2 && tape.lines[0][1] == format!("shots off {order}"),
        "the fresh game check fails: shots off, never go ({:?})",
        tape.lines
    );
    assert!(
        tape.lines.len() >= 2 && tape.lines[1..].iter().all(Vec::is_empty),
        "the game came back: the order does not resume ({:?})",
        tape.lines
    );
    let status = rig.hands.orders.status();
    assert_eq!(status["order"], Value::Null, "the order ended");
    assert_eq!(status["reason"], NO_GAME);
    fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn a_failed_periodic_game_check_ends_the_order_and_the_saving() {
    let rig = Rig::new();
    let (order, dir) = rig.order("periodic", "");
    rig.hands.tape.borrow_mut().answer = true;
    rig.hands.back.set(20.0);
    let h = rig.hands.clone();
    rig.run(
        &["--json", "--frames"],
        GAME_WINDOW_INDEX,
        move |tool, n| {
            match (tool, n) {
                (0, 0..=2) => hlc2(n as u32 + 1, 0, 0),
                (0, 3) => {
                    h.game.set(false);
                    h.advance(2.1); // past the stream's own check
                    hlc2(4, order, 4)
                }
                (0, _) => hlc2(5, order, 5),
                (_, n) if n < 4 => hlc2(n as u32 + 1, 0, 0),
                _ => stop(),
            }
        },
    );
    let tape = rig.hands.tape.borrow();
    assert_eq!(
        tape.lines[0][1..],
        [format!("shots go {order}"), format!("shots off {order}")],
        "saving, then off at the restart that follows the failed check ({:?})",
        tape.lines
    );
    assert!(
        tape.lines[1..].iter().all(Vec::is_empty),
        "a game that comes back does not resume the order ({:?})",
        tape.lines
    );
    let status = rig.hands.orders.status();
    assert_eq!(
        (status["order"].clone(), status["saving"].clone()),
        (Value::Null, json!(false))
    );
    fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn busy_and_refused_end_the_order_with_their_reason() {
    for (reply, why) in [
        ("busy {o}", "shots: busy {o}"),
        (
            "refused {o} folder changed",
            "shots: refused {o} folder changed",
        ),
    ] {
        let rig = Rig::new();
        let (order, dir) = rig.order("busy", "");
        let (reply, why) = (
            format!("shots: {}", reply.replace("{o}", &order.to_string())),
            why.replace("{o}", &order.to_string()),
        );
        let h = rig.hands.clone();
        rig.run(
            &["--json", "--frames"],
            GAME_WINDOW_INDEX,
            move |_, n| match n {
                0 => hlc2(1, 0, 0),
                1 => {
                    h.reply(0, &reply);
                    hlc2(2, 0, 0)
                }
                2 => hlc2(3, 0, 0),
                _ => stop(),
            },
        );
        let status = rig.hands.orders.status();
        assert_eq!(status["order"], Value::Null, "{why}: the order ends");
        assert_eq!(status["reason"], why.as_str());
        assert!(
            rig.hands
                .lines(0)
                .iter()
                .all(|l| !l.starts_with("shots go")),
            "never go ({:?})",
            rig.hands.lines(0)
        );
        fs::remove_dir_all(&dir).unwrap();
    }
}

#[test]
fn a_new_order_keeps_the_tool_and_late_replies_of_the_old_one_change_nothing() {
    let rig = Rig::new();
    let (a, dir_a) = rig.order("replace-a", "");
    let h = rig.hands.clone();
    let dir_b = fresh("replace-b");
    let b = Rc::new(Cell::new(0));
    let (bb, db) = (b.clone(), dir_b.clone());
    let seen = Rc::new(RefCell::new(Vec::<bool>::new()));
    let s = seen.clone();
    rig.run(
        &["--json", "--frames"],
        GAME_WINDOW_INDEX,
        move |tool, n| {
            match (tool, n) {
                (0, 0) => hlc2(1, 0, 0), // shots A; no reply: its start is pending
                (0, 1) => {
                    let given = h.orders.start(&format!("dir={}", db.display())).unwrap();
                    bb.set(given["order"]["order"].as_u64().unwrap());
                    hlc2(2, 0, 0)
                }
                (0, 2) => hlc2(3, 0, 0),
                (0, 3) => {
                    h.reply(0, &format!("shots: ready {a}"));
                    h.reply(0, &format!("shots: on {a} 4242 5"));
                    hlc2(4, a, 4)
                }
                (0, 4) => {
                    s.borrow_mut().push(h.saving());
                    h.reply(0, &format!("shots: ready {}", bb.get()));
                    hlc2(5, 0, 0)
                }
                (0, 5) => {
                    h.reply(0, &format!("shots: on {} 4243 6", bb.get()));
                    hlc2(6, 0, 0)
                }
                (0, 6) => {
                    s.borrow_mut().push(h.saving());
                    hlc2(7, bb.get(), 7)
                }
                _ => stop(),
            }
        },
    );
    let b = b.get();
    let lines = rig.hands.lines(0);
    assert_eq!(
        rig.commands().len(),
        1,
        "a new order keeps the running tool"
    );
    assert!(
        lines.len() == 4
            && shots_words(&lines[0]).4 == a
            && lines[1] == format!("shots off {a}")
            && shots_words(&lines[2]).4 == b
            && lines[3] == format!("shots go {b}"),
        "shots off A while its start is pending, then B's steps ({lines:?})"
    );
    assert_eq!(
        *seen.borrow(),
        [false, true],
        "a late ready or on of A changes nothing; B saves at its own on"
    );
    rig.hands.orders.stop();
    assert_eq!(
        lines_of(&dir_b.join("strip.jsonl"), 2),
        vec![
            json!({"tool": 4243, "on_ns": 6}),
            json!({"display_ns": 7, "session": 4711, "seq": 7, "time_ms": null}),
        ],
        "B's lines in B's folder"
    );
    assert!(
        lines_of(&dir_a.join("strip.jsonl"), 0).is_empty(),
        "none in A's: A's frame and its late on came while B was in force"
    );
    fs::remove_dir_all(&dir_a).unwrap();
    fs::remove_dir_all(&dir_b).unwrap();
}

#[test]
fn an_order_that_ends_before_the_first_frame_sends_no_shots() {
    let rig = Rig::new();
    let (_, dir) = rig.order("clock", "seconds=1");
    let h = rig.hands.clone();
    rig.run(
        &["--json", "--frames"],
        GAME_WINDOW_INDEX,
        move |_, n| match n {
            0..=3 => {
                h.advance(0.5); // the first frame comes after 2 s
                Some(Ok(None))
            }
            4..=6 => hlc2(n as u32, 0, 0),
            _ => stop(),
        },
    );
    assert_eq!(
        rig.hands.lines(0),
        Vec::<String>::new(),
        "the order ended at 1 s, on the reader's clock: no shots"
    );
    assert_eq!(rig.hands.orders.status()["order"], Value::Null);
    fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn the_reader_ends_the_saving_at_its_own_end() {
    let rig = Rig::new();
    let (order, dir) = rig.order("own-end", "seconds=5");
    rig.hands.tape.borrow_mut().answer = true;
    let h = rig.hands.clone();
    rig.run(&["--json", "--frames"], GAME_WINDOW_INDEX, move |_, n| {
        if n == 30 {
            return stop();
        }
        h.advance(0.25);
        hlc2(n as u32 % 2 + 1, 0, 0)
    });
    let lines = rig.hands.lines(0);
    assert_eq!(
        lines[1..],
        [format!("shots go {order}"), format!("shots off {order}")],
        "shots off at the order's end on the reader's clock ({lines:?})"
    );
    let off_at = rig.hands.tape.borrow().sent_at[0][2];
    assert!(
        (5.0..=5.25).contains(&off_at),
        "sent at the end (5 s), within one frame (0.25 s): not at the restart ({off_at})"
    );
    assert_eq!(rig.hands.orders.status()["saving"], false);
    fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn a_planned_restart_stops_the_saving_and_the_next_tool_gets_the_same_order() {
    let rig = Rig::new();
    let (order, dir) = rig.order("restart", "every=30");
    {
        let mut t = rig.hands.tape.borrow_mut();
        t.answer = true;
        t.deaf_to_off = true;
    }
    let h = rig.hands.clone();
    let times = Rc::new(RefCell::new(Vec::<f64>::new()));
    let t = times.clone();
    rig.run(
        &["--json", "--frames"],
        GAME_WINDOW_INDEX,
        move |tool, n| {
            h.advance(0.1);
            match (tool, n) {
                (0, 0) | (1, 0) => {
                    t.borrow_mut().push(h.now()); // the shots line goes at this time
                    hlc2(1, 0, 0)
                }
                (0, 6) => {
                    t.borrow_mut().push(h.now());
                    None // the stream ends: a restart
                }
                (0, _) | (1, 1..=3) => hlc2(n as u32 % 2 + 1, 0, 0),
                _ => stop(),
            }
        },
    );
    let tape = rig.hands.tape.borrow();
    assert_eq!(
        tape.lines[0][1..],
        [format!("shots go {order}"), format!("shots off {order}")],
        "a planned restart while saving sends shots off ({:?})",
        tape.lines
    );
    let times = times.borrow();
    let (first, ended, second) = (times[0], times[1], times[2]);
    // the wait for `shots: off` (at most 1.2 s), the pause before the search (0.2 s), the
    // tool's first item (0.1 s)
    assert!(
        (1.45..=1.6).contains(&(second - ended)),
        "it waits at most 1.2 s for an off that never comes ({})",
        second - ended
    );
    let (w0, w1) = (
        shots_words(&tape.lines[0][0]),
        shots_words(&tape.lines[1][0]),
    );
    assert_eq!(
        (w1.3, w1.4),
        (w0.3, w0.4),
        "the next tool gets shots with the same cap and order"
    );
    let gone = ((second - first) * 1000.0).round() as i64;
    assert!(
        (w0.2 as i64 - w1.2 as i64 - gone).abs() <= 1,
        "and ms left from the same deadline ({} then {} after {gone} ms)",
        w0.2,
        w1.2
    );
    assert_eq!(tape.lines[1][1], format!("shots go {order}"));
    drop(tape);
    rig.hands.orders.stop();
    let strip = lines_of(&dir.join("strip.jsonl"), 2);
    assert_eq!(
        strip.iter().filter(|l| l.get("tool").is_some()).count(),
        2,
        "each shots: on gives one tool line ({strip:?})"
    );
    fs::remove_dir_all(&dir).unwrap();

    // a start still pending (no ready yet) is stopped too
    let rig = Rig::new();
    let (order, dir) = rig.order("restart-pending", "");
    rig.run(
        &["--json", "--frames"],
        GAME_WINDOW_INDEX,
        |tool, n| match (tool, n) {
            (0, 0) => hlc2(1, 0, 0),
            (0, _) => None,
            _ => stop(),
        },
    );
    assert_eq!(
        rig.hands.lines(0)[1..],
        [format!("shots off {order}")],
        "shots off while the start is pending"
    );
    fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn a_tool_that_is_not_reaped_ends_the_order_and_the_next_waits_for_its_reap() {
    let rig = Rig::new();
    let (_, dir) = rig.order("unreaped", "");
    {
        let mut t = rig.hands.tape.borrow_mut();
        t.answer = true;
        t.unreaped = 3; // reaped at the third try after the close
    }
    let h = rig.hands.clone();
    let times = Rc::new(RefCell::new(Vec::<f64>::new()));
    let t = times.clone();
    rig.run(
        &["--json", "--frames"],
        GAME_WINDOW_INDEX,
        move |tool, n| match (tool, n) {
            (0, 0..=3) => hlc2(n as u32 % 2 + 1, 0, 0),
            (0, _) => {
                t.borrow_mut().push(h.now()); // the stream ends: a restart
                None
            }
            (_, 0) => {
                t.borrow_mut().push(h.now()); // the next tool's first item
                hlc2(1, 0, 0)
            }
            (_, 1..=2) => hlc2(n as u32 % 2 + 1, 0, 0),
            _ => stop(),
        },
    );
    let times = times.borrow();
    assert!(
        times.len() == 2 && times[1] - times[0] >= 3.0,
        "no new tool until the old one is reaped: a try each second ({times:?})"
    );
    assert_eq!(rig.hands.tape.borrow().unreaped, 0, "every try was made");
    let status = rig.hands.orders.status();
    assert_eq!(
        (
            status["order"].clone(),
            status["reason"].clone(),
            status["capability"].clone()
        ),
        (Value::Null, json!(OLD_TOOL), json!(true)),
        "the order ends; the capability stays on"
    );
    assert!(
        rig.hands.lines(1).is_empty(),
        "the next tool gets no shots ({:?})",
        rig.hands.lines(1)
    );
    fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn a_band_only_tool_that_is_not_reaped_keeps_the_recovery_of_main() {
    // review of #618, round 2: with --frames off the reader behaves as main: after the bounded
    // close, the next stream starts with no wait for the reap
    let rig = Rig::new();
    rig.hands.tape.borrow_mut().unreaped = 3;
    let h = rig.hands.clone();
    let times = Rc::new(RefCell::new(Vec::<f64>::new()));
    let t = times.clone();
    rig.run(&["--json"], GAME_WINDOW_INDEX, move |tool, n| {
        match (tool, n) {
            (0, 0..=2) => hlc1(n as u32 % 2 + 1),
            (0, _) => {
                t.borrow_mut().push(h.now()); // the stream ends: a restart
                None
            }
            (_, 0) => {
                t.borrow_mut().push(h.now()); // the next tool's first item
                hlc1(1)
            }
            _ => stop(),
        }
    });
    let times = times.borrow();
    assert!(
        times.len() == 2 && times[1] - times[0] < 1.0,
        "the next band-only tool starts at once ({times:?})"
    );
    assert_eq!(
        rig.hands.tape.borrow().unreaped,
        3,
        "no try to reap a band-only tool"
    );
}

#[test]
fn a_ctrl_c_during_the_planned_off_wait_still_ends_the_tools_input_first() {
    // review of #618, round 2: Ctrl-C in the wait for `shots: off` went out through `?` before
    // the close, which then signalled a tool that may still save
    let rig = Rig::new();
    let (_, dir) = rig.order("ctrl-c", "");
    {
        let mut t = rig.hands.tape.borrow_mut();
        t.answer = true;
        t.deaf_to_off = true;
    }
    let h = rig.hands.clone();
    rig.run(
        &["--json", "--frames"],
        GAME_WINDOW_INDEX,
        move |tool, n| match (tool, n) {
            (0, 0..=3) => hlc2(n as u32 % 2 + 1, 0, 0), // shots, go, on
            (0, _) => {
                // the stream ends: a planned restart, whose wait the run's end (Ctrl-C) cuts
                *h.clock.lock().unwrap() = 599.9;
                None
            }
            _ => stop(),
        },
    );
    let tape = rig.hands.tape.borrow();
    assert!(
        tape.lines[0]
            .last()
            .is_some_and(|l| l.starts_with("shots off")),
        "the restart sent shots off ({:?})",
        tape.lines[0]
    );
    assert_eq!(
        tape.shut,
        ["eof 0", "close 0"],
        "the tool's input ends first, then the close, after a Ctrl-C in the wait"
    );
    drop(tape);
    fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn an_on_left_in_a_failed_stream_gets_its_tool_line() {
    // review of #618, round 2: the tool's `shots: on` came after the last poll, then the stream
    // failed; the error path discarded the reply and strip.jsonl had no tool line
    let rig = Rig::new();
    let (order, dir) = rig.order("failed-on", "");
    let h = rig.hands.clone();
    rig.run(
        &["--json", "--frames"],
        GAME_WINDOW_INDEX,
        move |tool, n| match (tool, n) {
            (0, 0) => hlc2(1, 0, 0), // shots
            (0, 1) => {
                h.reply(0, &format!("shots: ready {order}")); // go
                hlc2(2, 0, 0)
            }
            (0, _) => {
                h.reply(0, &format!("shots: on {order} 4242 9"));
                Some(Err(Halt::Failed("the pipe broke".into())))
            }
            _ => stop(),
        },
    );
    assert_eq!(
        rig.hands.lines(0)[1],
        format!("shots go {order}"),
        "the tool was told to go"
    );
    rig.hands.orders.stop();
    assert!(
        lines_of(&dir.join("strip.jsonl"), 1).contains(&json!({"tool": 4242, "on_ns": 9})),
        "the tool that started saving is in strip.jsonl"
    );
    fs::remove_dir_all(&dir).unwrap();
}

/// A writer whose writes wait until its time (review of #618, round 2: a limit, so that a frame
/// loop that waits on it ends and fails the time check instead of hanging the test).
struct Blocked(std::time::Instant);

impl hellolink::frames::Lines for Blocked {
    fn write_line(&mut self, data: &[u8]) -> io::Result<usize> {
        std::thread::sleep(self.0.saturating_duration_since(std::time::Instant::now()));
        Ok(data.len())
    }
    fn cut(&mut self, _len: u64) -> io::Result<()> {
        Ok(())
    }
}

#[test]
fn a_blocked_strip_writer_leaves_the_frame_loop_advancing() {
    let began = std::time::Instant::now();
    let until = began + std::time::Duration::from_secs(20);
    let rig = Rig::with(move |orders| {
        orders.sink(Box::new(move |_file: fs::File| {
            let lines: Box<dyn hellolink::frames::Lines> = Box::new(Blocked(until));
            lines
        }))
    });
    let (order, dir) = rig.order("blocked", "");
    rig.hands.tape.borrow_mut().answer = true;
    let last = Rc::new(Cell::new(0));
    let l = last.clone();
    rig.run(&["--json", "--frames"], GAME_WINDOW_INDEX, move |_, n| {
        l.set(n);
        match n {
            0..=2 => hlc2(1, 0, 0),
            3..=102 => hlc2(n as u32 % 2 + 1, order, n as u64),
            _ => stop(),
        }
    });
    assert!(
        last.get() == 103 && began.elapsed() < std::time::Duration::from_secs(10),
        "every frame was taken: the loop never waits for the writer ({:?})",
        began.elapsed()
    );
    let dropped = rig.hands.orders.status()["strip_dropped"].as_u64().unwrap();
    assert!(
        dropped >= 100 - 64 - 2,
        "the lines that found the channel full are counted ({dropped})"
    );
    fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn the_last_strip_frame_is_kept_as_received_for_get_band() {
    let mut px = pixels(1);
    px[3] = 200; // an alpha byte that is not 255
    let sent = record_of(&px, Some((0, 99)));
    // review of #618, round 2: the stream keeps raw bytes only within 5 s of a GET /band
    let band = |ask: bool| {
        let rig = Rig::new();
        if ask {
            assert_eq!(
                rig.hands.orders.band(),
                None,
                "the first GET /band: none yet"
            );
        }
        let (given, want) = (sent.clone(), rig.hands.orders.want());
        rig.run(
            &["--json", "--frames"],
            GAME_WINDOW_INDEX,
            move |_, n| match n {
                0 => Some(Ok(Some(
                    frames_kept(&given[..], want.clone())
                        .next()
                        .unwrap()
                        .unwrap(),
                ))),
                1 => layout(),
                _ => stop(),
            },
        );
        rig.hands.orders.band().map(|b| b.to_vec())
    };
    assert!(
        band(false).is_none(),
        "no GET /band: the frame's bytes are not kept"
    );
    assert_eq!(
        band(true),
        Some(sent.clone()),
        "the header and the pixels as received, alpha kept; a layout record does not replace it"
    );
}

#[test]
fn the_tools_own_end_of_the_saving_ends_it_for_that_tool() {
    let rig = Rig::new();
    let (order, dir) = rig.order("own-off", "every=600&seconds=60");
    rig.hands.tape.borrow_mut().answer = true;
    let h = rig.hands.clone();
    let seen = Rc::new(RefCell::new(Vec::<bool>::new()));
    let s = seen.clone();
    rig.run(
        &["--json", "--frames"],
        GAME_WINDOW_INDEX,
        move |tool, n| match (tool, n) {
            (0, 0..=2) => hlc2(n as u32 % 2 + 1, 0, 0), // shots, go, on
            (0, 3) => {
                s.borrow_mut().push(h.saving());
                h.reply(0, &format!("shots: off {order}")); // at its cap: no stop was asked
                hlc2(2, 0, 0)
            }
            (0, 4..=7) => {
                if n == 4 {
                    s.borrow_mut().push(h.saving());
                }
                hlc2(n as u32 % 2 + 1, 0, 0)
            }
            (0, _) => None, // a restart
            (_, 0..=3) => hlc2(n as u32 % 2 + 1, 0, 0),
            _ => stop(),
        },
    );
    assert_eq!(
        *seen.borrow(),
        [true, false],
        "saving until the tool's own off"
    );
    let lines = rig.hands.lines(0);
    assert!(
        lines.len() == 2 && lines[1] == format!("shots go {order}"),
        "that tool gets no shots for the order again, and no off at the restart ({lines:?})"
    );
    let next = rig.hands.lines(1);
    assert!(
        next.len() >= 2
            && shots_words(&next[0]).4 == order
            && next[1] == format!("shots go {order}"),
        "a new tool resumes the order while its time remains ({next:?})"
    );
    fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn an_off_that_the_tool_could_not_take_goes_before_the_next_shots() {
    let rig = Rig::new();
    let (a, dir_a) = rig.order("pending-off-a", "");
    let dir_b = fresh("pending-off-b");
    rig.hands.tape.borrow_mut().answer = true;
    let h = rig.hands.clone();
    let b = Rc::new(Cell::new(0));
    let (bb, db) = (b.clone(), dir_b.clone());
    rig.run(
        &["--json", "--frames"],
        GAME_WINDOW_INDEX,
        move |tool, n| match (tool, n) {
            (0, 0..=2) => hlc2(n as u32 % 2 + 1, 0, 0), // A: shots, go, on
            (0, 3) => {
                let given = h.orders.start(&format!("dir={}", db.display())).unwrap();
                bb.set(given["order"]["order"].as_u64().unwrap());
                h.tape.borrow_mut().refuse = 1; // the tool's queue is full: A's off is not taken
                hlc2(2, 0, 0)
            }
            (0, 4..=6) => hlc2(n as u32 % 2 + 1, 0, 0),
            _ => stop(),
        },
    );
    let (b, lines) = (b.get(), rig.hands.lines(0));
    assert!(
        lines.len() == 5
            && shots_words(&lines[0]).4 == a
            && lines[1] == format!("shots go {a}")
            && lines[2] == format!("shots off {a}")
            && shots_words(&lines[3]).4 == b
            && lines[4] == format!("shots go {b}"),
        "A's off is kept and sent again, before B's shots ({lines:?})"
    );
    fs::remove_dir_all(&dir_a).unwrap();
    fs::remove_dir_all(&dir_b).unwrap();
}

#[test]
fn an_on_that_comes_during_a_planned_restart_gets_its_tool_line() {
    let rig = Rig::new();
    let (order, dir) = rig.order("late-on", "");
    let h = rig.hands.clone();
    rig.run(
        &["--json", "--frames"],
        GAME_WINDOW_INDEX,
        move |tool, n| match (tool, n) {
            (0, 0) => hlc2(1, 0, 0), // shots
            (0, 1) => {
                h.reply(0, &format!("shots: ready {order}")); // go
                hlc2(2, 0, 0)
            }
            (0, _) => {
                // the stream ends before the reader reads the tool's on, then its off
                h.reply(0, &format!("shots: on {order} 4242 7"));
                h.reply(0, &format!("shots: off {order}"));
                None
            }
            (_, 0..=1) => hlc2(n as u32 + 1, 0, 0),
            _ => stop(),
        },
    );
    rig.hands.orders.stop();
    assert!(
        lines_of(&dir.join("strip.jsonl"), 1).contains(&json!({"tool": 4242, "on_ns": 7})),
        "the tool that started saving is in strip.jsonl"
    );
    fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn a_write_failure_is_the_reason_only_for_its_own_order() {
    // review of #618, round 2: a real replacement. A POST replaces A with B before the next poll
    // of the tool's replies; A's buffered `shots: write` must not become B's reason.
    let rig = Rig::new();
    let (a, dir_a) = rig.order("write-a", "");
    let dir_b = fresh("write-b");
    rig.hands.tape.borrow_mut().answer = true;
    let h = rig.hands.clone();
    let seen = Rc::new(RefCell::new(Vec::<Value>::new()));
    let (s, db) = (seen.clone(), dir_b.clone());
    let b = Rc::new(Cell::new(0));
    let bb = b.clone();
    rig.run(
        &["--json", "--frames"],
        GAME_WINDOW_INDEX,
        move |_, n| match n {
            0..=2 => hlc2(n as u32 % 2 + 1, 0, 0), // A: shots, go, on
            3 => {
                let given = h.orders.start(&format!("dir={}", db.display())).unwrap();
                bb.set(given["order"]["order"].as_u64().unwrap());
                h.reply(0, &format!("shots: write {a} disk full"));
                hlc2(2, 0, 0)
            }
            4 => {
                s.borrow_mut().push(h.orders.status()["reason"].clone());
                hlc2(1, 0, 0)
            }
            5..=7 => hlc2(n as u32 % 2 + 1, 0, 0), // A off; B: shots, go, on
            8 => {
                h.reply(0, &format!("shots: write {} disk full", bb.get()));
                hlc2(1, 0, 0)
            }
            9 => {
                s.borrow_mut().push(h.orders.status()["reason"].clone());
                hlc2(2, 0, 0)
            }
            _ => stop(),
        },
    );
    let b = b.get();
    assert_eq!(
        *seen.borrow(),
        [Value::Null, json!(format!("shots: write {b} disk full"))],
        "the replaced order's write line is ignored; the order in force's is the reason"
    );
    assert!(
        rig.hands.lines(0).contains(&format!("shots go {b}")),
        "B was started on the same tool ({:?})",
        rig.hands.lines(0)
    );
    fs::remove_dir_all(&dir_a).unwrap();
    fs::remove_dir_all(&dir_b).unwrap();
}

// --- the trade area (docs/plans/414-T2.md, steps 1 to 4) ---

/// The trade vector `name` of tests/vectors/trade/.
fn trade_vector(name: &str) -> Value {
    let path = Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../tests/vectors/trade")
        .join(format!("{name}.json"));
    serde_json::from_str(&fs::read_to_string(path).unwrap()).unwrap()
}

/// A capture of the game's window from its top-left corner, `width` x `height` (the stream's crop):
/// the row of seq `seq` at the top from x 0, and under it at y 8 the trade area of the vector
/// `result` (9 bits, 960 squares a line at 2 pixels: a window 1920 wide). What is outside the
/// crop is not in the capture.
fn trade_image(seq: u32, width: usize, height: usize) -> Bitmap {
    let v = trade_vector("result");
    let bytes: Vec<u8> = {
        let s = v["frame"].as_str().unwrap();
        (0..s.len())
            .step_by(2)
            .map(|i| u8::from_str_radix(&s[i..i + 2], 16).unwrap())
            .collect()
    };
    let codes = hellolink_format::trade::squares(&bytes, 9).unwrap();
    let mut cells: String = row_colours(4711, 4, LEVELS, &frame(seq))
        .iter()
        .enumerate()
        .map(|(i, [r, g, b])| format!("{} 0 2 2 {r:.6} {g:.6} {b:.6}\n", i * 2))
        .collect();
    for (k, &code) in codes.iter().enumerate() {
        let [r, g, b] = if k < 9 {
            [code >> 2 & 1, code >> 1 & 1, code & 1].map(f64::from)
        } else {
            [code >> 6, code >> 3 & 7, code & 7].map(|l| 0.29 + f64::from(l) * 0.71 / 7.0)
        };
        cells += &format!(
            "{} {} 2 2 {r:.6} {g:.6} {b:.6}\n",
            k % 960 * 2,
            8 + k / 960 * 2
        );
    }
    Bitmap::new(&render(&cells, 1.0, 0, 0, width, height).unwrap()).unwrap()
}

struct Traded {
    streams: Vec<Vec<String>>,
    /// Each trade block handed on, with the number of the stream it came in (1 the first).
    told: Vec<(usize, Value)>,
    events: Vec<Value>,
}

/// How `traded` runs.
#[derive(Default)]
struct Run {
    /// The place file's text at the start.
    kept: &'static str,
    /// `--display`: the displays only.
    display: bool,
    /// The streams; the last ends the watch, the others fail after 5 frames.
    streams: usize,
    /// The game closes at the first frame.
    ends: bool,
    /// What the capture tool says the window's width is now.
    width_now: Option<i64>,
    /// The game closes while the window's width is listed.
    ends_at_lookup: bool,
}

/// `watch --json --remember PLACE` with `trade_image` frames of each stream's own crop, 5 a stream;
/// a search finds the row in the window, 1920 wide.
fn traded(name: &str, run: Run) -> (Traded, PathBuf) {
    let dir = folder(name);
    let place = dir.join("place.json");
    fs::write(&place, run.kept).unwrap();
    let (clock, out, err) = (Rc::new(Cell::new(0.0)), Buf::default(), Buf::default());
    let mut w = world(&clock, &out, &err);
    w.sleep = sleep_until(&clock, 60.0);
    let running = Rc::new(Cell::new(true));
    let g = running.clone();
    w.game = Box::new(move || Ok(g.get().then_some(1)));
    let (width_now, ends_at_lookup, g) = (run.width_now, run.ends_at_lookup, running.clone());
    w.window_size = Box::new(move |_| {
        if ends_at_lookup {
            g.set(false);
        }
        Ok(width_now.map(|w| (w, 1200)))
    });
    let image = trade_image(1, 1920, 120);
    w.locate = Box::new(move |_, _| {
        Ok(Ok((
            -1,
            1920,
            read_row(&image, None).unwrap().grid.unwrap(),
        )))
    });
    let started = Rc::new(RefCell::new(vec![]));
    let told = Rc::new(RefCell::new(vec![]));
    let (t, st) = (told.clone(), started.clone());
    w.trade = Box::new(move |block, _, _| t.borrow_mut().push((st.borrow().len(), block)));
    let (st, c, seq) = (started.clone(), clock.clone(), Rc::new(Cell::new(0)));
    let (streams, ends) = (run.streams, run.ends);
    w.stream = Box::new(move |command, _| {
        let (command, _) = without_pid(command);
        st.borrow_mut().push(command.clone());
        // the crop: [tool, --window, Wow, stream, index, left, top, width, lines, fps] for the
        // window, [tool, stream, display, left, top, width, lines, fps] for a display
        let at = if command[1] == "--window" { 7 } else { 5 };
        let size = |i: usize| command[i].parse::<usize>().unwrap();
        let (width, height) = (size(at), size(at + 1).min(120));
        // the capture tool refuses a frame over 16,384 pixels wide: no frame
        let refused = width > 16384;
        let (which, c, g, seq) = (st.borrow().len(), c.clone(), running.clone(), seq.clone());
        lazily(move |n| {
            if ends {
                g.set(false); // the game closes as the first stream runs
            }
            c.set(c.get() + 0.1);
            Some(match n {
                _ if refused => Err(Halt::Failed("too wide".into())),
                n if n < 5 => {
                    seq.set(seq.get() + 1); // the row's seq goes on across the streams
                    Ok(Some(trade_image(seq.get(), width, height)))
                }
                _ if which >= streams => Err(Halt::Stop),
                _ => Err(Halt::Failed("gone".into())),
            })
        })
    });
    let mut a = args(if run.display {
        &["--json", "--display"]
    } else {
        &["--json"]
    });
    a.remember = Some(place.clone());
    let _ = follow(&a, &mut w);
    let r = Traded {
        streams: started.take(),
        told: told.take(),
        events: out.events(),
    };
    (r, place)
}

fn kept_place(place: &Path) -> Value {
    serde_json::from_str(&fs::read_to_string(place).unwrap()).unwrap()
}

// --- the aura area (docs/specs/719.md, section 7) ---

/// Object 32 for a window 1920 wide, squares of 2 pixels, the row at (0, 0): two cells.
const AURAS: &str = r#"{"generation":3,"layout":2,"state":"set","side":2,"width":1920,"row":[0,0],"top":22,"cell":[100,2,4],"perRow":9,"cells":[{"unit":"target","filter":"HARMFUL|PLAYER","bar":"time"},{"unit":"player","filter":"HARMFUL","dispel":"Magic","bar":"time"}]}"#;

/// The text of an object 32 that `aura_image_of` packs with a wrong check: it does not unpack.
const UNPACKS_NOT: &str = "unpacks not";

/// The colours of a format 3 row, at 6 bits (as tests/strip3.rs `row_squares`): finder, black
/// level triples, the depth digit 5, the layout square 0 (one lane), the session, the palette,
/// `more` 0, then the frame (docs/specs/232.md, section 6).
fn row_colours3(session: u16, frame: &[u8]) -> Vec<[f64; 3]> {
    use hellolink::strip1::{FINDER, bytes_to_squares};
    let digit = |d: u8| [d >> 2 & 1, d >> 1 & 1, d & 1].map(f64::from);
    let colour = |i: u8| [i / 16, i / 4 % 4, i % 4].map(|c| f64::from(c) / 3.0);
    let mut digits = FINDER.to_vec();
    digits.extend([0; 12]);
    digits.extend([5, 0]);
    let [hi, lo] = session.to_be_bytes();
    digits.extend(&bytes_to_squares(&[0, hi, lo], 3)[2..]);
    let mut out: Vec<[f64; 3]> = digits.into_iter().map(digit).collect();
    out.extend((0..64).map(colour));
    out.extend([0, 0].map(digit));
    out.extend(bytes_to_squares(frame, 6).into_iter().map(colour));
    out
}

/// Object 32 of each frame: its text and its version (a new version is a new manifest).
type Manifests = Rc<dyn Fn(u32) -> (String, u16)>;

/// `AURAS` in every frame, version 1.
fn auras_only() -> Manifests {
    Rc::new(|_: u32| (AURAS.to_string(), 1))
}

/// `aura_image_of` with `AURAS`, version 1.
fn aura_image(seq: u32, width: usize, height: usize) -> Bitmap {
    aura_image_of(seq, width, height, AURAS, 1)
}

/// A capture of the game's window from its top-left corner, `width` x `height` (the stream's
/// crop): the row of seq `seq` with object 32 (`text`, version `version`) in one chunk, and under
/// it the aura area: the marker of layout 2 at y 22, cell 0 at (0, 34) a bar 0.42 full, cell 1 at
/// (208, 34) black.
fn aura_image_of(seq: u32, width: usize, height: usize, text: &str, version: u16) -> Bitmap {
    use hellolink::strip1::{Chunk, Packing, pack_fast, pack_frame, pack_object};
    let mut chunk = Chunk {
        oid: 32,
        version,
        index: 0,
        count: 1,
        data: pack_object(Some(text), Packing::Deflate),
    };
    let colours = if text == UNPACKS_NOT {
        // a whole object whose check is wrong: it does not unpack. A format 3 frame, as HelloLink
        // sends: only format 3 says so (`bad-object`; format 1 drops it unsaid)
        use hellolink_format::three::{self, DIRECTORY, FAST};
        *chunk.data.last_mut().unwrap() ^= 0xFF;
        let [hi, lo] = version.to_be_bytes();
        let c = three::Chunk {
            oid: 32,
            version,
            index: 0,
            count: 1,
            data: &chunk.data,
        };
        let sections: [(u8, &[u8]); 2] = [(FAST, &[0u8; 67]), (DIRECTORY, &[32, hi, lo])];
        let frame = three::pack(4711, 10, u16::try_from(seq).unwrap(), &sections, Some(&c));
        row_colours3(4711, &frame.unwrap())
    } else {
        let frame = pack_frame(4711, seq, 10, &pack_fast(STATE), Some(&chunk)).unwrap();
        row_colours(4711, 4, LEVELS, &frame)
    };
    let mut cells: String = colours
        .iter()
        .enumerate()
        .map(|(i, [r, g, b])| format!("{} 0 2 2 {r:.6} {g:.6} {b:.6}\n", i * 2))
        .collect();
    // the marker: white, grey, then 2 in 8 squares (only the next to last white), 2 x 4 each
    for k in 0..10 {
        let v = if k == 0 || k == 8 { 1.0 } else { 0.5 };
        cells += &format!("{} 22 2 4 {v} {v} {v}\n", k * 2);
    }
    // cell 0: grey, white over its first 84 of 200 pixels; cell 1: black
    cells += "0 34 200 4 0.5 0.5 0.5\n0 34 84 4 1 1 1\n208 34 200 4 0 0 0\n";
    Bitmap::new(&render(&cells, 1.0, 0, 0, width, height).unwrap()).unwrap()
}

/// An aura block handed on: the number of the stream it came in (1 the first), the seq of the
/// frame read last, and the block.
type Told = (usize, u32, Value);

/// `watch --json --remember PLACE` from a band of `lines` lines, `aura_image_of` frames of each
/// stream's own crop with object 32 from `manifests`, 5 a stream; the end of stream `streams`
/// ends the watch (an earlier stream that ends fails). Gives each stream's command and each aura
/// block handed on.
fn aura_run(
    name: &str,
    lines: i64,
    streams: usize,
    manifests: Manifests,
) -> (Vec<Vec<String>>, Vec<Told>) {
    let dir = folder(name);
    let place = dir.join("place.json");
    fs::write(
        &place,
        format!(r#"{{"display": -1, "left": 0, "top": 0, "width": 1920, "lines": {lines}}}"#),
    )
    .unwrap();
    let (clock, out, err) = (Rc::new(Cell::new(0.0)), Buf::default(), Buf::default());
    let mut w = world(&clock, &out, &err);
    w.sleep = sleep_until(&clock, 60.0);
    let image = aura_image(1, 1920, 120);
    w.locate = Box::new(move |_, _| {
        Ok(Ok((
            -1,
            1920,
            read_row(&image, None).unwrap().grid.unwrap(),
        )))
    });
    let started = Rc::new(RefCell::new(vec![]));
    let told = Rc::new(RefCell::new(vec![]));
    let seq = Rc::new(Cell::new(0));
    let (t, st, s) = (told.clone(), started.clone(), seq.clone());
    w.auras = Box::new(move |block| t.borrow_mut().push((st.borrow().len(), s.get(), block)));
    let (st, c) = (started.clone(), clock.clone());
    w.stream = Box::new(move |command, _| {
        let (command, _) = without_pid(command);
        st.borrow_mut().push(command.clone());
        // the window's crop: [tool, --window, Wow, stream, index, left, top, width, lines, fps]
        let size = |i: usize| command[i].parse::<usize>().unwrap();
        let (width, height) = (size(7), size(8).min(120));
        let (which, c, seq, m) = (st.borrow().len(), c.clone(), seq.clone(), manifests.clone());
        lazily(move |n| {
            c.set(c.get() + 0.1);
            Some(match n {
                n if n < 5 => {
                    seq.set(seq.get() + 1);
                    let (text, version) = m(seq.get());
                    let image = aura_image_of(seq.get(), width, height, &text, version);
                    Ok(Some(image))
                }
                _ if which >= streams => Err(Halt::Stop),
                _ => Err(Halt::Failed("gone".into())),
            })
        })
    });
    let mut a = args(&["--json"]);
    a.remember = Some(place);
    let _ = follow(&a, &mut w);
    (started.take(), told.take())
}

/// Every cell of an aura block unknown.
fn aura_unknown(b: &Value) -> bool {
    b["cells"]
        .as_array()
        .unwrap()
        .iter()
        .all(|c| c["there"].is_null())
}

/// The cells of `aura_image_of` read: cell 0 a bar 0.42 full, cell 1 not there.
fn aura_read(b: &Value) -> bool {
    let cells = b["cells"].as_array().unwrap();
    b["at"].is_f64()
        && cells.len() == 2
        && cells[0]["there"] == true
        && (cells[0]["fill"].as_f64().unwrap() - 0.42).abs() <= 0.03
        && cells[1] == json!({"there": false})
}

#[test]
fn a_window_stream_reads_the_aura_area_once_its_manifest_comes_and_grows_to_its_band() {
    let (streams, told) = aura_run("aura-band", 6, 2, auras_only());
    // object 32 comes in the first frame: the trade area's band (18 lines) and the aura area's,
    // (22 + 2 rows x 6 x 2) + 1 = 47 lines, 48 in whole points, in one resize
    let lines: Vec<&str> = streams.iter().map(|s| s[8].as_str()).collect();
    assert_eq!(lines, ["6", "48"], "{streams:?}");
    assert!(
        told.first()
            .is_some_and(|(stream, seq, b)| *stream == 1 && *seq == 1 && aura_unknown(b)),
        "the frame that brings object 32 gives its block; the 6-line band holds no cell: {told:?}"
    );
    let read: Vec<&Value> = told
        .iter()
        .filter(|(stream, _, _)| *stream == 2)
        .map(|(_, _, b)| b)
        .collect();
    assert!(
        !read.is_empty(),
        "the area's band streamed: blocks handed on"
    );
    for b in read {
        assert!(b["generation"] == 3 && aura_read(b), "the cells read: {b}");
    }
}

#[test]
fn an_object_32_that_is_not_a_whole_manifest_drops_the_held_one() {
    // section 7: a new version of object 32 replaces the held manifest whole; one that is not a
    // whole manifest leaves none held, so `/state` has no `auras` until a whole one comes: a bar
    // that is neither `time` nor `stacks`, a `failed` that is not text (review of #732), and a
    // whole new version that does not unpack (`bad-object`, review of #732)
    let cases = [
        ("bar", r#""bar":"fill""#),
        ("null", r#""bar":"time","failed":null"#),
        ("false", r#""bar":"time","failed":false"#),
        ("unpack", ""),
    ];
    for (name, bar) in cases {
        let bad = match bar {
            "" => UNPACKS_NOT.to_string(),
            bar => AURAS.replacen(r#""bar":"time""#, bar, 1),
        };
        assert_ne!(bad, AURAS);
        let manifests: Manifests = Rc::new(move |seq: u32| match seq {
            1 | 2 => (AURAS.to_string(), 1),
            _ => (bad.clone(), 2),
        });
        let (_, told) = aura_run(&format!("aura-bad-{name}"), 48, 1, manifests);
        assert!(
            told.iter()
                .any(|(_, seq, b)| *seq == 2 && b["generation"] == 3 && aura_read(b)),
            "{name}: the whole manifest reads ({told:?})"
        );
        let after: Vec<&Value> = told
            .iter()
            .filter(|(_, seq, _)| *seq >= 3)
            .map(|(_, _, b)| b)
            .collect();
        assert_eq!(after, [&Value::Null], "{name}: dropped at seq 3: {told:?}");
    }
}

#[test]
fn a_frame_that_brings_a_new_manifest_reads_by_it_at_once() {
    // section 6: the frame that brings `stale`, `off` or a new generation gives no reading of
    // the old manifest, also when no frame comes after it
    let new = |state: &str, generation: u64| {
        let generation = format!(r#""generation":{generation}"#);
        AURAS
            .replace(r#""state":"set""#, &format!(r#""state":"{state}""#))
            .replace(r#""generation":3"#, &generation)
    };
    let cases = [("stale", 3), ("off", 3), ("set", 4)];
    for (state, generation) in cases {
        let text = new(state, generation);
        // seq 1 and 2 bring `AURAS`; seq 3 on the new manifest, version 2
        let manifests: Manifests = Rc::new(move |seq: u32| match seq {
            1 | 2 => (AURAS.to_string(), 1),
            _ => (text.clone(), 2),
        });
        let (streams, told) = aura_run(&format!("aura-{state}-{generation}"), 48, 1, manifests);
        assert_eq!(streams.len(), 1, "the band holds the area: no resize");
        let at = |seq: u32| -> Vec<&Value> {
            told.iter()
                .filter(|(_, s, _)| *s == seq)
                .map(|(_, _, b)| b)
                .collect()
        };
        assert!(
            !at(2).is_empty() && at(2).iter().all(|b| b["generation"] == 3 && aura_read(b)),
            "{state} {generation}: the frame before reads by the old manifest ({told:?})"
        );
        let turn = at(3);
        assert!(!turn.is_empty(), "{state} {generation}: seq 3's block");
        for b in turn {
            let right = match state {
                "set" => b["generation"] == 4 && aura_read(b),
                _ => b["generation"] == 3 && aura_unknown(b),
            };
            assert!(right, "{state} {generation}: seq 3 by its manifest: {b}");
        }
    }
}

#[test]
fn a_window_stream_reads_the_trade_area_and_grows_once_to_its_band() {
    let (r, place) = traded(
        "trade-band",
        Run {
            kept: r#"{"display": -1, "left": 0, "top": 0, "width": 1920, "lines": 6}"#,
            streams: 2,
            ..Run::default()
        },
    );
    // 960 squares a line: ceil(4000 / 960) = 5 lines of 2 pixels under the row's top + 8
    assert!(
        r.streams.len() == 2 && r.streams[1][4..9] == ["0", "0", "0", "1920", "18"],
        "one resize: the window again on the band ({:?})",
        r.streams
    );
    let v = trade_vector("result");
    assert!(
        !r.told.is_empty()
            && r.told
                .iter()
                .all(|(stream, t)| *stream == 2 && t["header"]["seq"] == v["header"]["seq"]),
        "the trade block is handed on with the frame's header, once the band is streamed ({:?})",
        r.told.first()
    );
    assert!(
        r.told[0].1["messages"][0]["kind"] == "result",
        "with its message ({})",
        r.told[0].1
    );
    assert_eq!(
        kept_place(&place),
        json!({"display": -1, "left": 0, "top": 0, "width": 1920, "lines": 18}),
        "the band is kept for the next run"
    );
    assert!(
        r.events.iter().filter(|e| e["kind"] == "state").count() >= 5,
        "HelloLink's states go on through the resize"
    );
    // a run that starts from a place with the band needs no resize
    let (r, _) = traded(
        "trade-band-kept",
        Run {
            kept: r#"{"display": -1, "left": 0, "top": 0, "width": 1920, "lines": 18}"#,
            streams: 1,
            ..Run::default()
        },
    );
    assert!(
        r.streams.len() == 1 && !r.told.is_empty(),
        "a band big enough: no resize ({:?})",
        r.streams
    );
}

#[test]
fn a_remembered_crop_takes_the_window_s_width_from_the_tool() {
    // review of #438: a place kept when the window was narrower (here 1600) is not the window's
    // width now (1920, as the tool lists it): the band grows to it, and the area reads
    let (r, place) = traded(
        "trade-width",
        Run {
            kept: r#"{"display": -1, "left": 0, "top": 0, "width": 1600, "lines": 6}"#,
            streams: 2,
            width_now: Some(1920),
            ..Run::default()
        },
    );
    assert!(
        r.streams.len() == 2 && r.streams[1][7] == "1920" && !r.told.is_empty(),
        "the window's width now: 960 squares a line ({:?}, {} told)",
        r.streams,
        r.told.len()
    );
    assert_eq!(kept_place(&place)["width"], 1920);
}

#[test]
fn a_new_search_keeps_the_band_of_the_run() {
    // review of #438: the remembered band of 30 lines fails; the search finds the row at the top,
    // whose band is 18 lines: the stream and the place keep 30
    let (r, place) = traded(
        "trade-search",
        Run {
            kept: r#"{"display": -1, "left": 0, "top": 0, "width": 1920, "lines": 30}"#,
            streams: 2,
            ..Run::default()
        },
    );
    assert!(
        r.streams.len() == 2 && r.streams[1][4..9] == ["0", "0", "0", "1920", "30"],
        "the band never shrinks in a run ({:?})",
        r.streams
    );
    assert_eq!(kept_place(&place)["lines"], 30);
}

#[test]
fn a_game_that_closes_before_the_resize_gets_no_second_stream() {
    let (r, _) = traded(
        "trade-band-game",
        Run {
            kept: r#"{"display": -1, "left": 0, "top": 0, "width": 1920, "lines": 6}"#,
            streams: 2,
            ends: true,
            ..Run::default()
        },
    );
    assert_eq!(
        r.streams.len(),
        1,
        "the resize goes through the game-checked start: no second stream"
    );
}

#[test]
fn a_display_stream_reads_no_trade_area() {
    let (r, _) = traded(
        "trade-display",
        Run {
            kept: r#"{"display": 1, "left": 0, "top": 0, "width": 1920, "lines": 30}"#,
            display: true,
            streams: 1,
            ..Run::default()
        },
    );
    // #475: the trade block says why no area is read, once, with no header from the display
    assert!(
        r.streams.len() == 1
            && r.told.len() == 1
            && r.told[0].1["why"] == TRADE_ON_DISPLAY
            && r.told[0].1["header"].is_null(),
        "the trade strip is read from the window only, and the block says so ({:?}, {:?})",
        r.streams,
        r.told
    );
}

#[test]
fn a_game_that_closes_while_the_width_is_listed_gets_no_stream() {
    // review of #438, round 2: the list may wait seconds between the game check and the stream
    let (r, _) = traded(
        "trade-width-game",
        Run {
            kept: r#"{"display": -1, "left": 0, "top": 0, "width": 1920, "lines": 18}"#,
            streams: 1,
            ends_at_lookup: true,
            ..Run::default()
        },
    );
    assert!(
        r.streams.is_empty(),
        "no stream for a game that ended during the list ({:?})",
        r.streams
    );
}

#[test]
fn a_crop_that_never_showed_the_row_is_not_kept_in_the_band() {
    // review of #438, round 2: a remembered crop too wide for the capture tool gives no frame; the
    // search's band is streamed and kept, not grown to that crop
    let (r, place) = traded(
        "trade-band-bad",
        Run {
            kept: r#"{"display": -1, "left": 0, "top": 0, "width": 20000, "lines": 18}"#,
            streams: 2,
            ..Run::default()
        },
    );
    assert!(
        r.streams.len() == 2 && r.streams[1][4..9] == ["0", "0", "0", "1920", "18"],
        "the search's band ({:?})",
        r.streams
    );
    assert_eq!(kept_place(&place)["width"], 1920);
}

// --- #651: the reader is live within 1 s of the strip's first frame after a game start ---

/// The game's window, 1280 x 200, cut to the band `[x, y, w, h]` from its top-left corner, as a
/// stream of that band gives it (#651): the row of seq `seq` from x 0 at line `row` of the
/// window, when it lies inside the band; else no row.
#[expect(
    clippy::cast_sign_loss,
    reason = "a test value: the band's width, never below 0"
)]
fn window_cut(seq: u32, row: Option<i64>, [x, y, w, h]: [i64; 4]) -> Bitmap {
    let cells: String = match row.filter(|&r| r >= y && r + 2 <= y + h) {
        Some(r) => row_colours(4711, 4, LEVELS, &frame(seq))
            .iter()
            .enumerate()
            .map(|(i, [cr, cg, cb])| {
                format!(
                    "{} {} 2 2 {cr:.6} {cg:.6} {cb:.6}\n",
                    i as i64 * 2 - x,
                    r - y
                )
            })
            .collect(),
        None => String::new(),
    };
    Bitmap::new(&render(&cells, 1.0, 0, 0, w as usize, h as usize).unwrap()).unwrap()
}

/// Whether the band `[x, y, w, h]` shows the row at line `row` of the window.
fn shows(row: Option<i64>, [_, y, _, h]: [i64; 4]) -> bool {
    row.is_some_and(|r| r >= y && r + 2 <= y + h)
}

/// `watch --json` with World::find on (#651), on the game's window of 1280 x 200: each tool gives
/// a frame of its band each 1/60 s, the row at the window's line `row(t)` (None: no row), until
/// `end` on the clock. A look at the window sees the row as `row(t)` says too. `each(hands, tool,
/// n)` runs before each frame. The clock and the seq of the first frame of a stream that showed the
/// row.
fn find_run(
    rig: &Rig,
    words: &[&str],
    row: impl Fn(f64) -> Option<i64> + 'static,
    end: f64,
    mut each: impl FnMut(&Hands, usize, usize) + 'static,
) -> Option<(f64, u32)> {
    rig.find.set(true);
    rig.size.set((1280, 200));
    let row: Rc<dyn Fn(f64) -> Option<i64>> = Rc::new(row);
    *rig.window_row.borrow_mut() = row.clone();
    let h = rig.hands.clone();
    let first = Rc::new(Cell::new(None));
    let (f, seq) = (first.clone(), Rc::new(Cell::new(0u32)));
    rig.run(words, GAME_WINDOW_INDEX, move |tool, n| {
        each(&h, tool, n);
        h.advance(1.0 / 60.0);
        if h.now() > end {
            return stop();
        }
        let (band, at) = (h.band(tool), row(h.now()));
        seq.set(seq.get() + 1);
        if shows(at, band) && f.get().is_none() {
            f.set(Some((h.now(), seq.get())));
        }
        Some(Ok(Some(window_cut(seq.get(), at, band))))
    });
    first.get()
}

/// The `band` lines that tool `tool` was sent, with the clock when each was taken.
fn band_lines(rig: &Rig, tool: usize) -> Vec<(f64, String)> {
    let t = rig.hands.tape.borrow();
    t.sent_at[tool]
        .iter()
        .zip(&t.lines[tool])
        .filter(|(_, l)| l.starts_with("band "))
        .map(|(at, l)| (*at, l.clone()))
        .collect()
}

/// The clock at the first `state` event.
fn first_state(rig: &Rig) -> Option<f64> {
    rig.told
        .borrow()
        .iter()
        .find(|(_, e)| e["kind"] == "state")
        .map(|(at, _)| *at)
}

/// The command of a stream of the whole window, 1280 x 200, with --shots (#651).
const WHOLE: [&str; 10] = [
    "--window", "Wow", "--shots", "stream", "0", "0", "0", "1280", "200", "60",
];

#[test]
fn a_game_start_finds_the_row_with_one_tool_and_is_live_at_the_strip_s_first_frame() {
    // the rectangle that the search's stream of the same row has: the row's band must equal it
    let old = Rig::new();
    old.size.set((1280, 200));
    old.run(&["--json"], GAME_WINDOW_INDEX, |_, _| stop());
    let want = numbers(&old.commands()[0]);
    let rig = Rig::new();
    let first = find_run(
        &rig,
        &["--json"],
        |t| (t >= 2.0).then_some(0),
        4.0,
        |_, _, _| {},
    );
    let commands = rig.commands();
    assert_eq!(
        commands.len(),
        1,
        "one tool start from the window's listing to live ({commands:?})"
    );
    assert_eq!(
        commands[0][1..],
        WHOLE,
        "the stream starts on the whole window, with --shots"
    );
    let bands: Vec<String> = band_lines(&rig, 0).into_iter().map(|(_, l)| l).collect();
    assert_eq!(
        bands,
        [format!(
            "band {} {} {} {}",
            want[1], want[2], want[3], want[4]
        )],
        "the stream stays on the whole window while its frames show no row (round 2 of #655: \
         no find band); then one band line: the row's band, the rectangle of the search's stream"
    );
    let (b, _) = first.expect("the strip was shown");
    let c = first_state(&rig);
    assert!(
        c.is_some_and(|c| c <= b && b - c < 1.0),
        "the first state is the look's that saw the row: before the stream's first strip frame, \
         within 1 s (strip at {b}, state at {c:?})"
    );
}

#[test]
fn no_stream_of_the_game_s_window_starts_before_a_look_sees_the_row() {
    // #651, the redesign: on both Macs, 8 to 9 Dec 2026, each window stream started during the
    // game's load ended with macOS's error. The addon draws its row only once the game's UI is
    // up, so the row is the only sign of the load's end: the looks at the window come back to
    // back (each one's captures are its only bound: no pause, no clock), and the window's own
    // stream starts at the look that sees the row. Here the load ends at 8 s.
    let rig = Rig::new();
    let first = find_run(
        &rig,
        &["--json"],
        |t| (t >= 8.0).then_some(0),
        12.0,
        |_, _, _| {},
    );
    let looks = rig.window_looks.borrow().clone();
    let gaps: Vec<f64> = looks.windows(2).map(|w| w[1].0 - w[0].0).collect();
    assert!(
        looks.len() == 17
            && looks
                .iter()
                .all(|&(_, size, _, _)| size == Some((1280, 200)))
            && gaps.iter().all(|g| (g - LOOK_TAKES).abs() < 1e-9),
        "a look each LOOK_TAKES s from 0 to 8 s, back to back, each with the reader's listing of \
         the window ({looks:?})"
    );
    assert_eq!(
        rig.lists.get(),
        looks.len(),
        "one listing for each look: the look lists the window no more"
    );
    let starts = rig.hands.tape.borrow().starts.clone();
    assert!(
        starts.len() == 1 && rig.commands()[0][1..] == WHOLE && (8.0..8.2).contains(&starts[0]),
        "one stream: the window's own, once the look at 8 s saw the row ({starts:?})"
    );
    let err = rig.err.text();
    let notes = start_notes(&err);
    let (b, _) = first.expect("the strip was shown");
    assert!(
        notes.len() == 1 && (8.0..=b).contains(&notes[0].1) && notes[0].2 == LOOK_SEQ.to_string(),
        "the strip's first frame and its seq are the look's that saw the row ({notes:?}; the \
         stream showed the strip at {b})"
    );
    assert_eq!(
        looks_notes(&err),
        [(17, 17, 0)],
        "the looks of the start, said with its note ({err})"
    );
}

#[test]
fn a_moved_strip_is_found_in_the_start_s_whole_window_frame() {
    let rig = Rig::new();
    find_run(&rig, &["--json"], |_| Some(100), 2.0, |_, _, _| {});
    let bands = band_lines(&rig, 0);
    let lines = bands
        .first()
        .and_then(|(_, l)| l.strip_prefix("band 0 0 1280 "))
        .and_then(|n| n.parse::<i64>().ok());
    assert!(
        bands.len() == 1 && lines.is_some_and(|n| (104..=200).contains(&n)),
        "a row at line 100 is read in the first frame, of the whole window: one band line, to the \
         row's band ({bands:?})"
    );
    assert!(
        rig.commands().len() == 1 && first_state(&rig).is_some(),
        "one tool, and live ({:?})",
        rig.commands()
    );
}

#[test]
fn a_remembered_place_starts_no_stream_and_no_band() {
    let text = r#"{"display": -1, "left": 0, "top": 98, "width": 1280, "lines": 6}"#;
    let place = folder("651-remembered").join("place.json");
    fs::write(&place, text).unwrap();
    let rig = Rig::new();
    let words = ["--json", "--remember", place.to_str().unwrap()];
    find_run(
        &rig,
        &words,
        |t| (t >= 2.0).then_some(100),
        4.0,
        |_, _, _| {},
    );
    let bands: Vec<String> = band_lines(&rig, 0).into_iter().map(|(_, l)| l).collect();
    assert!(
        rig.commands().len() == 1 && rig.commands()[0][1..] == WHOLE,
        "a remembered place starts no stream of its own: the whole window first ({:?})",
        rig.commands()
    );
    let lines = bands
        .first()
        .and_then(|l| l.strip_prefix("band 0 0 1280 "))
        .and_then(|n| n.parse::<i64>().ok());
    assert!(
        bands.len() == 1 && lines.is_some_and(|n| (104..=200).contains(&n)),
        "no band from the remembered place (round 2 of #655): one band line, to the row's band \
         ({bands:?})"
    );
    assert!(first_state(&rig).is_some(), "the row is found: live");
    assert_eq!(
        fs::read_to_string(&place).unwrap(),
        text,
        "--remember seeds --display only: a find run neither takes nor writes the place"
    );
}

#[test]
fn a_strip_that_comes_later_and_lower_than_the_top_64_lines_is_found() {
    // round 2 of #655, P1 1: a loading screen first, then the strip at line 120
    let rig = Rig::new();
    let first = find_run(
        &rig,
        &["--json"],
        |t| (t >= 2.0).then_some(120),
        4.0,
        |_, _, _| {},
    );
    let bands = band_lines(&rig, 0);
    let lines = bands
        .first()
        .and_then(|(_, l)| l.strip_prefix("band 0 0 1280 "))
        .and_then(|n| n.parse::<i64>().ok());
    assert!(
        bands.len() == 1 && lines.is_some_and(|n| (124..=200).contains(&n)),
        "the whole window until a frame shows the row: one band line, to the row's band \
         ({bands:?})"
    );
    let (b, _) = first.expect("the strip was shown");
    let c = first_state(&rig);
    assert!(
        rig.commands().len() == 1 && c.is_some_and(|c| c <= b && b - c < 1.0),
        "one tool, live from the look that saw the row, within 1 s before the stream's first \
         strip frame (strip at {b}, state at {c:?})"
    );
}

#[test]
fn a_late_band_answer_holds_the_switch() {
    // round 2 of #655, P2: the frames of the row's band come 2 frames before its `band: on`
    let rig = Rig::new();
    rig.hands.tape.borrow_mut().ack_after = 3;
    // the seq and the time of each frame of the band, not of the whole window (one tool: its
    // frame n has seq n + 1)
    let banded = Rc::new(RefCell::new(Vec::<(u64, f64)>::new()));
    let b = banded.clone();
    find_run(
        &rig,
        &["--json"],
        |t| (t >= 1.0).then_some(0),
        3.0,
        move |h, tool, n| {
            if h.band(tool)[3] != 200 {
                b.borrow_mut().push((n as u64 + 1, h.now() + 1.0 / 60.0));
            }
        },
    );
    let acked = rig.hands.tape.borrow().acked_at.clone();
    let early: Vec<u64> = banded
        .borrow()
        .iter()
        .filter(|&&(_, at)| acked.first().is_some_and(|&a| at < a))
        .map(|&(seq, _)| seq)
        .collect();
    let states: Vec<(f64, u64)> = rig
        .told
        .borrow()
        .iter()
        .filter(|(_, e)| e["kind"] == "state")
        .map(|(at, e)| (*at, e["seq"].as_u64().unwrap()))
        .collect();
    assert!(
        acked.len() == 1
            && !early.is_empty()
            && states.iter().any(|&(at, _)| at > acked[0])
            && states.iter().all(|(_, seq)| !early.contains(seq)),
        "no frame of the row's band is read before its `band: on` (said at {acked:?}; the band's \
         frames before it {early:?}; states {states:?})"
    );
    assert_eq!(rig.commands().len(), 1, "one tool");
}

#[test]
fn the_trade_area_s_band_is_asked_on_the_same_stream_and_a_refused_one_is_not_asked_again() {
    // round 2 of #655, P2: the row moves from line 0 to line 10 inside its band of 22 lines; the
    // trade area then needs 32 lines
    for refused in [false, true] {
        let rig = Rig::new();
        if refused {
            let mut t = rig.hands.tape.borrow_mut();
            t.refuse_band.push("band 0 0 1280 32".into());
        }
        find_run(
            &rig,
            &["--json"],
            |t| Some(if t < 2.0 { 0 } else { 10 }),
            4.0,
            |_, _, _| {},
        );
        let bands = band_lines(&rig, 0);
        let lines: Vec<&str> = bands.iter().map(|(_, l)| l.as_str()).collect();
        assert!(
            lines == ["band 0 0 1280 22", "band 0 0 1280 32"] && rig.commands().len() == 1,
            "the row's band, then the trade area's, once, on the same tool (refused: {refused}; \
             {bands:?}; {:?})",
            rig.commands()
        );
        let late = rig
            .told
            .borrow()
            .iter()
            .filter(|(at, e)| e["kind"] == "state" && *at > bands[1].0 + 0.1)
            .count();
        assert!(
            late > 0,
            "the states go on after the trade area's band line (refused: {refused})"
        );
        let shown = rig.hands.band(0);
        assert_eq!(
            shown[3],
            if refused { 22 } else { 32 },
            "the band in use (refused: {refused})"
        );
    }
}

#[test]
fn a_tool_that_does_not_know_the_band_line_leaves_the_row_to_the_looks() {
    // round 2 of #655, P2: an older tool answers the `band` line as a line it does not know
    let rig = Rig::new();
    rig.hands.tape.borrow_mut().no_band = true;
    find_run(
        &rig,
        &["--json"],
        |t| (t >= 1.0).then_some(0),
        3.0,
        |_, _, _| {},
    );
    let commands = rig.commands();
    let err = rig.err.text();
    assert!(
        commands.len() == 2
            && !commands[1].contains(&"--shots".to_string())
            && rig.looks.borrow().len() == 1,
        "the search by one-frame looks, and its band-only stream ({commands:?})"
    );
    assert!(
        err.contains("the capture tool: control: not understood: band 0 0 1280 22\n"),
        "said on stderr ({err})"
    );
}

/// Whether each stream of the game's window with `--shots` started just after a look at the
/// window that saw the row: the last look before the start, since the start before it, was given
/// a listed size, gave the row, and was of the game process that runs at the start (#651: no
/// stream before a look sees the row; review of #665: a look of another process is not the
/// start's).
fn a_seeing_look_before_each_window_start(rig: &Rig) -> bool {
    let looks = rig.window_looks.borrow().clone();
    let (starts, commands) = (rig.hands.tape.borrow().starts.clone(), rig.commands());
    let mut last = f64::NEG_INFINITY;
    starts
        .iter()
        .zip(&commands)
        .filter(|(_, c)| c.contains(&"--shots".to_string()))
        .all(|(&at, _)| {
            let seeing = |&(l, size, pid, gave): &WindowLook| {
                l >= last && size.is_some() && gave == Gave::Row && pid == rig.hands.pid(at)
            };
            let seen = looks.iter().rfind(|l| l.0 <= at).is_some_and(seeing);
            last = at;
            seen
        })
}

#[test]
fn a_stream_that_ends_before_its_first_frame_is_a_failed_start() {
    let rig = Rig::new();
    rig.find.set(true);
    rig.size.set((1280, 200));
    let h = rig.hands.clone();
    rig.run(&["--json"], GAME_WINDOW_INDEX, move |_, _| {
        if h.now() > 5.0 {
            return stop();
        }
        None
    });
    let (starts, commands) = (rig.hands.tape.borrow().starts.clone(), rig.commands());
    assert!(
        commands.len() > 3
            && commands.iter().all(|c| c[1..] == WHOLE)
            && rig.looks.borrow().is_empty()
            && a_seeing_look_before_each_window_start(&rig),
        "each failed start goes back to a look at the window, and the next stream is the \
         window's own again, after the look; never the search by one-frame looks (#651, the \
         row first) ({:?})",
        &starts[..starts.len().min(6)]
    );
    let err = rig.err.text();
    assert!(
        err.contains("the stream ended before its first frame"),
        "said ({err})"
    );
}

#[test]
fn a_stream_of_layout_records_only_is_a_failed_start() {
    // round 2 of #655, P1 3: no restart after 3 s of layout records without a try counted
    let rig = Rig::new();
    rig.find.set(true);
    rig.size.set((1280, 200));
    let h = rig.hands.clone();
    rig.run(&["--json"], GAME_WINDOW_INDEX, move |_, _| {
        if h.now() > 60.0 {
            return stop();
        }
        h.advance(0.1);
        layout()
    });
    let (starts, commands) = (rig.hands.tape.borrow().starts.clone(), rig.commands());
    let gaps: Vec<f64> = starts.windows(2).map(|w| w[1] - w[0]).collect();
    let looks = rig.looks.borrow().clone();
    assert!(
        starts.len() > 3
            && gaps.iter().all(|g| (5.0..5.3).contains(g))
            && commands.iter().all(|c| c[1..] == WHOLE)
            && looks.is_empty()
            && a_seeing_look_before_each_window_start(&rig),
        "layout records only: no frame in 5 s, a failed start; then a look at the window at once \
         (it sees the row) and the window's own stream again, with no pause; never the search \
         ({starts:?}, {looks:?})"
    );
}

#[test]
fn a_geometry_refusal_lists_the_window_again_and_starts_again() {
    // round 2 of #655, P1 4: the window shrank between its listing and the tool's start
    let rig = Rig::new();
    rig.find.set(true);
    rig.size.set((1280, 200));
    rig.hands.tape.borrow_mut().exit = Some(1);
    let (size, h, seq) = (rig.size.clone(), rig.hands.clone(), Rc::new(Cell::new(0)));
    rig.run(&["--json"], GAME_WINDOW_INDEX, move |tool, _| {
        if tool == 0 {
            size.set((1200, 180));
            return Some(Err(Halt::Failed(
                "shots: band outside window (exit 1)".into(),
            )));
        }
        h.advance(1.0 / 60.0);
        if h.now() > 2.0 {
            return stop();
        }
        seq.set(seq.get() + 1);
        Some(Ok(Some(window_cut(seq.get(), Some(0), h.band(tool)))))
    });
    let commands = rig.commands();
    assert!(
        commands.len() == 2
            && commands[1][1..]
                == [
                    "--window", "Wow", "--shots", "stream", "0", "0", "0", "1200", "180", "60"
                ]
            && rig.looks.borrow().is_empty(),
        "a refused geometry: the window listed again, and its whole new size streamed; no look \
         ({commands:?})"
    );
    let window_looks = rig.window_looks.borrow().clone();
    assert!(
        window_looks
            .last()
            .is_some_and(|l| l.1 == Some((1200, 180)))
            && a_seeing_look_before_each_window_start(&rig),
        "each start just after a look that saw the row, the second at the new size (review of \
         #665, P2 6: {window_looks:?})"
    );
    assert!(first_state(&rig).is_some(), "live on the second tool");
}

/// `window_cut` as a `--shots` tool sends it: HLC2, selected for `order` (0: none) at
/// `display_ns` (0: none).
fn cut_hlc2(seq: u32, row: Option<i64>, band: [i64; 4], order: u64, display_ns: u64) -> Item {
    let image = window_cut(seq, row, band);
    let mut out = b"HLC2".to_vec();
    out.extend((image.width as u32).to_le_bytes());
    out.extend((image.height as u32).to_le_bytes());
    out.extend(0u32.to_le_bytes());
    out.extend(display_ns.to_le_bytes());
    out.extend(order.to_le_bytes());
    for y in 0..image.height {
        for x in 0..image.width {
            let [r, g, b] = image.rgb(x as f64, y as f64).unwrap();
            out.extend([b, g, r, 255]);
        }
    }
    Some(Ok(Some(parsed(&out))))
}

#[test]
fn the_find_s_selected_frames_keep_their_lines_in_strip_jsonl() {
    // round 2 of #655, P1 6: a frame of the find, read or not, has its line, with nulls when it
    // did not decode (docs/specs/409.md, section 7)
    let rig = Rig::new();
    rig.find.set(true);
    rig.size.set((1280, 200));
    let (order, dir) = rig.order("651-find-strip", "");
    rig.hands.tape.borrow_mut().answer = true;
    let h = rig.hands.clone();
    rig.run(
        &["--json", "--frames"],
        GAME_WINDOW_INDEX,
        move |tool, n| {
            h.advance(1.0 / 60.0);
            let (band, ns) = (h.band(tool), 1000 + n as u64);
            match (tool, n) {
                // the order's start: shots, ready, go and on, on frames of no order
                (0, 0..=2) => cut_hlc2(n as u32 + 1, None, band, 0, 0),
                (0, 3) => cut_hlc2(4, None, band, order, ns), // the find, no row
                (0, 4) => cut_hlc2(5, Some(0), band, order, ns), // the find, the row: its band asked
                (0, 5) => cut_hlc2(6, Some(0), band, order, ns), // the row's band
                _ => stop(),
            }
        },
    );
    rig.hands.orders.stop();
    let strip = lines_of(&dir.join("strip.jsonl"), 4);
    let frames: Vec<(Value, Value)> = strip
        .iter()
        .filter(|l| l.get("display_ns").is_some())
        .map(|l| (l["display_ns"].clone(), l["seq"].clone()))
        .collect();
    assert_eq!(
        frames,
        [
            (json!(1003), Value::Null),
            (json!(1004), json!(5)),
            (json!(1005), json!(6))
        ],
        "a line for each selected frame: the find's too, with null when no row decoded \
         ({strip:?})"
    );
    fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn a_refused_row_band_is_a_failed_start_and_the_window_is_listed_again() {
    let rig = Rig::new();
    rig.hands
        .tape
        .borrow_mut()
        .refuse_band
        .push("band 0 0 1280 22".into());
    find_run(
        &rig,
        &["--json"],
        |t| (t >= 1.0).then_some(0),
        3.0,
        |_, _, _| {},
    );
    // round 1 of the review of #655: a refused band is a geometry refusal, not "no row": the
    // stream is a failed start, and the next one lists the window again and asks the band again
    let (refused, asked) = (band_lines(&rig, 0), band_lines(&rig, 1));
    let commands = rig.commands();
    assert!(
        [&refused, &asked]
            .iter()
            .all(|b| b.len() == 1 && b[0].1 == "band 0 0 1280 22")
            && commands.len() == 2
            && commands.iter().all(|c| c.iter().any(|w| w == "--shots")),
        "a refused band: one ask on each tool, the second tool on the window again \
         ({refused:?}, {asked:?}, {commands:?})"
    );
    let states: Vec<(f64, Value)> = rig
        .told
        .borrow()
        .iter()
        .filter(|(_, e)| e["kind"] == "state")
        .cloned()
        .collect();
    assert!(
        states.first().is_some_and(|(_, e)| e["seq"] == LOOK_SEQ)
            && states.iter().any(|(at, _)| *at > asked[0].0),
        "the first state is the look's that saw the row; the states go on after the accepted \
         band ({states:?}, {asked:?})"
    );
}

#[test]
fn a_stream_with_no_first_frame_in_30_s_goes_back_to_the_looks_at_once() {
    let rig = Rig::new();
    rig.find.set(true);
    rig.size.set((1280, 200));
    // the game ends at 100 s and starts again at 104 s
    rig.hands.gone.set(100.0);
    rig.hands.back.set(104.0);
    let h = rig.hands.clone();
    rig.run(&["--json"], GAME_WINDOW_INDEX, move |_, _| {
        if h.now() > 120.0 {
            return stop();
        }
        h.advance(0.5);
        Some(Ok(None)) // no frame
    });
    let starts = rig.hands.tape.borrow().starts.clone();
    let before: Vec<f64> = starts.iter().copied().filter(|&s| s < 100.0).collect();
    let gaps: Vec<f64> = before.windows(2).map(|w| w[1] - w[0]).collect();
    assert!(
        before.len() >= 4 && gaps.iter().all(|g| (30.0..30.6).contains(g)),
        "no first frame in 30 s: a look and a new start at once, no pause ({starts:?})"
    );
    // the live fault of 8 Dec 2026 (reader 6c90d83): after 3 failed starts the reader waited for
    // a game event and stayed blind while the game ran. #660 then searched by one-frame looks,
    // whose pauses saw the strip late (the mini, 9 Dec 2026 at 00:29: B at 62.08 s). Now each
    // failure goes back to the looks at the window at once, with no count and no search.
    let commands = rig.commands();
    let looks = rig.looks.borrow().clone();
    assert!(
        commands.iter().all(|c| c[1..] == WHOLE)
            && looks.is_empty()
            && a_seeing_look_before_each_window_start(&rig),
        "each failure: a look at the window, then its own stream; never the search ({starts:?}, \
         {looks:?})"
    );
    assert!(
        starts
            .iter()
            .zip(&commands)
            .any(|(&at, c)| (104.0..107.0).contains(&at) && c[1..] == WHOLE),
        "the game's next start streams the whole window again ({starts:?}, {commands:?})"
    );
}

#[test]
fn a_slow_start_after_a_silence_is_waited_for_and_starts_no_more_streams() {
    // the mini, 22 Dec 2026, 07:17:50 to 07:19:08: the stream went silent, and macOS's capture
    // service then needed 6 to 8 s for the first frame of each new stream. The reader gave each
    // one 5 s: it stopped three streams just before their first frames, restarted the service, and
    // was blind for 78 s.
    let rig = service_rig();
    let (h, seq) = (rig.hands.clone(), Cell::new(0));
    rig.run(&["--json"], GAME_WINDOW_INDEX, move |tool, n| {
        if h.now() > 60.0 {
            return stop();
        }
        // the first tool: 1 s of frames, then silence; each later one: silent for 8 s
        if (tool == 0 && n >= 60) || (tool > 0 && n < 16) {
            h.advance(0.5);
            return Some(Ok(None));
        }
        good(&h, &seq, tool)
    });
    let starts = rig.hands.tape.borrow().starts.clone();
    let restarts = rig.restarts.borrow().clone();
    assert!(
        starts.len() == 2 && restarts.is_empty(),
        "one new stream after the silence, and no restart of the service ({starts:?}, \
         {restarts:?})"
    );
    assert!(
        live_after(&rig, starts[1] + 8.0) && answers(&rig).is_empty(),
        "the new stream's first frame is live, and no failure came before it"
    );
}

#[test]
fn a_start_that_opens_at_17_s_gives_its_frame_with_no_second_start() {
    // the mini, 23 Dec 2026, 11:16:07 to 11:17:47: macOS's capture service opened the first new
    // stream 16.8 s after it was asked. The reader gave each stream 15 s: it left three, which
    // opened 0.4 to 1.6 s later, restarted the service, and had no frame for 100 s.
    let rig = service_rig();
    let (h, seq) = (rig.hands.clone(), Cell::new(0));
    rig.run(&["--json"], GAME_WINDOW_INDEX, move |tool, n| {
        if h.now() > 60.0 {
            return stop();
        }
        if n < 34 {
            h.advance(0.5); // 17 s with no frame, at each start
            return Some(Ok(None));
        }
        good(&h, &seq, tool)
    });
    let starts = rig.hands.tape.borrow().starts.clone();
    let restarts = rig.restarts.borrow().clone();
    assert!(
        starts.len() == 1 && restarts.is_empty() && answers(&rig).is_empty(),
        "one start, no failure and no restart of the service ({starts:?}, {restarts:?})"
    );
    assert!(
        live_after(&rig, starts[0] + 17.0),
        "its first frame is live"
    );
}

/// A run of 50 s whose first tool gives 1 s of frames and is then silent. `quiet` runs at
/// each silent turn of it; `later(tool, n)` gives each later tool's items (None: a good frame).
fn after_a_silence(
    rig: &Rig,
    quiet: impl Fn(&Hands) + 'static,
    later: impl Fn(&Hands, usize, usize) -> Option<Item> + 'static,
) {
    let (h, seq) = (rig.hands.clone(), Cell::new(0));
    rig.run(&["--json"], GAME_WINDOW_INDEX, move |tool, n| {
        if h.now() > 50.0 {
            return stop();
        }
        if tool == 0 && n >= 60 {
            h.advance(0.5);
            quiet(&h);
            return Some(Ok(None));
        }
        let given = (tool > 0).then(|| later(&h, tool, n)).flatten();
        given.unwrap_or_else(|| good(&h, &seq, tool))
    });
}

/// The clock at each look at the game's window.
fn looked_at(rig: &Rig) -> Vec<f64> {
    rig.window_looks.borrow().iter().map(|l| l.0).collect()
}

#[test]
fn after_a_silence_the_window_s_stream_starts_with_no_look() {
    // the mini, 22 Dec 2026, 04:16:48 to 04:17:11: the stream went silent, the look before the new
    // stream took 11 s, and the stream's own start 4 s more
    let rig = service_rig();
    after_a_silence(&rig, |_| {}, |_, _, _| None);
    let (starts, looks) = (rig.hands.tape.borrow().starts.clone(), looked_at(&rig));
    assert!(
        starts.len() == 2 && looks.len() == 1 && looks[0] < starts[0] && rig.lists.get() == 2,
        "one look, before the first stream; the second starts after its listing only ({starts:?}, \
         looks {looks:?}, {} listings)",
        rig.lists.get()
    );
    assert!(
        rig.commands()[1][1..] == WHOLE && live_after(&rig, 25.0),
        "it starts on the whole window, and stays live ({:?})",
        rig.commands()
    );
}

#[test]
fn a_stream_with_no_look_that_shows_no_row_gives_way_to_the_looks_at_its_first_frame() {
    // the game loads another place, or shows its character screen: the same process, no row
    let rig = service_rig();
    after_a_silence(
        &rig,
        |_| {},
        |h, tool, _| {
            (tool == 1).then(|| {
                h.advance(1.0 / 60.0);
                Some(Ok(Some(window_cut(1, None, h.band(tool)))))
            })
        },
    );
    let (starts, looks) = (rig.hands.tape.borrow().starts.clone(), looked_at(&rig));
    assert!(
        starts.len() == 3
            && looks.len() == 2
            && looks[1] > starts[1]
            && starts[2] - starts[1] < 0.5
            && live_after(&rig, 25.0),
        "left at its first frame, then a look and a stream ({starts:?}, looks {looks:?})"
    );
}

#[test]
fn a_stream_with_no_look_that_gives_no_frame_is_a_failed_start_and_a_look_comes_next() {
    let rig = service_rig();
    after_a_silence(
        &rig,
        |_| {},
        |h, tool, _| {
            (tool == 1).then(|| {
                h.advance(0.5);
                Some(Ok(None))
            })
        },
    );
    let (starts, looks) = (rig.hands.tape.borrow().starts.clone(), looked_at(&rig));
    assert!(
        starts.len() == 3
            && looks.len() == 2
            && looks[1] > starts[1] + 29.9
            && rig.restarts.borrow().is_empty()
            && live_after(&rig, 45.0),
        "one failure, then a look and a stream; no restart of the service ({starts:?}, looks \
         {looks:?})"
    );
    let said = answers(&rig);
    assert!(
        said.len() == 1 && said[0].1 == "no frame in 30 s",
        "the failure is counted, and its end is said ({said:?})"
    );
}

#[test]
fn a_new_game_process_after_a_silence_gets_its_look_first() {
    // the game is another process during the listing that follows the silence
    let rig = service_rig();
    rig.list_takes.set(1.0);
    after_a_silence(&rig, |h| h.restart.set(h.now() + 0.6), |_, _, _| None);
    let starts = rig.hands.tape.borrow().starts.clone();
    assert!(
        starts.len() == 2
            && starts[1] > rig.hands.restart.get()
            && a_seeing_look_before_each_window_start(&rig),
        "the new process's stream after a look of its own ({starts:?}, looks {:?})",
        rig.window_looks.borrow()
    );
}

#[test]
fn a_row_that_is_gone_while_the_frames_come_gets_its_look_first() {
    // no silence: the capture works, and the row went away
    let rig = service_rig();
    find_run(
        &rig,
        &["--json"],
        |t| (!(2.0..8.0).contains(&t)).then_some(0),
        12.0,
        |_, _, _| {},
    );
    let starts = rig.hands.tape.borrow().starts.clone();
    assert!(
        starts.len() == 2 && starts[1] >= 8.0 && a_seeing_look_before_each_window_start(&rig),
        "the looks wait for the row, as before ({starts:?}, looks {:?})",
        rig.window_looks.borrow()
    );
}

#[test]
fn a_window_not_listed_yet_is_waited_for_and_then_streamed() {
    let rig = Rig::new();
    rig.find.set(true);
    rig.size.set((1280, 200));
    rig.no_row.set(true);
    rig.listed_from.set(10.0);
    rig.run(&["--json"], GAME_WINDOW_INDEX, |_, _| stop());
    let starts = rig.hands.tape.borrow().starts.clone();
    assert!(
        starts.len() == 1 && (10.0..12.5).contains(&starts[0]) && rig.commands()[0][1..] == WHOLE,
        "the window's stream starts once the window is listed ({starts:?}, {:?})",
        rig.commands()
    );
    assert!(
        rig.lists.get() >= 5,
        "the window is listed again at each turn of the search ({} lists)",
        rig.lists.get()
    );
    let looks = rig.looks.borrow().clone();
    assert!(
        looks.is_empty(),
        "no display is read under 60 s with no listing ({looks:?})"
    );
}

#[test]
fn a_window_not_listed_for_60_s_leaves_the_row_to_the_displays() {
    let rig = Rig::new();
    rig.find.set(true);
    rig.size.set((1280, 200));
    rig.no_row.set(true);
    rig.listed_from.set(1.0e9);
    rig.run(&["--json"], GAME_WINDOW_INDEX, |_, _| stop());
    let looks = rig.looks.borrow().clone();
    assert!(
        !looks.is_empty() && (60.0..63.0).contains(&looks[0]),
        "the displays are read after 60 s with no listing, not before ({looks:?})"
    );
    assert!(
        rig.hands.tape.borrow().starts.is_empty(),
        "no window is streamed while it is not listed"
    );
}

#[test]
fn the_capture_tool_s_other_stderr_lines_are_notes() {
    let rig = Rig::new();
    find_run(
        &rig,
        &["--json"],
        |t| (t >= 1.0).then_some(0),
        2.0,
        |h, tool, n| {
            if (tool, n) == (0, 0) {
                h.reply(0, "control: not understood: zap");
            }
        },
    );
    let err = rig.err.text();
    assert!(
        err.contains("the capture tool: control: not understood: zap\n"),
        "a line of the tool's stderr is a note ({err})"
    );
    assert!(
        first_state(&rig).is_some() && !err.contains("the capture tool: band:"),
        "a `band:` answer is no note ({err})"
    );
}

/// The start notes: the times of the window's listing, of the strip's first frame and its seq,
/// and of the first state.
fn start_notes(err: &str) -> Vec<(f64, f64, String, f64)> {
    err.lines()
        .filter_map(|l| l.strip_prefix("start: the game's window listed at "))
        .map(|rest| {
            let (a, rest) = rest.split_once(" s, the strip's first frame at ").unwrap();
            let (b, rest) = rest.split_once(" s (seq ").unwrap();
            let (s, rest) = rest.split_once("), the first decided state at ").unwrap();
            let c = rest.split(' ').next().unwrap();
            (
                a.parse().unwrap(),
                b.parse().unwrap(),
                s.to_string(),
                c.parse().unwrap(),
            )
        })
        .collect()
}

#[test]
fn each_game_start_gives_one_start_note() {
    let rig = Rig::new();
    // the game ends at 20 s and starts again at 30 s
    rig.hands.gone.set(20.0);
    rig.hands.back.set(30.0);
    let first = find_run(
        &rig,
        &["--json"],
        |t| (t >= 2.0).then_some(0),
        40.0,
        |_, _, _| {},
    );
    let err = rig.err.text();
    let notes = start_notes(&err);
    let (b, _) = first.expect("the strip was shown");
    assert_eq!(notes.len(), 2, "one note at each game start ({notes:?})");
    // the looks at the window see the row from 2 s; the strip's first frame is the look's (#651)
    let (a0, b0, s0, c0) = notes[0].clone();
    assert!(
        a0 < 0.5
            && (2.0..=b).contains(&b0)
            && s0 == LOOK_SEQ.to_string()
            && c0 >= b0
            && c0 - b0 < 1.0,
        "the first start: listed at once; the strip's first frame and its seq from the look that \
         saw the row, before the stream's first frame; live within 1 s ({:?}; the stream showed \
         the strip at {b})",
        notes[0]
    );
    let (a1, b1, _, c1) = notes[1].clone();
    assert!(
        a1 >= 30.0 && b1 >= a1 && c1 >= b1 && c1 - b1 < 1.0,
        "the second start: its own times ({:?})",
        notes[1]
    );
    assert_eq!(
        looks_notes(&err),
        [(5, 5, 0), (1, 1, 0)],
        "each start note has its looks: 4 with no row and the one that saw it (0 to 2 s); then 1 \
         ({err})"
    );
}

/// The counts of each looks note: the looks at the game's window of a game start, up to its
/// first decided state, those with a frame and those that failed (#651, the CPU measure of the
/// redesign; review of #665).
fn looks_notes(err: &str) -> Vec<(usize, usize, usize)> {
    err.lines()
        .filter_map(|l| l.strip_prefix("looks: "))
        .map(|rest| {
            let (counts, _) = rest
                .split_once(" failed) at the game's window before the first decided state")
                .unwrap();
            let (looks, counts) = counts.split_once(" (").unwrap();
            let (framed, failed) = counts.split_once(" with a frame, ").unwrap();
            (
                looks.parse().unwrap(),
                framed.parse().unwrap(),
                failed.parse().unwrap(),
            )
        })
        .collect()
}

/// The time of the stream's first frame fed to the watcher (D) of each start note, in either
/// form; None when the note has none.
fn fed_at(err: &str) -> Vec<Option<f64>> {
    err.lines()
        .filter(|l| l.starts_with("start: "))
        .map(|l| {
            l.split_once("the stream's first frame fed at ")
                .and_then(|(_, rest)| rest.split(' ').next())
                .and_then(|d| d.parse().ok())
        })
        .collect()
}

#[test]
fn the_look_that_sees_the_row_gives_the_first_state_at_once() {
    // the mini at 02:51 on 9 Dec 2026 (7933174): C - B was 4.08 s. The look that saw the row
    // had decoded its frame, but the first state waited for the window's own stream: its start,
    // its first frame and the row's band. Now the look's row is the first state (C is B), and
    // the start note gives D, the stream's first frame fed, so the stream's start is measured.
    let rig = Rig::new();
    let first = find_run(
        &rig,
        &["--json"],
        |t| (t >= 2.0).then_some(0),
        4.0,
        |_, _, _| {},
    );
    let (b, _) = first.expect("the stream showed the strip");
    let told = rig.told.borrow().clone();
    let state = told.iter().find(|(_, e)| e["kind"] == "state").cloned();
    let err = rig.err.text();
    let notes = start_notes(&err);
    assert!(
        state
            .as_ref()
            .is_some_and(|(at, e)| e["seq"] == LOOK_SEQ && *at < b)
            && notes.len() == 1
            && (notes[0].3 - notes[0].1).abs() < 0.01,
        "the first state is the look's row, before the stream's first frame; C is B ({state:?}; \
         the stream showed the strip at {b}; {notes:?})"
    );
    assert!(
        told.iter().all(|(_, e)| e["kind"] != "stale"),
        "the state stays fresh while the stream starts and its band switches ({told:?})"
    );
    let d = fed_at(&err);
    assert!(
        d.len() == 1 && d[0].is_some_and(|d| (d - b).abs() < 0.01),
        "D is the stream's first frame fed: its whole window's frame with the row, at {b} ({d:?}; \
         {err})"
    );
}

#[test]
fn a_look_s_row_gives_its_aura_block_at_the_time_the_look_got_it() {
    // review of #732's redesign: the look's row has no capture at hand, so its aura block has
    // every cell unknown. The look's steps after the row came (a record's write: 0.5 s here)
    // and the game check after the look (up to 2 s: 1 s here) take time, and the block's `at`
    // is still the clock when the row came (redesign note 2 on #732). The system clock jumps
    // 100 s after the row came: `at` is the Unix time at the row's receipt, taken before the
    // jump (review of #732 at cf3fc3c)
    let rig = Rig::new();
    rig.check_takes.set(1.0);
    rig.look_after_note.set(0.5);
    rig.unix_jump.set(100.0);
    *rig.look_image.borrow_mut() = Some(aura_image(LOOK_SEQ, 1920, 120));
    let _ = find_run(
        &rig,
        &["--json"],
        |t| (t >= 2.0).then_some(0),
        30.0,
        |_, _, _| {},
    );
    let auras = rig.auras.borrow();
    let (told, block) = auras.first().expect("the look's row gives an aura block");
    assert!(
        block["generation"] == 3 && aura_unknown(block),
        "no capture at hand: every cell unknown ({block})"
    );
    let age = told - block["at"].as_f64().unwrap();
    assert!(
        (age - 101.5).abs() < 0.05,
        "the steps after the row came and the jump (101.5 s): {age} ({block})"
    );
}

#[test]
fn a_look_whose_frame_did_not_decode_leaves_the_first_state_to_the_stream() {
    // the look sees the row (its squares), but its frame does not decode: no state from it. The
    // stream's first frame of the whole window with the row gives the first state, before the
    // row's band is on (its `band: on` comes 3 frames late here).
    let rig = Rig::new();
    rig.look_undecoded.set(true);
    rig.hands.tape.borrow_mut().ack_after = 3;
    let first = find_run(
        &rig,
        &["--json"],
        |t| (t >= 2.0).then_some(0),
        4.0,
        |_, _, _| {},
    );
    let (b, _) = first.expect("the stream showed the strip");
    let c = first_state(&rig);
    let acked = rig.hands.tape.borrow().acked_at.clone();
    assert!(
        c.is_some_and(|c| c >= b && c - b < 0.01 && acked.len() == 1 && c < acked[0]),
        "the first state is the stream's first frame of the whole window, before the band is on \
         (state at {c:?}, strip at {b}, band on at {acked:?})"
    );
}

#[test]
fn the_waiting_text_says_why_the_window_is_not_listed() {
    // the mini at 02:51 on 9 Dec 2026: "not listed" came back after the window was listed, and
    // the notes could not tell a listing that took too long from a window that was gone. The
    // listing's reason is now in the waiting text.
    let rig = Rig::new();
    rig.listed_from.set(3.0);
    *rig.unlisted_why.borrow_mut() = Some("no list in 3 s".into());
    find_run(&rig, &["--json"], |_| Some(0), 6.0, |_, _, _| {});
    let why = whys(&rig.out.events());
    let starts = rig.hands.tape.borrow().starts.clone();
    // the listings at 0 and 2 s fail; the one at 4 s lists the window, and its look sees the row
    assert!(
        why.contains(&"the game's window is not listed yet (no list in 3 s)".to_string())
            && starts.len() == 1
            && (4.0..4.5).contains(&starts[0]),
        "the waiting text gives the listing's reason; the stream starts after the first listing \
         that lists the window ({why:?}; starts {starts:?})"
    );
}

#[test]
fn the_looks_note_gives_the_times_of_the_listings_and_the_looks() {
    // each listing takes 0.25 s and each look 0.5 s (0.1 s for the one that sees the row): the
    // looks at 0.25, 1.0 and 1.75 s miss, the one at 2.5 s sees the row
    let rig = Rig::new();
    rig.list_takes.set(0.25);
    find_run(
        &rig,
        &["--json"],
        |t| (t >= 2.0).then_some(0),
        4.0,
        |_, _, _| {},
    );
    let err = rig.err.text();
    let note: Vec<&str> = err.lines().filter(|l| l.starts_with("looks: ")).collect();
    assert_eq!(
        note,
        [
            "looks: 4 (4 with a frame, 0 failed) at the game's window before the first decided \
          state, 1.60 s in all, the longest 0.50 s; listings: 4 (0 not listed), 1.00 s in all, \
          the longest 0.25 s"
        ],
        "the count, the total and the longest of the looks and of the listings ({err})"
    );
}

#[test]
fn a_game_that_ends_while_the_look_s_state_is_told_gets_no_stream() {
    // review of #669, P1 1: the look's state is told before the stream starts, and the telling
    // can wait (the output, the slot file's lock). The game ends during it: no stream of the
    // ended game starts (as #348 and #438 for a listing or a look).
    let rig = Rig::new();
    rig.gone_at_state.set(true);
    find_run(
        &rig,
        &["--json"],
        |t| (t >= 2.0).then_some(0),
        8.0,
        |_, _, _| {},
    );
    let told = rig.told.borrow().clone();
    let first = told.iter().find(|(_, e)| e["kind"] == "state").cloned();
    let commands = rig.commands();
    assert!(
        first.as_ref().is_some_and(|(_, e)| e["seq"] == LOOK_SEQ) && commands.is_empty(),
        "the look's state is told, and the game that ended meanwhile gets no stream ({first:?}; \
         {commands:?})"
    );
}

#[test]
fn d_is_the_reader_s_clock_when_the_frame_is_fed() {
    // review of #669, P1 3: the stream's frame is received, then the stream's own game check
    // (each 2 s) can take seconds before the frame is fed. D is the feed's time, not the
    // receive's. Here each game check takes 0.5 s, and the stream's first frame comes 2.5 s
    // after its start, so the check runs between its receive and its feed. The look's frame
    // does not decode: the stream's frame gives the first state, and D is that state's time.
    let rig = Rig::new();
    rig.look_undecoded.set(true);
    rig.check_takes.set(0.5);
    let first = find_run(
        &rig,
        &["--json"],
        |t| (t >= 2.0).then_some(0),
        12.0,
        |h, _, n| {
            if n == 0 {
                h.advance(2.5); // a slow first frame
            }
        },
    );
    let (received, _) = first.expect("the stream showed the strip");
    let c = first_state(&rig);
    let d = fed_at(&rig.err.text());
    assert!(
        d.len() == 1
            && d[0]
                .is_some_and(|d| d - received >= 0.49 && c.is_some_and(|c| (c - d).abs() < 0.01)),
        "D is the feed's time, after the game check that came after the receive (received at \
         {received}, state at {c:?}, D {d:?})"
    );
}

#[test]
fn a_start_with_no_stream_says_so_in_its_start_note() {
    // review of #669, P1 4: with no capture tool, the screenshots' fall-back reads the row; no
    // stream runs, so the start note has "no stream" in place of D, at the first state
    let (clock, out, err) = (Rc::new(Cell::new(0.0)), Buf::default(), Buf::default());
    let mut w = world(&clock, &out, &err);
    w.capture_tool = Box::new(|_| Err("no tool".into()));
    let (c, mut seq) = (clock.clone(), 0);
    w.screencapture = Box::new(move |_| {
        c.set(c.get() + 0.3);
        if c.get() > 3.0 {
            return Err(Halt::Stop);
        }
        seq += 1;
        Ok(Some(display_image(seq)))
    });
    follow(&args(&["--json"]), &mut w).unwrap();
    let text = err.text();
    let notes: Vec<&str> = text.lines().filter(|l| l.starts_with("start: ")).collect();
    assert!(
        notes.len() == 1 && notes[0].ends_with(", no stream") && !notes[0].contains(" fed at "),
        "one start note, with no stream in place of D ({text})"
    );
}

#[test]
fn whole_window_frames_keep_the_state_fresh_while_the_band_switches_slowly() {
    // review of #669, P2 5: the tool keeps the whole window for 4 s after the `band` line (more
    // than the 3 s of `stale` for format 1), with a new seq in each frame. Each frame of the
    // whole window whose row decoded is fed, so no `stale` comes before the band is on.
    let rig = Rig::new();
    rig.hands.tape.borrow_mut().switch_after = 240;
    find_run(
        &rig,
        &["--json"],
        |t| (t >= 2.0).then_some(0),
        8.0,
        |_, _, _| {},
    );
    let acked = rig.hands.tape.borrow().acked_at.clone();
    let told = rig.told.borrow().clone();
    let first = first_state(&rig);
    let stale: Vec<f64> = told
        .iter()
        .filter(|(_, e)| e["kind"] == "stale")
        .map(|(at, _)| *at)
        .collect();
    assert!(
        acked.len() == 1 && first.is_some_and(|c| acked[0] - c > 3.5) && stale.is_empty(),
        "no `stale` while the whole window is streamed for 4 s before the band is on (first \
         state at {first:?}, band on at {acked:?}, stale at {stale:?})"
    );
}

/// The strip's first frame (B) and the first decided state (C) of each start note, in either
/// form (the window listed, or the search with no listing).
fn strip_and_state(err: &str) -> Vec<(f64, f64)> {
    err.lines()
        .filter(|l| l.starts_with("start: "))
        .map(|l| {
            let at = |key: &str| -> f64 {
                let (_, rest) = l.split_once(key).unwrap();
                rest.split(' ').next().unwrap().parse().unwrap()
            };
            let b = if l.contains("the strip's first frame at ") {
                at("the strip's first frame at ")
            } else {
                at("showed the strip at ")
            };
            (b, at("the first decided state at "))
        })
        .collect()
}

#[test]
fn the_start_note_s_strip_time_takes_the_least_queue_delay_seen() {
    // the mini at 23:37 on 8 Dec 2026 (47b9c74): the note gave B 51.67 s and C 51.45 s. The
    // first frame with a display time had waited long in the queue; the later strip frame had
    // not. Here the first frame (no row) is read 5 s after its display time, and each strip frame
    // after it 0.01 s after its own
    let rig = Rig::new();
    let h = rig.hands.clone();
    rig.run(&["--json"], GAME_WINDOW_INDEX, move |_, n| {
        h.advance(1.0 / 60.0);
        if h.now() > 10.0 {
            return stop();
        }
        // a display time on a clock 1000 s ahead of the test's, `delay` s before the read
        let ns = |delay: f64| {
            std::time::Duration::from_secs_f64(h.now() + 1000.0 - delay).as_nanos() as u64
        };
        match n {
            0 => torn(0, ns(5.0)),
            _ => hlc2(n as u32, 0, ns(0.01)),
        }
    });
    let err = rig.err.text();
    let notes = strip_and_state(&err);
    assert!(
        notes.len() == 1 && first_state(&rig).is_some(),
        "one start note ({notes:?}; {err})"
    );
    let (b, c) = notes[0];
    assert!(
        b <= c && c - b < 1.0,
        "B is the strip frame's display time plus the least queue delay seen (0.01 s), not the \
         first frame's 5 s: B {b} s is at or before C {c} s"
    );
}

#[test]
fn a_tool_that_refuses_shots_leaves_the_search_to_the_looks() {
    let rig = Rig::new();
    rig.find.set(true);
    rig.size.set((1280, 200));
    rig.hands.tape.borrow_mut().exit = Some(1);
    rig.run(&["--json"], GAME_WINDOW_INDEX, |tool, _| match tool {
        0 => Some(Err(Halt::Failed(
            "usage: strip_capture --window <application> list | stream 0 <x> <y> ...".into(),
        ))),
        _ => stop(),
    });
    let commands = rig.commands();
    assert!(
        commands.len() == 2
            && commands[0][1..] == WHOLE
            && !commands[1].contains(&"--shots".to_string())
            && rig.looks.borrow().len() == 1,
        "an old tool: the search by one-frame looks, and its band-only stream ({commands:?})"
    );
    assert!(
        rig.err.text().contains("the capture tool refused --shots"),
        "said on stderr ({})",
        rig.err.text()
    );
}

#[test]
fn a_still_picture_while_the_find_runs_keeps_the_stream() {
    // round 3 of #655, P1 1: a login or loading screen gives one frame, then no new sample for
    // more than 3 s; the strip shows after that
    let rig = Rig::new();
    rig.find.set(true);
    rig.size.set((1280, 200));
    let (h, seq) = (rig.hands.clone(), Rc::new(Cell::new(0)));
    rig.run(&["--json"], GAME_WINDOW_INDEX, move |tool, n| {
        if h.now() > 8.0 {
            return stop();
        }
        if n > 0 && h.now() < 5.0 {
            h.advance(0.1);
            return Some(Ok(None)); // a still picture: no new sample
        }
        h.advance(1.0 / 60.0);
        seq.set(seq.get() + 1);
        let row = (h.now() >= 5.0).then_some(0);
        Some(Ok(Some(window_cut(seq.get(), row, h.band(tool)))))
    });
    let commands = rig.commands();
    assert!(
        commands.len() == 1 && commands[0][1..] == WHOLE,
        "a still picture is no failure: one tool start ({commands:?})"
    );
    assert!(
        rig.told
            .borrow()
            .iter()
            .any(|(at, e)| e["kind"] == "state" && *at >= 5.0),
        "live from the stream once the strip shows, on the same tool"
    );
}

#[test]
fn row_band_refusals_are_failed_starts_at_once_and_each_goes_back_to_the_looks() {
    // round 3 of #655, P1 2: each tool shows the row once, then no new sample; each refuses the
    // row's band. The game ends at 6 s and starts again at 9 s.
    let rig = Rig::new();
    rig.find.set(true);
    rig.size.set((1280, 200));
    rig.hands.tape.borrow_mut().refuse_band = vec!["band 0 0 1280 22".to_string(); 10];
    rig.hands.gone.set(6.0);
    rig.hands.back.set(9.0);
    let h = rig.hands.clone();
    rig.run(&["--json"], GAME_WINDOW_INDEX, move |tool, n| {
        if h.now() > 12.0 {
            return stop();
        }
        if n > 0 {
            h.advance(0.1);
            return Some(Ok(None));
        }
        h.advance(1.0 / 60.0);
        Some(Ok(Some(window_cut(1, Some(0), h.band(tool)))))
    });
    let starts = rig.hands.tape.borrow().starts.clone();
    let gaps: Vec<f64> = starts.windows(2).map(|w| w[1] - w[0]).collect();
    assert!(
        starts.len() >= 4 && gaps[..3].iter().all(|&g| g < 1.0),
        "a refusal is a failed start at once, with no wait for another frame ({starts:?})"
    );
    let commands = rig.commands();
    assert!(
        commands.iter().all(|c| c[1..] == WHOLE)
            && rig.looks.borrow().is_empty()
            && a_seeing_look_before_each_window_start(&rig),
        "each refused start goes back to a look at the window at once, then its own stream; no \
         count and never the search ({starts:?}, {commands:?})"
    );
    assert!(
        starts
            .iter()
            .zip(&commands)
            .any(|(&at, c)| (9.0..11.5).contains(&at) && c[1..] == WHOLE),
        "the game's next start streams the whole window again ({starts:?}, {commands:?})"
    );
}

#[test]
fn interrupted_window_streams_go_back_to_the_looks_and_the_row_is_live_on_the_window_s_own_stream()
{
    // the MacBook Pro, 8 Dec 2026 at 18:14 (reader 6c90d83): the window's first 3 streams ended
    // within 1.3 s of its listing with macOS's error. The mini, 9 Dec 2026 at 00:29: each stream
    // during the game's load ended so too. Now each failure goes back to the looks at the window,
    // and the row is live on the window's own stream, with no search.
    let rig = Rig::new();
    rig.find.set(true);
    rig.size.set((1280, 200));
    let (h, seq) = (rig.hands.clone(), Rc::new(Cell::new(0)));
    rig.run(&["--json"], GAME_WINDOW_INDEX, move |tool, _| {
        h.advance(1.0 / 60.0);
        if h.now() > 5.0 {
            return stop();
        }
        if tool < 3 {
            return interrupted();
        }
        seq.set(seq.get() + 1);
        Some(Ok(Some(window_cut(seq.get(), Some(0), h.band(tool)))))
    });
    let (commands, starts) = (rig.commands(), rig.hands.tape.borrow().starts.clone());
    assert!(
        commands.len() == 4
            && commands.iter().all(|c| c[1..] == WHOLE)
            && rig.looks.borrow().is_empty()
            && rig.window_looks.borrow().len() == 4
            && a_seeing_look_before_each_window_start(&rig),
        "3 failed window starts, each followed by a look and the window's own stream again \
         ({starts:?}, {commands:?})"
    );
    assert!(
        first_state(&rig).is_some_and(|c| c < 1.0),
        "the row live on the window's own stream, while the game runs"
    );
    let err = rig.err.text();
    assert!(
        !err.contains("the search by one-frame looks"),
        "no fall-back to the search ({err})"
    );
}

/// The error of macOS in the live fault of 8 Dec 2026, as a failed stream.
fn interrupted() -> Item {
    Some(Err(Halt::Failed(
        "the capture tool: Failed during stream due to application connection being interrupted"
            .into(),
    )))
}

#[test]
fn a_new_game_process_starts_again_from_the_looks_with_its_own_start_note() {
    // review of #659 and #662: the game is a new process from 10 s, with no check between that
    // saw it not running. Its window's stream ends at the restart (macOS's error), and the new
    // game's window shows the row from 13 s only. The new process id clears the last start: its
    // own times and looks (#651)
    let rig = Rig::new();
    rig.find.set(true);
    rig.size.set((1280, 200));
    rig.hands.restart.set(10.0);
    *rig.window_row.borrow_mut() =
        Rc::new(|t: f64| ((1.0..10.0).contains(&t) || t >= 13.0).then_some(0));
    let (h, seq) = (rig.hands.clone(), Rc::new(Cell::new(0)));
    rig.run(&["--json"], GAME_WINDOW_INDEX, move |tool, _| {
        h.advance(1.0 / 60.0);
        if h.now() > 16.0 {
            return stop();
        }
        if (10.0..13.0).contains(&h.now()) {
            return interrupted();
        }
        seq.set(seq.get() + 1);
        Some(Ok(Some(window_cut(seq.get(), Some(0), h.band(tool)))))
    });
    let (commands, starts) = (rig.commands(), rig.hands.tape.borrow().starts.clone());
    assert!(
        commands.len() == 2
            && commands.iter().all(|c| c[1..] == WHOLE)
            && (1.0..1.5).contains(&starts[0])
            && (13.0..13.5).contains(&starts[1])
            && a_seeing_look_before_each_window_start(&rig),
        "the window's own stream after a look that saw the row, at each game start; none while \
         the new game's window shows no row ({starts:?}, {commands:?})"
    );
    let err = rig.err.text();
    let notes = start_notes(&err);
    assert!(
        notes.len() == 2 && notes[1].0 >= 10.0 && notes[1].1 >= 13.0,
        "the new process has its own start note ({notes:?})"
    );
    assert_eq!(
        looks_notes(&err),
        [(3, 3, 0), (7, 7, 0)],
        "each start counts its own looks: 0 to 1 s, then 10 to 13 s ({err})"
    );
}

#[test]
fn a_look_of_the_last_game_process_starts_no_stream_of_the_new_one() {
    // review of #665, P1 1: a look of process 1 sees the row at 5 s, and the game is a new
    // process when that look ends. The look is not the new process's: its window is listed and
    // looked at again, and the stream starts just after a look of the new process.
    let rig = Rig::new();
    rig.hands.restart.set(5.05);
    find_run(
        &rig,
        &["--json"],
        |t| (t >= 5.0).then_some(0),
        8.0,
        |_, _, _| {},
    );
    let looks = rig.window_looks.borrow().clone();
    let starts = rig.hands.tape.borrow().starts.clone();
    assert!(
        starts.len() == 1 && starts[0] > 5.1 && a_seeing_look_before_each_window_start(&rig),
        "one stream, just after a look of the new process that saw the row ({starts:?}, \
         {looks:?})"
    );
    let err = rig.err.text();
    let notes = start_notes(&err);
    assert!(
        notes.len() == 1 && notes[0].1 > 5.1 && notes[0].2 == LOOK_SEQ.to_string(),
        "one start note, with the strip's first frame from the new process's look ({notes:?})"
    );
    assert_eq!(
        looks_notes(&err),
        [(1, 1, 0)],
        "the new process's own looks: the one that saw the row ({err})"
    );
}

#[test]
fn a_refused_shots_of_the_last_game_process_starts_no_band_only_stream_of_the_new_one() {
    // review of #665, P1 1, and of #666, P2 6: a stream of the search (as `--frames` with an order
    // gives it) whose tool refuses --shots goes on band-only (a refused window's own stream
    // searches instead). The game is a new process at that refusal: the band-only stream prepared
    // for process 1 is dropped, and the new process's stream comes after a search of its own
    // (review of #662). With the band-only stream kept, no search comes after the restart.
    let rig = Rig::new();
    let (_, dir) = rig.order("refused-new-process", "");
    rig.hands.tape.borrow_mut().exit = Some(1);
    let h = rig.hands.clone();
    rig.run(
        &["--json", "--frames"],
        GAME_WINDOW_INDEX,
        move |tool, n| match (tool, n) {
            (0, _) => {
                h.advance(1.0);
                h.restart.set(h.now());
                Some(Err(Halt::Failed(
                    "usage: strip_capture --window <application> list | stream 0 <x> <y> ..."
                        .into(),
                )))
            }
            (_, 0) => hlc1(1),
            _ => stop(),
        },
    );
    let (commands, starts) = (rig.commands(), rig.hands.tape.borrow().starts.clone());
    let restart = rig.hands.restart.get();
    let searches = rig.looks.borrow().clone();
    assert!(
        commands.len() == 2 && commands[0].contains(&"--shots".to_string()),
        "a --shots tool of the search, then one more tool ({commands:?})"
    );
    assert!(
        searches.iter().any(|&l| l >= restart && l <= starts[1]),
        "a search of the new process before its first stream ({starts:?}, restart at {restart}, \
         searches {searches:?})"
    );
    fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn a_search_of_the_last_game_process_starts_no_stream_of_the_new_one() {
    // review of #666, P1 1: the search takes 1 s, and the game is a new process in its middle.
    // Its place is the last process's: no stream of it. The new process's stream comes after a
    // search of its own.
    let rig = Rig::new();
    rig.size.set((1280, 200));
    rig.search_takes.set(1.0);
    rig.hands.restart.set(0.5);
    let (h, seq) = (rig.hands.clone(), Rc::new(Cell::new(0)));
    rig.run(&["--json"], GAME_WINDOW_INDEX, move |tool, _| {
        h.advance(1.0 / 60.0);
        if h.now() > 5.0 {
            return stop();
        }
        seq.set(seq.get() + 1);
        Some(Ok(Some(window_cut(seq.get(), Some(0), h.band(tool)))))
    });
    let starts = rig.hands.tape.borrow().starts.clone();
    let searches = rig.looks.borrow().clone();
    assert!(
        !starts.is_empty()
            && searches.first() == Some(&0.0)
            && searches.iter().any(|&l| l >= 0.5 && l < starts[0]),
        "the first stream after a search that began after the restart ({starts:?}, searches \
         {searches:?})"
    );
}

#[test]
fn a_stream_that_sees_a_new_game_process_is_left_for_the_looks() {
    // review of #666, P1 1: the window's own stream runs, and the game is a new process at 3 s.
    // The stream's next game check leaves it (each GAME_PAUSE s); the new process's stream comes
    // after a look of its own that saw the row.
    let rig = Rig::new();
    rig.hands.restart.set(3.0);
    find_run(&rig, &["--json"], |_| Some(0), 8.0, |_, _, _| {});
    let starts = rig.hands.tape.borrow().starts.clone();
    assert!(
        starts.len() == 2
            && (3.0..5.5).contains(&starts[1])
            && a_seeing_look_before_each_window_start(&rig),
        "the stream of process 1 is left at its next game check, and process 2's starts after a \
         look of its own ({starts:?}, looks {:?})",
        rig.window_looks.borrow()
    );
}

/// The heights of the `band` lines that tool `tool` was sent.
fn band_heights(rig: &Rig, tool: usize) -> Vec<i64> {
    band_lines(rig, tool)
        .iter()
        .map(|(_, l)| l.split(' ').nth(4).unwrap().parse().unwrap())
        .collect()
}

#[test]
fn a_new_game_process_starts_with_a_band_of_its_own() {
    // review of #667, round 2, P1 1: process 1 shows the row at line 120, so the run's band
    // reaches below it. The game is a new process at 3 s, with its row at line 0 in a window of
    // the same size. Its stream's band is its own row's, not one with the last process's band.
    let rig = Rig::new();
    rig.hands.restart.set(3.0);
    find_run(
        &rig,
        &["--json"],
        |t| Some(if t < 3.0 { 120 } else { 0 }),
        8.0,
        |_, _, _| {},
    );
    let starts = rig.hands.tape.borrow().starts.clone();
    let (old, new) = (band_heights(&rig, 0), band_heights(&rig, 1));
    assert!(
        starts.len() >= 2
            && old.iter().any(|&h| h > 100)
            && !new.is_empty()
            && new.iter().all(|&h| h < 100),
        "process 1's band reaches below line 120; process 2's band is of its row at line 0 \
         only (heights {old:?}, then {new:?}; starts {starts:?})"
    );
}

#[test]
fn a_ready_queued_at_the_check_that_sees_a_new_process_ends_the_order() {
    // review of #667, round 2, P1 2: the tool's `shots: ready` is queued when the stream's own
    // game check (each GAME_PAUSE s) sees a new process. The stream is left before the reply is
    // read; the order ends all the same (#409, section 4, step 3), and the next tool gets no
    // `shots` for it.
    let rig = Rig::new();
    let (order, dir) = rig.order("ready-queued", "");
    let h = rig.hands.clone();
    rig.run(
        &["--json", "--frames"],
        GAME_WINDOW_INDEX,
        move |tool, n| match (tool, n) {
            (0, 0) => hlc2(1, 0, 0),
            (0, 1) => {
                h.reply(0, &format!("shots: ready {order}"));
                h.restart.set(h.now());
                h.advance(2.1); // past the stream's own check
                hlc2(2, 0, 0)
            }
            (0, _) => hlc2(3, 0, 0),
            (_, n) if n < 4 => hlc2(n as u32 + 1, 0, 0),
            _ => stop(),
        },
    );
    let tape = rig.hands.tape.borrow();
    assert!(
        tape.lines[0]
            .first()
            .is_some_and(|l| l.starts_with("shots "))
            && tape.lines.len() >= 2
            && tape.lines[1..]
                .iter()
                .flatten()
                .all(|l| !l.starts_with("shots ")),
        "`shots` to the tool of process 1; none to a later tool ({:?})",
        tape.lines
    );
    let status = rig.hands.orders.status();
    assert_eq!(status["order"], Value::Null, "the order ended");
    assert_eq!(status["reason"], "the game is a new process");
    fs::remove_dir_all(&dir).unwrap();
}

/// A find run whose window is not listed for 65 s (#651): after 60 s the search finds the row on
/// display 1, whose stream works (each frame the search's image). Its first look at the window
/// comes 10 s into it (#395, #475). Each tool gives a frame each 1/60 s until 90 s on the clock;
/// a stream of the window, a frame of its band with the row.
fn display_then_window(rig: &Rig) {
    rig.find.set(true);
    rig.size.set((1280, 200));
    rig.listed_from.set(65.0);
    let (h, seq) = (rig.hands.clone(), Rc::new(Cell::new(0)));
    rig.run(&["--json"], 1, move |tool, _| {
        h.advance(1.0 / 60.0);
        if h.now() > 90.0 {
            return stop();
        }
        seq.set(seq.get() + 1);
        if !h.window(tool) {
            return hlc1(seq.get());
        }
        Some(Ok(Some(window_cut(seq.get(), Some(0), h.band(tool)))))
    });
}

#[test]
fn a_working_display_stream_hands_over_to_the_window_after_a_look_that_sees_the_row() {
    // review of #666, P2 6: the display's stream works. Its first look at the window (#395), at
    // about 70 s, comes after the window is listed (65 s) and sees the row: the window's stream
    // starts just after it, with no search.
    let rig = Rig::new();
    display_then_window(&rig);
    let (commands, starts) = (rig.commands(), rig.hands.tape.borrow().starts.clone());
    let looks = rig.window_looks.borrow().clone();
    let window = starts
        .iter()
        .zip(&commands)
        .find(|(_, c)| c.contains(&"--window".to_string()))
        .map(|(&at, _)| at);
    let before = window.and_then(|at| looks.iter().rfind(|l| l.0 <= at).copied());
    assert!(
        window.is_some_and(|at| (70.0..90.0).contains(&at))
            && before.is_some_and(|(_, listed, pid, gave)| {
                listed.is_none() && gave == Gave::Row && pid == rig.hands.pid(window.unwrap())
            })
            && rig.looks.borrow().len() == 1,
        "the window's stream after the display's look that saw the row, with one search only \
         ({starts:?}, {commands:?}, looks {looks:?})"
    );
}

#[test]
fn a_window_stream_names_the_game_s_process() {
    // review of #666, round 2, P1 2: the tool chose the game's window by its name only, so at a
    // restart it could take the last process's window. The display's stream first (no process),
    // the window's from about 70 s, and the game is a new process at 80 s.
    let rig = Rig::new();
    rig.hands.restart.set(80.0);
    display_then_window(&rig);
    let (commands, starts) = (rig.commands(), rig.hands.tape.borrow().starts.clone());
    let pids = rig.hands.tape.borrow().pids.clone();
    let want: Vec<Option<u32>> = starts
        .iter()
        .zip(&commands)
        .map(|(&at, c)| match c.contains(&"--window".to_string()) {
            true => rig.hands.pid(at),
            false => None,
        })
        .collect();
    assert!(
        pids == want && [None, Some(1), Some(2)].iter().all(|p| pids.contains(p)),
        "each window stream has the process id of the check just before it, a display's none \
         ({pids:?}, {starts:?}, {commands:?})"
    );
}

#[test]
fn a_look_from_a_display_of_the_last_game_process_starts_no_stream_of_the_new_one() {
    // review of #666, P1 1: the window is not listed for 65 s, so the search reads a display
    // after 60 s. Its look at the window from the display (#395) sees the row at about 70 s,
    // and the game is a new process in the middle of that look. The look is the last process's: no
    // stream of its place. The new process's window is listed and looked at first (#651).
    let rig = Rig::new();
    rig.restart_in_display_look.set(true);
    display_then_window(&rig);
    let (commands, starts) = (rig.commands(), rig.hands.tape.borrow().starts.clone());
    let restart = rig.hands.restart.get();
    let after: Vec<&Vec<String>> = starts
        .iter()
        .zip(&commands)
        .filter(|&(&at, c)| at >= restart && c.contains(&"--window".to_string()))
        .map(|(_, c)| c)
        .collect();
    assert!(
        restart.is_finite()
            && after.first().is_some_and(|c| c[1..] == WHOLE)
            && a_seeing_look_before_each_window_start(&rig),
        "after the restart, the window's own stream first, after a look of the new process that \
         saw the row (restart at {restart}, {starts:?}, {commands:?}, looks {:?})",
        rig.window_looks.borrow()
    );
}

#[test]
fn a_game_that_ends_while_the_place_is_kept_gets_no_stream() {
    // review of #666, P1 3: `--remember` writes the search's place (a folder made, a disk that
    // waits), and the game ends during the write. No stream starts after it.
    let dir = fresh("remember-game-ends");
    let place = dir.join("kept").join("place.json");
    let rig = Rig::new();
    rig.size.set((1280, 200));
    *rig.gone_with.borrow_mut() = Some(place.clone());
    let path = place.to_string_lossy().into_owned();
    rig.run(
        &["--json", "--remember", &path],
        GAME_WINDOW_INDEX,
        |_, _| stop(),
    );
    let starts = rig.hands.tape.borrow().starts.clone();
    assert!(
        place.exists() && starts.is_empty(),
        "the place kept, and no stream after the game ended ({starts:?})"
    );
    fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn a_look_with_no_frame_pauses_2_s_and_a_look_with_a_frame_does_not() {
    // the lead, review of #665: a look that gave a frame with no row is a miss, and the next
    // look starts at once (the frame paces it). A look that gave no frame (a capture error,
    // Ctrl-C, no frame in its wait) is a failure: the next look after STREAM_PAUSES[0], 2 s,
    // with no growth, as a capture that fails at once would loop the looks as fast as processes
    // start. Here the looks fail at once up to 5 s, then miss up to 7 s, then see the row.
    let rig = Rig::new();
    *rig.look_fails.borrow_mut() = Rc::new(|t: f64| t < 5.0);
    find_run(
        &rig,
        &["--json"],
        |t| (t >= 7.0).then_some(0),
        10.0,
        |_, _, _| {},
    );
    let looks: Vec<(f64, Gave)> = rig
        .window_looks
        .borrow()
        .iter()
        .map(|&(at, _, _, gave)| (at, gave))
        .collect();
    let want = [
        (0.0, Gave::NoFrame),
        (2.0, Gave::NoFrame),
        (4.0, Gave::NoFrame),
        (6.0, Gave::NoRow),
        (6.5, Gave::NoRow),
        (7.0, Gave::Row),
    ];
    assert!(
        looks.len() == want.len()
            && looks
                .iter()
                .zip(&want)
                .all(|(l, w)| (l.0 - w.0).abs() < 1e-9 && l.1 == w.1),
        "a failed look, then 2 s; a miss, then the next look at once ({looks:?})"
    );
    let err = rig.err.text();
    assert_eq!(
        looks_notes(&err),
        [(6, 3, 3)],
        "the looks note counts the looks with a frame and the failed looks apart ({err})"
    );
    let starts = rig.hands.tape.borrow().starts.clone();
    assert!(
        starts.len() == 1 && a_seeing_look_before_each_window_start(&rig),
        "one stream, just after the look that saw the row ({starts:?})"
    );
}

#[test]
fn a_look_with_no_frame_says_so_not_no_row() {
    // 12 Dec 2026, the mini: macOS's capture service (replayd, up since 10 Dec) gave every
    // capture 0 frames, and the reader said "no row in the game's window yet" for hours, as if
    // the game showed no row. A look with no frame says that the window gives no frame; a look
    // with a frame and no row still says "no row".
    let rig = Rig::new();
    *rig.look_fails.borrow_mut() = Rc::new(|t: f64| t < 5.0);
    find_run(
        &rig,
        &["--json"],
        |t| (t >= 7.0).then_some(0),
        10.0,
        |_, _, _| {},
    );
    let whys = whys(&rig.out.events());
    let no_frame = "the game's window gives no frame (a capture error, or macOS's capture \
                    service, replayd, gives none: tools/diagnostics/README.md)";
    assert!(
        whys.iter().any(|w| w == no_frame)
            && whys.iter().any(|w| w == "no row in the game's window yet"),
        "failed looks say no frame, missed looks say no row ({whys:?})"
    );
}

// --- #770: the reader restarts macOS's capture service (replayd) by itself, gated ---

/// A Rig on the game's window of 1280 x 200, found by its own stream.
fn service_rig() -> Rig {
    let rig = Rig::new();
    rig.find.set(true);
    rig.size.set((1280, 200));
    rig
}

/// The reader's notes about the capture service, a line each.
fn service_lines(rig: &Rig) -> Vec<String> {
    let err = rig.err.text();
    err.lines()
        .filter(|l| l.starts_with("capture service: "))
        .map(String::from)
        .collect()
}

/// A frame of tool `tool`'s band with the row, 1/60 s later.
fn good(h: &Hands, seq: &Cell<u32>, tool: usize) -> Item {
    h.advance(1.0 / 60.0);
    seq.set(seq.get() + 1);
    Some(Ok(Some(window_cut(seq.get(), Some(0), h.band(tool)))))
}

/// How many streams started before the clock `at`.
fn starts_before(rig: &Rig, at: f64) -> usize {
    let tape = rig.hands.tape.borrow();
    tape.starts.iter().filter(|&&s| s < at).count()
}

/// Whether a state was told after the clock `at`.
fn live_after(rig: &Rig, at: f64) -> bool {
    rig.told
        .borrow()
        .iter()
        .any(|(t, e)| *t > at && e["kind"] == "state")
}

#[test]
fn three_failed_streams_restart_the_capture_service_once_and_the_stream_comes_back() {
    // the mini, 9 Dec 2026, 16:59 to 17:11: each look saw the row, and the window's own stream
    // then gave no frame in its wait (5 s then), until a person restarted replayd. The looks' rows
    // between the failed streams do not clear the count: a stream starts only after such a look.
    let rig = service_rig();
    let (h, restarts, seq) = (rig.hands.clone(), rig.restarts.clone(), Cell::new(0));
    rig.run(&["--json"], GAME_WINDOW_INDEX, move |tool, _| {
        if h.now() > 120.0 {
            return stop();
        }
        if restarts.borrow().is_empty() {
            h.advance(0.5);
            return Some(Ok(None)); // no frame
        }
        good(&h, &seq, tool)
    });
    let restarts = rig.restarts.borrow().clone();
    assert!(
        restarts.len() == 1 && starts_before(&rig, restarts[0]) == 3,
        "one restart, after the third failed stream (restarts at {restarts:?})"
    );
    assert_eq!(
        service_lines(&rig),
        [
            "capture service: restarted (3 failed captures in a row, the last: the capture \
             stream does not answer (no frame in 30 s))"
        ],
        "one line says it"
    );
    assert!(
        rig.commands().len() == 4
            && live_after(&rig, restarts[0] + 1.0)
            && a_seeing_look_before_each_window_start(&rig),
        "the normal retry then brings the stream back ({:?})",
        rig.commands()
    );
}

#[test]
fn two_looks_with_no_frame_restart_the_capture_service_once_and_the_strip_is_live() {
    // the mini, 12 Dec 2026: the service gave every look 0 frames for hours. No look saw the row,
    // so no stream started, and no stream failed. A look waits 30 s for its frame, so two are
    // enough (#777).
    let rig = service_rig();
    let r = rig.restarts.clone();
    *rig.look_fails.borrow_mut() = Rc::new(move |_| r.borrow().is_empty());
    find_run(&rig, &["--json"], |_| Some(0), 12.0, |_, _, _| {});
    let restarts = rig.restarts.borrow().clone();
    assert!(
        restarts.len() == 1 && (1.9..2.1).contains(&restarts[0]),
        "one restart, at the second look with no frame: 0 and 2 s ({restarts:?})"
    );
    assert_eq!(
        service_lines(&rig),
        [
            "capture service: restarted (2 failed captures in a row, the last: a look at the \
             game's window gave no frame)"
        ],
        "one line says it"
    );
    assert!(
        starts_before(&rig, restarts[0]) == 0
            && rig.commands().len() == 1
            && first_state(&rig).is_some_and(|at| at < 5.0),
        "no stream before it; then the next look sees the row and its stream follows"
    );
}

#[test]
fn two_failed_streams_and_a_look_with_no_frame_count_together() {
    // one look with no frame is not enough alone: here it is the third failure in a row
    let rig = service_rig();
    let r = rig.restarts.clone();
    *rig.look_fails.borrow_mut() = Rc::new(move |t| t > 2.1 && r.borrow().is_empty());
    let (h, seq) = (rig.hands.clone(), Cell::new(0));
    rig.run(&["--json"], GAME_WINDOW_INDEX, move |tool, _| {
        if h.now() > 12.0 {
            return stop();
        }
        if tool < 2 {
            h.advance(1.0);
            return interrupted();
        }
        good(&h, &seq, tool)
    });
    let restarts = rig.restarts.borrow().clone();
    assert!(
        restarts.len() == 1
            && (2.1..2.6).contains(&restarts[0])
            && starts_before(&rig, restarts[0]) == 2,
        "streams that failed at about 1.1 and 2.2 s, then a look with no frame ({restarts:?})"
    );
    assert!(live_after(&rig, restarts[0]), "and the strip is live");
}

#[test]
fn a_good_stream_between_the_failures_clears_the_count() {
    let rig = service_rig();
    let (h, restarts, seq) = (rig.hands.clone(), rig.restarts.clone(), Cell::new(0));
    rig.run(&["--json"], GAME_WINDOW_INDEX, move |tool, n| {
        if h.now() > 30.0 {
            return stop();
        }
        // tools 2 and 4 stream the row's band for 1 s, then fail: each a first failure again
        if !restarts.borrow().is_empty() || (matches!(tool, 2 | 4) && n < 60) {
            return good(&h, &seq, tool);
        }
        h.advance(0.5);
        interrupted()
    });
    let restarts = rig.restarts.borrow().clone();
    assert!(
        restarts.len() == 1 && starts_before(&rig, restarts[0]) == 7,
        "2 failures, a good stream that fails later, 1 failure, a good stream that fails later, 2 \
         failures: the restart comes at the last one only, the third in a row ({restarts:?}, \
         {:?})",
        rig.hands.tape.borrow().starts
    );
}

#[test]
fn a_look_with_a_frame_clears_the_count_of_the_looks_with_none() {
    let rig = service_rig();
    let r = rig.restarts.clone();
    *rig.look_fails.borrow_mut() = Rc::new(move |t| t < 1.0 || (t > 2.2 && r.borrow().is_empty()));
    find_run(
        &rig,
        &["--json"],
        |t| (t >= 9.0).then_some(0),
        15.0,
        |_, _, _| {},
    );
    let restarts = rig.restarts.borrow().clone();
    assert!(
        restarts.len() == 1 && (4.4..4.6).contains(&restarts[0]),
        "no frame at 0 s, a frame with no row at 2 s, no frame at 2.5 and 4.5 s: the restart at \
         4.5 s only ({restarts:?})"
    );
}

#[test]
fn no_restart_of_the_capture_service_when_the_game_ended() {
    // the game ends just before the third failure, after the stream's last game check; it starts
    // again as a new process, whose failures count from 0
    let rig = service_rig();
    let (h, restarts, seq) = (rig.hands.clone(), rig.restarts.clone(), Cell::new(0));
    rig.run(&["--json"], GAME_WINDOW_INDEX, move |tool, _| {
        if h.now() > 40.0 {
            return stop();
        }
        if !restarts.borrow().is_empty() {
            return good(&h, &seq, tool);
        }
        h.advance(1.0);
        if tool == 2 {
            h.gone.set(h.now());
            h.back.set(h.now() + 10.0);
        }
        interrupted()
    });
    let restarts = rig.restarts.borrow().clone();
    assert!(
        restarts.len() == 1 && starts_before(&rig, restarts[0]) == 6,
        "none at the third failure, with no game; one at the new process's own third \
         ({restarts:?}, {:?})",
        rig.hands.tape.borrow().starts
    );
}

#[test]
fn a_new_game_process_seen_right_before_the_restart_starts_its_own_count() {
    // the third failure is the old process's; the check right before the act answers another
    // process, with no end of the game seen between them
    let rig = service_rig();
    let (h, restarts, seq) = (rig.hands.clone(), rig.restarts.clone(), Cell::new(0));
    rig.run(&["--json"], GAME_WINDOW_INDEX, move |tool, _| {
        if h.now() > 20.0 {
            return stop();
        }
        if !restarts.borrow().is_empty() {
            return good(&h, &seq, tool);
        }
        h.advance(1.0);
        if tool == 2 {
            h.restart.set(h.now());
        }
        interrupted()
    });
    let restarts = rig.restarts.borrow().clone();
    assert!(
        restarts.len() == 1 && starts_before(&rig, restarts[0]) == 6,
        "none for the old process's three failures; one at the new process's own third \
         ({restarts:?}, {:?})",
        rig.hands.tape.borrow().starts
    );
}

#[test]
fn one_restart_for_a_game_process_and_a_refused_one_changes_nothing() {
    // each stream fails with the two lines that the capture tool left; the note is one line
    let run = |refused: Option<&str>| {
        let rig = service_rig();
        rig.until.set(700.0);
        *rig.restart_refused.borrow_mut() = refused.map(String::from);
        let h = rig.hands.clone();
        rig.run(&["--json"], GAME_WINDOW_INDEX, move |_, _| {
            if h.now() > 690.0 {
                return stop();
            }
            h.advance(1.0);
            Some(Err(Halt::Failed(
                "band: on 0 0 1280 22\nthe capture stopped: interrupted".into(),
            )))
        });
        let starts = rig.hands.tape.borrow().starts.clone();
        let restarts = rig.restarts.borrow().clone();
        (starts, restarts, service_lines(&rig))
    };
    let why = "3 failed captures in a row, the last: the capture stream does not answer (band: on \
               0 0 1280 22; the capture stopped: interrupted)";
    let (starts, restarts, lines) = run(None);
    assert_eq!(
        restarts.len(),
        1,
        "one restart in 690 s of failures of one game process ({restarts:?})"
    );
    assert_eq!(lines, [format!("capture service: restarted ({why})")]);
    let (refused_starts, refused, lines) = run(Some("killall exit 1"));
    assert_eq!(
        refused.len(),
        1,
        "a refused restart is not asked again for the same process ({refused:?})"
    );
    assert_eq!(
        lines,
        [format!(
            "capture service: not restarted: killall exit 1 ({why})"
        )]
    );
    assert!(
        starts == refused_starts && starts.windows(2).all(|w| w[1] - w[0] < 1.2),
        "a look and a new stream at once after each failure, as before, restarted or not \
         ({refused_starts:?})"
    );
}

#[test]
fn a_new_game_process_gets_its_restart_10_minutes_after_the_last_one() {
    let rig = service_rig();
    rig.until.set(700.0);
    rig.hands.restart.set(100.0); // a new process, whose streams fail too
    let h = rig.hands.clone();
    rig.run(&["--json"], GAME_WINDOW_INDEX, move |_, _| {
        if h.now() > 690.0 {
            return stop();
        }
        h.advance(1.0);
        interrupted()
    });
    let restarts = rig.restarts.borrow().clone();
    assert!(
        restarts.len() == 2 && (600.0..602.0).contains(&(restarts[1] - restarts[0])),
        "the new process's restart waits for 600 s since the last one ({restarts:?})"
    );
}

/// A run in which stream n gives frames for `lives[n]` s and is then interrupted; every later
/// stream, and every one after a restart of the capture service, goes on.
fn interrupted_after(lives: &'static [f64]) -> Rig {
    let rig = service_rig();
    let (h, restarts) = (rig.hands.clone(), rig.restarts.clone());
    let (seq, first) = (Cell::new(0), Cell::new((usize::MAX, 0.0)));
    rig.run(&["--json"], GAME_WINDOW_INDEX, move |tool, _| {
        if h.now() > 60.0 {
            return stop();
        }
        if first.get().0 != tool {
            first.set((tool, h.now()));
        }
        match lives.get(tool) {
            Some(life) if restarts.borrow().is_empty() && h.now() - first.get().1 >= *life => {
                interrupted()
            }
            _ => good(&h, &seq, tool),
        }
    });
    rig
}

#[test]
fn streams_that_stop_right_after_their_first_frames_restart_the_capture_service() {
    // 31 Dec 2026, replayd up for 1 day 6 h: each stream gave frames for about 0.1 s and was
    // interrupted, 21 times in 2 minutes. Its first frame ended the count, so no restart came
    // until a person ended replayd.
    let rig = interrupted_after(&[0.1; 40]);
    let restarts = rig.restarts.borrow().clone();
    assert!(
        restarts.len() == 1 && starts_before(&rig, restarts[0]) == 3,
        "one restart, after the third short stream (restarts at {restarts:?})"
    );
    assert!(
        rig.commands().len() == 4 && live_after(&rig, restarts[0] + 5.0),
        "the next stream stays ({:?})",
        rig.commands()
    );
}

#[test]
fn a_stream_that_stays_ends_the_count_of_the_failed_ones() {
    // two short streams, one of 3 s, a short one: the third one's own end is the first of a new
    // count, so the count never reaches 3
    let rig = interrupted_after(&[0.1, 0.1, 3.0, 0.1]);
    let restarts = rig.restarts.borrow().clone();
    assert!(
        rig.commands().len() == 5 && restarts.is_empty(),
        "5 streams and no restart ({restarts:?}, {:?})",
        rig.commands()
    );
}

#[test]
fn frames_read_late_from_a_short_stream_do_not_make_it_one_that_stayed() {
    // each stream's two frames are 0.05 s apart on the display; the reader was busy for 0.6 s
    // between them (a listing of the window), and the capture thread kept the second
    let rig = service_rig();
    let (h, restarts, seq) = (rig.hands.clone(), rig.restarts.clone(), Cell::new(0));
    rig.run(&["--json"], GAME_WINDOW_INDEX, move |tool, n| {
        if h.now() > 20.0 {
            return stop();
        }
        if !restarts.borrow().is_empty() {
            return good(&h, &seq, tool);
        }
        seq.set(seq.get() + 1);
        let shown = match n {
            0 => h.now() + 1.0,
            1 => {
                h.advance(0.6);
                h.now() + 0.45
            }
            _ => return interrupted(),
        };
        let ns = std::time::Duration::from_secs_f64(shown).as_nanos();
        cut_hlc2(seq.get(), Some(0), h.band(tool), 0, ns.try_into().unwrap())
    });
    let restarts = rig.restarts.borrow().clone();
    assert!(
        restarts.len() == 1 && starts_before(&rig, restarts[0]) == 3,
        "one restart, after the third short stream (restarts at {restarts:?})"
    );
}

#[test]
fn a_first_frame_read_late_does_not_make_a_stream_that_stayed_short() {
    // two streams with no frame, then one whose frames are 0.55 s apart on the display; the first
    // waited 0.2 s in the queue, the last 0.01 s. That stream's own end is the first of a new count
    let rig = service_rig();
    let (h, seq) = (rig.hands.clone(), Cell::new(0));
    rig.run(&["--json"], GAME_WINDOW_INDEX, move |tool, n| {
        if h.now() > 10.0 {
            return stop();
        }
        if tool > 2 {
            return good(&h, &seq, tool);
        }
        h.advance(0.36);
        let waited = match (tool, n) {
            (2, 0) => 0.2,
            (2, 1) => 0.01,
            _ => return interrupted(),
        };
        seq.set(seq.get() + 1);
        let ns = std::time::Duration::from_secs_f64(1.0 + h.now() - waited).as_nanos();
        cut_hlc2(seq.get(), Some(0), h.band(tool), 0, ns.try_into().unwrap())
    });
    let restarts = rig.restarts.borrow().clone();
    assert!(
        rig.commands().len() == 4 && restarts.is_empty(),
        "4 streams and no restart ({restarts:?}, {:?})",
        rig.commands()
    );
}

#[test]
fn a_window_that_grew_is_no_failure_of_the_capture_service() {
    // two interrupted streams, then one whose first frame shows that the window has another size
    let rig = service_rig();
    let (size, h, seq) = (rig.size.clone(), rig.hands.clone(), Cell::new(0));
    rig.run(&["--json"], GAME_WINDOW_INDEX, move |tool, _| {
        if h.now() > 10.0 {
            return stop();
        }
        if tool < 2 {
            h.advance(0.1);
            return interrupted();
        }
        if tool == 2 {
            size.set((1280, 300));
        }
        h.advance(1.0 / 60.0);
        seq.set(seq.get() + 1);
        Some(Ok(Some(window_cut(seq.get(), Some(250), h.band(tool)))))
    });
    let restarts = rig.restarts.borrow().clone();
    assert!(
        rig.commands().len() == 4 && rig.err.text().contains("1280 x 300") && restarts.is_empty(),
        "the window listed again, and no restart ({restarts:?}, {:?})",
        rig.commands()
    );
}

#[test]
fn a_refused_band_is_no_failure_of_the_capture_service() {
    // the tool refused the row's band (a window of another size): the window is listed again, and
    // the capture service did its work
    let rig = service_rig();
    rig.hands.tape.borrow_mut().refuse_band = vec!["band 0 0 1280 22".to_string(); 100];
    let h = rig.hands.clone();
    rig.run(&["--json"], GAME_WINDOW_INDEX, move |tool, n| {
        if h.now() > 5.0 {
            return stop();
        }
        if n > 0 {
            h.advance(0.1);
            return Some(Ok(None));
        }
        h.advance(1.0 / 60.0);
        Some(Ok(Some(window_cut(1, Some(0), h.band(tool)))))
    });
    let restarts = rig.restarts.borrow().clone();
    assert!(
        starts_before(&rig, 5.0) >= 4 && restarts.is_empty(),
        "4 or more refused bands, and no restart ({restarts:?})"
    );
    // the tool refused the whole window's rectangle before its first frame, at each start
    let rig = service_rig();
    rig.hands.tape.borrow_mut().exit = Some(1);
    let h = rig.hands.clone();
    rig.run(&["--json"], GAME_WINDOW_INDEX, move |_, _| {
        if h.now() > 5.0 {
            return stop();
        }
        h.advance(0.1);
        Some(Err(Halt::Failed(
            "shots: band outside window (exit 1)".into(),
        )))
    });
    let restarts = rig.restarts.borrow().clone();
    assert!(
        starts_before(&rig, 5.0) >= 4 && restarts.is_empty(),
        "4 or more refused windows, and no restart ({restarts:?})"
    );
    assert!(answers(&rig).is_empty(), "a refused window is no stall");
}

// --- #792: one line when a stream's frames come back ---

/// The reader's lines about frames that came back: the seconds and the last error of each.
fn answers(rig: &Rig) -> Vec<(u64, String)> {
    let err = rig.err.text();
    err.lines()
        .filter_map(|l| l.strip_prefix("the capture stream answers again after "))
        .map(|l| {
            let (seconds, error) = l.split_once(" s (last error: ").unwrap();
            let error = error.strip_suffix(')').unwrap();
            (seconds.parse().unwrap(), error.to_string())
        })
        .collect()
}

#[test]
fn one_line_says_that_the_stream_answers_after_the_restart_of_the_capture_service() {
    // the mini, 22 Dec 2026, 05:16: each look saw the row, no stream gave a frame, and the log
    // did not say when the frames came. No stream of this start gave one before: the seconds
    // count from the first failure (30 s), to a frame after the third (90 s).
    let rig = service_rig();
    let (h, restarts, seq) = (rig.hands.clone(), rig.restarts.clone(), Cell::new(0));
    rig.run(&["--json"], GAME_WINDOW_INDEX, move |tool, _| {
        if h.now() > 120.0 {
            return stop();
        }
        if restarts.borrow().is_empty() {
            h.advance(0.5);
            return Some(Ok(None)); // no frame
        }
        good(&h, &seq, tool)
    });
    let said = answers(&rig);
    assert!(
        said.len() == 1 && (59..=63).contains(&said[0].0) && said[0].1 == "no frame in 30 s",
        "one line, with the seconds and the last error ({said:?})"
    );
}

#[test]
fn a_stream_that_fails_in_a_session_counts_from_its_last_frame() {
    let rig = service_rig();
    let (h, seq) = (rig.hands.clone(), Cell::new(0));
    rig.run(&["--json"], GAME_WINDOW_INDEX, move |tool, n| {
        if h.now() > 20.0 {
            return stop();
        }
        match tool {
            0 if n < 60 => good(&h, &seq, tool), // 1 s of frames, then a failure
            0 => interrupted(),
            1 => {
                h.advance(3.0);
                Some(Err(Halt::Failed("the first line\nthe second line".into())))
            }
            _ => good(&h, &seq, tool),
        }
    });
    let said = answers(&rig);
    assert!(
        said.len() == 1
            && (3..=4).contains(&said[0].0)
            && said[0].1 == "the first line; the second line",
        "two failures are one stall, in one line ({said:?})"
    );
}

#[test]
fn a_new_game_process_has_no_frames_that_come_back() {
    let rig = service_rig();
    let (h, seq) = (rig.hands.clone(), Cell::new(0));
    rig.run(&["--json"], GAME_WINDOW_INDEX, move |tool, _| {
        if h.now() > 10.0 {
            return stop();
        }
        if tool > 1 {
            return good(&h, &seq, tool);
        }
        h.advance(1.0);
        if tool == 1 {
            h.restart.set(h.now());
        }
        interrupted()
    });
    assert!(first_state(&rig).is_some(), "the new process is live");
    assert!(
        answers(&rig).is_empty(),
        "the old process's failures are not its own ({:?})",
        answers(&rig)
    );
}

#[test]
fn the_looks_of_a_start_read_the_whole_window_once_in_ten() {
    // the owner, 12 Dec 2026: capture the top, not the whole picture. A look of a game start reads
    // the window's top 64 lines; one look in ten also reads the whole window, for a row that the
    // player moved down (docs/STRIP.md). On the mini's 4K window a whole frame is 59 MB.
    let rig = Rig::new();
    find_run(
        &rig,
        &["--json"],
        |t| (t >= 10.0).then_some(0),
        12.0,
        |_, _, _| {},
    );
    let wholes = rig.wholes.borrow().clone();
    let want: Vec<bool> = (0..wholes.len()).map(|i| i % 10 == 9).collect();
    assert!(
        wholes.len() >= 10 && wholes == want,
        "the top 64 lines, and the whole window at each tenth look ({wholes:?})"
    );
    assert!(
        rig.window_looks
            .borrow()
            .iter()
            .all(|&(_, listed, _, _)| listed == Some((1280, 200))),
        "each look still gets the reader's listing of the window, its real size"
    );
}

#[test]
fn a_game_check_that_fails_keeps_the_start_s_looks() {
    // review of #665, P1 1: a check of the game that times out is no game end or start (review
    // of #659): the start keeps its looks, and has one start note.
    let rig = Rig::new();
    rig.hands.unchecked.set((2.2, 2.6));
    find_run(
        &rig,
        &["--json"],
        |t| (t >= 6.0).then_some(0),
        10.0,
        |_, _, _| {},
    );
    let looks = rig.window_looks.borrow().clone();
    let err = rig.err.text();
    assert!(
        looks.iter().any(|l| l.0 < 2.2) && looks.iter().any(|l| l.0 > 2.6),
        "looks before and after the failed check ({looks:?})"
    );
    assert!(
        start_notes(&err).len() == 1 && looks_notes(&err) == [(looks.len(), looks.len(), 0)],
        "one start note, with all the looks of the start ({looks:?}; {err})"
    );
}

#[test]
fn a_listing_that_left_a_reader_thread_ends_the_watch() {
    // review of #665, P1 4: a listing of the game's window whose pipe's reader thread was left
    // is a failure that ends the watch, as a capture's is (World::reader_left); it is not a
    // window that is not listed.
    let (clock, out, err) = (Rc::new(Cell::new(0.0)), Buf::default(), Buf::default());
    let mut w = world(&clock, &out, &err);
    w.sleep = sleep_until(&clock, 120.0);
    w.find = true;
    w.reader_left = || true;
    let lists = Rc::new(Cell::new(0));
    let l = lists.clone();
    w.window_size = Box::new(move |_| {
        l.set(l.get() + 1);
        Err(Halt::Failed("the list kept its output open".into()))
    });
    let ended = follow(&args(&["--json"]), &mut w);
    assert!(
        lists.get() == 1
            && ended
                .as_ref()
                .is_err_and(|e| e.contains("kept its output open")),
        "one listing, and the watch ends with its failure ({ended:?}, {} listings)",
        lists.get()
    );
}

#[test]
fn failed_streams_of_the_search_leave_the_window_to_its_looks_once_listed() {
    // review of #659, P1 3: the window is not listed for 70 s; after 60 s the search finds the
    // row on a display, whose streams fail and pause. Once the window is listed, a look at it
    // that sees the row, then its own stream (#651): the hand-over from the displays to the
    // window (review of #665, P2 6).
    let rig = Rig::new();
    rig.find.set(true);
    rig.size.set((1280, 200));
    rig.listed_from.set(70.0);
    let (h, seq) = (rig.hands.clone(), Rc::new(Cell::new(0)));
    rig.run(&["--json"], 1, move |tool, _| {
        h.advance(1.0 / 60.0);
        if h.now() > 90.0 {
            return stop();
        }
        if h.now() < 70.0 || !h.window(tool) {
            return interrupted();
        }
        seq.set(seq.get() + 1);
        Some(Ok(Some(window_cut(seq.get(), Some(0), h.band(tool)))))
    });
    let (commands, starts) = (rig.commands(), rig.hands.tape.borrow().starts.clone());
    let looks = rig.looks.borrow().clone();
    let displays: Vec<f64> = starts
        .iter()
        .enumerate()
        .filter(|&(tool, _)| !rig.hands.window(tool))
        .map(|(_, &at)| at)
        .collect();
    assert!(
        looks.first().is_some_and(|&l| l >= 60.0)
            && displays.len() >= 3
            && displays.iter().all(|&at| at < 70.0),
        "the search's streams of a display fail 3 times or more before the window is listed, \
         and none after ({starts:?}, looks {looks:?})"
    );
    let whole = starts
        .iter()
        .zip(&commands)
        .find(|(_, c)| c[1..] == WHOLE)
        .map(|(&at, _)| at);
    let window_looks = rig.window_looks.borrow().clone();
    assert!(
        whole.is_some_and(|at| (70.0..90.0).contains(&at))
            && a_seeing_look_before_each_window_start(&rig),
        "the window's own stream starts once the window is listed, just after a look at it \
         that saw the row ({starts:?}, {commands:?}, {window_looks:?})"
    );
}

/// The `strip.jsonl` lines of frames (`display_ns`, `seq`) of a find run with an order, whose
/// tool 0 gives `frames(band, order, n)` and then ends the run (#651). It waits for `want` frame
/// lines after the tool's line: the writer may still be at work when the run ends.
fn find_strip(
    name: &str,
    refuse: &[&str],
    want: usize,
    frames: impl Fn([i64; 4], u64, usize) -> Option<Item> + 'static,
) -> Vec<(Value, Value)> {
    let rig = Rig::new();
    rig.find.set(true);
    rig.size.set((1280, 200));
    let (order, dir) = rig.order(name, "");
    {
        let mut t = rig.hands.tape.borrow_mut();
        t.answer = true;
        t.refuse_band = refuse.iter().map(|l| l.to_string()).collect();
    }
    let h = rig.hands.clone();
    rig.run(
        &["--json", "--frames"],
        GAME_WINDOW_INDEX,
        move |tool, n| {
            h.advance(1.0 / 60.0);
            match (tool, n) {
                // the order's start: shots, ready, go and on, on frames of no order
                (0, 0..=2) => cut_hlc2(n as u32 + 1, None, h.band(tool), 0, 0),
                (0, _) => frames(h.band(tool), order, n).unwrap_or_else(stop),
                _ => stop(),
            }
        },
    );
    rig.hands.orders.stop();
    let strip = lines_of(&dir.join("strip.jsonl"), want + 1);
    fs::remove_dir_all(&dir).unwrap();
    strip
        .iter()
        .filter(|l| l.get("display_ns").is_some())
        .map(|l| (l["display_ns"].clone(), l["seq"].clone()))
        .collect()
}

#[test]
fn a_row_band_of_the_whole_window_gives_each_frame_one_strip_jsonl_line() {
    // round 3 of #655, P1 4: the row near the window's bottom: its band is the whole window
    let frames = find_strip("651-whole-strip", &[], 3, |band, order, n| match n {
        3 => Some(cut_hlc2(4, None, band, order, 1003)),
        4 | 5 => Some(cut_hlc2(
            n as u32 + 1,
            Some(190),
            band,
            order,
            1000 + n as u64,
        )),
        _ => None,
    });
    assert_eq!(
        frames,
        [
            (json!(1003), Value::Null),
            (json!(1004), json!(5)),
            (json!(1005), json!(6))
        ],
        "one line for each selected frame, also when the row's band is the whole window"
    );
}

#[test]
fn the_frame_that_comes_with_a_row_band_refusal_keeps_its_strip_jsonl_line() {
    // round 3 of #655, P1 4: frame 1003 shows the row (its band asked and refused); frame 1004
    // comes with the refusal
    let frames = find_strip(
        "651-refused-strip",
        &["band 0 0 1280 22"],
        2,
        |band, order, n| match n {
            3 | 4 => Some(cut_hlc2(
                n as u32 + 1,
                Some(0),
                band,
                order,
                1000 + n as u64,
            )),
            _ => None,
        },
    );
    assert_eq!(
        frames,
        [(json!(1003), json!(4)), (json!(1004), json!(5))],
        "the frame that comes with the refusal has its line too"
    );
}

#[test]
fn a_line_after_shots_off_is_a_note() {
    // round 3 of #655, P1 6: the tool prints a line after `shots: off`, in the same batch
    let rig = Rig::new();
    rig.find.set(true);
    rig.size.set((1280, 200));
    let (_, dir) = rig.order("651-off-tail", "");
    {
        let mut t = rig.hands.tape.borrow_mut();
        t.answer = true;
        t.off_tail = vec!["zap after off".into()];
    }
    let h = rig.hands.clone();
    rig.run(
        &["--json", "--frames"],
        GAME_WINDOW_INDEX,
        move |tool, n| {
            h.advance(1.0 / 60.0);
            match (tool, n) {
                (0, 0..=19) => cut_hlc2(n as u32 + 1, Some(0), h.band(tool), 0, 0),
                // a frame of no band asked: the window changed its size, a planned restart
                (0, 20) => cut_hlc2(21, Some(0), [0, 0, 1280, 40], 0, 0),
                _ => stop(),
            }
        },
    );
    rig.hands.orders.stop();
    fs::remove_dir_all(&dir).unwrap();
    let err = rig.err.text();
    assert!(
        rig.hands.tape.borrow().lines[0]
            .iter()
            .any(|l| l.starts_with("shots off ")),
        "the order was ended before the restart ({err})"
    );
    assert!(
        err.contains("the capture tool: zap after off\n"),
        "a line after `shots: off` is a note ({err})"
    );
}

#[test]
fn a_window_that_grew_after_its_listing_is_listed_again_at_the_first_frame_with_no_row() {
    // round 3 of #655, P1 7: the window grows from 200 to 300 lines between its listing and the
    // tool's start; the tool still sends the 200 lines listed, and the row is at line 250
    let rig = Rig::new();
    rig.find.set(true);
    rig.size.set((1280, 200));
    let (size, h, seq) = (rig.size.clone(), rig.hands.clone(), Rc::new(Cell::new(0)));
    rig.run(&["--json"], GAME_WINDOW_INDEX, move |tool, _| {
        h.advance(1.0 / 60.0);
        if h.now() > 3.0 {
            return stop();
        }
        if tool == 0 {
            size.set((1280, 300));
        }
        seq.set(seq.get() + 1);
        Some(Ok(Some(window_cut(seq.get(), Some(250), h.band(tool)))))
    });
    let commands = rig.commands();
    assert!(
        commands.len() == 2
            && commands[1][1..]
                == [
                    "--window", "Wow", "--shots", "stream", "0", "0", "0", "1280", "300", "60"
                ],
        "the window listed again at the first frame with no row, and its new size streamed \
         ({commands:?})"
    );
    let window_looks = rig.window_looks.borrow().clone();
    assert!(
        window_looks
            .last()
            .is_some_and(|l| l.1 == Some((1280, 300)))
            && a_seeing_look_before_each_window_start(&rig),
        "each start just after a look that saw the row, the second at the new size (review of \
         #665, P2 6: {window_looks:?})"
    );
    assert!(first_state(&rig).is_some(), "live on the second tool");
    let err = rig.err.text();
    assert!(err.contains("1280 x 300"), "said on stderr ({err})");
}

// --- #449 step (c): `--fights DIR` (docs/FIGHTS.md) ---

/// The fight record that the frames of `fight_display` carry, as HelloForever stored it.
const FIGHT_RECORD: &str = r#"{"v":4,"key":"hf1-proc","rev":2,"char":"FakeHunter-TestRealm"}"#;

/// A display, 1280 x 200, with the row of a format-3 frame of seq `seq` at x = 0: object 30 (version 9) in the
/// directory and its chunk `index` of `FIGHT_RECORD`'s 4.
fn fight_display(seq: u16, index: usize) -> Bitmap {
    use hellolink::strip1::{Packing, chunks_of, pack_object};
    use hellolink_format::three::{self, DIRECTORY, FAST};
    let parts = chunks_of(&pack_object(Some(FIGHT_RECORD), Packing::Plain), 20);
    assert_eq!(parts.len(), 4);
    let c = three::Chunk {
        oid: 30,
        version: 9,
        index: index as u8,
        count: 4,
        data: &parts[index],
    };
    let (fast, dir) = ([0u8; 67], [30u8, 0, 9]);
    let sections: [(u8, &[u8]); 2] = [(FAST, &fast), (DIRECTORY, &dir)];
    let frame = three::pack(4711, 10, seq, &sections, Some(&c)).unwrap();
    let cells: String = row_colours3(4711, &frame)
        .iter()
        .enumerate()
        .map(|(i, [r, g, b])| format!("{} 0 2 2 {r:.6} {g:.6} {b:.6}\n", i * 2))
        .collect();
    Bitmap::new(&render(&cells, 1.0, 0, 0, 1280, 200).unwrap()).unwrap()
}

/// #787: the client events behind the ring's `quest`, `loading`, `kill` and `killer` are proved by no play yet. The
/// reader's log has one line at the first of each in a run, with the Unix time and the event, and none at the next.
#[test]
fn the_first_of_each_journey_record_in_a_run_is_one_line_in_the_log() {
    use hellolink_format::three::{self, DIRECTORY, FAST, RING};
    let display = |seq: u16, ring: &[u8]| {
        let fast = [0u8; 67];
        let sections: [(u8, &[u8]); 3] = [(FAST, &fast), (DIRECTORY, &[]), (RING, ring)];
        let frame = three::pack(4711, 10, seq, &sections, None).unwrap();
        let cells: String = row_colours3(4711, &frame)
            .iter()
            .enumerate()
            .map(|(i, [r, g, b])| format!("{} 0 2 2 {r:.6} {g:.6} {b:.6}\n", i * 2))
            .collect();
        Bitmap::new(&render(&cells, 1.0, 0, 0, 1280, 200).unwrap()).unwrap()
    };
    let (clock, out, err) = (Rc::new(Cell::new(0.0)), Buf::default(), Buf::default());
    let mut w = world(&clock, &out, &err);
    w.capture_tool = Box::new(|_| Err("no tool".into()));
    w.sleep = Box::new(|_| Ok(()));
    let c = clock.clone();
    // each ring's counter, then the event that is new in it: two quests, a death, a killer, a loading screen, a kill
    let rings: [&[u8]; 7] = [
        &[0],
        &[1, 9, 0, 1, 76],
        &[2, 9, 0, 1, 77],
        &[3, 7],
        &[4, 12, 0, 7, 0xC0, 0, 9],
        &[5, 10, 0, 0x21, 0xF2, 3, 0],
        &[6, 11, 0, 0x0D, 0xBE, 1, 1],
    ];
    let mut turn = 0u16;
    w.screencapture = Box::new(move |_| {
        c.set(c.get() + 0.3);
        if c.get() > 6.0 {
            return Err(Halt::Stop);
        }
        let n = usize::from(turn / 2).min(rings.len() - 1);
        turn += 1;
        Ok(Some(display(n as u16 + 1, rings[n])))
    });
    follow(&args(&["--json"]), &mut w).unwrap();
    let events = out.events();
    assert_eq!(
        events.iter().filter(|e| e["what"] == "quest").count(),
        2,
        "both quests are said ({events:?})"
    );
    let err = err.text();
    let lines: Vec<&str> = err
        .lines()
        .filter(|l| l.starts_with("the first ring event "))
        .collect();
    let first = [
        ("quest", "332"),
        ("killer", "1984"),
        ("loading", "8690"),
        ("kill", "3518"),
    ];
    assert_eq!(lines.len(), first.len(), "{err}");
    for (line, (what, id)) in lines.iter().zip(first) {
        assert!(
            line.starts_with(&format!("the first ring event `{what}` of this run, at "))
                && line.contains(id),
            "{err}"
        );
    }
}

/// `watch --json --fights DIR` on the slow fall-back's captures: object 30's four chunks, each frame captured
/// twice, sent twice. The record's line is written, then one `fight` event is said and told; no `object` event for
/// 30.
#[test]
fn fights_writes_one_line_then_one_fight_event() {
    let dir = folder("fights").join("fights");
    let (clock, out, err) = (Rc::new(Cell::new(0.0)), Buf::default(), Buf::default());
    let mut w = world(&clock, &out, &err);
    w.capture_tool = Box::new(|_| Err("no tool".into()));
    w.sleep = Box::new(|_| Ok(()));
    let c = clock.clone();
    let mut turn = 0u16;
    w.screencapture = Box::new(move |_| {
        c.set(c.get() + 0.3);
        if c.get() > 6.0 {
            return Err(Halt::Stop);
        }
        let frame = turn / 2;
        turn += 1;
        Ok(Some(fight_display(frame + 1, usize::from(frame % 4))))
    });
    // the line count of the event's file when the event is told: the line comes first
    let at_event = Rc::new(RefCell::new(vec![]));
    let seen = at_event.clone();
    w.tell = Box::new(move |e| {
        if e["kind"] == "fight" {
            let text = fs::read_to_string(e["file"].as_str().unwrap()).unwrap_or_default();
            seen.borrow_mut().push(text.lines().count());
        }
    });
    follow(
        &args(&["--json", "--fights", dir.to_str().unwrap()]),
        &mut w,
    )
    .unwrap();
    let events = out.events();
    let fights: Vec<&Value> = events.iter().filter(|e| e["kind"] == "fight").collect();
    assert_eq!(fights.len(), 1, "{events:?}\n{}", err.text());
    assert_eq!(
        *at_event.borrow(),
        [1],
        "the line is written before the event"
    );
    let days: Vec<PathBuf> = fs::read_dir(&dir)
        .unwrap()
        .map(|e| e.unwrap().path())
        .filter(|p| p.file_name().unwrap() != "index.jsonl")
        .collect();
    assert_eq!(days.len(), 1, "{days:?}");
    let text = fs::read_to_string(&days[0]).unwrap();
    let lines: Vec<&str> = text.lines().collect();
    assert_eq!(lines.len(), 1, "{text}");
    assert!(
        lines[0].starts_with(r#"{"t":"#)
            && lines[0].ends_with(&format!(
                r#","char":null,"key":"hf1-proc","rev":2,"record":{FIGHT_RECORD}}}"#
            )),
        "{}",
        lines[0]
    );
    assert_eq!(
        fights[0],
        &json!({"kind": "fight", "key": "hf1-proc", "rev": 2, "char": null,
            "file": days[0].to_str().unwrap(), "line": 1})
    );
    assert_eq!(
        fs::read_to_string(dir.join("index.jsonl")).unwrap(),
        "{\"key\":\"hf1-proc\",\"rev\":2}\n"
    );
    assert!(
        events
            .iter()
            .all(|e| !(e["kind"] == "object" && e["id"] == 30)),
        "no object event for 30"
    );
}
