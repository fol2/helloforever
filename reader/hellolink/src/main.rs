//! hellolink: the strip reader's commands.
//!
//!     hellolink rows [--step T] a.bmp b.bmp ...          each image's row, as JSON lines
//!     hellolink render cells.txt out.bmp [--scale S] [--dx X] [--dy Y] [--width W] [--height H]
//!     hellolink render-rows --scale S [--step T] a.txt b.txt ...   render each cells file, then rows
//!     hellolink watch [--json] [--fps N] [--addons DIR] [--serve PORT] [--capture TOOL]
//!                     [--remember FILE] [--record FILE] [--display]
//!     hellolink write ADDONS [TEXT | -] [--strip-session N] [--assist FILE | -]
//!     hellolink write ADDONS --way FILE | -              a waypoint for HelloLink to show (docs/STRIP.md, 12)
//!     hellolink assist --addons DIR [--reader URL] [--log FILE] [--history HELLOFOREVER.LUA]
//!     hellolink install ADDONS [--slots N]               HelloLink and its slots; the game closed
//!     hellolink install-reader [--to DIR] [--checkout DIR]   this program, outside any checkout
//!     hellolink package [--check] [--no-tests] [--root DIR]  check and zip a HelloForever release
//!     hellolink replay RECORD [--pulls DIR] [--plates DIR]   a `watch --record` file back into events (and pulls, plates)
//!     hellolink health RECORD FROM TO [--clock unix|t]    the strip's health over a span of a record (Unix s, or a run's t)
//!     hellolink depth [--levels 2,4,6,7] IMAGE...        the rows of `/hlink probe depth` in screenshots
//!     hellolink history HELLOFOREVER.LUA                 the saved data: each character's fights and usual times
//!
//! `rows` and `render` are those of tools/hellolink_strip.py; `render-rows` is that of
//! tests/render_rows.py. `watch` is that of tools/hellolink_strip.py. `write` is that of
//! tools/hellolink.py: it puts the slot file into every slot (docs/specs/115.md, section 6).
//! `assist` is tools/assistant.py: it
//! answers the player's questions with cards (section 7). `install` is that of
//! tools/hellolink.py, `install-reader` that of tools/install_reader.py (it installs this
//! program and the capture source), `package` tools/package.py.
#![forbid(unsafe_code)]

use hellolink::api::{Api, SEND_WAIT};
use hellolink::bitmap::{Bitmap, render};
use hellolink::capture;
use hellolink::follow::{WATCH_HELP, World, follow, live_stream, parse_watch};
use hellolink::rows::rows_of_images;
use hellolink::slots;
use hellolink::{install, package};
use std::collections::HashMap;
use std::fs;
use std::io::{self, BufReader, BufWriter, Write};
use std::num::IntErrorKind::{NegOverflow, PosOverflow};
use std::process::ExitCode;
use std::sync::Arc;
use std::time::Duration;

/// The options (`--name value` or `--name=value`) and the other arguments.
fn parse(args: &[String]) -> Result<(HashMap<String, String>, Vec<String>), String> {
    let (mut opts, mut rest) = (HashMap::new(), Vec::new());
    let mut it = args.iter();
    while let Some(a) = it.next() {
        match a.strip_prefix("--") {
            Some(name) => {
                let (name, value) = match name.split_once('=') {
                    Some((n, v)) => (n.to_string(), v.to_string()),
                    // as argparse: an option is not a value ("-" and "-7" are)
                    None => match it.next() {
                        Some(v) if !is_option(v) => (name.to_string(), v.clone()),
                        _ => return Err(format!("{a} needs a value")),
                    },
                };
                opts.insert(name, value);
            }
            None => rest.push(a.clone()),
        }
    }
    Ok((opts, rest))
}

