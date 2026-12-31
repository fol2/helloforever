//! A real change of session whose first frames all fail (review of #858): the first good frame of
//! the new session is taken as new, whatever numbers the last session used.

use hellolink::strip1::{Packing, Row, pack_object};
use hellolink::strip2::unpack_any;
use hellolink::watch::{Event, Watcher};
use hellolink_format::three::{self, Chunk, DIRECTORY, FAST};
use serde_json::json;

/// A format 3 row of `session` with one chunk, (index, count, data), of object `oid` in version 1.
#[expect(
    clippy::unwrap_used,
    reason = "a helper of tests: a failed unwrap is the test's failure"
)]
fn row(session: u16, seq: u16, oid: u8, (index, count, data): (u8, u8, &[u8])) -> Row {
    let chunk = Chunk {
        oid,
        version: 1,
        index,
        count,
        data,
    };
    let sections: [(u8, &[u8]); 2] = [(FAST, &[0; 67]), (DIRECTORY, &[oid, 0, 1])];
    let bytes = three::pack(session, 10, seq, &sections, Some(&chunk)).unwrap();
    Row {
        session: Some(u32::from(session)),
        depth: Some(4),
        levels: [None; 4],
        format: 3,
        more: vec![],
        frame: Some(unpack_any(&bytes).unwrap()),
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

#[test]
fn the_first_good_frame_of_a_session_that_failed_for_long_is_new() {
    let mut w = Watcher::default();
    let fight = |key: &str| pack_object(Some(&format!(r#"{{"key":"{key}"}}"#)), Packing::Plain);
    let bags = pack_object(Some("{}"), Packing::Plain);
    let (first, second) = bags.split_at(2);
    // session 4711: a fight record of version 1, then half of object 9, at seq 5
    w.feed_row(Some(row(4711, 4, 30, (0, 1, &fight("old")))), 0.0);
    w.feed_row(Some(row(4711, 5, 9, (0, 2, first))), 0.1);
    assert_eq!(w.take_fights().len(), 1);

    let mut events: Vec<Event> = vec![];
    for i in 0..205u16 {
        let mut bad = row(4712, i, 9, (0, 1, b"x"));
        (bad.frame, bad.why) = (None, Some("frame check failed".into()));
        events.extend(w.feed_row(Some(bad), 0.2 + f64::from(i) * 0.02));
    }
    // its first good frame: the last session's seq, and its fight record's version
    let good = w.feed_row(Some(row(4712, 5, 30, (0, 1, &fight("new")))), 5.0);
    let state = good.iter().find(|e| e["kind"] == "state");
    assert!(
        state.is_some_and(|s| s["session"] == 4712 && s["seq"] == 5),
        "the state is said, though 4711 had the same seq ({good:?})"
    );
    let fights = w.take_fights();
    assert!(
        fights.len() == 1 && fights[0].1.as_ref().is_some_and(|t| t.contains("new")),
        "the fight record is taken, though 4711 had the same version ({fights:?})"
    );
    let half = w.feed_row(Some(row(4712, 6, 9, (1, 2, second))), 5.1);
    assert!(
        half.iter().all(|e| e["kind"] != "object"),
        "4711's half of object 9 is dropped: no object of two sessions ({half:?})"
    );
    let whole = w.feed_row(Some(row(4712, 7, 9, (0, 2, first))), 5.2);
    assert!(
        whole.iter().any(|e| e["kind"] == "object" && e["id"] == 9),
        "both halves of 4712 make it ({whole:?})"
    );
    events.extend([good, half, whole].concat());
    let asks: Vec<&Event> = events.iter().filter(|e| e["kind"] == "ask").collect();
    assert_eq!(
        asks,
        [&json!({"kind": "ask", "session": 4712, "bits": 3})],
        "one ask, not again at the good frames"
    );
}
