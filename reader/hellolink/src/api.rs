//! The reader's local HTTP API, as tools/strip_api.py (docs/STRIP.md, section 10): one
//! reader, any number of local programs.
//!
//! ```text
//! GET /state    the present: the last state, the last levels, the last of each object,
//!               the row's condition and the age of the state in seconds
//!               (and `trade`, the trade block, once a trade frame came), and last the reader's
//!               start and the age of the follow loop's last beat (`Api::beat`)
//! GET /events   server-sent events, `data: <JSON>` and an empty line: first the present
//!               (`{"kind": "snapshot", ...}`, what /state gives), then every event after
//!               it, the JSON that `watch --json` prints; nothing is missed in between
//! GET /clients  the /events clients now, each one's id, age, events written and events behind;
//!               each client's join and end are noted too, a line each (`Api::start_noted`)
//! GET /trade/scan  the last complete trade scan (docs/plans/414-T2.md, step 7); 404 before one
//! GET /trade/owned the newest complete owned list (docs/specs/414-strip.md, section 8); with
//!               ?seq=N the newest held list an `owned` command of that seq made; 404 without one
//! GET /merchant the last whole merchant read (#481, docs/STRIP.md, section 10); 404 before one
//! GET /frames   the frames of the game's window (#409, src/frames.rs): the capability, the
//!               order (or null), saving, strip_dropped and the reason
//! POST /frames/start?every=&scale=&seconds=&cap=&dir=   a new order (409 with the capability
//!               off or a folder that holds a recording); POST /frames/stop
//! GET /band     the last strip frame as received, header and pixels (404 before one; the
//!               first GET after 5 s without one is 404 too: from it on, frames keep their bytes)
//! ```
//!
//! Read-only but for the frames order, and for this computer only: it listens on 127.0.0.1,
//! sends no CORS header (a web page in a browser cannot read the answer) and refuses a request
//! whose Host is not this server (a web page that points its own name at 127.0.0.1), and a POST
//! that has an Origin (a web page cannot start frames into a folder of its choice). The API
//! keeps nothing on disk.
//! HTTP/1.0, as Python's server: one request a connection.

use crate::frames::Orders;
use crate::rows::dumps;
use crate::trade_state::{OwnedList, Scan, owned_json, scan_json};
use crate::watch::KEY_OLD;
use serde_json::{Map, Value, json};
use std::io::{self, Read, Write};
use std::net::{TcpListener, TcpStream};
use std::sync::atomic::{AtomicBool, AtomicU8, AtomicU64, Ordering};
use std::sync::mpsc::{self, RecvTimeoutError, SyncSender, TrySendError};
use std::sync::{Arc, Mutex, MutexGuard};
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant};

/// Events a client may be behind before it is dropped.
pub const QUEUE: usize = 1000;
/// Seconds without an event before a comment line is sent.
pub const HEARTBEAT: f64 = 15.0;
/// Seconds a client gets for one read or write, on every route.
pub const SEND_WAIT: f64 = 10.0;
const NAMES: [&str; 2] = ["127.0.0.1", "localhost"];
/// Bytes of a request's head, at most (Python's line limit is 65536).
const HEAD_MAX: u64 = 65536;

type Event = Arc<Value>;

/// What an /events client's thread and `tell` share: the events told to it (put in its queue) and
/// written, and why it ends (0 while it does not).
#[derive(Default)]
struct Client {
    told: AtomicU64,
    written: AtomicU64,
    end: AtomicU8,
    /// Events behind when `tell` dropped it: its queue full then, and any in its write.
    behind: AtomicU64,
}
/// Why a client ends: `tell` found its queue full, or the reader closes the API. Any other end
/// is the client's: a write that failed.
const DROPPED: u8 = 1;
const CLOSED: u8 = 2;

/// One /events client: its queue (None wakes it to leave), when it joined, and what it shares.
struct Listener {
    id: u64,
    since: Instant,
    tx: SyncSender<Option<Event>>,
    client: Arc<Client>,
}

impl Listener {
    /// Tells the client's thread to end (the first reason stays), and wakes it when it waits for
    /// an event.
    fn leave(&self, why: u8) {
        let _ = self
            .client
            .end
            .compare_exchange(0, why, Ordering::Relaxed, Ordering::Relaxed);
        let _ = self.tx.try_send(None); // a full queue: it sees the flag after its write
    }
}

/// Notes waiting for their writer, at most.
const NOTES_QUEUE: usize = 256;
/// Seconds the API's close waits for its clients' end notes, and then for their writer.
const CLOSE_WAIT: f64 = 1.0;

/// The API's notes (the reader: its stderr), a line each, written by a thread of their own. A note
/// never waits: one that finds NOTES_QUEUE notes waiting is lost, and the writer says how many were,
/// in a line of its own after the line it wrote next. None given: no note.
struct Notes {
    tx: Mutex<Option<SyncSender<String>>>,
    done: Mutex<Option<mpsc::Receiver<()>>>,
    lost: Arc<AtomicU64>,
}

