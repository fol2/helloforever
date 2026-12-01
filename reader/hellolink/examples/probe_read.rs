//! Temporary (docs/plans/414-S.md, section 3): reads the frames of HelloStripProbe
//! (tools/probes/HelloStripProbe) in the capture tool's output and counts what arrived.
//! Deleted after the trade strip's measurements; its method and numbers stay in
//! docs/specs/414-strip.md, section 8.
//!
//! cargo run --release --example probe_read -- CAPTURE --x X --y Y --size S --squares N --bits K
//!     [--sent SAVED --run R --from UNIX --to UNIX]
//!
//! CAPTURE is the capture tool's frames ("HLC1", tools/strip_capture.swift) of a band that starts
//! at the window's top-left. SAVED is the probe's saved data (`HelloStripProbe.lua` under the
//! account's SavedVariables, after a `/reload`); R is the run's place in `runs` (from 1), whose
//! `sent` string holds one "id unix-time" a line.

use hellolink::bitmap::{Bitmap, frames_from};
use std::collections::{BTreeMap, BTreeSet};
use std::time::Instant;

const FINDER: [u8; 8] = [4, 2, 1, 7, 0, 6, 3, 5];
const HEADER: usize = 11; // squares: 4 bytes at 3 bits
const POOL: u32 = 16;
const MODULUS: u64 = 2147483647;

/// The strip's check (docs/STRIP.md, section 3).
fn check(bytes: &[u8]) -> (u8, u8) {
    let (mut s1, mut s2) = (0u32, 0u32);
    for &b in bytes {
        s1 = (s1 + b as u32) % 255;
        s2 = (s2 + s1) % 255;
    }
    (s1 as u8, s2 as u8)
}

/// Bytes to `bits`-bit squares, most significant first, the last filled with 0.
fn squares_of(bytes: &[u8], bits: u32) -> Vec<u32> {
    let (mut out, mut acc, mut have) = (Vec::new(), 0u64, 0u32);
    for &b in bytes {
        acc = acc << 8 | b as u64;
        have += 8;
        while have >= bits {
            out.push((acc >> (have - bits)) as u32 & ((1 << bits) - 1));
            have -= bits;
            acc &= (1 << have) - 1;
        }
    }
    if have > 0 {
        out.push(((acc << (bits - have)) & ((1 << bits) - 1)) as u32);
    }
    out
}

/// Squares back to `n` bytes.
fn bytes_of(squares: &[u32], bits: u32, n: usize) -> Vec<u8> {
    let (mut out, mut acc, mut have) = (Vec::new(), 0u64, 0u32);
    for &s in squares {
        acc = acc << bits | s as u64;
        have += bits;
        while have >= 8 && out.len() < n {
            out.push((acc >> (have - 8)) as u8);
            have -= 8;
            acc &= (1 << have) - 1;
        }
    }
    out
}

fn references(bits: u32) -> usize {
    if bits == 9 { 22 } else { 1 << bits }
}

/// The payload's bytes (its check not counted), as the probe's payloadLength.
fn payload_length(squares: usize, bits: u32) -> Option<usize> {
    let usable = squares as i64 - 8 - references(bits) as i64 - 2 * HEADER as i64;
    let n = (usable * bits as i64).div_euclid(8) - 2;
    (n >= 1).then_some(n as usize)
}

/// Payload `k`: `n` bytes of the Park-Miller stream seeded by k, then their check.
fn payload(k: u32, n: usize) -> Vec<u8> {
    let mut x = (k as u64 + 1) * 7919 % MODULUS;
    let mut bytes: Vec<u8> = (0..n)
        .map(|_| {
            x = x * 16807 % MODULUS;
            (x % 256) as u8
        })
        .collect();
    let (s1, s2) = check(&bytes);
    bytes.extend([s1, s2]);
    bytes
}

/// A 3-bit digit from a colour: each channel on above half.
fn digit(c: [u8; 3]) -> u32 {
    (c[0] > 127) as u32 * 4 + (c[1] > 127) as u32 * 2 + (c[2] > 127) as u32
}

struct Setting {
    x: usize,
    y: usize,
    size: usize,
    squares: usize,
    bits: u32,
}

