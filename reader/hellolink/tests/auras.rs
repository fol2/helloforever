//! The aura area beside the strip (docs/specs/719.md, section 7; section 9, step 2): object 32's
//! manifest and the cells read from captured frames built here. On whole pixels: the MacBook Pro,
//! squares of 2 pixels in a window 1920 wide. Scaled: the mini, 3840 game pixels in a window of
//! 5120, the picture scaled up 4/3 both ways with a bilinear filter (as tests/trade_scaled.rs). The
//! levels are the spec's (`auras::level`) until `plan/01` section 32 measures them.
#![expect(
    clippy::unwrap_used,
    clippy::cast_possible_truncation,
    clippy::cast_sign_loss,
    reason = "a test program: a failed unwrap in a helper is the test's failure, and each cast makes a small test value, never below 0"
)]

use hellolink::auras::{self, Manifest, Seen};
use hellolink::bitmap::Bitmap;
use hellolink::strip1::FINDER;
use serde_json::{Value, json};

const WHITE: [u8; 3] = [255, 255, 255];
/// The bar background, 0.5 as the client draws it: 128 of 255.
const GREY: [u8; 3] = [128, 128, 128];
const BLACK: [u8; 3] = [0, 0, 0];

/// The row's place and its window, in game pixels; the area's geometry as HelloLink makes it
/// (section 3, `HelloLink/AuraArea.lua`).
#[derive(Clone, Copy)]
struct Place {
    side: usize,
    width: usize,
    x: usize,
    y: usize,
}

impl Place {
    fn top(self) -> usize {
        8 + 4000usize.div_ceil(self.width / self.side) * self.side + 2 * self.side
    }

    fn per_row(self) -> usize {
        (((self.width - self.x) / self.side + 4) / 104).max(1)
    }

    /// Cell `i`'s top-left corner.
    fn cell(self, i: usize) -> (usize, usize) {
        (
            self.x + i % self.per_row() * 104 * self.side,
            self.y + self.top() + (1 + i / self.per_row()) * 6 * self.side,
        )
    }
}

/// The MacBook Pro: squares of 2 pixels, a window 1920 wide, the row at (0, 0).
const MBP: Place = Place {
    side: 2,
    width: 1920,
    x: 0,
    y: 0,
};

/// The mini: squares of 1 game pixel, 3840 game pixels, the row at (0, 0).
const MINI: Place = Place {
    side: 1,
    width: 3840,
    x: 0,
    y: 0,
};

/// Cells 1, 2, 3 and 7 of the first version (section 4): a time cell, a stacks cell, a dispel
/// cell, and a class cell whose setup failed.
fn cells() -> Vec<Value> {
    vec![
        json!({"unit": "target", "filter": "HARMFUL|PLAYER", "bar": "time"}),
        json!({"unit": "target", "filter": "HARMFUL|PLAYER", "bar": "stacks", "max": 5}),
        json!({"unit": "player", "filter": "HARMFUL", "dispel": "Magic", "bar": "time"}),
        json!({"unit": "target", "filter": "HARMFUL|PLAYER", "name": "Serpent Sting", "ids": [1978],
               "bar": "time", "failed": "place: SetSize refused"}),
    ]
}

/// Object 32's text for the place (section 6).
fn text(p: Place, generation: u64, layout: u64, state: &str) -> String {
    json!({"generation": generation, "layout": layout, "state": state, "side": p.side,
           "width": p.width, "row": [p.x, p.y], "top": p.top(), "cell": [100, 2, 4],
           "perRow": p.per_row(), "cells": cells()})
    .to_string()
}

fn manifest(p: Place, generation: u64, layout: u64, state: &str) -> Manifest {
    Manifest::parse(&text(p, generation, layout, state)).unwrap()
}

/// The game's picture, in game pixels.
struct Game {
    width: usize,
    height: usize,
    px: Vec<[u8; 3]>,
}

