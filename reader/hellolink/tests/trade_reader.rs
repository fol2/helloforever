//! The reader's trade block, its pure parts (docs/plans/414-T2.md, steps 1 to 3, 6 and 7):
//! the area read from a capture, and the state kept from its frames.

use hellolink::bitmap::Bitmap;
use hellolink::{trade_area, trade_state::TradeState};
use hellolink_format::trade::{self, Chunk, Frame, Header, Message};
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

// --- drawing an area as the encoder does ---

const WIDTH: usize = 1920; // the source's width
const SIDE: usize = 2;
const TOP: usize = 8; // the area's top in the capture

/// The colour of a square: the finder and the depth digit are 3-bit digits; then at 9 bits the
/// code's levels from the floor 0.29, at 6 bits the drawn palette (k / 3).
fn colour(k: usize, code: u32, bits: u32) -> [u8; 3] {
    let first = trade::first_data_square(bits).unwrap();
    if k < 9 {
        let on = |b: u32| if code >> b & 1 == 1 { 255 } else { 0 };
        return [on(2), on(1), on(0)];
    }
    if bits == 9 {
        let level = |l: u32| ((0.29 + l as f64 * 0.71 / 7.0) * 255.0).round() as u8;
        [level(code >> 6), level(code >> 3 & 7), level(code & 7)]
    } else {
        let _ = first;
        let level = |l: u32| ((l as f64 / 3.0) * 255.0).round() as u8;
        [level(code >> 4), level(code >> 2 & 3), level(code & 3)]
    }
}

/// A capture of `height` lines with the area's squares from (0, TOP), black after them; `noise`
/// moves every channel of every square by up to that many levels (a fixed pattern).
fn draw(codes: &[u32], bits: u32, height: usize, noise: i32) -> Bitmap {
    draw_in(codes, bits, height, noise, WIDTH)
}

/// `draw` on a capture `width` pixels wide, its lines `width / SIDE` squares.
fn draw_in(codes: &[u32], bits: u32, height: usize, noise: i32, width: usize) -> Bitmap {
    Bitmap::from_bgra(width, height, &pixels(codes, bits, height, noise, width)).unwrap()
}

/// The BGRA pixels of `draw_in`.
fn pixels(codes: &[u32], bits: u32, height: usize, noise: i32, width: usize) -> Vec<u8> {
    let per = width / SIDE;
    let mut px = vec![0u8; width * height * 4];
    for (k, &code) in codes.iter().enumerate() {
        let mut c = colour(k, code, bits);
        if noise > 0 {
            for (ch, v) in c.iter_mut().enumerate() {
                let n = ((k * 7 + ch * 13) % (2 * noise as usize + 1)) as i32 - noise;
                *v = (*v as i32 + n).clamp(0, 255) as u8;
            }
        }
        let (x0, y0) = (k % per * SIDE, TOP + k / per * SIDE);
        for dy in 0..SIDE {
            for dx in 0..SIDE {
                let at = ((y0 + dy) * width + x0 + dx) * 4;
                if at + 4 <= px.len() {
                    px[at..at + 4].copy_from_slice(&[c[2], c[1], c[0], 255]);
                }
            }
        }
    }
    px
}

fn area_height(v: &Value) -> usize {
    TOP + v["header"]["lines"].as_u64().unwrap() as usize * SIDE
}

#[test]
fn each_vector_drawn_reads_back_as_the_decoder_reads_its_bytes() {
    for (name, v) in vectors() {
        let bits = v["bits"].as_u64().unwrap() as u32;
        let bytes = hex(v["frame"].as_str().unwrap());
        let codes = trade::squares(&bytes, bits).unwrap();
        let bmp = draw(&codes, bits, area_height(&v), 0);
        let got = trade_area::read(&bmp, 0.0, TOP as f64, SIDE as f64, WIDTH);
        match trade::decode(&bytes) {
            Ok(frame) => assert_eq!(got, Ok(Some(frame)), "{name}"),
            Err(_) => assert!(
                got.is_err(),
                "{name}: refused by the decoder, read by the area"
            ),
        }
    }
}

