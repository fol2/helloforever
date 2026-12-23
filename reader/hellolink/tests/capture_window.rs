//! The capture tool's `--window` takes the game's own window, never a menu window of the game.
//! Seen on 4 Dec 2026 on the MacBook Pro: the game had an off-screen window at the popup-menu
//! level (layer 101, 2333 x 3057 points), larger than its own window (layer 0, 1920 x 1080). The
//! tool took the largest window, got no frame from it in 15 s, and the reader read display 0
//! from 18:19 on, with no trade area. CI runs on Linux, with no ScreenCaptureKit, so this reads the tool's window filter.

#[test]
fn the_window_filter_keeps_only_windows_at_the_normal_level() {
    let path = concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/../../tools/strip_capture.swift"
    );
    let source = std::fs::read_to_string(path).expect("the capture tool's source");
    let filter: Vec<&str> = source
        .lines()
        .filter(|line| line.contains("content.windows.filter"))
        .collect();
    assert_eq!(filter.len(), 1, "one window filter in the tool: {filter:?}");
    assert!(
        filter[0].contains("$0.windowLayer == 0"),
        "the window filter takes a window at any level (a menu window can be the largest): {}",
        filter[0].trim()
    );
    // of those windows, the largest of the process that `--pid` names (the rule itself:
    // tests/strip_capture_rules_test.swift)
    assert!(
        source.contains("ofProcess(theirs, pid: processOf)"),
        "the tool applies the process rule to its filtered windows"
    );
}
