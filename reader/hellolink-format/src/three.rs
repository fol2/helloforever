//! The frame of strip format 3 (docs/specs/232.md, section 6): its bytes in, its parts out, and
//! back. No screen, no file, no clock. The squares and the row are the reader's.
//!
//! `unpack` asks for no memory: a frame borrows the bytes it was read from (section 4 B).

/// The frame's version byte.
pub const VERSION: u8 = 3;
/// Section ids.
pub const FAST: u8 = 1;
pub const DIRECTORY: u8 = 2;
/// The fast section's length: the mask and the 16 groups of format 2 at full size.
pub const FAST_LEN: usize = 67;
/// The most chunks of one version (as format 2), but for object 30 (`max_chunks`).
pub const MAX_CHUNKS: u8 = 12;

/// The most chunks of one version of object `oid`: 64 for object 30, the fight records (#449), else `MAX_CHUNKS`.
pub fn max_chunks(oid: u8) -> u8 {
    use crate::objects::{FIGHTS, FIGHTS_MAX_CHUNKS};
    if oid == FIGHTS {
        FIGHTS_MAX_CHUNKS
    } else {
        MAX_CHUNKS
    }
}
/// The head before the sections: version, session, dwell, seq, fixedLen.
const HEAD: usize = 8;

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Chunk<'a> {
    pub oid: u8,
    pub version: u16,
    pub index: u8,
    pub count: u8,
    pub data: &'a [u8],
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Frame<'a> {
    pub session: u16,
    pub dwell: u8,
    pub seq: u16,
    /// The sections as sent (id, length, bytes, ...), checked by `unpack`.
    sections: &'a [u8],
    pub chunk: Option<Chunk<'a>>,
}

impl<'a> Frame<'a> {
    /// Each section's id and bytes, in the frame's order.
    pub fn sections(&self) -> impl Iterator<Item = (u8, &'a [u8])> {
        let s = self.sections;
        let mut at = 0;
        std::iter::from_fn(move || {
            let (&id, &n) = (s.get(at)?, s.get(at + 1)?);
            let bytes = s.get(at + 2..at + 2 + n as usize)?;
            at += 2 + n as usize;
            Some((id, bytes))
        })
    }

    /// The bytes of the section `id`, when the frame has it.
    pub fn section(&self, id: u8) -> Option<&'a [u8]> {
        self.sections().find(|(i, _)| *i == id).map(|(_, b)| b)
    }
}

/// docs/STRIP.md, section 3: two sums modulo 255, written s1 then s2.
#[expect(
    clippy::cast_possible_truncation,
    reason = "each sum is taken modulo 255, so it is below 255 and fits a u8"
)]
pub fn check(data: &[u8]) -> [u8; 2] {
    let (mut s1, mut s2) = (0u32, 0u32);
    for &b in data {
        s1 = (s1 + u32::from(b)) % 255;
        s2 = (s2 + s1) % 255;
    }
    [s1 as u8, s2 as u8]
}

/// A frame's bytes, both checks included, or why the parts do not fit the wire format.
pub fn pack(
    session: u16,
    dwell: u8,
    seq: u16,
    sections: &[(u8, &[u8])],
    chunk: Option<&Chunk>,
) -> Result<Vec<u8>, String> {
    let mut out = vec![VERSION];
    out.extend(session.to_be_bytes());
    out.push(dwell);
    out.extend(seq.to_be_bytes());
    let fixed: usize = sections.iter().map(|(_, b)| 2 + b.len()).sum();
    out.extend(
        u16::try_from(fixed)
            .map_err(|_| "the sections pass 65,535 bytes")?
            .to_be_bytes(),
    );
    for (id, b) in sections {
        out.push(*id);
        out.push(u8::try_from(b.len()).map_err(|_| format!("section {id} passes 255 bytes"))?);
        out.extend(*b);
    }
    out.extend(check(&out));
    match chunk {
        None => out.push(0),
        Some(c) => {
            let len = u8::try_from(c.data.len())
                .ok()
                .filter(|n| *n >= 1)
                .ok_or("a chunk holds 1 to 255 bytes")?;
            let at = out.len();
            out.push(c.oid);
            out.extend(c.version.to_be_bytes());
            out.extend([c.index, c.count, len]);
            out.extend(c.data);
            let sum = check(&out[at..]);
            out.extend(sum);
        }
    }
    Ok(out)
}

