//! An uncompressed 24- or 32-bit BMP, and the test renderer: the parts of
//! tools/hellolink_strip.py that tools/strip1.py reads through.

use crate::strip1::FINDER;
use std::io::Read;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, OnceLock};
use std::time::Instant;

const MAX_SIDE: u16 = 16384; // pixels; larger than any display

/// How long a GET /band keeps the raw bytes of the frames that follow it (#409, section 11).
pub const BAND_WANT_MS: u64 = 5000;

/// When GET /band last asked for the last strip frame as received (#409, review of #618,
/// round 2): within BAND_WANT_MS of it, a capture stream keeps each frame's raw bytes; else
/// none is kept. Shared between the API and the stream's reader thread, read with an atomic.
#[derive(Clone, Debug, Default)]
pub struct Want(Arc<AtomicU64>);

/// Milliseconds on a monotonic clock of the process, from 1 (0 is "never asked").
fn ms_now() -> u64 {
    static EPOCH: OnceLock<Instant> = OnceLock::new();
    // u64 milliseconds last 584 million years: the fall-back is never taken
    u64::try_from(EPOCH.get_or_init(Instant::now).elapsed().as_millis())
        .unwrap_or(u64::MAX)
        .saturating_add(1)
}

impl Want {
    /// A GET /band: frames keep their raw bytes for BAND_WANT_MS from now. True when they did
    /// already (the last ask was within BAND_WANT_MS).
    pub fn ask(&self) -> bool {
        let now = ms_now();
        let before = self.0.swap(now, Ordering::Relaxed);
        before != 0 && now.saturating_sub(before) < BAND_WANT_MS
    }

    /// Whether a frame read now keeps its raw bytes.
    pub fn on(&self) -> bool {
        let at = self.0.load(Ordering::Relaxed);
        at != 0 && ms_now().saturating_sub(at) < BAND_WANT_MS
    }
}

/// A bitmap as colours and colour digits, rows from the top.
#[derive(Clone)]
pub struct Bitmap {
    pub width: usize,
    pub height: usize,
    rgb: Vec<[u8; 3]>,
    digits: Vec<u8>,
    /// What a capture stream sent with it (#409); None for a bitmap from a file.
    head: Option<Head>,
}

/// Flag bit 0 of an `HLC2` header: a layout record (docs/specs/409.md, section 5).
pub const LAYOUT: u32 = 1;

/// What a capture stream sent with a frame (#409): which header, the `HLC2` header's fields, and,
/// while GET /band asks (`frames_kept`), every byte as received (the header, then the pixels,
/// alpha kept); else none.
#[derive(Clone, Debug, Default)]
pub struct Head {
    pub hlc2: bool,
    pub flags: u32,
    pub display_ns: u64,
    pub order: u64,
    pub received: Vec<u8>,
}

fn u16_at(data: &[u8], at: usize) -> u32 {
    u32::from(u16::from_le_bytes([data[at], data[at + 1]]))
}

fn u32_at(data: &[u8], at: usize) -> u32 {
    u32::from_le_bytes([data[at], data[at + 1], data[at + 2], data[at + 3]])
}

fn u64_at(data: &[u8], at: usize) -> u64 {
    u64::from(u32_at(data, at)) | u64::from(u32_at(data, at + 4)) << 32
}

/// Its size only: the pixels are too many to print.
impl std::fmt::Debug for Bitmap {
    fn fmt(&self, f: &mut std::fmt::Formatter) -> std::fmt::Result {
        write!(f, "Bitmap({} x {})", self.width, self.height)
    }
}

