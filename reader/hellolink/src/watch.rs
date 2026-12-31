//! Section 8, a reader that follows the row: `Quality` and `Watcher` of tools/strip1.py.
//! No I/O, no clock: values in, events out.

use crate::bitmap::Bitmap;
use crate::rows::fast_json;
use crate::strip1::{Assembler, LEVEL_NAMES, MAX_CHUNKS, NEAR, OBJECT_IDS, Row, read_row};
use crate::strip2::{Joiner, Keys};
use hellolink_format::objects::FIGHTS;
use hellolink_format::three::Happening;
use serde_json::{Value, json};
use std::collections::BTreeSet;

/// An event: a JSON object with a `kind`, as the Python Watcher's dicts.
pub type Event = Value;

/// A frame that counts as failed for the fall-back: no frame; for a row with a ramp also a frame
/// whose `gap − 2 × leak` is under 12, though it is used (docs/specs/232.md, part C, the reader,
/// step 5).
pub fn failed(row: &Row) -> bool {
    row.frame.is_none() || row.ramp.as_ref().is_some_and(|r| r.gap - 2 * r.leak < NEAR)
}

/// Section 3, "Falling back": when a reader asks the addon for fewer bits a square.
#[derive(Debug, Default)]
pub struct Quality {
    /// The session of the frames counted, as the row's squares say it: a session with no good frame counts too.
    session: Option<u32>,
    /// The last 200 frames above 3 bits: true for one that passed, false for one that did not.
    recent: Vec<bool>,
    /// A frame above 3 bits was read at least once.
    ever: bool,
    /// The kind of the frames counted: a ramp or a drawn palette, and the bits a square. A change
    /// of kind (review of #291) or of bits (a step down in the same session) starts the count again.
    kind: Option<(bool, Option<u8>)>,
}

impl Quality {
    /// Takes what read_row returned; true when the reader should ask for one step fewer bits.
    pub fn note(&mut self, row: &Row) -> bool {
        // a change of kind or of bits, 3 bits included, starts the count again (review of #294)
        let kind = (row.ramp.is_some(), row.bits());
        if row.bits().is_some() && self.kind != Some(kind) {
            (self.recent, self.ever, self.kind) = (Vec::new(), false, Some(kind));
        }
        if !row.bits().is_some_and(|b| b > 3) {
            return false;
        }
        let ok = !failed(row);
        self.ever |= ok;
        self.recent.push(ok);
        if self.recent.len() > 200 {
            self.recent.remove(0);
        }
        // a drawn palette asks at once when its colours come too close (a ramp row has no
        // `apart`: it asks only by the rate below)
        if row.apart.is_some_and(|a| a < NEAR) {
            return true;
        }
        let full = self.recent.len() >= 200;
        if !self.ever {
            return full;
        }
        full && self.recent.iter().filter(|ok| !**ok).count() > 4
    }
}

pub const RELOCATE_AFTER: u32 = 2;
pub const LOST_AFTER: u32 = 30;
pub const STALE_AFTER: f64 = 3.0;
/// Format 2: the fast state is old when its keyframe came more than this long ago.
pub const KEY_OLD: f64 = 1.5;

fn levels_json(levels: &[Option<i64>; 4]) -> Value {
    Value::Object(
        LEVEL_NAMES
            .iter()
            .zip(levels)
            .map(|(name, v)| (name.to_string(), json!(v)))
            .collect(),
    )
}

