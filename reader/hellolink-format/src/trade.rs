//! The trade strip's frame (docs/specs/414-strip.md, section 8): HelloTrade's header, messages,
//! scan chunks and (formats 2 to 4) the owned list's chunks, after the strip's squares; format 3's
//! header has the gossip byte too, and format 4's the panels byte after it. The shared vectors are
//! tests/vectors/trade/ (format 2: tests/vectors/trade/format2/; format 3:
//! tests/vectors/trade/format3/; format 4: tests/vectors/trade/format4/).

use crate::three::check;

/// The strip's finder, as digits (docs/STRIP.md, section 1).
pub const FINDER: [u32; 8] = [4, 2, 1, 7, 0, 6, 3, 5];
/// The chunk index that means "no chunk in this frame".
pub const NO_CHUNK: u16 = 65535;
/// The header's length with the message count (31 bytes, then the count).
pub const HEADER: usize = 32;

/// The fixed header.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Header {
    pub format: u8,
    pub session: u16,
    pub seq: u16,
    pub side: u8,
    pub lines: u8,
    pub per_line: u16,
    pub flags: u8,
    pub money: u64,
    pub bag_slots: u8,
    pub last_seq: u16,
    pub last_result: u8,
    pub request: u8,
    pub request_age: u8,
    pub mail_seq: u16,
    pub scan_id: u32,
    pub cut: u8,
    pub chunks: u16,
    /// Format 2 and 3: the active owned-list snapshot and its chunk count; 0 and 0 in format 1.
    pub list_id: u32,
    pub list_chunks: u16,
    /// Format 3, "The gossip byte": 0 no gossip window; 1 + n a gossip window open with n options
    /// listed (n at most 254). 0 in formats 1 and 2, which have no such byte.
    pub gossip: u8,
    /// Format 4, "The panels byte": bit 1 (value 1) the client's game menu shown; the other bits
    /// are reserved, and a reader ignores them. 0 in formats 1 to 3, which have no such byte.
    pub panels: u8,
}

/// A message: its number, its kind and its body's varints.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Message {
    pub number: u16,
    pub kind: u8,
    pub values: Vec<u64>,
}

/// The frame's chunk.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Chunk {
    /// Index 65535: no chunk in this frame.
    None,
    /// A chunk whose own check holds: stream 0 the scan, 1 the owned list (format 1: always 0).
    Good {
        stream: u8,
        index: u16,
        bytes: Vec<u8>,
    },
    /// A chunk dropped, the frame kept: its own check is wrong, its stream is not known (2 to 255),
    /// or (stream 1) it does not fit its header's list (section 8, "What a reader does with a
    /// chunk"). It comes round again.
    Bad { stream: u8, index: u16 },
}

/// One frame whose check holds.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Frame {
    pub header: Header,
    pub messages: Vec<Message>,
    pub chunk: Chunk,
}

/// An item of the scan.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Item {
    pub id: u64,
    pub units: u64,
    pub lowest: u64,
    pub at_lowest: u64,
    /// The further levels: (price, units), price rising.
    pub levels: Vec<(u64, u64)>,
    pub vendor: u64,
    /// 0 not a commodity, 1 a commodity, 2 not known.
    pub commodity: u8,
}

/// The names of a message kind's body values, in order (section 8, "Messages").
pub fn body_names(kind: u8) -> Option<&'static [&'static str]> {
    Some(match kind {
        1 => &["seq", "result", "units", "total"],
        2 => &["seq", "item id", "quantity", "unit price", "total"],
        3 => &["seq", "item id", "auction id", "quantity", "buyout"],
        4 => &["seq", "auction id", "result"],
        5 => &["seq", "sender kind", "item id", "count", "money"],
        6 => &["seq", "item id", "count", "money"],
        7 => &["seq", "item id", "count", "why"],
        8 => &[
            "seq",
            "item id",
            "quantity",
            "unit price",
            "duration",
            "deposit",
            "bag count",
        ],
        9 => &[
            "seq",
            "item id",
            "quantity",
            "unit price",
            "duration",
            "result",
            "auction id",
            "bag count at the call",
            "bag count at the end",
            "purse fall",
            "sends",
            "own calls",
        ],
        10 => &[
            "seq",
            "auction id",
            "result",
            "cancel cost",
            "purse fall",
            "sends",
            "own calls",
        ],
        11 => &["seq", "verb", "id", "why", "error"],
        12 => &["seq", "auction id"],
        _ => return None,
    })
}

