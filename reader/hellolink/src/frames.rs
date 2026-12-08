//! Frames of the game's window from the strip's own stream (#409, docs/specs/409.md): the order
//! that the local API takes (`POST /frames/start`, `/frames/stop`, `GET /frames`) and `follow`
//! gives to a `--shots` capture tool, the order's folder and its two manifests, and the reader's
//! `strip.jsonl`, written by a thread of its own. The tool saves the frames itself
//! (tools/strip_capture.swift). Limits and names: docs/STRIP.md.

use crate::bitmap::Want;
use crate::capture::NO_GAME;
use crate::rows::dumps;
use crate::strip1::Frame;
use rustix::fs::{AtFlags, Mode, OFlags};
use serde_json::{Value, json};
use std::fs::File;
use std::io::{self, Write};
use std::os::unix::fs::MetadataExt;
use std::path::{Path, PathBuf};
use std::sync::mpsc::{self, SyncSender, TrySendError};
use std::sync::{Arc, Mutex, MutexGuard};
use std::thread;
use std::time::{Instant, SystemTime, UNIX_EPOCH};

/// Select every n-th eligible sample: the smallest, the default, the largest.
pub const EVERY: (u32, u32, u32) = (1, 20, 600);
/// The JPEG's size as a part of the window's: the smallest, the default, the largest.
pub const SCALE: (f64, f64, f64) = (0.25, 0.5, 1.0);
/// Seconds an order lasts: the smallest, the default, the largest.
pub const SECONDS: (u32, u32, u32) = (1, 600, 1800);
/// An order to a reader without `--frames` (409).
pub const OFF: &str = "frames: off in this reader; start it with --frames (#409)";
/// An order into a folder that holds `shots.jsonl` or `strip.jsonl` (409).
pub const HOLDS: &str = "dir: holds a recording";
/// An order with `fps` (400).
pub const FPS_GONE: &str = "fps: gone, use every (#409)";
/// A tool that could not be reaped before a restart ends the order with this.
pub const OLD_TOOL: &str = "shots: old tool not gone";
/// Lines `strip.jsonl`'s writer may hold; more are dropped and counted.
pub const STRIP_LINES: usize = 64;

/// The two manifests of an order's folder (section 8).
const MANIFESTS: [&str; 2] = ["shots.jsonl", "strip.jsonl"];

/// One order's parameters (section 4), checked.
#[derive(Clone, Debug, PartialEq)]
pub struct Order {
    pub every: u32,
    pub scale: f64,
    pub seconds: u32,
    pub cap: u32,
    /// The folder with its links resolved.
    pub dir: PathBuf,
}

/// `%XX` decoded; `+` stays `+` (a path may hold one).
fn decode(text: &str) -> Result<String, String> {
    let bytes = text.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' {
            let hex = text.get(i + 1..i + 3).ok_or("a % without two hex digits")?;
            out.push(u8::from_str_radix(hex, 16).map_err(|_| "a % without two hex digits")?);
            i += 3;
        } else {
            out.push(bytes[i]);
            i += 1;
        }
    }
    String::from_utf8(out).map_err(|_| "the query is not UTF-8".to_string())
}

fn number<T: std::str::FromStr + PartialOrd + Copy + std::fmt::Display>(
    name: &str,
    given: Option<&str>,
    (low, default, high): (T, T, T),
) -> Result<T, String> {
    let Some(text) = given else {
        return Ok(default);
    };
    let n: T = text
        .parse()
        .map_err(|_| format!("{name}: not a number: {text}"))?;
    // written so that NaN, which compares false with everything, is refused too
    if !(n >= low && n <= high) {
        return Err(format!("{name}: {low} to {high}, not {text}"));
    }
    Ok(n)
}

