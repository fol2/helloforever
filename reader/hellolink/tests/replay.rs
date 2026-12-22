//! `hellolink replay`: a record of `watch --record` (docs/STRIP.md, section 10) back into the
//! events `watch --json` said, each with its time `t` (#213, step 5). The frames come from the
//! committed vectors (tests/vectors/strip1.json), not from this crate's encoder.
#![expect(
    clippy::unwrap_used,
    reason = "a test program: a failed unwrap in a helper is the test's failure (clippy.toml's allow-*-in-tests reaches #[test] functions only)"
)]

use hellolink::replay::replay;
use serde_json::{Value, json};
use std::path::PathBuf;
use std::process::Command;

fn vector() -> Value {
    let top = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../..");
    serde_json::from_str(&std::fs::read_to_string(top.join("tests/vectors/strip1.json")).unwrap())
        .unwrap()
}

fn run(record: &str) -> Result<Vec<Value>, String> {
    let mut out = Vec::new();
    replay(record.as_bytes(), &mut out)?;
    Ok(String::from_utf8(out)
        .unwrap()
        .lines()
        .map(|l| serde_json::from_str(l).unwrap())
        .collect())
}

fn kinds(events: &[Value], kind: &str) -> Vec<Value> {
    events
        .iter()
        .filter(|e| e["kind"] == kind)
        .cloned()
        .collect()
}

/// A record: its header, then the lines given.
fn record(lines: &[Value]) -> String {
    let mut text = String::from("{\"record\":1,\"started\":1795189523.0}\n");
    for l in lines {
        text += &format!("{l}\n");
    }
    text
}

#[test]
fn the_vectors_frames_give_their_state_and_objects() {
    let v = vector();
    let mut lines =
        vec![json!({"t": 0.0, "frame": v["frame"], "depth": 4, "levels": [76, 100, null, 50]})];
    for (i, o) in v["objects"].as_array().unwrap().iter().enumerate() {
        lines.push(json!({"t": 0.1 * (i + 1) as f64, "frame": o["frame"]}));
    }
    let events = run(&record(&lines)).unwrap();
    let states = kinds(&events, "state");
    assert_eq!(states.len(), lines.len(), "one state a new seq");
    assert_eq!(states[0]["session"], v["session"]);
    assert_eq!(states[0]["seq"], v["seq"]);
    assert_eq!(states[0]["depth"], 4);
    assert_eq!(states[0]["fast"], v["state"]);
    assert_eq!(states[0]["t"], 0.0);
    assert_eq!(
        states[0]["levels"],
        json!({"health": 76, "power": 100, "targetHealth": null, "petHealth": 50})
    );
    let mut want = vec![
        json!({"id": v["object"]["id"], "format": v["object"]["format"], "text": v["object"]["text"]}),
    ];
    for o in v["objects"].as_array().unwrap() {
        want.push(json!({"id": o["id"], "format": o["format"], "text": o["text"]}));
    }
    let got: Vec<Value> = kinds(&events, "object")
        .iter()
        .map(|e| json!({"id": e["id"], "format": e["format"], "text": e["text"]}))
        .collect();
    assert_eq!(got, want);
    assert_eq!(kinds(&events, "object")[1]["t"], 0.1);
}

#[test]
fn a_capture_with_no_change_repeats_the_frame_and_levels_alone_are_a_levels_event() {
    let v = vector();
    let events = run(&record(&[
        json!({"t": 0.0, "frame": v["frame"], "depth": 4, "levels": [76, 100, null, 50]}),
        json!({"t": 0.05}),
        json!({"t": 0.1, "levels": [70, 100, null, 50]}),
        json!({"t": 0.15}),
    ]))
    .unwrap();
    assert_eq!(kinds(&events, "state").len(), 1, "no new seq");
    assert_eq!(
        kinds(&events, "object").len(),
        1,
        "the object is not said twice"
    );
    let levels = kinds(&events, "levels");
    assert_eq!(levels.len(), 1);
    assert_eq!(levels[0]["levels"]["health"], 70);
    assert_eq!(levels[0]["t"], 0.1);
}