impl Notes {
    fn new(to: Option<Box<dyn Write + Send>>) -> Notes {
        let (mut tx, mut done) = (None, None);
        let lost = Arc::new(AtomicU64::new(0));
        if let Some(mut to) = to {
            let (line_tx, rx) = mpsc::sync_channel::<String>(NOTES_QUEUE);
            let (done_tx, done_rx) = mpsc::channel::<()>();
            let counted = Arc::clone(&lost);
            let writer = thread::Builder::new().spawn(move || {
                let _done = done_tx;
                let mut write = |line: &str| to.write_all(line.as_bytes()).and_then(|_| to.flush());
                for line in rx {
                    if write(&line).is_err() {
                        return; // nobody reads them: the notes go
                    }
                    // the queue was full while this line waited: said now, with no note to wait for
                    let n = counted.swap(0, Ordering::Relaxed);
                    if n > 0
                        && write(&format!(
                            "the local API: {n} notes lost: the notes' queue was full\n"
                        ))
                        .is_err()
                    {
                        return;
                    }
                }
            });
            // no thread for it: no notes, the API as before
            if writer.is_ok() {
                (tx, done) = (Some(line_tx), Some(done_rx));
            }
        }
        Notes {
            tx: Mutex::new(tx),
            done: Mutex::new(done),
            lost,
        }
    }

    /// One line to the writer, never waiting (also called under no lock of the present).
    fn note(&self, line: &str) {
        let tx = self.tx.lock().unwrap_or_else(|e| e.into_inner());
        let Some(tx) = tx.as_ref() else {
            return;
        };
        if tx.try_send(format!("{line}\n")).is_err() {
            self.lost.fetch_add(1, Ordering::Relaxed);
        }
    }

    /// No note after this; waits up to `wait` for the writer to write those waiting.
    fn finish(&self, wait: Duration) {
        drop(self.tx.lock().unwrap_or_else(|e| e.into_inner()).take());
        if let Some(done) = self.done.lock().unwrap_or_else(|e| e.into_inner()).take() {
            let _ = done.recv_timeout(wait);
        }
    }
}

/// The quickest stamped state of a session, which `lag` is measured from (docs/STRIP.md, section 10).
#[derive(Debug, Default)]
pub struct Quickest {
    session: Value,
    /// When it was told, and the game's stamp (ms modulo 65536).
    from: Option<(Instant, f64)>,
    /// When the last stamped state was told.
    last: Option<Instant>,
    /// Stamped states in a row that seemed quicker than it by more than SURE.
    doubted: u32,
}

impl Quickest {
    /// The stamp wraps every 65.536 s, so a frame held for long, or an old one drawn again, can look like one
    /// quicker by up to half of that. One quicker by more than SURE (ms) is taken as the new measure only
    /// after AGAIN states in a row; a single such frame would else make every later lag wrong.
    const WRAP: f64 = 65_536.0;
    const SURE: f64 = 1000.0;
    const AGAIN: u32 = 20;

    /// The seconds from the quickest state of `session` to one told at `now` with the game's stamp
    /// `ms`, less the time the game's own clock moved between them. The game may hold a frame
    /// after it built it, and so may the capture and the reader: all of that is in it, and none in
    /// `age`. None when the stamp cannot tell it: after half a wrap or more with no stamped state, or in doubt.
    pub fn lag(&mut self, session: &Value, now: Instant, ms: f64) -> Option<f64> {
        if self.session != *session {
            *self = Quickest {
                session: session.clone(),
                ..Quickest::default()
            };
        }
        let since = |t: Instant| now.saturating_duration_since(t).as_secs_f64() * 1000.0;
        let gap = self.last.replace(now).map_or(0.0, since);
        if let Some((when, first)) = self.from {
            if gap >= Self::WRAP / 2.0 {
                return None;
            }
            let late = (since(when) - (ms - first)).rem_euclid(Self::WRAP);
            if late < Self::WRAP / 2.0 {
                self.doubted = 0;
                return Some(late / 1000.0);
            }
            if Self::WRAP - late > Self::SURE && self.doubted < Self::AGAIN {
                self.doubted += 1;
                return None;
            }
        }
        (self.from, self.doubted) = (Some((now, ms)), 0);
        Some(0.0)
    }
}

#[derive(Default)]
struct Present {
    state: Value,
    levels: Value,
    /// Each object as /state gives it, in the order first seen (Python's dict).
    objects: Vec<(String, Value)>,
    /// The session the objects belong to (a state's, or a format-2 object's).
    session: Value,
    /// Format 2: the names of object 25 by "kind:id", each [name, hash]; and their file.
    names: Map<String, Value>,
    names_file: Option<std::path::PathBuf>,
    /// The cache changed since it was last written: a failed write is tried again.
    names_unwritten: bool,
    condition: &'static str,
    when: Option<Instant>,
    /// What `lag` is measured from.
    quickest: Quickest,
    /// How much later than that the last state came, in seconds; None when it is not known.
    lag: Option<f64>,
    /// The trade block (docs/plans/414-T2.md, step 6), when it was told, and the last complete scan.
    trade: Value,
    trade_when: Option<Instant>,
    /// The newest hover's identity (the header's session, its number) and when a hand-on first carried it: its age
    /// is on this monotonic clock alone, never the frames' wall time (#516 redesign).
    hover_when: Option<((Value, Value), Instant)>,
    scan: Option<Arc<Scan>>,
    /// The complete owned lists, newest first (docs/specs/414-strip.md, section 8).
    owned: Vec<Arc<OwnedList>>,
    /// The aura block (docs/specs/719.md, section 7); null while no manifest is held.
    auras: Value,
    /// Object 29 (#481): the last whole merchant read, its session, and when it came (a new `read`).
    merchant: Option<(Value, Value, Instant)>,
    listeners: Vec<Listener>,
    next_id: u64,
    /// /events clients whose end is not yet noted (the close waits for them, CLOSE_WAIT at most).
    open: usize,
    closed: bool,
}

