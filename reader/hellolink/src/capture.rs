//! The processes around the capture, as tools/hellolink_strip.py runs them: the capture tool
//! (tools/strip_capture.swift, built into the user's cache folder), one frame of it, a stream
//! of frames, the look at every display for the row, and the slow fall-back with macOS
//! `screencapture`. A capture process is asked to stop (SIGTERM) before it is killed, so that
//! it can close its capture stream, and no wait on a process is without a limit (#38).

use crate::bitmap::{Bitmap, Want, frames_from, frames_kept};
use crate::strip1::{Row, read_row};
use std::fs;
use std::io::{self, Read, Write};
use std::os::unix::fs::DirBuilderExt;
use std::os::unix::process::CommandExt;
use std::os::unix::process::ExitStatusExt;
use std::path::{Path, PathBuf};
use std::process::{Child, ChildStdin, ChildStdout, Command, ExitStatus, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{self, Receiver, RecvTimeoutError, SyncSender, TryRecvError, TrySendError};
use std::sync::{Arc, LazyLock};
use std::thread;
use std::time::{Duration, Instant};

/// Seconds for a capture's first frame: 4.5 to 10 s seen under load (#103).
pub const ONE_FRAME_WAIT: f64 = 15.0;
/// Seconds for the first frame of a stream, and of a game start's look at the window (#829). On the
/// mini, 22 and 23 Dec 2026, 6 of 987 starts opened 15 to 20 s after they were asked; left at 15 s,
/// each one opened just after the reader gave it up. The search and the lists keep ONE_FRAME_WAIT:
/// a supervisor's limit for `beatAge` counts them (docs/STRIP.md, section 10).
pub const START_WAIT: f64 = 30.0;
/// Seconds before the stream is tried again, then 30 s each time.
pub const STREAM_PAUSES: [u64; 5] = [2, 4, 8, 16, 30];
/// Seconds a capture process gets to stop by itself.
pub const STOP_WAIT: f64 = 2.0;
/// Seconds a `--shots` tool gets to end by itself once its input ended (#409, section 4).
pub const EOF_WAIT: f64 = 1.2;
/// How a process that was told to stop may end: by itself, SIGTERM, SIGKILL.
pub const STOPPED: [i32; 3] = [0, -15, -9];
/// Seconds `swiftc` gets to build the capture tool. Python waits without a limit (#38).
pub const BUILD_WAIT: f64 = 300.0;
/// The capture tool's source, in the checkout this reader was built from.
pub const CAPTURE_SOURCE: &str = concat!(
    env!("CARGO_MANIFEST_DIR"),
    "/../../tools/strip_capture.swift"
);

/// The capture source the program `exe` builds: the one beside it when there is one (an
/// install, `hellolink install-reader`), else CAPTURE_SOURCE in the checkout.
pub fn capture_source(exe: Option<&Path>) -> PathBuf {
    exe.and_then(|exe| Some(exe.parent()?.join("strip_capture.swift")))
        .filter(|beside| beside.is_file())
        .unwrap_or_else(|| PathBuf::from(CAPTURE_SOURCE))
}

/// The colour space the capture stream gives its pixels in (`watch --colour`; docs/specs/232.md,
/// part C, "Deeper colour").
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Colour {
    /// sRGB, the default.
    #[default]
    Srgb,
    /// The display's own colour space.
    Display,
}

impl Colour {
    /// Its name in `--colour` and in the record.
    pub fn name(self) -> &'static str {
        match self {
            Colour::Srgb => "srgb",
            Colour::Display => "display",
        }
    }

    /// The capture tool's arguments before its command. None for sRGB: the default command
    /// is as before, so a tool given with `--capture` that has no `--colour` still runs.
    pub fn args(self) -> &'static [&'static str] {
        match self {
            Colour::Srgb => &[],
            Colour::Display => &["--colour", "display"],
        }
    }

    /// `tool [--colour display] stream <numbers>`; for the game's window (`numbers[0]` is
    /// GAME_WINDOW_INDEX) `tool [--colour display] --window <game> stream 0 <the rest>`. The
    /// tool takes a window in sRGB only: in the display's colour space that stream fails.
    pub fn stream(self, tool: &Path, numbers: &[i64]) -> Vec<String> {
        let window = numbers.first() == Some(&GAME_WINDOW_INDEX);
        let window = window.then(|| ["--window".to_string(), GAME_WINDOW.to_string()]);
        std::iter::once(tool.to_string_lossy().into_owned())
            .chain(self.args().iter().map(|s| s.to_string()))
            .chain(window.into_iter().flatten())
            .chain(std::iter::once("stream".into()))
            .chain(numbers.iter().enumerate().map(|(k, v)| {
                let v = if k == 0 && *v == GAME_WINDOW_INDEX {
                    0
                } else {
                    *v
                };
                v.to_string()
            }))
            .collect()
    }
}

/// `command` with `--pid <pid>` after its `--window <game>`: the tool then takes that process's
/// window, or, when that process has none, the window by the game's name (review of #666, round 2).
/// A display's command stays as it is, and so does each command with no `pid`.
pub fn of_process(mut command: Vec<String>, pid: Option<u32>) -> Vec<String> {
    if let (Some(pid), Some(at)) = (pid, command.iter().position(|w| w == "--window")) {
        command.splice(at + 2..at + 2, ["--pid".to_string(), pid.to_string()]);
    }
    command
}

/// Seconds as Python's "%g" writes the limits above (15.0 is "15").
fn g(seconds: f64) -> String {
    format!("{seconds}")
}

/// Set by Ctrl-C (SIGINT): the waits for a frame, a list or an image end early, and `watch`
/// stops its capture and ends, as Python's KeyboardInterrupt does.
static INTERRUPTED: LazyLock<Arc<AtomicBool>> = LazyLock::new(Arc::default);

/// Ctrl-C sets the flag instead of ending the process at once.
pub fn on_ctrl_c() -> std::io::Result<()> {
    signal_hook::flag::register(signal_hook::consts::SIGINT, Arc::clone(&INTERRUPTED)).map(|_| ())
}

/// Ctrl-C was pressed.
pub fn interrupted() -> bool {
    INTERRUPTED.load(Ordering::Relaxed)
}

/// Set when a pipe's reader thread was left (a child outside the group holds the pipe). A
/// blocking read cannot be cancelled in safe Rust, so `watch` then ends rather than try again:
/// at most one thread is left a run, not one a try.
static READER_LEFT: AtomicBool = AtomicBool::new(false);

/// The game's application name: the capture takes its window, not a display, so that another
/// window over the game does not hide the row (the owner, 23 Nov 2026; docs/owner-decisions.md).
pub const GAME_WINDOW: &str = "Wow";

/// The display index that stands for the game's window: in a found place, a stream's numbers
/// and the remembered place (review of #316: the place carries its source, no flag beside it).
pub const GAME_WINDOW_INDEX: i64 = -1;

/// Why `waiting` while the game is not running (#348).
pub const NO_GAME: &str = "the game is not running";

/// The answer of a search whose game window gave frames but no row.
pub const NO_ROW_IN_WINDOW: &str = "no row in the game's window";

/// A game window smaller than this (pixels) is not the game in play: on 29 Nov 2026 Stage Manager
/// moved the game into its side strip, and the window server's window was 201 x 161. It changes
/// only the words of a search that found no row, never where the search looks.
const THUMBNAIL: (i64, i64) = (640, 400);

/// The candidates by name, as `pgrep` matches it without `-f` (macOS compares the executable's
/// name, kept to 15 or 16 characters, and the base name of `argv[0]`). Not the command line: a
/// shell whose arguments name the game's path matched `pgrep -f`, and the reader of #349 took a
/// capture with the game closed (24 Nov 2026, 11:33). A name is only a candidate: the game's
/// launcher ("World of Warcraft Launcher") has it too, and a process may name itself so.
pub const GAME_NAME: &str = "^World of Warcra";

/// The end of the game's executable path, as the kernel gives it (`executable`), when the install
/// is not known (no `--addons`).
pub const GAME_EXECUTABLE: &str = "/World of Warcraft.app/Contents/MacOS/World of Warcraft";

