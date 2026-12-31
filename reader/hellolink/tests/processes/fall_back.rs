//! `watch` on the screenshots' fall-back while it tries the capture tool again (review of #858): a
//! build that left a pipe's reader thread ends the watch, and no picture is taken while the game is
//! gone. A rig of its own: tests/processes/follow.rs is locked by its red commit (3ae1b29).

use hellolink::follow::{Halt, NoProcess, World, follow, parse_watch};
use hellolink::frames::Orders;
use std::cell::{Cell, RefCell};
use std::io;
use std::path::PathBuf;
use std::rc::Rc;
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};

type Clock = Rc<Cell<f64>>;
/// What was done, in order: ("build", "shot", "look" or "stream"; the clock; the game ran).
type Did = Rc<RefCell<Vec<(&'static str, f64, bool)>>>;

/// The seconds a build takes here.
const BUILD: f64 = 60.0;

/// A world on the test's clock, which ends at 9000 s. The game is gone while `gone` says so; the
/// n-th build, from 1, gives what `build` says; each capture gives nothing and is noted.
fn world(
    gone: impl Fn(f64) -> bool + Clone + 'static,
    build: impl Fn(u32) -> bool + 'static,
    find: bool,
) -> (World, Did) {
    let (clock, did): (Clock, Did) = (Rc::default(), Rc::default());
    let noted = |what: &'static str| {
        let (c, d, gone) = (clock.clone(), did.clone(), gone.clone());
        move || d.borrow_mut().push((what, c.get(), !gone(c.get())))
    };
    let (c1, c2, c3, c4) = (clock.clone(), clock.clone(), clock.clone(), clock.clone());
    let (built, shot) = (noted("build"), noted("shot"));
    let (look, window, stream) = (noted("look"), noted("look"), noted("stream"));
    let mut builds = 0;
    let world = World {
        now: Box::new(move || c1.get()),
        unix: Box::new(|| 0.0),
        sleep: Box::new(move |s| {
            c2.set(c2.get() + s);
            if c2.get() > 9000.0 {
                Err(Halt::Stop)
            } else {
                Ok(())
            }
        }),
        capture_tool: Box::new(move |_| {
            built();
            builds += 1;
            c3.set(c3.get() + BUILD);
            match build(builds) {
                true => Ok(PathBuf::from("tool")),
                false => Err("the build failed".into()),
            }
        }),
        locate: Box::new(move |_, _| {
            look();
            Err(Halt::Stop)
        }),
        window_look: Box::new(move |_, _, _, _| {
            window();
            Err(Halt::Stop)
        }),
        stream: Box::new(move |_, _| {
            stream();
            Box::new(NoProcess(std::iter::once(Err(Halt::Stop))))
        }),
        screencapture: Box::new(move |_| {
            shot();
            Ok(None)
        }),
        out: Box::new(io::sink()),
        err: Box::new(io::sink()),
        reader_left: || false,
        tell: Box::new(|_| {}),
        game: Box::new(move || Ok((!gone(c4.get())).then_some(1))),
        frames: Arc::new(Orders::default()),
        trade: Box::new(|_, _, _| {}),
        auras: Box::new(|_| {}),
        window_size: Box::new(|_| Ok(Some((1280, 200)))),
        restart_service: Box::new(|| Ok(())), // never a real replayd (#770)
        find,
    };
    (world, did)
}

fn watch(mut w: World) -> Result<(), String> {
    follow(&parse_watch(&["--json".into()]).unwrap(), &mut w)
}

fn times(did: &Did, what: &str) -> Vec<f64> {
    let did = did.borrow();
    let of = did.iter().filter(|d| d.0 == what);
    of.map(|d| d.1).collect()
}

#[test]
fn a_first_build_that_left_a_reader_thread_ends_the_watch() {
    let (mut w, did) = world(|_| false, |_| false, false);
    w.reader_left = || true;
    assert_eq!(watch(w), Err("the build failed".into()));
    assert!(times(&did, "shot").is_empty(), "no fall-back after it");
}

#[test]
fn a_later_build_that_left_a_reader_thread_ends_the_watch() {
    static LEFT: AtomicBool = AtomicBool::new(false);
    let build = |n| {
        LEFT.store(n >= 2, Ordering::SeqCst);
        false
    };
    let (mut w, did) = world(|_| false, build, false);
    w.reader_left = || LEFT.load(Ordering::SeqCst);
    assert_eq!(watch(w), Err("the build failed".into()));
    assert_eq!(times(&did, "build").len(), 2, "no third build");
}

/// The second build starts about 1860 s in; the game ends during it and is back 40 s after it.
fn gone_in_the_second_build(at: f64) -> bool {
    (1880.0..1960.0).contains(&at)
}

#[test]
fn a_game_that_ends_during_a_failed_build_gets_no_picture_until_it_is_back() {
    let (w, did) = world(gone_in_the_second_build, |_| false, false);
    assert_eq!(watch(w), Ok(()));
    let builds = times(&did, "build");
    assert!((1860.0..1862.0).contains(&builds[1]), "{builds:?}");
    let pictures = did
        .borrow()
        .iter()
        .all(|&(what, _, ran)| what == "build" || ran);
    assert!(pictures, "no picture while the game is gone");
    let shots = times(&did, "shot");
    let next = shots.iter().find(|&&at| at > builds[1]).unwrap();
    assert!(
        (1960.0..1970.0).contains(next),
        "screenshots again once it is back ({next})"
    );
}

#[test]
fn a_game_that_ends_during_a_good_build_gets_no_picture_until_it_is_back() {
    for find in [false, true] {
        let (w, did) = world(gone_in_the_second_build, |n| n == 2, find);
        assert_eq!(watch(w), Ok(()));
        let after: Vec<(&str, f64, bool)> = {
            let did = did.borrow();
            let last = did.iter().rposition(|d| d.0 == "build").unwrap();
            did[last + 1..].to_vec()
        };
        assert!(
            matches!(after[..], [("look", at, true)] if (1960.0..1970.0).contains(&at)),
            "find {find}: the stream's look is the first picture, once the game is back ({after:?})"
        );
    }
}
