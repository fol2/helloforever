//! A stand-in for tools/strip_capture.swift, for the tests only: the Python tests' small
//! fake captures, as one program with modes.
//!
//!     fake_capture feed FILE A B     FILE's bytes, A seconds, FILE's bytes again, B seconds
//!     fake_capture flood FILE        FILE's bytes again and again, until it is stopped
//!     fake_capture junk              bytes that are not a frame, then the end
//!     fake_capture junk-hang         the same, then 60 s
//!     fake_capture fail              "no display" on stderr, exit 3
//!     fake_capture pass              nothing, exit 0
//!     fake_capture slow S            S seconds, then a 2 x 1 frame (none when S is 99)
//!     fake_capture hang              60 s, nothing
//!     fake_capture escape S          leaves a child that keeps stdout and stderr open for S
//!                                    seconds, in a process group of its own, then exits 0
//!
//! With HELLOLINK_FAKE_SCRIPT and HELLOLINK_FAKE_STATE set it is a capture tool that a reader
//! runs (`list`, `stream ...`): each run takes the next line of the script (its number is
//! kept in STATE/n, its arguments are added to STATE/calls, its process id to STATE/pids). A
//! line is one of
//!
//!     list TEXT        TEXT as the list of the displays
//!     fail TEXT        TEXT on stderr, exit 3 (also every run after the script's end)
//!     stream TOKEN...  frames of 2560 x 4, one a token:
//!         N            a good frame of seq N (session 4711, depth 4, health 0.75, power 1)
//!         N:MOD...     with each MOD: crush (no palette to tell apart), bad (a byte of the
//!                      fast block wrong), health=H, session=S, obj=I (chunk I of the
//!                      tests' object)
//!         blank        black pixels
//!         junk         bytes that are not a frame (and the end of the output)
//!         tiny         a frame of 2 x 1 black pixels (no row; 20 bytes on the pipe)
//!         escape=S     a child that keeps stdout and stderr open for S seconds, in a process
//!                      group of its own (out of the reach of a kill of the capture's group)
//!         err=TEXT     TEXT on stderr
//!         +S           S seconds without a frame
//!         hold         60 s at the end, until the reader stops it
//!         exit=C       exit C at the end (0 when not given)
//!
//! A `stream` run keeps the tool's contract for `--shots` and the `band` line
//! (docs/specs/409.md, section 4; tools/strip_capture.swift). Its window is a frame of the
//! script, 2560 x 4. It refuses at its start the commands that the tool refuses, with the
//! tool's stderr line and exit 1 (`start_of`); it has no displays, so a display's index is not
//! checked against them. With the optional `count`, it ends with exit 0 after that many
//! frames, as the tool does; a layout record does not count.
//!
//!     --shots          each frame is HLC2 (`display_ns`: ns since the run's start, plus 1;
//!                      order 0): the band of the arguments (`stream 0 <x> <y> <w> <h> ...`),
//!                      cut from the frame; `tiny` is a layout record. A band outside the
//!                      window: `shots: band outside window`, exit 1.
//!     band X Y W H     a line on stdin (`--window` only): from the next frame on, that band,
//!                      when it lies inside the window. The answer on stderr: `band: on X Y W H`,
//!                      or `band: refused X Y W H outside the window` (or `... not started with
//!                      --shots`). A line is split as the tool splits it, on each single
//!                      space: a band line that is not `band` and four whole numbers, and any
//!                      line the tool does not know, get `control: not understood: <line>`,
//!                      and the band stays; `frames` gets `control: frames is gone (#409)`.
//!                      A `shots` line is ignored: the fake has no saving.
//!
//! A SIGTERM ends it at once (the default), as it ends the real tool.
#![forbid(unsafe_code)]

use hellolink::bitmap::{Bitmap, render};
use hellolink::strip1::{
    Chunk, Packing, chunks_of, pack_fast, pack_frame, pack_object, row_colours,
};
use std::io::{self, BufRead, Write};
use std::process::ExitCode;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use std::{env, fs, thread};