impl Bitmap {
    pub fn new(data: &[u8]) -> Result<Bitmap, String> {
        if data.len() < 54 || &data[..2] != b"BM" {
            return Err("not a BMP file".into());
        }
        let offset = u32_at(data, 10) as usize;
        let width = i64::from(u32_at(data, 18).cast_signed());
        let height = i64::from(u32_at(data, 22).cast_signed());
        let (bpp, compression) = (u16_at(data, 28), u32_at(data, 30));
        if !matches!(bpp, 24 | 32) || !matches!(compression, 0 | 3) {
            return Err(format!(
                "unsupported BMP: {bpp} bits, compression {compression}"
            ));
        }
        let max = i64::from(MAX_SIDE);
        if !(0 < width && width <= max && 0 < height.abs() && height.abs() <= max) {
            return Err(format!("unsupported BMP size: {width} x {height}"));
        }
        let mut masks = [0xFF0000, 0x00FF00, 0x0000FF];
        if compression == 3 {
            if data.len() < 66 {
                return Err("BMP too short for its colour masks".into());
            }
            masks = [u32_at(data, 54), u32_at(data, 58), u32_at(data, 62)];
        }
        if masks
            .iter()
            .any(|m| !matches!(m, 0xFF | 0xFF00 | 0xFF0000 | 0xFF000000))
        {
            return Err("unsupported BMP colour masks".into());
        }
        // The byte of red, green and blue in a pixel.
        let at = masks.map(|m| (m.trailing_zeros() / 8) as usize);
        // both are in 1..=MAX_SIDE (checked above): the conversions never fail
        let (Ok(width), Ok(height)) = (usize::try_from(width), usize::try_from(height.abs()))
        else {
            return Err(format!("unsupported BMP size: {width} x {height}"));
        };
        let step = bpp as usize / 8;
        let stride = (width * step + 3) & !3;
        let top_down = (u32_at(data, 22) as i32) < 0;
        // Every pixel the header promises must be in the file: never read past it, never pad.
        if offset < 54 || offset + stride * height > data.len() {
            return Err("BMP pixel data is not all in the file".into());
        }
        let mut rgb = Vec::with_capacity(width * height);
        for y in 0..height {
            let line = if top_down { y } else { height - 1 - y };
            for x in 0..width {
                let p = offset + line * stride + x * step;
                let byte = |i: usize| data.get(p + at[i]).copied();
                match (byte(0), byte(1), byte(2)) {
                    (Some(r), Some(g), Some(b)) => rgb.push([r, g, b]),
                    _ => return Err("BMP pixel data is not all in the file".into()),
                }
            }
        }
        Ok(Bitmap::of(width, height, rgb))
    }

    /// A bitmap from raw pixels: blue green red alpha, rows from the top (a capture frame).
    pub fn from_bgra(width: usize, height: usize, data: &[u8]) -> Result<Bitmap, String> {
        let side = 1..=usize::from(MAX_SIDE);
        if !side.contains(&width) || !side.contains(&height) || data.len() < width * height * 4 {
            return Err(format!(
                "bad frame: {width} x {height} with {} bytes",
                data.len()
            ));
        }
        let rgb = data.as_chunks::<4>().0[..width * height]
            .iter()
            .map(|p| [p[2], p[1], p[0]])
            .collect();
        Ok(Bitmap::of(width, height, rgb))
    }

    /// As a 32-bit top-down BMP, which `new` and `hellolink rows` read back: a frame kept for a
    /// look offline (`capture::look_with_dump`). A side of 0 (`top(0)`) is refused, as `new`
    /// refuses it (review of #707).
    pub fn to_bmp(&self) -> Result<Vec<u8>, String> {
        let too_large = || {
            format!(
                "an image of {} x {} does not fit a BMP",
                self.width, self.height
            )
        };
        let side = |s: usize| i32::try_from(s).ok().filter(|&s| s > 0);
        let (Some(w), Some(h)) = (side(self.width), side(self.height)) else {
            return Err(too_large());
        };
        let px: Vec<u8> = self
            .rgb
            .iter()
            .flat_map(|c| [c[2], c[1], c[0], 255])
            .collect();
        let size = u32::try_from(px.len())
            .ok()
            .filter(|n| n.checked_add(HEAD).is_some())
            .ok_or_else(too_large)?;
        Ok(bmp_file(w, h, size, px))
    }

    fn of(width: usize, height: usize, rgb: Vec<[u8; 3]>) -> Bitmap {
        let digits = rgb
            .iter()
            .map(|c| 4 * u8::from(c[0] > 127) + 2 * u8::from(c[1] > 127) + u8::from(c[2] > 127))
            .collect();
        Bitmap {
            width,
            height,
            rgb,
            digits,
            head: None,
        }
    }

