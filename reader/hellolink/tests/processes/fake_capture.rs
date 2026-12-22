//! The fake capture tool (src/bin/fake_capture.rs) keeps the real tool's contract for the
//! `band` line (docs/specs/409.md, section 4; #651): the answers and their order, and the HLC2
//! frame sizes after a band. It refuses at its start the commands that the tool refuses. The
//! reader's tests of a band moved in place rely on it.

use std::fs;
use std::io::{BufRead, BufReader, Read, Write};
use std::path::Path;
use std::process::{Child, ChildStdin, Command, Stdio};
use std::sync::mpsc::{self, Receiver};
use std::thread;
use std::time::{Duration, Instant};

const FAKE: &str = env!("CARGO_BIN_EXE_fake_capture");

/// One HLC2 record of the pipe.
struct Record {
    w: u32,
    h: u32,
    flags: u32,
    display_ns: u64,
    pixels: Vec<u8>,
}

/// The fake tool on a script of one `stream` line, with its stdin open: its records and its
/// stderr lines as they come. It is killed when dropped.
struct Tool {
    child: Child,
    stdin: ChildStdin,
    records: Receiver<Result<Record, String>>,
    errs: Receiver<String>,
}

impl Tool {
    fn start(name: &str, script: &str, args: &[&str]) -> Tool {
        let state = Path::new(env!("CARGO_TARGET_TMPDIR")).join(format!("fake-{name}"));
        let _ = fs::remove_dir_all(&state);
        fs::create_dir_all(&state).unwrap();
        fs::write(state.join("script"), script).unwrap();
        let mut child = Command::new(FAKE)
            .args(args)
            .env("HELLOLINK_FAKE_SCRIPT", state.join("script"))
            .env("HELLOLINK_FAKE_STATE", &state)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .spawn()
            .unwrap();
        let mut out = child.stdout.take().unwrap();
        let (tx, records) = mpsc::channel();
        thread::spawn(move || {
            loop {
                let mut head = [0u8; 32];
                if out.read_exact(&mut head[..4]).is_err() {
                    return;
                }
                if &head[..4] != b"HLC2" {
                    let _ = tx.send(Err(format!("not an HLC2 record: {:?}", &head[..4])));
                    return;
                }
                if out.read_exact(&mut head[4..]).is_err() {
                    return;
                }
                let word = |i: usize| u32::from_le_bytes(head[i..i + 4].try_into().unwrap());
                let (w, h) = (word(4), word(8));
                let mut pixels = vec![0; w as usize * h as usize * 4];
                if out.read_exact(&mut pixels).is_err() {
                    return;
                }
                let record = Record {
                    w,
                    h,
                    flags: word(12),
                    display_ns: u64::from_le_bytes(head[16..24].try_into().unwrap()),
                    pixels,
                };
                if tx.send(Ok(record)).is_err() {
                    return;
                }
            }
        });
        let err = child.stderr.take().unwrap();
        let (etx, errs) = mpsc::channel();
        thread::spawn(move || {
            for line in BufReader::new(err).lines().map_while(Result::ok) {
                if etx.send(line).is_err() {
                    return;
                }
            }
        });
        let stdin = child.stdin.take().unwrap();
        Tool {
            child,
            stdin,
            records,
            errs,
        }
    }

    /// The next record, within `seconds`.
    fn record(&self, seconds: f64) -> Record {
        match self.records.recv_timeout(Duration::from_secs_f64(seconds)) {
            Ok(Ok(record)) => record,
            Ok(Err(e)) => panic!("{e}"),
            Err(_) => panic!("no record in {seconds} s"),
        }
    }

    /// The next record whose size is `w` x `h`, within `seconds`; the records before it.
    fn until_size(&self, w: u32, h: u32, seconds: f64) -> (Record, Vec<Record>) {
        let end = Instant::now() + Duration::from_secs_f64(seconds);
        let mut before = vec![];
        loop {
            let left = end.saturating_duration_since(Instant::now()).as_secs_f64();
            let record = self.record(left.max(0.001));
            if (record.w, record.h) == (w, h) {
                return (record, before);
            }
            before.push(record);
        }
    }

    /// Writes one control line.
    fn line(&mut self, text: &str) {
        writeln!(self.stdin, "{text}").unwrap();
        self.stdin.flush().unwrap();
    }

    /// The next stderr line, within 3 s.
    fn answer(&self) -> String {
        self.errs
            .recv_timeout(Duration::from_secs(3))
            .unwrap_or_else(|_| panic!("no answer on stderr in 3 s"))
    }

    /// The exit code within `seconds` (None: still running), and the stderr lines so far.
    fn ended(&mut self, seconds: f64) -> (Option<i32>, Vec<String>) {
        let end = Instant::now() + Duration::from_secs_f64(seconds);
        let code = loop {
            if let Some(status) = self.child.try_wait().unwrap() {
                break status.code();
            }
            if Instant::now() > end {
                break None;
            }
            thread::sleep(Duration::from_millis(20));
        };
        thread::sleep(Duration::from_millis(100)); // the stderr thread's last lines
        (code, self.errs.try_iter().collect())
    }
}