const STATE: &[(&str, &[(&str, i64)])] = &[
    ("clock", &[("clock", 1)]),
    ("health", &[("healthMax", 1158)]),
];
const OBJECT: &str = r#"{"map": 1437, "zone": "Wetlands", "sub": ""}"#;
const JUNK: &[u8] = b"JUNKJUNKJUNKJUNKJUNK";
/// The fake's window, in pixels: each frame of the script.
const WIDTH: usize = 2560;
const HEIGHT: usize = 4;
/// The tool's usage lines for a `stream` call that it refuses (tools/strip_capture.swift).
const WINDOW_USAGE: &str = "usage: strip_capture --window <application> [--pid <process id>] [--shots] list | stream 0 <x> <y> <width> <height> <frames a second> [count]";
const DISPLAY_USAGE: &str = "usage: strip_capture [--colour srgb|display] list | stream <display> <x> <y> <width> <height> <frames a second> [count]";

fn nap(seconds: &str) -> Result<(), String> {
    let s: f64 = seconds
        .parse()
        .map_err(|_| format!("not seconds: {seconds}"))?;
    thread::sleep(Duration::from_secs_f64(s));
    Ok(())
}

/// A `sleep` that inherits stdout and stderr, in a process group of its own.
fn escape(seconds: &str) -> Result<(), String> {
    use std::os::unix::process::CommandExt;
    std::process::Command::new("sleep")
        .arg(seconds)
        .process_group(0)
        .spawn()
        .map(|_| ())
        .map_err(|e| format!("sleep: {e}"))
}

fn tiny() -> Vec<u8> {
    let mut out = b"HLC1".to_vec();
    out.extend(2u32.to_le_bytes());
    out.extend(1u32.to_le_bytes());
    out.extend([0; 8]);
    out
}

/// One frame of the script on the pipe, HLC1.
fn frame(token: &str) -> Result<Vec<u8>, String> {
    let mut out = b"HLC1".to_vec();
    for side in [WIDTH, HEIGHT] {
        out.extend(
            u32::try_from(side)
                .map_err(|e| e.to_string())?
                .to_le_bytes(),
        );
    }
    out.extend(pixels(token)?);
    Ok(out)
}

/// The pixels (BGRA) of one frame of the script: the row's squares from x = 2 on 2560 x 4, as
/// the tests draw it.
fn pixels(token: &str) -> Result<Vec<u8>, String> {
    let (width, height) = (WIDTH, HEIGHT);
    let mut raw = vec![0u8; width * height * 4];
    if token != "blank" {
        let mut words = token.split(':');
        let seq: u32 = words
            .next()
            .and_then(|s| s.parse().ok())
            .ok_or(format!("not a frame: {token}"))?;
        let (mut session, mut health, mut crush, mut bad, mut chunk) =
            (4711u16, 0.75, false, false, None);
        for word in words {
            match word.split_once('=') {
                None if word == "crush" => crush = true,
                None if word == "bad" => bad = true,
                Some(("health", v)) => health = v.parse().map_err(|_| token.to_string())?,
                Some(("session", v)) => session = v.parse().map_err(|_| token.to_string())?,
                Some(("obj", v)) => {
                    let parts = chunks_of(&pack_object(Some(OBJECT), Packing::Plain), 20);
                    let index: usize = v.parse().map_err(|_| token.to_string())?;
                    chunk = Some(Chunk {
                        oid: 3,
                        version: 500,
                        // an index or a count above 255: the token's error, as a missing part
                        index: u8::try_from(index).map_err(|_| token.to_string())?,
                        count: u8::try_from(parts.len()).map_err(|_| token.to_string())?,
                        data: parts.get(index).ok_or(token.to_string())?.clone(),
                    });
                }
                _ => return Err(format!("not a frame: {token}")),
            }
        }
        let mut data = pack_frame(session, seq, 10, &pack_fast(STATE), chunk.as_ref())?;
        if bad {
            data[8] ^= 1; // a byte of the fast block read wrong: the check fails
        }
        let cells: String = row_colours(session, 4, [Some(health), Some(1.0), None, None], &data)
            .iter()
            .enumerate()
            .map(|(i, [r, g, b])| format!("{} 1 2 2 {r:.6} {g:.6} {b:.6}\n", 2 + i * 2))
            .collect();
        let bmp = Bitmap::new(&render(&cells, 1.0, 0, 0, width, height)?)?;
        for y in 0..height {
            for x in 0..width {
                let mut c = bmp.rgb(x as f64, y as f64).ok_or("off the image")?;
                if crush {
                    c = c.map(|v| if v > 127 { 255 } else { 0 });
                }
                let at = (y * width + x) * 4;
                raw[at..at + 4].copy_from_slice(&[c[2], c[1], c[0], 255]);
            }
        }
    }
    Ok(raw)
}