/// How long the whole check (`pgrep`, then `lsof` for each candidate) may take before the game
/// counts as not checked (LESSONS: a limit on every wait; review of #351: one limit, not one each).
pub const GAME_CHECK_WAIT: f64 = 2.0;

/// The game's program for its AddOns folder (`--addons`): `<flavour>/Interface/AddOns` gives
/// `<flavour>/World of Warcraft.app/Contents/MacOS/World of Warcraft`.
pub fn game_program(addons: &Path) -> Option<PathBuf> {
    Some(addons.parent()?.parent()?.join(&GAME_EXECUTABLE[1..]))
}

/// Whether `exe`, a candidate's executable as the kernel knows it, is the game: the installed
/// game's program when it is known (review of #351: a path that only ends so is not the install),
/// else any program whose path ends in GAME_EXECUTABLE.
pub fn is_game(exe: &str, program: Option<&Path>) -> bool {
    match program {
        Some(program) => Path::new(exe) == program,
        None => exe.ends_with(GAME_EXECUTABLE),
    }
}

/// `game_runs_for` with the install not known.
pub fn game_runs() -> Result<bool, String> {
    game_runs_for(None)
}

/// Whether the game runs (#348): while it does not, the reader takes no picture. A process named
/// as the game (`pgrep`) whose executable is the game (`is_game`), all within GAME_CHECK_WAIT
/// seconds. The tests give the command-line pattern of a stand-in process in
/// HELLOLINK_GAME_PROCESS, as they give the fake capture tool its script (HELLOLINK_FAKE_SCRIPT); an
/// empty one is not taken.
pub fn game_runs_for(program: Option<&Path>) -> Result<bool, String> {
    game_process_for(program).map(|pid| pid.is_some())
}

/// The game's process id, by the check of `game_runs_for`: None when the game does not run. A new
/// id is a new game (review of #659). ACCEPTED: the id alone, with no start time. macOS gives ids
/// in rising order and wraps only after 99,998, so a new game with the old id needs all the ids
/// used between two checks of the reader (at most 30 s apart while the game runs).
pub fn game_process_for(program: Option<&Path>) -> Result<Option<u32>, String> {
    if let Some(pattern) = stand_in_game() {
        return first_process(&pattern);
    }
    let end = Instant::now() + Duration::from_secs_f64(GAME_CHECK_WAIT);
    for pid in pgrep(&[GAME_NAME], end)? {
        if executable_by(pid, end)?.is_some_and(|exe| is_game(&exe, program)) {
            return Ok(Some(pid));
        }
    }
    Ok(None)
}

/// The pattern of a test's stand-in for the game (`game_runs_for`), when one is given.
fn stand_in_game() -> Option<String> {
    let pattern = std::env::var("HELLOLINK_GAME_PROCESS").ok()?;
    (!pattern.is_empty()).then_some(pattern)
}

/// Stops this user's `replayd`, macOS's capture service (#770), within GAME_CHECK_WAIT s: launchd
/// starts it again at the next capture. Every screen capture on the Mac stops for about a second.
/// `killall` with no option sends SIGTERM to the caller's own processes of exactly this name. Err:
/// it was not stopped, with the reason. With a test's stand-in for the game, never: no test stops
/// the Mac's own service.
pub fn restart_capture_service() -> Result<(), String> {
    if stand_in_game().is_some() {
        return Err("a stand-in game (HELLOLINK_GAME_PROCESS)".into());
    }
    if !cfg!(target_os = "macos") {
        return Err("only macOS has it".into());
    }
    let command = ["/usr/bin/killall", "replayd"].map(String::from);
    let end = Instant::now() + Duration::from_secs_f64(GAME_CHECK_WAIT);
    match limited("killall", &command, end)? {
        (0, _) => Ok(()),
        (code, _) => Err(format!("killall exit {code}")),
    }
}

/// Whether a process whose command line matches `pattern` (an extended regex) runs: `pgrep -f`.
pub fn process_runs(pattern: &str) -> Result<bool, String> {
    first_process(pattern).map(|pid| pid.is_some())
}

/// The first process whose command line matches `pattern`: `pgrep -f`.
fn first_process(pattern: &str) -> Result<Option<u32>, String> {
    let end = Instant::now() + Duration::from_secs_f64(GAME_CHECK_WAIT);
    Ok(pgrep(&["-f", pattern], end)?.first().copied())
}

/// The path of a process's executable as the kernel knows it, not its `argv[0]` (which a process
/// sets itself): on macOS the first program text `lsof` lists, on Linux `/proc/<pid>/exe`. None
/// when the process is gone.
pub fn executable(pid: u32) -> Result<Option<String>, String> {
    executable_by(
        pid,
        Instant::now() + Duration::from_secs_f64(GAME_CHECK_WAIT),
    )
}

fn executable_by(pid: u32, end: Instant) -> Result<Option<String>, String> {
    if cfg!(target_os = "linux") {
        return Ok(fs::read_link(format!("/proc/{pid}/exe"))
            .ok()
            .map(|p| p.to_string_lossy().into_owned()));
    }
    let pid = pid.to_string();
    let command = ["/usr/sbin/lsof", "-a", "-p", &pid, "-d", "txt", "-Fn", "-w"].map(String::from);
    match limited("lsof", &command, end)? {
        // 1: no such process (it ended since pgrep listed it)
        (0 | 1, out) => Ok(out
            .lines()
            .find_map(|line| line.strip_prefix('n'))
            .map(String::from)),
        (code, _) => Err(format!("lsof exit {code}")),
    }
}

/// The ids of the processes `pgrep ARGS` lists (exit 1: none). No `-q`: procps, on Linux CI, has
/// none.
fn pgrep(args: &[&str], end: Instant) -> Result<Vec<u32>, String> {
    let command: Vec<String> = std::iter::once("/usr/bin/pgrep")
        .chain(args.iter().copied())
        .map(String::from)
        .collect();
    match limited("pgrep", &command, end)? {
        (0, out) => Ok(out.lines().filter_map(|l| l.trim().parse().ok()).collect()),
        (1, _) => Ok(vec![]),
        (code, _) => Err(format!("pgrep exit {code}")),
    }
}

/// A check's command, ended at `end`: its exit code and output. Err when it could not run, or the
/// check had no time left.
fn limited(name: &str, command: &[String], end: Instant) -> Result<(i32, String), String> {
    let left = end.saturating_duration_since(Instant::now()).as_secs_f64();
    let late = || format!("the check took more than {} s ({name})", g(GAME_CHECK_WAIT));
    if left <= 0.0 {
        return Err(late());
    }
    match run_limited(command, left) {
        Ok((code, out, _)) => Ok((code, out)),
        Err(Unrun::Late) => Err(late()),
        Err(Unrun::Interrupted) => Err("interrupted".into()),
        Err(Unrun::Start(e) | Unrun::Bad(e)) => Err(format!("{name}: {e}")),
    }
}

/// Searches in a row whose game window showed no row before one search looks at the displays only
/// (review of #321: a window that never shows the row must not hold the reader from a display that
/// does). Five searches: about 15 s when each look answers at once, longer when a capture waits.
pub const WINDOW_TRIES: u32 = 5;

/// Where a search for the row looks first.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SearchFrom {
    /// The game's window, then the displays (sRGB, no `--display`).
    Window,
    /// The displays only.
    Displays,
}

/// Whether this search looks at the game's window first: `SearchFrom::Window`, and fewer than
/// WINDOW_TRIES searches in a row (`blank`) found the window without a row.
pub fn window_first(from: SearchFrom, blank: u32) -> bool {
    from == SearchFrom::Window && blank < WINDOW_TRIES
}

/// `blank` after a search: one more when its game window showed no row, else 0.
pub fn next_blank(blank: u32, got: &Result<Result<Found, String>, String>) -> u32 {
    match got {
        Ok(Err(why)) if why.starts_with(NO_ROW_IN_WINDOW) => blank + 1,
        _ => 0,
    }
}

/// A pipe's reader thread was left in this process.
pub fn reader_left() -> bool {
    READER_LEFT.load(Ordering::Relaxed)
}