/// Reads big-endian numbers off the front of a slice.
struct Bytes<'a> {
    data: &'a [u8],
    at: usize,
}

impl<'a> Bytes<'a> {
    fn take(&mut self, n: usize, what: &str) -> Result<&'a [u8], String> {
        let end = self.at + n;
        if end > self.data.len() {
            return Err(format!("the frame ends in its {what}"));
        }
        let out = &self.data[self.at..end];
        self.at = end;
        Ok(out)
    }

    fn uint(&mut self, n: usize, what: &str) -> Result<u64, String> {
        Ok(self
            .take(n, what)?
            .iter()
            .fold(0u64, |v, &b| v << 8 | u64::from(b)))
    }

    /// The next N bytes, as an array for `from_be_bytes`.
    fn array<const N: usize>(&mut self, what: &str) -> Result<[u8; N], String> {
        let mut out = [0; N];
        out.copy_from_slice(self.take(N, what)?);
        Ok(out)
    }

    fn u8(&mut self, what: &str) -> Result<u8, String> {
        Ok(u8::from_be_bytes(self.array(what)?))
    }

    fn u16(&mut self, what: &str) -> Result<u16, String> {
        Ok(u16::from_be_bytes(self.array(what)?))
    }

    fn u32(&mut self, what: &str) -> Result<u32, String> {
        Ok(u32::from_be_bytes(self.array(what)?))
    }
}

/// The varints of a body or a chunk: 7 bits a byte, low group first, the top bit on every byte but
/// the last. An error for one cut short or above 64 bits.
pub fn varints(bytes: &[u8]) -> Result<Vec<u64>, String> {
    let (mut out, mut value, mut shift) = (Vec::new(), 0u64, 0u32);
    for &b in bytes {
        if shift > 63 || (shift == 63 && b & 0x7E != 0) {
            return Err("a varint above 64 bits".into());
        }
        value |= u64::from(b & 0x7F) << shift;
        if b & 0x80 == 0 {
            out.push(value);
            (value, shift) = (0, 0);
        } else {
            shift += 7;
        }
    }
    if shift != 0 {
        return Err("a varint cut short".into());
    }
    Ok(out)
}

/// The most chunks an owned list may have (section 8, "The owned list").
pub const LIST_CHUNKS: u16 = 64;

/// The frame formats a reader reads: 1, 2 (the owned list), 3 (format 2 and the gossip byte) and
/// 4 (format 3 and the panels byte).
pub const FORMATS: std::ops::RangeInclusive<u8> = 1..=4;

