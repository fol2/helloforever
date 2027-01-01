//! Parity of `hellolink watch` with `hellolink_strip.py watch`, without Python: each script of
//! tests/stream/ is run by the fake capture tool (src/bin/fake_capture.rs) for the Rust
//! reader, and what the reader writes must be what the Python reader wrote on the same script
//! (reader/tests/stream_parity.sh wrote it): stdout and stderr, the capture tool's runs, the
//! record (its clock times masked) and the remembered place, byte for byte. One change by hand
//! since: the `ask` event carries `bits` (docs/specs/232.md, part C, the fall-back by bits).

use crate::common::Game;
use std::fs;
use std::io::Read;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::mpsc;
use std::thread;
use std::time::{Duration, Instant};

/// The run's end: the script is over.
const DONE: &str = "fake: done";
/// The line of a stream's first frame after a failure (#792).
const ANSWERS: &str = "the capture stream answers again after ";
/// What the basics' third failure in a row gives (#770, and since #864 frames of under 0.5 s end no count).
const NO_RESTART: &str = "capture service: not restarted: a stand-in game (HELLOLINK_GAME_PROCESS) \
     (3 failed captures in a row, the last: the capture stream does not answer (fake: done))\n";
/// The limit of a run.
const RUN_WAIT: Duration = Duration::from_secs(60);

/// `"t"` and `"started"` hold clock times: their values become T and S, as the script's sed. The
/// first capture's `"at"` (docs/specs/398.md, after the Python reader) is a clock time too, and the
/// fixtures have none: it is taken out.
/// A line without its `"at":<number>` pair.
fn drop_at(line: &str) -> String {
    match line.find(",\"at\":") {
        Some(at) => {
            let end = line[at + 1..]
                .find([',', '}'])
                .map_or(line.len(), |n| at + 1 + n);
            format!("{}{}", &line[..at], &line[end..])
        }
        None => line.to_string(),
    }
}

fn masked(record: &str) -> String {
    let mask = |line: &str, key: &str, by: &str| match line.find(key) {
        Some(at) => {
            let from = at + key.len();
            let end = line[from..]
                .find([',', '}'])
                .map_or(line.len(), |n| from + n);
            format!("{}{by}{}", &line[..from], &line[end..])
        }
        None => line.to_string(),
    };
    record
        .split_inclusive('\n')
        .map(|line| mask(&mask(&drop_at(line), "\"t\":", "T"), "\"started\":", "S"))
        .collect()
}