impl Game {
    /// The game's scene: colours that are neither the area's nor the finder's.
    fn new(width: usize, height: usize) -> Game {
        let scene = [
            [40, 90, 30],
            [200, 180, 150],
            [10, 10, 60],
            [120, 60, 20],
            [230, 230, 240],
        ];
        let px = (0..width * height)
            .map(|i| scene[(i % width + 3 * (i / width)) % scene.len()])
            .collect();
        Game { width, height, px }
    }

    fn rect(&mut self, x: usize, y: usize, w: usize, h: usize, c: [u8; 3]) {
        for yy in y..(y + h).min(self.height) {
            for xx in x..(x + w).min(self.width) {
                self.px[yy * self.width + xx] = c;
            }
        }
    }

    /// The row's finder at the place: its eight squares (the rest of the row is not read here).
    fn row(&mut self, p: Place) {
        for (k, d) in FINDER.iter().enumerate() {
            let on = |b: u8| if d >> b & 1 == 1 { 255 } else { 0 };
            self.rect(p.x + k * p.side, p.y, p.side, p.side, [on(2), on(1), on(0)]);
        }
    }

    /// The marker of `layout` (section 3): white, grey, then the layout mod 256 in 8 squares,
    /// the highest bit first (white 1, grey 0).
    fn marker(&mut self, p: Place, layout: u64) {
        let n = layout % 256;
        for k in 0..10usize {
            let white = k == 0 || k > 1 && n >> (9 - k) & 1 == 1;
            let c = if white { WHITE } else { GREY };
            self.rect(p.x + k * p.side, p.y + p.top(), p.side, 2 * p.side, c);
        }
    }

    /// Cell `i`: black (None), or the bar: grey, with white over its first `fill` share.
    fn cell(&mut self, p: Place, i: usize, fill: Option<f64>) {
        let (x, y) = p.cell(i);
        let (l, h) = (100 * p.side, 2 * p.side);
        self.rect(x, y, l, h, BLACK);
        if let Some(f) = fill {
            self.rect(x, y, l, h, GREY);
            self.rect(x, y, (f * l as f64).round() as usize, h, WHITE);
        }
    }

    /// Every pixel through `bend`: a display that moves the levels.
    fn bent(mut self, bend: fn([u8; 3]) -> [u8; 3]) -> Game {
        for c in &mut self.px {
            *c = bend(*c);
        }
        self
    }

    /// The window's capture at 1 pixel a game pixel.
    fn whole(&self) -> Bitmap {
        let raw: Vec<u8> = self
            .px
            .iter()
            .flat_map(|c| [c[2], c[1], c[0], 255])
            .collect();
        Bitmap::from_bgra(self.width, self.height, &raw).unwrap()
    }

