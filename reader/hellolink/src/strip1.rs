//! The live-state strip, format 1 (docs/STRIP.md): the format and the row reader.
//! A port of tools/strip1.py; every function behaves as its Python namesake.
//! No file, no screen, no clock: values in, values out.

use crate::bitmap::Bitmap;
use std::f64::consts::PI;

pub const VERSION: u8 = 1;
pub const FINDER: [u8; 8] = [4, 2, 1, 7, 0, 6, 3, 5];
pub const LEVEL_NAMES: [&str; 4] = ["health", "power", "targetHealth", "petHealth"];
const LEVELS_AT: usize = 8;
const DEPTH_AT: usize = 20;
const SESSION_AT: usize = 21;
const PALETTE_AT: usize = 27;
pub const MAX_CHUNKS: u8 = 12;
pub const MAX_CHUNK: usize = 255;
/// The objects the addon sends in turn (docs/STRIP.md, section 6): ids 1 to 29 and 31 to 37.
pub const OBJECT_IDS: u32 = 36;
/// Pixels a square in the capture, below which a reader refuses the row.
const MIN_SQUARE: f64 = 2.0;
/// Two colours less than this apart (the largest channel difference) count as too close.
pub const NEAR: i32 = 12;

/// Section 5: the groups of the fast block in order, each with its fields and their bytes.
pub const GROUPS: [(&str, &[(&str, usize)]); 14] = [
    ("clock", &[("clock", 2)]),
    ("health", &[("healthMax", 3)]),
    ("power", &[("powerMax", 3), ("powerType", 1)]),
    ("level", &[("level", 1), ("xp", 3), ("xpMax", 3)]),
    ("state", &[("flags", 2)]),
    ("cast", &[("spell", 3), ("tenths", 1)]),
    ("target", &[("level", 1), ("flags", 1), ("nameHash", 2)]),
    ("pet", &[("healthMax", 3)]),
    ("position", &[("map", 2), ("x", 2), ("y", 2), ("facing", 1)]),
    ("purse", &[("money", 4), ("bagFree", 1)]),
    ("hand", &[("item", 3), ("enchant", 2)]),
    ("loot", &[("counter", 1), ("item", 3), ("quantity", 1)]),
    ("uiError", &[("error", 2), ("counter", 1)]),
    ("threat", &[("player", 1), ("pet", 1)]),
];
pub const FAST_LEN: usize = 58;

/// The fast block: each group in the order of GROUPS, with its fields, or None when unknown.
pub type Fast = Vec<(&'static str, Option<Vec<(&'static str, u32)>>)>;

/// An object's chunk: objectId, objectVersion, chunkIndex, chunkCount and the bytes.
#[derive(Clone, Debug, PartialEq)]
pub struct Chunk {
    pub oid: u8,
    pub version: u16,
    pub index: u8,
    pub count: u8,
    pub data: Vec<u8>,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Frame {
    pub version: u8,
    pub session: u16,
    pub seq: u16,
    pub dwell: u8,
    pub fast: Fast,
    pub chunk: Option<Chunk>,
    /// Format 2 only (docs/specs/213.md): the keyframe or delta of the fast part.
    pub two: Option<crate::strip2::Two>,
    /// Format 3 only (docs/specs/232.md, section 6): each object's id and version.
    pub directory: Option<Vec<(u8, u16)>>,
    /// Format 3 only: the event ring, its counter and its kept events, when the frame has one.
    pub ring: Option<(u8, Vec<hellolink_format::three::Happening>)>,
}

/// Section 7: two sums modulo 255, written s1 then s2.
pub fn check(data: &[u8]) -> [u8; 2] {
    let (mut s1, mut s2) = (0u32, 0u32);
    for &b in data {
        s1 = (s1 + u32::from(b)) % 255;
        s2 = (s2 + s1) % 255;
    }
    // both sums are under 255: the low byte is the whole value
    [s1.to_le_bytes()[0], s2.to_le_bytes()[0]]
}

fn be(data: &[u8]) -> u32 {
    data.iter().fold(0, |n, &b| n << 8 | u32::from(b))
}

// --- the fast block (section 5) ---

/// `state` names the known groups and their fields; a group not named is unknown. A number
/// larger than its field holds is sent as the field's largest value.
pub fn pack_fast(state: &[(&str, &[(&str, i64)])]) -> Vec<u8> {
    let mut known = 0u16;
    let mut body = Vec::new();
    for (i, (name, fields)) in GROUPS.iter().enumerate() {
        let values = state.iter().find(|(n, _)| n == name).map(|(_, v)| *v);
        if values.is_some() {
            known |= 0x8000 >> i;
        }
        for (field, size) in fields.iter() {
            let value = values
                .and_then(|v| v.iter().find(|(f, _)| f == field))
                .map_or(0, |(_, v)| *v);
            let value = value.clamp(0, (1i64 << (8 * size)) - 1).cast_unsigned();
            body.extend_from_slice(&value.to_be_bytes()[8 - size..]);
        }
    }
    let mut out = known.to_be_bytes().to_vec();
    out.extend(body);
    out
}

/// The groups this reader knows; bytes after them (a later version's) are skipped.
pub fn unpack_fast(data: &[u8]) -> Result<Fast, String> {
    if data.len() < FAST_LEN {
        return Err(format!(
            "fast block of {} bytes, version 1 has {}",
            data.len(),
            FAST_LEN
        ));
    }
    let known = be(&data[..2]);
    let mut at = 2;
    let mut out = Vec::new();
    for (i, (name, fields)) in GROUPS.iter().enumerate() {
        let mut values = Vec::new();
        for (field, size) in fields.iter() {
            values.push((*field, be(&data[at..at + size])));
            at += size;
        }
        out.push((*name, (known & (0x8000 >> i) != 0).then_some(values)));
    }
    Ok(out)
}

// --- the frame (section 3) ---

pub fn pack_frame(
    session: u16,
    seq: u32,
    dwell: u8,
    fast: &[u8],
    chunk: Option<&Chunk>,
) -> Result<Vec<u8>, String> {
    let mut body = vec![VERSION];
    body.extend(session.to_be_bytes());
    body.push(dwell);
    // seq modulo 65536: its low two bytes
    body.extend(&seq.to_be_bytes()[2..]);
    // the length's low byte, as the cast gave before
    body.push(fast.len().to_le_bytes()[0]);
    body.extend(fast);
    match chunk {
        None => body.extend([0; 6]),
        Some(c) => {
            if !((1..=MAX_CHUNK).contains(&c.data.len())
                && (1..=MAX_CHUNKS).contains(&c.count)
                && c.index < c.count
                && c.oid >= 1)
            {
                return Err("bad chunk".into());
            }
            body.push(c.oid);
            body.extend(c.version.to_be_bytes());
            // the check above holds the length to 1 to MAX_CHUNK (255): this never fails
            let size = u8::try_from(c.data.len()).map_err(|_| "bad chunk")?;
            body.extend([c.index, c.count, size]);
            body.extend(&c.data);
        }
    }
    let sum = check(&body);
    body.extend(sum);
    Ok(body)
}

/// The whole frame's length once enough of it is read, else how many bytes are needed to
/// know more: (length, enough).
pub fn frame_length(prefix: &[u8]) -> (usize, bool) {
    if prefix.len() < 7 {
        return (7, false);
    }
    let at = 7 + prefix[6] as usize + 6; // the end of the object header
    if prefix.len() < at {
        return (at, false);
    }
    (at + prefix[at - 1] as usize + 2, true)
}

/// The frame's fields, or the reason it is refused: a reader reports nothing from it.
pub fn unpack_frame(data: &[u8]) -> Result<Frame, String> {
    let (length, enough) = frame_length(data);
    if !enough || data.len() < length {
        return Err("frame cut short".into());
    }
    let data = &data[..length];
    if data[0] != VERSION {
        return Err(format!("unknown version {}", data[0]));
    }
    if check(&data[..length - 2]) != data[length - 2..] {
        return Err("frame check failed".into());
    }
    let at = 7 + data[6] as usize;
    let part = &data[at..at + 6];
    let (oid, index, count, size) = (part[0], part[3], part[4], part[5] as usize);
    let chunk = if oid == 0 {
        if part.iter().any(|&b| b != 0) {
            return Err("object id 0 with other fields set".into());
        }
        None
    } else {
        if !(size >= 1 && (1..=MAX_CHUNKS).contains(&count) && index < count) {
            return Err("bad object part".into());
        }
        Some(Chunk {
            oid,
            version: u16::from_be_bytes([part[1], part[2]]),
            index,
            count,
            data: data[at + 6..at + 6 + size].to_vec(),
        })
    };
    let session = u16::from_be_bytes([data[1], data[2]]);
    let dwell = data[3];
    if session == 0 || !(5..=100).contains(&dwell) {
        return Err("bad session or dwell".into());
    }
    Ok(Frame {
        version: data[0],
        session,
        seq: u16::from_be_bytes([data[4], data[5]]),
        dwell,
        fast: unpack_fast(&data[7..at])?,
        chunk,
        two: None,
        directory: None,
        ring: None,
    })
}

// --- objects (section 6) ---

/// How an object's text is packed: format 1 (deflated) or format 0 (as it is).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Packing {
    Deflate,
    Plain,
}