    /// Its top `lines` lines (all when it has fewer), with no header: the part of a frame that a
    /// search reads first (#651).
    pub fn top(&self, lines: usize) -> Bitmap {
        let height = lines.min(self.height);
        let n = self.width * height;
        Bitmap {
            width: self.width,
            height,
            rgb: self.rgb[..n].to_vec(),
            digits: self.digits[..n].to_vec(),
            head: None,
        }
    }

    /// Lines `top` to `top + lines` of a capture that the window server scaled up `ratio` times
    /// (1 to 2) with a bilinear filter, as the game drew them along x (docs/STRIP.md, section 1).
    /// Measured on the mini on 11 Dec 2026: capture pixel `j` is `(1 - f) s[k] + f s[k + 1]` of
    /// the game's pixels `s`, with `k + f = (j + 0.5) / ratio - 0.5`, edges clamped. Each game
    /// pixel has a capture pixel that holds at least half of it: that pixel, less the share of
    /// its neighbour, gives it; a few passes settle the neighbours. Along y nothing is undone:
    /// line `top` must hold the row whole, as the top line does for a row at y 0.
    // ponytail: x only; a row away from the window's top or left edge needs y and the phase too.
    pub fn unscaled(&self, ratio: f64, top: usize, lines: usize) -> Bitmap {
        let ratio = ratio.clamp(1.0, 2.0);
        #[expect(
            clippy::cast_possible_truncation,
            clippy::cast_sign_loss,
            clippy::cast_precision_loss,
            reason = "pixel counts of one capture, far inside f64 and usize"
        )]
        let width = ((self.width as f64 / ratio) + 1e-9).floor() as usize;
        let last = width.saturating_sub(1);
        // capture pixel j: (the game pixel it starts in, the share of the next one)
        #[expect(
            clippy::cast_possible_truncation,
            clippy::cast_sign_loss,
            clippy::cast_precision_loss,
            reason = "a pixel index of one capture"
        )]
        let part = |j: usize| {
            let u = ((j as f64 + 0.5) / ratio - 0.5).max(0.0);
            let k = (u.floor() as usize).min(last);
            if k == last {
                (k, 0.0)
            } else {
                (k, u - u.floor())
            }
        };
        // for each game pixel: the capture pixel with its largest share, that share, and the
        // neighbour with the rest
        let plan: Vec<(usize, f64, usize, f64)> = (0..width)
            .map(|k| {
                let mut best = (0, 0.0, k, 0.0);
                #[expect(
                    clippy::cast_possible_truncation,
                    clippy::cast_sign_loss,
                    clippy::cast_precision_loss,
                    reason = "a pixel index of one capture"
                )]
                let near = ((k as f64 + 0.5) * ratio) as usize;
                for j in near.saturating_sub(2)..(near + 2).min(self.width) {
                    let (s, f) = part(j);
                    let (share, other, rest) = if s == k {
                        (1.0 - f, k + 1, f)
                    } else if s + 1 == k {
                        (f, s, 1.0 - f)
                    } else {
                        continue;
                    };
                    if share > best.1 {
                        best = (j, share, other.min(last), rest);
                    }
                }
                best
            })
            .collect();
        let lines = lines.min(self.height.saturating_sub(top));
        let mut rgb = Vec::with_capacity(width * lines);
        for y in top..top + lines {
            let line = &self.rgb[y * self.width..(y + 1) * self.width];
            let mut s: Vec<[f64; 3]> = plan.iter().map(|p| line[p.0].map(f64::from)).collect();
            for _ in 0..4 {
                for (k, &(j, share, other, rest)) in plan.iter().enumerate() {
                    let n = s[other];
                    s[k] = [0, 1, 2]
                        .map(|c| ((f64::from(line[j][c]) - rest * n[c]) / share).clamp(0.0, 255.0));
                }
            }
            #[expect(
                clippy::cast_possible_truncation,
                clippy::cast_sign_loss,
                reason = "a channel clamped to 0 to 255"
            )]
            rgb.extend(s.iter().map(|p| p.map(|c| c.round() as u8)));
        }
        Bitmap::of(width, lines, rgb)
    }

    /// `unscaled` along both axes: the whole capture, which must start at the window's top-left
    /// edge, as the game drew it. The window server's filter is bilinear, so it is undone along
    /// x line by line, then along y column by column (the two passes are independent).
    // ponytail: no phase; a capture that starts inside the window is not undone.
    pub fn unscaled_both(&self, ratio: f64) -> Bitmap {
        self.unscaled(ratio, 0, self.height)
            .transposed()
            .unscaled(ratio, 0, usize::MAX)
            .transposed()
    }

    /// Its left `columns` columns (all when it has fewer), with no header.
    pub fn left(&self, columns: usize) -> Bitmap {
        let width = columns.min(self.width);
        let rgb = (0..self.height)
            .flat_map(|y| {
                self.rgb[y * self.width..y * self.width + width]
                    .iter()
                    .copied()
            })
            .collect();
        Bitmap::of(width, self.height, rgb)
    }

    /// The bitmap with its lines and columns swapped.
    fn transposed(&self) -> Bitmap {
        let mut rgb = Vec::with_capacity(self.rgb.len());
        for x in 0..self.width {
            for y in 0..self.height {
                rgb.push(self.rgb[y * self.width + x]);
            }
        }
        Bitmap::of(self.height, self.width, rgb)
    }

    /// The colour digits (4 red + 2 green + blue, each on above half) of a line.
    pub fn digits(&self, y: usize) -> &[u8] {
        &self.digits[y * self.width..(y + 1) * self.width]
    }

    /// The pixel index for a point, as Python's int(): towards zero; None outside the image.
    fn index(&self, x: f64, y: f64) -> Option<usize> {
        #[expect(
            clippy::cast_possible_truncation,
            reason = "Python's int(): `as` drops the fraction; a point beyond i64 saturates and is outside the image"
        )]
        let (xi, yi) = (x as i64, y as i64);
        match (usize::try_from(xi), usize::try_from(yi)) {
            (Ok(x), Ok(y)) if x < self.width && y < self.height => Some(y * self.width + x),
            _ => None,
        }
    }

    /// The pixel's (red, green, blue), or None outside the image.
    pub fn rgb(&self, x: f64, y: f64) -> Option<[u8; 3]> {
        self.index(x, y).map(|i| self.rgb[i])
    }

    pub fn digit(&self, x: f64, y: f64) -> Option<u8> {
        self.index(x, y).map(|i| self.digits[i])
    }

    /// What the capture stream sent with it (#409).
    pub fn head(&self) -> Option<&Head> {
        self.head.as_ref()
    }

    /// A layout record (#409): no pixels, never a frame of the row.
    pub fn is_layout(&self) -> bool {
        self.head.as_ref().is_some_and(|h| h.flags & LAYOUT != 0)
    }

    /// The bytes as received, once (GET /band).
    pub fn take_received(&mut self) -> Option<Vec<u8>> {
        self.head
            .as_mut()
            .map(|h| std::mem::take(&mut h.received))
            .filter(|r| !r.is_empty())
    }
}

