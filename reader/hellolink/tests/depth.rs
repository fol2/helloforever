//! `hellolink depth`: the rows of `/hlink probe depth` (HelloLink/HelloLink.lua, `probeDepth`)
//! read from a screenshot (#213, step 4). The rows are drawn here from that Lua code, on the
//! noisy background of `render`, not by the reader's own code.
#![allow(
    clippy::unwrap_used,
    clippy::expect_used,
    clippy::panic,
    clippy::cast_possible_truncation,
    clippy::cast_sign_loss,
    clippy::cast_lossless,
    reason = "test program: a failed unwrap or a panic is the test's failure, and a cast makes a test value; clippy.toml's allow-*-in-tests reaches #[test] functions only, not their helpers"
)]

use hellolink::bitmap::{Bitmap, render};
use hellolink::depth::{Measure, probe_depth};
use std::path::PathBuf;
use std::process::Command;

const LINE: usize = 256;
const PATTERN: usize = 240;

/// The squares of `probeDepth(levels, px, lines)`, as (red, green, blue) from 0 to 1, in order.
fn probe_colours(levels: u32, lines: u32) -> Vec<Option<[f64; 3]>> {
    let digit = |d: u32| {
        [
            (d >= 4) as u32 as f64,
            (d % 4 >= 2) as u32 as f64,
            (d % 2) as f64,
        ]
    };
    let l = (levels - 1) as f64;
    let symbol = |i: u32| {
        [
            (i / (levels * levels)) as f64 / l,
            (i / levels % levels) as f64 / l,
            (i % levels) as f64 / l,
        ]
    };
    let mut out: Vec<Option<[f64; 3]>> = [2, 1, 7, 0, 6, 3, 5, 4]
        .iter()
        .map(|&d| Some(digit(d)))
        .collect();
    out.push(Some(digit(levels / 8 + 2 * (lines - 1))));
    out.push(Some(digit(levels % 8)));
    let symbols = levels.pow(3);
    out.extend((0..symbols).map(|i| Some(symbol(i))));
    // with lines, the pattern starts a line of its own (the rest of the palette's line not drawn)
    while lines > 1 && !out.len().is_multiple_of(LINE) {
        out.push(None);
    }
    let mut state = levels;
    for _ in 0..if lines == 1 {
        PATTERN
    } else {
        lines as usize * LINE
    } {
        state = (state * 75 + 74) % 65537;
        out.push(Some(symbol(state % symbols)));
    }
    out
}

/// The cells file of the probe's rows at (x, y), `bend` applied to every colour of the rows.
fn cells(levels: u32, px: usize, x: usize, y: usize, bend: fn([f64; 3]) -> [f64; 3]) -> String {
    cells_of(levels, 1, px, x, y, bend, None)
}

/// The same for `lines`, with the squares of screen line `bent_line` (from the probe's top) bent
/// instead of all of them, when given.
fn cells_of(
    levels: u32,
    lines: u32,
    px: usize,
    x: usize,
    y: usize,
    bend: fn([f64; 3]) -> [f64; 3],
    bent_line: Option<usize>,
) -> String {
    cells_by(levels, lines, px, x, y, &|i, c| {
        if bent_line.is_none_or(|l| l == i / LINE) {
            bend(c)
        } else {
            c
        }
    })
}

/// The same with `f` given each square's place in the probe's rows and its colour.
fn cells_by(
    levels: u32,
    lines: u32,
    px: usize,
    x: usize,
    y: usize,
    f: &dyn Fn(usize, [f64; 3]) -> [f64; 3],
) -> String {
    probe_colours(levels, lines)
        .into_iter()
        .enumerate()
        .filter_map(|(i, c)| c.map(|c| (i, c)))
        .map(|(i, c)| {
            let [r, g, b] = f(i, c);
            format!(
                "{} {} {px} {px} {r:.6} {g:.6} {b:.6}\n",
                x + i % LINE * px,
                y + i / LINE * px
            )
        })
        .collect()
}