/// The object bytes for a text; None gives format 255 (the addon cannot read it now).
pub fn pack_object(text: Option<&str>, packing: Packing) -> Vec<u8> {
    let mut body = match text {
        None => vec![255],
        Some(t) if packing == Packing::Deflate => {
            let mut b = vec![1];
            b.extend(miniz_oxide::deflate::compress_to_vec(t.as_bytes(), 9));
            b
        }
        Some(t) => {
            let mut b = vec![0];
            b.extend(t.as_bytes());
            b
        }
    };
    let sum = check(&body);
    body.extend(sum);
    body
}

/// The object's chunks at this chunk length; a larger object becomes format 254.
pub fn chunks_of(obj: &[u8], chunk_len: usize) -> Vec<Vec<u8>> {
    let too_large = [254, check(&[254])[0], check(&[254])[1]];
    let obj = if obj.len() > MAX_CHUNKS as usize * chunk_len {
        &too_large[..]
    } else {
        obj
    };
    obj.chunks(chunk_len.max(1)).map(<[u8]>::to_vec).collect()
}

/// (format, text): the text for formats 0 and 1, None for 254 and 255.
pub fn unpack_object(obj: &[u8]) -> Result<(u8, Option<String>), String> {
    if obj.len() < 3 || check(&obj[..obj.len() - 2]) != obj[obj.len() - 2..] {
        return Err("object check failed".into());
    }
    let (kind, content) = (obj[0], &obj[1..obj.len() - 2]);
    let text =
        |raw: Vec<u8>| String::from_utf8(raw).map_err(|e| format!("object is not UTF-8: {e}"));
    match kind {
        254 | 255 if content.is_empty() => Ok((kind, None)),
        254 | 255 => Err(format!("format {kind} with content")),
        0 => Ok((0, Some(text(content.to_vec())?))),
        1 => {
            // A raw Deflate stream, or one with a zlib header.
            let raw = miniz_oxide::inflate::decompress_to_vec(content)
                .or_else(|_| miniz_oxide::inflate::decompress_to_vec_zlib(content))
                .map_err(|e| format!("object does not inflate: {e}"))?;
            Ok((1, Some(text(raw)?)))
        }
        _ => Err(format!("unknown object format {kind}")),
    }
}

/// `unpack_object` for object `oid`, which also reads format 3's binary objects (object format 2,
/// docs/specs/232.md part E) as the JSON text format 2 sends for them; object formats 4 and 5 (shape
/// revision 2: object 24 with its longer units, HelloLink 2.8.0; object 26 with each aura's points and the
/// pet's list, #489); formats 6 and 7 (object 24 in shape revision 3, #401) with each nameplate's range
/// answers and the record's `range`.
pub fn unpack_object_of(oid: u8, obj: &[u8]) -> Result<(u8, Option<String>), String> {
    use hellolink_format::objects::{
        DEFLATED, DEFLATED_REV2, DEFLATED_REV3, FORMAT, FORMAT_REV2, FORMAT_REV3, to_json,
    };
    let (kind, rev) = match obj.first() {
        Some(&k) if k == FORMAT || k == DEFLATED => (k, 1),
        Some(&k) if k == FORMAT_REV2 || k == DEFLATED_REV2 => (k, 2),
        Some(&k) if k == FORMAT_REV3 || k == DEFLATED_REV3 => (k, 3),
        _ => return unpack_object(obj),
    };
    if obj.len() < 3 || check(&obj[..obj.len() - 2]) != obj[obj.len() - 2..] {
        return Err("object check failed".into());
    }
    let content = &obj[1..obj.len() - 2];
    let text = if kind == DEFLATED || kind == DEFLATED_REV2 || kind == DEFLATED_REV3 {
        // as format 1: a raw Deflate stream, or one with a zlib header
        let raw = miniz_oxide::inflate::decompress_to_vec(content)
            .or_else(|_| miniz_oxide::inflate::decompress_to_vec_zlib(content))
            .map_err(|e| format!("object does not inflate: {e}"))?;
        to_json(oid, rev, &raw)?
    } else {
        to_json(oid, rev, content)?
    };
    Ok((kind, Some(text)))
}

/// An object made whole: its id, format and text.
pub type Done = (u8, u8, Option<String>);

/// An object held whole: version, format, text, and when it was last seen whole.
pub type Held = (u16, u8, Option<String>, f64);

/// An object being joined: (objectId, objectVersion, chunkCount), the chunks so far, and
/// the time by which the next chunk must come.
type Partial = ((u8, u16, u8), Vec<Vec<u8>>, f64);

/// Section 6, "Joining": builds objects from consecutive chunks.
#[derive(Debug, Default)]
pub struct Assembler {
    session: Option<u16>,
    partial: Option<Partial>,
    /// The object part accepted last, to know a repeat.
    last: Option<Option<Chunk>>,
    pub objects: std::collections::BTreeMap<u8, Held>,
    /// objectId -> the chunk that completed the object now held.
    tails: std::collections::BTreeMap<u8, Chunk>,
}

