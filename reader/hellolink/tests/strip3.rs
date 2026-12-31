//! Format 3 (docs/specs/232.md, section 6) through the reader: the hand-written vectors
//! (tests/vectors/strip3.json) read as the reader's frames, the fast state as written.
#![expect(
    clippy::unwrap_used,
    clippy::cast_possible_truncation,
    clippy::cast_lossless,
    reason = "a test program: a failed unwrap in a helper is the test's failure (clippy.toml's allow-*-in-tests reaches #[test] functions only), and each cast makes a small test value"
)]

use hellolink::strip2::unpack_any;
use serde_json::{Value, json};

fn hex(s: &str) -> Vec<u8> {
    (0..s.len())
        .step_by(2)
        .map(|i| u8::from_str_radix(&s[i..i + 2], 16).unwrap())
        .collect()
}

#[test]
fn the_hand_written_frames_read_as_the_reader_frames() {
    let top = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    let v: Value = serde_json::from_str(
        &std::fs::read_to_string(top.join("tests/vectors/strip3.json")).unwrap(),
    )
    .unwrap();
    for f in v["frames"].as_array().unwrap() {
        let name = f["name"].as_str().unwrap();
        let got = unpack_any(&hex(f["hex"].as_str().unwrap()));
        if let Some(why) = f["refused"].as_str() {
            assert_eq!(got.err().as_deref(), Some(why), "{name}");
            continue;
        }
        let frame = got.unwrap();
        assert_eq!(
            (frame.version, frame.session, frame.dwell),
            (3, 4711, 10),
            "{name}"
        );
        assert_eq!(Some(frame.seq as u64), f["seq"].as_u64(), "{name}");
        // every frame is whole: a keyframe of its own seq
        let two = frame.two.as_ref().unwrap();
        assert!(two.key && two.key_seq == (frame.seq % 256) as u8, "{name}");
        let want: Vec<(u8, u16)> = serde_json::from_value(f["directory"].clone()).unwrap();
        assert_eq!(frame.directory.as_ref(), Some(&want), "{name}");
        // the event ring, when the vector has one
        let ring: Option<(u8, Vec<hellolink_format::three::Happening>)> =
            serde_json::from_value(f["ring"].clone()).unwrap();
        assert_eq!(frame.ring, ring, "{name}");
        assert_eq!(frame.chunk.is_some(), !f["object"].is_null(), "{name}");
        // the known groups, with their fields; the rest unknown
        // (the party and aggro groups' fields are flat here, so they are checked below in the state's JSON)
        let state: serde_json::Map<String, Value> = frame
            .fast
            .iter()
            .filter(|(g, _)| *g != "party" && *g != "aggro")
            .filter_map(|(g, fields)| {
                fields.as_ref().map(|fs| {
                    let m: serde_json::Map<String, Value> =
                        fs.iter().map(|(k, v)| (k.to_string(), json!(v))).collect();
                    (g.to_string(), Value::Object(m))
                })
            })
            .collect();
        let mut written = json!({"clock": {"clock": 54321}, "target": {"level": 35, "flags": 129, "nameHash": 10475},
            "position": {"map": 1435, "x": 30000, "y": 40000, "facing": 64}});
        // the time section (id 4, HelloLink 2.8.0) is the state's `time` group, {"ms": n}; a frame
        // without it (an older addon) has no such group
        let mut groups = if f["time"].is_null() {
            16
        } else {
            written["time"] = json!({"ms": f["time"]});
            17
        };
        // the focus section (id 5, HelloLink 0.23.1.3) is the state's `focus` group, {"box": 0 or 1}
        // with the gains section (id 6, HelloLink 0.23.1.4), {"box": b, "gains": g}
        if !f["focus"].is_null() {
            written["focus"] = if f["gains"].is_null() {
                json!({"box": f["focus"]})
            } else {
                json!({"box": f["focus"], "gains": f["gains"]})
            };
            groups += 1;
        }
        // the rate section (id 7, HelloLink 0.23.1.5) is the state's `rate` group, {"fps": n}
        if !f["rate"].is_null() {
            written["rate"] = json!({"fps": f["rate"]});
            groups += 1;
        }
        // the soft section (id 8, HelloLink 0.23.1.6) is the state's `soft` group, {"kind": k, "entry": e}
        if !f["soft"].is_null() {
            written["soft"] = f["soft"].clone();
            groups += 1;
        }
        // the speed, pitch and breath sections (ids 10, 11, 12, HelloLink 0.23.1.9): the state's `speed`
        // {"ydx100": n}, `pitch` {"angle": n} and `breath` {"left": l, "max": m, "flags": f} groups
        if !f["speed"].is_null() {
            written["speed"] = json!({"ydx100": f["speed"]});
            groups += 1;
        }
        if !f["pitch"].is_null() {
            written["pitch"] = json!({"angle": f["pitch"]});
            groups += 1;
        }
        if !f["breath"].is_null() {
            written["breath"] = f["breath"].clone();
            groups += 1;
        }
        // the fight section (id 15, HelloLink 0.23.1.17): the state's `fight` group, {"flags": f, "known": k,
        // "player": s, "pet": s}, the player's and the pet's state against the target
        if !f["fight"].is_null() {
            written["fight"] = f["fight"].clone();
            groups += 1;
        }
        assert_eq!(Value::Object(state), written, "{name}");
        // the party section (id 13, HelloLink 0.23.1.10): the state's `party` group, {"follow": f, "roster": r,
        // "keys": k, "units": [{"unit": "player", "flags": f, "known": k, "auras": a}, ...]}
        if !f["party"].is_null() {
            groups += 1;
        }
        assert_eq!(
            hellolink::rows::fast_json(&frame.fast)["party"],
            f["party"],
            "{name}: the party in the state's JSON"
        );
        // the threat section (id 14, HelloLink 0.23.1.13): the state's `aggro` group (format 2's `threat` group is
        // another), {"mob": m, "units": [{"unit": "player", "state": s, "pct": p}, ...]}
        if !f["threat"].is_null() {
            groups += 1;
        }
        assert_eq!(
            hellolink::rows::fast_json(&frame.fast)["aggro"],
            f["threat"],
            "{name}: the threat section in the state's JSON"
        );
        assert_eq!(
            frame.fast.len(),
            groups,
            "{name}: all 16 groups, the time, the focus, the rate, the soft target, the speed, the pitch, the breath, the party, the aggro and the fight"
        );
        assert_eq!(
            hellolink::rows::fast_json(&frame.fast)["time"],
            written.get("time").cloned().unwrap_or(Value::Null),
            "{name}: the state's JSON"
        );
        assert_eq!(
            hellolink::rows::fast_json(&frame.fast)["focus"],
            written.get("focus").cloned().unwrap_or(Value::Null),
            "{name}: the focus in the state's JSON"
        );
        assert_eq!(
            hellolink::rows::fast_json(&frame.fast)["rate"],
            written.get("rate").cloned().unwrap_or(Value::Null),
            "{name}: the rate in the state's JSON"
        );
        assert_eq!(
            hellolink::rows::fast_json(&frame.fast)["soft"],
            written.get("soft").cloned().unwrap_or(Value::Null),
            "{name}: the soft target in the state's JSON"
        );
    }
}

