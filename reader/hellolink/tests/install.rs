//! The installers and the release packer of step 3b against the Python tools: `install` (the
//! slots) against tools/hellolink.py install, `install-reader` against the checks of
//! tests/install_reader_test.py, `package` against tools/package.py.
//! A test program of its own: these scan every process (`ps`, `lsof`) and start many, so they
//! run after `processes`, not beside its clock-bound tests.
#![expect(
    clippy::unwrap_used,
    clippy::cast_possible_truncation,
    reason = "a test program: a failed unwrap in a helper is the test's failure (clippy.toml's allow-*-in-tests reaches #[test] functions only), and each cast makes a small test value"
)]

#[path = "common/mod.rs"]
mod common;

use hellolink::capture::{CAPTURE_SOURCE, build_capture, capture_source};
use hellolink::slots::install_from;
use std::collections::BTreeMap;
use std::fs;
use std::os::unix::fs::PermissionsExt;
use std::os::unix::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Output};
use std::time::{Duration, UNIX_EPOCH};

const READER: &str = env!("CARGO_BIN_EXE_hellolink");
/// Every file under a folder: its bytes and mode.
type Tree = BTreeMap<String, (Vec<u8>, u32)>;
/// A labelled change to a folder.
type Change<'a> = (&'a str, Box<dyn Fn(&Path) + 'a>);
const REPO: &str = concat!(env!("CARGO_MANIFEST_DIR"), "/../..");

fn folder(name: &str) -> PathBuf {
    let dir = Path::new(env!("CARGO_TARGET_TMPDIR")).join(format!("install-{name}"));
    let _ = fs::remove_dir_all(&dir);
    fs::create_dir_all(&dir).unwrap();
    dir.canonicalize().unwrap()
}

/// A command's output, with a limit: a test never waits without one (a hang would cost CI's
/// whole job). The command runs as a process group of its own, killed whole at the limit, and
/// the test fails with its name.
trait Limited {
    fn limited(&mut self) -> Output;
}

impl Limited for Command {
    #[expect(
        clippy::panic,
        reason = "a helper of tests: its panic is the test's failure"
    )]
    fn limited(&mut self) -> Output {
        let shown = format!("{self:?}");
        let child = self
            .stdin(std::process::Stdio::null())
            .stdout(std::process::Stdio::piped())
            .stderr(std::process::Stdio::piped())
            .process_group(0)
            .spawn()
            .unwrap();
        let group = format!("-{}", child.id());
        let (tx, rx) = std::sync::mpsc::channel();
        std::thread::spawn(move || {
            let _ = tx.send(child.wait_with_output());
        });
        match rx.recv_timeout(Duration::from_secs(60)) {
            Ok(out) => out.unwrap(),
            Err(_) => {
                // the whole group: a child of the command (an installer under a shell) goes too
                let _ = Command::new("kill").args(["-9", "--", &group]).status();
                panic!("no end in 60 s: {shown}");
            }
        }
    }
}

fn run(program: &str, args: &[&str], env: &[(&str, &str)]) -> Output {
    Command::new(program)
        .args(args)
        .envs(env.iter().copied())
        .limited()
}

fn text(b: &[u8]) -> String {
    String::from_utf8_lossy(b).into_owned()
}

/// Every file under `dir`: its bytes and mode.
fn tree(dir: &Path) -> Tree {
    let mut out = BTreeMap::new();
    let mut todo = vec![dir.to_path_buf()];
    while let Some(d) = todo.pop() {
        for e in fs::read_dir(&d).unwrap() {
            let p = e.unwrap().path();
            if p.is_dir() {
                todo.push(p);
            } else {
                let mode = fs::metadata(&p).unwrap().permissions().mode() & 0o777;
                let name = p.strip_prefix(dir).unwrap().to_string_lossy().into_owned();
                // a file that cannot be read stands for itself by the error
                out.insert(
                    name,
                    (
                        fs::read(&p).unwrap_or_else(|e| e.to_string().into_bytes()),
                        mode,
                    ),
                );
            }
        }
    }
    out
}

// ---- install: the slots ----