/// Takes captures of the row's place one after the other and says what is new. `feed` takes
/// a bitmap and the time, `idle` only the time (call it when no capture came, so that
/// staleness is noticed without one). One Watcher lives as long as the reader: it keeps what
/// it knows of a session when the row has to be looked for again.
///
/// `feed` and `idle` return events, each with a `kind`:
///   `state`    a new `seq`: session, seq, depth, levels and the fast block
///   `levels`   the level squares changed with no new `seq`
///   `object`   a new version of an object is whole: id, format, text
///   `ask`      the reader should ask the addon for fewer bits (once for each step of a
///              session: 9 to 6, then 6 to 3): session, bits
///   (`state` of a row with a ramp also has `gap` and `leak`)
///   `relocate` two captures in a row gave no frame: look for the row again (section 8)
///   `lost`     30 captures in a row gave no frame
///   `stale`    3 s passed with no new `seq`. With it, and every 3 s while it lasts, comes a
///              `relocate`: a row that moved away leaves a capture that never changes.
///   `stale-object`  an object was not seen whole for three rounds of the largest size: id
///   `fresh-object`  an object called stale was seen whole again in the same version: id
#[derive(Debug)]
pub struct Watcher {
    pub joiner: Assembler,
    /// Format 2 (docs/specs/213.md): the kept keyframe, and objects joined from chunks that
    /// need not come in a row.
    keys: Keys,
    joiner2: Joiner,
    /// The row's format and depth, to drop the kept keyframe when either changes.
    shape: Option<(u8, Option<u8>)>,
    /// The format of the last row read: format 2 is old after 1.5 s (docs/specs/213.md, section 9).
    format: u8,
    quality: Quality,
    /// The grid of the last good read, tried first on the next capture.
    pub hint: Option<(f64, i64, f64)>,
    session: Option<u32>,
    seq: Option<u16>,
    levels: Option<[Option<i64>; 4]>,
    /// Format 2 and 3: the further level triples of the last state or `levels` event. The addon
    /// paints the party's triples black at `GROUP_ROSTER_UPDATE` before the next seq
    /// (docs/specs/685.md, A2), so a change with no new seq is said too.
    more: Option<Vec<Option<i64>>>,
    /// The last step a fall-back was asked for, as (session, the row's bits): once for each
    /// step, since the addon keeps its session at a step (docs/specs/232.md, part C).
    asked: Option<(Option<u32>, Option<u8>)>,
    /// No `ask` before this time: the last request could not be written (`ask_failed`).
    ask_after: f64,
    misses: u32,
    /// When the last new seq came.
    fresh_at: Option<f64>,
    stale: bool,
    dwell: u8,
    /// The objects in a round, for the stale count: `OBJECT_IDS` (docs/STRIP.md, section 6).
    pub object_ids: u32,
    stale_objects: BTreeSet<(u8, u16)>,
    /// Format 3: held versions the directory named another version for (docs/specs/232.md, 4 A).
    dir_old: BTreeSet<(u8, u16)>,
    /// Format 3: the session and the event ring's counter of the last frame read, by the frame's
    /// own session (a row whose session squares were misread does not reset it).
    ring_last: Option<(u16, u8)>,
    /// When a new search was last asked for because time passed.
    search_at: Option<f64>,
    /// When a frame last passed its check, or when the watch began.
    progress_at: Option<f64>,
    /// The last capture fed had a row, read or not.
    pub shown: bool,
    /// Object 30, the fight records (#449): each whole version as (format, text), oldest first, until
    /// `take_fights`. It is no `object` event and is not held in the joiner.
    fights: Vec<(u8, Option<String>)>,
    /// The version of object 30 joined last in this session: its chunks seen again are not joined again.
    fight_version: Option<u16>,
}

impl Default for Watcher {
    fn default() -> Self {
        Watcher {
            joiner: Assembler::default(),
            keys: Keys::default(),
            joiner2: Joiner::default(),
            shape: None,
            format: 1,
            quality: Quality::default(),
            hint: None,
            session: None,
            seq: None,
            levels: None,
            more: None,
            asked: None,
            ask_after: f64::MIN,
            misses: 0,
            fresh_at: None,
            stale: false,
            dwell: 10,
            object_ids: OBJECT_IDS,
            stale_objects: BTreeSet::new(),
            dir_old: BTreeSet::new(),
            ring_last: None,
            search_at: None,
            progress_at: None,
            shown: false,
            fights: vec![],
            fight_version: None,
        }
    }
}

impl Watcher {
    /// The fight records (object 30) made whole since the last call, oldest first: (format, text). The text is the
    /// record's JSON for formats 0 and 1; formats 254 (too large) and 255 (not readable) have none.
    pub fn take_fights(&mut self) -> Vec<(u8, Option<String>)> {
        std::mem::take(&mut self.fights)
    }

    /// The last `ask` could not be written: ask again, a minute after `now` at the earliest (each try can wait
    /// `slots::LOCK_WAIT` for the lock).
    pub fn ask_failed(&mut self, now: f64) {
        self.asked = None;
        self.ask_after = now + 60.0;
    }

