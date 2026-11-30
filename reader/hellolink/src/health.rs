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
        // a frame line is a new frame (its bytes changed); the frame's own session and seq
        let frame = match (v.get("why"), v["frame"].as_str()) {
            (None, Some(hex)) => {
                let f = bytes(hex).ok_or_else(|| at("bad frame hex"))?;
                let f = unpack_any(&f).map_err(|e| at(&e))?;
                Some((f.session, f.seq))
            }
            _ => None,
        };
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

/// Each object's health from the events (run, time, event) in time order: the reader's replayed
/// events and a `frame` event (`session`, `seq`) for each new frame. `ends` is each run's last
/// capture time. A stale span starts at `stale-object` or a `secret` object, and ends at the first
/// of: a `fresh-object` or a readable `object` of that id; a frame or state of another session; its
/// run's last capture; the span's end.
pub fn objects(
    events: &[(usize, f64, Value)],
    ends: &[f64],
    from: f64,
    to: f64,
) -> BTreeMap<u64, Health> {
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
    let (mut run, mut session) = (usize::MAX, None);
    for (r, t, e) in events {
        if *r != run {
            // a new run: what was stale ends with the last one's last capture
            let end = ends.get(run).copied().unwrap_or(*t).min(*t);
            for (id, s) in std::mem::take(&mut since) {
                close(&mut out, id, s, end);
            }
            (run, session) = (*r, None);
        }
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
    let end = ends.get(run).copied().unwrap_or(to);
    for (id, s) in since {
        close(&mut out, id, s, end);
    }
    out
}

/// The new frames (`frame` events) in the span: how many, the seq missed within one session and
/// run (the seq is 16 bits and wraps), and the gaps over 0.5 s between new frames within one run.
pub fn frames(events: &[(usize, f64, Value)], from: f64, to: f64) -> Value {
    let (mut new, mut missed, mut gaps, mut largest) = (0u64, 0u64, 0u64, 0.0f64);
    let mut last: Option<(usize, Option<u64>, u64, f64)> = None;
    let new_frames = events
        .iter()
        .filter(|(_, t, e)| e["kind"] == "frame" && (from..=to).contains(t));
    for (r, t, e) in new_frames {
        let (session, seq) = (e["session"].as_u64(), e["seq"].as_u64().unwrap_or(0));
        new += 1;
        if let Some((pr, ps, pseq, pt)) = last
            && pr == *r
        {
            if ps == session {
                // the next seq after pseq, modulo 2^16: none missed when it is pseq + 1
                missed += ((seq + 65536 - pseq) % 65536).saturating_sub(1);
            }
            let gap = t - pt;
            if gap > 0.5 {
                gaps += 1;
                largest = largest.max(gap);
            }
        }
        last = Some((*r, session, seq, *t));
    }
    json!({"new": new, "missed": missed, "gaps": gaps, "largest_gap": largest})
}

/// The health of a record over `from` to `to`: Unix seconds (each run's `at + t`), or with `by_t`
/// the one run's own `t`.
pub fn health(record: &str, from: f64, to: f64, by_t: bool) -> Result<Value, String> {
    if !from.is_finite() || !to.is_finite() || from > to {
        return Err(format!("not a span: {from} to {to}"));
    }
    let (runs, lines) = lines(record)?;
    let captured: Vec<usize> = (0..runs.len())
        .filter(|&r| !runs[r].first.is_nan())
        .collect();
    if by_t && captured.len() != 1 {
        return Err(format!(
            "--clock t takes a record of one run with captures; this one has {}",
            captured.len()
        ));
    }
    // each run's offset from `t` to the span's clock; a run with no capture has none to place
    let offset = |run: usize| -> Result<f64, String> {
        match (by_t, runs[run].at) {
            (true, _) => Ok(0.0),
            (false, Some(at)) => Ok(at - runs[run].first),
            (false, None) => Err(format!(
                "run {} has no anchor (`at`: a record of an older reader): its Unix times are not \
                 known; take --clock t",
                run + 1
            )),
        }
    };
    for &r in &captured {
        offset(r)?;
    }
    let mut out = Vec::new();
    replay(record.as_bytes(), &mut out)?;
    let mut timed = vec![];
    // the new frames first at one time, so that a new session ends a stale span before its objects
    for l in &lines {
        if let Some((session, seq)) = l.frame {
            timed.push((
                l.run,
                l.t + offset(l.run)?,
                json!({"kind": "frame", "session": session, "seq": seq}),
            ));
        }
    }
    let mut run = None::<usize>;
    for line in String::from_utf8_lossy(&out).lines() {
        let e: Value = serde_json::from_str(line).map_err(|e| e.to_string())?;
        if e["kind"] == "record" {
            run = Some(run.map_or(0, |r| r + 1));
            continue;
        }
        if let (Some(r), Some(t)) = (run, e["t"].as_f64()) {
            timed.push((r, t + offset(r)?, e));
        }
    }
    timed.sort_by(|a, b| a.0.cmp(&b.0).then(a.1.total_cmp(&b.1)));
    let ends: Vec<f64> = (0..runs.len())
        .map(|r| {
            if runs[r].first.is_nan() {
                Ok(f64::NAN)
            } else {
                offset(r).map(|o| runs[r].last + o)
            }
        })
        .collect::<Result<_, _>>()?;
    let mut failed: BTreeMap<String, u64> = BTreeMap::new();
    for l in &lines {
        if let Some(why) = &l.why
            && (from..=to).contains(&(l.t + offset(l.run)?))
        {
            *failed.entry(why.clone()).or_default() += 1;
        }
    }
    let mut covered_s = 0.0;
    let mut covered = vec![];
    for &r in &captured {
        let o = offset(r)?;
        let (a, b) = (runs[r].first + o, runs[r].last + o);
        if b >= from && a <= to {
            let (ca, cb) = (a.max(from), b.min(to));
            covered_s += cb - ca;
            covered.push(json!({"at": runs[r].at, "first": a, "last": b, "covered": [ca, cb]}));
        }
    }
    let mut frames = frames(&timed, from, to);
    let new = frames["new"].as_f64().unwrap_or(0.0);
    frames["per_second"] = json!(if covered_s > 0.0 {
        new / covered_s
    } else {
        0.0
    });
    let objects: BTreeMap<String, Value> = objects(&timed, &ends, from, to)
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