/// An exit code as Python's returncode: a signal is its number, negative.
fn code_of(status: ExitStatus) -> i32 {
    status
        .code()
        .unwrap_or_else(|| -status.signal().unwrap_or(0))
}

/// Whether Ctrl-C ends a wait (`wait_for`).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum CtrlC {
    Ends,
    Waits,
}

/// Waits up to `seconds` for a process; None when it is still there. With `CtrlC::Ends`,
/// Ctrl-C ends the wait too.
fn wait_for(child: &mut Child, seconds: f64, ctrl_c: CtrlC) -> Option<ExitStatus> {
    let end = Instant::now() + Duration::from_secs_f64(seconds);
    loop {
        if let Ok(Some(status)) = child.try_wait() {
            return Some(status);
        }
        if Instant::now() >= end || (ctrl_c == CtrlC::Ends && interrupted()) {
            return None;
        }
        thread::sleep(Duration::from_millis(5));
    }
}

/// Sends a signal with kill(1): std sends only SIGKILL, and this crate has no unsafe code.
/// `target` is a process id, or a process group's as "-ID". kill(1) is waited for STOP_WAIT.
fn signal(name: &str, target: &str) {
    let sent = Command::new("kill")
        .args([&format!("-{name}"), "--", target])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn();
    if let Ok(mut kill) = sent
        && wait_for(&mut kill, STOP_WAIT, CtrlC::Waits).is_none()
    {
        let _ = kill.kill();
        let _ = wait_for(&mut kill, STOP_WAIT, CtrlC::Waits);
    }
}

/// What a pipe gave, read in a thread of its own. A blocking read cannot be cancelled in safe
/// Rust: the thread ends at the pipe's end, which comes at the latest when the process group is
/// killed; a child that left the group can hold it longer, and the thread is then left (it
/// ends when that child does), and said. Only the first MAX_KEPT bytes are kept.
struct Pipe {
    rx: Receiver<Vec<u8>>,
    bytes: Vec<u8>,
    ended: bool,
    /// With Some, the bytes since the last whole line too, for `lines` (#409: a stream's stderr
    /// replies, read while it runs). At most MAX_KEPT bytes without a line end are kept.
    live: Option<Vec<u8>>,
}

impl Pipe {
    fn read(mut pipe: impl Read + Send + 'static) -> Pipe {
        let (tx, rx) = mpsc::channel();
        thread::spawn(move || {
            let mut buf = [0; 8192];
            loop {
                let n = match pipe.read(&mut buf) {
                    Ok(n) => n,
                    Err(e) if e.kind() == io::ErrorKind::Interrupted => continue, // a signal (#236)
                    Err(_) => return,
                };
                if n == 0 || tx.send(buf[..n].to_vec()).is_err() {
                    return;
                }
            }
        });
        Pipe {
            rx,
            bytes: Vec::new(),
            ended: false,
            live: None,
        }
    }

    /// The whole lines that came since the last call, without their line ends.
    fn lines(&mut self) -> Vec<String> {
        let Some(live) = self.live.as_mut() else {
            return Vec::new();
        };
        let Some(last) = live.iter().rposition(|&b| b == b'\n') else {
            return Vec::new();
        };
        let whole: Vec<u8> = live.drain(..=last).collect();
        String::from_utf8_lossy(&whole)
            .lines()
            .map(str::to_string)
            .collect()
    }

    /// Takes what came, until `end` at the latest (a child that writes without end cannot
    /// keep it here); true when the pipe has ended.
    fn poll(&mut self, end: Instant) -> bool {
        while !self.ended && Instant::now() < end {
            match self.rx.try_recv() {
                Ok(chunk) => {
                    let room = MAX_KEPT.saturating_sub(self.bytes.len());
                    self.bytes.extend(&chunk[..room.min(chunk.len())]);
                    if let Some(live) = self.live.as_mut() {
                        if live.len() + chunk.len() > MAX_KEPT {
                            live.clear(); // ponytail: a line longer than MAX_KEPT is lost
                        }
                        live.extend(&chunk);
                    }
                }
                Err(TryRecvError::Empty) => break,
                Err(TryRecvError::Disconnected) => self.ended = true,
            }
        }
        self.ended
    }

    fn text(&self) -> String {
        String::from_utf8_lossy(&self.bytes).into_owned()
    }
}

/// Bytes of a pipe kept: a child that writes without end does not fill the memory.
const MAX_KEPT: usize = 64 * 1024;

/// What a capture whose pipe stayed open after its group was killed is said to have done.
pub const LEFT: &str =
    "a child of it kept its output open from outside its process group: its reader was left";

/// A capture process, in a process group of its own, so that a child it leaves behind (which
/// may keep a pipe open) is stopped with it; Ctrl-C reaches it only through the reader.
/// Threads read its stderr and stdout; no read and no wait on it is without a limit.
///
/// The group is named after a keeper (`sleep 60`), started first and held unreaped (alive, or a
/// zombie) until after the group's last signal: a process id cannot be another's while it is
/// not reaped, so a signal to the group never reaches a recycled id. The capture itself may
/// be reaped as soon as it ends (std's `try_wait` reaps), since the group is not named after it.
struct Proc {
    child: Child,
    keeper: Child,
    err: Pipe,
    /// A stdout read whole (a command run to its end).
    out: Option<Pipe>,
    /// Threads that read stdout frame by frame: each drops its sender when it ends.
    readers: Vec<Receiver<()>>,
}

/// How a capture process ended.
#[derive(Debug)]
pub struct Ended {
    /// Its stderr, trimmed.
    pub error: String,
    /// Python's returncode; 0 for a process that was told to stop and did (SIGTERM, SIGKILL).
    pub code: i32,
    /// Every thread that read its pipes has ended.
    pub threads_ended: bool,
    /// The process was reaped (#409: a new tool starts only after the old one is gone).
    pub reaped: bool,
}

/// Where a started command's stdout goes (`Proc::start`).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum StdoutTo {
    /// Given to the caller (a stream).
    Caller,
    /// Read here, whole (a command run to its end).
    Here,
}

/// Who stops a capture process whose output is over (`Proc::ended`).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum StoppedBy {
    /// The caller (it left early, or gave up).
    Caller,
    /// The process, by itself.
    Itself,
}

/// Whether a process stayed after its output ended (`Proc::halt`).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum AfterOutput {
    Stayed,
    Left,
}

impl Proc {
    /// Starts a command; its stdout is given to the caller, or with `StdoutTo::Here` read here.
    fn start(command: &[String], to: StdoutTo) -> Result<(Proc, Option<ChildStdout>), String> {
        // no capture, listing or check starts after Ctrl-C: a Ctrl-C that comes while a check
        // ends, after its own wait, is seen here, where every process starts (review of #666)
        if interrupted() {
            return Err("interrupted".into());
        }
        let whole = to == StdoutTo::Here;
        let (program, args) = command.split_first().ok_or("no command")?;
        // 60 s: it only has to be there when the capture joins its group; then, a zombie the
        // reader does not reap still holds the id. A reader killed outright leaves it 60 s.
        let mut keeper = Command::new("sleep")
            .arg("60")
            .process_group(0)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()
            .map_err(|e| format!("the process group's keeper (sleep) could not be started: {e}"))?;
        let group = i32::try_from(keeper.id()).map_err(|e| e.to_string())?;
        let spawned = Command::new(program)
            .args(args)
            .process_group(group)
            // a stream takes control lines (#377: frames of the window); a command run whole none
            .stdin(if whole { Stdio::null() } else { Stdio::piped() })
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .spawn();
        let mut child = match spawned {
            Ok(child) => child,
            Err(e) => {
                let _ = keeper.kill();
                let _ = wait_for(&mut keeper, STOP_WAIT, CtrlC::Waits);
                return Err(format!("{program} could not be started: {e}"));
            }
        };
        let err = child.stderr.take().map(Pipe::read);
        let stdout = child.stdout.take();
        let (out, stdout) = if whole {
            (stdout.map(Pipe::read), None)
        } else {
            (None, stdout)
        };
        let proc = Proc {
            child,
            keeper,
            err: err.ok_or("no stderr")?,
            out,
            readers: Vec::new(),
        };
        Ok((proc, stdout))
    }