/// A frame's bytes (zeros after it, from black squares, are left alone). An error when the format
/// is not 1 to 4, the frame ends early, or the frame's check is wrong: a reader drops it whole.
pub fn decode(data: &[u8]) -> Result<Frame, String> {
    let mut b = Bytes { data, at: 0 };
    let format = b.u8("format")?;
    if !FORMATS.contains(&format) {
        return Err(format!("format {format}, not 1 to 4"));
    }
    let mut header = Header {
        format,
        session: b.u16("session")?,
        seq: b.u16("seq")?,
        side: b.u8("side")?,
        lines: b.u8("lines")?,
        per_line: b.u16("per line")?,
        flags: b.u8("flags")?,
        money: b.uint(6, "money")?,
        bag_slots: b.u8("bag slots")?,
        last_seq: b.u16("last seq")?,
        last_result: b.u8("last result")?,
        request: b.u8("request")?,
        request_age: b.u8("request age")?,
        mail_seq: b.u16("mail seq")?,
        scan_id: b.u32("scan id")?,
        cut: b.u8("cut")?,
        chunks: b.u16("chunks")?,
        list_id: 0,
        list_chunks: 0,
        gossip: 0,
        panels: 0,
    };
    if format >= 2 {
        header.list_id = b.u32("list id")?;
        header.list_chunks = b.u16("list chunks")?;
    }
    if format >= 3 {
        header.gossip = b.u8("gossip")?;
    }
    if format >= 4 {
        header.panels = b.u8("panels")?;
    }
    if !(1..=4).contains(&header.side) || header.lines == 0 || header.per_line == 0 {
        return Err(format!(
            "side {}, lines {}, per line {}: out of section 8",
            header.side, header.lines, header.per_line
        ));
    }
    let count = b.u8("message count")?;
    let mut messages = Vec::with_capacity(usize::from(count));
    for _ in 0..count {
        let number = b.u16("message number")?;
        let kind = b.u8("message kind")?;
        let length = usize::from(b.u8("message length")?);
        let values = varints(b.take(length, "message body")?)?;
        // A known kind has exactly its values; an unknown kind is kept for a newer encoder, and a
        // reader may pass it on or leave it.
        if let Some(names) = body_names(kind)
            && values.len() != names.len()
        {
            return Err(format!(
                "message {number} of kind {kind} has {} values, not {}",
                values.len(),
                names.len()
            ));
        }
        messages.push(Message {
            number,
            kind,
            values,
        });
    }
    // the chunk's own check covers its stream byte (formats 2 to 4), index, length and bytes
    let chunk_at = b.at;
    let stream = match format {
        1 => 0,
        _ => b.u8("chunk stream")?,
    };
    let index = b.u16("chunk index")?;
    let length = usize::from(b.u16("chunk length")?);
    // index 65535 is "no chunk" for stream 0 only (section 8); another stream's chunk at that
    // index is read and dropped below, the frame kept
    let none = index == NO_CHUNK && stream == 0;
    if none && length != 0 {
        return Err(format!("no chunk, but a length of {length}"));
    }
    if !none && stream == 0 && index >= header.chunks {
        return Err(format!("chunk {index} of {} chunks", header.chunks));
    }
    let (bytes, own) = match none {
        true => (&data[0..0], None),
        false => (b.take(length, "chunk")?, Some(b.take(2, "chunk check")?)),
    };
    let chunk_end = b.at;
    // the frame's check first: a frame with a wrong one is dropped whole, its chunk unread
    let sum = b.take(2, "check")?;
    if check(&data[..chunk_end]) != [sum[0], sum[1]] {
        return Err("the frame's check is wrong".into());
    }
    let chunk = match own {
        None => Chunk::None,
        Some(own) => {
            // stream 1 binds to the same frame's list id and chunk count; a later chunk is never
            // empty
            let fits = match stream {
                0 => true,
                1 => {
                    header.list_id != 0
                        && (1..=LIST_CHUNKS).contains(&header.list_chunks)
                        && index < header.list_chunks
                        && (index == 0 || length > 0)
                }
                _ => false,
            };
            if fits && check(&data[chunk_at..chunk_end - 2]) == [own[0], own[1]] {
                Chunk::Good {
                    stream,
                    index,
                    bytes: bytes.to_vec(),
                }
            } else {
                Chunk::Bad { stream, index }
            }
        }
    };
    Ok(Frame {
        header,
        messages,
        chunk,
    })
}