#[test]
fn the_slot_install_is_the_python_install() {
    let rs = folder("slots-rs");
    // an earlier install with a text, then a new one over it, as a player's folder has
    fs::create_dir_all(rs.join("addons/HelloLink_S002")).unwrap();
    fs::write(
        rs.join("addons/HelloLink_S002/Inbox.lua"),
        "HelloLink_Inbox = { seq = 5, text = \"old\", slots = 2 }\n",
    )
    .unwrap();
    fs::write(rs.join("addons/HelloLink_S002/.parts.json"), "{\"seq\": 5}").unwrap();
    // `./addons/` is written back as Python writes a path
    let done = Command::new(READER)
        .args(["install", "./addons/", "--slots", "3"])
        .current_dir(&rs)
        .limited();
    assert!(done.status.success(), "{}", text(&done.stderr));
    assert_eq!(
        text(&done.stdout),
        "installed HelloLink and 3 slots in addons\n"
    );
    // What tools/hellolink.py install made (seen 20 Nov 2026, umask 022, before #195 step 3c
    // deleted it): the addon as its source, each slot's TOC and Inbox.lua, the kept
    // .parts.json; Inbox.lua 0600, the TOCs and .parts.json as the umask gives (0644 under 022).
    let a = tree(&rs.join("addons"));
    let source = tree(&Path::new(REPO).join("HelloLink"));
    // 0644 under umask 022: a file made here says what the umask gives
    fs::write(rs.join("control"), "").unwrap();
    let made = fs::metadata(rs.join("control"))
        .unwrap()
        .permissions()
        .mode()
        & 0o777;
    let mut want: Vec<(String, u32)> = source
        .iter()
        .map(|(n, (_, m))| (format!("HelloLink/{n}"), *m))
        .collect();
    for i in 1..=3 {
        let s = format!("HelloLink_S{i:03}");
        want.push((format!("{s}/{s}.toc"), made));
        want.push((format!("{s}/Inbox.lua"), 0o600));
    }
    want.push(("HelloLink_S002/.parts.json".into(), made));
    want.sort();
    let got: Vec<(String, u32)> = a.iter().map(|(n, (_, m))| (n.clone(), *m)).collect();
    assert_eq!(got, want, "the files and modes of the Python install");
    for (n, (bytes, _)) in &source {
        assert_eq!(
            &a[&format!("HelloLink/{n}")].0,
            bytes,
            "HelloLink/{n}: as its source"
        );
    }
    // written out by hand from tools/hellolink.py
    for i in 1..=3 {
        let s = format!("HelloLink_S{i:03}");
        assert_eq!(
            a[&format!("{s}/{s}.toc")].0,
            format!("## Interface: 16001\n## Title: HelloLink slot {i:03}\n## LoadOnDemand: 1\n## Group: HelloLink\n\nInbox.lua\n").into_bytes(),
            "{s}'s TOC"
        );
        assert_eq!(
            a[&format!("{s}/Inbox.lua")].0,
            b"HelloLink_Inbox = { seq = 0, text = \"\", slots = 3 }\n",
            "{s}'s Inbox.lua"
        );
    }
    assert_eq!(a["HelloLink_S002/.parts.json"].0, b"{\"seq\": 5}");
}

#[test]
fn the_slot_counts_the_install_refuses() {
    let dir = folder("slots-refused");
    let at =
        |program: &str, args: &[&str]| Command::new(program).args(args).current_dir(&dir).limited();
    for n in ["0", "1000", "-7", "18446744073709551616"] {
        let rs = at(READER, &["install", "addons", "--slots", n]);
        assert_eq!(rs.status.code(), Some(1), "{n}");
        assert_eq!(
            text(&rs.stderr),
            "hellolink: --slots must be 1 to 999\n",
            "{n}"
        );
    }
    assert!(!dir.join("addons").exists());
    let bad = at(READER, &["install", "addons", "--slots", "x"]);
    assert_eq!(
        text(&bad.stderr),
        "hellolink: install: argument --slots: invalid int value: \"x\"\n"
    );
}

#[test]
fn a_slot_install_onto_its_own_source_changes_nothing() {
    // AddOns/HelloLink a link to the source (as a checkout linked into the game): every file
    // would be copied onto itself, and emptied
    let base = folder("slots-same");
    let source = base.join("HelloLink");
    fs::create_dir(&source).unwrap();
    fs::write(source.join("HelloLink.toc"), "## Title: HelloLink\n").unwrap();
    fs::write(source.join("HelloLink.lua"), "-- the code\n").unwrap();
    let addons = base.join("AddOns");
    fs::create_dir(&addons).unwrap();
    std::os::unix::fs::symlink(&source, addons.join("HelloLink")).unwrap();
    let before = tree(&source);
    let done = install_from(&source, &addons, 2);
    assert!(
        done.as_ref()
            .is_err_and(|e| e.contains("are the same file")),
        "{done:?}"
    );
    assert!(tree(&source) == before, "the source is untouched");
    assert_eq!(names(&addons), ["HelloLink"], "no slot is made");
}

// ---- install-reader ----

fn git(repo: &Path, args: &[&str]) -> String {
    let out = Command::new("git").arg("-C").arg(repo).args(args).limited();
    assert!(out.status.success(), "git {args:?}: {}", text(&out.stderr));
    text(&out.stdout).trim().to_string()
}

fn commit(repo: &Path, message: &str) {
    git(
        repo,
        &[
            "-c",
            "user.name=t",
            "-c",
            "user.email=t@example.invalid",
            "commit",
            "-qam",
            message,
        ],
    );
}

fn install_reader(to: &Path, checkout: Option<&Path>, env: &[(&str, &str)]) -> Output {
    let mut args = vec!["install-reader", "--to", to.to_str().unwrap()];
    if let Some(c) = checkout {
        args.extend(["--checkout", c.to_str().unwrap()]);
    }
    run(READER, &args, env)
}

fn names(dir: &Path) -> Vec<String> {
    let mut n: Vec<String> = fs::read_dir(dir)
        .unwrap()
        .map(|e| e.unwrap().file_name().to_string_lossy().into_owned())
        .collect();
    n.sort();
    n
}

fn copy_tree(from: &Path, to: &Path) {
    fs::create_dir_all(to).unwrap();
    for e in fs::read_dir(from).unwrap() {
        let p = e.unwrap().path();
        let dst = to.join(p.file_name().unwrap());
        if p.is_dir() {
            copy_tree(&p, &dst);
        } else {
            fs::copy(&p, &dst).unwrap();
        }
    }
}