#[test]
fn captures_with_no_frame_are_misses_and_a_new_run_starts_again() {
    let v = vector();
    let mut text = record(&[
        json!({"t": 0.0, "frame": v["frame"], "depth": 4, "levels": [76, 100, null, 50]}),
        json!({"t": 0.05, "why": "no row"}),
        json!({"t": 0.1, "why": "frame check failed", "bad": "0112"}),
    ]);
    // the reader started again, appending to the same file: the object is new to it
    text += &record(&[
        json!({"t": 0.0, "frame": v["frame"], "depth": 4, "levels": [76, 100, null, 50]}),
    ]);
    let events = run(&text).unwrap();
    let relocate = kinds(&events, "relocate");
    assert_eq!(
        relocate.len(),
        1,
        "two misses in a row ask for a new search"
    );
    assert_eq!(relocate[0]["why"], "frame check failed");
    assert_eq!(
        kinds(&events, "record").len(),
        2,
        "each run's header is said"
    );
    assert_eq!(kinds(&events, "object").len(), 2);
}

#[test]
fn a_line_that_is_not_a_record_line_is_refused_with_its_number() {
    let text = record(&[json!({"t": 0.0, "why": "no row"})]) + "not json\n";
    let err = run(&text).unwrap_err();
    assert!(err.contains("line 3"), "{err}");
    let err = run("{\"t\": 0.0}\n").unwrap_err();
    assert!(err.contains("line 1") && err.contains("header"), "{err}");
    let err = run("").unwrap_err();
    assert!(
        err.contains("no header"),
        "an empty file is no record: {err}"
    );
    let err = run(&record(&[json!({"t": 0.0, "frame": "zz"})])).unwrap_err();
    assert!(err.contains("line 2"), "{err}");
}

#[test]
fn the_command_reads_a_record_file() {
    let v = vector();
    let path = PathBuf::from(env!("CARGO_TARGET_TMPDIR")).join("replay-command.jsonl");
    std::fs::write(
        &path,
        record(&[
            json!({"t": 0.0, "frame": v["frame"], "depth": 4, "levels": [76, 100, null, 50]}),
        ]),
    )
    .unwrap();
    let out = Command::new(env!("CARGO_BIN_EXE_hellolink"))
        .args(["replay", path.to_str().unwrap()])
        .output()
        .unwrap();
    assert!(
        out.status.success(),
        "{}",
        String::from_utf8_lossy(&out.stderr)
    );
    let text = String::from_utf8(out.stdout).unwrap();
    assert!(
        text.lines().any(|l| l.contains("\"kind\": \"object\"")),
        "{text}"
    );
    let out = Command::new(env!("CARGO_BIN_EXE_hellolink"))
        .args(["replay", "/no/such/record"])
        .output()
        .unwrap();
    assert!(!out.status.success());
}

#[test]
#[expect(
    clippy::cast_lossless,
    reason = "a test value: the cast widens without loss"
)]
fn a_capture_with_no_row_is_no_failed_frame() {
    // live, a capture with no row never counts against depth 4 (Quality.note sees no row), so
    // 200 of them ask for no fall-back
    let v = vector();
    let mut lines =
        vec![json!({"t": 0.0, "frame": v["frame"], "depth": 4, "levels": [76, 100, null, 50]})];
    for i in 1..=250 {
        lines.push(json!({"t": 0.01 * i as f64, "why": "no row"}));
    }
    let events = run(&record(&lines)).unwrap();
    assert_eq!(kinds(&events, "ask").len(), 0);
    assert_eq!(
        kinds(&events, "lost").len(),
        1,
        "30 misses in a row are lost"
    );
}