    /// What time alone makes old.
    pub fn idle(&mut self, now: f64) -> Vec<Event> {
        let mut events = vec![];
        let progress = *self.progress_at.get_or_insert(now);
        if let Some(fresh) = self.fresh_at
            && !self.stale
            && now - fresh
                > if self.format >= 2 {
                    KEY_OLD
                } else {
                    STALE_AFTER
                }
        {
            self.stale = true;
            events.push(json!({"kind": "stale", "session": self.session, "seq": self.seq}));
        }
        // A new search does not wait for a frame that was once good: a row found but never
        // decoded, which then moves away, leaves a capture that stands still too.
        // (Python's `fresh_at or progress_at`: a time of 0.0 counts as none.)
        let fresh = self.fresh_at.filter(|&f| f != 0.0).unwrap_or(progress);
        let since = if fresh > progress { fresh } else { progress };
        if now - since > STALE_AFTER && self.search_at.is_none_or(|s| now - s >= STALE_AFTER) {
            self.search_at = Some(now);
            self.hint = None;
            events.push(json!({"kind": "relocate", "why": "nothing new for 3 s"}));
        }
        let limit =
            f64::from(3 * self.object_ids * u32::from(MAX_CHUNKS) * u32::from(self.dwell)) / 100.0;
        // format 3: an object not seen whole for 10 minutes is old, whatever the directory says
        // (docs/specs/232.md, section 4 A)
        let limit = if self.format == 3 {
            limit.min(600.0)
        } else {
            limit
        };
        let held = self
            .joiner
            .objects
            .iter()
            .map(|(&oid, &(version, _, _, seen))| (oid, version, seen));
        let held2 = self
            .joiner2
            .whole
            .iter()
            .map(|(&oid, &(version, seen))| (oid, version, seen));
        let held: Vec<_> = held.chain(held2).collect();
        for (oid, version, seen) in held {
            if now - seen > limit {
                if self.stale_objects.insert((oid, version)) {
                    events.push(json!({"kind": "stale-object", "id": oid}));
                }
            } else if !self.joiner2.secret.contains(&oid)
                && !self.dir_old.contains(&(oid, version))
                && self.stale_objects.remove(&(oid, version))
            {
                // seen whole again: no longer old
                events.push(json!({"kind": "fresh-object", "id": oid}));
            }
        }
        events
    }

    /// Reads a capture, trying the last good place first, and says what is new.
    pub fn feed(&mut self, bmp: &Bitmap, now: f64) -> Vec<Event> {
        self.feed_row(read_row(bmp, self.hint), now)
    }

