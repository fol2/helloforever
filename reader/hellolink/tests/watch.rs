//! The checks of tests/strip_watch_test.py on the stream's framing, the Watcher and the
//! request to fall back. Each assert's message is the Python check's name, word for word.
//! The checks of the capture processes, the slot writer and HTTP are not here (step 2b).
#![expect(
    clippy::cast_lossless,
    reason = "a test program: each cast widens a test value without loss"
)]

mod common;

use common::*;
use hellolink::bitmap::{Bitmap, frames_from};
use hellolink::strip1::{Chunk, Packing, chunks_of, pack_fast, pack_frame, pack_object, read_row};
use hellolink::watch::{Event, Watcher};
use serde_json::json;
use std::io::Cursor;

fn framed(raw: &[u8], width: u32, height: u32) -> Vec<u8> {
    let mut out = b"HLC1".to_vec();
    out.extend(width.to_le_bytes());
    out.extend(height.to_le_bytes());
    out.extend(raw);
    out
}

fn kinds(events: &[Event]) -> Vec<&str> {
    events.iter().filter_map(|e| e["kind"].as_str()).collect()
}

fn one() -> Vec<u8> {
    capture(4711, 4, LEVELS, &frame(1), None, WIDE)
}

#[test]
fn the_streams_framing() {
    let one = one();
    let both = [framed(&one, 2560, 4), framed(&one, 2560, 4)].concat();
    let frames: Vec<Bitmap> = frames_from(Cursor::new(both))
        .collect::<Result<_, _>>()
        .unwrap();
    assert!(
        frames.len() == 2 && (frames[0].width, frames[0].height) == (2560, 4),
        "two frames on the pipe are two bitmaps of the size the header gives"
    );
    let cut = [framed(&one, 2560, 4), framed(&one, 2560, 4)[..500].to_vec()].concat();
    let kept: Vec<Bitmap> = frames_from(Cursor::new(cut))
        .collect::<Result<_, _>>()
        .unwrap();
    assert_eq!(
        kept.len(),
        1,
        "a frame cut short by the end of the pipe is dropped"
    );
    assert!(
        frames_from(Cursor::new(b"JUNKJUNKJUNKJUNK")).any(|f| f.is_err()),
        "bytes that are not a frame are refused"
    );
    let absurd = framed(&[], 1_000_000_000, 4);
    assert!(
        frames_from(Cursor::new(absurd)).any(|f| f.is_err()),
        "a frame that claims an absurd size is refused"
    );
    let row = read_row(&frames[0], None).unwrap();
    let fast = &row.frame.as_ref().unwrap().fast;
    assert!(
        row.session == Some(4711)
            && row.levels == [Some(76), Some(100), None, None]
            && fast[1] == ("health", Some(vec![("healthMax", 1158)])),
        "a raw frame reads like an image: the session, the levels, the frame"
    );
    assert!(
        Bitmap::from_bgra(2560, 4, &one[..one.len() - 1]).is_err(),
        "a raw frame with too few bytes is refused"
    );
}