/// A screenshot of the probe's rows at (x, y), `bend` applied to every colour of the rows.
fn shot(levels: u32, px: usize, x: usize, y: usize, bend: fn([f64; 3]) -> [f64; 3]) -> Bitmap {
    let cells = cells(levels, px, x, y, bend);
    Bitmap::new(&render(&cells, 1.0, 0, 0, 2560, 200).unwrap()).unwrap()
}

fn same(c: [f64; 3]) -> [f64; 3] {
    c
}

/// Every channel to the nearest of four levels: 8 levels a channel come back as pairs.
fn four_levels(c: [f64; 3]) -> [f64; 3] {
    c.map(|v| (v * 3.0).round() / 3.0)
}

#[test]
fn four_levels_at_two_pixels_read_with_none_wrong() {
    let d = probe_depth(&shot(4, 2, 300, 80, same)).unwrap();
    assert_eq!(
        (
            d.levels,
            d.px,
            d.wrong,
            d.of,
            d.apart,
            d.lines,
            d.wrong_by_line
        ),
        (4, 2, 0, 240, 85, 1, vec![0, 0])
    );
}

#[test]
fn eight_levels_at_one_pixel_read_with_none_wrong() {
    let d = probe_depth(&shot(8, 1, 7, 40, same)).unwrap();
    assert_eq!((d.levels, d.px, d.wrong, d.apart), (8, 1, 0, 36));
}

#[test]
fn colours_the_screen_cannot_tell_apart_are_counted_wrong() {
    let d = probe_depth(&shot(8, 2, 300, 80, four_levels)).unwrap();
    assert_eq!((d.levels, d.px), (8, 2));
    assert_eq!(d.apart, 0, "colours that came back the same are 0 apart");
    assert!(d.wrong > 0, "{d:?}");
}

#[test]
fn an_image_with_no_probe_row_gives_none() {
    let blank = Bitmap::new(&render("", 1.0, 0, 0, 2560, 200).unwrap()).unwrap();
    assert_eq!(probe_depth(&blank), None);
}

#[test]
fn the_command_prints_a_line_an_image_and_fails_when_none_has_a_row() {
    let dir = PathBuf::from(env!("CARGO_TARGET_TMPDIR"));
    let (with, without) = (dir.join("depth-with.bmp"), dir.join("depth-without.bmp"));
    let cells = cells(4, 2, 300, 80, same);
    std::fs::write(&with, render(&cells, 1.0, 0, 0, 2560, 200).unwrap()).unwrap();
    std::fs::write(&without, render("", 1.0, 0, 0, 2560, 200).unwrap()).unwrap();
    let run = |files: &[&PathBuf]| {
        Command::new(env!("CARGO_BIN_EXE_hellolink"))
            .arg("depth")
            .args(files)
            .output()
            .unwrap()
    };
    let out = run(&[&with, &without]);
    assert!(
        out.status.success(),
        "{}",
        String::from_utf8_lossy(&out.stderr)
    );
    let lines: Vec<serde_json::Value> = String::from_utf8(out.stdout)
        .unwrap()
        .lines()
        .map(|l| serde_json::from_str(l).unwrap())
        .collect();
    assert_eq!(lines.len(), 2);
    assert_eq!(lines[0]["levels"], 4);
    assert_eq!(lines[0]["wrong"], 0);
    assert_eq!(lines[0]["image"], with.to_str().unwrap());
    assert_eq!(lines[1]["row"], false);
    let out = run(&[&without]);
    assert!(!out.status.success(), "no image had a row");
}

fn image(cells: &str, scale: f64) -> Bitmap {
    Bitmap::new(&render(cells, scale, 0, 0, 2560, 200).unwrap()).unwrap()
}

#[test]
fn a_row_whose_squares_are_not_whole_pixels_is_not_read() {
    // drawn at 2.5 pixels a square: the finder's runs are 2 and 3 pixels
    assert_eq!(probe_depth(&image(&cells(4, 2, 300, 80, same), 1.25)), None);
}

#[test]
fn a_finder_cut_short_on_the_left_is_not_read() {
    // the first finder square is 1 pixel wide: the row is not whole
    let mut lines: Vec<String> = cells(4, 2, 300, 80, same)
        .lines()
        .map(String::from)
        .collect();
    lines[0] = lines[0].replacen("300 80 2 2", "301 80 1 2", 1);
    assert_eq!(probe_depth(&image(&(lines.join("\n") + "\n"), 1.0)), None);
}