/// The whole frame's length once enough of it is known, else how many bytes are needed to know
/// more: (length, enough).
pub fn length(prefix: &[u8]) -> (usize, bool) {
    if prefix.len() < HEAD {
        return (HEAD, false);
    }
    let oid_at = HEAD + usize::from(u16::from_be_bytes([prefix[6], prefix[7]])) + 2;
    if prefix.len() <= oid_at {
        return (oid_at + 1, false);
    }
    if prefix[oid_at] == 0 {
        return (oid_at + 1, true);
    }
    let len_at = oid_at + 5;
    if prefix.len() <= len_at {
        return (len_at + 1, false);
    }
    (len_at + 1 + prefix[len_at] as usize + 2, true)
}

/// A frame, and why its chunk was dropped (None when it had none or it was good); or why the
/// whole frame is refused. The fixed part is judged first: a chunk cut short or damaged leaves
/// it good.
pub fn unpack(data: &[u8]) -> Result<(Frame<'_>, Option<&'static str>), String> {
    if data.len() < HEAD {
        return Err("frame cut short".into());
    }
    if data[0] != VERSION {
        return Err(format!("unknown version {}", data[0]));
    }
    let fixed_end = HEAD + usize::from(u16::from_be_bytes([data[6], data[7]]));
    let sum = data
        .get(fixed_end..fixed_end + 2)
        .ok_or("frame cut short")?;
    if check(&data[..fixed_end]) != sum {
        return Err("frame check failed".into());
    }
    let session = u16::from_be_bytes([data[1], data[2]]);
    let dwell = data[3];
    if session == 0 || !(5..=100).contains(&dwell) {
        return Err("bad session or dwell".into());
    }
    let mut frame = Frame {
        session,
        dwell,
        seq: u16::from_be_bytes([data[4], data[5]]),
        sections: &data[HEAD..fixed_end],
        chunk: None,
    };
    // the sections: they fill the fixed part exactly; fast first, the directory second
    let (mut at, mut seen) = (0, 0usize);
    for (k, (id, bytes)) in frame.sections().enumerate() {
        match (k, id) {
            (0, FAST) if bytes.len() == FAST_LEN => {}
            (0, _) => return Err("the first section is not a fast section of 67 bytes".into()),
            (1, DIRECTORY) => {
                directory(bytes).try_for_each(|r| r.map(|_| ()))?;
            }
            (1, _) => return Err("the second section is not the directory".into()),
            (_, FAST | DIRECTORY) => return Err(format!("section {id} twice")),
            _ => {
                if frame.sections().take(k).any(|(i, _)| i == id) {
                    return Err(format!("section {id} twice"));
                }
                if id == RING {
                    walk(bytes, |_, _| {})?;
                }
                if id == TIME && bytes.len() != 2 {
                    return Err("a time section not of 2 bytes".into());
                }
                if id == FOCUS && bytes.len() != 1 {
                    return Err("a focus section not of 1 byte".into());
                }
                if id == GAINS && bytes.len() != 1 {
                    return Err("a gains section not of 1 byte".into());
                }
                if id == GAINS && frame.sections().nth(k - 1).map(|(i, _)| i) != Some(FOCUS) {
                    return Err("a gains section not right after the focus section".into());
                }
                if id == RATE && bytes.len() != 1 {
                    return Err("a rate section not of 1 byte".into());
                }
                if id == SOFT && bytes.len() != 4 {
                    return Err("a soft section not of 4 bytes".into());
                }
                if id == SOFT_NAME && bytes.len() != 2 {
                    return Err("a soft name section not of 2 bytes".into());
                }
                if id == SOFT_NAME && frame.sections().nth(k - 1).map(|(i, _)| i) != Some(SOFT) {
                    return Err("a soft name section not right after the soft section".into());
                }
                if id == SPEED && bytes.len() != 2 {
                    return Err("a speed section not of 2 bytes".into());
                }
                if id == PITCH && bytes.len() != 2 {
                    return Err("a pitch section not of 2 bytes".into());
                }
                if id == BREATH && bytes.len() != 5 {
                    return Err("a breath section not of 5 bytes".into());
                }
                if id == PARTY {
                    // byte 4 (the units) is read only after the length shows that the section has it
                    let Some(&units) = bytes.get(3) else {
                        return Err("a party section of fewer than 4 bytes".into());
                    };
                    if units & 1 == 0 || units & 0xe0 != 0 {
                        return Err(
                            "a party section whose units byte has bit 0 clear or a bit of 5 to 7 set"
                                .into(),
                        );
                    }
                    if bytes.len() != 4 + 3 * party_bits(units).count() {
                        return Err("a party section not of 4 + 3 bytes a unit".into());
                    }
                }
                if id == THREAT && bytes.len() != 13 {
                    return Err("a threat section not of 13 bytes".into());
                }
                if id == THREAT && frame.sections().nth(k - 1).map(|(i, _)| i) != Some(PARTY) {
                    return Err("a threat section not right after the party section".into());
                }
                if id == FIGHT && bytes.len() != 4 {
                    return Err("a fight section not of 4 bytes".into());
                }
                if id == FIGHT && frame.sections().nth(k - 1).map(|(i, _)| i) != Some(THREAT) {
                    return Err("a fight section not right after the threat section".into());
                }
            }
        }
        at += 2 + bytes.len();
        seen = k + 1;
    }
    if at != frame.sections.len() {
        return Err("a section past the fixed part".into());
    }
    if seen < 2 {
        return Err("a frame without its fast section and directory".into());
    }
    let c = &data[fixed_end + 2..];
    match c.first() {
        None => return Ok((frame, Some("chunk cut short"))),
        Some(0) => return Ok((frame, None)),
        Some(_) => {}
    }
    let Some(&size) = c.get(5) else {
        return Ok((frame, Some("chunk cut short")));
    };
    let size = size as usize;
    let Some(sum) = c.get(6 + size..6 + size + 2) else {
        return Ok((frame, Some("chunk cut short")));
    };
    let (index, count) = (c[3], c[4]);
    if check(&c[..6 + size]) != sum {
        return Ok((frame, Some("chunk check failed")));
    }
    if !(size >= 1 && (1..=max_chunks(c[0])).contains(&count) && index < count) {
        return Ok((frame, Some("bad object part")));
    }
    frame.chunk = Some(Chunk {
        oid: c[0],
        version: u16::from_be_bytes([c[1], c[2]]),
        index,
        count,
        data: &c[6..6 + size],
    });
    Ok((frame, None))
}

