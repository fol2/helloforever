//! The fake capture tool (src/bin/fake_capture.rs) keeps the real tool's contract for the
//! `band` line and `--find` (docs/specs/409.md, section 4; #651): the answers and their order,
//! the HLC2 frame sizes after a band, and the pace of `--find`. The reader's tests of the find
//! stream rely on it.

use std::fs;
use std::io::{BufRead, BufReader, Read, Write};
use std::path::Path;
use std::process::{Child, ChildStdin, Command, Stdio};
use std::sync::mpsc::{self, Receiver};
use std::thread;
use std::time::{Duration, Instant};

const FAKE: &str = env!("CARGO_BIN_EXE_fake_capture");
const PACE_NS: u64 = 100_000_000;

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
    let second = tool.record(3.0);
    assert!(
        second.display_ns - first.display_ns < PACE_NS,
        "without --find the frames are not paced ({} ns apart)",
        second.display_ns - first.display_ns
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
fn find_paces_the_frames_until_the_first_accepted_band() {
    let mut tool = Tool::start("find", &frames(150, "0.02"), &args(&["--shots", "--find"]));
    let mut wide = vec![tool.record(5.0)];
    for _ in 0..3 {
        wide.push(tool.record(3.0));
    }
    tool.line("band 9000 0 10 4");
    assert_eq!(
        tool.answer(),
        "band: refused 9000 0 10 4 outside the window",
        "a band outside the window is refused"
    );
    wide.push(tool.record(3.0));
    tool.line("band 0 0 2560 2");
    assert_eq!(tool.answer(), "band: on 0 0 2560 2", "the band is on");
    let (first, before) = tool.until_size(2560, 2, 3.0);
    wide.extend(before);
    assert!(
        wide.iter().all(|r| (r.w, r.h) == (2560, 4)),
        "before the band, the whole window"
    );
    let gaps: Vec<u64> = wide
        .windows(2)
        .map(|p| p[1].display_ns - p[0].display_ns)
        .collect();
    assert!(
        gaps.iter().all(|&g| g >= PACE_NS),
        "--find: until the first accepted band, at most one frame each 100 ms (gaps in ns: {gaps:?})"
    );
    let mut narrow = vec![first];
    for _ in 0..5 {
        narrow.push(tool.record(3.0));
    }
    let after: Vec<u64> = narrow
        .windows(2)
        .map(|p| p[1].display_ns - p[0].display_ns)
        .collect();
    assert!(
        narrow.iter().all(|r| (r.w, r.h) == (2560, 2)) && after.iter().any(|&g| g < PACE_NS),
        "after the band, every frame of the new band, with no pace (gaps in ns: {after:?})"
    );
}

#[test]
fn a_malformed_band_line_keeps_the_band_and_the_pace() {
    // round 1 of #653: a word among the numbers is no band, as in the tool
    let mut tool = Tool::start(
        "band-malformed",
        &frames(150, "0.02"),
        &args(&["--shots", "--find"]),
    );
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
    for _ in 0..4 {
        seen.push(tool.record(3.0));
    }
    let gaps: Vec<u64> = seen
        .windows(2)
        .map(|p| p[1].display_ns - p[0].display_ns)
        .collect();
    assert!(
        seen.iter().all(|r| (r.w, r.h) == (2560, 4)) && gaps.iter().all(|&g| g >= PACE_NS),
        "a malformed band line keeps the band and the pace (gaps in ns: {gaps:?})"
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
    let window = "usage: strip_capture --window <application> [--shots [--find]] list | stream 0";
    let display = "usage: strip_capture [--colour srgb|display] list | stream <display>";
    let cases: [(&str, &[&str], &str); 10] = [
        (
            "no-window",
            &[
                "--shots", "--find", "stream", "0", "0", "0", "2560", "4", "60",
            ],
            shots,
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
fn find_without_shots_and_a_band_outside_the_window_end_with_usage() {
    let mut find = Tool::start("find-no-shots", &frames(3, "0.05"), &args(&["--find"]));
    let (code, errs) = find.ended(5.0);
    assert!(
        code == Some(1)
            && errs
                .iter()
                .any(|l| l.starts_with("usage: --find needs --shots")),
        "--find without --shots: usage, exit 1 ({code:?}, {errs:?})"
    );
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
