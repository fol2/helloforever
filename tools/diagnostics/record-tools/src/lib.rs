//! Shared parts of the record tools: reading a `watch --record` line, and counting object sends.
//! Format 3 frames only (the strip's default since 22 Nov 2026); older records decode as errors.
use std::collections::{BTreeMap, BTreeSet};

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

/// Counts each object's sends. A send is one version of one object: it begins with the first of its
/// chunks read (chunk 1, or a later one when chunk 1 was missed) and is whole when every chunk 1 to
/// count was read before chunk 1 of that same version came again, the session changed or the
/// record ended (#395: chunk 2 of 3 of object 10 was misread at every resend for 5 minutes).
/// Sends of two versions of one object may interleave (the refresh round sends an old version to
/// its end while a new one goes): each version is counted apart. Per object: (whole, not whole).
/// A send cut by the span's start (chunks of an object before its first chunk 1) or by its end,
/// a new session or a new record is not counted: it was cut, not misread.
#[derive(Default)]
pub struct Sends {
    open: BTreeMap<(u8, u16), (u8, Vec<u8>)>,
    started: BTreeSet<u8>,
    pub tally: BTreeMap<u8, (u32, u32)>,
}

impl Sends {
    /// One chunk read: object, version, index from 1, count.
    pub fn chunk(&mut self, oid: u8, version: u16, index: u8, count: u8) {
        let key = (oid, version);
        if index == 1 {
            self.close(key);
            self.started.insert(oid);
        } else if !self.started.contains(&oid) {
            return; // the span began in the middle of this object's send
        }
        // a send whose chunk 1 was missed is opened by the chunk that came: it cannot be whole
        self.open
            .entry(key)
            .or_insert_with(|| (count, vec![]))
            .1
            .push(index);
        if index == count {
            self.close(key);
        }
    }

    /// The span, the session or the record ends: the sends still open are dropped, not counted,
    /// and the next chunks start afresh (a `/reload` may send the same object and version again).
    pub fn end(&mut self) {
        self.open.clear();
        self.started.clear();
    }

    fn close(&mut self, key: (u8, u16)) {
        if let Some((count, seen)) = self.open.remove(&key) {
            let e = self.tally.entry(key.0).or_default();
            if (1..=count).all(|i| seen.contains(&i)) {
                e.0 += 1;
            } else {
                e.1 += 1;
            }
        }
    }
}

/// Seq numbers missed between two frames of one session: none across a new session (a `/reload`
/// starts the strip's seq again) or a new record.
pub fn missed(last: Option<(u16, u16)>, session: u16, seq: u16) -> u32 {
    match last {
        Some((s, p)) if s == session => u32::from(seq.wrapping_sub(p)).saturating_sub(1),
        _ => 0,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_send_with_a_missing_chunk_is_not_whole() {
        let mut s = Sends::default();
        // object 10: whole (1, 2, 3), then 1 and 3 with no 2 (#395), then whole again
        for (i, n) in [
            (1, 3),
            (2, 3),
            (3, 3),
            (1, 3),
            (3, 3),
            (1, 3),
            (2, 3),
            (3, 3),
        ] {
            s.chunk(10, 0xc549, i, n);
        }
        // object 24: one chunk a version
        s.chunk(24, 1, 1, 1);
        assert_eq!(s.tally[&10], (2, 1));
        assert_eq!(s.tally[&24], (1, 0));
        assert_eq!(field(r#"{"t":5.2,"frame":"0a0b"}"#, "\"t\":"), Some("5.2"));
        assert_eq!(bytes("0aff"), vec![10, 255]);
    }

    #[test]
    fn two_versions_of_one_object_interleaved_are_both_whole() {
        // review of the handover PR: the refresh round sends version 1 to its end while version 2
        // goes; chunk 1 of version 2 must not end version 1's send
        let mut s = Sends::default();
        for (v, i) in [(1, 1), (2, 1), (1, 2), (2, 2), (1, 3), (2, 3)] {
            s.chunk(25, v, i, 3);
        }
        s.end();
        assert_eq!(s.tally[&25], (2, 0));
    }

    #[test]
    fn a_send_whose_first_chunk_was_missed_is_not_whole() {
        // review of the handover PR, redesign round 1: chunks 2 and 3 with no 1 are a broken send,
        // once the object's sends are followed (a chunk 1 was seen); before that, a cut, not counted
        let mut s = Sends::default();
        s.chunk(10, 5, 3, 3); // the span began here: not counted
        s.chunk(10, 6, 1, 1);
        s.chunk(10, 7, 2, 3);
        s.chunk(10, 7, 3, 3);
        s.chunk(10, 8, 1, 3); // the span ends in this send: not counted
        s.end();
        assert_eq!(s.tally[&10], (1, 1));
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