    fn group(&self, name: &str) {
        signal(name, &format!("-{}", self.keeper.id()));
    }

    /// Tells the process to stop: SIGTERM, then SIGKILL (to its whole group) when it is still
    /// there after STOP_WAIT. It is asked first so that it can close its capture stream; a
    /// process that is killed cannot.
    fn stop(&mut self) {
        if let Ok(None) = self.child.try_wait() {
            signal("TERM", &self.child.id().to_string());
        }
        if wait_for(&mut self.child, STOP_WAIT, CtrlC::Waits).is_none() {
            self.group("KILL");
            let _ = self.child.kill();
        }
    }

    /// Every pipe and reader thread has ended (what came is taken until `end`).
    fn quiet(&mut self, end: Instant) -> bool {
        let err = self.err.poll(end);
        let out = self.out.as_mut().is_none_or(|p| p.poll(end));
        self.readers
            .retain(|r| !matches!(r.try_recv(), Err(TryRecvError::Disconnected)));
        err && out && self.readers.is_empty()
    }

    /// Waits up to `seconds` for the pipes and reader threads to end.
    fn settle(&mut self, seconds: f64) -> bool {
        let end = Instant::now() + Duration::from_secs_f64(seconds);
        loop {
            if self.quiet(end) {
                return true;
            }
            if Instant::now() >= end {
                return false;
            }
            thread::sleep(Duration::from_millis(5));
        }
    }

    /// After the process ended or was stopped: reaps it and lets its pipes end. A child of it
    /// that keeps a pipe open gets STOP_WAIT, then the group is killed, and the pipes get
    /// STOP_WAIT more; a pipe still open then is held from outside the group: its thread is
    /// left, and `threads_ended` says so. Last, the keeper is killed and reaped: the group's
    /// name is free only after its last signal.
    fn finish(&mut self) -> (Option<ExitStatus>, bool) {
        let mut quiet = self.settle(STOP_WAIT);
        if !quiet {
            self.group("KILL");
        }
        let status = wait_for(&mut self.child, STOP_WAIT, CtrlC::Waits);
        if !quiet {
            quiet = self.settle(STOP_WAIT);
        }
        if !quiet {
            READER_LEFT.store(true, Ordering::Relaxed);
        }
        self.release_keeper();
        (status, quiet)
    }

    fn release_keeper(&mut self) {
        if let Ok(None) = self.keeper.try_wait() {
            let _ = self.keeper.kill();
        }
        let _ = wait_for(&mut self.keeper, STOP_WAIT, CtrlC::Waits);
    }

    /// Waits for a capture process whose output is over. `StoppedBy::Caller`: the caller is the
    /// one who stops it (it left early, or gave up), so an end by SIGTERM or SIGKILL is no
    /// failure and comes back as 0. A process that ended its output by itself gets STOP_WAIT to
    /// leave by itself, so its own exit code stands; one that then stays is stopped, and that is
    /// a failure.
    fn ended(&mut self, by: StoppedBy) -> Ended {
        let after = self.halt(by);
        self.outcome(by, after)
    }

    /// The first half of `ended`: waits for the process, or stops it. `Stayed` when it stayed
    /// after its output ended (it was stuck).
    fn halt(&mut self, by: StoppedBy) -> AfterOutput {
        let told = by == StoppedBy::Caller;
        let stuck = !told && wait_for(&mut self.child, STOP_WAIT, CtrlC::Waits).is_none();
        if told || stuck {
            self.stop();
        }
        if stuck {
            AfterOutput::Stayed
        } else {
            AfterOutput::Left
        }
    }

    /// The second half of `ended`, once the process was stopped or left.
    fn outcome(&mut self, by: StoppedBy, after: AfterOutput) -> Ended {
        let told = by == StoppedBy::Caller;
        let (status, threads_ended) = self.finish();
        let mut error = self.err.text().trim().to_string();
        // not reaped even after SIGKILL: taken as killed
        let mut code = status.map_or(-9, code_of);
        if after == AfterOutput::Stayed {
            if error.is_empty() {
                error = "it did not leave after its output ended".into();
            }
            code = if code == 0 { 1 } else { code };
        } else if told && STOPPED.contains(&code) {
            code = 0;
        }
        if !threads_ended {
            // the cleanup did not end: a failure, whatever the process did
            error = if error.is_empty() {
                LEFT.to_string()
            } else {
                format!("{error}; {LEFT}")
            };
            code = if code == 0 { 1 } else { code };
        }
        Ended {
            error,
            code,
            threads_ended,
            reaped: status.is_some(),
        }
    }
}

impl Drop for Proc {
    /// A Proc dropped before its end (a caller that returned early) leaves no keeper behind.
    fn drop(&mut self) {
        if let Ok(None) = self.child.try_wait() {
            let _ = self.child.kill();
            let _ = wait_for(&mut self.child, STOP_WAIT, CtrlC::Waits);
        }
        self.release_keeper();
    }
}

/// Why a command run with a limit gave no result.
#[derive(Debug)]
pub enum Unrun {
    /// It could not be started: why.
    Start(String),
    /// It did not end within the limit, and was killed.
    Late,
    /// Ctrl-C was pressed: it was killed.
    Interrupted,
    /// What it made cannot be read: why.
    Bad(String),
}

/// Runs a command to its end, with a limit: (exit code, stdout, stderr). A command still
/// there at the limit, or at Ctrl-C, is killed with its process group.
pub fn run_limited(command: &[String], seconds: f64) -> Result<(i32, String, String), Unrun> {
    let (mut proc, _) = Proc::start(command, StdoutTo::Here).map_err(|e| match interrupted() {
        true => Unrun::Interrupted,
        false => Unrun::Start(e),
    })?;
    let Some(status) = wait_for(&mut proc.child, seconds, CtrlC::Ends) else {
        proc.group("KILL");
        let _ = proc.child.kill();
        let (_, quiet) = proc.finish();
        return Err(if interrupted() {
            Unrun::Interrupted
        } else if !quiet {
            Unrun::Bad(format!("it did not end in {} s; {LEFT}", g(seconds)))
        } else {
            Unrun::Late
        });
    };
    let (_, quiet) = proc.finish();
    if !quiet {
        return Err(Unrun::Bad(LEFT.into()));
    }
    let out = proc.out.as_ref().map(Pipe::text).unwrap_or_default();
    Ok((code_of(status), out, proc.err.text()))
}

/// The built capture stream: the one given, or one built from the source into the user's
/// cache folder. The built tool's name holds a digest of the source's bytes, so a reader never
/// takes a tool built from another source (an install and a checkout share the folder; the
/// Python reader's tool is `strip_capture`). It is built under a name of its own, then renamed:
/// a build cut short is never taken. Err is why there is none: the caller then falls back to
/// one `screencapture` a frame (docs/specs/29.md, section 8).
/// ponytail: tools of older sources stay in the folder (about 100 KB each); delete by hand.
pub fn capture_tool(given: Option<&str>) -> Result<PathBuf, String> {
    if let Some(given) = given {
        let path = PathBuf::from(given);
        return if path.is_file() {
            Ok(path)
        } else {
            Err(format!("{given} is not a file"))
        };
    }
    let home = std::env::var_os("HOME")
        .ok_or("it could not be built: no home folder (HOME is not set)")?;
    let source = capture_source(std::env::current_exe().ok().as_deref());
    build_capture(
        &PathBuf::from(home).join("Library/Caches/HelloLink"),
        &source,
        "swiftc",
    )
}

