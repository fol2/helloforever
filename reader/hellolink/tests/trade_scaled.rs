//! The trade area in a scaled capture: a 4K display set to look like 2560 x 1440, where the game
//! draws 3840 pixels in a window of 5120 and the window server scales the picture up 4/3 both
//! ways with a bilinear filter (docs/STRIP.md, section 1, step 3; the mini, 13 Dec 2026: the
//! row read, the trade area never did). The area's squares are 1 game pixel, as the row's.
#![expect(
    clippy::unwrap_used,
    clippy::cast_possible_truncation,
    clippy::cast_sign_loss,
    reason = "a test program: a failed unwrap in a helper is the test's failure, and each cast makes a small test value, never below 0"
)]

use hellolink::bitmap::Bitmap;
use hellolink::follow::trade_band;
use hellolink::trade_area;
use hellolink_format::trade;
use serde_json::Value;

fn hex(s: &str) -> Vec<u8> {
    (0..s.len())
        .step_by(2)
        .map(|i| u8::from_str_radix(&s[i..i + 2], 16).unwrap())
        .collect()
}

fn vector(name: &str) -> Value {
    let path = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../tests/vectors/trade")
        .join(format!("{name}.json"));
    serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap()
}

/// A vector's frame with its geometry made `side`, `lines` and `per` squares a line, its check
/// made again.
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

/// The colour of a square as the encoder draws it: the finder and the depth digit are 3-bit
/// digits; then at 9 bits the code's levels from the floor 0.29, at 6 bits the palette (k / 3).
fn colour(k: usize, code: u32, bits: u32) -> [u8; 3] {
    if k < 9 {
        let on = |b: u32| if code >> b & 1 == 1 { 255 } else { 0 };
        return [on(2), on(1), on(0)];
    }
    if bits == 9 {
        let level = |l: u32| ((0.29 + f64::from(l) * 0.71 / 7.0) * 255.0).round() as u8;
        [level(code >> 6), level(code >> 3 & 7), level(code & 7)]
    } else {
        let level = |l: u32| ((f64::from(l) / 3.0) * 255.0).round() as u8;
        [level(code >> 4), level(code >> 2 & 3), level(code & 3)]
    }
}

/// The game's picture, `width` x `height`, 1 pixel a square: the area from (0, `top`), black
/// after its last square to the end of its last line, the game's scene around it.
fn game(codes: &[u32], bits: u32, width: usize, height: usize, top: usize) -> Vec<[u8; 3]> {
    let scene = [
        [40, 90, 30],
        [200, 180, 150],
        [10, 10, 60],
        [120, 60, 20],
        [230, 230, 240],
    ];
    let lines = codes.len().div_ceil(width);
    let mut out = Vec::with_capacity(width * height);
    for y in 0..height {
        for x in 0..width {
            out.push(if y >= top && y < top + lines {
                let k = (y - top) * width + x;
                codes.get(k).map_or([0, 0, 0], |&c| colour(k, c, bits))
            } else {
                scene[(x + 3 * y) % scene.len()]
            });
        }
    }
    out
}

/// The window server's scaling as measured on the mini: bilinear, pixel centres, edges clamped
/// (tests/scaled.rs, both ways).
fn scale(src: &[[u8; 3]], w: usize, h: usize, sw: usize, sh: usize) -> Bitmap {
    let (rx, ry) = (sw as f64 / w as f64, sh as f64 / h as f64);
    let at = |x: i64, y: i64| {
        src[y.clamp(0, h as i64 - 1) as usize * w + x.clamp(0, w as i64 - 1) as usize]
    };
    let mut raw = Vec::with_capacity(sw * sh * 4);
    for j in 0..sh {
        let v = (j as f64 + 0.5) / ry - 0.5;
        let (y, fy) = (v.floor() as i64, v - v.floor());
        for i in 0..sw {
            let u = (i as f64 + 0.5) / rx - 0.5;
            let (x, fx) = (u.floor() as i64, u - u.floor());
            let c = [0, 1, 2].map(|k| {
                let p = |a: [u8; 3]| f64::from(a[k]);
                let top = p(at(x, y)) * (1.0 - fx) + p(at(x + 1, y)) * fx;
                let bottom = p(at(x, y + 1)) * (1.0 - fx) + p(at(x + 1, y + 1)) * fx;
                (top * (1.0 - fy) + bottom * fy).round() as u8
            });
            raw.extend([c[2], c[1], c[0], 255]);
        }
    }
    Bitmap::from_bgra(sw, sh, &raw).unwrap()
}

/// A vector's frame made for a game `gw` pixels wide (1-pixel squares), drawn at y 8 under a row
/// at y 0, and the window server's capture of it, `cw` x `ch` pixels.
fn captured(name: &str, gw: usize, gh: usize, cw: usize, ch: usize) -> (Bitmap, trade::Frame) {
    let (made, bits) = made(name, gw);
    let frame = trade::decode(&made).unwrap();
    (drawn(&made, bits, gw, gh, cw, ch), frame)
}

