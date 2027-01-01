//! The processes around the capture, with real processes and the real time limits: the checks
//! of tests/strip_watch_test.py (its capture part), strip_slow_start_test.py,
//! strip_capture_late_test.py and the list's limit of strip_stream_back_test.py. Each assert's
//! message is the Python check's name. Fake captures are the fake_capture program, and small
//! `sh` scripts where a capture must catch or ignore SIGTERM (safe Rust cannot). Each test
//! that waits is a test of its own, so that cargo runs them at the same time.

use crate::common::*;
use hellolink::capture::{ONE_FRAME_WAIT, Stream, capture_tool, displays, first_by, one_frame};
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::thread;
use std::time::{Duration, Instant};

const FAKE: &str = env!("CARGO_BIN_EXE_fake_capture");

/// A folder of the test's own, empty.
fn folder(name: &str) -> PathBuf {
    let dir = Path::new(env!("CARGO_TARGET_TMPDIR")).join(format!("capture-{name}"));
    let _ = fs::remove_dir_all(&dir);
    fs::create_dir_all(&dir).unwrap();
    dir
}

fn words(w: &[&str]) -> Vec<String> {
    w.iter().map(|s| s.to_string()).collect()
}

fn fake(w: &[&str]) -> Vec<String> {
    [vec![FAKE.to_string()], words(w)].concat()
}

/// A frame of the row on the pipe, 2560 x 4, as tests/strip_watch_test.py's `framed(one)`.
fn frame_file(dir: &Path) -> String {
    let raw = capture(4711, 4, LEVELS, &frame(1), None, WIDE);
    let mut data = b"HLC1".to_vec();
    data.extend((WIDE as u32).to_le_bytes());
    data.extend(4u32.to_le_bytes());
    data.extend(raw);
    let path = dir.join("frame.bin");
    fs::write(&path, data).unwrap();
    path.to_string_lossy().into_owned()
}

/// tests/strip_watch_test.py's CHILD: a capture that writes "asked" to MARK when it is told
/// to stop (SIGTERM), or ignores it ("deaf..."). Its sleeps hold no pipe of the reader's, so
/// a capture that is killed leaves no process behind that keeps the pipes open.
const CHILD: &str = r#"
mark=$1 what=$2
case $what in
    deaf*) trap '' TERM ;;
    *) trap 'echo asked > "$mark"; kill $! 2>/dev/null; exit 0' TERM ;;
esac
frame() { printf 'HLC1\002\000\000\000\001\000\000\000\000\000\000\000\000\000\000\000'; }
nap() { sleep "$1" >/dev/null 2>&1 & wait $!; }
case $what in
    frame) frame ;;
    late) nap 0.7; frame ;;
    slow-exit) exec >&-; nap 0.3; exit 0 ;;
    deaf-stays) exec >&-; exec sleep 30 ;;
    deaf-fails) nap 3.3; printf 'the display went away' >&2; exit 7 ;;
    deaf) exec sleep 30 ;;
esac
nap 30
"#;

fn child(dir: &Path, mark: &str, what: &str) -> (Vec<String>, PathBuf) {
    let script = dir.join("child.sh");
    fs::write(&script, CHILD).unwrap();
    let mark = dir.join(mark);
    let command = vec![
        // not `sh`: macOS's bash 3.2 misses a TERM that comes as its `wait` starts (1 Jan 2027: 21 of 11,021; dash 0 of 6,568)
        "/bin/dash".to_string(),
        script.to_string_lossy().into_owned(),
        mark.to_string_lossy().into_owned(),
        what.to_string(),
    ];
    (command, mark)
}

/// Every item of a stream, to its end; a stream that does not end in 20 s fails the test
/// instead of holding it.
#[expect(
    clippy::expect_used,
    reason = "a helper of tests: a failed expect is the test's failure"
)]
fn whole(
    command: Vec<String>,
    idle: f64,
) -> Vec<Result<Option<hellolink::bitmap::Bitmap>, String>> {
    within(20.0, move || {
        Stream::start(&command, idle).unwrap().collect::<Vec<_>>()
    })
    .expect("the stream ended within 20 s")
    .0
}

/// The tests' ONE_FRAME_WAIT, where the Python test sets it: "these checks are of the limit's
/// handling, not its value (#103)".
const THREE: f64 = 3.0;

fn took<T>(f: impl FnOnce() -> T) -> (T, f64) {
    let began = Instant::now();
    let out = f();
    (out, began.elapsed().as_secs_f64())
}

fn is_running(pid: u32) -> bool {
    Command::new("kill")
        .args(["-0", &pid.to_string()])
        .stderr(std::process::Stdio::null())
        .status()
        .is_ok_and(|s| s.success())
}

// --- tests/strip_watch_test.py, the processes around the capture ---

#[test]
fn one_frame_takes_the_first_frame() {
    let dir = folder("first");
    let file = frame_file(&dir);
    let (got, seconds) = took(|| one_frame(&fake(&["feed", &file, "30", "30"]), ONE_FRAME_WAIT));
    assert!(
        matches!(got, Ok(Some(_))) && seconds < 5.0,
        "one_frame takes the first frame and stops the process, though it would run on"
    );
}

#[test]
fn stream_frames_gives_frames_and_idle_turns() {
    let dir = folder("frames");
    let file = frame_file(&dir);
    let command = fake(&["feed", &file, "0.7", "0"]);
    let seen: Vec<bool> = whole(command, 0.3)
        .into_iter()
        .map(|item| item.unwrap().is_some())
        .collect();
    assert!(
        seen[0] && seen.contains(&false) && seen.iter().filter(|f| **f).count() == 2,
        "stream_frames gives the frames, and None when none came for a while"
    );
}

