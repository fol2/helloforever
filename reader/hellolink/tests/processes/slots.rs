//! The slot writer (`hellolink write`, src/slots.rs) against bytes written out by hand from
//! tools/hellolink.py, against the Python checks (tests/strip_watch_test.py and
//! tests/hellolink_assist_test.py), and against the Python tool on the same writes.

use hellolink::slots::{check_assist, inbox_file, lua_string, strip_ask, write};
use serde_json::{Value, json};
use std::fs;
use std::io::Write;
use std::path::{Path, PathBuf};
use std::process::{Command, Output, Stdio};
use std::thread;
use std::time::Duration;

const READER: &str = env!("CARGO_BIN_EXE_hellolink");
const VECTORS: &str = concat!(env!("CARGO_MANIFEST_DIR"), "/../../tests/vectors");
/// The Python tool's slot files (tools/hellolink.py, deleted in #195 step 3c) after each of `steps()`.
const SLOT_FILES: &str = concat!(
    env!("CARGO_MANIFEST_DIR"),
    "/tests/slots/python_slot_files.json"
);

fn folder(name: &str) -> PathBuf {
    let dir = Path::new(env!("CARGO_TARGET_TMPDIR")).join(format!("slots-{name}"));
    let _ = fs::remove_dir_all(&dir);
    fs::create_dir_all(&dir).unwrap();
    dir
}

/// `n` slots, each with the file `install` writes.
fn slots_in(name: &str, n: usize) -> PathBuf {
    let addons = folder(name);
    for i in 1..=n {
        let slot = addons.join(format!("HelloLink_S{i:03}"));
        fs::create_dir_all(&slot).unwrap();
        fs::write(slot.join("Inbox.lua"), inbox_file(0, "", n, None, None, 0)).unwrap();
    }
    addons
}

fn slot(addons: &Path, i: usize) -> String {
    let raw = fs::read(addons.join(format!("HelloLink_S{i:03}/Inbox.lua"))).unwrap();
    raw.iter().map(|&b| b as char).collect() // latin-1, as the Python checks read it
}

fn run(program: &[&str], args: &[&str], stdin: Option<&str>) -> Output {
    let mut child = Command::new(program[0])
        .args(&program[1..])
        .args(args)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .unwrap();
    let mut input = child.stdin.take().unwrap();
    // a program that refuses its arguments may end before it reads: its exit code is the answer
    if let Err(e) = input.write_all(stdin.unwrap_or("").as_bytes()) {
        assert_eq!(e.kind(), std::io::ErrorKind::BrokenPipe, "{e}");
    }
    drop(input);
    child.wait_with_output().unwrap()
}

fn contains(hay: &[u8], needle: &[u8]) -> bool {
    hay.windows(needle.len()).any(|w| w == needle)
}

fn rust(args: &[&str], stdin: Option<&str>) -> Output {
    run(&[READER, "write"], args, stdin)
}

fn set() -> Value {
    json!({"session": 4711, "seq": 12, "cards": [
        {"id": "c1", "kind": "next", "prio": 2, "src": "rxp", "at": 100, "ttl": 60,
         "text": "Hand in the quest", "basis": "step 4", "detail": "at the inn"}]})
}

/// `X = <a hard text>`, then a slot file whose card has hard text and a field the spec does
/// not have: what the encoder writes for tests/vectors/hard.lua.
fn hard_lua() -> Vec<u8> {
    let mut hard = "say \"hi\" \\ back ]] end --[[ x\nline two\r\0 nul \u{e9} \u{4f60}\u{597d}"
        .as_bytes()
        .to_vec();
    hard.extend(b"\xff\xfe end");
    let mut out = b"X = ".to_vec();
    out.extend(lua_string(&hard));
    out.push(b'\n');
    let set = check_assist(&json!({"session": 4711, "seq": 12, "re": 3, "cards": [
        {"id": "session", "kind": "event", "prio": 3, "src": "companion", "at": 1794516370, "ttl": 600,
         "text": "a \"quote\" ]] and \\ and\nbreak", "basis": "\u{e9} ]=] [[x]]", "extra": "dropped"}]}))
    .unwrap();
    out.extend(inbox_file(1, "", 1, None, Some(&set), 2));
    out
}

