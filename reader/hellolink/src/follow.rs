//! `watch`: follows the row and prints one line for each thing that is new, as `follow` in
//! tools/hellolink_strip.py. What it does to the world (the clock, sleeps, the capture tool,
//! the look, the stream, `screencapture`, the output) goes through a `World`, so that the
//! tests can give their own.

use crate::auras::{self, Manifest};
use crate::bitmap::{Bitmap, Want};
use crate::capture::{
    self, Colour, Found, GAME_WINDOW_INDEX, NO_GAME, ONE_FRAME_WAIT, START_WAIT, STREAM_PAUSES,
    Screencapture, SearchFrom, Stream, Unrun, capture_tool, interrupted,
};
use crate::fights::{Fights, Said};
use crate::frames::{self, OLD_TOOL, Orders};
use crate::plates::Plates;
use crate::pulls::{self, Pulls};
use crate::record::Recorder;
use crate::rows::dumps;
use crate::slots;
use crate::strip1::{GROUPS, LEVEL_NAMES, Row, read_row};
use crate::trade_area::{self, MAX_SQUARES};
use crate::trade_state::{OwnedList, Scan, TradeState};
use crate::watch::{Event, Watcher};
use serde_json::{Value, json};
use std::cell::Cell;
use std::convert::Infallible;
use std::fs;
use std::io::{self, Write};
use std::path::{Path, PathBuf};
use std::rc::Rc;
use std::sync::{Arc, mpsc};
use std::time::{Duration, Instant};

/// The options of `watch`, as `hellolink_strip.py watch` takes them.
#[derive(Debug, Default)]
pub struct Args {
    /// Every event as a JSON line.
    pub json: bool,
    /// `--display`: the displays only, not the game's window (as before 23 Nov 2026).
    pub display: bool,
    /// Captures a second asked of the stream.
    pub fps: i64,
    /// A built strip_capture, instead of building tools/strip_capture.swift.
    pub capture: Option<String>,
    /// Keep the row's place in this file and try it first at the next start, with `--display`
    /// (#651: with the game's window first, the window's own stream finds the row; only the
    /// search, after no listing of the window, keeps the place).
    pub remember: Option<PathBuf>,
    /// Append a record of every capture to this file (docs/STRIP.md, section 10).
    pub record: Option<PathBuf>,
    /// Append a line for each pull to `<this folder>/<date>.jsonl` (docs/PULLS.md).
    pub pulls: Option<PathBuf>,
    /// Append a line when the hostile nameplates change to `<this folder>/<date>.jsonl`
    /// (docs/PLATES.md).
    pub plates: Option<PathBuf>,
    /// Append a line for each new revision of a fight record (object 30) to `<this folder>/<date>.jsonl`, with its
    /// index in `<this folder>/index.jsonl` (docs/FIGHTS.md).
    pub fights: Option<PathBuf>,
    /// The game's AddOns folder: lets the reader ask the strip to fall back (the slots).
    pub addons: Option<PathBuf>,
    /// Also serve the events to local programs on this port (0: no API, as Python).
    pub serve: Option<u16>,
    /// Format 2: keep the names of object 25 in this file, and give them in /state.
    pub names: Option<PathBuf>,
    /// The capture stream's colour space (`--colour`): sRGB unless asked.
    pub colour: Colour,
    /// `--frames`: a window stream's tool may save frames of the game's window on an order from
    /// the local API (#409). Off by default.
    pub frames: bool,
    /// `-h` or `--help` was given: print WATCH_HELP, do nothing else.
    pub help: bool,
}

impl Args {
    /// Whether the search reads the game's window first: in sRGB, unless `--display`.
    pub fn window(&self) -> bool {
        self.colour == Colour::Srgb && !self.display
    }
}

/// `hellolink watch --help`.
pub const WATCH_HELP: &str = "\
usage: hellolink watch [-h] [--json] [--fps FPS] [--addons ADDONS] [--serve PORT]
                       [--capture CAPTURE] [--remember FILE] [--record FILE] [--pulls DIR]
                       [--plates DIR] [--fights DIR] [--names FILE]
                       [--colour {srgb,display}] [--display] [--frames]

Follows the row on screen and prints one line for each thing that is new, as
tools/hellolink_strip.py watch does. Stops at Ctrl-C. Takes no picture while the game is
not running (it says `waiting`, \"the game is not running\").

options:
  -h, --help         show this help message and exit
  --json             every event as a JSON line
  --fps FPS          captures a second asked of the stream (default 60)
  --addons ADDONS    the game's AddOns folder: lets the reader ask the strip to fall back
  --serve PORT       also serve the events to local programs:
                     http://127.0.0.1:PORT/state and /events
  --capture CAPTURE  a built strip_capture, instead of building tools/strip_capture.swift
  --remember FILE    keep the row's place in FILE and try it first at the next start, with
                     --display only; with the game's window first, the window's own stream
                     finds the row and the place is not tried (only the search, when the
                     window is not listed, keeps it)
  --record FILE      append a record of every capture to FILE, for measurement offline; it
                     holds the character's state: keep it out of the repository
  --pulls DIR        append a line for each pull (in combat to out of combat) to
                     DIR/<date>.jsonl (docs/PULLS.md); it holds the character's state too
  --plates DIR       append a line when the hostile nameplates change to DIR/<date>.jsonl
                     (docs/PLATES.md); it holds the character's state too
  --fights DIR       append a line for each new revision of a fight record (strip object
                     30) to DIR/<date>.jsonl, with DIR/index.jsonl (docs/FIGHTS.md); it
                     holds the character's fights too. With --addons, also each gear,
                     talents and pet record of the saved file, once, to DIR/builds.jsonl
  --names FILE      strip format 2: keep the names the strip sends (object 25) in FILE,
                     and give them in /state as \"names\" (with --serve)
  --colour {srgb,display}
                     the capture stream's colour space (default srgb); display: the
                     display's own, for the hour of 9 bits (docs/specs/232.md, part C)
  --display          capture the displays only, not the game's window (the default reads the
                     game's window first, so that another window over the game does not
                     hide the row; the owner, 23 Nov 2026)
  --frames           let the local API order frames of the game's window (POST /frames/start,
                     docs/STRIP.md); off by default. Needs a capture tool that takes --shots
                     (#409); with an old one the reader runs band-only and says why in
                     GET /frames
";

/// The arguments after `watch`: `--name value` or `--name=value`, `--json`, and `-h` or
/// `--help` (then `help` is set and nothing else is read). As argparse, a value that looks
/// like an option (it starts with "-" and is no number) is no value: the option is refused,
/// before anything is done.
pub fn parse_watch(args: &[String]) -> Result<Args, String> {
    let mut out = Args {
        fps: 60,
        ..Args::default()
    };
    let mut it = args.iter().peekable();
    while let Some(arg) = it.next() {
        match arg.as_str() {
            "-h" | "--help" => {
                out.help = true;
                return Ok(out);
            }
            "--json" => {
                out.json = true;
                continue;
            }
            "--display" => {
                out.display = true;
                continue;
            }
            "--frames" => {
                out.frames = true;
                continue;
            }
            _ => {}
        }
        let (name, value) = match arg.split_once('=') {
            Some((name, value)) => (name, value.to_string()),
            None => {
                let given = it.next_if(|v| !v.starts_with('-') || v.parse::<f64>().is_ok());
                let value = given.ok_or(format!("watch: argument {arg}: expected one argument"))?;
                (arg.as_str(), value.clone())
            }
        };
        match name {
            "--fps" => {
                out.fps = value
                    .parse()
                    .map_err(|_| format!("watch: argument --fps: invalid int value: {value:?}"))?
            }
            "--capture" => out.capture = Some(value),
            "--remember" => out.remember = Some(value.into()),
            "--record" => out.record = Some(value.into()),
            "--pulls" => out.pulls = Some(value.into()),
            "--plates" => out.plates = Some(value.into()),
            "--fights" => out.fights = Some(value.into()),
            "--names" => out.names = Some(value.into()),
            "--colour" => {
                out.colour = match value.as_str() {
                    "srgb" => Colour::Srgb,
                    "display" => Colour::Display,
                    _ => {
                        return Err(format!(
                            "watch: argument --colour: invalid choice: {value:?} (choose from 'srgb', 'display')"
                        ));
                    }
                }
            }
            "--addons" => out.addons = Some(value.into()),
            "--serve" => {
                out.serve = Some(value.parse().map_err(|_| {
                    format!("watch: argument --serve: invalid int value: {value:?}")
                })?)
            }
            _ => return Err(format!("watch: unrecognized argument: {arg}")),
        }
    }
    if out.names.is_some() && out.serve.is_none_or(|p| p == 0) {
        return Err(
            "watch: argument --names: needs --serve PORT (the names are kept by the local API)"
                .into(),
        );
    }
    Ok(out)
}

/// What ends a turn of the reader early.
#[derive(Debug)]
pub enum Halt {
    /// The capture process failed (Python's CaptureFailed): the stream is tried again.
    Failed(String),
    /// The world ends the watch (a test's end).
    Stop,
    /// The output cannot be written: the watch ends with this error.
    Fatal(String),
}

/// A capture's row, for the record.
pub type Note<'a> = &'a mut dyn FnMut(Option<&Row>);
/// A stream: frames, None for an idle turn; `close` leaves it.
pub trait Capture: Iterator<Item = Result<Option<Bitmap>, Halt>> {
    /// Leaves the stream: Err(Halt::Failed) when its capture failed by itself (not by being
    /// told to stop), with the capture's reason. Ok when the stream had already ended.
    fn close(self: Box<Self>) -> Result<(), Halt>;
    /// As `close`, and a reap to try again when the process was not reaped (#409: a new tool
    /// starts only after the old one is gone; None when it was, or when no process runs), and
    /// the stderr lines not yet taken by `replies`, those that came during the close too.
    fn close_reaped(self: Box<Self>) -> Closed {
        (self.close(), None, Vec::new())
    }
    /// Sends one control line to the capture tool (#409): false when the stream takes none.
    fn control(&mut self, _line: &str) -> bool {
        false
    }
    /// At the close, the tool's input ends first and its end is awaited before any signal
    /// (#409: a `--shots` tool that may still save ends it with `end: input`).
    fn eof_first(&mut self) {}
    /// The tool's stderr lines that came since the last call (#409: its `shots:` replies).
    fn replies(&mut self) -> Vec<String> {
        Vec::new()
    }
    /// The tool's exit code once it ended by itself; None while it runs or with no process.
    fn exit_code(&self) -> Option<i32> {
        None
    }
}

/// What a stream gives.
pub type Frames = Box<dyn Capture>;
/// One more try to reap a closed tool: true once it is reaped (#409).
pub type Reap = Box<dyn FnMut() -> bool>;
/// What `close_reaped` gives: how the stream ended, a reap to try again, and the replies left.
pub type Closed = (Result<(), Halt>, Option<Reap>, Vec<String>);

/// Frames that no process gives (a stream that could not start, a test's): closing them is
/// nothing.
#[derive(Debug)]
pub struct NoProcess<I>(pub I);

impl<I: Iterator<Item = Result<Option<Bitmap>, Halt>>> Iterator for NoProcess<I> {
    type Item = I::Item;
    fn next(&mut self) -> Option<I::Item> {
        self.0.next()
    }
}

impl<I: Iterator<Item = Result<Option<Bitmap>, Halt>>> Capture for NoProcess<I> {
    fn close(self: Box<Self>) -> Result<(), Halt> {
        Ok(())
    }
}

/// A capture process's stream. Ctrl-C ends it at the next frame or idle turn.
struct Live(Stream);

impl Iterator for Live {
    type Item = Result<Option<Bitmap>, Halt>;
    fn next(&mut self) -> Option<Self::Item> {
        if interrupted() {
            return Some(Err(Halt::Stop));
        }
        self.0.next().map(|item| item.map_err(Halt::Failed))
    }
}

impl Capture for Live {
    fn close(self: Box<Self>) -> Result<(), Halt> {
        self.close_reaped().0
    }
    fn close_reaped(self: Box<Self>) -> Closed {
        let mut stream = self.0;
        let (ended, reaped) = stream.end();
        let left = stream.replies(); // those that came during the close too
        // the stream is kept for the next tries, which `follow` makes before a new tool
        let reap = (!reaped).then(|| Box::new(move || stream.reap()) as Reap);
        let closed = match ended {
            Some(ended) if ended.code != 0 => Err(Halt::Failed(if ended.error.is_empty() {
                format!("exit {}", ended.code)
            } else {
                ended.error
            })),
            _ => Ok(()),
        };
        (closed, reap, left)
    }
    fn control(&mut self, line: &str) -> bool {
        self.0.tell(line)
    }
    fn eof_first(&mut self) {
        self.0.eof_first();
    }
    fn replies(&mut self) -> Vec<String> {
        self.0.replies()
    }
    fn exit_code(&self) -> Option<i32> {
        self.0.code()
    }
}
/// The streams of capture processes, each frame with its raw bytes while `want` is on (GET /band,
/// #409): `watch --serve` gives the API's.
pub fn live_stream(want: Want) -> StreamFn {
    Box::new(
        move |command, idle| match Stream::start_kept(command, idle, want.clone()) {
            Ok(stream) => Box::new(Live(stream)),
            // no stream starts after Ctrl-C (capture: Proc::start): a stop, not a failure
            Err(_) if interrupted() => Box::new(NoProcess(std::iter::once(Err(Halt::Stop)))),
            Err(e) => Box::new(NoProcess(std::iter::once(Err(Halt::Failed(e))))),
        },
    )
}

pub type ToolFn = Box<dyn FnMut(Option<&str>) -> Result<PathBuf, String>>;
pub type LocateFn = Box<dyn FnMut(&Path, Note) -> Result<Result<Found, String>, Halt>>;
pub type StreamFn = Box<dyn FnMut(&[String], f64) -> Frames>;
pub type TurnFn = Box<dyn FnMut(Note) -> Result<Option<Bitmap>, Halt>>;
pub type WindowLookFn =
    Box<dyn FnMut(&Path, Option<(i64, i64)>, bool, Note) -> Result<Option<Found>, Halt>>;
/// The game window's width now, from the capture tool (None: no window in the list). Err: Ctrl-C;
/// a listing that left a pipe's reader thread (review of #665); or any other failed listing, a
/// time-out or the tool's own error, with its reason (#651: said while the reader waits).
pub type SizeFn = Box<dyn FnMut(&Path) -> Result<Option<(i64, i64)>, Halt>>;
/// Restarts macOS's capture service (#770).
pub type RestartFn = Box<dyn FnMut() -> Result<(), Halt>>;
/// Gets the trade block, the last complete scan and the complete owned lists (newest first).
pub type TradeFn = Box<dyn FnMut(Value, Option<Arc<Scan>>, Vec<Arc<OwnedList>>)>;

/// Everything `follow` does outside itself.
pub struct World {
    /// Seconds, monotonic.
    pub now: Box<dyn FnMut() -> f64>,
    /// The system's clock in Unix seconds, which may jump: an aura block's `at`.
    pub unix: Box<dyn FnMut() -> f64>,
    pub sleep: Box<dyn FnMut(f64) -> Result<(), Halt>>,
    pub capture_tool: ToolFn,
    /// Looks at every display: Ok(Err(why)) when none shows the row.
    pub locate: LocateFn,
    /// One look at the game's window only (#395): the place when it shows the row. With the
    /// window's size from the reader's listing just before (a game start, #651), it lists the
    /// window no more; with None, it lists it first. `whole`: the whole window after its top 64
    /// lines; else the top 64 lines only (the owner, 12 Dec 2026: a 4K window is 59 MB a frame).
    pub window_look: WindowLookFn,
    /// A stream of the command's frames, with an idle turn every so many seconds.
    pub stream: StreamFn,
    /// One turn of the slow fall-back.
    pub screencapture: TurnFn,
    pub out: Box<dyn Write>,
    pub err: Box<dyn Write>,
    /// Gets every event (the local HTTP API of `--serve`).
    pub tell: Box<dyn FnMut(&Value)>,
    /// A pipe's reader thread was left (capture::reader_left): a failure then ends `watch`.
    pub reader_left: fn() -> bool,
    /// The game's process id while it runs, else None (#348): while it does not run, no picture of
    /// any display or window is taken. Err: it could not be checked, which counts as not running
    /// for the pictures, but is no game end or start (review of #659). A new id is a new game.
    pub game: Box<dyn FnMut() -> Result<Option<u32>, String>>,
    /// The order for frames of the game's window (#377), from the local API.
    pub frames: Arc<Orders>,
    /// Gets the trade block of `/state` and the last complete scan after each good trade frame
    /// (docs/plans/414-T2.md, step 6).
    pub trade: TradeFn,
    /// Gets the aura block of `/state` after each capture that read the row while object 32 is
    /// held (docs/specs/719.md, section 7); `null` when the manifest is dropped (a UI load).
    pub auras: Box<dyn FnMut(Value)>,
    /// The game window's width now, as the capture tool lists it (docs/plans/414-T2.md, step 1):
    /// asked before a stream of a remembered place in the window. None: no window in the list;
    /// Failed: the listing failed, with its reason: any failure, a time-out or the tool's own
    /// error (a window not listed, said while the reader waits, #651), unless `reader_left`.
    pub window_size: SizeFn,
    /// Restarts macOS's capture service (#770; `Reader::capture_failed` decides when). Failed: it
    /// was not restarted, with the reason; Stop: Ctrl-C.
    pub restart_service: RestartFn,
    /// The row is found in the game's window by the window's own stream (#651): it starts on the
    /// whole window and narrows to the row's band in place. False: by `locate`'s one-frame looks,
    /// as before #651 (a run whose tool refuses `--shots` turns it off).
    pub find: bool,
}

/// `find` only: the rest are closures and writers.
impl std::fmt::Debug for World {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("World")
            .field("find", &self.find)
            .finish_non_exhaustive()
    }
}