/// The capture tool built from `source` with `compiler` (swiftc) in `folder`, under a name
/// that holds the source's digest; built only when that name is not there yet.
pub fn build_capture(folder: &Path, source: &Path, compiler: &str) -> Result<PathBuf, String> {
    let could_not = |e: std::io::Error| format!("it could not be built: {e}");
    let bytes = fs::read(source).map_err(could_not)?;
    let digest = crate::built_from::fnv(crate::built_from::FNV_START, &bytes);
    let built = folder.join(format!("strip_capture-{digest:016x}"));
    let stale = !built.is_file();
    let building = folder.join(format!(
        ".strip_capture-{digest:016x}-{}",
        std::process::id()
    ));
    // the compiler reads a copy of the bytes the digest is of: the source can change meanwhile
    let snapshot = building.with_extension("swift");
    if stale {
        fs::create_dir_all(folder).map_err(could_not)?;
        fs::write(&snapshot, &bytes).map_err(could_not)?;
        let command: Vec<String> = [compiler, "-O", "-swift-version", "5"]
            .iter()
            .map(|s| s.to_string())
            .chain([snapshot.to_string_lossy().into_owned(), "-o".into()])
            .chain([building.to_string_lossy().into_owned()])
            .collect();
        let done = run_limited(&command, BUILD_WAIT);
        let done = done.and_then(|r| {
            if r.0 == 0 {
                fs::rename(&building, &built).map_err(|e| Unrun::Bad(e.to_string()))?;
            }
            Ok(r)
        });
        let _ = fs::remove_file(&building);
        let _ = fs::remove_file(&snapshot);
        match done {
            Err(Unrun::Start(e) | Unrun::Bad(e)) => {
                return Err(format!("it could not be built: {e}"));
            }
            Err(Unrun::Late) => {
                return Err(format!(
                    "it could not be built: swiftc took more than {} s",
                    g(BUILD_WAIT)
                ));
            }
            Err(Unrun::Interrupted) => return Err("it could not be built: interrupted".into()),
            Ok((0, _, _)) => {}
            Ok((_, _, err)) => {
                let err: Vec<char> = err.trim().chars().collect();
                let tail: String = err[err.len().saturating_sub(300)..].iter().collect();
                return Err(format!("swiftc could not build it: {tail}"));
            }
        }
    }
    Ok(built)
}

/// The first frame a capture command gives; None when it ended cleanly without one. The
/// process is always stopped. Err is the reason when the process failed, and when it gave no
/// frame in `wait` seconds (ONE_FRAME_WAIT; the tests give less): on an idle machine a stream
/// gives its first frame at once, under load in up to about 10 s (#103); longer silence means
/// the capture service is not answering, and the caller tries the stream again later. Ctrl-C
/// ends the wait: the process is stopped, and Err is "interrupted".
pub fn one_frame(command: &[String], wait: f64) -> Result<Option<Bitmap>, String> {
    let (mut shot, stdout) = Proc::start(command, StdoutTo::Caller)?;
    let (tx, rx) = mpsc::channel();
    let (done, reader) = mpsc::channel::<()>();
    shot.readers.push(reader);
    thread::spawn(move || {
        let _done = done; // dropped when the thread ends
        let mut stdout = stdout;
        let first = stdout.as_mut().and_then(|pipe| frames_from(pipe).next());
        // the pipe goes back with the frame: it stays open until the process was told to
        // stop, so that a capture still writing does not fail on a broken pipe first
        let _ = tx.send((first, stdout));
    });
    let end = Instant::now() + Duration::from_secs_f64(wait);
    let (received, in_time) = first_by(&rx, end);
    let (got, kept) = match received {
        Some((got, pipe)) if in_time => (Some(got), pipe),
        Some((_, pipe)) => (None, pipe), // after the limit: the limit holds
        None => (None, None),
    };
    let late = got.is_none(); // no frame in time: given up
    let (frame, failed) = match got {
        Some(Some(Ok(frame))) => (Some(frame), None),
        Some(Some(Err(e))) => (None, Some(format!("bad output: {e}"))),
        _ => (None, None),
    };
    let took = frame.is_some();
    let by = if took || failed.is_some() || late {
        StoppedBy::Caller
    } else {
        StoppedBy::Itself
    };
    let Ended {
        error,
        code,
        threads_ended,
        ..
    } = shot.ended(by);
    drop(kept);
    if !threads_ended {
        let first = failed.or(late.then(|| format!("no frame in {} s", g(wait))));
        return Err(first.map_or(error.clone(), |first| format!("{first}; {error}")));
    }
    if let Some(failed) = failed {
        return Err(failed);
    }
    if !took && code != 0 {
        return Err(if error.is_empty() {
            format!("exit {code}")
        } else {
            error
        });
    }
    if late {
        if interrupted() {
            return Err("interrupted".into());
        }
        return Err(format!("no frame in {} s", g(wait)));
    }
    Ok(frame)
}

/// The first item of `rx`, waited for until `end` (Ctrl-C ends the wait too), and whether it
/// came in time: one that is there but taken after `end` (the thread was held up) is late.
pub fn first_by<T>(rx: &Receiver<T>, end: Instant) -> (Option<T>, bool) {
    loop {
        let slice = end
            .saturating_duration_since(Instant::now())
            .min(Duration::from_millis(100));
        match rx.recv_timeout(slice) {
            Ok(item) => return (Some(item), Instant::now() < end),
            Err(_) if Instant::now() >= end || interrupted() => return (None, false),
            Err(_) => {}
        }
    }
}

/// Where a look found the row: the display, its width, and the row's grid (left edge, top,
/// square's side) in the display's pixels.
pub type Found = (i64, i64, (f64, i64, f64));

/// The displays the capture tool lists: index, width, height. Err when the tool fails or does
/// not list them in `wait` seconds (ONE_FRAME_WAIT in use; a silent capture service: the caller
/// tries again later).
pub fn displays(tool: &Path, wait: f64) -> Result<Vec<(i64, i64, i64)>, String> {
    listed(tool, &[], None, wait)
}

/// The game's window as the capture tool lists it (`--window`), as GAME_WINDOW_INDEX: one entry.
/// `pid`: the game's process id, when the caller's last check gave one (`of_process`). Err when the
/// game has no window, or the tool has no `--window` (or no `--pid`, with a `pid`).
pub fn game_window(
    tool: &Path,
    pid: Option<u32>,
    wait: f64,
) -> Result<Vec<(i64, i64, i64)>, String> {
    let listed = listed(tool, &["--window", GAME_WINDOW], pid, wait)?;
    Ok(listed
        .into_iter()
        .map(|(_, width, height)| (GAME_WINDOW_INDEX, width, height))
        .collect())
}

/// What a listing gives: (index, width, height) for each display, or the game's window.
pub type Listed = Vec<(i64, i64, i64)>;

/// The game's window as `game_window` lists it; None when it is not listed. Err at Ctrl-C, and
/// when the listing left a pipe's reader thread: as at a capture, that ends the watch (review of
/// #665 and #666).
pub fn window_listed(tool: &Path, pid: Option<u32>, wait: f64) -> Result<Option<Listed>, String> {
    match game_window(tool, pid, wait) {
        Ok(window) => Ok(Some(window)),
        Err(_) if interrupted() => Err("interrupted".into()),
        Err(e) if reader_left() => Err(e),
        Err(_) => Ok(None),
    }
}

fn listed(
    tool: &Path,
    before: &[&str],
    pid: Option<u32>,
    wait: f64,
) -> Result<Vec<(i64, i64, i64)>, String> {
    let command: Vec<String> = std::iter::once(tool.to_string_lossy().into_owned())
        .chain(before.iter().map(|s| s.to_string()))
        .chain(std::iter::once("list".to_string()))
        .collect();
    let command = of_process(command, pid);
    let (code, out, err) = match run_limited(&command, wait) {
        Ok(done) => done,
        Err(Unrun::Late) => {
            let what = match before.is_empty() {
                true => "the displays",
                false => "the game's window",
            };
            return Err(format!("no list of {what} in {} s", g(wait)));
        }
        Err(Unrun::Interrupted) => return Err("interrupted".into()),
        Err(Unrun::Start(e) | Unrun::Bad(e)) => return Err(e),
    };
    if code != 0 {
        let err = err.trim();
        return Err(if err.is_empty() {
            format!("exit {code}")
        } else {
            err.into()
        });
    }
    out.lines()
        .filter(|line| !line.trim().is_empty())
        .map(|line| {
            let v: Vec<i64> = line
                .split_whitespace()
                .map(str::parse)
                .collect::<Result<_, _>>()
                .map_err(|_| format!("not a display: {line}"))?;
            match v[..] {
                [index, width, height] => Ok((index, width, height)),
                _ => Err(format!("not a display: {line}")),
            }
        })
        .collect()
}

