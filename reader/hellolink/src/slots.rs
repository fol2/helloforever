//! The slot writer, as `write` in tools/hellolink.py (docs/specs/115.md, section 6).
//!
//! The slot file has four parts, each with one writer: the text (`seq`, `text`; `/hlink`),
//! the reader's request to the strip (`strip`, docs/specs/29.md, section 3), the assistant's
//! set of cards (`assist`) and a waypoint (`way`, docs/STRIP.md, section 12). A write replaces
//! its own part and carries the others over; a write of another part keeps the top `seq` and
//! `text`, so `/hlink` does not show an old text as new. The parts live in `.parts.json`
//! beside the first slot, which the game never reads; the Python tool reads and writes the
//! same file, under the same lock. The slot files are byte for byte those of the Python tool,
//! which has no `way`.

use serde_json::{Map, Value, json};
use std::fs::{self, OpenOptions};
use std::io::{self, Write};
use std::os::unix::fs::{MetadataExt, OpenOptionsExt};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{Duration, Instant};
use std::time::{SystemTime, UNIX_EPOCH};

/// How long a write waits for another writer's lock.
pub const LOCK_WAIT: Duration = Duration::from_secs(10);

const CARD_FIELDS: [&str; 9] = [
    "id", "kind", "prio", "src", "at", "ttl", "text", "basis", "detail",
];
/// The card fields that are strings; the others are whole numbers.
const CARD_TEXT: [&str; 6] = ["id", "kind", "src", "text", "basis", "detail"];

/// A Lua string literal of the bytes: data, never code.
pub fn lua_string(text: &[u8]) -> Vec<u8> {
    let mut out = vec![b'"'];
    for &b in text {
        match b {
            b'"' | b'\\' => out.extend([b'\\', b]),
            // control bytes, newline included
            0..0x20 | 0x7F => out.extend(format!("\\{b:03}").bytes()),
            _ => out.push(b),
        }
    }
    out.push(b'"');
    out
}

/// A JSON number that is a whole number (Python's int, not float, not bool).
fn whole(v: Option<&Value>) -> bool {
    v.and_then(Value::as_number)
        .is_some_and(|n| n.is_i64() || n.is_u64())
}

/// The set as the tool can write it: whole numbers and strings where the spec has them, at
/// most 8 cards; a field a card does not need is left out. The addon checks the rest
/// (section 6, "What HelloLink takes").
pub fn check_assist(a: &Value) -> Result<Value, String> {
    let Some(a) = a.as_object() else {
        return Err("the set needs whole numbers session and seq".into());
    };
    if !whole(a.get("session")) || !whole(a.get("seq")) {
        return Err("the set needs whole numbers session and seq".into());
    }
    let re = a.get("re").filter(|v| !v.is_null());
    if re.is_some() && !whole(re) {
        return Err("re is a whole number or absent".into());
    }
    let cards = match a.get("cards").and_then(Value::as_array) {
        Some(cards) if cards.len() <= 8 => cards,
        _ => return Err("cards is a list of at most 8".into()),
    };
    let mut out = Vec::new();
    for c in cards {
        let c = c.as_object().ok_or("a card is an object")?;
        let mut card = Map::new();
        for k in CARD_FIELDS {
            let Some(v) = c.get(k).filter(|v| !v.is_null()) else {
                continue;
            };
            let right = if CARD_TEXT.contains(&k) {
                v.is_string()
            } else {
                whole(Some(v))
            };
            if !right {
                return Err(format!("card field {k} has the wrong type"));
            }
            card.insert(k.into(), v.clone());
        }
        out.push(Value::Object(card));
    }
    Ok(json!({"session": a["session"], "seq": a["seq"], "re": re, "cards": out}))
}

