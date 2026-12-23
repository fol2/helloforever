//! After Ctrl-C no capture, listing or check is started (review of #666, P1 4): a Ctrl-C that
//! comes while a check ends, after its own wait, is seen where the next process would start. In
//! a test program of its own: the Ctrl-C flag is the whole process's.

use hellolink::bitmap::Want;
use hellolink::capture::{self, Colour, SearchFrom, Stream, Unrun};
use hellolink::follow::{Halt, live_stream};
use std::path::Path;
use std::process::Command;
use std::time::{Duration, Instant};

/// A program that is not there: a start that is tried says that it could not be started.
const MISSING: &str = "/nonexistent/hellolink-after-ctrl-c";

#[test]
fn after_ctrl_c_no_process_is_started() {
    capture::on_ctrl_c().unwrap();
    let pid = std::process::id().to_string();
    assert!(
        Command::new("kill")
            .args(["-INT", &pid])
            .status()
            .unwrap()
            .success()
    );
    let end = Instant::now() + Duration::from_secs(5);
    while !capture::interrupted() && Instant::now() < end {
        std::thread::sleep(Duration::from_millis(10));
    }
    assert!(capture::interrupted(), "the Ctrl-C is seen");

    let missing = vec![MISSING.to_string()];
    let ran = capture::run_limited(&missing, 3.0);
    assert!(
        matches!(ran, Err(Unrun::Interrupted)),
        "a command run to its end is not started ({ran:?})"
    );
    assert_eq!(
        capture::one_frame(&missing, 3.0).map(|_| ()),
        Err("interrupted".to_string()),
        "a capture of one frame is not started"
    );
    assert_eq!(
        Stream::start(&missing, 0.3).map(|_| ()),
        Err("interrupted".to_string()),
        "a stream is not started"
    );
    let mut start = live_stream(Want::default());
    let mut stream = start(&missing[..], 0.3);
    let first = stream.next().map(|item| item.map(|_| ()));
    assert!(
        matches!(first, Some(Err(Halt::Stop))),
        "the watch's stream is a stop, not a failure ({first:?})"
    );

    // the look from a display (#395) and the search end at their listing, with no game check
    let tool = Path::new(MISSING);
    let mut asked = 0;
    let looked = capture::look_at_window(
        tool,
        Colour::Srgb,
        None,
        None,
        &mut || {
            asked += 1;
            true
        },
        &mut |_| {},
    );
    assert!(
        matches!(&looked, Err(e) if e == "interrupted") && asked == 0,
        "the look ends at its listing ({looked:?}, {asked} game checks)"
    );
    let searched = capture::locate_in(
        tool,
        Colour::Srgb,
        SearchFrom::Window,
        None,
        &mut || {
            asked += 1;
            true
        },
        &mut |_| {},
    );
    assert!(
        matches!(&searched, Err(e) if e == "interrupted") && asked == 0,
        "the search ends at the window's listing ({searched:?}, {asked} game checks)"
    );
}