#[test]
fn level_digits_out_of_2_to_8_are_not_a_row() {
    // the two level digits say 1 and 1: 9 levels, which the probe never draws
    let mut lines: Vec<String> = cells(8, 2, 300, 80, same)
        .lines()
        .map(String::from)
        .collect();
    for i in [8, 9] {
        let v: Vec<&str> = lines[i].split_whitespace().collect();
        lines[i] = format!("{} {} {} {} 0 0 1", v[0], v[1], v[2], v[3]);
    }
    assert_eq!(probe_depth(&image(&(lines.join("\n") + "\n"), 1.0)), None);
}

#[test]
fn the_strip_with_health_near_half_is_not_taken_for_the_probe() {
    use hellolink::strip1::{pack_fast, pack_frame, row_colours};
    // the strip's first level square is 4 at 50 % health: its squares 1 to 8 then show the
    // probe's finder (the strip's turned by one place)
    let frame = pack_frame(4711, 1, 10, &pack_fast(&[("clock", &[("clock", 1)])]), None).unwrap();
    let strip: String = row_colours(4711, 4, [Some(0.5), Some(1.0), None, None], &frame)
        .iter()
        .enumerate()
        .map(|(i, [r, g, b])| format!("{} 10 2 2 {r:.6} {g:.6} {b:.6}\n", 2 + i * 2))
        .collect();
    let both = strip + &cells(4, 2, 0, 80, same);
    let d = probe_depth(&image(&both, 1.0)).unwrap();
    assert_eq!((d.levels, d.px, d.wrong, d.apart), (4, 2, 0, 85));
}

#[test]
fn a_top_line_with_an_edge_pixel_off_is_still_the_top() {
    // the top left pixel of the first finder square is black: the top line does not match whole
    let cells = cells(4, 2, 300, 80, same) + "300 80 1 1 0 0 0\n";
    let d = probe_depth(&image(&cells, 1.0)).unwrap();
    assert_eq!((d.levels, d.wrong), (4, 0));
}

#[test]
fn a_display_that_moves_the_levels_still_reads_from_the_palette() {
    // every level moved, as a display does (sent 85 came back 70 on this one): a fixed table
    // would name squares wrong, the palette as read does not
    let d = probe_depth(&shot(4, 2, 300, 80, |c| c.map(|v| 0.1 + v * 0.6))).unwrap();
    assert_eq!(d.wrong, 0);
    assert!(d.apart < 85, "{d:?}");
}

#[test]
fn the_command_refuses_an_unknown_option_and_names_a_bad_image() {
    let dir = PathBuf::from(env!("CARGO_TARGET_TMPDIR"));
    let (good, bad) = (dir.join("depth-option.bmp"), dir.join("depth-bad.bmp"));
    std::fs::write(
        &good,
        render(&cells(4, 2, 300, 80, same), 1.0, 0, 0, 2560, 200).unwrap(),
    )
    .unwrap();
    std::fs::write(&bad, b"not a bitmap").unwrap();
    let out = Command::new(env!("CARGO_BIN_EXE_hellolink"))
        .args(["depth", "--typo=1", good.to_str().unwrap()])
        .output()
        .unwrap();
    assert!(!out.status.success());
    let out = Command::new(env!("CARGO_BIN_EXE_hellolink"))
        .args(["depth", bad.to_str().unwrap()])
        .output()
        .unwrap();
    assert!(!out.status.success());
    let err = String::from_utf8_lossy(&out.stderr);
    assert!(err.contains("depth-bad.bmp"), "{err}");
}

/// Every channel the other way round: a square read as another colour.
fn inverted(c: [f64; 3]) -> [f64; 3] {
    c.map(|v| 1.0 - v)
}