/// A request for a waypoint as the tool can write it (docs/STRIP.md, section 12): a place on a
/// map with a name, or `clear`; other fields are left out. The addon checks it again.
pub fn check_way(w: &Value) -> Result<Value, String> {
    if !whole(w.get("session")) || !whole(w.get("seq")) {
        return Err("the waypoint needs whole numbers session and seq".into());
    }
    match w.get("clear") {
        None | Some(Value::Null) => {}
        Some(Value::Bool(true)) => {
            return Ok(json!({"session": w["session"], "seq": w["seq"], "clear": true}));
        }
        Some(_) => return Err("clear is true or absent".into()),
    }
    let within = |k: &str, low: i64, high: i64| {
        w.get(k)
            .and_then(Value::as_i64)
            .is_some_and(|v| (low..=high).contains(&v))
    };
    if !within("map", 1, i64::from(i32::MAX)) {
        return Err("map is a whole number, the client's map id".into());
    }
    if !within("x", 0, 100_000) || !within("y", 0, 100_000) {
        return Err("x and y are whole numbers, 0 to 100000".into());
    }
    let name = w.get("name").and_then(Value::as_str).unwrap_or_default();
    if name.is_empty() || name.len() > 60 || name.contains('\n') {
        return Err("name is one line of 1 to 60 bytes".into());
    }
    Ok(
        json!({"session": w["session"], "seq": w["seq"], "map": w["map"], "x": w["x"],
        "y": w["y"], "name": name}),
    )
}

/// The `way` part: a waypoint checked by check_way, with the time `t` of its write.
fn way_lua(w: &Value) -> Vec<u8> {
    let fields: Vec<Vec<u8>> = ["session", "seq", "t", "map", "x", "y", "name", "clear"]
        .iter()
        .filter_map(|k| {
            w.get(k)
                .map(|v| [format!("{k} = ").into_bytes(), lua_value(v)].concat())
        })
        .collect();
    [b"{ ".to_vec(), fields.join(&b", "[..]), b" }".to_vec()].concat()
}

/// A whole number, a string or `true` as the Lua file has it.
fn lua_value(v: &Value) -> Vec<u8> {
    match v {
        Value::String(s) => lua_string(s.as_bytes()),
        v => v.to_string().into_bytes(),
    }
}

fn assist_lua(a: &Value, t: i64) -> Vec<u8> {
    let mut items = vec![
        format!("session = {}", a["session"]).into_bytes(),
        format!("seq = {}", a["seq"]).into_bytes(),
        format!("t = {t}").into_bytes(),
    ];
    if let Some(re) = a.get("re").filter(|v| !v.is_null()) {
        items.push(format!("re = {re}").into_bytes());
    }
    let cards: Vec<Vec<u8>> = a["cards"]
        .as_array()
        .map(Vec::as_slice)
        .unwrap_or_default()
        .iter()
        .map(|c| {
            let fields: Vec<Vec<u8>> = CARD_FIELDS
                .iter()
                .filter_map(|k| {
                    c.get(k)
                        .map(|v| [format!("{k} = ").into_bytes(), lua_value(v)].concat())
                })
                .collect();
            [b"{ ".to_vec(), fields.join(&b", "[..]), b" }".to_vec()].concat()
        })
        .collect();
    items.push(if cards.is_empty() {
        b"cards = {}".to_vec()
    } else {
        [
            b"cards = { ".to_vec(),
            cards.join(&b", "[..]),
            b" }".to_vec(),
        ]
        .concat()
    });
    [b"{ ".to_vec(), items.join(&b", "[..]), b" }".to_vec()].concat()
}

/// A slot's file. `strip` is the session whose strip is asked to fall back, and the bits a
/// square it asks for; `assist` the set of cards (checked by check_assist), written at time `t`.
pub fn inbox_file(
    seq: i64,
    text: &str,
    slots: usize,
    strip: Option<(i64, u8)>,
    assist: Option<&Value>,
    t: i64,
) -> Vec<u8> {
    let mut out = inbox_head(seq, text, slots, strip, assist, t);
    out.extend(b" }\n");
    out
}

/// A slot's file up to its last part, without the closing brace.
fn inbox_head(
    seq: i64,
    text: &str,
    slots: usize,
    strip: Option<(i64, u8)>,
    assist: Option<&Value>,
    t: i64,
) -> Vec<u8> {
    let mut out = format!("HelloLink_Inbox = {{ seq = {seq}, text = ").into_bytes();
    out.extend(lua_string(text.as_bytes()));
    out.extend(format!(", slots = {slots}").bytes());
    if let Some((session, bits)) = strip {
        // 3 bits as `depth = 2`, which every addon reads; more bits by name (docs/specs/232.md, C)
        let want = match bits {
            3 => "depth = 2".to_string(),
            b => format!("bits = {b}"),
        };
        out.extend(format!(", strip = {{ session = {session}, {want} }}").bytes());
    }
    if let Some(a) = assist {
        out.extend(b", assist = ");
        out.extend(assist_lua(a, t));
    }
    out
}