impl World {
    /// The real one: the capture processes (in `colour`), the clock, stdout and stderr. `program`:
    /// the installed game's program, when known (`--addons`; capture::game_program).
    pub fn real(colour: Colour, window: SearchFrom, program: Option<PathBuf>) -> World {
        let start = Instant::now();
        let game_program = program.clone();
        let look_program = program.clone();
        let mut fallback = Screencapture::real();
        // the game's process id at the last check (None: no game, or the check failed), for the
        // listing, the looks and the search: the capture tool takes that process's window
        let checked = Rc::new(Cell::new(None));
        let (search_pid, look_pid, list_pid) = (checked.clone(), checked.clone(), checked.clone());
        World {
            now: Box::new(move || start.elapsed().as_secs_f64()),
            unix: Box::new(unix_now),
            sleep: Box::new(|s| {
                // a tenth of a second at a time: Ctrl-C ends the sleep
                let end = Instant::now() + Duration::from_secs_f64(s);
                while !interrupted() {
                    let left = end.saturating_duration_since(Instant::now());
                    if left.is_zero() {
                        return Ok(());
                    }
                    std::thread::sleep(left.min(Duration::from_millis(100)));
                }
                Err(Halt::Stop)
            }),
            capture_tool: Box::new(capture_tool),
            locate: {
                // searches in a row whose game window showed no row (capture::window_first)
                let mut blank = 0;
                Box::new(move |tool, note| {
                    let first = match capture::window_first(window, blank) {
                        true => SearchFrom::Window,
                        false => SearchFrom::Displays,
                    };
                    let mut game = || capture::game_runs_for(program.as_deref()) == Ok(true);
                    let pid = search_pid.get();
                    let got = capture::locate_in(tool, colour, first, pid, &mut game, note);
                    blank = capture::next_blank(blank, &got);
                    got.map_err(|e| match interrupted() {
                        true => Halt::Stop,
                        false => Halt::Failed(e),
                    })
                })
            },
            window_look: Box::new(move |tool, listed, whole, note| {
                if interrupted() {
                    return Err(Halt::Stop); // no look is started after Ctrl-C (review of #665)
                }
                let mut game = || capture::game_runs_for(look_program.as_deref()) == Ok(true);
                // the top only: the look is given a height of at most 64 (one frame at 64)
                let listed = listed.map(|(w, h)| if whole { (w, h) } else { (w, h.min(64)) });
                let pid = look_pid.get();
                capture::look_at_window(tool, colour, listed, pid, &mut game, note).map_err(|e| {
                    match interrupted() {
                        true => Halt::Stop,
                        false => Halt::Failed(e),
                    }
                })
            }),
            stream: live_stream(Want::default()),
            screencapture: Box::new(move |note| {
                if interrupted() {
                    return Err(Halt::Stop); // no screencapture is started after Ctrl-C
                }
                fallback.turn(note).map_err(|e| match e {
                    Unrun::Interrupted => Halt::Stop,
                    _ if interrupted() => Halt::Stop,
                    Unrun::Late => {
                        Halt::Failed(format!("screencapture gave no image in {ONE_FRAME_WAIT} s"))
                    }
                    Unrun::Start(e) => Halt::Fatal(format!("screencapture: {e}")),
                    Unrun::Bad(e) => Halt::Fatal(e),
                })
            }),
            out: Box::new(Outlet::new(io::stdout())),
            err: Box::new(Outlet::new(io::stderr())),
            reader_left: capture::reader_left,
            tell: Box::new(|_| {}),
            game: Box::new(move || {
                let got = capture::game_process_for(game_program.as_deref());
                checked.set(got.clone().unwrap_or_default());
                got
            }),
            frames: Arc::new(Orders::default()),
            trade: Box::new(|_, _, _| {}),
            auras: Box::new(|_| {}),
            // no listing is started after Ctrl-C; a failed listing gives its reason, which the
            // reader says while it waits (#651); with a pipe's reader thread left, it ends the
            // watch, as a capture does (review of #665)
            window_size: Box::new(move |tool| {
                if interrupted() {
                    return Err(Halt::Stop);
                }
                match capture::game_window(tool, list_pid.get(), capture::LOOK_AGAIN_WAIT) {
                    Ok(listed) => Ok(listed.first().map(|&(_, width, height)| (width, height))),
                    Err(_) if interrupted() => Err(Halt::Stop),
                    Err(e) => Err(Halt::Failed(e)),
                }
            }),
            restart_service: Box::new(|| {
                capture::restart_capture_service().map_err(|e| match interrupted() {
                    true => Halt::Stop,
                    false => Halt::Failed(e),
                })
            }),
            find: window == SearchFrom::Window,
        }
    }
}

/// Seconds between two looks at the game's process: while it is not running, and while a stream
/// runs (a stream is left within this time of the game's end).
const GAME_PAUSE: f64 = 2.0;

/// Seconds a display is read while the game's window comes first, before one look at the window
/// (#395: on the MacBook Pro the window stream gave no frame for up to 28 s, during heavy builds there,
/// cause not known; the search took display 0, and the reader stayed there until the next restart). The row in the window is then streamed;
/// else the same display again, with no search. ACCEPTED: while the window cannot be read, each look
/// leaves a gap in the display: the stream's close, the look at the window (at most
/// capture::LOOK_AGAIN_WAIT s, the list and the frame together) and the display stream's start;
/// `waiting` with LOOKING_AGAIN says so, before the close. No look while the game does not run.
/// The first look comes after 10 s, then 20 and 40 s, then this (#475: after a restart the
/// window was not ready at the search, and the trade strip, read from the window only, waited the
/// full 60 s); a frame from the window starts the sequence again (`window_fails`).
const WINDOW_AGAIN: f64 = 60.0;

/// The trade block's `why` while a display is streamed: the trade area is read from the game's
/// window only (#475; docs/specs/414-strip.md).
pub const TRADE_ON_DISPLAY: &str =
    "the row is read from a display, not from the game's window: no trade area is read there";

/// The `waiting` reason during that look at the window.
const LOOKING_AGAIN: &str = "looking at the game's window again";

/// Seconds a start of the window's own stream gets while it gives only layout records (#651): the
/// capture service answers, with no picture. It is then a failed start, and the looks at the
/// window come again at once (`find_place`). A start that gives nothing gets START_WAIT (#829).
const LAYOUT_START_WAIT: f64 = 5.0;

/// The `waiting` reason while the looks at the listed game's window see no row (#651): the game
/// may still load.
const NO_ROW_YET: &str = "no row in the game's window yet";

/// The `waiting` reason while the looks at the listed game's window get no frame at all (12 Dec
/// 2026: on the mini macOS's capture service gave every capture 0 frames for hours, and the reader
/// said NO_ROW_YET).
const NO_FRAME_YET: &str = "the game's window gives no frame (a capture error, or macOS's capture \
                            service, replayd, gives none: tools/diagnostics/README.md)";

/// Captures in a row that failed before the reader restarts macOS's capture service (#770).
const SERVICE_FAILS: usize = 3;

/// Looks in a row with no frame that are enough alone (#777): each waits START_WAIT. On the
/// mini, 2 of 425 game starts had two or more such looks; 22 had one, and went on by themselves.
const SERVICE_LOOKS: usize = 2;

/// The least time between two restarts of the capture service in a run, in s (#770). A restart's
/// effect shows well within it: the strip came back 8 to 19 s after the restarts by hand, and 2
/// looks with no frame take under a minute. A game that keeps ending gives at most 6 an hour.
const SERVICE_AGAIN: f64 = 600.0;

/// Seconds between a stream's first frame and one that ends the count of failures: on 31 Dec 2026
/// the service interrupted each stream 0.10 to 0.17 s after its first frame, 21 times in 2 minutes.
const STREAM_STAYS: f64 = 0.5;

/// One look in this many of a game start also reads the whole window, for a row that the player
/// moved down; the others read the top 64 lines (the owner, 12 Dec 2026: a 4K window is 59 MB).
const WHOLE_WINDOW_EVERY: usize = 10;

/// Seconds of a game start with no listing of its window before the displays are read (#651): a
/// minimised or hidden window. Until then the listing is asked at each game check.
const UNLISTED_WAIT: f64 = 60.0;

/// Lines at the top of a frame of the whole window that the find reads first (#651): the strip's
/// default place is the window's top-left corner. The whole frame follows, as `look` reads a
/// display.
const TOP_LINES: usize = 64;

/// A band asked of the window's own stream by a `band` line (#651).
#[derive(Clone, Copy)]
struct Asked {
    rect: [i64; 5],
    /// The tool said `band: on` for it.
    on: bool,
    /// Which band it is.
    band: Band,
}

/// A band of the window's own stream (#651).
#[derive(Clone, Copy, PartialEq, Eq)]
enum Band {
    /// The row's band: its first frame ends the find.
    Row,
    /// A larger band, for the trade area.
    Larger,
}

/// The stream that a capture tool's line came from (#651).
#[derive(Clone, Copy, PartialEq, Eq)]
enum StreamOf {
    /// The window's own stream.
    WindowOwn,
    /// A stream of a display or of a place.
    Other,
}

/// What a stream shows: the game's window or a display.
#[derive(Clone, Copy, PartialEq, Eq)]
enum Shows {
    Window,
    Display,
}

/// The bands of the window's own stream (#651). The stream stays on the whole window until a
/// frame shows the row. One switch at a time: after a `band` line, no frame is the new band until
/// its `band: on`; from then on its frames are told by their size. Every band of the window
/// starts at x 0 and the window's top (`trade_band`), so two bands of one size are the same band:
/// each switch (the whole window to the row's band, then to a larger band) changes the size.
struct Seek {
    /// The window's size in pixels, as listed.
    size: (i64, i64),
    /// The band the frames show now: the whole window at the start.
    shown: [i64; 5],
    asked: Option<Asked>,
    /// The row's band is not shown yet: each frame is read for the row only.
    finding: bool,
    /// A band that the tool refused: the row's is a failed start; a larger one is not asked
    /// again on this stream.
    refused: Option<[i64; 5]>,
    /// The first of the frames in a row with no row, while the row's band is not asked.
    no_row: Option<f64>,
}

impl Seek {
    /// The band in use is the whole window: its frames never go to `GET /band` (#651).
    fn whole(&self) -> bool {
        self.shown[3..] == [self.size.0, self.size.1]
    }
}

/// Where a decoded row came from (docs/specs/719.md, section 7): a capture at hand, or a look's
/// row, with `Got::at`, unchanged.
enum RowFrom<'a> {
    Frame(&'a Bitmap),
    Look(f64),
}

/// A look's row and its Unix time: the Unix clock read first, at the row's receipt, before its
/// note (a record's write) or any check, and kept with the row (redesign note 2 on #732). No
/// later step reads a clock for it (review of #732 at cf3fc3c: a jump of the system clock after
/// the receipt does not move it).
struct Got {
    row: Row,
    at: f64,
}

/// The Unix clock, as `noting` lends it.
type Clock<'a> = &'a mut dyn FnMut() -> f64;

/// What a frame of the window's own stream is for (#651).
enum Seen {
    /// A frame of the row's band: read as before.
    Read(Bitmap),
    /// A frame of the find, or of a band not answered yet: its line in `strip.jsonl` is written.
    Taken,
    /// A frame of no band asked (the window changed its size), or no row on a stream that started
    /// with no look: the stream is left, and the window is listed and looked at again.
    Left,
}

/// The row in a frame of the whole window (#651): its top TOP_LINES lines first, then the whole
/// frame, as `look` reads a display.
fn find_row(bmp: &Bitmap) -> Option<Row> {
    let top = read_row(&bmp.top(TOP_LINES), None);
    if bmp.height <= TOP_LINES || top.as_ref().is_some_and(|r| r.grid.is_some()) {
        return top;
    }
    read_row(bmp, None)
}

/// The times of a game start since the reader's start (#651), for its start note.
#[derive(Clone, Copy, Default)]
struct Start {
    /// The game's window listed.
    listed: Option<f64>,
    /// The first frame that showed the strip, and its seq.
    strip: Option<(f64, Option<u16>)>,
    /// The note was given.
    said: bool,
    /// The first game check of this start that found no listing of the window (the reader's
    /// clock).
    unlisted: Option<f64>,
    /// The least offset of this start's frames with a display time: the reader's clock when a
    /// frame was read, less its `display_ns` in seconds. It puts the display times on the reader's
    /// clock. The least offset is the frame with the least queue delay, so a frame's time is never
    /// after its own read (the mini, 8 Dec 2026 at 23:37: B after C, from the first frame's delay).
    anchor: Option<f64>,
    /// The looks at the game's window of this start (#651): said with the start note, for the
    /// live check of their CPU cost.
    looks: usize,
    /// Those of `looks` that gave no frame (review of #665).
    failed: usize,
    /// The seconds of the looks: in all, and the longest (#651: the live check of their cost).
    look_time: (f64, f64),
    /// The listings of the game's window by the looks' loop (`find_place`), those that gave no
    /// window, and their seconds in all and the longest (#651: the data for one listing a start).
    lists: usize,
    unlisted_n: usize,
    list_time: (f64, f64),
    /// The first decided state (C). The looks and the listings are counted up to it.
    decided: Option<f64>,
    /// The first frame of a stream fed to the Watcher (D): the stream's own start is measured
    /// apart from C, which a look can give first.
    fed: Option<f64>,
    /// Every look at the game's window of this start, counted or not: each WHOLE_WINDOW_EVERY-th
    /// reads the whole window.
    all_looks: usize,
}

/// The gate of a restart of macOS's capture service (#770): the captures in a row that gave
/// nothing, and the last restart.
#[derive(Default)]
struct Service {
    /// Failed streams since the last one that stayed (STREAM_STAYS). A look's frame does not clear them: the
    /// window's own stream starts only after a look that saw the row, also on 9 Dec 2026, when
    /// each such stream gave no frame.
    streams: usize,
    /// Looks at the game's window with no frame since the last frame of any capture.
    looks: usize,
    /// The game's process and the clock at the last restart, a refused one too.
    last: Option<(Option<u32>, f64)>,
    /// The clock at a stream's last frame of this game.
    frame: Option<f64>,
    /// The stall that is open (#792): the clock it counts from, and the last failure's reason.
    stall: Option<(f64, String)>,
}

