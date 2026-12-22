//! `hellolink health` (docs/specs/398.md): the strip's health over a span of a record, as the
//! reader judged it. The frames come from the committed vectors (tests/vectors/strip1.json).
#![expect(
    clippy::unwrap_used,
    reason = "a test program: a failed unwrap in a helper is the test's failure (clippy.toml's allow-*-in-tests reaches #[test] functions only)"
)]

use hellolink::health::{Clock, Health, frames, health, objects};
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
    let with = health(&run_of(Some(2000.0)), 2000.05, 2000.35, Clock::Unix).unwrap();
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
    let all = health(&run_of(Some(2000.0)), 1990.0, 2010.0, Clock::Unix).unwrap();
    assert_eq!(all["failed"], json!({"no row": 1}));
    let without = health(&run_of(None), 2000.05, 2000.35, Clock::Unix).unwrap_err();
    assert!(
        without.contains("no anchor"),
        "Unix times are refused for a run with no `at`: {without}"
    );
    let by_t = health(&run_of(None), 0.05, 0.35, Clock::T).unwrap();
    assert_eq!(
        by_t["frames"]["new"], 3,
        "with --t the run's own times are taken"
    );
}

#[test]
fn the_anchor_changes_only_the_record_event_of_a_replay() {
    let events = |text: &str| -> Vec<Value> {
        let mut out = Vec::new();
        replay(text.as_bytes(), &mut out).unwrap();
        let out = String::from_utf8(out).unwrap();
        out.lines()
            .map(|l| serde_json::from_str(l).unwrap())
            .collect()
    };
    let (mut with, without) = (events(&run_of(Some(2000.0))), events(&run_of(None)));
    // #787: the run's `record` event says the anchor
    let at = with[0].as_object_mut().unwrap().remove("at");
    assert_eq!(at, Some(json!(2000.0)));
    assert_eq!(with, without);
}

/// A new frame, as `health` makes one of each frame line of a different seq.
fn frame(t: f64, session: u64, seq: u64) -> (f64, Value) {
    (t, json!({"kind": "frame", "session": session, "seq": seq}))
}

fn state(t: f64, session: u64, seq: u64) -> (f64, Value) {
    (t, json!({"kind": "state", "session": session, "seq": seq}))
}

fn event(t: f64, kind: &str, id: u64) -> (f64, Value) {
    (t, json!({"kind": kind, "id": id}))
}

#[test]
fn a_stale_span_ends_at_the_first_of_its_ends_and_a_secret_does_not_end_it() {
    let mut secret = event(30.0, "object", 26);
    secret.1["secret"] = json!(true);
    let events = vec![
        state(0.0, 7, 1),
        event(10.0, "stale-object", 10),
        event(20.0, "fresh-object", 10), // 10 s
        event(25.0, "stale-object", 26),
        secret,                    // does not end it
        event(40.0, "object", 26), // readable: 15 s
        event(50.0, "stale-object", 11),
        state(60.0, 8, 1),               // a /reload: 10 s
        event(70.0, "stale-object", 21), // the run's last capture is at 80: 10 s
    ];
    let got = objects(&events, 80.0, 0.0, 150.0);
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
    let cut = objects(&[event(100.0, "stale-object", 25)], 200.0, 0.0, 150.0);
    assert_eq!(cut[&25].longest, 50.0, "the span's end cuts it");
}

#[test]
fn no_seq_is_missed_across_a_new_session_and_the_seq_wraps() {
    let events = vec![
        frame(0.0, 7, 100),
        frame(0.1, 7, 103), // 2 missed
        frame(0.2, 8, 150), // a /reload: a new session, its seq not compared with 103
        frame(1.2, 8, 151), // a gap of 1 s
        frame(1.3, 8, 65534),
        frame(1.4, 8, 1), // the 16-bit seq wraps: 65535 and 0 missed
    ];
    let f = frames(&events, 0.0, 10.0);
    assert_eq!(f["new"], 6);
    assert_eq!(
        f["missed"],
        2 + 65382 + 2,
        "2, then 152 to 65533 (65382), then 65535 and 0 across the wrap"
    );
    assert_eq!(f["gaps"], 1, "only the 1 s gap");
    assert_eq!(f["largest_gap"], 1.0);
}

#[test]
fn a_secret_starts_a_span_a_frame_of_another_session_ends_it_and_the_ends_are_cut() {
    let mut secret = event(10.0, "object", 26);
    secret.1["secret"] = json!(true);
    let events = vec![
        frame(0.0, 7, 1),
        secret,                    // stale from here, with no stale-object before it
        event(30.0, "object", 26), // readable: 20 s
        event(35.0, "stale-object", 11),
        frame(40.0, 8, 1),                // a new session, seen in a frame: 5 s
        event(100.0, "stale-object", 25), // the run's last capture (200) ends it: 100 s
    ];
    let got = objects(&events, 200.0, 0.0, 300.0);
    assert_eq!(
        (got[&26].stale, got[&26].longest),
        (1, 20.0),
        "a secret object starts the span"
    );
    assert_eq!(got[&11].longest, 5.0, "a frame of another session ends it");
    assert_eq!(
        got[&25].longest, 100.0,
        "the run's last capture ends it, not the span's end"
    );
    let late = objects(&events, 200.0, 15.0, 300.0);
    assert_eq!(late[&26].longest, 15.0, "the span's start cuts it");
}