#[test]
fn small_noise_on_every_channel_still_reads() {
    for name in ["scan2", "empty_6bits", "mail_taken"] {
        let (_, v) = vectors().into_iter().find(|(n, _)| n == name).unwrap();
        let bits = v["bits"].as_u64().unwrap() as u32;
        let bytes = hex(v["frame"].as_str().unwrap());
        let codes = trade::squares(&bytes, bits).unwrap();
        let bmp = draw(&codes, bits, area_height(&v), 6);
        let got = trade_area::read(&bmp, 0.0, TOP as f64, SIDE as f64, WIDTH);
        assert_eq!(got, Ok(Some(trade::decode(&bytes).unwrap())), "{name}");
    }
}

#[test]
fn no_finder_or_a_flat_ramp_is_no_area() {
    let (_, v) = vectors().into_iter().find(|(n, _)| n == "result").unwrap();
    let bytes = hex(v["frame"].as_str().unwrap());
    let mut codes = trade::squares(&bytes, 9).unwrap();
    let blank = Bitmap::from_bgra(
        WIDTH,
        area_height(&v),
        &vec![0u8; WIDTH * area_height(&v) * 4],
    )
    .unwrap();
    assert_eq!(
        trade_area::read(&blank, 0.0, TOP as f64, SIDE as f64, WIDTH),
        Ok(None),
        "black"
    );
    for c in codes.iter_mut().skip(9).take(22) {
        *c = 0; // every ramp square at level 0
    }
    let flat = draw(&codes, 9, area_height(&v), 0);
    assert_eq!(
        trade_area::read(&flat, 0.0, TOP as f64, SIDE as f64, WIDTH),
        Ok(None),
        "flat ramp"
    );
}

#[test]
fn a_frame_that_does_not_fit_the_capture_is_refused() {
    let (_, v) = vectors().into_iter().find(|(n, _)| n == "scan2").unwrap();
    let bytes = hex(v["frame"].as_str().unwrap());
    let codes = trade::squares(&bytes, 9).unwrap();
    let bmp = draw(&codes, 9, area_height(&v), 0);
    // the source is wider than the header's per line says
    assert!(
        trade_area::read(&bmp, 0.0, TOP as f64, SIDE as f64, 2560).is_err(),
        "per line"
    );
    // the capture ends before the area's last line
    let short = draw(&codes, 9, area_height(&v) - 4, 0);
    assert!(
        trade_area::read(&short, 0.0, TOP as f64, SIDE as f64, WIDTH).is_err(),
        "cut off"
    );
    // the area's left edge outside the capture, though every square's centre is inside it
    assert!(
        trade_area::read(&bmp, -1.0, TOP as f64, SIDE as f64, WIDTH).is_err(),
        "left edge"
    );
    // the header says squares of 4 pixels on a capture whose grid is 2 (its check made right, so
    // only the side's guard refuses it)
    let mut wrong = bytes.clone();
    wrong[5] = 4;
    let end = wrong.len() - 2;
    let sum = hellolink_format::three::check(&wrong[..end]);
    wrong[end..].copy_from_slice(&sum);
    let drawn = draw(&trade::squares(&wrong, 9).unwrap(), 9, area_height(&v), 0);
    assert!(
        trade_area::read(&drawn, 0.0, TOP as f64, SIDE as f64, WIDTH).is_err(),
        "side"
    );
}

/// A vector's frame with its geometry made `side`, `lines` and `per` squares a line, its check made
/// again.
fn regeom(bytes: &[u8], side: u8, lines: u8, per: u16) -> Vec<u8> {
    let mut out = bytes.to_vec();
    out[5] = side;
    out[6] = lines;
    out[7..9].copy_from_slice(&per.to_be_bytes());
    let end = out.len() - 2;
    let sum = hellolink_format::three::check(&out[..end]);
    out[end..].copy_from_slice(&sum);
    out
}

#[test]
fn a_short_line_is_read_across_lines() {
    // review of #437, round 2: the header goes on to the next line like every square; at 84
    // squares a line a 6-bit frame (73 squares of references, then its header) reads
    let (_, v) = vectors()
        .into_iter()
        .find(|(n, _)| n == "empty_6bits")
        .unwrap();
    let bytes = hex(v["frame"].as_str().unwrap());
    let squares = trade::squares(&bytes, 6).unwrap().len();
    let lines = squares.div_ceil(84) as u8;
    let short = regeom(&bytes, SIDE as u8, lines, 84);
    let codes = trade::squares(&short, 6).unwrap();
    let bmp = draw_in(&codes, 6, TOP + lines as usize * SIDE, 0, 84 * SIDE);
    assert_eq!(
        trade_area::read(&bmp, 0.0, TOP as f64, SIDE as f64, 84 * SIDE),
        Ok(Some(trade::decode(&short).unwrap()))
    );
}

