//! The trade area in a capture (docs/specs/414-strip.md, section 8; docs/plans/414-T2.md,
//! steps 1 to 3): the presence marker, the references of the same capture, the squares, then
//! the frame decoder of `hellolink_format::trade`.

use crate::bitmap::Bitmap;
use hellolink_format::trade::{self, FINDER, Frame};

/// The encoder's largest area, in squares (section 8, "Squares").
pub const MAX_SQUARES: usize = 4000;

/// A 3-bit digit: each channel on above half (docs/STRIP.md, section 1).
fn digit(c: [u8; 3]) -> u32 {
    u32::from(c[0] > 127) * 4 + u32::from(c[1] > 127) * 2 + u32::from(c[2] > 127)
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
            row[0] = i32::from(refs[0][c]);
            for l in 1..8 {
                row[l] = i32::from(refs[c * 7 + l][c]);
                if row[l] <= row[l - 1] {
                    return None;
                }
            }
        }
        Some(Names::Ramp(levels))
    }

    /// From the 64 drawn colours at 6 bits (index (red × 4 + green) × 4 + blue), or None when in
    /// a channel the squares of one level are not all above those of the level below.
    fn palette(refs: Vec<[u8; 3]>) -> Option<Names> {
        for c in 0..3 {
            let level = |i: usize| [i / 16, i / 4 % 4, i % 4][c];
            let (mut low, mut high) = ([u8::MAX; 4], [0u8; 4]);
            for (i, colour) in refs.iter().enumerate() {
                low[level(i)] = low[level(i)].min(colour[c]);
                high[level(i)] = high[level(i)].max(colour[c]);
            }
            if (1..4).any(|l| high[l - 1] >= low[l]) {
                return None;
            }
        }
        Some(Names::Palette(refs))
    }

    /// A square's code: at 9 bits each channel's nearest level (the lower of two as near), as
    /// `(red × 8 + green) × 8 + blue`; at 6 bits the nearest palette colour's index.
    fn code(&self, c: [u8; 3]) -> u32 {
        match self {
            // min_by_key gives the first of equal minimums; each range or list below has items,
            // so the fall-back 0 is never taken
            Names::Ramp(levels) => (0..3).fold(0, |code, ch| {
                let v = i32::from(c[ch]);
                let level = (0..8u32)
                    .zip(levels[ch])
                    .min_by_key(|&(_, at)| (v - at).abs())
                    .map_or(0, |(l, _)| l);
                code << 3 | level
            }),
            Names::Palette(colours) => {
                let distance = |p: &[u8; 3]| -> i32 {
                    (0..3)
                        .map(|k| (i32::from(c[k]) - i32::from(p[k])).pow(2))
                        .sum()
                };
                (0u32..)
                    .zip(colours)
                    .min_by_key(|&(_, p)| distance(p))
                    .map_or(0, |(i, _)| i)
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
        acc = acc << bits | u64::from(code);
        have += bits;
        while have >= 8 {
            // the low byte, as the cast gave it
            out.push((acc >> (have - 8)).to_le_bytes()[0]);
            have -= 8;
            acc &= (1 << have) - 1;
        }
    }
    out
}

/// The presence marker (section 5) from the squares `at` gives: the finder, the depth square (7: 9
/// bits, 5: 6 bits), and references that rise in each channel. None: no marker.
fn marker(at: &dyn Fn(usize) -> Option<[u8; 3]>) -> Option<(u32, Names)> {
    if (0..8).any(|k| at(k).map(digit) != Some(FINDER[k])) {
        return None;
    }
    let bits = match at(8).map(digit)? {
        7 => 9,
        5 => 6,
        _ => return None,
    };
    let first = trade::first_data_square(bits)?; // 9 or 6 bits: always Some
    let refs: Vec<[u8; 3]> = (9..first).map(at).collect::<Option<_>>()?;
    let names = match bits {
        9 => Names::ramp(&refs)?,
        _ => Names::palette(refs)?,
    };
    Some((bits, names))
}

/// Whether a finder whose first square is at (`left`, `top`), squares of `side` pixels, is the
/// trade area's, not HelloLink's row (docs/plans/414-T2.md, step 5): its presence marker, with
/// the squares read along the capture's line.
pub fn signature(bmp: &Bitmap, left: f64, top: f64, side: f64) -> bool {
    let side = side.round();
    if side < 1.0 {
        return false;
    }
    let at = |k: usize| bmp.rgb(left + (k as f64 + 0.5) * side, top + side / 2.0);
    marker(&at).is_some()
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
    #[expect(
        clippy::cast_possible_truncation,
        clippy::cast_sign_loss,
        reason = "a window's width in pixels over a side of at least 1 (checked above): a small count, not below 0"
    )]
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
    let Some((bits, names)) = marker(&at) else {
        return Ok(None);
    };
    // 9 or 6 bits (the marker's): always Some
    let first = trade::first_data_square(bits).ok_or("the area's marker has no bits")?;
    let name = |k: usize| at(k).map(|c| names.code(c));
    // the geometry from the header's first 9 bytes, before the rest is read; like every square,
    // they go on to the next line when the line ends
    let head_squares = (9 * 8usize).div_ceil(bits as usize);
    let head: Option<Vec<u32>> = (first..first + head_squares).map(name).collect();
    let head = head.ok_or("the area's header runs off the capture")?;
    let (g_side, lines, g_per) = trade::geometry(&bytes_of(&head, bits))
        .ok_or("the area's header is not a trade frame's")?;
    if f64::from(g_side) != side {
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

/// The trade area of a capture that the window server scaled up: squares of 1 game pixel, as a
/// scaled row's (docs/STRIP.md, section 1, step 3), the picture `ratio` times larger both ways (a
/// 4K display set to look like 2560 x 1440: 3840 game pixels in a window of 5120). The capture
/// must start at the window's top-left edge, as the band does: `origin`, the window's top-left
/// in the capture, must be (0, 0), else Ok(None). `row_top` is the row's top in the capture,
/// `width` the window's width in its pixels. The game's width is the window's over `ratio`,
/// rounded, and the widths either side (the row's ratio can be off by more than a 5120-pixel
/// window allows); the picture is undone at each exact ratio and read as 1 pixel a square, 8
/// game pixels under the row (the line either side too, for the rounding of the row's top).
/// The presence marker is looked for first in the area's first squares alone; only a capture
/// that has it is undone whole (section 9: nothing more is spent without it). As `read`: Ok(None)
/// no area, Err a frame refused.
pub fn read_scaled(
    bmp: &Bitmap,
    origin: (f64, f64),
    row_top: f64,
    ratio: f64,
    width: usize,
) -> Result<Option<Frame>, String> {
    if origin != (0.0, 0.0) || !(1.0..=2.0).contains(&ratio) {
        return Ok(None);
    }
    #[expect(
        clippy::cast_possible_truncation,
        clippy::cast_sign_loss,
        clippy::cast_precision_loss,
        reason = "a window's width in pixels over a ratio of 1 to 2 (checked above): a small count, not below 0"
    )]
    let near = (width as f64 / ratio).round() as usize;
    let mut refused = None;
    for game_width in [near, near.saturating_sub(1), near + 1] {
        #[expect(
            clippy::cast_precision_loss,
            reason = "pixel counts of one window, far inside f64"
        )]
        let exact = width as f64 / game_width as f64;
        if game_width == 0 || !(1.0..=2.0).contains(&exact) {
            continue;
        }
        let top = (row_top / exact).round() + 8.0;
        #[expect(
            clippy::cast_possible_truncation,
            clippy::cast_sign_loss,
            clippy::cast_precision_loss,
            reason = "a few dozen squares at a ratio of 1 to 2: a small count, not below 0"
        )]
        let columns = ((MARKER_SQUARES + 4) as f64 * exact).ceil() as usize;
        let head = bmp.left(columns).unscaled_both(exact);
        let tops: Vec<f64> = [top, top - 1.0, top + 1.0]
            .into_iter()
            .filter(|&t| signature(&head, 0.0, t, 1.0))
            .collect();
        if tops.is_empty() {
            continue;
        }
        let small = bmp.unscaled_both(exact);
        for t in tops {
            match read(&small, 0.0, t, 1.0, game_width) {
                Ok(Some(frame)) => return Ok(Some(frame)),
                Ok(None) => {}
                Err(e) => {
                    refused.get_or_insert(e);
                }
            }
        }
    }
    refused.map_or(Ok(None), Err)
}

/// The squares of the longer presence marker: the finder, the depth square and the 6-bit
/// palette's 64 references (`trade::first_data_square(6)`).
const MARKER_SQUARES: usize = 73;
