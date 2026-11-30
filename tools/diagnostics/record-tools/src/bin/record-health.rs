//! The strip's health in a `watch --record` file between two Unix times: new frames a second, seq
//! missed (within one session), gaps between new frames, failed reads, and each object's health as
//! the reader itself judged it (`hellolink replay`): reads whole and stale spans. Used for Walker's
//! legs on 29 Nov 2026 and #395.
//!
//! Times: a record's `t` counts from its first capture, its header's `started` from when the record
//! was opened; this tool takes `started + t` as the Unix time. When the reader waited (for the game,
//! for a first frame) before its first capture, every time here is early by that wait: check the
//! first state's time in the reader's log (`logspan.pl`) before matching a span to other logs.
//!
//! usage: record-health RECORD.jsonl FROM TO   (Unix seconds)
use record_tools::{ObjectHealth, bytes, field, missed};
use serde_json::Value;
use std::collections::BTreeMap;
use std::io::{BufRead, Cursor};

fn main() {
    let a: Vec<String> = std::env::args().collect();
    let (Some(path), Some(from), Some(to)) = (
        a.get(1),
        a.get(2).and_then(|s| s.parse::<f64>().ok()),
        a.get(3).and_then(|s| s.parse::<f64>().ok()),
    ) else {
        eprintln!("usage: record-health RECORD.jsonl FROM TO   (Unix seconds)");
        std::process::exit(1);
    };
    let text = std::fs::read(path).unwrap_or_else(|e| {
        eprintln!("the record could not be read: {e}");
        std::process::exit(2)
    });

    // 1. the frames
    let (mut started, mut frames, mut undecodable) = (0.0, 0u32, 0u32);
    let mut whys = BTreeMap::<String, u32>::new();
    let (mut last_seq, mut seq_missed, mut most) = (None::<(u16, u16)>, 0u32, 0u32);
    let (mut first, mut last, mut gaps, mut largest_gap) = (None::<f64>, None::<f64>, 0u32, 0.0f64);
    for line in Cursor::new(&text).lines() {
        let line = line.unwrap_or_else(|e| {
            eprintln!("the record could not be read: {e}");
            std::process::exit(2)
        });
        if let Some(s) = field(&line, "\"started\":") {
            started = s.parse().unwrap_or(0.0);
            last_seq = None; // a new record: its seq is not compared with the last one
            continue;
        }
        let Some(t) = field(&line, "\"t\":").and_then(|t| t.parse::<f64>().ok()) else {
            continue;
        };
        let wall = started + t;
        if wall < from || wall > to {
            continue;
        }
        if let Some(why) = field(&line, "\"why\":\"") {
            *whys.entry(why.to_string()).or_default() += 1;
        }
        let Some(hex) = field(&line, "\"frame\":\"") else {
            continue;
        };
        first.get_or_insert(wall);
        if let Some(p) = last {
            let gap = wall - p;
            gaps += u32::from(gap > 0.5);
            largest_gap = largest_gap.max(gap);
        }
        last = Some(wall);
        let Ok(f) = hellolink::strip2::unpack_three(&bytes(hex)) else {
            undecodable += 1;
            continue;
        };
        frames += 1;
        let gap = missed(last_seq, f.session, f.seq);
        seq_missed += gap;
        most = most.max(gap);
        last_seq = Some((f.session, f.seq));
    }
    let span = first.zip(last).map_or(0.0, |(a, b)| b - a);
    let rate = if span > 0.0 {
        f64::from(frames) / span
    } else {
        0.0
    };
    println!(
        "frames {frames} in {span:.1} s ({rate:.1}/s); seq missed {seq_missed} (most at once {most}); \
         gaps over 0.5 s: {gaps} (largest {largest_gap:.2} s); undecodable {undecodable}; failed reads {whys:?}"
    );

    // 2. the objects, as the reader judged them
    let mut events = Vec::new();
    if let Err(e) = hellolink::replay::replay(Cursor::new(&text), &mut events) {
        eprintln!("the record could not be replayed: {e}");
        std::process::exit(2);
    }
    let mut health = ObjectHealth::new(from, to);
    let mut started = 0.0;
    for line in Cursor::new(&events).lines().map_while(Result::ok) {
        let Ok(v) = serde_json::from_str::<Value>(&line) else {
            continue;
        };
        let kind = v["kind"].as_str().unwrap_or("");
        if kind == "record" {
            health.end(started + 1e12); // a new run: what was stale ends with the last one
            started = v["started"].as_f64().unwrap_or(0.0);
            continue;
        }
        if let (Some(id), Some(t)) = (v["id"].as_u64(), v["t"].as_f64()) {
            health.event(kind, id, started + t);
        }
    }
    health.end(to);
    let by: Vec<String> = health
        .tally
        .iter()
        .filter(|(_, v)| v.1 > 0)
        .map(|(id, v)| {
            format!(
                "{id}: stale {} time(s), longest {:.0} s, read whole {}",
                v.1, v.2, v.0
            )
        })
        .collect();
    let reads: u32 = health.tally.values().map(|v| v.0).sum();
    println!(
        "objects (the reader's judgement): {reads} reads whole; stale: {}",
        if by.is_empty() {
            "none".to_string()
        } else {
            by.join("; ")
        }
    );
}