/// Up to `n` more bytes read onto the end of `data`, with no copy: fewer only at the end of the
/// stream.
fn read_onto(pipe: &mut impl Read, data: &mut Vec<u8>, n: usize) -> Result<(), String> {
    data.reserve_exact(n);
    pipe.take(n as u64)
        .read_to_end(data)
        .map(|_| ())
        .map_err(|e| e.to_string())
}

/// Whether a frame keeps its bytes as received (`Head::received`).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum RawBytes {
    Keep,
    Drop,
}

/// One record of a capture pipe (docs/specs/409.md, section 5): `HLC1` (12 bytes of header) or
/// `HLC2` (32 bytes: flags, display_ns and order too), then the pixels. A layout record (flag
/// LAYOUT) has width and height 0 and no pixels: it is an item of its own, a bitmap of 0 x 0.
fn next_frame(pipe: &mut impl Read, raw: RawBytes) -> Result<Option<Bitmap>, String> {
    let mut data = Vec::new();
    read_onto(pipe, &mut data, 12)?;
    if data.len() < 12 {
        return Ok(None);
    }
    let hlc2 = match &data[..4] {
        b"HLC1" => false,
        b"HLC2" => true,
        _ => return Err("not a capture frame".into()),
    };
    let (width, height) = (u32_at(&data, 4) as usize, u32_at(&data, 8) as usize);
    let mut head = Head {
        hlc2,
        ..Head::default()
    };
    if hlc2 {
        read_onto(pipe, &mut data, 20)?;
        if data.len() < 32 {
            return Ok(None);
        }
        (head.flags, head.display_ns, head.order) =
            (u32_at(&data, 12), u64_at(&data, 16), u64_at(&data, 24));
    }
    if head.flags & LAYOUT != 0 {
        // read before the size check: a layout record has no size; one with a size is refused,
        // as its pixels would put the pipe out of step
        if (width, height) != (0, 0) {
            return Err(format!("layout record with a size {width} x {height}"));
        }
        let mut layout = Bitmap::of(0, 0, Vec::new());
        layout.head = Some(head);
        return Ok(Some(layout));
    }
    let side = 1..=usize::from(MAX_SIDE);
    if !side.contains(&width) || !side.contains(&height) {
        return Err(format!("bad frame size {width} x {height}"));
    }
    let at = data.len();
    read_onto(pipe, &mut data, width * height * 4)?; // in the same buffer: no copy (#409)
    if data.len() < at + width * height * 4 {
        return Ok(None);
    }
    let mut bitmap = Bitmap::from_bgra(width, height, &data[at..])?;
    if raw == RawBytes::Keep {
        head.received = data; // GET /band asked lately: no raw bytes kept otherwise (#409)
    }
    bitmap.head = Some(head);
    Ok(Some(bitmap))
}