#[test]
#[expect(
    clippy::cast_possible_truncation,
    reason = "a test value: a small whole number"
)]
fn the_watcher() {
    let mut w = Watcher::default();
    let first = w.feed(&seq(1), 0.0);
    assert!(
        kinds(&first) == ["state"]
            && first[0]["session"] == 4711
            && first[0]["seq"] == 1
            && first[0]["depth"] == 4
            && first[0]["levels"]
                == json!({"health": 76, "power": 100, "targetHealth": null, "petHealth": null})
            && first[0]["fast"]["health"] == json!({"healthMax": 1158}),
        "the first capture gives the state: session, seq, depth, levels by name, the fast block"
    );
    assert!(
        w.feed(&seq(1), 0.02).is_empty(),
        "the same capture again gives nothing"
    );
    let moved = w.feed(
        &shot(Shot {
            levels: [Some(0.5), Some(1.0), None, None],
            ..Shot::default()
        }),
        0.04,
    );
    assert!(
        kinds(&moved) == ["levels"] && moved[0]["levels"]["health"] == 50,
        "level squares that changed with no new seq give a levels event"
    );
    assert_eq!(
        kinds(&w.feed(&seq(2), 0.06)),
        ["state"],
        "a new seq gives a state event"
    );
    assert!(
        w.hint.is_some(),
        "the place of the row is remembered after a good read"
    );
    let text = r#"{"map": 1437, "zone": "Wetlands", "sub": ""}"#;
    let parts = chunks_of(&pack_object(Some(text), Packing::Plain), 20);
    let mut events = vec![];
    for (i, part) in parts.iter().enumerate() {
        let image = shot(Shot {
            seq: 3 + i as u32,
            chunk: Some(Chunk {
                oid: 3,
                version: 500,
                index: i as u8,
                count: parts.len() as u8,
                data: part.clone(),
            }),
            ..Shot::default()
        });
        for _ in 0..3 {
            // each chunk is seen three times
            events.extend(w.feed(&image, 0.1 + i as f64 * 0.1));
        }
    }
    let objects: Vec<_> = events.iter().filter(|e| e["kind"] == "object").collect();
    assert_eq!(
        objects,
        [&json!({"kind": "object", "id": 3, "format": 0, "text": text})],
        "an object in several chunks, each seen three times, comes out once and whole"
    );

    let mut w = Watcher::default();
    w.feed(&seq(1), 0.0);
    let blank = blank();
    let mut events = vec![];
    for i in 0..40 {
        events.extend(w.feed(&blank, 0.1 + i as f64 * 0.02));
    }
    assert!(
        kinds(&events) == ["relocate", "lost"] && w.hint.is_none(),
        "two captures with no row ask for a new search, and 30 say the row is lost; each once"
    );
    assert_eq!(
        kinds(&w.feed(&seq(2), 2.0)),
        ["state"],
        "after that the row is found again by searching"
    );
    let other = w.feed(
        &shot(Shot {
            session: 4712,
            ..Shot::default()
        }),
        2.1,
    );
    assert!(
        kinds(&other) == ["state"] && other[0]["session"] == 4712,
        "another session is a new state, even with a seq seen before"
    );
}

fn stale_objects(events: &[Event]) -> Vec<&Event> {
    events
        .iter()
        .filter(|e| e["kind"] == "stale-object")
        .collect()
}

fn idles(w: &mut Watcher, times: &[f64]) -> Vec<Event> {
    times.iter().flat_map(|&t| w.idle(t)).collect()
}

fn single() -> Chunk {
    Chunk {
        oid: 3,
        version: 9,
        index: 0,
        count: 1,
        data: pack_object(Some("{}"), Packing::Plain),
    }
}

