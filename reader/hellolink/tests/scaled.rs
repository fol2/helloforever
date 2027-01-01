//! A row of 1-pixel squares in a capture that the window server scaled up (docs/STRIP.md,
//! section 1): on 11 Dec 2026 the mini's game drew at 3840 x 2160 in a window whose backing is
//! 5120 x 2880 (a 4K display set to look like 2560 x 1440). macOS scales the game's pixels up by
//! 4/3 with a bilinear filter, measured on that capture: the finder's first four pixels came back
//! as ff0200 60a000 039f60 2020ff. The reader undoes the filter along the row and reads the
//! squares of 1 pixel; nothing in the game or the display changes.
#![expect(
    clippy::unwrap_used,
    clippy::cast_possible_truncation,
    clippy::cast_sign_loss,
    clippy::cast_precision_loss,
    reason = "a test program: a failed unwrap in a helper is the test's failure, and each cast makes a small test value"
)]

use hellolink::bitmap::Bitmap;
use hellolink::strip1::read_row;
use serde_json::Value;

fn vector() -> Value {
    let top = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    serde_json::from_str(&std::fs::read_to_string(top.join("tests/vectors/ramp3.json")).unwrap())
        .unwrap()
}

fn hex(s: &str) -> Vec<u8> {
    (0..s.len())
        .step_by(2)
        .map(|i| u8::from_str_radix(&s[i..i + 2], 16).unwrap())
        .collect()
}

fn colour(v: &Value) -> [u8; 3] {
    serde_json::from_value(v.clone()).unwrap()
}

/// The squares of ramp3.json's first case (6 bits, the ramp, 1 lane), 1 pixel each, as the
/// game draws them from its top-left corner, then black.
fn squares(case: &Value) -> Vec<[u8; 3]> {
    const BASE64: &str = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let digit = |d: &Value| {
        let d = d.as_u64().unwrap();
        [d >> 2 & 1, d >> 1 & 1, d & 1].map(|b| 255 * b as u8)
    };
    let paint: Vec<Vec<u8>> = serde_json::from_value(case["paint"].clone()).unwrap();
    let mut row: Vec<[u8; 3]> = case["head"].as_array().unwrap().iter().map(digit).collect();
    row.extend(case["ramp"].as_array().unwrap().iter().map(colour));
    row.extend(case["more"].as_array().unwrap().iter().map(digit));
    for c in case["codes"].as_str().unwrap().chars() {
        let n = BASE64.find(c).unwrap();
        let l = [n >> 4, n >> 2 & 3, n & 3];
        row.push([0, 1, 2].map(|k| paint[k][l[k]]));
    }
    row.extend([[0, 0, 0]; 4]);
    row
}

/// The game's picture: the row on line 0 from x 0 (the strip's place by default), the game
/// under and after it.
fn game(v: &Value, row: &[[u8; 3]], width: usize, height: usize) -> Vec<[u8; 3]> {
    let around: Vec<[u8; 3]> = v["around"].as_array().unwrap().iter().map(colour).collect();
    let mut out = Vec::with_capacity(width * height);
    for y in 0..height {
        for x in 0..width {
            out.push(match row.get(x) {
                Some(&c) if y == 0 => c,
                _ => around[(x + 5 * y) % around.len()],
            });
        }
    }
    out
}

