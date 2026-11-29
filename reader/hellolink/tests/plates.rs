//! `--plates` (docs/PLATES.md, #378): a line when the hostile nameplates change.

mod common;

use hellolink::plates::{Plates, from_replay};
use hellolink::pulls::{append, file_for};
use serde_json::{Value, json};

/// A `state` event: a position and the state flags.
fn state(x: i64, flags: i64) -> Value {
    json!({"kind": "state", "session": 1, "seq": x,
        "levels": {"health": 100, "power": 50, "targetHealth": 0, "petHealth": null},
        "fast": {"clock": {"clock": 1}, "state": {"flags": flags},
            "position": {"map": 1437, "x": x, "y": 200, "facing": 64},
            "threat": {"player": 0, "pet": 0}, "cast": null}})
}

fn plates(list: Value) -> Value {
    json!({"kind": "object", "id": 24, "format": 3,
        "text": json!({"nameplates": list}).to_string()})
}

/// A nameplate unit of HelloLink 2.8.0 (11 values): who, level, class, classification, flags,
/// target, threat, mark, cast, g, the pet's threat.
fn unit(who: &str, level: i64, cls: &str, flags: i64, g: Value) -> Value {
    json!([
        who, level, "WARRIOR", cls, flags, null, 0, null, null, g, null
    ])
}

