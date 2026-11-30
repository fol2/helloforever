//! The strip's health in a `watch --record` file between two Unix times: new frames a second,
//! seq missed, gaps between new frames, failed reads, and each object's sends whole or not.
//! Used for Walker's legs on 29 Nov 2026 (#395). usage: record-health RECORD.jsonl FROM TO
use record_tools::{Sends, bytes, field};
use std::collections::BTreeMap;
use std::io::BufRead;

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
    let file = std::io::BufReader::new(std::fs::File::open(path).expect("the record"));
    let (mut started, mut frames, mut undecodable) = (0.0, 0u32, 0u32);
    let mut whys = BTreeMap::<String, u32>::new();
    let (mut last_seq, mut missed, mut largest_jump) = (None::<(u16, u16)>, 0u32, 0u32);
    let (mut first, mut last, mut gaps, mut largest_gap) = (None::<f64>, None::<f64>, 0u32, 0.0f64);
    let mut sends = Sends::default();
    for line in file.lines() {
        let line = line.unwrap_or_else(|e| {
            eprintln!("the record could not be read: {e}");
            std::process::exit(2)
        });
        if let Some(s) = field(&line, "\"started\":") {
            // a new record in the same file: its seq is not compared with the last one
            started = s.parse().unwrap_or(0.0);
            last_seq = None;
            sends.end();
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
        if last_seq.is_some_and(|(s, _)| s != f.session) {
            sends.end(); // a new session: its sends are its own
        }
        let gap = record_tools::missed(last_seq, f.session, f.seq);
        missed += gap;
        largest_jump = largest_jump.max(gap);
        last_seq = Some((f.session, f.seq));
        if let Some(c) = f.chunk {
            sends.chunk(c.oid, c.version, c.index + 1, c.count);
        }
    }
    sends.end();
    let span = first.zip(last).map_or(0.0, |(a, b)| b - a);
    let rate = if span > 0.0 {
        f64::from(frames) / span
    } else {
        0.0
    };
    println!(
        "frames {frames} in {span:.1} s ({rate:.1}/s); seq missed {missed} (most at once {largest_jump}); \
         gaps over 0.5 s: {gaps} (largest {largest_gap:.2} s); undecodable {undecodable}; failed reads {whys:?}"
    );
    let (whole, broken, unknown) = sends
        .tally
        .values()
        .fold((0, 0, 0), |s, v| (s.0 + v.0, s.1 + v.1, s.2 + v.2));
    let by: Vec<String> = sends
        .tally
        .iter()
        .filter(|(_, v)| v.1 + v.2 > 0)
        .map(|(k, v)| format!("{k}: {} broken, {} unknown, {} whole", v.1, v.2, v.0))
        .collect();
    println!(
        "object sends: {whole} whole, {broken} broken (chunk 1 read, a later chunk not), {unknown} unknown (no chunk 1 read: cut or missed){}",
        if by.is_empty() {
            String::new()
        } else {
            format!(" ({})", by.join(", "))
        }
    );
}
