//! Format 3 of the trade strip's frame (docs/specs/414-strip.md, section 8, "The gossip byte")
//! against the shared vectors of tests/vectors/trade/format3/: format 2's header with one more
//! byte, `gossip`, after `list chunks`. Formats 1 and 2 still read, with gossip 0.
#![expect(
    clippy::unwrap_used,
    clippy::panic,
    clippy::cast_lossless,
    reason = "a test program: a failed unwrap or a panic in a helper is the test's failure (clippy.toml's allow-*-in-tests reaches #[test] functions only), and each cast widens a test value without loss"
)]

use hellolink_format::trade::{self, Chunk};
use serde_json::Value;

fn hex(s: &str) -> Vec<u8> {
    (0..s.len())
        .step_by(2)
        .map(|i| u8::from_str_radix(&s[i..i + 2], 16).unwrap())
        .collect()
}

fn vectors(dir: &str) -> Vec<(String, Value)> {
    let dir = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../tests/vectors/trade")
        .join(dir);
    let mut out: Vec<(String, Value)> = std::fs::read_dir(&dir)
        .unwrap()
        .map(|e| e.unwrap().path())
        .filter(|p| p.extension().is_some_and(|x| x == "json"))
        .map(|p| {
            let name = p.file_stem().unwrap().to_string_lossy().into_owned();
            let v = serde_json::from_str(&std::fs::read_to_string(&p).unwrap()).unwrap();
            (name, v)
        })
        .collect();
    out.sort_by(|a, b| a.0.cmp(&b.0));
    out
}

fn n(v: &Value) -> u64 {
    v.as_u64().unwrap_or_else(|| panic!("not a number: {v}"))
}

#[test]
fn each_format_3_vector_reads_its_header_and_gossip_byte() {
    let all = vectors("format3");
    assert_eq!(all.len(), 5, "the five format 3 vectors");
    for (name, v) in all {
        let bytes = hex(v["frame"].as_str().unwrap());
        assert_eq!(bytes.len() as u64, n(&v["frame length"]), "{name}: length");
        let frame = trade::decode(&bytes).unwrap_or_else(|e| panic!("{name}: {e}"));
        let h = &v["header"];
        let head = &frame.header;
        for (key, got) in [
            ("format", head.format as u64),
            ("session", head.session as u64),
            ("seq", head.seq as u64),
            ("side", head.side as u64),
            ("lines", head.lines as u64),
            ("per line", head.per_line as u64),
            ("flags", head.flags as u64),
            ("money", head.money),
            ("bag slots", head.bag_slots as u64),
            ("scan id", head.scan_id as u64),
            ("cut", head.cut as u64),
            ("chunks", head.chunks as u64),
            ("list id", head.list_id as u64),
            ("list chunks", head.list_chunks as u64),
            ("gossip", head.gossip as u64),
            ("messages", frame.messages.len() as u64),
        ] {
            assert_eq!(got, n(&h[key]), "{name}: header {key}");
        }
        let c = &v["chunk"];
        match &frame.chunk {
            Chunk::None => assert_eq!(n(&c["index"]), 65535, "{name}: no chunk"),
            Chunk::Good {
                stream,
                index,
                bytes,
            } => {
                assert_eq!(*stream as u64, n(&c["stream"]), "{name}: stream");
                assert_eq!(*index as u64, n(&c["index"]), "{name}: index");
                assert_eq!(*bytes, hex(c["bytes"].as_str().unwrap()), "{name}: bytes");
            }
            Chunk::Bad { .. } => panic!("{name}: the chunk was dropped"),
        }
    }
}

#[test]
fn formats_1_and_2_still_read_with_gossip_0() {
    let old: Vec<(String, Value)> = vectors("")
        .into_iter()
        .chain(vectors("format2"))
        .filter(|(_, v)| v["frame"].is_string())
        .collect();
    assert!(old.len() > 10, "the format 1 and 2 vectors");
    let mut read = 0;
    for (name, v) in old {
        if let Ok(frame) = trade::decode(&hex(v["frame"].as_str().unwrap())) {
            assert!(frame.header.format <= 2, "{name}: an old format");
            assert_eq!(frame.header.gossip, 0, "{name}: no gossip byte");
            read += 1;
        }
    }
    assert!(read > 10, "the accepted ones read");
}

#[test]
fn the_gossip_byte_sits_after_list_chunks_and_before_the_message_count() {
    let bytes = hex(vectors("format3")[1].1["frame"].as_str().unwrap()); // gossip_most
    assert_eq!(bytes[37], 255, "byte 38 is the gossip byte");
    assert_eq!(bytes[38], 0, "byte 39 is the message count");
    // format 3 has one byte more than format 2: the same frame read as format 2 takes the gossip
    // byte (255) as the message count, finds no 255 messages, and is refused
    let mut as_two = bytes;
    as_two[0] = 2;
    assert!(trade::decode(&as_two).is_err());
}

#[test]
fn format_5_and_a_frame_cut_before_the_gossip_byte_are_refused() {
    // format 4 (the panels byte, HelloTrade 0.4.45) is known since; format 5 is not
    let bytes = hex(vectors("format3")[0].1["frame"].as_str().unwrap());
    let mut five = bytes.clone();
    five[0] = 5;
    assert!(trade::decode(&five).is_err(), "format 5 is refused");
    assert!(
        trade::decode(&bytes[..37]).is_err(),
        "cut before the gossip byte"
    );
}

#[test]
fn the_geometry_reads_a_format_3_prefix() {
    let bytes = hex(vectors("format3")[0].1["frame"].as_str().unwrap());
    assert_eq!(trade::geometry(&bytes[..9]), Some((2, 5, 960)));
    let mut five = bytes[..9].to_vec();
    five[0] = 5;
    assert_eq!(trade::geometry(&five), None);
}