#[test]
fn what_time_makes_old() {
    let mut w = Watcher::default();
    w.feed(&seq(1), 0.0);
    let image = seq(1);
    let quiet: Vec<Event> = (0..30)
        .flat_map(|i| w.feed(&image, 0.1 * i as f64))
        .collect();
    assert!(
        quiet.is_empty(),
        "the same seq read again for 3 s gives nothing"
    );
    let mut old = w.feed(&image, 3.2);
    old.extend(w.feed(&image, 3.4));
    old.extend(w.idle(4.0));
    assert_eq!(
        kinds(&old),
        ["stale"],
        "after 3 s without a new seq the state is called stale, once; frames still decode there, so no new search"
    );
    assert!(
        kinds(&w.feed(&seq(2), 5.0)) == ["state"] && kinds(&w.idle(8.5)) == ["stale", "relocate"],
        "a new seq is fresh again, and can go stale again"
    );
    let mut w = Watcher::default();
    w.feed(&seq(1), 0.0);
    assert_eq!(
        kinds(&idles(&mut w, &[1.0, 3.5, 4.0, 9.0])),
        ["stale", "relocate", "relocate"],
        "with no capture at all (the row moved away, the old place stands still), time alone says stale, once, and asks for a search every 3 s"
    );

    let mut w = Watcher::default();
    w.feed(
        &shot(Shot {
            chunk: Some(single()),
            ..Shot::default()
        }),
        0.0,
    );
    for (times, name) in [
        (
            &[21.0, 22.0][..],
            "after three rounds of six objects (21.6 s) an object is not yet stale: there are eight (#62)",
        ),
        (
            &[30.0, 32.0],
            "after three rounds of eight objects (28.8 s) it is not yet stale either: there are nine (#64)",
        ),
        (
            &[33.0, 35.5],
            "after three rounds of nine objects (32.4 s) it is not yet stale either: there are ten (#68)",
        ),
        (
            &[36.5, 39.0],
            "after three rounds of ten objects (36 s) it is not yet stale either: there are eleven (#74)",
        ),
        (
            &[40.0, 42.5],
            "after three rounds of eleven objects (39.6 s) it is not yet stale either: there are twelve (#109)",
        ),
        (
            &[44.0, 46.5],
            "after three rounds of twelve objects (43.2 s) it is not yet stale either: there are thirteen (#127)",
        ),
        (
            &[47.0, 50.0, 51.0, 53.5, 54.5, 57.0],
            "after three rounds of thirteen, fourteen and fifteen objects (46.8, 50.4, 54 s) it is not yet stale: there are sixteen (#138)",
        ),
        (
            &[58.0, 61.0, 64.5],
            "after three rounds of sixteen and seventeen objects (57.6, 61.2 s) it is not yet stale: there are eighteen (#180)",
        ),
        (
            &[65.0, 68.5, 72.0, 75.5, 79.0, 82.5],
            "after three rounds of eighteen to twenty-two objects (64.8 to 79.2 s) it is not yet stale: there are twenty-three (0.8.0)",
        ),
        (
            &[83.0, 90.0, 100.0, 111.5, 115.0],
            "after three rounds of twenty-three to thirty-one objects (82.8 to 111.6 s) it is not yet stale: there are thirty-two (#735)",
        ),
        (
            &[115.5, 118.5],
            "after three rounds of thirty-two objects (115.2 s) it is not yet stale: there are thirty-three (#489)",
        ),
        (
            &[119.0, 122.0],
            "after three rounds of thirty-three objects (118.8 s) it is not yet stale: there are thirty-four (object 35, the talent tree)",
        ),
        (
            &[122.5, 125.5],
            "after three rounds of thirty-four objects (122.4 s) it is not yet stale: there are thirty-five (object 36, the account, #768)",
        ),
        (
            &[126.5, 129.0],
            "after three rounds of thirty-five objects (126 s) it is not yet stale: there are thirty-six (object 37, the waypoint's answer, #799)",
        ),
    ] {
        assert!(stale_objects(&idles(&mut w, times)).is_empty(), "{name}");
    }
    assert_eq!(
        stale_objects(&idles(&mut w, &[130.0, 130.5])),
        [&json!({"kind": "stale-object", "id": 3})],
        "an object not seen whole for three largest rounds (129.6 s at a dwell of 0.1 s) is called stale, once"
    );
    let again = w.feed(
        &shot(Shot {
            seq: 2,
            chunk: Some(single()),
            ..Shot::default()
        }),
        131.0,
    );
    let object_kinds = |events: &[Event]| -> Vec<String> {
        kinds(events)
            .into_iter()
            .filter(|k| k.contains("object"))
            .map(String::from)
            .collect()
    };
    assert!(
        object_kinds(&again) == ["fresh-object"]
            && object_kinds(&w.idle(265.0)) == ["stale-object"],
        "seen whole again in the same version, it is called fresh, and can go stale again"
    );

    let mut w = Watcher::default();
    w.feed(
        &shot(Shot {
            chunk: Some(single()),
            dwell: 20,
            ..Shot::default()
        }),
        0.0,
    );
    assert!(
        stale_objects(&idles(&mut w, &[43.5, 259.0])).is_empty(),
        "at a dwell of 0.2 s the time doubles: not stale after 259 s ..."
    );
    assert_eq!(
        stale_objects(&w.idle(259.4)),
        [&json!({"kind": "stale-object", "id": 3})],
        "... and stale after 259.2 s (3 x 36 x 12 x 0.2 s)"
    );

    let mut w = Watcher::default();
    w.feed(
        &shot(Shot {
            chunk: Some(single()),
            ..Shot::default()
        }),
        0.0,
    );
    let stale_now = w.idle(130.0); // past 129.6 s: the object is stale now
    let mut wrong = single();
    *wrong.data.last_mut().unwrap() ^= 1; // the same version, but its object check fails
    let other = Chunk {
        oid: 2,
        version: 1,
        index: 0,
        count: 1,
        data: pack_object(Some("null"), Packing::Plain),
    };
    let mut events = w.feed(
        &shot(Shot {
            seq: 2,
            chunk: Some(other),
            ..Shot::default()
        }),
        131.0,
    );
    for (s, t) in [(3, 131.2), (4, 131.4)] {
        events.extend(w.feed(
            &shot(Shot {
                seq: s,
                chunk: Some(wrong.clone()),
                ..Shot::default()
            }),
            t,
        ));
    }
    assert!(
        stale_objects(&stale_now) == [&json!({"kind": "stale-object", "id": 3})]
            && !kinds(&events).contains(&"fresh-object")
            && w.joiner.objects[&3].3 == 0.0,
        "a chunk that fails the object check, seen twice, does not make the old object fresh"
    );

    let mut never = Watcher::default(); // a row that was found but never decoded, and then moved away
    assert_eq!(
        kinds(&idles(&mut never, &[0.0, 2.0, 3.5, 5.0, 7.0, 60.0])),
        ["relocate", "relocate", "relocate"],
        "with no frame ever decoded and no capture coming, a search is still asked for every 3 s, and nothing is called stale"
    );
}

