//! Format 3's frame (docs/specs/232.md, section 6) against the hand-written vectors
//! (tests/vectors/strip3.json): each frame unpacks to the fields written by hand, and packs back
//! to the same bytes.
#![expect(
    clippy::unwrap_used,
    clippy::cast_possible_truncation,
    reason = "a test program: a failed unwrap in a helper is the test's failure (clippy.toml's allow-*-in-tests reaches #[test] functions only), and each cast makes a small test value"
)]

use hellolink_format::three::{self, Chunk, DIRECTORY, FAST};
use serde_json::Value;

fn hex(s: &str) -> Vec<u8> {
    (0..s.len())
        .step_by(2)
        .map(|i| u8::from_str_radix(&s[i..i + 2], 16).unwrap())
        .collect()
}

fn directory(bytes: &[u8]) -> Result<Vec<(u8, u16)>, String> {
    three::directory(bytes).collect()
}

#[test]
#[expect(
    clippy::cast_lossless,
    reason = "a test value: the cast widens without loss"
)]
fn the_hand_written_frames() {
    let top = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    let v: Value = serde_json::from_str(
        &std::fs::read_to_string(top.join("tests/vectors/strip3.json")).unwrap(),
    )
    .unwrap();
    let frames = v["frames"].as_array().unwrap();
    assert_eq!(frames.len(), 16);
    for f in frames {
        let name = f["name"].as_str().unwrap();
        let bytes = hex(f["hex"].as_str().unwrap());
        let got = three::unpack(&bytes);
        if let Some(why) = f["refused"].as_str() {
            assert_eq!(got, Err(why.to_string()), "{name}");
            continue;
        }
        let (frame, chunk_error) = got.unwrap();
        assert_eq!((frame.session, frame.dwell), (4711, 10), "{name}");
        assert_eq!(Some(frame.seq as u64), f["seq"].as_u64(), "{name}");
        assert_eq!(chunk_error, f["chunkError"].as_str(), "{name}");
        assert_eq!(frame.section(FAST).map(<[u8]>::len), Some(67), "{name}");
        let want: Vec<(u8, u16)> = f["directory"]
            .as_array()
            .unwrap()
            .iter()
            .map(|p| (p[0].as_u64().unwrap() as u8, p[1].as_u64().unwrap() as u16))
            .collect();
        assert_eq!(
            directory(frame.section(DIRECTORY).unwrap()),
            Ok(want),
            "{name}"
        );
        // the event ring, when the vector has one
        let ring = frame
            .section(three::RING)
            .map(three::ring)
            .transpose()
            .unwrap();
        let written: Option<(u8, Vec<three::Happening>)> =
            serde_json::from_value(f["ring"].clone()).unwrap();
        assert_eq!(ring, written, "{name}");
        // the time section (id 4, HelloLink 2.8.0), when the vector has one
        let time = frame.section(three::TIME).map(three::time);
        assert_eq!(time, f["time"].as_u64().map(|t| t as u16), "{name}");
        // the focus section (id 5, HelloLink 0.23.1.3), when the vector has one
        let focus = frame.section(three::FOCUS).map(|b| b.to_vec());
        assert_eq!(focus, f["focus"].as_u64().map(|v| vec![v as u8]), "{name}");
        // the gains section (id 6, HelloLink 0.23.1.4), when the vector has one
        let gains = frame.section(three::GAINS).map(|b| b.to_vec());
        assert_eq!(gains, f["gains"].as_u64().map(|v| vec![v as u8]), "{name}");
        // the rate section (id 7, HelloLink 0.23.1.5), when the vector has one
        let rate = frame.section(three::RATE).map(|b| b.to_vec());
        assert_eq!(rate, f["rate"].as_u64().map(|v| vec![v as u8]), "{name}");
        // the soft section (id 8, HelloLink 0.23.1.6): kind (1 byte), entry (3 bytes), when the vector has one
        let soft = frame.section(three::SOFT).map(|b| b.to_vec());
        let written = f["soft"].as_object().map(|s| {
            let (k, e) = (s["kind"].as_u64().unwrap(), s["entry"].as_u64().unwrap());
            vec![k as u8, (e >> 16) as u8, (e >> 8) as u8, e as u8]
        });
        assert_eq!(soft, written, "{name}");
        // the soft name section (id 9, HelloLink 0.23.1.7): the name hash (2 bytes), when the vector's soft has one
        let soft_name = frame.section(three::SOFT_NAME).map(|b| b.to_vec());
        let named = f["soft"]["nameHash"]
            .as_u64()
            .map(|h| vec![(h >> 8) as u8, h as u8]);
        assert_eq!(soft_name, named, "{name}");
        if let Some(h) = f["soft"]["nameHash"].as_u64() {
            assert_eq!(
                three::soft_name(soft_name.as_deref().unwrap()),
                h as u16,
                "{name}"
            );
        }
        // the speed and pitch sections (ids 10 and 11, HelloLink 0.23.1.9), 2 bytes each, when the vector has them
        let speed = frame.section(three::SPEED).map(three::speed);
        assert_eq!(speed, f["speed"].as_u64().map(|v| v as u16), "{name}");
        let pitch = frame.section(three::PITCH).map(three::pitch);
        assert_eq!(pitch, f["pitch"].as_u64().map(|v| v as u16), "{name}");
        // the breath section (id 12, HelloLink 0.23.1.9): left (2), max (2), flags (1), when the vector has one
        let breath = frame.section(three::BREATH).map(three::breath);
        let written = f["breath"].as_object().map(|b| {
            (
                b["left"].as_u64().unwrap() as u16,
                b["max"].as_u64().unwrap() as u16,
                b["flags"].as_u64().unwrap() as u8,
            )
        });
        assert_eq!(breath, written, "{name}");
        // the party section (id 13, HelloLink 0.23.1.10): follow, roster, keys, the units byte, then flags, known and
        // auras for each set bit, when the vector has one
        let party = frame.section(three::PARTY).map(three::party);
        let written = f["party"].as_object().map(|p| three::Party {
            follow: p["follow"].as_u64().unwrap() as u8,
            roster: p["roster"].as_u64().unwrap() as u8,
            keys: p["keys"].as_u64().unwrap() as u8,
            units: p["units"]
                .as_array()
                .unwrap()
                .iter()
                .map(|u| three::PartyUnit {
                    unit: three::PARTY_UNITS
                        .iter()
                        .position(|n| *n == u["unit"].as_str().unwrap())
                        .unwrap() as u8,
                    flags: u["flags"].as_u64().unwrap() as u8,
                    known: u["known"].as_u64().unwrap() as u8,
                    auras: u["auras"].as_u64().unwrap() as u8,
                })
                .collect(),
        });
        assert_eq!(party, written, "{name}");
        // the threat section (id 14, HelloLink 0.23.1.13): the mob, then state and per cent for the six units in
        // `THREAT_UNITS` order, when the vector has one
        let threat = frame.section(three::THREAT).map(three::threat);
        let written = f["threat"].as_object().map(|t| three::Threat {
            mob: t["mob"].as_u64().unwrap() as u8,
            units: t["units"]
                .as_array()
                .unwrap()
                .iter()
                .enumerate()
                .map(|(i, u)| {
                    assert_eq!(
                        u["unit"].as_str().unwrap(),
                        three::THREAT_UNITS[i],
                        "{name}"
                    );
                    (
                        u["state"].as_u64().unwrap() as u8,
                        u["pct"].as_u64().unwrap() as u8,
                    )
                })
                .collect::<Vec<_>>()
                .try_into()
                .unwrap(),
        });
        assert_eq!(threat, written, "{name}");
        // the fight section (id 15, HelloLink 0.23.1.17): flags, known, then the state against the target for the
        // units in `FIGHT_UNITS` order, when the vector has one
        let fight = frame.section(three::FIGHT).map(three::fight);
        let written = f["fight"].as_object().map(|g| three::Fight {
            flags: g["flags"].as_u64().unwrap() as u8,
            known: g["known"].as_u64().unwrap() as u8,
            against: three::FIGHT_UNITS.map(|u| g[u].as_u64().unwrap() as u8),
        });
        assert_eq!(fight, written, "{name}");
        match (&frame.chunk, &f["object"]) {
            (None, Value::Null) => {}
            (Some(c), o) => {
                assert_eq!(
                    (
                        c.oid as u64,
                        c.version as u64,
                        c.index as u64,
                        c.count as u64
                    ),
                    (
                        o["id"].as_u64().unwrap(),
                        o["version"].as_u64().unwrap(),
                        o["index"].as_u64().unwrap(),
                        o["count"].as_u64().unwrap()
                    ),
                    "{name}"
                );
                assert_eq!(c.data, hex(o["hex"].as_str().unwrap()), "{name}");
            }
            (c, o) => panic!("{name}: chunk {c:?}, written {o}"),
        }
        if chunk_error.is_none() {
            assert_eq!(three::length(&bytes), (bytes.len(), true), "{name}");
            let sections: Vec<(u8, &[u8])> = frame.sections().collect();
            let packed = three::pack(
                frame.session,
                frame.dwell,
                frame.seq,
                &sections,
                frame.chunk.as_ref(),
            );
            assert_eq!(packed, Ok(bytes.clone()), "{name}: packs back");
        }
    }
}