/// A git checkout of its own with the files this program is built from (as they are here) and
/// the capture source, its old copy dated 1 Jan 2000.
fn other_checkout(base: &Path) -> PathBuf {
    let repo = base.join("repo");
    for f in [
        "reader/Cargo.toml",
        "reader/Cargo.lock",
        "reader/hellolink/Cargo.toml",
        "reader/hellolink/build.rs",
        "tools/strip_capture.swift",
    ] {
        fs::create_dir_all(repo.join(f).parent().unwrap()).unwrap();
        fs::copy(Path::new(REPO).join(f), repo.join(f)).unwrap();
    }
    copy_tree(
        &Path::new(REPO).join("reader/hellolink/src"),
        &repo.join("reader/hellolink/src"),
    );
    git(&repo, &["init", "-q"]);
    git(&repo, &["add", "."]);
    commit(&repo, "reader");
    fs::File::options()
        .write(true)
        .open(repo.join("tools/strip_capture.swift"))
        .unwrap()
        .set_modified(UNIX_EPOCH + Duration::from_secs(946_684_800))
        .unwrap();
    repo
}

/// Every file under `dir` with its bytes, and the names beside `dir`.
fn state(dir: &Path) -> (Tree, Vec<String>) {
    (tree(dir), names(dir.parent().unwrap()))
}

#[test]
fn the_reader_installs_outside_any_checkout() {
    // from a checkout of the files as they are (not this repository's commit, so that a
    // change to them, as a mutation run makes, is still the program's own)
    let base = folder("reader");
    let repo = other_checkout(&base);
    let to = base.join("Support/reader");
    let done = install_reader(&to, Some(&repo), &[]);
    assert!(done.status.success(), "{}", text(&done.stderr));
    let head = git(&repo, &["rev-parse", "HEAD"]);
    assert_eq!(
        text(&done.stdout),
        format!(
            "install-reader: {} installed in {}; start the reader from there\n",
            &head[..7],
            to.display()
        )
    );
    assert_eq!(names(&to), ["VERSION", "hellolink", "strip_capture.swift"]);
    assert_eq!(
        fs::read(to.join("hellolink")).unwrap(),
        fs::read(READER).unwrap()
    );
    let committed = git(&repo, &["show", "HEAD:tools/strip_capture.swift"]);
    assert_eq!(
        fs::read_to_string(to.join("strip_capture.swift"))
            .unwrap()
            .trim(),
        committed
    );
    assert_eq!(
        fs::read_to_string(to.join("VERSION")).unwrap(),
        format!("{head}\n")
    );
    // the installed program runs, and builds the capture tool from the source beside it
    let helped = run(to.join("hellolink").to_str().unwrap(), &["--help"], &[]);
    assert!(helped.status.success() && text(&helped.stdout).contains("install-reader"));
    assert_eq!(
        capture_source(Some(&to.join("hellolink"))),
        to.join("strip_capture.swift")
    );
    assert_eq!(
        capture_source(Some(Path::new(READER))),
        PathBuf::from(CAPTURE_SOURCE)
    );

    // a second install: the first is kept beside it, whole, never deleted; no temporary
    // folder is left; the lock file stays
    let again = install_reader(&to, Some(&repo), &[]);
    assert!(again.status.success(), "{}", text(&again.stderr));
    let previous = base.join("Support/reader-previous-1");
    assert!(text(&again.stdout).contains(&format!(
        "the earlier install is kept in {}",
        previous.display()
    )));
    assert_eq!(names(&to), ["VERSION", "hellolink", "strip_capture.swift"]);
    assert_eq!(
        names(&previous),
        ["VERSION", "hellolink", "strip_capture.swift"]
    );
    assert_eq!(
        names(&base.join("Support")),
        [".reader.lock", "reader", "reader-previous-1"]
    );
}

#[test]
fn the_default_checkout_is_the_one_built_from() {
    // no --checkout: this repository, whose HEAD this program is built from
    let base = folder("reader-default");
    let to = base.join("reader");
    let done = install_reader(&to, None, &[]);
    assert!(done.status.success(), "{}", text(&done.stderr));
    let head = git(Path::new(REPO), &["rev-parse", "HEAD"]);
    assert_eq!(
        fs::read_to_string(to.join("VERSION")).unwrap(),
        format!("{head}\n")
    );
}

#[test]
fn an_install_from_another_checkout_takes_the_commits_files() {
    let base = folder("reader-other");
    let repo = other_checkout(&base);
    // a commit that changes only the tests' own programs (src/bin) is still this program's
    let helper = repo.join("reader/hellolink/src/bin/fake_capture.rs");
    let was = fs::read(&helper).unwrap();
    fs::write(&helper, [&was[..], b"// a test helper changed\n"].concat()).unwrap();
    commit(&repo, "helper");
    // a change not committed: the program is still built from the commit, and the install
    // takes the commit's capture source, not the working tree's
    let swift = repo.join("tools/strip_capture.swift");
    let committed = fs::read(&swift).unwrap();
    fs::write(&swift, b"// not committed\n").unwrap();
    let to = base.join("other/reader");
    let done = install_reader(&to, Some(&repo), &[]);
    assert!(done.status.success(), "{}", text(&done.stderr));
    assert_eq!(
        fs::read_to_string(to.join("VERSION")).unwrap().trim(),
        git(&repo, &["rev-parse", "HEAD"])
    );
    assert_eq!(fs::read(to.join("strip_capture.swift")).unwrap(), committed);
    // a new file, so a new time
    let copied = fs::metadata(to.join("strip_capture.swift"))
        .unwrap()
        .modified()
        .unwrap();
    assert!(copied > UNIX_EPOCH + Duration::from_secs(946_684_800 + 86_400));
}

