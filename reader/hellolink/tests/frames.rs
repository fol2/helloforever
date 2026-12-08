//! The order for frames of the game's window (docs/specs/409.md, sections 4, 7 and 8): its query
//! and limits, the folder and its two manifests, the reader's `strip.jsonl` writer. No process and
//! no stream here: `follow`'s part is in tests/processes/follow.rs, the routes in
//! tests/processes/api.rs.
#![allow(
    clippy::unwrap_used,
    clippy::expect_used,
    clippy::panic,
    clippy::cast_possible_truncation,
    clippy::cast_sign_loss,
    clippy::cast_lossless,
    reason = "test program: a failed unwrap or a panic is the test's failure, and a cast makes a test value; clippy.toml's allow-*-in-tests reaches #[test] functions only, not their helpers"
)]

use hellolink::capture::NO_GAME;
use hellolink::frames::{
    FPS_GONE, HOLDS, Lines, OFF, Order, Orders, create_manifest, open_folder, real_path,
    strip_line, strip_writer,
};
use hellolink::strip1::Frame;
use serde_json::{Value, json};
use std::fs;
use std::io;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex, OnceLock, Weak};
use std::time::{Duration, Instant};

/// A new empty folder outside any git checkout (the order refuses one inside).
fn fresh(name: &str) -> PathBuf {
    let dir = std::env::temp_dir().join(format!("hl409-{name}-{}", std::process::id()));
    let _ = fs::remove_dir_all(&dir);
    fs::create_dir_all(&dir).unwrap();
    dir.canonicalize().unwrap()
}

/// The lines of `path` once it has `want` of them, waiting at most 5 s for the writer thread.
fn lines_of(path: &Path, want: usize) -> Vec<String> {
    let end = Instant::now() + Duration::from_secs(5);
    loop {
        let text = fs::read_to_string(path).unwrap_or_default();
        let lines: Vec<String> = text.lines().map(String::from).collect();
        if lines.len() >= want || Instant::now() >= end {
            return lines;
        }
        std::thread::sleep(Duration::from_millis(10));
    }
}

/// Orders with the capability on, on a clock the test moves.
fn on(clock: &Arc<Mutex<f64>>) -> Orders {
    let c = Arc::clone(clock);
    let orders = Orders::default().clock(Box::new(move || *c.lock().unwrap()));
    orders.set_capability(hellolink::frames::Capability::On);
    orders.set_game(Box::new(|| true)); // the game runs
    orders
}

