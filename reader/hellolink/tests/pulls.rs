//! `--pulls` (docs/PULLS.md, #361): the line of a pull, from the reader's events.
#![allow(
    clippy::unwrap_used,
    clippy::expect_used,
    clippy::panic,
    clippy::cast_possible_truncation,
    clippy::cast_sign_loss,
    clippy::cast_lossless,
    clippy::fn_params_excessive_bools,
    reason = "test program: a failed unwrap or a panic is the test's failure, a cast makes a test value, and a helper's bool picks a test case; clippy.toml's allow-*-in-tests reaches #[test] functions only, not their helpers"
)]

use hellolink::pulls::{Pulls, append, file_for, from_replay};
use serde_json::{Value, json};

/// A `state` event: the in-combat bit as asked, a position, the target's threat and a cast.
fn state(fighting: bool, x: i64) -> Value {
    json!({"kind": "state", "session": 1, "seq": x,
        "levels": {"health": 100, "power": 50, "targetHealth": 0, "petHealth": null},
        "fast": {"clock": {"clock": 1}, "state": {"flags": if fighting { 128 + 2 } else { 2 }},
            "position": {"map": 1437, "x": x, "y": 200, "facing": 64},
            "threat": {"player": 100, "pet": 40}, "cast": null}})
}

fn plates(list: Value) -> Value {
    json!({"kind": "object", "id": 24, "format": 3,
        "text": json!({"nameplates": list}).to_string()})
}

