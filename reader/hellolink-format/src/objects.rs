//! Format 3's objects in binary (object format 2; docs/specs/232.md, part E): each object's
//! shape, and its bytes back as the JSON that format 2 sends for it. An object with no shape here
//! is still sent as JSON in format 3.
//!
//! The addon (HelloLink/Strip.lua) writes the same bytes by hand; `tests/vectors/objects3.json`
//! holds bytes written from the shapes below that both sides are held to.

use crate::Shape::{self, Bool, Int, List, Opt, Packed, Record, Ref, Tenths, Text, Tuple, Who};
use crate::decode;

/// The object format byte of a binary object.
pub const FORMAT: u8 = 2;
/// The object format byte of a binary object deflated (one that passes what a version may send).
pub const DEFLATED: u8 = 3;
/// The object format bytes of shape revision 2, plain and deflated: object 24 (HelloLink 2.8.0: g and the
/// pet's threat at the end of each unit) and object 26 (#489: each aura's points, the pet's list).
/// Formats 2 and 3 keep revision 1 for every object.
pub const FORMAT_REV2: u8 = 4;
pub const DEFLATED_REV2: u8 = 5;
/// The object format bytes of object 24 in shape revision 3 (#401: each nameplate's six range answers,
/// and the record's `range`), plain and deflated.
pub const FORMAT_REV3: u8 = 6;
pub const DEFLATED_REV3: u8 = 7;

/// The id of object 30, the fight records (#449, docs/STRIP.md section 6): JSON text (object format 0 or 1), up to
/// `FIGHTS_MAX_CHUNKS` chunks.
pub const FIGHTS: u8 = 30;
/// The most chunks of one version of object 30 (every other object keeps `three::MAX_CHUNKS`).
pub const FIGHTS_MAX_CHUNKS: u8 = 64;

/// The unit tokens of object 24, in the order the addon reads them (Strip.lua, `UNITS`).
pub fn unit_tokens() -> Vec<String> {
    let mut t = vec!["focus".to_string(), "mouseover".to_string()];
    t.extend((1..=4).map(|i| format!("party{i}")));
    t.extend((1..=4).map(|i| format!("partypet{i}")));
    t.extend((1..=40).map(|i| format!("raid{i}")));
    t.extend((1..=5).map(|i| format!("boss{i}")));
    t
}

fn opt(s: Shape) -> Shape {
    Opt(Box::new(s))
}

/// The shape of object `oid` in revision `rev` (1: object formats 2 and 3; 2: formats 4 and 5, objects
/// 24 and 26; 3: formats 6 and 7, object 24 only), or None when it has none.
pub fn shape_rev(oid: u8, rev: u8) -> Option<Shape> {
    match rev {
        1 => shape(oid),
        2 | 3 if oid == 24 => Some(units(rev)),
        2 if oid == 26 => Some(auras(2)),
        _ => None,
    }
}

/// Object 26, `auras`: {"player": [aura, ...], "target": [...]}; an aura is [spell, stacks, duration,
/// expires, source], source a unit token or null. Revision 2 (#489, docs/specs/489.md section 6) adds
/// each aura's `points` (a list of tenths, or null) and a third list, "pet", there only with a pet.
fn auras(rev: u8) -> Shape {
    let mut aura = vec![Ref('S'), Int, Tenths, Tenths, opt(Text)];
    let mut lists = vec!["player", "target"];
    if rev >= 2 {
        aura.push(opt(List(Box::new(Tenths))));
        lists.push("pet");
    }
    let aura = Tuple(aura);
    Record(
        lists
            .into_iter()
            .map(|name| (name.into(), List(Box::new(aura.clone()))))
            .collect(),
    )
}

/// Object 24, `units`: each unit that exists by its token, then "nameplates" (and in revision 3 "range"); a unit is [who, level,
/// class, classification, flags, target, threat, mark, cast], and in revision 2 also [g, the pet's
/// threat] (docs/specs/213.md, section 7; docs/STRIP.md).
fn units(rev: u8) -> Shape {
    let mut unit = vec![
        Who,
        Int,
        opt(Text),
        opt(Text),
        opt(Int),
        opt(Text),
        opt(Int),
        opt(Int),
        opt(Who),
    ];
    if rev >= 2 {
        unit.extend([opt(Int), opt(Int)]);
    }
    let mut plate = unit.clone();
    if rev >= 3 {
        // a nameplate's six range answers (docs/specs/401.md, section 3)
        plate.push(Packed(vec![opt(Bool); 6]));
    }
    let unit = Tuple(unit);
    let mut fields: Vec<(String, Shape)> = unit_tokens()
        .into_iter()
        .map(|t| (t, unit.clone()))
        .collect();
    fields.push(("nameplates".into(), List(Box::new(Tuple(plate)))));
    if rev >= 3 {
        // [autoMin, autoMax, plateMax, seq, clock, me [map, x, y]]
        fields.push((
            "range".into(),
            Tuple(vec![
                opt(Tenths),
                opt(Tenths),
                opt(Tenths),
                Int,
                Int,
                opt(Tuple(vec![Int, Int, Int])),
            ]),
        ));
    }
    Record(fields)
}