#[test]
fn four_lanes_at_one_pixel_read_with_none_wrong_and_say_each_line() {
    let cells = cells_of(4, 4, 1, 7, 40, same, None);
    let d =
        probe_depth(&Bitmap::new(&render(&cells, 1.0, 0, 0, 2560, 200).unwrap()).unwrap()).unwrap();
    // the pattern starts the line after the palette's and fills 4 lines exactly
    assert_eq!(
        (
            d.levels,
            d.px,
            d.lines,
            d.of,
            d.wrong,
            d.wrong_by_line.clone()
        ),
        (4, 1, 4, 1024, 0, vec![0, 0, 0, 0])
    );
}

#[test]
fn a_lane_read_wrong_is_named_by_its_line() {
    let cells = cells_of(4, 4, 1, 7, 40, inverted, Some(2));
    let d =
        probe_depth(&Bitmap::new(&render(&cells, 1.0, 0, 0, 2560, 200).unwrap()).unwrap()).unwrap();
    assert_eq!(d.lines, 4);
    // screen line 2 from the probe's top is the pattern's second line
    assert!(d.wrong_by_line[1] > 200, "{d:?}");
    assert_eq!(
        (
            d.wrong_by_line.len(),
            d.wrong_by_line[0],
            d.wrong_by_line[2],
            d.wrong_by_line[3]
        ),
        (4, 0, 0, 0)
    );
}

// The ramp's measures (docs/specs/232.md, part C, "The computed palette", "Measure first" 1).

/// How many of the 240 pattern squares of `levels` have all three levels in `set`: the probe's
/// pattern counted here, apart from the reader's code.
fn pattern_in(levels: u32, set: &[u32]) -> usize {
    let mut state = levels;
    (0..PATTERN)
        .filter(|_| {
            state = (state * 75 + 74) % 65537;
            let i = state % levels.pow(3);
            [i / (levels * levels), i / levels % levels, i % levels]
                .iter()
                .all(|k| set.contains(k))
        })
        .count()
}

fn measure(levels: Vec<u32>, pattern: usize, ramp_wrong: usize, gap: i32, leak: i32) -> Measure {
    Measure {
        levels,
        pattern,
        wrong: 0,
        ramp_wrong,
        gap,
        leak,
    }
}

#[test]
fn a_ramp_at_exact_values_names_every_square_and_each_floor_has_its_levels() {
    let d = probe_depth(&shot(4, 2, 300, 80, same)).unwrap();
    assert_eq!(
        d.measure(&[0, 1, 2, 3]),
        measure(vec![0, 1, 2, 3], 240, 0, 85, 0)
    );
    assert_eq!(
        d.floors(),
        vec![
            measure(vec![1, 2, 3], pattern_in(4, &[1, 2, 3]), 0, 85, 0),
            measure(vec![2, 3], pattern_in(4, &[2, 3]), 0, 85, 0),
        ]
    );
    // 8 levels drawn at 0, 36, 73, 109, 146, 182, 219, 255: the smallest step is 36
    let d = probe_depth(&shot(8, 1, 7, 40, same)).unwrap();
    assert_eq!(
        (d.measure(&[0, 1, 2, 3, 4, 5, 6, 7]).gap, d.floors().len()),
        (36, 6)
    );
}

/// Green near black lifted when blue is strong and red weak, as on the screen of 22 Nov 2026
/// (up to 46 of 255).
fn lifted(c: [f64; 3]) -> [f64; 3] {
    let [r, g, b] = c;
    if b >= 0.6 && r <= 0.4 {
        [r, g.max(0.18), b]
    } else {
        c
    }
}

#[test]
fn a_lifted_channel_makes_leak_large_and_a_floor_above_the_lift_removes_it() {
    let d = probe_depth(&shot(4, 2, 300, 80, lifted)).unwrap();
    // the blue ramp squares 2 and 3 have green at 46, not 0
    let all = d.measure(&[0, 1, 2, 3]);
    assert_eq!((all.gap, all.leak, all.wrong), (85, 46, 0), "{all:?}");
    // the drawn palette is lifted too and names them; the ramp says green level 1
    assert!(all.ramp_wrong > 0, "{all:?}");
    assert_eq!(
        d.floors()[0],
        measure(vec![1, 2, 3], pattern_in(4, &[1, 2, 3]), 0, 85, 0)
    );
}

