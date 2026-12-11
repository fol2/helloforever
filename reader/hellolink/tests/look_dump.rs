//! One frame of a look at the game's window, written as a BMP when asked (docs/STRIP.md,
//! section 1). On 11 Dec 2026 the mini's reader saw no row in its own window stream, while a
//! screencapture of the same window read: the stream's frame is the proof #706 lacked. A trigger
//! file asks for one frame; the look writes it beside the trigger, in a thread so that the look
//! keeps its time, and removes the trigger (review of #707).
#![expect(
    clippy::unwrap_used,
    reason = "a test program: a failed unwrap is the test's failure"
)]

use hellolink::bitmap::Bitmap;
use hellolink::capture::{Colour, LOOK_DUMP, look_with_dump};
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};

fn frame() -> Bitmap {
    let (w, h) = (7, 3);
    let px: Vec<u8> = (0..w * h)
        .flat_map(|i| {
            let i = u8::try_from(i).unwrap();
            [i, i.wrapping_mul(3), i.wrapping_mul(7), 255]
        })
        .collect();
    Bitmap::from_bgra(w, h, &px).unwrap()
}

/// The BMPs written in `dir` (a file still under its dot name is not one).
fn written(dir: &Path) -> Vec<PathBuf> {
    std::fs::read_dir(dir)
        .unwrap()
        .map(|e| e.unwrap().path())
        .filter(|p| p.extension().is_some_and(|e| e == "bmp"))
        .filter(|p| !p.file_name().unwrap().to_string_lossy().starts_with('.'))
        .collect()
}

#[test]
fn a_look_writes_one_frame_when_asked() {
    let dir = std::env::temp_dir().join(format!("hellolink-look-dump-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).unwrap();
    let frame = frame();
    let mut looks = 0;
    let mut look = || {
        // two frames a look: the top 64 lines, then the whole display; the double gives the
        // frame first, then its top 2 lines, so the file shows which was kept (review, round 2)
        let mut one = |_: &[String]| {
            looks += 1;
            Ok(Some(match looks % 2 {
                1 => frame.clone(),
                _ => frame.top(2),
            }))
        };
        look_with_dump(
            Path::new("tool"),
            Colour::Srgb,
            &[(0, 7, 3)],
            &mut one,
            &mut |_| {},
            Some(&dir),
        )
        .unwrap()
        .unwrap_err();
    };

    look();
    assert_eq!(
        std::fs::read_dir(&dir).unwrap().count(),
        0,
        "no trigger, no file"
    );

    std::fs::write(dir.join(LOOK_DUMP), b"").unwrap();
    look();
    assert!(!dir.join(LOOK_DUMP).exists(), "the look took the trigger");
    let end = Instant::now() + Duration::from_secs(10);
    while written(&dir).is_empty() && Instant::now() < end {
        std::thread::sleep(Duration::from_millis(20));
    }
    let files = written(&dir);
    assert_eq!(files.len(), 1, "one frame a trigger: {files:?}");
    let back = Bitmap::new(&std::fs::read(&files[0]).unwrap()).unwrap();
    assert_eq!((back.width, back.height), (frame.width, frame.height));
    for y in 0..3 {
        for x in 0..7 {
            let (x, y) = (f64::from(x), f64::from(y));
            assert_eq!(back.rgb(x, y), frame.rgb(x, y), "the pixel at {x}, {y}");
        }
    }

    look();
    assert_eq!(
        written(&dir).len(),
        1,
        "the trigger was used: no second frame"
    );
    assert_eq!(looks, 6, "each look took its two frames");
    std::fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn a_bitmap_with_no_lines_is_no_bmp() {
    assert!(frame().top(0).to_bmp().is_err());
}
