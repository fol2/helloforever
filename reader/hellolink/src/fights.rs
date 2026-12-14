//! `--fights DIR`: one JSON line for each new revision of a fight record (object 30, #449; docs/FIGHTS.md), the
//! index of what was written (`DIR/index.jsonl`), and the retry of a failed append. `Fights` reads no clock: the
//! caller gives the Unix time of each turn. The folder is the only part of the file system it touches.

use crate::pulls::{content, file_for, hundredths};
use serde_json::{Value, json};
use std::collections::{HashMap, VecDeque};
use std::fs::{self, OpenOptions};
use std::io::{self, Read, Seek, SeekFrom, Write};
use std::path::{Path, PathBuf};

/// The most records that wait for a write; past it the oldest is dropped (docs/specs/449.md, section 3 D).
pub const WAITING_MAX: usize = 300;
/// Seconds between two tries of a failed write.
pub const RETRY: f64 = 5.0;
/// The index's file name in the folder.
const INDEX: &str = "index.jsonl";

/// A record that waits for its line.
#[derive(Debug)]
struct Line {
    /// The Unix time of the frame that made the record whole: the line's `t` and its day file.
    t: f64,
    character: Value,
    key: String,
    rev: u64,
    /// The record's JSON text as it came from the strip.
    record: String,
}

impl Line {
    /// The line's text, its keys in the order of docs/FIGHTS.md. The record is the JSON text unchanged, so its
    /// SHA-256 is the one the game printed.
    fn text(&self, w: f64) -> String {
        format!(
            r#"{{"t":{},"w":{},"char":{},"key":{},"rev":{},"record":{}}}"#,
            hundredths(self.t),
            hundredths(w),
            self.character,
            Value::from(self.key.as_str()),
            self.rev,
            self.record
        )
    }
}

/// What a turn says: a `fight` event for each line written, and the notes for stderr.
#[derive(Debug, Default, PartialEq)]
pub struct Said {
    pub events: Vec<Value>,
    pub notes: Vec<String>,
}

/// The fight records of a run of the reader: the index, the records that wait for a write, and the counts.
#[derive(Debug)]
pub struct Fights {
    dir: PathBuf,
    /// Each key's highest rev written.
    index: HashMap<String, u64>,
    /// The records not written yet, oldest first.
    waiting: VecDeque<Line>,
    /// No write is tried before this Unix time (a failed write waits RETRY).
    next_try: f64,
    /// A failed write was said; it is said again only after a write that worked.
    failing: bool,
    /// Object 10's `guid` in this strip session, `null` until it came (as `--pulls`).
    character: Value,
    /// The strip session of the last `state`.
    session: Value,
    /// Records the game sent as format 254 (too large for 64 chunks).
    pub too_large: u64,
    /// Records the game sent as format 255, or whose text is no record.
    pub bad: u64,
    /// Records dropped because WAITING_MAX others waited.
    pub dropped: u64,
}

impl Fights {
    /// The writer of `dir`: its index read whole (a line that does not parse is skipped), and the last line of the
    /// newest day file put in the index when the index lacks it (its index line was not written). A folder that
    /// cannot be read gives an empty index.
    pub fn open(dir: &Path) -> Fights {
        let mut index: HashMap<String, u64> = HashMap::new();
        let text = fs::read_to_string(dir.join(INDEX)).unwrap_or_default();
        for (key, rev) in text.lines().filter_map(key_rev) {
            let at = index.entry(key).or_insert(rev);
            *at = (*at).max(rev);
        }
        if let Some((key, rev)) = newest_line(dir).as_deref().and_then(key_rev)
            && index.get(&key).is_none_or(|&r| r < rev)
        {
            // a failure here leaves the same line newest: the next start tries again
            let _ = append_line(&dir.join(INDEX), &index_line(&key, rev));
            index.insert(key, rev);
        }
        Fights {
            dir: dir.to_path_buf(),
            index,
            waiting: VecDeque::new(),
            next_try: 0.0,
            failing: false,
            character: Value::Null,
            session: Value::Null,
            too_large: 0,
            bad: 0,
            dropped: 0,
        }
    }

    /// The records that wait for a write.
    pub fn waiting(&self) -> usize {
        self.waiting.len()
    }

    /// One turn at Unix time `now`: the frame's events (object 10, a new strip session), the fight records made
    /// whole in it, as (format, text), then the writes that are due, oldest first.
    pub fn turn(&mut self, events: &[Value], records: Vec<(u8, Option<String>)>, now: f64) -> Said {
        let mut said = Said::default();
        for event in events {
            self.take(event);
        }
        for (format, text) in records {
            said.notes.extend(self.put(format, text, now));
        }
        self.write(now, &mut said);
        said
    }

