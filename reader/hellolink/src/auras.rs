//! The aura area beside the strip (docs/specs/719.md, section 7): object 32's manifest, and the
//! cells that the client draws in the area, read from the same capture as the row. No file, no
//! clock: values in, values out.

use crate::bitmap::Bitmap;
use serde_json::{Value, json};

/// The levels that the plan's first live step measures (docs/specs/719.md, section 9, step 1;
/// `plan/01` section 32). Until then each is the spec's stated value; the measure changes them
/// here alone. The bar's direction does not enter the read: `fill` is the white share of the
/// cell's span, from either end. What it means for a time cell (the time gone or the time left)
/// waits for the same measure (section 7).
// ponytail: the spec's values until `plan/01` section 32 measures grey and white on each Mac.
pub mod level {
    /// The bar background's level (`grey`), on the scale of the finder's black 0 and white 1.
    pub const GREY: f64 = 0.5;
    /// The bar fill's level, on the same scale.
    pub const WHITE: f64 = 1.0;
}

/// A cell is there at a weighted mean level of at least this, not there at most `NOT_THERE`,
/// else unknown (section 7).
const THERE: f64 = 0.25;
const NOT_THERE: f64 = 0.1;
/// A marker square is white from this level, grey from `MARK_GREY` to it, else no marker.
const MARK_WHITE: f64 = 0.75;
const MARK_GREY: f64 = 0.48;
/// The marker's squares: white, grey, then 8 bits of the layout (section 3).
const MARK: u32 = 10;
/// The finder's white must be this far above its black (of 255) for a level to mean anything.
const CONTRAST: f64 = 64.0;
/// A measured side this close to a whole number is a row of whole pixels (the old read's sides
/// are 1 or from 1.995 on; a scaled read's are under 1.99).
const WHOLE: f64 = 0.01;

/// Object 32 as a whole manifest (section 6); the reader takes the geometry from here.
#[derive(Clone, Debug, PartialEq)]
pub struct Manifest {
    pub generation: u64,
    pub layout: u64,
    /// `set` or `partial`: the cells were made and placed; else (`waiting`, `stale`, `off`) no
    /// cell is read.
    placed: bool,
    side: f64,
    width: f64,
    row: (f64, f64),
    top: f64,
    /// L, H and G, in squares.
    cell: (f64, f64, f64),
    per_row: usize,
    cells: Vec<Cell>,
}

#[derive(Clone, Debug, PartialEq)]
struct Cell {
    /// A stacks cell's `max`; None for a cell that gives its fill.
    stacks: Option<f64>,
    /// A step of its setup failed: it is never read.
    failed: bool,
}

impl Manifest {
    /// The manifest of object 32's text, or None when it is not a whole one: every field there,
    /// of its type, a known `state`, sizes above 0, and each stacks cell with a `max` above 0.
    pub fn parse(text: &str) -> Option<Manifest> {
        let v: Value = serde_json::from_str(text).ok()?;
        let n = |k: &str| v.get(k).and_then(Value::as_u64);
        let placed = match v.get("state")?.as_str()? {
            "set" | "partial" => true,
            "waiting" | "stale" | "off" => false,
            _ => return None,
        };
        let row = v.get("row")?.as_array()?;
        let [x, y] = &row[..] else {
            return None;
        };
        let (x, y) = (x.as_i64()?, y.as_i64()?);
        let cell: Vec<u64> = v
            .get("cell")?
            .as_array()?
            .iter()
            .map(Value::as_u64)
            .collect::<Option<_>>()?;
        let [l, h, g] = cell[..] else {
            return None;
        };
        let (side, width, per_row) = (n("side")?, n("width")?, n("perRow")?);
        if side == 0 || width == 0 || per_row == 0 || l == 0 || h == 0 {
            return None;
        }
        let cells = v
            .get("cells")?
            .as_array()?
            .iter()
            .map(Cell::parse)
            .collect::<Option<Vec<_>>>()?;
        Some(Manifest {
            generation: n("generation")?,
            layout: n("layout")?,
            placed,
            side: side as f64,
            width: width as f64,
            row: (x as f64, y as f64),
            top: n("top")? as f64,
            cell: (l as f64, h as f64, g as f64),
            per_row: usize::try_from(per_row).ok()?,
            cells,
        })
    }
}