    /// `feed` for a row already read with `read_row(bmp, watcher.hint)`: a reader that keeps
    /// a record of each row (the Python Watcher's `on_row`) reads it, notes it, then calls this.
    pub fn feed_row(&mut self, row: Option<Row>, now: f64) -> Vec<Event> {
        self.shown = row.as_ref().is_some_and(|r| r.grid.is_some());
        let mut events = vec![];
        if let Some(r) = &row
            && r.depth.is_some()
            && r.session != self.quality.session
        {
            self.quality = Quality {
                session: r.session,
                ..Quality::default()
            };
        }
        // only a good frame proves its row's session: squares misread once must not drop what is held
        if let Some(r) = &row
            && r.frame.is_some()
            && r.session != self.session
        {
            (self.session, self.seq, self.levels, self.more) = (r.session, None, None, None);
            self.stale_objects.clear();
            self.dir_old.clear();
            self.keys.drop_key();
            self.joiner2 = Joiner::default();
            self.fight_version = None;
        }
        if let Some(r) = &row
            && r.depth.is_some()
        {
            self.format = r.format;
        }
        if let Some(r) = &row
            && r.frame.is_some()
            && self
                .shape
                .replace((r.format, r.depth))
                .is_some_and(|s| s != (r.format, r.depth))
        {
            self.keys.drop_key();
        }
        if let Some(r) = &row
            && self.quality.note(r)
            && now >= self.ask_after
            && self.asked != Some((r.session, r.bits()))
        {
            self.asked = Some((r.session, r.bits()));
            // one step fewer bits: 9 to 6, 6 to 3 (docs/specs/232.md, part C)
            let bits = r.bits().map(|b| b - 3);
            events.push(json!({"kind": "ask", "session": r.session, "bits": bits}));
        }
        let Some((row, frame)) = row.as_ref().and_then(|r| r.frame.as_ref().map(|f| (r, f))) else {
            let why = row.as_ref().map_or(json!("no row"), |r| json!(r.why));
            return self.missed(why, now, events);
        };
        self.misses = 0;
        (self.hint, self.dwell, self.progress_at) = (row.grid, frame.dwell, Some(now));
        // Format 2: a delta's state needs its keyframe; without it the fast part is dropped
        // and no state is said (docs/specs/213.md, section 6).
        let fast = match frame.two {
            None => Some(frame.fast.clone()),
            Some(_) => self.keys.resolve(frame, now),
        };
        if Some(frame.seq) != self.seq
            && let Some(fast) = &fast
        {
            (self.seq, self.levels) = (Some(frame.seq), Some(row.levels));
            self.more = Some(row.more.clone());
            // format 2: fresh as its keyframe, not as the delta
            // (format 3: every frame is whole, so fresh when it came, by its whole seq)
            let fresh = if frame.two.is_some() && frame.version == 2 {
                self.keys.key_at().unwrap_or(now)
            } else {
                now
            };
            (self.fresh_at, self.search_at) = (Some(fresh), None);
            if frame.two.is_none() || now - fresh <= KEY_OLD {
                self.stale = false;
            }
            let mut state = json!({"kind": "state", "session": row.session, "seq": frame.seq,
                "depth": row.depth, "levels": levels_json(&row.levels), "fast": fast_json(fast)});
            if row.format >= 2 {
                state["format"] = json!(row.format);
                state["more"] = json!(row.more);
                state["keyAge"] = json!(((now - fresh) * 100.0).round() / 100.0);
            }
            if let Some(ramp) = &row.ramp {
                (state["gap"], state["leak"]) = (json!(ramp.gap), json!(ramp.leak));
            }
            events.push(state);
            if let Some((counter, kept)) = &frame.ring {
                self.happened(frame.session, *counter, kept, &mut events);
            }
        } else if Some(frame.seq) == self.seq
            && (Some(row.levels) != self.levels || Some(&row.more) != self.more.as_ref())
        {
            self.levels = Some(row.levels);
            self.more = Some(row.more.clone());
            let mut levels = json!({"kind": "levels", "levels": levels_json(&row.levels)});
            if row.format >= 2 {
                // the further triples too: black (null) is not known, never the old health
                levels["more"] = json!(row.more);
            }
            events.push(levels);
        }
        let done = match (&frame.two, &frame.chunk) {
            (None, _) => self.joiner.feed(frame, now),
            // object 30: each send is a new version, so a version joined once is never joined again (a frame is
            // captured more than once)
            (Some(_), Some(c)) if c.oid == FIGHTS && Some(c.version) == self.fight_version => None,
            // format 3: a chunk of a version older than the directory names is not taken (a
            // refresh round that began before the new version): the old copy is never made fresh
            (Some(_), Some(c))
                if frame
                    .directory
                    .as_ref()
                    .is_none_or(|d| d.iter().all(|&(oid, v)| oid != c.oid || v == c.version)) =>
            {
                self.joiner2.strict = frame.version == 3;
                self.joiner2.feed(c, now)
            }
            (Some(_), Some(_)) => None,
            (Some(_), None) => None,
        };
        // object 30 (#449): to the fights queue, not held, so never stale and never in /state
        let done = match (done, &frame.chunk) {
            (Some((FIGHTS, format, text)), Some(c)) => {
                self.joiner2.whole.remove(&FIGHTS);
                self.joiner2.secret.remove(&FIGHTS);
                self.fight_version = Some(c.version);
                self.fights.push((format, text));
                None
            }
            (done, _) => done,
        };
        if let Some((id, format, text)) = done {
            self.dir_old.retain(|&(o, _)| o != id);
            let mut object = json!({"kind": "object", "id": id, "format": format, "text": text});
            if frame.two.is_some() {
                object["session"] = json!(row.session); // format 2 (the API's objects of a session)
            }
            if format == 253 {
                object["secret"] = json!(true); // secret now: keep the last copy, marked old
            }
            events.push(object);
        }
        // format 3: the directory names each object's newest version; a held one that differs is
        // old at once, not after three rounds (docs/specs/232.md, section 4 A). After the object
        // above: a late chunk that made an older version whole leaves it old.
        for &(oid, version) in frame.directory.iter().flatten() {
            if let Some(&(held, _)) = self.joiner2.whole.get(&oid)
                && held != version
                && self.dir_old.insert((oid, held))
            {
                self.stale_objects.insert((oid, held));
                events.push(json!({"kind": "stale-object", "id": oid}));
            }
        }
        if let Some((id, version, why)) = self.joiner2.bad.take() {
            events.push(json!({"kind": "bad-object", "id": id, "version": version, "why": why}));
        }
        events.extend(self.idle(now));
        events
    }