/// The directory section's records, each object's id and version, in id order; an error for a
/// directory not of 3 bytes a record or not in rising id order (ids 1 to 255).
pub fn directory(bytes: &[u8]) -> impl Iterator<Item = Result<(u8, u16), String>> + '_ {
    let mut last = 0u8;
    let odd = (!bytes.len().is_multiple_of(3))
        .then(|| Err("a directory not of 3 bytes a record".to_string()));
    odd.into_iter()
        .chain(bytes.as_chunks::<3>().0.iter().map(move |r| {
            if r[0] <= last {
                return Err("a directory not in rising id order".to_string());
            }
            last = r[0];
            Ok((r[0], u16::from_be_bytes([r[1], r[2]])))
        }))
}

/// The event ring's section id (docs/specs/232.md, section 6).
pub const RING: u8 = 3;
/// The time section's id (HelloLink 2.8.0): 2 bytes, the client's `GetTime()` in milliseconds modulo
/// 65536 when the frame was packed.
pub const TIME: u8 = 4;

/// The focus section's id (HelloLink 0.23.1.3): 1 byte, 1 when an edit box has the keyboard focus
/// (`GetCurrentKeyBoardFocus()` not nil), else 0. A frame without it: not known (an older addon, or
/// the client could not say).
pub const FOCUS: u8 = 5;

/// The gains section's id (HelloLink 0.23.1.4): 1 byte, how many times an edit box gained the keyboard, counted
/// each update of the game, modulo 256. It comes right after the focus section (`unpack` refuses it anywhere else).
pub const GAINS: u8 = 6;

/// The rate section's id (HelloLink 0.23.1.5): 1 byte, the game's frame rate (`GetFramerate()`, read once a
/// second), floored, at most 255. A frame without it: not known (an older addon, no read yet, or the client could
/// not say).
pub const RATE: u8 = 7;

/// The soft section's id (HelloLink 0.23.1.6): 4 bytes, the client's soft interact target
/// (`UnitGUID("softinteract")`): its kind (1 byte: 0 none, 1 game object, 2 creature, 3 pet, 4 vehicle, 5 player,
/// 255 another) and its entry id (3 bytes, big-endian; 0 for kinds 0, 5 and 255). A frame without it: not known.
pub const SOFT: u8 = 8;

/// The soft section's kind and entry (`unpack` refuses one not of 4 bytes).
pub fn soft(bytes: &[u8]) -> (u8, u32) {
    (
        bytes[0],
        u32::from_be_bytes([0, bytes[1], bytes[2], bytes[3]]),
    )
}

/// The soft name section's id (HelloLink 0.23.1.7): 2 bytes, right after the soft section and only with it: the hash
/// of `UnitName("softinteract")`, as the target's name hash (`check` over the name's UTF-8 bytes, s1 then s2), 0 for
/// no name. A soft section without it: the name not known.
pub const SOFT_NAME: u8 = 9;

