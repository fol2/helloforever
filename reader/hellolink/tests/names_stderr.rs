//! `--names` with a names file and a stderr that cannot be written, as on a full disk (review of
//! #858): the API goes on. The test runs itself as a child, whose stderr is a pipe with no reader:
//! a print in the test's own process goes to the harness, not to stderr.

use hellolink::api::Api;
use serde_json::json;
use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::time::Duration;

const CHILD: &str = "HELLOLINK_TEST_NAMES_CHILD";

#[test]
fn names_and_a_note_that_cannot_be_written_do_not_end_the_reader() {
    let folder = PathBuf::from(env!("CARGO_TARGET_TMPDIR")).join("names-stderr");
    if std::env::var_os(CHILD).is_none() {
        std::fs::create_dir_all(&folder).unwrap();
        let (read, write) = std::io::pipe().unwrap();
        drop(read);
        let status = Command::new(std::env::current_exe().unwrap())
            .args(["--exact", "--nocapture"])
            .arg("names_and_a_note_that_cannot_be_written_do_not_end_the_reader")
            .env(CHILD, "1")
            .stdout(Stdio::null())
            .stderr(write)
            .status()
            .unwrap();
        assert!(status.success(), "the child ended with {status}");
        return;
    }
    let mut api = Api::start(0, Duration::from_millis(200)).unwrap();
    api.keep_names(&folder.join("names.json")).unwrap();
    std::fs::remove_dir_all(&folder).unwrap(); // no file can be written there now
    api.tell(&json!({"kind": "object", "id": 25, "format": 0, "text": r#"{"C:740": ["Whelp", 1]}"#, "session": 7}));
    api.tell(&json!({"kind": "state", "session": 7, "seq": 2, "format": 2}));
    let snap = api.snapshot();
    assert_eq!(snap["state"]["seq"], 2, "{snap}");
    assert_eq!(snap["names"]["C:740"], json!(["Whelp", 1]), "{snap}");
    api.close();
}