#[test]
#[expect(
    clippy::cast_possible_truncation,
    reason = "a test value: a small whole number"
)]
fn a_palette_with_two_colours_too_close_asks_for_depth_2() {
    // the palette's colours i as the spec draws them (section 2), then colour 1 as colour 0
    let level = |k: u32| (k * 255 / 3) as u8;
    let mut palette: Vec<[u8; 3]> = (0..64u32)
        .map(|i| [level(i / 16), level(i / 4 % 4), level(i % 4)])
        .collect();
    let v = vector();
    let frame = json!({"t": 0.0, "frame": v["frame"], "depth": 4, "levels": [76, 100, null, 50], "palette": palette});
    let events = run(&record(std::slice::from_ref(&frame))).unwrap();
    assert_eq!(
        kinds(&events, "ask").len(),
        0,
        "a palette as drawn asks for nothing"
    );
    palette[1] = palette[0];
    let mut close = frame;
    close["palette"] = json!(palette);
    let events = run(&record(&[close])).unwrap();
    let ask = kinds(&events, "ask");
    assert_eq!(ask.len(), 1);
    assert_eq!(ask[0]["session"], v["session"]);
}

#[test]
fn a_header_of_another_format_and_a_why_that_is_no_text_are_refused() {
    let err = run("{\"record\": 2, \"started\": 1.0}\n").unwrap_err();
    assert!(err.contains("line 1"), "{err}");
    let err = run("{\"record\": 1}\n").unwrap_err();
    assert!(err.contains("line 1"), "no start time: {err}");
    let err = run("{\"record\": 1, \"started\": 1.0, \"colour\": \"p3\"}\n").unwrap_err();
    assert!(err.contains("line 1"), "another colour space: {err}");
    let err = run(&record(&[json!({"t": 0.0, "why": 42})])).unwrap_err();
    assert!(err.contains("line 2"), "{err}");
}

/// #787: `t` begins at 0 again at each start in one file, so each start's `record` event gives the Unix time of its
/// t = 0, the `at` of its first capture; a start with none (an older record, no capture) has no `at`.
#[test]
fn each_start_s_record_event_gives_the_time_of_its_first_capture() {
    let v = vector();
    let start = |started: f64, lines: &[Value]| {
        let mut text = format!("{{\"record\":1,\"started\":{started:?}}}\n");
        for l in lines {
            text += &format!("{l}\n");
        }
        text
    };
    let first = |at: Option<f64>| {
        let mut l =
            json!({"t": 0.0, "frame": v["frame"], "depth": 4, "levels": [76, 100, null, 50]});
        if let Some(at) = at {
            l["at"] = json!(at);
        }
        l
    };
    let text = start(1.0, &[first(Some(5.25)), json!({"t": 0.1})])
        + &start(2.0, &[])
        + &start(100.0, &[json!({"t": 0.0, "at": 103.5, "why": "no row"})])
        + &start(200.0, &[first(None)])
        + &start(300.0, &[]);
    let events = run(&text).unwrap();
    assert_eq!(
        kinds(&events, "record"),
        [
            json!({"kind": "record", "started": 1.0, "colour": "srgb", "at": 5.25}),
            json!({"kind": "record", "started": 2.0, "colour": "srgb"}),
            json!({"kind": "record", "started": 100.0, "colour": "srgb", "at": 103.5}),
            json!({"kind": "record", "started": 200.0, "colour": "srgb"}),
            json!({"kind": "record", "started": 300.0, "colour": "srgb"}),
        ]
    );
    assert_eq!(events[0]["kind"], "record", "before its captures' events");
    let state = events.iter().position(|e| e["kind"] == "state").unwrap();
    let second = events.iter().position(|e| e["started"] == 2.0).unwrap();
    assert!(state < second, "and after those of the start before");
}

#[test]
fn the_record_event_says_the_colour_and_a_header_without_one_is_srgb() {
    for (header, colour) in [
        ("{\"record\":1,\"started\":1.0,\"colour\":\"srgb\"}", "srgb"),
        (
            "{\"record\":1,\"started\":1.0,\"colour\":\"display\"}",
            "display",
        ),
        ("{\"record\":1,\"started\":1.0}", "srgb"),
    ] {
        let events = run(&format!("{header}\n")).unwrap();
        assert_eq!(
            events,
            [json!({"kind": "record", "started": 1.0, "colour": colour})],
            "{header}"
        );
    }
}
