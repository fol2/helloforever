//! `--record`: a record of what the reader read, for measurement offline (#178; docs/STRIP.md,
//! section 10). The `Recorder` of tools/hellolink_strip.py, line for line the same.

use crate::capture::Colour;
use crate::rows::dumps_compact;
use crate::strip1::Row;
use serde_json::{Value, json};
use std::fs::{File, OpenOptions};
use std::io::{self, Write};
use std::path::Path;
use std::time::{SystemTime, UNIX_EPOCH};

/// A header line (`record`, `started`, `colour`), then one JSON line a capture: `t`, seconds since
/// the first capture (whose line also has `at`, its Unix time: docs/specs/398.md); `frame`
/// (hex) when a good frame's bytes changed; `depth`, `levels`, `lanes` (format 3, docs/specs/232.md
/// part C; 1 is not written until another was) and `palette` (or `ramp`, for a row
/// of the computed palette, docs/specs/232.md part C) when they changed,
/// also on a capture whose frame failed; for a capture with no frame, `why` and, when bytes
/// were read, `bad` (hex: all of a failed frame, or as much as was read). The file is appended
/// to and written a line at a time.
pub struct Recorder {
    file: File,
    t0: Option<f64>,
    frame: Option<Vec<u8>>,
    depth: Option<u8>,
    levels: Option<[Option<i64>; 4]>,
    /// Format 2: the further level triples (docs/specs/213.md, section 8).
    more: Option<Vec<Option<i64>>>,
    palette: Option<Vec<[u8; 3]>>,
    ramp: Option<Vec<[u8; 3]>>,
    /// Format 3: the lanes (docs/specs/232.md, part C); 1 until a row says more.
    lanes: u8,
    /// The Unix clock for the first capture's anchor `at` (docs/specs/398.md).
    unix: Box<dyn Fn() -> f64>,
}

/// `lanes` only: the rest are the file, the clock and what was last written.
impl std::fmt::Debug for Recorder {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("Recorder")
            .field("lanes", &self.lanes)
            .finish_non_exhaustive()
    }
}

fn unix_now() -> f64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0.0, |d| d.as_secs_f64())
}

fn hex(data: &[u8]) -> String {
    data.iter().map(|b| format!("{b:02x}")).collect()
}

/// Python's round(x, 3): the nearest number of three decimals, halves to the even one.
fn round3(x: f64) -> f64 {
    format!("{x:.3}").parse().unwrap_or(x)
}

impl Recorder {
    /// Opens the record and writes its header. `started` is the Unix time; None is now.
    /// `colour` is the capture stream's colour space (`watch --colour`).
    pub fn new(path: &Path, started: Option<f64>, colour: Colour) -> io::Result<Recorder> {
        Recorder::with_clock(path, started, colour, Box::new(unix_now))
    }

    /// As `new`, with the Unix clock that gives the first capture's `at` (a test's fixed one).
    pub fn with_clock(
        path: &Path,
        started: Option<f64>,
        colour: Colour,
        unix: Box<dyn Fn() -> f64>,
    ) -> io::Result<Recorder> {
        let file = OpenOptions::new().create(true).append(true).open(path)?;
        let mut record = Recorder {
            file,
            t0: None,
            frame: None,
            depth: None,
            levels: None,
            more: None,
            palette: None,
            ramp: None,
            lanes: 1,
            unix,
        };
        let started = started.unwrap_or_else(unix_now);
        record.line(&[
            ("record", json!(1)),
            ("started", json!(started)),
            ("colour", json!(colour.name())),
        ])?;
        Ok(record)
    }

    /// One line, its keys in the order given, as Python's json.dumps writes a dict.
    fn line(&mut self, pairs: &[(&str, Value)]) -> io::Result<()> {
        let parts: Vec<String> = pairs
            .iter()
            .map(|(k, v)| format!("{}:{}", dumps_compact(&json!(k)), dumps_compact(v)))
            .collect();
        self.file
            .write_all(format!("{{{}}}\n", parts.join(",")).as_bytes())
    }

    /// A line's time: `t`, and `at` on the first line (the run's anchor, docs/specs/398.md).
    fn start(&mut self, now: f64) -> Vec<(&'static str, Value)> {
        let first = self.t0.is_none();
        let t0 = *self.t0.get_or_insert(now);
        let mut out = vec![("t", json!(round3(now - t0)))];
        if first {
            out.push(("at", json!(round3((self.unix)()))));
        }
        out
    }

    /// A capture with no frame and no row, with its reason (`no row`; #409: `layout`).
    pub fn missed(&mut self, why: &str, now: f64) -> io::Result<()> {
        let mut out = self.start(now);
        out.push(("why", json!(why)));
        self.line(&out)
    }

    /// Takes what read_row returned for a capture at time `now`.
    pub fn note(&mut self, row: Option<&Row>, now: f64) -> io::Result<()> {
        let Some(row) = row else {
            return self.missed("no row", now);
        };
        let mut out = self.start(now);
        if row.frame.is_some() {
            if row.raw != self.frame {
                self.frame = row.raw.clone();
                out.push(("frame", json!(row.raw.as_deref().map(hex))));
            }
        } else {
            out.push(("why", json!(row.why)));
            if let Some(raw) = &row.raw {
                out.push(("bad", json!(hex(raw))));
            }
        }
        if row.depth.is_some() {
            if row.depth != self.depth {
                self.depth = row.depth;
                out.push(("depth", json!(row.depth)));
            }
            if Some(row.levels) != self.levels {
                self.levels = Some(row.levels);
                out.push(("levels", json!(row.levels)));
            }
            if row.lanes != self.lanes {
                self.lanes = row.lanes;
                out.push(("lanes", json!(row.lanes)));
            }
        }
        if row.format >= 2 && row.depth.is_some() && Some(&row.more) != self.more.as_ref() {
            self.more = Some(row.more.clone());
            out.push(("more", json!(row.more)));
        }
        if let Some(palette) = &row.palette
            && !palette.is_empty()
            && Some(palette) != self.palette.as_ref()
        {
            (self.palette, self.ramp) = (Some(palette.clone()), None);
            out.push(("palette", json!(palette)));
        }
        // a ramp in place of a palette; each forgets the other, so a switch is always written
        if let Some(ramp) = &row.ramp
            && Some(&ramp.colours) != self.ramp.as_ref()
        {
            (self.ramp, self.palette) = (Some(ramp.colours.clone()), None);
            out.push(("ramp", json!(ramp.colours)));
        }
        self.line(&out)
    }
}
