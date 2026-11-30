//! Shared parts of the record tools: reading a `watch --record` line, seq gaps, and each object's
//! health as the reader itself judged it (its replayed events). Format 3 frames only (the strip's
//! default since 22 Nov 2026); older records decode as errors.
use std::collections::BTreeMap;

/// The value after `key` in a record line, up to the next `,`, `"` or `}` (the record's lines are
/// flat JSON written by the reader; no JSON parser is needed for these fields).
pub fn field<'a>(line: &'a str, key: &str) -> Option<&'a str> {
    let at = line.find(key)? + key.len();
    let rest = &line[at..];
    let end = rest.find([',', '"', '}']).unwrap_or(rest.len());
    Some(&rest[..end])
}

/// A frame's bytes from its hex text.
pub fn bytes(hex: &str) -> Vec<u8> {
    (0..hex.len() / 2)
        .filter_map(|i| u8::from_str_radix(&hex[2 * i..2 * i + 2], 16).ok())
        .collect()
}

/// Seq numbers missed between two frames of one session: none across a new session (a `/reload`
/// starts the strip's seq again) or a new record.
pub fn missed(last: Option<(u16, u16)>, session: u16, seq: u16) -> u32 {
    match last {
        Some((s, p)) if s == session => u32::from(seq.wrapping_sub(p)).saturating_sub(1),
        _ => 0,
    }
}

/// Each object's health in a span, from the reader's own events (`hellolink replay`): how often a
/// version was read whole (`object`), and the spans it was `stale` (from `stale-object` to
/// `fresh-object`, or a new object event of it, or the span's end). The reader's judgement, not a
/// count of chunks: the strip may send one version twice at once (review of #397).
#[derive(Default)]
pub struct ObjectHealth {
    from: f64,
    to: f64,
    stale_since: BTreeMap<u64, f64>,
    /// per object: (reads whole, stale periods, longest stale in seconds)
    pub tally: BTreeMap<u64, (u32, u32, f64)>,
}

impl ObjectHealth {
    pub fn new(from: f64, to: f64) -> Self {
        ObjectHealth {
            from,
            to,
            ..Default::default()
        }
    }

    /// One replayed event at its wall time.
    pub fn event(&mut self, kind: &str, id: u64, at: f64) {
        match kind {
            "object" => {
                self.fresh(id, at);
                if (self.from..=self.to).contains(&at) {
                    self.tally.entry(id).or_default().0 += 1;
                }
            }
            "stale-object" => {
                self.stale_since.entry(id).or_insert(at);
            }
            "fresh-object" => self.fresh(id, at),
            _ => {}
        }
    }

    /// A record or a run ends: the stale spans still open end at the span's end (or at `at`).
    pub fn end(&mut self, at: f64) {
        let ids: Vec<u64> = self.stale_since.keys().copied().collect();
        for id in ids {
            self.fresh(id, at.min(self.to));
        }
    }

    fn fresh(&mut self, id: u64, at: f64) {
        if let Some(since) = self.stale_since.remove(&id) {
            let (a, b) = (since.max(self.from), at.min(self.to));
            if b > a {
                let e = self.tally.entry(id).or_default();
                e.1 += 1;
                e.2 = e.2.max(b - a);
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn stale_spans_are_cut_to_the_span_and_reads_counted_in_it() {
        // #395: object 10 read whole at t 5.9, stale from 183.9, fresh again at 460.6
        let mut h = ObjectHealth::new(100.0, 400.0);
        h.event("object", 10, 5.9); // before the span: not counted
        h.event("stale-object", 10, 183.9);
        h.event("object", 24, 200.0);
        h.event("stale-object", 25, 300.0); // still stale at the span's end
        h.event("fresh-object", 10, 460.6);
        h.end(500.0);
        assert_eq!(h.tally[&24], (1, 0, 0.0));
        let (reads, periods, longest) = h.tally[&10];
        assert_eq!((reads, periods), (0, 1));
        assert!(
            (longest - 216.1).abs() < 1e-6,
            "183.9 to the span's end 400: {longest}"
        );
        assert_eq!(h.tally[&25].1, 1);
        assert_eq!(field(r#"{"t":5.2,"frame":"0a0b"}"#, "\"t\":"), Some("5.2"));
        assert_eq!(bytes("0aff"), vec![10, 255]);
    }

    #[test]
    fn a_new_session_misses_no_seq() {
        assert_eq!(missed(Some((7, 100)), 7, 101), 0);
        assert_eq!(missed(Some((7, 100)), 7, 104), 3);
        assert_eq!(
            missed(Some((7, 40000)), 8, 3),
            0,
            "a /reload starts a new session"
        );
        assert_eq!(missed(None, 8, 3), 0);
    }
}