/// The slot folders, `HelloLink_S001` and on, in order.
pub fn slots(addons: &Path) -> Vec<PathBuf> {
    let mut found: Vec<PathBuf> = fs::read_dir(addons)
        .into_iter()
        .flatten()
        .flatten()
        .filter(|e| {
            let name = e.file_name();
            let name = name.to_string_lossy();
            name.len() == 14
                && name.starts_with("HelloLink_S")
                && name[11..].bytes().all(|b| b.is_ascii_digit())
        })
        .map(|e| e.path())
        .filter(|p| p.is_dir())
        .collect();
    found.sort();
    found
}

/// A temporary file of its own per write, then a rename: the game never sees half a file, and
/// two writers at once cannot publish each other's unfinished one. Mode 0600, as Python's
/// mkstemp: the texts and cards are the player's, not other users' of the computer.
fn put(slot: &Path, data: &[u8], name: &str) -> Result<(), String> {
    static NEXT: AtomicU64 = AtomicU64::new(0);
    let n = NEXT.fetch_add(1, Ordering::Relaxed);
    let tmp = slot.join(format!(".inbox-{}-{n}", std::process::id()));
    let written = OpenOptions::new()
        .write(true)
        .create_new(true)
        .mode(0o600)
        .open(&tmp)
        .and_then(|mut f| f.write_all(data))
        .and_then(|_| fs::rename(&tmp, slot.join(name)));
    written.map_err(|e| {
        let _ = fs::remove_file(&tmp);
        format!("{}: {e}", slot.join(name).display())
    })
}

/// A path as Python's pathlib writes it: no empty or `.` parts, no `/` at the end, "." for
/// nothing; a leading `//` (and only exactly two) is kept, as POSIX allows.
pub fn python_path(path: &str) -> String {
    let parts: Vec<&str> = path
        .split('/')
        .filter(|p| !p.is_empty() && *p != ".")
        .collect();
    let root = match path.bytes().take_while(|&b| b == b'/').count() {
        0 => "",
        2 => "//",
        _ => "/",
    };
    match (root, parts.join("/")) {
        ("", rest) if rest.is_empty() => ".".into(),
        (root, rest) => format!("{root}{rest}"),
    }
}

/// The addon `install` copies: HelloLink/ in the checkout this program was built from.
pub const ADDON_SOURCE: &str = concat!(env!("CARGO_MANIFEST_DIR"), "/../../HelloLink");

/// A slot's TOC. `Group` puts the slot under HelloLink in the AddOn list (#173).
fn slot_toc(n: usize) -> String {
    format!(
        "## Interface: 16001\n## Title: HelloLink slot {n:03}\n## LoadOnDemand: 1\n## Group: HelloLink\n\nInbox.lua\n"
    )
}

/// Copies `from` into `to`, folders and all, over what is there; a symbolic link is followed,
/// as Python's copytree does.
fn copy_tree(from: &Path, to: &Path) -> Result<(), String> {
    fn at(p: &Path) -> impl Fn(io::Error) -> String + '_ {
        move |e| format!("{}: {e}", p.display())
    }
    fs::create_dir_all(to).map_err(at(to))?;
    for entry in fs::read_dir(from).map_err(at(from))? {
        let src = entry.map_err(at(from))?.path();
        let dst = to.join(src.file_name().unwrap_or_default());
        if src.is_dir() {
            copy_tree(&src, &dst)?;
        } else {
            // a file copied onto itself would be emptied (Python: shutil's SameFileError)
            let same = |a: &Path, b: &Path| match (fs::metadata(a), fs::metadata(b)) {
                (Ok(a), Ok(b)) => a.dev() == b.dev() && a.ino() == b.ino(),
                _ => false,
            };
            if same(&src, &dst) {
                return Err(format!(
                    "{} and {} are the same file: nothing to install",
                    src.display(),
                    dst.display()
                ));
            }
            fs::copy(&src, &dst).map_err(at(&src))?;
        }
    }
    Ok(())
}