#[test]
fn the_length_is_known_from_the_fewest_bytes() {
    let one = hex(
        "0312670A1234004D0143828000D4310000000000000000000000000000000000000000238128EB000000059B75309C404000000000000000000000000000000000000000000000000000000000020609010218BEEF5E7F00",
    );
    assert_eq!(three::length(&one[..7]), (8, false));
    assert_eq!(
        three::length(&one[..8]),
        (88, false),
        "8 + 77 + 2, then objectId"
    );
    assert_eq!(three::length(&one[..88]), (88, true));
}

fn frame(sections: &[(u8, &[u8])]) -> Vec<u8> {
    three::pack(1, 10, 1, sections, None).unwrap()
}

#[test]
fn a_bad_section_list_is_refused() {
    let fast = [0u8; 67];
    let good: &[(u8, &[u8])] = &[(FAST, &fast), (DIRECTORY, &[9, 0, 1])];
    assert!(three::unpack(&frame(good)).is_ok());
    let extra: &[(u8, &[u8])] = &[(FAST, &fast), (DIRECTORY, &[]), (200, &[1, 2, 3])];
    assert!(
        three::unpack(&frame(extra)).is_ok(),
        "an unknown id after them is skipped"
    );
    for (why, sections) in [
        ("no sections", &[][..]),
        ("no directory", &[(FAST, &fast[..])][..]),
        (
            "the directory first",
            &[(DIRECTORY, &[][..]), (FAST, &fast[..])][..],
        ),
        (
            "a short fast section",
            &[(FAST, &fast[..66]), (DIRECTORY, &[][..])][..],
        ),
        (
            "an id twice",
            &[
                (FAST, &fast[..]),
                (DIRECTORY, &[][..]),
                (200, &[][..]),
                (200, &[][..]),
            ][..],
        ),
        (
            "ids not rising in the directory",
            &[(FAST, &fast[..]), (DIRECTORY, &[24, 0, 1, 9, 0, 1][..])][..],
        ),
        (
            "a directory record cut",
            &[(FAST, &fast[..]), (DIRECTORY, &[24, 0][..])][..],
        ),
        (
            "a time section not of 2 bytes",
            &[
                (FAST, &fast[..]),
                (DIRECTORY, &[][..]),
                (three::TIME, &[1][..]),
            ][..],
        ),
    ] {
        assert!(three::unpack(&frame(sections)).is_err(), "{why}");
    }
    // a section length past the fixed part: fixedLen 3, a section of 5 bytes
    let mut b = vec![3, 0, 1, 10, 0, 1, 0, 3, 9, 5, 0];
    b.extend(three::check(&b));
    b.push(0);
    assert!(three::unpack(&b).is_err());
}