#[test]
fn failures_of_the_capture_process() {
    let dir = folder("failures");
    // an idle turn before the end is no frame: a slow start under load gives one (seen in a
    // full run of tests/run_all.sh)
    let events = |items: Vec<_>| -> Vec<_> {
        items
            .into_iter()
            .filter(|i| !matches!(i, Ok(None)))
            .collect()
    };
    let items = events(whole(fake(&["fail"]), 0.3));
    assert!(
        matches!(&items[..], [Err(e)] if e == "no display"),
        "a capture process that fails is an error with its reason, not an empty stream"
    );
    assert!(
        capture_tool(Some(&dir.join("nope").to_string_lossy())).is_err(),
        "a capture tool that is not there is reported, for the fall-back to take over"
    );
    assert!(
        matches!(one_frame(&fake(&["fail"]), ONE_FRAME_WAIT), Err(e) if e == "no display"),
        "one_frame says why a capture failed, instead of 'no frame'"
    );
    assert!(
        matches!(one_frame(&fake(&["pass"]), ONE_FRAME_WAIT), Ok(None)),
        "one_frame gives None for a capture that ended cleanly with nothing"
    );
    let nope = vec![dir.join("nope").to_string_lossy().into_owned()];
    assert!(
        one_frame(&nope, ONE_FRAME_WAIT).is_err() && Stream::start(&nope, 0.1).is_err(),
        "a command that cannot be started is a failed capture too"
    );
    let items = events(whole(fake(&["junk"]), 0.3));
    assert!(
        matches!(&items[..], [Err(e)] if e.starts_with("bad output")),
        "output that is not frames is a failed capture, not a silent end"
    );
}

#[test]
fn output_that_is_not_a_frame_from_a_process_that_runs_on() {
    let (got, seconds) = took(|| one_frame(&fake(&["junk-hang"]), ONE_FRAME_WAIT));
    assert!(
        matches!(got, Err(e) if e.starts_with("bad output")) && seconds < 5.0,
        "output that is not a frame from a process that runs on: stopped at once and reported, not waited for"
    );
}

#[test]
fn leaving_a_stream_early() {
    let dir = folder("flood");
    let file = frame_file(&dir);
    let mut stream = Stream::start(&fake(&["flood", &file]), 0.3).unwrap();
    // the first frame; on a busy machine an idle turn (None) may come before it
    let first = stream
        .by_ref()
        .take(20)
        .find(|item| !matches!(item, Ok(None)));
    thread::sleep(Duration::from_millis(500)); // the queue fills behind the one frame taken
    let pid = stream.pid();
    let closed = stream.close();
    let running = is_running(pid);
    assert!(
        matches!(first, Some(Ok(Some(_))))
            && closed
                .as_ref()
                .is_some_and(|e| e.threads_ended && e.code == 0)
            && !running,
        "leaving a stream early stops its process and its reader thread, though the queue was full ({first:?}, {closed:?}, running: {running})"
    );
}

// A capture process is asked to stop before it is killed, so that it can close its stream,
// and no wait for a frame is without a limit (#38).

#[test]
fn a_capture_that_gives_no_frame() {
    let dir = folder("silent");
    let (command, mark) = child(&dir, "silent", "none");
    let (got, seconds) = took(|| one_frame(&command, THREE));
    // the two waits' budget is the frame wait and STOP_WAIT before the kill (3 + 2 s); the signal, the
    // pipes and the reaping add a little: the bound is the budget and a second more, as a loaded machine
    // took 5.03 s (23 Nov 2026; LESSONS: a check of two measures states its margin)
    let bound = THREE + hellolink::capture::STOP_WAIT + 1.0;
    assert!(
        matches!(&got, Err(e) if e.contains("no frame")) && seconds < bound,
        "a capture that gives no frame is a failure after 3 s, not waited for ({got:?}, {seconds} s, bound {bound} s)"
    );
    assert!(mark.exists(), "... and it was asked to stop, not killed");
}

#[test]
fn a_capture_that_does_not_listen() {
    let dir = folder("deaf");
    let (command, _) = child(&dir, "deaf", "deaf");
    let (got, seconds) = took(|| one_frame(&command, THREE));
    assert!(
        got.is_err() && seconds < 7.0,
        "a capture that gives no frame and does not listen is killed two seconds later"
    );
}

#[test]
fn a_capture_that_fails_after_it_was_told_to_stop() {
    let dir = folder("fails");
    let (command, _) = child(&dir, "fails", "deaf-fails");
    let got = one_frame(&command, THREE);
    assert!(
        matches!(&got, Err(e) if e.contains("the display went away")),
        "a capture that fails by itself after it was told to stop is still a failure, with its reason ({got:?})"
    );
}

#[test]
fn a_capture_whose_output_ends_before_it_leaves() {
    let dir = folder("slow");
    let (command, mark) = child(&dir, "slow", "slow-exit");
    assert!(
        matches!(one_frame(&command, THREE), Ok(None)) && !mark.exists(),
        "a capture whose output ends before it leaves is waited for: no frame, no failure, no signal"
    );
    let (command, mark) = child(&dir, "slow2", "slow-exit");
    let items = whole(command, 0.5);
    assert!(
        items.iter().all(|i| matches!(i, Ok(None))) && !mark.exists(),
        "a stream whose output ends before it leaves ends cleanly"
    );
}

#[test]
fn a_capture_that_gave_its_frame() {
    let dir = folder("one");
    let (command, mark) = child(&dir, "one", "frame");
    assert!(
        matches!(one_frame(&command, THREE), Ok(Some(_))) && mark.exists(),
        "a capture that gave its frame is asked to stop, not killed"
    );
}

#[test]
fn a_stream_whose_reader_leaves_early() {
    let dir = folder("left");
    let (command, mark) = child(&dir, "left", "late");
    let mut stream = Stream::start(&command, 0.5).unwrap();
    // a None is an idle turn, not a frame
    let (mut idle, mut first) = (false, None);
    for item in stream.by_ref().take(10) {
        match item {
            Ok(None) => idle = true,
            Ok(Some(frame)) => {
                first = Some(frame);
                break;
            }
            Err(_) => break,
        }
    }
    assert!(
        first.is_some() && idle,
        "a stream gives its frame, after an idle turn"
    );
    stream.close();
    assert!(
        mark.exists(),
        "a stream whose reader leaves early is asked to stop, not killed"
    );
}

#[test]
fn a_capture_whose_output_ends_but_which_stays() {
    let dir = folder("stays");
    let (command, _) = child(&dir, "stays", "deaf-stays");
    let (got, seconds) = took(|| one_frame(&command, THREE));
    assert!(
        got.is_err() && seconds < 7.0,
        "a capture whose output ends but which stays and does not listen is a failure, not a clean end"
    );
}