/// The items of a chunk (section 8, "The scan's chunks"): each id a difference from the one
/// before, from 0 at the chunk's start; each further level's price a difference from the one
/// before it.
pub fn items(bytes: &[u8]) -> Result<Vec<Item>, String> {
    fn next(v: &mut impl Iterator<Item = u64>, what: &str) -> Result<u64, String> {
        v.next()
            .ok_or_else(|| format!("an item cut short at its {what}"))
    }
    let mut v = varints(bytes)?.into_iter();
    let (mut out, mut last) = (Vec::new(), 0u64);
    while let Some(delta) = v.next() {
        let id = last.checked_add(delta).ok_or("an id above 64 bits")?;
        last = id;
        let units = next(&mut v, "units")?;
        let lowest = next(&mut v, "lowest price")?;
        let at_lowest = next(&mut v, "units at the lowest")?;
        let count = next(&mut v, "level count")?;
        if count > 4 {
            return Err(format!("{count} further levels, more than 4"));
        }
        let mut levels = Vec::new();
        let mut price = lowest;
        for _ in 0..count {
            let above = next(&mut v, "level price")?;
            if above == 0 {
                return Err(format!("item {id}: a further level at the price before it"));
            }
            price = price.checked_add(above).ok_or("a price above 64 bits")?;
            levels.push((price, next(&mut v, "level units")?));
        }
        let vendor = next(&mut v, "vendor price")?;
        let commodity = next(&mut v, "commodity flag")?;
        let commodity = u8::try_from(commodity)
            .ok()
            .filter(|&c| c <= 2)
            .ok_or_else(|| format!("commodity flag {commodity}"))?;
        out.push(Item {
            id,
            units,
            lowest,
            at_lowest,
            levels,
            vendor,
            commodity,
        });
    }
    Ok(out)
}

/// The owned list's head (section 8, "The owned list"; 414 section 14.3), in chunk 0 only.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OwnedHead {
    pub seq: u16,
    pub full: bool,
    pub count: u16,
    pub missing: u16,
    pub check_of: u16,
    pub sends: u8,
    pub own_calls: u8,
    pub item: u64,
    pub bag_count: u64,
}

/// One own auction of the owned list.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Auction {
    pub auction_id: u64,
    pub item_id: u64,
    pub quantity: u64,
    pub price: u64,
    /// 0 to 3; 255: the client gave none.
    pub time_left: u8,
    /// 0 active, 1 sold.
    pub status: u8,
}

/// The most auctions an owned list holds.
pub const LIST_AUCTIONS: usize = 1000;

/// One chunk of the owned list: its head when it is chunk 0, and its whole auctions. An error
/// when the head is cut short, the auctions do not end at a whole auction, or a value is out of
/// 414 section 14.3's bounds (ids and quantity to 2^32 - 1, the price to 2^48 - 1, time left 0
/// to 3 or 255, status 0 or 1): the reader then drops the list as a bad one.
pub fn owned(index: u16, bytes: &[u8]) -> Result<(Option<OwnedHead>, Vec<Auction>), String> {
    // Section 8 sizes each varint (5 bytes for a 32-bit value, 7 for the price): with the value
    // bounds below, a minimal encoding holds them. A zero group after a set top bit is not minimal.
    let start = if index == 0 { 11 } else { 0 };
    if bytes
        .get(start..)
        .is_some_and(|v| v.windows(2).any(|w| w[0] & 0x80 != 0 && w[1] == 0))
    {
        return Err("a varint longer than it needs".into());
    }
    if index != 0 {
        return Ok((None, auctions(&varints(bytes)?)?));
    }
    let mut b = Bytes { data: bytes, at: 0 };
    let seq = b.u16("list seq")?;
    let flags = b.u8("list flags")?;
    let count = b.u16("list count")?;
    let missing = b.u16("list missing")?;
    let check_of = b.u16("list check of")?;
    let sends = b.u8("list sends")?;
    let own_calls = b.u8("list own calls")?;
    let rest = varints(&bytes[b.at..])?;
    if rest.len() < 2 {
        return Err("the list's head ends before its item and bag count".into());
    }
    if rest[0] > u64::from(u32::MAX) || rest[1] > u64::from(u32::MAX) {
        return Err("the list's item or bag count above 2^32 - 1".into());
    }
    let head = OwnedHead {
        seq,
        full: flags & 1 == 1,
        count,
        missing,
        check_of,
        sends,
        own_calls,
        item: rest[0],
        bag_count: rest[1],
    };
    Ok((Some(head), auctions(&rest[2..])?))
}