/// True for a word argparse takes as an option: it starts with "-" and is neither "-" nor a
/// negative number.
fn is_option(word: &str) -> bool {
    // argparse's negative number: ^-\d+$|^-\d*\.\d+$
    let negative = word.strip_prefix('-').is_some_and(|n| {
        let (whole, part) = n.split_once('.').unwrap_or((n, ""));
        let digits = |d: &str| d.bytes().all(|b| b.is_ascii_digit());
        digits(whole)
            && digits(part)
            && (if n.contains('.') {
                !part.is_empty()
            } else {
                !whole.is_empty()
            })
    });
    word.len() > 1 && word.starts_with('-') && !negative
}

fn number<T: std::str::FromStr>(
    opts: &HashMap<String, String>,
    name: &str,
    default: Option<T>,
) -> Result<T, String> {
    match opts.get(name) {
        Some(v) => v
            .parse()
            .map_err(|_| format!("--{name}: not a number: {v}")),
        None => default.ok_or(format!("--{name} is required")),
    }
}

/// A leading `~/` as the home folder, as Python's expanduser().
fn expand_home(path: &str) -> std::path::PathBuf {
    match (path.strip_prefix("~/"), std::env::var_os("HOME")) {
        (Some(rest), Some(home)) => std::path::PathBuf::from(home).join(rest),
        _ => path.into(),
    }
}

fn read(path: &str) -> Result<Vec<u8>, String> {
    fs::read(path).map_err(|e| format!("{path}: {e}"))
}

/// The cells files drawn as tests/render_rows.py draws them: 2560 by 12 pixels.
fn rendered(scale: f64, cells: &[String]) -> Result<Vec<Bitmap>, String> {
    cells
        .iter()
        .map(|c| {
            let text = String::from_utf8(read(c)?).map_err(|e| format!("{c}: {e}"))?;
            Bitmap::new(&render(&text, scale, 0, 0, 2560, 12)?)
        })
        .collect()
}