#[test]
fn a_stream_whose_output_ends_but_which_stays() {
    let dir = folder("stays2");
    let (command, _) = child(&dir, "stays2", "deaf-stays");
    let (items, seconds) = took(|| whole(command, 0.5));
    assert!(
        items.last().is_some_and(|i| i.is_err()) && seconds < 7.0,
        "... and the same for a stream ({seconds} s)"
    );
}

// --- tests/strip_slow_start_test.py: a capture whose first frame is slow is no failure (#103) ---

#[test]
fn a_first_frame_after_5_s() {
    let (got, seconds) = took(|| one_frame(&fake(&["slow", "5"]), ONE_FRAME_WAIT));
    assert!(
        matches!(got, Ok(Some(_))),
        "a first frame after 5 s is taken, not a failure ({seconds} s)"
    );
    // (const) the limit is at least 12 s: the slowest first frame seen under load was 10.1 s
    const { assert!(ONE_FRAME_WAIT >= 12.0) };
}

#[test]
fn a_capture_that_gives_nothing_fails_at_the_limit() {
    let (got, seconds) = took(|| one_frame(&fake(&["slow", "99"]), THREE));
    assert!(
        matches!(&got, Err(e) if e.contains("no frame")) && seconds < THREE + 3.0,
        "a capture that gives nothing still fails, at the limit ({got:?}, {seconds} s)"
    );
}

// --- tests/strip_capture_late_test.py: the limit holds once it has passed (#38) ---

#[test]
fn a_frame_after_the_limit_is_not_taken() {
    let dir = folder("late");
    let script = dir.join("late.sh");
    fs::write(
        &script,
        "trap '' TERM\nsleep 3.4\n\
         printf 'HLC1\\002\\000\\000\\000\\001\\000\\000\\000\\000\\000\\000\\000\\000\\000\\000\\000'\n\
         exec sleep 30\n",
    )
    .unwrap();
    let command = words(&["sh", &script.to_string_lossy()]);
    let (got, seconds) = took(|| one_frame(&command, THREE));
    assert!(
        matches!(&got, Err(e) if e.contains("no frame")) && seconds < 7.0,
        "a frame that comes after the 3 s limit is not taken: the capture failed ({got:?})"
    );
}

// --- tests/strip_stream_back_test.py: the look at the stream has a limit ---

#[test]
fn a_list_of_the_displays_that_does_not_come() {
    let dir = folder("list");
    let tool = dir.join("tool");
    executable(&tool, "#!/bin/sh\nexec sleep 60\n");
    let (got, seconds) = took(|| displays(&tool, THREE));
    assert!(
        (THREE..THREE + 2.0).contains(&seconds),
        "the list of the displays has a limit of some seconds ({seconds} s)"
    );
    assert!(
        matches!(&got, Err(e) if e.contains("list") && e.contains(" 3 s")),
        "a list that does not come is a failure of the stream, which says its limit ({got:?})"
    );
}

#[test]
fn a_list_of_the_displays_after_3_s_is_still_taken() {
    // the search for the row waits the real limit for the list, not the tests' short one
    let dir = folder("list-late");
    let tool = dir.join("tool");
    executable(
        &tool,
        "#!/bin/sh\n[ \"$1\" = list ] && { sleep 4; printf '0 2560 4\\n'; exit 0; }\nexit 1\n",
    );
    let got = hellolink::capture::locate(&tool, hellolink::capture::Colour::Srgb, &mut |_| {});
    assert!(
        !matches!(&got, Err(e) if e.contains("no list of the displays")),
        "a list of the displays that comes after 4 s is taken ({got:?})"
    );
}

#[test]
fn a_listing_of_the_game_s_window_says_why_it_failed() {
    // #651, step 2: the reader's waiting text gives a failed listing's reason, which names the
    // window, not the displays; the tool's own reason is kept as it said it
    let dir = folder("window-list-why");
    let (late, gone) = (dir.join("late"), dir.join("gone"));
    executable(&late, "#!/bin/sh\nexec sleep 60\n");
    executable(
        &gone,
        "#!/bin/sh\necho 'no window of Wow to capture' >&2\nexit 3\n",
    );
    let (got, seconds) = took(|| hellolink::capture::game_window(&late, None, THREE));
    assert!(
        (THREE..THREE + 2.0).contains(&seconds)
            && matches!(&got, Err(e) if e == "no list of the game's window in 3 s"),
        "a listing of the window that does not come names the window ({got:?}, {seconds} s)"
    );
    let got = hellolink::capture::game_window(&gone, None, THREE);
    assert!(
        matches!(&got, Err(e) if e == "no window of Wow to capture"),
        "the tool's reason, as it said it ({got:?})"
    );
}

// --- review round 1: a child of the capture that keeps a pipe open (#198) ---

/// `f` in a thread of its own: its result and seconds, or None when it took more than
/// `seconds` (the thread is left).
fn within<T: Send + 'static>(
    seconds: f64,
    f: impl FnOnce() -> T + Send + 'static,
) -> Option<(T, f64)> {
    let (tx, rx) = std::sync::mpsc::channel();
    thread::spawn(move || {
        let began = Instant::now();
        let out = f();
        let _ = tx.send((out, began.elapsed().as_secs_f64()));
    });
    rx.recv_timeout(Duration::from_secs_f64(seconds)).ok()
}

#[test]
fn a_child_of_the_capture_that_keeps_stderr_open() {
    // the capture fails with its reason, and leaves a child that keeps stderr open for 60 s
    let command = words(&[
        "sh",
        "-c",
        "sleep 60 >/dev/null & printf 'no display' >&2; exit 3",
    ]);
    let got = within(15.0, move || one_frame(&command, ONE_FRAME_WAIT));
    assert!(
        matches!(&got, Some((Err(e), s)) if e == "no display" && *s < 8.0),
        "a child of the capture that keeps stderr open holds the reader at most some seconds, and the reason still comes ({got:?})"
    );
}

#[test]
fn a_child_of_the_list_that_keeps_stdout_open() {
    let dir = folder("list-child");
    let tool = dir.join("tool");
    executable(
        &tool,
        "#!/bin/sh\nprintf '0 2560 4\\n'\nsleep 60 2>/dev/null &\n",
    );
    let got = within(15.0, move || displays(&tool, THREE));
    assert!(
        matches!(&got, Some((Ok(d), s)) if d == &[(0, 2560, 4)] && *s < 8.0),
        "a list whose child keeps stdout open is read whole, within some seconds ({got:?})"
    );
}