/// The soft name section's hash (`unpack` refuses one not of 2 bytes).
pub fn soft_name(bytes: &[u8]) -> u16 {
    u16::from_be_bytes([bytes[0], bytes[1]])
}

/// The speed section's id (HelloLink 0.23.1.9): 2 bytes, `GetUnitSpeed("player")`'s current speed in hundredths of a
/// yard a second, at most 65535. No section: not known (the client keeps it secret in combat).
pub const SPEED: u8 = 10;

/// The speed section's hundredths of a yard a second (`unpack` refuses one not of 2 bytes).
pub fn speed(bytes: &[u8]) -> u16 {
    u16::from_be_bytes([bytes[0], bytes[1]])
}

/// The pitch section's id (HelloLink 0.23.1.9): 2 bytes, `GetUnitPitch("player")` as a 65536th of a turn, modulo
/// 65536, as the facing: 0 level, a pitch down just under 65536. No section: not known.
pub const PITCH: u8 = 11;

/// The pitch section's angle (`unpack` refuses one not of 2 bytes).
pub fn pitch(bytes: &[u8]) -> u16 {
    u16::from_be_bytes([bytes[0], bytes[1]])
}

/// The breath section's id (HelloLink 0.23.1.9): 5 bytes, the BREATH mirror timer: tenths of a second left (2) and at
/// most (2), rounded up, and flags (1): draining 1, paused 2. All zeros when no breath timer runs. No section: not
/// known.
pub const BREATH: u8 = 12;

/// The breath section's left, max and flags (`unpack` refuses one not of 5 bytes).
pub fn breath(bytes: &[u8]) -> (u16, u16, u8) {
    (
        u16::from_be_bytes([bytes[0], bytes[1]]),
        u16::from_be_bytes([bytes[2], bytes[3]]),
        bytes[4],
    )
}

/// The party section's id (HelloLink 0.23.1.10, docs/specs/685.md part A): follow (1), roster (1), keys (1) and the
/// units byte (1: bit 0 `player`, always set, bits 1 to 4 `party1` to `party4`), then flags, known and auras (1 each)
/// for each set bit, in bit order. No section: the party state not known (an older addon, or a frame that trimmed it).
pub const PARTY: u8 = 13;

/// The unit token of each bit of the party section's units byte, bit 0 first.
pub const PARTY_UNITS: [&str; 5] = ["player", "party1", "party2", "party3", "party4"];

/// A unit's record in the party section: its bit of the units byte (an index of `PARTY_UNITS`), flags, the known
/// bits (a flags bit means nothing when its known bit is 0) and auras.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct PartyUnit {
    pub unit: u8,
    pub flags: u8,
    pub known: u8,
    pub auras: u8,
}

/// The party section: follow (0 none, 1 to 4 `party1` to `party4`, 5 a unit not in the party, 255 not known), the
/// roster counter, keys (HelloCast's binding generation, 0 none in force) and the units' records in bit order.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Party {
    pub follow: u8,
    pub roster: u8,
    pub keys: u8,
    pub units: Vec<PartyUnit>,
}

/// The bits 0 to 4 of a units byte that are set, bit 0 first.
fn party_bits(units: u8) -> impl Iterator<Item = u8> {
    (0u8..5).filter(move |b| (units >> b) & 1 == 1)
}

/// The party section's parts (`unpack` refuses one of fewer than 4 bytes, one whose units byte has bit 0 clear or a
/// bit of 5 to 7 set, and one whose length is not 4 + 3 × the set bits).
pub fn party(bytes: &[u8]) -> Party {
    Party {
        follow: bytes[0],
        roster: bytes[1],
        keys: bytes[2],
        units: party_bits(bytes[3])
            .zip(bytes[4..].as_chunks::<3>().0)
            .map(|(unit, r)| PartyUnit {
                unit,
                flags: r[0],
                known: r[1],
                auras: r[2],
            })
            .collect(),
    }
}

/// The threat section's id (HelloLink 0.23.1.13, docs/specs/685.md A6): 13 bytes, built only with the party section.
/// The mob (which unit the player's target's target is: 0 none, 1 to 10 `player`, `pet`, `party1` to `party4`,
/// `partypet1` to `partypet4`, 11 another unit, 255 not known), then a threat state and a per cent on the target for
/// each of `THREAT_UNITS` (each 254 when the client gave nil, 255 when not known).
pub const THREAT: u8 = 14;