// --- step 5: the trade area is not HelloLink's row ---

/// A capture 1920 wide: HelloLink's row of session 4711 (2-pixel squares, depth 2, frame
/// `frame`) at the top, from x `row_x` (None: no row), and under it, at y 8, the trade area of a vector (`None`:
/// none).
fn with_row(row_x: Option<usize>, frame: &[u8], area: Option<&str>) -> Bitmap {
    use hellolink::strip1::row_colours;
    let height = 40;
    let mut px = match area {
        Some(name) => {
            let (_, v) = vectors().into_iter().find(|(n, _)| n == name).unwrap();
            let bits = v["bits"].as_u64().unwrap() as u32;
            let codes = trade::squares(&hex(v["frame"].as_str().unwrap()), bits).unwrap();
            pixels(&codes, bits, height, 0, WIDTH)
        }
        None => pixels(&[], 9, height, 0, WIDTH),
    };
    let colours = match row_x {
        Some(_) => row_colours(4711, 2, [Some(0.5), None, None, None], frame),
        None => vec![],
    };
    let row_x = row_x.unwrap_or(0);
    for (k, c) in colours.iter().enumerate() {
        let [r, g, b] = c.map(|v| (v * 255.0).round() as u8);
        for dy in 0..SIDE {
            for dx in 0..SIDE {
                let at = (dy * WIDTH + row_x + k * SIDE + dx) * 4;
                px[at..at + 4].copy_from_slice(&[b, g, r, 255]);
            }
        }
    }
    Bitmap::from_bgra(WIDTH, height, &px).unwrap()
}

fn hello_frame() -> Vec<u8> {
    use hellolink::strip1::{pack_fast, pack_frame};
    pack_frame(4711, 1, 10, &pack_fast(&[("clock", &[("clock", 1)])]), None).unwrap()
}

#[test]
fn a_trade_area_is_never_taken_for_hellolink_s_row() {
    use hellolink::strip1::read_row;
    for area in ["result", "empty_6bits"] {
        let only = with_row(None, &[], Some(area));
        assert!(
            read_row(&only, None).is_none_or(|r| r.grid.is_none()),
            "{area}: a capture with a trade area and no HelloLink row gives HelloLink no grid"
        );
        for x in [0, 600] {
            let both = with_row(Some(x), &hello_frame(), Some(area));
            let row = read_row(&both, None).expect("the row");
            assert!(
                row.frame.is_some() && row.grid.is_some_and(|g| g.1 == 0),
                "{area}: HelloLink's row at x {x} is read above the trade area ({row:?})"
            );
            assert!(
                trade_area::read(&both, 0.0, 8.0, 2.0, WIDTH).is_ok_and(|f| f.is_some()),
                "{area}: and the area under it, at x 0"
            );
        }
    }
    // a HelloLink row that fails its read still goes to the watcher (it asks for fewer bits)
    let mut broken = hello_frame();
    let last = broken.len() - 1;
    broken[last] ^= 0xff;
    let row = read_row(&with_row(Some(0), &broken, Some("result")), None);
    assert!(
        row.as_ref().is_some_and(|r| r.frame.is_none()),
        "a failed HelloLink read is kept ({row:?})"
    );
}

// --- step 4: the band ---

#[test]
fn the_band_a_window_stream_needs() {
    use hellolink::follow::trade_band;
    // the MacBook Pro: 2-pixel squares, a window 3456 wide: 1728 a line, 3 lines of squares
    let w = -1; // the game's window
    assert_eq!(
        trade_band([w, 0, 0, 3456, 6], 3456, 0, 2.0),
        [w, 0, 0, 3456, 14],
        "the row's top + 8 + 3 lines of 2 pixels"
    );
    // a crop with a non-zero left and top grows to x 0 and the window's top
    assert_eq!(
        trade_band([w, 40, 10, 3000, 6], 3456, 11, 2.0),
        [w, 0, 0, 3456, 26]
    );
    // the band in use is big enough: the same rectangle, no resize
    assert_eq!(
        trade_band([w, 0, 0, 3456, 30], 3456, 0, 2.0),
        [w, 0, 0, 3456, 30],
        "the band never shrinks"
    );
    // the row moved 4 pixels down in a crop that still holds it: a larger band
    assert_eq!(
        trade_band([w, 0, 0, 3456, 14], 3456, 4, 2.0),
        [w, 0, 0, 3456, 18]
    );
    // the mini: 1-pixel squares, 2560 wide: 2 lines
    assert_eq!(
        trade_band([w, 0, 0, 2560, 6], 2560, 0, 1.0),
        [w, 0, 0, 2560, 10]
    );
}