impl Present {
    /// Object 25's names put over the cache: all of them or, when one is not [name, hash], none.
    /// The cache is written to its file when it changed (a temporary file, then renamed).
    fn merge_names(&mut self, text: &str) {
        let Ok(Value::Object(given)) = serde_json::from_str::<Value>(text) else {
            return;
        };
        if !names_good(&given) {
            return;
        }
        for (k, v) in given {
            if self.names.get(&k) != Some(&v) {
                self.names.insert(k, v);
                self.names_unwritten = true;
            }
        }
        if let (true, Some(path)) = (self.names_unwritten, &self.names_file) {
            // a temporary file of this process beside it, then renamed over it
            let name = path
                .file_name()
                .map_or("names".into(), |n| n.to_string_lossy());
            let tmp = path.with_file_name(format!(".{name}.{}.tmp", std::process::id()));
            let body = dumps(&Value::Object(self.names.clone()));
            match std::fs::write(&tmp, body).and_then(|_| std::fs::rename(&tmp, path)) {
                Ok(()) => self.names_unwritten = false,
                Err(e) => {
                    let _ = std::fs::remove_file(&tmp);
                    eprintln!(
                        "hellolink: the names could not be kept in {}: {e}",
                        path.display()
                    );
                }
            }
        }
    }

    /// Object 29 (#481): a whole read is an object with a whole-number `read`, a whole-number `count`
    /// and a list `items` of `count` rows, each an object (HelloLink sends only HelloForever's saved, whole reads;
    /// the count is checked here too, review of #482). `null` and anything else leave the last whole
    /// read; the same read of the same session seen again keeps its time.
    fn take_merchant(&mut self, text: &str) {
        let Ok(read) = serde_json::from_str::<Value>(text) else {
            return;
        };
        let rows = read["items"]
            .as_array()
            .filter(|items| items.iter().all(Value::is_object))
            .map(|items| items.len() as u64);
        if !(read["read"].is_u64() && rows.is_some() && read["count"].as_u64() == rows) {
            return;
        }
        let same = self.merchant.as_ref().is_some_and(|(held, session, _)| {
            held["read"] == read["read"] && *session == self.session
        });
        if !same {
            self.merchant = Some((read, self.session.clone(), Instant::now()));
        }
    }

    /// A format-2 object names its session: one of another session empties the objects held.
    fn new_session(&mut self, event: &Value) {
        if let Some(session) = event.get("session") {
            if !self.session.is_null() && self.session != *session {
                self.objects.clear();
            }
            self.session = session.clone();
        }
    }

    /// The present: state, levels, objects, condition, age, lag.
    fn value(&self) -> Map<String, Value> {
        let objects: Map<String, Value> = self.objects.iter().cloned().collect();
        let age = self
            .when
            .map(|w| (w.elapsed().as_secs_f64() * 100.0).round() / 100.0);
        let mut out = Map::new();
        out.insert("state".into(), self.state.clone());
        out.insert("levels".into(), self.levels.clone());
        out.insert("objects".into(), Value::Object(objects));
        out.insert("condition".into(), json!(self.condition));
        out.insert("age".into(), json!(age));
        // only when the frame's stamp can tell it (`Quickest::lag`)
        if let Some(lag) = self.lag {
            out.insert("lag".into(), json!((lag * 100.0).round() / 100.0));
        }
        // only beside a state of format 2 or 3: format 1's /state is as it was
        if !self.names.is_empty()
            && self
                .state
                .get("format")
                .and_then(Value::as_u64)
                .is_some_and(|f| f >= 2)
        {
            out.insert("names".into(), Value::Object(self.names.clone()));
        }
        // the trade block once handed on, its frame's age now on the monotonic clock
        // (docs/plans/414-T2.md, step 6); null before a frame (#475)
        if let (Value::Object(trade), Some(when)) = (&self.trade, self.trade_when) {
            let mut trade = trade.clone();
            let age = (!trade.get("at").is_none_or(Value::is_null))
                .then(|| (when.elapsed().as_secs_f64() * 100.0).round() / 100.0);
            trade.insert("age".into(), json!(age));
            // the newest hover's age since a hand-on first carried it, on the monotonic clock (#516 redesign)
            if let Some(hover) = trade.get_mut("hover").and_then(Value::as_object_mut)
                && let Some((_, when)) = &self.hover_when
            {
                let age = (when.elapsed().as_secs_f64() * 100.0).round() / 100.0;
                hover.insert("age".into(), json!(age));
            }
            out.insert("trade".into(), Value::Object(trade));
        }
        // the last whole merchant read's key (#481): a client fetches /merchant when it changes;
        // absent before one, so /state is as it was
        if let Some((read, session, _)) = &self.merchant {
            out.insert(
                "merchant".into(),
                json!({"session": session, "read": read["read"], "npc": read["npc"]}),
            );
        }
        // the aura block (docs/specs/719.md, section 7): absent with no manifest, so /state is as
        // it was
        if self.auras.is_object() {
            out.insert("auras".into(), self.auras.clone());
        }
        // format 2: the keyframe's age now, not at the state's event
        if let (Some(key), Some(age)) = (self.state.get("keyAge").and_then(Value::as_f64), age) {
            out.insert(
                "keyAge".into(),
                json!(((key + age) * 100.0).round() / 100.0),
            );
        }
        out
    }
}

