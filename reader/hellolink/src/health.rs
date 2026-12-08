//! `hellolink health RECORD FROM TO`: the strip's health over a span of a record (docs/specs/398.md):
//! new frames, seq missed, gaps, failed reads, and each object's stale spans, as the reader judged
//! them (the record replayed through its own `Watcher`). It counts no chunks: a record cannot prove
//! a send's bounds.

use crate::replay::replay;
use crate::strip2::unpack_any;
use serde_json::{Value, json};
use std::collections::BTreeMap;

/// One run of a record: its anchor (`at`, the Unix time of its first capture) and the `t` of its
/// first and last capture (NaN for a run with none).
struct Run {
    at: Option<f64>,
    first: f64,
    last: f64,
}

/// A record line with a time: its run, `t`, failed read (`why`) and new frame (session, seq).
struct Line {
    run: usize,
    t: f64,
    why: Option<String>,
    frame: Option<(u16, u16)>,
}

fn bytes(hex: &str) -> Option<Vec<u8>> {
    if !hex.len().is_multiple_of(2) {
        return None;
    }
    (0..hex.len() / 2)
        .map(|i| u8::from_str_radix(hex.get(2 * i..2 * i + 2)?, 16).ok())
        .collect()
}

fn lines(record: &str) -> Result<(Vec<Run>, Vec<Line>), String> {
    let (mut runs, mut lines) = (Vec::<Run>::new(), vec![]);
    // the run's last decoded frame (session, seq)
    let mut last = None;
    for (n, line) in record.lines().enumerate() {
        let at = |why: &str| format!("line {}: {why}", n + 1);
        if line.trim().is_empty() {
            continue;
        }
        let v: Value = serde_json::from_str(line).map_err(|e| at(&e.to_string()))?;
        if v.get("record").is_some() {
            runs.push(Run {
                at: None,
                first: f64::NAN,
                last: f64::NAN,
            });
            last = None;
            continue;
        }
        let run = runs
            .len()
            .checked_sub(1)
            .ok_or_else(|| at("no header before it"))?;
        let t = v["t"].as_f64().ok_or_else(|| at("no time"))?;
        let r = &mut runs[run];
        if r.first.is_nan() {
            (r.first, r.at) = (t, v["at"].as_f64());
        }
        r.last = t;
        // a frame line holds new bytes; it is a new frame when its seq differs from the last
        // one's, as the reader's Watcher judges (src/watch.rs): a read again with other bytes
        // (a chunk dropped) is the same frame
        let mut frame = None;
        if let (None, Some(hex)) = (v.get("why"), v["frame"].as_str()) {
            let f = bytes(hex).ok_or_else(|| at("bad frame hex"))?;
            let f = unpack_any(&f).map_err(|e| at(&e))?;
            if last != Some((f.session, f.seq)) {
                frame = Some((f.session, f.seq));
                last = frame;
            }
        }
        lines.push(Line {
            run,
            t,
            why: v["why"].as_str().map(String::from),
            frame,
        });
    }
    Ok((runs, lines))
}

/// An object's health in the span: reads whole, and its stale spans (how many, the longest).
#[derive(Debug, Default, PartialEq)]
pub struct Health {
    pub reads: u32,
    pub stale: u32,
    pub longest: f64,
}

/// Each object's health from one run's events (time, event) in time order: the reader's replayed
/// events and a `frame` event (`session`, `seq`) for each new frame. `end` is the run's last
/// capture time. A stale span starts at `stale-object` or a `secret` object, and ends at the first
/// of: a `fresh-object` or a readable `object` of that id; a frame or state of another session; the
/// run's last capture; the span's end.
pub fn objects(events: &[(f64, Value)], end: f64, from: f64, to: f64) -> BTreeMap<u64, Health> {
    let mut out: BTreeMap<u64, Health> = BTreeMap::new();
    let mut since: BTreeMap<u64, f64> = BTreeMap::new();
    let close = |out: &mut BTreeMap<u64, Health>, id: u64, start: f64, end: f64| {
        let (a, b) = (start.max(from), end.min(to));
        if b > a {
            let h = out.entry(id).or_default();
            h.stale += 1;
            h.longest = h.longest.max(b - a);
        }
    };
    let mut session = None;
    for (t, e) in events {
        let kind = e["kind"].as_str();
        if matches!(kind, Some("frame" | "state")) {
            let s = e["session"].as_u64();
            if session.is_some() && s.is_some() && s != session {
                for (id, start) in std::mem::take(&mut since) {
                    close(&mut out, id, start, *t);
                }
            }
            if s.is_some() {
                session = s;
            }
            continue;
        }
        let Some(id) = e["id"].as_u64() else { continue };
        match kind {
            Some("stale-object") => {
                since.entry(id).or_insert(*t);
            }
            // a secret object: the reader keeps the last copy, marked old (src/watch.rs)
            Some("object") if e["secret"] == true => {
                since.entry(id).or_insert(*t);
            }
            Some("fresh-object" | "object") => {
                if kind == Some("object") && (from..=to).contains(t) {
                    out.entry(id).or_default().reads += 1;
                }
                if let Some(s) = since.remove(&id) {
                    close(&mut out, id, s, *t);
                }
            }
            _ => {}
        }
    }
    for (id, s) in since {
        close(&mut out, id, s, end);
    }
    out
}

