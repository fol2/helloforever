//! `--fights DIR`: one JSON line for each new revision of a fight record (object 30, #449; docs/FIGHTS.md).
//!
//! The day files `DIR/<date>.jsonl` are the one source of truth; `DIR/index.jsonl` is derived from them. `Fights` is
//! the capture loop's side: it reads each record and hands it to the writer's thread without blocking. `Writer` does
//! all the file work, on that thread; it reads no clock (the caller gives the time of each write).

use crate::pulls::{content, file_for, hundredths};
use serde_json::{Value, json};
use std::collections::{HashMap, HashSet};
use std::fs::{self, OpenOptions};
use std::io::{self, Read, Seek, SeekFrom, Write};
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::mpsc::{self, Receiver, RecvTimeoutError, Sender, SyncSender, TrySendError};
use std::thread::{self, JoinHandle};
use std::time::Duration;

/// The records that wait for the writer; past them a record is dropped (docs/specs/449.md, section 3 D).
pub const QUEUE: usize = 300;
/// The wait before a failed write or a failed index line is tried again.
const RETRY: Duration = Duration::from_secs(5);
/// How long the reader's end waits for the writer's thread; a thread stuck in a file call is left after it.
const END_WAIT: Duration = Duration::from_secs(5);
/// The index's file name in the folder.
const INDEX: &str = "index.jsonl";

/// A fight record made whole on the strip.
#[derive(Clone, Debug, PartialEq)]
pub struct Record {
    /// The Unix time of the frame that made it whole: the line's `t` and its day file.
    pub t: f64,
    /// Object 10's `guid` then, or `null`.
    pub character: Value,
    pub key: String,
    /// The record's `rev`; 1 when it has none (a gap record).
    pub rev: u64,
    /// The record's JSON text as the strip gave it.
    pub text: String,
}

/// Why a record from the strip gets no line.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Unread {
    /// Format 254: too large for 64 chunks.
    TooLarge,
    /// Format 255, or a text that is no JSON object with a string `key` on one line.
    Bad,
}

impl Record {
    /// A record from object 30's format and text, made whole at `t` while `character` played.
    pub fn read(
        format: u8,
        text: Option<String>,
        t: f64,
        character: Value,
    ) -> Result<Record, Unread> {
        let text = match (format, text) {
            (0 | 1, Some(text)) => text,
            (254, _) => return Err(Unread::TooLarge),
            _ => return Err(Unread::Bad),
        };
        let (key, rev) = record_key(&text).ok_or(Unread::Bad)?;
        Ok(Record {
            t,
            character,
            key,
            rev,
            text,
        })
    }

    /// The line, its keys in the order of docs/FIGHTS.md. The record is its JSON text unchanged, so its SHA-256 is
    /// the one the game printed.
    fn line(&self, w: f64) -> String {
        format!(
            r#"{{"t":{},"w":{},"char":{},"key":{},"rev":{},"record":{}}}"#,
            hundredths(self.t),
            hundredths(w),
            self.character,
            Value::from(self.key.as_str()),
            self.rev,
            self.text
        )
    }

    /// Its `fight` event: its line is line `line` of `path`.
    fn event(&self, path: &Path, line: usize) -> Value {
        let (key, rev, who) = (&self.key, self.rev, &self.character);
        let file = path.display().to_string();
        json!({"kind": "fight", "key": key, "rev": rev, "char": who, "file": file, "line": line})
    }
}

/// What the writer says: a `fight` event for each line written, and the notes for stderr.
#[derive(Debug, Default, PartialEq)]
pub struct Said {
    pub events: Vec<Value>,
    pub notes: Vec<String>,
}

impl Said {
    fn is_empty(&self) -> bool {
        self.events.is_empty() && self.notes.is_empty()
    }
}

/// Appends one index line to the index: `append_line`, or a test's double of the file system.
pub type Append = fn(&Path, &str) -> io::Result<()>;