impl Drop for Tool {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

/// A `stream` line of `count` identical frames of seq 1, `gap` seconds apart.
fn frames(count: usize, gap: &str) -> String {
    format!("stream {}\n", vec!["1"; count].join(&format!(" +{gap} ")))
}

const WINDOW: [&str; 7] = ["stream", "0", "0", "0", "2560", "4", "60"];

fn args<'a>(flags: &[&'a str]) -> Vec<&'a str> {
    let mut all = vec!["--window", "Wow"];
    all.extend(flags);
    all.extend(WINDOW);
    all
}

#[test]
fn a_band_line_narrows_a_shots_stream_from_the_next_frame() {
    let mut tool = Tool::start("band", &frames(60, "0.05"), &args(&["--shots"]));
    let first = tool.record(5.0);
    assert!(
        (first.w, first.h, first.flags) == (2560, 4, 0) && first.display_ns > 0,
        "a --shots stream gives HLC2 frames of the band of its arguments ({} x {}, flags {}, display_ns {})",
        first.w,
        first.h,
        first.flags,
        first.display_ns
    );
    tool.line("band 2600 0 10 4");
    assert_eq!(
        tool.answer(),
        "band: refused 2600 0 10 4 outside the window",
        "a band outside the window is refused"
    );
    tool.line("band 2 1 40");
    assert_eq!(
        tool.answer(),
        "control: not understood: band 2 1 40",
        "a band line with three numbers is not understood"
    );
    tool.line("band 2 1 40 2");
    assert_eq!(
        tool.answer(),
        "band: on 2 1 40 2",
        "a band inside the window is on, after the earlier answers"
    );
    let (narrow, before) = tool.until_size(40, 2, 3.0);
    assert!(
        before.iter().all(|r| (r.w, r.h) == (2560, 4)),
        "before the new band, only frames of the old band"
    );
    let cut: Vec<u8> = (1..3)
        .flat_map(|y| first.pixels[(y * 2560 + 2) * 4..(y * 2560 + 42) * 4].to_vec())
        .collect();
    assert!(
        narrow.pixels == cut,
        "the new band's pixels are cut from the window at its place"
    );
    for _ in 0..3 {
        let next = tool.record(3.0);
        assert!(
            (next.w, next.h) == (40, 2),
            "after the new band, every frame has its size ({} x {})",
            next.w,
            next.h
        );
    }
}

#[test]
fn a_band_line_without_shots_is_refused() {
    let mut tool = Tool::start("band-no-shots", &frames(40, "0.05"), &args(&[]));
    tool.line("band 2 1 40 2");
    assert_eq!(
        tool.answer(),
        "band: refused 2 1 40 2 not started with --shots",
        "a tool with no --shots refuses a band line"
    );
}

#[test]
fn a_malformed_band_line_keeps_the_band() {
    // round 1 of #653: a word among the numbers is no band, as in the tool
    let mut tool = Tool::start("band-malformed", &frames(150, "0.02"), &args(&["--shots"]));
    let mut seen = vec![tool.record(5.0)];
    tool.line("band 2 1 bad 40 2");
    assert_eq!(
        tool.answer(),
        "control: not understood: band 2 1 bad 40 2",
        "a band line with a word among its numbers is not understood"
    );
    tool.line("band 2 1 40 2 7");
    assert_eq!(
        tool.answer(),
        "control: not understood: band 2 1 40 2 7",
        "a band line with five numbers is not understood"
    );
    // the frames written after the second answer
    for _ in 0..4 {
        seen.push(tool.record(3.0));
    }
    let sizes: Vec<(u32, u32)> = seen.iter().map(|r| (r.w, r.h)).collect();
    assert!(
        sizes.iter().all(|&s| s == (2560, 4)),
        "a malformed band line keeps the band ({sizes:?})"
    );
}

#[test]
fn a_window_stream_takes_the_process_id() {
    let tool = Tool::start(
        "pid",
        &frames(3, "0.05"),
        &args(&["--pid", "4242", "--shots"]),
    );
    let first = tool.record(5.0);
    assert_eq!(
        (first.w, first.h),
        (2560, 4),
        "`--window Wow --pid 4242` streams"
    );
}

/// The fake ends at its start with exit 1 and a stderr line that starts with `line`, as the
/// tool does for that command (tools/strip_capture.swift, runTool).
fn refused_at_start(name: &str, args: &[&str], line: &str) {
    let mut tool = Tool::start(name, &frames(3, "0.05"), args);
    let (code, errs) = tool.ended(5.0);
    assert!(
        code == Some(1) && errs.iter().any(|l| l.starts_with(line)),
        "{args:?}: exit 1 with {line:?} ({code:?}, {errs:?})"
    );
}