#[test]
fn the_order_takes_only_what_the_limits_allow() {
    let dir = fresh("limits");
    let d = dir.display();
    let o = Order::parse(&format!("dir={d}")).unwrap();
    assert_eq!(
        (o.every, o.scale, o.seconds, o.cap),
        (20, 0.5, 600, 1800),
        "the defaults: every 20th sample, half size, 10 min, ceil(600 x 60 / 20) frames"
    );
    let o = Order::parse(&format!("every=600&seconds=1&dir={d}")).unwrap();
    assert_eq!(o.cap, 1, "seconds 1 and every 600 give a cap of 1");
    let o = Order::parse(&format!("every=11&seconds=7&dir={d}")).unwrap();
    assert_eq!(
        o.cap, 39,
        "the default cap is ceil(7 x 60 / 11) = 39, not 38"
    );
    let o = Order::parse(&format!("every=1&scale=1.0&seconds=1800&cap=7&dir={d}")).unwrap();
    assert_eq!(
        (o.every, o.scale, o.seconds, o.cap),
        (1, 1.0, 1800, 7),
        "the limits, and a cap"
    );
    for (bad, why) in [
        (format!("every=0&dir={d}"), "every 1 to 600"),
        (format!("every=601&dir={d}"), "every 1 to 600"),
        (format!("scale=0.2&dir={d}"), "scale 0.25 to 1.0"),
        (format!("scale=1.5&dir={d}"), "scale 0.25 to 1.0"),
        (format!("seconds=0&dir={d}"), "seconds 1 to 1800"),
        (format!("seconds=1801&dir={d}"), "seconds 1 to 1800"),
        (
            format!("every=20&seconds=10&cap=31&dir={d}"),
            "a cap above ceil(seconds x 60 / every)",
        ),
        (format!("cap=0&dir={d}"), "a cap of 0"),
        ("every=20".to_string(), "no dir"),
        ("dir=relative/path".to_string(), "a relative dir"),
        (
            "dir=/no/such/folder/409".to_string(),
            "a dir that is no folder",
        ),
        (
            format!("dir={d}%0Ashots%20off%201"),
            "a control character in dir (one line to the tool)",
        ),
        (format!("dir={d}&size=2"), "an unknown name"),
        (
            format!("scale=NaN&dir={d}"),
            "a scale that is not a number (NaN)",
        ),
        (
            format!("dir={}", env!("CARGO_MANIFEST_DIR")),
            "a folder in a git checkout (the frames are private)",
        ),
    ] {
        assert!(Order::parse(&bad).is_err(), "refused: {why} ({bad})");
    }
    assert_eq!(
        Order::parse(&format!("fps=3&dir={d}")),
        Err(FPS_GONE.to_string()),
        "fps is refused with its reason"
    );
    let spaced = dir.join("hl 409 frames");
    fs::create_dir_all(&spaced).unwrap();
    let o = Order::parse(&format!(
        "dir={}",
        spaced.display().to_string().replace(' ', "%20")
    ))
    .unwrap();
    assert_eq!(o.dir, spaced, "a dir with spaces is decoded");
    fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn an_order_with_the_capability_off_is_refused() {
    let dir = fresh("off");
    let orders = Orders::default();
    assert_eq!(
        orders.start(&format!("dir={}", dir.display())),
        Err((409, OFF.to_string())),
        "the capability is off by default: 409 with its reason"
    );
    assert!(
        fs::read_dir(&dir).unwrap().next().is_none(),
        "and no manifest is made"
    );
    assert_eq!(orders.status()["capability"], false);
    let clock = Arc::new(Mutex::new(0.0));
    let orders = on(&clock);
    assert_eq!(
        orders.start(&format!("fps=3&dir={}", dir.display())),
        Err((400, FPS_GONE.to_string())),
        "with the capability on, fps is a 400 with its reason"
    );
    fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn an_order_makes_two_fresh_manifests_and_its_status() {
    let dir = fresh("status");
    let clock = Arc::new(Mutex::new(100.0));
    let orders = on(&clock);
    let given = orders
        .start(&format!("every=30&seconds=10&dir={}", dir.display()))
        .unwrap();
    let id = given["order"]["order"].as_u64().unwrap();
    assert!(id > 0, "the order's identity is never 0");
    for name in ["shots.jsonl", "strip.jsonl"] {
        let meta = fs::symlink_metadata(dir.join(name)).unwrap();
        assert!(
            meta.is_file() && meta.len() == 0,
            "{name} is made, empty, at the acceptance"
        );
    }
    let status = orders.status();
    assert_eq!(status["capability"], true);
    assert_eq!(status["order"]["order"], id);
    assert!(status["order"]["until"].as_u64().unwrap() > id);
    assert_eq!(status["saving"], false, "not saving before a tool says on");
    assert_eq!(status["strip_dropped"], 0);
    assert_eq!(status["reason"], Value::Null);
    let now = orders.current().unwrap();
    assert_eq!(now.id, id);
    let meta = fs::metadata(&dir).unwrap();
    use std::os::unix::fs::MetadataExt;
    assert_eq!(
        (now.dev, now.ino),
        (meta.dev(), meta.ino()),
        "the folder's st_dev and st_ino are kept"
    );
    assert_eq!(
        now.shots(103.0).unwrap(),
        format!(
            "shots 30 0.5 7000 20 {id} {} {} {}",
            meta.dev(),
            meta.ino(),
            dir.display()
        ),
        "the tool's line: every, scale, ms left, cap, order, dev, ino, the folder last"
    );
    assert!(
        now.shots(109.9999).unwrap().contains(" 1 20 "),
        "ms left rounded up: never 0 while the order is in force"
    );
    assert_eq!(
        now.shots(110.0),
        None,
        "none at the end: the order has ended"
    );
    *clock.lock().unwrap() = 109.9;
    assert!(orders.current().is_some(), "in force before its end");
    *clock.lock().unwrap() = 110.0;
    assert!(
        orders.current().is_none(),
        "the order ends at its seconds, on the reader's clock"
    );
    let second = fresh("status-2");
    let next = orders.start(&format!("dir={}", second.display())).unwrap()["order"]["order"]
        .as_u64()
        .unwrap();
    assert!(next > id, "each order's identity is above the last one");
    fs::remove_dir_all(&dir).unwrap();
    fs::remove_dir_all(&second).unwrap();
}

#[test]
fn a_folder_that_holds_a_recording_is_refused_and_two_folders_stay_apart() {
    let (a, b) = (fresh("apart-a"), fresh("apart-b"));
    let clock = Arc::new(Mutex::new(0.0));
    let orders = on(&clock);
    let first = orders.start(&format!("dir={}", a.display())).unwrap()["order"]["order"]
        .as_u64()
        .unwrap();
    let line = json!({"display_ns": 1000, "session": 87, "seq": 1, "time_ms": null});
    orders.strip(first, &line);
    let second = orders.start(&format!("dir={}", b.display())).unwrap()["order"]["order"]
        .as_u64()
        .unwrap();
    orders.strip(first, &json!({"display_ns": 2000})); // the first order is no longer in force
    orders.strip(second, &line); // the same synthetic display_ns, in the other folder
    orders.stop();
    let (in_a, in_b) = (
        lines_of(&a.join("strip.jsonl"), 1),
        lines_of(&b.join("strip.jsonl"), 1),
    );
    assert_eq!(
        (in_a.len(), in_b.len()),
        (1, 1),
        "one line in each folder: an order's lines go to its own folder only ({in_a:?} {in_b:?})"
    );
    assert_eq!(
        serde_json::from_str::<Value>(&in_a[0]).unwrap(),
        line,
        "the line as given"
    );
    assert_eq!(
        orders.start(&format!("dir={}", a.display())),
        Err((409, HOLDS.to_string())),
        "a reuse of the first folder is refused"
    );
    assert_eq!(
        orders.status()["reason"],
        HOLDS,
        "an HTTP refusal is the reason"
    );
    fs::remove_file(a.join("strip.jsonl")).unwrap();
    assert_eq!(
        orders.start(&format!("dir={}", a.display())),
        Err((409, HOLDS.to_string())),
        "either manifest is enough to refuse it"
    );
    fs::remove_dir_all(&a).unwrap();
    fs::remove_dir_all(&b).unwrap();
}

#[test]
fn a_manifest_that_another_start_made_first_is_a_held_folder() {
    // review of #618, round 2: two starts on one folder; the one whose create finds the other's
    // manifest (O_EXCL) answers 409 `dir: holds a recording`, never 400. The other start's
    // manifest is made here by the resolver, after the open and before the creates.
    let dir = fresh("raced");
    let clock = Arc::new(Mutex::new(0.0));
    let d = dir.clone();
    let orders = on(&clock).resolver(Box::new(move |folder: &fs::File| {
        fs::write(d.join("strip.jsonl"), "the other start's\n")?;
        real_path(folder)
    }));
    assert_eq!(
        orders.start(&format!("dir={}", dir.display())),
        Err((409, HOLDS.to_string())),
        "the loser of the race is told the folder holds a recording"
    );
    assert!(
        !dir.join("shots.jsonl").exists(),
        "its own manifest is removed"
    );
    assert_eq!(
        fs::read_to_string(dir.join("strip.jsonl")).unwrap(),
        "the other start's\n",
        "the other start's manifest is untouched"
    );
    fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn the_folder_is_opened_never_through_a_link_and_never_blocks() {
    let dir = fresh("folder");
    let inner = dir.join("inner");
    fs::create_dir(&inner).unwrap();
    std::os::unix::fs::symlink(&inner, dir.join("link")).unwrap();
    assert!(open_folder(&inner).is_ok(), "a folder is opened");
    assert!(
        open_folder(&dir.join("link")).is_err(),
        "a symbolic link to a folder is refused (O_NOFOLLOW)"
    );
    fs::write(dir.join("file"), "x").unwrap();
    assert!(
        open_folder(&dir.join("file")).is_err(),
        "a file is refused (O_DIRECTORY)"
    );
    let fifo = dir.join("fifo");
    let made = std::process::Command::new("mkfifo")
        .arg(&fifo)
        .status()
        .unwrap();
    assert!(made.success(), "mkfifo");
    let began = Instant::now();
    assert!(open_folder(&fifo).is_err(), "a FIFO is refused");
    assert!(
        began.elapsed() < Duration::from_secs(1),
        "at once: a FIFO with no writer never holds the open (O_NONBLOCK)"
    );
    fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn a_manifest_is_made_fresh_in_the_open_folder() {
    let dir = fresh("manifest");
    let folder = open_folder(&dir).unwrap();
    let outside = dir.join("outside.txt");
    fs::write(&outside, "kept").unwrap();
    std::os::unix::fs::symlink(&outside, dir.join("strip.jsonl")).unwrap();
    assert!(
        create_manifest(&folder, "strip.jsonl").is_err(),
        "a symbolic link is refused"
    );
    assert_eq!(
        fs::read_to_string(&outside).unwrap(),
        "kept",
        "and its target is untouched"
    );
    fs::hard_link(&outside, dir.join("shots.jsonl")).unwrap();
    assert!(
        create_manifest(&folder, "shots.jsonl").is_err(),
        "a hard link is refused"
    );
    assert!(
        create_manifest(&folder, "new.jsonl").is_ok(),
        "a fresh name is made"
    );
    assert!(
        fs::symlink_metadata(dir.join("new.jsonl"))
            .unwrap()
            .is_file(),
        "in the folder that was opened"
    );
    assert!(
        create_manifest(&folder, "new.jsonl").is_err(),
        "never twice (O_EXCL)"
    );
    fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn the_checkout_rule_applies_to_the_opened_folder_s_real_path() {
    let dir = fresh("checkout");
    let clock = Arc::new(Mutex::new(0.0));
    // the resolver stands in for a folder that a parent's change put into a checkout after the
    // query was checked
    let orders = on(&clock).resolver(Box::new(|_: &fs::File| {
        Ok::<_, io::Error>(PathBuf::from(env!("CARGO_MANIFEST_DIR")))
    }));
    let got = orders.start(&format!("dir={}", dir.display()));
    assert!(
        matches!(&got, Err((400, why)) if why.contains("git checkout")),
        "refused by the folder's real path ({got:?})"
    );
    assert!(
        fs::read_dir(&dir).unwrap().next().is_none(),
        "and no manifest is made"
    );
    fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn a_folder_moved_after_its_open_gets_the_manifests_where_it_is() {
    let dir = fresh("moved");
    let moved = dir.with_file_name(format!("hl409-moved-there-{}", std::process::id()));
    let _ = fs::remove_dir_all(&moved);
    let clock = Arc::new(Mutex::new(0.0));
    let (d, m) = (dir.clone(), moved.clone());
    // a racing program moves the folder after the reader opened it, and puts another at its name
    let orders = on(&clock).resolver(Box::new(move |folder: &fs::File| {
        fs::rename(&d, &m)?;
        fs::create_dir(&d)?;
        real_path(folder)
    }));
    let got = orders.start(&format!("dir={}", dir.display()));
    assert!(
        got.is_ok(),
        "the start goes on in the opened folder ({got:?})"
    );
    let status = got.unwrap();
    assert!(
        fs::read_dir(&dir).unwrap().next().is_none(),
        "none in the folder now at the name"
    );
    for name in ["shots.jsonl", "strip.jsonl"] {
        assert!(
            moved.join(name).is_file(),
            "{name} in the folder that was opened"
        );
    }
    assert_eq!(
        status["order"]["dir"],
        moved.display().to_string(),
        "the order names the opened folder's real path"
    );
    fs::remove_dir_all(&dir).unwrap();
    fs::remove_dir_all(&moved).unwrap();
}

#[test]
fn a_start_while_the_game_is_closed_is_refused_before_any_manifest() {
    let dir = fresh("no-game");
    let clock = Arc::new(Mutex::new(0.0));
    let orders = on(&clock);
    orders.set_game(Box::new(|| false));
    assert_eq!(
        orders.start(&format!("dir={}", dir.display())),
        Err((409, NO_GAME.to_string()))
    );
    assert!(
        fs::read_dir(&dir).unwrap().next().is_none(),
        "no manifest: the folder stays free for a retry"
    );
    assert_eq!(orders.status()["reason"], NO_GAME);
    orders.set_game(Box::new(|| true));
    assert!(
        orders.start(&format!("dir={}", dir.display())).is_ok(),
        "the same folder once the game runs"
    );
    fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn a_start_that_the_fall_back_overtakes_is_refused_and_leaves_no_manifest() {
    let dir = fresh("overtaken");
    let clock = Arc::new(Mutex::new(0.0));
    let cell: Arc<OnceLock<Weak<Orders>>> = Arc::default();
    let c = Arc::clone(&cell);
    // the capability goes off while the start makes its files (the tool refused --shots)
    let orders = Arc::new(on(&clock).sink(Box::new(move |file: fs::File| {
        if let Some(orders) = c.get().and_then(Weak::upgrade) {
            orders.off("the capture tool refused --shots");
        }
        let lines: Box<dyn Lines> = Box::new(file);
        lines
    })));
    cell.set(Arc::downgrade(&orders)).ok();
    assert_eq!(
        orders.start(&format!("dir={}", dir.display())),
        Err((409, OFF.to_string()))
    );
    assert!(
        fs::read_dir(&dir).unwrap().next().is_none(),
        "its manifests are removed"
    );
    let status = orders.status();
    assert_eq!(
        (status["order"].clone(), status["reason"].clone()),
        (Value::Null, json!("the capture tool refused --shots")),
        "no order; the fall-back's reason is kept"
    );
    fs::remove_dir_all(&dir).unwrap();
}

/// A writer whose second write is short and whose third fails; what it holds is shared.
struct Torn {
    held: Arc<Mutex<Vec<u8>>>,
    n: usize,
}

impl Lines for Torn {
    fn write_line(&mut self, data: &[u8]) -> io::Result<usize> {
        self.n += 1;
        let mut held = self.held.lock().unwrap();
        match self.n {
            2 => {
                held.extend(&data[..data.len() - 1]); // all but the newline
                Ok(data.len() - 1)
            }
            3 => {
                held.extend(&data[..3]);
                Err(io::Error::other("disk full"))
            }
            _ => {
                held.extend(data);
                Ok(data.len())
            }
        }
    }
    fn cut(&mut self, len: u64) -> io::Result<()> {
        self.held.lock().unwrap().truncate(len as usize);
        Ok(())
    }
}

#[test]
fn a_short_or_failed_write_is_cut_back_to_the_last_good_line() {
    let held = Arc::new(Mutex::new(Vec::new()));
    let tx = strip_writer(Box::new(Torn {
        held: Arc::clone(&held),
        n: 0,
    }));
    for n in 1..=4 {
        tx.send(format!("{{\"n\": {n}}}\n").into_bytes()).unwrap();
    }
    drop(tx);
    let end = Instant::now() + Duration::from_secs(5);
    while !held.lock().unwrap().ends_with(b"{\"n\": 4}\n") && Instant::now() < end {
        std::thread::sleep(Duration::from_millis(10));
    }
    assert_eq!(
        String::from_utf8(held.lock().unwrap().clone()).unwrap(),
        "{\"n\": 1}\n{\"n\": 4}\n",
        "the short line and the failed one are cut back, with no newline added"
    );
}

#[test]
fn a_strip_line_of_a_frame() {
    let frame = |ms: Option<u32>| Frame {
        version: 3,
        session: 87,
        seq: 4711,
        dwell: 10,
        fast: ms.map_or(vec![], |ms| vec![("time", Some(vec![("ms", ms)]))]),
        chunk: None,
        two: None,
        directory: None,
        ring: None,
    };
    assert_eq!(
        strip_line(5, Some(&frame(Some(54919)))),
        json!({"display_ns": 5, "session": 87, "seq": 4711, "time_ms": 54919})
    );
    // the time wraps every 65.536 s: the lines give it as it came, a reader takes the difference
    // modulo 65536
    let (late, early) = (
        strip_line(6, Some(&frame(Some(65535)))),
        strip_line(7, Some(&frame(Some(0)))),
    );
    assert_eq!(
        (late["time_ms"].clone(), early["time_ms"].clone()),
        (json!(65535), json!(0))
    );
    assert_eq!(
        (early["time_ms"].as_u64().unwrap() + 65536 - late["time_ms"].as_u64().unwrap()) % 65536,
        1,
        "a difference across 65535 to 0 is 1 ms"
    );
    assert_eq!(
        strip_line(8, Some(&frame(None))),
        json!({"display_ns": 8, "session": 87, "seq": 4711, "time_ms": null}),
        "no time section (an addon before 2.8.0): time_ms null, session and seq kept"
    );
    assert_eq!(
        strip_line(9, None),
        json!({"display_ns": 9, "session": null, "seq": null, "time_ms": null}),
        "a strip frame that did not decode: nulls"
    );
}

#[test]
fn the_band_is_kept_only_while_get_band_asks() {
    // review of #618, round 2: raw bytes only when GET /band asked within the last 5 s
    let orders = Orders::default();
    assert!(
        !orders.want().on(),
        "no GET /band yet: no frame keeps its bytes"
    );
    assert_eq!(
        orders.band(),
        None,
        "the first GET /band finds no frame kept"
    );
    assert!(orders.want().on(), "from it on, frames keep their bytes");
    orders.set_band(vec![1, 2, 3, 200]);
    assert_eq!(
        orders.band().map(|b| b.to_vec()),
        Some(vec![1, 2, 3, 200]),
        "the next GET /band gives the last strip frame as received"
    );
}

/// A writer whose writes are all short and whose cut fails; it counts its writes.
struct Uncut(Arc<Mutex<usize>>);

impl Lines for Uncut {
    fn write_line(&mut self, data: &[u8]) -> io::Result<usize> {
        *self.0.lock().unwrap() += 1;
        Ok(data.len() - 1)
    }
    fn cut(&mut self, _len: u64) -> io::Result<()> {
        Err(io::Error::other("read-only file system"))
    }
}

#[test]
fn a_failed_cut_stops_the_writer() {
    let writes = Arc::new(Mutex::new(0));
    let tx = strip_writer(Box::new(Uncut(Arc::clone(&writes))));
    let end = Instant::now() + Duration::from_secs(5);
    let mut stopped = false;
    while Instant::now() < end {
        if tx.send(b"{\"n\": 1}\n".to_vec()).is_err() {
            stopped = true;
            break;
        }
        std::thread::sleep(Duration::from_millis(10));
    }
    assert!(
        stopped && *writes.lock().unwrap() == 1,
        "no line after a torn tail that could not be cut ({} writes)",
        writes.lock().unwrap()
    );
}

/// A writer whose writes wait until its time (review of #618, round 2: a limit, so that a
/// caller that waits on it ends and fails its time check instead of hanging the test).
struct Blocked(Instant);

impl Lines for Blocked {
    fn write_line(&mut self, data: &[u8]) -> io::Result<usize> {
        std::thread::sleep(self.0.saturating_duration_since(Instant::now()));
        Ok(data.len())
    }
    fn cut(&mut self, _len: u64) -> io::Result<()> {
        Ok(())
    }
}

#[test]
fn a_blocked_writer_drops_lines_and_counts_them() {
    let dir = fresh("blocked");
    let clock = Arc::new(Mutex::new(0.0));
    let until = Instant::now() + Duration::from_secs(10);
    let orders = on(&clock).sink(Box::new(move |_file: fs::File| {
        let lines: Box<dyn Lines> = Box::new(Blocked(until));
        lines
    }));
    let id = orders.start(&format!("dir={}", dir.display())).unwrap()["order"]["order"]
        .as_u64()
        .unwrap();
    let began = Instant::now();
    for n in 0..100 {
        orders.strip(id, &json!({"display_ns": n + 1}));
    }
    assert!(
        began.elapsed() < Duration::from_secs(1),
        "the caller never waits for the writer"
    );
    let dropped = orders.status()["strip_dropped"].as_u64().unwrap();
    assert!(
        (35..=99).contains(&dropped),
        "the lines past the channel's 64 are dropped and counted ({dropped})"
    );
    fs::remove_dir_all(&dir).unwrap();
}
