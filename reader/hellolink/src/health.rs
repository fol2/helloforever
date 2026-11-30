//! `hellolink health RECORD FROM TO`: the strip's health over a span of a record (docs/specs/398.md):
//! new frames, seq missed, gaps, failed reads, and each object's stale spans, as the reader judged
//! them (the record replayed through its own `Watcher`). It counts no chunks: a record cannot prove
//! a send's bounds.

use crate::replay::replay;
use serde_json::{Value, json};
use std::collections::BTreeMap;

/// One run of a record: its anchor (`at`, the Unix time of its first capture) and the `t` of its
/// first and last capture.
struct Run {
    at: Option<f64>,
    first: f64,
    last: f64,
}

/// The runs of a record and, for each line with a time, its run, `t` and failed read (`why`).
type Lines = (Vec<Run>, Vec<(usize, f64, Option<String>)>);

fn runs(record: &str) -> Result<Lines, String> {
    let (mut runs, mut lines) = (Vec::<Run>::new(), vec![]);
    for (n, line) in record.lines().enumerate() {
        if line.trim().is_empty() {
            continue;
        }
        let v: Value = serde_json::from_str(line).map_err(|e| format!("line {}: {e}", n + 1))?;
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
            .ok_or(format!("line {}: no header before it", n + 1))?;
        let t = v["t"].as_f64().ok_or(format!("line {}: no time", n + 1))?;
        let r = &mut runs[run];
        if r.first.is_nan() {
            (r.first, r.at) = (t, v["at"].as_f64());
        }
        r.last = t;
        lines.push((run, t, v["why"].as_str().map(String::from)));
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

/// Each object's health from the reader's events (run, time, event) in time order. `ends` is each
/// run's last capture time. A stale span starts at `stale-object` and ends at the first of: a
/// `fresh-object` or a readable `object` of that id; a `state` of another session; its run's last
/// capture; the span's end. A `secret` object does not end it.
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
            let end = ends.get(run).copied().unwrap_or(*t);
            for (id, s) in std::mem::take(&mut since) {
                close(&mut out, id, s, end);
            }
            (run, session) = (*r, None);
        }
        let id = e["id"].as_u64();
        match (e["kind"].as_str(), id) {
            (Some("state"), _) => {
                let s = e["session"].as_u64();
                if session.is_some() && s != session {
                    for (id, start) in std::mem::take(&mut since) {
                        close(&mut out, id, start, *t);
                    }
                }
                session = s;
            }
            (Some("stale-object"), Some(id)) => {
                since.entry(id).or_insert(*t);
            }
            (Some("fresh-object"), Some(id)) => {
                if let Some(s) = since.remove(&id) {
                    close(&mut out, id, s, *t);
                }
            }
            (Some("object"), Some(id)) if e["secret"] != true => {
                if (from..=to).contains(t) {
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

/// The new frames (`state` events) in the span: how many, the seq missed within one session and
/// run, and the gaps over 0.5 s between new frames within one run.
pub fn frames(events: &[(usize, f64, Value)], from: f64, to: f64) -> Value {
    let (mut new, mut missed, mut gaps, mut largest) = (0u64, 0u64, 0u64, 0.0f64);
    let mut last: Option<(usize, Option<u64>, u64, f64)> = None;
    for (r, t, e) in events
        .iter()
        .filter(|(_, t, e)| e["kind"] == "state" && (from..=to).contains(t))
    {
        let (session, seq) = (e["session"].as_u64(), e["seq"].as_u64().unwrap_or(0));
        new += 1;
        if let Some((pr, ps, pseq, pt)) = last
            && pr == *r
        {
            if ps == session {
                missed += seq.saturating_sub(pseq + 1);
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
    let (runs, lines) = runs(record)?;
    if by_t && runs.len() != 1 {
        return Err(format!(
            "--t takes a record of one run; this one has {}",
            runs.len()
        ));
    }
    // each run's offset from `t` to the span's clock
    let offset = |run: usize| -> Result<f64, String> {
        match (by_t, runs[run].at) {
            (true, _) => Ok(0.0),
            (false, Some(at)) => Ok(at - runs[run].first),
            (false, None) => Err(format!(
                "run {} has no anchor (`at`, a record of an older reader): its Unix times are not known; take --clock t",
                run + 1
            )),
        }
    };
    let mut events = Vec::new();
    replay(record.as_bytes(), &mut events)?;
    let mut timed = vec![];
    let mut run = None::<usize>;
    for line in String::from_utf8_lossy(&events).lines() {
        let e: Value = serde_json::from_str(line).map_err(|e| e.to_string())?;
        if e["kind"] == "record" {
            run = Some(run.map_or(0, |r| r + 1));
            continue;
        }
        if let (Some(r), Some(t)) = (run, e["t"].as_f64()) {
            timed.push((r, t + offset(r)?, e));
        }
    }
    let ends: Vec<f64> = (0..runs.len())
        .map(|r| offset(r).map(|o| runs[r].last + o))
        .collect::<Result<_, _>>()?;
    let mut failed: BTreeMap<String, u64> = BTreeMap::new();
    for (r, t, why) in &lines {
        if let Some(why) = why
            && (from..=to).contains(&(t + offset(*r)?))
        {
            *failed.entry(why.clone()).or_default() += 1;
        }
    }
    let covered: Vec<Value> = (0..runs.len())
        .filter_map(|r| {
            let o = offset(r).ok()?;
            let (a, b) = (runs[r].first + o, runs[r].last + o);
            (b >= from && a <= to).then(|| {
                json!({"at": runs[r].at, "first": a, "last": b, "covered": [a.max(from), b.min(to)]})
            })
        })
        .collect();
    let objects: BTreeMap<String, Value> = objects(&timed, &ends, from, to)
        .into_iter()
        .map(|(id, h)| {
            (
                id.to_string(),
                json!({"reads": h.reads, "stale": h.stale, "longest_stale": h.longest}),
            )
        })
        .collect();
    Ok(json!({
        "runs": covered,
        "frames": frames(&timed, from, to),
        "failed": failed,
        "objects": objects,
    }))
}