impl Order {
    /// From a query (`every=20&scale=0.5&seconds=600&cap=1800&dir=/a/b`): Err with the reason.
    /// `dir` is needed: an absolute path of a folder that exists, not in a git checkout (links
    /// resolved), with no control character (it goes to the tool in one line).
    pub fn parse(query: &str) -> Result<Order, String> {
        let mut given = std::collections::BTreeMap::new();
        for pair in query.split('&').filter(|p| !p.is_empty()) {
            let (name, value) = pair.split_once('=').unwrap_or((pair, ""));
            if name == "fps" {
                return Err(FPS_GONE.into());
            }
            if !["every", "scale", "seconds", "cap", "dir"].contains(&name) {
                return Err(format!("unknown: {name}"));
            }
            given.insert(name, decode(value)?);
        }
        let get = |name: &str| given.get(name).map(String::as_str);
        let every = number("every", get("every"), EVERY)?;
        let scale = number("scale", get("scale"), SCALE)?;
        let seconds = number("seconds", get("seconds"), SECONDS)?;
        // ceil(seconds x 60 / every), at least 1
        let most = (seconds * 60).div_ceil(every).max(1);
        let cap = number("cap", get("cap"), (1, most, most))?;
        let dir = PathBuf::from(get("dir").ok_or("dir: needed")?);
        if !dir.is_absolute() || dir.to_string_lossy().chars().any(char::is_control) {
            return Err(format!("dir: an absolute path, not {}", dir.display()));
        }
        if !dir.is_dir() {
            return Err(format!("dir: no folder at {}", dir.display()));
        }
        // an early refusal: the start applies the rule again to the folder that it opens
        let real = dir.canonicalize().map_err(|e| format!("dir: {e}"))?;
        outside_checkouts(&real)?;
        Ok(Order {
            every,
            scale,
            seconds,
            cap,
            dir: real,
        })
    }
}

/// The frames show other players' names: never into a git checkout, where a commit could take
/// them. `real` has its links resolved; no control character either (it goes to the tool in one
/// line).
fn outside_checkouts(real: &Path) -> Result<(), String> {
    if real.to_string_lossy().chars().any(char::is_control) {
        return Err(format!("dir: a control character in {}", real.display()));
    }
    match real.ancestors().find(|a| a.join(".git").exists()) {
        Some(checkout) => Err(format!(
            "dir: inside the git checkout {}",
            checkout.display()
        )),
        None => Ok(()),
    }
}

/// An order in force, as the reader gives it to a tool.
#[derive(Clone, Debug)]
pub struct Given {
    /// Its identity: the Unix time in ms at acceptance, above the last one, never 0.
    pub id: u64,
    pub order: Order,
    /// Its end on the reader's monotonic clock (`Orders::now`), and in Unix ms.
    pub until: f64,
    pub until_ms: u64,
    /// The folder that the reader opened: its st_dev and st_ino, from its descriptor (section 8).
    pub dev: u64,
    pub ino: u64,
}

impl Given {
    /// The tool's `shots` line at `now` on the reader's clock: every, scale, ms left, cap, order,
    /// dev, ino, and the folder last (it may hold spaces). The ms left are rounded up, never 0
    /// while the order is in force (the tool takes 1 to 1,800,000); None at or past its end.
    pub fn shots(&self, now: f64) -> Option<String> {
        let left = ((self.until - now) * 1000.0).ceil();
        if left.is_nan() || left <= 0.0 {
            return None;
        }
        #[expect(
            clippy::cast_possible_truncation,
            clippy::cast_sign_loss,
            reason = "left is whole (ceil) and above 0, checked above; an order lasts at most 1,800 s"
        )]
        let left = left as u64;
        Some(format!(
            "shots {} {} {left} {} {} {} {} {}",
            self.order.every,
            self.order.scale,
            self.order.cap,
            self.id,
            self.dev,
            self.ino,
            self.order.dir.display()
        ))
    }
}