/// What one capture held.
#[derive(Debug, PartialEq)]
enum Read {
    Rejected(&'static str),
    Frame {
        id: u32,
        wrong: usize,
        read: usize,
        good: bool,
    },
}

fn read_capture(bmp: &Bitmap, s: &Setting, pool: &[Vec<u8>]) -> Read {
    let per = (bmp.width.saturating_sub(s.x)) / s.size;
    if per == 0 {
        return Read::Rejected("no room");
    }
    let half = s.size as f64 / 2.0;
    let at = |j: usize| {
        bmp.rgb(
            (s.x + j % per * s.size) as f64 + half,
            (s.y + j / per * s.size) as f64 + half,
        )
    };
    let mut colours = Vec::with_capacity(s.squares);
    for j in 0..s.squares {
        match at(j) {
            Some(c) => colours.push(c),
            None => return Read::Rejected("off the capture"),
        }
    }
    if colours[..8]
        .iter()
        .zip(FINDER)
        .any(|(c, d)| digit(*c) != d as u32)
    {
        return Read::Rejected("finder");
    }
    let refs = &colours[8..8 + references(s.bits)];
    // A 9-bit ramp must rise in each channel (docs/STRIP.md, the levels square): a flat one would
    // name every square 0, and a payload of zeros passes its check.
    if s.bits == 9
        && (0..3).any(|k| {
            let at = |l: usize| {
                if l == 0 {
                    refs[0][k]
                } else {
                    refs[k * 7 + l][k]
                }
            };
            (1..8).any(|l| at(l) <= at(l - 1))
        })
    {
        return Read::Rejected("ramp");
    }
    let mut i = 8 + refs.len();
    let mut id = None;
    for _ in 0..2 {
        let h: Vec<u32> = colours[i..i + HEADER].iter().map(|c| digit(*c)).collect();
        let b = bytes_of(&h, 3, 4);
        if id.is_none() && check(&b[..2]) == (b[2], b[3]) {
            id = Some((b[0] as u32) << 8 | b[1] as u32);
        }
        i += HEADER;
    }
    let Some(id) = id else {
        return Read::Rejected("header");
    };
    let value = |c: [u8; 3]| -> u32 {
        let d = |a: [u8; 3], b: [u8; 3]| {
            (0..3)
                .map(|k| (a[k] as i32 - b[k] as i32).pow(2))
                .sum::<i32>()
        };
        if s.bits == 9 {
            // channel by channel (docs/STRIP.md, "Naming"): the nearest level of that channel's
            // ramp, the lower of two equally near. The ramp: code 0, then levels 1 to 7 of red,
            // of green, of blue; level 0 of a channel is that channel of the first square.
            (0..3).fold(0, |v, k| {
                let at = |l: usize| {
                    if l == 0 {
                        refs[0][k]
                    } else {
                        refs[k * 7 + l][k]
                    }
                };
                let level = (0..8)
                    .min_by_key(|&l| (c[k] as i32 - at(l) as i32).abs())
                    .unwrap() as u32;
                v << 3 | level
            })
        } else {
            (0..refs.len()).min_by_key(|&r| d(c, refs[r])).unwrap() as u32
        }
    };
    let n = payload_length(s.squares, s.bits).unwrap();
    let want = &pool[(id % POOL) as usize];
    let want_squares = squares_of(want, s.bits);
    let got: Vec<u32> = colours[i..i + want_squares.len()]
        .iter()
        .map(|c| value(*c))
        .collect();
    let wrong = got
        .iter()
        .zip(&want_squares)
        .filter(|(a, b)| a != b)
        .count();
    let bytes = bytes_of(&got, s.bits, n + 2);
    // Delivered by the check alone, as a reader would judge it (plan, section 3).
    let good = check(&bytes[..n]) == (bytes[n], bytes[n + 1]);
    Read::Frame {
        id,
        wrong,
        read: got.len(),
        good,
    }
}

#[derive(Debug, Default, PartialEq)]
struct Summary {
    captures: usize,
    rejected: BTreeMap<&'static str, usize>,
    squares_read: usize,
    squares_wrong: usize,
    seen: BTreeSet<u32>,
    delivered: BTreeSet<u32>,
}

fn summarise(reads: impl IntoIterator<Item = Read>) -> Summary {
    let mut s = Summary::default();
    for r in reads {
        s.captures += 1;
        match r {
            Read::Rejected(why) => *s.rejected.entry(why).or_default() += 1,
            Read::Frame {
                id,
                wrong,
                read,
                good,
            } => {
                s.seen.insert(id);
                s.squares_read += read;
                s.squares_wrong += wrong;
                if good {
                    s.delivered.insert(id);
                }
            }
        }
    }
    s
}

/// The sent record of run `run` (from 1) in the probe's saved data: the `run`-th
/// `["sent"] = "..."` string, its "\n" escapes as lines of "id unix-time". An error when the
/// run or a line is not there as expected, so a wrong file never counts as nothing sent.
fn sent_of(saved: &str, run: usize) -> Result<Vec<(u32, usize)>, String> {
    let key = "[\"sent\"] = \"";
    let start = saved
        .match_indices(key)
        .nth(run.checked_sub(1).ok_or("--run counts from 1")?)
        .ok_or(format!("no run {run} with a sent record in the saved data"))?
        .0
        + key.len();
    let end = saved[start..]
        .find('"')
        .ok_or("the sent record has no end")?;
    saved[start..start + end]
        .split("\\n")
        .filter(|l| !l.is_empty())
        .map(|l| {
            let w: Vec<&str> = l.split(' ').collect();
            match w[..] {
                ["dropped", n] => Err(format!(
                    "the run's sent record is incomplete: {n} frames past its cap were not kept"
                )),
                [id, t] => match (id.parse::<u32>(), t.parse::<usize>()) {
                    (Ok(id), Ok(t)) if id < 65536 => Ok((id, t)),
                    _ => Err(format!("a bad sent line: {l:?}")),
                },
                _ => Err(format!("a bad sent line: {l:?}")),
            }
        })
        .collect()
}

fn main() -> Result<(), String> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let opt = |name: &str| -> Option<&str> {
        args.iter()
            .position(|a| a == name)
            .and_then(|i| args.get(i + 1))
            .map(String::as_str)
    };
    let num = |name: &str| -> Result<usize, String> {
        opt(name)
            .ok_or(format!("{name} is needed"))?
            .parse()
            .map_err(|e| format!("{name}: {e}"))
    };
    let file = args
        .first()
        .ok_or("usage: probe_read CAPTURE --x X --y Y --size S --squares N --bits K")?;
    let s = Setting {
        x: num("--x")?,
        y: num("--y")?,
        size: num("--size")?,
        squares: num("--squares")?,
        bits: num("--bits")? as u32,
    };
    let n = payload_length(s.squares, s.bits).ok_or("no payload fits")?;
    let pool: Vec<Vec<u8>> = (0..POOL).map(|k| payload(k, n)).collect();
    let input = std::fs::File::open(file).map_err(|e| format!("{file}: {e}"))?;
    let (mut reads, mut decode_ms) = (Vec::new(), Vec::new());
    for frame in frames_from(std::io::BufReader::new(input)) {
        let bmp = frame?;
        let t = Instant::now();
        reads.push(read_capture(&bmp, &s, &pool));
        decode_ms.push(t.elapsed().as_secs_f64() * 1000.0);
    }
    let sum = summarise(reads);
    let (from, to) = (num("--from").ok(), num("--to").ok());
    let sent: Option<BTreeSet<u32>> = match (opt("--sent"), from, to) {
        (Some(path), Some(from), Some(to)) => {
            let saved = std::fs::read_to_string(path).map_err(|e| format!("{path}: {e}"))?;
            let record = sent_of(&saved, num("--run")?)?;
            Some(
                record
                    .into_iter()
                    .filter(|&(_, t)| t > from && t + 1 < to)
                    .map(|(id, _)| id)
                    .collect(),
            )
        }
        _ => None,
    };
    decode_ms.sort_by(f64::total_cmp);
    let seconds = match (from, to) {
        (Some(f), Some(t)) if t > f => Some((t - f) as f64),
        _ => None,
    };
    let line = serde_json::json!({
        "bits": s.bits, "squares": s.squares, "size": s.size,
        "captures": sum.captures, "rejected": sum.rejected,
        "squares_read": sum.squares_read, "squares_wrong": sum.squares_wrong,
        "ids_seen": sum.seen.len(), "ids_delivered": sum.delivered.len(),
        "ids_sent": sent.as_ref().map(BTreeSet::len),
        "ids_missed": sent.as_ref().map(|sent| sent.difference(&sum.seen).count()),
        "payload_bytes_a_second": seconds.map(|sec| (sum.delivered.len() * n) as f64 / sec),
        "decode_ms_median": decode_ms.get(decode_ms.len() / 2),
    });
    println!("{line}");
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    const WIDTH: usize = 1920;