/// A day file as read at `ready`, kept up to date by each append since.
#[derive(Clone, Debug, Default)]
struct Day {
    /// Its lines, a last line with no newline included.
    lines: usize,
    /// Its last line lacks its newline.
    open: bool,
    /// The `(key, rev)` of its last line, when that line parses.
    last: Option<(String, u64)>,
}

/// The file work of `--fights`: what the day files hold, the index lines not written yet, and the failures said.
#[derive(Debug)]
pub struct Writer {
    dir: PathBuf,
    /// The day files were read whole, and nothing failed since.
    read: bool,
    /// Each key's highest `rev` in the day files: a record is written only above it.
    highest: HashMap<String, u64>,
    files: HashMap<PathBuf, Day>,
    /// The day lines' `(key, rev)` not yet known to be in the index, in file order.
    unindexed: Vec<(String, u64)>,
    /// The index's lines as read, and each line appended since; `None` until the index reads.
    index: Option<HashSet<(String, u64)>>,
    /// The record whose last write failed: its line may be in its day file now.
    pending: Option<(String, u64)>,
    append: Append,
    /// A failure of the day files was said; said again only after a line was written.
    failing: bool,
    /// A failure of the index was said; said again only after the index was written.
    index_failing: bool,
}

impl Writer {
    /// The writer of `dir`. It reads the day files at its first `ready`, the index at its first `tend`.
    pub fn open(dir: &Path) -> Writer {
        Writer {
            dir: dir.to_path_buf(),
            read: false,
            highest: HashMap::new(),
            files: HashMap::new(),
            unindexed: vec![],
            index: None,
            pending: None,
            append: append_line,
            failing: false,
            index_failing: false,
        }
    }

    /// The same writer, with `append` for its index lines.
    pub fn index_by(mut self, append: Append) -> Writer {
        self.append = append;
        self
    }

    /// Reads the day files whole when they are not read yet. False, said once, while a day file or the folder cannot
    /// be read: nothing is written then.
    pub fn ready(&mut self, said: &mut Said) -> bool {
        if self.read {
            return true;
        }
        match read_days(&self.dir) {
            Ok(days) => {
                (self.highest, self.files, self.unindexed) =
                    (days.highest, days.files, days.unindexed);
                self.read = true;
                true
            }
            Err(e) => {
                self.fail(said, &format!("the day files cannot be read: {e}"));
                false
            }
        }
    }

    /// Writes a record at Unix time `now`: its day line, then its index line. True when its line is in the day file
    /// (now or before); false when it must be tried again. An index line that fails waits in `unindexed`.
    pub fn write(&mut self, r: &Record, now: f64, said: &mut Said) -> bool {
        if !self.write_day(r, now, said) {
            return false;
        }
        self.tend(said);
        true
    }

    /// `write` without its index line: the day line and its event only.
    fn write_day(&mut self, r: &Record, now: f64, said: &mut Said) -> bool {
        if !self.ready(said) {
            return false;
        }
        let pair = (r.key.clone(), r.rev);
        if self.highest.get(&r.key).is_none_or(|&h| r.rev > h) {
            match self.append(r, now) {
                Ok((path, line)) => {
                    self.failing = false;
                    self.highest.insert(r.key.clone(), r.rev);
                    self.unindexed.push(pair);
                    said.events.push(r.event(&path, line));
                }
                Err(e) => {
                    // the file may hold part of the line now: read the day files again before the next try
                    self.read = false;
                    self.pending = Some(pair);
                    let why = format!("record {} rev {} was not written: {e}", r.key, r.rev);
                    self.fail(said, &why);
                    return false;
                }
            }
        } else if self.pending.as_ref() == Some(&pair) {
            // the failed write left the line, read again as its day file's last line: it is written now
            let path = file_for(&self.dir, r.t);
            if let Some(day) = self.files.get(&path)
                && day.last.as_ref() == Some(&pair)
            {
                self.failing = false;
                said.events.push(r.event(&path, day.lines));
            }
        }
        self.pending = None;
        true
    }