/// `install`: HelloLink and `n` empty slots in `addons`, as `install` in tools/hellolink.py.
/// The client knows only addons that existed when it started: run it while the game is closed.
/// A slot's text, request and cards go back to empty; `.parts.json` is left as it is.
pub fn install(addons: &Path, n: usize) -> Result<(), String> {
    install_from(Path::new(ADDON_SOURCE), addons, n)
}

/// `install` with the addon taken from `source`.
pub fn install_from(source: &Path, addons: &Path, n: usize) -> Result<(), String> {
    copy_tree(source, &addons.join("HelloLink"))?;
    for i in 1..=n {
        let slot = addons.join(format!("HelloLink_S{i:03}"));
        let at = |e: io::Error| format!("{}: {e}", slot.display());
        match fs::create_dir(&slot) {
            Err(e) if !(e.kind() == io::ErrorKind::AlreadyExists && slot.is_dir()) => {
                return Err(at(e));
            }
            _ => {}
        }
        fs::write(slot.join(format!("HelloLink_S{i:03}.toc")), slot_toc(i)).map_err(at)?;
        put(&slot, &inbox_file(0, "", n, None, None, 0), "Inbox.lua")?;
    }
    Ok(())
}

/// Strips the ASCII digits at the end: (the rest, the digits), None when there are none.
fn digits_at_end(data: &[u8]) -> Option<(&[u8], &[u8])> {
    let n = data.iter().rev().take_while(|b| b.is_ascii_digit()).count();
    (n > 0).then(|| data.split_at(data.len() - n))
}

/// The session a slot file asks the strip to fall back in and the bits it asks for, or None.
/// The request is the last field of a file written without an assist part: `", [slots = N, ]strip
/// = { session = S, depth = 2 } }\n` (3 bits, Python's STRIP_ASK) or `..., bits = B } }\n` at its
/// very end. The same words inside the text are followed by the text's closing quote, and a
/// quote inside the text has a backslash, so they cannot end the file this way.
pub fn strip_ask(data: &[u8]) -> Option<(i64, u8)> {
    let rest = data.strip_suffix(b" } }\n")?;
    let (rest, bits) = match rest.strip_suffix(b", depth = 2") {
        Some(rest) => (rest, 3),
        None => {
            let (rest, bits) = digits_at_end(rest)?;
            let bits = std::str::from_utf8(bits).ok()?.parse().ok()?;
            (rest.strip_suffix(b", bits = ")?, bits)
        }
    };
    let (rest, session) = digits_at_end(rest)?;
    let rest = rest.strip_suffix(b"strip = { session = ")?;
    let rest = match rest.strip_suffix(b", ") {
        Some(before) if !before.ends_with(b"\"") => {
            let (before, _) = digits_at_end(before)?;
            before.strip_suffix(b"slots = ")?
        }
        _ => rest,
    };
    if !rest.ends_with(b"\", ") {
        return None;
    }
    Some((std::str::from_utf8(session).ok()?.parse().ok()?, bits))
}

/// Puts a request into the parts: `strip` the session, `stripBits` the bits when they are not 3.
/// A request for 3 bits leaves the parts as an older writer wrote them.
fn put_strip(parts: &mut Map<String, Value>, ask: Option<(i64, u8)>) {
    parts.insert("strip".into(), json!(ask.map(|(session, _)| session)));
    match ask {
        Some((_, bits)) if bits != 3 => parts.insert("stripBits".into(), json!(bits)),
        _ => parts.remove("stripBits"),
    };
}