fn run(args: &[String]) -> Result<(), String> {
    let usage = "usage: hellolink rows|render|render-rows|watch|write|assist|install|install-reader|package|replay|health|depth|history ... (see the source's head)";
    let (cmd, rest) = args.split_first().ok_or(usage)?;
    if cmd == "-h" || cmd == "--help" {
        println!("{usage}");
        return Ok(());
    }
    // `watch`'s first line: when this run started and which build (the program's real path, as the lock
    // takes it), so a log kept across restarts reads run by run. Straight to stderr, first, before the
    // lock's own warning; a failed write does not stop the start.
    if cmd == "watch" && !rest.iter().any(|a| a == "-h" || a == "--help") {
        let exe = std::env::current_exe()
            .ok()
            .map(|e| fs::canonicalize(&e).unwrap_or(e));
        let _ = writeln!(
            std::io::stderr(),
            "{}",
            install::start_line(chrono::Local::now(), exe.as_deref())
        );
    }
    // a reader or assistant run from an install holds its lock (install::hold_lock)
    let _lock = match (cmd == "watch" || cmd == "assist", std::env::current_exe()) {
        (true, Ok(exe)) => install::hold_lock(&exe)?,
        _ => None,
    };
    if cmd == "watch" {
        let args = parse_watch(rest)?;
        if args.help {
            print!("{WATCH_HELP}");
            return Ok(());
        }
        // Ctrl-C stops the capture and ends `watch` cleanly, as Python's KeyboardInterrupt
        capture::on_ctrl_c().map_err(|e| format!("Ctrl-C: {e}"))?;
        // the installed game's program, its real path (lsof gives that), from --addons, resolved
        // first (a relative `--addons AddOns` has no parents to climb; review of #351, round 4)
        let real = |p: &std::path::Path| std::fs::canonicalize(p).unwrap_or_else(|_| p.into());
        let program = args.addons.as_deref().map(real);
        let program = program
            .as_deref()
            .and_then(capture::game_program)
            .map(|p| real(&p));
        let from = match args.window() {
            true => capture::SearchFrom::Window,
            false => capture::SearchFrom::Displays,
        };
        let mut world = World::real(args.colour, from, program.clone());
        let api = match args.serve.filter(|&port| port != 0) {
            None => None,
            Some(port) => {
                let api = Arc::new(
                    // each /events client's join and end on stderr, a line each, from the first
                    // connection on, by a writer of their own that never holds a client
                    Api::start_noted(
                        port,
                        Duration::from_secs_f64(SEND_WAIT),
                        Some(Box::new(io::stderr())),
                    )
                    .map_err(|e| format!("--serve {port}: {e}"))?,
                );
                // through the World's writer thread: a stderr nobody reads does not hold the start;
                // one write, one line (the API's notes go to stderr through a writer of their own)
                let line = format!(
                    "the local API is at http://127.0.0.1:{} (GET /state, GET /events)\n",
                    api.port
                );
                world
                    .err
                    .write_all(line.as_bytes())
                    .map_err(|e| format!("stderr: {e}"))?;
                if let Some(path) = &args.names {
                    api.keep_names(path)?;
                }
                world.frames = Arc::clone(&api.orders); // the frames order (#377)
                // the stream keeps a frame's raw bytes only while GET /band asks (#409)
                world.stream = live_stream(api.orders.want());
                // a start is refused while the game does not run, before any manifest (#409)
                api.orders.set_game(Box::new(move || {
                    capture::game_runs_for(program.as_deref()) == Ok(true)
                }));
                let told = Arc::clone(&api);
                world.tell = Box::new(move |event| told.tell(event));
                let told = Arc::clone(&api);
                world.trade =
                    Box::new(move |trade, scan, owned| told.tell_trade(trade, scan, owned));
                let told = Arc::clone(&api);
                world.auras = Box::new(move |auras| told.tell_auras(auras));
                // each clock read of the follow loop is its beat in /state (docs/STRIP.md,
                // section 10): a supervisor tells a loop that stopped from a slow start
                let told = Arc::clone(&api);
                let mut now = std::mem::replace(&mut world.now, Box::new(|| 0.0));
                world.now = Box::new(move || {
                    told.beat();
                    now()
                });
                Some(api)
            }
        };
        let done = follow(&args, &mut world);
        drop(world); // its `tell` holds the API too
        drop(api); // closed: its clients told to leave, its port free
        return done;
    }
    if cmd == "write" {
        return write(rest);
    }
    if cmd == "built-from" {
        // what this program is built from, for `install-reader`'s check of its copy
        println!("{}", install::BUILT_FROM);
        return Ok(());
    }
    if cmd == "install-reader" {
        let (opts, rest) = parse(rest)?;
        if !rest.is_empty() || opts.keys().any(|k| k != "to" && k != "checkout") {
            return Err("usage: hellolink install-reader [--to DIR] [--checkout DIR]".into());
        }
        let to = match opts.get("to") {
            Some(to) => expand_home(to),
            None => install::default_folder()?,
        };
        let checkout = opts
            .get("checkout")
            .map_or(install::CHECKOUT, String::as_str);
        let exe = std::env::current_exe().map_err(|e| format!("this program: {e}"))?;
        let done = install::install_reader(&to, checkout.as_ref(), &exe, install::BUILT_FROM)?;
        println!("install-reader: {done}");
        return Ok(());
    }
    if cmd == "package" {
        let flags = ["--check", "--no-tests"];
        let (given, rest): (Vec<String>, Vec<String>) = rest
            .iter()
            .cloned()
            .partition(|a| flags.contains(&a.as_str()));
        let (opts, rest) = parse(&rest)?;
        if !rest.is_empty() || opts.keys().any(|k| k != "root") {
            return Err("usage: hellolink package [--check] [--no-tests] [--root DIR]".into());
        }
        let root = opts.get("root").map_or(install::CHECKOUT, String::as_str);
        let has = |f: &str| given.iter().any(|g| g == f);
        let output = match has("--check") {
            true => package::Output::CheckOnly,
            false => package::Output::Zip,
        };
        let tests = match has("--no-tests") {
            true => package::Tests::Skip,
            false => package::Tests::Run,
        };
        let mut say = |line: String| println!("{line}");
        return package::package(root.as_ref(), output, tests, &mut say);
    }
    if cmd == "install" {
        let (opts, rest) = parse(rest)?;
        let ([addons], true) = (&rest[..], opts.keys().all(|k| k == "slots")) else {
            return Err("usage: hellolink install ADDONS [--slots N]".into());
        };
        let n = match opts.get("slots") {
            None => 200,
            // a whole number too big for i64 is out of range, as in Python
            Some(v) => match v.trim().parse::<i64>() {
                Ok(n) => n,
                Err(e) if matches!(e.kind(), PosOverflow | NegOverflow) => 0,
                Err(_) => {
                    return Err(format!(
                        "install: argument --slots: invalid int value: {v:?}"
                    ));
                }
            },
        };
        let slots_n = match usize::try_from(n) {
            Ok(slots_n @ 1..=999) => slots_n,
            _ => return Err("--slots must be 1 to 999".into()),
        };
        slots::install(addons.as_ref(), slots_n)?;
        println!(
            "installed HelloLink and {n} slots in {}",
            slots::python_path(addons)
        );
        return Ok(());
    }
    if cmd == "assist" {
        let (opts, rest) = parse(rest)?;
        let usage = "usage: hellolink assist --addons DIR [--reader URL] [--log FILE] [--history HELLOFOREVER.LUA]";
        if !rest.is_empty()
            || opts
                .keys()
                .any(|k| !["addons", "reader", "log", "history"].contains(&k.as_str()))
        {
            return Err(usage.into());
        }
        let addons = opts.get("addons").ok_or(usage)?;
        let reader = opts
            .get("reader")
            .map_or("http://127.0.0.1:8787", |r| r.trim_end_matches('/'));
        let log = opts.get("log").map(std::path::Path::new);
        let history = opts.get("history").map(std::path::Path::new);
        return hellolink::assistant::run(
            addons.as_ref(),
            reader,
            log,
            history,
            &Default::default(),
        );
    }
    let (opts, files) = parse(rest)?;
    let out = &mut BufWriter::new(io::stdout().lock());
    let io = |e: io::Error| e.to_string();
    match cmd.as_str() {
        "rows" if !files.is_empty() => {
            let images: Vec<Bitmap> = files
                .iter()
                .map(|f| Bitmap::new(&read(f)?))
                .collect::<Result<_, String>>()?;
            rows_of_images(&images, number(&opts, "step", Some(0.1))?, out).map_err(io)
        }
        "render" if files.len() == 2 => {
            let text =
                String::from_utf8(read(&files[0])?).map_err(|e| format!("{}: {e}", files[0]))?;
            let bmp = render(
                &text,
                number(&opts, "scale", Some(1.0))?,
                number(&opts, "dx", Some(0))?,
                number(&opts, "dy", Some(0))?,
                number(&opts, "width", Some(800))?,
                number(&opts, "height", Some(300))?,
            )?;
            fs::write(&files[1], bmp).map_err(|e| format!("{}: {e}", files[1]))
        }
        "render-rows" if !files.is_empty() => {
            let images = rendered(number(&opts, "scale", None)?, &files)?;
            rows_of_images(&images, number(&opts, "step", Some(0.1))?, out).map_err(io)
        }
        "depth" if !files.is_empty() => {
            if let Some(bad) = opts.keys().find(|k| *k != "levels") {
                return Err(format!("depth: unrecognized argument: --{bad}"));
            }
            // `--levels 2,4,6,7`: a list of levels, rising, two at least
            let given = match opts.get("levels") {
                None => None,
                Some(v) => {
                    let bad = || format!("--levels {v}: rising levels, two at least, as 2,4,6,7");
                    let set = v
                        .split(',')
                        .map(|k| k.parse::<u32>().map_err(|_| bad()))
                        .collect::<Result<Vec<_>, _>>()?;
                    if set.len() < 2 || set.windows(2).any(|w| w[0] >= w[1]) {
                        return Err(bad());
                    }
                    Some(set)
                }
            };
            let measure = |m: hellolink::depth::Measure| {
                serde_json::json!({"levels": m.levels, "pattern": m.pattern, "wrong": m.wrong,
                    "rampWrong": m.ramp_wrong, "gap": m.gap, "leak": m.leak})
            };
            let mut found = false;
            for f in &files {
                let bmp = Bitmap::new(&read(f)?).map_err(|e| format!("{f}: {e}"))?;
                let line = match hellolink::depth::probe_depth(&bmp) {
                    Some(d) => {
                        found = true;
                        let all = d.measure(&(0..d.levels).collect::<Vec<_>>());
                        let floors: Vec<_> = (1..)
                            .zip(d.floors())
                            .map(|(f, m)| {
                                let mut j = measure(m);
                                j["floor"] = f.into();
                                j
                            })
                            .collect();
                        // a list with a level this image does not draw gives null
                        let given = given
                            .as_ref()
                            .filter(|s| s.iter().all(|&k| k < d.levels))
                            .map(|s| measure(d.measure(s)));
                        serde_json::json!({"image": f, "levels": d.levels, "px": d.px,
                            "wrong": d.wrong, "of": d.of, "apart": d.apart,
                            "bits": 3.0 * f64::from(d.levels).log2(), "lines": d.lines,
                            "wrongByLine": d.wrong_by_line, "rampWrong": all.ramp_wrong,
                            "gap": all.gap, "leak": all.leak, "floors": floors, "given": given})
                    }
                    None => serde_json::json!({"image": f, "row": false}),
                };
                writeln!(out, "{}", hellolink::rows::dumps(&line)).map_err(io)?;
            }
            if found {
                Ok(())
            } else {
                Err("no row of /hlink probe depth in any image".into())
            }
        }
        // docs/specs/398.md: the strip's health over a span of a record
        "health" if files.len() == 3 && opts.keys().all(|k| k == "clock") => {
            let clock = match opts.get("clock").map(String::as_str) {
                None | Some("unix") => hellolink::health::Clock::Unix,
                Some("t") => hellolink::health::Clock::T,
                Some(c) => return Err(format!("--clock unix or t, not {c}")),
            };
            let num = |s: &str| s.parse::<f64>().map_err(|_| format!("not a number: {s}"));
            let record = fs::read_to_string(&files[0]).map_err(|e| format!("{}: {e}", files[0]))?;
            let got = hellolink::health::health(&record, num(&files[1])?, num(&files[2])?, clock)
                .map_err(|e| format!("{}: {e}", files[0]))?;
            writeln!(out, "{}", hellolink::rows::dumps(&got)).map_err(io)
        }
        "history" if files.len() == 1 && opts.is_empty() => {
            let h = hellolink::history::read(files[0].as_ref())?;
            writeln!(out, "{}", h.summary()).map_err(io)
        }
        "replay" if files.len() == 1 && opts.keys().all(|k| k == "pulls" || k == "plates") => {
            let file = fs::File::open(&files[0]).map_err(|e| format!("{}: {e}", files[0]))?;
            if opts.is_empty() {
                return hellolink::replay::replay(BufReader::new(file), out)
                    .map_err(|e| format!("{}: {e}", files[0]));
            }
            // --pulls DIR (docs/PULLS.md), --plates DIR (docs/PLATES.md): the events as without
            // them, and the lines appended to DIR
            let mut events = vec![];
            hellolink::replay::replay(BufReader::new(file), &mut events)
                .map_err(|e| format!("{}: {e}", files[0]))?;
            out.write_all(&events).map_err(io)?;
            if let Some(dir) = opts.get("pulls") {
                let dir = expand_home(dir);
                for line in hellolink::pulls::from_replay(&events, install::BUILT_FROM)? {
                    hellolink::pulls::append(&dir, &line)
                        .map_err(|e| format!("--pulls {}: {e}", dir.display()))?;
                }
            }
            if let Some(dir) = opts.get("plates") {
                let dir = expand_home(dir);
                for line in hellolink::plates::from_replay(&events)? {
                    hellolink::pulls::append(&dir, &line)
                        .map_err(|e| format!("--plates {}: {e}", dir.display()))?;
                }
            }
            Ok(())
        }
        _ => Err(usage.into()),
    }?;
    out.flush().map_err(io)
}

