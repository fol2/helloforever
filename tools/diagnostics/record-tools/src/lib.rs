//! Shared parts of the record tools: reading a `watch --record` line, and counting object sends.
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

/// Counts each object's sends: a send begins with chunk 1 and is whole when every chunk 1 to
/// count of that version was read before the next chunk 1 of that object (#395: chunk 2 of 3 of
/// object 10 was misread at every resend for 5 minutes). Per object: (whole, not whole).
#[derive(Default)]
pub struct Sends {
    open: BTreeMap<u8, (u16, u8, Vec<u8>)>,
    pub tally: BTreeMap<u8, (u32, u32)>,
}

impl Sends {
    /// One chunk read: object, version, index from 1, count.
    pub fn chunk(&mut self, oid: u8, version: u16, index: u8, count: u8) {
        if index == 1 {
            self.close(oid);
            self.open.insert(oid, (version, count, vec![1]));
        } else if let Some(send) = self.open.get_mut(&oid)
            && send.0 == version
        {
            send.2.push(index);
        }
        if index == count {
            self.close(oid);
        }
    }

    fn close(&mut self, oid: u8) {
        if let Some((_, count, seen)) = self.open.remove(&oid) {
            let e = self.tally.entry(oid).or_default();
            if (1..=count).all(|i| seen.contains(&i)) {
                e.0 += 1;
            } else {
                e.1 += 1;
            }
        }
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
}