/// A band: pixels from the window's top-left corner.
#[derive(Clone, Copy)]
struct Band {
    x: usize,
    y: usize,
    w: usize,
    h: usize,
}

/// The band when it lies inside the window, as the tool's `bandInside`.
fn inside([x, y, w, h]: [i64; 4]) -> Option<Band> {
    let (width, height) = (WIDTH as i64, HEIGHT as i64);
    let ok = x >= 0 && y >= 0 && w > 0 && h > 0 && w <= width && h <= height;
    if !(ok && x <= width - w && y <= height - h) {
        return None;
    }
    // all at least 0 (checked above): the conversions never fail
    Some(Band {
        x: usize::try_from(x).ok()?,
        y: usize::try_from(y).ok()?,
        w: usize::try_from(w).ok()?,
        h: usize::try_from(h).ok()?,
    })
}

/// A `stream` call that passed the tool's checks: `--window`, and with `--shots` the band of
/// its arguments.
struct Start {
    window: bool,
    shots: Option<[i64; 4]>,
    /// The strip frames before the end, exit 0 (the optional `count`); 0 or less: no end.
    count: i64,
}

/// The tool's checks of a `stream` call (tools/strip_capture.swift, `runTool`), in its order:
/// the first one that fails gives its stderr line (the caller exits 1). The fake has no
/// displays, so a display's index is checked only for being 0 or more.
fn start_of(args: &[String]) -> Result<Start, String> {
    let verb = args
        .iter()
        .position(|a| a == "list" || a == "stream")
        .unwrap_or(args.len());
    let shots = args[..verb].iter().any(|a| a == "--shots");
    // `--shots` goes from before the verb only, as in the tool
    let mut rest: Vec<&str> = args[..verb]
        .iter()
        .map(String::as_str)
        .filter(|a| *a != "--shots")
        .chain(args[verb..].iter().map(String::as_str))
        .collect();
    let mut display = false;
    if rest.len() >= 2 && rest[0] == "--colour" {
        if rest[1] != "srgb" && rest[1] != "display" {
            return Err(format!("--colour: srgb or display, not {}", rest[1]));
        }
        display = rest[1] == "display";
        rest.drain(..2);
    }
    let window = rest.len() >= 2 && rest[0] == "--window";
    if window {
        rest.drain(..2);
        // the fake has one window: it is any process's
        if rest.len() >= 2 && rest[0] == "--pid" && rest[1].parse::<i32>().is_ok() {
            rest.drain(..2);
        }
    }
    if shots && (!window || display) {
        return Err("usage: --shots needs --window and the sRGB stream (docs/specs/409.md)".into());
    }
    if window && display {
        return Err("--window takes the sRGB stream only".into());
    }
    let n: Vec<i64> = rest.iter().skip(1).filter_map(|a| a.parse().ok()).collect();
    let numbers =
        rest.len() >= 7 && rest[0] == "stream" && n.len() >= 6 && n.len() == rest.len() - 1;
    // a window stream is display 0; the fake has no displays to count
    let index = |i: i64| i == 0 || (!window && i > 0);
    if !(numbers && index(n[0]) && n[3] > 0 && n[4] > 0 && n[5] > 0) {
        let usage = if window { WINDOW_USAGE } else { DISPLAY_USAGE };
        return Err(usage.into());
    }
    let shots = shots.then(|| [n[1], n[2], n[3], n[4]]);
    Ok(Start {
        window,
        shots,
        count: n.get(6).copied().unwrap_or(0),
    })
}