// --- the state ---

fn header(session: u16, scan_id: u32, cut: u8, chunks: u16) -> Header {
    Header {
        format: 1,
        session,
        seq: 1,
        side: 2,
        lines: 5,
        per_line: 960,
        flags: 3,
        money: 1000,
        bag_slots: 12,
        last_seq: 0,
        last_result: 0,
        request: 0,
        request_age: 0,
        mail_seq: 0,
        scan_id,
        cut,
        chunks,
    }
}

fn frame(h: Header, messages: Vec<Message>, chunk: Chunk) -> Frame {
    Frame {
        header: h,
        messages,
        chunk,
    }
}

fn result(number: u16, seq: u64) -> Message {
    Message {
        number,
        kind: 1,
        values: vec![seq, 1, 0, 0],
    }
}

fn varint(out: &mut Vec<u8>, mut n: u64) {
    while n >= 128 {
        out.push((n & 127) as u8 | 128);
        n >>= 7;
    }
    out.push(n as u8);
}

/// A chunk of `count` items from `first` (ids rising by 1): 1 unit at 10, no level, vendor 0, flag 1.
fn chunk_bytes(first: u64, count: u64) -> Vec<u8> {
    let mut out = Vec::new();
    for i in 0..count {
        varint(&mut out, if i == 0 { first } else { 1 });
        for v in [1, 10, 1, 0, 0, 1] {
            varint(&mut out, v);
        }
    }
    out
}

#[test]
fn messages_last_64_in_arrival_order_across_the_wrap() {
    let mut s = TradeState::default();
    let numbers: Vec<u16> = (65530..=65535).chain(0..64).collect(); // 70 numbers
    for (i, &n) in numbers.iter().enumerate() {
        s.take(
            &frame(header(1, 0, 0, 0), vec![result(n, i as u64)], Chunk::None),
            i as f64,
        );
    }
    // the same number again is not added
    s.take(
        &frame(header(1, 0, 0, 0), vec![result(63, 999)], Chunk::None),
        100.0,
    );
    let kept: Vec<u16> = s.messages().iter().map(|m| m.number).collect();
    assert_eq!(kept.len(), 64);
    assert_eq!(kept.first(), Some(&0), "the six before the wrap went first");
    assert_eq!(kept.last(), Some(&63));
    assert_eq!(
        s.messages().last().unwrap().values[0],
        69,
        "the repeat was not added"
    );
}

#[test]
fn a_new_session_drops_the_messages_and_the_partial_scan() {
    let mut s = TradeState::default();
    let bytes = chunk_bytes(10, 3);
    s.take(
        &frame(
            header(1, 77, 1, 2),
            vec![result(1, 1)],
            Chunk::Good { index: 0, bytes },
        ),
        1.0,
    );
    assert_eq!(s.messages().len(), 1);
    assert!(s.json(2.0)["scan"]["have"].as_array().unwrap().len() == 1);
    s.take(&frame(header(2, 77, 1, 2), vec![], Chunk::None), 3.0);
    assert!(s.messages().is_empty());
    assert!(s.json(4.0)["scan"]["have"].as_array().unwrap().is_empty());
}