impl Service {
    fn fails(&self) -> usize {
        self.streams + self.looks
    }

    /// Whether a restart may come now, for this process of the game: one for each process, and
    /// SERVICE_AGAIN s after the last one.
    fn due(&self, game: Option<u32>, now: f64) -> bool {
        (self.fails() >= SERVICE_FAILS || self.looks >= SERVICE_LOOKS)
            && self
                .last
                .is_none_or(|(of, at)| of != game && now - at >= SERVICE_AGAIN)
    }

    /// A capture failed at `now`. A stall counts from the last frame of a stream; with none of
    /// this game, from its first failure (#792).
    fn failed(&mut self, why: &str, now: f64) {
        let since = self.stall.take().map(|(since, _)| since);
        self.stall = Some((since.or(self.frame).unwrap_or(now), one_line(why)));
    }

    /// A stream's frame, `age` s after its first: once the stream stays, the failures before it do
    /// not count. Gives the stall that it ends.
    fn answered(&mut self, age: f64, now: f64) -> Option<(f64, String)> {
        self.looks = 0;
        if age >= STREAM_STAYS {
            self.streams = 0;
        }
        self.frame = Some(now);
        self.stall.take()
    }

    /// Another process of the game: only the last restart stays.
    fn new_game(&mut self) {
        *self = Service {
            last: self.last,
            ..Service::default()
        };
    }
}

/// A capture's reason in one line for the log, also when the tool left more.
fn one_line(why: &str) -> String {
    why.lines().collect::<Vec<_>>().join("; ")
}

/// What a look at the game's window gave (#651, review of #665).
#[derive(Clone, Copy, PartialEq)]
enum Looked {
    /// A frame that showed the row.
    Row,
    /// A frame with no row: a miss, paced by its frame.
    NoRow,
    /// No frame: a failure, followed by a fixed pause.
    NoFrame,
}

/// A listing of the game's window: its size, or why it is not listed (None: no window in the
/// list).
type Listing = Result<(i64, i64), Option<String>>;

/// The events without `relocate`: a row that stands still, while the row is being found.
fn no_relocate(events: Vec<Event>) -> Vec<Event> {
    events
        .into_iter()
        .filter(|e| e["kind"] != "relocate")
        .collect()
}

/// Adds `seconds` to a time in all and the longest.
fn timed(time: &mut (f64, f64), seconds: f64) {
    time.0 += seconds;
    time.1 = time.1.max(seconds);
}

impl Start {
    /// Takes a frame read at `now` with display time `ns` into the anchor; the anchor after it.
    fn offset_seen(&mut self, now: f64, ns: u64) -> f64 {
        let offset = now - ns as f64 / 1e9;
        let least = self.anchor.map_or(offset, |a| a.min(offset));
        self.anchor = Some(least);
        least
    }
}

/// A `band` line for `rect`.
fn band_line([_, x, y, w, h]: [i64; 5]) -> String {
    format!("band {x} {y} {w} {h}")
}

/// The row's place in the source `display` of `width` from a found grid (its left, top and side):
/// the rectangle that a stream of the row starts from (#651: one rule for the search's place and
/// the find's).
#[expect(
    clippy::cast_possible_truncation,
    reason = "x0 and side are a found grid's pixel place and square size: small numbers; `as` drops the fraction"
)]
fn row_place(display: i64, width: i64, (x0, top, side): (f64, i64, f64)) -> [i64; 5] {
    let (left, upper) = ((x0 as i64 - 2).max(0), (top - 1).max(0));
    whole_points([
        display,
        left,
        upper,
        width - left,
        // a row of 1-pixel squares may have 4 lanes (docs/specs/232.md, part C)
        (side + 0.999) as i64 + if side < 1.5 { 5 } else { 2 },
    ])
}

const KEYS: [&str; 5] = ["display", "left", "top", "width", "lines"];

/// A rectangle in the game's window (display, left, top, width, lines) grown to even pixels: whole
/// points at 2 pixels a point (#392). ScreenCaptureKit rounds a window's source rectangle to whole
/// points and keeps its shape in the frame: a band of 5 pixels (2.5 points) showed the window in 5/6
/// of its width (29 Nov 2026, a MacBook Pro). A display's band of 5 pixels read, so a display's
/// rectangle is kept as it is. ACCEPTED: a window of 1 pixel a point and an odd width may be passed
/// by one pixel on the right.
fn whole_points([display, left, top, width, lines]: [i64; 5]) -> [i64; 5] {
    if display != crate::capture::GAME_WINDOW_INDEX {
        return [display, left, top, width, lines];
    }
    let (x, y) = (left - left % 2, top - top % 2);
    let (right, bottom) = (
        left + width + (left + width) % 2,
        top + lines + (top + lines) % 2,
    );
    [display, x, y, right - x, bottom - y]
}

/// A window rectangle clamped to the window's `size` in pixels (#409, section 2): at 1 pixel a
/// point, `whole_points` can pass an odd-width window by 1 pixel, and a `--shots` tool refuses a
/// band outside the window. With no size, the rectangle as it is.
fn clamp([display, left, top, width, lines]: [i64; 5], size: Option<(i64, i64)>) -> [i64; 5] {
    let Some((w, h)) = size else {
        return [display, left, top, width, lines];
    };
    [
        display,
        left,
        top,
        width.min(w - left).max(1),
        lines.min(h - top).max(1),
    ]
}

/// The rectangle a stream of the game's window needs for the trade area (docs/plans/414-T2.md,
/// step 4): `rect`, the one in use, grown to the area's band at its largest, from x 0 to the
/// window's `width` and from the window's top to the row's `top` (in the window) + 8 + ceil(4,000 /
/// per line) × the square's side, in whole points. `side` is the row's: a whole number of pixels,
/// or a scaled row's ratio (squares of 1 game pixel scaled up, docs/STRIP.md, section 1, step
/// 3), where the 8 pixels and the lines are game pixels and one more line holds the filter's
/// share of the last. The band never shrinks: `rect` itself when it holds the band already.
pub fn trade_band(rect: [i64; 5], width: i64, top: i64, side: f64) -> [i64; 5] {
    let ratio = scaled_ratio(side);
    let game = if ratio > 1.0 {
        1.0
    } else {
        side.round().max(1.0)
    };
    let scale = ratio.max(1.0);
    let per = (width as f64 / scale / game).floor().max(1.0);
    let lines = (MAX_SQUARES as f64 / per).ceil();
    let filter = if ratio > 1.0 { 1.0 } else { 0.0 };
    #[expect(
        clippy::cast_possible_truncation,
        reason = "the trade area's height in pixels, a few thousand at most"
    )]
    let bottom = top + ((8.0 + lines * game) * scale).ceil() as i64 + filter as i64;
    union(rect, [rect[0], 0, 0, width, bottom])
}

/// A scaled row's ratio: a side only the scaled read gives (`strip1`, `scaled_side`: 1.1 to
/// under 1.995; the old read's sides are 1 or from 1.995 on); 1 for any other side, read as
/// whole pixels as before.
fn scaled_ratio(side: f64) -> f64 {
    if (1.1..1.995).contains(&side) {
        side
    } else {
        1.0
    }
}

/// The aura area's view of a capture of the window `rect`: the window's top-left corner in the
/// capture, its width and the row's grid. `auras::Seen`: follow has a `Seen` of its own (a
/// stream's frame).
fn aura_seen(rect: [i64; 5], width: i64, grid: (f64, i64, f64)) -> auras::Seen {
    auras::Seen {
        origin: (-rect[1] as f64, -rect[2] as f64),
        width,
        grid,
    }
}

/// The smallest rectangle that holds both, in whole points; the display is `a`'s.
fn union(a: [i64; 5], b: [i64; 5]) -> [i64; 5] {
    let (left, top) = (a[1].min(b[1]), a[2].min(b[2]));
    let (right, bottom) = (
        (a[1] + a[3]).max(b[1] + b[3]),
        (a[2] + a[4]).max(b[2] + b[4]),
    );
    whole_points([a[0], left, top, right - left, bottom - top])
}

/// The next stream: its rectangle, its window's width (None for a display), and `--shots`.
type NextStream = ([i64; 5], Option<i64>, bool);

/// A tool's `shots: on <order> <pid> <on_ns>` for `order`: its line in `strip.jsonl`, written
/// only while `order` is in force (#409, section 7). Any other line: nothing.
fn tool_on(orders: &Orders, order: u64, line: &str) {
    let Some(rest) = line.strip_prefix(&format!("shots: on {order} ")) else {
        return;
    };
    let mut numbers = rest.split(' ').map(|w| w.parse::<u64>().ok());
    let (tool, on_ns) = (numbers.next().flatten(), numbers.next().flatten());
    orders.strip(order, &json!({"tool": tool, "on_ns": on_ns}));
}

/// The place of the row at the last run, kept in the file of --remember: the display (-1: the
/// game's window) and the rectangle, five whole numbers and nothing else. None for anything else.
fn recall(path: &Path) -> Option<[i64; 5]> {
    let kept: Value = serde_json::from_str(&fs::read_to_string(path).ok()?).ok()?;
    let kept = kept.as_object()?;
    if kept.len() != KEYS.len() || !KEYS.iter().all(|k| kept.contains_key(*k)) {
        return None;
    }
    let mut place = [0; 5];
    for (v, k) in place.iter_mut().zip(KEYS) {
        // an int in Python's eyes: no float, no bool
        *v = kept[k].as_i64().filter(|_| !kept[k].is_f64())?;
    }
    let [display, left, top, width, lines] = place;
    // -1: the game's window (since 23 Nov 2026)
    let ok = (display == crate::capture::GAME_WINDOW_INDEX || (0..64).contains(&display))
        && (0..100000).contains(&left)
        && (0..100000).contains(&top)
        && (1..100000).contains(&width)
        && (1..100000).contains(&lines);
    ok.then_some(place)
}

fn fatal(e: io::Error) -> Halt {
    Halt::Fatal(e.to_string())
}

/// A write to the output that failed: at Ctrl-C (a reader of the output that does not read
/// keeps a write waiting), the end of the watch; else a fatal error.
fn unwritten(e: io::Error) -> Halt {
    if interrupted() { Halt::Stop } else { fatal(e) }
}

/// Lines of output waiting for the writer thread, at most.
const OUTLET_LINES: usize = 256;

/// stdout or stderr through a thread of its own: a reader of the output that does not read
/// fills the pipe, and the thread waits, not `watch`. A write waits for room in the queue a
/// tenth of a second at a time, and gives up at Ctrl-C. When it is dropped, the thread gets
/// STOP_WAIT to write what is queued; then it is left (it ends with the process).
#[derive(Debug)]
pub struct Outlet {
    tx: Option<mpsc::SyncSender<Vec<u8>>>,
    done: mpsc::Receiver<()>,
}

impl Outlet {
    pub fn new(mut to: impl Write + Send + 'static) -> Outlet {
        let (tx, rx) = mpsc::sync_channel::<Vec<u8>>(OUTLET_LINES);
        let (done_tx, done) = mpsc::channel::<()>();
        std::thread::spawn(move || {
            let _done = done_tx;
            for chunk in rx {
                if to.write_all(&chunk).and_then(|_| to.flush()).is_err() {
                    return; // the reader of the output left: the next write says so
                }
            }
        });
        Outlet { tx: Some(tx), done }
    }
}

impl Write for Outlet {
    fn write(&mut self, data: &[u8]) -> io::Result<usize> {
        let Some(tx) = &self.tx else {
            return Err(io::ErrorKind::BrokenPipe.into());
        };
        let mut chunk = data.to_vec();
        loop {
            match tx.try_send(chunk) {
                Ok(()) => return Ok(data.len()),
                Err(mpsc::TrySendError::Disconnected(_)) => {
                    return Err(io::ErrorKind::BrokenPipe.into());
                }
                Err(mpsc::TrySendError::Full(back)) => {
                    if interrupted() {
                        // not ErrorKind::Interrupted: write_all would try again at once
                        return Err(io::Error::other("Ctrl-C"));
                    }
                    chunk = back;
                    std::thread::sleep(Duration::from_millis(10));
                }
            }
        }
    }

    fn flush(&mut self) -> io::Result<()> {
        Ok(()) // the thread flushes after each write
    }
}

impl Drop for Outlet {
    fn drop(&mut self) {
        self.tx = None;
        let _ = self
            .done
            .recv_timeout(Duration::from_secs_f64(capture::STOP_WAIT));
    }
}

/// Why a stream was left.
enum Left {
    /// A new search (or the stream ended).
    Search,
    /// A new search with the band reset: LAYOUT_WAIT s of layout records and no strip frame
    /// (#409, section 3).
    Layout,
    /// One look at the game's window, from a display (#395).
    Look,
    /// The same source and rectangle again, band-only: the tool refused `--shots` (#409, section 2).
    BandOnly,
    /// The game's window again, on this larger rectangle: the trade area's band (docs/plans/414-T2.md, step 4).
    Resize([i64; 5]),
}

struct Reader<'a> {
    args: &'a Args,
    world: &'a mut World,
    watcher: Watcher,
    record: Option<Recorder>,
    /// `--pulls`: the pull now open, and what it needs (docs/PULLS.md).
    pulls: Option<Pulls>,
    /// `--plates`: the plates of the last line (docs/PLATES.md), and whether a failed write was said.
    plates: Option<Plates>,
    plates_said: bool,
    /// `--fights`: the hand-off to the fight records' writer thread (docs/FIGHTS.md).
    fights: Option<Fights>,
    /// The screenshots' fall-back reads the row: no stream runs, so a start note has no D
    /// (review of #669).
    no_stream: bool,
    /// The reason last said in `waiting`, and when.
    waiting: (Option<String>, f64),
    /// Why the stream was last taken for failed, as noted.
    said: Option<String>,
    /// Failures of the stream in a row.
    tries: usize,
    /// The note about replayd was given (once a run, #113).
    hinted: bool,
    /// What decides a restart of macOS's capture service (#770, `service_failed`).
    service: Service,
    /// The stream of the game's window in use: its rectangle and the window's width (None: a
    /// display's stream, where no trade area is read; docs/plans/414-T2.md, step 1).
    view: Option<([i64; 5], i64)>,
    /// The largest rectangle of the game's window streamed in this run: the trade area's band never
    /// shrinks while one game process runs, a new search included (docs/plans/414-T2.md, step 4);
    /// a new process starts with none (`game_seen`, review of #667).
    band: Option<[i64; 5]>,
    /// The band the trade area needs, larger than the stream's: the stream is left for it.
    resize: Option<[i64; 5]>,
    trade: TradeState,
    /// Object 32, the aura area's manifest, as it last came whole (docs/specs/719.md, section 6),
    /// and the session of the last state: a state of another session drops the manifest.
    auras: Option<Manifest>,
    aura_session: Value,
    /// Those of `UNPROVED` said in the log in this run.
    sighted: Vec<&'static str>,
    /// Looks at the window since its last frame (#475): the next look waits 10 s x 2^n, at most
    /// WINDOW_AGAIN; a frame from the window sets it to 0.
    window_fails: i32,
    /// The stream's tool and the order it was given (#409).
    tool: Tool,
    /// The window's size in pixels at the last `--shots` tool's start (#409, section 2).
    started_size: Option<(i64, i64)>,
    /// The window's size that the stream's band is clamped to (#409, section 2): a `--shots`
    /// tool's; None for a band-only tool.
    clamp: Option<(i64, i64)>,
    /// The run finds the row with the window's own stream (#651): World::find with the window
    /// first; off for the rest of the run when the tool refuses `--shots` or the `band` line.
    find: bool,
    /// The bands of the window's own stream while it runs (#651).
    seek: Option<Seek>,
    /// The window's own stream failed: set where a stream ends, taken in `streaming`, where its
    /// failure goes back to the looks at once, with no pause (#651).
    own_failed: bool,
    /// The window's own stream showed the row and then went silent: the next one starts with no
    /// look (`find_place`). Taken at the next listing, and dropped for a new game process.
    silent: bool,
    /// The game's process id at the last check that could see it (None: not running, or not
    /// checked yet): a change is a game end or start (review of #659).
    game: Option<u32>,
    /// The game's process that the place in hand was given back for: a display's after its look
    /// at the window, a band's, a relist's. None: a place of no process (`--remember`). A check
    /// that sees another process drops that place (review of #667).
    place_of: Option<u32>,
    /// The clock at the reader's start, and the times of this game start (#651).
    started: f64,
    start: Start,
}