#[test]
fn a_pull_gives_one_line_by_the_format() {
    let mut p = Pulls::new("abc123");
    let t0 = 1794516378.0;
    assert_eq!(
        p.take(
            &json!({"kind": "object", "id": 10, "format": 3,
        "text": r#"{"name":"Fake","guid":"Player-1-0000ABCD"}"#}),
            t0 - 5.0
        ),
        None
    );
    assert_eq!(
        p.take(&state(false, 1), t0 - 1.0),
        None,
        "out of combat: no pull"
    );
    // ten states a second for one second: samples at 5 a second
    for i in 0..10 {
        assert_eq!(p.take(&state(true, 10 + i), t0 + i as f64 / 10.0), None);
    }
    // a fighting hostile creature on the player, a hostile one not yet in the fight, a friend
    p.take(
        &plates(json!([
            [
                "C:740:10475",
                35,
                "MAGE",
                "normal",
                2 + 4 + 8,
                "player",
                3,
                null,
                null
            ],
            ["C:741:2", 34, "WARRIOR", "elite", 4, null, 0, null, null],
            [
                "P:5:0",
                30,
                "PRIEST",
                "normal",
                2 + 8,
                null,
                null,
                null,
                null
            ]
        ])),
        t0 + 0.5,
    );
    // it goes for the pet, then dies; the other comes no nearer
    p.take(
        &plates(json!([[
            "C:740:10475",
            35,
            "MAGE",
            "normal",
            1 + 2 + 4,
            "pet",
            2,
            null,
            null
        ]])),
        t0 + 1.5,
    );
    // 2.5 s with no state: a gap
    assert_eq!(p.take(&state(true, 30), t0 + 3.5), None);
    let line = p
        .take(&state(false, 31), t0 + 4.0)
        .expect("the pull ends with the combat flag");
    let want = json!({
        "v": 1, "reader": "abc123", "char": "Player-1-0000ABCD", "t0": t0, "t1": t0 + 4.0,
        "samples": [
            [0, 1437, 10, 200, 64, 130, 100, 50, null, 0, 100, 40, null],
            [2, 1437, 12, 200, 64, 130, 100, 50, null, 0, 100, 40, null],
            [4, 1437, 14, 200, 64, 130, 100, 50, null, 0, 100, 40, null],
            [6, 1437, 16, 200, 64, 130, 100, 50, null, 0, 100, 40, null],
            [8, 1437, 18, 200, 64, 130, 100, 50, null, 0, 100, 40, null],
            [35, 1437, 30, 200, 64, 130, 100, 50, null, 0, 100, 40, null]],
        "units": [{"i": 1, "id": 740, "g": null, "lvl": 35, "cls": "normal", "seen": 5, "last": 35,
            "dead": 15, "thr": [[5, 3], [15, 2]], "thrPet": [], "tgt": [[5, "player"], [15, "pet"]]}],
        "near": [[5, 1], [15, 0]],
        "gaps": [[9, 35]],
        "gclash": false, "acts": [], "errs": [], "lost": [],
    });
    assert_eq!(line, want, "\n got {line}\nwant {want}");
}

#[test]
fn two_plates_of_one_creature_with_no_g_are_two_units_and_a_clash() {
    let mut p = Pulls::new("x");
    p.take(&state(true, 1), 100.0);
    let mob = |t| json!(["C:740:10475", 35, "MAGE", "normal", 6, t, 1, null, null]);
    p.take(&plates(json!([mob("player"), mob("pet")])), 100.2);
    let line = p.take(&state(false, 2), 101.0).unwrap();
    assert_eq!(line["units"].as_array().unwrap().len(), 2);
    assert_eq!(
        line["gclash"], true,
        "the reader could not tell them apart surely"
    );
    // with g (a later HelloLink: the 10th field) they are told apart: no clash
    let mut p = Pulls::new("x");
    p.take(&state(true, 1), 200.0);
    let g = |g| {
        json!([
            "C:740:10475",
            35,
            "MAGE",
            "normal",
            6,
            "player",
            1,
            null,
            null,
            g,
            0
        ])
    };
    p.take(&plates(json!([g(11), g(12)])), 200.2);
    let line = p.take(&state(false, 2), 201.0).unwrap();
    assert_eq!(line["gclash"], false);
    assert_eq!(line["units"][1]["g"], 12);
    assert_eq!(
        line["units"][1]["thrPet"],
        json!([[2, 0]]),
        "the pet's threat when sent"
    );
}

/// HelloLink 2.8.0's object 24 (object format 4, shape revision 2) from its bytes, written by hand:
/// two nameplates of one creature, told apart by g alone.
#[test]
fn g_from_object_format_4_tells_two_plates_of_one_creature_apart() {
    let unit = |g: &str, pet: &str| {
        // C:740:10475, level 35, MAGE, normal, flags 6 (in combat, can attack), target pet,
        // threat 3, no mark, no cast; then g and the pet's threat
        format!("43E405EB284601044D41474501066E6F726D616C010C0103706574010600 00{g}{pet}")
            .replace(' ', "")
    };
    // presence: nameplates only; 2 plates: g 47236 with the pet's threat 1, g 1 with none
    let payload = format!(
        "00000000000080 02 {} {}",
        unit("0188E205", "0102"),
        unit("0102", "00")
    )
    .replace(' ', "");
    let mut obj = vec![4u8];
    obj.extend(
        (0..payload.len())
            .step_by(2)
            .map(|i| u8::from_str_radix(&payload[i..i + 2], 16).unwrap()),
    );
    let sum = hellolink::strip1::check(&obj);
    obj.extend(sum);
    let (format, text) = hellolink::strip1::unpack_object_of(24, &obj).unwrap();
    assert_eq!(format, 4);
    let mut p = Pulls::new("x");
    p.take(&state(true, 1), 300.0);
    p.take(
        &json!({"kind": "object", "id": 24, "format": 4, "text": text}),
        300.2,
    );
    let line = p.take(&state(false, 2), 301.0).unwrap();
    assert_eq!(line["units"].as_array().unwrap().len(), 2);
    assert_eq!(
        line["gclash"], false,
        "g tells them apart: {}",
        line["units"]
    );
    assert_eq!(
        (&line["units"][0]["g"], &line["units"][1]["g"]),
        (&json!(47236), &json!(1))
    );
    assert_eq!(line["units"][0]["thrPet"], json!([[2, 1]]));
    assert_eq!(
        line["units"][1]["thrPet"],
        json!([[2, null]]),
        "null: not read"
    );
}

#[test]
fn a_pull_whose_end_is_not_seen_has_no_t1() {
    let mut p = Pulls::new("x");
    p.take(&state(true, 1), 100.0);
    // the reader saw nothing for over 2 minutes, then a new fight
    let lost = p
        .take(&state(true, 2), 300.0)
        .expect("the old pull is closed");
    assert_eq!(
        (lost["t0"].clone(), lost["t1"].clone()),
        (json!(100.0), Value::Null)
    );
    let end = p.end().expect("the new pull, open as the reader stops");
    assert_eq!(
        (end["t0"].clone(), end["t1"].clone()),
        (json!(300.0), Value::Null)
    );
    assert_eq!(p.end(), None);
    // a state whose flags are unknown neither starts nor ends a pull
    let mut unknown = state(true, 1);
    unknown["fast"]["state"] = Value::Null;
    assert_eq!(p.take(&unknown, 400.0), None);
    assert_eq!(p.end(), None);
}

#[test]
fn a_line_goes_to_its_days_file() {
    let dir = std::env::temp_dir().join(format!("hellolink-pulls-{}", std::process::id()));
    let line = json!({"v": 1, "t0": 1794516378.0});
    let path = append(&dir, &line).unwrap();
    append(&dir, &line).unwrap();
    assert_eq!(path, file_for(&dir, 1794516378.0));
    assert!(
        path.file_name()
            .unwrap()
            .to_str()
            .unwrap()
            .ends_with(".jsonl")
    );
    let text = std::fs::read_to_string(&path).unwrap();
    assert_eq!(text, format!("{line}\n{line}\n"), "appended, one line each");
    std::fs::remove_dir_all(&dir).unwrap();
}

fn mob(flags: i64) -> Value {
    json!([
        "C:740:10475",
        35,
        "MAGE",
        "normal",
        flags,
        "player",
        3,
        null,
        null
    ])
}

#[test]
fn last_follows_the_frames_while_object_24_is_fresh() {
    // object 24 comes only when it changes: a unit in it is seen at each frame (review of #362)
    let mut p = Pulls::new("x");
    p.take(&state(true, 1), 100.0);
    p.take(&plates(json!([mob(6)])), 101.0);
    p.take(&state(true, 2), 102.0);
    p.take(&state(true, 3), 103.0);
    p.take(&json!({"kind": "stale-object", "id": 24}), 103.5);
    p.take(&state(true, 4), 104.0);
    let line = p.take(&state(false, 5), 105.0).unwrap();
    assert_eq!(
        line["units"][0]["last"], 30,
        "seen until object 24 went stale"
    );
}

#[test]
fn a_lost_pull_ends_by_time_alone() {
    let mut p = Pulls::new("x");
    p.take(&state(true, 1), 100.0);
    assert_eq!(p.tick(219.0), None);
    let line = p
        .tick(221.0)
        .expect("no frame for over 2 minutes: the pull ends unseen");
    assert_eq!(line["t1"], Value::Null);
    assert_eq!(p.tick(400.0), None);
}

#[test]
fn a_second_creature_of_one_kind_after_the_first_died_is_a_new_unit() {
    let mut p = Pulls::new("x");
    p.take(&state(true, 1), 100.0);
    p.take(&plates(json!([mob(6)])), 101.0);
    p.take(&plates(json!([mob(7)])), 102.0); // dead
    p.take(&plates(json!([mob(6)])), 103.0); // another, alive
    let line = p.take(&state(false, 2), 104.0).unwrap();
    assert_eq!(line["units"].as_array().unwrap().len(), 2);
    assert_eq!(
        (
            line["units"][0]["dead"].clone(),
            line["units"][1]["dead"].clone()
        ),
        (json!(20), Value::Null)
    );
    assert_eq!(line["gclash"], false);
    // one gone from the list and back, with no g: maybe another of its kind
    let mut p = Pulls::new("x");
    p.take(&state(true, 1), 100.0);
    p.take(&plates(json!([mob(6)])), 101.0);
    p.take(&plates(json!([])), 102.0);
    p.take(&plates(json!([mob(6)])), 103.0);
    let line = p.take(&state(false, 2), 104.0).unwrap();
    assert_eq!(line["gclash"], true);
}

#[test]
fn a_new_session_forgets_the_character() {
    let mut p = Pulls::new("x");
    p.take(&state(false, 1), 99.0);
    p.take(
        &json!({"kind": "object", "id": 10, "format": 3, "text": r#"{"guid":"Player-1-A"}"#}),
        99.5,
    );
    let mut other = state(true, 2);
    other["session"] = json!(2); // a reload or another character
    p.take(&other, 100.0);
    let mut off = state(false, 3);
    off["session"] = json!(2);
    let line = p.take(&off, 101.0).unwrap();
    assert_eq!(
        line["char"],
        Value::Null,
        "not the last session's character"
    );
}

#[test]
fn an_object_24_with_no_content_is_unknown_not_empty() {
    let mut p = Pulls::new("x");
    p.take(&state(true, 1), 100.0);
    for format in [253, 254, 255] {
        p.take(
            &json!({"kind": "object", "id": 24, "format": format, "text": null}),
            101.0,
        );
    }
    let line = p.take(&state(false, 2), 102.0).unwrap();
    assert_eq!(
        line["near"],
        json!([]),
        "no count from an object with no content"
    );
}

#[test]
fn a_half_line_left_by_a_failed_write_stays_alone() {
    let dir = std::env::temp_dir().join(format!("hellolink-pulls-half-{}", std::process::id()));
    let line = json!({"v": 1, "t0": 1794516378.0});
    std::fs::create_dir_all(&dir).unwrap();
    std::fs::write(file_for(&dir, 1794516378.0), "{\"v\":1,\"t0\":179").unwrap();
    let path = append(&dir, &line).unwrap();
    let text = std::fs::read_to_string(&path).unwrap();
    assert_eq!(text, format!("{{\"v\":1,\"t0\":179\n{line}\n"));
    std::fs::remove_dir_all(&dir).unwrap();
}

/// A replayed run: its header's `started`, then frames `(fighting, t, the Unix second drawn)`.
fn replayed(started: f64, frames: &[(bool, f64, i64)]) -> Vec<Value> {
    let mut events = format!("{}\n", json!({"kind": "record", "started": started}));
    for (i, &(fighting, t, drawn)) in frames.iter().enumerate() {
        let mut e = state(fighting, i as i64);
        e["fast"]["clock"]["clock"] = json!(drawn % 65536);
        e["t"] = json!(t);
        events += &format!("{e}\n");
    }
    from_replay(events.as_bytes(), "x").unwrap()
}

#[test]
fn a_replay_is_timed_by_the_clients_clock() {
    // the first capture came 68 s after the header's started (the reader waited)
    let lines = replayed(
        1794516300.0,
        &[(true, 10.0, 1794516378), (false, 15.0, 1794516383)],
    );
    assert_eq!(lines.len(), 1);
    assert_eq!(
        lines[0]["t0"],
        json!(1794516378.5),
        "within the client's second"
    );
    assert_eq!(lines[0]["t1"], json!(1794516383.5));
}

#[test]
fn a_replay_after_a_long_wait_is_timed_right() {
    // the reader waited 10 hours for the game before its first capture (review of #362)
    let started = 1794516378.0 - 36000.0 - 10.0;
    let lines = replayed(
        started,
        &[(true, 10.0, 1794516378), (false, 12.0, 1794516380)],
    );
    assert_eq!(lines[0]["t0"], json!(1794516378.5));
}

#[test]
fn a_replay_whose_first_frame_is_behind_stays_in_its_cycle() {
    // #363: in three records the first frame's clock was 2 s behind started + t (a frame drawn
    // before the capture); the run was put 65536 s late
    let lines = replayed(
        1794516300.0,
        &[(true, 10.0, 1794516308), (false, 15.0, 1794516315)],
    );
    assert_eq!(
        lines[0]["t0"],
        json!(1794516310.5),
        "the run's own time, not a cycle later"
    );
    // a lone frame 29.75 s old with a guess half way through a second (review of #364)
    let lines = replayed(1794516300.5, &[(true, 10.0, 1794516280)]);
    assert_eq!(
        lines[0]["t0"],
        json!(1794516310.5),
        "stale within 30 s: the guess stands"
    );
}

#[test]
fn a_replay_with_a_stale_first_frame_after_a_wait_takes_the_other_frames() {
    // review of #364: a 5 s wait before the first capture, whose frame was drawn 7 s before it;
    // the fresh frames after it say the wait
    let g = 1794516310_i64; // started + t of the first frame
    let lines = replayed(
        1794516300.0,
        &[
            (true, 10.0, g - 2),
            (true, 10.2, g + 5),
            (true, 10.4, g + 5),
            (false, 11.0, g + 6),
        ],
    );
    // true: the guess and the 5 s wait, 1794516315.0; the median frame (drawn in second g + 5,
    // 0.2 s into the run) says 0.3 s late: within a second
    assert_eq!(
        lines[0]["t0"],
        json!(1794516315.3),
        "the median of the frames, not the first"
    );
}

fn action(slot: i64, id: i64) -> Value {
    json!({"kind": "ring", "what": "action", "slot": slot, "type": "spell", "id": id})
}

fn error(n: i64) -> Value {
    json!({"kind": "ring", "what": "error", "error": n})
}

#[test]
fn a_pull_says_its_actions_errors_and_losses() {
    // docs/specs/406.md, section 5: dt is when the reader saw the event; a frame is taken whole
    let mut p = Pulls::new("abc");
    let t0 = 1000.0;
    // out of combat: 4 s before t0 (too early), then 2 s before t0 (kept, dt -20)
    assert!(
        p.frame(&[state(false, 1), action(3, 100)], t0 - 4.0)
            .is_empty()
    );
    assert!(
        p.frame(
            &[
                state(false, 2),
                action(4, 101),
                json!({"kind": "ring", "what": "loot", "item": 2589, "quantity": 1})
            ],
            t0 - 2.0
        )
        .is_empty()
    );
    // the frame that starts the pull: its events at t0
    assert!(p.frame(&[state(true, 3), action(5, 102)], t0).is_empty());
    assert!(
        p.frame(
            &[
                state(true, 4),
                error(50),
                json!({"kind": "ring-lost", "count": 2})
            ],
            t0 + 1.0
        )
        .is_empty()
    );
    // the frame that ends the pull: its events belong to it, at t1
    let lines = p.frame(&[state(false, 5), action(6, 103), error(51)], t0 + 2.5);
    assert_eq!(lines.len(), 1);
    let line = &lines[0];
    assert_eq!(
        line["acts"],
        json!([
            [-20, 4, "spell", 101],
            [0, 5, "spell", 102],
            [25, 6, "spell", 103]
        ])
    );
    assert_eq!(line["errs"], json!([[10, 50], [25, 51]]));
    assert_eq!(line["lost"], json!([[10, 2]]));
    // a pull that starts within 3 s does not take the ended pull's events again
    let lines = p.frame(&[state(true, 6)], t0 + 3.0);
    assert!(lines.is_empty());
    let line = p.end().unwrap();
    assert_eq!(
        (line["acts"].clone(), line["errs"].clone()),
        (json!([]), json!([]))
    );
}

#[test]
fn a_new_session_empties_the_events_kept_before_a_pull() {
    let mut p = Pulls::new("abc");
    p.frame(&[state(false, 1), action(3, 100)], 99.0);
    let mut other = state(true, 2);
    other["session"] = json!(2);
    p.frame(&[other], 100.0);
    assert_eq!(p.end().unwrap()["acts"], json!([]));
}

#[test]
fn replay_takes_a_frame_whole() {
    // the state that ends the pull and its frame's action share one `t`
    let mut s1 = state(true, 1);
    s1["t"] = json!(0.0);
    let mut s2 = state(false, 2);
    s2["t"] = json!(1.0);
    let mut a = action(9, 133);
    a["t"] = json!(1.0);
    let text = [
        json!({"kind": "record", "started": 1794516378.0}),
        s1,
        s2,
        a,
    ]
    .iter()
    .map(|e| e.to_string() + "\n")
    .collect::<String>();
    let lines = from_replay(text.as_bytes(), "abc").unwrap();
    assert_eq!(lines.len(), 1);
    assert_eq!(lines[0]["acts"], json!([[10, 9, "spell", 133]]));
}

#[test]
fn an_event_read_just_before_t0_stays_before_it() {
    // review of #422: 30 ms before t0 rounds to 0 tenths; an event before the pull is at most -1
    let mut p = Pulls::new("abc");
    p.frame(&[state(false, 1), action(3, 100)], 99.97);
    p.frame(&[state(true, 2)], 100.0);
    assert_eq!(p.end().unwrap()["acts"], json!([[-1, 3, "spell", 100]]));
}

#[test]
fn replay_keeps_two_frames_of_one_time_apart() {
    // review of #422: a capture time rounded to the millisecond can be one for two frames; the
    // second frame's state starts a frame of its own, so its action is not the ended pull's
    let at = |mut e: Value, t: f64| {
        e["t"] = json!(t);
        e
    };
    let text = [
        json!({"kind": "record", "started": 1794516378.0}),
        at(state(true, 1), 0.0),
        at(state(false, 2), 1.0),
        at(state(false, 3), 1.0),
        at(action(9, 133), 1.0),
    ]
    .iter()
    .map(|e| e.to_string() + "\n")
    .collect::<String>();
    let lines = from_replay(text.as_bytes(), "abc").unwrap();
    assert_eq!(lines.len(), 1);
    assert_eq!(lines[0]["acts"], json!([]));
}

#[test]
fn replay_puts_an_opener_of_the_same_time_before_t0() {
    // review of #422, round 2: the frame before the pull and the pull's first frame share one `t`;
    // the first frame's action is kept from before the pull (-1), the second frame's is at t0 (0)
    let at = |mut e: Value, t: f64| {
        e["t"] = json!(t);
        e
    };
    let text = [
        json!({"kind": "record", "started": 1794516378.0}),
        at(state(false, 1), 1.0),
        at(action(3, 100), 1.0),
        at(state(true, 2), 1.0),
        at(action(4, 101), 1.0),
        at(state(false, 3), 2.0),
    ]
    .iter()
    .map(|e| e.to_string() + "\n")
    .collect::<String>();
    let lines = from_replay(text.as_bytes(), "abc").unwrap();
    assert_eq!(lines.len(), 1);
    assert_eq!(
        lines[0]["acts"],
        json!([[-1, 3, "spell", 100], [0, 4, "spell", 101]])
    );
}