/// The frames a capture stream writes (tools/strip_capture.swift): each "HLC1" or "HLC2" (#409), width and
/// height as 32-bit little-endian numbers, then the pixels. Gives bitmaps until the stream
/// ends; a frame cut short by the end is dropped; anything else is an error, and the last item.
pub fn frames_from(pipe: impl Read) -> impl Iterator<Item = Result<Bitmap, String>> {
    frames_kept(pipe, Want::default())
}

/// As `frames_from`, each frame with its raw bytes (`Head::received`) while `want` is on: GET
/// /band asked within BAND_WANT_MS (#409). A layout record keeps none.
pub fn frames_kept(
    mut pipe: impl Read,
    want: Want,
) -> impl Iterator<Item = Result<Bitmap, String>> {
    let mut done = false;
    std::iter::from_fn(move || {
        if done {
            return None;
        }
        let raw = if want.on() {
            RawBytes::Keep
        } else {
            RawBytes::Drop
        };
        let next = next_frame(&mut pipe, raw).transpose();
        done = !matches!(next, Some(Ok(_)));
        next
    })
}

/// The grey noise behind a test row: the same for every frame of one size.
fn noise(width: usize, height: usize) -> Vec<u8> {
    let mut state: u64 = 12345;
    let mut px = Vec::with_capacity(width * height * 4);
    for _ in 0..width * height {
        state = (state * 1103515245 + 12345) & 0x7FFFFFFF;
        // below 180: the fall-back is never taken
        let v = u8::try_from(60 + (state >> 16) % 120).unwrap_or(u8::MAX);
        px.extend([v, v, v, 255]);
    }
    px
}