impl Assembler {
    /// Takes a frame that passed its check; returns the object when a new version of it
    /// completes. A version seen whole again only renews its time in `objects`.
    pub fn feed(&mut self, frame: &Frame, now: f64) -> Option<Done> {
        if self.session != Some(frame.session) {
            *self = Assembler {
                session: Some(frame.session),
                ..Assembler::default()
            };
        }
        // The limit was set when the last chunk was accepted, from that frame's dwell.
        let limit = now + f64::from(5 * u32::from(frame.dwell)) / 100.0;
        if self.partial.as_ref().is_some_and(|p| now > p.2) {
            self.partial = None;
        }
        let chunk = &frame.chunk;
        // Python starts with `last = None`, which equals a frame with no chunk.
        if self.last.as_ref().unwrap_or(&None) == chunk {
            // The very chunk that completed an object held whole renews that object's time.
            if let Some(c) = chunk
                && self.tails.get(&c.oid) == Some(c)
                && let Some(held) = self.objects.get_mut(&c.oid)
            {
                held.3 = now;
            }
            return None;
        }
        self.last = Some(chunk.clone());
        let c = match chunk {
            None => {
                self.partial = None;
                return None;
            }
            Some(c) => c,
        };
        let key = (c.oid, c.version, c.count);
        let mut parts = match self.partial.take() {
            _ if c.index == 0 => vec![],
            Some((k, parts, _)) if k == key && parts.len() == c.index as usize => parts,
            _ => return None,
        };
        parts.push(c.data.clone());
        if parts.len() < c.count as usize {
            self.partial = Some((key, parts, limit));
            return None;
        }
        let (kind, text) = unpack_object(&parts.concat()).ok()?;
        let fresh = self.objects.get(&c.oid).is_none_or(|h| h.0 != c.version);
        self.objects
            .insert(c.oid, (c.version, kind, text.clone(), now));
        self.tails.insert(c.oid, c.clone());
        fresh.then_some((c.oid, kind, text))
    }
}

// --- bytes and squares (section 2, "Bytes from squares") ---

pub fn bytes_to_squares(data: &[u8], bits: usize) -> Vec<u8> {
    let total = data.len() * 8;
    (0..total.div_ceil(bits))
        .map(|s| {
            (0..bits).fold(0u8, |n, k| {
                let at = s * bits + k;
                let bit = at < total && data[at / 8] >> (7 - at % 8) & 1 == 1;
                n << 1 | u8::from(bit)
            })
        })
        .collect()
}

pub fn squares_to_bytes(squares: &[u8], bits: usize, count: usize) -> Vec<u8> {
    let wide: Vec<u16> = squares.iter().map(|&s| s.into()).collect();
    wide_to_bytes(&wide, bits, count)
}

/// `squares_to_bytes` for squares of up to 16 bits: the same rule at 9 bits a square.
pub fn wide_to_bytes(squares: &[u16], bits: usize, count: usize) -> Vec<u8> {
    let bit = |at: usize| (squares[at / bits] >> (bits - 1 - at % bits) & 1) as u8;
    (0..count)
        .map(|i| (0..8).fold(0u8, |n, k| n << 1 | bit(i * 8 + k)))
        .collect()
}

pub fn squares_for(count: usize, bits: usize) -> usize {
    (count * 8).div_ceil(bits)
}

fn digit_colour(d: u8) -> [f64; 3] {
    [
        f64::from(d >> 2 & 1),
        f64::from(d >> 1 & 1),
        f64::from(d & 1),
    ]
}

fn palette_colour(i: u8) -> [f64; 3] {
    [
        f64::from(i / 16) / 3.0,
        f64::from(i / 4 % 4) / 3.0,
        f64::from(i % 4) / 3.0,
    ]
}

/// The three digits of a level square triple for a per cent (0 to 1), or black for None.
fn level_digits(per_cent: Option<f64>) -> [u8; 3] {
    match per_cent {
        None => [0, 0, 0],
        Some(p) => {
            #[expect(
                clippy::cast_possible_truncation,
                clippy::cast_sign_loss,
                reason = "min() caps the level at 127 (NaN too); a per cent below 0 saturates to level 0"
            )]
            let level = (p * 128.0).floor().min(127.0) as u8;
            [
                level / 16,
                level / 2 % 8,
                if level % 2 == 1 { 6 } else { 2 },
            ]
        }
    }
}

/// The row as (red, green, blue) from 0 to 1 a square: what the addon draws (section 2).
pub fn row_colours(
    session: u16,
    depth: u8,
    levels: [Option<f64>; 4],
    frame: &[u8],
) -> Vec<[f64; 3]> {
    let mut digits = FINDER.to_vec();
    for value in levels {
        digits.extend(level_digits(value));
    }
    digits.push(depth);
    let s = u32::from(session);
    // bits 23 to 0 of the session: its three low bytes, most significant first
    digits.extend(bytes_to_squares(&s.to_be_bytes()[1..], 3)[2..].iter());
    let mut out: Vec<[f64; 3]> = digits.into_iter().map(digit_colour).collect();
    if depth == 4 {
        out.extend((0..64).map(palette_colour));
        out.extend(bytes_to_squares(frame, 6).into_iter().map(palette_colour));
    } else {
        out.extend(bytes_to_squares(frame, 3).into_iter().map(digit_colour));
    }
    out
}

// --- reading a row from a bitmap (sections 1 to 5) ---

/// What `read_row` found. A row whose squares are under 2 pixels has only `why` and `square`.
#[derive(Clone, Debug, PartialEq)]
pub struct Row {
    /// From the two-level squares.
    pub session: Option<u32>,
    pub depth: Option<u8>,
    /// Per cent, 0 to 100, or None, for each of LEVEL_NAMES.
    pub levels: [Option<i64>; 4],
    /// 1, 2 when the depth square says format 2 (docs/specs/213.md, section 4), 3 when it says
    /// format 3 (docs/specs/232.md, section 6).
    pub format: u8,
    /// Format 2: the further level triples, per cent or None (section 8 there).
    pub more: Vec<Option<i64>>,
    /// None when no width gave a frame that passes its check.
    pub frame: Option<Frame>,
    /// The reason when `frame` is None.
    pub why: Option<String>,
    /// Depth 4: how far apart the nearest two palette colours came back.
    pub apart: Option<i32>,
    /// The square's side in pixels.
    pub square: f64,
    /// Left, top, right, bottom of what was read, for later captures.
    pub r#box: Option<(i64, i64, i64, i64)>,
    /// The row's left edge, its top and the square's side: pass it back as the hint.
    pub grid: Option<(f64, i64, f64)>,
    /// The frame's bytes as read, also when they fail.
    pub raw: Option<Vec<u8>>,
    pub palette: Option<Vec<[u8; 3]>>,
    /// Format 3 with the digit 1 (docs/specs/232.md, part C, "The computed palette"): the ramp
    /// as read, with its `gap` and `leak`. Then `depth` is the levels a channel, 4 or 8.
    pub ramp: Option<Ramp>,
    /// Format 3: the lanes, from the layout square (docs/specs/232.md, section 6); 1 for any other
    /// format.
    pub lanes: u8,
}

impl Row {
    /// The bits a square: 3 at depth 2, 6 at depth 4, 9 at depth 8 (a ramp of 8 levels).
    pub fn bits(&self) -> Option<u8> {
        // a u8 has at most 8 trailing zeros, so 3 × that fits a u8: this never gives None
        self.depth
            .and_then(|d| u8::try_from(3 * d.trailing_zeros()).ok())
    }
}

/// A row's ramp as read (docs/specs/232.md, part C, "The computed palette", the reader, steps 1
/// to 4): code 0, then each level above 0 of red, of green, of blue.
#[derive(Clone, Debug, PartialEq)]
pub struct Ramp {
    pub colours: Vec<[u8; 3]>,
    /// The smallest step of a channel from one level to the next; 0 or less when one does not
    /// rise.
    pub gap: i32,
    /// The largest distance, over the ramp's squares, of a channel that the square does not
    /// drive from that channel's value in the first square.
    pub leak: i32,
}