#[test]
fn the_capture_tool_is_built_once_for_each_source() {
    let base = folder("capture-cache");
    // a stand-in for swiftc: counts its runs; the tool it makes holds the source it was given
    let log = base.join("runs");
    let fake = base.join("swiftc");
    let script = format!(
        "#!/bin/sh\necho \"$4\" >> '{}'\ngrep -q fail \"$4\" && exit 1\ncat \"$4\" > \"$6\"\n",
        log.display()
    );
    common::executable(&fake, &script);
    let fake = fake.to_str().unwrap();
    let source = base.join("strip_capture.swift");
    let cache = base.join("cache");
    let runs = || fs::read_to_string(&log).map_or(0, |s| s.lines().count());
    let build = |text: &str| {
        fs::write(&source, text).unwrap();
        build_capture(&cache, &source, fake)
    };
    let tool_a = build("source A").unwrap();
    assert_eq!(fs::read_to_string(&tool_a).unwrap(), "source A");
    // the same path with other bytes (a branch switch): another tool
    let tool_b = build("source B").unwrap();
    assert_ne!(tool_a, tool_b);
    assert_eq!(fs::read_to_string(&tool_b).unwrap(), "source B");
    // A again, though B's tool is newer: A's own tool, not built again
    assert_eq!(build("source A").unwrap(), tool_a);
    assert_eq!(fs::read_to_string(&tool_a).unwrap(), "source A");
    assert_eq!(runs(), 2);
    // the compiler reads a copy of the bytes the name is made from, never the source itself
    let given = fs::read_to_string(&log).unwrap();
    assert!(!given.lines().any(|l| Path::new(l) == source), "{given}");
    // a build that fails leaves nothing: no tool under the name, no copy of the source
    assert!(build("source fail").is_err());
    assert_eq!(names(&cache).len(), 2, "{:?}", names(&cache));
}