fn auctions(v: &[u64]) -> Result<Vec<Auction>, String> {
    if !v.len().is_multiple_of(6) {
        return Err(format!(
            "{} values after the head: not whole auctions of 6",
            v.len()
        ));
    }
    let id_max = u64::from(u32::MAX);
    v.chunks(6)
        .map(|a| {
            let (id, item, quantity, price, time_left, status) =
                (a[0], a[1], a[2], a[3], a[4], a[5]);
            if id > id_max || item > id_max || quantity > id_max {
                return Err(format!("auction {id}: an id or a quantity above 2^32 - 1"));
            }
            if price >= 1 << 48 {
                return Err(format!("auction {id}: a price above 2^48 - 1"));
            }
            match (u8::try_from(time_left), u8::try_from(status)) {
                (Ok(time_left @ (0..=3 | 255)), Ok(status @ 0..=1)) => Ok(Auction {
                    auction_id: id,
                    item_id: item,
                    quantity,
                    price,
                    time_left,
                    status,
                }),
                _ => Err(format!(
                    "auction {id}: time left {time_left}, status {status}"
                )),
            }
        })
        .collect()
}

/// The area's geometry from the first 9 bytes of a frame alone (format, session, seq, side,
/// lines, per line), before the rest is read: (side, lines, per line), or None when they are not
/// a format 1 to 4 frame's (formats 2 to 4 keep these bytes where format 1 has them). A reader grows its band by it; the frame's check still judges the frame.
pub fn geometry(prefix: &[u8]) -> Option<(u8, u8, u16)> {
    if prefix.len() < 9 || !FORMATS.contains(&prefix[0]) {
        return None;
    }
    let (side, lines, per_line) = (
        prefix[5],
        prefix[6],
        u16::from_be_bytes([prefix[7], prefix[8]]),
    );
    ((1..=4).contains(&side) && lines > 0 && per_line > 0).then_some((side, lines, per_line))
}

/// The first square of a frame's bytes: 31 at 9 bits, 73 at 6 bits; None for any other.
pub fn first_data_square(bits: u32) -> Option<usize> {
    match bits {
        9 => Some(8 + 1 + 22),
        6 => Some(8 + 1 + 64),
        _ => None,
    }
}

/// The square codes of a frame: the finder, the depth square (7 for 9 bits, 5 for 6), the
/// references (the 9-bit ramp's order, or the 64 colours), then the bytes `bits` a square, most
/// significant first, the last square filled with 0.
pub fn squares(bytes: &[u8], bits: u32) -> Result<Vec<u32>, String> {
    let (depth, references): (u32, Vec<u32>) = match bits {
        9 => {
            let mut r = vec![0];
            for step in [64, 8, 1] {
                r.extend((1..8).map(|k| k * step));
            }
            (7, r)
        }
        6 => (5, (0..64).collect()),
        _ => return Err(format!("{bits} bits a square is not offered")),
    };
    let mut out: Vec<u32> = FINDER.to_vec();
    out.push(depth);
    out.extend(references);
    // `acc` holds under `bits` + 8 bits (at most 17): u32 is wide enough
    let (mut acc, mut have) = (0u32, 0u32);
    for &b in bytes {
        acc = acc << 8 | u32::from(b);
        have += 8;
        while have >= bits {
            out.push((acc >> (have - bits)) & ((1 << bits) - 1));
            have -= bits;
            acc &= (1 << have) - 1;
        }
    }
    if have > 0 {
        out.push((acc << (bits - have)) & ((1 << bits) - 1));
    }
    Ok(out)
}