fn run(name: &str) {
    let dir = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("tests/stream");
    let script = dir.join(format!("{name}.script"));
    let text = fs::read_to_string(&script).unwrap();
    let state = Path::new(env!("CARGO_TARGET_TMPDIR")).join(format!("stream-parity-{name}"));
    let _ = fs::remove_dir_all(&state);
    fs::create_dir_all(&state).unwrap();
    let head = |key: &str| {
        text.lines()
            .find_map(|l| l.strip_prefix(key))
            .unwrap_or("")
            .to_string()
    };
    let (record, place) = (state.join("record"), state.join("place"));
    if !head("# place: ").is_empty() {
        fs::write(&place, head("# place: ")).unwrap();
    }
    let args: Vec<String> = head("# args: ")
        .split_whitespace()
        .map(|a| match a {
            "RECORD" => record.to_string_lossy().into_owned(),
            "PLACE" => place.to_string_lossy().into_owned(),
            a => a.to_string(),
        })
        .collect();
    let game = Game::start(); // the reader takes no picture with no game (#348)
    let mut reader = Command::new(env!("CARGO_BIN_EXE_hellolink"))
        .args(["watch", "--capture", env!("CARGO_BIN_EXE_fake_capture")])
        .args(&args)
        .env("HELLOLINK_GAME_PROCESS", &game.pattern)
        .env("HELLOLINK_FAKE_SCRIPT", &script)
        .env("HELLOLINK_FAKE_STATE", &state)
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .unwrap();
    // Both pipes are read in threads, as bytes; every wait below is within the run's limit.
    let pipe = |mut p: Box<dyn Read + Send>| {
        let (tx, rx) = mpsc::channel();
        thread::spawn(move || {
            let mut buf = [0; 4096];
            while let Ok(n) = p.read(&mut buf) {
                if n == 0 || tx.send(buf[..n].to_vec()).is_err() {
                    return;
                }
            }
        });
        rx
    };
    let out_rx = pipe(Box::new(reader.stdout.take().unwrap()));
    let err_rx = pipe(Box::new(reader.stderr.take().unwrap()));
    let end = Instant::now() + RUN_WAIT;
    let mut out = Vec::new();
    let done = loop {
        if out.windows(DONE.len()).any(|w| w == DONE.as_bytes()) {
            // the line that says it, whole
            if out.ends_with(b"\n") {
                break true;
            }
        }
        match out_rx.recv_timeout(end.saturating_duration_since(Instant::now())) {
            Ok(chunk) => out.extend(chunk),
            Err(_) => break false,
        }
    };
    // Seen once on CI (20 Nov 2026, 32 test threads): "done" was on stdout, but stderr held
    // only its first line, although the reader writes and flushes the second before that
    // stdout line. Why is not known; the stderr reader thread may run late under load. Wait
    // for as many stderr lines as the Python reader wrote, within the run's limit, before the
    // kill, in place of only 2 s after it.
    // (and the start line, which the Python reader did not write: one line more)
    let want_lines = fs::read(dir.join(format!("{name}.err")))
        .map(|b| b.iter().filter(|c| **c == b'\n').count())
        .unwrap_or(0)
        + 1;
    let mut err = Vec::new();
    // (a line of the frames that came back is one that the Python reader did not write either: not counted)
    let lines = |err: &[u8]| {
        err.split_inclusive(|c| *c == b'\n')
            .filter(|line| line.ends_with(b"\n") && !line.starts_with(ANSWERS.as_bytes()))
            .count()
    };
    while lines(&err) < want_lines {
        match err_rx.recv_timeout(end.saturating_duration_since(Instant::now())) {
            Ok(chunk) => err.extend(chunk),
            Err(_) => break,
        }
    }
    let _ = reader.kill();
    let reaped = loop {
        if let Ok(Some(_)) = reader.try_wait() {
            break true;
        }
        if Instant::now() >= end + Duration::from_secs(5) {
            break false;
        }
        thread::sleep(Duration::from_millis(10));
    };
    // stderr to its end, within 2 s of the reap at most (one deadline, not one a chunk)
    let err_end = Instant::now() + Duration::from_secs(2);
    while let Ok(chunk) = err_rx.recv_timeout(err_end.saturating_duration_since(Instant::now())) {
        err.extend(chunk);
    }
    assert!(
        done,
        "{name}: no \"{DONE}\" in {RUN_WAIT:?}; the output so far:\n{}",
        String::from_utf8_lossy(&out)
    );
    assert!(
        reaped,
        "{name}: the reader was not reaped after it was killed"
    );
    let want = |ext: &str| fs::read(dir.join(format!("{name}.{ext}"))).ok();
    // As bytes: a line is compared first, for a message that shows it, then the whole file.
    let compare = |what: &str, got: Option<Vec<u8>>, want: Option<Vec<u8>>| {
        if let (Some(got), Some(want)) = (&got, &want) {
            for (n, (g, w)) in got
                .split(|b| *b == b'\n')
                .zip(want.split(|b| *b == b'\n'))
                .enumerate()
            {
                assert_eq!(
                    String::from_utf8_lossy(g),
                    String::from_utf8_lossy(w),
                    "{name}.{what}: line {n}"
                );
            }
        }
        assert!(got == want, "{name}.{what}, whole, as bytes");
    };
    // up to the line that says the script is over: the next lines depend on when the kill lands
    let mut end = 0;
    for line in out.split_inclusive(|b| *b == b'\n') {
        end += line.len();
        if line.windows(DONE.len()).any(|w| w == DONE.as_bytes()) {
            break;
        }
    }
    out.truncate(end);
    compare("out", Some(out), want("out"));
    // the reader's first line says when it started and which build (a log kept across restarts reads
    // run by run); the Python reader wrote none, so it is checked for its form and taken off
    let first = err
        .iter()
        .position(|b| *b == b'\n')
        .map_or(err.len(), |i| i + 1);
    let start = String::from_utf8_lossy(&err[..first]).into_owned();
    assert!(
        start.starts_with("started ") && start.contains(", hellolink "),
        "{name}: the first line names the start and the build: {start}"
    );
    // The frames that come back give a line (#792) that the Python reader did not write: it names the
    // failure of the line before it, and it is taken off. Only the basics' script has one.
    // NO_RESTART comes right after the script's last failure, before the kill or not: taken off at the end only.
    let (mut rest, mut answers) = (Vec::new(), 0);
    let ran = err[first..]
        .strip_suffix(NO_RESTART.as_bytes())
        .unwrap_or(&err[first..]);
    for line in ran.split_inclusive(|c| *c == b'\n') {
        if !line.starts_with(ANSWERS.as_bytes()) {
            let line = String::from_utf8_lossy(line).into_owned();
            let over = line.contains(DONE);
            rest.push(line);
            if over {
                break; // the script is over: what the reader says before the kill lands is not compared
            }
            continue;
        }
        answers += 1;
        let line = String::from_utf8_lossy(line);
        let error = line
            .split_once("(last error: ")
            .and_then(|(_, error)| error.trim_end().strip_suffix(')'))
            .unwrap_or_else(|| panic!("{name}: no last error in {line}"));
        let failure = rest.last().cloned().unwrap_or_default();
        assert!(
            failure.starts_with(&format!("the capture stream does not answer ({error}): ")),
            "{name}: {line} comes after {failure}"
        );
    }
    assert_eq!(answers, usize::from(name == "basics"), "{name}: {ANSWERS}");
    compare("err", Some(rest.concat().into_bytes()), want("err"));
    compare("calls", fs::read(state.join("calls")).ok(), want("calls"));
    compare(
        "record",
        fs::read_to_string(&record)
            .ok()
            .map(|r| masked(&r).into_bytes()),
        want("record"),
    );
    compare("place", fs::read(&place).ok(), want("place"));
    fs::remove_dir_all(&state).unwrap();
}

#[test]
fn the_python_readers_watch_on_the_basics() {
    run("basics");
}

#[test]
fn the_python_readers_watch_as_text() {
    run("text");
}

#[test]
fn the_python_readers_watch_from_a_remembered_place() {
    run("remembered");
}

#[test]
fn every_script_has_a_test() {
    let dir = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("tests/stream");
    let mut names: Vec<String> = fs::read_dir(dir)
        .unwrap()
        .filter_map(|e| {
            let name = e.unwrap().file_name().into_string().unwrap();
            name.strip_suffix(".script").map(String::from)
        })
        .collect();
    names.sort();
    assert_eq!(names, ["basics", "remembered", "text"]);
}