#[test]
fn a_child_of_the_stream_that_keeps_stdout_open() {
    // one frame, then the capture leaves; its child keeps stdout open for 60 s
    let command = words(&[
        "sh",
        "-c",
        &format!("'{FAKE}' slow 0; sleep 60 2>/dev/null & exit 0"),
    ]);
    let got = within(15.0, move || {
        let mut stream = Stream::start(&command, 0.3).unwrap();
        let first = stream
            .by_ref()
            .take(20)
            .find(|item| !matches!(item, Ok(None)));
        let closed = stream.close();
        (
            matches!(first, Some(Ok(Some(_)))),
            closed.is_some_and(|e| e.threads_ended),
        )
    });
    assert!(
        matches!(&got, Some(((true, true), s)) if *s < 8.0),
        "a stream left early ends its reader thread, though a child of the capture keeps stdout open ({got:?})"
    );
}

// --- review round 2 of #198 ---

#[test]
fn a_child_of_the_capture_that_keeps_writing() {
    // the capture fails; its child writes to stderr without end
    let command = words(&["sh", "-c", "yes hellolink-test-writer >&2 & exit 3"]);
    let got = within(15.0, move || {
        one_frame(&command, ONE_FRAME_WAIT).map(|_| ())
    });
    let _ = Command::new("pkill")
        .args(["-f", "yes hellolink-test-writer"])
        .status();
    assert!(
        matches!(&got, Some((Err(_), s)) if *s < 8.0),
        "a child of the capture that keeps writing to its stderr holds the reader at most some seconds ({:?})",
        got.map(|(r, s)| (r.map_err(|e| e.len()), s))
    );
}

#[test]
fn a_child_of_the_capture_outside_its_group() {
    let got = within(15.0, || one_frame(&fake(&["escape", "30"]), THREE));
    assert!(
        matches!(&got, Some((Err(e), s)) if e.contains("kept its output open") && *s < 10.0),
        "a capture that left a child outside its group with its output open is a failure that says so ({got:?})"
    );
    assert!(
        hellolink::capture::reader_left(),
        "... and the process knows a reader thread was left, so that watch does not try again"
    );
    let dir = folder("list-escape");
    let tool = dir.join("tool");
    executable(
        &tool,
        &format!("#!/bin/sh\nprintf '0 2560 4\\n'\nexec '{FAKE}' escape 30\n"),
    );
    let got = within(15.0, move || displays(&tool, THREE));
    assert!(
        matches!(&got, Some((Err(e), s)) if e.contains("kept its output open") && *s < 10.0),
        "... and so is a list of the displays ({got:?})"
    );
}

#[test]
fn the_capture_group_is_not_named_after_the_capture() {
    // its stderr says its process group; it fails, so the stream ends with that text
    let command = words(&["sh", "-c", "ps -o pgid= -p $$ >&2; exit 3"]);
    let stream = Stream::start(&command, 0.3).unwrap();
    let pid = stream.pid();
    let items = within(15.0, move || stream.collect::<Vec<_>>()).unwrap().0;
    let group: u32 = match items.last() {
        Some(Err(e)) => e.trim().parse().unwrap(),
        other => panic!("no group in {other:?}"),
    };
    assert_ne!(
        group, pid,
        "the capture's process group is named after a keeper the reader holds unreaped, not after the capture, whose id is freed when it is reaped"
    );
}

#[test]
fn a_frame_taken_after_the_limit_is_late() {
    // the frame is there, but the reader takes it after the limit (it was held up)
    let (tx, rx) = std::sync::mpsc::channel();
    tx.send("frame").unwrap();
    let end = Instant::now() - Duration::from_millis(1);
    assert_eq!(
        first_by(&rx, end),
        (Some("frame"), false),
        "a frame taken after the limit is late, though it was there: the limit holds on a good receive too"
    );
    let (tx, rx) = std::sync::mpsc::channel();
    tx.send("frame").unwrap();
    assert_eq!(
        first_by(&rx, Instant::now() + Duration::from_secs(1)),
        (Some("frame"), true),
        "... and one taken in time is in time"
    );
}

/// A capture tool that answers `[--window Wow] list | stream ...` with one 2560 x 4 frame of the
/// row, and writes each call's arguments to `log`. `window`: "ok", "none" (no game window),
/// "blank" (the window's frames show no row) or
/// "fails" (the window is listed, but its capture fails, as a minimised one gives no frame).
fn window_tool(dir: &Path, window: &str) -> (PathBuf, PathBuf) {
    let tool = dir.join("tool");
    let log = dir.join("calls.log");
    let frame = frame_file(dir);
    // a frame of the window with no row in it: a loading screen
    let blank = dir.join("blank.bin");
    let mut data = b"HLC1".to_vec();
    data.extend(2560u32.to_le_bytes());
    data.extend(4u32.to_le_bytes());
    data.extend(vec![0u8; 2560 * 4 * 4]);
    fs::write(&blank, data).unwrap();
    let blank_stream = format!("[ \"$1\" = stream ] && exec cat '{}'", blank.display());
    // "escape": the window's listing leaves a child that keeps its output open (review of #666)
    let escape = format!("exec '{FAKE}' escape 30");
    let (refuse, fails) = match window {
        "none" => ("exit 3", String::new()),
        "escape" => (escape.as_str(), String::new()),
        "fails" => ("", "[ \"$1\" = stream ] && exit 2".to_string()),
        "blank" => ("", blank_stream),
        _ => ("", String::new()),
    };
    executable(
        &tool,
        &format!(
            "#!/bin/sh\necho \"$*\" >> '{}'\nif [ \"$1\" = --window ]; then {refuse}\n  [ \"$2\" = Wow ] || exit 3; shift 2; {fails}\nfi\ncase \"$1\" in list) printf '0 2560 4\\n' ;; stream) cat '{frame}' ;; *) exit 1 ;; esac\n",
            log.display()
        ),
    );
    (tool, log)
}

