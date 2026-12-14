//! `--fights DIR` (docs/FIGHTS.md, #449 step (c)): one line for each new revision of a fight record, the index of
//! what was written, the retry of a failed append, and the counts (docs/plans/449.md, F1 to F10 and L2).

use hellolink::fights::{Fights, Said};
use hellolink::pulls::file_for;
use hellolink::strip1::{Packing, Row, chunks_of, pack_object};
use hellolink::watch::Watcher;
use serde_json::{Value, json};
use std::fs;
use std::path::{Path, PathBuf};

/// The frame's Unix time of most tests.
const T: f64 = 1_797_260_031.42;

/// A folder of this test that does not exist yet.
fn folder(name: &str) -> PathBuf {
    let dir = std::env::temp_dir().join(format!("hellolink-fights-{name}-{}", std::process::id()));
    let _ = fs::remove_dir_all(&dir);
    let _ = fs::remove_file(&dir);
    dir
}

/// A record whole on the strip, format 0: its JSON text.
fn record(key: &str, rev: u64) -> (u8, Option<String>) {
    (0, Some(format!(r#"{{"v":4,"key":"{key}","rev":{rev}}}"#)))
}

/// The lines of a file; none when it does not exist.
fn lines(path: &Path) -> Vec<String> {
    fs::read_to_string(path)
        .map(|t| t.lines().map(str::to_string).collect())
        .unwrap_or_default()
}

/// A `state` event of strip session `session`.
fn state(session: u64) -> Value {
    json!({"kind": "state", "session": session, "seq": 1, "fast": {}})
}

/// Object 10, the character, with its GUID.
fn character(guid: &str) -> Value {
    json!({"kind": "object", "id": 10, "format": 1, "text": format!(r#"{{"guid":"{guid}"}}"#)})
}

fn written(said: &Said) -> Vec<(Value, Value)> {
    said.events
        .iter()
        .map(|e| (e["key"].clone(), e["rev"].clone()))
        .collect()
}

#[test]
fn f1_the_line_and_its_event() {
    let dir = folder("f1");
    let mut f = Fights::open(&dir);
    // the record's text is written as it came, its space included: its SHA-256 is the game's
    let text = r#"{"v":4, "key":"hf1-f1","rev":2}"#;
    let said = f.turn(
        &[state(7), character("Player-0000-00000000")],
        vec![(1, Some(text.to_string()))],
        T,
    );
    let path = file_for(&dir, T);
    assert_eq!(
        lines(&path),
        [format!(
            r#"{{"t":1797260031.42,"w":1797260031.42,"char":"Player-0000-00000000","key":"hf1-f1","rev":2,"record":{text}}}"#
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
    assert_eq!(
        lines(&dir.join("index.jsonl")),
        [r#"{"key":"hf1-f1","rev":2}"#]
    );
    // a new strip session forgets the character: null until its object 10
    let said = f.turn(&[state(8)], vec![record("hf1-f1b", 1)], T + 1.0);
    assert_eq!(said.events[0]["char"], Value::Null);
    assert!(
        lines(&path)[1].contains(r#","char":null,"#),
        "{:?}",
        lines(&path)
    );
    fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn f2_a_key_and_rev_once_also_across_a_restart() {
    let dir = folder("f2");
    let mut f = Fights::open(&dir);
    let said = f.turn(&[], vec![record("hf1-f2", 1), record("hf1-f2", 1)], T);
    assert_eq!(written(&said), [(json!("hf1-f2"), json!(1))]);
    assert!(
        f.turn(&[], vec![record("hf1-f2", 1)], T + 30.0)
            .events
            .is_empty()
    );
    // a restart reads index.jsonl whole
    let mut again = Fights::open(&dir);
    assert!(
        again
            .turn(&[], vec![record("hf1-f2", 1)], T + 300.0)
            .events
            .is_empty()
    );
    assert_eq!(lines(&file_for(&dir, T)).len(), 1);
    assert_eq!(lines(&dir.join("index.jsonl")).len(), 1);
    fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn f3_no_lower_or_equal_rev() {
    let dir = folder("f3");
    let mut f = Fights::open(&dir);
    f.turn(&[], vec![record("hf1-f3", 3)], T);
    let said = f.turn(
        &[],
        vec![
            record("hf1-f3", 2),
            record("hf1-f3", 3),
            record("hf1-f3", 4),
        ],
        T + 1.0,
    );
    assert_eq!(written(&said), [(json!("hf1-f3"), json!(4))]);
    assert_eq!(lines(&file_for(&dir, T)).len(), 2);
    fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn f4_a_record_with_no_rev_is_rev_1() {
    let dir = folder("f4");
    let mut f = Fights::open(&dir);
    let gap = r#"{"v":4,"key":"hf1-f4","gap":true}"#;
    let said = f.turn(&[], vec![(0, Some(gap.to_string()))], T);
    assert_eq!(written(&said), [(json!("hf1-f4"), json!(1))]);
    assert!(
        lines(&file_for(&dir, T))[0]
            .ends_with(&format!(r#","key":"hf1-f4","rev":1,"record":{gap}}}"#))
    );
    // rev 1 again, with no rev or written out: no line
    let said = f.turn(
        &[],
        vec![(0, Some(gap.to_string())), record("hf1-f4", 1)],
        T + 1.0,
    );
    assert!(said.events.is_empty());
    fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn f5_midnight_gives_two_files() {
    use chrono::TimeZone;
    let dir = folder("f5");
    let midnight = chrono::Local
        .with_ymd_and_hms(2026, 12, 15, 0, 0, 0)
        .earliest()
        .unwrap()
        .timestamp() as f64;
    let mut f = Fights::open(&dir);
    f.turn(&[], vec![record("hf1-f5a", 1)], midnight - 1.0);
    f.turn(&[], vec![record("hf1-f5b", 1)], midnight + 1.0);
    let (before, after) = (
        file_for(&dir, midnight - 1.0),
        file_for(&dir, midnight + 1.0),
    );
    assert_ne!(before, after);
    assert!(lines(&before).len() == 1 && lines(&before)[0].contains("hf1-f5a"));
    assert!(lines(&after).len() == 1 && lines(&after)[0].contains("hf1-f5b"));
    fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn f6_a_failed_append_is_written_once_5_s_later() {
    let dir = folder("f6");
    fs::write(&dir, "a file, not a folder").unwrap();
    let mut f = Fights::open(&dir);
    let said = f.turn(&[], vec![record("hf1-f6", 1)], T);
    assert!(said.events.is_empty());
    assert_eq!(said.notes.len(), 1, "said: {:?}", said.notes);
    assert!(said.notes[0].starts_with("--fights "), "{:?}", said.notes);
    assert_eq!(f.waiting(), 1);
    let said = f.turn(&[], vec![], T + 1.0);
    assert!(said.events.is_empty() && said.notes.is_empty(), "said once");
    fs::remove_file(&dir).unwrap();
    assert!(
        f.turn(&[], vec![], T + 4.9).events.is_empty(),
        "not before 5 s"
    );
    let said = f.turn(&[], vec![], T + 5.0);
    assert_eq!(written(&said), [(json!("hf1-f6"), json!(1))]);
    assert_eq!(f.waiting(), 0);
    let line: Value = serde_json::from_str(&lines(&file_for(&dir, T))[0]).unwrap();
    assert_eq!(
        (line["t"].clone(), line["w"].clone()),
        (json!(T), json!(T + 5.0))
    );
    assert!(
        f.turn(&[], vec![], T + 10.0).events.is_empty(),
        "written once"
    );
    assert_eq!(lines(&file_for(&dir, T)).len(), 1);
    fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn f7_a_last_line_already_this_record_counts_as_written() {
    let dir = folder("f7");
    fs::create_dir_all(dir.join("index.jsonl")).unwrap(); // the index cannot be appended to
    let mut f = Fights::open(&dir);
    let said = f.turn(&[], vec![record("hf1-f7", 1)], T);
    assert!(said.events.is_empty(), "the index failed: not written yet");
    let path = file_for(&dir, T);
    let line = lines(&path)[0].clone();
    // the write ended before its newline
    fs::write(&path, &line).unwrap();
    fs::remove_dir(dir.join("index.jsonl")).unwrap();
    let said = f.turn(&[], vec![], T + 5.0);
    assert_eq!(written(&said), [(json!("hf1-f7"), json!(1))]);
    assert_eq!(said.events[0]["line"], 1);
    assert_eq!(
        fs::read_to_string(&path).unwrap(),
        format!("{line}\n"),
        "one line, its newline added"
    );
    assert_eq!(
        lines(&dir.join("index.jsonl")),
        [r#"{"key":"hf1-f7","rev":1}"#]
    );
    // a half line of another record: the next line starts on a line of its own
    fs::write(&path, format!("{line}\n{{\"t\":1,\"key\":\"hf1-x")).unwrap();
    let said = f.turn(&[], vec![record("hf1-f7b", 1)], T + 6.0);
    assert_eq!(said.events[0]["line"], 3);
    let all = lines(&path);
    assert_eq!(all.len(), 3);
    assert!(all[2].contains(r#""key":"hf1-f7b""#), "{all:?}");
    fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn f8_past_300_waiting_the_oldest_is_dropped_and_said() {
    let dir = folder("f8");
    fs::write(&dir, "a file, not a folder").unwrap();
    let mut f = Fights::open(&dir);
    let records = (0..301)
        .map(|i| record(&format!("hf1-f8-{i}"), 1))
        .collect();
    let said = f.turn(&[], records, T);
    let dropped: Vec<&String> = said
        .notes
        .iter()
        .filter(|n| n.contains("dropped"))
        .collect();
    assert_eq!(dropped.len(), 1, "{:?}", said.notes);
    assert!(dropped[0].contains("hf1-f8-0 "), "{dropped:?}");
    assert_eq!((f.waiting(), f.dropped), (300, 1));
    assert!(f.turn(&[], vec![], T + 1.0).notes.is_empty());
    fs::remove_file(&dir).unwrap();
    let said = f.turn(&[], vec![], T + 5.0);
    assert_eq!(said.events.len(), 300);
    assert_eq!(said.events[0]["key"], "hf1-f8-1", "oldest first");
    fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn f9_too_large_or_unreadable_is_counted_with_no_line() {
    let dir = folder("f9");
    let mut f = Fights::open(&dir);
    let said = f.turn(
        &[],
        vec![(254, None), (255, None), (0, Some("not a record".into()))],
        T,
    );
    assert!(said.events.is_empty());
    assert_eq!(said.notes.len(), 3, "{:?}", said.notes);
    assert_eq!((f.too_large, f.bad), (1, 2));
    assert!(lines(&file_for(&dir, T)).is_empty());
    let _ = fs::remove_dir_all(&dir);
}

#[test]
fn f10_at_start_the_newest_files_last_line_joins_the_index() {
    let dir = folder("f10");
    fs::create_dir_all(&dir).unwrap();
    fs::write(
        dir.join("2026-12-13.jsonl"),
        "{\"t\":1,\"w\":1,\"char\":null,\"key\":\"hf1-old\",\"rev\":1,\"record\":{}}\n",
    )
    .unwrap();
    // the newest file's last line has no index line: the write of the index failed
    fs::write(
        dir.join("2026-12-14.jsonl"),
        "{\"t\":2,\"w\":2,\"char\":null,\"key\":\"hf1-a\",\"rev\":1,\"record\":{}}\n{\"t\":3,\"w\":3,\"char\":null,\"key\":\"hf1-b\",\"rev\":2,\"record\":{}}\n",
    )
    .unwrap();
    fs::write(dir.join("index.jsonl"), "{\"key\":\"hf1-a\",\"rev\":1}\n").unwrap();
    let mut f = Fights::open(&dir);
    assert_eq!(
        lines(&dir.join("index.jsonl")),
        [r#"{"key":"hf1-a","rev":1}"#, r#"{"key":"hf1-b","rev":2}"#]
    );
    let said = f.turn(&[], vec![record("hf1-b", 2), record("hf1-a", 1)], T);
    assert!(said.events.is_empty(), "{:?}", said.events);
    let said = f.turn(&[], vec![record("hf1-b", 3)], T);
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
/// send, 30 s after the first, gives the one line; the third gives none. Its `w` is 30 s or more after the store, so
/// section 4's test line 6 counts it as a sample over 10 s.
#[test]
fn l2_a_missed_first_send_is_written_by_the_second() {
    let dir = folder("l2");
    let stored = 1_797_260_000.0;
    let text = r#"{"v":4,"key":"hf1-l2","rev":1}"#;
    let parts = chunks_of(&pack_object(Some(text), Packing::Plain), 20);
    assert_eq!(parts.len(), 2);
    let mut w = Watcher::default();
    let mut f = Fights::open(&dir);
    let mut said = vec![];
    let mut seq = 0u16;
    // (version, the chunks read, the time of the send's first chunk after the store)
    let sends: [(u16, &[u8], f64); 3] = [(1, &[0], 0.1), (2, &[0, 1], 30.5), (3, &[0, 1], 330.5)];
    for (version, read, at) in sends {
        for (k, &i) in read.iter().enumerate() {
            seq += 1;
            let now = at + 0.1 * f64::from(u8::try_from(k).unwrap());
            let row = row3(seq, version, i, 2, &parts[usize::from(i)]);
            let events = w.feed_row(Some(row), now);
            said.extend(f.turn(&events, w.take_fights(), stored + now).events);
        }
    }
    assert_eq!(said.len(), 1, "{said:?}");
    let all = lines(&file_for(&dir, stored));
    assert_eq!(all.len(), 1);
    let line: Value = serde_json::from_str(&all[0]).unwrap();
    let late = line["w"].as_f64().unwrap() - stored;
    // 30 s or more: a sample over 10 s
    assert!(late >= 30.0, "w - storedAt = {late}");
    fs::remove_dir_all(&dir).unwrap();
}