    /// The window's capture scaled up 4/3 both ways.
    fn scaled(&self) -> Bitmap {
        scale(
            &self.px,
            self.width,
            self.height,
            self.width * 4 / 3,
            self.height * 4 / 3,
        )
    }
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

/// The place drawn: its finder, the marker of `layout`, and a cell for each of `fills`.
fn drawn(p: Place, layout: u64, fills: &[Option<f64>]) -> Game {
    let mut g = Game::new(p.width, p.y + p.top() + 16 * p.side);
    g.row(p);
    g.marker(p, layout);
    for (i, &f) in fills.iter().enumerate() {
        g.cell(p, i, f);
    }
    g
}

/// What the reader saw: the window from the capture's top-left corner, `width` capture pixels
/// wide, and the row at the place, its squares `ratio` times the game's.
fn seen(p: Place, ratio: f64, width: usize) -> Seen {
    Seen {
        origin: (0.0, 0.0),
        width: width as i64,
        grid: (
            p.x as f64 * ratio,
            (p.y as f64 * ratio).round() as i64,
            p.side as f64 * ratio,
        ),
    }
}

/// A cell that is there: its `fill`.
fn fill(cell: &Value) -> f64 {
    assert_eq!(cell["there"], true, "{cell}");
    cell["fill"].as_f64().unwrap()
}

fn all_unknown(cells: &[Value]) -> bool {
    cells.iter().all(|c| c["there"].is_null())
}

#[test]
fn a_whole_manifest_is_held_and_a_part_is_not() {
    let m = manifest(MBP, 3, 2, "set");
    assert_eq!((m.generation, m.layout), (3, 2));
    let mut v: Value = serde_json::from_str(&text(MBP, 3, 2, "set")).unwrap();
    v.as_object_mut().unwrap().remove("perRow");
    assert_eq!(
        Manifest::parse(&v.to_string()),
        None,
        "a manifest without perRow is not whole"
    );
    let mut v: Value = serde_json::from_str(&text(MBP, 3, 2, "set")).unwrap();
    v["cells"][1].as_object_mut().unwrap().remove("max");
    assert_eq!(
        Manifest::parse(&v.to_string()),
        None,
        "a stacks cell needs its max"
    );
    let mut v: Value = serde_json::from_str(&text(MBP, 3, 2, "set")).unwrap();
    v["state"] = json!("lost");
    assert_eq!(Manifest::parse(&v.to_string()), None, "an unknown state");
    for t in ["null", "", "{}", "[1]"] {
        assert_eq!(Manifest::parse(t), None, "{t:?}");
    }
}

#[test]
fn a_cell_needs_its_unit_its_filter_and_a_known_bar() {
    // section 6: each cell names its unit, its filter and its bar, `time` or `stacks`
    let whole = || -> Value { serde_json::from_str(&text(MBP, 3, 2, "set")).unwrap() };
    let mut v = whole();
    v["cells"][0]["bar"] = json!("fill");
    assert_eq!(Manifest::parse(&v.to_string()), None, "an unknown bar");
    for field in ["unit", "filter", "bar"] {
        let mut v = whole();
        v["cells"][0].as_object_mut().unwrap().remove(field);
        assert_eq!(Manifest::parse(&v.to_string()), None, "no {field}");
    }
    let mut v = whole();
    v["cells"][2]["unit"] = json!(7);
    assert_eq!(Manifest::parse(&v.to_string()), None, "a unit not text");
    // `failed` is text, the reason (sections 6 and 7): any other value is a wrong type
    for failed in [json!(null), json!(false), json!(true), json!(0)] {
        let mut v = whole();
        v["cells"][0]["failed"] = failed.clone();
        assert_eq!(Manifest::parse(&v.to_string()), None, "failed {failed}");
    }
    let mut v = whole();
    v["cells"][0]["failed"] = json!("place: SetSize refused");
    assert!(Manifest::parse(&v.to_string()).is_some(), "failed as text");
}

#[test]
fn the_cells_read_on_whole_pixels() {
    // the MacBook Pro: 9 cells a line, each 200 x 4 pixels
    let bmp = drawn(MBP, 2, &[Some(0.42), Some(0.4), None, Some(1.0)]).whole();
    let cells = auras::read(&bmp, &manifest(MBP, 3, 2, "set"), &seen(MBP, 1.0, 1920));
    assert_eq!(cells.len(), 4);
    assert!(
        (fill(&cells[0]) - 0.42).abs() <= 0.03,
        "a time cell 0.42 full: {}",
        cells[0]
    );
    assert_eq!(
        cells[1],
        json!({"there": true, "stacks": 2}),
        "a stacks cell at 2 of 5"
    );
    assert_eq!(cells[2], json!({"there": false}), "a black cell: no aura");
    assert_eq!(
        cells[3],
        json!({"there": null}),
        "a cell whose setup failed is never read"
    );
}

#[test]
fn the_cells_read_in_a_capture_scaled_up_4_3() {
    // the mini: 1-pixel squares, 100 game pixels a cell are 133.3 capture pixels; the filter
    // blends each cell's ends with what is beside it
    for (time, stacks) in [(0.5, 0.6), (0.333, 0.2), (0.0, 1.0), (1.0, 0.8)] {
        let bmp = drawn(MINI, 2, &[Some(time), Some(stacks), None, Some(1.0)]).scaled();
        let cells = auras::read(
            &bmp,
            &manifest(MINI, 3, 2, "set"),
            &seen(MINI, 4.0 / 3.0, 5120),
        );
        assert!(
            (fill(&cells[0]) - time).abs() <= 0.03,
            "a time cell {time} full: {}",
            cells[0]
        );
        assert_eq!(
            cells[1],
            json!({"there": true, "stacks": (stacks * 5.0).round() as u64}),
            "a stacks cell {stacks} full"
        );
        assert_eq!(cells[2], json!({"there": false}), "a black cell");
        assert_eq!(cells[3], json!({"there": null}), "a failed cell");
    }
}

#[test]
fn the_levels_are_the_finder_s_in_the_same_capture() {
    // a display that moves every level (docs/STRIP.md, section 2): 3/4 of each channel, plus 30
    fn bend(c: [u8; 3]) -> [u8; 3] {
        c.map(|v| (f64::from(v) * 0.75 + 30.0).round() as u8)
    }
    for (p, ratio, width) in [(MBP, 1.0, 1920), (MINI, 4.0 / 3.0, 5120)] {
        let g = drawn(p, 2, &[Some(0.42), Some(0.4), None, None]).bent(bend);
        let bmp = if p.side == 1 { g.scaled() } else { g.whole() };
        let cells = auras::read(&bmp, &manifest(p, 3, 2, "set"), &seen(p, ratio, width));
        assert!(
            (fill(&cells[0]) - 0.42).abs() <= 0.03,
            "side {}: {}",
            p.side,
            cells[0]
        );
        assert_eq!(
            cells[1],
            json!({"there": true, "stacks": 2}),
            "side {}",
            p.side
        );
        assert_eq!(cells[2], json!({"there": false}), "side {}", p.side);
    }
}

#[test]
fn the_cells_read_with_the_grey_that_the_mini_gives() {
    // measured on the marker of the captured area below: its grey is 108 of 255 in the capture file,
    // and 119 after the conversion to sRGB (black 0, white 255). The bar's grey is taken to be the
    // same: a level under the spec's 0.5, which must add nothing to the fill
    fn mini(c: [u8; 3]) -> [u8; 3] {
        if c == GREY { [119; 3] } else { c }
    }
    for (p, ratio, width) in [(MBP, 1.0, 1920), (MINI, 4.0 / 3.0, 5120)] {
        for (time, stacks) in [(0.0, 0.2), (0.42, 0.4), (1.0, 1.0)] {
            let g = drawn(p, 2, &[Some(time), Some(stacks), None, None]).bent(mini);
            let bmp = if p.side == 1 { g.scaled() } else { g.whole() };
            let cells = auras::read(&bmp, &manifest(p, 3, 2, "set"), &seen(p, ratio, width));
            assert!(
                (fill(&cells[0]) - time).abs() <= 0.03,
                "side {}, a time cell {time} full: {}",
                p.side,
                cells[0]
            );
            assert_eq!(
                cells[1],
                json!({"there": true, "stacks": (stacks * 5.0).round() as u64}),
                "side {}, a stacks cell {stacks} full",
                p.side
            );
            assert_eq!(cells[2], json!({"there": false}), "side {}", p.side);
        }
    }
}

#[test]
fn a_captured_area_of_the_mini_reads_six_black_cells_by_its_own_layout_only() {
    // tests/auras/area_mini.bmp: a capture of the game's window on the mini, 13 Dec 2026,
    // 16:27:28 (2560 x 1440, 1 pixel a game pixel, HelloLink 0.23.1.16, a class with no cells of
    // its own, no aura on). Its lines 12 to 21 and columns 0 to 631 only, turned from the
    // display's colours to sRGB, the stream's. The row is not in it: its finder is drawn here.
    let p = Place {
        side: 1,
        width: 2560,
        x: 0,
        y: 0,
    };
    let area = Bitmap::new(include_bytes!("auras/area_mini.bmp")).unwrap();
    let mut g = Game::new(p.width, p.top() + area.height);
    g.row(p);
    for y in 0..area.height {
        for x in 0..area.width {
            let c = area.rgb(x as f64, y as f64).unwrap();
            g.rect(x, p.top() + y, 1, 1, c);
        }
    }
    let read = |layout: u64| {
        let mut v: Value = serde_json::from_str(&text(p, 1, layout, "set")).unwrap();
        v["cells"] = json!([
            {"unit": "target", "filter": "HARMFUL|PLAYER", "bar": "time"},
            {"unit": "target", "filter": "HARMFUL|PLAYER", "bar": "stacks", "max": 5},
            {"unit": "player", "filter": "HARMFUL", "dispel": "Magic", "bar": "time"},
            {"unit": "player", "filter": "HARMFUL", "dispel": "Curse", "bar": "time"},
            {"unit": "player", "filter": "HARMFUL", "dispel": "Disease", "bar": "time"},
            {"unit": "player", "filter": "HARMFUL", "dispel": "Poison", "bar": "time"}
        ]);
        let m = Manifest::parse(&v.to_string()).unwrap();
        auras::read(&g.whole(), &m, &seen(p, 1.0, p.width))
    };
    assert_eq!(
        read(1),
        vec![json!({"there": false}); 6],
        "the marker names layout 1, and each cell is black"
    );
    assert!(
        all_unknown(&read(2)),
        "a manifest of another layout than the marker's reads no cell"
    );
}

#[test]
fn a_manifest_that_is_not_set_or_partial_reads_no_cell() {
    let bmp = drawn(MBP, 2, &[Some(0.42), Some(0.4), None, None]).whole();
    for state in ["waiting", "stale", "off"] {
        let cells = auras::read(&bmp, &manifest(MBP, 3, 2, state), &seen(MBP, 1.0, 1920));
        assert!(
            cells.len() == 4 && all_unknown(&cells),
            "{state}: {cells:?}"
        );
    }
    let cells = auras::read(&bmp, &manifest(MBP, 3, 2, "partial"), &seen(MBP, 1.0, 1920));
    assert_eq!(
        cells[2],
        json!({"there": false}),
        "partial: the cells made are read"
    );
}

#[test]
fn a_capture_that_does_not_fit_the_manifest_reads_no_cell() {
    // a window of another width
    let bmp = drawn(MBP, 2, &[Some(0.42), None, None, None]).whole();
    let narrower = Place { width: 1600, ..MBP };
    let cells = auras::read(
        &bmp,
        &manifest(narrower, 3, 2, "set"),
        &seen(MBP, 1.0, 1920),
    );
    assert!(all_unknown(&cells), "width 1600 in 1920: {cells:?}");
    // a new side: squares of 2 pixels for a manifest of side 1
    let one = Place { side: 1, ..MBP };
    let cells = auras::read(&bmp, &manifest(one, 3, 2, "set"), &seen(MBP, 1.0, 1920));
    assert!(all_unknown(&cells), "side 1 for squares of 2: {cells:?}");
    // a scaled capture of another side: squares of 1 game pixel for a manifest of side 2
    let bmp = drawn(MINI, 2, &[Some(0.5), None, None, None]).scaled();
    let two = Place {
        side: 2,
        width: 1920,
        ..MINI
    };
    let cells = auras::read(
        &bmp,
        &manifest(two, 3, 2, "set"),
        &seen(MINI, 4.0 / 3.0, 5120),
    );
    assert!(all_unknown(&cells), "side 2 at 4/3: {cells:?}");
}

#[test]
fn a_window_resized_in_combat_reads_no_cell_by_the_voided_marker() {
    // section 5: a re-layout in combat paints the marker's layout as 0 (no layout) from the next
    // frame, while the old manifest is still held. Round 2 of #732: 3838 in 5120 at 4/3 is too
    // close for the measured side to tell, so the marker alone refuses it
    let bmp = drawn(MINI, 0, &[Some(0.5), None, None, None]).scaled();
    let resized = Place {
        width: 3838,
        ..MINI
    };
    let cells = auras::read(
        &bmp,
        &manifest(resized, 3, 2, "set"),
        &seen(MINI, 4.0 / 3.0, 5120),
    );
    assert!(all_unknown(&cells), "3838 in 5120, marker 0: {cells:?}");
    // whole pixels: the voided marker, and the exact width too (it costs nothing)
    let bmp = drawn(MBP, 0, &[Some(0.42), Some(0.4), None, None]).whole();
    let cells = auras::read(&bmp, &manifest(MBP, 3, 2, "set"), &seen(MBP, 1.0, 1920));
    assert!(all_unknown(&cells), "marker 0 at side 2: {cells:?}");
    let bmp = drawn(MBP, 2, &[Some(0.42), Some(0.4), None, None]).whole();
    let resized = Place { width: 1916, ..MBP };
    let cells = auras::read(&bmp, &manifest(resized, 3, 2, "set"), &seen(MBP, 1.0, 1920));
    assert!(all_unknown(&cells), "1916 in 1920 at side 2: {cells:?}");
}

#[test]
fn layout_0_mod_256_is_no_layout() {
    // section 3: HelloLink never names a layout 0 mod 256; a manifest that does reads no cell,
    // even beside a marker of 0 (the voided marker)
    let bmp = drawn(MBP, 0, &[Some(0.42), Some(0.4), None, None]).whole();
    let s = seen(MBP, 1.0, 1920);
    for layout in [0, 256, 512] {
        let cells = auras::read(&bmp, &manifest(MBP, 3, layout, "set"), &s);
        assert!(all_unknown(&cells), "layout {layout}: {cells:?}");
    }
    let unframed = auras::without_frame(&manifest(MBP, 3, 2, "set"), 12.5);
    assert_eq!(
        unframed,
        json!({"generation": 3, "at": 12.5, "cells": [
            {"there": null}, {"there": null}, {"there": null}, {"there": null}
        ]}),
        "a held manifest with no frame (the search's look): every cell unknown"
    );
}

#[test]
fn a_moved_row_reads_no_cell_until_its_manifest_comes() {
    // section 10: the row moved x 0 to 200 on the MacBook Pro, the same side and width
    let moved = Place { x: 200, ..MBP };
    assert_eq!((MBP.per_row(), moved.per_row()), (9, 8));
    // the row at 200, the area still at its old place with the old marker
    let mut g = drawn(MBP, 2, &[Some(0.42), Some(0.4), None, None]);
    g.rect(0, 0, 16, 2, [40, 90, 30]);
    g.row(moved);
    let cells = auras::read(
        &g.whole(),
        &manifest(MBP, 3, 2, "set"),
        &seen(moved, 1.0, 1920),
    );
    assert!(
        all_unknown(&cells),
        "the old manifest does not fit the row's new place: {cells:?}"
    );
    // the area at its new place with the new marker, and the new manifest
    let g = drawn(moved, 3, &[Some(0.42), Some(0.4), None, None]);
    let cells = auras::read(
        &g.whole(),
        &manifest(moved, 4, 3, "set"),
        &seen(moved, 1.0, 1920),
    );
    assert!((fill(&cells[0]) - 0.42).abs() <= 0.03, "{cells:?}");
    assert_eq!(cells[2], json!({"there": false}));
}

#[test]
fn a_row_moved_away_and_back_reads_no_cell_until_the_marker_s_manifest_comes() {
    // section 10: x 0 to 200 and back to 0 within 0.2 s; the reader still holds layout 2's
    // manifest, made for x 0, which fits the row again
    let held = manifest(MBP, 3, 2, "set");
    let s = seen(MBP, 1.0, 1920);
    let mut hidden = Game::new(1920, 54);
    hidden.row(MBP);
    assert!(
        all_unknown(&auras::read(&hidden.whole(), &held, &s)),
        "the area hidden: no marker"
    );
    let shown = drawn(MBP, 4, &[Some(0.42), Some(0.4), None, None]).whole();
    assert!(
        all_unknown(&auras::read(&shown, &held, &s)),
        "the marker names layout 4, the manifest 2"
    );
    let cells = auras::read(&shown, &manifest(MBP, 5, 4, "set"), &s);
    assert!((fill(&cells[0]) - 0.42).abs() <= 0.03, "{cells:?}");
}

#[test]
fn the_marker_names_the_layout_mod_256_and_new_ids_keep_it() {
    let bmp = drawn(MBP, 2, &[Some(0.42), None, None, None]).whole();
    let s = seen(MBP, 1.0, 1920);
    let cells = auras::read(&bmp, &manifest(MBP, 3, 258, "set"), &s);
    assert!(
        (fill(&cells[0]) - 0.42).abs() <= 0.03,
        "layout 258 shows 2: {cells:?}"
    );
    // ids changed out of combat (SPELLS_CHANGED): a new generation, the same layout, read at once
    let m = manifest(MBP, 4, 2, "set");
    let cells = auras::read(&bmp, &m, &s);
    assert_eq!(cells[1], json!({"there": false}));
    assert_eq!(
        auras::block(&m, cells.clone(), 12.5),
        json!({"generation": 4, "at": 12.5, "cells": cells})
    );
}

#[test]
fn a_cell_outside_the_capture_is_not_read() {
    let bmp = drawn(MBP, 2, &[Some(0.42), Some(0.4), None, None]).whole();
    let (m, s) = (manifest(MBP, 3, 2, "set"), seen(MBP, 1.0, 1920));
    // cut on the right through cell 1 (x 208 to 408): cell 0 reads, cells 1 and 2 do not
    let cells = auras::read(&bmp.left(300), &m, &s);
    assert!((fill(&cells[0]) - 0.42).abs() <= 0.03, "{cells:?}");
    assert_eq!(cells[1], json!({"there": null}));
    assert_eq!(cells[2], json!({"there": null}));
    // cut just above the cells' middle line (line 36): the marker is there, no cell is
    let cells = auras::read(&bmp.top(36), &m, &s);
    assert!(all_unknown(&cells), "{cells:?}");
}

#[test]
fn the_fight_cells_read_by_the_same_rules() {
    // docs/specs/802.md: HelloLink's own bars, with a `value` and an empty filter. Section 4: a cast
    // that is not known is drawn dark (level 0.18), and never reads as no cast
    let cells = json!([
        {"unit": "target", "filter": "", "value": "cast", "bar": "time"},
        {"unit": "target", "filter": "", "value": "cast state", "bar": "stacks", "max": 6},
        {"unit": "target", "filter": "", "value": "health missing", "bar": "stacks", "max": 5000},
        {"unit": "pet", "filter": "", "value": "health missing", "bar": "stacks", "max": 5000},
        {"unit": "nameplate1", "filter": "", "value": "cast", "bar": "time"},
    ]);
    for (p, ratio, width) in [(MBP, 1.0, 1920), (MINI, 4.0 / 3.0, 5120)] {
        let mut v: Value = serde_json::from_str(&text(p, 3, 2, "set")).unwrap();
        v["cells"] = cells.clone();
        let m = Manifest::parse(&v.to_string()).unwrap();
        let mut g = drawn(
            p,
            2,
            &[Some(0.42), Some(4.0 / 6.0), Some(0.21), Some(0.0), None],
        );
        let (x, y) = p.cell(3);
        g.rect(x, y, 100 * p.side, 2 * p.side, [46; 3]);
        let bmp = if p.side == 1 { g.scaled() } else { g.whole() };
        let read = auras::read(&bmp, &m, &seen(p, ratio, width));
        assert!((fill(&read[0]) - 0.42).abs() <= 0.03, "{read:?}");
        assert_eq!(read[1], json!({"there": true, "stacks": 4}), "interrupted");
        let missing = read[2]["stacks"].as_f64().unwrap();
        assert!((missing - 1050.0).abs() <= 50.0, "{read:?}");
        assert_eq!(read[3], json!({"there": null}), "dark: not known");
        assert_eq!(read[4], json!({"there": false}), "black: no cast");
    }
}

#[test]
fn the_band_holds_the_area() {
    // section 7: ceil((y + top + rows x (H + G) x side) x ratio) + 1 lines, rows = 1 + ceil(4 / perRow)
    assert_eq!(
        auras::band_bottom(&manifest(MBP, 3, 2, "set"), 2.0),
        47,
        "(22 + 2 x 6 x 2) x 1 + 1"
    );
    assert_eq!(
        auras::band_bottom(&manifest(MINI, 3, 2, "set"), 4.0 / 3.0),
        33,
        "(12 + 2 x 6) x 4/3 + 1"
    );
}