    /// Whose records come now: a new session forgets the character until its object 10 (as `--pulls`).
    fn take(&mut self, event: &Value) {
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

    /// Puts a record in the queue when its rev is higher than every rev of its key written or waiting; counts a
    /// record that is too large or not readable. A note when something was counted or dropped.
    fn put(&mut self, format: u8, text: Option<String>, t: f64) -> Option<String> {
        let record = match (format, text) {
            (0 | 1, Some(text)) => text,
            (254, _) => {
                self.too_large += 1;
                return Some(format!(
                    "--fights {}: a fight record too large for the strip (format 254, {} so far): it is in the \
                     game's saved data only",
                    self.dir.display(),
                    self.too_large
                ));
            }
            (format, _) => {
                self.bad += 1;
                return Some(format!(
                    "--fights {}: a fight record the game could not send (format {format}, {} so far)",
                    self.dir.display(),
                    self.bad
                ));
            }
        };
        let Some((key, rev)) = record_key(&record) else {
            self.bad += 1;
            return Some(format!(
                "--fights {}: a fight record that is no JSON object with a key on one line ({} so far)",
                self.dir.display(),
                self.bad
            ));
        };
        let highest = self
            .waiting
            .iter()
            .filter(|l| l.key == key)
            .map(|l| l.rev)
            .chain(self.index.get(&key).copied())
            .max();
        if highest.is_some_and(|r| rev <= r) {
            return None;
        }
        self.waiting.push_back(Line {
            t,
            character: self.character.clone(),
            key,
            rev,
            record,
        });
        if self.waiting.len() <= WAITING_MAX {
            return None;
        }
        let old = self.waiting.pop_front()?;
        self.dropped += 1;
        Some(format!(
            "--fights {}: record {} rev {} dropped: {WAITING_MAX} records wait for a write ({} dropped so far)",
            self.dir.display(),
            old.key,
            old.rev,
            self.dropped
        ))
    }

    /// Writes the waiting records, oldest first, until one fails; after a failure the next try is RETRY later. A
    /// failure is said once, until a write works again.
    fn write(&mut self, now: f64, said: &mut Said) {
        if now < self.next_try {
            return;
        }
        while let Some(line) = self.waiting.front() {
            match append(&self.dir, line, now) {
                Ok((path, n)) => {
                    self.index.insert(line.key.clone(), line.rev);
                    let file = path.display().to_string();
                    let (key, rev, who) = (&line.key, line.rev, &line.character);
                    let event = json!({"kind": "fight", "key": key, "rev": rev, "char": who, "file": file, "line": n});
                    said.events.push(event);
                    self.failing = false;
                    self.waiting.pop_front();
                }
                Err(e) => {
                    self.next_try = now + RETRY;
                    if !self.failing {
                        self.failing = true;
                        said.notes.push(format!(
                            "--fights {}: a record was not written; tried again each {RETRY} s (said once): {e}",
                            self.dir.display()
                        ));
                    }
                    return;
                }
            }
        }
    }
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

/// The key and rev of an index line or a record line; None for a line that does not parse.
fn key_rev(line: &str) -> Option<(String, u64)> {
    let v: Value = serde_json::from_str(line).ok()?;
    Some((v["key"].as_str()?.to_string(), v["rev"].as_u64()?))
}

fn index_line(key: &str, rev: u64) -> String {
    format!(r#"{{"key":{},"rev":{rev}}}"#, Value::from(key))
}

/// The last line that is not empty of the newest day file (`YYYY-MM-DD.jsonl`) in `dir`.
fn newest_line(dir: &Path) -> Option<String> {
    let newest = fs::read_dir(dir)
        .ok()?
        .filter_map(|e| e.ok()?.file_name().into_string().ok())
        .filter(|n| {
            n.len() == 16 && n.ends_with(".jsonl") && n.starts_with(|c: char| c.is_ascii_digit())
        })
        .max()?;
    let text = fs::read_to_string(dir.join(newest)).ok()?;
    text.lines().rfind(|l| !l.is_empty()).map(str::to_string)
}

/// Appends a record's line to its day file (by its `t`), then its index line, creating the folder. When the file's
/// last line is already this key and rev (a write that failed after it), the line counts as written and gets its
/// newline if it lacks one; else a file that does not end with a newline gets one first, so a half line stays
/// alone. The file and the line's number in it.
fn append(dir: &Path, line: &Line, w: f64) -> io::Result<(PathBuf, usize)> {
    fs::create_dir_all(dir)?;
    let path = file_for(dir, line.t);
    // ponytail: the day file is read whole at each write (a day is some MB at most); keep its length and last
    // line in memory if that ever costs
    let old = match fs::read(&path) {
        Ok(bytes) => bytes,
        Err(e) if e.kind() == io::ErrorKind::NotFound => vec![],
        Err(e) => return Err(e),
    };
    let breaks = old.iter().filter(|&&b| b == b'\n').count();
    let open = old.last().is_some_and(|&b| b != b'\n');
    let same = old
        .split(|&b| b == b'\n')
        .rfind(|l| !l.is_empty())
        .and_then(|l| serde_json::from_slice::<Value>(l).ok())
        .is_some_and(|v| v["key"] == line.key.as_str() && v["rev"] == line.rev);
    let mut text = String::new();
    if open {
        text.push('\n');
    }
    if !same {
        text.push_str(&line.text(w));
        text.push('\n');
    }
    if !text.is_empty() {
        let mut f = OpenOptions::new().create(true).append(true).open(&path)?;
        f.write_all(text.as_bytes())?;
        f.flush()?;
    }
    append_line(&dir.join(INDEX), &index_line(&line.key, line.rev))?;
    Ok((path, breaks + usize::from(open) + usize::from(!same)))
}

/// Appends `text` as a line of its own: after a newline when the file does not end with one.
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
    f.write_all(out.as_bytes())?;
    f.flush()
}