#[test]
fn the_slot_file_as_written_out_by_hand() {
    assert_eq!(
        inbox_file(7, "hi", 3, None, None, 0),
        b"HelloLink_Inbox = { seq = 7, text = \"hi\", slots = 3 }\n"
    );
    assert_eq!(
        inbox_file(7, "hi", 3, Some((4711, 3)), None, 0),
        b"HelloLink_Inbox = { seq = 7, text = \"hi\", slots = 3, strip = { session = 4711, depth = 2 } }\n"
    );
    // docs/specs/232.md, part C: a request for more than 3 bits names them; 3 stays `depth = 2`
    assert_eq!(
        inbox_file(7, "hi", 3, Some((4711, 6)), None, 0),
        b"HelloLink_Inbox = { seq = 7, text = \"hi\", slots = 3, strip = { session = 4711, bits = 6 } }\n"
    );
    let a = check_assist(&json!({"session": 4711, "seq": 12, "re": 3, "cards": [
        {"text": "x", "prio": 2, "id": "a", "kind": "tip", "extra": "dropped", "ttl": null}]}))
    .unwrap();
    assert_eq!(
        inbox_file(7, "", 1, Some((9, 3)), Some(&a), 100),
        b"HelloLink_Inbox = { seq = 7, text = \"\", slots = 1, strip = { session = 9, depth = 2 }, \
          assist = { session = 4711, seq = 12, t = 100, re = 3, cards = { { id = \"a\", kind = \"tip\", \
          prio = 2, text = \"x\" } } } }\n"
            .to_vec(),
        "the fields in the spec's order; a field the spec does not have, or a null, is left out"
    );
    let empty = check_assist(&json!({"session": 1, "seq": 2, "cards": []})).unwrap();
    assert_eq!(
        inbox_file(7, "", 1, None, Some(&empty), 5),
        b"HelloLink_Inbox = { seq = 7, text = \"\", slots = 1, assist = { session = 1, seq = 2, t = 5, cards = {} } }\n"
    );
    // the vector, written by hand from the spec (tests/vectors/assist_inbox.lua)
    let set = check_assist(&json!({"session": 4711, "seq": 12, "re": 3, "cards": [
        {"id": "session", "kind": "event", "prio": 3, "src": "companion", "at": 1794516370, "ttl": 600,
         "text": "This session: 42 fights, 1 death, 14,200 XP an hour", "basis": "the strip since 20:14"}]}))
    .unwrap();
    assert_eq!(
        inbox_file(
            1794516378971,
            "",
            200,
            Some((4711, 3)),
            Some(&set),
            1794516378
        ),
        fs::read(format!("{VECTORS}/assist_inbox.lua")).unwrap(),
        "the tool writes the hand-made slot file byte for byte"
    );
    // hard text and an odd card, as tests/hellolink_assist_test.lua reads them back in Lua
    assert_eq!(
        hard_lua(),
        fs::read(format!("{VECTORS}/hard.lua")).unwrap(),
        "the encoder writes tests/vectors/hard.lua, which Lua reads back byte for byte"
    );
    assert_eq!(
        lua_string(b"a\"b\\c\n\x7f\xc3\xa9\xff\0"),
        b"\"a\\\"b\\\\c\\010\\127\xc3\xa9\xff\\000\"",
        "a quote and a backslash get a backslash, control bytes three digits, the rest as it is"
    );
}