/// A record line for a format-3 frame packed from parts.
fn line(t: f64, seq: u16, dir: &[u8], chunk: Option<(u16, &[u8])>) -> String {
    use hellolink_format::three::{self, Chunk, DIRECTORY, FAST};
    let fast = [0u8; 67];
    let c = chunk.map(|(version, data)| Chunk {
        oid: 26,
        version,
        index: 0,
        count: 1,
        data,
    });
    let bytes = three::pack(
        4711,
        10,
        seq,
        &[(FAST, &fast), (DIRECTORY, dir)],
        c.as_ref(),
    )
    .unwrap();
    let hex: String = bytes.iter().map(|b| format!("{b:02x}")).collect();
    format!(
        r#"{{"t": {t}, "frame": "{hex}", "depth": 4, "levels": [null, null, null, null], "more": []}}"#
    )
}

#[test]
fn the_directory_makes_a_held_object_old_at_once() {
    let one = hellolink::strip1::pack_object(Some("1"), hellolink::strip1::Packing::Plain);
    let two = hellolink::strip1::pack_object(Some("2"), hellolink::strip1::Packing::Plain);
    let record = [
        r#"{"record": 1, "started": 1}"#.to_string(),
        line(0.0, 1, &[26, 0, 1], Some((1, &one))), // version 1 whole
        line(0.1, 2, &[26, 0, 1], None),
        line(0.2, 3, &[26, 0, 2], None), // the directory names version 2
        line(0.3, 4, &[26, 0, 2], Some((2, &two))), // version 2 whole
        line(0.4, 5, &[26, 0, 2], None),
    ]
    .join("\n");
    let mut out = vec![];
    hellolink::replay::replay(record.as_bytes(), &mut out).unwrap();
    let kinds: Vec<(String, f64)> = String::from_utf8(out)
        .unwrap()
        .lines()
        .map(|l| serde_json::from_str::<Value>(l).unwrap())
        .filter(|e| e["kind"] != "state" && e["kind"] != "record")
        .map(|e| {
            (
                format!("{} {}", e["kind"].as_str().unwrap(), e["id"]),
                e["t"].as_f64().unwrap(),
            )
        })
        .collect();
    assert_eq!(
        kinds,
        [
            ("object 26".to_string(), 0.0),
            ("stale-object 26".to_string(), 0.2),
            ("object 26".to_string(), 0.3),
        ],
        "the old copy is called old when the directory names version 2, not three rounds later"
    );
}

/// A record line for a format-3 frame with object 26's chunk `index` of `count`.
fn line_part(
    t: f64,
    seq: u16,
    dir: &[u8],
    version: u16,
    index: u8,
    count: u8,
    data: &[u8],
) -> String {
    use hellolink_format::three::{self, Chunk, DIRECTORY, FAST};
    let fast = [0u8; 67];
    let c = Chunk {
        oid: 26,
        version,
        index,
        count,
        data,
    };
    let bytes = three::pack(4711, 10, seq, &[(FAST, &fast), (DIRECTORY, dir)], Some(&c)).unwrap();
    let hex: String = bytes.iter().map(|b| format!("{b:02x}")).collect();
    format!(
        r#"{{"t": {t}, "frame": "{hex}", "depth": 4, "levels": [null, null, null, null], "more": []}}"#
    )
}