pub struct Api {
    present: Arc<Mutex<Present>>,
    /// The order for frames of the game's window, which `follow` carries out.
    pub orders: Arc<Orders>,
    notes: Arc<Notes>,
    life: Arc<Life>,
    stop: Arc<AtomicBool>,
    server: Option<JoinHandle<()>>,
    pub port: u16,
}

/// The port only: the rest are shared state behind locks.
impl std::fmt::Debug for Api {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("Api")
            .field("port", &self.port)
            .finish_non_exhaustive()
    }
}

/// The reader's sign of life for a supervisor (docs/STRIP.md, section 10): when the API started
/// (with the reader), and when the follow loop last read its clock (`Api::beat`). A process that
/// runs but whose loop stopped still answers /state (the server has threads of its own); its beat
/// grows old.
struct Life {
    born: Instant,
    /// Unix seconds at `born`.
    started: f64,
    /// Milliseconds from `born` to the last beat, plus 1; 0: no beat yet.
    beat: AtomicU64,
}

impl Life {
    fn new() -> Life {
        let started = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map_or(0.0, |d| d.as_secs_f64());
        Life {
            born: Instant::now(),
            started,
            beat: AtomicU64::new(0),
        }
    }

    fn beat(&self) {
        let ms = u64::try_from(self.born.elapsed().as_millis()).unwrap_or(u64::MAX - 1);
        self.beat.store(ms + 1, Ordering::Relaxed);
    }

    /// `started` and `beatAge` (null before the first beat), as /state's body writes them.
    fn fields(&self) -> String {
        let round = |s: f64| (s * 100.0).round() / 100.0;
        let age = match self.beat.load(Ordering::Relaxed) {
            0 => Value::Null,
            ms => {
                let at = Duration::from_millis(ms - 1);
                json!(round(self.born.elapsed().saturating_sub(at).as_secs_f64()))
            }
        };
        format!(
            ", \"started\": {}, \"beatAge\": {}",
            dumps(&json!(round(self.started))),
            dumps(&age)
        )
    }
}

fn lock(present: &Mutex<Present>) -> MutexGuard<'_, Present> {
    present.lock().unwrap_or_else(|e| e.into_inner())
}

impl Api {
    /// Listens on 127.0.0.1:port (0: a free port); `send_wait` limits each read and write. No notes.
    pub fn start(port: u16, send_wait: Duration) -> io::Result<Api> {
        Api::start_noted(port, send_wait, None)
    }

    /// As `start`, and each /events client's join and end are noted to `notes`, a line each (the
    /// reader: its stderr), from the first connection on.
    pub fn start_noted(
        port: u16,
        send_wait: Duration,
        notes: Option<Box<dyn Write + Send>>,
    ) -> io::Result<Api> {
        let listener = TcpListener::bind(("127.0.0.1", port))?;
        let port = listener.local_addr()?.port();
        // polled, so that close can end the accept loop and free the port without unsafe code
        listener.set_nonblocking(true)?;
        let present = Arc::new(Mutex::new(Present {
            condition: "waiting",
            ..Present::default()
        }));
        let stop = Arc::new(AtomicBool::new(false));
        let orders = Arc::new(Orders::default());
        let notes = Arc::new(Notes::new(notes));
        let life = Arc::new(Life::new());
        let (p, s, o, n, l) = (
            Arc::clone(&present),
            Arc::clone(&stop),
            Arc::clone(&orders),
            Arc::clone(&notes),
            Arc::clone(&life),
        );
        let server = thread::spawn(move || {
            while !s.load(Ordering::Relaxed) {
                match listener.accept() {
                    Ok((stream, _)) => {
                        let (p, o, n, l) = (
                            Arc::clone(&p),
                            Arc::clone(&o),
                            Arc::clone(&n),
                            Arc::clone(&l),
                        );
                        // no thread for it (the system has none to give): the connection is
                        // closed, and the API stays up
                        let _ = thread::Builder::new().spawn(move || {
                            let _ = serve(stream, &p, &o, &n, &l, port, send_wait); // a client that left
                        });
                    }
                    Err(e) if e.kind() == io::ErrorKind::WouldBlock => {
                        thread::sleep(Duration::from_millis(20));
                    }
                    Err(_) => thread::sleep(Duration::from_millis(20)),
                }
            }
        });
        Ok(Api {
            present,
            orders,
            notes,
            life,
            stop,
            server: Some(server),
            port,
        })
    }