#[test]
fn the_request_in_the_slots() {
    // tests/strip_watch_test.py, "the request in the slots"
    let addons = slots_in("request", 3);
    write(&addons, Some(""), Some((4711, 3)), None).unwrap();
    let s = slot(&addons, 2);
    assert!(
        s.contains("strip = { session = 4711, depth = 2 }")
            && s.starts_with("HelloLink_Inbox = { seq = "),
        "the request is written to every slot as the strip field of the spec"
    );
    write(&addons, Some("hello"), None, None).unwrap();
    let s = slot(&addons, 3);
    assert!(
        s.contains("strip = { session = 4711, depth = 2 }") && s.contains("text = \"hello\""),
        "a later write of a text keeps the request: the addon may not have looked yet"
    );
    write(&addons, Some(""), Some((4712, 3)), None).unwrap();
    let s = slot(&addons, 1);
    assert!(
        s.contains("session = 4712") && !s.contains("4711"),
        "a request for another session replaces it"
    );
    let fresh = slots_in("fresh", 2);
    write(&fresh, Some("hello"), None, None).unwrap();
    assert!(
        !slot(&fresh, 1).contains("strip"),
        "with no request there is no strip field"
    );
    // a quiet write: the library prints nothing; only the command says what it wrote
    assert!(
        strip_ask(&inbox_file(
            1,
            "\", strip = { session = 1, depth = 2 } }",
            1,
            None,
            None,
            0
        ))
        .is_none()
            && strip_ask(&inbox_file(1, "x", 1, Some((77, 3)), None, 0)) == Some((77, 3)),
        "the slot writer does not take words in a text for a request"
    );
    assert_eq!(
        strip_ask(b"HelloLink_Inbox = { seq = 7, text = \"hi\", slots = 3, strip = { session = 4711, bits = 6 } }\n"),
        Some((4711, 6)),
        "a request by bits, written by hand, reads back with its bits"
    );
    assert_eq!(
        strip_ask(b"HelloLink_Inbox = { seq = 7, text = \"hi\", strip = { session = 4711, depth = 2 } }\n"),
        Some((4711, 3)),
        "an old request (depth = 2) reads back as 3 bits"
    );
    write(
        &fresh,
        Some("he said \", strip = { session = 1, depth = 2 } }"),
        None,
        None,
    )
    .unwrap();
    fs::remove_file(fresh.join("HelloLink_S001/.parts.json")).unwrap(); // as an old slot
    write(&fresh, Some("next"), None, None).unwrap();
    assert!(
        !slot(&fresh, 1).contains("strip"),
        "so a text that looks like a request leaves none behind"
    );
    // a request by bits (docs/specs/232.md, part C) is carried over as the old one is
    let bits = slots_in("bits", 2);
    let parts = |a: &Path| fs::read_to_string(a.join("HelloLink_S001/.parts.json")).unwrap();
    write(&bits, Some(""), Some((4711, 6)), None).unwrap();
    write(&bits, Some("hello"), None, None).unwrap();
    assert!(
        slot(&bits, 2).contains("strip = { session = 4711, bits = 6 } }")
            && parts(&bits).contains("\"strip\": 4711, \"stripBits\": 6"),
        "a later write of a text keeps the bits: {}",
        parts(&bits)
    );
    fs::remove_file(bits.join("HelloLink_S001/.parts.json")).unwrap(); // as an old slot
    write(&bits, Some("next"), None, None).unwrap();
    assert!(
        slot(&bits, 1).contains("strip = { session = 4711, bits = 6 } }"),
        "a slot with no parts file keeps a request by bits"
    );
    write(&bits, Some(""), Some((4711, 3)), None).unwrap();
    assert!(
        slot(&bits, 1).contains("strip = { session = 4711, depth = 2 } }")
            && !parts(&bits).contains("stripBits"),
        "a request for 3 bits is the old one again, and the parts file as an older writer has it"
    );
    let racers: Vec<_> = (0..16)
        .map(|i| {
            let mut c = Command::new(READER);
            c.args(["write", addons.to_str().unwrap(), &format!("text {i}")]);
            if i == 7 {
                c.args(["--strip-session", "5000"]);
            }
            c.stdout(Stdio::null()).spawn().unwrap()
        })
        .collect();
    for mut r in racers {
        assert!(r.wait().unwrap().success());
    }
    write(&addons, Some("last"), None, None).unwrap();
    assert!(
        (1..=3).all(|i| slot(&addons, i).contains("session = 5000")),
        "sixteen writers at once, one of them a request: the request is still there after all of them"
    );
}