/// The `seq` and `text` at the head of a slot file written before the parts were kept, or
/// None (Python's OLD_TOP and its unescaping).
pub fn old_top(data: &[u8]) -> Option<(i64, String)> {
    let rest = data.strip_prefix(b"HelloLink_Inbox = { seq = ")?;
    let n = rest.iter().take_while(|b| b.is_ascii_digit()).count();
    let seq = std::str::from_utf8(&rest[..n]).ok()?.parse().ok()?;
    let mut rest = rest[n..].strip_prefix(b", text = \"")?.iter();
    let mut raw = Vec::new();
    loop {
        match *rest.next()? {
            b'"' => break,
            b'\\' => match *rest.next()? {
                b'\n' => return None, // Python's `.` takes no line break here
                b => raw.extend([b'\\', b]),
            },
            b => raw.push(b),
        }
    }
    let mut text = Vec::new();
    let mut i = 0;
    while i < raw.len() {
        if raw[i] != b'\\' {
            text.push(raw[i]);
            i += 1;
        } else if raw.len() >= i + 4 && raw[i + 1..i + 4].iter().all(u8::is_ascii_digit) {
            text.push(std::str::from_utf8(&raw[i + 1..i + 4]).ok()?.parse().ok()?);
            i += 4;
        } else {
            text.push(raw[i + 1]);
            i += 2;
        }
    }
    Some((seq, String::from_utf8_lossy(&text).into_owned()))
}

fn now() -> std::time::Duration {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
}

/// What a write did: the bytes of the slot file and the slots written.
#[derive(Debug)]
pub struct Written {
    pub bytes: usize,
    pub slots: usize,
}

/// Puts the file into every slot, with the parts given replaced and the others carried over.
/// A reader's request for the strip to fall back stays in the slots until another session is
/// named (the addon looks at a slot only now and then). `assist` is a set checked by
/// check_assist.
pub fn write(
    addons: &Path,
    text: Option<&str>,
    strip: Option<(i64, u8)>,
    assist: Option<Value>,
) -> Result<Written, String> {
    update(
        addons,
        |n| 0..n,
        |parts| {
            if let Some(text) = text {
                put_text(parts, text);
            }
            if strip.is_some() {
                put_strip(parts, strip);
            }
            if let Some(assist) = assist {
                put_assist(parts, assist);
            }
        },
    )
}

/// How many slots ahead `write_assist` keeps written. HelloLink says after each look how many it
/// has left; before the reader has read that, a question's three looks, one of the map, a rest,
/// a level up and `/hlink` may each load one more.
const AHEAD: usize = 8;

/// Puts the assistant's set (checked by check_assist) into the slots that the add-on loads next,
/// and no others (#826): it loads them in order, each once in a UI session, and says how many are
/// `left` (None: it has not looked yet, so the first ones). The slots after those keep their old
/// set, which it refuses by its time; the text, the request and the waypoint are in every slot
/// since their own write.
pub fn write_assist(addons: &Path, assist: Value, left: Option<i64>) -> Result<Written, String> {
    update(
        addons,
        |n| {
            // more left than there are: said of other slots than these
            let left = left.and_then(|l| usize::try_from(l).ok());
            let used = left.and_then(|l| n.checked_sub(l)).unwrap_or(0);
            used..n.min(used + AHEAD)
        },
        |parts| put_assist(parts, assist),
    )
}

/// The assistant's part, with the time of the write.
fn put_assist(parts: &mut Map<String, Value>, assist: Value) {
    parts.insert("assist".into(), assist);
    parts.insert("t".into(), json!(now().as_secs() as i64));
}

/// Puts a waypoint checked by check_way into every slot, with the time of the write; the other
/// parts are carried over.
pub fn write_way(addons: &Path, mut way: Value) -> Result<Written, String> {
    update(
        addons,
        |n| 0..n,
        |parts| {
            way["t"] = json!(now().as_secs() as i64);
            parts.insert("way".into(), way);
        },
    )
}

/// The text's part, with a new `seq`.
fn put_text(parts: &mut Map<String, Value>, text: &str) {
    // i64 milliseconds last 292 million years: the fall-back is never taken
    let seq = i64::try_from(now().as_millis()).unwrap_or(i64::MAX);
    parts.insert("seq".into(), json!(seq));
    parts.insert("text".into(), json!(text));
}

/// Writes a file whose content differs from `data`; one that holds it already is left alone (#826).
fn put_new(slot: &Path, data: &[u8], name: &str) -> Result<(), String> {
    if fs::read(slot.join(name)).is_ok_and(|old| old == data) {
        return Ok(());
    }
    put(slot, data, name)
}

