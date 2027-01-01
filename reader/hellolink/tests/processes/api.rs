//! The local HTTP API (src/api.rs): the checks of tests/strip_api_test.py, and the answers the
//! Python server (tools/strip_api.py) gave to the same events, kept in tests/api/, byte for byte.

use hellolink::api::{Api, QUEUE, SEND_WAIT};
use serde_json::{Value, json};
use std::io::{BufRead, BufReader, Read, Write};
use std::net::TcpStream;
use std::thread;
use std::time::{Duration, Instant};

/// The answers of the Python server (tools/strip_api.py, deleted in #195 step 3c) to `told()`.
const ANSWERS: &str = concat!(env!("CARGO_MANIFEST_DIR"), "/tests/api/python_answers.json");

fn wait() -> Duration {
    Duration::from_secs_f64(SEND_WAIT)
}

/// How long a client here waits for an answer: 5 s was once too short with two test runs on one Mac (1 Jan 2027).
/// Shorter than `HEARTBEAT` (15 s): a heartbeat starts the wait again, so an event that never comes would hang a test.
const ANSWER_WAIT: Option<Duration> = Some(Duration::from_secs(10));

/// (status, head in lower case, body) of one request.
fn get(port: u16, path: &str, host: Option<&str>, method: &str) -> (u16, String, String) {
    let mut s = TcpStream::connect(("127.0.0.1", port)).unwrap();
    s.set_read_timeout(ANSWER_WAIT).unwrap();
    let host = host.map_or(format!("127.0.0.1:{port}"), String::from);
    write!(s, "{method} {path} HTTP/1.1\r\nHost: {host}\r\n\r\n").unwrap();
    let mut raw = String::new();
    s.read_to_string(&mut raw).unwrap();
    let (head, body) = raw.split_once("\r\n\r\n").unwrap();
    let status = head.split(' ').nth(1).unwrap().parse().unwrap();
    (status, head.to_lowercase(), body.to_string())
}

fn present(port: u16) -> Value {
    serde_json::from_str(&get(port, "/state", None, "GET").2).unwrap()
}

/// A connection to /events, its head read: (reader, head in lower case).
fn listen(port: u16) -> (BufReader<TcpStream>, String) {
    let mut s = TcpStream::connect(("127.0.0.1", port)).unwrap();
    s.set_read_timeout(ANSWER_WAIT).unwrap();
    write!(s, "GET /events HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\n\r\n").unwrap();
    let mut f = BufReader::new(s);
    let mut head = String::new();
    loop {
        let mut line = String::new();
        f.read_line(&mut line).unwrap();
        if line.trim().is_empty() {
            break;
        }
        head += &line.to_lowercase();
    }
    (f, head)
}

/// The next `n` data lines of an /events connection, as they came (comments are a heartbeat).
fn lines_of(f: &mut BufReader<TcpStream>, n: usize) -> Vec<String> {
    let mut got = vec![];
    while got.len() < n {
        let mut line = String::new();
        assert!(
            f.read_line(&mut line).unwrap() > 0,
            "the events ended after {}",
            got.len()
        );
        if let Some(data) = line.strip_prefix("data: ") {
            got.push(data.trim_end().to_string());
        }
    }
    got
}

fn events_of(f: &mut BufReader<TcpStream>, n: usize) -> Vec<Value> {
    lines_of(f, n)
        .iter()
        .map(|l| serde_json::from_str(l).unwrap())
        .collect()
}

fn until(what: impl Fn() -> bool) -> bool {
    let end = Instant::now() + Duration::from_secs(3);
    while Instant::now() < end && !what() {
        thread::sleep(Duration::from_millis(20));
    }
    what()
}

fn told() -> Vec<Value> {
    vec![
        json!({"kind": "state", "session": 4711, "seq": 9, "depth": 4, "fast": {"clock": {"clock": 1}}, "levels": {"health": 0.76, "power": 1.0}}),
        json!({"kind": "levels", "levels": {"health": 0.8, "power": null}}),
        json!({"kind": "object", "id": 4, "format": 1, "text": "{\"free\": 12, \"name\": \"Matty é 你\"}"}),
        json!({"kind": "stale-object", "id": 4}),
        json!({"kind": "object", "id": 10, "format": 255, "text": null}),
        json!({"kind": "fresh-object", "id": 4}),
        json!({"kind": "stale", "why": "no new seq"}),
        json!({"kind": "waiting", "why": "no row on any display"}),
    ]
}