#[test]
fn no_input_makes_unpack_panic() {
    let fast = [0u8; 67];
    let chunk = Chunk {
        oid: 26,
        version: 1,
        index: 0,
        count: 1,
        data: &[0xFD, 0xFD, 0xFD],
    };
    let whole = three::pack(1, 10, 1, &[(FAST, &fast), (DIRECTORY, &[])], Some(&chunk)).unwrap();
    // every prefix, and every byte changed, ends in an answer and not a panic
    for n in 0..=whole.len() {
        let _ = three::unpack(&whole[..n]);
        let _ = three::length(&whole[..n]);
    }
    for i in 0..whole.len() {
        for x in [0u8, 1, 0x7f, 0xff] {
            let mut b = whole.clone();
            b[i] = x;
            let _ = three::unpack(&b);
        }
    }
}

#[test]
fn pack_refuses_lengths_the_wire_cannot_hold() {
    let big = [0u8; 256];
    assert!(three::pack(1, 10, 1, &[(9, &big)], None).is_err());
    let chunk = |data| Chunk {
        oid: 1,
        version: 1,
        index: 0,
        count: 1,
        data,
    };
    assert!(three::pack(1, 10, 1, &[], Some(&chunk(&big))).is_err());
    assert!(three::pack(1, 10, 1, &[], Some(&chunk(&[]))).is_err());
}