/// A stream's tool, for the frames of the game's window (#409, section 4).
#[derive(Default)]
struct Tool {
    /// It was started with `--shots`.
    shots: bool,
    /// The game's process that its stream was started for: a check that sees another one leaves
    /// the stream (review of #666).
    game: Option<u32>,
    /// It sent an `HLC2` frame: it takes `shots` now.
    hlc2: bool,
    /// The order it was given, and the last step of its start.
    asked: Option<(u64, Step)>,
    /// The order it was told `shots off`, until its `shots: off`.
    closing: Option<u64>,
    /// A `shots off` it could not take (its control queue was full): sent before anything else.
    pending_off: Option<u64>,
    /// The order whose saving it ended by itself (its cap, a failed write): it gets no `shots`
    /// for it again; a new tool may resume it.
    ended: Option<u64>,
}

/// The steps of an order's start in a tool (#409, section 4).
#[derive(Clone, Copy, PartialEq)]
enum Step {
    /// `shots` sent; `shots: ready` not yet seen.
    Sent,
    /// `shots go` sent; `shots: on` not yet seen.
    Go,
    /// `shots: on` seen: it saves.
    On,
}

/// Seconds from the end of a try for the capture tool to the next one, on the screenshots. Long: a build can take
/// capture::BUILD_WAIT (300 s), and nothing is read meanwhile.
const TOOL_AGAIN: f64 = 1800.0;

/// Seconds with no frame that make a stream silent when it is left with nothing new: two idle turns.
const SILENT: f64 = 1.0;

/// Seconds of frames with no row, before the row's band is asked, until the window's own stream is left.
const NO_ROW_STAYS: f64 = 1.0;

/// Seconds of layout records with no strip frame before the stream is left (#409, section 3).
const LAYOUT_WAIT: f64 = 3.0;

/// Seconds a planned restart waits for `shots: off` (#409, section 4).
const OFF_WAIT: f64 = 1.2;

/// The stderr of a `--shots` tool whose band is outside the window (#409, section 2).
const BAND_OUTSIDE: &str = "shots: band outside window";

/// In the reason of each failed start that the window's size caused (`seek_step`, `refused_row`).
const LISTED_AGAIN: &str = "the window is listed again";

/// Why an order ends when the game is a new process at `shots: ready`, or while that reply may
/// still be queued (#409, section 4, step 3; review of #667).
const NEW_PROCESS: &str = "the game is a new process";
/// The ring's events that no play has proved yet (#787): the log has a line at the first of each in a run.
const UNPROVED: [&str; 4] = ["quest", "loading", "kill", "killer"];