#[test]
fn a_line_on_a_change_of_the_set_or_the_flags_and_none_on_a_reorder() {
    let mut p = Plates::new();
    let t = 1795930000.0;
    p.take(
        &json!({"kind": "object", "id": 10, "format": 3,
            "text": r#"{"name":"Fake","guid":"Player-1-0000ABCD"}"#}),
        t - 5.0,
    );
    assert_eq!(
        p.take(&state(10, 2), t - 1.0),
        None,
        "no object 24: no line"
    );
    let a = unit("C:740:10475", 35, "normal", 4, json!(12));
    let b = unit("C:741:2", 36, "elite", 4 + 8, json!(3));
    let line = p
        .take(&plates(json!([a, b])), t)
        .expect("the first list is a change");
    let want = json!({"v": 1, "t": t, "char": "Player-1-0000ABCD",
        "me": [1437, 10, 200, 64, 2], "bands": null,
        "plates": [[3, 741, 36, "elite", 12, null], [12, 740, 35, "normal", 4, null]]});
    assert_eq!(line, want, "\n got {line}\nwant {want}");
    assert_eq!(
        p.take(&plates(json!([b, a])), t + 0.5),
        None,
        "the same plates in another order"
    );
    assert_eq!(
        p.take(&state(11, 2), t + 0.6),
        None,
        "me alone makes no line"
    );
    assert_eq!(
        p.take(&plates(json!([a, b])), t + 0.7),
        None,
        "me moved, the plates did not"
    );
    // a flag changes: b goes into combat
    let b2 = unit("C:741:2", 36, "elite", 2 + 4 + 8, json!(3));
    let line = p
        .take(&plates(json!([a, b2])), t + 1.0)
        .expect("a flag changed");
    assert_eq!(line["plates"][0], json!([3, 741, 36, "elite", 14, null]));
    assert_eq!(line["me"], json!([1437, 11, 200, 64, 2]), "the newest me");
    assert_eq!(line["t"], json!(t + 1.0));
    // the set changes: a goes away
    let line = p
        .take(&plates(json!([b2])), t + 1.5)
        .expect("the set changed");
    assert_eq!(line["plates"], json!([[3, 741, 36, "elite", 14, null]]));
    // and to none: a line with an empty list
    let line = p.take(&plates(json!([])), t + 2.0).expect("none left");
    assert_eq!(line["plates"], json!([]));
    assert_eq!(p.take(&plates(json!([])), t + 2.5), None);
}

#[test]
fn dead_friendly_and_non_creature_plates_are_left_out() {
    let mut p = Plates::new();
    p.take(&state(1, 0), 100.0);
    let line = p
        .take(
            &plates(json!([
                unit("C:740:1", 35, "normal", 1 + 4, json!(1)), // dead
                unit("C:741:1", 35, "normal", 8, json!(2)),     // friendly
                unit("P:5:0", 30, "normal", 4, json!(3)),       // a player
                unit("C:742:1", 35, "rare", 4, json!(4)),       // hostile, alive
            ])),
            100.5,
        )
        .unwrap();
    assert_eq!(line["plates"], json!([[4, 742, 35, "rare", 4, null]]));
    // a change to plates that are left out makes no line
    assert_eq!(
        p.take(
            &plates(json!([
                unit("C:741:1", 35, "normal", 2 + 8, json!(2)),
                unit("C:742:1", 35, "rare", 4, json!(4)),
            ])),
            101.0,
        ),
        None
    );
}

#[test]
fn me_comes_from_the_fast_block_and_is_null_before_it() {
    let mut p = Plates::new();
    let one = plates(json!([unit("C:740:1", 35, "normal", 4, json!(1))]));
    let line = p.take(&one, 100.0).unwrap();
    assert_eq!(
        (&line["me"], &line["char"]),
        (&Value::Null, &Value::Null),
        "no state, no object 10"
    );
    // an unknown position group: me is unknown
    let mut s = state(5, 128 + 2);
    s["fast"]["position"] = Value::Null;
    p.take(&s, 100.5);
    let two = plates(json!([unit("C:740:1", 35, "normal", 6, json!(1))]));
    assert_eq!(p.take(&two, 101.0).unwrap()["me"], Value::Null);
    p.take(&state(7, 128 + 2), 101.5);
    let line = p.take(&one, 102.0).unwrap();
    assert_eq!(line["me"], json!([1437, 7, 200, 64, 130]));
}

#[test]
fn plates_are_sorted_by_g_then_npc_and_g_is_null_from_an_older_addon() {
    let mut p = Plates::new();
    // HelloLink before 2.8.0: 9 values a unit, no g
    let old = |who: &str| json!([who, 35, "MAGE", "normal", 4, null, 0, null, null]);
    let line = p
        .take(&plates(json!([old("C:742:1"), old("C:740:9")])), 100.0)
        .unwrap();
    assert_eq!(
        line["plates"],
        json!([
            [null, 740, 35, "normal", 4, null],
            [null, 742, 35, "normal", 4, null]
        ])
    );
}

/// An older addon's object 24 in object format 2 (shape revision 1) from its bytes, written by
/// hand: one unit with 9 values, so no g.
#[test]
fn g_is_null_for_object_format_2() {
    // C:740:10475, level 35, MAGE, normal, flags 6 (in combat, can attack), target pet,
    // threat 3, no mark, no cast
    let unit = "43E405EB284601044D41474501066E6F726D616C010C010370657401060000";
    // presence: nameplates only; 1 plate
    let payload = format!("0000000000008001{unit}");
    let mut obj = vec![2u8];
    obj.extend(
        (0..payload.len())
            .step_by(2)
            .map(|i| u8::from_str_radix(&payload[i..i + 2], 16).unwrap()),
    );
    let sum = hellolink::strip1::check(&obj);
    obj.extend(sum);
    let (format, text) = hellolink::strip1::unpack_object_of(24, &obj).unwrap();
    assert_eq!(format, 2);
    let mut p = Plates::new();
    let line = p
        .take(
            &json!({"kind": "object", "id": 24, "format": 2, "text": text}),
            100.0,
        )
        .unwrap();
    assert_eq!(line["plates"], json!([[null, 740, 35, "normal", 6, null]]));
}

#[test]
fn an_object_24_with_no_content_is_unknown_and_makes_no_line() {
    let mut p = Plates::new();
    p.take(
        &plates(json!([unit("C:740:1", 35, "normal", 4, json!(1))])),
        100.0,
    )
    .unwrap();
    for format in [253, 254, 255] {
        assert_eq!(
            p.take(
                &json!({"kind": "object", "id": 24, "format": format, "text": null}),
                101.0,
            ),
            None
        );
    }
}

#[test]
fn a_line_goes_to_the_file_of_its_t() {
    let dir = std::env::temp_dir().join(format!("hellolink-plates-{}", std::process::id()));
    let line = json!({"v": 1, "t": 1795930000.42, "plates": []});
    let path = append(&dir, &line).unwrap();
    assert_eq!(path, file_for(&dir, 1795930000.42));
    std::fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn a_replay_gives_the_lines_of_a_live_run() {
    // one input: a run's header, then frames and objects with t (s from the first capture) and
    // the client's clock (the whole second drawn)
    let started = 1795930000.0;
    let a = unit("C:740:10475", 35, "normal", 4, json!(12));
    let a2 = unit("C:740:10475", 35, "normal", 6, json!(12));
    let b = unit("C:741:2", 36, "elite", 4, json!(3));
    let input: Vec<(f64, Value)> = vec![
        (1.0, state(1, 2)),
        (1.0, plates(json!([a, b]))),
        (2.0, state(2, 2)),
        (2.0, plates(json!([b, a]))),
        (3.0, state(3, 130)),
        (3.0, plates(json!([a2, b]))),
        (4.0, state(4, 130)),
        (4.0, plates(json!([b]))),
    ];
    let mut text = format!("{}\n", json!({"kind": "record", "started": started}));
    for (t, e) in &input {
        let mut e = e.clone();
        if e["kind"] == "state" {
            e["fast"]["clock"]["clock"] = json!((started + t) as i64 % 65536);
        }
        e["t"] = json!(t);
        text += &format!("{e}\n");
    }
    let replayed = from_replay(text.as_bytes()).unwrap();
    // live: the reader's clock half a second into the drawn second, as a replay places it
    let mut live = Plates::new();
    let lines: Vec<Value> = input
        .iter()
        .filter_map(|(t, e)| live.take(e, started + t + 0.5))
        .collect();
    assert_eq!(lines.len(), 3, "{lines:?}");
    assert_eq!(replayed, lines);
}

/// The command (review of #379): `replay RECORD --plates DIR` on a record whose frames carry an
/// object 24 with a hostile creature, built from the strip's packers, writes the line to DIR.
#[test]
fn the_replay_command_writes_the_plates_line() {
    use hellolink::strip1::{Chunk, chunks_of, pack_fast, pack_frame, pack_object};
    let tmp = std::path::PathBuf::from(env!("CARGO_TARGET_TMPDIR"));
    let (path, dir) = (tmp.join("plates-record.jsonl"), tmp.join("plates-out"));
    let _ = std::fs::remove_dir_all(&dir);
    let started = 1795189523.0;
    let text = r#"{"nameplates":[["C:740:10475",35,"MAGE","normal",4,null,0,null,null]]}"#;
    let parts = chunks_of(&pack_object(Some(text), false), 20);
    let mut lines = format!("{}\n", json!({"record": 1, "started": started}));
    for (i, data) in parts.iter().enumerate() {
        let t = i as f64 / 10.0; // a frame each 0.1 s: the chunks join
        let fast = pack_fast(&[
            ("clock", &[("clock", (started + t) as i64 % 65536)]),
            ("state", &[("flags", 2)]),
            (
                "position",
                &[("map", 1437), ("x", 100), ("y", 200), ("facing", 64)],
            ),
        ]);
        let chunk = Chunk {
            oid: 24,
            version: 1,
            index: i as u8,
            count: parts.len() as u8,
            data: data.clone(),
        };
        let frame = pack_frame(4711, i as u32 + 1, 10, &fast, Some(&chunk)).unwrap();
        let hex: String = frame.iter().map(|b| format!("{b:02x}")).collect();
        lines += &format!(
            "{}\n",
            json!({"t": t, "frame": hex, "depth": 4, "levels": [100, 100, null, 100]})
        );
    }
    std::fs::write(&path, lines).unwrap();
    let status = common::run_within(
        std::process::Command::new(env!("CARGO_BIN_EXE_hellolink"))
            .args(["replay", path.to_str().unwrap(), "--plates"])
            .arg(&dir)
            .stdout(std::process::Stdio::null()),
        30.0,
    );
    assert!(status.success());
    // the object is whole at the last chunk; its time is the replay's (tests above)
    let last = started + (parts.len() - 1) as f64 / 10.0;
    let text = std::fs::read_to_string(file_for(&dir, last)).expect("the plates file");
    let mut got: Vec<Value> = text
        .lines()
        .map(|l| serde_json::from_str(l).unwrap())
        .collect();
    assert_eq!(got.len(), 1, "{text}");
    let t = got[0]["t"].take().as_f64().unwrap();
    assert!((last..=last + 1.0).contains(&t), "t {t}, last chunk {last}");
    assert_eq!(
        got[0],
        json!({"v": 1, "t": null, "char": null, "me": [1437, 100, 200, 64, 2],
            "bands": null, "plates": [[null, 740, 35, "normal", 4, null]]})
    );
    std::fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn watch_takes_plates_dir() {
    let args = hellolink::follow::parse_watch(&["--plates".into(), "/tmp/p".into()]).unwrap();
    assert_eq!(args.plates, Some("/tmp/p".into()));
    assert!(hellolink::follow::WATCH_HELP.contains("--plates DIR"));
}
