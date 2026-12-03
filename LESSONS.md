# LESSONS.md

Short live log of repeatable mistakes. Read it before every task. At most fifteen entries; older ones live in `docs/solutions/`, searched when a task touches their area.

- Add an entry as soon as a review finding, revert, follow-up fix, failed CI run, rework or incident shows a repeatable mistake. Add one at once when an agent makes the same mistake twice.
- The nightly audit bumps `Seen` (one count per day), merges duplicates, deletes obsolete entries and moves overflow to `docs/solutions/`.
- A lesson seen on three different days moves by PR into `docs/code-standards.md` as a hard rule and leaves this file.

Entry format (newest first):

```markdown
### <one-line rule, imperative>
- Cause: <what went wrong and why>
- Fix: <commit sha or PR #>
- Done right: <what the correct approach looks like>
- Seen: 1× (YYYY-MM-DD)
```

## Entries

### Read the MacBook Pro's rules before any change there; let the script wait for a free window
- Cause: on 2 Dec 2026 this lane copied HelloForever 0.23.0's `.lua` files into the MacBook Pro's AddOns at 23:49 without the trading session's "go", and built reader 624f76d there under `mbp-run.sh` without the companion's request (`docs/handoff.md`, "Game or AddOns changes" and "Live build"). The version-line rule allowed the copy while the game ran, so the machine's own rule was not read. The review of #480 found both.
- Fix: #480 (both departures recorded; the trading session told afterwards); the lane's install and build scripts then refused the MacBook Pro unless the go or the request was named (until 3 Dec 2026; since then they wait for a free window instead, `docs/handoff.md`, Game or AddOns changes; a build while the reader runs still needs the companion's request)
- Done right: before any change on the MacBook Pro (an addon file, a reader, a build), read `docs/handoff.md`'s rules for that machine (since 3 Dec 2026 no go is asked: the scripts wait for a free window, Game or AddOns changes) (and the companion's request for a build while its reader runs), and name in the install record the time the script found the machine free (and that request).
- Seen: 1× (2026-12-02)

### Never tell a build tool its inputs are older than they are; measure a cache shortcut before keeping it
- Cause: CI dated the reader's sources to 2000 after an exact cache hit, so cargo would reuse the cached build. On 2 Dec 2026 the same cache key gave one pass and two fails (`trade::owned` not found) with identical `.rs` files, on #467 and #462: cargo trusted a build that did not match the sources. Those runs showed no clear speed gain from the shortcut: the tests step took 61 and 68 s after it, 64 and 66 s after a partial hit that rebuilds the workspace's crates.
- Fix: #468 (the sources dated now after the restore, `.github/workflows/ci.yml`)
- Done right: let the build tool see the real dates and decide; cache the dependencies, not trust in a workspace build. Before keeping a speed-up, measure it against the plain way on CI, and drop it when it saves under a few seconds.
- Seen: 1× (2026-12-02)