/// Draws a cells file (one square a line: x y w h r g b, as the addon test writes them) as a
/// 32-bit top-down BMP, on a background that tries to fool the reader: grey noise, pure
/// colours, and a row that starts like the finder. As `hellolink_strip.py render`.
pub fn render(
    cells: &str,
    scale: f64,
    dx: i64,
    dy: i64,
    width: usize,
    height: usize,
) -> Result<Vec<u8>, String> {
    // The header screencapture writes: HEAD bytes, then 4 bytes a pixel. Each side must be
    // above 0 and fit the header's signed fields, and the whole file's size its unsigned one:
    // checked before the pixels are made.
    let too_large = || format!("an image of {width} x {height} does not fit a BMP");
    let side = |s: usize| i32::try_from(s).ok().filter(|&s| s > 0);
    let (Some(bmp_width), Some(bmp_height)) = (side(width), side(height)) else {
        return Err(too_large());
    };
    let size = width
        .checked_mul(height)
        .and_then(|n| n.checked_mul(4))
        .and_then(|n| u32::try_from(n).ok())
        .filter(|n| n.checked_add(HEAD).is_some())
        .ok_or_else(too_large)?;
    let (w, h) = (i64::from(bmp_width), i64::from(bmp_height));
    let mut px = noise(width, height);
    // A rectangle by its edges, each clamped to the image before use: no subtraction, so no
    // overflow, and the result of main's `x + (right - x)`, which gave the right edge back.
    let mut rect = |left: i64, top: i64, right: i64, bottom: i64, rgb: [u8; 3]| {
        let (left, right) = (left.clamp(0, w), right.clamp(0, w));
        for yy in top.clamp(0, h)..bottom.clamp(0, h) {
            for xx in left..right {
                // both are at least 0 (clamped): the conversions never fail
                let (Ok(yy), Ok(xx)) = (usize::try_from(yy), usize::try_from(xx)) else {
                    continue;
                };
                let at = (yy * width + xx) * 4;
                px[at..at + 4].copy_from_slice(&[rgb[2], rgb[1], rgb[0], 255]);
            }
        }
    };
    rect(w - 90, h - 40, w - 10, h - 10, [255, 0, 0]);
    for (i, d) in FINDER[..5].iter().enumerate() {
        let on = |bit: u8| 255 * (d >> bit & 1);
        let x = w - 200 + i as i64 * 9;
        rect(x, h - 80, x + 9, h - 71, [on(2), on(1), on(0)]);
    }
    // Python's round(): halves to the even number.
    #[expect(
        clippy::cast_possible_truncation,
        reason = "the cast is kept as it was: `as` saturates a float outside i64 to i64's limit and gives 0 for NaN; a colour out of 0 to 255 is refused, and each edge of a rectangle is clamped to the image"
    )]
    let round = |v: f64| v.round_ties_even() as i64;
    for line in cells.lines() {
        let v: Vec<f64> = line
            .split_whitespace()
            .map(|s| {
                s.parse::<f64>()
                    .map_err(|e| format!("cells line {line:?}: {e}"))
            })
            .collect::<Result<_, _>>()?;
        let [x, y, cw, ch, r, g, b] = v[..] else {
            return Err(format!("cells line {line:?}: not seven numbers"));
        };
        let channel = |c: f64| {
            u8::try_from(round(c * 255.0))
                .map_err(|_| format!("cells line {line:?}: a colour out of 0 to 1"))
        };
        let (left, top) = (round(dx as f64 + x * scale), round(dy as f64 + y * scale));
        let colour = [channel(r)?, channel(g)?, channel(b)?];
        rect(
            left,
            top,
            round(dx as f64 + (x + cw) * scale),
            round(dy as f64 + (y + ch) * scale),
            colour,
        );
    }
    Ok(bmp_file(bmp_width, bmp_height, size, px))
}

/// The header's bytes in a BMP that `bmp_file` writes.
const HEAD: u32 = 14 + 124;

/// A 32-bit top-down BMP of `px` (blue green red alpha), as screencapture writes it: 14 + 124
/// bytes of header, then the pixels. The sides and `size` are checked by the caller.
fn bmp_file(bmp_width: i32, bmp_height: i32, size: u32, px: Vec<u8>) -> Vec<u8> {
    // The header: 124 bytes, 32 bits, bit fields, rows from the top.
    let mut header = Vec::with_capacity(124);
    for v in [124, bmp_width, -bmp_height].map(i32::cast_unsigned) {
        header.extend(v.to_le_bytes());
    }
    header.extend(1u16.to_le_bytes());
    header.extend(32u16.to_le_bytes());
    for v in [
        3u32, size, 2835, 2835, 0, 0, 0x00FF0000, 0x0000FF00, 0x000000FF, 0xFF000000,
    ] {
        header.extend(v.to_le_bytes());
    }
    header.resize(124, 0);
    let mut out = b"BM".to_vec();
    out.extend((HEAD + size).to_le_bytes()); // checked above: it fits
    out.extend([0; 4]);
    out.extend(HEAD.to_le_bytes());
    out.extend(header);
    out.extend(px);
    out
}