/// Reads the parts, has `change` replace its own, and writes the slots that `which` picks of
/// their number, one writer at a time.
fn update(
    addons: &Path,
    which: impl FnOnce(usize) -> std::ops::Range<usize>,
    change: impl FnOnce(&mut Map<String, Value>),
) -> Result<Written, String> {
    let found = slots(addons);
    let Some(first) = found.first() else {
        return Err(format!(
            "no HelloLink slots in {}: run `install` first",
            python_path(&addons.to_string_lossy())
        ));
    };
    // One writer at a time reads the parts, replaces its own and writes every slot: two
    // writers (a text, a reader's request, the companion) cannot undo each other. flock(2),
    // as the Python tool's fcntl.flock; waited for LOCK_WAIT at most (Python: no limit), and
    // Ctrl-C ends the wait.
    let lock_path = first.join(".lock");
    let at = |e: &dyn std::fmt::Display| format!("{}: {e}", lock_path.display());
    // not File::create, which empties the file again: a change of the folder at each write (#826)
    let lock = OpenOptions::new()
        .write(true)
        .create(true)
        .truncate(false)
        .open(&lock_path)
        .map_err(|e| at(&e))?;
    let end = Instant::now() + LOCK_WAIT;
    loop {
        match lock.try_lock() {
            Ok(()) => break,
            Err(std::fs::TryLockError::WouldBlock)
                if Instant::now() < end && !crate::capture::interrupted() =>
            {
                std::thread::sleep(Duration::from_millis(10));
            }
            Err(std::fs::TryLockError::WouldBlock) if crate::capture::interrupted() => {
                return Err(at(&"Ctrl-C while another writer held it"));
            }
            Err(std::fs::TryLockError::WouldBlock) => {
                return Err(at(&format!(
                    "another writer held it for more than {} s",
                    LOCK_WAIT.as_secs()
                )));
            }
            Err(std::fs::TryLockError::Error(e)) => return Err(at(&e)),
        }
    }
    let parts_path = first.join(".parts.json");
    let kept = match fs::read(&parts_path) {
        Ok(raw) => Some(serde_json::from_slice::<Value>(&raw).map_err(|e| {
            // Python reads it then as an old slot, and a part it cannot carry over is lost:
            // nothing is written instead
            format!(
                "{}: it cannot be read ({e}): nothing was written",
                parts_path.display()
            )
        })?),
        Err(e) if e.kind() == io::ErrorKind::NotFound => None,
        Err(e) => return Err(format!("{}: {e}", parts_path.display())),
    };
    let mut parts = match kept {
        Some(Value::Object(parts)) => parts,
        Some(_) => {
            return Err(format!(
                "{}: not an object: nothing was written",
                parts_path.display()
            ));
        }
        None => {
            // slots written before the parts were kept: their text, its seq and the request stay
            let old = fs::read(first.join("Inbox.lua")).unwrap_or_default();
            let mut parts = Map::new();
            put_strip(&mut parts, strip_ask(&old));
            if let Some((seq, text)) = old_top(&old) {
                parts.insert("seq".into(), json!(seq));
                parts.insert("text".into(), json!(text));
            }
            parts
        }
    };
    change(&mut parts);
    if !parts.contains_key("seq") {
        put_text(&mut parts, "");
    }
    let mut data = inbox_head(
        parts["seq"].as_i64().unwrap_or(0),
        parts["text"].as_str().unwrap_or(""),
        found.len(),
        parts.get("strip").and_then(Value::as_i64).map(|session| {
            let bits = parts.get("stripBits").and_then(Value::as_u64);
            (
                session,
                bits.and_then(|b| u8::try_from(b).ok()).unwrap_or(3),
            )
        }),
        parts.get("assist").filter(|v| !v.is_null()),
        parts.get("t").and_then(Value::as_i64).unwrap_or(0),
    );
    if let Some(way) = parts.get("way") {
        data.extend(b", way = ");
        data.extend(way_lua(way));
    }
    data.extend(b" }\n");
    // As Python's json.dumps(parts): ", " and ": ", ASCII only; the keys sorted, where Python
    // keeps the order it read them in (JSON objects have no order; both tools read either).
    let raw = crate::rows::dumps_ascii(&Value::Object(parts.clone()));
    put_new(first, raw.as_bytes(), ".parts.json")?;
    let slots = &found[which(found.len())];
    for slot in slots {
        put_new(slot, &data, "Inbox.lua")?;
    }
    Ok(Written {
        bytes: data.len(),
        slots: slots.len(),
    })
}