    /// Format 3: the events of the ring that came after the last frame read; the first frame of a
    /// session only sets the counter (docs/specs/232.md, section 6). A counter that went back, or
    /// on by 128 or more, is taken as a new start.
    fn happened(&mut self, session: u16, counter: u8, kept: &[Happening], events: &mut Vec<Event>) {
        let Some((was, last)) = self.ring_last.replace((session, counter)) else {
            return;
        };
        if was != session {
            return;
        }
        let total = usize::from(counter.wrapping_sub(last));
        if total == 0 || total >= 128 {
            return;
        }
        let new = total.min(kept.len());
        if total > new {
            events.push(json!({"kind": "ring-lost", "count": total - new}));
        }
        for (kind, v) in &kept[kept.len() - new..] {
            events.push(happening_json(*kind, v));
        }
    }

    fn missed(&mut self, why: Value, now: f64, mut events: Vec<Event>) -> Vec<Event> {
        self.misses = self.misses.saturating_add(1);
        if self.misses == RELOCATE_AFTER {
            self.hint = None;
            events.push(json!({"kind": "relocate", "why": why}));
        }
        if self.misses == LOST_AFTER {
            events.push(json!({"kind": "lost", "why": why}));
        }
        events.extend(self.idle(now));
        events
    }
}

/// An event of the ring as the reader says it: `{"kind": "ring", "what": ...}` and its values.
fn happening_json(kind: u8, v: &[u32]) -> Event {
    let at = |i: usize| v.get(i).copied().unwrap_or(0);
    let known = |x: u32| if x == 0 { Value::Null } else { json!(x) };
    match kind {
        1 => json!({"kind": "ring", "what": "loot", "item": at(0), "quantity": at(1)}),
        2 => json!({"kind": "ring", "what": "error", "error": at(0)}),
        3 => json!({"kind": "ring", "what": "money", "change": i64::from(at(0))}),
        4 => json!({"kind": "ring", "what": "money", "change": -i64::from(at(0))}),
        5 => json!({"kind": "ring", "what": "xp", "xp": at(0)}),
        6 => json!({"kind": "ring", "what": "level", "level": at(0)}),
        7 => json!({"kind": "ring", "what": "death"}),
        // a session of play (#787): what is not known is null
        9 => json!({"kind": "ring", "what": "quest", "quest": known(at(0))}),
        10 => json!({"kind": "ring", "what": "loading", "spell": known(at(0)),
            "ago": Some(at(1)).filter(|&s| s != 255),
            "summon": match at(2) { 0 => Some(false), 1 => Some(true), _ => None }}),
        11 => json!({"kind": "ring", "what": "kill", "npc": known(at(0)),
            "by": match at(1) { 1 => Some("player"), 2 => Some("pet"), _ => None }, "count": at(2)}),
        12 => json!({"kind": "ring", "what": "killer", "npc": known(at(0)), "clock": at(1)}),
        // an action used (docs/specs/406.md, section 5): 0 is not known, said as null
        _ => {
            let what = match at(1) {
                1 => json!("spell"),
                2 => json!("item"),
                3 => json!("macro"),
                _ => Value::Null,
            };
            json!({"kind": "ring", "what": "action", "slot": known(at(0)), "type": what,
                "id": known(at(2))})
        }
    }
}