#[test]
fn the_reader_install_refuses_and_changes_nothing() {
    let base = folder("reader-refused");
    let repo = other_checkout(&base);
    let to = base.join("Support/reader");
    let first = install_reader(&to, Some(&repo), &[]);
    assert!(first.status.success(), "{}", text(&first.stderr));
    let refused =
        |why: &str, to: &Path, checkout: Option<&Path>, env: &[(&str, &str)], needle: &str| {
            let before = state(to);
            let done = install_reader(to, checkout, env);
            assert_eq!(done.status.code(), Some(1), "{why}: {}", text(&done.stderr));
            assert!(
                text(&done.stderr).contains(needle),
                "{why}: {}",
                text(&done.stderr)
            );
            assert!(state(to) == before, "{why}: something changed");
        };
    // the program was not built from the commit
    let source = repo.join("reader/hellolink/src/strip1.rs");
    let was = fs::read(&source).unwrap();
    fs::write(&source, [&was[..], b"// committed later\n"].concat()).unwrap();
    commit(&repo, "a change");
    refused(
        "another commit",
        &to,
        Some(&repo),
        &[],
        "was not built from",
    );
    fs::write(&source, &was).unwrap();
    commit(&repo, "back");
    // the commit lacks an input: the lock file left in the working tree
    git(&repo, &["rm", "-q", "--cached", "reader/Cargo.lock"]);
    commit(&repo, "no lock");
    refused(
        "no lock file",
        &to,
        Some(&repo),
        &[],
        "lacks reader/Cargo.lock",
    );
    git(&repo, &["add", "reader/Cargo.lock"]);
    commit(&repo, "lock");
    // the commit lacks the build script
    git(
        &repo,
        &["rm", "-q", "--cached", "reader/hellolink/build.rs"],
    );
    commit(&repo, "no build script");
    refused(
        "no build script",
        &to,
        Some(&repo),
        &[],
        "lacks reader/hellolink/build.rs",
    );
    git(&repo, &["add", "reader/hellolink/build.rs"]);
    commit(&repo, "build script");
    // a copied program not built from the commit (a build replaced the file meanwhile)
    let stand_in = base.join("stand-in");
    common::executable(&stand_in, "#!/bin/sh\necho 0000000000000000\n");
    let before = state(&to);
    let done =
        hellolink::install::install_reader(&to, &repo, &stand_in, hellolink::install::BUILT_FROM);
    assert!(
        done.as_ref()
            .is_err_and(|e| e.contains("was not built from")),
        "{done:?}"
    );
    assert!(state(&to) == before);
    // A stand-in for the copied program: when the install asks it what it was built from, it
    // runs `act` on the folder first (something that happens while the install runs), then
    // gives the right answer.
    let acting = |act: &str| {
        let program = base.join("acting");
        common::executable(
            &program,
            &format!(
                "#!/bin/sh\nto='{}'\n{act}\necho {}\n",
                to.display(),
                hellolink::install::BUILT_FROM
            ),
        );
        hellolink::install::install_reader(&to, &repo, &program, hellolink::install::BUILT_FROM)
    };
    // a file that comes into the folder while the install runs is never deleted: it is in the
    // earlier install, which is kept
    let done = acting("echo mine > \"$to/notes.txt\"");
    assert!(done.is_ok(), "{done:?}");
    let kept = base.join("Support/reader-previous-1");
    assert_eq!(
        fs::read_to_string(kept.join("notes.txt")).unwrap(),
        "mine\n"
    );
    assert_eq!(names(&to), ["VERSION", "hellolink", "strip_capture.swift"]);
    let installed = to.join("hellolink");
    fs::copy(READER, &installed).unwrap(); // the stand-in was installed; put the program back
    // a folder put in place of the install while it runs is not moved aside: the install
    // puts it back and refuses
    let done =
        acting("mv \"$to\" \"$to.away\" && mkdir \"$to\" && echo theirs > \"$to/notes.txt\"");
    assert!(
        done.as_ref()
            .is_err_and(|e| e.contains("was replaced by another folder")),
        "{done:?}"
    );
    assert_eq!(names(&to), ["notes.txt"]);
    assert_eq!(
        names(&base.join("Support/reader.away")),
        ["VERSION", "hellolink", "strip_capture.swift"]
    );
    assert!(!base.join("Support/reader-previous-2").exists());
    fs::remove_dir_all(&to).unwrap();
    fs::rename(base.join("Support/reader.away"), &to).unwrap();
    // the commit lacks the capture source
    git(
        &repo,
        &["rm", "-q", "--cached", "tools/strip_capture.swift"],
    );
    commit(&repo, "no swift");
    refused(
        "no capture source",
        &to,
        Some(&repo),
        &[],
        "lacks tools/strip_capture.swift",
    );
    git(&repo, &["add", "tools/strip_capture.swift"]);
    commit(&repo, "swift");
    // a lock file that cannot be opened is no free lock
    let lock = base.join("Support/.reader.lock");
    fs::OpenOptions::new()
        .create(true)
        .append(true)
        .open(&lock)
        .unwrap();
    fs::set_permissions(&lock, fs::Permissions::from_mode(0o000)).unwrap();
    refused(
        "an unreadable lock file",
        &to,
        Some(&repo),
        &[],
        ".reader.lock: Permission denied",
    );
    fs::set_permissions(&lock, fs::Permissions::from_mode(0o644)).unwrap();
    // a kept install's name is no --to: its reader would take the lock of `reader`
    let support = names(&base.join("Support"));
    let done = install_reader(&base.join("Support/reader-previous-9"), Some(&repo), &[]);
    assert_eq!(done.status.code(), Some(1), "{}", text(&done.stdout));
    assert!(
        text(&done.stderr).contains("the name of a kept earlier install"),
        "{}",
        text(&done.stderr)
    );
    assert_eq!(names(&base.join("Support")), support);
    // ... nor another case of a kept install's name, where the disk takes it for the same
    // folder (macOS; on a disk that tells cases apart it is another folder)
    if base.join("Support/reader-PREVIOUS-1").exists() {
        let done = install_reader(&base.join("Support/reader-PREVIOUS-1"), Some(&repo), &[]);
        assert_eq!(done.status.code(), Some(1), "{}", text(&done.stdout));
        assert!(
            text(&done.stderr).contains("the name of a kept earlier install"),
            "{}",
            text(&done.stderr)
        );
        assert_eq!(names(&base.join("Support")), support);
    }
    // a reader runs from the folder: `watch` and `assist` hold the lock while they run (of any
    // account; here the test holds it), and the install refuses
    let holder = fs::File::open(&lock).unwrap();
    holder.lock_shared().unwrap();
    refused("a lock holder", &to, Some(&repo), &[], "it holds");
    drop(holder);
    // an upgrade by the installed program itself, and one from a shell that works in the
    // folder. Each shell runs a second command after the install, so it stays (one command
    // alone, sh would become it).
    let by_itself = format!(
        "'{}' install-reader --to '{}' --checkout '{}'; echo shell",
        installed.display(),
        to.display(),
        repo.display()
    );
    let in_folder = format!(
        "'{READER}' install-reader --to . --checkout '{}'; echo shell",
        repo.display()
    );
    for (label, script, dir) in [
        ("by itself", by_itself, base.clone()),
        ("in the folder", in_folder, to.clone()),
    ] {
        let done = Command::new("sh")
            .args(["-c", &script])
            .current_dir(&dir)
            .limited();
        let said = text(&done.stdout);
        assert!(
            said.contains("installed in") && said.ends_with("shell\n"),
            "{label}: {said} {}",
            text(&done.stderr)
        );
    }
    // an option where a value goes is no destination, run where it would have made it
    let here = base.join("here");
    fs::create_dir(&here).unwrap();
    for option in ["--checkout", "-h", "--7"] {
        let done = Command::new(READER)
            .args(["install-reader", "--to", option])
            .current_dir(&here)
            .limited();
        assert_eq!(done.status.code(), Some(1), "{option}");
        assert!(
            text(&done.stderr).contains("--to needs a value"),
            "{option}: {}",
            text(&done.stderr)
        );
        assert!(names(&here).is_empty(), "{option}: {:?}", names(&here));
    }
    // a link that leads nowhere, then `..`: Python would go on from the link's target; the
    // install refuses rather than guess
    fs::create_dir(base.join("A")).unwrap();
    std::os::unix::fs::symlink(base.join("B/missing"), base.join("A/link")).unwrap();
    let done = install_reader(&base.join("A/link/../reader"), None, &[]);
    assert_eq!(done.status.code(), Some(1));
    assert!(
        text(&done.stderr).contains("a link that cannot be followed"),
        "{}",
        text(&done.stderr)
    );
    assert_eq!(names(&base.join("A")), ["link"]);
    // `..` after a folder that does not exist goes back over it, as Python's resolve()
    let notes = base.join("notes");
    fs::create_dir(&notes).unwrap();
    fs::write(notes.join("mine.txt"), "keep me\n").unwrap();
    let dotted = base.join("missing/../notes");
    let done = install_reader(&dotted, None, &[]);
    assert_eq!(done.status.code(), Some(1));
    assert!(
        text(&done.stderr).contains("not an earlier reader install"),
        "{}",
        text(&done.stderr)
    );
    assert_eq!(names(&notes), ["mine.txt"]);
    assert!(!base.join("missing").exists());
    // folders that are not a whole install are never replaced
    let others: Vec<Change> = vec![
        (
            "other things",
            Box::new(|d: &Path| {
                fs::write(d.join("VERSION"), "x\n").unwrap();
                fs::write(d.join("precious.txt"), "keep me\n").unwrap();
            }),
        ),
        (
            "a whole install and one more file",
            Box::new(|d: &Path| {
                for f in [
                    "hellolink",
                    "strip_capture.swift",
                    "VERSION",
                    "precious.txt",
                ] {
                    fs::write(d.join(f), "x\n").unwrap();
                }
            }),
        ),
        (
            "only VERSION",
            Box::new(|d: &Path| fs::write(d.join("VERSION"), "x\n").unwrap()),
        ),
        (
            "no program",
            Box::new(|d: &Path| {
                fs::write(d.join("VERSION"), "x\n").unwrap();
                fs::write(d.join("strip_capture.swift"), "x\n").unwrap();
            }),
        ),
        (
            "a whole Python install (the Python reader is gone, #195)",
            Box::new(|d: &Path| {
                for f in [
                    "hellolink_strip.py",
                    "strip1.py",
                    "strip_api.py",
                    "hellolink.py",
                    "assistant.py",
                    "strip_capture.swift",
                    "VERSION",
                ] {
                    fs::write(d.join(f), "x\n").unwrap();
                }
            }),
        ),
        (
            "a folder where a file goes",
            Box::new(|d: &Path| {
                fs::write(d.join("VERSION"), "x\n").unwrap();
                fs::write(d.join("hellolink"), "x\n").unwrap();
                fs::create_dir(d.join("strip_capture.swift")).unwrap();
                fs::write(d.join("strip_capture.swift/precious.txt"), "keep\n").unwrap();
            }),
        ),
        (
            "a link where a file goes",
            Box::new(|d: &Path| {
                fs::write(d.join("VERSION"), "x\n").unwrap();
                fs::write(d.join("hellolink"), "x\n").unwrap();
                std::os::unix::fs::symlink(
                    format!("{REPO}/tools/strip_capture.swift"),
                    d.join("strip_capture.swift"),
                )
                .unwrap();
            }),
        ),
    ];
    for (label, make) in others {
        let part = base.join(format!("part-{}", label.replace(' ', "-")));
        fs::create_dir(&part).unwrap();
        make(&part);
        refused(label, &part, None, &[], "not an earlier reader install");
    }
}

