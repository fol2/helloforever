//! Frames of the game's window on demand (#377): the order the local API takes
//! (`POST /frames/start`, `/frames/stop`, `GET /frames`) and `follow` gives to the capture tool,
//! which writes the frames itself (tools/strip_capture.swift). Limits and names: docs/STRIP.md.

use serde_json::{Value, json};
use std::path::PathBuf;
use std::sync::Mutex;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

/// Frames a second: the smallest, the default, the largest.
pub const FPS: (u32, u32, u32) = (1, 3, 5);
/// The window's size in the frames: the smallest, the default, the largest.
pub const SCALE: (f64, f64, f64) = (0.25, 0.5, 1.0);
/// Seconds an order lasts: the smallest, the default, the largest.
pub const SECONDS: (u32, u32, u32) = (1, 600, 1800);

/// One start: frames of the whole window, `fps` a second at `scale`, into `dir`, for `seconds`
/// or `cap` frames, whichever ends first.
#[derive(Clone, Debug, PartialEq)]
pub struct Order {
    pub fps: u32,
    pub scale: f64,
    pub seconds: u32,
    pub cap: u32,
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
    /// From a query (`fps=3&scale=0.5&dir=/a/b&seconds=600&cap=100`): Err with the reason. `dir`
    /// is needed: an absolute path of a folder that exists, with no control character (the
    /// order goes to the capture tool as one line).
    pub fn parse(query: &str) -> Result<Order, String> {
        let mut given = std::collections::BTreeMap::new();
        for pair in query.split('&').filter(|p| !p.is_empty()) {
            let (name, value) = pair.split_once('=').unwrap_or((pair, ""));
            if !["fps", "scale", "seconds", "cap", "dir"].contains(&name) {
                return Err(format!("unknown: {name}"));
            }
            given.insert(name, decode(value)?);
        }
        let get = |name: &str| given.get(name).map(String::as_str);
        let fps = number("fps", get("fps"), FPS)?;
        let scale = number("scale", get("scale"), SCALE)?;
        let seconds = number("seconds", get("seconds"), SECONDS)?;
        let cap = number("cap", get("cap"), (1, fps * seconds, fps * seconds))?;
        let dir = PathBuf::from(get("dir").ok_or("dir: needed")?);
        if !dir.is_absolute() || dir.to_string_lossy().chars().any(char::is_control) {
            return Err(format!("dir: an absolute path, not {}", dir.display()));
        }
        if !dir.is_dir() {
            return Err(format!("dir: no folder at {}", dir.display()));
        }
        // the frames show other players' names: never into a git checkout, where a commit could
        // take them (links resolved first)
        let real = dir.canonicalize().map_err(|e| format!("dir: {e}"))?;
        if real.to_string_lossy().chars().any(char::is_control) {
            return Err(format!("dir: a control character in {}", real.display()));
        }
        if let Some(checkout) = real.ancestors().find(|a| a.join(".git").exists()) {
            return Err(format!(
                "dir: inside the git checkout {}",
                checkout.display()
            ));
        }
        Ok(Order {
            fps,
            scale,
            seconds,
            cap,
            dir: real, // the folder checked, not a link that may point elsewhere later
        })
    }

    /// The capture tool's line for it, to end at `until` (Unix ms), the time the API gave: the
    /// tool takes no frame after it (the folder last: it may hold spaces).
    pub fn line(&self, until: u64) -> String {
        format!(
            "frames {} {} {} {} {}",
            self.fps,
            self.scale,
            until,
            self.cap,
            self.dir.display()
        )
    }
}

/// What the capture tool is told to end its frames.
pub const STOP: &str = "stop";

struct Now {
    /// The order, until when (monotonic, and in Unix ms for the answer).
    order: Option<(Order, Instant, u64)>,
    /// One more at each start, stop and end of an order: `follow` sends a change once.
    generation: u64,
    /// The order was given to a window stream that still runs (the tool may have ended it at
    /// its cap: it does not say).
    streaming: bool,
}

/// The order now, shared by the API and `follow`.
pub struct Orders(Mutex<Now>);

impl Default for Orders {
    fn default() -> Self {
        Orders(Mutex::new(Now {
            order: None,
            generation: 0,
            streaming: false,
        }))
    }
}

fn unix_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| d.as_millis() as u64)
}

impl Orders {
    fn lock(&self) -> std::sync::MutexGuard<'_, Now> {
        self.0.lock().unwrap_or_else(|e| e.into_inner())
    }

    /// Takes an order in place of the one before.
    pub fn start(&self, order: Order) -> Value {
        let mut now = self.lock();
        let span = Duration::from_secs(order.seconds.into());
        now.order = Some((
            order,
            Instant::now() + span,
            unix_ms() + span.as_millis() as u64,
        ));
        now.generation += 1;
        now.streaming = false; // until `follow` gives it to a stream
        status(&now)
    }

    /// Ends the order; nothing when there is none.
    pub fn stop(&self) -> Value {
        let mut now = self.lock();
        if now.order.take().is_some() {
            now.generation += 1;
        }
        status(&now)
    }

    /// The order with its generation and its end (Unix ms); an order past its time ends here.
    pub fn current(&self) -> Option<(u64, Order, u64)> {
        let mut now = self.lock();
        let (order, until, until_ms) = now.order.clone()?;
        if Instant::now() >= until {
            now.order = None;
            now.generation += 1;
            return None;
        }
        Some((now.generation, order, until_ms))
    }

    pub fn set_streaming(&self, streaming: bool) {
        self.lock().streaming = streaming;
    }

    /// `GET /frames`: the order (or null) and whether a window stream carries it.
    pub fn status(&self) -> Value {
        let _ = self.current(); // an order past its time is not shown
        status(&self.lock())
    }
}

fn status(now: &Now) -> Value {
    let order = now.order.as_ref().map(|(o, _, until)| {
        json!({"fps": o.fps, "scale": o.scale, "seconds": o.seconds, "cap": o.cap,
               "dir": o.dir.to_string_lossy(), "until": until})
    });
    json!({"order": order, "streaming": now.streaming && order.is_some()})
}