/// A strip frame's line in `strip.jsonl` (section 7): its display time, and the strip's session,
/// seq and time section (`time_ms`, which wraps every 65.536 s), null where the frame did not
/// decode or has no time section.
pub fn strip_line(display_ns: u64, frame: Option<&Frame>) -> Value {
    let ms = frame.and_then(|f| {
        f.fast
            .iter()
            .find(|(name, _)| *name == "time")
            .and_then(|(_, values)| values.as_ref())
            .and_then(|values| values.iter().find(|(name, _)| *name == "ms"))
            .map(|&(_, ms)| ms)
    });
    json!({
        "display_ns": display_ns,
        "session": frame.map(|f| f.session),
        "seq": frame.map(|f| f.seq),
        "time_ms": ms,
    })
}

/// Where `strip.jsonl`'s lines go: one write a line, and a cut back to a length.
pub trait Lines: Send {
    fn write_line(&mut self, data: &[u8]) -> io::Result<usize>;
    fn cut(&mut self, len: u64) -> io::Result<()>;
}

impl Lines for File {
    fn write_line(&mut self, data: &[u8]) -> io::Result<usize> {
        Write::write(self, data)
    }
    fn cut(&mut self, len: u64) -> io::Result<()> {
        self.set_len(len)
    }
}

/// A thread that writes the lines it gets to `out`, and ends when every sender is dropped. A
/// short or failed write is cut back to the end of the last whole line: a reader of the file
/// never sees a torn line, and no newline is added. A cut that fails ends the thread: no line
/// goes after a torn tail (the order's later lines are dropped).
pub fn strip_writer(mut out: Box<dyn Lines>) -> SyncSender<Vec<u8>> {
    let (tx, rx) = mpsc::sync_channel::<Vec<u8>>(STRIP_LINES);
    thread::spawn(move || {
        let mut good = 0;
        for line in rx {
            match out.write_line(&line) {
                Ok(n) if n == line.len() => good += n as u64,
                _ => {
                    if out.cut(good).is_err() {
                        break;
                    }
                }
            }
        }
    });
    tx
}

/// Opens the folder at `path` for an order: a folder only (O_DIRECTORY), never through a link
/// (O_NOFOLLOW), and never blocking on a FIFO at the name (O_NONBLOCK).
pub fn open_folder(path: &Path) -> Result<File, String> {
    let flags =
        OFlags::RDONLY | OFlags::DIRECTORY | OFlags::NOFOLLOW | OFlags::NONBLOCK | OFlags::CLOEXEC;
    rustix::fs::open(path, flags, Mode::empty())
        .map(File::from)
        .map_err(|e| format!("dir: {}: {e}", path.display()))
}

/// The real path of an open folder, from its descriptor: F_GETPATH on macOS, /proc on Linux.
pub fn real_path(folder: &File) -> io::Result<PathBuf> {
    #[cfg(target_os = "macos")]
    {
        use std::os::unix::ffi::OsStringExt;
        let path = rustix::fs::getpath(folder)?;
        Ok(PathBuf::from(std::ffi::OsString::from_vec(
            path.into_bytes(),
        )))
    }
    #[cfg(not(target_os = "macos"))]
    {
        use std::os::fd::AsRawFd;
        std::fs::read_link(format!("/proc/self/fd/{}", folder.as_raw_fd()))
    }
}

/// Makes `name` in the open folder, new and empty (O_EXCL, never through a link, never blocking
/// on a FIFO), opened to append, and checks after the open that it is a regular file with one
/// link. Err is the HTTP code and the reason: 409 HOLDS for a name that is there already.
pub fn create_manifest(folder: &File, name: &str) -> Result<File, (u16, String)> {
    let flags = OFlags::WRONLY
        | OFlags::APPEND
        | OFlags::CREATE
        | OFlags::EXCL
        | OFlags::NOFOLLOW
        | OFlags::NONBLOCK
        | OFlags::CLOEXEC;
    let file = rustix::fs::openat(folder, name, flags, Mode::RUSR | Mode::WUSR)
        .map(File::from)
        .map_err(|e| match e == rustix::io::Errno::EXIST {
            true => (409, HOLDS.to_string()),
            false => (400, format!("{name}: {e}")),
        })?;
    let made = file.metadata().map_err(|e| (400, format!("{name}: {e}")))?;
    if !made.is_file() || made.nlink() != 1 {
        return Err((400, format!("{name}: not the regular file that was made")));
    }
    Ok(file)
}