impl Ramp {
    /// The ramp of 3 × (L − 1) + 1 colours, L at least 2.
    pub fn of(colours: Vec<[u8; 3]>) -> Ramp {
        let l = colours.len().div_ceil(3);
        let (mut gap, mut leak) = (i32::MAX, 0);
        for c in 0..3 {
            for k in 1..l {
                gap = gap.min(level(&colours, c, k) - level(&colours, c, k - 1));
            }
        }
        for (s, colour) in colours.iter().enumerate().skip(1) {
            for c in (0..3).filter(|&c| c != (s - 1) / (l - 1)) {
                leak = leak.max((i32::from(colour[c]) - i32::from(colours[0][c])).abs());
            }
        }
        Ramp { colours, gap, leak }
    }

    /// L, the levels a channel.
    pub fn levels(&self) -> usize {
        self.colours.len().div_ceil(3)
    }
}

/// `v[c][k]`: channel `c` of the ramp's square that drives channel `c` at level `k`.
fn level(colours: &[[u8; 3]], c: usize, k: usize) -> i32 {
    let l = colours.len().div_ceil(3);
    let at = if k == 0 { 0 } else { 1 + c * (l - 1) + k - 1 };
    i32::from(colours[at][c])
}

/// A finder's match: the eight runs of digits, each (start, end).
pub(crate) type Match = [(usize, usize); 8];

/// The finder's matches in a line of digits, left to right, as Python's FINDER_RE.finditer:
/// eight runs in a row with the finder's digits; each run is whole.
fn finder_matches(line: &[u8]) -> Vec<Match> {
    matches_of(line, &FINDER)
}

/// The matches of any eight digits, as `finder_matches`: a probe row has a finder of its own.
pub(crate) fn matches_of(line: &[u8], finder: &[u8; 8]) -> Vec<Match> {
    let mut runs = Vec::new();
    let mut start = 0;
    for x in 1..=line.len() {
        if x == line.len() || line[x] != line[start] {
            runs.push((line[start], start, x));
            start = x;
        }
    }
    let mut out = Vec::new();
    let mut i = 0;
    while i + 8 <= runs.len() {
        if (0..8).all(|k| runs[i + k].0 == finder[k]) {
            out.push(std::array::from_fn(|k| (runs[i + k].1, runs[i + k].2)));
            i += 8;
        } else {
            i += 1;
        }
    }
    out
}

/// Python's round() on a float: halves go to the even number.
fn round(x: f64) -> f64 {
    x.round_ties_even()
}

/// The first row found in the bitmap, or None. `hint` is the `grid` of an earlier read of
/// the same place: it is tried first, which saves the search.
pub fn read_row(bmp: &Bitmap, hint: Option<(f64, i64, f64)>) -> Option<Row> {
    read(bmp, hint, Scaled::Tried)
}

/// Whether `read` tries a row as scaled up (docs/STRIP.md, section 1): not in a scaled read's own
/// picture, so that one search starts no other.
#[derive(Clone, Copy, PartialEq)]
enum Scaled {
    Tried,
    Not,
}

fn read(bmp: &Bitmap, hint: Option<(f64, i64, f64)>, scaled_too: Scaled) -> Option<Row> {
    let rescue = scaled_too == Scaled::Tried;
    // a scaled row's hint read straight off the capture is taken only with a checked chunk (review
    // of the redesign on #706); anything less goes through `scaled`
    if let Some((x0, top, w)) = hint
        && let Some(found) = row_at(bmp, x0, top, w)
        && found.frame.is_some()
        && (!scaled_side(w) || carried(&found) == Carried::Checked)
    {
        return Some(found);
    }
    // the hint of a scaled row (docs/STRIP.md, section 1): its own ratio and those around it, no
    // search, when that gives a frame
    if rescue
        && let Some((_, top, w)) = hint
        && scaled_side(w)
        && let Some(found) = scaled(bmp, top, &[w])
        && found.frame.is_some()
    {
        return Some(found);
    }
    let found = search(bmp, scaled_too);
    if rescue && found.as_ref().is_none_or(|r| r.frame.is_none()) {
        // a refused row at the corner never hides what the search saw
        return at_corner(bmp)
            .filter(|r| r.frame.is_some() || found.is_none())
            .or(found);
    }
    found
}

/// The first row whose finder stands in the picture as captured; one that gives no frame is tried scaled.
fn search(bmp: &Bitmap, scaled_too: Scaled) -> Option<Row> {
    let rescue = scaled_too == Scaled::Tried;
    for y in 0..bmp.height {
        for m in finder_matches(bmp.digits(y)) {
            let start = m[1].0 as f64;
            let measured = (m[7].0 - m[1].0) as f64 / 6.0;
            if measured < 1.0
                || m[1..7]
                    .iter()
                    .any(|r| ((r.1 - r.0) as f64 - measured).abs() > f64::max(1.0, measured / 4.0))
            {
                continue;
            }
            let mut top = y as i64;
            while top > 0
                && (0..8).all(|i| {
                    bmp.digit(start + (i as f64 - 0.5) * measured, (top - 1) as f64)
                        == Some(FINDER[i])
                })
            {
                top -= 1;
            }
            // the trade area starts with the same finder: it is not this row (docs/plans/414-T2.md,
            // step 5); every other candidate is read, a failed one included
            if crate::trade_area::signature(bmp, start - measured.round(), top as f64, measured) {
                continue;
            }
            let refused = Row {
                session: None,
                depth: None,
                levels: [None; 4],
                format: 1,
                more: vec![],
                frame: None,
                // replay.rs knows this refusal by the start of its text
                why: Some(format!(
                    "squares of about {measured:.1} pixels: under {MIN_SQUARE} pixels a square the row is not read"
                )),
                apart: None,
                square: measured,
                r#box: None,
                grid: None,
                raw: None,
                palette: None,
                ramp: None,
                lanes: 1,
            };
            // A square under 2 pixels is refused, not guessed (strip1.py says why).
            // Format 2 draws squares of exactly 1 pixel (docs/specs/213.md, decision 1): those
            // are tried, and row_at reads them only when the depth square says format 2 or 3.
            let one = (measured - 1.0).abs() < 0.1;
            // what the reader refused before is tried as squares of 1 game pixel that the window
            // server scaled up (docs/STRIP.md, section 1); every row read before reads as before
            let rescued = || {
                (rescue && SCALED.contains(&measured))
                    .then(|| scaled(bmp, top, &ratios(measured)))
                    .flatten()
            };
            if measured < MIN_SQUARE - 0.25 && !one {
                return rescued().or(Some(refused));
            }
            // First the grid that fits the edges along the whole row; then the widths and
            // origins around the measured one, nearest first.
            #[expect(
                clippy::cast_possible_truncation,
                reason = "top is at least 0 and measured at least 1: a pixel line, far inside i64"
            )]
            let line = (top as f64 + measured / 2.0) as i64;
            // line is at least 0 (top >= 0, measured >= 1), so try_from never fails here
            let mut tries = match usize::try_from(line) {
                Ok(line) if line < bmp.height => fit(&edges(bmp, line, m[1].0), &m),
                _ => vec![],
            };
            for k in 0..61i32 {
                let sign = if k % 2 == 1 { 1.0 } else { -1.0 };
                let wide = measured + f64::from((k + 1) / 2) * 0.01 * sign;
                tries.extend([0.0, -0.5, 0.5].map(|shift| (start - wide + shift, wide)));
            }
            let mut best = None;
            for (x0, w) in tries {
                if w < MIN_SQUARE - 0.005 && w != 1.0 {
                    continue;
                }
                let Some(found) = row_at(bmp, x0, top, w) else {
                    continue;
                };
                if found.frame.is_some() {
                    return Some(found);
                }
                best = best.or(Some(found));
            }
            if best.is_some() || measured < MIN_SQUARE {
                return rescued().or(best).or(Some(refused));
            }
        }
    }
    None
}