    /// The follow loop went round (it read its clock): /state's `beatAge` starts again at 0.
    pub fn beat(&self) {
        self.life.beat();
    }

    /// /events clients now.
    pub fn clients(&self) -> usize {
        lock(&self.present).listeners.len()
    }

    /// Keeps the names of object 25 in `path`, starting from what it holds.
    pub fn keep_names(&self, path: &std::path::Path) -> Result<(), String> {
        let mut p = lock(&self.present);
        match std::fs::read_to_string(path) {
            Ok(text) => match serde_json::from_str::<Value>(&text) {
                Ok(Value::Object(names)) if names_good(&names) => p.names = names,
                _ => {
                    return Err(format!(
                        "--names {}: not a JSON object of names",
                        path.display()
                    ));
                }
            },
            Err(e) if e.kind() == io::ErrorKind::NotFound => {}
            Err(e) => return Err(format!("--names {}: {e}", path.display())),
        }
        p.names_file = Some(path.to_path_buf());
        Ok(())
    }

    /// What /state gives now.
    pub fn snapshot(&self) -> Value {
        Value::Object(lock(&self.present).value())
    }

    /// Takes the trade block and the last complete scan after a good trade frame (docs/plans/414-T2.md,
    /// step 6). The scan is shared, and made JSON only when `/trade/scan` asks for it.
    pub fn tell_trade(&self, trade: Value, scan: Option<Arc<Scan>>, owned: Vec<Arc<OwnedList>>) {
        let mut p = lock(&self.present);
        // a block with only a new `why` has the last frame's `at`: its age goes on (#475)
        if p.trade.get("at") != trade.get("at") || p.trade_when.is_none() {
            p.trade_when = Some(Instant::now());
        }
        // a hover not carried before (another session or number) is stamped now; the same one keeps its stamp
        let hover = trade
            .get("hover")
            .filter(|h| h.is_object())
            .map(|h| (trade["header"]["session"].clone(), h["number"].clone()));
        match hover {
            None => p.hover_when = None,
            Some(id) => {
                if p.hover_when.as_ref().is_none_or(|(old, _)| *old != id) {
                    p.hover_when = Some((id, Instant::now()));
                }
            }
        }
        p.trade = trade;
        p.scan = scan;
        p.owned = owned;
    }

    /// Takes the aura block after each capture that read the row while a manifest is held
    /// (docs/specs/719.md, section 7); `null`: no manifest now, and `/state` has no `auras`.
    pub fn tell_auras(&self, auras: Value) {
        lock(&self.present).auras = auras;
    }

    /// Takes one event of the reader. Never waits: a client that is QUEUE events behind is
    /// dropped (it reads /state and listens again).
    pub fn tell(&self, event: &Value) {
        let mut p = lock(&self.present);
        match event.get("kind").and_then(Value::as_str).unwrap_or("") {
            "state" => {
                let session = event.get("session").cloned().unwrap_or(Value::Null);
                if !p.session.is_null() && p.session != session {
                    p.objects.clear(); // the UI loaded again: its objects come anew
                }
                let now = Instant::now();
                let ms = event["fast"]["time"]["ms"].as_f64();
                p.lag = ms.and_then(|ms| p.quickest.lag(&session, now, ms));
                p.session = session;
                p.state = event.clone();
                p.when = Some(now);
                // format 2: a state whose keyframe is old is not live (docs/specs/213.md, section 9)
                let old = event
                    .get("keyAge")
                    .and_then(Value::as_f64)
                    .is_some_and(|a| a > KEY_OLD);
                p.condition = if old { "stale" } else { "live" };
                if let Some(levels) = event.get("levels") {
                    p.levels = levels.clone();
                }
            }
            "levels" => {
                p.levels = event.get("levels").cloned().unwrap_or(Value::Null);
                // format 2 and 3: the further triples changed with no new seq (black after a
                // roster change: not known), so the state's `more` is the new reading
                if let (Some(more), Some(state)) = (event.get("more"), p.state.as_object_mut()) {
                    state.insert("more".into(), more.clone());
                }
            }
            // format 253: secret now; keep the copy held and mark it old (docs/specs/213.md)
            "object" if event["format"] == 253 => {
                p.new_session(event);
                let id = key(&event["id"]);
                match p.objects.iter_mut().find(|(k, _)| *k == id) {
                    Some((_, v)) => {
                        v["stale"] = json!(true);
                        v["secret"] = json!(true);
                    }
                    None => p.objects.push((
                        id,
                        json!({"format": 253, "text": null, "stale": true, "secret": true}),
                    )),
                }
            }
            "object" => {
                p.new_session(event);
                if event["id"] == 25
                    && let Some(text) = event["text"].as_str()
                {
                    p.merge_names(text);
                }
                if event["id"] == 29
                    && let Some(text) = event["text"].as_str()
                {
                    p.take_merchant(text);
                }
                let id = key(&event["id"]);
                let object = json!({"format": event.get("format"), "text": event.get("text"), "stale": false});
                match p.objects.iter_mut().find(|(k, _)| *k == id) {
                    Some((_, v)) => *v = object,
                    None => p.objects.push((id, object)),
                }
            }
            kind @ ("stale-object" | "fresh-object") => {
                let id = key(&event["id"]);
                // an object held as secret now (253) stays old until a readable version comes
                if let Some((_, v)) = p.objects.iter_mut().find(|(k, _)| *k == id)
                    && v["secret"] != true
                {
                    v["stale"] = json!(kind == "stale-object");
                }
            }
            "stale" => p.condition = "stale",
            "lost" => p.condition = "lost",
            "waiting" => p.condition = "waiting",
            _ => {}
        }
        let event: Event = Arc::new(event.clone());
        p.listeners.retain(|l| {
            // counted before the send: its thread may write it before this line runs again
            l.client.told.fetch_add(1, Ordering::Relaxed);
            match l.tx.try_send(Some(Arc::clone(&event))) {
                Err(TrySendError::Full(_)) => {
                    let told = l.client.told.fetch_sub(1, Ordering::Relaxed) - 1;
                    let written = l.client.written.load(Ordering::Relaxed);
                    // now, not at its end: its thread may write more before it sees why
                    l.client
                        .behind
                        .store(told.saturating_sub(written), Ordering::Relaxed);
                    l.leave(DROPPED);
                    false
                }
                _ => true,
            }
        });
    }