    /// True while the index is not read or a day line waits for its index line.
    fn index_due(&self) -> bool {
        self.index.is_none() || !self.unindexed.is_empty()
    }

    /// Reads the index when it is not read yet, then appends the index lines that wait, one at a time, each kept as
    /// written once it is. A failure is said once, until the index is written; nothing is appended to an index that
    /// cannot be read.
    pub fn tend(&mut self, said: &mut Said) {
        if !self.index_due() {
            return;
        }
        let path = self.dir.join(INDEX);
        if self.index.is_none() {
            match read_index(&path) {
                Ok(have) => self.index = Some(have),
                Err(e) => {
                    self.index_fail(said, &format!("the index cannot be read: {e}"));
                    return;
                }
            }
        }
        let Some(have) = self.index.as_mut() else {
            return;
        };
        let mut failed = None;
        for pair in &self.unindexed {
            if have.contains(pair) {
                continue;
            }
            if let Err(e) = (self.append)(&path, &index_line(&pair.0, pair.1)) {
                failed = Some(e);
                break;
            }
            have.insert(pair.clone());
        }
        self.unindexed.retain(|p| !have.contains(p));
        match failed {
            None => self.index_failing = false,
            Some(e) => {
                // the append may have written its line and not its newline: read the index again before the next try
                // (a whole line with no newline counts; the next append puts the newline first)
                self.index = None;
                self.index_fail(said, &format!("the index was not written: {e}"));
            }
        }
    }

    fn index_fail(&mut self, said: &mut Said, why: &str) {
        if !self.index_failing {
            self.index_failing = true;
            said.notes.push(format!(
                "--fights {}: {why}; no index line is written until it works, tried again each 5 s (said once)",
                self.dir.display()
            ));
        }
    }

    fn fail(&mut self, said: &mut Said, why: &str) {
        if !self.failing {
            self.failing = true;
            said.notes.push(format!(
                "--fights {}: {why}; nothing is written until it works, tried again each 5 s (said once)",
                self.dir.display()
            ));
        }
    }

    /// Appends the record's line to its day file (by its `t`), after a newline when the file's last line lacks one.
    /// The file and the line's number in it. Reads no file: the day files were read at `ready`.
    fn append(&mut self, r: &Record, now: f64) -> io::Result<(PathBuf, usize)> {
        fs::create_dir_all(&self.dir)?;
        let path = file_for(&self.dir, r.t);
        // a file not read at `ready` did not exist then (a new day)
        let day = self.files.get(&path).cloned().unwrap_or_default();
        let mut text = String::new();
        if day.open {
            text.push('\n');
        }
        text.push_str(&r.line(now));
        text.push('\n');
        let mut f = OpenOptions::new().create(true).append(true).open(&path)?;
        f.write_all(text.as_bytes())?;
        let last = Some((r.key.clone(), r.rev));
        let lines = day.lines + 1;
        let open = false;
        self.files.insert(path.clone(), Day { lines, open, last });
        Ok((path, lines))
    }
}

/// What the day files hold.
#[derive(Debug, Default)]
struct Days {
    highest: HashMap<String, u64>,
    files: HashMap<PathBuf, Day>,
    /// Every day line's `(key, rev)`, in file order: the index is checked for each.
    unindexed: Vec<(String, u64)>,
}

/// The index's `(key, rev)` lines; none when it does not exist. A line that does not parse is skipped.
fn read_index(path: &Path) -> io::Result<HashSet<(String, u64)>> {
    match fs::read(path) {
        Ok(b) => Ok(b.split(|&c| c == b'\n').filter_map(key_rev).collect()),
        Err(e) if e.kind() == io::ErrorKind::NotFound => Ok(HashSet::new()),
        Err(e) => Err(e),
    }
}