#[test]
fn the_search_reads_the_games_window_first() {
    // the owner, 23 Nov 2026: the capture takes the game's window, so that another window over
    // the game does not hide the row
    let dir = folder("window-first");
    let (tool, log) = window_tool(&dir, "ok");
    let got = hellolink::capture::locate(&tool, hellolink::capture::Colour::Srgb, &mut |_| {});
    assert!(
        matches!(got, Ok(Ok((-1, 2560, _)))),
        "the row is found in the game's window, display -1 ({got:?})"
    );
    let calls = fs::read_to_string(&log).unwrap();
    assert!(
        calls.lines().next() == Some("--window Wow list")
            && calls
                .lines()
                .any(|l| l.starts_with("--window Wow stream 0 0 0 2560")),
        "the game's window is listed, then read: {calls}"
    );
    assert!(
        !calls.lines().any(|l| l == "list"),
        "no display is listed when the window shows the row: {calls}"
    );
    // the place found carries its source to the stream (review of #316: no flag beside it)
    let command = hellolink::capture::Colour::Srgb.stream(&tool, &[-1, 0, 0, 2560, 6, 60]);
    assert_eq!(
        command[1..],
        [
            "--window", "Wow", "stream", "0", "0", "0", "2560", "6", "60"
        ],
        "the stream of a place in the window takes the window"
    );
    let command = hellolink::capture::Colour::Srgb.stream(&tool, &[1, 0, 0, 2560, 6, 60]);
    assert_eq!(
        command[1..],
        ["stream", "1", "0", "0", "2560", "6", "60"],
        "the stream of a place on a display takes the display"
    );
}

#[test]
fn with_no_game_window_the_search_reads_the_displays() {
    let dir = folder("window-none");
    let (tool, log) = window_tool(&dir, "none");
    let got = hellolink::capture::locate(&tool, hellolink::capture::Colour::Srgb, &mut |_| {});
    assert!(
        matches!(got, Ok(Ok((0, 2560, _)))),
        "the row is found on display 0 ({got:?})"
    );
    let calls = fs::read_to_string(&log).unwrap();
    assert!(
        calls.lines().any(|l| l == "list")
            && calls.lines().any(|l| l.starts_with("stream 0 0 0 2560")),
        "the displays are listed and read, with no --window: {calls}"
    );
}

#[test]
fn a_window_whose_capture_fails_leaves_the_search_to_the_displays() {
    // review of #316: a failed capture of the window (a minimised one gives no frame) is no
    // reason to stop looking
    let dir = folder("window-fails");
    let (tool, log) = window_tool(&dir, "fails");
    let got = hellolink::capture::locate(&tool, hellolink::capture::Colour::Srgb, &mut |_| {});
    assert!(
        matches!(got, Ok(Ok((0, 2560, _)))),
        "the row is found on display 0 after the window failed ({got:?})"
    );
    let calls = fs::read_to_string(&log).unwrap();
    assert!(
        calls.lines().any(|l| l.starts_with("--window Wow stream"))
            && calls.lines().any(|l| l == "list"),
        "the window was tried, then the displays: {calls}"
    );
}

#[test]
fn a_window_that_shows_no_row_is_looked_at_again_not_the_displays() {
    // 23 Nov 2026, at two /reloads, the search turned to a display that showed the row a moment
    // later, and the reader stayed there; the window's frames had most likely no row (a loading
    // screen, not recorded)
    let dir = folder("window-blank");
    let (tool, log) = window_tool(&dir, "blank");
    let got = hellolink::capture::locate(&tool, hellolink::capture::Colour::Srgb, &mut |_| {});
    assert!(
        matches!(&got, Ok(Err(why)) if why.contains("game's window")),
        "no row in the game's window: no row this search ({got:?})"
    );
    let calls = fs::read_to_string(&log).unwrap();
    assert!(
        !calls
            .lines()
            .any(|l| l == "list" || l.starts_with("stream ")),
        "the displays are not looked at: {calls}"
    );
}

#[test]
fn a_window_with_no_row_is_tried_five_searches_then_the_displays_once() {
    // review of #321: a window that never shows the row must not hold the reader from a display
    use hellolink::capture::{
        Found, NO_ROW_IN_WINDOW, SearchFrom, WINDOW_TRIES, next_blank, window_first,
    };
    type Searched = Result<Result<Found, String>, String>;
    let no_row: Searched = Ok(Err(NO_ROW_IN_WINDOW.into()));
    let mut blank = 0;
    let mut firsts = vec![];
    for _ in 0..WINDOW_TRIES + 1 {
        firsts.push(window_first(SearchFrom::Window, blank));
        blank = next_blank(blank, &no_row);
    }
    assert_eq!(
        firsts,
        [true, true, true, true, true, false],
        "five searches in the window, then one on the displays"
    );
    let elsewhere: Searched = Ok(Err("no row on any display".into()));
    assert_eq!(next_blank(blank, &elsewhere), 0, "then the window again");
    assert!(
        !window_first(SearchFrom::Displays, 0),
        "never with --display"
    );
}

// --- #348: the game's process, by `pgrep -f` ---

#[test]
fn process_runs_finds_a_running_process_and_not_a_missing_one() {
    // a process of its own: macOS's pgrep leaves out its own ancestors, so not this test
    let game = Game::start();
    assert_eq!(
        hellolink::capture::process_runs(&game.pattern),
        Ok(true),
        "pgrep finds a running process ({})",
        game.pattern
    );
    assert_eq!(
        hellolink::capture::process_runs("no-such-process-c1d2e3f4"),
        Ok(false),
        "pgrep finds no process of a name nobody runs"
    );
}

#[test]
fn a_game_that_ends_during_the_search_leaves_the_displays_unread() {
    // #348, review round 1: a game that quits closes its window before its process ends; the
    // search finds no window then, and asks again before it would read a display
    let dir = folder("window-game-ended");
    let (tool, log) = window_tool(&dir, "none");
    let got = hellolink::capture::locate_in(
        &tool,
        hellolink::capture::Colour::Srgb,
        hellolink::capture::SearchFrom::Window,
        None,
        &mut || false,
        &mut |_| {},
    );
    assert_eq!(
        got,
        Ok(Err(hellolink::capture::NO_GAME.to_string())),
        "with no game by then, the search ends without a display"
    );
    let calls = fs::read_to_string(&log).unwrap();
    assert!(
        calls.lines().all(|l| l.starts_with("--window Wow ")),
        "only the game's window was asked for, no display listed or read: {calls}"
    );
}