#[test]
fn the_hand_written_binary_objects() {
    use hellolink_format::objects::{FORMAT_REV2, FORMAT_REV3, shape_rev, to_json};
    let top = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    let v: Value = serde_json::from_str(
        &std::fs::read_to_string(top.join("tests/vectors/objects3.json")).unwrap(),
    )
    .unwrap();
    for o in v["objects"].as_array().unwrap() {
        let name = o["name"].as_str().unwrap();
        let id = o["id"].as_u64().unwrap() as u8;
        let payload = hex(o["payload"].as_str().unwrap());
        // object format 4 (HelloLink 2.8.0): object 24 in shape revision 2; format 6 (#401): revision 3;
        // else revision 1
        let rev = if o["format"] == FORMAT_REV3 {
            3
        } else if o["format"] == FORMAT_REV2 {
            2
        } else {
            1
        };
        let json: Value = serde_json::from_str(&to_json(id, rev, &payload).unwrap()).unwrap();
        assert_eq!(json, o["json"], "{name}: reads as written");
        let mut out = vec![];
        hellolink_format::encode(&shape_rev(id, rev).unwrap(), &o["json"], &mut out).unwrap();
        assert_eq!(
            out, payload,
            "{name}: the JSON packs to the bytes written by hand"
        );
    }
}

#[test]
fn an_action_of_kind_8_decodes_its_three_values() {
    // docs/specs/406.md, section 3: the slot (1 byte), the type (1) and the id (3, big-endian)
    let (counter, kept) = hellolink_format::three::ring(&[9, 8, 12, 1, 0, 0, 133]).unwrap();
    assert_eq!((counter, kept), (9, vec![(8, vec![12, 1, 133])]));
    assert_eq!(
        hellolink_format::three::ring(&[9, 8, 12, 1, 0, 0])
            .err()
            .as_deref(),
        Some("an event cut short")
    );
}

#[test]
fn a_focus_or_gains_section_not_of_1_byte_is_refused() {
    let fast = [0u8; 67];
    let cases: [&[u8]; 2] = [&[], &[1, 0]];
    for (id, why) in [
        (three::FOCUS, "a focus section not of 1 byte"),
        (three::GAINS, "a gains section not of 1 byte"),
    ] {
        for bytes in cases {
            let frame = three::pack(
                4711,
                10,
                1,
                &[(FAST, &fast), (DIRECTORY, &[]), (id, bytes)],
                None,
            )
            .unwrap();
            assert_eq!(three::unpack(&frame).map(|_| ()), Err(why.to_string()));
        }
    }
}

#[test]
fn a_gains_section_not_right_after_the_focus_section_is_refused() {
    let fast = [0u8; 67];
    let why = Err("a gains section not right after the focus section".to_string());
    let alone: &[(u8, &[u8])] = &[(FAST, &fast), (DIRECTORY, &[]), (three::GAINS, &[7])];
    let apart: &[(u8, &[u8])] = &[
        (FAST, &fast),
        (DIRECTORY, &[]),
        (three::FOCUS, &[1]),
        (three::TIME, &[0, 1]),
        (three::GAINS, &[7]),
    ];
    let first: &[(u8, &[u8])] = &[
        (FAST, &fast),
        (DIRECTORY, &[]),
        (three::GAINS, &[7]),
        (three::FOCUS, &[1]),
    ];
    for sections in [alone, apart, first] {
        let frame = three::pack(4711, 10, 1, sections, None).unwrap();
        assert_eq!(three::unpack(&frame).map(|_| ()), why);
    }
    let right: &[(u8, &[u8])] = &[
        (FAST, &fast),
        (DIRECTORY, &[]),
        (three::FOCUS, &[1]),
        (three::GAINS, &[7]),
        (three::TIME, &[0, 1]),
    ];
    let frame = three::pack(4711, 10, 1, right, None).unwrap();
    assert!(three::unpack(&frame).is_ok());
}

