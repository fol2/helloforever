//! The trade strip's frames (docs/specs/414-strip.md, section 8) against the shared vectors
//! (tests/vectors/trade/*.json): each frame decodes to the fields the vector names, or is refused
//! or loses its chunk as its `expect` says; the square codes of a frame are the vector's.
#![expect(
    clippy::unwrap_used,
    reason = "a test program: a failed unwrap in a helper is the test's failure (clippy.toml's allow-*-in-tests reaches #[test] functions only)"
)]

use hellolink_format::three::check;
use hellolink_format::trade::{self, Chunk};
use serde_json::Value;

fn hex(s: &str) -> Vec<u8> {
    (0..s.len())
        .step_by(2)
        .map(|i| u8::from_str_radix(&s[i..i + 2], 16).unwrap())
        .collect()
}

fn vectors() -> Vec<(String, Value)> {
    let dir = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../tests/vectors/trade");
    let mut out: Vec<(String, Value)> = std::fs::read_dir(&dir)
        .unwrap()
        .map(|e| e.unwrap().path())
        .filter(|p| p.extension().is_some_and(|x| x == "json"))
        .map(|p| {
            let name = p.file_stem().unwrap().to_string_lossy().into_owned();
            (
                name,
                serde_json::from_str(&std::fs::read_to_string(&p).unwrap()).unwrap(),
            )
        })
        .collect();
    out.sort_by(|a, b| a.0.cmp(&b.0));
    out
}

#[expect(
    clippy::panic,
    reason = "a helper of tests: its panic is the test's failure"
)]
fn n(v: &Value) -> u64 {
    v.as_u64().unwrap_or_else(|| panic!("not a number: {v}"))
}

#[test]
fn there_are_the_eleven_vectors() {
    assert_eq!(vectors().len(), 11);
}

#[test]
#[expect(
    clippy::cast_lossless,
    reason = "a test value: the cast widens without loss"
)]
fn every_vector_decodes_as_it_says() {
    for (name, v) in vectors() {
        let bytes = hex(v["frame"].as_str().unwrap());
        let expect = v["expect"].as_str().unwrap();
        let got = trade::decode(&bytes);
        if expect.starts_with("refused") {
            assert!(got.is_err(), "{name}: refused whole, but read");
            continue;
        }
        let frame = got.unwrap_or_else(|e| panic!("{name}: {e}"));
        let h = &v["header"];
        let head = &frame.header;
        let pairs: [(&str, u64); 17] = [
            ("format", head.format as u64),
            ("session", head.session as u64),
            ("seq", head.seq as u64),
            ("side", head.side as u64),
            ("lines", head.lines as u64),
            ("per line", head.per_line as u64),
            ("flags", head.flags as u64),
            ("money", head.money),
            ("bag slots", head.bag_slots as u64),
            ("last seq", head.last_seq as u64),
            ("last result", head.last_result as u64),
            ("request", head.request as u64),
            ("request age", head.request_age as u64),
            ("mail seq", head.mail_seq as u64),
            ("scan id", head.scan_id as u64),
            ("cut", head.cut as u64),
            ("chunks", head.chunks as u64),
        ];
        for (key, got) in pairs {
            assert_eq!(got, n(&h[key]), "{name}: header {key}");
        }
        let messages = v["messages"].as_array().unwrap();
        assert_eq!(frame.messages.len(), messages.len(), "{name}: messages");
        assert_eq!(
            n(&h["messages"]),
            messages.len() as u64,
            "{name}: message count"
        );
        for (m, w) in frame.messages.iter().zip(messages) {
            assert_eq!(m.number as u64, n(&w["number"]), "{name}: message number");
            assert_eq!(m.kind as u64, n(&w["kind"]), "{name}: message kind");
            let names =
                trade::body_names(m.kind).unwrap_or_else(|| panic!("{name}: kind {}", m.kind));
            assert_eq!(
                m.values.len(),
                names.len(),
                "{name}: message {} values",
                m.number
            );
            for (value, key) in m.values.iter().zip(names) {
                assert_eq!(
                    *value,
                    n(&w["body"][*key]),
                    "{name}: message {} {key}",
                    m.number
                );
            }
        }
        let c = &v["chunk"];
        let dropped = expect.contains("dropped");
        match (&frame.chunk, n(&c["index"])) {
            (Chunk::None, 65535) => assert!(!dropped, "{name}: no chunk, yet dropped"),
            (Chunk::Bad { index, .. }, i) => {
                assert!(
                    dropped,
                    "{name}: chunk {index} dropped, but the vector keeps it"
                );
                assert_eq!(*index as u64, i, "{name}: chunk index");
            }
            (Chunk::Good { index, bytes, .. }, i) => {
                assert!(!dropped, "{name}: chunk kept, but the vector drops it");
                assert_eq!(*index as u64, i, "{name}: chunk index");
                assert_eq!(bytes.len() as u64, n(&c["length"]), "{name}: chunk length");
                let items = trade::items(bytes).unwrap_or_else(|e| panic!("{name}: items: {e}"));
                let want = c["items"].as_array().unwrap();
                assert_eq!(items.len(), want.len(), "{name}: items");
                for (it, w) in items.iter().zip(want) {
                    assert_eq!(it.id, n(&w["id"]), "{name}: item id");
                    assert_eq!(it.units, n(&w["units"]), "{name}: units");
                    assert_eq!(it.lowest, n(&w["lowest price"]), "{name}: lowest");
                    assert_eq!(
                        it.at_lowest,
                        n(&w["units at the lowest"]),
                        "{name}: at lowest"
                    );
                    let levels: Vec<(u64, u64)> = w["further levels"]
                        .as_array()
                        .unwrap()
                        .iter()
                        .map(|l| (n(&l[0]), n(&l[1])))
                        .collect();
                    assert_eq!(it.levels, levels, "{name}: levels");
                    assert_eq!(it.vendor, n(&w["vendor price"]), "{name}: vendor");
                    assert_eq!(it.commodity as u64, n(&w["commodity flag"]), "{name}: flag");
                }
            }
            (got, i) => panic!("{name}: chunk {got:?}, vector index {i}"),
        }
    }
}