#[test]
fn the_assist_part() {
    // tests/hellolink_assist_test.py, sections 2 and 3, through the command
    let addons = slots_in("assist", 3);
    let a = addons.to_str().unwrap();
    rust(&[a, "a question's text"], None);
    let seq = slot(&addons, 1)
        .split("seq = ")
        .nth(1)
        .unwrap()
        .split(',')
        .next()
        .unwrap()
        .to_string();
    let done = rust(&[a, "--assist", "-"], Some(&set().to_string()));
    assert!(done.status.success(), "write --assist exits 0");
    assert_eq!(
        String::from_utf8_lossy(&done.stdout).trim(),
        format!(
            "wrote {} bytes to 3 slots",
            fs::read(addons.join("HelloLink_S001/Inbox.lua"))
                .unwrap()
                .len()
        ),
        "the command says what it wrote"
    );
    let s1 = slot(&addons, 1);
    assert!(
        (1..=3).all(|i| slot(&addons, i).contains("assist = { session = 4711, seq = 12, t = ")),
        "write --assist puts the part in every slot"
    );
    assert!(
        s1.contains(&format!("seq = {seq},"))
            && s1.contains("text = \"a question's text\"")
            && s1.contains("slots = 3,"),
        "...and keeps the top seq and text"
    );
    let t: i64 = s1
        .split(", t = ")
        .nth(1)
        .unwrap()
        .split(',')
        .next()
        .unwrap()
        .parse()
        .unwrap();
    let now = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap()
        .as_secs() as i64;
    assert!((t - now).abs() <= 5, "...with t the time of the write");
    rust(&[a, "a new text"], None);
    let s2 = slot(&addons, 1);
    assert!(
        s2.contains(&format!("assist = {{ session = 4711, seq = 12, t = {t}"))
            && !s2.contains(&format!("seq = {seq},"))
            && s2.contains("\"a new text\""),
        "a text write carries the assist part over, and has a new seq"
    );
    let seq2 = s2
        .split("seq = ")
        .nth(1)
        .unwrap()
        .split(',')
        .next()
        .unwrap()
        .to_string();
    rust(&[a, "--strip-session", "4711"], None);
    let s3 = slot(&addons, 1);
    assert!(
        s3.contains(&format!("seq = {seq2},"))
            && s3.contains("\"a new text\"")
            && s3.contains("strip = { session = 4711, depth = 2 }")
            && s3.contains("assist = { session = 4711"),
        "a strip write keeps the top seq, the text and the assist part"
    );
    let mut empty = set();
    empty["seq"] = json!(13);
    empty["cards"] = json!([]);
    rust(&[a, "--assist", "-"], Some(&empty.to_string()));
    let s4 = slot(&addons, 1);
    assert!(
        s4.contains("strip = { session = 4711, depth = 2 }")
            && s4.contains("seq = 13, t = ")
            && s4.contains("cards = {}"),
        "an assist write keeps the strip request; an empty set is written as such"
    );

    let old = slots_in("old", 2);
    for i in 1..=2 {
        fs::write(
            old.join(format!("HelloLink_S{i:03}/Inbox.lua")),
            b"HelloLink_Inbox = { seq = 123, text = \"old \\\"q\\\" \\\\ \\195\\169 end\", strip = { session = 9, depth = 2 } }\n",
        )
        .unwrap();
    }
    let done = rust(
        &[old.to_str().unwrap(), "--assist", "-"],
        Some(&set().to_string()),
    );
    let o = slot(&old, 1);
    assert!(
        done.status.success()
            && o.contains("seq = 123,")
            && o.contains("strip = { session = 9, depth = 2 }")
            && contains(
                &fs::read(old.join("HelloLink_S001/Inbox.lua")).unwrap(),
                b"\"old \\\"q\\\" \\\\ \xc3\xa9 end\""
            ),
        "an old slot's text, its seq and its request stay through the first assist write ({o})"
    );

    let before = slot(&addons, 1);
    let card = set()["cards"][0].clone();
    let with = |k: &str, v: Value| {
        let mut s = set();
        s[k] = v;
        s.to_string()
    };
    let card_with = |k: &str, v: Value| {
        let mut c = card.clone();
        c[k] = v;
        with("cards", json!([c]))
    };
    for (label, bad) in [
        ("nine cards", with("cards", json!(vec![card.clone(); 9]))),
        (
            "a session that is no whole number",
            with("session", json!(4.5)),
        ),
        ("a card that is no table", with("cards", json!(["x"]))),
        ("a text that is a number", card_with("text", json!(7))),
        ("a prio that is a word", card_with("prio", json!("high"))),
        (
            "no cards list",
            json!({"session": 4711, "seq": 1}).to_string(),
        ),
        ("not JSON", "{".to_string()),
    ] {
        let done = rust(&[a, "--assist", "-"], Some(&bad));
        assert!(
            !done.status.success() && slot(&addons, 1) == before,
            "refused, and nothing changed: {label}"
        );
    }
    let done = rust(&[a], None);
    assert!(
        !done.status.success() && slot(&addons, 1) == before,
        "a write with nothing to write is refused"
    );
}

