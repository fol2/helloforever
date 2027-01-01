//! `builds.jsonl` in the `--fights` folder (docs/FIGHTS.md): each gear, talents, pet, sheet and auras record that a
//! fight names by its hash. The strip never carries them, and the add-on keeps only the latest: they are copied
//! here, once each, from the saved file, which the game writes at a logout or a `/reload`.

use serde_json::Value;
use std::collections::{HashMap, HashSet};
use std::io::{self, Write};
use std::path::{Path, PathBuf};
use std::sync::mpsc::{self, RecvTimeoutError, Sender};
use std::time::{Duration, SystemTime};
use std::{fs, thread};

/// How often the saved files' dates are looked at.
const EVERY: Duration = Duration::from_secs(5);
/// The file, beside the day files.
const FILE: &str = "builds.jsonl";

/// What tells one version of a saved file from the next: its date and its size.
type Stamp = (SystemTime, u64);
/// A record's character (a GUID, when known) and id.
type Key = (Option<String>, String);

/// The copy: what it holds, and what was read.
#[derive(Debug)]
pub struct Archive {
    file: PathBuf,
    /// The game's `WTF/Account`; None when the AddOns folder has no such place.
    accounts: Option<PathBuf>,
    /// What `file` holds; None until it is read, and again after a failed write.
    known: Option<HashSet<Key>>,
    /// Records read and not yet known to be in `file`, in the order read.
    pending: Vec<(Key, Value)>,
    /// The version of each saved file that was read.
    read: HashMap<PathBuf, Stamp>,
    /// Each path's failure, said once until the path works again.
    failing: HashMap<PathBuf, String>,
}

impl Archive {
    /// The copy in `dir` of the saved files that belong to the game's `addons` folder.
    pub fn open(dir: &Path, addons: &Path) -> Archive {
        Archive {
            file: dir.join(FILE),
            accounts: addons
                .parent()
                .and_then(Path::parent)
                .map(|game| game.join("WTF/Account")),
            known: None,
            pending: vec![],
            read: HashMap::new(),
            failing: HashMap::new(),
        }
    }

    /// Copies what the saved files that changed have and the copy has not, at Unix time `now`. The notes for stderr.
    pub fn turn(&mut self, now: f64) -> Vec<String> {
        let mut notes = vec![];
        if let Some(accounts) = self.accounts.clone() {
            let (saved, done) = match saved(&accounts) {
                Ok(saved) => (saved, Ok(())),
                Err(e) => (vec![], Err(e.to_string())),
            };
            self.say(&accounts, done, &mut notes);
            for path in saved {
                if let Some(done) = self.take(&path) {
                    self.say(&path, done, &mut notes);
                }
            }
        }
        let wrote = self.write(now).map_err(|e| format!("not written: {e}"));
        let file = self.file.clone();
        self.say(&file, wrote, &mut notes);
        notes
    }

    fn say(&mut self, path: &Path, done: Result<(), String>, notes: &mut Vec<String>) {
        match done {
            Ok(()) => {
                self.failing.remove(path);
            }
            Err(e) => {
                if self.failing.get(path) != Some(&e) {
                    notes.push(format!("{}: {e}", path.display()));
                    self.failing.insert(path.to_path_buf(), e);
                }
            }
        }
    }

    /// Reads a saved file into `pending`; None when it is the version last read, or is gone.
    fn take(&mut self, path: &Path) -> Option<Result<(), String>> {
        let stamp = |m: fs::Metadata| Ok((m.modified()?, m.len()));
        // taken before the read: a file that changes during it is read again
        let stamp: Stamp = match fs::metadata(path).and_then(stamp) {
            Err(e) if e.kind() == io::ErrorKind::NotFound => return None,
            Err(e) => return Some(Err(e.to_string())),
            Ok(stamp) => stamp,
        };
        if self.read.get(path) == Some(&stamp) {
            return None;
        }
        let bytes = match fs::read(path) {
            Ok(bytes) => bytes,
            Err(e) => return Some(Err(e.to_string())),
        };
        // also when it cannot be parsed: the same bytes fail the same way
        self.read.insert(path.to_path_buf(), stamp);
        Some(crate::history::builds(&bytes).map(|builds| {
            let keyed = builds.into_iter().filter_map(|b| Some((key_of(&b)?, b)));
            self.pending.extend(keyed);
        }))
    }

    /// Appends the records of `pending` that `file` lacks. After a failure they wait for the next turn, whatever
    /// becomes of the saved files.
    fn write(&mut self, now: f64) -> io::Result<()> {
        if self.pending.is_empty() {
            return Ok(());
        }
        if self.known.is_none() {
            self.known = Some(read_known(&self.file)?);
        }
        let known = self.known.get_or_insert_default();
        self.pending.retain(|(key, _)| known.insert(key.clone()));
        if let Some(dir) = self.file.parent()
            && !self.pending.is_empty()
        {
            let line = |(_, build): &(Key, Value)| {
                let mut build = build.clone();
                build["t"] = now.into();
                build.to_string()
            };
            let lines: Vec<String> = self.pending.iter().map(line).collect();
            let wrote = fs::create_dir_all(dir)
                .and_then(|()| crate::fights::append_line(&self.file, &lines.join("\n")));
            if wrote.is_err() {
                self.known = None; // some of the lines may be there: read it again
                return wrote;
            }
        }
        self.pending.clear();
        Ok(())
    }
}

/// The places of the saved files of each account, the last version but one first. Whether each is there is not
/// known yet.
fn saved(accounts: &Path) -> io::Result<Vec<PathBuf>> {
    let entries = match fs::read_dir(accounts) {
        Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(vec![]),
        entries => entries?,
    };
    let dirs: Vec<PathBuf> = entries
        .map(|e| Ok(e?.path()))
        .filter(|d| !d.as_ref().is_ok_and(|d| d.is_file()))
        .collect::<io::Result<_>>()?;
    Ok(["HelloForever.lua.bak", "HelloForever.lua"]
        .iter()
        .flat_map(|f| dirs.iter().map(move |d| d.join("SavedVariables").join(f)))
        .collect())
}

/// The records the copy holds; a line that is not whole holds none.
fn read_known(file: &Path) -> io::Result<HashSet<Key>> {
    let bytes = match fs::read(file) {
        Err(e) if e.kind() == io::ErrorKind::NotFound => vec![],
        read => read?,
    };
    Ok(bytes
        .split(|&b| b == b'\n')
        .filter_map(|line| key_of(&serde_json::from_slice(line).ok()?))
        .collect())
}

fn key_of(line: &Value) -> Option<Key> {
    let text = |k: &str| line.get(k).and_then(Value::as_str).map(str::to_string);
    Some((text("char"), text("id")?))
}

/// Keeps the copy up to date on a thread of its own, until what it gives is dropped. A write that the reader's end
/// cuts short leaves a half line, and the next run writes that record again.
pub fn start(dir: &Path, addons: &Path, clock: fn() -> f64) -> Sender<()> {
    let (stop, stopped) = mpsc::channel();
    let mut archive = Archive::open(dir, addons);
    let run = move || loop {
        for note in archive.turn(clock()) {
            // not eprintln!: it panics when stderr cannot be written
            let _ = writeln!(io::stderr(), "{note}");
        }
        if stopped.recv_timeout(EVERY) != Err(RecvTimeoutError::Timeout) {
            return;
        }
    };
    if let Err(e) = thread::Builder::new().name("builds".into()).spawn(run) {
        let _ = writeln!(io::stderr(), "{FILE}: not kept: {e}");
    }
    stop
}
