//! The checks of tests/hellolink_strip_test.py (deleted in #195 step 3c) that read no depth
//! probe: the bitmap refuses what is not one, and the screenshot fall-back leaves nothing
//! behind. The depth probe itself was the spike's measurement and was not ported (#195).
#![expect(
    clippy::unwrap_used,
    clippy::cast_possible_truncation,
    reason = "a test program: a failed unwrap in a helper is the test's failure (clippy.toml's allow-*-in-tests reaches #[test] functions only), and each cast makes a small test value"
)]

use hellolink::bitmap::{Bitmap, render};
use hellolink::capture::Screencapture;
use std::cell::RefCell;
use std::fs;
use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};
use std::rc::Rc;

/// A rendered image of some squares on the renderer's noisy background, 1400 x 300.
#[expect(
    clippy::cast_lossless,
    reason = "a test value: the cast widens without loss"
)]
fn shot() -> Vec<u8> {
    let cells: String = (0..40)
        .map(|i| {
            format!(
                "{} 0 6 6 {} {} {}\n",
                i * 6,
                (i & 4 != 0) as u8,
                (i & 2 != 0) as u8,
                i & 1
            )
        })
        .collect();
    render(&cells, 2.0, 40, 60, 1400, 300).unwrap()
}

#[test]
fn a_bitmap_refuses_what_is_not_one() {
    let whole = shot();
    assert_eq!(
        Bitmap::new(&whole).map(|b| b.width).ok(),
        Some(1400),
        "a rendered image is a bitmap the reader takes"
    );
    let at = |offset: usize, value: [u8; 4]| {
        let mut b = whole.clone();
        b[offset..offset + 4].copy_from_slice(&value);
        b
    };
    let past = ((whole.len() + 1000) as u32).to_le_bytes();
    let cases: [(&str, Vec<u8>); 5] = [
        ("a header with no pixels is refused", whole[..138].to_vec()),
        (
            "a file cut short is refused",
            whole[..whole.len() / 2].to_vec(),
        ),
        ("a pixel offset past the file is refused", at(10, past)),
        (
            "an absurd width is refused",
            at(18, 2_000_000_000i32.to_le_bytes()),
        ),
        ("fifty-three bytes are not a BMP", whole[..53].to_vec()),
    ];
    for (name, data) in cases {
        assert!(Bitmap::new(&data).is_err(), "{name}");
    }
}

/// A turn of the screenshot fall-back whose `screencapture` writes `image` to each path it is
/// given, after `before` has run on the turn's folder. The folder is given back.
fn turn(image: Vec<u8>, before: impl Fn(&Path) + 'static) -> (Result<usize, String>, PathBuf) {
    let folder = Rc::new(RefCell::new(PathBuf::new()));
    let seen = folder.clone();
    let mut frames = Screencapture::new(Box::new(move |command: &[String]| {
        for path in command.iter().filter(|w| w.ends_with(".bmp")) {
            fs::write(path, &image).unwrap();
            *seen.borrow_mut() = Path::new(path).parent().unwrap().to_path_buf();
        }
        before(&seen.borrow());
        Ok(())
    }));
    let got = frames
        .turn(&mut |_| {})
        .map(|b| b.map_or(0, |b| b.width))
        .map_err(|e| format!("{e:?}"));
    let folder = folder.borrow().clone();
    (got, folder)
}

#[test]
fn a_screenshot_is_handed_on_and_deleted() {
    let (got, folder) = turn(shot(), |_| {});
    assert_eq!(
        got,
        Ok(1400),
        "on_screen hands each screenshot to the reader"
    );
    assert!(!folder.exists(), "and leaves no screenshot behind");
    // a folder in the turn's folder that keeps its file: the turn's folder cannot be deleted
    let (got, folder) = turn(shot(), |dir| {
        let locked = dir.join("locked");
        fs::create_dir(&locked).unwrap();
        fs::write(locked.join("kept"), "x").unwrap();
        fs::set_permissions(&locked, fs::Permissions::from_mode(0o500)).unwrap();
    });
    let _ = fs::set_permissions(folder.join("locked"), fs::Permissions::from_mode(0o700));
    let _ = fs::remove_dir_all(&folder);
    assert!(
        got.is_err(),
        "a screenshot that cannot be deleted is an error, not a success ({got:?})"
    );
}

// --- #409: the pipe's two headers, HLC1 and HLC2, and the layout record ---

#[path = "common/mod.rs"]
mod common;