#[test]
fn two_chunks_make_a_scan_in_index_order_and_the_carousel_keeps_its_time() {
    let mut s = TradeState::default();
    let h = header(1, 77, 1, 2);
    s.take(
        &frame(
            h.clone(),
            vec![],
            Chunk::Good {
                index: 1,
                bytes: chunk_bytes(500, 2),
            },
        ),
        1.0,
    );
    assert!(s.scan().is_none(), "a partial scan is never served");
    s.take(
        &frame(
            h.clone(),
            vec![],
            Chunk::Good {
                index: 0,
                bytes: chunk_bytes(10, 3),
            },
        ),
        2.0,
    );
    let scan = s.scan().expect("complete");
    let ids: Vec<u64> = scan.items.iter().map(|i| i.id).collect();
    assert_eq!(
        ids,
        vec![10, 11, 12, 500, 501],
        "index order, ids right in each chunk"
    );
    assert_eq!((scan.scan_id, scan.cut, scan.at), (77, 1, 2.0));
    s.take(
        &frame(
            h,
            vec![],
            Chunk::Good {
                index: 0,
                bytes: chunk_bytes(10, 3),
            },
        ),
        9.0,
    );
    assert_eq!(
        s.scan().unwrap().at,
        2.0,
        "the carousel again leaves its time"
    );
}

#[test]
fn a_new_cut_drops_the_old_partial_scan_and_keeps_its_first_chunk() {
    let mut s = TradeState::default();
    s.take(
        &frame(
            header(1, 77, 1, 2),
            vec![],
            Chunk::Good {
                index: 0,
                bytes: chunk_bytes(10, 3),
            },
        ),
        1.0,
    );
    s.take(
        &frame(
            header(1, 77, 2, 2),
            vec![],
            Chunk::Good {
                index: 1,
                bytes: chunk_bytes(500, 2),
            },
        ),
        2.0,
    );
    let progress = s.json(3.0);
    assert_eq!(progress["scan"]["cut"], 2);
    assert_eq!(progress["scan"]["have"], serde_json::json!([1]));
    s.take(
        &frame(
            header(1, 77, 2, 2),
            vec![],
            Chunk::Good {
                index: 0,
                bytes: chunk_bytes(10, 3),
            },
        ),
        4.0,
    );
    assert_eq!(s.scan().unwrap().items.len(), 5);
}

#[test]
fn the_measured_scan_fits_the_budget_and_a_larger_one_is_dropped() {
    // the measured scan: 115 KB of chunks, 27 chunks of about 4.3 KB
    let mut s = TradeState::default();
    let per = 4_297 / 7; // items a chunk, 7 bytes an item
    for i in 0..27u16 {
        let bytes = chunk_bytes(1 + i as u64 * per as u64 * 2, per as u64);
        s.take(
            &frame(header(1, 5, 1, 27), vec![], Chunk::Good { index: i, bytes }),
            i as f64,
        );
    }
    assert_eq!(s.scan().map(|x| x.items.len()), Some(27 * per));
    // over 1 MiB of chunks pending: dropped
    let mut s = TradeState::default();
    let big = chunk_bytes(1, 9_000); // 63 KB
    for i in 0..18u16 {
        s.take(
            &frame(
                header(1, 6, 1, 40),
                vec![],
                Chunk::Good {
                    index: i,
                    bytes: big.clone(),
                },
            ),
            i as f64,
        );
    }
    assert!(
        s.json(30.0)["scan"]["have"].as_array().unwrap().len() < 18,
        "dropped past 1 MiB"
    );
    assert!(s.scan().is_none());
}

#[test]
fn a_chunk_that_does_not_parse_is_dropped() {
    let mut s = TradeState::default();
    s.take(
        &frame(
            header(1, 8, 1, 1),
            vec![],
            Chunk::Good {
                index: 0,
                bytes: vec![0x80],
            },
        ),
        1.0,
    );
    assert!(s.scan().is_none());
    assert!(s.json(2.0)["scan"]["have"].as_array().unwrap().is_empty());
}

#[test]
fn the_state_names_its_fields() {
    let mut s = TradeState::default();
    let mut h = header(1, 0, 0, 0);
    h.last_result = 2;
    h.flags = 1 | 2 | 128;
    s.take(&frame(h, vec![result(1, 7)], Chunk::None), 5.0);
    let j = s.json(5.25);
    assert_eq!(j["at"], 5.0);
    assert_eq!(j["age"], 0.25);
    assert_eq!(j["header"]["last result"], "over");
    assert_eq!(
        j["header"]["flags"],
        serde_json::json!(["trader mode", "auction house open", "tail"])
    );
    assert_eq!(j["header"]["money"], 1000);
    assert_eq!(j["messages"][0]["kind"], "result");
    assert_eq!(j["messages"][0]["seq"], 7);
    assert_eq!(j["messages"][0]["result"], "ok");
}