#[test]
fn the_checks_of_the_python_api_test() {
    let mut api = Api::start(0, wait()).unwrap();
    let port = api.port;
    let (status, head, body) = get(port, "/state", None, "GET");
    let mut first: Value = serde_json::from_str(&body).unwrap();
    // the reader's sign of life (the_start_and_the_beat_in_state): /state only, not the snapshot
    let life = first.as_object_mut().unwrap();
    assert!(life.remove("started").is_some() && life.remove("beatAge").is_some());
    assert!(
        status == 200
            && head.contains("content-type: application/json")
            && first
                == json!({"state": null, "levels": null, "objects": {}, "condition": "waiting", "age": null}),
        "/state before any row: 200, JSON, no state, no object, condition `waiting`"
    );
    let (mut f, sse) = listen(port);
    assert!(
        sse.starts_with("http/1.0 200") && sse.contains("content-type: text/event-stream"),
        "/events answers 200 as text/event-stream"
    );
    assert!(until(|| api.clients() == 1), "one client is listening");
    let state = told()[0].clone();
    let bags = json!({"kind": "object", "id": 4, "format": 1, "text": "{\"free\": 12, \"items\": [[2318, 16]]}"});
    let sent = [
        state.clone(),
        json!({"kind": "levels", "levels": {"health": 80}}),
        bags.clone(),
        json!({"kind": "stale-object", "id": 4}),
    ];
    for e in &sent {
        api.tell(e);
    }
    let got = events_of(&mut f, 5);
    let mut snapshot = first.clone();
    snapshot["kind"] = json!("snapshot");
    assert_eq!(
        got[0], snapshot,
        "/events gives the present first, as a `snapshot` event"
    );
    assert_eq!(
        got[1..],
        sent,
        "... then every event after the connection, in order"
    );
    let now = present(port);
    assert!(
        now["state"] == state
            && now["condition"] == "live"
            && now["age"].as_f64().is_some_and(|a| (0.0..5.0).contains(&a)),
        "/state has the last state"
    );
    assert_eq!(
        now["levels"],
        json!({"health": 80}),
        "/state has the last levels"
    );
    assert_eq!(
        now["objects"],
        json!({"4": {"format": 1, "text": bags["text"], "stale": true}}),
        "/state has the object, marked stale"
    );
    api.tell(&json!({"kind": "fresh-object", "id": 4}));
    api.tell(
        &json!({"kind": "object", "id": 4, "format": 1, "text": "{\"free\": 11, \"items\": []}"}),
    );
    api.tell(&json!({"kind": "object", "id": 2, "format": 255, "text": null}));
    let now = present(port);
    assert_eq!(
        now["objects"]["4"],
        json!({"format": 1, "text": "{\"free\": 11, \"items\": []}", "stale": false}),
        "a newer object replaces the older one, and is not stale"
    );
    assert_eq!(
        now["objects"]["2"],
        json!({"format": 255, "text": null, "stale": false}),
        "an object the addon cannot read is given as such"
    );
    let (mut f2, _) = listen(port);
    let mut late = events_of(&mut f2, 1).remove(0);
    let (mut expected, late_age) = (now.clone(), late["age"].take());
    expected["age"] = Value::Null;
    // the reader's sign of life is in /state only, not in the snapshot
    let life = expected.as_object_mut().unwrap();
    assert!(life.remove("started").is_some() && life.remove("beatAge").is_some());
    late.as_object_mut().unwrap().remove("kind");
    assert!(
        late == expected && late_age.is_number(),
        "a client that comes late gets the objects in its snapshot, as /state has them"
    );
    api.tell(&json!({"kind": "levels", "levels": {"health": 81}}));
    assert_eq!(
        events_of(&mut f2, 1),
        [json!({"kind": "levels", "levels": {"health": 81}})],
        "... and the next event after it"
    );
    for kind in ["stale", "lost", "waiting"] {
        api.tell(&json!({"kind": kind, "why": "no row"}));
        let d = present(port);
        assert!(
            d["condition"] == kind && d["state"] == state,
            "after `{kind}` the condition is `{kind}`, and the last state is still given"
        );
    }
    let mut new = state.clone();
    new["session"] = json!(4712);
    new["seq"] = json!(1);
    api.tell(&new);
    let now = present(port);
    assert!(
        now["condition"] == "live" && now["objects"] == json!({}),
        "a state of a new session: live again, and the objects of the old session are gone"
    );

    assert_eq!(
        get(port, "/state", Some(&format!("evil.example:{port}")), "GET").0,
        403,
        "a foreign Host is refused with 403 (DNS rebinding)"
    );
    assert_eq!(
        get(port, "/events", Some("evil.example"), "GET").0,
        403,
        "... on /events too"
    );
    assert_eq!(
        get(
            port,
            "/state",
            Some(&format!("127.0.0.1:{}", port.wrapping_add(1))),
            "GET"
        )
        .0,
        403,
        "... and so is another port"
    );
    assert_eq!(
        get(port, "/state", Some(&format!("LocalHost:{port}")), "GET").0,
        200,
        "localhost is this server too"
    );
    assert_eq!(
        get(port, "/nothing", None, "GET").0,
        404,
        "an unknown path is 404"
    );
    let mut two = TcpStream::connect(("127.0.0.1", port)).unwrap();
    write!(
        two,
        "GET /state HTTP/1.1\r\nHost: evil.example\r\nHost: 127.0.0.1:{port}\r\n\r\n"
    )
    .unwrap();
    let mut answer = String::new();
    two.read_to_string(&mut answer).unwrap();
    assert!(
        answer.starts_with("HTTP/1.0 403"),
        "with two Host lines the first counts, as in Python ({answer})"
    );
    let mut pair = TcpStream::connect(("127.0.0.1", port)).unwrap();
    write!(
        pair,
        "GET /state HTTP/1.1\r\n\r\nGET /state HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\n\r\n"
    )
    .unwrap();
    let mut answer = String::new();
    pair.read_to_string(&mut answer).unwrap();
    assert!(
        answer.starts_with("HTTP/1.0 403"),
        "a request with no Host is refused, though a second one after it has one ({answer})"
    );
    for split in ["\n\r\n", "\n\n", "\r\n\n"] {
        let mut pair = TcpStream::connect(("127.0.0.1", port)).unwrap();
        write!(
            pair,
            "GET /state HTTP/1.1{split}GET /state HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\n\r\n"
        )
        .unwrap();
        let mut answer = String::new();
        pair.read_to_string(&mut answer).unwrap();
        assert!(
            answer.starts_with("HTTP/1.0 403"),
            "... whatever the lines end in ({split:?}: {answer})"
        );
    }
    assert_eq!(get(port, "/state", None, "POST").0, 501, "POST is refused");
    let answers = [
        get(port, "/state", None, "GET").1,
        get(port, "/nothing", None, "GET").1,
        get(port, "/state", Some("evil.example"), "GET").1,
        sse,
    ];
    assert!(
        !answers
            .iter()
            .any(|h| h.contains("access-control-allow-origin")),
        "no answer carries Access-Control-Allow-Origin"
    );

    let mut big = bags.clone();
    big["text"] = json!("x".repeat(20000));
    let began = Instant::now();
    for _ in 0..4000 {
        api.tell(&big); // 80 MB to clients that read nothing
    }
    assert!(
        began.elapsed() < Duration::from_secs(2),
        "telling 4000 large events to a client that does not read takes no time ({:?})",
        began.elapsed()
    );
    assert!(
        until(|| api.clients() == 0),
        "... and that client is dropped"
    );
    assert_eq!(
        get(port, "/state", None, "GET").0,
        200,
        "the server still answers"
    );
    drop((f, f2));
    let (mut f3, _) = listen(port);
    events_of(&mut f3, 1);
    assert!(
        until(|| api.clients() == 1),
        "a new client is listening again"
    );
    let began = Instant::now();
    api.close();
    let mut rest = String::new();
    let ended = f3.read_to_string(&mut rest).map(|_| began.elapsed());
    assert!(
        ended.as_ref().is_ok_and(|t| *t < Duration::from_secs(3)),
        "close ends a client that waits for an event, at once ({ended:?})"
    );
    // Seen once on CI (20 Nov 2026): the port answered right after close. Not measured; most
    // likely a process that another test thread started then held a copy of the listening
    // socket until its exec, as the scripts' ETXTBSY was measured to come from.
    // Each try waits at most 200 ms, and only a refused connection counts as free: a try
    // that times out on a full queue is no proof (review of #218).
    let refused = || {
        TcpStream::connect_timeout(&([127, 0, 0, 1], port).into(), Duration::from_millis(200))
            .is_err_and(|e| e.kind() == std::io::ErrorKind::ConnectionRefused)
    };
    assert!(until(refused), "after close the port is free, within 3 s");

    let quick = Api::start(0, Duration::from_millis(300)).unwrap();
    let mut slow = TcpStream::connect(("127.0.0.1", quick.port)).unwrap();
    slow.set_read_timeout(Some(Duration::from_secs(5))).unwrap();
    let began = Instant::now();
    for b in b"GET /state HTTP/1.1\r\nHost: 127.0.0.1\r\nX: " {
        if slow.write_all(&[*b]).is_err() {
            break;
        }
        thread::sleep(Duration::from_millis(50));
    }
    let mut rest = Vec::new();
    let _ = slow.read_to_end(&mut rest);
    assert!(
        rest.is_empty() && began.elapsed() < Duration::from_secs(3),
        "a client that sends its request a byte at a time is cut off at the limit for the whole head ({:?})",
        began.elapsed()
    );
    let mut mute = TcpStream::connect(("127.0.0.1", quick.port)).unwrap();
    mute.set_read_timeout(Some(Duration::from_secs(5))).unwrap();
    let began = Instant::now();
    let read = loop {
        match mute.read(&mut [0; 1]) {
            Err(e) if e.kind() == std::io::ErrorKind::Interrupted => continue, // a signal, not the server (#236)
            other => break other,
        }
    };
    let gone = matches!(read, Ok(0));
    assert!(
        gone && began.elapsed() < Duration::from_secs(3),
        "a client that sends no request is cut off after the limit ({:?}, the read gave {read:?})",
        began.elapsed()
    );
}

