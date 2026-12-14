//! `--fights DIR` after round 1 of the review of #756 (docs/FIGHTS.md): the day files are the one source of truth and
//! `index.jsonl` is derived from them; one writer thread does all file work; the capture loop's hand-off never
//! blocks. The cases of the first design's tests (F1 to F10, L2 of docs/plans/449.md) are here on this API. F7 and
//! F10 changed: an index line that fails no longer holds a record back, and every day line joins the index.

use hellolink::fights::{Fights, QUEUE, Record, Said, Unread, Writer};
use hellolink::pulls::file_for;
use hellolink::strip1::{Packing, Row, chunks_of, pack_object};
use hellolink::watch::Watcher;
use serde_json::{Value, json};
use std::fs;
use std::io::{self, Write};
use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU32, Ordering};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

/// The frame's Unix time of most tests.
const T: f64 = 1_797_260_031.42;

/// A folder of this test that does not exist yet.
fn folder(name: &str) -> PathBuf {
    let dir = std::env::temp_dir().join(format!("hellolink-fw-{name}-{}", std::process::id()));
    let _ = fs::remove_dir_all(&dir);
    let _ = fs::remove_file(&dir);
    dir
}

/// A record's JSON text.
fn text(key: &str, rev: u64) -> String {
    format!(r#"{{"v":4,"key":"{key}","rev":{rev}}}"#)
}

/// A record made whole at `t`, with no character.
#[expect(
    clippy::unwrap_used,
    reason = "a helper of tests: a failed unwrap is the test's failure"
)]
fn record(key: &str, rev: u64, t: f64) -> Record {
    Record::read(0, Some(text(key, rev)), t, Value::Null).unwrap()
}

/// A day line as the reader writes it, for a file made by hand.
fn day_line(key: &str, rev: u64) -> String {
    let body = text(key, rev);
    format!(r#"{{"t":1,"w":1,"char":null,"key":"{key}","rev":{rev},"record":{body}}}"#)
}

fn index_line(key: &str, rev: u64) -> String {
    format!(r#"{{"key":"{key}","rev":{rev}}}"#)
}

/// The lines of a file; none when it cannot be read.
fn lines(path: &Path) -> Vec<String> {
    fs::read_to_string(path)
        .map(|t| t.lines().map(str::to_string).collect())
        .unwrap_or_default()
}

/// The index's lines, sorted.
fn index(dir: &Path) -> Vec<String> {
    let mut all = lines(&dir.join("index.jsonl"));
    all.sort();
    all
}

fn written(said: &Said) -> Vec<(Value, Value)> {
    said.events
        .iter()
        .map(|e| (e["key"].clone(), e["rev"].clone()))
        .collect()
}

/// The real clock, for a writer's thread.
fn real() -> f64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0.0, |d| d.as_secs_f64())
}

/// A `state` event of strip session `session`.
fn state(session: u64) -> Value {
    json!({"kind": "state", "session": session, "seq": 1, "fast": {}})
}