    /// No new client after this; every client is told to leave, and the port is free when
    /// it returns. It waits CLOSE_WAIT at most for the clients' end notes, and as long again for
    /// their writer (a client in a write ends when the write does: its note may come later).
    pub fn close(&mut self) {
        {
            let mut p = lock(&self.present);
            p.closed = true;
            for l in p.listeners.drain(..) {
                l.leave(CLOSED);
            }
        }
        self.stop.store(true, Ordering::Relaxed);
        if let Some(server) = self.server.take() {
            let _ = server.join();
        }
        let wait = Duration::from_secs_f64(CLOSE_WAIT);
        let end = Instant::now() + wait;
        while lock(&self.present).open > 0 && Instant::now() < end {
            thread::sleep(Duration::from_millis(10));
        }
        self.notes.finish(wait);
    }
}

impl Drop for Api {
    fn drop(&mut self) {
        self.close();
    }
}

/// Every entry a name and its hash: `[name, 0 to 65535]`.
fn names_good(names: &Map<String, Value>) -> bool {
    names.values().all(|v| {
        v.as_array().is_some_and(|a| {
            a.len() == 2 && a[0].is_string() && a[1].as_u64().is_some_and(|h| h <= 65535)
        })
    })
}

/// An object's id as /state's key: Python's str() of the id.
fn key(id: &Value) -> String {
    match id {
        Value::String(s) => s.clone(),
        v => v.to_string(),
    }
}

/// /state's body as Python's json.dumps without sort_keys writes it: the top and each
/// object in Python's order (the objects as first seen), the events as they came (their
/// keys sorted, as the reader makes them).
/// The reader's sign of life comes last, in /state only: the snapshot of /events is as it was.
fn state_body(objects: &[(String, Value)], p: &Map<String, Value>, life: &Life) -> String {
    let objects: Vec<String> = objects
        .iter()
        .map(|(k, v)| {
            let fields: Vec<String> = ["format", "text", "stale", "secret"]
                .iter()
                .filter(|f| **f != "secret" || v.get("secret").is_some())
                .map(|f| format!("\"{f}\": {}", dumps(&v[*f])))
                .collect();
            format!("{}: {{{}}}", dumps(&json!(k)), fields.join(", "))
        })
        .collect();
    // the picture's lag, then format 2: the keyframe's age now and the names, after `age`
    // (docs/specs/213.md, section 9)
    let mut key_age = p
        .get("lag")
        .map_or(String::new(), |l| format!(", \"lag\": {}", dumps(l)));
    if let Some(age) = p.get("keyAge") {
        key_age += &format!(", \"keyAge\": {}", dumps(age));
    }
    if let Some(names) = p.get("names") {
        key_age += &format!(", \"names\": {}", dumps(names));
    }
    if let Some(trade) = p.get("trade") {
        key_age += &format!(", \"trade\": {}", dumps(trade));
    }
    if let Some(merchant) = p.get("merchant") {
        key_age += &format!(", \"merchant\": {}", dumps(merchant));
    }
    if let Some(auras) = p.get("auras") {
        key_age += &format!(", \"auras\": {}", dumps(auras));
    }
    key_age += &life.fields();
    format!(
        "{{\"state\": {}, \"levels\": {}, \"objects\": {{{}}}, \"condition\": {}, \"age\": {}{}}}\n",
        dumps(&p["state"]),
        dumps(&p["levels"]),
        objects.join(", "),
        dumps(&p["condition"]),
        dumps(&p["age"]),
        key_age
    )
}

