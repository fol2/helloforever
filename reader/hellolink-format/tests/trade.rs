//! The trade strip's frames (docs/specs/414-strip.md, section 8) against the shared vectors
//! (tests/vectors/trade/*.json): each frame decodes to the fields the vector names, or is refused
//! or loses its chunk as its `expect` says; the square codes of a frame are the vector's.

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

fn n(v: &Value) -> u64 {
    v.as_u64().unwrap_or_else(|| panic!("not a number: {v}"))
}

#[test]
fn there_are_the_eleven_vectors() {
    assert_eq!(vectors().len(), 11);
}

#[test]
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
            (Chunk::Bad { index }, i) => {
                assert!(
                    dropped,
                    "{name}: chunk {index} dropped, but the vector keeps it"
                );
                assert_eq!(*index as u64, i, "{name}: chunk index");
            }
            (Chunk::Good { index, bytes }, i) => {
                assert!(!dropped, "{name}: chunk kept, but the vector drops it");
                assert_eq!(*index as u64, i, "{name}: chunk index");
                assert_eq!(bytes.len() as u64, n(&c["length"]), "{name}: chunk length");
                let items = trade::items(bytes).unwrap_or_else(|e| panic!("{name}: items: {e}"));
                let want = c["items"].as_array().unwrap();
                assert_eq!(items.len(), want.len(), "{name}: items");
                for (it, w) in items.iter().zip(want) {
                    assert_eq!(it.id as u64, n(&w["id"]), "{name}: item id");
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

#[test]
fn a_bad_format_or_a_cut_frame_is_refused() {
    let (_, v) = vectors().into_iter().find(|(n, _)| n == "result").unwrap();
    let bytes = hex(v["frame"].as_str().unwrap());
    let mut other = bytes.clone();
    other[0] = 2;
    assert!(trade::decode(&other).is_err(), "format 2");
    assert!(
        trade::decode(&bytes[..bytes.len() - 3]).is_err(),
        "cut short"
    );
    assert_eq!(trade::first_data_square(3), None, "3 bits is not offered");
}