impl Cell {
    /// A cell of the manifest (section 6): its `unit` and `filter` as text, its `bar`, `time`
    /// or `stacks` (a stacks cell with a `max` above 0), and a `failed` only as text; else None,
    /// and the manifest is not whole.
    fn parse(v: &Value) -> Option<Cell> {
        v.get("unit")?.as_str()?;
        v.get("filter")?.as_str()?;
        let failed = match v.get("failed") {
            None => false,
            Some(why) => {
                why.as_str()?;
                true
            }
        };
        let stacks = match v.get("bar")?.as_str()? {
            "stacks" => Some(v.get("max")?.as_u64().filter(|&m| m > 0)? as f64),
            "time" => None,
            _ => return None,
        };
        Some(Cell { stacks, failed })
    }
}

/// Where a capture shows the game's window and the row.
#[derive(Clone, Copy, Debug)]
pub struct Seen {
    /// The window's top-left corner in the capture.
    pub origin: (f64, f64),
    /// The window's width in capture pixels.
    pub width: i64,
    /// The row as read: its left edge, its top and its square's side, in capture pixels
    /// (`strip1::Row::grid`).
    pub grid: (f64, i64, f64),
}

/// Every cell unknown: no cell can be read from this capture.
pub fn unread(m: &Manifest) -> Vec<Value> {
    vec![json!({"there": null}); m.cells.len()]
}

/// Each cell of the manifest, in order, as section 7 reads it from the capture: `{"there":
/// true, "fill": f}` (or `"stacks": n` for a stacks cell), `{"there": false}`, or `{"there":
/// null}`. Every cell is unknown unless the manifest is set or partial, the capture fits it
/// (the window's width, the row's side and place) and the marker in the same capture names its
/// layout. The cheap checks come first: the fit, then the finder's two levels and the marker's
/// 10 squares, and only then the cells' spans.
pub fn read(bmp: &Bitmap, m: &Manifest, seen: &Seen) -> Vec<Value> {
    if !m.placed {
        return unread(m);
    }
    let Some(ratio) = fit(m, seen) else {
        return unread(m);
    };
    let Some(levels) = Levels::of_finder(bmp, seen, ratio, m.side) else {
        return unread(m);
    };
    // a game pixel's edge at `g` from the window's top-left corner is at `g` x ratio from it
    let at = |g: (f64, f64)| (g.0 * ratio + seen.origin.0, g.1 * ratio + seen.origin.1);
    if !marker(bmp, m, &levels, &at) {
        return unread(m);
    }
    (0..m.cells.len())
        .map(|i| cell(bmp, m, &levels, &at, i))
        .collect()
}

/// The block of a held manifest for a decoded row with no capture at hand (section 7, no frame:
/// the search's look): every cell unknown, never the last readings; `at` the look's frame time.
pub fn without_frame(m: &Manifest, at: f64) -> Value {
    block(m, unread(m), at)
}

/// The block of `/state` (section 7): the manifest's generation, the capture's time and the
/// cells.
pub fn block(m: &Manifest, cells: Vec<Value>, at: f64) -> Value {
    json!({"generation": m.generation, "at": at, "cells": cells})
}