/// Seconds on the reader's monotonic clock.
pub type Clock = Box<dyn Fn() -> f64 + Send + Sync>;
/// The real path of a folder the reader opened (`real_path`; a test's).
pub type Resolve = Box<dyn Fn(&File) -> io::Result<PathBuf> + Send + Sync>;
/// Whether the game runs, asked at a start (#409, section 4).
pub type Game = Box<dyn Fn() -> bool + Send + Sync>;
/// Where an order's `strip.jsonl` lines go, from the file made for them.
pub type Sink = Box<dyn Fn(File) -> Box<dyn Lines> + Send + Sync>;

/// The order in force and its writer.
struct Live {
    given: Given,
    strip: SyncSender<Vec<u8>>,
    /// The folder the reader opened, kept with the order (section 8): dropped at its end.
    _folder: File,
}

/// The frames capability of a run (#409): on with `--frames`.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Capability {
    On,
    Off,
}

struct Now {
    capability: bool,
    order: Option<Live>,
    /// The last order's identity: the next one is above it.
    last: u64,
    saving: bool,
    /// Lines of the order in force that found the writer's channel full.
    dropped: u64,
    reason: Option<String>,
}

/// The order now, shared by the API and `follow`.
pub struct Orders {
    now: Mutex<Now>,
    clock: Clock,
    resolve: Resolve,
    sink: Sink,
    game: Mutex<Game>,
    /// When GET /band last asked: a stream keeps raw bytes only within BAND_WANT_MS of it, and
    /// the frame loop takes the band's lock only for a frame that has them.
    want: Want,
    /// The last strip frame as received (GET /band), swapped whole: a GET copies it outside
    /// the lock.
    band: Mutex<Option<Arc<Vec<u8>>>>,
}

/// Its name only: its parts are locks and closures.
impl std::fmt::Debug for Orders {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("Orders").finish_non_exhaustive()
    }
}

impl Default for Orders {
    fn default() -> Self {
        let start = Instant::now();
        Orders {
            now: Mutex::new(Now {
                capability: false,
                order: None,
                last: 0,
                saving: false,
                dropped: 0,
                reason: None,
            }),
            clock: Box::new(move || start.elapsed().as_secs_f64()),
            resolve: Box::new(real_path),
            sink: Box::new(|file| Box::new(file)),
            game: Mutex::new(Box::new(|| crate::capture::game_runs_for(None) == Ok(true))),
            want: Want::default(),
            band: Mutex::new(None),
        }
    }
}

fn unix_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        // u64 milliseconds last 584 million years: the fall-back is never taken
        .map_or(0, |d| u64::try_from(d.as_millis()).unwrap_or(u64::MAX))
}

/// Removes the manifests `names` of a refused start from its folder.
fn remove(folder: &File, names: &[&str]) {
    for name in names {
        let _ = rustix::fs::unlinkat(folder, *name, AtFlags::empty());
    }
}

impl Orders {
    /// With another clock (a test's).
    pub fn clock(mut self, clock: Clock) -> Orders {
        self.clock = clock;
        self
    }

    /// With another resolver (a test's).
    pub fn resolver(mut self, resolve: Resolve) -> Orders {
        self.resolve = resolve;
        self
    }

    /// With another place for `strip.jsonl`'s lines (a test's).
    pub fn sink(mut self, sink: Sink) -> Orders {
        self.sink = sink;
        self
    }

    /// The game check at a start: `watch` gives the installed game's program; a test its own.
    pub fn set_game(&self, game: Game) {
        *self.game.lock().unwrap_or_else(|e| e.into_inner()) = game;
    }

    pub fn now(&self) -> f64 {
        (self.clock)()
    }