#[test]
fn one_watcher_for_the_whole_run() {
    let mut w = Watcher::default();
    let wrong = pack_frame(4999, 1, 10, &pack_fast(STATE), None).unwrap();
    let mismatch = bitmap(&capture(4711, 4, LEVELS, &wrong, None, WIDE), WIDE);
    // the palette is fine, but no frame is ever right: 200 of them must add up
    let events: Vec<Event> = (0..205)
        .flat_map(|i| w.feed(&mismatch, i as f64 * 0.02))
        .collect();
    let kinds = kinds(&events);
    let at = |k: &str| kinds.iter().position(|x| *x == k);
    assert!(
        kinds.iter().filter(|k| **k == "ask").count() == 1
            && at("relocate").is_some()
            && at("relocate") < at("ask"),
        "frames that keep failing ask for the fall-back after 200, though the row was searched for again on the way"
    );
}

#[test]
fn asking_for_the_fall_back() {
    let asks = |events: Vec<Event>| -> Vec<Event> {
        events.into_iter().filter(|e| e["kind"] == "ask").collect()
    };
    let mut w = Watcher::default();
    let events: Vec<Event> = (0..5u32)
        .flat_map(|i| {
            let image = shot(Shot {
                seq: 1 + i,
                bend: Some(crush),
                ..Shot::default()
            });
            w.feed(&image, i as f64 * 0.02)
        })
        .collect();
    assert_eq!(
        asks(events),
        [json!({"kind": "ask", "session": 4711, "bits": 3})],
        "a palette that cannot be told apart asks for depth 2, once, with the session from the two-level squares"
    );
    let events: Vec<Event> = (0..5u32)
        .flat_map(|i| {
            let image = shot(Shot {
                seq: 1 + i,
                bend: Some(crush),
                session: 4712,
                ..Shot::default()
            });
            w.feed(&image, 1.0 + i as f64 * 0.02)
        })
        .collect();
    assert_eq!(
        asks(events),
        [json!({"kind": "ask", "session": 4712, "bits": 3})],
        "a new session that is as bad asks again"
    );
    // a request that could not be written is made again a minute later, not at the next frame
    w.ask_failed(2.0);
    let mut bad = |seq: u32, at: f64| {
        let image = shot(Shot {
            seq,
            bend: Some(crush),
            session: 4712,
            ..Shot::default()
        });
        asks(w.feed(&image, at)).len()
    };
    assert_eq!(
        [bad(6, 2.02), bad(7, 61.9), bad(8, 62.0), bad(9, 62.02)],
        [0, 0, 1, 0],
        "a failed request: again after 60 s, once"
    );
    let mut w = Watcher::default();
    let images = [seq(1), seq(2), seq(3)];
    let events: Vec<Event> = (0..250)
        .flat_map(|i| w.feed(&images[i % 3], i as f64 * 0.02))
        .collect();
    assert!(
        asks(events).is_empty(),
        "250 good captures at depth 4 never ask"
    );

    // Not a Python check (review of #197): the rate after good reads. Of the last 200 depth-4
    // frames more than 4 must fail; tools/strip1.py gives the same (no ask at 200, ask at 201).
    let mut w = Watcher::default();
    let good = seq(1);
    for i in 0..196 {
        assert!(asks(w.feed(&good, i as f64 * 0.02)).is_empty());
    }
    let wrong = pack_frame(4999, 1, 10, &pack_fast(STATE), None).unwrap();
    let mismatch = bitmap(&capture(4711, 4, LEVELS, &wrong, None, WIDE), WIDE);
    for n in 197..=200 {
        assert!(
            asks(w.feed(&mismatch, n as f64 * 0.02)).is_empty(),
            "after 196 good frames, frame {n} ({} failing) does not ask",
            n - 196
        );
    }
    assert_eq!(
        asks(w.feed(&mismatch, 201.0 * 0.02)),
        [json!({"kind": "ask", "session": 4711, "bits": 3})],
        "after 196 good frames, frame 201 (5 failing of the last 200) asks"
    );
}