#[test]
fn a_rate_section_not_of_1_byte_is_refused() {
    let fast = [0u8; 67];
    let cases: [&[u8]; 2] = [&[], &[58, 0]];
    for bytes in cases {
        let frame = three::pack(
            4711,
            10,
            1,
            &[(FAST, &fast), (DIRECTORY, &[]), (three::RATE, bytes)],
            None,
        )
        .unwrap();
        assert_eq!(
            three::unpack(&frame).map(|_| ()),
            Err("a rate section not of 1 byte".to_string())
        );
    }
    // in its place, after the focus and gains sections and before the time section: read
    let right: &[(u8, &[u8])] = &[
        (FAST, &fast),
        (DIRECTORY, &[]),
        (three::FOCUS, &[1]),
        (three::GAINS, &[7]),
        (three::RATE, &[58]),
        (three::TIME, &[0, 1]),
    ];
    let frame = three::pack(4711, 10, 1, right, None).unwrap();
    let (got, _) = three::unpack(&frame).unwrap();
    assert_eq!(got.section(three::RATE), Some(&[58u8][..]));
}

#[test]
fn a_soft_section_not_of_4_bytes_is_refused() {
    let fast = [0u8; 67];
    let cases: [&[u8]; 3] = [&[], &[1, 0, 126], &[1, 0, 126, 93, 0]];
    for bytes in cases {
        let frame = three::pack(
            4711,
            10,
            1,
            &[(FAST, &fast), (DIRECTORY, &[]), (three::SOFT, bytes)],
            None,
        )
        .unwrap();
        assert_eq!(
            three::unpack(&frame).map(|_| ()),
            Err("a soft section not of 4 bytes".to_string())
        );
    }
    // in its place, after the focus and gains sections and before the rate and time sections: read
    let right: &[(u8, &[u8])] = &[
        (FAST, &fast),
        (DIRECTORY, &[]),
        (three::FOCUS, &[1]),
        (three::GAINS, &[7]),
        (three::SOFT, &[1, 0, 126, 93]),
        (three::RATE, &[58]),
        (three::TIME, &[0, 1]),
    ];
    let frame = three::pack(4711, 10, 1, right, None).unwrap();
    let (got, _) = three::unpack(&frame).unwrap();
    assert_eq!(got.section(three::SOFT), Some(&[1u8, 0, 126, 93][..]));
}

#[test]
fn a_soft_name_section_not_of_2_bytes_or_not_after_the_soft_section_is_refused() {
    let fast = [0u8; 67];
    let soft: &[u8] = &[1, 0, 126, 93];
    let cases: [&[u8]; 3] = [&[], &[206], &[206, 164, 0]];
    for bytes in cases {
        let frame = three::pack(
            4711,
            10,
            1,
            &[
                (FAST, &fast),
                (DIRECTORY, &[]),
                (three::SOFT, soft),
                (three::SOFT_NAME, bytes),
            ],
            None,
        )
        .unwrap();
        assert_eq!(
            three::unpack(&frame).map(|_| ()),
            Err("a soft name section not of 2 bytes".to_string())
        );
    }
    // not right after the soft section: refused, as the gains section without the focus section
    let apart: [&[(u8, &[u8])]; 2] = [
        &[
            (FAST, &fast),
            (DIRECTORY, &[]),
            (three::SOFT_NAME, &[206, 164]),
        ],
        &[
            (FAST, &fast),
            (DIRECTORY, &[]),
            (three::SOFT, soft),
            (three::RATE, &[58]),
            (three::SOFT_NAME, &[206, 164]),
        ],
    ];
    for sections in apart {
        let frame = three::pack(4711, 10, 1, sections, None).unwrap();
        assert_eq!(
            three::unpack(&frame).map(|_| ()),
            Err("a soft name section not right after the soft section".to_string())
        );
    }
    // in its place, right after the soft section, before the rate and time sections: read
    let right: &[(u8, &[u8])] = &[
        (FAST, &fast),
        (DIRECTORY, &[]),
        (three::SOFT, soft),
        (three::SOFT_NAME, &[206, 164]),
        (three::RATE, &[58]),
        (three::TIME, &[0, 1]),
    ];
    let frame = three::pack(4711, 10, 1, right, None).unwrap();
    let (got, _) = three::unpack(&frame).unwrap();
    assert_eq!(
        three::soft_name(got.section(three::SOFT_NAME).unwrap()),
        52900
    );
    // the name hash is the check of section 3 over the name's UTF-8 bytes
    assert_eq!(three::check(b"Mailbox"), [206, 164]);
}

