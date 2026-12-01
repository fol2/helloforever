//! The trade area in a capture (docs/specs/414-strip.md, section 8; docs/plans/414-T2.md,
//! steps 1 to 3): the presence marker, the references of the same capture, the squares, then
//! the frame decoder of `hellolink_format::trade`.

use crate::bitmap::Bitmap;
use hellolink_format::trade::{self, FINDER, Frame};

/// The encoder's largest area, in squares (section 8, "Squares").
pub const MAX_SQUARES: usize = 4000;

/// A 3-bit digit: each channel on above half (docs/STRIP.md, section 1).
fn digit(c: [u8; 3]) -> u32 {
    (c[0] > 127) as u32 * 4 + (c[1] > 127) as u32 * 2 + (c[2] > 127) as u32
}

/// How a square's colour is named: by the 9-bit ramp, channel by channel, or by the 64 colours.
enum Names {
    /// For each channel, the value of each of its 8 levels in this capture.
    Ramp([[i32; 8]; 3]),
    Palette(Vec<[u8; 3]>),
}

impl Names {
    /// From the references at 9 bits (code 0, then levels 1 to 7 of red, green, blue), or None
    /// when a channel does not rise from one level to the next.
    fn ramp(refs: &[[u8; 3]]) -> Option<Names> {
        let mut levels = [[0i32; 8]; 3];
        for (c, row) in levels.iter_mut().enumerate() {
            row[0] = refs[0][c] as i32;
            for l in 1..8 {
                row[l] = refs[c * 7 + l][c] as i32;
                if row[l] <= row[l - 1] {
                    return None;
                }
            }
        }
        Some(Names::Ramp(levels))
    }

    /// A square's code: at 9 bits each channel's nearest level (the lower of two as near), as
    /// `(red × 8 + green) × 8 + blue`; at 6 bits the nearest palette colour's index.
    fn code(&self, c: [u8; 3]) -> u32 {
        match self {
            Names::Ramp(levels) => (0..3).fold(0, |code, ch| {
                let v = c[ch] as i32;
                let level = (0..8).min_by_key(|&l| (v - levels[ch][l]).abs()).unwrap() as u32;
                code << 3 | level
            }),
            Names::Palette(colours) => {
                let distance = |p: &[u8; 3]| -> i32 {
                    (0..3).map(|k| (c[k] as i32 - p[k] as i32).pow(2)).sum()
                };
                (0..colours.len())
                    .min_by_key(|&i| distance(&colours[i]))
                    .unwrap() as u32
            }
        }
    }
}

/// Squares to bytes ("Bytes from squares", docs/STRIP.md, section 2): `bits` a square, most
/// significant first; the fill bits of the last square are left out.
fn bytes_of(codes: &[u32], bits: u32) -> Vec<u8> {
    let (mut out, mut acc, mut have) = (
        Vec::with_capacity(codes.len() * bits as usize / 8),
        0u64,
        0u32,
    );
    for &code in codes {
        acc = acc << bits | code as u64;
        have += bits;
        while have >= 8 {
            out.push((acc >> (have - 8)) as u8);
            have -= 8;
            acc &= (1 << have) - 1;
        }
    }
    out
}

/// The trade area whose first square is at (`left`, `top`) in the capture, in squares of `side`
/// pixels, the window `width` pixels wide (lines start at the window's left edge). Ok(None): no
/// presence marker, nothing more is read. Err: the marker is there but the frame does not fit
/// the capture, or the decoder refuses it. Ok(Some): the frame.
pub fn read(
    bmp: &Bitmap,
    left: f64,
    top: f64,
    side: f64,
    width: usize,
) -> Result<Option<Frame>, String> {
    if side < 1.0 {
        return Ok(None);
    }
    let per = (width as f64 / side).floor() as usize;
    if per < 9 {
        return Ok(None); // not even the finder and the depth square fit a line
    }
    let at = |k: usize| {
        bmp.rgb(
            left + (k % per) as f64 * side + side / 2.0,
            top + (k / per) as f64 * side + side / 2.0,
        )
    };
    for (k, &d) in FINDER.iter().enumerate() {
        match at(k) {
            Some(c) if digit(c) == d => {}
            _ => return Ok(None),
        }
    }
    let bits = match at(8).map(digit) {
        Some(7) => 9,
        Some(5) => 6,
        _ => return Ok(None),
    };
    let first = trade::first_data_square(bits).expect("9 or 6 bits");
    let mut refs = Vec::with_capacity(first - 9);
    for k in 9..first {
        match at(k) {
            Some(c) => refs.push(c),
            None => return Ok(None),
        }
    }
    let names = if bits == 9 {
        match Names::ramp(&refs) {
            Some(n) => n,
            None => return Ok(None), // a ramp that does not rise: not the marker
        }
    } else {
        Names::Palette(refs)
    };
    let name = |k: usize| at(k).map(|c| names.code(c));
    // The geometry from the header's first 9 bytes, before the rest is read.
    let head_squares = (9 * 8usize).div_ceil(bits as usize);
    if per < first + head_squares {
        return Err(format!(
            "{per} squares a line: the {bits}-bit header needs {} on the first line",
            first + head_squares
        ));
    }
    let head: Option<Vec<u32>> = (first..first + head_squares).map(name).collect();
    let head = head.ok_or("the area's header runs off the capture")?;
    let (g_side, lines, g_per) = trade::geometry(&bytes_of(&head, bits))
        .ok_or("the area's header is not a trade frame's")?;
    if g_side as f64 != side {
        return Err(format!("the area's side is {g_side}, the row's {side}"));
    }
    if g_per as usize != per {
        return Err(format!(
            "the area has {g_per} squares a line, the window {per}"
        ));
    }
    let lines = lines as usize;
    if lines > MAX_SQUARES.div_ceil(per) {
        return Err(format!(
            "{lines} lines of {per}: over {MAX_SQUARES} squares"
        ));
    }
    if left < 0.0
        || top < 0.0
        || top + (lines as f64) * side > bmp.height as f64
        || left + per as f64 * side > bmp.width as f64
    {
        return Err("the area runs off the capture".into());
    }
    // the decoder reads at most the encoder's largest area, not the rest of the last line
    let codes: Option<Vec<u32>> = (first..(lines * per).min(MAX_SQUARES)).map(name).collect();
    let codes = codes.ok_or("the area runs off the capture")?;
    trade::decode(&bytes_of(&codes, bits)).map(Some)
}