/// The row of 1-pixel squares at the picture's top-left corner, at any ratio of `SCALED`: the filter is undone first,
/// at each ratio in turn, and only then is the finder looked for. In the scaled picture itself the finder can blend
/// into other digits (1.25, 1.5, 1.75: on 1 Jan 2027 the Studio's 3840 game pixels filled 6720, and a first find took
/// luck). The ratio is the picture's width over the game's, a whole number, so the true one is among those tried. The
/// finder is 8 squares, so most of them cost a few pixels. The lowest that reads a frame's fixed part is at most a
/// little under the true one, and `scaled` judges those from there on.
fn at_corner(bmp: &Bitmap) -> Option<Row> {
    #[expect(
        clippy::cast_precision_loss,
        reason = "a picture's width, far inside f64"
    )]
    let of = |game: usize| bmp.width as f64 / game as f64;
    let (finder, fixed) = (bmp.top(1).left(20), bmp.top(3).left(FIXED));
    let mut widths = (bmp.width / 2..bmp.width)
        .rev()
        .filter(|&g| scaled_side(of(g)))
        .filter(|&g| finder.unscaled(of(g), 0, 1).digits(0).starts_with(&FINDER));
    let first = widths.find(|&g| scaled_at(&fixed, 0, of(g)).is_some())?;
    let low = of(first);
    let near = low..low + 0.008;
    // a near fraction first (7/4): a frame with no chunk cannot tell the widths apart
    let fractions = ratios(low).into_iter().skip(1).filter(|r| near.contains(r));
    let exact = (bmp.width / 2..=first)
        .rev()
        .map(of)
        .take_while(|r| near.contains(r));
    scaled(bmp, 0, &fractions.chain(exact).collect::<Vec<f64>>())
}

/// Capture pixels that hold a row's fixed part at ratio 2: about 910 squares at 3 bits a square with every section.
const FIXED: usize = 2200;

/// Square sides, in capture pixels, of squares of 1 game pixel scaled up by the window server:
/// on 11 Dec 2026 the mini's 3840 game pixels filled a window of 5120 (4/3). Under 1.1 the row
/// reads as 1 pixel a square; from 2 on as squares of 2 pixels. Only a row that gave no frame
/// otherwise is tried this way.
const SCALED: std::ops::Range<f64> = 1.1..2.0;

/// The ratios to try for a measured side: it first, then the near fractions with a small
/// denominator (4/3 on the mini), nearest first, within 0.2. The finder's edges give the side to
/// about a sixth of a pixel; `scaled` sharpens the first ratio that gives a frame.
fn ratios(measured: f64) -> Vec<f64> {
    let mut fractions: Vec<f64> = (2..=6u32)
        .flat_map(|q| (q + 1..2 * q).map(move |p| f64::from(p) / f64::from(q)))
        .filter(|r| SCALED.contains(r) && (r - measured).abs() < 0.2)
        .collect();
    fractions.sort_by(|a, b| (a - measured).abs().total_cmp(&(b - measured).abs()));
    let mut out = vec![measured];
    for r in fractions {
        if out.iter().all(|o| (o - r).abs() > 1e-6) {
            out.push(r);
        }
    }
    out
}

/// The step of `scaled`'s sharpening. The game's width is any whole number, so a ratio need not
/// be a small fraction (5120 / 3842): a ratio a little off still passes the fixed part's check
/// but drops the chunk (review of #706).
const FINE: f64 = 0.0005;

/// The row of 1-pixel squares at line `top` of a scaled capture, for each ratio in turn, and
/// around the first ratio that gives a frame the ratios `FINE` apart, 8 each way: the first frame
/// whose chunk passed its check (`Carried::Checked`) is the read. Else the best read by
/// `Carried`: a read with no chunk is given when no trial read a chunk cut by the picture's edge
/// and the picture has room for a chunk after it (`room`); anything else is the row refused, with
/// `PART` as its why and that read's bytes in `raw`. So no caller meets a part of a frame (the
/// redesign note on #706).
// ponytail: a frame with no chunk costs the 16 sharpening reads at every capture; a chunk in
// every frame, or the ratio from the game's width, if that ever costs.
fn scaled(bmp: &Bitmap, top: i64, ratios: &[f64]) -> Option<Row> {
    let mut best: Option<Row> = None;
    let mut sharpened = false;
    for &ratio in ratios {
        let Some(row) = scaled_at(bmp, top, ratio) else {
            continue;
        };
        let around: Vec<f64> = if sharpened {
            vec![]
        } else {
            sharpened = true;
            (1..=8)
                .flat_map(|k| [1.0, -1.0].map(|s| ratio + s * f64::from(k) * FINE))
                .collect()
        };
        let reads =
            std::iter::once(row).chain(around.into_iter().filter_map(|r| scaled_at(bmp, top, r)));
        for row in reads {
            if carried(&row) == Carried::Checked {
                return Some(row);
            }
            if best.as_ref().is_none_or(|b| carried(&row) > carried(b)) {
                best = Some(row);
            }
        }
    }
    best.map(|row| match carried(&row) {
        Carried::NoChunk if room(bmp, &row) => row,
        _ => Row {
            frame: None,
            why: Some(PART.into()),
            ..row
        },
    })
}

/// Whether the picture has room after the frame for the longest chunk (6 + 255 + 2 bytes): a
/// frame read with no chunk where it has not may have lost one at the picture's edge (review of
/// the redesign, round 2).
fn room(bmp: &Bitmap, row: &Row) -> bool {
    let (Some((_, _, right, _)), Some(bits)) = (row.r#box, row.bits().filter(|&b| b > 0)) else {
        return false;
    };
    let squares = (263 * 8usize).div_ceil(usize::from(bits));
    #[expect(
        clippy::cast_precision_loss,
        reason = "pixel counts of one capture, far inside f64"
    )]
    let left = bmp.width as f64 - right as f64;
    left >= squares as f64 * row.square
}

/// The why of a scaled row whose chunk no ratio tried read whole, though its fixed part passed:
/// the ratio may be a little off, or the row cut by the picture's edge.
const PART: &str = "a scaled row: the chunk was not read whole at any ratio tried";

