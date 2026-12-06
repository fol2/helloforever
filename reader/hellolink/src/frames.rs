//! Frames of the game's window from the strip's own stream (#409, docs/specs/409.md).
//! RED STUB: the interface only, so that the tests build and fail on their checks.

use crate::strip1::Frame;
use serde_json::{Value, json};
use std::fs::File;
use std::io;
use std::path::{Path, PathBuf};
use std::sync::mpsc::{self, SyncSender};

pub const EVERY: (u32, u32, u32) = (1, 20, 600);
pub const SCALE: (f64, f64, f64) = (0.25, 0.5, 1.0);
pub const SECONDS: (u32, u32, u32) = (1, 600, 1800);
pub const OFF: &str = "frames: off in this reader; start it with --frames (#409)";
pub const HOLDS: &str = "dir: holds a recording";
pub const FPS_GONE: &str = "fps: gone, use every (#409)";
pub const OLD_TOOL: &str = "shots: old tool not gone";
pub const STRIP_LINES: usize = 64;

#[derive(Clone, Debug, PartialEq)]
pub struct Order {
    pub every: u32,
    pub scale: f64,
    pub seconds: u32,
    pub cap: u32,
    pub dir: PathBuf,
}

impl Order {
    pub fn parse(_query: &str) -> Result<Order, String> {
        Err("stub".into())
    }
}

#[derive(Clone, Debug)]
pub struct Given {
    pub id: u64,
    pub order: Order,
    pub until: f64,
    pub until_ms: u64,
    pub dev: u64,
    pub ino: u64,
}

impl Given {
    pub fn shots(&self, _now: f64) -> String {
        String::new()
    }
}

pub fn strip_line(_display_ns: u64, _frame: Option<&Frame>) -> Value {
    Value::Null
}

pub trait Lines: Send {
    fn write_line(&mut self, data: &[u8]) -> io::Result<usize>;
    fn cut(&mut self, len: u64) -> io::Result<()>;
}

impl Lines for File {
    fn write_line(&mut self, data: &[u8]) -> io::Result<usize> {
        io::Write::write(self, data)
    }
    fn cut(&mut self, len: u64) -> io::Result<()> {
        self.set_len(len)
    }
}

pub fn strip_writer(_out: Box<dyn Lines>) -> SyncSender<Vec<u8>> {
    mpsc::sync_channel(STRIP_LINES).0
}

pub fn create_manifest(_dir: &Path, _name: &str) -> Result<File, String> {
    Err("stub".into())
}

pub type Clock = Box<dyn Fn() -> f64 + Send + Sync>;
pub type Resolve = Box<dyn Fn(&Path) -> io::Result<PathBuf> + Send + Sync>;
pub type Sink = Box<dyn Fn(File) -> Box<dyn Lines> + Send + Sync>;

#[derive(Default)]
pub struct Orders;

impl Orders {
    pub fn clock(self, _clock: Clock) -> Orders {
        self
    }
    pub fn resolver(self, _resolve: Resolve) -> Orders {
        self
    }
    pub fn sink(self, _sink: Sink) -> Orders {
        self
    }
    pub fn now(&self) -> f64 {
        0.0
    }
    pub fn set_capability(&self, _on: bool) {}
    pub fn capability(&self) -> bool {
        false
    }
    pub fn start(&self, _query: &str) -> Result<Value, (u16, String)> {
        Err((500, "stub".into()))
    }
    pub fn stop(&self) -> Value {
        self.status()
    }
    pub fn current(&self) -> Option<Given> {
        None
    }
    pub fn end(&self, _id: u64, _why: &str) {}
    pub fn end_now(&self, _why: &str) {}
    pub fn off(&self, _why: &str) {}
    pub fn note(&self, _line: &str) {}
    pub fn set_saving(&self, _id: u64, _on: bool) {}
    pub fn strip(&self, _id: u64, _line: &Value) {}
    pub fn set_band(&self, _bytes: Vec<u8>) {}
    pub fn band(&self) -> Option<Vec<u8>> {
        None
    }
    pub fn status(&self) -> Value {
        json!({})
    }
}