#[test]
fn a_square_exactly_between_two_levels_takes_the_lower() {
    // the levels come back at 0, 80, 160, 240; every pattern square with red at level 1 comes
    // back at 120, as near to level 2 as to level 1
    let first = 10 + 64;
    let tie = |i: usize, c: [f64; 3]| {
        let [r, g, b] = c.map(|v| v * 240.0 / 255.0);
        let r = if i >= first && (c[0] * 3.0).round() == 1.0 {
            120.0 / 255.0
        } else {
            r
        };
        [r, g, b]
    };
    let cells = cells_by(4, 1, 2, 300, 80, &tie);
    let d = probe_depth(&image(&cells, 1.0)).unwrap();
    assert_eq!(
        d.measure(&[0, 1, 2, 3]),
        measure(vec![0, 1, 2, 3], 240, 0, 80, 0)
    );
}

#[test]
fn the_command_prints_the_ramp_the_floors_and_a_given_list() {
    let dir = PathBuf::from(env!("CARGO_TARGET_TMPDIR"));
    let (eight, four) = (dir.join("depth-ramp-8.bmp"), dir.join("depth-ramp-4.bmp"));
    let shot = |levels, px| render(&cells(levels, px, 7, 40, same), 1.0, 0, 0, 2560, 200).unwrap();
    std::fs::write(&eight, shot(8, 1)).unwrap();
    std::fs::write(&four, shot(4, 2)).unwrap();
    let run = |args: &[&str]| {
        Command::new(env!("CARGO_BIN_EXE_hellolink"))
            .arg("depth")
            .args(args)
            .output()
            .unwrap()
    };
    let out = run(&[
        "--levels",
        "2,4,6,7",
        eight.to_str().unwrap(),
        four.to_str().unwrap(),
    ]);
    assert!(
        out.status.success(),
        "{}",
        String::from_utf8_lossy(&out.stderr)
    );
    let lines: Vec<serde_json::Value> = String::from_utf8(out.stdout)
        .unwrap()
        .lines()
        .map(|l| serde_json::from_str(l).unwrap())
        .collect();
    let e = &lines[0];
    // the fields of before stay
    assert_eq!(
        (e["levels"].as_u64(), e["wrong"].as_u64()),
        (Some(8), Some(0))
    );
    assert_eq!(
        (&e["rampWrong"], &e["gap"], &e["leak"]),
        (
            &serde_json::json!(0),
            &serde_json::json!(36),
            &serde_json::json!(0)
        )
    );
    let floors = e["floors"].as_array().unwrap();
    assert_eq!(floors.len(), 6);
    assert_eq!(floors[0]["floor"], 1);
    assert_eq!(
        floors[0]["levels"],
        serde_json::json!([1, 2, 3, 4, 5, 6, 7])
    );
    assert_eq!(floors[5]["levels"], serde_json::json!([6, 7]));
    let set = [2, 4, 6, 7];
    assert_eq!(
        e["given"],
        serde_json::json!({"levels": set, "pattern": pattern_in(8, &set), "wrong": 0,
            "rampWrong": 0, "gap": 36, "leak": 0})
    );
    // 4 levels have no level 6 or 7: no measure for the list
    assert_eq!(lines[1]["given"], serde_json::Value::Null);
    assert_eq!(lines[1]["floors"].as_array().unwrap().len(), 2);
    // a list must rise and have two levels at least
    for bad in ["4,2", "3", "2,2,5", "2,x"] {
        let out = run(&["--levels", bad, eight.to_str().unwrap()]);
        assert!(!out.status.success(), "--levels {bad}");
    }
}

#[test]
fn a_set_of_levels_is_named_by_its_own_palette_colours_only() {
    // 8 levels come back as pairs (0 and 1, 2 and 3, ...): over all levels squares are named
    // wrong, over the levels 1, 3, 5 and 7 none is, by the drawn palette or by the ramp
    let d = probe_depth(&shot(8, 2, 300, 80, four_levels)).unwrap();
    assert!(d.wrong > 0, "{d:?}");
    let set = [1, 3, 5, 7];
    assert_eq!(
        d.measure(&set),
        measure(set.to_vec(), pattern_in(8, &set), 0, 85, 0)
    );
}
