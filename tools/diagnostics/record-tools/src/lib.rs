//! Shared parts of the record tools: reading a `watch --record` line, and counting object sends.
//! Format 3 frames only (the strip's default since 22 Nov 2026); older records decode as errors.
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

/// Counts each object's sends (#395: chunk 2 of 3 of object 10 was misread at every resend for 5
/// minutes). A send is one version of one object. It is judged only when its chunk 1 was read in
/// the span: whole when every chunk 1 to count came before chunk 1 of that version came again,
/// broken when one did not. A send whose chunk 1 was not read (cut by the span's start, or chunk 1
/// missed) is "unknown": no claim either way. A send still open when the span, the session or the
/// record ends is not counted (it was cut). Versions of one object may interleave (the refresh
/// round sends an old version to its end while a new one goes): each is followed apart.
#[derive(Default)]
pub struct Sends {
    /// per object and version: chunk count, chunks read, whether chunk 1 was read
    open: BTreeMap<(u8, u16), (u8, Vec<u8>, bool)>,
    /// per object: (whole, broken, unknown)
    pub tally: BTreeMap<u8, (u32, u32, u32)>,
}

impl Sends {
    /// One chunk read: object, version, index from 1, count.
    pub fn chunk(&mut self, oid: u8, version: u16, index: u8, count: u8) {
        let key = (oid, version);
        if index == 1 {
            self.close(key);
        }
        let send = self
            .open
            .entry(key)
            .or_insert_with(|| (count, vec![], index == 1));
        send.1.push(index);
        if index == count {
            self.close(key);
        }
    }

    /// The span, the session or the record ends: the sends still open are dropped, not counted,
    /// and the next chunks start afresh (a `/reload` may send the same object and version again).
    pub fn end(&mut self) {
        self.open.clear();
    }

    fn close(&mut self, key: (u8, u16)) {
        if let Some((count, seen, first)) = self.open.remove(&key) {
            let e = self.tally.entry(key.0).or_default();
            match (first, (1..=count).all(|i| seen.contains(&i))) {
                (false, _) => e.2 += 1,
                (true, true) => e.0 += 1,
                (true, false) => e.1 += 1,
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
    fn a_send_with_a_missing_chunk_is_broken() {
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
        assert_eq!(s.tally[&10], (2, 1, 0));
        assert_eq!(s.tally[&24], (1, 0, 0));
        assert_eq!(field(r#"{"t":5.2,"frame":"0a0b"}"#, "\"t\":"), Some("5.2"));
        assert_eq!(bytes("0aff"), vec![10, 255]);
    }

    #[test]
    fn two_versions_of_one_object_interleaved_are_both_whole() {
        // the refresh round sends version 1 to its end while version 2 goes
        let mut s = Sends::default();
        for (v, i) in [(1, 1), (2, 1), (1, 2), (2, 2), (1, 3), (2, 3)] {
            s.chunk(25, v, i, 3);
        }
        assert_eq!(s.tally[&25], (2, 0, 0));
    }

    #[test]
    fn a_send_with_no_chunk_1_is_unknown_and_a_cut_one_is_not_counted() {
        // review of the handover PR: a send whose chunk 1 was not read makes no claim (cut by the
        // span's start, or chunk 1 missed: the record cannot tell); a send open at the end is cut
        let mut s = Sends::default();
        s.chunk(10, 5, 2, 3);
        s.chunk(10, 5, 3, 3); // no chunk 1: unknown
        s.chunk(10, 6, 1, 1); // whole
        s.chunk(10, 7, 1, 3); // open when the span ends: not counted
        s.end();
        assert_eq!(s.tally[&10], (1, 0, 1));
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