/// /state's body with the age taken out.
fn ageless(body: &str) -> String {
    match body.split_once("\"age\": ") {
        Some((head, _)) => format!("{head}\"age\": A}}\n"),
        None => body.to_string(),
    }
}

/// A server's answers to the events of `told()`, in order: the first snapshot, `/state`
/// (without the age) after it and after each event, each event on `/events`, a late snapshot
/// (without the age), and the status and body of a path that is not there and of a foreign Host.
fn answers(port: u16, mut tell: impl FnMut(&Value)) -> Vec<String> {
    let state = || ageless(&get(port, "/state", None, "GET").2);
    let (mut f, _) = listen(port);
    let mut out = lines_of(&mut f, 1);
    out.push(state());
    for e in told() {
        tell(&e);
        out.extend(lines_of(&mut f, 1));
        out.push(state());
    }
    let (mut late, _) = listen(port);
    let late = lines_of(&mut late, 1).remove(0);
    let (head, tail) = late.split_once("\"age\": ").unwrap();
    out.push(format!("{head}{}", &tail[tail.find(',').unwrap()..]));
    for (path, host) in [("/nothing", None), ("/state", Some("evil.example"))] {
        let (status, _, body) = get(port, path, host, "GET");
        out.push(format!("{status} {body}"));
    }
    out
}

#[test]
fn the_server_listens_on_127_0_0_1_only() {
    let rs = Api::start(0, wait()).unwrap();
    assert!(TcpStream::connect(("127.0.0.1", rs.port)).is_ok());
    // the machine's own address on its network: a connection there must be refused
    let probe = std::net::UdpSocket::bind("0.0.0.0:0").unwrap();
    let outward = probe
        .connect("192.0.2.1:9")
        .and_then(|_| probe.local_addr())
        .map(|a| a.ip());
    match outward {
        Ok(ip) if !ip.is_loopback() && !ip.is_unspecified() => assert!(
            TcpStream::connect_timeout(&(ip, rs.port).into(), Duration::from_secs(2)).is_err(),
            "the server listens on 127.0.0.1 only ({ip} answered)"
        ),
        other => eprintln!("no address but loopback here ({other:?}): nothing to try"),
    }
}

#[test]
fn the_same_answers_as_the_python_server() {
    let rs = Api::start(0, wait()).unwrap();
    let got = answers(rs.port, |e| rs.tell(e));
    let want: Vec<String> =
        serde_json::from_str(&std::fs::read_to_string(ANSWERS).unwrap()).unwrap();
    assert_eq!(
        got.len(),
        want.len(),
        "as many answers as the Python server gave"
    );
    for (i, (g, w)) in got.iter().zip(&want).enumerate() {
        assert_eq!(g, w, "answer {i}, byte for byte but for the age");
    }
}

// --- #409: frames of the game's window from the strip's own stream ---

/// (status, body) of a request with `headers` (each "Name: value").
fn ask(port: u16, method: &str, path: &str, headers: &[&str]) -> (u16, String) {
    let mut s = TcpStream::connect(("127.0.0.1", port)).unwrap();
    s.set_read_timeout(ANSWER_WAIT).unwrap();
    let extra: String = headers.iter().map(|h| format!("{h}\r\n")).collect();
    write!(
        s,
        "{method} {path} HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\n{extra}\r\n"
    )
    .unwrap();
    let mut raw = String::new();
    s.read_to_string(&mut raw).unwrap();
    let (head, body) = raw.split_once("\r\n\r\n").unwrap();
    (
        head.split(' ').nth(1).unwrap().parse().unwrap(),
        body.to_string(),
    )
}