/// The JSON of a file, or of stdin for `-`.
fn json_from(from: &str) -> Result<serde_json::Value, String> {
    let raw = if from == "-" {
        io::read_to_string(io::stdin())
    } else {
        fs::read_to_string(from)
    };
    serde_json::from_str(&raw.map_err(|e| e.to_string())?).map_err(|e| e.to_string())
}

/// `hellolink write ADDONS [TEXT | -] [--strip-session N] [--assist FILE | -]`, or
/// `hellolink write ADDONS --way FILE | -`.
fn write(args: &[String]) -> Result<(), String> {
    let usage = "usage: hellolink write ADDONS [TEXT | -] [--strip-session N] [--assist FILE | -] \
                 | ADDONS --way FILE | -";
    let (opts, rest) = parse(args)?;
    let ([addons] | [addons, _]) = &rest[..] else {
        return Err(usage.into());
    };
    if let Some(bad) = opts
        .keys()
        .find(|k| !["strip-session", "assist", "way"].contains(&k.as_str()))
    {
        return Err(format!("write: unrecognized argument: --{bad}"));
    }
    let text = rest.get(1);
    if let Some(from) = opts.get("way") {
        if text.is_some() || opts.len() > 1 {
            return Err("--way is written by itself".into());
        }
        let way = json_from(from)
            .and_then(|way| slots::check_way(&way))
            .map_err(|e| format!("--way: {e}"))?;
        let done = slots::write_way(addons.as_ref(), way)?;
        println!("wrote {} bytes to {} slots", done.bytes, done.slots);
        return Ok(());
    }
    let strip =
        match opts.get("strip-session") {
            None => None,
            Some(v) => Some(v.parse::<i64>().map_err(|_| {
                format!("write: argument --strip-session: invalid int value: {v:?}")
            })?),
        };
    let assist = opts.get("assist");
    if text.is_none() && strip.is_none() && assist.is_none() {
        return Err("nothing to write: give a text, --strip-session or --assist".into());
    }
    if text.is_some_and(|t| t == "-") && assist.is_some_and(|a| a == "-") {
        return Err("only one of the text and --assist can come from stdin".into());
    }
    let assist = match assist {
        None => None,
        Some(from) => {
            let set = json_from(from).and_then(|set| slots::check_assist(&set));
            Some(set.map_err(|e| format!("--assist: {e}"))?)
        }
    };
    let text = match text {
        Some(t) if t == "-" => Some(io::read_to_string(io::stdin()).map_err(|e| e.to_string())?),
        t => t.cloned(),
    };
    // `--strip-session` asks for 3 bits, as before
    let strip = strip.map(|session| (session, 3));
    let done = slots::write(addons.as_ref(), text.as_deref(), strip, assist)?;
    println!("wrote {} bytes to {} slots", done.bytes, done.slots);
    Ok(())
}

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    match run(&args) {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            // A stderr nobody reads (its pipe full) must not keep the process: the line gets
            // STOP_WAIT, then the exit.
            let (said, done) = std::sync::mpsc::channel();
            std::thread::spawn(move || {
                eprintln!("hellolink: {e}");
                let _ = said.send(());
            });
            let _ = done.recv_timeout(std::time::Duration::from_secs_f64(capture::STOP_WAIT));
            ExitCode::FAILURE
        }
    }
}
