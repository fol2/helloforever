//! `/state`'s `lag` (docs/STRIP.md, section 10): how much later the last state's frame came than the quickest
//! frame of its session, by the game's own stamp (the time section). `age` starts at the reader's
//! read, so a picture that the game held before it drew it has a small `age`.
#![expect(
    clippy::unwrap_used,
    reason = "a test program: a failed unwrap in a helper is the test's failure (clippy.toml's allow-*-in-tests reaches #[test] functions only)"
)]

use hellolink::api::Api;
use serde_json::{Value, json};
use std::io::{Read, Write};
use std::net::TcpStream;
use std::thread;
use std::time::Duration;

fn present(port: u16) -> Value {
    let mut s = TcpStream::connect(("127.0.0.1", port)).unwrap();
    s.set_read_timeout(Some(Duration::from_secs(5))).unwrap();
    write!(s, "GET /state HTTP/1.0\r\nHost: 127.0.0.1:{port}\r\n\r\n").unwrap();
    let mut answer = String::new();
    s.read_to_string(&mut answer).unwrap();
    serde_json::from_str(answer.split("\r\n\r\n").nth(1).unwrap()).unwrap()
}

/// A state as the reader tells it; `ms`: the game's stamp, None for a frame with no time section.
fn state(session: u16, seq: u16, ms: Option<u32>) -> Value {
    let mut state = json!({"kind": "state", "session": session, "seq": seq, "depth": 4,
        "format": 3, "fast": {"clock": {"clock": 1}}, "levels": {}});
    if let Some(ms) = ms {
        state["fast"]["time"] = json!({ "ms": ms });
    }
    state
}

#[test]
fn a_picture_the_game_held_has_a_lag_and_a_small_age() {
    let mut api = Api::start(0, Duration::from_secs(10)).unwrap();
    let port = api.port;
    let lag = || present(port)["lag"].as_f64();

    api.tell(&state(7, 1, None));
    assert!(
        present(port).get("lag").is_none(),
        "no stamp: no `lag`, so /state is as it was"
    );

    // near the stamp's wrap at 65536 ms
    api.tell(&state(7, 2, Some(65_500)));
    assert_eq!(lag(), Some(0.0), "the first stamped frame is the quickest");

    // 0.6 s later comes a frame that the game built 0.1 s after the first: it was held 0.5 s
    thread::sleep(Duration::from_millis(600));
    api.tell(&state(7, 3, Some(64)));
    let now = present(port);
    let held = now["lag"].as_f64().unwrap();
    assert!(
        (0.49..3.0).contains(&held),
        "the game held the frame for 0.5 s ({now})"
    );
    assert!(
        now["age"].as_f64().unwrap() < 0.4,
        "and `age` does not show it ({now})"
    );

    // its stamp is 20 s after the first's, more than the time that passed: quicker than the first
    api.tell(&state(7, 4, Some((65_500 + 20_000) % 65_536)));
    assert_eq!(
        lag(),
        Some(0.0),
        "a quicker frame than every one before it is the new measure"
    );

    // an object of the next session may come before its first state: that state starts anew
    thread::sleep(Duration::from_millis(100));
    api.tell(&json!({"kind": "object", "id": 4, "format": 1, "session": 8, "text": "{}"}));
    api.tell(&state(8, 1, Some(5)));
    assert_eq!(
        lag(),
        Some(0.0),
        "another session: measured from its own frames"
    );

    api.tell(&state(8, 2, None));
    assert!(
        present(port).get("lag").is_none(),
        "a frame with no stamp after a stamped one: no `lag`, never the old one"
    );
    api.close();
}