fn json_of(body: &str) -> Value {
    serde_json::from_str(body).unwrap()
}

/// A new empty folder outside any git checkout.
fn fresh(name: &str) -> std::path::PathBuf {
    let dir = std::env::temp_dir().join(format!("hl409-api-{name}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).unwrap();
    dir
}

#[test]
fn frames_refusals_start_stop_and_status() {
    use hellolink::frames::{FPS_GONE, HOLDS, OFF};
    let api = Api::start(0, wait()).unwrap();
    let port = api.port;
    let dir = fresh("routes");
    let d = dir.display().to_string();
    let (code, body) = ask(port, "GET", "/frames", &[]);
    let v = json_of(&body);
    assert_eq!(
        (
            code,
            v["capability"].clone(),
            v["order"].clone(),
            v["saving"].clone()
        ),
        (200, json!(false), Value::Null, json!(false)),
        "the capability is off by default, with no order ({body})"
    );
    let (code, body) = ask(port, "POST", &format!("/frames/start?dir={d}"), &[]);
    assert_eq!(
        (code, body.trim()),
        (409, OFF),
        "an order to a reader with the capability off is refused, with its reason"
    );
    api.orders.set_capability(hellolink::frames::Capability::On);
    api.orders.set_game(Box::new(|| false));
    let (code, body) = ask(port, "POST", &format!("/frames/start?dir={d}"), &[]);
    assert_eq!(
        (code, body.trim()),
        (409, hellolink::capture::NO_GAME),
        "a start while the game is closed is refused, with the old reason"
    );
    api.orders.set_game(Box::new(|| true)); // the game runs from here on
    for route in ["/frames/start", "/frames/stop"] {
        let (code, _) = ask(
            port,
            "POST",
            &format!("{route}?dir={d}"),
            &["Origin: https://example.com"],
        );
        assert_eq!(
            code, 403,
            "a request from a web page (it has an Origin) is refused on {route}"
        );
    }
    let (code, body) = ask(port, "POST", &format!("/frames/start?fps=3&dir={d}"), &[]);
    assert_eq!((code, body.trim()), (400, FPS_GONE), "fps is gone: 400");
    let (code, body) = ask(port, "POST", &format!("/frames/start?every=0&dir={d}"), &[]);
    assert!(
        code == 400 && body.contains("every"),
        "a bad start is 400 with the reason ({code} {body})"
    );
    assert_eq!(
        json_of(&ask(port, "GET", "/frames", &[]).1)["order"],
        Value::Null,
        "and starts nothing"
    );
    let began = Instant::now();
    let (code, body) = ask(
        port,
        "POST",
        &format!("/frames/start?every=30&dir={d}"),
        &[],
    );
    let v = json_of(&body);
    assert!(
        code == 200
            && v["order"]["every"] == 30
            && v["order"]["order"].as_u64().unwrap() > 0
            && v["order"]["until"].as_u64().unwrap() > v["order"]["order"].as_u64().unwrap(),
        "a start answers with the order, its identity and its end in Unix ms ({code} {body})"
    );
    assert!(
        began.elapsed() < Duration::from_secs(2),
        "at once: it never waits for a frame"
    );
    let v = json_of(&ask(port, "GET", "/frames", &[]).1);
    assert_eq!(
        (
            v["capability"].clone(),
            v["order"]["every"].clone(),
            v["saving"].clone(),
            v["strip_dropped"].clone(),
            v["reason"].clone()
        ),
        (json!(true), json!(30), json!(false), json!(0), Value::Null),
        "GET /frames shows it"
    );
    let (code, body) = ask(port, "POST", &format!("/frames/start?dir={d}"), &[]);
    assert_eq!(
        (code, body.trim()),
        (409, HOLDS),
        "a folder that holds a recording is refused"
    );
    assert_eq!(
        json_of(&ask(port, "GET", "/frames", &[]).1)["order"]["every"],
        30,
        "and leaves the order before it alone"
    );
    for n in 0..3 {
        let (code, body) = ask(port, "POST", "/frames/stop", &[]);
        assert!(
            code == 200 && json_of(&body)["order"] == Value::Null,
            "a stop is 200 with no order, also with nothing to stop (stop {n})"
        );
    }
    let (code, _) = ask(port, "POST", "/state", &[]);
    assert_eq!(code, 501, "POST is for /frames only");
    std::fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn the_band_route_gives_the_last_strip_frame_as_received() {
    let api = Api::start(0, wait()).unwrap();
    let (code, _) = ask(api.port, "GET", "/band", &[]);
    assert_eq!(code, 404, "no band before a strip frame");
    api.orders.set_band(b"HLC1 the band, as received".to_vec());
    let (code, body) = ask(api.port, "GET", "/band", &[]);
    assert_eq!(
        (code, body.as_str()),
        (200, "HLC1 the band, as received"),
        "the bytes as received, unchanged"
    );
}

// --- the aura block (docs/specs/719.md, section 7) ---

#[test]
fn the_aura_block_in_state() {
    let rs = Api::start(0, wait()).unwrap();
    assert!(
        present(rs.port).get("auras").is_none(),
        "no aura block before a manifest: /state is as it was"
    );
    let block = json!({"generation": 3, "at": 12.5,
                       "cells": [{"there": true, "fill": 0.42}, {"there": true, "stacks": 2},
                                 {"there": false}, {"there": null}]});
    rs.tell_auras(block.clone());
    assert_eq!(present(rs.port)["auras"], block, "the block in /state");
    rs.tell_auras(Value::Null);
    assert!(
        present(rs.port).get("auras").is_none(),
        "no manifest now (a UI load): no aura block"
    );
}

// --- the reader's sign of life for a supervisor (docs/STRIP.md, section 10) ---

/// The Unix time now, in seconds.
fn unix() -> f64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap()
        .as_secs_f64()
}

#[test]
fn the_start_and_the_beat_in_state() {
    let before = unix();
    let rs = Api::start(0, wait()).unwrap();
    let after = unix();
    let first = present(rs.port);
    let started = first["started"].as_f64().expect("`started`: a number");
    assert!(
        started >= before - 0.01 && started <= after + 0.01,
        "`started` is the Unix time of the start: {before} <= {started} <= {after}"
    );
    assert_eq!(
        first["beatAge"],
        Value::Null,
        "no beat before the loop's first"
    );
    rs.beat();
    thread::sleep(Duration::from_millis(300));
    let late = present(rs.port);
    let age = late["beatAge"]
        .as_f64()
        .expect("`beatAge`: a number after a beat");
    assert!((0.25..2.0).contains(&age), "the beat's age goes on: {age}");
    assert_eq!(late["started"], first["started"], "`started` stays");
    rs.beat();
    let age = present(rs.port)["beatAge"].as_f64().unwrap();
    assert!(age < 0.25, "a new beat: its age starts again ({age})");
    // /state only: the snapshot of /events is as it was (the Python server's answers)
    let (mut f, _) = listen(rs.port);
    let snapshot = &events_of(&mut f, 1)[0];
    assert!(
        snapshot.get("started").is_none() && snapshot.get("beatAge").is_none(),
        "no sign of life in the snapshot: {snapshot}"
    );
}

// --- the trade block (docs/plans/414-T2.md, step 6) and /trade/scan (step 7) ---

#[test]
fn the_trade_block_and_the_scan() {
    use hellolink::trade_state::Scan;
    use std::sync::Arc;
    let rs = Api::start(0, wait()).unwrap();
    assert!(
        present(rs.port).get("trade").is_none(),
        "no trade block before a trade frame: /state is as it was"
    );
    let (status, _, _) = get(rs.port, "/trade/scan", None, "GET");
    assert_eq!(status, 404, "no complete scan yet");
    rs.tell_trade(
        json!({"at": 1.0, "age": 0.0, "header": {"seq": 7}, "messages": [], "scan": {}, "complete": null}),
        None,
        vec![],
    );
    let trade = present(rs.port)["trade"].clone();
    assert_eq!(
        trade["header"]["seq"], 7,
        "the trade block in /state ({trade})"
    );
    assert!(
        trade["age"].as_f64().is_some_and(|a| a < 1.0),
        "its age now ({trade})"
    );
    // a new trade result reaches /state while HelloLink's own state stays the same
    rs.tell(&json!({"kind": "state", "seq": 5, "session": 1}));
    rs.tell_trade(json!({"at": 2.0, "header": {"seq": 8}}), None, vec![]);
    let p = present(rs.port);
    assert!(
        p["state"]["seq"] == 5 && p["trade"]["header"]["seq"] == 8,
        "the trade block moves on its own ({p})"
    );
    // #475: a block handed on with only a new `why` (the same `at`) keeps its frame's age; none
    // before a frame
    thread::sleep(Duration::from_millis(300));
    rs.tell_trade(
        json!({"at": 2.0, "age": 0.0, "header": {"seq": 8}, "why": "w"}),
        None,
        vec![],
    );
    let trade = present(rs.port)["trade"].clone();
    assert!(
        trade["age"].as_f64().is_some_and(|a| a >= 0.3) && trade["why"] == "w",
        "the frame's age, not the hand-on's ({trade})"
    );
    // the newest hover's age on the monotonic clock alone (#516 redesign): stamped when a hand-on first carries its
    // session and number, so it goes on while no frame comes, and a wall clock that moves changes nothing
    let hover = |at: f64, session: u64, number: u64| {
        json!({"at": at, "age": 0.0, "header": {"seq": 9, "session": session},
            "hover": {"number": number, "what": 2, "text": "Mailbox", "at": at, "age": 0.0}})
    };
    let hover_age = || present(rs.port)["trade"]["hover"]["age"].as_f64();
    rs.tell_trade(hover(5.0, 1, 2), None, vec![]);
    thread::sleep(Duration::from_millis(300));
    let a = hover_age();
    assert!(
        a.is_some_and(|a| a >= 0.3),
        "it goes on while no frame comes ({a:?})"
    );
    // a new frame with the same hover, its wall clock 2 s back: the age goes on, never back
    rs.tell_trade(hover(3.0, 1, 2), None, vec![]);
    thread::sleep(Duration::from_millis(100));
    let b = hover_age();
    assert!(
        b.is_some_and(|b| b >= 0.4),
        "the same hover keeps its stamp ({b:?})"
    );
    // another session with the same number is another hover
    // (a new stamp: its age is at most the time since just before the hand-on, however slow the Mac is)
    let new_stamp = |hover: Value| {
        let before = Instant::now();
        rs.tell_trade(hover, None, vec![]);
        let age = hover_age();
        let most = before.elapsed().as_secs_f64() + 0.01;
        (age.is_some_and(|a| a <= most), age, most)
    };
    let c = new_stamp(hover(3.1, 2, 2));
    assert!(c.0, "a new session's hover: a new stamp ({c:?})");
    // a new number in the same session: a new stamp
    thread::sleep(Duration::from_millis(200));
    let d = new_stamp(hover(3.2, 2, 3));
    assert!(d.0, "a new number: a new stamp ({d:?})");
    // a hand-on with only a new `why` keeps the stamp
    thread::sleep(Duration::from_millis(200));
    let mut why = hover(3.2, 2, 3);
    why["why"] = json!("w");
    rs.tell_trade(why, None, vec![]);
    let e = hover_age();
    assert!(
        e.is_some_and(|e| e >= 0.2),
        "a new why only: the same stamp ({e:?})"
    );
    // the hover gone, then back with the same identity: a new stamp
    rs.tell_trade(
        json!({"at": 3.3, "header": {"seq": 9, "session": 2}}),
        None,
        vec![],
    );
    assert!(hover_age().is_none(), "no hover, no age");
    thread::sleep(Duration::from_millis(200));
    let g = new_stamp(hover(3.4, 2, 3));
    assert!(g.0, "back after a block without it: a new stamp ({g:?})");
    rs.tell_trade(json!({"at": null, "age": null, "why": "w"}), None, vec![]);
    let trade = present(rs.port)["trade"].clone();
    assert!(trade["age"].is_null(), "no age before a frame ({trade})");
    let scan = Scan {
        session: 1,
        scan_id: 9,
        cut: 1,
        at: 2.0,
        items: vec![],
    };
    rs.tell_trade(json!({"at": 3.0}), Some(Arc::new(scan)), vec![]);
    let (status, head, body) = get(rs.port, "/trade/scan", None, "GET");
    let body: Value = serde_json::from_str(&body).unwrap();
    assert!(
        status == 200
            && head.contains("application/json")
            && body == json!({"scan id": 9, "cut": 1, "at": 2.0, "items": []}),
        "the complete scan ({status}, {body})"
    );
    let (status, _, _) = get(rs.port, "/trade/scan", Some("evil.example"), "GET");
    assert_eq!(status, 403, "behind the same Host check as /state");
}

// --- the owned lists (docs/specs/414-strip.md, section 8, "The owned list") ---

#[test]
#[expect(
    clippy::cast_lossless,
    reason = "a test value: the cast widens without loss"
)]
fn the_owned_lists_newest_and_by_seq() {
    use hellolink::trade_state::OwnedList;
    use hellolink_format::trade::{Auction, OwnedHead};
    use std::sync::Arc;
    let list = |list_id: u32, seq: u16, count: u16| {
        Arc::new(OwnedList {
            session: 7,
            list_id,
            at: list_id as f64,
            head: OwnedHead {
                seq,
                full: true,
                count,
                missing: 0,
                check_of: 0,
                sends: 0,
                own_calls: 0,
                item: 0,
                bag_count: 0,
            },
            auctions: (0..count as u64)
                .map(|i| Auction {
                    auction_id: 100 + i,
                    item_id: 5,
                    quantity: 1,
                    price: 10,
                    time_left: 255,
                    status: 0,
                })
                .collect(),
        })
    };
    let rs = Api::start(0, wait()).unwrap();
    assert_eq!(get(rs.port, "/trade/owned", None, "GET").0, 404, "none yet");
    // newest first: list 3 (passive), then list 2 (the command's, seq 21)
    rs.tell_trade(
        json!({"at": 1.0}),
        None,
        vec![list(3, 0, 1), list(2, 21, 2)],
    );
    let (status, _, body) = get(rs.port, "/trade/owned", None, "GET");
    let body: Value = serde_json::from_str(&body).unwrap();
    assert!(
        status == 200 && body["list id"] == 3 && body["auctions"][0]["time left"].is_null(),
        "the newest list ({status}, {body})"
    );
    let (status, _, body) = get(rs.port, "/trade/owned?seq=21", None, "GET");
    let body: Value = serde_json::from_str(&body).unwrap();
    assert!(
        status == 200 && body["list id"] == 2 && body["count"] == 2,
        "the command's list by its seq ({status}, {body})"
    );
    assert_eq!(
        get(rs.port, "/trade/owned?seq=22", None, "GET").0,
        404,
        "no such seq"
    );
    assert_eq!(
        get(rs.port, "/trade/owned?seq=x", None, "GET").0,
        400,
        "not a number"
    );
    for bare in ["/trade/owned?seq", "/trade/owned?seq="] {
        assert_eq!(get(rs.port, bare, None, "GET").0, 400, "{bare}: no number");
    }
    assert_eq!(
        get(rs.port, "/trade/owned", Some("evil.example"), "GET").0,
        403,
        "behind the same Host check as /state"
    );
}