#[test]
fn an_installed_reader_does_not_start_while_an_install_holds_the_lock() {
    let base = folder("lock-held");
    let repo = other_checkout(&base);
    let to = base.join("reader");
    let done = install_reader(&to, Some(&repo), &[]);
    assert!(done.status.success(), "{}", text(&done.stderr));
    // the install's side of the lock, held here by a stand-in
    let holder = fs::File::open(base.join(".reader.lock")).unwrap();
    holder.lock().unwrap();
    let ran = run(
        to.join("hellolink").to_str().unwrap(),
        &["assist", "--addons", base.to_str().unwrap()],
        &[],
    );
    // the same through a link to the program, and from a kept earlier install of the folder
    // (on Linux an install can move the program before it reaches the lock)
    let bin = base.join("bin");
    fs::create_dir(&bin).unwrap();
    std::os::unix::fs::symlink(to.join("hellolink"), bin.join("hellolink")).unwrap();
    let kept = base.join("reader-previous-1");
    copy_tree(&to, &kept);
    for program in [bin.join("hellolink"), kept.join("hellolink")] {
        let other = run(
            program.to_str().unwrap(),
            &["assist", "--addons", base.to_str().unwrap()],
            &[],
        );
        assert_eq!(other.status.code(), Some(1), "{}", program.display());
        assert!(
            text(&other.stderr).contains("is under way"),
            "{}: {}",
            program.display(),
            text(&other.stderr)
        );
    }
    drop(holder);
    assert_eq!(ran.status.code(), Some(1));
    assert!(
        text(&ran.stderr).contains("is under way"),
        "{}",
        text(&ran.stderr)
    );
}