/// A slot file's `way` part, to the file's end, with its `t` taken out.
fn way_of(s: &str) -> String {
    let (_, part) = s
        .split_once(", way = ")
        .unwrap_or_else(|| panic!("no way part: {s}"));
    let (head, rest) = part.split_once(", t = ").unwrap();
    let end = rest.find([',', ' ']).unwrap();
    format!("{head}, t = T{}", &rest[end..])
}

#[test]
fn a_waypoint_in_the_slots() {
    // #799: the `way` part, a waypoint for HelloLink to show (docs/STRIP.md, section 12)
    let addons = slots_in("way", 3);
    let a = addons.to_str().unwrap();
    let way = json!({"session": 4711, "seq": 12, "map": 1434, "x": 21823, "y": 7799,
        "name": "Silverleaf \"patch\"", "extra": "dropped"});
    rust(&[a, "a text"], None);
    rust(&[a, "--strip-session", "4711"], None);
    rust(&[a, "--assist", "-"], Some(&set().to_string()));
    let before = slot(&addons, 1);
    let done = rust(&[a, "--way", "-"], Some(&way.to_string()));
    assert!(
        done.status.success(),
        "write --way exits 0: {}",
        String::from_utf8_lossy(&done.stderr)
    );
    let vector = fs::read_to_string(format!("{VECTORS}/way_inbox.lua")).unwrap();
    assert!(
        (1..=3).all(|i| way_of(&slot(&addons, i)) == way_of(&vector)),
        "every slot has the part of the hand-made file: {}",
        slot(&addons, 1)
    );
    assert!(
        slot(&addons, 1).starts_with(before.strip_suffix(" }\n").unwrap()),
        "...and the text, the request and the cards as they were"
    );
    let t: i64 = slot(&addons, 1)
        .rsplit_once(", t = ")
        .unwrap()
        .1
        .split(',')
        .next()
        .unwrap()
        .parse()
        .unwrap();
    let now = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap()
        .as_secs() as i64;
    assert!((now - 60..=now).contains(&t), "t is the time of the write");
    let whole = |s: &str| s.split_once(", way = ").unwrap().1.to_string();
    let kept = whole(&slot(&addons, 1));
    write(&addons, Some("later"), None, None).unwrap();
    assert_eq!(
        whole(&slot(&addons, 2)),
        kept,
        "a later write of another part keeps the waypoint and its t"
    );

    let good = slot(&addons, 1);
    let with = |k: &str, v: Value| {
        let mut w = way.clone();
        w[k] = v;
        w.to_string()
    };
    for (label, bad) in [
        (
            "a session that is no whole number",
            with("session", json!(4.5)),
        ),
        ("no seq", with("seq", Value::Null)),
        ("no map", with("map", Value::Null)),
        ("an x that is part of 1", with("x", json!(0.21823))),
        ("an x over 100000", with("x", json!(100001))),
        ("a y under 0", with("y", json!(-1))),
        ("a name that is a number", with("name", json!(7))),
        ("an empty name", with("name", json!(""))),
        ("a name of 61 bytes", with("name", json!("n".repeat(61)))),
        ("a name of two lines", with("name", json!("a\nb"))),
        ("clear that is no true", with("clear", json!(1))),
        ("no object", "[]".into()),
        ("not JSON", "{".into()),
    ] {
        let done = rust(&[a, "--way", "-"], Some(&bad));
        assert!(
            !done.status.success() && slot(&addons, 1) == good,
            "refused, and nothing changed: {label}"
        );
    }
    let done = rust(&[a, "a text", "--way", "-"], Some(&way.to_string()));
    assert!(
        !done.status.success() && slot(&addons, 1) == good,
        "--way is written by itself"
    );

    let clear = json!({"session": 4711, "seq": 13, "clear": true, "map": 1434});
    assert!(
        rust(&[a, "--way", "-"], Some(&clear.to_string()))
            .status
            .success()
    );
    assert_eq!(
        way_of(&slot(&addons, 3)),
        "{ session = 4711, seq = 13, t = T, clear = true } }\n",
        "a request to clear has no place and no name"
    );
}