/// A vector's frame bytes made for a game `gw` pixels wide, and its bits a square.
fn made(name: &str, gw: usize) -> (Vec<u8>, u32) {
    let v = vector(name);
    let bits = v["bits"].as_u64().unwrap() as u32;
    let bytes = hex(v["frame"].as_str().unwrap());
    let squares = trade::squares(&bytes, bits).unwrap().len();
    (
        regeom(&bytes, 1, squares.div_ceil(gw) as u8, gw as u16),
        bits,
    )
}

/// The window server's capture of frame `bytes` drawn at y 8 of a game `gw` x `gh`.
fn drawn(bytes: &[u8], bits: u32, gw: usize, gh: usize, cw: usize, ch: usize) -> Bitmap {
    let codes = trade::squares(bytes, bits).unwrap();
    scale(&game(&codes, bits, gw, gh, 8), gw, gh, cw, ch)
}

/// The window's top-left edge at the capture's.
const AT_EDGE: (f64, f64) = (0.0, 0.0);

#[test]
fn a_trade_area_of_1_pixel_squares_scaled_up_4_3_reads_as_written() {
    // a 600-pixel game in an 800-pixel window: the ratio of 3840 in 5120
    for name in ["result", "big_numbers", "empty_6bits", "mail_taken"] {
        let (bmp, frame) = captured(name, 600, 15, 800, 20);
        // the row's top is the capture's 0, its side the ratio the row's read measured
        assert_eq!(
            trade_area::read_scaled(&bmp, AT_EDGE, 0.0, 800.0 / 600.0, 800),
            Ok(Some(frame)),
            "{name}"
        );
    }
    // a narrower game: the area takes more than one line, and the filter mixes its lines
    let (bmp, frame) = captured("over_reserve", 180, 18, 240, 24);
    assert!(frame.header.lines > 1, "the case needs more than one line");
    assert_eq!(
        trade_area::read_scaled(&bmp, AT_EDGE, 0.0, 240.0 / 180.0, 240),
        Ok(Some(frame))
    );
}

#[test]
fn a_ratio_a_little_off_still_reads_in_the_mini_s_window() {
    // the mini's sizes, 3840 game pixels in 5120: a ratio 0.00033 under or 0.00047 over 4/3
    // gives 3841 or 3839 game pixels when rounded; the widths either side are tried too
    let (bmp, frame) = captured("result", 3840, 15, 5120, 20);
    for ratio in [4.0 / 3.0, 1.3330, 1.3338] {
        assert_eq!(
            trade_area::read_scaled(&bmp, AT_EDGE, 0.0, ratio, 5120),
            Ok(Some(frame.clone())),
            "{ratio}"
        );
    }
}

#[test]
fn no_area_under_a_scaled_row_is_no_area() {
    let scene = game(&[], 9, 600, 15, 8);
    let bmp = scale(&scene, 600, 15, 800, 20);
    assert_eq!(
        trade_area::read_scaled(&bmp, AT_EDGE, 0.0, 800.0 / 600.0, 800),
        Ok(None)
    );
}

#[test]
fn an_area_with_its_marker_whose_frame_fails_is_refused() {
    // the marker and the header read, a byte of the frame's body changed: the check fails
    let (mut bytes, bits) = made("result", 600);
    bytes[12] ^= 0x5a;
    let bmp = drawn(&bytes, bits, 600, 15, 800, 20);
    assert!(
        trade_area::read_scaled(&bmp, AT_EDGE, 0.0, 800.0 / 600.0, 800).is_err(),
        "a damaged frame is an error, not no area"
    );
    // a capture cut above the area's line: the marker is not there whole, so no area
    let (bmp, _) = captured("result", 600, 15, 800, 20);
    let cut = bmp.top(11);
    assert_eq!(
        trade_area::read_scaled(&cut, AT_EDGE, 0.0, 800.0 / 600.0, 800),
        Ok(None)
    );
}

#[test]
fn a_capture_that_does_not_start_at_the_window_s_edge_is_not_read_scaled() {
    // the undo has no phase: a capture whose left or top edge is inside the window gives no
    // area, and the band grows it to the window's edge (follow)
    let (bmp, _) = captured("result", 600, 15, 800, 20);
    for origin in [(-2.0, 0.0), (0.0, -2.0)] {
        assert_eq!(
            trade_area::read_scaled(&bmp, origin, 0.0, 800.0 / 600.0, 800),
            Ok(None),
            "{origin:?}"
        );
    }
}

#[test]
fn the_band_of_a_scaled_window_holds_the_scaled_area() {
    let w = -1; // the game's window
    // the mini on 13 Dec 2026: 5120 pixels of window, 1-pixel squares scaled 4/3: 3840 a line,
    // 2 lines; the row's top + (8 + 2) game pixels is 13.3 capture pixels, and one more line for
    // the filter's share of the last
    assert_eq!(
        trade_band([w, 0, 0, 5120, 6], 5120, 0, 4.0 / 3.0),
        [w, 0, 0, 5120, 16]
    );
    // squares of whole pixels: the band as before
    assert_eq!(
        trade_band([w, 0, 0, 2560, 6], 2560, 0, 1.0),
        [w, 0, 0, 2560, 10]
    );
    assert_eq!(
        trade_band([w, 0, 0, 3456, 6], 3456, 0, 2.0),
        [w, 0, 0, 3456, 14]
    );
}