/// Object 10, the character, with its GUID.
fn character(guid: &str) -> Value {
    json!({"kind": "object", "id": 10, "format": 1, "text": format!(r#"{{"guid":"{guid}"}}"#)})
}

/// F1: the line, keys in order, the record's text as it came; its event; its index line.
#[test]
fn the_line_its_event_and_its_index_line() {
    let dir = folder("line");
    let body = r#"{"v":4, "key":"hf1-f1","rev":2}"#;
    let r = Record::read(1, Some(body.to_string()), T, json!("Player-0000-00000000")).unwrap();
    let mut w = Writer::open(&dir);
    let mut said = Said::default();
    assert!(w.write(&r, T + 0.16, &mut said));
    let path = file_for(&dir, T);
    assert_eq!(
        lines(&path),
        [format!(
            r#"{{"t":1797260031.42,"w":1797260031.58,"char":"Player-0000-00000000","key":"hf1-f1","rev":2,"record":{body}}}"#
        )]
    );
    assert_eq!(
        said.events,
        [
            json!({"kind": "fight", "key": "hf1-f1", "rev": 2, "char": "Player-0000-00000000",
            "file": path.to_str().unwrap(), "line": 1})
        ]
    );
    assert!(said.notes.is_empty(), "{:?}", said.notes);
    assert_eq!(index(&dir), [index_line("hf1-f1", 2)]);
    fs::remove_dir_all(&dir).unwrap();
}

/// F2 and F3: a `(key, rev)` once, also after a restart (read from the day files); no lower or equal `rev`.
#[test]
fn a_key_and_rev_once_also_after_a_restart_and_no_lower_rev() {
    let dir = folder("once");
    let mut w = Writer::open(&dir);
    let mut said = Said::default();
    for (rev, at) in [(3, T), (3, T + 1.0), (2, T + 2.0), (4, T + 3.0)] {
        assert!(w.write(&record("hf1-f2", rev, T), at, &mut said));
    }
    assert_eq!(
        written(&said),
        [(json!("hf1-f2"), json!(3)), (json!("hf1-f2"), json!(4))]
    );
    let mut again = Writer::open(&dir);
    let mut later = Said::default();
    for rev in [2, 3, 4] {
        assert!(again.write(&record("hf1-f2", rev, T), T + 300.0, &mut later));
    }
    assert!(later.events.is_empty(), "{:?}", later.events);
    assert_eq!(lines(&file_for(&dir, T)).len(), 2);
    assert_eq!(index(&dir).len(), 2);
    fs::remove_dir_all(&dir).unwrap();
}

/// F4 and F9: a record with no `rev` is rev 1; format 254 is too large; 255, a text that is no record, or a text
/// with a line break is not readable.
#[test]
fn what_a_record_is() {
    let gap = r#"{"v":4,"key":"hf1-f4","gap":true}"#;
    let r = Record::read(0, Some(gap.to_string()), T, Value::Null).unwrap();
    assert_eq!((r.key.as_str(), r.rev, r.text.as_str()), ("hf1-f4", 1, gap));
    assert_eq!(
        Record::read(254, None, T, Value::Null),
        Err(Unread::TooLarge)
    );
    assert_eq!(Record::read(255, None, T, Value::Null), Err(Unread::Bad));
    let bad = |s: &str| Record::read(0, Some(s.to_string()), T, Value::Null);
    assert_eq!(bad("not a record"), Err(Unread::Bad));
    assert_eq!(bad(r#"{"rev":1}"#), Err(Unread::Bad));
    assert_eq!(bad("{\"key\":\"hf1-x\",\n\"rev\":1}"), Err(Unread::Bad));
}

/// F5: the day file is the local date of the frame's time.
#[test]
fn midnight_gives_two_files() {
    use chrono::TimeZone;
    let dir = folder("midnight");
    let midnight = chrono::Local
        .with_ymd_and_hms(2026, 12, 15, 0, 0, 0)
        .earliest()
        .unwrap()
        .timestamp() as f64;
    let mut w = Writer::open(&dir);
    let mut said = Said::default();
    assert!(w.write(&record("hf1-f5a", 1, midnight - 1.0), midnight, &mut said));
    assert!(w.write(
        &record("hf1-f5b", 1, midnight + 1.0),
        midnight + 2.0,
        &mut said
    ));
    let (before, after) = (
        file_for(&dir, midnight - 1.0),
        file_for(&dir, midnight + 1.0),
    );
    assert_ne!(before, after);
    assert!(lines(&before).len() == 1 && lines(&before)[0].contains("hf1-f5a"));
    assert!(lines(&after).len() == 1 && lines(&after)[0].contains("hf1-f5b"));
    fs::remove_dir_all(&dir).unwrap();
}

/// F6: a folder that is a file holds the record back, said once; once it is a folder the record is written, `t` the
/// frame's time and `w` the time of the write that worked.
#[test]
fn a_folder_that_cannot_be_read_holds_the_record_back_said_once() {
    let dir = folder("file");
    fs::write(&dir, "a file, not a folder").unwrap();
    let r = record("hf1-f6", 1, T);
    let mut w = Writer::open(&dir);
    let mut said = Said::default();
    assert!(!w.write(&r, T, &mut said));
    assert_eq!(said.notes.len(), 1, "{:?}", said.notes);
    assert!(said.notes[0].starts_with("--fights "), "{:?}", said.notes);
    let mut again = Said::default();
    assert!(!w.write(&r, T + 5.0, &mut again));
    assert_eq!(again, Said::default(), "said once");
    fs::remove_file(&dir).unwrap();
    let mut ok = Said::default();
    assert!(w.write(&r, T + 10.0, &mut ok));
    assert_eq!(written(&ok), [(json!("hf1-f6"), json!(1))]);
    let line: Value = serde_json::from_str(&lines(&file_for(&dir, T))[0]).unwrap();
    assert_eq!(
        (line["t"].clone(), line["w"].clone()),
        (json!(T), json!(T + 10.0))
    );
    fs::remove_dir_all(&dir).unwrap();
}

/// P1-a (round 1 of #756): A and B written, A's index line lost. A restart reads the day files, so A sent again is no
/// second line, and the index gets A's line back.
#[test]
fn a_restart_over_an_index_that_lacks_a_written_line_writes_no_line_twice() {
    let dir = folder("lost");
    fs::create_dir_all(&dir).unwrap();
    let day = file_for(&dir, T);
    let both = format!("{}\n{}\n", day_line("hf1-a", 1), day_line("hf1-b", 1));
    fs::write(&day, both).unwrap();
    fs::write(
        dir.join("index.jsonl"),
        format!("{}\n", index_line("hf1-b", 1)),
    )
    .unwrap();
    let mut w = Writer::open(&dir);
    let mut said = Said::default();
    assert!(w.write(&record("hf1-a", 1, T), T, &mut said));
    assert!(w.write(&record("hf1-b", 1, T), T, &mut said));
    assert!(said.events.is_empty(), "{:?}", said.events);
    assert_eq!(lines(&day).len(), 2);
    assert_eq!(
        index(&dir),
        [index_line("hf1-a", 1), index_line("hf1-b", 1)]
    );
    fs::remove_dir_all(&dir).unwrap();
}

/// P1-b (round 1 of #756) and F8: an index that cannot be written never holds a record back and never drops one.
/// Each record's line comes once, its event at once, the failure said once; the index is whole again after.
#[test]
fn an_index_that_cannot_be_written_never_holds_a_record_back() {
    let dir = folder("index");
    fs::create_dir_all(dir.join("index.jsonl")).unwrap(); // a folder: no line can be appended to it
    let mut w = Writer::open(&dir);
    let mut said = Said::default();
    let keys: Vec<String> = (0..301).map(|i| format!("hf1-n-{i}")).collect();
    for key in &keys {
        assert!(w.write(&record(key, 1, T), T, &mut said));
    }
    assert_eq!(said.events.len(), 301, "every record written at once");
    assert_eq!(said.notes.len(), 1, "said once: {:?}", said.notes);
    // sent again while the index fails: no second line
    let mut again = Said::default();
    assert!(w.write(&record("hf1-n-0", 1, T), T + 1.0, &mut again));
    assert!(again.events.is_empty() && again.notes.is_empty());
    fs::remove_dir(dir.join("index.jsonl")).unwrap();
    let mut later = Said::default();
    assert!(w.write(&record("hf1-last", 1, T), T + 2.0, &mut later));
    assert_eq!(written(&later), [(json!("hf1-last"), json!(1))]);
    assert_eq!(later.events[0]["line"], 302);
    assert_eq!(lines(&file_for(&dir, T)).len(), 302);
    let mut want: Vec<String> = keys.iter().map(|k| index_line(k, 1)).collect();
    want.push(index_line("hf1-last", 1));
    want.sort();
    assert_eq!(index(&dir), want, "the index is whole again");
    fs::remove_dir_all(&dir).unwrap();
}

/// F7, now at a start: a day file whose last line lacks its newline holds that record (no second line); the next
/// line goes after a newline. A half line of another record stays a line of its own.
#[test]
fn a_day_file_that_ends_without_its_newline() {
    let dir = folder("open");
    fs::create_dir_all(&dir).unwrap();
    let day = file_for(&dir, T);
    fs::write(&day, day_line("hf1-a", 1)).unwrap();
    let mut w = Writer::open(&dir);
    let mut said = Said::default();
    assert!(w.write(&record("hf1-a", 1, T), T, &mut said));
    assert!(said.events.is_empty(), "{:?}", said.events);
    assert!(w.write(&record("hf1-b", 1, T), T, &mut said));
    assert_eq!(said.events[0]["line"], 2);
    let all = lines(&day);
    assert!(
        all.len() == 2 && all[1].contains(r#""key":"hf1-b""#),
        "{all:?}"
    );
    assert!(fs::read_to_string(&day).unwrap().ends_with('\n'));
    // a half line of another record
    fs::write(
        &day,
        format!("{}\n{{\"t\":1,\"key\":\"hf1-x", day_line("hf1-a", 1)),
    )
    .unwrap();
    let mut w = Writer::open(&dir);
    let mut said = Said::default();
    assert!(w.write(&record("hf1-c", 1, T), T, &mut said));
    assert_eq!(said.events[0]["line"], 3);
    let all = lines(&day);
    assert!(
        all.len() == 3 && all[2].contains(r#""key":"hf1-c""#),
        "{all:?}"
    );
    fs::remove_dir_all(&dir).unwrap();
}

/// F10, now for every day file: at a start each day line's `(key, rev)` that the index lacks joins it.
#[test]
fn at_a_start_every_day_line_the_index_lacks_joins_it() {
    let dir = folder("start");
    fs::create_dir_all(&dir).unwrap();
    fs::write(
        dir.join("2026-12-13.jsonl"),
        format!("{}\n", day_line("hf1-old", 1)),
    )
    .unwrap();
    let newest = format!("{}\n{}\n", day_line("hf1-a", 1), day_line("hf1-b", 2));
    fs::write(dir.join("2026-12-14.jsonl"), newest).unwrap();
    fs::write(
        dir.join("index.jsonl"),
        format!("{}\n", index_line("hf1-a", 1)),
    )
    .unwrap();
    let mut w = Writer::open(&dir);
    let mut said = Said::default();
    assert!(w.ready(&mut said));
    w.tend(&mut said);
    assert_eq!(
        index(&dir),
        [
            index_line("hf1-a", 1),
            index_line("hf1-b", 2),
            index_line("hf1-old", 1)
        ]
    );
    for (key, rev) in [("hf1-b", 2), ("hf1-a", 1), ("hf1-old", 1)] {
        assert!(w.write(&record(key, rev, T), T, &mut said));
    }
    assert!(said.events.is_empty(), "{:?}", said.events);
    assert!(w.write(&record("hf1-b", 3, T), T, &mut said));
    assert_eq!(written(&said), [(json!("hf1-b"), json!(3))]);
    fs::remove_dir_all(&dir).unwrap();
}

/// A format-3 row as the reader reads it: object 30's chunk `index` of `count` at `version`, named in the directory.
#[expect(
    clippy::unwrap_used,
    reason = "a helper of tests: a failed unwrap is the test's failure"
)]
fn row3(seq: u16, version: u16, index: u8, count: u8, data: &[u8]) -> Row {
    use hellolink_format::three::{self, DIRECTORY, FAST};
    let fast = [0u8; 67];
    let [hi, lo] = version.to_be_bytes();
    let dir = [30, hi, lo];
    let sections: [(u8, &[u8]); 2] = [(FAST, &fast), (DIRECTORY, &dir)];
    let c = three::Chunk {
        oid: 30,
        version,
        index,
        count,
        data,
    };
    let bytes = three::pack(4711, 10, seq, &sections, Some(&c)).unwrap();
    Row {
        session: Some(4711),
        depth: Some(4),
        levels: [None; 4],
        format: 3,
        more: vec![],
        frame: Some(hellolink::strip2::unpack_any(&bytes).unwrap()),
        why: None,
        apart: None,
        square: 1.0,
        r#box: None,
        grid: None,
        raw: Some(bytes),
        palette: None,
        ramp: None,
        lanes: 1,
    }
}

/// L2 (docs/plans/449.md, section 2.4): a first send whose second chunk is never read gives no line; the second
/// send, 30 s after the first, gives the one line; the third gives none. Its `w` is 30 s or more after the store.
#[test]
fn l2_a_missed_first_send_is_written_by_the_second() {
    let dir = folder("l2");
    let stored = 1_797_260_000.0;
    let body = r#"{"v":4,"key":"hf1-l2","rev":1}"#;
    let parts = chunks_of(&pack_object(Some(body), Packing::Plain), 20);
    assert_eq!(parts.len(), 2);
    let mut watcher = Watcher::default();
    let mut w = Writer::open(&dir);
    let mut said = Said::default();
    let mut seq = 0u16;
    // (version, the chunks read, the time of the send's first chunk after the store)
    let sends: [(u16, &[u8], f64); 3] = [(1, &[0], 0.1), (2, &[0, 1], 30.5), (3, &[0, 1], 330.5)];
    for (version, read, at) in sends {
        for (k, &i) in read.iter().enumerate() {
            seq += 1;
            let now = stored + at + 0.1 * f64::from(u8::try_from(k).unwrap());
            let row = row3(seq, version, i, 2, &parts[usize::from(i)]);
            watcher.feed_row(Some(row), now);
            for (format, text) in watcher.take_fights() {
                let r = Record::read(format, text, now, Value::Null).unwrap();
                assert!(w.write(&r, now, &mut said));
            }
        }
    }
    assert_eq!(said.events.len(), 1, "{:?}", said.events);
    let all = lines(&file_for(&dir, stored));
    assert_eq!(all.len(), 1);
    let line: Value = serde_json::from_str(&all[0]).unwrap();
    // 30 s or more: a sample over 10 s
    assert!(line["w"].as_f64().unwrap() - stored >= 30.0, "{line}");
    fs::remove_dir_all(&dir).unwrap();
}

/// P1-c (round 1 of #756): the capture loop's hand-off never blocks. A writer held back by a folder that is a file
/// takes one record and waits 5 s; the queue holds `QUEUE` more; each record past them is dropped, counted and said.
/// The reader's end does not wait out the writer's 5 s.
#[test]
fn the_hand_off_never_blocks_and_a_full_queue_counts_a_drop() {
    let dir = folder("full");
    fs::write(&dir, "a file, not a folder").unwrap();
    let mut f = Fights::start(&dir, real);
    let records: Vec<(u8, Option<String>)> = (0..QUEUE + 100)
        .map(|i| (0, Some(text(&format!("hf1-q-{i}"), 1))))
        .collect();
    let start = Instant::now();
    let notes = f.hand(&[], records, T);
    assert!(
        start.elapsed() < Duration::from_secs(1),
        "{:?}",
        start.elapsed()
    );
    assert!((99..=100).contains(&f.dropped), "{}", f.dropped);
    let said_dropped = notes.iter().filter(|n| n.contains("dropped")).count();
    assert_eq!(u64::try_from(said_dropped).unwrap(), f.dropped, "{notes:?}");
    let start = Instant::now();
    let said = f.end();
    assert!(
        start.elapsed() < Duration::from_secs(2),
        "{:?}",
        start.elapsed()
    );
    assert!(said.events.is_empty(), "{:?}", said.events);
    fs::remove_file(&dir).unwrap();
}

/// The calls of `tick`, the clock of `w_is_taken_at_each_records_own_write`.
static TICKS: AtomicU32 = AtomicU32::new(0);

/// A clock that moves on 1 s at each call.
fn tick() -> f64 {
    T + f64::from(TICKS.fetch_add(1, Ordering::SeqCst))
}

/// P1-c: `w` is the time of each record's own write, not one time for all the records written together.
#[test]
fn w_is_taken_at_each_records_own_write() {
    let dir = folder("w");
    let mut f = Fights::start(&dir, tick);
    let two = vec![(0, Some(text("hf1-w1", 1))), (0, Some(text("hf1-w2", 1)))];
    assert!(f.hand(&[], two, T).is_empty());
    let said = f.end();
    assert_eq!(written(&said).len(), 2, "{said:?}");
    let w: Vec<f64> = lines(&file_for(&dir, T))
        .iter()
        .map(|l| {
            serde_json::from_str::<Value>(l).unwrap()["w"]
                .as_f64()
                .unwrap()
        })
        .collect();
    assert!(w.len() == 2 && w[1] > w[0], "{w:?}");
    fs::remove_dir_all(&dir).unwrap();
}

/// Takes from `f` until `want` holds of what came, for up to `secs` seconds.
fn wait_for(f: &mut Fights, secs: u64, want: impl Fn(&Said) -> bool) -> Said {
    let mut all = Said::default();
    let end = Instant::now() + Duration::from_secs(secs);
    while !want(&all) && Instant::now() < end {
        let said = f.take();
        all.events.extend(said.events);
        all.notes.extend(said.notes);
        std::thread::sleep(Duration::from_millis(20));
    }
    assert!(want(&all), "{all:?}");
    all
}

/// Sets a file's or a folder's mode (the tests do not run as root, so the mode holds).
#[expect(
    clippy::unwrap_used,
    reason = "a helper of tests: a failed unwrap is the test's failure"
)]
fn mode(path: &Path, mode: u32) {
    fs::set_permissions(path, fs::Permissions::from_mode(mode)).unwrap();
}

/// Round 2 of #756, P2-2 (replaces round 1's `the_writer_tries_again_5_s_later`, which raced: its first note could
/// be the start's read, and a sleep did not order the write after it). The folder can be read but no file can be made
/// in it, so the start works and the first note is the writer's own signal that the record's first write failed. The
/// record lands 5 s later, `t` its frame's time and `w` the time of the write that worked.
#[test]
fn the_writer_tries_a_failed_write_again_5_s_later() {
    let dir = folder("retry");
    fs::create_dir_all(&dir).unwrap();
    mode(&dir, 0o555);
    let mut f = Fights::start(&dir, real);
    let t = real();
    assert!(f.hand(&[], vec![(0, Some(text("hf1-r", 1)))], t).is_empty());
    let failed = wait_for(&mut f, 3, |s| !s.notes.is_empty());
    assert!(failed.events.is_empty() && failed.notes.len() == 1);
    assert!(
        failed.notes[0].contains("record hf1-r rev 1 was not written"),
        "{:?}",
        failed.notes
    );
    mode(&dir, 0o755);
    let landed = wait_for(&mut f, 10, |s| !s.events.is_empty());
    assert_eq!(written(&landed), [(json!("hf1-r"), json!(1))]);
    let line: Value = serde_json::from_str(&lines(&file_for(&dir, t))[0]).unwrap();
    let (lt, lw) = (line["t"].as_f64().unwrap(), line["w"].as_f64().unwrap());
    assert!((lt - t).abs() < 0.01, "t {lt} against {t}");
    assert!(lw - t > 4.0, "w {lw} is the later write's, t {t}");
    let _ = f.end();
    fs::remove_dir_all(&dir).unwrap();
}

/// A clock that never returns: a writer step that stalls, as a disk that does not answer.
fn stall() -> f64 {
    loop {
        std::thread::sleep(Duration::from_secs(60));
    }
}

/// Round 2 of #756, P1-1: the reader's end waits for a stalled writer for a bound only, then leaves it and says how many
/// records handed to it were not written.
#[test]
fn the_end_does_not_wait_for_a_writer_that_stalls() {
    let dir = folder("stall");
    let mut f = Fights::start(&dir, stall);
    let three: Vec<(u8, Option<String>)> = (0..3)
        .map(|i| (0, Some(text(&format!("hf1-s-{i}"), 1))))
        .collect();
    assert!(f.hand(&[], three, T).is_empty());
    let start = Instant::now();
    let said = f.end();
    let took = start.elapsed();
    assert!(took < Duration::from_secs(8), "{took:?}");
    assert!(said.events.is_empty(), "{:?}", said.events);
    assert!(
        said.notes.iter().any(|n| n.contains("3 records")),
        "{:?}",
        said.notes
    );
}

/// Round 2 of #756, P1-2 (a): an index that cannot be read is no empty index. No index line is written until it
/// reads (said once); day lines go on. Once it reads, only the lines it lacks join it.
#[test]
fn an_index_that_cannot_be_read_gets_no_line_until_it_can() {
    let dir = folder("unread-index");
    fs::create_dir_all(&dir).unwrap();
    let both = format!("{}\n{}\n", day_line("hf1-a", 1), day_line("hf1-b", 1));
    fs::write(file_for(&dir, T), both).unwrap();
    let path = dir.join("index.jsonl");
    fs::write(&path, format!("{}\n", index_line("hf1-a", 1))).unwrap();
    mode(&path, 0o200);
    let mut w = Writer::open(&dir);
    let mut said = Said::default();
    assert!(w.ready(&mut said));
    w.tend(&mut said);
    w.tend(&mut said);
    assert_eq!(said.notes.len(), 1, "said once: {:?}", said.notes);
    assert!(w.write(&record("hf1-c", 1, T), T, &mut said));
    assert_eq!(written(&said), [(json!("hf1-c"), json!(1))]);
    mode(&path, 0o600);
    w.tend(&mut said);
    assert_eq!(
        index(&dir),
        [
            index_line("hf1-a", 1),
            index_line("hf1-b", 1),
            index_line("hf1-c", 1)
        ]
    );
    fs::remove_dir_all(&dir).unwrap();
}

/// The calls of `part`, the index append of `an_index_append_that_fails_part_way_writes_each_line_once`.
static PARTS: AtomicU32 = AtomicU32::new(0);

/// An index append that fails part way: it writes only the first line it is given and fails when it was given more,
/// and its second call fails with nothing written.
fn part(path: &Path, text: &str) -> io::Result<()> {
    if PARTS.fetch_add(1, Ordering::SeqCst) == 1 {
        return Err(io::Error::other("the second call fails"));
    }
    let first = text.lines().next().unwrap_or_default();
    let mut f = fs::OpenOptions::new()
        .create(true)
        .append(true)
        .open(path)?;
    f.write_all(format!("{first}\n").as_bytes())?;
    if text.lines().count() > 1 {
        return Err(io::Error::other("only the first line was written"));
    }
    Ok(())
}

/// Round 2 of #756, P1-2 (b): index lines are appended one at a time and each success is kept, so a try again after a
/// failure writes only the lines still missing.
#[test]
fn an_index_append_that_fails_part_way_writes_each_line_once() {
    let dir = folder("part");
    fs::create_dir_all(&dir).unwrap();
    let both = format!("{}\n{}\n", day_line("hf1-a", 1), day_line("hf1-b", 1));
    fs::write(file_for(&dir, T), both).unwrap();
    let mut w = Writer::open(&dir).index_by(part);
    let mut said = Said::default();
    assert!(w.ready(&mut said));
    for _ in 0..3 {
        w.tend(&mut said);
    }
    assert_eq!(said.notes.len(), 1, "said once: {:?}", said.notes);
    assert_eq!(
        lines(&dir.join("index.jsonl")),
        [index_line("hf1-a", 1), index_line("hf1-b", 1)]
    );
    fs::remove_dir_all(&dir).unwrap();
}

/// Round 2 of #756, P1-3: a write that failed after its line and before its newline. Read again, the day file holds
/// the record; the try again finishes it as written (its event once, its index line), not as an old duplicate.
#[test]
fn a_line_written_without_its_newline_still_gets_its_event() {
    let dir = folder("newline");
    fs::create_dir_all(&dir).unwrap();
    mode(&dir, 0o555);
    let r = record("hf1-p", 2, T);
    let mut w = Writer::open(&dir);
    let mut said = Said::default();
    assert!(!w.write(&r, T, &mut said));
    assert!(said.events.is_empty() && said.notes.len() == 1);
    // what the failed write left: its line, with no newline
    mode(&dir, 0o755);
    let day = file_for(&dir, T);
    fs::write(&day, day_line("hf1-p", 2)).unwrap();
    let mut ok = Said::default();
    assert!(w.write(&r, T + 5.0, &mut ok));
    assert_eq!(written(&ok), [(json!("hf1-p"), json!(2))]);
    assert_eq!(ok.events[0]["line"], 1);
    assert_eq!(ok.events[0]["file"], day.to_str().unwrap());
    assert_eq!(index(&dir), [index_line("hf1-p", 2)]);
    let mut again = Said::default();
    assert!(w.write(&r, T + 6.0, &mut again));
    assert!(again.events.is_empty(), "{:?}", again.events);
    assert!(w.write(&record("hf1-q", 1, T), T + 7.0, &mut again));
    assert_eq!(again.events[0]["line"], 2);
    assert_eq!(lines(&day).len(), 2);
    fs::remove_dir_all(&dir).unwrap();
}

/// Round 2 of #756, P2-1: a day file that cannot be read at the start, and reads later with no new record, is read
/// again: the writer comes ready and mends the index.
#[test]
fn an_unreadable_day_file_that_recovers_comes_ready_with_no_new_record() {
    let dir = folder("unread-day");
    fs::create_dir_all(&dir).unwrap();
    let day = dir.join("2026-12-13.jsonl");
    fs::write(&day, format!("{}\n", day_line("hf1-u", 1))).unwrap();
    mode(&day, 0o000);
    let mut f = Fights::start(&dir, real);
    let failed = wait_for(&mut f, 3, |s| !s.notes.is_empty());
    assert!(
        failed.notes[0].contains("cannot be read"),
        "{:?}",
        failed.notes
    );
    mode(&day, 0o644);
    let end = Instant::now() + Duration::from_secs(10);
    while index(&dir).is_empty() && Instant::now() < end {
        std::thread::sleep(Duration::from_millis(50));
    }
    assert_eq!(index(&dir), [index_line("hf1-u", 1)]);
    let said = f.end();
    assert!(said.events.is_empty(), "{:?}", said.events);
    fs::remove_dir_all(&dir).unwrap();
}

/// F1's second half and F9: the character comes from object 10 and a new strip session forgets it; formats 254 and
/// 255 and a text that is no record are counted and said, with no line.
#[test]
fn the_character_and_the_counts() {
    let dir = folder("who");
    let mut f = Fights::start(&dir, real);
    let events = [state(7), character("Player-0000-00000000")];
    assert!(
        f.hand(&events, vec![(0, Some(text("hf1-c1", 1)))], T)
            .is_empty()
    );
    assert!(
        f.hand(&[state(8)], vec![(0, Some(text("hf1-c2", 1)))], T)
            .is_empty()
    );
    let unread = vec![
        (254, None),
        (255, None),
        (0, Some("not a record".to_string())),
    ];
    let notes = f.hand(&[], unread, T);
    assert_eq!(notes.len(), 3, "{notes:?}");
    assert_eq!((f.too_large, f.bad), (1, 2));
    let said = f.end();
    let who: Vec<(Value, Value)> = said
        .events
        .iter()
        .map(|e| (e["key"].clone(), e["char"].clone()))
        .collect();
    assert_eq!(
        who,
        [
            (json!("hf1-c1"), json!("Player-0000-00000000")),
            (json!("hf1-c2"), Value::Null)
        ]
    );
    fs::remove_dir_all(&dir).unwrap();
}

/// The calls of `half`, the index append of `an_index_line_whose_newline_failed_is_not_written_twice`.
static HALVES: AtomicU32 = AtomicU32::new(0);

/// An index append whose first call writes its line and fails on the newline; later calls append as `append_line`
/// does (after a newline when the file does not end with one).
fn half(path: &Path, text: &str) -> io::Result<()> {
    let mut f = fs::OpenOptions::new()
        .create(true)
        .append(true)
        .open(path)?;
    if HALVES.fetch_add(1, Ordering::SeqCst) == 0 {
        f.write_all(text.as_bytes())?;
        return Err(io::Error::other("the newline failed"));
    }
    let open = fs::read(path)?.last().is_some_and(|&b| b != b'\n');
    let before = if open { "\n" } else { "" };
    f.write_all(format!("{before}{text}\n").as_bytes())
}

/// Round 3 of #756, P1-A: an index line written whole whose newline failed is in the index: the try again reads the
/// index again and writes no second line for that `(key, rev)`.
#[test]
fn an_index_line_whose_newline_failed_is_not_written_twice() {
    let dir = folder("index-newline");
    fs::create_dir_all(&dir).unwrap();
    let both = format!("{}\n{}\n", day_line("hf1-a", 1), day_line("hf1-b", 1));
    fs::write(file_for(&dir, T), both).unwrap();
    let mut w = Writer::open(&dir).index_by(half);
    let mut said = Said::default();
    assert!(w.ready(&mut said));
    for _ in 0..3 {
        w.tend(&mut said);
    }
    assert_eq!(said.notes.len(), 1, "said once: {:?}", said.notes);
    assert_eq!(
        lines(&dir.join("index.jsonl")),
        [index_line("hf1-a", 1), index_line("hf1-b", 1)]
    );
    fs::remove_dir_all(&dir).unwrap();
}

/// An index append that never returns: an index step that stalls.
fn block(_: &Path, _: &str) -> io::Result<()> {
    loop {
        std::thread::sleep(Duration::from_secs(60));
    }
}

/// Round 3 of #756, P1-B: a record's event and its count come right after its day line, before its index line. With
/// the index step stalled, the event still comes, and the end does not count the record as not written.
#[test]
fn the_event_comes_before_a_stalled_index_line() {
    let dir = folder("index-stall");
    let mut f = Fights::start_writer(Writer::open(&dir).index_by(block), real);
    assert!(f.hand(&[], vec![(0, Some(text("hf1-i", 1)))], T).is_empty());
    let came = wait_for(&mut f, 3, |s| !s.events.is_empty());
    assert_eq!(written(&came), [(json!("hf1-i"), json!(1))]);
    let said = f.end();
    assert!(
        !said.notes.iter().any(|n| n.contains("not written")),
        "{:?}",
        said.notes
    );
    assert_eq!(lines(&file_for(&dir, T)).len(), 1);
    fs::remove_dir_all(&dir).unwrap();
}
