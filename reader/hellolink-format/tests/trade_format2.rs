//! Format 2 of the trade strip's frame (docs/specs/414-strip.md, section 8, "The owned list")
//! against the shared vectors of tests/vectors/trade/format2/: the header with its list id and
//! list chunks, the chunk's stream byte, the owned list's chunks, and what a reader drops.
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

fn vectors() -> Vec<(String, Value)> {
    let dir =
        std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../tests/vectors/trade/format2");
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

/// The single frames of the vectors, and each frame of a sequence, with their names.
fn frames() -> Vec<(String, Value)> {
    let mut out = Vec::new();
    for (name, v) in vectors() {
        match v["frames"].as_array() {
            Some(list) => {
                for (i, f) in list.iter().enumerate() {
                    out.push((format!("{name} {i}"), f.clone()));
                }
            }
            None => out.push((name, v)),
        }
    }
    out
}

fn check_frame(name: &str, v: &Value) {
    let bytes = hex(v["frame"].as_str().unwrap());
    let expect = v["expect"].as_str().unwrap();
    let got = trade::decode(&bytes);
    if expect.starts_with("refused") {
        assert!(got.is_err(), "{name}: refused whole, but read");
        return;
    }
    let frame = got.unwrap_or_else(|e| panic!("{name}: {e}"));
    let h = &v["header"];
    let head = &frame.header;
    assert_eq!(head.format, 2, "{name}: format");
    for (key, got) in [
        ("session", head.session as u64),
        ("seq", head.seq as u64),
        ("scan id", head.scan_id as u64),
        ("chunks", head.chunks as u64),
        ("list id", head.list_id as u64),
        ("list chunks", head.list_chunks as u64),
        ("money", head.money),
        ("last seq", head.last_seq as u64),
    ] {
        assert_eq!(got, n(&h[key]), "{name}: header {key}");
    }
    let messages = v["messages"].as_array().cloned().unwrap_or_default();
    assert_eq!(frame.messages.len(), messages.len(), "{name}: messages");
    for (m, w) in frame.messages.iter().zip(&messages) {
        assert_eq!(m.kind as u64, n(&w["kind"]), "{name}: kind");
        if m.kind == 14 {
            // hover (414 section 15.3): seq, what, the text's byte count, then each byte; passed on as values
            let text = w["body"]["text"].as_str().unwrap().as_bytes();
            let mut want = vec![
                n(&w["body"]["seq"]),
                n(&w["body"]["what"]),
                text.len() as u64,
            ];
            want.extend(text.iter().map(|&b| b as u64));
            assert_eq!(m.values, want, "{name}: hover values");
            continue;
        }
        let names = trade::body_names(m.kind).unwrap_or_else(|| panic!("{name}: kind {}", m.kind));
        for (value, key) in m.values.iter().zip(names) {
            assert_eq!(*value, n(&w["body"][*key]), "{name}: message {key}");
        }
    }
    let c = &v["chunk"];
    let dropped = expect.contains("dropped") && !expect.contains("list 5 dropped");
    match &frame.chunk {
        Chunk::None => assert_eq!(n(&c["index"]), 65535, "{name}: no chunk"),
        Chunk::Bad { stream, index } => {
            assert!(dropped, "{name}: chunk dropped, but the vector keeps it");
            assert_eq!(*stream as u64, n(&c["stream"]), "{name}: stream");
            assert_eq!(*index as u64, n(&c["index"]), "{name}: index");
        }
        Chunk::Good {
            stream,
            index,
            bytes,
        } => {
            assert!(!dropped, "{name}: chunk kept, but the vector drops it");
            assert_eq!(*stream as u64, n(&c["stream"]), "{name}: stream");
            assert_eq!(*index as u64, n(&c["index"]), "{name}: index");
            assert_eq!(bytes.len() as u64, n(&c["length"]), "{name}: length");
            if *stream == 1 {
                check_list(name, *index, bytes, &c["owned list"]);
            }
        }
    }
}

/// A list chunk's head (chunk 0) and auctions against the vector's list: chunk 0's auctions are
/// the list's first ones, a later chunk's are a run of the list's auctions.
fn check_list(name: &str, index: u16, bytes: &[u8], want: &Value) {
    let (head, auctions) =
        trade::owned(index, bytes).unwrap_or_else(|e| panic!("{name}: owned: {e}"));
    let all = want["auctions"].as_array().unwrap();
    if let Some(h) = head {
        assert_eq!(index, 0, "{name}: a head only in chunk 0");
        for (key, got) in [
            ("seq", h.seq as u64),
            ("full", h.full as u64),
            ("count", h.count as u64),
            ("missing", h.missing as u64),
            ("check of", h.check_of as u64),
            ("sends", h.sends as u64),
            ("own calls", h.own_calls as u64),
            ("item", h.item),
            ("bag count", h.bag_count),
        ] {
            assert_eq!(got, n(&want[key]), "{name}: head {key}");
        }
    } else {
        assert_ne!(index, 0, "{name}: chunk 0 without its head");
    }
    let at = all
        .iter()
        .position(|w| {
            auctions
                .first()
                .is_some_and(|a| a.auction_id == n(&w["auction id"]))
        })
        .unwrap_or(0);
    for (a, w) in auctions.iter().zip(&all[at..]) {
        assert_eq!(a.auction_id, n(&w["auction id"]), "{name}: auction id");
        assert_eq!(a.item_id, n(&w["item id"]), "{name}: item id");
        assert_eq!(a.quantity, n(&w["quantity"]), "{name}: quantity");
        assert_eq!(a.price, n(&w["price"]), "{name}: price");
        assert_eq!(a.time_left as u64, n(&w["time left"]), "{name}: time left");
        assert_eq!(a.status as u64, n(&w["status"]), "{name}: status");
    }
    assert!(
        auctions.len() <= all.len() - at,
        "{name}: more auctions than the list"
    );
}

#[test]
fn there_are_the_thirteen_format_2_vectors() {
    assert_eq!(vectors().len(), 13);
}

#[test]
fn every_format_2_frame_decodes_as_it_says() {
    for (name, v) in frames() {
        check_frame(&name, &v);
    }
}

#[test]
fn format_2_geometry_is_read_from_the_same_bytes() {
    for (name, v) in frames() {
        let bytes = hex(v["frame"].as_str().unwrap());
        let (side, lines, per) = trade::geometry(&bytes[..9]).expect(&name);
        let h = &v["header"];
        assert_eq!(
            (side as u64, lines as u64, per as u64),
            (n(&h["side"]), n(&h["lines"]), n(&h["per line"])),
            "{name}"
        );
    }
}

#[test]
fn owned_chunks_out_of_bounds_are_refused() {
    let head = [0u8, 0, 1, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0]; // count 1, item 0, bag 0
    let mut row = head.to_vec();
    // auction id 2^32 (too big), item 1, quantity 1, price 1, time left 0, status 0
    row.extend([0x80, 0x80, 0x80, 0x80, 0x10, 1, 1, 1, 0, 0]);
    assert!(
        trade::owned(0, &row).is_err(),
        "an auction id above 2^32 - 1"
    );
    let mut late = head.to_vec();
    late.extend([1, 1, 1, 1, 4, 0]); // time left 4
    assert!(trade::owned(0, &late).is_err(), "time left 4");
    let mut cut = head.to_vec();
    cut.extend([1, 1, 1]); // half an auction
    assert!(trade::owned(0, &cut).is_err(), "half an auction");
    assert!(trade::owned(0, &head[..9]).is_err(), "a head cut short");
    let mut ok = head.to_vec();
    ok.extend([1, 1, 1, 1, 0xFF, 0x01, 0]); // time left 255 (two bytes), status 0
    let (h, a) = trade::owned(0, &ok).unwrap();
    assert_eq!((h.unwrap().count, a[0].time_left), (1, 255));
}

/// A format 2 frame made here: one `result` message, then a chunk of `stream` at `index` with
/// `bytes` and a right chunk check (`None`: stream 0 at index 65535, no chunk), the frame's check
/// right; the header names `list` with `chunks` chunks.
#[expect(
    clippy::cast_possible_truncation,
    reason = "a test value: a short test chunk's length"
)]
fn frame2(list: u32, chunks: u16, chunk: Option<(u8, u16, &[u8])>) -> Vec<u8> {
    use hellolink_format::three::check;
    let mut f = vec![2, 0x12, 0x67, 0, 9, 2, 5, 0x03, 0xC0, 3];
    f.extend([0, 0, 0, 1, 0xE2, 0x0E, 12, 0, 7, 1, 0, 0, 0, 0]); // money, bags, last seq...
    f.extend([0, 0, 0, 0, 0, 0, 0]); // scan id, cut, chunks
    f.extend(list.to_be_bytes());
    f.extend(chunks.to_be_bytes());
    f.extend([1, 0, 1, 1, 4, 7, 1, 0, 0]); // one message: number 1, kind 1, 4 bytes
    match chunk {
        None => f.extend([0, 0xFF, 0xFF, 0, 0]),
        Some((stream, index, bytes)) => {
            let at = f.len();
            f.push(stream);
            f.extend(index.to_be_bytes());
            f.extend((bytes.len() as u16).to_be_bytes());
            f.extend(bytes);
            let own = check(&f[at..]);
            f.extend(own);
        }
    }
    let sum = check(&f);
    f.extend(sum);
    f
}