#[test]
fn black_after_the_frame_changes_nothing() {
    for (name, v) in vectors() {
        let mut bytes = hex(v["frame"].as_str().unwrap());
        let before = trade::decode(&bytes).map(|f| format!("{f:?}"));
        bytes.extend([0u8; 64]);
        let after = trade::decode(&bytes).map(|f| format!("{f:?}"));
        assert_eq!(before, after, "{name}: zeros after the frame");
    }
}

#[test]
#[expect(
    clippy::cast_possible_truncation,
    reason = "fixture values: each square code fits in nine bits (511 is one of them), and the bit count is small; the casts store them in u32"
)]
fn the_square_codes_are_the_vectors() {
    let mut seen = 0;
    for (name, v) in vectors() {
        let Some(sq) = v.get("square codes") else {
            continue;
        };
        seen += 1;
        let bits = n(&v["bits"]) as u32;
        let bytes = hex(v["frame"].as_str().unwrap());
        let codes = trade::squares(&bytes, bits).unwrap();
        let want: Vec<u32> = ["finder", "references", "data"]
            .iter()
            .flat_map(|k| {
                sq[*k]
                    .as_array()
                    .unwrap()
                    .iter()
                    .map(|x| n(x) as u32)
                    .collect::<Vec<_>>()
            })
            .collect();
        let mut expected = sq["finder"]
            .as_array()
            .unwrap()
            .iter()
            .map(|x| n(x) as u32)
            .collect::<Vec<_>>();
        expected.push(n(&sq["depth"]) as u32);
        expected.extend(
            sq["references"]
                .as_array()
                .unwrap()
                .iter()
                .map(|x| n(x) as u32),
        );
        expected.extend(sq["data"].as_array().unwrap().iter().map(|x| n(x) as u32));
        assert_eq!(want.len() + 1, expected.len(), "{name}");
        assert_eq!(codes, expected, "{name}: square codes");
        assert_eq!(
            trade::first_data_square(bits),
            Some(n(&sq["first data square"]) as usize),
            "{name}"
        );
    }
    assert_eq!(seen, 2, "the 9-bit and the 6-bit cases");
}