/// The window lines that the band needs to hold the area (section 7): ceil((y + top + rows x
/// (H + G) x side) x ratio) + 1, rows = 1 + ceil(cells / perRow); `row_side` is the row's
/// square side in capture pixels, so ratio = `row_side` / side.
pub fn band_bottom(m: &Manifest, row_side: f64) -> i64 {
    let rows = 1 + m.cells.len().div_ceil(m.per_row);
    let game = m.row.1 + m.top + rows as f64 * (m.cell.1 + m.cell.2) * m.side;
    // a hair under: 24 x 4/3 is 32 exactly, never 33
    #[expect(
        clippy::cast_possible_truncation,
        reason = "a band's height in pixels: a few hundred at most"
    )]
    let lines = (game * row_side / m.side - 1e-9).ceil() as i64;
    lines + 1
}

/// Whether a placed manifest fits the capture (`fit`): only then does the band grow for it.
pub fn fits(m: &Manifest, seen: &Seen) -> bool {
    m.placed && fit(m, seen).is_some()
}

/// Capture pixels a game pixel, when the cells can be placed (section 7, placing the cells): the
/// row's side rounded is its `side`, the row's top-left corner is within half a game pixel of its
/// `row`, and on a row of whole pixels the window is exactly `width` x the side. A scaled
/// capture's width is not checked: its measured side cannot tell a few game pixels apart. These
/// checks place the cells; the marker is the stale guard (`marker`).
/// None: the cells cannot be placed.
fn fit(m: &Manifest, seen: &Seen) -> Option<f64> {
    let (x0, top, side) = seen.grid;
    let measured = side / m.side;
    let window = seen.width as f64;
    if measured <= 0.0 || !measured.is_finite() {
        return None;
    }
    let ratio = window / m.width;
    let whole = measured.round();
    if whole >= 1.0 && (measured - whole).abs() < WHOLE && window != m.width * whole {
        return None;
    }
    // within half a game pixel: a row's left edge can be read half a pixel either side
    let near = |capture: f64, game: f64| (capture / ratio - game).abs() <= 0.5;
    let fits = (side / ratio).round() == m.side
        && near(x0 - seen.origin.0, m.row.0)
        && near(top as f64 - seen.origin.1, m.row.1);
    fits.then_some(ratio)
}

/// The capture's black and white: the mean channel of the finder's black and white squares.
struct Levels {
    black: f64,
    white: f64,
}

/// The mean of a colour's three channels.
fn mean(c: [u8; 3]) -> f64 {
    (f64::from(c[0]) + f64::from(c[1]) + f64::from(c[2])) / 3.0
}

/// A pixel count of one capture from a length in pixels, rounded up.
#[expect(
    clippy::cast_possible_truncation,
    clippy::cast_sign_loss,
    reason = "a length of one capture: below 0 gives 0, and it is far inside usize"
)]
fn count(v: f64) -> usize {
    if v <= 0.0 { 0 } else { v.ceil() as usize }
}

impl Levels {
    /// The finder's white (square 3) and black (square 4) at their middles. In a capture scaled
    /// up, a square of 1 game pixel is whole in no capture pixel (at 4/3 the black square's best
    /// pixel holds 0.625 of it), so the row's first squares are undone first
    /// (`Bitmap::unscaled_both`); that needs the capture to start at the window's top-left
    /// corner, as the band does. None: a scaled capture that does not, or a white not well above
    /// the black.
    fn of_finder(bmp: &Bitmap, seen: &Seen, ratio: f64, game_side: f64) -> Option<Levels> {
        let (x0, top, side) = seen.grid;
        let top = top as f64;
        let square =
            |b: &Bitmap, x: f64, t: f64, s: f64, k: f64| b.rgb(x + (k + 0.5) * s, t + s / 2.0);
        let (white, black) = if ratio > 1.0 + 1e-9 {
            if seen.origin != (0.0, 0.0) {
                return None;
            }
            let head = bmp
                .top(count(top + side) + 3)
                .left(count(x0 + 9.0 * side) + 4)
                .unscaled_both(ratio);
            let (x, t) = (x0 / ratio, top / ratio);
            (
                square(&head, x, t, game_side, 3.0)?,
                square(&head, x, t, game_side, 4.0)?,
            )
        } else {
            (
                square(bmp, x0, top, side, 3.0)?,
                square(bmp, x0, top, side, 4.0)?,
            )
        };
        let (white, black) = (mean(white), mean(black));
        (white - black >= CONTRAST).then_some(Levels { black, white })
    }