#[test]
fn a_speed_pitch_or_breath_section_of_a_wrong_length_is_refused() {
    let fast = [0u8; 67];
    let cases: [(u8, &[u8], &str); 6] = [
        (three::SPEED, &[3], "a speed section not of 2 bytes"),
        (three::SPEED, &[3, 107, 0], "a speed section not of 2 bytes"),
        (three::PITCH, &[], "a pitch section not of 2 bytes"),
        (three::PITCH, &[245], "a pitch section not of 2 bytes"),
        (
            three::BREATH,
            &[2, 31, 2, 88],
            "a breath section not of 5 bytes",
        ),
        (
            three::BREATH,
            &[2, 31, 2, 88, 1, 0],
            "a breath section not of 5 bytes",
        ),
    ];
    for (id, bytes, why) in cases {
        let frame = three::pack(
            4711,
            10,
            1,
            &[(FAST, &fast), (DIRECTORY, &[]), (id, bytes)],
            None,
        )
        .unwrap();
        assert_eq!(three::unpack(&frame).map(|_| ()), Err(why.to_string()));
    }
    // in their place, after the soft sections and before the rate and time sections: read
    let right: &[(u8, &[u8])] = &[
        (FAST, &fast),
        (DIRECTORY, &[]),
        (three::SOFT, &[1, 0, 126, 93]),
        (three::SPEED, &[3, 107]),
        (three::PITCH, &[245, 208]),
        (three::BREATH, &[0, 0, 0, 0, 0]),
        (three::RATE, &[58]),
        (three::TIME, &[0, 1]),
    ];
    let frame = three::pack(4711, 10, 1, right, None).unwrap();
    let (got, _) = three::unpack(&frame).unwrap();
    assert_eq!(three::speed(got.section(three::SPEED).unwrap()), 875);
    assert_eq!(three::pitch(got.section(three::PITCH).unwrap()), 62928);
    // no breath timer: all zeros, max 0
    assert_eq!(
        three::breath(got.section(three::BREATH).unwrap()),
        (0, 0, 0)
    );
}

#[test]
fn a_party_section_of_a_wrong_length_or_units_byte_is_refused() {
    let fast = [0u8; 67];
    let short = "a party section of fewer than 4 bytes";
    let units = "a party section whose units byte has bit 0 clear or a bit of 5 to 7 set";
    let length = "a party section not of 4 + 3 bytes a unit";
    let cases: [(&[u8], &str); 9] = [
        (&[], short),
        (&[1, 0, 0], short),
        // byte 4 is read only when the section has it
        (&[1, 0, 0, 0], units),
        (&[1, 0, 0, 2, 0, 255, 0], units),
        (&[1, 0, 0, 0x21, 0, 7, 0, 0, 7, 0], units),
        (&[1, 0, 0, 0x81, 0, 7, 0, 0, 7, 0], units),
        (&[1, 0, 0, 1], length),
        (&[1, 0, 0, 1, 0, 7, 128, 0], length),
        (&[1, 0, 0, 3, 0, 7, 128], length),
    ];
    for (bytes, why) in cases {
        let frame = three::pack(
            4711,
            10,
            1,
            &[(FAST, &fast), (DIRECTORY, &[]), (three::PARTY, bytes)],
            None,
        )
        .unwrap();
        assert_eq!(
            three::unpack(&frame).map(|_| ()),
            Err(why.to_string()),
            "{bytes:?}"
        );
    }
    // the player alone (7 bytes) and a party of five (19), each unit by its bit: read
    let alone: &[u8] = &[255, 0, 0, 1, 0, 7, 0];
    let five: &[u8] = &[
        5, 200, 0, 31, 0, 7, 128, 1, 3, 129, 2, 3, 130, 3, 3, 131, 4, 3, 132,
    ];
    let gaps: &[u8] = &[0, 1, 9, 21, 0, 7, 136, 64, 255, 129, 128, 255, 160];
    for (bytes, follow, units) in [
        (alone, 255, vec![(0, 0, 7, 0)]),
        (
            five,
            5,
            vec![
                (0, 0, 7, 128),
                (1, 1, 3, 129),
                (2, 2, 3, 130),
                (3, 3, 3, 131),
                (4, 4, 3, 132),
            ],
        ),
        // units 0b10101: the player, party2 and party4
        (
            gaps,
            0,
            vec![(0, 0, 7, 136), (2, 64, 255, 129), (4, 128, 255, 160)],
        ),
    ] {
        let frame = three::pack(
            4711,
            10,
            1,
            &[
                (FAST, &fast),
                (DIRECTORY, &[]),
                (three::PARTY, bytes),
                (three::RATE, &[58]),
            ],
            None,
        )
        .unwrap();
        let (got, _) = three::unpack(&frame).unwrap();
        let party = three::party(got.section(three::PARTY).unwrap());
        assert_eq!(party.follow, follow, "{bytes:?}");
        assert_eq!(
            party
                .units
                .iter()
                .map(|u| (u.unit, u.flags, u.known, u.auras))
                .collect::<Vec<_>>(),
            units,
            "{bytes:?}"
        );
    }
    assert_eq!(
        three::PARTY_UNITS,
        ["player", "party1", "party2", "party3", "party4"]
    );
}