// ---- package ----

/// A root with the addon and the changelog of this checkout; `change` breaks it.
fn root(name: &str, change: &dyn Fn(&Path)) -> PathBuf {
    let root = folder(name);
    let copied = Command::new("cp")
        .args([
            "-R",
            &format!("{REPO}/HelloForever"),
            &format!("{REPO}/CHANGELOG.md"),
        ])
        .arg(&root)
        .status()
        .unwrap();
    assert!(copied.success());
    change(&root);
    root
}

fn package(root: &Path, args: &[&str], env: &[(&str, &str)]) -> Output {
    let mut a = vec!["package", "--root", root.to_str().unwrap()];
    a.extend(args);
    run(READER, &a, env)
}

/// What tools/package.py said in each case (kept in tests/package/ before #195 step 3c deleted
/// it), with this checkout's version for `{V}`: (exit code, stdout, stderr).
fn python_said(label: &str) -> (Option<i32>, String, String) {
    let file = Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/package/python_messages.json");
    let all: serde_json::Value = serde_json::from_str(&fs::read_to_string(file).unwrap()).unwrap();
    let case = &all[label];
    let v = toc_version();
    let t = |k: &str| case[k].as_str().unwrap().replace("{V}", &v);
    (
        case["code"].as_i64().map(|c| c as i32),
        t("stdout"),
        t("stderr"),
    )
}

fn toc_version() -> String {
    let t = fs::read_to_string(format!("{REPO}/HelloForever/HelloForever.toc")).unwrap();
    let line = t.lines().find(|l| l.starts_with("## Version:")).unwrap();
    line["## Version:".len()..].trim().to_string()
}

#[test]
fn package_makes_no_zip() {
    let rs = root("package-no-check", &|_| {});
    let done = package(&rs, &["--no-tests"], &[]);
    assert_eq!(done.status.code(), Some(1), "it needs --check");
    assert!(text(&done.stderr).contains("usage: hellolink package --check"));
    assert!(!rs.join("dist").exists());
}

#[test]
fn check_only_writes_no_zip() {
    // the changelog with old Mac line ends (CR only): Python read them as line ends too
    let rs = root("package-check", &|r: &Path| {
        let log = r.join("CHANGELOG.md");
        let was = fs::read_to_string(&log).unwrap();
        fs::write(&log, was.replace('\n', "\r")).unwrap();
    });
    let done = package(&rs, &["--check", "--no-tests"], &[]);
    assert!(done.status.success(), "{}", text(&done.stderr));
    assert_eq!(text(&done.stdout), python_said("check-only").1);
    assert!(!rs.join("dist").exists());
}

#[test]
fn the_release_checks_fail_as_the_python_ones() {
    let edit = |root: &Path, file: &str, from: &str, to: &str| {
        let path = root.join(file);
        let was = fs::read_to_string(&path).unwrap();
        assert!(was.contains(from), "{file} has no {from:?}");
        fs::write(&path, was.replacen(from, to, 1)).unwrap();
    };
    let toc = "HelloForever/HelloForever.toc";
    let core = "HelloForever/Core.lua";
    let version = toc_version();
    let v = version.clone();
    let cases: Vec<Change> = vec![
        (
            "no version",
            Box::new(move |r: &Path| edit(r, toc, &format!("## Version: {v}"), "## Version:")),
        ),
        (
            "a fallback that differs",
            Box::new({
                let v = version.clone();
                move |r: &Path| {
                    edit(
                        r,
                        core,
                        &format!("ns.VERSION_FALLBACK = \"{v}\""),
                        "ns.VERSION_FALLBACK = \"it's 0.0\"",
                    )
                }
            }),
        ),
        (
            "no source revision",
            Box::new(|r: &Path| edit(r, core, "ns.SOURCE_REVISION", "ns.SOURCE_REVISION_X")),
        ),
        (
            "no changelog section",
            Box::new({
                let v = version.clone();
                move |r: &Path| {
                    edit(
                        r,
                        "CHANGELOG.md",
                        &format!("## HelloForever {v}"),
                        &format!("## HelloForever {v}x"),
                    )
                }
            }),
        ),
        (
            "a file the TOC loads is missing",
            Box::new(|r: &Path| {
                // not Core.lua: its constants are read before the TOC's files are looked at
                fs::remove_file(r.join("HelloForever/Commands.lua")).unwrap()
            }),
        ),
        (
            "several at once",
            Box::new({
                let v = version.clone();
                move |r: &Path| {
                    edit(
                        r,
                        core,
                        &format!("ns.SOURCE_REVISION = \"{v}\""),
                        "ns.SOURCE_REVISION = \"x\\\\y\"",
                    );
                    fs::write(r.join(toc), "## Version: 0'\"1\nMissing.lua\nCore.lua\n").unwrap();
                }
            }),
        ),
    ];
    for (label, change) in cases {
        let rs = root(&format!("package-{}", label.replace(' ', "-")), &*change);
        let done = package(&rs, &["--check", "--no-tests"], &[]);
        let (code, _, said) = python_said(&format!("fails: {label}"));
        assert_eq!(code, Some(1), "{label}: what Python did");
        assert_eq!(
            done.status.code(),
            Some(1),
            "{label}: {}",
            text(&done.stderr)
        );
        assert_eq!(text(&done.stderr), format!("hellolink: {said}"), "{label}");
        assert!(!rs.join("dist").exists(), "{label}");
    }
}