fn replay_events(lines: &[String]) -> Vec<Value> {
    let record = std::iter::once(r#"{"record": 1, "started": 1}"#.to_string())
        .chain(lines.iter().cloned())
        .collect::<Vec<_>>()
        .join("\n");
    let mut out = vec![];
    hellolink::replay::replay(record.as_bytes(), &mut out).unwrap();
    String::from_utf8(out)
        .unwrap()
        .lines()
        .map(|l| serde_json::from_str::<Value>(l).unwrap())
        .collect()
}

/// A roster change paints the party's level triples black before the next seq
/// (docs/specs/685.md, A2): the live reader says the change on the same seq, and /state's
/// `more` takes it, never the old members' health.
#[test]
fn black_level_triples_on_the_same_seq_give_a_levels_event_with_more() {
    let coloured = line(0.0, 1, &[26, 0, 1], None)
        .replace(r#""more": []"#, r#""more": [9, 50, 80, null, null]"#);
    let black = line(0.1, 1, &[26, 0, 1], None)
        .replace(r#""more": []"#, r#""more": [9, null, null, null, null]"#);
    let events: Vec<Value> = replay_events(&[coloured, black])
        .into_iter()
        .filter(|e| e["kind"] == "state" || e["kind"] == "levels")
        .collect();
    assert_eq!(
        events.len(),
        2,
        "a state, then a levels event on the same seq: {events:?}"
    );
    assert_eq!(events[0]["more"], json!([9, 50, 80, null, null]));
    assert!(
        events[1]["kind"] == "levels" && events[1]["more"] == json!([9, null, null, null, null]),
        "the black triples come as a levels event with `more`, not known: {:?}",
        events[1]
    );
    let api = hellolink::api::Api::start(0, std::time::Duration::from_secs(5)).unwrap();
    for e in &events {
        api.tell(e);
    }
    let port = api.port;
    let mut s = std::net::TcpStream::connect(("127.0.0.1", port)).unwrap();
    s.set_read_timeout(Some(std::time::Duration::from_secs(5)))
        .unwrap();
    let ask = format!("GET /state HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\n\r\n");
    std::io::Write::write_all(&mut s, ask.as_bytes()).unwrap();
    let mut raw = String::new();
    std::io::Read::read_to_string(&mut s, &mut raw).unwrap();
    let state: Value = serde_json::from_str(raw.split_once("\r\n\r\n").unwrap().1).unwrap();
    assert_eq!(
        state["state"]["more"],
        json!([9, null, null, null, null]),
        "/state's `more` is the black reading, not the old members' health"
    );
}

#[test]
fn a_chunk_of_a_version_older_than_the_directory_names_is_not_taken() {
    // version 1 in two chunks; the directory names version 2 before its last chunk comes
    let obj =
        hellolink::strip1::pack_object(Some("\"an old text\""), hellolink::strip1::Packing::Plain);
    let (a, b) = obj.split_at(obj.len() / 2);
    let events = replay_events(&[
        line_part(0.0, 1, &[26, 0, 1], 1, 0, 2, a),
        line(0.1, 2, &[26, 0, 2], None),
        line_part(0.2, 3, &[26, 0, 2], 1, 1, 2, b),
        line(0.3, 4, &[26, 0, 2], None),
        line(0.4, 5, &[26, 0, 2], None),
    ]);
    let kinds: Vec<String> = events
        .iter()
        .filter(|e| e["kind"] != "state" && e["kind"] != "record")
        .map(|e| format!("{} {} {}", e["kind"].as_str().unwrap(), e["id"], e["t"]))
        .collect();
    assert!(
        kinds.is_empty(),
        "version 1 is never made whole once the directory names version 2: {kinds:?}"
    );
}

#[test]
fn every_format_3_frame_is_fresh_when_it_comes() {
    // seq 1 and seq 257 share their low byte and their fast bytes; 3 s apart
    let events = replay_events(&[line(0.0, 1, &[], None), line(3.0, 257, &[], None)]);
    let ages: Vec<(f64, f64)> = events
        .iter()
        .filter(|e| e["kind"] == "state")
        .map(|e| (e["t"].as_f64().unwrap(), e["keyAge"].as_f64().unwrap()))
        .collect();
    assert_eq!(ages, [(0.0, 0.0), (3.0, 0.0)], "not the first frame's time");
}

/// The digits of a format 3 row up to its frame, at 6 bits: finder, black level triples, the
/// depth digit 5, the layout square 0, the session, the palette, `more` 0 (section 6).
fn row_squares(session: u16, frame: &[u8]) -> Vec<[f64; 3]> {
    let digit = |d: u8| [(d >> 2 & 1) as f64, (d >> 1 & 1) as f64, (d & 1) as f64];
    let colour = |i: u8| {
        [
            (i / 16) as f64 / 3.0,
            (i / 4 % 4) as f64 / 3.0,
            (i % 4) as f64 / 3.0,
        ]
    };
    let mut digits = hellolink::strip1::FINDER.to_vec();
    digits.extend([0; 12]);
    digits.extend([5, 0]);
    let s = session as u32;
    digits.extend(&hellolink::strip1::bytes_to_squares(&[0, (s >> 8) as u8, s as u8], 3)[2..]);
    let mut out: Vec<[f64; 3]> = digits.into_iter().map(digit).collect();
    out.extend((0..64).map(colour));
    out.extend([0, 0].map(digit));
    out.extend(
        hellolink::strip1::bytes_to_squares(frame, 6)
            .into_iter()
            .map(colour),
    );
    out
}

#[test]
fn a_row_cut_in_its_chunk_keeps_its_fast_state() {
    use hellolink::bitmap::{Bitmap, render};
    use hellolink_format::three::{self, Chunk, DIRECTORY, FAST};
    let mut fast = [0u8; 67];
    fast[0] = 0x80; // group 1 known: the clock
    fast[3..5].copy_from_slice(&54321u16.to_be_bytes());
    let c = Chunk {
        oid: 26,
        version: 1,
        index: 0,
        count: 1,
        data: &[0xFD, 0xFD, 0xFD],
    };
    let frame = three::pack(
        4711,
        10,
        9,
        &[(FAST, &fast), (DIRECTORY, &[26, 0, 1])],
        Some(&c),
    )
    .unwrap();
    let squares = row_squares(4711, &frame);
    let cells: String = squares
        .iter()
        .enumerate()
        .map(|(i, [r, g, b])| format!("{} 10 2 2 {r} {g} {b}\n", 10 + 2 * i))
        .collect();
    // the fixed part and objectId are 85 bytes, 114 squares; 94 head squares before the frame
    let read = |width: usize| {
        let bmp = Bitmap::new(&render(&cells, 1.0, 0, 0, width, 40).unwrap()).unwrap();
        hellolink::strip1::read_row(&bmp, None).unwrap()
    };
    let whole = read(10 + 2 * squares.len() + 20);
    let f = whole.frame.as_ref().expect("the whole row");
    assert!(f.chunk.is_some() && f.version == 3);
    let cut = read(10 + 2 * (94 + 118));
    assert_eq!(cut.why, None);
    let f = cut.frame.as_ref().expect("the fixed part of a cut row");
    assert!(f.chunk.is_none(), "the chunk is dropped");
    assert_eq!(
        f.fast[0],
        ("clock", Some(vec![("clock", 54321)])),
        "the fast state is kept"
    );
}

#[test]
fn an_object_old_after_10_minutes_is_fresh_only_when_all_of_it_came_again() {
    let obj = hellolink::strip1::pack_object(Some("\"a text\""), hellolink::strip1::Packing::Plain);
    let (a, b) = obj.split_at(obj.len() / 2);
    let events = replay_events(&[
        line_part(0.0, 1, &[26, 0, 1], 1, 0, 2, a),
        line_part(0.1, 2, &[26, 0, 1], 1, 1, 2, b), // whole
        line(700.0, 3, &[26, 0, 1], None),          // not seen whole for 10 minutes: old
        line_part(700.1, 4, &[26, 0, 1], 1, 0, 2, a), // half of it again: still old
        line(700.2, 5, &[26, 0, 1], None),
        line_part(700.3, 6, &[26, 0, 1], 1, 1, 2, b), // all of it again: fresh
        line(700.4, 7, &[26, 0, 1], None),
    ]);
    let kinds: Vec<String> = events
        .iter()
        .filter(|e| e["kind"] != "state" && e["kind"] != "record" && e["kind"] != "stale")
        .filter(|e| e["kind"] != "relocate")
        .map(|e| format!("{} {} {}", e["kind"].as_str().unwrap(), e["id"], e["t"]))
        .collect();
    assert_eq!(
        kinds,
        [
            "object 26 0.1",
            "stale-object 26 700.0",
            "fresh-object 26 700.3"
        ]
    );
}

#[test]
fn a_binary_object_is_read_from_format_3_frames_only() {
    use hellolink::strip1::{Chunk, check};
    use hellolink::strip2::Joiner;
    let payload = hex("0301F06F1E6704A09902BAE2D4010106706C6179657200");
    let mut obj = vec![2];
    obj.extend(&payload);
    let sum = check(&obj);
    obj.extend(sum);
    let chunk = Chunk {
        oid: 26,
        version: 7,
        index: 0,
        count: 1,
        data: obj,
    };
    let mut two = Joiner::default(); // a format 2 frame's chunk
    assert_eq!(
        two.feed(&chunk, 0.0),
        None,
        "format 2 does not read object format 2"
    );
    assert!(two.bad.take().is_some(), "and says why (bad-object)");
    let mut three = Joiner::default();
    three.strict = true;
    let (id, format, text) = three.feed(&chunk, 0.0).unwrap();
    assert_eq!((id, format), (26, 2));
    let json: Value = serde_json::from_str(&text.unwrap()).unwrap();
    assert_eq!(json["player"][0][0], "S:14320:26398");
}

/// `hellolink rows` on format 3 images: a binary object whose two chunks have another object's between them, and the
/// same version again in the next session.
#[test]
fn the_rows_of_format_3_images_give_their_objects() {
    use hellolink::bitmap::{Bitmap, render};
    use hellolink::strip1::check;
    use hellolink_format::three::{self, Chunk, DIRECTORY, FAST};
    let mut obj = vec![2];
    obj.extend(hex("0301F06F1E6704A09902BAE2D4010106706C6179657200"));
    let sum = check(&obj);
    obj.extend(sum);
    let (a, b) = obj.split_at(12);
    let image = |session: u16, seq: u16, (oid, index, count, data): (u8, u8, u8, &[u8])| {
        let c = Chunk {
            oid,
            version: 7,
            index,
            count,
            data,
        };
        let sections: [(u8, &[u8]); 2] = [(FAST, &[0; 67]), (DIRECTORY, &[])];
        let frame = three::pack(session, 10, seq, &sections, Some(&c)).unwrap();
        let squares = row_squares(session, &frame);
        let cells: String = squares
            .iter()
            .enumerate()
            .map(|(i, [r, g, b])| format!("{} 10 2 2 {r} {g} {b}\n", 10 + 2 * i))
            .collect();
        let width = 10 + 2 * squares.len() + 20;
        Bitmap::new(&render(&cells, 1.0, 0, 0, width, 40).unwrap()).unwrap()
    };
    let images = [
        image(4711, 1, (26, 0, 2, a)),
        image(4711, 2, (9, 0, 1, &[0xFD, 0xFD, 0xFD])),
        image(4711, 3, (26, 1, 2, b)),
        image(4712, 1, (26, 0, 2, a)),
        image(4712, 2, (26, 1, 2, b)),
    ];
    let mut out = vec![];
    hellolink::rows::rows_of_images(&images, 0.1, &mut out).unwrap();
    let objects: Vec<Value> = String::from_utf8(out)
        .unwrap()
        .lines()
        .map(|l| serde_json::from_str::<Value>(l).unwrap()["object"].clone())
        .collect();
    assert_eq!(objects[..2], [Value::Null, json!([9, 253, null])]);
    for whole in [&objects[2], &objects[4]] {
        assert!(whole[0] == 26 && whole[1] == 2, "{objects:?}");
        let text: Value = serde_json::from_str(whole[2].as_str().unwrap()).unwrap();
        assert_eq!(text["player"][0][0], "S:14320:26398");
    }
    assert_eq!(objects[3], Value::Null);
}

#[test]
fn a_deflated_binary_object_reads_as_its_json() {
    use hellolink::strip1::{Chunk, check};
    use hellolink::strip2::Joiner;
    let payload = hex("0301F06F1E6704A09902BAE2D4010106706C6179657200");
    let mut obj = vec![3];
    obj.extend(miniz_oxide::deflate::compress_to_vec(&payload, 9));
    let sum = check(&obj);
    obj.extend(sum);
    let chunk = Chunk {
        oid: 26,
        version: 1,
        index: 0,
        count: 1,
        data: obj,
    };
    let mut three = Joiner::default();
    three.strict = true;
    let (id, format, text) = three.feed(&chunk, 0.0).unwrap();
    assert_eq!((id, format), (26, 3));
    let json: Value = serde_json::from_str(&text.unwrap()).unwrap();
    assert_eq!(json["player"][0][0], "S:14320:26398");
}

/// Object 24 in shape revision 2 (HelloLink 2.8.0): object format 4, and 5 deflated, read as JSON
/// with 11 values a unit; the bytes of tests/vectors/objects3.json's vector with g and the pet's
/// threat. The old object format 2 of object 24 still reads, 9 values a unit.
#[test]
fn object_24_of_format_4_and_5_reads_with_g_and_the_pet_threat() {
    use hellolink::strip1::{Chunk, check};
    use hellolink::strip2::Joiner;
    let v: Value = serde_json::from_str(
        &std::fs::read_to_string(
            std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
                .join("../../tests/vectors/objects3.json"),
        )
        .unwrap(),
    )
    .unwrap();
    let vector = |name_has: &str| {
        v["objects"]
            .as_array()
            .unwrap()
            .iter()
            .find(|o| o["id"] == 24 && o["name"].as_str().unwrap().contains(name_has))
            .unwrap()
            .clone()
    };
    let read = |format: u8, payload: &[u8]| {
        let mut obj = vec![format];
        if format == 5 {
            obj.extend(miniz_oxide::deflate::compress_to_vec(payload, 9));
        } else {
            obj.extend(payload);
        }
        let sum = check(&obj);
        obj.extend(sum);
        let mut three = Joiner::default();
        three.strict = true;
        let chunk = Chunk {
            oid: 24,
            version: 1,
            index: 0,
            count: 1,
            data: obj,
        };
        let (id, f, text) = three.feed(&chunk, 0.0).expect("read whole");
        assert_eq!((id, f), (24, format));
        serde_json::from_str::<Value>(&text.unwrap()).unwrap()
    };
    let with_g = vector("each unit with g");
    let payload = hex(with_g["payload"].as_str().unwrap());
    assert_eq!(read(4, &payload), with_g["json"], "format 4");
    assert_eq!(
        read(5, &payload),
        with_g["json"],
        "format 5: the same, deflated"
    );
    assert_eq!(read(4, &payload)["nameplates"][0][9], 47236, "g");
    assert_eq!(
        read(4, &payload)["nameplates"][0][10],
        1,
        "the pet's threat"
    );
    let none = vector("both null");
    assert_eq!(
        read(4, &hex(none["payload"].as_str().unwrap())),
        none["json"]
    );
    let old = vector("a party member and one nameplate");
    assert_eq!(
        read(2, &hex(old["payload"].as_str().unwrap())),
        old["json"],
        "format 2 as before"
    );
    // another object has no revision 2: a format-4 copy of it is a bad object, not a wrong reading
    let mut three = Joiner::default();
    three.strict = true;
    let mut obj = vec![4, 0];
    let sum = check(&obj);
    obj.extend(sum);
    let chunk = Chunk {
        oid: 8,
        version: 1,
        index: 0,
        count: 1,
        data: obj,
    };
    assert_eq!(three.feed(&chunk, 0.0), None);
    assert!(three.bad.is_some(), "object 8 in format 4 is said as bad");
}

/// A record line for a format-3 frame with an event ring section of these bytes.
fn line_ring(t: f64, session: u16, seq: u16, ring: &[u8]) -> String {
    use hellolink_format::three::{self, DIRECTORY, FAST, RING};
    let fast = [0u8; 67];
    let bytes = three::pack(
        session,
        10,
        seq,
        &[(FAST, &fast), (DIRECTORY, &[]), (RING, ring)],
        None,
    )
    .unwrap();
    let hex: String = bytes.iter().map(|b| format!("{b:02x}")).collect();
    format!(
        r#"{{"t": {t}, "frame": "{hex}", "depth": 4, "levels": [null, null, null, null], "more": []}}"#
    )
}

#[test]
fn the_ring_says_each_event_once_and_counts_what_it_lost() {
    let events = replay_events(&[
        // the first frame of the session only sets the counter: its loot happened before
        line_ring(0.0, 4711, 1, &[2, 1, 0, 0x0A, 0x1D, 3]),
        // one event more: the money; the loot is not said again
        line_ring(0.1, 4711, 2, &[3, 1, 0, 0x0A, 0x1D, 3, 3, 0, 0, 0, 150]),
        // the same counter in a new frame: nothing new
        line_ring(0.2, 4711, 3, &[3, 3, 0, 0, 0, 150]),
        // three more, all kept: XP, a level, a death
        line_ring(0.3, 4711, 4, &[6, 5, 0, 0, 50, 6, 7, 7]),
        // six more, one kept (a gap): five lost, then a UI error
        line_ring(0.4, 4711, 5, &[12, 2, 0, 5]),
        // a new session only sets the counter, though it is only 8 past the one before
        line_ring(0.5, 4712, 1, &[20, 4, 0, 0, 1, 0]),
        line_ring(0.6, 4712, 2, &[21, 4, 0, 0, 1, 0, 4, 0, 0, 0, 7]),
        // the counter wraps past 255
        line_ring(0.7, 4713, 1, &[255, 4, 0, 0, 1, 0]),
        line_ring(0.8, 4713, 2, &[0, 4, 0, 0, 1, 0, 4, 0, 0, 0, 9]),
    ]);
    let said: Vec<String> = events
        .iter()
        .filter(|e| e["kind"] == "ring" || e["kind"] == "ring-lost")
        .map(|e| {
            let mut e = e.clone();
            let m = e.as_object_mut().unwrap();
            m.remove("t");
            m.remove("kind");
            Value::Object(m.clone()).to_string()
        })
        .collect();
    assert_eq!(
        said,
        [
            r#"{"change":150,"what":"money"}"#,
            r#"{"what":"xp","xp":50}"#,
            r#"{"level":7,"what":"level"}"#,
            r#"{"what":"death"}"#,
            r#"{"count":5}"#,
            r#"{"error":5,"what":"error"}"#,
            r#"{"change":-7,"what":"money"}"#,
            r#"{"change":-9,"what":"money"}"#,
        ]
    );
}

#[test]
fn an_action_says_its_slot_type_and_id_with_null_for_0() {
    // docs/specs/406.md, section 5: kind 8, the slot (1 byte), the type (1) and the id (3)
    let events = replay_events(&[
        line_ring(0.0, 4711, 1, &[1]),
        line_ring(
            0.1,
            4711,
            2,
            &[
                4, 8, 12, 1, 0, 0, 133, 8, 0, 0, 0, 0, 0, 8, 61, 3, 0x01, 0x86, 0xA0,
            ],
        ),
        line_ring(0.2, 4711, 3, &[6, 8, 7, 2, 0, 0x4A, 0x38, 8, 7, 9, 0, 0, 1]),
    ]);
    let said: Vec<String> = events
        .iter()
        .filter(|e| e["kind"] == "ring")
        .map(|e| {
            let mut e = e.clone();
            let m = e.as_object_mut().unwrap();
            m.remove("t");
            m.remove("kind");
            Value::Object(m.clone()).to_string()
        })
        .collect();
    assert_eq!(
        said,
        [
            r#"{"id":133,"slot":12,"type":"spell","what":"action"}"#,
            r#"{"id":null,"slot":null,"type":null,"what":"action"}"#,
            r#"{"id":100000,"slot":61,"type":"macro","what":"action"}"#,
            r#"{"id":19000,"slot":7,"type":"item","what":"action"}"#,
            r#"{"id":1,"slot":7,"type":null,"what":"action"}"#,
        ]
    );
}

/// #787: the four records of a session of play, kinds 9 to 12, with null for what is not known.
#[test]
fn the_journey_s_records_say_their_values_with_null_for_not_known() {
    let events = replay_events(&[
        line_ring(0.0, 4711, 1, &[1]),
        line_ring(
            0.1,
            4711,
            2,
            &[
                7, // six events more:
                9, 0, 0x01, 0x4C, // quest 332
                10, 0, 0x21, 0xF2, 3,
                0, // a loading screen 3 s after spell 8690, no summons accepted
                10, 0, 0, 0, 255, 1, // one with no cast seen, after a summons was accepted
                11, 0, 0x07, 0xC0, 1, 4, // 4 of NPC 1984 by the player
                11, 0, 0, 0, 0, 1, // a kill of which nothing is known
                12, 0, 0x07, 0xC0, 0xD4, 0x31, // the killer of the death at 54321
            ],
        ),
        line_ring(
            0.2,
            4711,
            3,
            &[
                11, 9, 0, 0, 0, 10, 0, 0, 0, 255, 255, 11, 0, 0x07, 0xC0, 2, 1, 12, 0, 0, 0, 0, 9,
            ],
        ),
    ]);
    let said: Vec<Value> = events
        .iter()
        .filter(|e| e["kind"] == "ring")
        .map(|e| {
            let mut e = e.clone();
            let m = e.as_object_mut().unwrap();
            m.remove("t");
            m.remove("kind");
            e
        })
        .collect();
    assert_eq!(
        said,
        [
            json!({"what": "quest", "quest": 332}),
            json!({"what": "loading", "spell": 8690, "ago": 3, "summon": false}),
            json!({"what": "loading", "spell": null, "ago": null, "summon": true}),
            json!({"what": "kill", "npc": 1984, "by": "player", "count": 4}),
            json!({"what": "kill", "npc": null, "by": null, "count": 1}),
            json!({"what": "killer", "npc": 1984, "clock": 54321}),
            json!({"what": "quest", "quest": null}),
            json!({"what": "loading", "spell": null, "ago": null, "summon": null}),
            json!({"what": "kill", "npc": 1984, "by": "pet", "count": 1}),
            json!({"what": "killer", "npc": null, "clock": 9}),
        ]
    );
}

#[test]
fn a_ring_of_an_unknown_kind_or_cut_short_refuses_the_frame() {
    use hellolink_format::three::{self, DIRECTORY, FAST, RING};
    let fast = [0u8; 67];
    for (ring, why) in [
        (&[1u8, 13][..], "an event of unknown kind 13"),
        // the killer (kind 12, #787) needs 5 value bytes
        (&[1, 12, 0, 7, 0xC0, 0][..], "an event cut short"),
        // an action (kind 8, docs/specs/406.md) needs 5 value bytes
        (&[1, 8, 12, 1, 0, 0][..], "an event cut short"),
        (&[1, 1, 0, 0][..], "an event cut short"),
        (&[][..], "an empty event ring"),
        (
            &[1, 7, 7, 7, 7, 7, 7, 7, 7, 7][..],
            "more than 8 events in the ring",
        ),
    ] {
        let bytes = three::pack(
            4711,
            10,
            1,
            &[(FAST, &fast), (DIRECTORY, &[]), (RING, ring)],
            None,
        )
        .unwrap();
        assert_eq!(three::unpack(&bytes).err().as_deref(), Some(why));
    }
}

/// A row of a format-3 frame with an event ring, as the reader reads it from the screen.
fn ring_row(session: u16, seq: u16, ring: &[u8]) -> hellolink::strip1::Row {
    use hellolink_format::three::{self, DIRECTORY, FAST, RING};
    let fast = [0u8; 67];
    let bytes = three::pack(
        session,
        10,
        seq,
        &[(FAST, &fast), (DIRECTORY, &[]), (RING, ring)],
        None,
    )
    .unwrap();
    hellolink::strip1::Row {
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
fn a_misread_session_square_does_not_lose_the_ring_events() {
    let mut w = hellolink::watch::Watcher::default();
    w.feed_row(Some(ring_row(4711, 1, &[10])), 0.0);
    // a capture whose session squares read as another session, and whose frame failed
    let mut bad = ring_row(4711, 2, &[10]);
    (bad.session, bad.frame, bad.why) = (Some(4712), None, Some("frame check failed".into()));
    w.feed_row(Some(bad), 0.1);
    let events = w.feed_row(Some(ring_row(4711, 3, &[11, 2, 0, 9])), 0.2);
    let said: Vec<&Value> = events.iter().filter(|e| e["kind"] == "ring").collect();
    assert_eq!(said.len(), 1, "{events:?}");
    assert_eq!(said[0]["error"], 9);
}

#[test]
fn a_format_3_row_asks_for_one_step_fewer_bits() {
    // docs/specs/232.md, part C, "The fall-back stays": the request names the bits wanted
    let mut row = ring_row(4711, 1, &[10]);
    assert_eq!(row.bits(), Some(6), "a row at depth 4 has 6 bits a square");
    row.depth = Some(2);
    assert_eq!(row.bits(), Some(3), "a row at depth 2 has 3");
    let mut w = hellolink::watch::Watcher::default();
    let mut near = ring_row(4711, 1, &[10]);
    near.apart = Some(1); // the palette's nearest colours cannot be told apart
    let asks: Vec<Value> = w
        .feed_row(Some(near), 0.0)
        .into_iter()
        .filter(|e| e["kind"] == "ask")
        .collect();
    assert_eq!(
        asks,
        [serde_json::json!({"kind": "ask", "session": 4711, "bits": 3})],
        "a 6-bit row that cannot be read asks for 3 bits"
    );
    let mut low = ring_row(4712, 1, &[10]);
    (low.depth, low.apart) = (Some(2), Some(1));
    assert!(
        w.feed_row(Some(low), 0.1)
            .iter()
            .all(|e| e["kind"] != "ask"),
        "a 3-bit row never asks: there is no step below it"
    );
}

/// Object 24 in shape revision 3 (#401, docs/specs/401.md): object format 6, and 7 deflated, read
/// as JSON with a nameplate's six range answers as its 12th value and the record's `range`; the
/// units by token keep 11 values.
#[test]
fn object_24_of_format_6_and_7_reads_with_the_range_answers() {
    use hellolink::strip1::{Chunk, check};
    use hellolink::strip2::Joiner;
    let v: Value = serde_json::from_str(
        &std::fs::read_to_string(
            std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
                .join("../../tests/vectors/objects3.json"),
        )
        .unwrap(),
    )
    .unwrap();
    let vectors: Vec<Value> = v["objects"]
        .as_array()
        .unwrap()
        .iter()
        .filter(|o| o["format"] == 6)
        .cloned()
        .collect();
    assert_eq!(vectors.len(), 4, "the four vectors of revision 3");
    let read = |format: u8, payload: &[u8]| {
        let mut obj = vec![format];
        if format == 7 {
            obj.extend(miniz_oxide::deflate::compress_to_vec(payload, 9));
        } else {
            obj.extend(payload);
        }
        let sum = check(&obj);
        obj.extend(sum);
        let mut three = Joiner::default();
        three.strict = true;
        let chunk = Chunk {
            oid: 24,
            version: 1,
            index: 0,
            count: 1,
            data: obj,
        };
        let (id, f, text) = three.feed(&chunk, 0.0).expect("read whole");
        assert_eq!((id, f), (24, format));
        serde_json::from_str::<Value>(&text.unwrap()).unwrap()
    };
    for o in &vectors {
        let payload = hex(o["payload"].as_str().unwrap());
        assert_eq!(read(6, &payload), o["json"], "format 6");
        assert_eq!(read(7, &payload), o["json"], "format 7: the same, deflated");
    }
    let got = read(6, &hex(vectors[0]["payload"].as_str().unwrap()));
    assert_eq!(
        got["focus"].as_array().unwrap().len(),
        11,
        "a unit by token: no range"
    );
    assert_eq!(
        got["nameplates"][0][11],
        serde_json::json!([false, false, true, true, true, true])
    );
    assert_eq!(got["range"][3], 4660, "seq");
}

#[test]
fn the_party_section_reads_as_the_party_group_and_a_bad_one_is_refused() {
    use hellolink_format::three::{self, DIRECTORY, FAST};
    let fast = [0u8; 67];
    let frame = |party: &[u8]| {
        three::pack(
            4711,
            10,
            1,
            &[(FAST, &fast), (DIRECTORY, &[]), (three::PARTY, party)],
            None,
        )
        .unwrap()
    };
    // units 0b10101: the player, party2 and party4, each unit named by its bit
    let got = unpack_any(&frame(&[
        5, 1, 9, 21, 0, 7, 136, 64, 255, 129, 128, 255, 160,
    ]))
    .unwrap();
    assert_eq!(
        hellolink::rows::fast_json(&got.fast)["party"],
        json!({"follow": 5, "roster": 1, "keys": 9, "units": [
            {"unit": "player", "flags": 0, "known": 7, "auras": 136},
            {"unit": "party2", "flags": 64, "known": 255, "auras": 129},
            {"unit": "party4", "flags": 128, "known": 255, "auras": 160}]})
    );
    // the player alone: 7 bytes
    let got = unpack_any(&frame(&[255, 0, 0, 1, 0, 7, 0])).unwrap();
    assert_eq!(
        hellolink::rows::fast_json(&got.fast)["party"],
        json!({"follow": 255, "roster": 0, "keys": 0, "units": [
            {"unit": "player", "flags": 0, "known": 7, "auras": 0}]})
    );
    // a frame without the section has no party group: not known
    let got =
        unpack_any(&three::pack(4711, 10, 1, &[(FAST, &fast), (DIRECTORY, &[])], None).unwrap())
            .unwrap();
    assert_eq!(hellolink::rows::fast_json(&got.fast)["party"], Value::Null);
    // refused whole: fewer than 4 bytes, the player's bit clear, a length that is not 4 + 3 a unit
    for (bytes, why) in [
        (&[1u8, 0, 0][..], "a party section of fewer than 4 bytes"),
        (
            &[1, 0, 0, 2, 0, 7, 0][..],
            "a party section whose units byte has bit 0 clear or a bit of 5 to 7 set",
        ),
        (
            &[1, 0, 0, 3, 0, 7, 0][..],
            "a party section not of 4 + 3 bytes a unit",
        ),
    ] {
        assert_eq!(unpack_any(&frame(bytes)).err().as_deref(), Some(why));
    }
}
