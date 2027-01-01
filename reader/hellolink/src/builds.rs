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
    /// The version of each saved file that was read.
    read: HashMap<PathBuf, Stamp>,
    /// The last failure said, so that it is said once.
    said: Option<String>,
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
            read: HashMap::new(),
            said: None,
        }
    }

    /// Copies what the saved files that changed have and the copy has not, at Unix time `now`. The notes for stderr.
    pub fn turn(&mut self, now: f64) -> Vec<String> {
        let mut notes = vec![];
        for path in self.saved() {
            let Err(e) = self.take(&path, now) else {
                continue;
            };
            if self.said.as_ref() != Some(&e) {
                notes.push(format!("{}: {e}", self.file.display()));
                self.said = Some(e);
            }
        }
        notes
    }

    /// The saved files of each account, the last one but one first.
    fn saved(&self) -> Vec<PathBuf> {
        let Some(Ok(accounts)) = self.accounts.as_ref().map(fs::read_dir) else {
            return vec![];
        };
        let mut out: Vec<PathBuf> = accounts
            .flatten()
            .flat_map(|a| {
                ["HelloForever.lua.bak", "HelloForever.lua"]
                    .map(|f| a.path().join("SavedVariables").join(f))
            })
            .filter(|p| p.is_file())
            .collect();
        out.sort_by_key(|p| p.extension().is_some_and(|e| e == "lua"));
        out
    }

    fn take(&mut self, path: &Path, now: f64) -> Result<(), String> {
        let why = |e: io::Error| format!("{}: {e}", path.display());
        let meta = fs::metadata(path).map_err(why)?;
        // taken before the read: a file that changes during it is read again
        let stamp = (meta.modified().map_err(why)?, meta.len());
        if self.read.get(path) == Some(&stamp) {
            return Ok(());
        }
        let builds = match crate::history::builds(&fs::read(path).map_err(why)?) {
            Ok(builds) => builds,
            Err(e) => {
                // the same bytes give the same failure: wait for the next version
                self.read.insert(path.to_path_buf(), stamp);
                return Err(format!("{}: {e}", path.display()));
            }
        };
        let failed = |e: io::Error| format!("not written: {e}");
        if self.known.is_none() {
            self.known = Some(read_known(&self.file).map_err(failed)?);
        }
        let known = self.known.get_or_insert_default();
        let (mut keys, mut lines) = (HashSet::new(), vec![]);
        for mut build in builds {
            let Some(key) = key_of(&build) else { continue };
            if known.contains(&key) || !keys.insert(key) {
                continue;
            }
            build["t"] = now.into();
            lines.push(build.to_string());
        }
        if !lines.is_empty() {
            let wrote = self
                .file
                .parent()
                .map_or(Ok(()), fs::create_dir_all)
                .and_then(|()| crate::fights::append_line(&self.file, &lines.join("\n")));
            if let Err(e) = wrote {
                self.known = None; // some of the lines may be there
                return Err(failed(e));
            }
            known.extend(keys);
        }
        self.read.insert(path.to_path_buf(), stamp);
        self.said = None;
        Ok(())
    }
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