impl Reader<'_> {
    fn now(&mut self) -> f64 {
        (self.world.now)()
    }

    fn say(&mut self, event: &Value) -> Result<(), Halt> {
        writeln!(self.world.out, "{}", dumps(event)).map_err(unwritten)?;
        self.world.out.flush().map_err(unwritten)
    }

    /// A line on stderr. Err is Ctrl-C only: a note that cannot be written (a full disk) never stops the reader.
    fn note(&mut self, text: &str) -> Result<(), Halt> {
        // one write, one line: the API's notes go to stderr through a writer of their own
        let line = format!("{text}\n");
        let err = &mut self.world.err;
        match err.write_all(line.as_bytes()).and_then(|()| err.flush()) {
            Err(_) if interrupted() => Err(Halt::Stop),
            _ => Ok(()),
        }
    }

    /// After a write of the record: one that failed is said, and nothing more is recorded in this run.
    fn recorded(&mut self, done: io::Result<()>) -> Result<(), Halt> {
        let Err(e) = done else { return Ok(()) };
        self.record = None;
        self.note(&format!(
            "the record cannot be written ({e}): nothing more is recorded until the next start"
        ))
    }

    /// None while the game runs; else why no picture may be taken (#348).
    /// A failed check also ends the frames order in force, for good (#409, section 4).
    fn no_game(&mut self) -> Option<String> {
        let why = match (self.world.game)() {
            Ok(game) => {
                self.game_seen(game);
                game.is_none().then(|| NO_GAME.to_string())
            }
            // no game end: the same game may run (review of #659)
            Err(e) => Some(format!("{NO_GAME} (its process could not be checked: {e})")),
        };
        // the start is cleared by a game end or start only (`game_seen`): a failed check keeps its
        // looks and its note (review of #665)
        if let Some(why) = &why {
            self.world.frames.end_now(why);
        }
        why
    }

    /// Whether the stream now running is to be left: no game (`no_game`), or a process other
    /// than the one the stream was started for (review of #666).
    fn game_left(&mut self) -> bool {
        self.no_game().is_some() || self.game != self.tool.game
    }

    /// A check that could see the game: a process id other than the last one seen is a game end
    /// or start (review of #659: never at a failed check). Its start times and its looks are
    /// cleared: a restart seen only as a new process id has its own start, from the looks at the
    /// window (#651, review of #662). The run's band is cleared too: a new process's band grows
    /// from its own rows only; a retry in the same process keeps it (review of #667).
    fn game_seen(&mut self, game: Option<u32>) {
        if game == self.game {
            return;
        }
        self.game = game;
        self.start = Start::default();
        self.band = None;
        self.silent = false;
        self.service.new_game();
    }

    /// A capture failed, counted in `service`; `why` is the last one's reason. A failed
    /// stream and a look with no frame both come here: with no frame in any look, no stream starts
    /// and none fails (12 Dec 2026). When the gate opens, macOS's capture service is restarted, and
    /// one note says it. Restarted or not, the caller goes on with its retry as before.
    fn service_failed(&mut self, why: &str) -> Result<(), Halt> {
        let now = self.now();
        // the game checked right before the act: a new process starts its own count (`game_seen`)
        if !self.service.due(self.game, now)
            || self.no_game().is_some()
            || !self.service.due(self.game, now)
        {
            return Ok(());
        }
        self.service.last = Some((self.game, now));
        let why = one_line(why);
        let n = self.service.fails();
        let why = format!("({n} failed captures in a row, the last: {why})");
        match (self.world.restart_service)() {
            Ok(()) => self.note(&format!("capture service: restarted {why}")),
            Err(Halt::Failed(e)) => {
                self.note(&format!("capture service: not restarted: {e} {why}"))
            }
            Err(halt) => Err(halt),
        }
    }

    /// The first state of a game start (C), once the strip's first frame (B) is known: the
    /// reader's clock when the state was given to the callers (`handle` tells it first).
    fn started_state(&mut self) -> Result<(), Halt> {
        if self.start.strip.is_some() && self.start.decided.is_none() {
            self.start.decided = Some(self.now() - self.started);
        }
        self.start_note()
    }

    /// A stream's frame fed to the Watcher just now (D, the first one of this start): the clock
    /// at the feed, not at the frame's receive, as a game check can come between them (review
    /// of #669).
    fn fed(&mut self) -> Result<(), Halt> {
        if self.start.fed.is_none() {
            self.start.fed = Some(self.now() - self.started);
        }
        self.start_note()
    }

    /// The start note of a game start, with the game's window first (#651), once B, C and D are
    /// known: the time from the strip's first frame to the first state is the start's own
    /// measure. With the window listed, the strip's first frame is the frame of the look that saw
    /// the row, at the reader's clock when that look ended (`find_place`); that look's row is the
    /// first state when its frame decoded, so C - B is the game check after the look. D, the
    /// stream's first frame fed, still measures the stream's start. With no listing of the window
    /// (the search, the displays), the note has the times it has: the first frame that showed the
    /// row, at its sample's display time (`frame_time`; the search's look before it is not
    /// counted), the state and D. With no stream (the screenshots' fall-back), the note comes at
    /// C, with "no stream" in place of D (review of #669). A second line gives the looks at the
    /// window of this start, those with a frame and the failed ones apart, and the listings: the
    /// counts and the times for the live check of their cost.
    fn start_note(&mut self) -> Result<(), Halt> {
        let fed = match (self.start.fed, self.no_stream) {
            (Some(d), _) => format!("the stream's first frame fed at {d:.2} s"),
            (None, true) => "no stream".to_string(),
            (None, false) => return Ok(()),
        };
        let Start {
            listed,
            strip: Some((b, seq)),
            said: false,
            decided: Some(c),
            looks,
            failed,
            look_time,
            lists,
            unlisted_n,
            list_time,
            ..
        } = self.start
        else {
            return Ok(());
        };
        if !self.args.window() {
            return Ok(()); // `--display`: the displays by choice, not a start of the window's
        }
        self.start.said = true;
        let seq = seq.map_or_else(|| "-".to_string(), |s| s.to_string());
        let text = match listed {
            Some(a) => format!(
                "start: the game's window listed at {a:.2} s, the strip's first frame at {b:.2} s \
                 (seq {seq}), the first decided state at {c:.2} s, {fed}"
            ),
            None => format!(
                "start: by the search, with no listing of the game's window: the first frame \
                 that showed the strip at {b:.2} s (seq {seq}), the first decided state at \
                 {c:.2} s, {fed}"
            ),
        };
        self.note(&text)?;
        let framed = looks - failed;
        self.note(&format!(
            "looks: {looks} ({framed} with a frame, {failed} failed) at the game's window before \
             the first decided state, {:.2} s in all, the longest {:.2} s; listings: {lists} \
             ({unlisted_n} not listed), {:.2} s in all, the longest {:.2} s",
            look_time.0, look_time.1, list_time.0, list_time.1
        ))
    }

    /// A frame's time in seconds since the reader's start (#651): its sample's display time
    /// (`display_ns`) when it has one, put on the reader's clock by the least offset of this game
    /// start's frames up to and with this one (`Start::anchor`); else the time it was read. So a
    /// frame's time is never after its own read, and never after the state it gives. The start
    /// note's B is fixed at the strip's first frame: later frames do not change it. ACCEPTED: the
    /// time is late by the least queue delay seen up to this frame, so the note's C - B is short by
    /// that delay.
    fn frame_time(&mut self, bmp: &Bitmap, now: f64) -> f64 {
        let ns = bmp.head().map_or(0, |h| h.display_ns);
        if ns == 0 {
            return now - self.started;
        }
        self.start.offset_seen(now, ns) - self.started + ns as f64 / 1e9
    }

    /// A strip frame of a saving tool: its line in strip.jsonl, when its order is in force, with
    /// nulls when `row` did not decode (#409, section 7).
    fn join(&self, bmp: &Bitmap, row: Option<&Row>) {
        if let Some(head) = bmp
            .head()
            .filter(|h| h.hlc2 && h.order != 0 && h.display_ns != 0)
        {
            let frame = row.and_then(|r| r.frame.as_ref());
            let line = frames::strip_line(head.display_ns, frame);
            self.world.frames.strip(head.order, &line);
        }
    }

    /// While the game is not running: `waiting` with why, and a pause; true when it waited. The
    /// owner, 24 Nov 2026: "if game is not on don't bother to read the screen. it's privacy issue".
    fn waited_for_game(&mut self) -> Result<bool, Halt> {
        let Some(why) = self.no_game() else {
            return Ok(false);
        };
        let now = self.now();
        let events = self.watcher.idle(now);
        self.no_row(&why, events, now)?;
        (self.world.sleep)(GAME_PAUSE)?;
        Ok(true)
    }

    /// Appends a pull's line. A failed write is said on stderr and never stops the reader, not even
    /// when stderr cannot be written either (a full disk; review of #362).
    fn pull_done(&mut self, line: &Value) {
        let Some(dir) = self.args.pulls.clone() else {
            return;
        };
        if let Err(e) = pulls::append(&dir, line) {
            let _ = self.note(&format!(
                "--pulls {}: a pull's line was not written: {e}",
                dir.display()
            ));
        }
    }

    /// Appends a plates line. A failed write is said on stderr once a run (a line can come twice a
    /// second) and never stops the reader.
    fn plates_done(&mut self, line: &Value) {
        let Some(dir) = self.args.plates.clone() else {
            return;
        };
        if let Err(e) = pulls::append(&dir, line)
            && !self.plates_said
        {
            self.plates_said = true;
            let _ = self.note(&format!(
                "--plates {}: a line was not written (said once): {e}",
                dir.display()
            ));
        }
    }

    /// Says the events; true when one asks for a new search.
    fn handle(&mut self, events: Vec<Event>) -> Result<bool, Halt> {
        let mut again = false;
        // one time for the frame's events: its state and its ring events (docs/specs/406.md)
        let now = unix_now();
        // --pulls: a pull with no frame for 2 minutes ends here, even with no event (review of #362)
        if let Some(line) = self.pulls.as_mut().and_then(|p| p.tick(now)) {
            self.pull_done(&line);
        }
        // the frame whole: a state that ends a pull leaves the frame's ring events to it
        let lines = self.pulls.as_mut().map(|p| p.frame(&events, now));
        for line in lines.into_iter().flatten() {
            self.pull_done(&line);
        }
        for event in &events {
            (self.world.tell)(event);
            if let Some(line) = self.plates.as_mut().and_then(|p| p.take(event, now)) {
                self.plates_done(&line);
            }
            if event["kind"] == "ask"
                && let Some(addons) = &self.args.addons
            {
                let session = event["session"].as_i64().unwrap_or(0);
                // the low byte, as the cast gave it
                let bits = event["bits"].as_u64().map_or(3, |b| b.to_le_bytes()[0]);
                // keeps the text and its seq
                let said = match slots::write(addons, None, Some((session, bits)), None) {
                    Ok(_) => format!(
                        "asked the strip of session {session} to fall back to {bits} bits a square"
                    ),
                    // Ctrl-C while the lock is waited for is the end, not a failure
                    Err(_) if interrupted() => return Err(Halt::Stop),
                    Err(e) => {
                        let failed_at = self.now();
                        self.watcher.ask_failed(failed_at);
                        format!(
                            "the strip of session {session} was not asked to fall back to {bits} bits a square, \
                             or not in every slot (again after a minute): {e}"
                        )
                    }
                };
                // never stops the reader, not even when stderr cannot be written (a full disk)
                let _ = self.note(&said);
            }
            again |= event["kind"] == "relocate";
            if event["kind"] == "ring"
                && let Some(&what) = UNPROVED.iter().find(|&&w| event["what"] == w)
                && !self.sighted.contains(&what)
            {
                self.sighted.push(what);
                self.note(&format!(
                    "the first ring event `{what}` of this run, at {now:.0} (Unix): {}",
                    dumps(event)
                ))?;
            }
            if event["kind"] == "state" {
                self.started_state()?;
            }
            if self.args.json || event["kind"] != "state" {
                self.say(event)?;
                continue;
            }
            let shown = |v: &Value| match v {
                Value::Null => "-".to_string(),
                Value::String(s) => s.clone(),
                v => v.to_string(),
            };
            let levels: Vec<String> = LEVEL_NAMES
                .iter()
                .map(|k| format!("{k}={}", shown(&event["levels"][k])))
                .collect();
            let unknown: Vec<&str> = GROUPS
                .iter()
                .map(|(name, _)| *name)
                .filter(|name| event["fast"].get(name).is_some_and(Value::is_null))
                .collect();
            let unknown = if unknown.is_empty() {
                String::new()
            } else {
                format!("  unknown: {}", unknown.join(" "))
            };
            let line = format!(
                "seq {}  depth {}  {}{unknown}",
                event["seq"],
                event["depth"],
                levels.join(" ")
            );
            writeln!(self.world.out, "{line}").map_err(unwritten)?;
            self.world.out.flush().map_err(unwritten)?;
        }
        self.fights_turn(&events, now)?;
        Ok(again)
    }

    /// `--fights`: hands the fight records the watcher made whole to the writer's thread, never waiting, then tells
    /// and says the `fight` events of the lines it wrote since. Notes go to stderr and never stop the reader. With no
    /// `--fights`, the records are dropped.
    fn fights_turn(&mut self, events: &[Event], now: f64) -> Result<(), Halt> {
        let records = self.watcher.take_fights();
        let Some(fights) = self.fights.as_mut() else {
            return Ok(());
        };
        let notes = fights.hand(events, records, now);
        let said = fights.take();
        self.fights_said(&notes, &said)
    }

    /// `--fights` at the reader's end: the writer writes what was handed to it (it stops at once at a failure),
    /// then its last events are said.
    fn fights_end(&mut self) {
        if let Some(fights) = self.fights.take() {
            let said = fights.end();
            let _ = self.fights_said(&[], &said);
        }
    }

    fn fights_said(&mut self, notes: &[String], said: &Said) -> Result<(), Halt> {
        for note in notes.iter().chain(&said.notes) {
            let _ = self.note(note);
        }
        for event in &said.events {
            (self.world.tell)(event);
            self.say(event)?;
        }
        Ok(())
    }

    /// `waiting`, again once a minute, is the whole story while no display shows the row.
    /// `relocate` is what a row that stands still gives; with no row the search runs anyway,
    /// and the line was read as a row that was found (#52).
    fn no_row(&mut self, why: &str, events: Vec<Event>, now: f64) -> Result<(), Halt> {
        if self.waiting.0.as_deref() != Some(why) || now - self.waiting.1 >= 60.0 {
            let waiting = json!({"kind": "waiting", "why": why});
            self.say(&waiting)?;
            (self.world.tell)(&waiting);
            self.waiting = (Some(why.to_string()), now);
        }
        self.handle(no_relocate(events)).map(|_| ())
    }

    /// The Watcher's events for a capture (None: an idle turn), noted in the record first.
    fn feed(&mut self, frame: Option<&Bitmap>, now: f64) -> Result<Vec<Event>, Halt> {
        let Some(bmp) = frame else {
            return Ok(self.watcher.idle(now));
        };
        let row = read_row(bmp, self.watcher.hint);
        if let Some(record) = &mut self.record {
            let done = record.note(row.as_ref(), now);
            self.recorded(done)?;
        }
        self.join(bmp, row.as_ref());
        // the start note's strip time (#651): a stream's first frame that showed the row, when no
        // find came before it
        if !self.start.said
            && self.start.strip.is_none()
            && row.as_ref().is_some_and(|r| r.grid.is_some())
        {
            let seq = row.as_ref().and_then(|r| r.frame.as_ref()).map(|f| f.seq);
            self.start.strip = Some((self.frame_time(bmp, now), seq));
        }
        let grid = row
            .as_ref()
            .filter(|r| r.frame.is_some())
            .and_then(|r| r.grid);
        if let Some(grid) = grid {
            self.trade_area(bmp, grid)?;
        }
        let events = self.fed_row(RowFrom::Frame(bmp), row, now);
        if let Some(grid) = grid {
            self.aura_band(grid);
        }
        Ok(events)
    }

    /// The Watcher's events for a row, and the aura area of its frame (docs/specs/719.md,
    /// section 7). The frame's session and object 32 are taken first, then its cells are read,
    /// so a frame is read by the manifest that it brings. Every path that feeds a decoded row
    /// comes here. A look's row has no capture at hand: a held manifest then gives every cell
    /// unknown, at the time the look got the row (not after the checks that follow the look).
    fn fed_row(&mut self, from: RowFrom<'_>, row: Option<Row>, now: f64) -> Vec<Event> {
        let grid = row
            .as_ref()
            .filter(|r| r.frame.is_some())
            .and_then(|r| r.grid);
        let events = self.watcher.feed_row(row, now);
        for event in &events {
            self.take_manifest(event);
        }
        match (from, grid) {
            (RowFrom::Frame(bmp), Some(grid)) => self.aura_area(bmp, grid, now),
            (RowFrom::Look(at), Some(_)) => {
                if let Some(manifest) = &self.auras {
                    (self.world.auras)(auras::without_frame(manifest, at));
                }
            }
            _ => {}
        }
        events
    }

    /// The trade area under a row that decoded, in a stream of the game's window
    /// (docs/plans/414-T2.md, steps 1 to 4): its frame into the state, which is handed on; and
    /// the band it needs, when the stream's is smaller.
    fn trade_area(&mut self, bmp: &Bitmap, (_, top, side): (f64, i64, f64)) -> Result<(), Halt> {
        let Some((rect, width)) = self.view else {
            return Ok(());
        };
        // a width below 0 (never seen) reads as 0: no frame, as a huge width gave none
        let pixels = usize::try_from(width).unwrap_or(0);
        // x 0 of the window is the capture's -left; a refused frame is dropped whole. The area's
        // squares are whole pixels; the row's are measured
        let mut read =
            trade_area::read(bmp, -rect[1] as f64, (top + 8) as f64, side.round(), pixels);
        // a scaled row (1-pixel squares scaled up, docs/STRIP.md, section 1, step 3): its area
        // too, where the old read found none (it reads only a capture from the window's top-left)
        let ratio = scaled_ratio(side);
        if !matches!(read, Ok(Some(_))) && ratio > 1.0 {
            let origin = (-rect[1] as f64, -rect[2] as f64);
            read = trade_area::read_scaled(bmp, origin, top as f64, ratio, pixels);
        }
        if let Ok(Some(frame)) = read {
            let at = unix_now();
            self.trade.take(&frame, at);
            (self.world.trade)(self.trade.json(at), self.trade.scan(), self.trade.owned());
            for text in self.trade.notices() {
                self.note(&text)?;
            }
        }
        // this rectangle showed the row decoded: it joins the band of the run
        self.band = Some(self.band.map_or(rect, |b| union(b, rect)));
        let band = clamp(trade_band(rect, width, rect[2] + top, side), self.clamp);
        if band != rect {
            self.resize = Some(band);
        }
        Ok(())
    }

    /// Object 32, the aura area's manifest (docs/specs/719.md, sections 6 and 7): a new version
    /// replaces the one held, whole; a version that is not a whole manifest drops it, as does
    /// a whole new version that does not unpack (`bad-object`). A state of another session (a
    /// UI load) drops it too. With none held, `/state` has no `auras` until a whole manifest
    /// comes.
    fn take_manifest(&mut self, event: &Value) {
        if event["kind"] == "state" && event["session"] != self.aura_session {
            self.aura_session = event["session"].clone();
            self.drop_manifest();
        }
        if event["id"] != 32 {
            return;
        }
        if event["kind"] == "object" {
            match event["text"].as_str().and_then(Manifest::parse) {
                Some(manifest) => self.auras = Some(manifest),
                None => self.drop_manifest(),
            }
        } else if event["kind"] == "bad-object" {
            self.drop_manifest();
        }
    }

    /// No manifest held: `/state` loses its `auras`.
    fn drop_manifest(&mut self) {
        if self.auras.take().is_some() {
            (self.world.auras)(Value::Null);
        }
    }

    /// The aura area under a row that decoded, while a manifest is held (docs/specs/719.md,
    /// section 7): its cells into the state, which is handed on, at the frame's capture time. A
    /// display's stream reads no cell. The cells are a few short lines of the capture, and the
    /// finder a small crop: a frame of a search costs little more.
    fn aura_area(&mut self, bmp: &Bitmap, grid: (f64, i64, f64), now: f64) {
        if self.auras.is_none() {
            return;
        }
        let at = self.capture_at(bmp, now);
        let Some(manifest) = &self.auras else {
            return;
        };
        let cells = match self.view {
            Some((rect, width)) => auras::read(bmp, manifest, &aura_seen(rect, width, grid)),
            None => auras::unread(manifest),
        };
        (self.world.auras)(auras::block(manifest, cells, at));
    }

    /// In a stream of the game's window, the band that the aura area needs, when the stream's is
    /// smaller and the manifest fits the capture (a manifest that does not fit gives no
    /// height). It grows from x 0 to the window's width, down to the area's bottom; it never
    /// shrinks, as the trade area's (whose band may be asked already).
    fn aura_band(&mut self, grid: (f64, i64, f64)) {
        let (Some(manifest), Some((rect, width))) = (&self.auras, self.view) else {
            return;
        };
        if !auras::fits(manifest, &aura_seen(rect, width, grid)) {
            return;
        }
        let area = [rect[0], 0, 0, width, auras::band_bottom(manifest, grid.2)];
        let band = clamp(union(self.resize.unwrap_or(rect), area), self.clamp);
        if band != rect {
            self.resize = Some(band);
        }
    }

    /// A frame's capture time in Unix seconds: its `frame_time` (its sample's display time, else
    /// the time it was received, `now`), moved back from the time now by its age.
    fn capture_at(&mut self, bmp: &Bitmap, now: f64) -> f64 {
        let taken = self.started + self.frame_time(bmp, now);
        self.received_at(taken)
    }

    /// A time on the reader's clock (`now`) in Unix seconds, moved back from the time now by its
    /// age.
    fn received_at(&mut self, at: f64) -> f64 {
        let age = (self.now() - at).max(0.0);
        (self.world.unix)() - age
    }

    /// The events of time alone, without `relocate`.
    fn idle_only(&mut self, now: f64) -> Vec<Event> {
        no_relocate(self.watcher.idle(now))
    }

    /// A note for the record, from a look or the fall-back: the row and the time now. `act` also
    /// gets the Unix clock, for a row's Unix time at its receipt (`look_for_row`).
    fn noting<T>(&mut self, act: impl FnOnce(&mut World, Note, Clock) -> T) -> Result<T, Halt> {
        let mut wrote = Ok(());
        let record = &mut self.record;
        let world = &mut *self.world;
        let mut now = std::mem::replace(&mut world.now, Box::new(|| 0.0));
        let mut unix = std::mem::replace(&mut world.unix, Box::new(|| 0.0));
        let done = act(
            world,
            &mut |row| {
                if let Some(record) = record.as_mut()
                    && wrote.is_ok()
                {
                    wrote = record.note(row, now());
                }
            },
            &mut *unix,
        );
        world.now = now;
        world.unix = unix;
        self.recorded(wrote)?;
        Ok(done)
    }

    /// The slow fall-back, only while there is no capture tool at all (no stream can run). It tries the tool again
    /// TOOL_AGAIN s after the end of the last try, and returns it once it is there.
    fn by_screencapture(&mut self, why: &str) -> Result<PathBuf, Halt> {
        self.note(&format!(
            "no capture tool ({why}): one screencapture a frame, which is slow"
        ))?;
        self.no_stream = true;
        self.watcher.hint = None;
        let mut first = true;
        let mut tried = self.now();
        loop {
            if !first {
                (self.world.sleep)(0.2)?;
            }
            first = false;
            // before the game check: a build can take minutes
            if self.now() - tried >= TOOL_AGAIN {
                match (self.world.capture_tool)(self.args.capture.as_deref()) {
                    Ok(tool) => {
                        self.note("the capture tool is there now: the stream again")?;
                        self.no_stream = false;
                        self.watcher.hint = None; // a place on a display's image
                        return Ok(tool);
                    }
                    Err(_) if interrupted() => return Err(Halt::Stop),
                    // each try could leave one more (World::reader_left)
                    Err(why) if (self.world.reader_left)() => return Err(Halt::Fatal(why)),
                    Err(_) => tried = self.now(), // the reason was said at the start
                }
            }
            if self.waited_for_game()? {
                continue;
            }
            let frame = match self.noting(|world, note, _| (world.screencapture)(note))? {
                Ok(frame) => frame,
                // a turn that did not end within its limit: said, and counted as no image
                Err(Halt::Failed(why)) if (self.world.reader_left)() => {
                    return Err(Halt::Fatal(why));
                }
                Err(Halt::Failed(why)) => {
                    self.note(&why)?;
                    None
                }
                Err(halt) => return Err(halt),
            };
            let now = self.now();
            let events = self.feed(frame.as_ref(), now)?;
            if frame.is_none() || !self.watcher.shown {
                self.no_row("no row on any display", events, now)?;
            } else {
                self.waiting.0 = None;
                self.handle(events)?;
            }
        }
    }

    /// The rectangle of the next stream, its window's width (None for a display) and whether its
    /// tool gets `--shots` (#409): a remembered place, else a search. None when there is no
    /// stream now (no row found, or the game ended or is another process meanwhile: review of
    /// #666): the loop starts again.
    fn place_of_stream(
        &mut self,
        tool: &Path,
        place: &mut Option<[i64; 5]>,
        recalled: &mut bool,
        seen_window: &mut Option<(Found, Option<u32>)>,
    ) -> Result<Option<NextStream>, Halt> {
        // the window's width as a search gave it (none for a remembered place)
        let mut searched = None;
        let rectangle = match place.take() {
            Some(mut rectangle) => {
                *recalled = true;
                // a place kept before the lanes for a row of 1-pixel squares is 3 lines high (the
                // only height that changed): that row may have 4 lanes, so 6 lines (review of #299)
                if rectangle[4] == 3 {
                    rectangle[4] = 6;
                }
                whole_points(rectangle)
            }
            None => {
                *recalled = false;
                // with the game's process that the place is of: a look's from a display, or this
                // search's (review of #666)
                let (found, of) = match seen_window.take() {
                    Some((found, of)) => (Ok(found), of),
                    None => {
                        let of = self.game;
                        (
                            self.noting(|world, note, _| (world.locate)(tool, note))??,
                            of,
                        )
                    }
                };
                let (display, width, (x0, top, side)) = match found {
                    Ok(found) => found,
                    Err(why) => {
                        let now = self.now();
                        let events = self.watcher.idle(now);
                        self.no_row(&why, events, now)?;
                        (self.world.sleep)(2.0)?;
                        return Ok(None);
                    }
                };
                // the game may have ended during the search: no stream then (review of #349)
                if self.waited_for_game()? {
                    return Ok(None);
                }
                // a place of another game process starts no stream: the new process's window
                // is listed and looked at first (#651, review of #666)
                if self.game != of {
                    return Ok(None);
                }
                self.waiting.0 = None;
                // the game's window was looked at first and showed no row: say where it is
                // read from instead (review of #316)
                if display != crate::capture::GAME_WINDOW_INDEX && self.args.window() {
                    self.note(&format!(
                        "the row is read from display {display}, not from the game's window"
                    ))?;
                }
                let rectangle = row_place(display, width, (x0, top, side));
                // the game's window: the trade area's band from the start (docs/plans/414-T2.md,
                // step 4), and the window's width as the tool gave it (step 1)
                let rectangle = match display == crate::capture::GAME_WINDOW_INDEX {
                    true => {
                        searched = Some(width);
                        trade_band(rectangle, width, top, side)
                    }
                    false => rectangle,
                };
                // a window's place is kept below, with the band of the run
                if searched.is_none()
                    && let Some(path) = &self.args.remember
                    && !self.kept_for_game(path, rectangle)?
                {
                    return Ok(None);
                }
                rectangle
            }
        };
        let window = rectangle[0] == crate::capture::GAME_WINDOW_INDEX;
        // #409, section 2: with the capability on, a window's tool gets --shots; the window's
        // size from the list comes first, for the band's reset and its clamp
        let shots = window && self.world.frames.capability();
        let size = match shots {
            true => {
                let game = self.game;
                let size = self.window_size(tool)?;
                // the list may take seconds: no stream for a game that ended meanwhile (#348),
                // and none of this place for a new process (review of #666)
                if self.no_game().is_some() {
                    // given back with the process of its listing; a remembered place keeps its
                    // own tag (review of #667)
                    *place = Some(rectangle);
                    if !*recalled {
                        self.place_of = game;
                    }
                    return Ok(None);
                }
                if self.game != game {
                    return Ok(None);
                }
                if size.is_some() && size != self.started_size {
                    self.band = None; // a window of another size: the search's band
                    self.started_size = size;
                }
                size
            }
            false => None,
        };
        self.clamp = size;
        // the band of this game process never shrinks, a new search included (step 4): the largest
        // window rectangle that showed the row decoded (a crop that never did is not kept)
        let rectangle = match (window, self.band) {
            (true, Some(band)) => union(rectangle, band),
            _ => rectangle,
        };
        let rectangle = clamp(rectangle, size);
        if window
            && searched.is_some()
            && let Some(path) = &self.args.remember
            && !self.kept_for_game(path, rectangle)?
        {
            return Ok(None);
        }
        self.watcher.hint = None; // the place is given in the new rectangle's own pixels
        let [_, left, _, width, _] = rectangle;
        // the window's width now: the search's answer, else the tool's (the window may have
        // changed size since a remembered place was kept), else the rectangle's right edge
        let source = match (window, searched) {
            (true, Some(w)) => Some(w),
            (true, None) => {
                let listed = match shots {
                    true => size, // listed above
                    false => {
                        let game = self.game;
                        let listed = self.window_size(tool)?;
                        // the list may take seconds: no stream for a game that ended
                        // meanwhile (#348), and none of this place for a new process (review
                        // of #666)
                        if self.no_game().is_some() {
                            // as above (review of #667)
                            *place = Some(rectangle);
                            if !*recalled {
                                self.place_of = game;
                            }
                            return Ok(None);
                        }
                        if self.game != game {
                            return Ok(None);
                        }
                        listed
                    }
                }
                .map(|(w, _)| w);
                if listed.is_none() {
                    self.note(
                        "the game's window was not listed: its trade area is read with the \
                         place's right edge as the window's width until the next stream",
                    )?;
                }
                Some(listed.unwrap_or(left + width))
            }
            (false, _) => None,
        };
        Ok(Some((rectangle, source, shots)))
    }

    /// The next stream of a find run (#651): the game's window, whole, with `--shots` (its frames
    /// find the row, and a `band` line narrows it in place), once a look at the listed window sees
    /// the row. A stream started while the game loads ends with macOS's error (both Macs, 8 to 9
    /// Dec 2026), and the addon draws its row only once the game's UI is up: the row is the only
    /// sign of the load's end. So the looks come back to back while they see no row, each after a
    /// listing and a game check: a look that gave a frame with no row (a miss) is paced by its
    /// frame, and the next look starts at once. A look that gave no frame (a failure: a capture
    /// error, Ctrl-C, no frame in its wait) is followed by a pause of STREAM_PAUSES[0], kept
    /// fixed: a capture that fails at once would loop the looks as fast as processes start (the
    /// lead, review of #665). HYPOTHESIS, not proved: a stream started after the row is seen is
    /// not interrupted (the live check: docs/plans/651.md). A listing or a look of another game
    /// process than the one before it starts nothing: the new process's window is listed
    /// (review of #665). The one stream with no look before it is the first after a silence
    /// (`silent`): this process showed the row seconds ago. With no listing, after UNLISTED_WAIT, the search (`place_of_stream`),
    /// the displays too. None when there is no stream now: a window not listed yet (the listing
    /// asked again at the next game check, after a pause of GAME_PAUSE, as the game check's), or
    /// no game.
    fn find_place(
        &mut self,
        tool: &Path,
        place: &mut Option<[i64; 5]>,
        recalled: &mut bool,
        seen_window: &mut Option<(Found, Option<u32>)>,
    ) -> Result<Option<NextStream>, Halt> {
        let ((width, height), no_look) = loop {
            let game = self.game;
            let before = self.now();
            let listed = self.list_window(tool)?;
            let no_look = std::mem::take(&mut self.silent);
            let took = self.now() - before;
            if self.start.decided.is_none() {
                self.start.lists += 1;
                self.start.unlisted_n += usize::from(listed.is_err());
                timed(&mut self.start.list_time, took);
            }
            // the list may take seconds: no look and no stream for a game that ended meanwhile
            // (#348), and a new process's window is listed again
            if self.no_game().is_some() {
                return Ok(None);
            }
            if self.game != game {
                continue;
            }
            let now = self.now();
            let size = match listed {
                Ok(size) => size,
                Err(why) => {
                    let since = *self.start.unlisted.get_or_insert(now);
                    if now - since >= UNLISTED_WAIT {
                        return self.place_of_stream(tool, place, recalled, seen_window);
                    }
                    let why = match why {
                        Some(why) => format!("the game's window is not listed yet ({why})"),
                        None => "the game's window is not listed yet".to_string(),
                    };
                    let events = self.idle_only(now);
                    self.no_row(&why, events, now)?;
                    (self.world.sleep)(GAME_PAUSE)?;
                    return Ok(None);
                }
            };
            self.start.unlisted = None;
            if self.start.listed.is_none() {
                self.start.listed = Some(now - self.started);
            }
            // after a silence (`silent`, #810): when the capture service is slow, each start
            // costs seconds, a look's as a stream's. The stream's first frame is the look
            if no_look {
                break (size, no_look);
            }
            let (looked, seen) = self.look_for_row(tool, size)?;
            // the look may take seconds: no stream for a game that ended meanwhile (#348), and
            // none from a look of the last game process (review of #665)
            if self.no_game().is_some() {
                return Ok(None);
            }
            if self.game != game {
                continue;
            }
            if looked != Looked::NoFrame {
                self.service.looks = 0;
            }
            if looked == Looked::Row {
                self.waiting.0 = None; // found: the next loss is said at once
                // the look's row, when its frame decoded, is the state at once: the stream's
                // start, its first frame and the row's band take seconds (the mini, 9 Dec 2026)
                if let Some(got) = seen.filter(|g| g.row.frame.is_some()) {
                    let now = self.now();
                    let events = self.fed_row(RowFrom::Look(got.at), Some(got.row), now);
                    self.handle(no_relocate(events))?;
                    // telling the state can wait (the output, the slot file's lock): no stream
                    // for a game that ended meanwhile (#348, #438; review of #669)
                    if self.no_game().is_some() {
                        return Ok(None);
                    }
                    if self.game != game {
                        continue;
                    }
                }
                break (size, false);
            }
            let now = self.now();
            let events = self.idle_only(now);
            let why = match looked {
                Looked::NoFrame => NO_FRAME_YET,
                _ => NO_ROW_YET,
            };
            self.no_row(why, events, now)?;
            if looked == Looked::NoFrame {
                let why = "a look at the game's window gave no frame";
                self.service.looks += 1;
                self.service.failed(why, now);
                self.service_failed(why)?;
                (self.world.sleep)(STREAM_PAUSES[0] as f64)?;
            }
        };
        let listed = Some((width, height));
        if listed != self.started_size {
            if let Some((w, h)) = self.started_size {
                self.note(&format!(
                    "the game's window is {width} x {height} now, not {w} x {h} as listed before"
                ))?;
            }
            self.band = None; // a window of another size: the band found in it
            self.started_size = listed;
        }
        self.clamp = listed;
        let whole = [GAME_WINDOW_INDEX, 0, 0, width, height];
        self.seek = Some(Seek {
            size: (width, height),
            shown: whole,
            asked: None,
            finding: true,
            refused: None,
            // a stream with no look before it: its first frame with no row goes back to the looks
            no_row: no_look.then_some(f64::NEG_INFINITY),
        });
        Ok(Some((whole, Some(width), true)))
    }

    /// One look at the game's window, listed at `size` just before (#651): what it gave. The look
    /// is counted for the start's looks note, a failed one apart. The look that sees the row
    /// gives the start note's strip time and seq: the reader's clock when the look ends, and the
    /// seq of its frame (the first of this start, unless a stream showed the strip before). The
    /// row comes as a `Got`, with the clock read at its receipt.
    fn look_for_row(
        &mut self,
        tool: &Path,
        size: (i64, i64),
    ) -> Result<(Looked, Option<Got>), Halt> {
        let counted = self.start.decided.is_none();
        self.start.all_looks += 1;
        // the top 64 lines, and the whole window at each WHOLE_WINDOW_EVERY-th look
        let whole = self.start.all_looks.is_multiple_of(WHOLE_WINDOW_EVERY);
        let before = self.now();
        let (mut seen, mut framed) = (None, false);
        let found = self.noting(|world, note, clock| {
            (world.window_look)(tool, Some(size), whole, &mut |row: Option<&Row>| {
                // the Unix clock first, at the row's receipt: before its note (a record's write)
                let at = clock();
                framed = true; // `note` gets each frame of the look
                if let Some(row) = row.filter(|r| r.grid.is_some()) {
                    seen = Some(Got {
                        row: row.clone(),
                        at,
                    });
                }
                note(row);
            })
        })??;
        let took = self.now() - before;
        if counted {
            self.start.looks += 1;
            timed(&mut self.start.look_time, took);
        }
        match (found, framed) {
            (Some(_), _) => {}
            (None, true) => return Ok((Looked::NoRow, None)),
            (None, false) => {
                self.start.failed += usize::from(counted);
                return Ok((Looked::NoFrame, None));
            }
        }
        if !self.start.said && self.start.strip.is_none() {
            let at = self.now() - self.started;
            let seq = seen
                .as_ref()
                .and_then(|g| g.row.frame.as_ref())
                .map(|f| f.seq);
            self.start.strip = Some((at, seq));
        }
        Ok((Looked::Row, seen))
    }

    /// The game's window listed by the looks' loop: its size, or why it is not listed (None: no
    /// window in the list). A failed listing is a window not listed, but a listing that left a
    /// pipe's reader thread ends the watch, as a capture does (review of #665).
    fn list_window(&mut self, tool: &Path) -> Result<Listing, Halt> {
        match (self.world.window_size)(tool) {
            Ok(Some(size)) => Ok(Ok(size)),
            Ok(None) => Ok(Err(None)),
            Err(Halt::Failed(why)) if !(self.world.reader_left)() => Ok(Err(Some(why))),
            Err(e) => Err(e),
        }
    }

    /// The game's window size, or None when it is not listed (`list_window`).
    fn window_size(&mut self, tool: &Path) -> Result<Option<(i64, i64)>, Halt> {
        Ok(self.list_window(tool)?.ok())
    }

    /// A tool's `band: on|refused <x> <y> <w> <h> ...` for the band asked (#651); another band's
    /// is ignored. A refused band is kept: a refused row's band ends the stream at the next frame
    /// (`seek_step`); a refused larger band is not asked again on this stream.
    fn band_answer(&mut self, answer: &str) {
        let mut words = answer.split(' ');
        let on = words.next() == Some("on");
        let numbers: Vec<i64> = words.take(4).filter_map(|w| w.parse().ok()).collect();
        let Some(seek) = self.seek.as_mut() else {
            return;
        };
        let Some(asked) = seek.asked.filter(|a| a.rect[1..] == numbers[..]) else {
            return;
        };
        if on {
            seek.asked = Some(Asked { on: true, ..asked });
            return;
        }
        seek.refused = Some(asked.rect);
        seek.asked = None;
    }

    /// A frame of the window's own stream (#651).
    fn seek_frame(&mut self, stream: &mut Frames, bmp: Bitmap, now: f64) -> Result<Seen, Halt> {
        let Some(mut seek) = self.seek.take() else {
            return Ok(Seen::Read(bmp));
        };
        let seen = self.seek_step(&mut seek, stream, bmp, now);
        self.seek = Some(seek);
        seen
    }

    /// The band `rect` in use from this frame on (#651); the row's band ends the find, and only it
    /// ends a run of failed starts (a tool's first frame does not).
    fn show(&mut self, seek: &mut Seek, rect: [i64; 5], band: Band) {
        seek.shown = rect;
        let row = band == Band::Row;
        seek.finding &= !row;
        if row {
            self.tries = 0;
        }
        self.watcher.hint = None; // the place is given in the band's own pixels
        if !seek.finding {
            self.view = Some((rect, seek.size.0));
        }
    }

    /// A frame of the window's own stream (#651). An asked band is in use from its first frame of
    /// its size after its `band: on`; until then a frame of that size is not read. A frame of the
    /// band in use is read as before once the row's band is in use; before that it is a frame of
    /// the whole window, read for the row only: a row found asks the row's band (the rectangle of
    /// the search's stream). Each frame gets one line in `strip.jsonl`: here when it is not read,
    /// else where it is fed.
    fn seek_step(
        &mut self,
        seek: &mut Seek,
        stream: &mut Frames,
        bmp: Bitmap,
        now: f64,
    ) -> Result<Seen, Halt> {
        let size = [bmp.width as i64, bmp.height as i64];
        if let Some(asked) = seek.asked.filter(|a| a.on && a.rect[3..] == size) {
            seek.asked = None;
            self.show(seek, asked.rect, asked.band);
        }
        if seek.shown[3..] != size {
            self.join(&bmp, None); // not read: a band not answered yet, or a window resized
            return Ok(match seek.asked {
                Some(_) => Seen::Taken,
                None => Seen::Left,
            });
        }
        if !seek.finding {
            return Ok(Seen::Read(bmp));
        }
        let row = find_row(&bmp);
        let grid = row.as_ref().and_then(|r| r.grid);
        if grid.is_some() && self.start.strip.is_none() {
            let seq = row.as_ref().and_then(|r| r.frame.as_ref()).map(|f| f.seq);
            self.start.strip = Some((self.frame_time(&bmp, now), seq));
        }
        // the row's band, when no band is asked or refused (one switch at a time): the row in
        // the window, which the frame shows whole; the trade area's band from the start, never
        // smaller in a run (docs/plans/414-T2.md)
        let band = grid
            .filter(|_| seek.asked.is_none() && seek.refused.is_none())
            .map(|(x0, top, side)| {
                let width = seek.size.0;
                let place = row_place(GAME_WINDOW_INDEX, width, (x0, top, side));
                let band = trade_band(place, width, top, side);
                clamp(self.band.map_or(band, |b| union(band, b)), Some(seek.size))
            });
        if let Some(whole) = band.filter(|&b| b == seek.shown) {
            self.show(seek, whole, Band::Row); // the whole window is the row's band: no switch
            return Ok(Seen::Read(bmp)); // its line is written where it is fed
        }
        if let Some(record) = &mut self.record {
            let done = record.note(row.as_ref(), now);
            self.recorded(done)?;
        }
        self.join(&bmp, row.as_ref());
        // a frame of the whole window whose row decoded is fed: the state stays fresh while the
        // row's band is asked and switched, and gives the first state when the look's did not
        if row.as_ref().is_some_and(|r| r.frame.is_some()) {
            let events = self.fed_row(RowFrom::Frame(&bmp), row, now);
            self.fed()?;
            self.handle(no_relocate(events))?;
        }
        if let Some(band) = band
            && stream.control(&band_line(band))
        {
            seek.asked = Some(Asked {
                rect: band,
                on: false,
                band: Band::Row,
            });
        }
        if grid.is_some() || seek.asked.is_some() {
            seek.no_row = None;
            return Ok(Seen::Taken);
        }
        // the frames go on with no row: the stream is left, and the window is listed again once it is closed (it may
        // have grown since its listing). Never a listing beside the stream: when that second capture tool ends, macOS
        // ends the stream too (the Studio, 1 Jan 2027: each of 3 breaks came 50 to 70 ms after one)
        let since = *seek.no_row.get_or_insert(now);
        Ok(match now - since >= NO_ROW_STAYS {
            true => Seen::Left,
            false => Seen::Taken,
        })
    }

    /// A refused row's band on the window's own stream: a band outside the window as listed, so
    /// a failed start at once; the next start lists the window again (#651).
    fn refused_row(&self) -> Option<String> {
        let seek = self.seek.as_ref().filter(|s| s.finding)?;
        let refused = seek.refused?;
        Some(format!(
            "the capture tool refused the {}; {LISTED_AGAIN}",
            band_line(refused)
        ))
    }

    /// A frame left unread when its stream is left: its line in `strip.jsonl` (#651).
    fn unread(&self, frame: Option<&Bitmap>) {
        if let Some(bmp) = frame.filter(|b| !b.is_layout()) {
            self.join(bmp, None);
        }
    }

    /// The trade area's larger band on the window's own stream, by a `band` line (#651): one switch
    /// at a time, and a band that the tool refused is not asked again on this stream.
    fn widen(&mut self, stream: &mut Frames, band: [i64; 5]) {
        let Some(seek) = self.seek.as_mut() else {
            return;
        };
        if seek.finding || seek.asked.is_some() || seek.refused == Some(band) || band == seek.shown
        {
            return;
        }
        if stream.control(&band_line(band)) {
            seek.asked = Some(Asked {
                rect: band,
                on: false,
                band: Band::Larger,
            });
        }
    }

    /// The streams, one after the other, until one fails: Err(Halt::Failed) is why.
    fn streams(
        &mut self,
        tool: &Path,
        place: &mut Option<[i64; 5]>,
        recalled: &mut bool,
    ) -> Result<Infallible, Halt> {
        // the game's window, seen with the row by a look again from a display (#395), with the
        // game's process of that look (review of #666)
        let mut seen_window = None;
        // the band-only tool after a refused --shots: the rectangle and the source that the
        // refused tool had, as they were (#409, section 2; review of #618, round 2), with the
        // game's process it was prepared for
        let mut band_only: Option<([i64; 5], Option<i64>, Option<u32>)> = None;
        loop {
            // no picture with no game: a remembered place waits too (#348); in a find run, each
            // game start lists the window first, so a display's place of the last game is
            // dropped (#651: the 60 s rule holds)
            if self.waited_for_game()? {
                if self.find {
                    (*place, seen_window) = (None, None);
                }
                continue;
            }
            // a place that the last game process left (a display's after its look, a band, a
            // relist's) starts no stream of a new one: its own listing or search comes first
            // (review of #667)
            if self.place_of.is_some_and(|of| Some(of) != self.game) {
                (*place, self.place_of) = (None, None);
            }
            // a band-only tool prepared for another game process is dropped, with its bands: the
            // new process's stream comes after its own look or search (review of #662 and #665)
            let prepared = match band_only.take() {
                Some((rectangle, source, game)) if game == self.game => Some((rectangle, source)),
                Some(_) => {
                    self.seek = None;
                    None
                }
                None => None,
            };
            let (rectangle, source, shots) = match prepared {
                Some((rectangle, source)) => (rectangle, source, false),
                None => {
                    // a find run: the window's own stream, unless a display is streamed again
                    // or a look found the row in the window (#651)
                    let next = match self.find && place.is_none() && seen_window.is_none() {
                        true => self.find_place(tool, place, recalled, &mut seen_window)?,
                        false => self.place_of_stream(tool, place, recalled, &mut seen_window)?,
                    };
                    let Some(found) = next else {
                        continue;
                    };
                    found
                }
            };
            // the game's process of the look, search or listing that gave this stream, checked
            // just before (review of #666)
            let game = self.game;
            self.watcher.hint = None; // the place is given in the new rectangle's own pixels
            let [display, left, upper, width, lines] = rectangle;
            let shows = match display == crate::capture::GAME_WINDOW_INDEX {
                true => Shows::Window,
                false => Shows::Display,
            };
            let numbers = [display, left, upper, width, lines, self.args.fps];
            let mut command = self.args.colour.stream(tool, &numbers);
            if shots && let Some(at) = command.iter().position(|w| w == "--window") {
                command.insert(at + 2, "--shots".into()); // after `--window Wow`
            }
            let command = capture::of_process(command, game); // `--window Wow --pid N [--shots]`
            let mut stream = (self.world.stream)(&command, 0.5);
            self.tool = Tool {
                shots,
                game,
                ..Tool::default()
            };
            self.view = source.map(|w| (rectangle, w));
            // a display reads no trade area: the block says why at once, as no frame will (#475)
            if self
                .trade
                .set_why(source.is_none().then_some(TRADE_ON_DISPLAY))
            {
                let at = unix_now();
                (self.world.trade)(self.trade.json(at), self.trade.scan(), self.trade.owned());
            }
            self.resize = None;
            let read = self.read_stream(&mut stream, shows);
            self.view = None;
            let seek = self.seek.take();
            // left for its silence, not for a row that is gone while the frames come, nor for
            // another game process
            let now = self.now();
            self.silent = matches!(read, Ok(Left::Search))
                && seek.as_ref().is_some_and(|s| !s.finding)
                && self.game == game
                && self.service.frame.is_some_and(|at| now - at >= SILENT);
            let seeking = match seek {
                Some(_) => StreamOf::WindowOwn,
                None => StreamOf::Other,
            };
            // the look at the window is said before the display's stream is closed (review of #396)
            if matches!(read, Ok(Left::Look)) {
                let now = self.now();
                let events = self.watcher.idle(now);
                self.no_row(LOOKING_AGAIN, events, now)?;
                self.waiting.0 = None; // said again at the next look
            }
            // a planned restart ends the saving first (#409, section 4); a Ctrl-C in its wait
            // comes back after the close, which every path takes
            let off = match read.is_ok() && self.tool.shots {
                true => self.shots_off(&mut stream, seeking),
                false => Ok(()),
            };
            // Left for a new search, at the limit or at Ctrl-C: the capture is stopped. When it
            // had failed by itself, that is a failure of the stream too, with its reason.
            let (closed, reap, left) = self.close_tool(stream);
            let shots = self.tool.shots;
            off?;
            // no new tool until the old `--shots` tool is reaped (#409): the order ends, and the
            // strip waits, with a try each second. A band-only tool is left as before #409.
            if self.tool.shots
                && let Some(mut reap) = reap
            {
                self.world.frames.end_now(OLD_TOOL);
                loop {
                    (self.world.sleep)(1.0)?;
                    if reap() {
                        break;
                    }
                }
            }
            self.world.frames.saving_off();
            self.tool = Tool::default(); // the frames and stderr of a closed tool are not read
            // the stderr that a `--shots` tool left at its end: each other line a note (#651)
            if shots {
                let other = |l: &&String| !l.starts_with("band: ") && !l.starts_with("shots: ");
                for line in left.iter().filter(other) {
                    self.tool_line(line, seeking)?;
                }
            }
            // only a failed start of the window's own stream goes back to the looks with no pause
            // (#651); a stream of the search or of a display pauses (review of #659)
            self.own_failed = seeking == StreamOf::WindowOwn
                && (matches!(read, Err(Halt::Failed(_))) || matches!(closed, Err(Halt::Failed(_))));
            match (read, closed) {
                (Err(Halt::Failed(why)), Err(Halt::Failed(capture))) => {
                    return Err(Halt::Failed(format!("{why}; {capture}")));
                }
                (Err(halt), _) | (Ok(_), Err(halt)) => return Err(halt),
                (Ok(Left::Search), Ok(())) => {}
                // the tool refused --shots: band-only on the same source and rectangle first, as
                // they are (no new list, no new rounding); a failure of that stream searches, as
                // before (#409, section 2)
                // (review of #666: tagged with the process the refused stream was started for)
                (Ok(Left::BandOnly), Ok(())) => {
                    band_only = Some((rectangle, source, game));
                    continue;
                }
                // 3 s of layout records only: a new search, with the band reset (#409, section 3)
                (Ok(Left::Layout), Ok(())) => self.band = None,
                // the trade area's band: the window again on the larger rectangle, kept, through
                // the loop's start, which checks the game first (step 4)
                (Ok(Left::Resize(band)), Ok(())) => {
                    if let Some(path) = &self.args.remember {
                        self.keep(path, band)?;
                    }
                    (*place, self.place_of) = (Some(band), game);
                    continue;
                }
                // a display read while the window comes first, for WINDOW_AGAIN s: one look at the
                // window; the row there is streamed, else the same display again, with no search
                (Ok(Left::Look), Ok(())) => {
                    // no picture with no game (#348): the loop's start waits for it, on this display
                    if self.no_game().is_some() {
                        (*place, self.place_of) = (Some(rectangle), game);
                        continue;
                    }
                    // counted until the window gives a frame: a window found whose stream then
                    // fails waits longer too (review of #477)
                    self.window_fails = self.window_fails.saturating_add(1);
                    match self
                        .noting(|world, note, _| (world.window_look)(tool, None, true, note))??
                    {
                        // the process checked just before the look (review of #666)
                        Some(found) => seen_window = Some((found, self.game)),
                        None => (*place, self.place_of) = (Some(rectangle), game),
                    }
                    continue;
                }
            }
            // a row that is gone is not searched for in a tight loop; a find run goes back to the
            // looks at the window at once (#651): each look's captures bound that loop
            if !self.find {
                (self.world.sleep)(0.2)?;
            }
        }
    }

    /// Follows one stream until it ends or asks for a new search (Left::Search, Left::Layout), or
    /// for one look at the game's window (Left::Look: a display read for WINDOW_AGAIN s while the
    /// window comes first), or for a larger band (Left::Resize), or fails. `shows`: the game's
    /// window or a display.
    fn read_stream(&mut self, stream: &mut Frames, shows: Shows) -> Result<Left, Halt> {
        let window = shows == Shows::Window;
        let (began, mut answered) = (self.now(), false);
        let mut checked = began;
        // #409, section 3: the last strip frame's time, and whether layout records came since
        let (mut strip_at, mut layouts) = (began, false);
        let mut first = None; // this stream's first frame: its `display_ns`, and when it was read
        while let Some(item) = stream.next() {
            let mut frame = match item {
                // the window's own stream: a whole window that is no longer inside the window (it
                // shrank since its listing) is a failed start; the next one lists it again (#651)
                Err(Halt::Failed(why))
                    if !answered
                        && self.seek.is_some()
                        && stream.exit_code() == Some(1)
                        && why.contains(BAND_OUTSIDE) =>
                {
                    return Err(Halt::Failed(why));
                }
                // a tool that refuses --shots before its first frame: band-only for the rest of
                // the run, the reason kept (#409, section 2)
                Err(Halt::Failed(why))
                    if !answered
                        && self.tool.shots
                        && stream.exit_code() == Some(1)
                        && (why.contains("usage:") || why.contains(BAND_OUTSIDE)) =>
                {
                    self.world.frames.off(&why);
                    if self.seek.is_some() {
                        // the window's own stream needs --shots: the search by one-frame looks,
                        // for the rest of the run (#651)
                        self.find = false;
                        self.note(&format!(
                            "the capture tool refused --shots: the row is searched by one-frame \
                             looks and frames are off for this run ({why})"
                        ))?;
                        return Ok(Left::Search);
                    }
                    self.note(&format!(
                        "the capture tool refused --shots: frames are off for this run ({why})"
                    ))?;
                    return Ok(Left::BandOnly);
                }
                item => item?,
            };
            let now = self.now();
            // Before its first frame a stream's silence is a slow start, not "nothing new": under
            // load the first frame took 4.5 to 20 s (#103, #829). The limit holds for a frame that comes
            // after it too (#38), and it is checked at each receive, before anything else: an idle
            // turn and a layout record are no frame. A silent start is left alone until then: a stop
            // and a new start cost more than the wait, and a tool killed in its start leaves its
            // session running in the service (#804: 5 s here gave 78 s blind).
            if !answered {
                let wait = match self.seek {
                    Some(_) if layouts => LAYOUT_START_WAIT,
                    _ => START_WAIT,
                };
                if now - began >= wait {
                    return Err(Halt::Failed(format!("no frame in {wait} s")));
                }
            }
            // the game's process every GAME_PAUSE s: the stream is left when the game has ended
            // (#348), or is another process (review of #666)
            if now - checked >= GAME_PAUSE {
                checked = now;
                if self.game_left() {
                    // an order whose `shots: ready` is not read yet (it may be queued) ends as
                    // at that reply: the next tool gets no `shots` for it (#409, section 4, step
                    // 3; review of #667). A game end ended it already (`no_game`).
                    if let Some((order, Step::Sent)) = self.tool.asked {
                        self.world.frames.end(order, NEW_PROCESS);
                    }
                    self.unread(frame.as_ref());
                    return Ok(Left::Search); // the search that follows waits for the game
                }
            }
            // GET /band: the last strip frame as received, published below once the frame is
            // read as the strip's band (#651: a frame of the whole window never is). A frame has
            // its bytes only while GET /band asks (a layout record never): no band lock otherwise
            let mut received = None;
            if let Some(bmp) = frame.as_mut() {
                // only a strip frame with pixels opens the start: a layout record is none (#409)
                self.tool.hlc2 |= !bmp.is_layout() && bmp.head().is_some_and(|h| h.hlc2);
                received = bmp.take_received();
                // each frame of this game start with a display time can lower the anchor that
                // puts the display times on the reader's clock (`frame_time`, #651)
                if !bmp.is_layout()
                    && let Some(ns) = bmp.head().map(|h| h.display_ns).filter(|&ns| ns != 0)
                {
                    self.start.offset_seen(now, ns);
                }
            }
            // the fresh game check failed (the search waits), or the tool takes no `band` line
            if self.tool.shots && self.shots(stream)? {
                self.unread(frame.as_ref());
                return Ok(Left::Search);
            }
            // a layout record is a failed read with no frame (#409, section 3)
            if frame.as_ref().is_some_and(Bitmap::is_layout) {
                frame = None;
                layouts = true;
                if let Some(record) = &mut self.record {
                    let done = record.missed("layout", now);
                    self.recorded(done)?;
                }
                // the window's own stream before its first frame: the first frame's limit, a
                // failed start (#651)
                if now - strip_at >= LAYOUT_WAIT && (answered || self.seek.is_none()) {
                    return Ok(Left::Layout);
                }
            } else if let Some(bmp) = &frame {
                (strip_at, layouts) = (now, false);
                // the stream's age by the display's times, as a frame may have waited in the
                // queue; by the clock when a frame has none
                let ns = bmp.head().map_or(0, |h| h.display_ns);
                let (first_ns, first_at) = *first.get_or_insert((ns, now));
                let age = match first_ns != 0 && ns != 0 {
                    true => ns.saturating_sub(first_ns) as f64 / 1e9,
                    false => now - first_at,
                };
                // the capture service answers (#770), and a stall ends (#792)
                if let Some((since, error)) = self.service.answered(age, now) {
                    self.note(&format!(
                        "the capture stream answers again after {:.0} s (last error: {error})",
                        now - since
                    ))?;
                }
            }
            // the window's own stream: a frame of the find is read for the row only (#651)
            let came = frame.is_some();
            if self.seek.is_some()
                && let Some(bmp) = frame.take()
            {
                match self.seek_frame(stream, bmp, now)? {
                    Seen::Read(bmp) => frame = Some(bmp),
                    Seen::Taken => {}
                    Seen::Left => return Ok(Left::Search),
                }
            }
            // a refused row's band: a failed start at once, at this receive (#651)
            if let Some(why) = self.refused_row() {
                return Err(Halt::Failed(why));
            }
            // never a frame of the whole window, also when it is the row's band (#651)
            let whole = self.seek.as_ref().is_some_and(Seek::whole);
            if let Some(bytes) = received.filter(|_| frame.is_some() && !whole) {
                self.world.frames.set_band(bytes);
            }
            // before the first frame, and while the find runs: what is old still goes stale, and
            // a still picture (a login or loading screen) is no failure (#651); only the look
            // again waits
            let finding = self.seek.as_ref().is_some_and(|s| s.finding);
            if !came && (!answered || finding) {
                let events = self.idle_only(now);
                self.handle(events)?;
                continue;
            }
            if came {
                answered = true;
                // the next failure starts short; on the window's own stream, only the row's band
                // ends a run of failed starts (`show`, #651)
                if self.seek.is_none() {
                    self.tries = 0;
                }
                if window {
                    self.window_fails = 0; // the window answers: the next look is soon again
                }
            }
            if came && frame.is_none() {
                // a frame of the find: what is old still goes stale
                let events = self.idle_only(now);
                self.handle(events)?;
                continue;
            }
            let events = self.feed(frame.as_ref(), now)?;
            if frame.is_some() {
                self.fed()?; // D: a frame of a stream (the screenshots' fall-back has none)
            }
            if self.handle(events)? {
                // look for the row again; after layout records only, with the band reset
                return Ok(if layouts { Left::Layout } else { Left::Search });
            }
            // the band the trade area needs: the same source again, larger (step 4); on the
            // window's own stream, by a `band` line (#651)
            if let Some(band) = self.resize.take() {
                if self.seek.is_none() {
                    return Ok(Left::Resize(band));
                }
                self.widen(stream, band);
            }
            // a display read while the game's window comes first: the window is looked at again
            if !window
                && self.args.window()
                && now - began >= (10.0 * 2f64.powi(self.window_fails)).min(WINDOW_AGAIN)
            {
                return Ok(Left::Look);
            }
        }
        // a find run starts again at once: an end with no frame counts as a failure (#651)
        if self.seek.is_some() && !answered {
            return Err(Halt::Failed(
                "the stream ended before its first frame".into(),
            ));
        }
        Ok(Left::Search)
    }

    /// A `--shots` tool's replies, then the command that the order in force needs (#409,
    /// section 4). A reply for an order that the tool was not given is ignored. True when the
    /// fresh game check failed (the order ended), or when the tool takes no `band` line (#651):
    /// the stream is left. A `band:` answer goes to the window's own stream; another line is a
    /// note, so that a silent stream says why (#651).
    fn shots(&mut self, stream: &mut Frames) -> Result<bool, Halt> {
        let orders = Arc::clone(&self.world.frames);
        let mut leave = false;
        for line in stream.replies() {
            if let Some(answer) = line.strip_prefix("band: ") {
                self.band_answer(answer);
                continue;
            }
            let Some(reply) = line.strip_prefix("shots: ") else {
                let seeking = match self.seek {
                    Some(_) => StreamOf::WindowOwn,
                    None => StreamOf::Other,
                };
                leave |= self.tool_line(&line, seeking)?;
                continue;
            };
            let words: Vec<&str> = reply.split(' ').collect();
            let order = words.get(1).and_then(|w| w.parse::<u64>().ok());
            let number = |i: usize| words.get(i).and_then(|w| w.parse::<u64>().ok());
            let step = self
                .tool
                .asked
                .filter(|&(asked, _)| Some(asked) == order)
                .map(|(_, step)| step);
            match (words[0], step, order) {
                ("ready", Some(Step::Sent), Some(order)) => {
                    // a fresh game check; a failed one ends the order (no_game) and the stream,
                    // after the rest of this batch (#651: no line of it is lost), and so does a
                    // new process (review of #666), which ends the order too (#409, section 4,
                    // step 3; review of #667)
                    if self.game_left() {
                        self.tool.asked = None;
                        self.send_off(stream, order);
                        orders.end(order, NEW_PROCESS);
                        leave = true;
                        continue;
                    }
                    // the same order still in force, checked and `go` handed on under one lock:
                    // else the sync below sends `shots off`
                    if orders.go_if_current(order, || stream.control(&format!("shots go {order}")))
                    {
                        self.tool.asked = Some((order, Step::Go));
                    }
                }
                ("on", Some(Step::Go), Some(order)) => {
                    self.tool.asked = Some((order, Step::On));
                    orders.saving_on(order);
                    orders.strip(order, &json!({"tool": number(2), "on_ns": number(3)}));
                }
                ("off", _, Some(order)) if self.tool.closing == Some(order) => {
                    self.tool.closing = None;
                }
                // the tool ended the saving by itself (its cap, a failed write): not again on
                // this tool
                ("off", Some(_), Some(order)) => {
                    (self.tool.asked, self.tool.ended) = (None, Some(order));
                    orders.saving_off();
                }
                ("busy" | "refused", Some(_), Some(order)) => {
                    self.tool.asked = None;
                    orders.end(order, &line);
                }
                // the order in force only, checked under the lock that writes the reason
                ("write", Some(_), Some(order)) => orders.note_for(order, &line),
                ("ready" | "on" | "off" | "busy" | "refused" | "write", _, _) => {} // not this order's
                _ => orders.note(&line),
            }
        }
        // an off that the tool could not take goes first, and nothing else until it went
        if let Some(old) = self.tool.pending_off.take()
            && !self.send_off(stream, old)
        {
            return Ok(leave);
        }
        let current = orders.current();
        // an order that ended, or was replaced: `shots off`, pending or confirmed
        if let Some((asked, _)) = self.tool.asked
            && current.as_ref().is_none_or(|g| g.id != asked)
        {
            self.tool.asked = None;
            orders.saving_off();
            if !self.send_off(stream, asked) {
                return Ok(leave);
            }
        }
        // an order in force that the tool was not given, nor ended by itself: `shots`, after its
        // first strip frame; none at or past the order's end, and none to a tool that is left
        // (review of #667)
        if !leave
            && self.tool.asked.is_none()
            && self.tool.hlc2
            && let Some(given) = current
            && self.tool.ended != Some(given.id)
            && let Some(line) = given.shots(orders.now())
            && stream.control(&line)
        {
            self.tool.asked = Some((given.id, Step::Sent));
        }
        Ok(leave)
    }

    /// A line of a `--shots` tool's stderr that is no `band:` or `shots:` answer: a note, so that
    /// a silent stream says why (#651). On the window's own stream (`StreamOf::WindowOwn`),
    /// `control: not understood: band ...` is a tool before #651: the search by one-frame looks
    /// for the rest of the run; true then.
    fn tool_line(&mut self, line: &str, seeking: StreamOf) -> Result<bool, Halt> {
        let old =
            seeking == StreamOf::WindowOwn && line.starts_with("control: not understood: band ");
        if old {
            self.find = false;
        }
        self.note(&format!("the capture tool: {line}"))?;
        Ok(old)
    }

    /// `shots off` for `order`: true when the tool took it; else it is kept, to go first at the
    /// next turn.
    fn send_off(&mut self, stream: &mut Frames, order: u64) -> bool {
        let sent = stream.control(&format!("shots off {order}"));
        match sent {
            true => self.tool.closing = Some(order),
            false => self.tool.pending_off = Some(order),
        }
        sent
    }

    /// Closes a tool: the one close of every path (#409, section 4; review of #618, round 2). A
    /// `--shots` tool that may still save gets the end of its input first (the stream itself does
    /// so from the tool's first `shots` line, at a bad record and at a drop too), and a
    /// `shots: on` that it left for its order still gets its line in `strip.jsonl`. The lines left
    /// are given back too, for their notes (#651).
    fn close_tool(&self, mut stream: Frames) -> Closed {
        let t = &self.tool;
        if t.shots && (t.asked.is_some() || t.closing.is_some() || t.pending_off.is_some()) {
            stream.eof_first();
        }
        let (closed, reap, left) = stream.close_reaped();
        let given = [self.tool.asked.map(|(order, _)| order), self.tool.closing];
        for line in &left {
            for order in given.into_iter().flatten() {
                tool_on(&self.world.frames, order, line);
            }
        }
        (closed, reap, left)
    }

    /// Before a planned restart (#409, section 4): `shots off` for the order the tool was given,
    /// pending or confirmed (an unsent one first), then at most OFF_WAIT s for its `shots: off`.
    /// An `on` that comes meanwhile still gets its tool line. An off not confirmed stays in
    /// `closing`: the close then ends the tool's input first. Each other line of a batch, also one
    /// after the `shots: off`, is a note (`tool_line`, #651); `seeking`: which stream it is.
    fn shots_off(&mut self, stream: &mut Frames, seeking: StreamOf) -> Result<(), Halt> {
        let unsent = self.tool.pending_off.take();
        let asked = self.tool.asked.take().map(|(asked, _)| asked);
        for order in unsent.into_iter().chain(asked) {
            self.send_off(stream, order);
        }
        let Some(closing) = self.tool.closing else {
            return Ok(());
        };
        let orders = Arc::clone(&self.world.frames);
        let off = format!("shots: off {closing}");
        let end = self.now() + OFF_WAIT;
        loop {
            for line in stream.replies() {
                if line == off {
                    self.tool.closing = None;
                    continue;
                }
                tool_on(&orders, closing, &line);
                if !line.starts_with("band: ") && !line.starts_with("shots: ") {
                    self.tool_line(&line, seeking)?;
                }
            }
            if self.tool.closing.is_none() || self.now() >= end {
                return Ok(());
            }
            (self.world.sleep)(0.05)?;
        }
    }

    /// `keep`, then a game check: a write may wait (a folder made, a slow disk). False when the
    /// game ended or is another process meanwhile: no stream of this place then (review of #666).
    fn kept_for_game(&mut self, path: &Path, place: [i64; 5]) -> Result<bool, Halt> {
        let game = self.game;
        self.keep(path, place)?;
        Ok(self.no_game().is_none() && self.game == game)
    }

    fn keep(&mut self, path: &Path, place: [i64; 5]) -> Result<(), Halt> {
        let text = format!(
            "{{{}}}",
            KEYS.iter()
                .zip(place)
                .map(|(k, v)| format!("\"{k}\": {v}"))
                .collect::<Vec<_>>()
                .join(", ")
        );
        let written = match path.parent() {
            Some(folder) if !folder.as_os_str().is_empty() => fs::create_dir_all(folder),
            _ => Ok(()),
        }
        .and_then(|_| fs::write(path, text));
        if let Err(e) = written {
            self.note(&format!(
                "the row's place was not written to {}: {e}",
                path.display()
            ))?;
        }
        Ok(())
    }

    /// Streaming only (owner, 15 Nov 2026: "i always wanted streaming not capturing"). A
    /// stream that failed is tried again after a pause that grows to 30 s; meanwhile the
    /// reader says `waiting` with the reason.
    fn streaming(&mut self, tool: &Path) -> Result<Infallible, Halt> {
        // A remembered place of the source the search reads first, else none: with the game's
        // window first, a display's place (kept when the window showed no row) is not taken at the
        // start, so the start looks at the window again (seen 23 Nov 2026: the first start after
        // the install streamed the remembered display); with `--display` or in the display's
        // colour space, a window's place is not taken (review of #316).
        let window = self.args.window();
        let mut place = self
            .args
            .remember
            .as_deref()
            .and_then(recall)
            .filter(|p| (p[0] == crate::capture::GAME_WINDOW_INDEX) == window);
        if self.find {
            // a remembered place starts no stream: the window's own stream finds the row in the
            // whole window (#651); `--remember` seeds `--display` only
            place = None;
        }
        let mut recalled = false; // the stream that runs is on a remembered place
        loop {
            let failure = match self.streams(tool, &mut place, &mut recalled) {
                // a reader thread was left: no new try, so no more are (World::reader_left)
                Err(Halt::Failed(e)) if (self.world.reader_left)() => return Err(Halt::Fatal(e)),
                Err(Halt::Failed(e)) => e,
                Err(halt) => return Err(halt),
            };
            // the failure was the window's own stream's (review of #659)
            let own = std::mem::take(&mut self.own_failed);
            if recalled {
                // the remembered place may be of a display that is gone: look first
                recalled = false;
                // the displays only with --display; else the game's window first (review of #317)
                let looking = match self.args.window() {
                    true => "looking for the row again, in the game's window first",
                    false => "looking at the displays",
                };
                self.note(&format!(
                    "the remembered place gave no stream ({failure}): {looking}"
                ))?;
                continue;
            }
            let pause = STREAM_PAUSES[self.tries.min(STREAM_PAUSES.len() - 1)];
            self.tries += 1;
            let why = format!("the capture stream does not answer ({failure})");
            if self.said.as_deref() != Some(&why) {
                let again = match own {
                    // #651: the owner, 8 Dec 2026: no timed retries
                    true => "started again at once, once a look at the game's window sees the \
                             row"
                    .to_string(),
                    false => {
                        format!("tried again, after {pause} s at first, then at most each 30 s")
                    }
                };
                self.note(&format!("{why}: it is {again}"))?;
                self.said = Some(why.clone());
            }
            if self.tries >= 3 && !self.hinted {
                self.hinted = true; // once a run, also after a recovery (#113)
                self.note(
                    "the capture stream has failed 3 times in a row. If it goes on, restarting \
                     macOS's capture service may help: killall replayd (macOS starts it again \
                     at once). On 15 Nov 2026, after a restart, 5 of 6 first frames came in 1 \
                     to 2 s (before: 4 to 11 s) and 1 gave none; the cause of the slow starts \
                     is not known.",
                )?;
            }
            let now = self.now();
            let events = self.watcher.idle(now);
            self.no_row(&why, events, now)?;
            // the window's size, not the capture service
            if ![BAND_OUTSIDE, LISTED_AGAIN]
                .iter()
                .any(|w| failure.contains(w))
            {
                self.service.streams += 1;
                self.service.failed(&failure, now);
                self.service_failed(&why)?;
            }
            // the window's own stream: the looks at the window again at once, with no count and
            // no pause (#651, `find_place`); any other stream after its pause
            if !own {
                (self.world.sleep)(pause as f64)?;
            }
        }
    }

    fn run(&mut self) -> Result<Infallible, Halt> {
        // Said at once, so that a program that follows the reader has an answer while the
        // row is looked for: the look takes seconds (#80).
        let now = self.now();
        self.started = now;
        self.no_row("looking for the row", vec![], now)?;
        match (self.world.capture_tool)(self.args.capture.as_deref()) {
            Ok(tool) => self.streaming(&tool),
            // Ctrl-C while the tool was built: the end, not the fall-back
            Err(_) if interrupted() => Err(Halt::Stop),
            // the display's colour space is the stream's alone: no screenshots in its place, so a
            // record that says `display` holds only the stream's captures (review of #292)
            Err(why) if self.args.colour == Colour::Display => Err(Halt::Fatal(format!(
                "--colour display needs the capture stream, which cannot run: {why}"
            ))),
            // the build left a pipe's reader thread: no more tries (World::reader_left)
            Err(why) if (self.world.reader_left)() => Err(Halt::Fatal(why)),
            Err(why) => {
                let tool = self.by_screencapture(&why)?;
                self.streaming(&tool)
            }
        }
    }
}