#[test]
fn a_run_with_no_capture_does_not_refuse_unix_times_and_a_bad_span_is_refused() {
    let record = format!(
        "{{\"record\":1,\"started\":1990.0}}\n{}",
        run_of(Some(2000.0))
    );
    let got = health(&record, 2000.05, 2000.35, Clock::Unix).unwrap();
    assert_eq!(got["frames"]["new"], 3, "the run with captures is read");
    assert!(
        health(&run_of(Some(2000.0)), f64::NAN, 1.0, Clock::Unix).is_err(),
        "NaN is no span"
    );
    assert!(
        health(&run_of(Some(2000.0)), 5.0, 1.0, Clock::Unix).is_err(),
        "nor a span backwards"
    );
    assert!(
        health(&run_of(Some(2000.0)), 0.0, f64::INFINITY, Clock::Unix).is_err(),
        "nor an endless one"
    );
}

/// A run of format 3 frames of tests/vectors/strip3.json: (t, the vector's frame index), then a
/// capture with no frame at `last`.
fn run3(at: f64, frames: &[(f64, usize)], last: f64) -> String {
    let v: Value = {
        let top = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../..");
        serde_json::from_str(
            &std::fs::read_to_string(top.join("tests/vectors/strip3.json")).unwrap(),
        )
        .unwrap()
    };
    let mut text = String::from("{\"record\":1,\"started\":1999.0}\n");
    for (n, &(t, i)) in frames.iter().enumerate() {
        let mut line = json!({"t": t, "frame": v["frames"][i]["hex"]});
        if n == 0 {
            (line["at"], line["depth"], line["levels"]) =
                (json!(at), json!(4), json!([76, 100, null, 50]));
        }
        text += &format!("{line}\n");
    }
    text += &format!("{}\n", json!({"t": last, "why": "no row"}));
    text
}

#[test]
fn a_frame_read_again_with_other_bytes_is_no_new_frame() {
    // seq 4660, seq 4661 with a chunk, then 4661 again with its chunk check wrong
    let record = run3(2000.0, &[(0.0, 0), (0.1, 1), (0.8, 2)], 5.0);
    let got = health(&record, 1990.0, 2010.0, Clock::Unix).unwrap();
    assert_eq!(got["frames"]["new"], 2, "4660 and 4661, once each");
    assert_eq!(
        got["frames"]["gaps"], 0,
        "no gap: the read again is no frame"
    );
}

#[test]
fn runs_whose_unix_times_overlap_are_judged_each_on_its_own() {
    // run 1 holds the secret object 26 from 2100.1 to its last capture at 2150; run 2's clock
    // was moved back: it runs from 2050 to 2125, over run 1's first 25 s
    let first = run3(2100.0, &[(0.0, 0), (0.1, 1)], 50.0);
    let alone = health(&first, 2000.0, 2200.0, Clock::Unix).unwrap();
    let both = format!("{first}{}", run3(2050.0, &[(0.0, 0)], 75.0));
    let got = health(&both, 2000.0, 2200.0, Clock::Unix).unwrap();
    let longest = |v: &Value| v["objects"]["26"]["longest_stale"].as_f64();
    assert!(
        longest(&alone).is_some_and(|l| (l - 49.9).abs() < 1e-6),
        "the secret is stale to the run's end: {alone}"
    );
    assert_eq!(
        longest(&got),
        longest(&alone),
        "the other run does not cut it"
    );
    assert_eq!(got["frames"]["new"], 3, "two frames of run 1, one of run 2");
}

#[test]
fn no_rate_is_said_for_a_span_no_capture_covers() {
    let got = health(&run3(2000.0, &[(0.0, 0)], 0.0), 1990.0, 2010.0, Clock::Unix).unwrap();
    assert_eq!(got["frames"]["new"], 1);
    assert_eq!(
        got["frames"]["per_second"],
        Value::Null,
        "0 s covered: not known"
    );
}

#[test]
fn a_gap_that_crosses_the_span_start_is_found_on_the_whole_run_then_cut() {
    // seq 100 at 0 and again at 1 (no new frame), 101 at 2: a gap of 2 s, 1.5 s of it in the span
    let events = vec![frame(0.0, 7, 100), frame(2.0, 7, 101), frame(3.0, 7, 103)];
    let f = frames(&events, 0.5, 2.5);
    assert_eq!(f["new"], 1, "only the frame of t 2 is in the span");
    assert_eq!(
        f["gaps"], 2,
        "a gap is judged by its whole length: 0 to 2 (cut to 0.5 to 2) and 2 to 3 (cut to 2 to 2.5)"
    );
    assert_eq!(f["largest_gap"], 1.5, "the largest, cut to the span");
    assert_eq!(
        f["missed"], 0,
        "101 follows 100; 103's miss is after the span"
    );
    let late = frames(&events, 2.5, 10.0);
    assert_eq!(
        late["missed"], 1,
        "102 missed, found against 101 before the span"
    );
    assert_eq!(
        late["gaps"], 1,
        "the 1 s gap from t 2 to 3, by its whole length"
    );
    assert_eq!(late["largest_gap"], 0.5, "0.5 s of it in the span");
}
