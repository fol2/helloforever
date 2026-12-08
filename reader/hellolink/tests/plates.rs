//! `--plates` (docs/PLATES.md, #378): a line when the hostile nameplates change.
#![expect(
    clippy::unwrap_used,
    clippy::cast_possible_truncation,
    reason = "a test program: a failed unwrap in a helper is the test's failure (clippy.toml's allow-*-in-tests reaches #[test] functions only), and each cast makes a small test value"
)]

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
    let want = json!({"v": 2, "t": t, "char": "Player-1-0000ABCD",
        "me": [1437, 10, 200, 64, 2], "bands": null, "seen": null, "asked": null,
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
    use hellolink::strip1::{Chunk, Packing, chunks_of, pack_fast, pack_frame, pack_object};
    let tmp = std::path::PathBuf::from(env!("CARGO_TARGET_TMPDIR"));
    let (path, dir) = (tmp.join("plates-record.jsonl"), tmp.join("plates-out"));
    let _ = std::fs::remove_dir_all(&dir);
    let started = 1795189523.0;
    let text = r#"{"nameplates":[["C:740:10475",35,"MAGE","normal",4,null,0,null,null]]}"#;
    let parts = chunks_of(&pack_object(Some(text), Packing::Plain), 20);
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
        json!({"v": 2, "t": null, "char": null, "me": [1437, 100, 200, 64, 2],
            "bands": null, "seen": null, "asked": null, "plates": [[null, 740, 35, "normal", 4, null]]})
    );
    std::fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn watch_takes_plates_dir() {
    let args = hellolink::follow::parse_watch(&["--plates".into(), "/tmp/p".into()]).unwrap();
    assert_eq!(args.plates, Some("/tmp/p".into()));
    assert!(hellolink::follow::WATCH_HELP.contains("--plates DIR"));
}

/// A `state` event of frame `seq` whose fast block's clock is `clock`.
fn frame_state(seq: i64, clock: i64) -> Value {
    let mut s = state(seq, 2);
    s["fast"]["clock"]["clock"] = json!(clock);
    s
}

/// Object 24 of shape revision 3 (docs/specs/401.md): nameplates of 12 values and `range`.
fn plates3(list: Value, range: Value) -> Value {
    json!({"kind": "object", "id": 24, "format": 6,
        "text": json!({"nameplates": list, "range": range}).to_string()})
}

/// A nameplate unit of revision 3: `unit`'s 11 values and the six range answers.
fn unit3(who: &str, g: i64, answers: Value) -> Value {
    let mut u = unit(who, 12, "normal", 6, json!(g));
    u.as_array_mut().unwrap().push(answers);
    u
}

const ANSWERS: [bool; 6] = [false, false, true, true, true, true];

#[test]
fn format_2_gives_each_plates_answers_the_edges_where_and_when_they_were_asked() {
    let mut p = Plates::new();
    // the reader observes frame 4660 (clock 1200) at 1000.0, and 4661 at 1000.1
    assert_eq!(p.take(&frame_state(4660, 1200), 1000.0), None);
    p.take(&frame_state(4661, 1200), 1000.1);
    let range = json!([8.0, 35.0, 41.0, 4660, 1200, [1429, 30000, 40000]]);
    let line = p
        .take(
            &plates3(
                json!([unit3("C:1999:4660", 4660, json!(ANSWERS))]),
                range.clone(),
            ),
            1000.75,
        )
        .expect("the first list");
    let want = json!({"v": 2, "t": 1000.75, "char": null, "me": [1437, 4661, 200, 64, 2],
        "bands": {"interact3": 9.9, "interact2": 11.11, "interact1": 28, "interact4": 28,
            "auto": [8.0, 35.0], "item18904": 35, "plate": 41.0},
        "seen": [1429, 30000, 40000], "asked": 1000.0,
        "plates": [[4660, 1999, 12, "normal", 6, ANSWERS]]});
    assert_eq!(line, want, "\n got {line}\nwant {want}");
    // one answer changes: a line
    let mut other = ANSWERS;
    other[0] = true;
    let line = p
        .take(
            &plates3(
                json!([unit3("C:1999:4660", 4660, json!(other))]),
                range.clone(),
            ),
            1001.0,
        )
        .expect("an answer changed");
    assert_eq!(line["plates"][0][5], json!(other));
    // seq, clock and me alone: no line
    p.take(&frame_state(4700, 1204), 1004.0);
    let moved = json!([8.0, 35.0, 41.0, 4700, 1204, [1429, 30500, 40000]]);
    assert_eq!(
        p.take(
            &plates3(
                json!([unit3("C:1999:4660", 4660, json!(other))]),
                moved.clone()
            ),
            1004.5
        ),
        None,
        "seq, clock and me alone make no line"
    );
    // plateMax alone: a line
    let mut wider = moved;
    wider[2] = json!(60.0);
    let line = p
        .take(
            &plates3(json!([unit3("C:1999:4660", 4660, json!(other))]), wider),
            1005.0,
        )
        .expect("the edges changed");
    assert_eq!(line["bands"]["plate"], 60.0);
    assert_eq!(line["asked"], 1004.0, "the frame of 4700 at clock 1204");
}

#[test]
fn asked_is_null_unless_this_reader_observed_the_builds_frame_by_seq_and_clock() {
    let range = |seq: i64, clock: i64| json!([null, null, null, seq, clock, null]);
    let one = |answers: Value| json!([unit3("C:1999:4660", 4660, answers)]);
    let mut p = Plates::new();
    // a late reader: it never saw frame 4660 of clock 1200, only a newer 4660 of another clock
    p.take(&frame_state(4660, 7754), 2000.0);
    let line = p
        .take(&plates3(one(json!(ANSWERS)), range(4660, 1200)), 2000.5)
        .unwrap();
    assert_eq!(
        line["asked"],
        Value::Null,
        "a wrapped seq with another clock is not the build's frame"
    );
    assert_eq!(line["seen"], Value::Null);
    assert_eq!(
        line["bands"]["auto"],
        json!([null, null]),
        "no Auto Shot range read"
    );
    // the frame's clock one more than the build's (the second turned between them): matched
    p.take(&frame_state(4800, 7761), 2010.0);
    let line = p
        .take(
            &plates3(
                one(json!([true, null, true, null, false, null])),
                range(4800, 7760),
            ),
            2010.4,
        )
        .unwrap();
    assert_eq!(line["asked"], 2010.0);
    // a frame the reader missed: null, no estimate
    let line = p
        .take(
            &plates3(one(json!([true; 6].to_vec())), range(4900, 7770)),
            2020.0,
        )
        .unwrap();
    assert_eq!(line["asked"], Value::Null);
    // a new strip session forgets the frames of the last
    let mut s = frame_state(5000, 7780);
    p.take(&s, 2030.0);
    s["session"] = json!(2);
    s["seq"] = json!(1);
    p.take(&s, 2031.0);
    let line = p
        .take(
            &plates3(one(json!([false; 6].to_vec())), range(5000, 7780)),
            2031.5,
        )
        .unwrap();
    assert_eq!(
        line["asked"],
        Value::Null,
        "frame 5000 was of the old session"
    );
}

#[test]
fn two_plates_alike_but_for_their_answers_give_one_line_in_either_order() {
    let mut p = Plates::new();
    let range = json!([null, null, null, 1, 1, null]);
    let a = unit3("C:1999:7", 7, json!([true; 6].to_vec()));
    let b = unit3("C:1999:7", 7, json!([false; 6].to_vec()));
    let first = p
        .take(&plates3(json!([a, b]), range.clone()), 10.0)
        .unwrap();
    assert_eq!(
        first["plates"],
        json!([
            [
                7,
                1999,
                12,
                "normal",
                6,
                [false, false, false, false, false, false]
            ],
            [
                7,
                1999,
                12,
                "normal",
                6,
                [true, true, true, true, true, true]
            ]
        ]),
        "both plates, each with its own answers, in one order"
    );
    assert_eq!(
        p.take(&plates3(json!([b, a]), range), 10.5),
        None,
        "{first}"
    );
}

#[test]
fn an_expired_observation_gives_way_to_a_new_one_of_the_same_pair() {
    let mut p = Plates::new();
    p.take(&frame_state(10, 500), 0.0);
    // the same (seq, clock) again, past the 1900 s an observation is kept: this one counts
    p.take(&frame_state(10, 500), 2000.0);
    let line = p
        .take(
            &plates3(
                json!([unit3("C:1999:7", 7, json!(ANSWERS))]),
                json!([null, null, null, 10, 500, null]),
            ),
            2000.5,
        )
        .unwrap();
    assert_eq!(line["asked"], 2000.0);
}

/// The `--plates` lines of `hellolink replay` on a record of format-3 frames, a frame each 0.1 s
/// from `started`, whose chunks carry object 24 of `units` in shape revision `rev`, as object
/// format `format` (deflated when it is odd). Frame `i` has seq `i + 1` and the clock of its
/// second. Gives the lines and the time from the first frame to the last.
#[expect(
    clippy::cast_sign_loss,
    clippy::expect_used,
    reason = "a helper of tests: a failed expect is the test's failure, and the cast makes a test value that is never below 0"
)]
fn replay_plates(
    name: &str,
    units: &Value,
    rev: u8,
    format: u8,
    started: f64,
) -> (Vec<Value>, f64) {
    use hellolink::strip1::{check, chunks_of};
    use hellolink_format::three::{self, Chunk, DIRECTORY, FAST};
    let tmp = std::path::PathBuf::from(env!("CARGO_TARGET_TMPDIR"));
    let (path, dir) = (
        tmp.join(format!("{name}-record.jsonl")),
        tmp.join(format!("{name}-out")),
    );
    let _ = std::fs::remove_dir_all(&dir);
    let mut payload = vec![];
    hellolink_format::encode(
        &hellolink_format::objects::shape_rev(24, rev).unwrap(),
        units,
        &mut payload,
    )
    .unwrap();
    let mut obj = vec![format];
    if format % 2 == 1 {
        obj.extend(miniz_oxide::deflate::compress_to_vec(&payload, 9));
    } else {
        obj.extend(payload);
    }
    let sum = check(&obj);
    obj.extend(sum);
    let parts = chunks_of(&obj, 20);
    let mut lines = format!("{}\n", json!({"record": 1, "started": started}));
    for (i, data) in parts.iter().enumerate() {
        let t = i as f64 / 10.0;
        // a format-3 frame: its fast section with group 1 (the clock) known
        let mut fast = [0u8; 67];
        fast[0] = 0x80;
        fast[3..5].copy_from_slice(&(((started + t) as i64 % 65536) as u16).to_be_bytes());
        let chunk = Chunk {
            oid: 24,
            version: 1,
            index: i as u8,
            count: parts.len() as u8,
            data,
        };
        let frame = three::pack(
            4711,
            10,
            i as u16 + 1,
            &[(FAST, &fast), (DIRECTORY, &[])],
            Some(&chunk),
        )
        .unwrap();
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
    let span = (parts.len() - 1) as f64 / 10.0;
    let text = std::fs::read_to_string(file_for(&dir, started + span)).expect("the plates file");
    let got = text
        .lines()
        .map(|l| serde_json::from_str(l).unwrap())
        .collect();
    std::fs::remove_dir_all(&dir).unwrap();
    (got, span)
}

/// `replay --plates` reads object format 7 (revision 3, deflated): `asked` is the replay's time
/// of the build's frame (the first, seq 1), so `t - asked` is the time to the object's last chunk.
#[test]
fn the_replay_command_reads_format_7_and_gives_asked() {
    let started = 1795189523.0;
    let clock = started as i64 % 65536;
    let units = json!({"nameplates": [unit3("C:1999:4660", 4660, json!(ANSWERS))],
        "range": [8.0, 35.0, 41.0, 1, clock, [1429, 30000, 40000]]});
    let (got, span) = replay_plates("plates3", &units, 3, 7, started);
    assert_eq!(got.len(), 1, "{got:?}");
    let (t, asked) = (
        got[0]["t"].as_f64().unwrap(),
        got[0]["asked"].as_f64().unwrap(),
    );
    assert!(
        (t - asked - span).abs() <= 0.011,
        "asked {asked}, t {t}: the build's frame is {span} s before the last chunk"
    );
    assert_eq!(
        got[0]["plates"],
        json!([[4660, 1999, 12, "normal", 6, ANSWERS]])
    );
    assert_eq!(got[0]["seen"], json!([1429, 30000, 40000]));
}

/// Through `replay` too: `asked` is null when the build's frame is not in the record, or when a
/// frame of its seq has another clock (a wrapped seq).
#[test]
fn the_replay_command_gives_no_asked_for_a_frame_it_did_not_observe() {
    let started = 1795189523.0;
    let clock = started as i64 % 65536;
    for (name, seq, c) in [
        ("plates3-missed", 999, clock),
        ("plates3-wrapped", 1, (clock + 7) % 65536),
    ] {
        let units = json!({"nameplates": [unit3("C:1999:4660", 4660, json!(ANSWERS))],
            "range": [8.0, 35.0, 41.0, seq, c, [1429, 30000, 40000]]});
        let (got, _) = replay_plates(name, &units, 3, 6, started);
        assert_eq!(got.len(), 1, "{name}: {got:?}");
        // the key is there, and null (indexing would give null for a missing key too)
        assert_eq!(got[0].get("asked"), Some(&Value::Null), "{name}");
        assert_eq!(got[0]["plates"][0][5], json!(ANSWERS), "{name}");
    }
}

/// An addon before #401: object 24 in object format 5 (revision 2, deflated) gives a line of
/// format 2 with `bands`, `band`, `seen` and `asked` null.
#[test]
fn the_replay_command_gives_nulls_for_revision_2() {
    let units = json!({"nameplates": [unit("C:1999:4660", 12, "normal", 6, json!(4660))]});
    let (got, _) = replay_plates("plates2", &units, 2, 5, 1795189523.0);
    assert_eq!(got.len(), 1, "{got:?}");
    let l = &got[0];
    // each key is there, and null (indexing would give null for a missing key too)
    for key in ["bands", "seen", "asked"] {
        assert_eq!(l.get(key), Some(&Value::Null), "{key}");
    }
    assert_eq!(
        (&l["v"], &l["plates"]),
        (&json!(2), &json!([[4660, 1999, 12, "normal", 6, null]]))
    );
}