#[test]
fn a_threat_section_not_of_13_bytes_is_refused() {
    let fast = [0u8; 67];
    let why = "a threat section not of 13 bytes";
    let party: &[u8] = &[255, 0, 0, 1, 0, 7, 0];
    for bytes in [&[][..], &[2u8; 12][..], &[2u8; 14][..]] {
        let frame = three::pack(
            4711,
            10,
            1,
            &[
                (FAST, &fast),
                (DIRECTORY, &[]),
                (three::PARTY, party),
                (three::THREAT, bytes),
            ],
            None,
        )
        .unwrap();
        assert_eq!(
            three::unpack(&frame).map(|_| ()),
            Err(why.to_string()),
            "{bytes:?}"
        );
    }
    // 13 bytes, but with no party section, before it, or not right after it: refused (A6: only with it, right after)
    let thirteen = [2u8; 13];
    let after = "a threat section not right after the party section";
    let wrong: [&[(u8, &[u8])]; 3] = [
        &[(FAST, &fast), (DIRECTORY, &[]), (three::THREAT, &thirteen)],
        &[
            (FAST, &fast),
            (DIRECTORY, &[]),
            (three::THREAT, &thirteen),
            (three::PARTY, party),
        ],
        &[
            (FAST, &fast),
            (DIRECTORY, &[]),
            (three::PARTY, party),
            (three::RATE, &[58]),
            (three::THREAT, &thirteen),
        ],
    ];
    for sections in wrong {
        let frame = three::pack(4711, 10, 1, sections, None).unwrap();
        assert_eq!(three::unpack(&frame).map(|_| ()), Err(after.to_string()));
    }
    // 13 bytes, after the party section: the mob, then state and per cent for each unit in order
    let bytes: &[u8] = &[11, 0, 41, 3, 100, 1, 255, 254, 254, 255, 255, 2, 7];
    let frame = three::pack(
        4711,
        10,
        1,
        &[
            (FAST, &fast),
            (DIRECTORY, &[]),
            (three::PARTY, &[255, 0, 0, 1, 0, 7, 0]),
            (three::THREAT, bytes),
        ],
        None,
    )
    .unwrap();
    let (got, _) = three::unpack(&frame).unwrap();
    assert_eq!(
        three::threat(got.section(three::THREAT).unwrap()),
        three::Threat {
            mob: 11,
            units: [(0, 41), (3, 100), (1, 255), (254, 254), (255, 255), (2, 7)],
        }
    );
    assert_eq!(
        three::THREAT_UNITS,
        ["player", "pet", "party1", "party2", "party3", "party4"]
    );
}

#[test]
fn a_fight_section_reads_only_as_4_bytes_right_after_the_threat_section() {
    let fast = [0u8; 67];
    let party: &[u8] = &[255, 0, 0, 1, 0, 7, 0];
    let threat = [254u8; 13];
    let sized = "a fight section not of 4 bytes";
    for bytes in [&[][..], &[2u8; 3][..], &[2u8; 5][..]] {
        let frame = three::pack(
            4711,
            10,
            1,
            &[
                (FAST, &fast),
                (DIRECTORY, &[]),
                (three::PARTY, party),
                (three::THREAT, &threat),
                (three::FIGHT, bytes),
            ],
            None,
        )
        .unwrap();
        assert_eq!(
            three::unpack(&frame).map(|_| ()),
            Err(sized.to_string()),
            "{bytes:?}"
        );
    }
    // 4 bytes, but with no threat section, or not right after it: refused (it goes only with the threat section)
    let four = [3u8, 3, 1, 255];
    let after = "a fight section not right after the threat section";
    let wrong: [&[(u8, &[u8])]; 3] = [
        &[(FAST, &fast), (DIRECTORY, &[]), (three::FIGHT, &four)],
        &[
            (FAST, &fast),
            (DIRECTORY, &[]),
            (three::PARTY, party),
            (three::FIGHT, &four),
        ],
        &[
            (FAST, &fast),
            (DIRECTORY, &[]),
            (three::PARTY, party),
            (three::THREAT, &threat),
            (three::RATE, &[58]),
            (three::FIGHT, &four),
        ],
    ];
    for sections in wrong {
        let frame = three::pack(4711, 10, 1, sections, None).unwrap();
        assert_eq!(three::unpack(&frame).map(|_| ()), Err(after.to_string()));
    }
    // 4 bytes right after the threat section: flags, known, then the state against the target for each unit in order
    let frame = three::pack(
        4711,
        10,
        1,
        &[
            (FAST, &fast),
            (DIRECTORY, &[]),
            (three::PARTY, party),
            (three::THREAT, &threat),
            (three::FIGHT, &four),
        ],
        None,
    )
    .unwrap();
    let (got, _) = three::unpack(&frame).unwrap();
    assert_eq!(
        three::fight(got.section(three::FIGHT).unwrap()),
        three::Fight {
            flags: 3,
            known: 3,
            against: [1, 255],
        }
    );
    assert_eq!(three::FIGHT_UNITS, ["player", "pet"]);
}