/// Looks at one frame of each display for the row: the top 64 lines first (the row is 2 to 4
/// pixels high and sits at the top by default), then the whole display. Ok(Err(why)) when no
/// display shows it; Err when a capture failed. `note` gets the row of each frame looked at
/// (a record of the play, #178). `one_frame` takes a capture command. The look's captures are
/// in `colour`, as the stream after it, so that a run's record is in one colour space.
pub fn look(
    tool: &Path,
    colour: Colour,
    displays: &[(i64, i64, i64)],
    one_frame: OneFrame,
    note: &mut dyn FnMut(Option<&Row>),
) -> Result<Result<Found, String>, String> {
    let cache = std::env::var_os("HOME").map(|h| PathBuf::from(h).join("Library/Caches/HelloLink"));
    look_with_dump(tool, colour, displays, one_frame, note, cache.as_deref())
}

/// `look`, with `dump` the folder of the LOOK_DUMP trigger (`look`: the capture tool's folder,
/// `~/Library/Caches/HelloLink`; None: no frame is kept).
pub fn look_with_dump(
    tool: &Path,
    colour: Colour,
    displays: &[(i64, i64, i64)],
    one_frame: OneFrame,
    note: &mut dyn FnMut(Option<&Row>),
    dump: Option<&Path>,
) -> Result<Result<Found, String>, String> {
    if displays.is_empty() {
        return Ok(Err("no display (are the displays asleep?)".into()));
    }
    for &(index, width, height) in displays {
        // a height of 64 (a game start's look of the top lines, follow.rs) is one frame, not two
        let frames = if height == 64 { 1 } else { 2 };
        for lines in [64, height].into_iter().take(frames) {
            let command = colour.stream(tool, &[index, 0, 0, width, lines, 30, 1]);
            let Some(frame) = one_frame(&command)? else {
                continue;
            };
            let row = read_row(&frame, None);
            if let Some(folder) = dump {
                dump_looked(folder, frame); // the frame is not used after the read
            }
            note(row.as_ref());
            if let Some(grid) = row.and_then(|r| r.grid) {
                return Ok(Ok((index, width, grid)));
            }
        }
    }
    Ok(Err("no row on any display".into()))
}

/// The trigger file that asks for one frame of a look (`look_with_dump`), in the capture tool's
/// folder, `~/Library/Caches/HelloLink`.
pub const LOOK_DUMP: &str = "look-dump";

/// When `folder` holds the LOOK_DUMP trigger: removes it at once and writes `frame` beside it in
/// a thread, as `look-<ms>-<width>x<height>.bmp` (written under a dot name, then renamed), so the
/// look keeps its time (review of #707). One frame a trigger; with no trigger, one failed remove
/// only. What the thread did goes to stderr, the reader's log; a failed log write is ignored. On
/// 11 Dec 2026 the mini's reader saw no row in its own window stream while a screencapture of the
/// window read: this keeps the stream's own frame for a read offline.
fn dump_looked(folder: &Path, frame: Bitmap) {
    if fs::remove_file(folder.join(LOOK_DUMP)).is_err() {
        return; // no trigger: the usual case
    }
    let folder = folder.to_path_buf();
    // no thread: this frame is not kept, with no log line, since a write to a full stderr pipe
    // could hold the look (review of #707, rounds 2 and 3); the look goes on
    let _ = thread::Builder::new().spawn(move || {
        let said = match write_dump(&folder, &frame) {
            Ok(path) => format!("a look's frame written: {}", path.display()),
            Err(e) => format!("a look's frame not written: {e}"),
        };
        let _ = writeln!(io::stderr(), "{said}");
    });
}

fn write_dump(folder: &Path, frame: &Bitmap) -> Result<PathBuf, String> {
    let ms = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_or(0, |d| d.as_millis());
    let name = format!("look-{ms}-{}x{}.bmp", frame.width, frame.height);
    let (part, path) = (folder.join(format!(".{name}")), folder.join(name));
    let failed = |e: io::Error| format!("{}: {e}", path.display());
    fs::write(&part, frame.to_bmp()?).map_err(failed)?;
    fs::rename(&part, &path).map_err(failed)?;
    Ok(path)
}

/// Takes a capture command and gives its first frame, as `one_frame`.
pub type OneFrame<'a> = &'a mut dyn FnMut(&[String]) -> Result<Option<Bitmap>, String>;

/// The game's window, then `displays`, each with `look` and real captures of ONE_FRAME_WAIT. A
/// place found in the window has GAME_WINDOW_INDEX as its display. A window that is not there, or
/// whose capture gives no frame (a minimised window), leaves the search to the displays (review of
/// #316); a window whose frames show no row (a loading screen) is no row: the next search looks at
/// the window again. In sRGB; in the display's colour space, the displays only.
pub fn locate(
    tool: &Path,
    colour: Colour,
    note: &mut dyn FnMut(Option<&Row>),
) -> Result<Result<Found, String>, String> {
    let from = match colour {
        Colour::Srgb => SearchFrom::Window,
        Colour::Display => SearchFrom::Displays,
    };
    locate_in(tool, colour, from, None, &mut || true, note)
}

/// `locate`, with the game's window first only with `SearchFrom::Window` (`watch --display`:
/// `Displays`). `pid`: the game's process id at the caller's last check, whose window is taken
/// (`of_process`). `game` is asked again before the displays are read (#348): the game may have
/// ended since the reader asked, and its window with it (a game that quits closes its window
/// seconds before its process ends).
pub fn locate_in(
    tool: &Path,
    colour: Colour,
    from: SearchFrom,
    pid: Option<u32>,
    game: &mut dyn FnMut() -> bool,
    note: &mut dyn FnMut(Option<&Row>),
) -> Result<Result<Found, String>, String> {
    // the game's window first: a window over the game does not hide the row there
    let mut thumbnail = None;
    // a listing ended by Ctrl-C, or one that left a reader thread, ends the search (review of #666)
    let window = match from == SearchFrom::Window && colour == Colour::Srgb {
        true => window_listed(tool, pid, ONE_FRAME_WAIT)?,
        false => None,
    };
    if let Some(window) = window {
        thumbnail = window
            .first()
            .filter(|&&(_, w, h)| w < THUMBNAIL.0 || h < THUMBNAIL.1)
            .map(|&(_, w, h)| (w, h));
        // the list may wait seconds, and so may each capture: the game asked for before each
        // capture of the window (review of #665; LESSONS.md, the game checked after any wait)
        let one = &mut |command: &[String]| match game() {
            true => one_frame(&of_process(command.to_vec(), pid), ONE_FRAME_WAIT),
            false => Ok(None),
        };
        let mut frames = 0;
        let mut seen = |row: Option<&Row>| {
            frames += 1;
            note(row)
        };
        match look(tool, colour, &window, one, &mut seen) {
            Ok(Ok(found)) => return Ok(Ok(found)),
            Err(_) if interrupted() => return Err("interrupted".into()),
            // a reader thread left behind ends the watch, as everywhere (review of #321)
            Err(e) if reader_left() => return Err(e),
            // the window gave frames but no row: most likely a loading screen (on 23 Nov 2026, at two
            // /reloads, the search turned to a display, which then showed the row, and kept it; the
            // window's frames then were not recorded). The next search looks at the window again,
            // up to WINDOW_TRIES searches in a row (`window_first`).
            // (also when a later capture of the window failed after a frame came: review of #321)
            Ok(Err(_)) | Err(_) if frames > 0 => {
                return Ok(Err(with_thumbnail(NO_ROW_IN_WINDOW.into(), thumbnail)));
            }
            _ => {}
        }
    }
    if !game() {
        return Ok(Err(NO_GAME.into()));
    }
    let listed = displays(tool, ONE_FRAME_WAIT)?;
    // and before each capture of a display (review of #349, round 2): the list may wait seconds
    let mut shot = |command: &[String]| match game() {
        true => one_frame(command, ONE_FRAME_WAIT),
        false => Ok(None),
    };
    match (look(tool, colour, &listed, &mut shot, note)?, thumbnail) {
        (Err(_), _) if !game() => Ok(Err(NO_GAME.into())),
        (Err(why), thumbnail) => Ok(Err(with_thumbnail(why, thumbnail))),
        (got, _) => Ok(got),
    }
}