/// The lines from `top` of a scaled capture undone at one ratio (`Bitmap::unscaled`) and read
/// as 1 pixel a square, with the row's place and side in the capture's pixels again.
fn scaled_at(bmp: &Bitmap, top: i64, ratio: f64) -> Option<Row> {
    let line = usize::try_from(top).ok()?;
    let small = bmp.unscaled(ratio, line, 3);
    let mut row = read(&small, None, Scaled::Not).filter(|r| r.frame.is_some())?;
    // 1 game pixel a square: the side is the ratio
    row.square = ratio;
    row.grid = row.grid.map(|(x0, t, w)| (x0 * ratio, t + top, w * ratio));
    #[expect(
        clippy::cast_possible_truncation,
        clippy::cast_precision_loss,
        reason = "pixel places of one capture"
    )]
    let wide = |x: i64| (x as f64 * ratio).round() as i64;
    // the right and bottom edges scaled before the pixel `row_at` adds to each (review of #706)
    row.r#box = row.r#box.map(|(l, t, r, b)| {
        (
            wide(l),
            t + top,
            wide(r - 1) + 1,
            t + top + wide(b - 1 - t) + 1,
        )
    });
    Some(row)
}

/// What a read carries, in `scaled`'s order. A format 3 frame whose chunk failed its check or was
/// cut keeps its fixed part, so a ratio a little off can pass the frame check (review of #706). No
/// chunk (`NoChunk`) is the marker 0, which a ratio a little off can also make of a chunk's id
/// (review of the redesign). A chunk that passed its own check, or a frame of another format,
/// whose check covers all of it, is `Checked`. A chunk that failed its check (`Failed`) is what a ratio a little off makes of most bytes, the
/// marker 0 of a frame with no chunk among them: it ranks under no chunk. A chunk cut by the
/// picture's edge (`Cut`) shows a chunk is there: it ranks over no chunk, so the trials disagree
/// and the row is refused (review of the redesign, round 2).
#[derive(Clone, Copy, PartialEq, PartialOrd)]
enum Carried {
    Failed,
    NoChunk,
    Cut,
    Checked,
}

fn carried(row: &Row) -> Carried {
    if row.format != 3 {
        return Carried::Checked;
    }
    match row.raw.as_deref().map(hellolink_format::three::unpack) {
        Some(Ok((f, None))) if f.chunk.is_some() => Carried::Checked,
        Some(Ok((_, None))) => Carried::NoChunk,
        Some(Ok((_, Some("chunk cut short")))) => Carried::Cut,
        _ => Carried::Failed,
    }
}

/// A side that only a scaled read gives: the old search keeps no side under 2 pixels but 1
/// (`read`'s widths).
fn scaled_side(w: f64) -> bool {
    SCALED.contains(&w) && w < MIN_SQUARE - 0.005
}

/// Where the colour changes along a line, from `start` on: the pixels whose red, green or
/// blue differs from the pixel before by NEAR or more.
fn edges(bmp: &Bitmap, line: usize, start: usize) -> Vec<usize> {
    let y = line as f64;
    let mut before = if start > 0 {
        bmp.rgb((start - 1) as f64, y)
    } else {
        None
    };
    let mut out = Vec::new();
    for x in start..bmp.width {
        let now = bmp.rgb(x as f64, y);
        if let (Some(a), Some(b)) = (now, before)
            && (0..3).any(|i| (i32::from(a[i]) - i32::from(b[i])).abs() >= NEAR)
        {
            out.push(x);
        }
        before = now;
    }
    out
}

/// A running sum with Neumaier's compensation, as CPython 3.14's sum() adds the parts of
/// complex numbers (`cs_add`, `cs_to_double` in Python/bltinmodule.c). Python 3.12 and 3.13
/// add them plainly, so their last bits can differ from this.
fn add(sum: (f64, f64), x: f64) -> (f64, f64) {
    let (hi, lo) = sum;
    let t = hi + x;
    let lo = if hi.abs() >= x.abs() {
        lo + ((hi - t) + x)
    } else {
        lo + ((x - t) + hi)
    };
    (t, lo)
}

fn total(sum: (f64, f64)) -> f64 {
    if sum.1 != 0.0 && sum.1.is_finite() {
        sum.0 + sum.1
    } else {
        sum.0
    }
}

/// The sum of the edges as unit vectors at this width, as Python sums complex numbers.
fn turns(some: &[usize], width: f64) -> (f64, f64) {
    let turn = 2.0 * PI / width;
    let (re, im) = some.iter().fold(((0.0, 0.0), (0.0, 0.0)), |(re, im), &x| {
        let a = turn * x as f64;
        (add(re, a.cos()), add(im, a.sin()))
    });
    (total(re), total(im))
}

/// How well the edges share one position within a square of this width: 1 when they all do.
fn lined_up(some: &[usize], width: f64) -> f64 {
    let (re, im) = turns(some, width);
    re.hypot(im) / some.len() as f64
}

/// The width within `reach` of `w` for which the edges line up best, and the step searched.
fn best_width(some: &[usize], w: f64, reach: f64) -> (f64, f64) {
    let span = (some[some.len() - 1] - some[0]).max(1);
    let step = w * w / (4 * span) as f64;
    let (mut best, mut best_w) = (-1.0, w);
    #[expect(
        clippy::cast_possible_truncation,
        reason = "reach / step is a positive count of steps, far inside i64; `as` drops the fraction"
    )]
    let steps = (reach / step) as i64 + 1;
    for n in -steps..=steps {
        let cand = w + n as f64 * step;
        if cand > 0.0 {
            let score = lined_up(some, cand);
            if score > best {
                (best, best_w) = (score, cand);
            }
        }
    }
    (best_w, step)
}

/// The origins and square widths (two candidates) that best fit the edges between squares
/// along a line. Fewer than eight edges give nothing. strip1.py's `_fit` explains the method.
fn fit(edges: &[usize], m: &Match) -> Vec<(f64, f64)> {
    if edges.len() < 8 {
        return vec![];
    }
    let w = (m[7].0 - m[1].0) as f64 / 6.0;
    let mut kept = edges[..edges.len().min(40)].to_vec();
    let (mut w, mut step) = best_width(&kept, w, 0.2 * w);
    let (mut at, mut refit) = (40, 160);
    while at < edges.len() {
        let run = &edges[at..edges.len().min(at + 40)];
        if (run[0] - kept[kept.len() - 1]) as f64 > 40.0 * w {
            break;
        }
        if lined_up(run, w) < 0.4 {
            // The row ended, or the width is not fine enough yet for a run this far out.
            let mut both = kept.clone();
            both.extend(run);
            let (sharper, sharper_step) = best_width(&both, w, 6.0 * step);
            if lined_up(run, sharper) < 0.4 {
                break;
            }
            (w, step) = (sharper, sharper_step);
        }
        kept.extend(run);
        at += 40;
        if kept.len() >= refit {
            (w, step) = best_width(&kept, w, 6.0 * step);
            refit *= 4;
        }
    }
    let (w, _) = best_width(&kept, w, 6.0 * step);
    // A width w and the width w / (w - 1) line the edges up equally well: both are returned.
    let other = if w > 1.0 { w / (w - 1.0) } else { w };
    [w, other]
        .iter()
        .map(|&width| {
            let turn = 2.0 * PI / width;
            let (re, im) = turns(&kept, width);
            let phase = im.atan2(re) / turn;
            let near = m[1].0 as f64 - width;
            (phase + round((near - phase) / width) * width, width)
        })
        .collect()
}

/// How far apart a palette's nearest two colours are: the largest channel difference.
pub fn apart(palette: &[[u8; 3]]) -> Option<i32> {
    let gap = |a: &[u8; 3], b: &[u8; 3]| {
        (0..3)
            .map(|k| (i32::from(a[k]) - i32::from(b[k])).abs())
            .max()
            .unwrap_or(0)
    };
    (0..palette.len())
        .flat_map(|i| (i + 1..palette.len()).map(move |j| (i, j)))
        .map(|(i, j)| gap(&palette[i], &palette[j]))
        .min()
}