fn keys(v: &Value) -> Vec<String> {
    let mut k: Vec<String> = v.as_object().unwrap().keys().cloned().collect();
    k.sort();
    k
}

#[test]
fn the_json_shapes_are_fixed() {
    let mut s = TradeState::default();
    let h = header(1, 77, 1, 1);
    s.take(
        &frame(
            h,
            vec![result(1, 7)],
            Chunk::Good {
                index: 0,
                bytes: chunk_bytes(10, 1),
            },
        ),
        1.0,
    );
    let j = s.json(1.5);
    assert_eq!(
        keys(&j),
        ["age", "at", "complete", "header", "messages", "scan"]
    );
    assert_eq!(
        keys(&j["header"]),
        [
            "bag slots",
            "chunks",
            "cut",
            "flags",
            "format",
            "last result",
            "last seq",
            "lines",
            "mail seq",
            "money",
            "per line",
            "request",
            "request age",
            "scan id",
            "seq",
            "session",
            "side"
        ]
    );
    assert_eq!(keys(&j["scan"]), ["chunks", "cut", "have", "scan id"]);
    assert_eq!(keys(&j["complete"]), ["at", "cut", "items", "scan id"]);
    assert_eq!(
        keys(&j["messages"][0]),
        ["kind", "number", "result", "seq", "total", "units"]
    );
    let scan = hellolink::trade_state::scan_json(&s.scan().unwrap());
    assert_eq!(keys(&scan), ["at", "cut", "items", "scan id"]);
    assert_eq!(
        keys(&scan["items"][0]),
        [
            "at lowest",
            "commodity",
            "id",
            "levels",
            "lowest",
            "units",
            "vendor"
        ]
    );
}

#[test]
fn a_new_scan_in_the_header_alone_drops_the_partial_scan() {
    let mut s = TradeState::default();
    s.take(
        &frame(
            header(1, 77, 1, 2),
            vec![],
            Chunk::Good {
                index: 0,
                bytes: chunk_bytes(10, 3),
            },
        ),
        1.0,
    );
    // the next header names cut 2, with no chunk
    s.take(&frame(header(1, 77, 2, 2), vec![], Chunk::None), 2.0);
    let j = s.json(3.0);
    assert_eq!(j["scan"]["cut"], 2);
    assert_eq!(j["scan"]["have"], serde_json::json!([]));
}

#[test]
fn a_new_session_builds_a_scan_of_the_same_id_and_cut_again() {
    let mut s = TradeState::default();
    let chunk = || Chunk::Good {
        index: 0,
        bytes: chunk_bytes(10, 3),
    };
    s.take(&frame(header(1, 77, 1, 1), vec![], chunk()), 1.0);
    assert_eq!(s.scan().unwrap().at, 1.0);
    // a reload: a new session sends the saved scan again from cut 1
    s.take(&frame(header(2, 77, 1, 1), vec![], chunk()), 5.0);
    assert_eq!(s.scan().unwrap().at, 5.0, "the new session's scan");
}

#[test]
fn a_scan_dropped_past_the_budget_is_not_built_again() {
    let mut s = TradeState::default();
    let big = chunk_bytes(1, 9_000); // 63 KB
    for round in 0..2 {
        for i in 0..20u16 {
            s.take(
                &frame(
                    header(1, 6, 1, 20),
                    vec![],
                    Chunk::Good {
                        index: i,
                        bytes: big.clone(),
                    },
                ),
                (round * 20 + i) as f64,
            );
        }
    }
    assert_eq!(s.dropped, 1, "dropped once, not rebuilt by the carousel");
    assert!(s.scan().is_none());
}

#[test]
fn the_scan_s_progress_while_a_chunk_is_pending() {
    // review of #437, round 2: the progress object pinned while the scan is not complete
    let mut s = TradeState::default();
    s.take(
        &frame(
            header(1, 78, 1, 2),
            vec![],
            Chunk::Good {
                index: 1,
                bytes: chunk_bytes(10, 1),
            },
        ),
        1.0,
    );
    assert_eq!(
        s.json(1.0)["scan"],
        serde_json::json!({"scan id": 78, "cut": 1, "chunks": 2, "have": [1]})
    );
    assert!(s.scan().is_none(), "a partial scan is never served");
}