/// The shape of object `oid` in binary (revision 1), or None when it goes as JSON.
pub fn shape(oid: u8) -> Option<Shape> {
    match oid {
        // bags: {free, items [[id, count], ...]}
        4 => Some(Record(vec![
            ("free".into(), Int),
            ("items".into(), List(Box::new(Tuple(vec![Int, Int])))),
        ])),
        // gear: {slots: {"0": {item, count}, "1" to "19": {item, enchant, suffix, dur [current, max]}}}
        14 => {
            let worn = Record(vec![
                ("item".into(), Int),
                ("enchant".into(), opt(Int)),
                ("suffix".into(), opt(Int)),
                ("dur".into(), opt(Tuple(vec![Int, Int]))),
            ]);
            let mut slots = vec![(
                "0".to_string(),
                Record(vec![("item".into(), Int), ("count".into(), Int)]),
            )];
            slots.extend((1..=19).map(|i| (i.to_string(), worn.clone())));
            Some(Record(vec![("slots".into(), Record(slots))]))
        }
        // baseline: null, or {fight, rev, counted} for a fight not counted, or with id, level, name and the
        // four triples [this, usual, earlier fights] (died: [yes or no, how many died, earlier fights])
        12 => {
            let amounts = Tuple(vec![opt(Int), opt(Int), Int]);
            Some(opt(Record(vec![
                ("fight".into(), Text),
                ("rev".into(), Int),
                ("counted".into(), Bool),
                ("id".into(), Int),
                ("level".into(), Int),
                ("name".into(), opt(Text)),
                ("dur".into(), amounts.clone()),
                ("dps".into(), amounts.clone()),
                ("taken".into(), amounts),
                ("died".into(), Tuple(vec![opt(Bool), opt(Int), Int])),
            ])))
        }
        // place: {map, zone, sub, instance, instanceType, instanceMap, instanceName}; the instance's four can
        // be null (docs/STRIP.md, object 3)
        3 => Some(Record(vec![
            ("map".into(), Int),
            ("zone".into(), Text),
            ("sub".into(), Text),
            ("instance".into(), opt(Bool)),
            ("instanceType".into(), opt(Text)),
            ("instanceMap".into(), opt(Int)),
            ("instanceName".into(), opt(Text)),
        ])),
        // rest: {rested}
        8 => Some(Record(vec![("rested".into(), Int)])),
        // assist: null, or {on, lang, seq, re, ask {n, topic, t}, left, taken, refused, shown}; seq, re, ask,
        // left and shown can be null (docs/STRIP.md, object 13)
        13 => Some(opt(Record(vec![
            ("on".into(), Bool),
            ("lang".into(), Text),
            ("seq".into(), opt(Int)),
            ("re".into(), opt(Int)),
            (
                "ask".into(),
                opt(Record(vec![
                    ("n".into(), Int),
                    ("topic".into(), Text),
                    ("t".into(), Int),
                ])),
            ),
            ("left".into(), opt(Int)),
            ("taken".into(), Int),
            ("refused".into(), Int),
            ("shown".into(), opt(Text)),
        ]))),
        // target: null, or {name, type, class, level, id, reaction}; type, id and reaction can be null
        2 => Some(opt(Record(vec![
            ("name".into(), Text),
            ("type".into(), opt(Text)),
            ("class".into(), Text),
            ("level".into(), Int),
            ("id".into(), opt(Int)),
            ("reaction".into(), opt(Int)),
        ]))),
        // route: null, or {source, owner, goal {map, x, y, title}, seconds, index, guided, legCount,
        // legs [{mode, seconds, text}]}; every field there, a null one as an Opt (docs/STRIP.md)
        9 => {
            let leg = Record(vec![
                ("mode".into(), opt(Text)),
                ("seconds".into(), opt(Int)),
                ("text".into(), opt(Text)),
            ]);
            Some(opt(Record(vec![
                ("source".into(), Text),
                ("owner".into(), opt(Text)),
                (
                    "goal".into(),
                    Record(vec![
                        ("map".into(), Int),
                        ("x".into(), Int),
                        ("y".into(), Int),
                        ("title".into(), opt(Text)),
                    ]),
                ),
                ("seconds".into(), opt(Int)),
                ("index".into(), opt(Int)),
                ("guided".into(), Bool),
                ("legCount".into(), opt(Int)),
                ("legs".into(), List(Box::new(leg))),
            ])))
        }
        24 => Some(units(1)),
        // auras: {"player": [aura, ...], "target": [...]}; an aura is
        // [spell, stacks, duration, expires, source], source a unit token or null
        26 => Some(auras(1)),
        // cooldowns: {"slots": [[slot, what, active, onGCD, start, duration], ...]}; each slot packed:
        // one byte of bits (slot zero, what present, active, onGCD, start present and zero, duration
        // present and zero), then the slot, what, start and duration that are there and not zero
        27 => Some(Record(vec![(
            "slots".into(),
            List(Box::new(Packed(vec![
                Int,
                opt(Who),
                Bool,
                Bool,
                opt(Tenths),
                opt(Tenths),
            ]))),
        )])),
        _ => None,
    }
}

/// The JSON text of object `oid` in shape revision `rev` from its binary bytes (no format byte, no check).
pub fn to_json(oid: u8, rev: u8, payload: &[u8]) -> Result<String, String> {
    let s = shape_rev(oid, rev)
        .ok_or_else(|| format!("object {oid} has no binary form of revision {rev}"))?;
    Ok(decode(&s, payload)?.to_string())
}