/// The units of the threat section's pairs, in order.
pub const THREAT_UNITS: [&str; 6] = ["player", "pet", "party1", "party2", "party3", "party4"];

/// The threat section: the mob, and (state, per cent) for each of `THREAT_UNITS`.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Threat {
    pub mob: u8,
    pub units: [(u8, u8); 6],
}

/// The threat section's parts (`unpack` refuses one not of 13 bytes).
pub fn threat(bytes: &[u8]) -> Threat {
    let mut units = [(0, 0); 6];
    for (u, pair) in units.iter_mut().zip(bytes[1..].as_chunks::<2>().0) {
        *u = (pair[0], pair[1]);
    }
    Threat {
        mob: bytes[0],
        units,
    }
}

/// The fight section's id (HelloLink 0.23.1.17, RA2): 4 bytes, built only with the threat section, right after it.
/// Flags and known (1 the pet dead, `UnitIsDeadOrGhost("pet")`; 2 the target in the client's interact distance 4,
/// `CheckInteractDistance("target", 4)`; a flags bit means nothing when its known bit is 0), then
/// `UnitThreatSituation(unit, "target")` for each of `FIGHT_UNITS` (0 to 3; 254 nil; 255 not known).
pub const FIGHT: u8 = 15;

/// The units of the fight section's states against the target, in order.
pub const FIGHT_UNITS: [&str; 2] = ["player", "pet"];

/// The fight section: flags, the known bits, and the threat state against the target for each of `FIGHT_UNITS`.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Fight {
    pub flags: u8,
    pub known: u8,
    pub against: [u8; 2],
}

/// The fight section's parts (`unpack` refuses one not of 4 bytes).
pub fn fight(bytes: &[u8]) -> Fight {
    Fight {
        flags: bytes[0],
        known: bytes[1],
        against: [bytes[2], bytes[3]],
    }
}

/// The time section's milliseconds (`unpack` refuses one not of 2 bytes).
pub fn time(bytes: &[u8]) -> u16 {
    u16::from_be_bytes([bytes[0], bytes[1]])
}

/// The bytes of each kind's values after its kind byte: 1 loot (item, quantity), 2 UI error,
/// 3 money gained, 4 money lost, 5 XP gained, 6 a new level, 7 death, 8 an action used (slot,
/// type, id; docs/specs/406.md), 9 a quest turned in (id), 10 a loading screen (spell, seconds since it,
/// summons), 11 kills (NPC, by, count), 12 the killer (NPC, its death's clock) (#787).
pub const KINDS: [&[usize]; 12] = [
    &[3, 1],
    &[2],
    &[4],
    &[4],
    &[3],
    &[1],
    &[],
    &[1, 1, 3],
    &[3],
    &[3, 1, 1],
    &[3, 1, 1],
    &[3, 2],
];

/// An event of the ring: its kind and its values.
pub type Happening = (u8, Vec<u32>);

/// The most events a ring keeps.
pub const RING_MAX: usize = 8;

/// Walks the ring section and asks for no memory (section 4 B): its counter, and each event's kind
/// and value bytes given to `each`, oldest first. An error for an empty section, an unknown kind,
/// an event cut short or more than `RING_MAX` events.
fn walk<'a>(bytes: &'a [u8], mut each: impl FnMut(u8, &'a [u8])) -> Result<u8, String> {
    let (&counter, mut rest) = bytes.split_first().ok_or("an empty event ring")?;
    let mut n = 0;
    while let Some((&kind, tail)) = rest.split_first() {
        let sizes = KINDS
            .get(usize::from(kind).wrapping_sub(1))
            .ok_or_else(|| format!("an event of unknown kind {kind}"))?;
        let len: usize = sizes.iter().sum();
        let values = tail.get(..len).ok_or("an event cut short")?;
        n += 1;
        if n > RING_MAX {
            return Err("more than 8 events in the ring".into());
        }
        each(kind, values);
        rest = &tail[len..];
    }
    Ok(counter)
}

/// The ring section: the counter of every event so far, then the kept events, oldest first (the
/// newest is the counter's). The errors of `walk`.
pub fn ring(bytes: &[u8]) -> Result<(u8, Vec<Happening>), String> {
    let mut kept = vec![];
    let counter = walk(bytes, |kind, values| {
        let mut at = 0;
        let v = KINDS[usize::from(kind) - 1]
            .iter()
            .map(|&n| {
                let x = values[at..at + n]
                    .iter()
                    .fold(0u32, |v, &b| v << 8 | u32::from(b));
                at += n;
                x
            })
            .collect();
        kept.push((kind, v));
    })?;
    Ok((counter, kept))
}
