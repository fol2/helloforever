# Diagnostics

The tools and procedures that found the causes of the reader's faults on 29 Nov 2026 (#390, #392, #395), kept so that a new session does not have to work them out again. None is shipped and none runs Python. CI runs two of them offline, with no game: `installed-vs-main.sh` and `live-features.pl` (`tests/diagnostics_test.sh`, the register's X-installed and X-live); it runs none of the others. It lints `record-tools/` (clippy, `tests/run_all.sh` group `rust`), but does not run it.

Two kinds, by design (the second redesign note on #397):
- **Tools** (files here): read-only. They read a record, a log, an image or the window list, and change nothing.
- **Procedures** (below, as text): anything that acts on a live system (a capture beside the live reader, a build on the MacBook Pro, a mutation of a source file). A session runs them by hand, one step at a time, and reads each step's answer before the next. Nothing here runs unattended on a live system.

Scope (the fourth redesign note on #397): only what the next sessions' known work needs. A past one-off measurement stays where it was recorded: the frames-on-demand check and the two-stream measurement of #377 (their method and numbers are on #377 and in `docs/STRIP.md`, section 10). A new tool or procedure joins this folder in its own PR, when a task needs it.

## Safety first

- **Never run a second reader** beside the live one (`LESSONS.md`). A procedure's capture is one short frame: tell the session that holds the reader (the companion's app session) first, and never loop it.
- **No heavy build or test on a machine whose reader is live** (`LESSONS.md`; `docs/code-standards.md`, rule 9).
- **A verdict needs its positive evidence**: a step has passed only when its answer shows it (a row read, `test result: FAILED` with the aimed assertion, `"order": null`, a remote exit status 0). Any other answer is no verdict: stop and look.
- **A cause goes into a document only with evidence** (`docs/code-standards.md`, rule 10). Until then, write "not known" and what was seen.
- Frames and screenshots show the character and other players: keep them in the session's scratchpad or an ignored folder, never in the repository, and delete them after. **The reader's play records are the owner's data and are kept** (`docs/owner-decisions.md`, 2026-11-23): read them or a copy; never change or delete an original.
- No code here presses a key or clicks in the game (see "Outside the repository").

## The tools

| File | What it does | Use |
|---|---|---|
| `record-tools/` (`record-chunks`) | Rust, on the reader's library; format 3 records only (older frames print as errors). `record-chunks [OBJECT ...] < RECORD`: one line a frame with its record time `t`, seq, bytes, the chunk it carries (object, version, index/count, bytes; `DROPPED (why)` when the frame held a chunk whose own check failed, `-` when it held none) and the directory's version of the given objects. It prints facts and judges nothing; a read error exits 2. (The span's health is `hellolink health`, #398.) | #395: chunk 2 of 3 of object 10 never read in 5 minutes |
| `logspan.pl LOG FROM TO` | The reader log's events and notes between two Unix times, at their wall time to the log's own precision, whole; `state` and `object` events are left out, and the "fall back to 3 bits" notes are only counted. The log is the companion's `reader.log` (one `=== launch` line per start). | What the reader said during a span |
| `hlc2bmp.pl` | The capture tool's `HLC1` frame to a 32-bit BMP for `hellolink rows`; fails on a cut header or frame. | With a one-frame capture (below) |
| `bmp-rows-compare.pl A.bmp B.bmp` | The first rows of two BMPs, over the size both have: pixels that differ, colours at the left. | A frame that reads against one that does not |
| `bmp-row-edge.pl FILE.bmp [X ...]` | Row 0: the last non-black x, and the colours at given x. | #392: the window filled 3426 of 4112 pixels |
| `game-windows.swift` | The game's windows as the window server sees them (number, layer, on screen, bounds in points). `swift game-windows.swift` | #390: the game as a 201 x 161 Stage Manager thumbnail |
| `installed-vs-main.sh [ADDONS_DIR] [READER_DIR]` | Read-only, /usr/bin tools only, no fetch: each add-on folder against `origin/main` (`REF=` for another) by git blob ids, every file but `.md` and every installed file at any depth (hidden too; `.DS_Store` left out), and the reader (`VERSION` against `reader/` and `tools/strip_capture.swift`); a GREEN or RED line each; exit 0, 1 (any RED) or 2 (could not compare) | Before each trade slot on the trading Mac; after each install; before a Mac takes a new role |
| `live-features.pl [ID-PREFIX...]` | Read-only, /usr/bin/perl: each row of `docs/FEATURES.md` by its live check (the reader's `/state` and routes, the trading log in `HT_LOG`, the newest saved files, `installed-vs-main.sh`); GREEN, RED, NONE (no evidence here, or none since `SINCE`) or MANUAL a row; prints no path or name from the saved files; exit 1 on any RED; with `STRICT=1`, exit 3 when no row is RED but one is NONE (a gate that holds orders until each row is proved here) | After each install on the trading Mac (`SINCE` = the install time: a NONE row is "unproved here"); before each trade slot (`T- S-` at least) |

### Build and run the Rust tools

    cd tools/diagnostics/record-tools
    CARGO_TARGET_DIR=../../../reader/target cargo build --release --offline
    ../../../reader/target/release/record-chunks 10 11 < <scratchpad>/r.jsonl

Copy a record first: `ssh macbookpro 'cat "$HOME/Library/Application Support/HelloLink/records/<file>"' > <scratchpad>/r.jsonl` (or `cp` on the mini). A record's first line holds `started` (the Unix time the record was opened); every other line's `t` counts seconds from the record's **first capture**, which can come later (the reader may wait for the game or a first frame). Since 30 Nov 2026 (#398) the first capture line of each run also holds `at`, its Unix time, so a line's Unix time is `at + t`. In an older record, with no `at`, `started + t` is a Unix time only as close as that wait, and nothing in the record or the log says how long it was: keep its times as `t`.

## Procedures (by hand, one step at a time)

### One frame of the game's window (#392)

The evidence that the window stream delivers something other than a screenshot shows. On the machine that runs the game; tell the companion's app session first.

1. The tool and the arguments the live reader uses: `ps -axww -o args | grep strip_capture`. Note the tool's path and the `--window Wow --pid N --shots stream 0 X Y W H ...` numbers (a band-only stream has no `--shots`). The steps below work with no `--pid`. No such line: the reader is not streaming the window; stop.
2. The window: `perl -e 'alarm 10; exec @ARGV' <tool> --window Wow list` must print `0 <width> <height>`.
3. One frame into a new scratch file: `perl -e 'alarm 10; exec @ARGV' <tool> --window Wow stream 0 X Y W H 2 1 > <scratchpad>/f.raw`. Its size must be 12 + W x H x 4 bytes. Under load the tool may answer "capture failed: The user declined TCCs": that is no answer; try once more later.
4. `perl tools/diagnostics/hlc2bmp.pl < <scratchpad>/f.raw > <scratchpad>/f.bmp`, then `"$HOME/Library/Application Support/HelloLink/reader/hellolink" rows <scratchpad>/f.bmp` (the same scratch paths as step 3). It has passed only when the line has a number for `seq` (the frame was decoded); `"row": true` alone is not enough (a row of too small squares, or one that runs off the image, says it too, with `seq` null). Read `square` and `why`.
5. Vary one thing at a time (#392: the height, 3 to 2658 pixels). Delete the files after.

When the tool answers nothing from your shell (on 11 Dec 2026 on the mini, `list` gave no answer in 10 s, and `stream` said "The user declined TCCs"), let the running reader keep a frame of its own look: `touch "$HOME/Library/Caches/HelloLink/look-dump"`. At its next look at the game's window (or a display) the reader removes the trigger and writes that frame beside it as `look-<ms>-<width>x<height>.bmp`; its log says "a look's frame written". A look of a game start reads the top 64 lines; one look in ten reads the whole window too (12 Dec 2026). Each trigger keeps one frame, so touch it again for the next. Read the file with `hellolink rows` as in step 4, then delete it. With the row found, the reader makes no looks, so no frame is written.

### The window gives no frame at all (macOS's capture service)

The reader says `the game's window gives no frame (...)`, or the look-dump trigger above stays unused while the game is in the world. On 12 Dec 2026 on the mini this was macOS's capture service: replayd (up since 10 Dec, before a change of the displays) gave every capture 0 frames.

Since #770 the reader restarts the service by itself, with no person: after 3 captures in a row that failed (a failed stream, also one that stopped right after its first frames, or a look with no frame), or after 2 looks in a row with no frame (#777), while the game runs, at most once for each game process, and at least 10 minutes after the last restart in its run. Its log says each one, in one line. Read that line first (`grep '^capture service: ' reader.log`):

- `capture service: restarted (<2 or 3> failed captures in a row, the last: <why>)`: the service was stopped, and macOS starts it at the next capture. When the strip is live after it, there is nothing to do.
- `capture service: not restarted: <reason> (...)`: it could not be stopped. The reader goes on with its retries.
- `the capture stream answers again after <N> s (last error: <why>)`: the frames are back (#792); one line for each stall, with or without a restart. `docs/STRIP.md` section 10 says what `N` counts.
- `the capture tool: quiet: no picture for <s> s (samples since: idle <n>, blank <n>, suspended <n>, other <n>); load <n>`: the reader left a `--shots` stream that gave no picture for 2 s or more (it leaves a silent row after 3 s). The counts are the notices that macOS sent in that time, `load` is the load average of the last minute. All 0: macOS sent nothing. The names are ScreenCaptureKit's own (`SCStream.h`): `idle` is no new picture, because the display did not change, `blank` a blank display, `suspended` updates that are suspended. The line does not name a cause: put it beside the times of the other logs.

By hand, only when the reader did not restart it, or when it did and the window still gives no frame:

1. Read its own words, read-only: `log show --last 2m --style compact --predicate 'process == "replayd" AND (eventMessage CONTAINS "Health" OR eventMessage CONTAINS "invalid remoteQueue")'`. `screenframeCount=0` for each session, with many `Cannot Enqueue on an invalid remoteQueue`, is this case. Note replayd's start: `ps -o pid=,lstart= -p $(pgrep -x replayd)`.
2. With the owner's yes (the decision of #770 is for the reader's own gate only; every screen capture on that Mac stops for about a second): `kill <replayd pid>`. launchd starts it again at the next capture; `launchctl kickstart` is refused under System Integrity Protection.
3. The reader's next look reads the row: `/state` goes `live`.

### An object's health, as the reader judged it (#395)

The reader's own judgement. Since #398: `hellolink health RECORD FROM TO` (Unix seconds; `--clock t` for a run with no `at`, by its own `t`) gives each object's reads and stale spans, cut at the span, the run's last capture and a new session, with the frames, seq missed, gaps and failed reads (`docs/specs/398.md`). By hand, as below:

1. Copy the record to the scratchpad (above); never read it while the reader writes it.
2. `"$HOME/Library/Application Support/HelloLink/reader/hellolink" replay <scratchpad>/r.jsonl > <scratchpad>/events.jsonl`. Each line is one event the reader gave, with the record's `t`; a new run starts with a `{"kind": "record", ...}` line.
3. For one object, read its whole lines with the run and session lines between them: `grep -nE '"kind": "record"|"id": 10,|"session"' <scratchpad>/events.jsonl` (whole lines: never cut them, `session` may come late in a line). Keep every field in view: `secret`, `format` and the session matter. `object` is a version read whole, but one with `"secret": true` (format 253) leaves the object stale; `stale-object` and `fresh-object` are the reader's own marks. Pair a `stale-object` only with the next `fresh-object` or readable `object` of that id in the same run and session (a `record` line or a new session ends the pairing: nothing is said past it). What you get are the replay's events, as the reader would have said them; #395's object 10: `stale-object` at `t` 183.9, `fresh-object` at 460.6, 277 s apart in one run.
4. To see why: `record-chunks 10 < <scratchpad>/r.jsonl` around those `t`: which chunks came, and which were `DROPPED (chunk check failed)` (#395: every chunk 2 of 3 of object 10 from 22:57 to 23:02; 74 dropped chunks in that record). Then compare a good and a bad frame's bytes.


### A mutation (rule 7)

1. Copy the file: `cp <file> <scratchpad>/saved` and check with `cmp`.
2. Change one guard (the Edit tool, or `perl -0pi -e '<substitution>' <file>`); check with `cmp` that it changed.
3. Run the aimed test in a subshell, so that the shell stays at the repository's root for step 5: `(cd reader && perl -e 'alarm 1800; exec @ARGV' cargo test -q <args>)`.
4. It is RED only when the output has `test result: FAILED` and the `panicked at` line of the assertion you aimed at. `test result: ok` with tests passed is GREEN (the tests did not see it); a compile error is "did not build"; `running 0 tests` or anything else is no verdict.
5. Restore: `cp <scratchpad>/saved <file>`, and check with `cmp` and `git status` that it is restored. Never `git checkout` it (`LESSONS.md`).

### The suite or an install build on the MacBook Pro

Only while no reader runs there (during a reader install the companion has closed its app, and the handshake keeps it closed until "reader installed"), and only after the owner has said that play has ended on both game machines (the mini and the MacBook Pro): heavy work waits for that (`docs/owner-decisions.md`, 2026-11-15). Ask the owner first; then check the reader as below.

1. `ssh macbookpro 'pgrep -fl "hellolink watch"'` must print nothing and exit 1. Any other exit is no answer: 0 a reader runs, 255 an ssh failure, others a `pgrep` failure; stop.
2. `rm -f <scratchpad>/hf-ci.bundle && git bundle create <scratchpad>/hf-ci.bundle <branch>` (no `-q`); `git bundle list-heads <scratchpad>/hf-ci.bundle` must show the branch at the commit you mean (`git rev-parse <branch>`). Then `ssh macbookpro 'rm -f /tmp/hf-ci.bundle' && scp <scratchpad>/hf-ci.bundle macbookpro:/tmp/hf-ci.bundle`; check that both exited 0.
3. In one ssh call: check `pgrep` again, then clone into the one folder `/tmp/hf-ci`, link the shared target, run, clean up, and keep the exit status:

        ssh macbookpro 'export PATH=/tmp/hf-bin:$HOME/.cargo/bin:/opt/homebrew/bin:$PATH RUSTUP_TOOLCHAIN=1.98.1
          pgrep -f "hellolink watch" >/dev/null; [ $? -eq 1 ] || { echo "a reader runs, or pgrep failed"; exit 2; }
          rm -rf /tmp/hf-ci && git clone -q -b <branch> /tmp/hf-ci.bundle /tmp/hf-ci && cd /tmp/hf-ci &&
          ln -s /tmp/hf-target reader/target && sh tests/run_all.sh; s=$?; cd /; rm -rf /tmp/hf-ci /tmp/hf-ci.bundle; exit $s'

   This procedure installs no reader: a reader install on the MacBook Pro is the written procedure of `docs/handoff.md` (the build with `build-reader-mbp.sh`, then `install-reader.sh mbp --prebuilt`, two acts that each check the free window).
4. It has passed only on exit status 0 (the suite ends `== N steps, 0 failed`, N its number of steps). Delete the local bundle.


## How the 29 Nov 2026 causes were found (the method to repeat)

1. **Measure where the reader stops, not what a peer says.** `/state` keeps the last state: read `condition` and `age`, not only `state`.
2. **Reproduce with the reader's own pieces**: the procedure "One frame of the game's window". Vary one thing at a time.
3. **Decode the record**: `record-chunks`, and the reader's own events (`hellolink replay`, below), then compare a good and a bad frame's raw bytes (#395: only the last byte differed, `cd` read as `c9`).
4. **Line up times**: the record's gaps (`t` jumps, `seq` jumps), the reader log (`logspan.pl`), and what else ran (builds, app restarts: ask the other lanes for exact times). Background noise first: `replayd`'s enqueue errors ran at about 2000 a minute before and after, so they told nothing.
5. **macOS logs**: `/usr/bin/log show --style compact --start "..." --end "..."`. In zsh `log` is a shell builtin: always write `/usr/bin/log`.
6. Write it into the issue with the numbers, and say what is still not known.

## Shell pitfalls seen

- zsh does not split `$var` into words: write `${=var}` (a `for leg in "1 a b"` loop with `set -- $leg` failed).
- macOS `sips -c H W --cropOffset 0 0` crops the centre: use `screencapture -R x,y,w,h` (points) for a region, or offset `1 1`.
- A Perl substitution delimited with `~` breaks on Lua's `~=`; with `|` or `#` it broke files before: use the Edit tool for those.
- macOS has no `timeout` outside Homebrew: `perl -e 'alarm N; exec @ARGV' <command>` bounds one process; children it starts may live on and hold its output (watch for them).

## Outside the repository

The scripts that type into the game (`agent-desktop press` over ssh on the MacBook Pro) are kept in the companion's private repository (`tools/ops/mbp/`, since 30 Nov 2026) and in `~/.claude/scripts/wow-bg/` on this Mac: `mbp-type.sh` (opens the chat with `/` and types a line key by key) and `mbp-paste.sh` (opens it and pastes the line, then puts the clipboard back). They never press Return: crop the edit box (`screencapture -R`) and check that the line starts with `/` before you send it; a line without it would be said to other players. Use them only within the owner's rules for operating the game (`docs/owner-decisions.md`).
