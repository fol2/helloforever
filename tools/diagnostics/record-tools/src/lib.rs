//! Shared parts of the record tools: reading a `watch --record` line. Format 3 frames only (the
//! strip's default since 22 Nov 2026); older records decode as errors. The tools here print facts
//! and judge nothing (#397; a tool that judges a span's health is #398).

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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_record_line_gives_its_fields_and_bytes() {
        let line = r#"{"t":5.286,"frame":"0a0bff"}"#;
        assert_eq!(field(line, "\"t\":"), Some("5.286"));
        assert_eq!(field(line, "\"frame\":\""), Some("0a0bff"));
        assert_eq!(field(line, "\"why\":\""), None);
        assert_eq!(bytes("0a0bff"), vec![10, 11, 255]);
    }
}