#[test]
fn the_fake_refuses_the_commands_that_the_tool_refuses() {
    // round 1 of #653: part 2's tests must catch a malformed command
    let shots = "usage: --shots needs --window and the sRGB stream (docs/specs/409.md)";
    let window = "usage: strip_capture --window <application> [--pid <process id>] [--shots] list | stream 0";
    let display = "usage: strip_capture [--colour srgb|display] list | stream <display>";
    let cases: [(&str, &[&str], &str); 13] = [
        (
            "pid-word",
            &[
                "--window", "Wow", "--pid", "x", "stream", "0", "0", "0", "2560", "4", "60",
            ],
            window,
        ),
        (
            "pid-no-window",
            &["--pid", "4242", "stream", "0", "0", "0", "2560", "4", "60"],
            display,
        ),
        (
            "no-window",
            &["--shots", "stream", "0", "0", "0", "2560", "4", "60"],
            shots,
        ),
        (
            // the owner, 8 Dec 2026: no timed pace; the tool has no --find
            "no-find",
            &[
                "--window", "Wow", "--shots", "--find", "stream", "0", "0", "0", "2560", "4", "60",
            ],
            window,
        ),
        (
            "display-colour",
            &[
                "--colour", "display", "--window", "Wow", "--shots", "stream", "0", "0", "0",
                "2560", "4", "60",
            ],
            shots,
        ),
        (
            "bad-colour",
            &[
                "--colour", "grey", "stream", "0", "0", "0", "2560", "4", "60",
            ],
            "--colour: srgb or display, not grey",
        ),
        (
            "window-display-colour",
            &[
                "--colour", "display", "--window", "Wow", "stream", "0", "0", "0", "2560", "4",
                "60",
            ],
            "--window takes the sRGB stream only",
        ),
        (
            "window-index",
            &[
                "--window", "Wow", "--shots", "stream", "1", "0", "0", "2560", "4", "60",
            ],
            window,
        ),
        (
            "window-fps",
            &["--window", "Wow", "stream", "0", "0", "0", "2560", "4", "0"],
            window,
        ),
        (
            "window-short",
            &["--window", "Wow", "stream", "0", "0", "0", "2560", "4"],
            window,
        ),
        (
            "window-word",
            &[
                "--window", "Wow", "stream", "0", "0", "0", "2560", "4", "60", "x",
            ],
            window,
        ),
        (
            "options-order",
            &[
                "--window", "Wow", "--colour", "srgb", "stream", "0", "0", "0", "2560", "4", "60",
            ],
            window,
        ),
        (
            "display-width",
            &["stream", "0", "0", "0", "0", "4", "60"],
            display,
        ),
    ];
    for (name, args, line) in cases {
        refused_at_start(&format!("start-{name}"), args, line);
    }
}

#[test]
fn a_shots_band_outside_the_window_ends_with_exit_1() {
    let mut outside = Tool::start(
        "band-outside",
        &frames(3, "0.05"),
        &[
            "--window", "Wow", "--shots", "stream", "0", "0", "0", "2561", "4", "60",
        ],
    );
    let (code, errs) = outside.ended(5.0);
    assert!(
        code == Some(1) && errs.contains(&"shots: band outside window".to_string()),
        "a --shots band outside the window: exit 1 ({code:?}, {errs:?})"
    );
}

#[test]
fn a_count_ends_the_stream_and_layout_records_do_not_count() {
    // round 2 of #653: the tool ends with exit 0 after `count` strip frames; a layout record
    // is not one (tools/strip_capture.swift, `send`)
    let mut all = args(&["--shots"]);
    all.push("2");
    let mut tool = Tool::start("count", "stream tiny 1 tiny 1 1 hold\n", &all);
    let flags: Vec<u32> = (0..4).map(|_| tool.record(5.0).flags).collect();
    assert_eq!(
        flags,
        [1, 0, 1, 0],
        "a layout record, a frame, a layout record, a frame"
    );
    let (code, _) = tool.ended(3.0);
    let more = tool.records.try_iter().count();
    assert!(
        code == Some(0) && more == 0,
        "after 2 strip frames the stream ends with exit 0 and no more records (exit {code:?}, {more} more)"
    );
}

#[test]
fn a_control_line_is_split_as_the_tool_splits_it() {
    // round 2 of #653: the tool splits a line on each single space and keeps empty words
    // (tools/strip_capture.swift, `parseControl`); a line it does not know is answered
    let mut tool = Tool::start("split", &frames(150, "0.02"), &args(&["--shots"]));
    tool.record(5.0);
    for (line, answer) in [
        (" band 2 1 40 2", "control: not understood:  band 2 1 40 2"),
        ("band  2 1 40 2", "control: not understood: band  2 1 40 2"),
        ("band 2 1 40 2 ", "control: not understood: band 2 1 40 2 "),
        ("", "control: not understood: "),
        ("hello", "control: not understood: hello"),
        ("frames", "control: frames is gone (#409)"),
        ("band 2 1 40 2", "band: on 2 1 40 2"),
    ] {
        tool.line(line);
        assert_eq!(tool.answer(), answer, "the answer to {line:?}");
    }
}