/// A format-3 row as the reader reads it from the screen: session 4711, no fast group known, the directory naming
/// object `oid` at `version`, and that object's chunk `index` of `count`.
#[expect(
    clippy::unwrap_used,
    reason = "a helper of tests: a failed unwrap is the test's failure"
)]
fn row3(
    seq: u16,
    oid: u8,
    version: u16,
    index: u8,
    count: u8,
    data: &[u8],
) -> hellolink::strip1::Row {
    use hellolink_format::three::{self, DIRECTORY, FAST};
    let fast = [0u8; 67];
    let [hi, lo] = version.to_be_bytes();
    let dir = [oid, hi, lo];
    let sections: [(u8, &[u8]); 2] = [(FAST, &fast), (DIRECTORY, &dir)];
    let c = three::Chunk {
        oid,
        version,
        index,
        count,
        data,
    };
    let bytes = three::pack(4711, 10, seq, &sections, Some(&c)).unwrap();
    hellolink::strip1::Row {
        session: Some(4711),
        depth: Some(4),
        levels: [None; 4],
        format: 3,
        more: vec![],
        frame: Some(hellolink::strip2::unpack_any(&bytes).unwrap()),
        why: None,
        apart: None,
        square: 1.0,
        r#box: None,
        grid: None,
        raw: Some(bytes),
        palette: None,
        ramp: None,
        lanes: 1,
    }
}