    /// A colour's level: 0 at the finder's black, 1 at its white.
    fn of(&self, c: [u8; 3]) -> f64 {
        (mean(c) - self.black) / (self.white - self.black)
    }
}

/// Whether the marker in the capture reads white, grey, then the manifest's layout mod 256 in 8
/// squares (the highest bit first, white 1), each square named by its level at its middle.
fn marker(
    bmp: &Bitmap,
    m: &Manifest,
    levels: &Levels,
    at: &dyn Fn((f64, f64)) -> (f64, f64),
) -> bool {
    let y = m.row.1 + m.top + m.cell.1 * m.side / 2.0;
    let mut number = 0u64;
    for k in 0..MARK {
        let (x, y) = at((m.row.0 + (f64::from(k) + 0.5) * m.side, y));
        let Some(v) = bmp.rgb(x, y).map(|c| levels.of(c)) else {
            return false;
        };
        let white = if v >= MARK_WHITE {
            true
        } else if v >= MARK_GREY {
            false
        } else {
            return false;
        };
        match k {
            0 if !white => return false,
            1 if white => return false,
            0 | 1 => {}
            _ => number = number << 1 | u64::from(white),
        }
    }
    // layout 0 is no layout (section 3): HelloLink never names it, and shows it when it voids
    // the marker in combat
    number != 0 && number == m.layout % 256
}

/// Cell `i` (section 7): the capture line through its middle; over its span each pixel weighted
/// by its share inside the span. There at a weighted mean level of at least `THERE`, not there
/// at most `NOT_THERE`, else unknown; a cell that failed, or whose line or span is not wholly
/// inside the capture, is unknown.
fn cell(
    bmp: &Bitmap,
    m: &Manifest,
    levels: &Levels,
    at: &dyn Fn((f64, f64)) -> (f64, f64),
    i: usize,
) -> Value {
    let unknown = json!({"there": null});
    let c = &m.cells[i];
    if c.failed {
        return unknown;
    }
    let (l, h, g) = m.cell;
    let (column, line) = ((i % m.per_row) as f64, (i / m.per_row) as f64);
    let left = m.row.0 + column * (l + g) * m.side;
    let top = m.row.1 + m.top + (1.0 + line) * (h + g) * m.side;
    let (a, y) = at((left, top + h * m.side / 2.0));
    let (b, _) = at((left + l * m.side, 0.0));
    let y = y.floor();
    if a < 0.0 || y < 0.0 || b > bmp.width as f64 || y >= bmp.height as f64 {
        return unknown;
    }
    let (mut sum, mut lit) = (0.0, 0.0);
    let mut x = a.floor();
    while x < b {
        let share = b.min(x + 1.0) - a.max(x);
        let Some(v) = bmp.rgb(x, y).map(|px| levels.of(px)) else {
            return unknown;
        };
        sum += share * v;
        lit += share * ((v - level::GREY) / (level::WHITE - level::GREY)).clamp(0.0, 1.0);
        x += 1.0;
    }
    let span = b - a;
    let mean = sum / span;
    if mean <= NOT_THERE {
        return json!({"there": false});
    }
    if mean < THERE {
        return unknown;
    }
    let fill = lit / span;
    match c.stacks {
        Some(max) => json!({"there": true, "stacks": stacks(fill, max)}),
        None => json!({"there": true, "fill": (fill * 1000.0).round() / 1000.0}),
    }
}

/// A stacks cell's count: round(`fill` x `max`).
#[expect(
    clippy::cast_possible_truncation,
    clippy::cast_sign_loss,
    reason = "a fill of 0 to 1 times a max of a few: a small count, not below 0"
)]
fn stacks(fill: f64, max: f64) -> u64 {
    (fill * max).round() as u64
}