    /// The colour of square value `v` at `bits`, as the probe's COLOURS (0 to 255 a channel).
    fn colour(bits: u32, v: u32) -> [u8; 3] {
        let level = |l: u32, top: u32| ((l * 255 + top / 2) / top) as u8;
        let ramp = |l: u32| ((0.29 + l as f64 * 0.71 / 7.0) * 255.0).round() as u8;
        match bits {
            3 => [level(v >> 2 & 1, 1), level(v >> 1 & 1, 1), level(v & 1, 1)],
            6 => [level(v >> 4, 3), level(v >> 2 & 3, 3), level(v & 3, 3)],
            _ => [ramp(v >> 6), ramp(v >> 3 & 7), ramp(v & 7)],
        }
    }

    #[test]
    fn a_flat_ramp_is_rejected_not_read_as_zeros() {
        let s = Setting {
            x: 0,
            y: 8,
            size: 2,
            squares: 2000,
            bits: 9,
        };
        let pool: Vec<Vec<u8>> = (0..POOL)
            .map(|k| payload(k, payload_length(2000, 9).unwrap()))
            .collect();
        let mut f = frame(3, &s, &pool);
        for (j, c) in f.iter_mut().enumerate().skip(8) {
            if j < 8 + 22 {
                *c = [74, 74, 74]; // the ramp all one colour
            } else if j >= 8 + 22 + 2 * HEADER {
                *c = [74, 74, 74]; // and every payload square, so zeros would pass the check
            }
        }
        assert_eq!(
            read_capture(&draw(&f, &s), &s, &pool),
            Read::Rejected("ramp")
        );
    }

