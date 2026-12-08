//! `--plates DIR`: a line when the hostile nameplates change (docs/PLATES.md, #378; format 2,
//! docs/specs/401.md). Built from the reader's own events: object 24's nameplates and `range`,
//! the fast block of each `state`, and object 10. `Plates` does no I/O and reads no clock: events
//! and their Unix time in, lines out; `pulls::append` writes a line.

use crate::pulls::{content, hundredths, timed_runs};
use serde_json::{Value, json};
use std::collections::HashMap;

/// The format's version (docs/PLATES.md).
pub const VERSION: u32 = 2;
/// Object 24's unit flags (docs/specs/213.md): dead, can attack.
const DEAD: i64 = 1;
const HOSTILE: i64 = 4;
/// How long a frame's observation is kept to find a build's frame by: an object 24 version is
/// never older than 30 minutes (docs/specs/401.md, section 3), and a little more.
const KEEP_S: u32 = 1900;
const KEEP: f64 = KEEP_S as f64;

/// Follows the events and gives a line when the hostile nameplates change.
#[derive(Debug, Default)]
pub struct Plates {
    /// Object 10's `guid` in this session; `null` until object 10 came.
    character: Value,
    /// The strip's session of the last `state`: a new one forgets the character and the frames.
    session: Value,
    /// `[map, x, y, facing, flags]` of the last `state`; `null` while its position is unknown.
    me: Value,
    /// The plates and `bands` of the last line; `None` before the first.
    last: Option<(Vec<Value>, Value)>,
    /// (seq, clock) of each frame observed in this session: when it was first observed.
    observed: HashMap<(u64, u64), f64>,
}

/// A plate's order: by g (none first), npc, then the rest, its answers included, so that the
/// client's order never shows.
fn key(
    p: &Value,
) -> (
    Option<i64>,
    Option<i64>,
    Option<i64>,
    String,
    Option<i64>,
    String,
) {
    (
        p[0].as_i64(),
        p[1].as_i64(),
        p[2].as_i64(),
        p[3].to_string(),
        p[4].as_i64(),
        p[5].to_string(),
    )
}

impl Plates {
    pub fn new() -> Plates {
        Plates::default()
    }

    /// Takes one event at Unix time `at`; a line when object 24's hostile plates or edges differ
    /// from the last line's. `me`, `seen` or `asked` changing alone gives no line.
    pub fn take(&mut self, event: &Value, at: f64) -> Option<Value> {
        match event["kind"].as_str() {
            Some("state") => {
                if event["session"] != self.session {
                    // an object 10 before the first state stays
                    if !self.session.is_null() {
                        self.character = Value::Null;
                    }
                    self.session = event["session"].clone();
                    self.observed.clear();
                }
                let fast = &event["fast"];
                if let (Some(seq), Some(clock)) =
                    (event["seq"].as_u64(), fast["clock"]["clock"].as_u64())
                {
                    if self.observed.len() > 4 * KEEP_S as usize * 10 {
                        // ponytail: a sweep when the map grows past 4 × 30 minutes at 10 a second
                        self.observed.retain(|_, t| at - *t <= KEEP);
                    }
                    // the first observation of the pair, unless that one is past KEEP: then this one
                    self.observed
                        .entry((seq, clock))
                        .and_modify(|t| {
                            if at - *t > KEEP {
                                *t = at
                            }
                        })
                        .or_insert(at);
                }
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
                (Some(24), Some(units)) => self.plates(&units, at),
                _ => None,
            },
            _ => None,
        }
    }

    /// When this reader first observed the build's frame: `seq`, and `clock` or one more (the
    /// second may turn between the build and the frame), within `KEEP` before `at`.
    fn asked(&self, range: &Value, at: f64) -> Value {
        let (Some(seq), Some(clock)) = (range[3].as_u64(), range[4].as_u64()) else {
            return Value::Null;
        };
        [clock, (clock + 1) % 65536]
            .iter()
            .filter_map(|c| self.observed.get(&(seq, *c)))
            .filter(|t| **t <= at && at - **t <= KEEP)
            .fold(None, |a: Option<f64>, t| Some(a.map_or(*t, |a| a.min(*t))))
            .map_or(Value::Null, |t| json!(hundredths(t)))
    }

    /// Object 24's nameplates: each `[who, level, class, classification, flags, target, threat,
    /// mark, cast]`, `g` 10th since HelloLink 2.8.0 (object format 4), and the six range answers
    /// 12th in revision 3 (object format 6, with the record's `range`).
    fn plates(&mut self, units: &Value, at: f64) -> Option<Value> {
        let mut plates: Vec<Value> = units["nameplates"]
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
                let band = p.get(11).cloned().unwrap_or(Value::Null);
                Some(json!([g, npc, p[1], p[3], flags, band]))
            })
            .collect();
        plates.sort_by_key(key);
        let range = &units["range"];
        let bands = if range.is_array() {
            json!({"interact3": 9.9, "interact2": 11.11, "interact1": 28, "interact4": 28,
                "auto": [range[0], range[1]], "item18904": 35, "plate": range[2]})
        } else {
            Value::Null
        };
        let now = (plates, bands);
        if self.last.as_ref() == Some(&now) {
            return None;
        }
        self.last = Some(now.clone());
        let (plates, bands) = now;
        Some(
            json!({"v": VERSION, "t": hundredths(at), "char": self.character, "me": self.me,
            "bands": bands, "seen": range[5], "asked": self.asked(range, at), "plates": plates}),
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