/// One run's new frames (`frame` events) in the span: how many, the seq missed within one session
/// (the seq is 16 bits and wraps), and the gaps over 0.5 s between new frames. The whole run is
/// walked, so a frame before the span starts the first gap and miss; a gap is cut to the span.
pub fn frames(events: &[(f64, Value)], from: f64, to: f64) -> Value {
    let (mut new, mut missed, mut gaps, mut largest) = (0u64, 0u64, 0u64, 0.0f64);
    let mut last: Option<(Option<u64>, u64, f64)> = None;
    for (t, e) in events.iter().filter(|(_, e)| e["kind"] == "frame") {
        let (session, seq) = (e["session"].as_u64(), e["seq"].as_u64().unwrap_or(0));
        let inside = (from..=to).contains(t);
        new += u64::from(inside);
        if let Some((ps, pseq, pt)) = last {
            if ps == session && inside {
                // the next seq after pseq, modulo 2^16: none missed when it is pseq + 1
                missed += ((seq + 65536 - pseq) % 65536).saturating_sub(1);
            }
            // a gap by its whole length; what of it is in the span is its length here
            let cut = t.min(to) - pt.max(from);
            if t - pt > 0.5 && cut > 0.0 {
                gaps += 1;
                largest = largest.max(cut);
            }
        }
        last = Some((session, seq, *t));
    }
    json!({"new": new, "missed": missed, "gaps": gaps, "largest_gap": largest})
}

/// The clock of a span (`--clock`): Unix seconds, or the one run's own `t`.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Clock {
    Unix,
    T,
}

/// The health of a record over `from` to `to`: Unix seconds (each run's `at + t`), or with
/// `Clock::T` the one run's own `t`. Each run is judged alone, then placed on the span's clock and
/// cut to the span, so runs whose Unix times overlap (a clock moved back) never meet.
pub fn health(record: &str, from: f64, to: f64, clock: Clock) -> Result<Value, String> {
    if !from.is_finite() || !to.is_finite() || from > to {
        return Err(format!("not a span: {from} to {to}"));
    }
    let (runs, lines) = lines(record)?;
    let captured: Vec<usize> = (0..runs.len())
        .filter(|&r| !runs[r].first.is_nan())
        .collect();
    if clock == Clock::T && captured.len() != 1 {
        return Err(format!(
            "--clock t takes a record of one run with captures; this one has {}",
            captured.len()
        ));
    }
    // each run's offset from `t` to the span's clock; a run with no capture is skipped
    let mut offset = vec![None; runs.len()];
    for &r in &captured {
        offset[r] = Some(match (clock, runs[r].at) {
            (Clock::T, _) => 0.0,
            (Clock::Unix, Some(at)) => at - runs[r].first,
            (Clock::Unix, None) => {
                return Err(format!(
                    "run {} has no anchor (`at`: a record of an older reader): its Unix times \
                     are not known; take --clock t",
                    r + 1
                ));
            }
        });
    }
    // each run's events on the span's clock: the new frames first at one time, so that a new
    // session ends a stale span before its objects
    let mut per_run: Vec<Vec<(f64, Value)>> = vec![vec![]; runs.len()];
    let mut failed: BTreeMap<String, u64> = BTreeMap::new();
    for l in &lines {
        let Some(o) = offset[l.run] else { continue };
        if let Some((session, seq)) = l.frame {
            per_run[l.run].push((
                l.t + o,
                json!({"kind": "frame", "session": session, "seq": seq}),
            ));
        }
        if let Some(why) = &l.why
            && (from..=to).contains(&(l.t + o))
        {
            *failed.entry(why.clone()).or_default() += 1;
        }
    }
    let mut out = Vec::new();
    replay(record.as_bytes(), &mut out)?;
    let mut run = None::<usize>;
    for line in String::from_utf8_lossy(&out).lines() {
        let e: Value = serde_json::from_str(line).map_err(|e| e.to_string())?;
        if e["kind"] == "record" {
            run = Some(run.map_or(0, |r| r + 1));
            continue;
        }
        if let (Some(r), Some(t)) = (run, e["t"].as_f64())
            && let Some(Some(o)) = offset.get(r)
        {
            per_run[r].push((t + o, e));
        }
    }
    let (mut new, mut missed, mut gaps, mut largest) = (0, 0, 0, 0.0f64);
    let mut objects_all: BTreeMap<u64, Health> = BTreeMap::new();
    let (mut covered_s, mut covered) = (0.0, vec![]);
    for &r in &captured {
        let o = offset[r].unwrap_or(0.0);
        let events = &mut per_run[r];
        events.sort_by(|a, b| a.0.total_cmp(&b.0));
        let f = frames(events, from, to);
        new += f["new"].as_u64().unwrap_or(0);
        missed += f["missed"].as_u64().unwrap_or(0);
        gaps += f["gaps"].as_u64().unwrap_or(0);
        largest = largest.max(f["largest_gap"].as_f64().unwrap_or(0.0));
        let (a, b) = (runs[r].first + o, runs[r].last + o);
        for (id, h) in objects(events, b, from, to) {
            let all = objects_all.entry(id).or_default();
            all.reads += h.reads;
            all.stale += h.stale;
            all.longest = all.longest.max(h.longest);
        }
        if b >= from && a <= to {
            let (ca, cb) = (a.max(from), b.min(to));
            covered_s += cb - ca;
            covered.push(json!({"at": runs[r].at, "first": a, "last": b, "covered": [ca, cb]}));
        }
    }
    // a rate only over time a capture covers; none is not known
    let per_second = (covered_s > 0.0).then(|| new as f64 / covered_s);
    let frames = json!({"new": new, "missed": missed, "gaps": gaps, "largest_gap": largest,
        "per_second": per_second});
    let objects: BTreeMap<String, Value> = objects_all
        .into_iter()
        .map(|(id, h)| {
            (
                id.to_string(),
                json!({"reads": h.reads, "stale": h.stale, "longest_stale": h.longest}),
            )
        })
        .collect();
    Ok(json!({"runs": covered, "frames": frames, "failed": failed, "objects": objects}))
}