/// A vector's frame with some bytes changed, its frame check made right again (the frame check
/// is the last two bytes of a vector's frame).
fn changed(name: &str, edits: &[(usize, u8)]) -> Vec<u8> {
    let (_, v) = vectors().into_iter().find(|(n, _)| n == name).unwrap();
    let mut bytes = hex(v["frame"].as_str().unwrap());
    for &(at, b) in edits {
        bytes[at] = b;
    }
    let end = bytes.len() - 2;
    let sum = check(&bytes[..end]);
    bytes[end..].copy_from_slice(&sum);
    bytes
}

#[test]
fn a_bad_format_or_a_cut_frame_is_refused() {
    assert!(
        trade::decode(&changed("result", &[])).is_ok(),
        "the frame as it is"
    );
    assert!(
        trade::decode(&changed("result", &[(0, 2)])).is_err(),
        "format 2, its check right"
    );
    let bytes = changed("result", &[]);
    assert!(
        trade::decode(&bytes[..bytes.len() - 3]).is_err(),
        "cut short"
    );
    assert_eq!(trade::first_data_square(3), None, "3 bits is not offered");
}

#[test]
fn a_frame_out_of_section_8_is_refused() {
    // side (byte 5) 1 to 4; lines (6) and per line (7, 8) at least 1
    for (what, edits) in [
        ("side 0", vec![(5, 0)]),
        ("side 5", vec![(5, 5)]),
        ("lines 0", vec![(6, 0)]),
        ("per line 0", vec![(7, 0), (8, 0)]),
    ] {
        assert!(trade::decode(&changed("result", &edits)).is_err(), "{what}");
    }
    // chunks (bytes 29, 30) below the chunk's index: scan2 has chunk 0 of chunks 1
    assert!(trade::decode(&changed("scan2", &[])).is_ok());
    assert!(
        trade::decode(&changed("scan2", &[(29, 0), (30, 0)])).is_err(),
        "a chunk with no chunks"
    );
    // a result message (kind 1) needs four values: make it a bid (kind 4, three values)
    let at = 32 + 2; // the first message's kind, after the header and its number
    assert!(
        trade::decode(&changed("result", &[(at, 4)])).is_err(),
        "a bid with four values"
    );
    // an unknown kind is kept for a newer encoder
    let f = trade::decode(&changed("result", &[(at, 99)])).unwrap();
    assert_eq!(f.messages[0].kind, 99);
}

#[test]
fn a_level_at_the_price_before_is_refused() {
    // 2589: units 45, lowest 100, at it 25, two levels (+0, 10), (+30, 1), vendor 13, a commodity
    let bytes = [0x9D, 0x14, 45, 100, 25, 2, 0, 10, 30, 1, 13, 1];
    assert!(trade::items(&bytes).is_err());
}

#[test]
fn the_geometry_comes_from_the_header_alone() {
    let bytes = changed("result", &[]);
    assert_eq!(trade::geometry(&bytes[..9]), Some((2, 5, 960)));
    assert_eq!(trade::geometry(&bytes[..8]), None, "cut before per line");
    assert_eq!(
        trade::geometry(&changed("result", &[(5, 0)])[..9]),
        None,
        "side 0"
    );
    // format 2 (the owned list, #461) keeps these bytes where format 1 has them
    assert_eq!(
        trade::geometry(&changed("result", &[(0, 2)])[..9]),
        Some((2, 5, 960)),
        "format 2"
    );
    // format 3 (the gossip byte, HelloTrade 0.4.43) and format 4 (the panels byte, 0.4.45) too;
    // format 5 is not known
    assert_eq!(
        trade::geometry(&changed("result", &[(0, 3)])[..9]),
        Some((2, 5, 960)),
        "format 3"
    );
    assert_eq!(
        trade::geometry(&changed("result", &[(0, 4)])[..9]),
        Some((2, 5, 960)),
        "format 4"
    );
    assert_eq!(
        trade::geometry(&changed("result", &[(0, 5)])[..9]),
        None,
        "format 5"
    );
}