/// Reads every day file of `dir` (`YYYY-MM-DD.jsonl`) whole. A folder that does not exist holds none.
fn read_days(dir: &Path) -> io::Result<Days> {
    let mut names = vec![];
    match fs::read_dir(dir) {
        Ok(entries) => {
            for entry in entries {
                let name = entry?.file_name();
                if let Some(name) = name.to_str()
                    && is_day(name)
                {
                    names.push(name.to_string());
                }
            }
        }
        Err(e) if e.kind() == io::ErrorKind::NotFound => {}
        Err(e) => return Err(e),
    }
    names.sort();
    let mut days = Days::default();
    for name in names {
        let path = dir.join(name);
        let bytes = fs::read(&path)?;
        let breaks = bytes.iter().filter(|&&b| b == b'\n').count();
        let open = bytes.last().is_some_and(|&b| b != b'\n');
        let mut last = None;
        for line in bytes.split(|&b| b == b'\n').filter(|l| !l.is_empty()) {
            last = key_rev(line);
            if let Some((key, rev)) = last.clone() {
                let at = days.highest.entry(key.clone()).or_insert(rev);
                *at = (*at).max(rev);
                days.unindexed.push((key, rev));
            }
        }
        let lines = breaks + usize::from(open);
        days.files.insert(path, Day { lines, open, last });
    }
    Ok(days)
}

/// A day file's name: `YYYY-MM-DD.jsonl`.
fn is_day(name: &str) -> bool {
    name.len() == 16
        && name.ends_with(".jsonl")
        && name.as_bytes().get(..10).is_some_and(|d| {
            d.iter().enumerate().all(|(i, &b)| {
                if i == 4 || i == 7 {
                    b == b'-'
                } else {
                    b.is_ascii_digit()
                }
            })
        })
}

/// A record's key and rev (1 when it has none: a gap record). None for a text that is no JSON object with a string
/// `key`, or that holds a line break (it would break the line).
fn record_key(text: &str) -> Option<(String, u64)> {
    if text.contains(['\n', '\r']) {
        return None;
    }
    let v: Value = serde_json::from_str(text).ok()?;
    let key = v.get("key")?.as_str()?.to_string();
    let rev = match v.get("rev") {
        None | Some(Value::Null) => 1,
        Some(r) => r.as_u64()?,
    };
    Some((key, rev))
}

/// The key and rev of an index line or a day line; None for a line that does not parse.
fn key_rev(line: &[u8]) -> Option<(String, u64)> {
    let v: Value = serde_json::from_slice(line).ok()?;
    Some((v.get("key")?.as_str()?.to_string(), v.get("rev")?.as_u64()?))
}