/// The slot files with the clock's numbers (the top seq, `t`) taken out.
fn timeless(addons: &Path, n: usize) -> Vec<String> {
    (1..=n)
        .map(|i| {
            let s = slot(addons, i);
            let (head, rest) = s.split_once(", text = ").unwrap();
            assert!(head.starts_with("HelloLink_Inbox = { seq = "));
            let rest = match rest.split_once(", t = ") {
                Some((a, b)) => format!("{a}, t = T{}", &b[b.find(',').unwrap()..]),
                None => rest.to_string(),
            };
            format!("HelloLink_Inbox = {{ seq = N, text = {rest}")
        })
        .collect()
}

/// The eight writes the Python tool's slot files are kept for: a text, a set of cards, a hard
/// text, a request, odd cards, stdin, an empty set, a new request.
fn steps() -> Vec<(Vec<&'static str>, Option<String>)> {
    let hard = "say \"hi\" \\ back ]] end --[[ x\nline two\r nul \u{e9} \u{4f60}\u{597d} \u{7f}";
    let mut odd = set();
    odd["cards"][0]["text"] = json!("a \"quote\" ]] and \\ and\nbreak");
    odd["cards"][0]["basis"] = json!("\u{e9} ]=] [[x]]");
    odd["re"] = json!(11);
    let mut empty = set();
    empty["cards"] = json!([]);
    vec![
        (vec!["a question's text"], None),
        (vec!["--assist", "-"], Some(set().to_string())),
        (vec![hard], None),
        (vec!["--strip-session", "4711"], None),
        (vec!["--assist", "-"], Some(odd.to_string())),
        (vec!["-"], Some("from stdin\n".into())),
        (vec!["--assist", "-"], Some(empty.to_string())),
        (vec!["", "--strip-session", "4712"], None),
    ]
}

#[test]
fn the_same_slot_files_as_the_python_tool() {
    let want: Vec<Vec<String>> =
        serde_json::from_str(&fs::read_to_string(SLOT_FILES).unwrap()).unwrap();
    let rs = slots_in("rs", 3);
    let dir = rs.to_str().unwrap();
    for (i, (args, stdin)) in steps().into_iter().enumerate() {
        let all: Vec<&str> = [dir].into_iter().chain(args.iter().copied()).collect();
        let done = rust(&all, stdin.as_deref());
        assert!(
            done.status.success(),
            "step {i}: {}",
            String::from_utf8_lossy(&done.stderr)
        );
        assert_eq!(
            String::from_utf8_lossy(&done.stdout),
            format!(
                "wrote {} bytes to 3 slots\n",
                fs::read(rs.join("HelloLink_S001/Inbox.lua")).unwrap().len()
            ),
            "step {i}: what the command says"
        );
        assert_eq!(
            timeless(&rs, 3),
            want[i],
            "step {i}: the Rust writer's slot files are the Python tool's"
        );
    }
}

// --- review round 1 of #204 ---

#[test]
fn a_file_that_holds_the_same_is_not_written_again() {
    // the reader may ask for the same request again (#826)
    use std::os::unix::fs::MetadataExt;
    let addons = slots_in("same", 2);
    write(&addons, None, Some((4711, 3)), None).unwrap();
    // each write puts a new file in the old one's place
    let made = || {
        [
            "HelloLink_S001/Inbox.lua",
            "HelloLink_S001/.parts.json",
            "HelloLink_S002/Inbox.lua",
        ]
        .map(|f| {
            let m = fs::metadata(addons.join(f)).unwrap();
            (m.ino(), m.mtime_nsec())
        })
    };
    let before = made();
    thread::sleep(Duration::from_millis(20));
    write(&addons, None, Some((4711, 3)), None).unwrap();
    assert_eq!(made(), before, "the same content: no file is written");
    write(&addons, None, Some((4712, 3)), None).unwrap();
    assert!(
        made().iter().zip(before).all(|(a, b)| *a != b),
        "a new request is written to every slot"
    );
}