const EMPTY_HEAD: [u8; 13] = [0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]; // seq 0, full, count 0

fn dropped_kept(name: &str, f: Vec<u8>) {
    let frame = trade::decode(&f).unwrap_or_else(|e| panic!("{name}: refused whole: {e}"));
    assert!(
        matches!(frame.chunk, Chunk::Bad { .. }),
        "{name}: the chunk is dropped ({:?})",
        frame.chunk
    );
    assert_eq!(frame.messages.len(), 1, "{name}: the message kept");
    assert_eq!(frame.header.session, 4711, "{name}: the header kept");
}

#[test]
fn each_list_chunk_bound_drops_the_chunk_and_keeps_the_frame() {
    let ok = trade::decode(&frame2(5, 1, Some((1, 0, &EMPTY_HEAD)))).unwrap();
    assert!(
        matches!(ok.chunk, Chunk::Good { stream: 1, .. }),
        "a good list chunk"
    );
    dropped_kept("list id 0", frame2(0, 1, Some((1, 0, &EMPTY_HEAD))));
    dropped_kept("0 chunks", frame2(5, 0, Some((1, 0, &EMPTY_HEAD))));
    dropped_kept("65 chunks", frame2(5, 65, Some((1, 0, &EMPTY_HEAD))));
    dropped_kept(
        "index = chunks",
        frame2(5, 2, Some((1, 2, &[1, 1, 1, 1, 0, 0]))),
    );
    dropped_kept("an empty later chunk", frame2(5, 2, Some((1, 1, &[]))));
    dropped_kept(
        "stream 1 at 65535",
        frame2(5, 1, Some((1, 65535, &EMPTY_HEAD))),
    );
    dropped_kept("stream 2 at 65535", frame2(5, 1, Some((2, 65535, &[1]))));
    let none = trade::decode(&frame2(5, 1, None)).unwrap();
    assert_eq!(none.chunk, Chunk::None, "stream 0 at 65535 is no chunk");
}