#[test]
fn the_release_check_runs_the_tests_as_in_python() {
    for (label, script, ok) in [
        (
            "passing",
            "#!/bin/sh\nprintf 'first\\n== 12 checks, 0 failed\\n\\n'\n",
            true,
        ),
        ("silent", "#!/bin/sh\nprintf '  \\n'\n", true),
        (
            "failing",
            "#!/bin/sh\necho \"$1: 1 failed\"\nexit 3\n",
            false,
        ),
    ] {
        let rs = root(&format!("package-tests-{label}"), &|_| {});
        let fake = rs.join("fakebin");
        fs::create_dir_all(&fake).unwrap();
        common::executable(&fake.join("lua5.1"), script);
        let path = format!("{}:{}", fake.display(), std::env::var("PATH").unwrap());
        let done = package(&rs, &["--check"], &[("PATH", &path)]);
        let (code, said_out, said_err) = python_said(&format!("tests: {label}"));
        assert!(!rs.join("dist").exists(), "{label}");
        assert_eq!(done.status.success(), ok, "{label}");
        assert_eq!(code == Some(0), ok, "{label}: what Python did");
        assert_eq!(text(&done.stdout), said_out, "{label}");
        if !ok {
            assert_eq!(
                text(&done.stderr),
                format!("hellolink: {said_err}"),
                "{label}"
            );
        }
    }
}

#[test]
fn a_run_names_its_start_and_its_build() {
    use chrono::TimeZone;
    use hellolink::install::{BUILT_FROM, build_name, start_line};
    let dir = std::path::PathBuf::from(env!("CARGO_TARGET_TMPDIR")).join("start-line");
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).unwrap();
    let exe = dir.join("hellolink");
    let exe = exe.as_path();
    let digest = format!("built from {BUILT_FROM}");
    assert_eq!(build_name(None), digest, "no path: what it was built from");
    assert_eq!(
        build_name(Some(exe)),
        digest,
        "no VERSION beside it: what it was built from"
    );
    std::fs::write(
        dir.join("VERSION"),
        "c3b555456d9b2a3119239dcb8eb4b1ff56b5503d\n",
    )
    .unwrap();
    assert_eq!(
        build_name(Some(exe)),
        "c3b555456d9b",
        "an install: the commit's first 12 digits"
    );
    std::fs::write(dir.join("VERSION"), "not a commit\n").unwrap();
    assert_eq!(
        build_name(Some(exe)),
        digest,
        "a VERSION that names no commit is not taken"
    );
    // a commit with more after it, a file too large, and a FIFO are no VERSION: none of them is read
    // as one, and none holds the start (review of #270)
    std::fs::write(
        dir.join("VERSION"),
        "c3b555456d9b garbage that is no commit\n",
    )
    .unwrap();
    assert_eq!(build_name(Some(exe)), digest, "12 digits and more text");
    std::fs::write(dir.join("VERSION"), "c3b555456d9b\n").unwrap();
    assert_eq!(
        build_name(Some(exe)),
        digest,
        "12 hex digits alone are no whole commit"
    );
    // past 64 bytes: a whole commit padded with spaces is still no VERSION (the size is looked at first)
    std::fs::write(
        dir.join("VERSION"),
        format!(
            "c3b555456d9b2a3119239dcb8eb4b1ff56b5503d{}\n",
            " ".repeat(64)
        ),
    )
    .unwrap();
    assert_eq!(build_name(Some(exe)), digest, "a file past 64 bytes");
    std::fs::remove_file(dir.join("VERSION")).unwrap();
    assert!(
        std::process::Command::new("mkfifo")
            .arg(dir.join("VERSION"))
            .status()
            .unwrap()
            .success()
    );
    // a FIFO with no writer: asked on a thread, so a read that would block fails the test, not hangs it
    let (tx, rx) = std::sync::mpsc::channel();
    let owned = exe.to_path_buf();
    std::thread::spawn(move || {
        let _ = tx.send(build_name(Some(&owned)));
    });
    assert_eq!(
        rx.recv_timeout(std::time::Duration::from_secs(2)).ok(),
        Some(digest.clone()),
        "a FIFO with no writer: no VERSION, and no wait"
    );
    std::fs::remove_file(dir.join("VERSION")).unwrap();
    std::fs::write(
        dir.join("VERSION"),
        "c3b555456d9b2a3119239dcb8eb4b1ff56b5503d\n",
    )
    .unwrap();
    let when = chrono::Local
        .with_ymd_and_hms(2026, 11, 21, 21, 50, 12)
        .unwrap();
    let line = start_line(when, Some(exe));
    assert!(line.starts_with("started 2026-11-21T21:50:12"), "{line}");
    assert!(line.ends_with(", hellolink c3b555456d9b"), "{line}");
    let offset = &line["started 2026-11-21T21:50:12".len()..line.find(',').unwrap()];
    assert!(
        offset.len() == 6 && (offset.starts_with('+') || offset.starts_with('-')),
        "the offset: {offset}"
    );
}