#[test]
fn a_game_that_ends_while_the_displays_are_listed_leaves_them_unread() {
    // review of #349, round 2: the list of the displays may wait seconds; each capture of a
    // display asks again
    let dir = folder("display-game-ended");
    let (tool, log) = window_tool(&dir, "none");
    let mut asked = 0;
    let got = hellolink::capture::locate_in(
        &tool,
        hellolink::capture::Colour::Srgb,
        hellolink::capture::SearchFrom::Window,
        None,
        &mut || {
            asked += 1;
            asked == 1 // runs when the displays are listed, then ends
        },
        &mut |_| {},
    );
    assert_eq!(
        got,
        Ok(Err(hellolink::capture::NO_GAME.to_string())),
        "the search ends without a display read"
    );
    let calls = fs::read_to_string(&log).unwrap();
    assert!(
        calls.lines().any(|l| l == "list") && !calls.lines().any(|l| l.starts_with("stream")),
        "the displays were listed, none was read: {calls}"
    );
}

#[test]
fn a_game_window_that_is_a_thumbnail_is_named_in_the_reason() {
    // 29 Nov 2026: Stage Manager moved the game into its side strip; the window server's game
    // window was 201 x 161, it gave no frame, and the reader said only "no row on any display"
    let dir = folder("window-thumbnail");
    let tool = dir.join("tool");
    let blank = dir.join("blank.bin");
    let mut data = b"HLC1".to_vec();
    data.extend(2560u32.to_le_bytes());
    data.extend(4u32.to_le_bytes());
    data.extend(vec![0u8; 2560 * 4 * 4]);
    fs::write(&blank, data).unwrap();
    executable(
        &tool,
        &format!(
            "#!/bin/sh\nif [ \"$1\" = --window ]; then\n  case \"$3\" in list) printf '0 201 161\\n' ;; *) exit 2 ;; esac\n  exit 0\nfi\ncase \"$1\" in list) printf '0 2560 4\\n' ;; stream) cat '{}' ;; *) exit 1 ;; esac\n",
            blank.display()
        ),
    );
    let got = hellolink::capture::locate_in(
        &tool,
        hellolink::capture::Colour::Srgb,
        hellolink::capture::SearchFrom::Window,
        None,
        &mut || true,
        &mut |_| {},
    );
    let why = match got {
        Ok(Err(why)) => why,
        other => panic!("no row found: {other:?}"),
    };
    assert!(
        why.contains("thumbnail") && why.contains("201x161"),
        "the reason names the thumbnail and its size: {why}"
    );
}

#[test]
fn a_thumbnail_that_gives_frames_with_no_row_is_named_and_still_counted() {
    // review of #390: a thumbnail whose capture gives frames (with no row) ends the search early,
    // as a loading screen does; its reason names the thumbnail too, and still counts towards the
    // five searches in the window before a display (`next_blank` reads the reason by its start)
    use hellolink::capture::{NO_ROW_IN_WINDOW, next_blank};
    let dir = folder("window-thumbnail-frames");
    let tool = dir.join("tool");
    let blank = dir.join("blank.bin");
    let mut data = b"HLC1".to_vec();
    data.extend(2560u32.to_le_bytes());
    data.extend(4u32.to_le_bytes());
    data.extend(vec![0u8; 2560 * 4 * 4]);
    fs::write(&blank, data).unwrap();
    executable(
        &tool,
        &format!(
            "#!/bin/sh\nif [ \"$1\" = --window ]; then\n  case \"$3\" in list) printf '0 201 161\\n' ;; stream) cat '{0}' ;; *) exit 1 ;; esac\n  exit 0\nfi\ncase \"$1\" in list) printf '0 2560 4\\n' ;; stream) cat '{0}' ;; *) exit 1 ;; esac\n",
            blank.display()
        ),
    );
    let got = hellolink::capture::locate_in(
        &tool,
        hellolink::capture::Colour::Srgb,
        hellolink::capture::SearchFrom::Window,
        None,
        &mut || true,
        &mut |_| {},
    );
    let why = match &got {
        Ok(Err(why)) => why.clone(),
        other => panic!("no row found: {other:?}"),
    };
    assert!(
        why.starts_with(NO_ROW_IN_WINDOW) && why.contains("thumbnail") && why.contains("201x161"),
        "no row in the window, and the thumbnail named with its size: {why}"
    );
    assert_eq!(
        next_blank(2, &got),
        3,
        "it counts as a search of the window with no row"
    );
}

#[test]
fn a_look_again_at_a_window_that_gives_no_frame_ends_within_its_wait() {
    // review of #396: one look at the game's window from a display (#395) listed the window and
    // then waited for two captures, each up to ONE_FRAME_WAIT: about 34 s in the display's gap when
    // the window gives no frame. The whole look shares LOOK_AGAIN_WAIT.
    use hellolink::capture::{LOOK_AGAIN_WAIT, STOP_WAIT, look_at_window};
    let dir = folder("look-again-no-frame");
    let tool = dir.join("tool");
    executable(
        &tool,
        "#!/bin/sh\nif [ \"$1\" = --window ]; then\n  case \"$3\" in list) printf '0 4112 2658\\n'; exit 0 ;; *) exec sleep 60 ;; esac\nfi\nexit 1\n",
    );
    let began = Instant::now();
    let got = look_at_window(
        &tool,
        hellolink::capture::Colour::Srgb,
        None,
        None,
        &mut || true,
        &mut |_| {},
    );
    let took = began.elapsed().as_secs_f64();
    // the budget is the look's wait and STOP_WAIT before the kill; 1 s for the signal and the reaping
    let bound = LOOK_AGAIN_WAIT + STOP_WAIT + 1.0;
    assert!(
        matches!(got, Ok(None)) && took < bound,
        "a window with no frame gives no place within {bound} s (took {took:.1} s: {got:?})"
    );
}