#[test]
fn the_slot_files_are_the_players_only() {
    use std::os::unix::fs::PermissionsExt;
    let rs = slots_in("mode-rs", 1);
    rust(&[rs.to_str().unwrap(), "x"], None);
    for file in ["HelloLink_S001/Inbox.lua", "HelloLink_S001/.parts.json"] {
        let mode = |dir: &Path| fs::metadata(dir.join(file)).unwrap().permissions().mode() & 0o777;
        assert_eq!(
            mode(&rs),
            0o600,
            "{file}: 0600, as the Python tool's mkstemp"
        );
    }
}

#[test]
fn writers_at_once_share_one_lock() {
    let addons = slots_in("mixed-race", 3);
    let dir = addons.to_str().unwrap().to_string();
    let racers: Vec<_> = (0..24)
        .map(|i| {
            let text = format!("text {i}");
            let mut args = vec![dir.as_str(), text.as_str()];
            if i == 11 {
                args.extend(["--strip-session", "5000"]);
            }
            Command::new(READER)
                .arg("write")
                .args(&args)
                .stdout(Stdio::null())
                .spawn()
                .unwrap()
        })
        .collect();
    for mut r in racers {
        assert!(r.wait().unwrap().success());
    }
    rust(&[&dir, "last"], None);
    assert!(
        (1..=3).all(|i| slot(&addons, i).contains("session = 5000")),
        "24 writers at once, one of them a request: the request is still there after all of them"
    );
}

#[test]
fn a_parts_file_that_cannot_be_read_is_not_written_over() {
    let addons = slots_in("bad-parts", 2);
    let a = addons.to_str().unwrap();
    rust(&[a, "--assist", "-"], Some(&set().to_string()));
    fs::write(
        addons.join("HelloLink_S001/.parts.json"),
        b"{\"assist\": {\"cards\": [{\"ttl\": 1e999}]}}",
    )
    .unwrap();
    let before = slot(&addons, 1);
    let done = rust(&[a, "a text"], None);
    assert!(
        !done.status.success()
            && String::from_utf8_lossy(&done.stderr).contains("nothing was written")
            && slot(&addons, 1) == before,
        "a parts file the writer cannot read is refused, and the slots keep their parts ({})",
        String::from_utf8_lossy(&done.stderr)
    );
}

#[test]
fn a_writer_waits_for_the_lock_with_a_limit() {
    let addons = slots_in("held-lock", 1);
    let held = fs::File::create(addons.join("HelloLink_S001/.lock")).unwrap();
    held.lock().unwrap();
    let before = slot(&addons, 1);
    let began = std::time::Instant::now();
    let done = rust(&[addons.to_str().unwrap(), "x"], None);
    let took = began.elapsed().as_secs_f64();
    assert!(
        !done.status.success() && (9.0..14.0).contains(&took) && slot(&addons, 1) == before,
        "a lock held by another writer is waited for 10 s, then the write fails and changes nothing ({took:.1} s; {})",
        String::from_utf8_lossy(&done.stderr)
    );
}

#[test]
fn the_parts_file_is_written_as_python_writes_it() {
    // keys already in sorted order, so Python's order (the order it read) is the sorted one
    let parts = b"{\"seq\": 1, \"strip\": 4, \"text\": \"t\"}";
    let a = slots_in("parts-rs", 1);
    fs::write(a.join("HelloLink_S001/.parts.json"), parts).unwrap();
    let done = rust(&[a.to_str().unwrap(), "h\u{e9}llo \u{1f44d} \"q\""], None);
    assert!(
        done.status.success(),
        "{}",
        String::from_utf8_lossy(&done.stderr)
    );
    let raw = fs::read_to_string(a.join("HelloLink_S001/.parts.json")).unwrap();
    let seq = serde_json::from_str::<Value>(&raw).unwrap()["seq"].to_string();
    let written = raw.replacen(&format!("\"seq\": {seq}"), "\"seq\": SEQ", 1);
    // json.dumps: ", " and ": ", every character beyond ASCII as \u escapes (UTF-16 pairs)
    assert_eq!(
        written,
        "{\"seq\": SEQ, \"strip\": 4, \"text\": \"h\\u00e9llo \\ud83d\\udc4d \\\"q\\\"\"}"
    );
}