/// Seconds the whole of one look at the game's window may take (#395, review of #396): the list and
/// the frames share it, so the display's gap stays short when the window gives no frame. A look of
/// a game start (#651) has no display's gap: its frames share START_WAIT (12 Dec 2026, the
/// mini's 4K window: each look stopped its stream in 3 s with no frame).
pub const LOOK_AGAIN_WAIT: f64 = 3.0;

/// One look at the game's window only: the place when one frame of the window shows the row, else
/// None (no window, no frame, no row, no game, or `--colour display`). Err only at Ctrl-C or a
/// reader thread left behind. `listed`: the window's size when the caller listed it and checked
/// the game just before (the look of a game start, #651: no second listing a look); None: the
/// look lists it (a reader that reads a display while the window comes first, #395). `pid`: the
/// game's process id at the caller's last check, whose window is taken (`of_process`). `game` is
/// asked before each capture after a wait: the listing, or the capture before (review of #665).
/// `note` gets the row of each frame: a look whose `note` was never called gave no frame.
pub fn look_at_window(
    tool: &Path,
    colour: Colour,
    listed: Option<(i64, i64)>,
    pid: Option<u32>,
    game: &mut dyn FnMut() -> bool,
    note: &mut dyn FnMut(Option<&Row>),
) -> Result<Option<Found>, String> {
    if colour != Colour::Srgb {
        return Ok(None);
    }
    // a look of a game start (`listed`) leaves no display's gap: its frames get START_WAIT, as a
    // stream's first (12 Dec 2026: the mini's 4K window gave no frame in LOOK_AGAIN_WAIT)
    let wait = match listed {
        Some(_) => START_WAIT,
        None => LOOK_AGAIN_WAIT,
    };
    let end = Instant::now() + Duration::from_secs_f64(wait);
    let left = move || end.saturating_duration_since(Instant::now()).as_secs_f64();
    let window = match listed {
        Some((width, height)) => vec![(GAME_WINDOW_INDEX, width, height)],
        // a listing ended by Ctrl-C, or one that left a reader thread, ends the look (review of
        // #666)
        None => match window_listed(tool, pid, LOOK_AGAIN_WAIT)? {
            Some(window) => window,
            None => return Ok(None),
        },
    };
    // each capture gets what is left of the look's wait after its game check, which may take
    // seconds (review of #666); none is started after it, nor with no game. The first capture
    // after the caller's own listing and check asks for no game again.
    let mut checked = listed.is_some();
    let one = &mut |command: &[String]| {
        let runs = left() > 0.05 && (std::mem::take(&mut checked) || game());
        match left() {
            wait if runs && wait > 0.05 => one_frame(&of_process(command.to_vec(), pid), wait),
            _ => Ok(None),
        }
    };
    match look(tool, colour, &window, one, note) {
        Ok(Ok(found)) => Ok(Some(found)),
        Err(_) if interrupted() => Err("interrupted".into()),
        Err(e) if reader_left() => Err(e),
        _ => Ok(None),
    }
}

/// A search's reason, and what a game window that is a thumbnail (its size) means; `next_blank`
/// reads the reason by its start.
fn with_thumbnail(why: String, thumbnail: Option<(i64, i64)>) -> String {
    match thumbnail {
        Some((w, h)) => format!(
            "{why}: the game's window is a thumbnail ({w}x{h}), as in Stage Manager's side strip or \
             minimised; bring the game back on the screen"
        ),
        None => why,
    }
}

enum Item {
    Frame(Bitmap),
    Bad(String),
    End,
}

/// A thread that writes the lines it is given to a tool's stdin (#377), so that a tool that
/// does not read never holds the reader: it ends when the sender is dropped or a write fails
/// (the tool ended). A few lines may wait; more are refused (Stream::tell).
fn writer(mut stdin: ChildStdin) -> SyncSender<String> {
    let (tx, rx) = mpsc::sync_channel::<String>(4);
    thread::spawn(move || {
        for line in rx {
            if stdin
                .write_all(line.as_bytes())
                .and_then(|_| stdin.flush())
                .is_err()
            {
                return;
            }
        }
    });
    tx
}

/// Frames from a capture process, and None each time `idle` seconds pass without one (a
/// stream gives a frame only when its rectangle changed). A thread reads the pipe. It ends
/// (None) when the process ends cleanly; a process that fails, or output that is not frames,
/// is one Err with the reason, then the end. `close` leaves it early and says how the process
/// ended; dropping it does the same and drops the answer.
pub struct Stream {
    proc: Proc,
    /// Control lines for the tool (#377), which a thread writes to its stdin.
    control: Option<SyncSender<String>>,
    frames: Option<Receiver<Item>>,
    idle: Duration,
    over: bool,
    /// Its exit code once it ended by itself (#409).
    code: Option<i32>,
    /// It was reaped when it ended by itself.
    reaped: bool,
    /// At every end that it did not make itself (a close, a bad record, a drop), its end is
    /// awaited after its input ends, before any signal (#409): set by a `shots` line.
    eof_wait: bool,
}

/// Its name only: its parts are a process, channels and threads.
impl std::fmt::Debug for Stream {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("Stream").finish_non_exhaustive()
    }
}

impl Stream {
    pub fn start(command: &[String], idle: f64) -> Result<Stream, String> {
        Stream::start_kept(command, idle, Want::default())
    }

    /// As `start`, its frames with their raw bytes while `want` is on (GET /band, #409).
    pub fn start_kept(command: &[String], idle: f64, want: Want) -> Result<Stream, String> {
        let (mut proc, stdout) = Proc::start(command, StdoutTo::Caller)?;
        proc.err.live = Some(Vec::new());
        let control = proc.child.stdin.take().map(writer);
        let (tx, frames) = mpsc::sync_channel(8);
        let (done, pump) = mpsc::channel::<()>();
        proc.readers.push(pump);
        thread::spawn(move || {
            let _done = done; // dropped when the thread ends
            let Some(stdout) = stdout else { return };
            // A send fails when the reader has left: the thread ends then.
            for frame in frames_kept(stdout, want) {
                let item = match frame {
                    Ok(frame) => Item::Frame(frame),
                    Err(e) => Item::Bad(e),
                };
                let bad = matches!(item, Item::Bad(_));
                if tx.send(item).is_err() || bad {
                    return;
                }
            }
            let _ = tx.send(Item::End);
        });
        Ok(Stream {
            proc,
            control,
            frames: Some(frames),
            idle: Duration::from_secs_f64(idle),
            over: false,
            code: None,
            reaped: false,
            eof_wait: false,
        })
    }

    /// At the close, the tool's input ends first and its exit is awaited for EOF_WAIT s before
    /// any signal (#409): a `--shots` tool then ends its saving with `end: input`; SIGTERM would
    /// abandon it.
    pub fn eof_first(&mut self) {
        self.eof_wait = true;
    }

    /// The process's id.
    pub fn pid(&self) -> u32 {
        self.proc.child.id()
    }

    /// The whole lines of the tool's stderr that came since the last call (#409: its replies).
    pub fn replies(&mut self) -> Vec<String> {
        if !self.over {
            self.proc
                .err
                .poll(Instant::now() + Duration::from_millis(5));
        }
        self.proc.err.lines()
    }

    /// The tool's exit code, once it ended by itself (#409: the fall-back to band-only).
    pub fn code(&self) -> Option<i32> {
        self.code
    }