    /// The order in force: one past its end is ended here.
    fn lock(&self) -> MutexGuard<'_, Now> {
        let mut now = self.now.lock().unwrap_or_else(|e| e.into_inner());
        if now
            .order
            .as_ref()
            .is_some_and(|o| (self.clock)() >= o.given.until)
        {
            (now.order, now.saving) = (None, false);
        }
        now
    }

    pub fn set_capability(&self, capability: Capability) {
        self.lock().capability = capability == Capability::On;
    }

    pub fn capability(&self) -> bool {
        self.lock().capability
    }

    /// Takes an order in place of the one before, from its query: the status, or the HTTP code
    /// and the reason, which is kept as `reason` too (but OFF: the reason that turned the
    /// capability off stays). It answers at once: it never waits for a frame.
    pub fn start(&self, query: &str) -> Result<Value, (u16, String)> {
        let started = self.try_start(query);
        if let Err((_, why)) = &started
            && why != OFF
        {
            self.lock().reason = Some(why.clone());
        }
        started
    }

    fn try_start(&self, query: &str) -> Result<Value, (u16, String)> {
        if !self.capability() {
            return Err((409, OFF.into()));
        }
        let mut order = Order::parse(query).map_err(|why| (400, why))?;
        // no manifest while the game does not run: the folder stays free for a retry
        if !(self.game.lock().unwrap_or_else(|e| e.into_inner()))() {
            return Err((409, NO_GAME.into()));
        }
        // the rules hold for the folder that was opened, by its real path from its descriptor (a
        // parent may have changed since the query was checked), and the manifests are made in it
        let bad = |e: io::Error| (400, format!("dir: {e}"));
        let folder = open_folder(&order.dir).map_err(|why| (400, why))?;
        let real = (self.resolve)(&folder).map_err(bad)?;
        outside_checkouts(&real).map_err(|why| (400, why))?;
        order.dir = real;
        let meta = folder.metadata().map_err(bad)?;
        let (dev, ino) = (meta.dev(), meta.ino());
        // the creates are the check: a manifest there (another start's too, made after any look
        // at the folder) fails its O_EXCL create, and that is 409 `dir: holds a recording`
        let mut made = Vec::new();
        for name in MANIFESTS {
            match create_manifest(&folder, name) {
                Ok(file) => made.push(file),
                Err(refused) => {
                    remove(&folder, &MANIFESTS[..made.len()]);
                    return Err(refused);
                }
            }
        }
        // the loop above made both manifests or returned: never None
        let Some(strip) = made.pop() else {
            return Err((500, "no manifest made".into()));
        };
        let writer = strip_writer((self.sink)(strip));
        let at = unix_ms();
        let (clock, mut now) = (self.now(), self.lock());
        // the capability again: the fall-back may have turned it off during the start
        if !now.capability {
            drop(now);
            remove(&folder, &MANIFESTS);
            return Err((409, OFF.into()));
        }
        let id = at.max(now.last + 1);
        now.last = id;
        let given = Given {
            id,
            until: clock + f64::from(order.seconds),
            until_ms: at + u64::from(order.seconds) * 1000,
            order,
            dev,
            ino,
        };
        now.order = Some(Live {
            given,
            strip: writer,
            _folder: folder,
        });
        (now.saving, now.dropped, now.reason) = (false, 0, None);
        Ok(status(&now))
    }

    /// Ends the order; nothing when there is none.
    pub fn stop(&self) -> Value {
        let mut now = self.lock();
        (now.order, now.saving) = (None, false);
        status(&now)
    }

    /// The order in force.
    pub fn current(&self) -> Option<Given> {
        self.lock().order.as_ref().map(|o| o.given.clone())
    }

    /// Ends order `id` with `why` when it is in force.
    pub fn end(&self, id: u64, why: &str) {
        let mut now = self.lock();
        if now.order.as_ref().is_some_and(|o| o.given.id == id) {
            (now.order, now.saving, now.reason) = (None, false, Some(why.into()));
        }
    }

    /// Ends the order in force, if any, with `why` (a failed game check, a tool not reaped).
    pub fn end_now(&self, why: &str) {
        let mut now = self.lock();
        if now.order.is_some() {
            (now.order, now.saving, now.reason) = (None, false, Some(why.into()));
        }
    }

    /// The capability off for the rest of the run, with why: the order in force ends.
    pub fn off(&self, why: &str) {
        let mut now = self.lock();
        now.capability = false;
        (now.order, now.saving, now.reason) = (None, false, Some(why.into()));
    }

    /// A tool's `shots:` line that is no step of a start: kept as the reason.
    pub fn note(&self, line: &str) {
        self.lock().reason = Some(line.into());
    }

    /// A tool's `shots:` line for order `id` (`shots: write`): kept as the reason only while
    /// `id` is the order in force, checked under the lock that writes it (review of #618, round 2:
    /// a replaced order's line is not the new one's reason).
    pub fn note_for(&self, id: u64, line: &str) {
        let mut now = self.lock();
        if now.order.as_ref().is_some_and(|o| o.given.id == id) {
            now.reason = Some(line.into());
        }
    }

    /// `saving` false at any end.
    pub fn saving_off(&self) {
        self.lock().saving = false;
    }

    /// `saving` true at a tool's `shots: on` for `id` when it is the order in force.
    pub fn saving_on(&self, id: u64) {
        let mut now = self.lock();
        now.saving = now.order.as_ref().is_some_and(|o| o.given.id == id);
    }

    /// A line of `strip.jsonl` for order `id`: written only while that order is in force. It
    /// never waits: a line that finds the writer's channel full is dropped and counted.
    pub fn strip(&self, id: u64, line: &Value) {
        let mut now = self.lock();
        let Some(live) = now.order.as_ref().filter(|o| o.given.id == id) else {
            return;
        };
        let bytes = format!("{}\n", dumps(line)).into_bytes();
        let full = matches!(live.strip.try_send(bytes), Err(TrySendError::Full(_)));
        if full {
            now.dropped += 1;
        }
    }

    /// The last strip frame as received, for GET /band, from a frame that kept its raw bytes
    /// (only within BAND_WANT_MS of a GET /band). The lock is held for the swap only.
    pub fn set_band(&self, bytes: Vec<u8>) {
        let old = self
            .band
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .replace(Arc::new(bytes));
        drop(old); // the frame before is freed outside the lock
    }

    /// GET /band: the last strip frame as received. The first GET after BAND_WANT_MS without
    /// one finds none (an old frame is dropped): from it on, frames keep their raw bytes.
    pub fn band(&self) -> Option<Arc<Vec<u8>>> {
        let asked = self.want.ask();
        let mut band = self.band.lock().unwrap_or_else(|e| e.into_inner());
        match asked {
            true => band.clone(),
            false => {
                let old = band.take();
                drop(band);
                drop(old);
                None
            }
        }
    }

    /// When GET /band last asked, for the capture stream's reader thread.
    pub fn want(&self) -> Want {
        self.want.clone()
    }

    /// Runs `go` (the tool's `shots go`, which never waits) while order `id` is in force, under
    /// the order's lock: a stop or a new order comes before it or after it, never between the
    /// check and the send. False when the order is not in force or `go` failed.
    pub fn go_if_current(&self, id: u64, go: impl FnOnce() -> bool) -> bool {
        let now = self.lock();
        now.order.as_ref().is_some_and(|o| o.given.id == id) && go()
    }

    /// `GET /frames`.
    pub fn status(&self) -> Value {
        status(&self.lock())
    }
}

fn status(now: &Now) -> Value {
    let order = now.order.as_ref().map(|o| {
        let (g, order) = (&o.given, &o.given.order);
        json!({"order": g.id, "until": g.until_ms, "every": order.every, "scale": order.scale,
               "seconds": order.seconds, "cap": order.cap, "dir": order.dir.to_string_lossy()})
    });
    json!({
        "capability": now.capability,
        "order": order,
        "saving": now.saving && now.order.is_some(),
        "strip_dropped": now.dropped,
        "reason": now.reason,
    })
}