/// #449 J3 (docs/plans/449.md, section 2.3): two sends of object 30, each frame captured three times, give two fight
/// records in the Watcher's queue, taken once; no `object` event and never a `stale-object` for 30, also when the
/// directory names the second send's version and long after.
#[test]
fn object_30_goes_to_the_fights_queue_not_to_object_events() {
    let mut w = Watcher::default();
    let mut events = vec![];
    let mut seq = 0u16;
    let mut texts = vec![];
    for (version, rev) in [(100u16, 1), (101, 2)] {
        let text = format!(r#"{{"key":"hf1-j3","rev":{rev}}}"#);
        let parts = chunks_of(&pack_object(Some(text.as_str()), Packing::Plain), 8);
        let count = u8::try_from(parts.len()).unwrap();
        assert!((2..=12).contains(&count));
        for (i, part) in parts.iter().enumerate() {
            seq += 1;
            let row = row3(seq, 30, version, u8::try_from(i).unwrap(), count, part);
            for k in 0..3u16 {
                let at = f64::from(seq) * 0.1 + f64::from(k) * 0.02;
                events.extend(w.feed_row(Some(row.clone()), at));
            }
        }
        texts.push((0u8, Some(text)));
    }
    assert_eq!(w.take_fights(), texts, "two sends, two records");
    assert!(w.take_fights().is_empty(), "each record is taken once");
    events.extend(w.idle(10_000.0));
    assert!(
        events.iter().all(|e| e["id"] != 30),
        "no object, stale-object or fresh-object event for 30: {events:?}"
    );
}

/// One capture whose session squares read as another session, and whose frame failed: the objects and fight records
/// held stay known, so a newer version in the directory still makes the held copy old. A session whose frames all
/// fail still asks for fewer bits.
#[test]
fn a_misread_session_square_keeps_what_is_held() {
    let bad = |seq: u16| {
        let mut row = row3(seq, 9, 1, 0, 1, b"x");
        (row.session, row.frame, row.why) = (Some(4712), None, Some("frame check failed".into()));
        row
    };
    let mut w = Watcher::default();
    let bags = pack_object(Some("{}"), Packing::Plain);
    let fight = pack_object(Some(r#"{"key":"hf1-j5","rev":1}"#), Packing::Plain);
    w.feed_row(Some(row3(1, 9, 1, 0, 1, &bags)), 0.0);
    w.feed_row(Some(row3(2, 30, 1, 0, 1, &fight)), 0.1);
    assert_eq!(w.take_fights().len(), 1);
    w.feed_row(Some(bad(3)), 0.2);
    w.feed_row(Some(row3(4, 30, 1, 0, 1, &fight)), 0.3);
    assert!(
        w.take_fights().is_empty(),
        "the same send is not a second record"
    );
    // the directory names version 2 of object 9, whose first chunk of two comes
    let events = w.feed_row(Some(row3(5, 9, 2, 0, 2, b"{")), 0.4);
    assert_eq!(stale_objects(&events).len(), 1, "{events:?}");

    let asks: Vec<Event> = (0..205u16)
        .flat_map(|i| w.feed_row(Some(bad(6 + i)), 0.5 + f64::from(i) * 0.02))
        .filter(|e| e["kind"] == "ask")
        .collect();
    assert_eq!(
        asks,
        [json!({"kind": "ask", "session": 4712, "bits": 3})],
        "a new session with no good frame asks for fewer bits, once"
    );
}

/// #449 J4: a send cut after two of its three chunks, then a new version of the same length: the cut send's chunks
/// never join the new version's; the new version alone is whole.
#[test]
fn a_cut_send_never_joins_the_next_version() {
    let one = pack_object(Some(r#"{"key":"hf1-j4","rev":1}"#), Packing::Plain);
    let two = pack_object(Some(r#"{"key":"hf1-j4","rev":2}"#), Packing::Plain);
    let (a, b) = (chunks_of(&one, 9), chunks_of(&two, 9));
    assert_eq!((a.len(), b.len()), (3, 3));
    let mut w = Watcher::default();
    w.feed_row(Some(row3(1, 30, 7, 0, 3, &a[0])), 0.0);
    w.feed_row(Some(row3(2, 30, 7, 1, 3, &a[1])), 0.1);
    w.feed_row(Some(row3(3, 30, 8, 2, 3, &b[2])), 0.2);
    assert!(
        w.take_fights().is_empty(),
        "version 7's two chunks and version 8's last are not a record"
    );
    w.feed_row(Some(row3(4, 30, 8, 0, 3, &b[0])), 0.3);
    w.feed_row(Some(row3(5, 30, 8, 1, 3, &b[1])), 0.4);
    assert_eq!(
        w.take_fights(),
        [(0u8, Some(r#"{"key":"hf1-j4","rev":2}"#.to_string()))]
    );
}
