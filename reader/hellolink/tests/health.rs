//! `hellolink health` (docs/specs/398.md): the strip's health over a span of a record, as the
//! reader judged it. The frames come from the committed vectors (tests/vectors/strip1.json).

use hellolink::health::{Health, frames, health, objects};
use hellolink::replay::replay;
use serde_json::{Value, json};
use std::path::PathBuf;

fn vector() -> Value {
    let top = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../..");
    serde_json::from_str(&std::fs::read_to_string(top.join("tests/vectors/strip1.json")).unwrap())
        .unwrap()
}

/// A run of the vector's frames, one a 0.1 s, the first line with `at` when given.
fn run_of(at: Option<f64>) -> String {
    let v = vector();
    let mut text = String::from("{\"record\":1,\"started\":1999.0}\n");
    let mut first =
        json!({"t": 0.0, "frame": v["frame"], "depth": 4, "levels": [76, 100, null, 50]});
    if let Some(at) = at {
        first["at"] = json!(at);
    }
    text += &format!("{first}\n");
    for (i, o) in v["objects"].as_array().unwrap().iter().enumerate() {
        text += &format!(
            "{}\n",
            json!({"t": 0.1 * (i + 1) as f64, "frame": o["frame"]})
        );
    }
    text += &format!("{}\n", json!({"t": 9.0, "why": "no row"}));
    text
}

#[test]
fn the_anchor_gives_unix_times_and_a_run_without_one_refuses_them() {
    let with = health(&run_of(Some(2000.0)), 2000.05, 2000.35, false).unwrap();
    assert_eq!(with["runs"][0]["at"], 2000.0, "the run's anchor");
    assert_eq!(
        with["frames"]["new"], 3,
        "the frames of t 0.1, 0.2 and 0.3 only"
    );
    assert_eq!(
        with["failed"],
        json!({}),
        "the miss at t 9 is outside the span"
    );
    let all = health(&run_of(Some(2000.0)), 1990.0, 2010.0, false).unwrap();
    assert_eq!(all["failed"], json!({"no row": 1}));
    let without = health(&run_of(None), 2000.05, 2000.35, false).unwrap_err();
    assert!(
        without.contains("no anchor"),
        "Unix times are refused for a run with no `at`: {without}"
    );
    let by_t = health(&run_of(None), 0.05, 0.35, true).unwrap();
    assert_eq!(
        by_t["frames"]["new"], 3,
        "with --t the run's own times are taken"
    );
}

#[test]
fn replay_gives_the_same_events_with_and_without_the_anchor() {
    let events = |text: &str| {
        let mut out = Vec::new();
        replay(text.as_bytes(), &mut out).unwrap();
        String::from_utf8(out).unwrap()
    };
    assert_eq!(events(&run_of(Some(2000.0))), events(&run_of(None)));
}

fn state(run: usize, t: f64, session: u64, seq: u64) -> (usize, f64, Value) {
    (
        run,
        t,
        json!({"kind": "state", "session": session, "seq": seq}),
    )
}

fn event(run: usize, t: f64, kind: &str, id: u64) -> (usize, f64, Value) {
    (run, t, json!({"kind": kind, "id": id}))
}

#[test]
fn a_stale_span_ends_at_the_first_of_its_ends_and_a_secret_does_not_end_it() {
    let mut secret = event(0, 30.0, "object", 26);
    secret.2["secret"] = json!(true);
    let events = vec![
        state(0, 0.0, 7, 1),
        event(0, 10.0, "stale-object", 10),
        event(0, 20.0, "fresh-object", 10), // 10 s
        event(0, 25.0, "stale-object", 26),
        secret,                       // does not end it
        event(0, 40.0, "object", 26), // readable: 15 s
        event(0, 50.0, "stale-object", 11),
        state(0, 60.0, 8, 1),                // a /reload: 10 s
        event(0, 70.0, "stale-object", 21),  // the run's last capture is at 80: 10 s
        event(1, 100.0, "stale-object", 25), // the span ends at 150: 50 s
        state(1, 200.0, 9, 1),
    ];
    let got = objects(&events, &[80.0, 200.0], 0.0, 150.0);
    let stale = |id: u64| got.get(&id).map(|h: &Health| (h.stale, h.longest));
    assert_eq!(stale(10), Some((1, 10.0)), "fresh-object ends it");
    assert_eq!(
        stale(26),
        Some((1, 15.0)),
        "a secret object does not end it; a readable one does"
    );
    assert_eq!(got[&26].reads, 1, "a secret object is no read");
    assert_eq!(stale(11), Some((1, 10.0)), "a new session ends it");
    assert_eq!(stale(21), Some((1, 10.0)), "the run's last capture ends it");
    assert_eq!(stale(25), Some((1, 50.0)), "the span's end cuts it");
}

#[test]
fn no_seq_is_missed_across_a_new_session_or_a_new_run() {
    let events = vec![
        state(0, 0.0, 7, 100),
        state(0, 0.1, 7, 103), // 2 missed
        state(0, 0.2, 8, 150), // a /reload: a new session, its seq not compared with 103
        state(1, 5.0, 8, 400), // a new run: neither its seq nor a gap is compared across it
        state(1, 6.0, 8, 401), // a gap of 1 s
    ];
    let f = frames(&events, 0.0, 10.0);
    assert_eq!(f["new"], 5);
    assert_eq!(f["missed"], 2);
    assert_eq!(f["gaps"], 1, "only the 1 s gap within run 1");
    assert_eq!(f["largest_gap"], 1.0);
}
