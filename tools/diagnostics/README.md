# Diagnostics

The tools and procedures that found the causes of the reader's faults on 29 Nov 2026 (#390, #392, #395), kept so that a new session does not have to work them out again. None is shipped, none is built or run by CI, and none runs Python.

Two kinds, by design (the second redesign note on #397):
- **Tools** (files here): read-only. They read a record, a log, an image or the window list, and change nothing.
- **Procedures** (below, as text): anything that acts on a live system (a capture beside the live reader, a frames order, a build on the MacBook Pro, a mutation of a source file). A session runs them by hand, one step at a time, and reads each step's answer before the next. Nothing here runs unattended on a live system.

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
| `record-tools/` (`record-chunks`) | Rust, on the reader's library; format 3 records only (older frames print as errors). `record-chunks [OBJECT ...] < RECORD`: one line a frame with its record time `t`, seq, bytes, the chunk it carries (object, version, index/count, bytes) and the directory's version of the given objects. It prints facts and judges nothing; a read error exits 2. (A tool that judges a span's health is #398.) | #395: chunk 2 of 3 of object 10 never read in 5 minutes |
| `logspan.pl LOG FROM TO` | The reader log's events and notes between two Unix times, at their wall time; `state` and `object` events are left out, and the "fall back to 3 bits" notes are only counted. The log is the companion's `reader.log` (one `=== launch` line per start). | What the reader said during a span |
| `hlc2bmp.pl` | The capture tool's `HLC1` frame to a 32-bit BMP for `hellolink rows`; fails on a cut header or frame. | With a one-frame capture (below) |
| `bmp-rows-compare.pl A.bmp B.bmp` | The first rows of two BMPs, over the size both have: pixels that differ, colours at the left. | A frame that reads against one that does not |
| `bmp-row-edge.pl FILE.bmp [X ...]` | Row 0: the last non-black x, and the colours at given x. | #392: the window filled 3426 of 4112 pixels |
| `game-windows.swift` | The game's windows as the window server sees them (number, layer, on screen, bounds in points). `swift game-windows.swift` | #390: the game as a 201 x 161 Stage Manager thumbnail |
| `twostream.swift` | A measurement program (it captures the window itself): the strip stream with and without a second whole-window stream in one process. Run it only by its procedure below. It ends itself when a start or stop hangs, and gives no result without enough frames. | #377 step 1: the frames order costs the strip nothing |

### Build and run the Rust tools

    cd tools/diagnostics/record-tools
    CARGO_TARGET_DIR=../../../reader/target cargo build --release --offline
    ../../../reader/target/release/record-chunks 10 11 < <scratchpad>/r.jsonl

Copy a record first: `ssh macbookpro 'cat "$HOME/Library/Application Support/HelloLink/records/<file>"' > <scratchpad>/r.jsonl` (or `cp` on the mini). A record's first line holds `started` (the Unix time the record was opened); every other line's `t` counts seconds from the record's **first capture**, which can come later (the reader may wait for the game or a first frame). So `started + t` is a Unix time only as close as that wait, and nothing in the record or the log says how long it was. Keep record times as `t`, and match them to other logs only with that margin in mind (#398 asks for a proven anchor).

## Procedures (by hand, one step at a time)

### One frame of the game's window (#392)

The evidence that the window stream delivers something other than a screenshot shows. On the machine that runs the game; tell the companion's app session first.

1. The tool and the arguments the live reader uses: `ps -axww -o args | grep strip_capture`. Note the tool's path and the `--window Wow stream 0 X Y W H ...` numbers. No such line: the reader is not streaming the window; stop.
2. The window: `perl -e 'alarm 10; exec @ARGV' <tool> --window Wow list` must print `0 <width> <height>`.
3. One frame into a new scratch file: `perl -e 'alarm 10; exec @ARGV' <tool> --window Wow stream 0 X Y W H 2 1 > <scratchpad>/f.raw`. Its size must be 12 + W x H x 4 bytes. Under load the tool may answer "capture failed: The user declined TCCs": that is no answer; try once more later.
4. `perl tools/diagnostics/hlc2bmp.pl < <scratchpad>/f.raw > <scratchpad>/f.bmp`, then `"$HOME/Library/Application Support/HelloLink/reader/hellolink" rows <scratchpad>/f.bmp` (the same scratch paths as step 3). It has passed only when the line says `"row": true`; read `square` and `why`.
5. Vary one thing at a time (#392: the height, 3 to 2658 pixels). Delete the files after.

### An object's health, as the reader judged it (#395)

The reader's own judgement, read as it is: no tool adds a claim (#398 is the tool that will).

1. Copy the record to the scratchpad (above); never read it while the reader writes it.
2. `"$HOME/Library/Application Support/HelloLink/reader/hellolink" replay <scratchpad>/r.jsonl > <scratchpad>/events.jsonl`. Each line is one event the reader gave, with the record's `t`; a new run starts with a `{"kind": "record", ...}` line.
3. For one object, read its whole lines with the run and session lines between them: `grep -nE '"kind": "record"|"id": 10,|"session"' <scratchpad>/events.jsonl | cut -c1-200`. Keep every field in view: `secret`, `format` and the session matter. `object` is a version read whole, but one with `"secret": true` (format 253) leaves the object stale; `stale-object` and `fresh-object` are the reader's own marks. Pair a `stale-object` only with the next `fresh-object` or readable `object` of that id in the same run and session (a `record` line or a new session ends the pairing: nothing is said past it). What you get are the replay's events, as the reader would have said them; #395's object 10: `stale-object` at `t` 183.9, `fresh-object` at 460.6, 277 s apart in one run.
4. To see why: `record-chunks 10 < <scratchpad>/r.jsonl` around those `t` (which chunks came), then compare a good and a bad frame's bytes.

### Frames on demand (#377's game check)

Needs a reader with `--serve 8787` reading the window, and no frames order running.

1. `curl -sS -m 5 http://127.0.0.1:8787/frames` must answer `{"order": null, ...}`. Anything else: stop (a start replaces a running order).
2. Count a minute, with its own start and end, into a file: `a=$(date +%s); curl -sN -m 60 http://127.0.0.1:8787/events > <scratchpad>/m1.sse; echo "curl $?"; b=$(date +%s)`. It counts only when curl says 28 (its own 60 s limit, not an early end) and `b - a` is 60. Then count the events whose top level is a state: `grep -c '^data: {"kind": "state"' <scratchpad>/m1.sse` (the first event is a `snapshot` that holds a state inside it: not counted).
3. Step 1 again, then start the order into an empty folder outside any git checkout (the API refuses one inside), its path URL-encoded (a space is `%20`): `curl -sS -m 10 -X POST 'http://127.0.0.1:8787/frames/start?fps=3&scale=0.5&seconds=70&dir=<encoded absolute folder>'`. The answer must hold `"until"`.
4. At once, count a minute again as in step 2 (into `m2.sse`), keeping its `a` and `b`.
5. `curl -sS -m 5 http://127.0.0.1:8787/frames` must say `"streaming": true`. The frames must cover step 4's minute: each is `<ms>.jpg` on the Unix clock, so take the frames whose names fall between `a` x 1000 and `b` x 1000; there must be about 180 (3 a second), the first within 1 s of `a` and the last within 1 s of `b`. Only then compare the two counts. Delete the frames after.

### A mutation (rule 7)

1. Copy the file: `cp <file> <scratchpad>/saved` and check with `cmp`.
2. Change one guard (the Edit tool, or `perl -0pi -e '<substitution>' <file>`); check with `cmp` that it changed.
3. Run the aimed test in a subshell, so that the shell stays at the repository's root for step 5: `(cd reader && perl -e 'alarm 1800; exec @ARGV' cargo test -q <args>)`.
4. It is RED only when the output has `test result: FAILED` and the `panicked at` line of the assertion you aimed at. `test result: ok` with tests passed is GREEN (the tests did not see it); a compile error is "did not build"; `running 0 tests` or anything else is no verdict.
5. Restore: `cp <scratchpad>/saved <file>`, and check with `cmp` and `git status` that it is restored. Never `git checkout` it (`LESSONS.md`).

### The suite or an install build on the MacBook Pro

Only while no reader runs there: during a reader install the companion has closed its app (the handshake keeps it closed until "reader installed").

1. `ssh macbookpro 'pgrep -fl "hellolink watch"'` must print nothing and exit 1. Any other exit is no answer: 0 a reader runs, 255 an ssh failure, others a `pgrep` failure; stop.
2. `rm -f <scratchpad>/hf-ci.bundle && git bundle create <scratchpad>/hf-ci.bundle <branch>` (no `-q`); `git bundle list-heads <scratchpad>/hf-ci.bundle` must show the branch at the commit you mean (`git rev-parse <branch>`). Then `ssh macbookpro 'rm -f /tmp/hf-ci.bundle' && scp <scratchpad>/hf-ci.bundle macbookpro:/tmp/hf-ci.bundle`; check that both exited 0.
3. In one ssh call: check `pgrep` again, then clone into the one folder `/tmp/hf-ci`, link the shared target, run, clean up, and keep the exit status:

        ssh macbookpro 'export PATH=/tmp/hf-bin:$HOME/.cargo/bin:/opt/homebrew/bin:$PATH RUSTUP_TOOLCHAIN=1.98.1
          pgrep -f "hellolink watch" >/dev/null; [ $? -eq 1 ] || { echo "a reader runs, or pgrep failed"; exit 2; }
          rm -rf /tmp/hf-ci && git clone -q -b <branch> /tmp/hf-ci.bundle /tmp/hf-ci && cd /tmp/hf-ci &&
          ln -s /tmp/hf-target reader/target && sh tests/run_all.sh; s=$?; cd /; rm -rf /tmp/hf-ci /tmp/hf-ci.bundle; exit $s'

   For an install build, replace `sh tests/run_all.sh` with `cd reader && cargo build --release --locked -q && target/release/hellolink install-reader`. Then read the installed `VERSION` back (`ssh macbookpro 'cat "$HOME/Library/Application Support/HelloLink/reader/VERSION"'`): it must be the whole sha of the commit you built. Only then send the companion "reader installed" with it.
4. It has passed only on exit status 0 (the suite ends `== 18 steps, 0 failed`). Delete the local bundle.

### The two-stream measurement (#377 step 1)

Only with no reader and no capture running (`pgrep -f 'hellolink watch|strip_capture'` prints nothing) and the game running. Build `swiftc -O tools/diagnostics/twostream.swift -o <scratchpad>/twostream`; run `<scratchpad>/twostream 60 0 <folder> <band>` and `... 60 3 <folder> <band>` in turn, A B A B, with `<band>` the live reader's band height (the number before the last in its `strip_capture ... stream` arguments: 6 on the mini, 4 on the MacBook Pro's monitor). The 60 s window starts when every stream runs. Each run prints one line, or exits non-zero with no result (4: too few strip frames, or the extra stream under 80 % of its rate in the window). Delete the JPEGs after.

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