/// `watch` itself. It returns when the world stops it, or with an error when the output cannot
/// be written.
pub fn follow(args: &Args, world: &mut World) -> Result<(), String> {
    if !(1..=120).contains(&args.fps) {
        return Err("--fps must be 1 to 120".into());
    }
    let find = args.window() && world.find;
    // runs until this function ends
    let _builds = args
        .fights
        .as_deref()
        .zip(args.addons.as_deref())
        .map(|(dir, addons)| crate::builds::start(dir, addons, unix_now));
    let mut reader = Reader {
        args,
        world,
        watcher: Watcher::default(), // one for the whole run: it remembers a session
        record: None,
        pulls: args
            .pulls
            .as_ref()
            .map(|_| Pulls::new(crate::install::BUILT_FROM)),
        plates: args.plates.as_ref().map(|_| Plates::new()),
        plates_said: false,
        fights: args
            .fights
            .as_deref()
            .map(|dir| Fights::start(dir, unix_now)),
        no_stream: false,
        waiting: (None, 0.0),
        said: None,
        tries: 0,
        hinted: false,
        service: Service::default(),
        view: None,
        band: None,
        resize: None,
        trade: TradeState::default(),
        auras: None,
        aura_session: Value::Null,
        sighted: vec![],
        window_fails: 0,
        tool: Tool::default(),
        started_size: None,
        clamp: None,
        find,
        seek: None,
        own_failed: false,
        silent: false,
        game: None,
        place_of: None,
        started: 0.0,
        start: Start::default(),
    };
    // the capability is fixed for the run; a tool that refuses --shots turns it off (#409)
    reader.world.frames.set_capability(match args.frames {
        true => frames::Capability::On,
        false => frames::Capability::Off,
    });
    if let Some(path) = &args.record {
        // closed with the process; written a line at a time
        match Recorder::new(path, None, args.colour) {
            Ok(record) => reader.record = Some(record),
            // the note's Err is Ctrl-C, which `run` sees too
            Err(e) => drop(reader.recorded(Err(e))),
        }
    }
    let done = reader.run();
    reader.world.frames.saving_off();
    // the pull open when the reader stops: its end was not seen
    if let Some(line) = reader.pulls.as_mut().and_then(Pulls::end) {
        reader.pull_done(&line);
    }
    reader.fights_end();
    match done {
        Err(Halt::Stop) => Ok(()),
        Err(Halt::Fatal(e) | Halt::Failed(e)) => Err(e),
    }
}

/// The Unix time now, for a pull's times (docs/PULLS.md); 0 when the clock is before 1970.
fn unix_now() -> f64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_or(0.0, |d| d.as_secs_f64())
}
