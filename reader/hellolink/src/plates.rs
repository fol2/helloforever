//! `--plates DIR`: a line when the hostile nameplates change (docs/PLATES.md, #378). Built from the
//! reader's own events: object 24's nameplates, the fast block of the last `state`, and object 10.
//! `Plates` does no I/O and reads no clock: events and their Unix time in, lines out;
//! `pulls::append` writes a line.

use crate::pulls::{content, hundredths, timed_runs};
use serde_json::{Value, json};

/// The format's version (docs/PLATES.md).
pub const VERSION: u32 = 1;
/// Object 24's unit flags (docs/specs/213.md): dead, can attack.
const DEAD: i64 = 1;
const HOSTILE: i64 = 4;

/// Follows the events and gives a line when the hostile nameplates change.
#[derive(Default)]
pub struct Plates {
    /// Object 10's `guid` in this session; `null` until object 10 came.
    character: Value,
    /// The strip's session of the last `state`: a new one forgets the character.
    session: Value,
    /// `[map, x, y, facing, flags]` of the last `state`; `null` while its position is unknown.
    me: Value,
    /// The plates of the last line; `None` before the first.
    last: Option<Vec<Value>>,
}

/// A plate's order: by g (none first), npc, then the rest, so that the client's order never shows.
fn key(p: &Value) -> (Option<i64>, Option<i64>, Option<i64>, String, Option<i64>) {
    (
        p[0].as_i64(),
        p[1].as_i64(),
        p[2].as_i64(),
        p[3].to_string(),
        p[4].as_i64(),
    )
}

impl Plates {
    pub fn new() -> Plates {
        Plates::default()
    }

    /// Takes one event at Unix time `at`; a line when object 24's hostile plates differ from the
    /// last line's. `me` or `char` changing alone gives no line.
    pub fn take(&mut self, event: &Value, at: f64) -> Option<Value> {
        match event["kind"].as_str() {
            Some("state") => {
                if event["session"] != self.session {
                    // an object 10 before the first state stays
                    if !self.session.is_null() {
                        self.character = Value::Null;
                    }
                    self.session = event["session"].clone();
                }
                let fast = &event["fast"];
                let p = &fast["position"];
                self.me = if p.is_object() {
                    json!([
                        p["map"],
                        p["x"],
                        p["y"],
                        p["facing"],
                        fast["state"]["flags"]
                    ])
                } else {
                    Value::Null
                };
                None
            }
            Some("object") => match (event["id"].as_u64(), content(event)) {
                (Some(10), Some(who)) => {
                    self.character = who["guid"].clone();
                    None
                }
                (Some(24), Some(units)) => self.plates(&units["nameplates"], at),
                _ => None,
            },
            _ => None,
        }
    }

    /// Object 24's nameplates: each `[who, level, class, classification, flags, target, threat,
    /// mark, cast]`, and `g` 10th since HelloLink 2.8.0 (object format 4).
    fn plates(&mut self, list: &Value, at: f64) -> Option<Value> {
        let mut plates: Vec<Value> = list
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|p| {
                let flags = p[4].as_i64()?;
                if flags & HOSTILE == 0 || flags & DEAD != 0 {
                    return None;
                }
                let npc: i64 = p[0]
                    .as_str()?
                    .strip_prefix("C:")?
                    .split(':')
                    .next()?
                    .parse()
                    .ok()?;
                let g = p.get(9).cloned().unwrap_or(Value::Null);
                Some(json!([g, npc, p[1], p[3], flags, null]))
            })
            .collect();
        plates.sort_by_key(key);
        if self.last.as_ref() == Some(&plates) {
            return None;
        }
        self.last = Some(plates.clone());
        Some(
            json!({"v": VERSION, "t": hundredths(at), "char": self.character, "me": self.me,
            "bands": null, "plates": plates}),
        )
    }
}

/// The lines of `hellolink replay`'s events, timed as the pulls are (`pulls::timed_runs`); a new
/// `Plates` for each run, as each run is a reader of its own.
pub fn from_replay(events: &[u8]) -> Result<Vec<Value>, String> {
    let mut out = vec![];
    for run in timed_runs(events)? {
        let mut plates = Plates::new();
        out.extend(run.iter().filter_map(|(e, at)| plates.take(e, *at)));
    }
    Ok(out)
}