/// How many colours `LastPalette` keeps matched to the palette.
const NEAREST_KEPT: usize = 4096;

/// The last palette read, how far apart its colours are, and the colours already matched to
/// it: a row keeps its palette from frame to frame, so neither is worked out again (#193).
/// Only the last palette is kept, and at most NEAREST_KEPT matches of it, so a moving palette
/// or noisy squares cost no more memory than that. As `_last_palette` in strip1.py: it only
/// saves work, the results are the same without it.
#[derive(Default)]
struct LastPalette {
    colours: Vec<[u8; 3]>,
    apart: Option<i32>,
    nearest: std::collections::HashMap<[u8; 3], u8>,
}

thread_local! {
    static LAST_PALETTE: std::cell::RefCell<LastPalette> = std::cell::RefCell::default();
}

impl LastPalette {
    /// Takes a palette as read; returns how far apart its nearest two colours are.
    fn take(&mut self, palette: &[[u8; 3]]) -> Option<i32> {
        if self.colours != palette {
            *self = LastPalette {
                colours: palette.to_vec(),
                apart: apart(palette),
                nearest: Default::default(),
            };
        }
        self.apart
    }

    /// The palette index nearest to a colour: the first of the nearest, as Python's min().
    fn nearest(&mut self, c: [u8; 3]) -> u8 {
        if let Some(&n) = self.nearest.get(&c) {
            return n;
        }
        if self.nearest.len() >= NEAREST_KEPT {
            self.nearest.clear();
        }
        let dist = |p: &[u8; 3]| {
            (0..3)
                .map(|k| (i32::from(c[k]) - i32::from(p[k])).pow(2))
                .sum::<i32>()
        };
        // the index's low byte, as the cast gave before: a palette as read has 64 colours
        let n = (0..self.colours.len())
            .min_by_key(|&n| dist(&self.colours[n]))
            .unwrap_or(0)
            .to_le_bytes()[0];
        self.nearest.insert(c, n);
        n
    }
}

/// The last ramp read and, for each channel, the level that each value 0 to 255 is named:
/// built again only when the ramp as read changes (docs/specs/232.md, part C, the reader, step 3).
#[derive(Default)]
struct LastRamp {
    colours: Vec<[u8; 3]>,
    levels: u16,
    /// Red, green, blue.
    tables: Vec<[u8; 256]>,
}

thread_local! {
    static LAST_RAMP: std::cell::RefCell<LastRamp> = std::cell::RefCell::default();
}

impl LastRamp {
    /// Takes a ramp that rises.
    fn take(&mut self, ramp: &Ramp) {
        if self.colours == ramp.colours {
            return;
        }
        let l = ramp.levels();
        let v = |c, k| level(&ramp.colours, c, k);
        // the nearest level; of two equally near, the lower (the first found)
        self.tables = (0..3)
            .map(|c| {
                // x runs 0 to 255, so its low byte is the whole value
                std::array::from_fn(|x| {
                    let far = |k| (i32::from(x.to_le_bytes()[0]) - v(c, k)).abs();
                    // the level's low byte, as the cast gave before: a ramp as read has 4 or 8
                    (1..l)
                        .fold(0usize, |best, k| if far(k) < far(best) { k } else { best })
                        .to_le_bytes()[0]
                })
            })
            .collect();
        self.colours = ramp.colours.clone();
        // L's low two bytes, as the cast gave before: a ramp as read has 4 or 8 levels
        let [lo, hi, ..] = l.to_le_bytes();
        self.levels = u16::from_le_bytes([lo, hi]);
    }

    /// The code of a colour: `(red × L + green) × L + blue`, each channel named alone.
    fn name(&self, c: [u8; 3]) -> u16 {
        let [r, g, b] = [0, 1, 2].map(|k| u16::from(self.tables[k][c[k] as usize]));
        (r * self.levels + g) * self.levels + b
    }
}

/// A level triple's per cent, 0 to 100, or None when its last digit is not 2 or 6.
#[expect(
    clippy::cast_possible_truncation,
    reason = "round() gives a whole number; 100 × level / 127 is far inside i64"
)]
fn per_cent([a, b, c]: [u8; 3]) -> Option<i64> {
    matches!(c, 2 | 6).then(|| {
        let level = i64::from(a) * 16 + i64::from(b) * 2 + i64::from(c == 6);
        round(100.0 * level as f64 / 127.0) as i64
    })
}

/// The digits of the six session squares as one number, most significant first.
fn octal(digits: &[u8]) -> u32 {
    digits.iter().fold(0, |n, &d| n << 3 | u32::from(d))
}

