//! `hellolink replay RECORD`: a record of `watch --record` (docs/STRIP.md, section 10) fed
//! back through the Watcher, for measurement offline (#213, step 5). Each event `watch --json`
//! said comes out as one JSON line with the capture's time `t` added; each run's header comes
//! out as `{"kind": "record", "started": ..., "colour": ...}` (`"srgb"` when the header has no
//! `colour`), and a new Watcher starts with it. The event also has `at`, the Unix time of the
//! run's first capture (its `t` = 0), when the record has it (#787): `t` begins at 0 again at each
//! start in one file.
//!
//! The record holds what the Watcher needs but the picture: a frame's bytes when they changed,
//! the depth and levels when they changed, `why` for a capture with no frame. A line with only
//! `t` is the last good frame again. The squares' session is the frame's (section 2). For a
//! capture with no frame the depth and session are the last known; a row of squares too small to
//! read has no depth, as live, so it is no failed frame. At depth 4 a row's `apart`
//! comes from the last palette, as `read_row` works it out.
//!
//! Not in a record, so not replayed: which captures were the search's (the reader looks with
//! them and feeds them to no Watcher: a replay feeds them, which can add a `relocate` and an
//! earlier `state` when the reader starts or looks again), the time passing with no capture
//! (`idle`), and the reader's own lines (`waiting`, notes).

use crate::rows::dumps;
use crate::strip1::{Ramp, Row, apart};
use crate::strip2::unpack_any;
use crate::watch::Watcher;
use serde_json::{Value, json};
use std::io::{BufRead, Write};

fn bytes(hex: &str) -> Option<Vec<u8>> {
    if !hex.len().is_multiple_of(2) {
        return None;
    }
    (0..hex.len())
        .step_by(2)
        .map(|i| u8::from_str_radix(hex.get(i..i + 2)?, 16).ok())
        .collect()
}

/// Reads the record's lines from `input` and writes the events to `out`.
pub fn replay(input: impl BufRead, out: &mut impl Write) -> Result<(), String> {
    let mut watcher: Option<Watcher> = None;
    // the last good frame's bytes, depth, levels and session
    let mut raw: Option<Vec<u8>> = None;
    let mut depth: Option<u8> = None;
    let mut levels = [None; 4];
    let mut session: Option<u32> = None;
    let mut far: Option<i32> = None;
    // format 3: the last ramp (docs/specs/232.md, part C); a palette ends it
    let mut ramp: Option<Ramp> = None;
    // format 2: the row's format (the last good frame's) and its further level triples
    let mut format: u8 = 1;
    let mut more: Vec<Option<i64>> = vec![];
    // a header's event waits for the run's first capture, which has the run's `at`
    let mut header: Option<Value> = None;
    let mut say = |event: &Value| writeln!(out, "{}", dumps(event)).map_err(|e| e.to_string());
    for (n, line) in input.lines().enumerate() {
        let at = |why: &str| format!("line {}: {why}", n + 1);
        let line = line.map_err(|e| at(&e.to_string()))?;
        if line.trim().is_empty() {
            continue;
        }
        let v: Value = serde_json::from_str(&line).map_err(|e| at(&e.to_string()))?;
        if let Some(r) = v.get("record") {
            // a header with no `colour` was written before it, in sRGB
            let colour = v.get("colour").cloned().unwrap_or_else(|| json!("srgb"));
            if r != 1 || !v["started"].is_number() || !(colour == "srgb" || colour == "display") {
                return Err(at("not a header of record format 1"));
            }
            watcher = Some(Watcher::default());
            (raw, depth, levels, session, far) = (None, None, [None; 4], None, None);
            (format, more, ramp) = (1, vec![], None);
            let event = json!({"kind": "record", "started": v["started"], "colour": colour});
            if let Some(before) = header.replace(event) {
                say(&before)?; // a run with no capture
            }
            continue;
        }
        let w = watcher.as_mut().ok_or_else(|| at("no header before it"))?;
        let t = v["t"].as_f64().ok_or_else(|| at("no time"))?;
        if let Some(mut event) = header.take() {
            if v["at"].is_number() {
                event["at"] = v["at"].clone();
            }
            say(&event)?;
        }
        if let Some(d) = v.get("depth") {
            depth = Some(
                d.as_u64()
                    .and_then(|d| u8::try_from(d).ok())
                    .ok_or_else(|| at("bad depth"))?,
            );
        }
        if let Some(l) = v.get("levels") {
            let l: [Option<i64>; 4] =
                serde_json::from_value(l.clone()).map_err(|_| at("bad levels"))?;
            levels = l;
        }
        if let Some(f) = v.get("frame") {
            raw = Some(
                f.as_str()
                    .and_then(bytes)
                    .ok_or_else(|| at("bad frame hex"))?,
            );
        }
        if let Some(m) = v.get("more") {
            more = serde_json::from_value(m.clone()).map_err(|_| at("bad more"))?;
        }
        if let Some(p) = v.get("palette") {
            let p: Vec<[u8; 3]> =
                serde_json::from_value(p.clone()).map_err(|_| at("bad palette"))?;
            (far, ramp) = (apart(&p), None);
        }
        if let Some(r) = v.get("ramp") {
            let r: Vec<[u8; 3]> = serde_json::from_value(r.clone())
                .ok()
                .filter(|r: &Vec<[u8; 3]>| matches!(r.len(), 10 | 22))
                .ok_or_else(|| at("bad ramp"))?;
            ramp = Some(Ramp::of(r));
        }
        let why = v.get("why");
        if why.is_some_and(|w| !w.is_string()) {
            return Err(at("bad why"));
        }
        let frame = match (why, &raw) {
            (Some(_), _) | (None, None) => None,
            (None, Some(raw)) => Some(unpack_any(raw).map_err(|e| at(&e))?),
        };
        if let Some(f) = &frame {
            session = Some(u32::from(f.session));
            format = f.version;
        }
        // squares too small to read (read_row's `refused`, also a 1-pixel row whose levels square
        // is refused) have no depth, so the Watcher counts no failed frame (review of
        // #291); the record has their `why` alone
        let refused = why
            .and_then(|w| w.as_str())
            .is_some_and(|w| w.starts_with("squares of about "));
        let seen = depth.filter(|_| !refused);
        let row = match (why, frame) {
            (Some(w), _) if w == "no row" => None,
            (why, frame) => Some(Row {
                session,
                depth: seen,
                levels,
                // a capture with no frame keeps the format of the last good one
                format: frame.as_ref().map_or(format, |f| f.version),
                more: more.clone(),
                frame,
                why: why.and_then(|w| w.as_str()).map(String::from),
                apart: if seen == Some(4) && ramp.is_none() {
                    far
                } else {
                    None
                },
                square: 0.0,
                r#box: None,
                grid: None,
                raw: None,
                palette: None,
                ramp: ramp.clone().filter(|_| matches!(seen, Some(4 | 8))),
                // the frame's bytes are joined already: the lanes of a record are not needed
                lanes: 1,
            }),
        };
        for mut event in w.feed_row(row, t) {
            event["t"] = json!(t);
            say(&event)?;
        }
        // object 30, the fight records: replay has no `--fights` yet (docs/FIGHTS.md); drop them, so none are held
        w.take_fights();
    }
    if let Some(event) = header {
        say(&event)?;
    }
    if watcher.is_none() {
        return Err("line 1: no header".into());
    }
    Ok(())
}
