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
use std::sync::mpsc::{self, Receiver, RecvTimeoutError, Sender, SyncSender, TrySendError};
use std::thread::{self, JoinHandle};
use std::time::Duration;

/// The records that wait for the writer; past them a record is dropped (docs/specs/449.md, section 3 D).
pub const QUEUE: usize = 300;
/// The wait before a failed write or a failed index line is tried again.
const RETRY: Duration = Duration::from_secs(5);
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

/// The file work of `--fights`: what the day files hold, the index lines not written yet, and the failures said.
#[derive(Debug)]
pub struct Writer {
    dir: PathBuf,
    /// The day files were read whole, and nothing failed since.
    read: bool,
    /// Each key's highest `rev` in the day files: a record is written only above it.
    highest: HashMap<String, u64>,
    /// Each day file: its lines, and whether its last line lacks its newline.
    files: HashMap<PathBuf, (usize, bool)>,
    /// The index lines not written yet, oldest first.
    lacking: Vec<(String, u64)>,
    /// A failure of the day files was said; said again only after a line was written.
    failing: bool,
    /// A failure of the index was said; said again only after the index was written.
    index_failing: bool,
}

impl Writer {
    /// The writer of `dir`. It reads the day files at its first `ready`.
    pub fn open(dir: &Path) -> Writer {
        Writer {
            dir: dir.to_path_buf(),
            read: false,
            highest: HashMap::new(),
            files: HashMap::new(),
            lacking: vec![],
            failing: false,
            index_failing: false,
        }
    }

    /// Reads the day files whole when they are not read yet, and finds the index lines the index lacks. False, said
    /// once, while a day file or the folder cannot be read: nothing is written then.
    pub fn ready(&mut self, said: &mut Said) -> bool {
        if self.read {
            return true;
        }
        match read_days(&self.dir) {
            Ok(days) => {
                (self.highest, self.files, self.lacking) = (days.highest, days.files, days.lacking);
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
    /// (now or before); false when it must be tried again. An index line that fails waits in `lacking`.
    pub fn write(&mut self, r: &Record, now: f64, said: &mut Said) -> bool {
        if !self.ready(said) {
            return false;
        }
        if self.highest.get(&r.key).is_none_or(|&h| r.rev > h) {
            match self.append(r, now) {
                Ok((path, line)) => {
                    self.failing = false;
                    self.highest.insert(r.key.clone(), r.rev);
                    self.lacking.push((r.key.clone(), r.rev));
                    let (key, rev, who) = (&r.key, r.rev, &r.character);
                    let file = path.display().to_string();
                    let event = json!({"kind": "fight", "key": key, "rev": rev, "char": who, "file": file, "line": line});
                    said.events.push(event);
                }
                Err(e) => {
                    // the file may hold part of the line now: read the day files again before the next try
                    self.read = false;
                    let why = format!("record {} rev {} was not written: {e}", r.key, r.rev);
                    self.fail(said, &why);
                    return false;
                }
            }
        }
        self.tend(said);
        true
    }

    /// True while an index line waits.
    pub fn index_due(&self) -> bool {
        !self.lacking.is_empty()
    }

    /// Appends the index lines that wait. A failure is said once, until the index is written.
    pub fn tend(&mut self, said: &mut Said) {
        if self.lacking.is_empty() {
            return;
        }
        let lines: Vec<String> = self
            .lacking
            .iter()
            .map(|(k, r)| index_line(k, *r))
            .collect();
        match append_line(&self.dir.join(INDEX), &lines.join("\n")) {
            Ok(()) => {
                self.lacking.clear();
                self.index_failing = false;
            }
            Err(e) if !self.index_failing => {
                self.index_failing = true;
                said.notes.push(format!(
                    "--fights {}: the index was not written; written again from the day files each 5 s (said \
                     once): {e}",
                    self.dir.display()
                ));
            }
            Err(_) => {}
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
        let (lines, open) = self.files.get(&path).copied().unwrap_or((0, false));
        let mut text = String::new();
        if open {
            text.push('\n');
        }
        text.push_str(&r.line(now));
        text.push('\n');
        let mut f = OpenOptions::new().create(true).append(true).open(&path)?;
        f.write_all(text.as_bytes())?;
        self.files.insert(path.clone(), (lines + 1, false));
        Ok((path, lines + 1))
    }
}

/// What the day files hold.
#[derive(Debug, Default)]
struct Days {
    highest: HashMap<String, u64>,
    files: HashMap<PathBuf, (usize, bool)>,
    /// The day lines' `(key, rev)` that the index lacks, in file order.
    lacking: Vec<(String, u64)>,
}

/// Reads every day file of `dir` (`YYYY-MM-DD.jsonl`) whole, and the index. A folder that does not exist holds
/// none. An index that cannot be read lacks every line: it is derived, so its lines are written again.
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
    let mut pairs = vec![];
    for name in names {
        let path = dir.join(name);
        let bytes = fs::read(&path)?;
        let breaks = bytes.iter().filter(|&&b| b == b'\n').count();
        let open = bytes.last().is_some_and(|&b| b != b'\n');
        days.files.insert(path, (breaks + usize::from(open), open));
        for (key, rev) in bytes.split(|&b| b == b'\n').filter_map(key_rev) {
            let at = days.highest.entry(key.clone()).or_insert(rev);
            *at = (*at).max(rev);
            pairs.push((key, rev));
        }
    }
    let have: HashSet<(String, u64)> = fs::read(dir.join(INDEX))
        .map(|b| b.split(|&c| c == b'\n').filter_map(key_rev).collect())
        .unwrap_or_default();
    days.lacking = pairs.into_iter().filter(|p| !have.contains(p)).collect();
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
fn append_line(path: &Path, text: &str) -> io::Result<()> {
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
    thread: Option<JoinHandle<()>>,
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
        let (records, inbox) = mpsc::sync_channel(QUEUE);
        let (stop, stopped) = mpsc::channel();
        let (out, said) = mpsc::channel();
        let writer = Writer::open(dir);
        // a thread that cannot start closes the records' channel: each record is then dropped and said
        let thread = thread::Builder::new()
            .name("fights".into())
            .spawn(move || run(writer, &inbox, &stopped, &out, clock))
            .ok();
        Fights {
            dir: dir.to_path_buf(),
            records,
            stop,
            said,
            thread,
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
                Ok(()) => continue,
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
    /// and what it said comes back.
    pub fn end(self) -> Said {
        let Fights {
            records,
            stop,
            said,
            thread,
            ..
        } = self;
        drop(records);
        drop(stop);
        if let Some(thread) = thread {
            // a writer that panicked has said all it could
            let _ = thread.join();
        }
        gather(&said)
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
) {
    let mut said = Said::default();
    if writer.ready(&mut said) {
        writer.tend(&mut said);
    }
    loop {
        if !said.is_empty() && out.send(std::mem::take(&mut said)).is_err() {
            return;
        }
        let next = if writer.index_due() {
            inbox.recv_timeout(RETRY)
        } else {
            inbox.recv().map_err(|_| RecvTimeoutError::Disconnected)
        };
        let record = match next {
            Ok(r) => r,
            Err(RecvTimeoutError::Timeout) => {
                writer.tend(&mut said);
                continue;
            }
            Err(RecvTimeoutError::Disconnected) => return,
        };
        while !writer.write(&record, clock(), &mut said) {
            if !said.is_empty() && out.send(std::mem::take(&mut said)).is_err() {
                return;
            }
            // the reader's end drops `stop`: the wait ends at once
            if !matches!(stopped.recv_timeout(RETRY), Err(RecvTimeoutError::Timeout)) {
                return;
            }
        }
    }
}
