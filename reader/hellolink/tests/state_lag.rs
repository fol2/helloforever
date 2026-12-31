//! `/state`'s `lag` (docs/STRIP.md, section 10): how much later the last state's frame came than the quickest
//! frame of its session, by the game's own stamp (the time section). `age` starts at the reader's
//! read, so a picture that the game held before it drew it has a small `age`.
#![expect(
    clippy::unwrap_used,
    reason = "a test program: a failed unwrap in a helper is the test's failure (clippy.toml's allow-*-in-tests reaches #[test] functions only)"
)]

use hellolink::api::{Api, Quickest};
use serde_json::{Value, json};
use std::io::{Read, Write};
use std::net::TcpStream;
use std::thread;
use std::time::{Duration, Instant};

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

/// The lags of one session's states on a clock of the test's: (told at, the frame built at), in ms.
fn lags(states: &[(u64, u64)]) -> Vec<Option<f64>> {
    let (start, mut quickest) = (Instant::now(), Quickest::default());
    states
        .iter()
        .map(|&(told, built)| {
            let ms = (built % 65_536) as f64;
            quickest
                .lag(&json!(7), start + Duration::from_millis(told), ms)
                .map(|s| (s * 1000.0).round() / 1000.0)
        })
        .collect()
}

#[test]
fn one_frame_held_for_long_leaves_the_next_lags_right() {
    // held 40 s, then 70 s: longer than half a wrap and than a whole one (review of #855)
    for held in [32_768, 40_000, 65_000, 70_000, 140_000] {
        let t = 100 + held;
        assert_eq!(
            lags(&[(0, 0), (t, 100), (t + 100, t + 100), (t + 700, t + 200)]),
            [Some(0.0), None, Some(0.0), Some(0.5)],
            "held for {held} ms: not known, then from the first measure again"
        );
    }
    assert_eq!(
        lags(&[(0, 0), (32_000, 100), (32_100, 32_100)]),
        [Some(0.0), Some(31.9), Some(0.0)],
        "held for less than half a wrap: told"
    );
}

#[test]
fn an_old_frame_drawn_again_leaves_the_next_lags_right() {
    // states every 10 s to 50 s, then the frame of 10 s again, then a fresh one
    let mut states: Vec<(u64, u64)> = (0..=5).map(|i| (i * 10_000, i * 10_000)).collect();
    states.extend([(50_100, 10_000), (50_200, 50_200)]);
    let got = lags(&states);
    assert_eq!(got[6..], [None, Some(0.0)], "{got:?}");
}

#[test]
fn a_quicker_frame_is_the_new_measure() {
    assert_eq!(
        lags(&[(1000, 0), (1100, 600), (2100, 1100)]),
        [Some(0.0), Some(0.0), Some(0.5)],
        "quicker by 0.5 s: the new measure at once"
    );
    // the first frame was held for 5 s: the fresh ones after it are doubted 20 times, then taken
    let states: Vec<(u64, u64)> = [(5000, 0)]
        .into_iter()
        .chain((1..=22).map(|i| (5000 + i * 100, 5000 + i * 100)))
        .chain([(7700, 7200)])
        .collect();
    let got = lags(&states);
    assert_eq!(got[0], Some(0.0));
    assert!(got[1..=20].iter().all(Option::is_none), "{got:?}");
    assert_eq!(got[21..], [Some(0.0), Some(0.0), Some(0.5)], "{got:?}");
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

    // its stamp is 20 s after the first's, more than the time that passed: a held frame can look so
    api.tell(&state(7, 4, Some((65_500 + 20_000) % 65_536)));
    assert!(
        present(port).get("lag").is_none(),
        "a frame that seems quicker by 20 s: in doubt, no `lag`"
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