    #[test]
    fn the_sent_record_is_read_from_the_saved_data_by_run() {
        let saved = "HelloStripProbeDB = {\n[\"runs\"] = {\n{\n[\"sent\"] = \"1 100\\n2 101\\n\",\n},\n\
                     {\n[\"sent\"] = \"\",\n},\n{\n[\"sent\"] = \"7 200\\n\",\n},\n},\n}\n";
        assert_eq!(sent_of(saved, 1), Ok(vec![(1, 100), (2, 101)]));
        assert_eq!(sent_of(saved, 2), Ok(vec![]));
        assert_eq!(sent_of(saved, 3), Ok(vec![(7, 200)]));
        assert!(sent_of(saved, 4).is_err(), "no fourth run");
        assert!(sent_of(saved, 0).is_err(), "runs count from 1");
        assert!(sent_of("[\"sent\"] = \"1 x\\n\"", 1).is_err(), "a bad line");
        assert!(
            sent_of("[\"sent\"] = \"1 100\\ndropped 3\\n\"", 1).is_err(),
            "a record cut at its cap"
        );
        assert!(
            sent_of("{ 1, 100 }", 1).is_err(),
            "not the probe's saved data"
        );
    }

    /// The probe's frame `id`, square by square.
    fn frame(id: u32, s: &Setting, pool: &[Vec<u8>]) -> Vec<[u8; 3]> {
        let mut out: Vec<[u8; 3]> = FINDER.iter().map(|&d| colour(3, d as u32)).collect();
        if s.bits == 9 {
            // the ramp's order: code 0, then red, green and blue levels 1 to 7
            out.push(colour(9, 0));
            for step in [64, 8, 1] {
                out.extend((1..8).map(|k| colour(9, k * step)));
            }
        } else {
            out.extend((0..1 << s.bits).map(|v| colour(s.bits, v)));
        }
        let (c1, c2) = check(&[(id >> 8) as u8, id as u8]);
        let head = squares_of(&[(id >> 8) as u8, id as u8, c1, c2], 3);
        for _ in 0..2 {
            out.extend(head.iter().map(|&v| colour(3, v)));
        }
        out.extend(
            squares_of(&pool[(id % POOL) as usize], s.bits)
                .iter()
                .map(|&v| colour(s.bits, v)),
        );
        out.resize(s.squares, [0; 3]);
        out
    }