/// A request's head, up to its empty line: `wait` for all of it (a client that sends a byte
/// now and then is cut off too), HEAD_MAX bytes at most.
fn read_head(mut stream: TcpStream, wait: Duration) -> io::Result<String> {
    let end = Instant::now() + wait;
    let mut head = Vec::new();
    let mut buf = [0; 4096];
    while head_end(&head).is_none() {
        let left = end.saturating_duration_since(Instant::now());
        if left.is_zero() || head.len() as u64 > HEAD_MAX {
            return Err(io::ErrorKind::TimedOut.into());
        }
        stream.set_read_timeout(Some(left))?;
        match stream.read(&mut buf) {
            Ok(0) => break,
            Ok(n) => head.extend(&buf[..n]),
            Err(e) if e.kind() == io::ErrorKind::Interrupted => {} // a signal: read again (#236)
            Err(e) => return Err(e),
        }
    }
    // what came after the head (another request) is not read
    head.truncate(head_end(&head).unwrap_or(head.len()));
    Ok(String::from_utf8_lossy(&head).into_owned())
}

/// Where the head ends: after its first empty line, a line ending in LF or CRLF (as Python's
/// http.client reads header lines), whatever the line before it ended in.
fn head_end(data: &[u8]) -> Option<usize> {
    let mut start = 0;
    for (i, _) in data.iter().enumerate().filter(|(_, b)| **b == b'\n') {
        let line = &data[start..i];
        if line.is_empty() || line == b"\r" {
            return Some(i + 1);
        }
        start = i + 1;
    }
    None
}

fn answer(out: &mut TcpStream, code: u16, kind: &str, body: &[u8]) -> io::Result<()> {
    let reason = match code {
        200 => "OK",
        400 => "Bad Request",
        403 => "Forbidden",
        404 => "Not Found",
        409 => "Conflict",
        501 => "Not Implemented",
        _ => "Service Unavailable",
    };
    let mut head =
        format!("HTTP/1.0 {code} {reason}\r\nContent-Type: {kind}\r\nCache-Control: no-store\r\n");
    if kind != "text/event-stream" {
        head += &format!("Content-Length: {}\r\n", body.len());
    }
    head += "\r\n";
    out.write_all(head.as_bytes())?;
    out.write_all(body)?;
    out.flush()
}