#[test]
fn a_look_at_a_window_listed_before_lists_it_no_more_and_ends_within_its_wait() {
    // #651, the redesign: the looks of a game start come back to back, each after the reader's own
    // listing of the window; the look takes that size and starts no second listing (CPU). Its
    // frames share the 30 s of a first frame (12 Dec 2026: LOOK_AGAIN_WAIT gave the mini's 4K window
    // no frame)
    use hellolink::capture::{STOP_WAIT, look_at_window};
    let dir = folder("look-listed-no-frame");
    let tool = dir.join("tool");
    let listed = dir.join("listed");
    executable(
        &tool,
        &format!(
            "#!/bin/sh\nif [ \"$1\" = --window ]; then\n  case \"$3\" in list) touch '{}'; printf '0 4112 2658\\n'; exit 0 ;; *) exec sleep 60 ;; esac\nfi\nexit 1\n",
            listed.display()
        ),
    );
    let began = Instant::now();
    let got = look_at_window(
        &tool,
        hellolink::capture::Colour::Srgb,
        Some((4112, 2658)),
        None,
        &mut || true,
        &mut |_| {},
    );
    let took = began.elapsed().as_secs_f64();
    let bound = 30.0 + STOP_WAIT + 1.0;
    // Err too: READER_LEFT is one flag for this test process, and another test (a listing that
    // leaves a child, `window_tool`'s "escape") may set it during these 30 s (CI, #709)
    assert!(
        !matches!(got, Ok(Some(_))) && took < bound,
        "a window with no frame gives no place within {bound} s (took {took:.1} s: {got:?})"
    );
    assert!(!listed.exists(), "the look did not list the window again");
}

#[test]
fn a_look_at_a_listed_window_waits_for_a_slow_first_frame() {
    // 12 Dec 2026: on the mini's 4K display each look of a game start started the window's
    // stream and stopped it within LOOK_AGAIN_WAIT (3 s) with no frame, and the reader waited
    // with "no row in the game's window yet". On 23 Dec 2026 the capture service opened a stream
    // 16.8 s after it was asked. Here the frame takes 17 s: the look still reads the row in it.
    use hellolink::capture::look_at_window;
    let dir = folder("look-listed-slow-frame");
    let tool = dir.join("tool");
    let frame = frame_file(&dir);
    executable(
        &tool,
        &format!(
            "#!/bin/sh\nif [ \"$1\" = --window ]; then\n  case \"$3\" in list) printf '0 2560 4\\n'; exit 0 ;; stream) sleep 17; exec cat '{frame}' ;; esac\nfi\nexit 1\n"
        ),
    );
    let got = look_at_window(
        &tool,
        hellolink::capture::Colour::Srgb,
        Some((2560, 4)),
        None,
        &mut || true,
        &mut |_| {},
    );
    assert!(
        matches!(got, Ok(Some((-1, 2560, _)))),
        "the row is found in the window's slow first frame ({got:?})"
    );
}

#[test]
fn a_look_given_64_lines_reads_one_frame() {
    // the owner, 12 Dec 2026: a game start's look reads the top 64 lines (follow.rs gives it a
    // height of 64), one frame, not the same 64 lines twice
    use hellolink::capture::look_at_window;
    let dir = folder("look-64-lines");
    let (tool, log) = window_tool(&dir, "blank");
    let got = look_at_window(
        &tool,
        hellolink::capture::Colour::Srgb,
        Some((2560, 64)),
        None,
        &mut || true,
        &mut |_| {},
    );
    let calls = fs::read_to_string(&log).unwrap();
    let streams: Vec<&str> = calls
        .lines()
        .filter(|l| l.starts_with("--window Wow stream"))
        .collect();
    assert!(
        matches!(got, Ok(None)) && streams.len() == 1 && streams[0].contains(" 2560 64 "),
        "one capture of the top 64 lines ({got:?}: {calls})"
    );
}

#[test]
fn a_look_at_the_window_asks_for_the_game_before_each_capture_after_a_wait() {
    // review of #665, P1 2 (LESSONS.md: the game checked again after any wait before a capture):
    // the top 64 lines show no row, and the game ends meanwhile: no capture of the whole window.
    // The first capture of a look given the listed size comes just after the caller's own check
    // of the game: no second check before it.
    use hellolink::capture::look_at_window;
    let dir = folder("look-game-ended");
    let (tool, log) = window_tool(&dir, "blank");
    let mut asked = 0;
    let got = look_at_window(
        &tool,
        hellolink::capture::Colour::Srgb,
        Some((2560, 4)),
        None,
        &mut || {
            asked += 1;
            false
        },
        &mut |_| {},
    );
    let calls = fs::read_to_string(&log).unwrap();
    let captures = calls
        .lines()
        .filter(|l| l.starts_with("--window Wow stream"))
        .count();
    assert!(
        matches!(got, Ok(None)) && captures == 1 && asked == 1,
        "one capture, the top lines; the game asked for once, before the whole window ({got:?}, \
         asked {asked}: {calls})"
    );
    // a look that lists the window itself (from a display, #395): the game asked for after the
    // listing, before any capture
    let dir = folder("look-listed-game-ended");
    let (tool, log) = window_tool(&dir, "blank");
    let got = look_at_window(
        &tool,
        hellolink::capture::Colour::Srgb,
        None,
        None,
        &mut || false,
        &mut |_| {},
    );
    let calls = fs::read_to_string(&log).unwrap();
    assert!(
        matches!(got, Ok(None))
            && calls.lines().any(|l| l == "--window Wow list")
            && !calls.lines().any(|l| l.starts_with("--window Wow stream")),
        "the window listed, and no capture of it with no game ({got:?}: {calls})"
    );
}

#[test]
fn the_search_asks_for_the_game_before_each_capture_of_the_window() {
    // review of #665, P1 2: the search lists the game's window, which may wait seconds; with no
    // game by then, no capture of the window
    let dir = folder("search-window-game-ended");
    let (tool, log) = window_tool(&dir, "blank");
    let got = hellolink::capture::locate_in(
        &tool,
        hellolink::capture::Colour::Srgb,
        hellolink::capture::SearchFrom::Window,
        None,
        &mut || false,
        &mut |_| {},
    );
    assert_eq!(
        got,
        Ok(Err(hellolink::capture::NO_GAME.to_string())),
        "with no game, the search ends without a capture"
    );
    let calls = fs::read_to_string(&log).unwrap();
    assert!(
        calls.lines().any(|l| l == "--window Wow list")
            && !calls.lines().any(|l| l.contains("stream")),
        "the window listed, and nothing captured: {calls}"
    );
}