// --- the open merchant's whole list (object 29, #481) and /merchant ---

#[test]
fn the_last_whole_merchant_read() {
    let rs = Api::start(0, wait()).unwrap();
    let (status, _, _) = get(rs.port, "/merchant", None, "GET");
    assert_eq!(status, 404, "no whole read before object 29 comes");
    rs.tell(&json!({"kind": "state", "seq": 5, "session": 4}));
    rs.tell(&json!({"kind": "object", "id": 29, "format": 0, "text": "null"}));
    let (status, _, _) = get(rs.port, "/merchant", None, "GET");
    assert_eq!(status, 404, "null: no merchant open, still no read");
    assert!(
        present(rs.port).get("merchant").is_none(),
        "no merchant key in /state before a whole read: /state is as it was"
    );
    let one = r#"{"read": 1, "npc": 3518, "at": 1796300000, "count": 1, "items": [{"id": 159, "price": 25, "stack": 5, "stock": -1}]}"#;
    rs.tell(&json!({"kind": "object", "id": 29, "format": 1, "text": one}));
    let (status, head, body) = get(rs.port, "/merchant", None, "GET");
    let got: Value = serde_json::from_str(&body).unwrap();
    assert!(
        status == 200
            && head.contains("application/json")
            && got["whole"] == true
            && got["session"] == 4
            && got["read"] == 1
            && got["npc"] == 3518
            && got["items"][0]["price"] == 25
            && got["age"].as_f64().is_some_and(|a| a < 1.0),
        "the whole read, with whole, session and age ({status}, {got})"
    );
    assert_eq!(
        present(rs.port)["merchant"],
        json!({"session": 4, "read": 1, "npc": 3518}),
        "/state names the last whole read, for a client to fetch /merchant when it changes"
    );
    // the same read seen again (a send once again) keeps its age; null keeps the last read
    thread::sleep(Duration::from_millis(300));
    rs.tell(&json!({"kind": "object", "id": 29, "format": 1, "text": one}));
    rs.tell(&json!({"kind": "object", "id": 29, "format": 0, "text": "null"}));
    let got: Value = serde_json::from_str(&get(rs.port, "/merchant", None, "GET").2).unwrap();
    assert!(
        got["read"] == 1 && got["age"].as_f64().is_some_and(|a| a >= 0.3),
        "the merchant closed: the last whole read, its age from its arrival ({got})"
    );
    // too large (254) or unreadable (255): no text, nothing new is served
    rs.tell(&json!({"kind": "object", "id": 29, "format": 254, "text": null}));
    let got: Value = serde_json::from_str(&get(rs.port, "/merchant", None, "GET").2).unwrap();
    assert_eq!(
        got["read"], 1,
        "a list too large to send is never served ({got})"
    );
    rs.tell(&json!({"kind": "object", "id": 29, "format": 0, "text": one.replace("\"read\": 1", "\"read\": 2")}));
    let got: Value = serde_json::from_str(&get(rs.port, "/merchant", None, "GET").2).unwrap();
    assert!(
        got["read"] == 2 && got["age"].as_f64().is_some_and(|a| a < 0.3),
        "a new read replaces it ({got})"
    );
    // review of #482: a read whose rows are not its count is no whole read
    rs.tell(&json!({"kind": "object", "id": 29, "format": 0, "text": one.replace("\"read\": 1", "\"read\": 3").replace("\"count\": 1", "\"count\": 2")}));
    let got: Value = serde_json::from_str(&get(rs.port, "/merchant", None, "GET").2).unwrap();
    assert_eq!(
        got["read"], 2,
        "one row of a count of 2 is not served ({got})"
    );
    // review of #482 (redesign round 1): a row that is not an object is no whole read, though the count fits
    rs.tell(&json!({"kind": "object", "id": 29, "format": 0, "text": r#"{"read": 4, "npc": 3518, "count": 1, "items": [null]}"#}));
    let got: Value = serde_json::from_str(&get(rs.port, "/merchant", None, "GET").2).unwrap();
    assert_eq!(got["read"], 2, "a null row is not served ({got})");
    // a new UI load: the last read stays; the same read id of the new session replaces it
    thread::sleep(Duration::from_millis(300));
    rs.tell(&json!({"kind": "state", "seq": 6, "session": 5}));
    let got: Value = serde_json::from_str(&get(rs.port, "/merchant", None, "GET").2).unwrap();
    assert!(
        got["read"] == 2 && got["session"] == 4,
        "the last read is kept across the reload ({got})"
    );
    rs.tell(&json!({"kind": "object", "id": 29, "format": 0, "text": one.replace("\"read\": 1", "\"read\": 2")}));
    let got: Value = serde_json::from_str(&get(rs.port, "/merchant", None, "GET").2).unwrap();
    assert!(
        got["read"] == 2 && got["session"] == 5 && got["age"].as_f64().is_some_and(|a| a < 0.3),
        "read 2 of the new session is a new read ({got})"
    );
    let (status, _, _) = get(rs.port, "/merchant", Some("evil.example"), "GET");
    assert_eq!(status, 403, "behind the same Host check as /state");
}

// --- object 33 (#735): Syndicator's bank and mail, a JSON object as any other ---

#[test]
fn object_33_reaches_state() {
    let rs = Api::start(0, wait()).unwrap();
    rs.tell(&json!({"kind": "state", "seq": 5, "session": 4}));
    let text = r#"{"source": "Syndicator", "bank": [[2318, 21], [4234, 3]], "mail": null}"#;
    rs.tell(&json!({"kind": "object", "id": 33, "format": 1, "text": text}));
    assert_eq!(
        present(rs.port)["objects"]["33"],
        json!({"format": 1, "text": text, "stale": false}),
        "/state has object 33's text as it came"
    );
    rs.tell(&json!({"kind": "object", "id": 33, "format": 255, "text": null}));
    assert_eq!(
        present(rs.port)["objects"]["33"],
        json!({"format": 255, "text": null, "stale": false}),
        "an object 33 the add-on cannot read is given as such, never the last bank"
    );
}

// --- object 34 (#489 step 2): the sheet, a JSON object as any other ---

#[test]
fn object_34_reaches_state() {
    let rs = Api::start(0, wait()).unwrap();
    rs.tell(&json!({"kind": "state", "seq": 5, "session": 4}));
    let text = r#"{"at":1796300000,"ms":81234567,"secret":["pet.ap"],"player":{"stat":[[21,26,5,0],null,[60,75,15,0],[40,44,4,0],[45,50,5,0]],"ap":[300,40,-5],"rap":[400,30,0],"crit":1250,"rcrit":1421,"hit":300,"dodge":512,"parry":0,"block":0,"armor":[900,1000]},"pet":{"level":40,"stat":[null,null,null,null,null],"ap":null,"armor":[1200,1300]}}"#;
    rs.tell(&json!({"kind": "object", "id": 34, "format": 1, "text": text}));
    assert_eq!(
        present(rs.port)["objects"]["34"],
        json!({"format": 1, "text": text, "stale": false}),
        "/state has object 34's text as it came, its nulls and its secret list kept"
    );
}

// --- object 35 (HelloLink 0.23.1.23): the talent tree's shape, a JSON object as any other ---

#[test]
fn object_35_reaches_state() {
    let rs = Api::start(0, wait()).unwrap();
    rs.tell(&json!({"kind": "state", "seq": 5, "session": 4}));
    let text = r#"{"tree": 9, "tabs": [[11372, "Beast Mastery", 901], [11373, "Marksmanship", null]], "nodes": [[101, 1, 600, 1200, 5, [19552], [[102, 2]], [501]], [103, 2, 3600, 1200, 2, [19300, null], [], []]], "conds": [[501, 1, 901, 5, null, false]], "gates": [[102, 503]]}"#;
    rs.tell(&json!({"kind": "object", "id": 35, "format": 1, "text": text}));
    assert_eq!(
        present(rs.port)["objects"]["35"],
        json!({"format": 1, "text": text, "stale": false}),
        "/state has object 35's text as it came"
    );
}

// --- the /events clients: `GET /clients`, and a note when each joins and ends ---

/// The API's notes, kept in memory: the test's stand-in for stderr.
#[derive(Clone, Default)]
struct Notes(std::sync::Arc<std::sync::Mutex<Vec<u8>>>);

impl Write for Notes {
    fn write(&mut self, data: &[u8]) -> std::io::Result<usize> {
        self.0.lock().unwrap().extend_from_slice(data);
        Ok(data.len())
    }
    fn flush(&mut self) -> std::io::Result<()> {
        Ok(())
    }
}

impl Notes {
    fn lines(&self) -> Vec<String> {
        String::from_utf8_lossy(&self.0.lock().unwrap())
            .lines()
            .map(String::from)
            .collect()
    }
    /// Whether a line starts with `head`, within 3 s.
    fn has(&self, head: &str) -> bool {
        until(|| self.lines().iter().any(|l| l.starts_with(head)))
    }
}

#[test]
fn each_events_client_is_listed_and_noted_from_its_join_to_its_end() {
    let notes = Notes::default();
    let mut api = Api::start_noted(0, wait(), Some(Box::new(notes.clone()))).unwrap();
    let port = api.port;
    let list = || json_of(&ask(port, "GET", "/clients", &[]).1);
    assert_eq!(list(), json!({"clients": []}), "no client: an empty list");
    assert_eq!(
        get(port, "/clients", Some("evil.example"), "GET").0,
        403,
        "behind the same Host check as /state"
    );

    let before = Instant::now();
    let (mut f, _) = listen(port);
    events_of(&mut f, 1); // the snapshot
    assert!(
        notes.has("the local API: /events client 1 joined (1 now)"),
        "a join is noted, with the clients now ({:?})",
        notes.lines()
    );
    api.tell(&told()[0]);
    events_of(&mut f, 1);
    assert!(
        until(|| list()["clients"][0]["written"] == 2),
        "the snapshot and one event written ({})",
        list()
    );
    let one = list()["clients"][0].clone();
    let most = before.elapsed().as_secs_f64() + 0.01; // its age: at most the time since before it joined
    assert!(
        one["id"] == 1
            && one["behind"] == 0
            && one["age"]
                .as_f64()
                .is_some_and(|a| (0.0..=most).contains(&a))
            && one.as_object().unwrap().len() == 4,
        "a client: its id, its age in seconds, the events written and those behind ({one})"
    );

    // a client that ends its connection: noted at the next write that fails
    let (mut g, _) = listen(port);
    events_of(&mut g, 1);
    assert!(until(|| list()["clients"].as_array().unwrap().len() == 2));
    drop(g);
    assert!(
        until(|| {
            api.tell(&told()[1]);
            notes
                .lines()
                .iter()
                .any(|l| l.starts_with("the local API: /events client 2 left after "))
        }),
        "a client that left is noted ({:?})",
        notes.lines()
    );
    let left = notes
        .lines()
        .into_iter()
        .find(|l| l.contains("client 2 left"))
        .unwrap();
    assert!(
        left.contains(" events written (1 now); the write: "),
        "with the events written, the clients now and the write's error ({left})"
    );
    assert_eq!(list()["clients"][0]["id"], 1, "client 1 is still listed");

    // a client that reads nothing: dropped, and noted with how far behind it was
    let mut big = told()[2].clone();
    big["text"] = json!("x".repeat(20000));
    for _ in 0..4000 {
        api.tell(&big);
    }
    // its thread waits in a write until the write's limit (10 s) or the connection ends: ended here
    drop(f);
    assert!(
        notes.has("the local API: /events client 1 dropped, "),
        "a client dropped is noted ({:?})",
        notes.lines()
    );
    let dropped = notes
        .lines()
        .into_iter()
        .find(|l| l.contains("client 1 dropped"))
        .unwrap();
    let behind: usize = dropped
        .split("dropped, ")
        .nth(1)
        .and_then(|r| r.split(" events behind, after ").next())
        .and_then(|n| n.parse().ok())
        .unwrap_or(0);
    assert!(
        behind >= QUEUE && dropped.contains(" events written (0 now)"),
        "with how far behind it was (at least QUEUE: the queue, and one in its write), the events written and the clients now ({dropped})"
    );
    assert!(
        until(|| list() == json!({"clients": []})),
        "and is no longer listed"
    );

    // the reader's close ends a client: noted as such
    let (mut h, _) = listen(port);
    events_of(&mut h, 1);
    assert!(notes.has("the local API: /events client 3 joined (1 now)"));
    api.close();
    // written when close returns: a reader that ends after it has noted its clients' ends
    assert!(
        notes
            .lines()
            .iter()
            .any(|l| l
                .starts_with("the local API: /events client 3 ended by the reader's close after ")),
        "a client the close ends is noted before close returns ({:?})",
        notes.lines()
    );
}

/// A writer whose write never returns: a stderr that nobody reads.
/// A stderr that nobody reads until `go` is set: each write waits for it, then keeps the bytes.
#[derive(Clone, Default)]
struct Held {
    go: std::sync::Arc<std::sync::atomic::AtomicBool>,
    notes: Notes,
}

impl Write for Held {
    fn write(&mut self, data: &[u8]) -> std::io::Result<usize> {
        while !self.go.load(std::sync::atomic::Ordering::Relaxed) {
            thread::sleep(Duration::from_millis(10));
        }
        self.notes.write(data)
    }
    fn flush(&mut self) -> std::io::Result<()> {
        Ok(())
    }
}

#[test]
fn notes_nobody_writes_hold_no_client_and_no_close() {
    let held = Held::default();
    let mut api = Api::start_noted(0, wait(), Some(Box::new(held.clone()))).unwrap();
    // more joins than the notes' queue holds: each client still gets its answer and its snapshot
    // (`listen` gives up after `ANSWER_WAIT`)
    let clients: Vec<_> = (0..300)
        .map(|_| {
            let (mut f, head) = listen(api.port);
            assert!(head.starts_with("http/1.0 200"), "answered ({head})");
            events_of(&mut f, 1);
            f
        })
        .collect();
    let began = Instant::now();
    api.close();
    assert!(
        began.elapsed() < Duration::from_secs(4),
        "close waits for the notes a limited time ({:?})",
        began.elapsed()
    );
    drop(clients);
    // stderr read again: the notes that waited are written, then how many were lost, with no
    // later note needed to carry the count
    held.go.store(true, std::sync::atomic::Ordering::Relaxed);
    assert!(
        held.notes.has("the local API: ")
            && until(|| held
                .notes
                .lines()
                .iter()
                .any(|l| l.contains(" notes lost: the notes' queue was full"))),
        "the lost notes are counted ({:?})",
        held.notes.lines().last()
    );
}