fn index_line(key: &str, rev: u64) -> String {
    format!(r#"{{"key":{},"rev":{rev}}}"#, Value::from(key))
}

/// Appends `text` as lines of their own: after a newline when the file does not end with one.
pub(crate) fn append_line(path: &Path, text: &str) -> io::Result<()> {
    let mut f = OpenOptions::new()
        .create(true)
        .read(true)
        .append(true)
        .open(path)?;
    let len = f.metadata()?.len();
    let mut out = String::new();
    if len > 0 {
        let mut last = [0u8];
        f.seek(SeekFrom::Start(len - 1))?;
        f.read_exact(&mut last)?;
        if last[0] != b'\n' {
            out.push('\n');
        }
    }
    out.push_str(text);
    out.push('\n');
    f.write_all(out.as_bytes())
}

/// The capture loop's side of `--fights`: whose records come now, the counts, and the hand-off to the writer's
/// thread, which never blocks.
#[derive(Debug)]
pub struct Fights {
    dir: PathBuf,
    records: SyncSender<Record>,
    /// Dropped at the end: the writer's wait before a try again ends at once.
    stop: Sender<()>,
    said: Receiver<Said>,
    /// Disconnected when the writer's thread has ended.
    done: Receiver<()>,
    thread: Option<JoinHandle<()>>,
    /// Records handed to the writer.
    handed: u64,
    /// Records the writer has written (or found written).
    written: Arc<AtomicU64>,
    /// Object 10's `guid` in this strip session, `null` until it came (as `--pulls`).
    character: Value,
    /// The strip session of the last `state`.
    session: Value,
    /// Records the game sent as format 254 (too large for 64 chunks).
    pub too_large: u64,
    /// Records the game sent as format 255, or whose text is no record.
    pub bad: u64,
    /// Records dropped because `QUEUE` others waited for the writer, or the writer had stopped.
    pub dropped: u64,
}

impl Fights {
    /// Starts the writer's thread for `dir`. `clock` gives each line's `w`, the Unix time of its write.
    pub fn start(dir: &Path, clock: fn() -> f64) -> Fights {
        Fights::start_writer(Writer::open(dir), clock)
    }

    /// Starts the writer's thread with `writer` (a test gives it its own index append).
    pub fn start_writer(writer: Writer, clock: fn() -> f64) -> Fights {
        let dir = writer.dir.clone();
        let (records, inbox) = mpsc::sync_channel(QUEUE);
        let (stop, stopped) = mpsc::channel();
        let (out, said) = mpsc::channel();
        let (ended, done) = mpsc::channel::<()>();
        let written = Arc::new(AtomicU64::new(0));
        let count = Arc::clone(&written);
        // a thread that cannot start closes the records' channel: each record is then dropped and said
        let thread = thread::Builder::new()
            .name("fights".into())
            .spawn(move || {
                // dropped when the thread ends, however it ends: `end` waits for that
                let _ended = ended;
                run(writer, &inbox, &stopped, &out, clock, &count);
            })
            .ok();
        Fights {
            dir,
            records,
            stop,
            said,
            done,
            thread,
            handed: 0,
            written,
            character: Value::Null,
            session: Value::Null,
            too_large: 0,
            bad: 0,
            dropped: 0,
        }
    }

    /// One turn of the capture loop at Unix time `now`: the frame's events (object 10, a new strip session), then
    /// the fight records made whole in it, as (format, text), handed to the writer. Never waits. The notes for
    /// stderr: each record not readable, and each one dropped.
    pub fn hand(
        &mut self,
        events: &[Value],
        records: Vec<(u8, Option<String>)>,
        now: f64,
    ) -> Vec<String> {
        for event in events {
            self.see(event);
        }
        let mut notes = vec![];
        let dir = self.dir.display().to_string();
        for (format, text) in records {
            let record = match Record::read(format, text, now, self.character.clone()) {
                Ok(r) => r,
                Err(Unread::TooLarge) => {
                    self.too_large += 1;
                    notes.push(format!(
                        "--fights {dir}: a fight record too large for the strip (format 254, {} so far): it is in \
                         the game's saved data only",
                        self.too_large
                    ));
                    continue;
                }
                Err(Unread::Bad) => {
                    self.bad += 1;
                    notes.push(format!(
                        "--fights {dir}: a fight record that could not be read (format {format}, {} so far)",
                        self.bad
                    ));
                    continue;
                }
            };
            let (r, why) = match self.records.try_send(record) {
                Ok(()) => {
                    self.handed += 1;
                    continue;
                }
                Err(TrySendError::Full(r)) => (r, format!("{QUEUE} records wait for the writer")),
                Err(TrySendError::Disconnected(r)) => (r, "the writer has stopped".to_string()),
            };
            self.dropped += 1;
            notes.push(format!(
                "--fights {dir}: record {} rev {} dropped: {why} ({} dropped so far); the game sends it again",
                r.key, r.rev, self.dropped
            ));
        }
        notes
    }

    /// What the writer said since the last call: its `fight` events, each after its line, and its notes. Never
    /// waits.
    pub fn take(&mut self) -> Said {
        gather(&self.said)
    }

    /// The reader's end: the writer writes the records handed to it, unless a write fails (it then stops at once),
    /// and what it said comes back. The end waits 5 s at most: a writer stuck in a file call is left running. Records
    /// handed to it and not written are counted in a note.
    pub fn end(self) -> Said {
        let Fights {
            dir,
            records,
            stop,
            said,
            done,
            thread,
            handed,
            written,
            ..
        } = self;
        drop(records);
        drop(stop);
        // the thread never sends on `done`: it is disconnected when the thread ends
        let ended = !matches!(done.recv_timeout(END_WAIT), Err(RecvTimeoutError::Timeout));
        if ended && let Some(thread) = thread {
            // a writer that panicked has said all it could
            let _ = thread.join();
        }
        // a thread that has not ended (a file call that does not return) is left: its handle is dropped
        let mut all = gather(&said);
        let lost = handed.saturating_sub(written.load(Ordering::SeqCst));
        if lost > 0 {
            let how = if ended {
                "the writer stopped"
            } else {
                "the writer did not end within 5 s and is left running"
            };
            all.notes.push(format!(
                "--fights {}: {how}; {lost} records handed to it were not written",
                dir.display()
            ));
        }
        all
    }

    /// Whose records come now: a new strip session forgets the character until its object 10 (as `--pulls`).
    fn see(&mut self, event: &Value) {
        match event["kind"].as_str() {
            Some("state") if event["session"] != self.session => {
                if !self.session.is_null() {
                    self.character = Value::Null;
                }
                self.session = event["session"].clone();
            }
            Some("object") if event["id"] == 10 => {
                if let Some(who) = content(event) {
                    self.character = who["guid"].clone();
                }
            }
            _ => {}
        }
    }
}

/// All the writer said that waits in `said`, without waiting.
fn gather(said: &Receiver<Said>) -> Said {
    let mut all = Said::default();
    for s in said.try_iter() {
        all.events.extend(s.events);
        all.notes.extend(s.notes);
    }
    all
}

/// The writer's thread: reads the day files and mends the index at its start, then writes each record as it comes,
/// one at a time. A record that fails is tried again each 5 s, and no other is taken meanwhile, so the queue fills
/// and the capture loop drops what comes past it. A waiting index line is tried again each 5 s.
fn run(
    mut writer: Writer,
    inbox: &Receiver<Record>,
    stopped: &Receiver<()>,
    out: &Sender<Said>,
    clock: fn() -> f64,
    written: &AtomicU64,
) {
    let mut said = Said::default();
    if writer.ready(&mut said) {
        writer.tend(&mut said);
    }
    loop {
        if !said.is_empty() && out.send(std::mem::take(&mut said)).is_err() {
            return;
        }
        // while the day files are not read or the index is due, try again each 5 s with no record too
        let next = if writer.read && !writer.index_due() {
            inbox.recv().map_err(|_| RecvTimeoutError::Disconnected)
        } else {
            inbox.recv_timeout(RETRY)
        };
        let record = match next {
            Ok(r) => r,
            Err(RecvTimeoutError::Timeout) => {
                if writer.ready(&mut said) {
                    writer.tend(&mut said);
                }
                continue;
            }
            Err(RecvTimeoutError::Disconnected) => return,
        };
        while !writer.write_day(&record, clock(), &mut said) {
            if !said.is_empty() && out.send(std::mem::take(&mut said)).is_err() {
                return;
            }
            // the reader's end drops `stop`: the wait ends at once
            if !matches!(stopped.recv_timeout(RETRY), Err(RecvTimeoutError::Timeout)) {
                return;
            }
        }
        // the record is written: count it and send its event before any index work, which may stall
        written.fetch_add(1, Ordering::SeqCst);
        if !said.is_empty() && out.send(std::mem::take(&mut said)).is_err() {
            return;
        }
        writer.tend(&mut said);
    }
}