/// The control lines on stdin, until its end, split as the tool's `parseControl` splits them:
/// on each single space, empty words kept. A `band` line is answered as the tool answers it;
/// a `shots` line is ignored (the fake has no saving); any other line is not understood.
fn control(cut: Option<Arc<Mutex<Band>>>) {
    for line in io::stdin().lock().lines().map_while(Result::ok) {
        let words: Vec<&str> = line.split(' ').collect();
        match words[0] {
            "frames" => {
                eprintln!("control: frames is gone (#409)");
                continue;
            }
            "shots" => continue,
            _ => {}
        }
        // `band` and four whole numbers, nothing else (rounds 1 and 2 of #653)
        let n: Vec<i64> = words[1..].iter().map_while(|w| w.parse().ok()).collect();
        let ("band", 5, &[x, y, w, h]) = (words[0], words.len(), &n[..]) else {
            eprintln!("control: not understood: {line}");
            continue;
        };
        let (asked, text) = ([x, y, w, h], format!("{x} {y} {w} {h}"));
        let Some(cut) = &cut else {
            eprintln!("band: refused {text} not started with --shots");
            continue;
        };
        let Some(band) = inside(asked) else {
            eprintln!("band: refused {text} outside the window");
            continue;
        };
        if let Ok(mut c) = cut.lock() {
            *c = band;
        }
        eprintln!("band: on {text}");
    }
}

/// Nanoseconds since `start`, from 1: a record's display time.
fn display_ns(start: Instant) -> u64 {
    // u64 nanoseconds last 584 years: the fall-back is never taken
    u64::try_from(start.elapsed().as_nanos()).map_or(u64::MAX, |ns| ns.saturating_add(1))
}

/// The HLC2 header of a record (docs/specs/409.md, section 5), order 0.
#[expect(
    clippy::cast_possible_truncation,
    reason = "a band inside the fake window or a layout record: at most 2560 x 4 pixels"
)]
fn hlc2(w: usize, h: usize, flags: u32, display_ns: u64) -> Vec<u8> {
    let mut out = b"HLC2".to_vec();
    out.extend((w as u32).to_le_bytes());
    out.extend((h as u32).to_le_bytes());
    out.extend(flags.to_le_bytes());
    out.extend(display_ns.to_le_bytes());
    out.extend(0u64.to_le_bytes());
    out
}

/// One frame of a `--shots` run: the band as it is now, cut from the frame, in HLC2.
fn shots_frame(raw: &[u8], cut: &Mutex<Band>, start: Instant) -> Result<Vec<u8>, String> {
    let band = *cut.lock().map_err(|_| "the band's lock".to_string())?;
    let mut out = hlc2(band.w, band.h, 0, display_ns(start));
    for y in band.y..band.y + band.h {
        let at = (y * WIDTH + band.x) * 4;
        out.extend_from_slice(&raw[at..at + band.w * 4]);
    }
    Ok(out)
}

