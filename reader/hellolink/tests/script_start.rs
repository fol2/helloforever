//! A script that a test writes and runs at once starts, while other threads of the same test
//! program start processes too. CI, 20 Nov 2026 (PR #214): "could not be started: Text file
//! busy (os error 26)" for a script `tests/processes/capture.rs` had just written.
#![allow(
    clippy::unwrap_used,
    clippy::expect_used,
    clippy::panic,
    clippy::cast_possible_truncation,
    clippy::cast_sign_loss,
    clippy::cast_lossless,
    reason = "test program: a failed unwrap or a panic is the test's failure, and a cast makes a test value; clippy.toml's allow-*-in-tests reaches #[test] functions only, not their helpers"
)]

#[path = "common/mod.rs"]
mod common;

use std::fs;
use std::path::Path;
use std::process::Command;
use std::thread;

const THREADS: usize = 8;
const EACH: usize = 40;

#[test]
fn scripts_written_while_other_threads_start_processes_all_start() {
    let dir = Path::new(env!("CARGO_TARGET_TMPDIR")).join("script-start");
    let _ = fs::remove_dir_all(&dir);
    fs::create_dir_all(&dir).unwrap();
    let busy: usize = thread::scope(|s| {
        let runs: Vec<_> = (0..THREADS)
            .map(|t| {
                let dir = &dir;
                s.spawn(move || {
                    let mut busy = 0;
                    for i in 0..EACH {
                        let path = dir.join(format!("s{t}-{i}"));
                        common::executable(&path, "#!/bin/sh\nexit 0\n");
                        // spawn alone, so ETXTBSY is told apart from the run's end
                        match Command::new(&path).spawn() {
                            Err(e) if e.raw_os_error() == Some(26) => busy += 1,
                            Err(e) => panic!("{path:?} did not start: {e}"),
                            Ok(child) => {
                                let ok = common::wait_within(child, 10.0);
                                assert!(ok.success(), "{path:?} did not exit 0");
                            }
                        }
                    }
                    busy
                })
            })
            .collect();
        runs.into_iter().map(|r| r.join().unwrap()).sum()
    });
    assert_eq!(
        busy,
        0,
        "{busy} of {} scripts were busy (ETXTBSY) when they were started",
        THREADS * EACH
    );
}