/// One record of a capture pipe: `magic`, width, height, and for HLC2 flags, display_ns and order.
fn record(magic: &[u8; 4], width: u32, height: u32, extra: Option<(u32, u64, u64)>) -> Vec<u8> {
    let mut out = magic.to_vec();
    out.extend(width.to_le_bytes());
    out.extend(height.to_le_bytes());
    if let Some((flags, display_ns, order)) = extra {
        out.extend(flags.to_le_bytes());
        out.extend(display_ns.to_le_bytes());
        out.extend(order.to_le_bytes());
    }
    out
}

#[test]
fn hlc2_decodes_as_hlc1_and_a_layout_record_is_its_own_item() {
    use common::{LEVELS, WIDE, capture, frame};
    use hellolink::bitmap::{Want, frames_from, frames_kept};
    use hellolink::strip1::read_row;
    let mut pixels = capture(4711, 4, LEVELS, &frame(7), None, WIDE);
    // an alpha byte that is not 255: kept as received, never read for the row
    pixels[3] = 200;
    let mut one = record(b"HLC1", WIDE as u32, 4, None);
    one.extend(&pixels);
    let mut two = record(
        b"HLC2",
        WIDE as u32,
        4,
        Some((0, 123_456_789, 1_765_031_234_567)),
    );
    two.extend(&pixels);
    let layout = record(b"HLC2", 0, 0, Some((1, 0, 0)));
    let pipe: Vec<u8> = [one.clone(), layout.clone(), two.clone(), one.clone()].concat();
    let items: Vec<_> = frames_from(&pipe[..]).collect();
    assert_eq!(items.len(), 4, "four records, four items ({items:?})");
    let items: Vec<_> = items.into_iter().map(Result::unwrap).collect();
    let row = |i: usize| read_row(&items[i], None).and_then(|r| r.frame);
    assert!(row(0).is_some(), "HLC1 still decodes");
    assert_eq!(
        row(2),
        row(0),
        "HLC2 gives the same frame as HLC1 of the same pixels"
    );
    assert_eq!(row(3), row(0), "and the pipe stays in step after it");
    assert!(
        !items[0].is_layout() && !items[0].head().unwrap().hlc2,
        "an HLC1 frame is no layout record"
    );
    assert!(
        items[1].is_layout() && (items[1].width, items[1].height) == (0, 0),
        "a layout record is an item of its own, with no pixels"
    );
    let head = items[2].head().unwrap();
    assert_eq!(
        (head.hlc2, head.flags, head.display_ns, head.order),
        (true, 0, 123_456_789, 1_765_031_234_567),
        "the HLC2 header's fields travel with the bitmap"
    );
    // review of #618, round 2: no raw bytes kept on any bitmap unless GET /band asked lately
    assert!(
        items.iter().all(|i| i.head().unwrap().received.is_empty()),
        "no GET /band: no bitmap keeps its raw bytes"
    );
    let want = Want::default();
    assert!(!want.on(), "never asked: off");
    assert!(!want.ask(), "the first ask finds no frame kept");
    assert!(want.on(), "on for 5 s from the ask");
    let items: Vec<_> = frames_kept(&pipe[..], want).map(Result::unwrap).collect();
    let head = items[2].head().unwrap();
    assert_eq!(head.received, two, "every byte as received, alpha kept");
    let mut taken = items[0].clone();
    assert_eq!(
        taken.take_received(),
        Some(one),
        "HLC1's bytes as received too"
    );
    assert_eq!(taken.take_received(), None, "taken once");
    let bad = record(b"HLC2", 2, 1, Some((1, 0, 0)));
    assert!(
        frames_from(&bad[..]).next().unwrap().is_err(),
        "a layout record with a size is refused: the pipe would lose its step"
    );
}

/// Review of #656, round 2: a cell whose left edge saturates still keeps its right edge, as on
/// main, so the clip paints column 0 of row 0.
#[test]
fn a_cell_whose_left_edge_saturates_keeps_its_right_edge() {
    let bmp = Bitmap::new(&render("-1e20 0 1e20 1 1 0 0", 1.0, 1, 0, 800, 300).unwrap()).unwrap();
    assert_eq!(
        bmp.rgb(0.0, 0.0),
        Some([255, 0, 0]),
        "pixel (0,0) is red, as on main"
    );
    assert_ne!(
        bmp.rgb(1.0, 0.0),
        Some([255, 0, 0]),
        "the right edge is 1: pixel (1,0) is not painted"
    );
}