/// One connection: its request, then the answer.
fn serve(
    stream: TcpStream,
    present: &Mutex<Present>,
    orders: &Orders,
    notes: &Notes,
    life: &Life,
    port: u16,
    wait: Duration,
) -> io::Result<()> {
    stream.set_nonblocking(false)?;
    stream.set_write_timeout(Some(wait))?;
    let mut out = stream.try_clone()?;
    let head = read_head(stream, wait)?;
    let mut lines = head.lines();
    let words: Vec<&str> = lines.next().unwrap_or("").split_whitespace().collect();
    let (method, path) = match words[..] {
        [method, path, _] | [method, path] => (method.to_string(), path.to_string()),
        _ => return answer(&mut out, 400, "text/plain", b"bad request\n"),
    };
    let headers: Vec<(&str, &str)> = lines.filter_map(|h| h.split_once(':')).collect();
    let header = |want: &str| {
        headers
            .iter()
            .find(|(name, _)| name.trim().eq_ignore_ascii_case(want))
            .map(|(_, value)| value.trim().to_lowercase())
    };
    // the first Host, as Python's headers.get
    let host = header("host").unwrap_or_default();
    let (route, query) = path.split_once('?').unwrap_or((&path, ""));
    let order = method == "POST" && ["/frames/start", "/frames/stop"].contains(&route);
    if method != "GET" && !order {
        let body = b"GET /state, /events or /frames; POST /frames/start or /frames/stop\n";
        return answer(&mut out, 501, "text/plain", body);
    }
    let (name, given) = host.split_once(':').unwrap_or((&host, ""));
    if !NAMES.contains(&name) || (!given.is_empty() && given != port.to_string()) {
        let body = b"this server answers to 127.0.0.1 and localhost only\n";
        return answer(&mut out, 403, "text/plain", body);
    }
    if order {
        // a browser sends an Origin with every POST from a page; curl and programs do not
        if header("origin").is_some() {
            return answer(
                &mut out,
                403,
                "text/plain",
                b"no frames order from a web page\n",
            );
        }
        let status = match route {
            "/frames/stop" => orders.stop(),
            _ => match orders.start(query) {
                Ok(status) => status,
                Err((code, why)) => {
                    return answer(&mut out, code, "text/plain", format!("{why}\n").as_bytes());
                }
            },
        };
        return answer(&mut out, 200, "application/json", dumps(&status).as_bytes());
    }
    // the last strip frame as received, header and pixels, alpha kept (#409, section 11)
    if route == "/band" {
        return match orders.band() {
            Some(band) => answer(&mut out, 200, "application/octet-stream", &band),
            None => answer(&mut out, 404, "text/plain", b"no strip frame yet\n"),
        };
    }
    if route == "/frames" {
        return answer(
            &mut out,
            200,
            "application/json",
            dumps(&orders.status()).as_bytes(),
        );
    }
    if path == "/state" {
        let (objects, p) = {
            let p = lock(present);
            (p.objects.clone(), p.value())
        };
        let body = state_body(&objects, &p, life); // written after the lock: `tell` does not wait
        return answer(&mut out, 200, "application/json", body.as_bytes());
    }
    if route == "/trade/owned" {
        // the newest complete list, or with ?seq=N the newest held list of that seq (an
        // `owned` command's evidence)
        // `seq` given with no value (`?seq`, `?seq=`) is malformed, as is one not 0 to 65535
        let given = query
            .split('&')
            .find(|kv| *kv == "seq" || kv.starts_with("seq="))
            .map(|kv| kv.strip_prefix("seq=").unwrap_or(""));
        let seq = match given {
            None => None,
            Some(v) => match v.parse::<u16>() {
                Ok(s) => Some(s),
                Err(_) => {
                    return answer(&mut out, 400, "text/plain", b"seq: a number 0 to 65535\n");
                }
            },
        };
        // answered after the lock: `tell` does not wait
        let list = {
            let guard = lock(present);
            match seq {
                None => guard.owned.first().cloned(),
                Some(s) => guard.owned.iter().find(|l| l.head.seq == s).cloned(),
            }
        };
        return match list {
            Some(list) => answer(
                &mut out,
                200,
                "application/json",
                dumps(&owned_json(&list)).as_bytes(),
            ),
            None => answer(
                &mut out,
                404,
                "text/plain",
                b"no such complete owned list\n",
            ),
        };
    }
    if route == "/trade/scan" {
        let scan = lock(present).scan.clone();
        return match scan {
            // made JSON here, after the lock: the reader's capture loop does not wait for it
            Some(scan) => answer(
                &mut out,
                200,
                "application/json",
                dumps(&scan_json(&scan)).as_bytes(),
            ),
            None => answer(&mut out, 404, "text/plain", b"no complete trade scan yet\n"),
        };
    }
    if route == "/merchant" {
        let merchant = lock(present).merchant.clone();
        return match merchant {
            // made JSON here, after the lock
            Some((mut read, session, when)) => {
                read["whole"] = json!(true);
                read["session"] = session;
                read["age"] = json!(when.elapsed().as_secs_f64());
                answer(&mut out, 200, "application/json", dumps(&read).as_bytes())
            }
            None => answer(&mut out, 404, "text/plain", b"no whole merchant read yet\n"),
        };
    }
    if route == "/clients" {
        // the /events clients now, in the order they joined; written as text after the lock
        let clients: Vec<Value> = lock(present)
            .listeners
            .iter()
            .map(|l| {
                let written = l.client.written.load(Ordering::Relaxed);
                let behind = l
                    .client
                    .told
                    .load(Ordering::Relaxed)
                    .saturating_sub(written);
                let age = (l.since.elapsed().as_secs_f64() * 100.0).round() / 100.0;
                json!({"id": l.id, "age": age, "written": written, "behind": behind})
            })
            .collect();
        let body = dumps(&json!({ "clients": clients }));
        return answer(&mut out, 200, "application/json", body.as_bytes());
    }
    if path != "/events" {
        return answer(&mut out, 404, "text/plain", b"GET /state or GET /events\n");
    }
    let (tx, rx) = mpsc::sync_channel(QUEUE);
    let client = Arc::new(Client::default());
    let since = Instant::now();
    let (id, now) = {
        // the present and the place in the line, as one step
        let mut p = lock(present);
        if p.closed {
            drop(p);
            return answer(&mut out, 503, "text/plain", b"the reader is leaving\n");
        }
        let mut snapshot = p.value();
        snapshot.insert("kind".into(), json!("snapshot"));
        if tx.try_send(Some(Arc::new(Value::Object(snapshot)))).is_ok() {
            client.told.store(1, Ordering::Relaxed);
        }
        p.next_id += 1;
        let id = p.next_id;
        p.listeners.push(Listener {
            id,
            since,
            tx,
            client: Arc::clone(&client),
        });
        p.open += 1;
        (id, p.listeners.len())
    };
    notes.note(&format!(
        "the local API: /events client {id} joined ({now} now)"
    ));
    let sent = (|| {
        answer(&mut out, 200, "text/event-stream", b"")?;
        while client.end.load(Ordering::Relaxed) == 0 {
            let event = match rx.recv_timeout(Duration::from_secs_f64(HEARTBEAT)) {
                Ok(Some(event)) => Some(format!("data: {}\n\n", dumps(&event))),
                Ok(None) | Err(RecvTimeoutError::Disconnected) => break, // dropped or closed
                Err(RecvTimeoutError::Timeout) => None,
            };
            out.write_all(event.as_deref().unwrap_or(": still here\n\n").as_bytes())?;
            out.flush()?;
            if event.is_some() {
                client.written.fetch_add(1, Ordering::Relaxed);
            }
        }
        Ok(())
    })();
    let now = {
        let mut p = lock(present);
        p.listeners.retain(|l| l.id != id);
        p.listeners.len()
    };
    let written = client.written.load(Ordering::Relaxed);
    let how = match client.end.load(Ordering::Relaxed) {
        DROPPED => format!(
            "dropped, {} events behind,",
            client.behind.load(Ordering::Relaxed)
        ),
        CLOSED => "ended by the reader's close".into(),
        _ => "left".into(),
    };
    let write = sent
        .as_ref()
        .err()
        .map_or(String::new(), |e| format!("; the write: {e}"));
    notes.note(&format!(
            "the local API: /events client {id} {how} after {:.1} s, {written} events written ({now} now){write}",
            since.elapsed().as_secs_f64()
        ),
    );
    lock(present).open -= 1; // noted: the close need not wait for it
    sent
}