/// #449 J1 (docs/plans/449.md, section 2.3): object 30, the fight records, takes up to 64 chunks; every other id
/// keeps 12.
#[test]
fn object_30_takes_64_chunks_and_every_other_id_12() {
    let fast = [0u8; 67];
    let data = [0x78u8; 63];
    let part = |oid: u8, count: u8| {
        let dir = [oid, 0x12, 0x34];
        let sections: [(u8, &[u8]); 2] = [(FAST, &fast), (DIRECTORY, &dir)];
        let c = Chunk {
            oid,
            version: 4660,
            index: count - 1,
            count,
            data: &data,
        };
        let bytes = three::pack(4711, 10, 4662, &sections, Some(&c)).unwrap();
        let (frame, why) = three::unpack(&bytes).unwrap();
        (frame.chunk.map(|c| (c.oid, c.index, c.count)), why)
    };
    assert_eq!(part(30, 64), (Some((30, 63, 64)), None), "id 30, 64 chunks");
    assert_eq!(part(30, 65), (None, Some("bad object part")), "id 30, 65");
    assert_eq!(part(5, 12), (Some((5, 11, 12)), None), "id 5, 12 chunks");
    assert_eq!(part(5, 13), (None, Some("bad object part")), "id 5, 13");
    assert_eq!(part(29, 64), (None, Some("bad object part")), "id 29, 64");
    assert_eq!(part(31, 64), (None, Some("bad object part")), "id 31, 64");
}

/// #449 D3 (docs/plans/449.md, section 2.2): the frame that HelloLink 0.23.1.21 builds in
/// tests/hellolink_fights_test.lua, part D3, field by field: object 30 in the directory at version 4660, its chunk
/// 40 of 64, 63 bytes of the record's "x" padding. The addon's test leaves the fixed check 0000 (its `show` writes
/// it later); here both checks are docs/STRIP.md section 3's.
#[test]
fn the_addons_frame_with_chunk_40_of_64_of_object_30() {
    let head = hex(&format!(
        "0312670A1236004A0143000000{}02031E1234",
        "00".repeat(64)
    ));
    let chunk = hex(&format!("1E123428403F{}", "78".repeat(63)));
    let mut bytes = head.clone();
    bytes.extend(three::check(&head));
    bytes.extend(&chunk);
    bytes.extend(three::check(&chunk));
    let (frame, why) = three::unpack(&bytes).unwrap();
    assert_eq!(why, None, "the chunk is taken");
    assert_eq!((frame.session, frame.dwell, frame.seq), (4711, 10, 4662));
    assert_eq!(
        directory(frame.section(DIRECTORY).unwrap()),
        Ok(vec![(30, 4660)])
    );
    let c = frame.chunk.unwrap();
    assert_eq!(
        (c.oid, c.version, c.index, c.count, c.data),
        (30, 4660, 40, 64, &[0x78u8; 63][..])
    );
    let dir = [30u8, 0x12, 0x34];
    let sections: [(u8, &[u8]); 2] = [(FAST, frame.section(FAST).unwrap()), (DIRECTORY, &dir)];
    assert_eq!(
        three::pack(4711, 10, 4662, &sections, Some(&c)).unwrap(),
        bytes,
        "packed back to the same bytes"
    );
}