/// The window server's scaling as measured: bilinear, pixel centres, edges clamped.
fn scale(src: &[[u8; 3]], w: usize, h: usize, ratio: f64) -> Bitmap {
    let (sw, sh) = ((w as f64 * ratio) as usize, (h as f64 * ratio) as usize);
    let at = |x: i64, y: i64| {
        src[y.clamp(0, h as i64 - 1) as usize * w + x.clamp(0, w as i64 - 1) as usize]
    };
    let mut raw = Vec::with_capacity(sw * sh * 4);
    for j in 0..sh {
        let v = (j as f64 + 0.5) / ratio - 0.5;
        let (y, fy) = (v.floor() as i64, v - v.floor());
        for i in 0..sw {
            let u = (i as f64 + 0.5) / ratio - 0.5;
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

#[test]
fn the_scaling_model_gives_the_pixels_measured_on_the_mini() {
    // the finder, 4 2 1 7 0 6 3 5, 1 pixel a square
    let finder: Vec<[u8; 3]> = [4u8, 2, 1, 7, 0, 6, 3, 5]
        .iter()
        .map(|d| [d >> 2 & 1, d >> 1 & 1, d & 1].map(|b| 255 * b))
        .collect();
    let bmp = scale(&finder, 8, 1, 4.0 / 3.0);
    let measured: [[u8; 3]; 4] = [
        [0xff, 0x02, 0x00],
        [0x60, 0xa0, 0x00],
        [0x03, 0x9f, 0x60],
        [0x20, 0x20, 0xff],
    ];
    for (x, m) in measured.iter().enumerate() {
        let got = bmp.rgb(x as f64, 0.0).unwrap();
        assert!(
            (0..3).all(|k| (i32::from(got[k]) - i32::from(m[k])).abs() <= 3),
            "pixel {x}: model {got:?}, measured {m:?}"
        );
    }
}

#[test]
fn a_row_of_1_pixel_squares_scaled_up_reads_as_written() {
    let v = vector();
    let case = &v["cases"][0];
    let row = squares(case);
    // the game on past the row: room for the longest chunk after the frame (a frame read with no
    // chunk near the picture's edge may have lost one there, and is refused)
    let (w, h) = (row.len() + 400, 6);
    let src = game(&v, &row, w, h);
    // 4/3 as on the mini, 1.75 as on the Studio (1 Jan 2027), the MacBook Pro's 4112 / 3456, and others. At 1.25, 1.5
    // and 1.75 the finder's edges blend into a digit of their own (red and green into yellow).
    for ratio in [
        4.0 / 3.0,
        1.2,
        1.75,
        1.5,
        1.25,
        4112.0 / 3456.0,
        1.11,
        1.137,
        1.416,
        1.617,
        1.871,
        1.99,
    ] {
        let bmp = scale(&src, w, h, ratio);
        let read = read_row(&bmp, None);
        assert!(
            read.as_ref().is_some_and(|r| r.frame.is_some()),
            "at {ratio}: a row with a frame ({:?})",
            read.as_ref().map(|r| &r.why)
        );
        let read = read.unwrap();
        assert_eq!(
            read.raw.as_deref(),
            Some(&hex(case["frame"].as_str().unwrap())[..]),
            "at {ratio}: the frame's bytes"
        );
        assert_eq!((read.format, read.session), (3, Some(4711)), "at {ratio}");
        // the row's place and side are the capture's pixels, for the band and the next read
        let (x0, top, side) = read.grid.unwrap();
        assert!((side - ratio).abs() < 0.01, "at {ratio}: the side {side}");
        if ratio == 1.75 {
            assert!(
                (side - ratio).abs() < 1e-9,
                "a near fraction is exact: {side}"
            ); // the trade area is placed by it
        }
        assert!(
            x0.abs() < 1.0 && top == 0,
            "at {ratio}: the place {x0}, {top}"
        );
        // the grid given back as the hint reads the same row
        assert_eq!(
            read_row(&bmp, read.grid).as_ref(),
            Some(&read),
            "at {ratio}: by the hint"
        );
    }
}

#[test]
fn a_ratio_the_finder_cannot_tell_keeps_every_chunk() {
    // review of #706: the finder's six squares give the ratio to about a sixth, and a ratio a
    // little off still passes the fixed part's check but drops the chunk. The game's width is a
    // whole number, so a display's ratio need not be a small fraction: 5120 / 3842. The first case's
    // frame with a chunk added, so that the frame runs on past its fixed part.
    use hellolink_format::three::{Chunk, pack, unpack};
    const BASE64: &[u8] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let v = vector();
    let plain = hex(v["cases"][0]["frame"].as_str().unwrap());
    let (f, _) = unpack(&plain).unwrap();
    let data: Vec<u8> = (0..128u8).map(|i| i.wrapping_mul(37)).collect();
    let chunk = Chunk {
        oid: 6,
        version: 43329,
        index: 0,
        count: 1,
        data: &data,
    };
    let sections: Vec<(u8, &[u8])> = f.sections().collect();
    let frame = pack(f.session, f.dwell, f.seq, &sections, Some(&chunk)).unwrap();
    // a frame's squares: 6 bits each, first bit first, as the case's codes
    let row_of = |frame: &[u8]| {
        let bits: Vec<u8> = frame
            .iter()
            .flat_map(|b| (0..8).rev().map(move |i| b >> i & 1))
            .collect();
        let codes: String = bits
            .chunks(6)
            .map(|g| {
                let n = (0..6).fold(0, |n, i| n << 1 | g.get(i).copied().unwrap_or(0));
                char::from(BASE64[usize::from(n)])
            })
            .collect();
        let mut case = v["cases"][0].clone();
        case["codes"] = Value::String(codes);
        squares(&case)
    };
    let row = row_of(&frame);
    // a row longer than any in play (about 910 squares before the chunk, at 3 bits): two sections that no reader knows
    // make the fixed part about 940 squares, then the longest chunk
    let (fill, most) = ([0x6bu8; 255], [0xa7u8; 255]);
    let mut more = sections.clone();
    more.extend([(200, &fill[..]), (201, &fill[..])]);
    let most = Chunk {
        data: &most,
        ..chunk
    };
    let long = pack(f.session, f.dwell, f.seq, &more, Some(&most)).unwrap();
    let long_row = row_of(&long);
    // 5120 / 3843: the redesign's review saw the 4/3 trial read a chunk's id as 0, "no chunk". Then the Studio's
    // display (1 Jan 2027), the MacBook Pro's earlier one, and widths whose ratio is no small fraction
    for (backing, game_width) in [
        (5120usize, 3842usize),
        (5120, 3843),
        (5120, 3840),
        (6720, 3840),
        (6720, 3839),
        (6720, 3843),
        (6720, 4480),
        (6720, 4477),
        (4800, 3840),
        (4112, 3456),
        (5120, 4266),
        (6016, 3384),
        (7680, 3862),
        (4500, 4080),
    ] {
        let ratio = backing as f64 / game_width as f64;
        for (row, frame, data) in [(&row, &frame, &data[..]), (&long_row, &long, most.data)] {
            let src = game(&v, row, game_width, 6);
            let read = read_row(&scale(&src, game_width, 6, ratio), None);
            let read = read.unwrap_or_else(|| panic!("at {backing} / {game_width}: no row"));
            assert_eq!(
                (read.why.as_deref(), read.raw.as_deref()),
                (None, Some(&frame[..])),
                "at {backing} / {game_width}: the whole frame"
            );
            let got = read.frame.unwrap().chunk.unwrap();
            assert_eq!(
                (got.oid, got.version, &got.data[..]),
                (6, 43329, data),
                "at {backing} / {game_width}: the chunk"
            );
        }
    }
    // review of #706, rounds 2 and 3 (the redesign note): at 5120 / 4266 the true ratio fell
    // between the sharpening's steps, and the frame came back without its chunk. A scaled read
    // gives a frame only when it is whole; else the row is refused with its why, and the bytes
    // as read are kept. The same frame cut by the picture's right edge, inside its chunk, is
    // such a row at every ratio.
    // Review of the redesign, round 2: cut at 5120 / 3843, the 4/3 trial read the chunk's id as 0
    // and a sharper one a cut chunk; trials that disagree on a chunk, none checked, are refused.
    for (cut, ratio) in [
        (row.len() - 60, 4.0 / 3.0),
        (row.len() - 60, 5120.0 / 3843.0),
        (row.len() - 100, 5120.0 / 3843.0),
        (row.len() - 140, 5120.0 / 3843.0),
    ] {
        let read = read_row(&scale(&game(&v, &row, cut, 6), cut, 6, ratio), None).unwrap();
        assert_eq!(
            (read.frame.is_some(), read.why.as_deref()),
            (
                false,
                Some("a scaled row: the chunk was not read whole at any ratio tried")
            ),
            "a frame cut inside its chunk is refused ({cut} at {ratio})"
        );
        assert!(
            read.raw
                .as_deref()
                .is_some_and(|r| frame.starts_with(&r[..80])),
            "the bytes as read are kept for the record"
        );
    }
    // review of the redesign: a hint from a whole read, then a capture whose chunk is damaged.
    // Read by the hint, the row gives no frame without its chunk.
    let at = |row: &[[u8; 3]]| scale(&game(&v, row, 3840, 6), 3840, 6, 4.0 / 3.0);
    let hint = read_row(&at(&row), None).unwrap().grid;
    let mut damaged = frame.clone();
    let last = damaged.len() - 5;
    damaged[last] ^= 0x5a;
    let read = read_row(&at(&row_of(&damaged)), hint).unwrap();
    assert!(
        read.frame.as_ref().is_none_or(|f| f.chunk.is_some()),
        "by the hint, a frame without its chunk ({:?})",
        read.why
    );
}