/// A run of the script; the exit code.
fn script(path: &str, state: &str, args: &[String]) -> Result<u8, String> {
    let at = |name: &str| format!("{state}/{name}");
    let n: usize = fs::read_to_string(at("n"))
        .ok()
        .and_then(|s| s.trim().parse().ok())
        .unwrap_or(0);
    fs::write(at("n"), (n + 1).to_string()).map_err(|e| e.to_string())?;
    let mut calls = fs::OpenOptions::new()
        .create(true)
        .append(true)
        .open(at("calls"))
        .map_err(|e| e.to_string())?;
    writeln!(calls, "{}", args.join(" ")).map_err(|e| e.to_string())?;
    let mut pids = fs::OpenOptions::new()
        .create(true)
        .append(true)
        .open(at("pids"))
        .map_err(|e| e.to_string())?;
    writeln!(pids, "{}", std::process::id()).map_err(|e| e.to_string())?;
    let text = fs::read_to_string(path).map_err(|e| format!("{path}: {e}"))?;
    let line = text
        .lines()
        .filter(|l| !l.starts_with('#') && !l.trim().is_empty())
        .nth(n)
        .unwrap_or("fail fake: done");
    let (kind, rest) = line.split_once(' ').unwrap_or((line, ""));
    let out = &mut io::stdout().lock();
    let io = |e: io::Error| e.to_string();
    match kind {
        "list" => {
            writeln!(out, "{rest}").map_err(io)?;
            Ok(0)
        }
        "fail" => {
            eprint!("{rest}");
            Ok(3)
        }
        "stream" => {
            let start = match start_of(args) {
                Ok(start) => start,
                Err(usage) => {
                    eprintln!("{usage}");
                    return Ok(1);
                }
            };
            let cut = match start.shots {
                None => None,
                Some(asked) => {
                    let Some(band) = inside(asked) else {
                        eprintln!("shots: band outside window");
                        return Ok(1);
                    };
                    Some(Arc::new(Mutex::new(band)))
                }
            };
            // the tool reads control lines only in a window stream
            if start.window {
                let theirs = cut.clone();
                thread::spawn(move || control(theirs));
            }
            let mut left = start.count;
            let start = Instant::now();
            let mut drawn: Option<(&str, Vec<u8>)> = None;
            let mut code = 0;
            for token in rest.split_whitespace() {
                // a record to write, and whether it is a strip frame that counts against
                // `count` (a layout record does not, as in the tool's `send`)
                let (record, counts) = if let Some(s) = token.strip_prefix('+') {
                    nap(s)?;
                    continue;
                } else if token == "hold" {
                    nap("60")?;
                    continue;
                } else if let Some(c) = token.strip_prefix("exit=") {
                    code = c.parse().map_err(|_| token.to_string())?;
                    continue;
                } else if let Some(text) = token.strip_prefix("err=") {
                    eprint!("{text}");
                    continue;
                } else if let Some(seconds) = token.strip_prefix("escape=") {
                    escape(seconds)?;
                    continue;
                } else if token == "junk" {
                    (JUNK.to_vec(), false)
                } else if token == "tiny" && cut.is_some() {
                    // a sample that is not 1:1: a layout record on a --shots run
                    (hlc2(0, 0, 1, display_ns(start)), false)
                } else if token == "tiny" {
                    (tiny(), true)
                } else if let Some(cut) = &cut {
                    // a token is drawn once: the time between frames is the script's naps
                    if drawn.as_ref().map(|(t, _)| *t) != Some(token) {
                        drawn = Some((token, pixels(token)?));
                    }
                    let raw = drawn.as_ref().map(|(_, raw)| raw.as_slice());
                    (shots_frame(raw.unwrap_or_default(), cut, start)?, true)
                } else {
                    (frame(token)?, true)
                };
                out.write_all(&record)
                    .and_then(|_| out.flush())
                    .map_err(io)?;
                if counts && left > 0 {
                    left -= 1;
                    if left == 0 {
                        return Ok(0); // the tool's `finish(0)` after the last frame
                    }
                }
            }
            Ok(code)
        }
        _ => Err(format!("not a script line: {line}")),
    }
}

fn run(args: &[String]) -> Result<u8, String> {
    if let (Ok(path), Ok(state)) = (
        env::var("HELLOLINK_FAKE_SCRIPT"),
        env::var("HELLOLINK_FAKE_STATE"),
    ) {
        return script(&path, &state, args);
    }
    let out = &mut io::stdout().lock();
    let io = |e: io::Error| e.to_string();
    let read = |path: &String| fs::read(path).map_err(|e| format!("{path}: {e}"));
    match args {
        [mode, file, a, b] if mode == "feed" => {
            let data = read(file)?;
            out.write_all(&data).and_then(|_| out.flush()).map_err(io)?;
            nap(a)?;
            out.write_all(&data).and_then(|_| out.flush()).map_err(io)?;
            nap(b)?;
        }
        [mode, file] if mode == "flood" => {
            let data = read(file)?;
            loop {
                out.write_all(&data).and_then(|_| out.flush()).map_err(io)?;
            }
        }
        [mode] if mode == "junk" => out.write_all(JUNK).map_err(io)?,
        [mode] if mode == "junk-hang" => {
            out.write_all(JUNK).and_then(|_| out.flush()).map_err(io)?;
            nap("60")?;
        }
        [mode] if mode == "fail" => {
            eprint!("no display");
            return Ok(3);
        }
        [mode] if mode == "pass" => {}
        [mode, s] if mode == "slow" => {
            nap(s)?;
            if s != "99" {
                out.write_all(&tiny())
                    .and_then(|_| out.flush())
                    .map_err(io)?;
            }
        }
        [mode] if mode == "hang" => nap("60")?,
        [mode, s] if mode == "escape" => escape(s)?,
        _ => return Err("usage: see the source's head".into()),
    }
    Ok(0)
}

fn main() -> ExitCode {
    let args: Vec<String> = env::args().skip(1).collect();
    match run(&args) {
        Ok(code) => ExitCode::from(code),
        Err(e) => {
            eprintln!("fake_capture: {e}");
            ExitCode::from(4)
        }
    }
}