### Measure the quantity the spec names, not a proxy that sounds like it
- Cause: on 1 Dec 2026 this lane reported section 9's "at least 30 frames a second with the house open" as met with 55.3 captures a second from the reader's record. Those are the reader's captures (the stream asks 60), not the game's own frame rate, which the spec asks for: two different quantities. The review of #441 found it; #414 was corrected.
- Fix: #441 (task 2 left open for the game's frame rate), #414's correction
- Again on 2 Dec 2026: this lane wrote on #414 that "the cost of the largest area is measured too" from the frame rate and the reader's CPU, while section 8 names the paint time and the per-capture decode time; the review of #455 found it, and #414 was corrected again.
- Done right: before writing a measured number against a target, name the quantity the target means and where it comes from (here: the game's frame rate, from the game). When only a proxy was measured, write the proxy's name and leave the target open.
- Seen: 2× (2026-12-01, 2026-12-02)

### Order the times before naming a cause; a capture reminder from macOS is information
- Cause: on 1 Dec 2026 this lane named the macOS prompt "... is requesting to bypass the system private window picker ..." (21:49:32) as what stopped the MacBook Pro's reader and missed its 21:48 slot, and asked the owner to click Allow. The slot had failed at 21:48:10 on a game disconnect, before the prompt, and the prompt is a reminder only: capture stays granted (the owner, 2 Dec).
- Fix: #443 (the handoff; #424's comment edited the same way)
- Done right: before naming a cause, put the times in order (the failure, the event offered as its cause) and read what the game and the reader say at the failure's time. Treat that macOS reminder as information, never as a blocker.
- Seen: 1× (2026-12-02)

### Check the game again after any wait that comes between the game check and a capture
- Cause: in #438 (round 2 of its review) a new call that lists the game's window, which may wait up to 3 s, was put between the loop's game check and the start of a window stream. A game that ended during the list would still have got a stream: the gate of #348 went stale, as in the search of #349.
- Fix: #438 (the game checked again after the list; a test with a game that ends during it, red first)
- Done right: when a change adds any call that can wait (a process, a list, a lock) before a capture, put a game check right after it, as the search does, and test a game that ends during that call.
- Seen: 1× (2026-12-01)

### Never wait with `gh pr checks --watch` when a check stays pending by a lead decision
- Cause: on 1 Dec 2026 two background waits (#426, #427) ran `gh pr checks <n> --watch` and then the merge gate. After a lead decision at round 2, `ai-sdlc/review-on-head` stays pending by design, so `--watch` never ended and the merges waited until the lead stopped the waits by hand. A second wait polled the other checks but read them twice, and a check that went back to pending between the two reads made the gate fail once.
- Fix: #426 and #427 merged by hand behind the lead-decision gate
- Done right: when a check stays pending by decision, poll the other checks in one read (`gh pr checks <n> --json name,bucket`, leaving that check out) until none is pending, then run the gate of the merge lesson below on a fresh read, and merge.
- Seen: 2× (2026-12-01)

### Check whether the game runs only with the executable's path; never `pgrep Wow`
- Cause: on 1 Dec 2026 at 02:19 the new account's first session checked the mini's game with `pgrep -l Wow`, which never matches (the process name is "World of Warcraft", cut to 16 characters), and wrote "no game process" into #419. The game was in fact closed then (the companion's report), so the claim held by luck; the same check was used on 23 Nov 2026 before an install. The local memory had the rule; the check was typed from habit.
- Fix: #419 (the claim now cites the companion's report; the game's start time taken from the right process)
- Done right: run the game check exactly as `docs/STRIP.md` gives it ("No picture while the game is not running"), every step of it. Never `pgrep Wow` or `pgrep -x`.
- Seen: 2× (2026-11-23, 2026-12-01)

### Run another machine's build or install by its written procedure, not from memory
- Cause: on 30 Nov 2026 this lane built reader 8b69962 on the MacBook Pro while its reader ran (to save time in a short install window), and with that machine's default Rust. `docs/code-standards.md` forbids this lane a build there while the reader runs. The procedure it names (`tools/diagnostics/README.md`) sets `RUSTUP_TOOLCHAIN=1.98.1`. The first build failed on Rust 1.88. The companion's session had agreed to the early build and set its times, but the rule was not read first; the review of #413 found it.
- Fix: #413 (the install record states the departure and the failed build)
- Done right: before any build, install or suite on another machine, read its section in `docs/code-standards.md` and run the procedure it names step by step. On the MacBook Pro a reader install is the written procedure of `docs/handoff.md` (`build-reader-mbp.sh`, then `install-reader.sh mbp --prebuilt`), never the diagnostics install build. When a window is short, wait for the next one (on the MacBook Pro the scripts wait by themselves: `docs/handoff.md`, Game or AddOns changes), never a build while the reader runs, and record any agreed departure in the install record.
- Seen: 1× (2026-11-30)

### Strip local paths from a reviewer's text before posting it
- Cause: on 30 Nov 2026 two codex reviews of #408 were posted as PR comments with their links as the reviewer wrote them: absolute paths under the local home folder, which name the user. The repository is public. The next review found it.
- Fix: #408 (both comments edited to paths relative to the repository; the edit history keeps the old text)
- Done right: before `gh pr comment` with a reviewer's output, replace the repository's absolute path with nothing (`perl -pi -e 's~/Users/[^/]+/[^ )]*?helloforever/~~g'`) and check `grep -c "/Users/"` is 0. Ask the reviewer for paths relative to the repository too.
- Seen: 1× (2026-11-30)

### Keep a handover to what the next work needs; a tool states only what its input proves
- Cause: on 30 Nov 2026 the handover PR #397 set out to keep every past measurement as a reusable tool. It took four redesigns under the owner's rule (two `REQUEST CHANGES` rounds mean a design issue): first, tools that stated success or RED with no positive evidence; second, unattended shell tools on live systems (races, timeouts, quoting); third, a span-health tool whose claims a record cannot prove (send boundaries, time anchors, stale spans past the captures, `secret` objects); fourth, one-off measurements of a closed issue kept as tools. Each fix opened a new corner.
- Fix: #397 (tools print facts; live actions are procedures by hand; past measurements stay on their issue; the span-health tool removed). Its requirements are recorded for a design of its own in #398 (open).
- Done right: a handover documents; a tool joins the repository in its own PR when a task needs it. A tool prints what its input shows (a decoded seq, a dropped chunk with the decoder's reason) and leaves judgements to the program that owns them (the reader's own replayed events). Anything that acts on a live system is a procedure a session runs step by step, reading each answer.
- Seen: 1× (2026-11-30)

### Never run a heavy build or test on a machine whose reader is live; check the evidence's timing first
- Cause: on 29 Nov 2026 the MacBook Pro's window stream gave no frame for 14 to 28 s at 22:21 (just after this lane's suite runs there, 22:13 to 22:20), 22:46, 22:56 and 23:08 (release builds of the companion's app there, all cores). Each time over 15 s the reader moved to display 0 and stayed; once the display misread one square of an object's chunk for 5 minutes and a walker waited on a stale object (#395). Both lanes built there while its reader ran.
- Fix: #395 (the reader looks at the window again after 60 s on a display); the companion builds with background QoS (`taskpolicy -b`, 6 jobs)
- Again on 3 Dec 2026: about 18:34 this lane ran `sh tests/run_all.sh` on the mini to check a HelloTrade change. The script's addon group starts the reader's `cargo build --release` (`tests/run_all.sh`), so Cargo built on the mini, which the owner forbids (`docs/handoff.md`, the reader install handshake, step 1). The worktree's `reader/target` was dated 18:34:07; it was removed after. The mini's reader process had started at 17:18:27 and its game at 18:24:10 (`ps`, `state.sh`); both processes were running while Cargo built. A separate sample after the build: the reader read `live`, age 0.06 s, at 18:35:39. #501's body records it.
- Done right: before a build or test run on a machine, check `pgrep -fl "hellolink watch"`. When a reader runs there, build elsewhere. Or let CI be the suite, as `docs/code-standards.md` rule 9 allows, and say so in the PR. When a failure lines up with a load, match the record's gaps (`t` jumps, `seq` jumps) to the load's exact times before naming it the cause. The mini takes no reader build at all, even with its reader idle (`docs/handoff.md`, the reader install handshake, step 1). For a Lua change, `luajit tests/<name>_test.lua` and `luacheck` on the file are focused checks only, not the suite. The full suite runs on a machine that allows it. When both Macs run a live reader, CI on the pushed commit is the suite: the PR names the skipped local suite under "Checks not run" (`docs/code-standards.md` rule 9), and the merge waits for every CI job to pass.
- Seen: 2× (2026-11-29, 2026-12-03)

### Check a transform over all the real data, not the newest part
- Cause: on 28 Nov 2026 `replay --pulls` (#362) was checked on the newest 40 of 136 records: every pull looked right. The simulator lane replayed all 136 and got 1,447 pulls; 117 of them, from three older records, were 65,536 s late, after their record had ended. The replay took the first frame's clock as at most 1 s behind the capture; in those records it was 2 s behind, and the rule picked the next cycle. The code assumed "the true time is never before the guess" without measuring a frame's age.
- Fix: #364 (the median of all frames' clocks; a test with a stale first frame, committed first)
- Done right: run a new transform over every real input there is, and check an invariant on each output (here: each pull inside its record's time span). A subset chosen for speed (`ls -t | head -40`) hides the old formats and the rare cases. Before relying on "X is never before Y", measure the gap on the data.
- Seen: 1× (2026-11-28)

### Never run a second reader while the live one runs
- Cause: on 28 Nov 2026 at about 05:07 a second `hellolink watch` ran for 150 s beside the live reader, to measure how soon a fresh reader gets object 10. Its capture stream broke the live reader's ("the capture stream does not answer (... application connection being interrupted)"): /state said `waiting` for about 3 minutes, a partner session ran `killall replayd` and nearly restarted the reader before a timed job, and the objects went stale.
- Fix: this entry (the measurement itself: object 10 came 8 s after the fresh reader's first frame, all 28 objects within 55 s, with no /reload)
- Done right: measure through the live reader (`:8787/state`, `/events`) or from a `--record` file, never with a second capture while one runs. If a test needs its own reader, ask the session that holds the reader, and stop the live one only with the owner's word.
- Seen: 1× (2026-11-28)

### Do not accept a limit that fails open on a privacy gate; match what a process cannot set itself
- Cause: #349 made the reader take no picture while the game is not running, by `pgrep -f` with the game's binary path (the pattern of the install checks). The PR wrote "a process whose command line holds the game's path ... makes the check say running" under ACCEPTED limits, as failing "towards the old behaviour". Within an hour of the install, on 24 Nov 2026 at 11:33, the reader took a capture with the game closed: some process's arguments held the path (the trigger is not known; a shell running `pgrep -f` with that pattern matches, shown by experiment). For a privacy gate the old behaviour is the failure.
- Fix: #351 (candidates by name, then the executable's path from `lsof`; `tests/game_check.rs`, `tests/game_executable.rs`)
- Done right: on a gate that exists to stop an action (privacy, money, deletion), a false "yes" is the defect, not an accepted limit. Match on what only the real thing has (the executable's path as the kernel knows it, a bundle id), never on text a process sets itself: its command line, or its name (the game's launcher shares the game's first 15 characters; review of #351). Before accepting a limit, ask which way it fails and whether that way is the one the gate exists to stop.
- Seen: 1× (2026-11-24)

### Merge only after reading the checks as all pass; re-run a cancelled check; a CI job that never ran is no pass
- Cause: on 23 Nov 2026 the command that merged #334 printed the checks that were not "pass" and then ran `gh pr merge` whatever they were. One check showed "fail": its job, in the run started when the PR opened, had the conclusion "cancelled" (most likely cancelled by the runs the review comments started), and `gh pr checks` shows a cancelled job as "fail". The comment-started run had already passed the review gate (`REVIEW-ON-HEAD OK` for the head) before the merge at 16:46:49 UTC; the cancelled job, re-run after the merge, passed at 16:47:41 UTC.
- Fix: #334 (the job re-run after the merge: all pass), this entry
- Again on 2 Dec 2026: #468 (a change to `.github/workflows/ci.yml`) was merged at 16:34:33 UTC with no test run. Before the merge GitHub had started no `pull_request` CI run for any of its three pushes; a run for a03e288 started at 16:37:43, after it (run 46927327903). The gate saw only the AI-SDLC checks: they had passed on a03e288 (run 46926513929), and on the merged head 0b9b055 `ai-sdlc/review-on-head` was pending by a lead decision named in the PR body. The CI run of the merge on main passed (run 46926735945).
- Done right: merge only on one read in which the CI jobs exist and every check's bucket is `pass`: `c=$(gh pr checks <n> --json name,bucket) && [ "$(printf '%s' "$c" | jq '(["test (addon)","test (rest)","test (rust)","test (harness)"] - [.[].name] | length) == 0 and all(.[]; .bucket == "pass")')" = true ] && gh pr merge ...`. A check that never ran is absent, not failed; a skipped check is not a pass. The one exception is a lead decision after round 2 (REVIEW.md, Rounds), which leaves `ai-sdlc/review-on-head` pending: then that check alone may be `pending` (in place of `.bucket == "pass"`: `.bucket == "pass" or (.name == "ai-sdlc/review-on-head" and .bucket == "pending")`), and the PR body names the decision. `gh pr checks <n> && ...` is not enough: a cancelled job (bucket `cancel`) shows as "fail" but leaves the exit status 0 when the rest pass. Re-run a cancelled job (`gh run rerun <id> --failed`) and read again before the merge. When GitHub starts no CI run, wait for it (on 2 Dec 2026 the first came at 16:37:43, 3 min 10 s after #468's merge), push again or open a new PR; never merge without it.
- Seen: 2× (2026-11-23, 2026-12-02)