    /// Hands one control line to the tool (#377: `frames ...` or `stop`); never waits. False when
    /// it cannot be handed on: the writer ended (the stdin closed), or it still waits on lines
    /// the tool does not read.
    pub fn tell(&mut self, line: &str) -> bool {
        let Some(control) = self.control.as_ref() else {
            return false;
        };
        // a tool given a `shots` line may save from then on: every end of the stream, a bad
        // record and a drop too, ends its input first (#409, review of #618, round 2)
        if line.starts_with("shots ") {
            self.eof_wait = true;
        }
        match control.try_send(format!("{line}\n")) {
            Ok(()) => true,
            Err(TrySendError::Full(_)) => false,
            Err(TrySendError::Disconnected(_)) => {
                self.control = None;
                false
            }
        }
    }

    /// Stops the process (`StoppedBy::Itself`: its output ended by itself) and its reader thread.
    fn finish(&mut self, by: StoppedBy) -> Ended {
        self.over = true;
        // its input ends first (the writer thread closes the stdin); with `eof_wait`, it gets
        // EOF_WAIT s to end by itself
        if self.control.take().is_some() && self.eof_wait && by == StoppedBy::Caller {
            let _ = wait_for(&mut self.proc.child, EOF_WAIT, CtrlC::Waits);
        }
        // The process is stopped while the pipe is still read: a capture whose pipe closed
        // first could fail by itself on a write (a broken pipe), and that is not its failure.
        let after = self.proc.halt(by);
        self.frames = None; // a reader thread waiting to hand a frame on gives up
        self.proc.outcome(by, after)
    }

    /// Leaves the stream: how its process ended, told to stop (SIGTERM or SIGKILL are code
    /// 0, its own failure is its code and stderr). None when the stream had already ended:
    /// its end was given by `next`.
    pub fn close(self) -> Option<Ended> {
        self.close_reaped().0
    }

    /// As `close`, and whether the process was reaped (#409).
    pub fn close_reaped(mut self) -> (Option<Ended>, bool) {
        self.end()
    }

    /// As `close_reaped`, leaving the stream for `reap` (#409).
    pub fn end(&mut self) -> (Option<Ended>, bool) {
        if self.over {
            return (None, self.reaped);
        }
        let ended = self.finish(StoppedBy::Caller);
        let reaped = ended.reaped;
        (Some(ended), reaped)
    }

    /// One more try to reap a process that `end` could not: true once it is reaped (or gone).
    pub fn reap(&mut self) -> bool {
        !matches!(self.proc.child.try_wait(), Ok(None))
    }
}

impl Iterator for Stream {
    type Item = Result<Option<Bitmap>, String>;

    fn next(&mut self) -> Option<Self::Item> {
        if self.over {
            return None;
        }
        let item = match self.frames.as_ref()?.recv_timeout(self.idle) {
            Ok(item) => item,
            Err(RecvTimeoutError::Timeout) => return Some(Ok(None)),
            Err(RecvTimeoutError::Disconnected) => Item::End,
        };
        match item {
            Item::Frame(frame) => Some(Ok(Some(frame))),
            Item::Bad(e) => {
                let ended = self.finish(StoppedBy::Caller);
                self.reaped = ended.reaped;
                Some(Err(match ended.threads_ended {
                    true => format!("bad output: {e}"),
                    false => format!("bad output: {e}; {}", ended.error),
                }))
            }
            Item::End => {
                let Ended {
                    error,
                    code,
                    reaped,
                    ..
                } = self.finish(StoppedBy::Itself);
                (self.code, self.reaped) = (Some(code), reaped);
                match (code, error.is_empty()) {
                    (0, _) => None,
                    (_, true) => Some(Err(format!("exit {code}"))),
                    (_, false) => Some(Err(error)),
                }
            }
        }
    }
}

impl Drop for Stream {
    fn drop(&mut self) {
        if !self.over {
            self.finish(StoppedBy::Caller);
        }
    }
}

/// A new empty folder in the temporary folder, for its owner only (0700, as Python's
/// mkdtemp): the screenshots in it show the screen.
fn temp_folder() -> Result<PathBuf, String> {
    let base = std::env::temp_dir();
    let stamp = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_or(0, |d| d.as_nanos());
    for n in 0..100 {
        let dir = base.join(format!("hellolink-{}-{stamp}-{n}", std::process::id()));
        if fs::DirBuilder::new().mode(0o700).create(&dir).is_ok() {
            return Ok(dir);
        }
    }
    Err(format!("no temporary folder in {}", base.display()))
}

/// The fall-back when there is no capture stream: one image a turn, of the display that shows
/// the row. Until a display shows it, one `screencapture` takes every display and the first
/// image with the row is given (with no row anywhere, the first display's, so that the reader
/// counts one miss a turn); from then on only that display is captured, until the row leaves
/// it. Slow (a few a second at best), so a reader on it cannot follow a short `dwell`. No
/// screenshot outlives its turn.
pub struct Screencapture {
    /// The display that shows the row, counted from 1.
    at: Option<usize>,
    /// Runs the `screencapture` command given (the tests write the images themselves).
    shoot: Shoot,
}

/// Runs a `screencapture` command.
pub type Shoot = Box<dyn FnMut(&[String]) -> Result<(), Unrun>>;

/// The display only: `shoot` is a closure.
impl std::fmt::Debug for Screencapture {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("Screencapture")
            .field("at", &self.at)
            .finish_non_exhaustive()
    }
}

impl Screencapture {
    pub fn new(shoot: Shoot) -> Screencapture {
        Screencapture { at: None, shoot }
    }

    /// With macOS `screencapture`, given ONE_FRAME_WAIT a turn (Python waits without a limit).
    /// Its exit code is not looked at, as in Python: a display it could not take has no file.
    pub fn real() -> Screencapture {
        Screencapture::new(Box::new(|command| {
            run_limited(command, ONE_FRAME_WAIT).map(|_| ())
        }))
    }

    /// One turn: the image given on, or None when no display gave one. `note` gets the row of
    /// each image that is not given on (a record of the play, #178). Err when `screencapture`
    /// could not be started, did not end within its limit, was interrupted, or wrote an image
    /// that cannot be read; the turn's files are deleted whatever happens, and a turn that did
    /// not end is not read.
    pub fn turn(&mut self, note: &mut dyn FnMut(Option<&Row>)) -> Result<Option<Bitmap>, Unrun> {
        let tmp = temp_folder().map_err(Unrun::Bad)?;
        let numbers: Vec<usize> = self.at.map_or((1..=4).collect(), |n| vec![n]);
        let shots: Vec<(usize, PathBuf)> = numbers
            .iter()
            .map(|n| (*n, tmp.join(format!("display{n}.bmp"))))
            .collect();
        let mut command: Vec<String> = ["screencapture", "-x", "-t", "bmp"]
            .iter()
            .map(|s| s.to_string())
            .collect();
        if let Some(n) = self.at {
            command.extend(["-D".into(), n.to_string()]);
        }
        command.extend(shots.iter().map(|(_, p)| p.to_string_lossy().into_owned()));
        let shot = (self.shoot)(&command);
        // a display keeps its number when an earlier one wrote no file
        let images: Result<Vec<(usize, Bitmap)>, Unrun> = shot.and_then(|_| {
            shots
                .iter()
                .filter_map(|(n, path)| fs::read(path).ok().map(|data| (*n, data)))
                .map(|(n, data)| Ok((n, Bitmap::new(&data).map_err(Unrun::Bad)?)))
                .collect()
        });
        let removed = fs::remove_dir_all(&tmp);
        let images = images?;
        removed.map_err(|e| Unrun::Bad(format!("{}: {e}", tmp.display())))?;
        // ponytail: the row is searched for here and again by the reader; at a few images a
        // second that costs nothing that matters. Pass the row on if it ever does.
        let rows: Vec<Option<Row>> = images.iter().map(|(_, b)| read_row(b, None)).collect();
        let shown = rows
            .iter()
            .position(|r| r.as_ref().is_some_and(|r| r.grid.is_some()));
        let given = shown.or(if images.is_empty() { None } else { Some(0) });
        for (i, row) in rows.iter().enumerate() {
            if Some(i) != given {
                note(row.as_ref());
            }
        }
        self.at = shown.map(|i| images[i].0);
        Ok(given
            .and_then(|i| images.into_iter().nth(i))
            .map(|(_, b)| b))
    }
}