#[test]
fn each_value_bound_of_the_list_is_refused() {
    let row = |vals: &[u64]| {
        let mut b = EMPTY_HEAD.to_vec();
        b[4] = 1; // count 1
        for &v in vals {
            let mut v = v;
            loop {
                let byte = (v & 0x7F) as u8;
                v >>= 7;
                if v == 0 {
                    b.push(byte);
                    break;
                }
                b.push(byte | 0x80);
            }
        }
        b
    };
    let big = 1u64 << 32;
    assert!(
        trade::owned(0, &row(&[1, 5, 1, 100, 2, 0])).is_ok(),
        "a good row"
    );
    assert!(
        trade::owned(0, &row(&[1, big, 1, 100, 2, 0])).is_err(),
        "item id"
    );
    assert!(
        trade::owned(0, &row(&[1, 5, big, 100, 2, 0])).is_err(),
        "quantity"
    );
    assert!(
        trade::owned(0, &row(&[1, 5, 1, 1 << 48, 2, 0])).is_err(),
        "price"
    );
    assert!(
        trade::owned(0, &row(&[1, 5, 1, 100, 2, 2])).is_err(),
        "status 2"
    );
    // the head's item and bag count
    let mut head = EMPTY_HEAD[..11].to_vec();
    head.extend([0x80, 0x80, 0x80, 0x80, 0x10, 0]); // item 2^32, bag 0
    assert!(trade::owned(0, &head).is_err(), "item above 2^32 - 1");
    let mut bag = EMPTY_HEAD[..11].to_vec();
    bag.extend([0, 0x80, 0x80, 0x80, 0x80, 0x10]); // item 0, bag 2^32
    assert!(trade::owned(0, &bag).is_err(), "bag count above 2^32 - 1");
}

#[test]
fn a_head_cut_before_its_item_or_bag_count_is_refused() {
    let mut head = vec![0, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0]; // the 11 fixed bytes
    assert!(trade::owned(0, &head).is_err(), "no item");
    head.push(7);
    assert!(trade::owned(0, &head).is_err(), "no bag count");
    head.push(0);
    assert!(trade::owned(0, &head).is_ok());
}

#[test]
fn a_varint_longer_than_it_needs_is_refused() {
    let head = [0, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0];
    let with = |tail: &[u8]| [&head[..], tail].concat();
    assert!(trade::owned(0, &with(&[1, 0])).is_ok());
    assert!(
        trade::owned(0, &with(&[0x81, 0x00, 0])).is_err(),
        "item 1 in two bytes"
    );
    assert!(
        trade::owned(0, &with(&[0x80, 0x01, 0])).is_ok(),
        "item 128 needs two"
    );
    assert!(trade::owned(1, &[5, 5, 1, 100, 2, 0]).is_ok());
    assert!(
        trade::owned(1, &[0x85, 0x80, 0x00, 5, 1, 100, 2, 0]).is_err(),
        "auction 5 in three bytes"
    );
}