#[test]
fn a_window_listing_that_left_a_reader_thread_ends_the_search_and_the_look() {
    // review of #666, P1 4: a listing of the game's window whose pipe's reader thread was left
    // ends the search (no listing of the displays) and the look from a display (#395), as a
    // capture's failure does (capture::reader_left): the watch ends.
    let dir = folder("window-list-escape");
    let (tool, log) = window_tool(&dir, "escape");
    let got = hellolink::capture::locate_in(
        &tool,
        hellolink::capture::Colour::Srgb,
        hellolink::capture::SearchFrom::Window,
        None,
        &mut || true,
        &mut |_| {},
    );
    let calls = fs::read_to_string(&log).unwrap();
    assert!(
        matches!(&got, Err(e) if e.contains("kept its output open"))
            && !calls.lines().any(|l| l == "list"),
        "the search ends at the window's listing, with no listing of the displays ({got:?}: \
         {calls})"
    );
    let got = hellolink::capture::look_at_window(
        &tool,
        hellolink::capture::Colour::Srgb,
        None,
        None,
        &mut || true,
        &mut |_| {},
    );
    assert!(
        matches!(&got, Err(e) if e.contains("kept its output open")),
        "the look from a display ends at its listing too ({got:?})"
    );
}

#[test]
fn a_game_check_that_takes_the_look_s_time_starts_no_capture() {
    // review of #666, P2 5: the time left of a look is taken after its game check. A check that
    // takes the rest of LOOK_AGAIN_WAIT starts no capture.
    use hellolink::capture::{LOOK_AGAIN_WAIT, look_at_window};
    let dir = folder("look-check-takes-the-time");
    let (tool, log) = window_tool(&dir, "blank");
    let got = look_at_window(
        &tool,
        hellolink::capture::Colour::Srgb,
        None,
        None,
        &mut || {
            thread::sleep(Duration::from_secs_f64(LOOK_AGAIN_WAIT + 0.2));
            true
        },
        &mut |_| {},
    );
    let calls = fs::read_to_string(&log).unwrap();
    assert!(
        matches!(got, Ok(None)) && !calls.lines().any(|l| l.starts_with("--window Wow stream")),
        "no capture after the look's time is over ({got:?}: {calls})"
    );
}

// --- #409: the tool's replies on stderr, while it runs, and its exit code ---

#[test]
fn a_stream_gives_its_stderr_lines_as_they_come_and_keeps_its_exit_code() {
    let script = "printf 'shots: ready 5\\nshots: on 5 4242 1000\\npart' >&2; sleep 0.4; \
                  printf ' two\\n' >&2; sleep 3";
    let mut stream = Stream::start(&words(&["sh", "-c", script]), 0.1).unwrap();
    let mut got: Vec<String> = vec![];
    for _ in 0..100 {
        if got.len() >= 3 {
            break;
        }
        let _ = stream.next(); // an idle turn of 0.1 s at most
        got.extend(stream.replies());
    }
    assert_eq!(
        got,
        ["shots: ready 5", "shots: on 5 4242 1000", "part two"],
        "each whole line of stderr, while the tool runs, once"
    );
    assert_eq!(stream.code(), None, "no exit code while it runs");
    drop(stream);

    let script = "echo 'usage: strip_capture --window <application> list | stream ...' >&2; exit 1";
    let mut stream = Stream::start(&words(&["sh", "-c", script]), 0.1).unwrap();
    let mut last = None;
    for _ in 0..100 {
        match stream.next() {
            Some(Ok(None)) => continue,
            other => {
                last = other;
                break;
            }
        }
    }
    assert!(
        matches!(&last, Some(Err(e)) if e.starts_with("usage:")),
        "a tool that ends with an error gives its stderr ({last:?})"
    );
    assert_eq!(stream.code(), Some(1), "and its exit code is kept");
}

/// A tool that ends its saving at the end of its input (`end: input`, as #617 does), slower
/// than a signal would come, and says on stderr which came first: `eof` or `term`.
const SAVER: &str = "trap 'echo term >&2; exit 0' TERM; read line; echo \"got $line\" >&2; \
                     JUNK; cat >/dev/null; sleep 0.3; echo eof >&2";

/// A `shots` line, as `follow` sends it: from it on, the tool may save.
const SHOTS: &str = "shots 20 0.5 600000 1800 5 1 2 /tmp/frames";

#[test]
fn a_shots_stream_closes_the_tools_input_before_any_signal() {
    // review of #618, round 2: the stream knows from the `shots` line itself, not from a flag
    // that `follow` sets at its close
    let script = SAVER.replace("JUNK; ", "");
    let mut stream = Stream::start(&words(&["sh", "-c", script.as_str()]), 0.1).unwrap();
    assert!(stream.tell(SHOTS));
    let began = Instant::now();
    let ended = stream.close().unwrap();
    assert!(
        ended.error.contains("eof") && !ended.error.contains("term"),
        "the input's end first: the tool ends by itself ({:?})",
        ended.error
    );
    assert!(
        began.elapsed() < Duration::from_secs(2),
        "within the 1.2 s that the end of the input is given"
    );
}

#[test]
fn a_bad_record_from_a_shots_tool_ends_its_input_before_any_signal() {
    // review of #618, round 2: a pipe that gives what is not a record ends the stream inside
    // `next`; a tool that may save gets the end of its input first there too
    let script = SAVER.replace("JUNK", "printf JUNKJUNKJUNKJUNK");
    let mut stream = Stream::start(&words(&["sh", "-c", script.as_str()]), 0.1).unwrap();
    assert!(stream.tell(SHOTS));
    let mut last = None;
    for _ in 0..100 {
        match stream.next() {
            Some(Ok(None)) => continue,
            other => {
                last = other;
                break;
            }
        }
    }
    assert!(
        matches!(&last, Some(Err(e)) if e.starts_with("bad output")),
        "the stream ends on the bad record ({last:?})"
    );
    let said = stream.replies();
    assert!(
        said.contains(&format!("got {SHOTS}")),
        "the tool had its shots line ({said:?})"
    );
    assert!(
        said.contains(&"eof".to_string()) && !said.contains(&"term".to_string()),
        "the input's end first: the tool ends by itself ({said:?})"
    );
}