fn row_at(bmp: &Bitmap, x0: f64, top: i64, w: f64) -> Option<Row> {
    let mid = top as f64 + w / 2.0;
    let digit = |i: usize| bmp.digit(x0 + (i as f64 + 0.5) * w, mid);
    let mut head: Vec<u8> = (0..PALETTE_AT).map(digit).collect::<Option<_>>()?;
    if head[..8] != FINDER || !matches!(head[DEPTH_AT], 1..=7) {
        return None;
    }
    // Format 2 has the digits 6 and 3 in the depth square (docs/specs/213.md, section 4),
    // format 3 the digits 5, 7 and 1 and then its layout square (docs/specs/232.md, section 6).
    let format = match head[DEPTH_AT] {
        3 | 6 => 2,
        1 | 5 | 7 => 3,
        _ => 1,
    };
    if w < MIN_SQUARE - 0.005 && format == 1 {
        return None;
    }
    // format 3: the layout square is the lanes less one, 1 to 4 lanes; a reader refuses another
    let shift = usize::from(format == 3);
    let lanes = if format == 3 {
        head[DEPTH_AT + 1] as usize + 1
    } else {
        1
    };
    if lanes > 4 {
        return None;
    }
    // format 3's layout square moves the session one square on: one more square to read
    if format == 3 {
        head.push(digit(PALETTE_AT)?);
    }
    // the digit 1: the levels square, the digit L - 1 (3 or 7); a reader refuses another
    let depth = match head[DEPTH_AT] {
        1 => match digit(PALETTE_AT + 1)? {
            3 => 4,
            7 => 8,
            _ => return None,
        },
        4..=6 => 4,
        _ => 2,
    };
    let session = octal(&head[SESSION_AT + shift..PALETTE_AT + shift]);
    let levels = std::array::from_fn(|v| per_cent([0, 1, 2].map(|k| head[LEVELS_AT + 3 * v + k])));
    if session == 0 {
        return None;
    }
    let mut out = Row {
        session: Some(session),
        depth: Some(depth),
        levels,
        format,
        more: vec![],
        frame: None,
        why: None,
        apart: None,
        square: w,
        r#box: None,
        grid: Some((x0, top, w)),
        raw: None,
        palette: None,
        ramp: None,
        // lanes is 1 to 4 here (refused above when over 4): this `?` never returns
        lanes: u8::try_from(lanes).ok()?,
    };
    let ramp = head[DEPTH_AT] == 1;
    let bits = out.bits()? as usize;
    let mut first = match (ramp, depth) {
        // the levels square, then 3 × (L − 1) + 1 ramp squares
        (true, _) => PALETTE_AT + shift + 1 + 3 * (depth as usize - 1) + 1,
        (false, 4) => PALETTE_AT + shift + 64,
        _ => PALETTE_AT + shift,
    };
    if ramp {
        // No ramp, no frame: not a row. A ramp that does not rise: no frame.
        let at = PALETTE_AT + shift + 1;
        let colours: Vec<_> = (at..first)
            .map(|i| bmp.rgb(x0 + (i as f64 + 0.5) * w, mid))
            .collect::<Option<_>>()?;
        let read = Ramp::of(colours);
        let rises = read.gap > 0;
        if rises {
            LAST_RAMP.with_borrow_mut(|last| last.take(&read));
        }
        out.ramp = Some(read);
        if !rises {
            out.why = Some("ramp".into());
            return Some(out);
        }
    }
    let palette = if depth == 4 && !ramp {
        // No palette, no frame: not a row.
        let p: Vec<_> = (0..64)
            .map(|i| bmp.rgb(x0 + ((PALETTE_AT + shift + i) as f64 + 0.5) * w, mid))
            .collect::<Option<_>>()?;
        out.apart = LAST_PALETTE.with_borrow_mut(|last| last.take(&p));
        out.palette = Some(p);
        true
    } else {
        false
    };
    if format >= 2 {
        // `more`, two two-level digits, then that many level triples
        let more = digit(first)? as usize * 8 + digit(first + 1)? as usize;
        out.more = (0..more)
            .map(|v| {
                let at = first + 2 + 3 * v;
                Some(per_cent([digit(at)?, digit(at + 1)?, digit(at + 2)?]))
            })
            .collect::<Option<_>>()?;
        first += 2 + 3 * more;
    }
    // The frame's length and its reading by format; the longest head before the chunk.
    type Length = fn(&[u8]) -> (usize, bool);
    let (length, head_max): (Length, usize) = match format {
        2 => (crate::strip2::frame_length, 9 + 255 + 6),
        // the head, the longest fixed part the wire allows, its check, the chunk's head: the
        // image's width is the real limit
        3 => (hellolink_format::three::length, 8 + 65535 + 2 + 6),
        _ => (frame_length, 7 + 255 + 6),
    };
    // Lanes (docs/specs/232.md, part C): the frame's squares run along lane 1 to the image's right
    // edge, then along each line under it, from under the frame's first square. A lane holds
    // `per` squares; one lane runs on until the image ends.
    #[expect(
        clippy::cast_possible_truncation,
        clippy::cast_sign_loss,
        reason = "the squares from x0 to the image's right edge; a negative or NaN count saturates to 0"
    )]
    let per = if lanes > 1 {
        (((bmp.width as f64 - x0) / w).round() as usize).saturating_sub(first)
    } else {
        usize::MAX
    };
    let square = |i: usize| -> Option<u16> {
        let lane = i.checked_div(per)?;
        if lane >= lanes {
            return None;
        }
        let (x, y) = (
            x0 + ((first + i % per) as f64 + 0.5) * w,
            mid + lane as f64 * w,
        );
        if !palette && !ramp {
            return bmp.digit(x, y).map(u16::from);
        }
        let c = bmp.rgb(x, y)?;
        Some(if ramp {
            LAST_RAMP.with_borrow(|last| last.name(c))
        } else {
            LAST_PALETTE.with_borrow_mut(|last| u16::from(last.nearest(c)))
        })
    };
    let mut have: Vec<u16> = Vec::new();
    let mut need = 7;
    let fail = |out: &mut Row, why: &str, have: &[u16]| {
        out.why = Some(why.into());
        out.raw = Some(wide_to_bytes(have, bits, have.len() * bits / 8));
    };
    // Format 3: a row that runs off the image is read as far as it goes. Its fixed part and its
    // check may be whole; then only the chunk is dropped (docs/specs/232.md, section 6).
    let mut cut = false;
    'read: {
        loop {
            while have.len() < squares_for(need, bits) {
                match square(have.len()) {
                    Some(s) => have.push(s),
                    None if format == 3 => {
                        cut = true;
                        break 'read;
                    }
                    None => {
                        fail(&mut out, "the row runs off the image", &have);
                        return Some(out);
                    }
                }
            }
            let enough;
            (need, enough) = length(&wide_to_bytes(&have, bits, need));
            if enough {
                break;
            }
            if need > head_max {
                fail(&mut out, "frame check failed", &have);
                return Some(out);
            }
        }
        if need > head_max + MAX_CHUNK + 2 {
            fail(&mut out, "frame check failed", &have);
            return Some(out);
        }
        while have.len() < squares_for(need, bits) {
            match square(have.len()) {
                Some(s) => have.push(s),
                None if format == 3 => {
                    cut = true;
                    break 'read;
                }
                None => {
                    fail(&mut out, "the row runs off the image", &have);
                    return Some(out);
                }
            }
        }
    }
    if cut {
        need = have.len() * bits / 8;
    }
    let raw = wide_to_bytes(&have, bits, need);
    out.raw = Some(raw.clone());
    let read = match format {
        2 => crate::strip2::unpack_frame,
        3 => crate::strip2::unpack_three,
        _ => unpack_frame,
    };
    let frame = match read(&raw) {
        Ok(f) => f,
        Err(_) if cut => {
            out.why = Some("the row runs off the image".into());
            return Some(out);
        }
        Err(e) => {
            out.why = Some(e);
            return Some(out);
        }
    };
    if u32::from(frame.session) != session {
        out.why = Some("the frame's session is not the row's".into());
        return Some(out);
    }
    out.frame = Some(frame);
    let (across, down) = (have.len().min(per), have.len().div_ceil(per).max(1));
    #[expect(
        clippy::cast_possible_truncation,
        reason = "round() gives whole pixel positions in a bitmap, far inside i64"
    )]
    let bounds = (
        round(x0) as i64,
        top,
        round(x0 + (first + across) as f64 * w) as i64 + 1,
        round(top as f64 + down as f64 * w) as i64 + 1,
    );
    out.r#box = Some(bounds);
    Some(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_palette_cache_keeps_at_most_4096_colours_and_changes_no_result() {
        let palette: Vec<[u8; 3]> = (0..64u8)
            .map(|i| [85 * (i / 16), 85 * (i / 4 % 4), 85 * (i % 4)])
            .collect();
        let mut last = LastPalette::default();
        assert_eq!(last.take(&palette), Some(85));
        let mut fresh = LastPalette::default();
        for n in 0..5000u32 {
            // each value modulo 256: its low byte
            let c = [
                n.to_le_bytes()[0],
                (n / 256 * 13).to_le_bytes()[0],
                (n * 7).to_le_bytes()[0],
            ];
            let want = last.nearest(c);
            fresh.take(&palette);
            assert_eq!(fresh.nearest(c), want);
            fresh.nearest.clear();
            assert!(last.nearest.len() <= NEAREST_KEPT);
        }
        // 5000 colours went in: the matches were dropped once, at 4096, and kept again after.
        assert_eq!(last.nearest.len(), 5000 - NEAREST_KEPT);
        let darker: Vec<[u8; 3]> = palette
            .iter()
            .map(|c| c.map(|v| v.saturating_sub(6)))
            .collect();
        assert_eq!(last.take(&darker), Some(79));
        assert!(
            last.nearest.is_empty(),
            "a new palette drops the matches of the old one"
        );
    }
}