    fn draw(squares: &[[u8; 3]], s: &Setting) -> Bitmap {
        let per = (WIDTH - s.x) / s.size;
        let height = s.y + (squares.len() / per + 1) * s.size;
        let mut px = vec![40u8; WIDTH * height * 4];
        for (j, c) in squares.iter().enumerate() {
            for dy in 0..s.size {
                for dx in 0..s.size {
                    let (x, y) = (s.x + j % per * s.size + dx, s.y + j / per * s.size + dy);
                    let at = (y * WIDTH + x) * 4;
                    px[at..at + 4].copy_from_slice(&[c[2], c[1], c[0], 255]);
                }
            }
        }
        Bitmap::from_bgra(WIDTH, height, &px).unwrap()
    }

    #[test]
    fn every_planned_setting_reads_back_whole() {
        for bits in [3, 6, 9] {
            for squares in [1000, 2000, 4000] {
                for size in [1, 2] {
                    let s = Setting {
                        x: 0,
                        y: 8,
                        size,
                        squares,
                        bits,
                    };
                    let pool: Vec<Vec<u8>> = (0..POOL)
                        .map(|k| payload(k, payload_length(squares, bits).unwrap()))
                        .collect();
                    for id in [0, 1, 4097, 65535] {
                        let read = read_capture(&draw(&frame(id, &s, &pool), &s), &s, &pool);
                        let Read::Frame {
                            id: got,
                            wrong,
                            good,
                            ..
                        } = read
                        else {
                            panic!("{bits} bits, {squares} squares, {size} px: {read:?}");
                        };
                        assert_eq!(
                            (got, wrong, good),
                            (id, 0, true),
                            "{bits} bits, {squares} squares"
                        );
                    }
                }
            }
        }
    }

    #[test]
    fn the_counts_name_wrong_squares_bad_headers_repeats_and_missed_ids() {
        let s = Setting {
            x: 0,
            y: 8,
            size: 2,
            squares: 2000,
            bits: 6,
        };
        let pool: Vec<Vec<u8>> = (0..POOL)
            .map(|k| payload(k, payload_length(2000, 6).unwrap()))
            .collect();
        let first = 8 + 64 + 2 * HEADER;
        let capture = |id: u32, spoil: &dyn Fn(&mut [[u8; 3]])| {
            let mut f = frame(id, &s, &pool);
            spoil(&mut f);
            read_capture(&draw(&f, &s), &s, &pool)
        };
        let reads = vec![
            capture(5, &|_| {}),
            capture(5, &|_| {}), // a repeat of the same frame
            capture(6, &|f| {
                // three wrong squares in the payload: seen, not delivered from this capture
                let want = squares_of(&pool[6], 6);
                for j in 0..3 {
                    f[first + j * 10] = colour(6, (want[j * 10] + 1) % 64);
                }
            }),
            capture(6, &|_| {}), // a good retry of 6: delivered
            capture(7, &|f| {
                // both headers spoilt: rejected
                for j in 0..2 * HEADER {
                    f[8 + 64 + j] = [255, 255, 255];
                }
            }),
            capture(8, &|f| f[0] = [0, 0, 0]), // the finder spoilt
        ];
        assert_eq!(
            reads[2],
            Read::Frame {
                id: 6,
                wrong: 3,
                read: reads_len(&s),
                good: false
            }
        );
        let sum = summarise(reads);
        assert_eq!(sum.captures, 6);
        assert_eq!(sum.rejected, BTreeMap::from([("finder", 1), ("header", 1)]));
        assert_eq!(
            (sum.squares_wrong, sum.squares_read),
            (3, 4 * reads_len(&s))
        );
        assert_eq!(sum.seen, BTreeSet::from([5, 6]));
        assert_eq!(sum.delivered, BTreeSet::from([5, 6]));
        // sent 5 to 8: 7 and 8 were never seen
        let sent = BTreeSet::from([5, 6, 7, 8]);
        assert_eq!(sent.difference(&sum.seen).count(), 2);
    }

    fn reads_len(s: &Setting) -> usize {
        squares_of(
            &payload(0, payload_length(s.squares, s.bits).unwrap()),
            s.bits,
        )
        .len()
    }
}
