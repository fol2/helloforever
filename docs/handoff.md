# Handoff

The state a new lead session needs to take over this repository with no other step. Keep it current: a PR that changes what is installed, what is open or what comes next updates this file in the same PR. Last updated: 1 Dec 2026, by the first session on the new account (after the handover of that night for the owner's account switch): the readers' state, #416's record, #417's code-owner check, #406's spec PR.

The lanes' common rules (switching accounts, one live session per lane, the owner-stop marker, the order the lanes start in) are in the companion's handoff index on this Mac: `docs/handoff/README.md` in the companion's private repository under `~/Coding` (the local memory names the folder; this public repository does not). Read it first; this file is this lane's part.

Talk to the owner in Hong Kong Cantonese (Traditional Chinese). Write all repo text in UK English, in the style of ASD-STE100.

## Role and scope

The lead session is code owner and lead of this repository under AI-SDLC v3. Autonomy is level 4 for every task type except expenditure, which is level 0 (`docs/autonomy-ledger.md`). It merges without asking once the review and the checks pass.

It owns:
- **HelloForever**: the data addon (XP panel, fights, snapshots, the auction-house depth).
- **HelloLink**: the live-state strip and the API probe.
- **The reader**: Rust `hellolink` (`watch`, `assist`, `replay`, `install`, `install-reader`, `--record`, `--pulls`, `--plates`).
- **The offline pipeline repository**: private; nothing is in flight there.

The strip and reader API is owned jointly with the companion's app session (JevCompanion), which starts and supervises `watch` and `assist`. The format contracts are `docs/STRIP.md`, `docs/PULLS.md`, `docs/PLATES.md` and `docs/SCHEMA.md`. A format change is agreed by message with the session that reads it before it is built.

## Where

- Before every task, read `AGENTS.md` (routing), `LESSONS.md` and `docs/autonomy-ledger.md`.
- Commands are in `docs/code-standards.md`. Review is in `REVIEW.md`. The install log is `plan/README.md`, "Installed now". Game checks are in `plan/`.
- The suite: `sh tests/run_all.sh` before every push, docs included. It passes when it exits 0. While both Macs run a live reader, CI on the pushed commit stands for it, and the PR says so (`docs/code-standards.md`, rule 9).
  - `PATH` needs a `lua5.1`; a script `exec luajit "$@"` works.
  - The install step needs a committed HEAD.
- The review:
  1. Run `codex exec -m gpt-6.2-sol -c model_reasoning_effort=xhigh -s read-only --skip-git-repo-check -o <out> "<prompt with 'Never run Python'>" </dev/null` (the owner's model choice, 18 Nov 2026). It takes 5 to 15 minutes: run it in the background.
  2. Post a PR comment that carries the reviewer's own verdict: its first two lines are the reviewer's `VERDICT: ...` line and `Reviewed head: <sha>`, then the review quoted with `> `. Write `VERDICT: APPROVE` only when the reviewer approved. After a first `REQUEST CHANGES`, fix and review again. After a second one on the same PR, stop patching: post a redesign note (the findings' class, the root cause in the design, the redesign), build the redesign and review it as a new round 1 (`REVIEW.md`, Rounds; owner, 30 Nov 2026).
  3. Run `sh .ai-sdlc/review_on_head.sh <N> <sha> --repo fol2/helloforever`.
- The merge: only when every check passes, as `LESSONS.md` gives the command (one exception: a lead decision after round 2 may leave `ai-sdlc/review-on-head` pending; `REVIEW.md`, Rounds). Then `gh pr merge <N> --squash --delete-branch --match-head-commit <sha>`.
- The reader:
  - Build: `cd reader && cargo build --release --locked`.
  - Installed copy: `~/Library/Application Support/HelloLink/reader` (`VERSION`). Earlier installs are kept as `reader-previous-N`.
  - Live outputs: `~/Library/Application Support/HelloLink/{records,pulls,plates}`. They hold the character's state: never in the repository.
- The addons:
  - HelloLink: `reader/target/release/hellolink install "<game>/Interface/AddOns"`.
  - HelloForever: follow `docs/code-standards.md`, Deploy, step by step.
  - Before either, back up the SavedVariables in `dist/sv-backup-before-<what>/`. `dist/` is ignored.
- Working folders go inside the repository, in an ignored folder (`dist/`, `reader/target/`), or in the session's scratchpad. Never make a new folder under `~/Coding` or in the home folder.
- The strip's health over a span of a record: `hellolink health RECORD FROM TO` (#398, #403). Only records of a reader of main `a60922d` or later carry its time anchor `at` (installed on 30 Nov 2026: the MacBook Pro at 06:05, its record has `at`; the mini at 06:06, no capture there yet); for an older record take `--clock t`: `FROM` and `TO` are then the run's own `t`, and the record must hold one run with captures.
- Diagnostics: tools that print facts (record chunks, reader-log spans, BMP and window tools) and four procedures by hand (one frame of the window, an object's health from the reader's replay, a mutation, the MacBook Pro suite and install build), with the method that found the 29 Nov 2026 causes: `tools/diagnostics/README.md`.
- The MacBook Pro, the second game machine (access, display, strip settings, Stage Manager, builds, checks, installs): `docs/code-standards.md`, "The MacBook Pro".
- The owner's decisions, each quoted or marked as paraphrased: `docs/owner-decisions.md`. Search the legacy transcripts before you ask the owner about a past decision: `~/jev-tools/owner-says.sh '<regex>'` lists the owner's own messages in every lane (this lane: `~/.claude/projects/<this project>/*.jsonl`).
- Local memory (not in the repository; read it, never copy it): `~/.claude/projects/<this project>/memory/MEMORY.md`.
- Out of the repository on purpose: the scripts that type into the game, `~/.claude/scripts/wow-bg/` (`tools/diagnostics/README.md`, "Outside the repository").

## State now

- **Both readers (1 Dec 2026)**: both run main `a0103b6` (#422: ring kind 8, an action; the pull line's `acts`, `errs` and `lost`), installed by the handshake: the mini at 15:32:14, the MacBook Pro at 15:51:42 (`VERSION` begins a0103b6c462e; the record and the readings after: `plan/README.md`, Installed now).
- **Reader on the mini**: main `a0103b6` since 1 Dec 2026 at 15:32:14 (before it, `8b69962`, #410, kept as `reader-previous-10`). The companion's app starts `watch` with `--record`, `--names`, `--pulls`, `--plates` and `--remember`. Seen in play on 30 Nov 2026 (record `2026-11-30-1916.jsonl`, run started 19:16:55), 19:18:27 to 19:20:56: 49 captures a second, 9.1 new frames a second (5 to 10 a second, the addon's dwell is 10 hundredths), no failed capture, the largest gap between new frames 0.56 s. The stream's own arguments (`--window ...`) were not read: the companion's app keeps its log of the reader's start, and that log was not read.
- **The mini's game, 30 Nov 2026**: it runs the level 1 test character for the walker's development since 17:06 (owner). It exited by itself between about 18:25 and 18:50, cause not known (no crash report found; the walker's `cargo test` build loaded the machine then). This lane restarted it through Battle.net at about 18:55 (the first headed click only focused Battle.net; the second started the game) and left it in world for the walker.
- **The MacBook Pro** (a second bank character, the owner's request of 29 Nov 2026; its settings and how to check it: `docs/code-standards.md`, "The MacBook Pro"):
  - HelloLink 0.21.0.3 with 200 slots and HelloForever 0.21.1 (#425), both since 1 Dec 2026 at 16:23:18, with the game closed in the trading session's window.
  - The reader of main `a0103b6` (the same as the mini's), installed on 1 Dec 2026 at 15:51:42 by the procedure of `tools/diagnostics/README.md` (`RUSTUP_TOOLCHAIN=1.98.1`; the earlier `8b69962` kept as `reader-previous-5`); reading the game at 15:52:34.
  - 30 Nov 2026, 19:33:10 to 19:41:27: the reader read no frame (issue #416). The built-in Retina display was online and main, and the game window was 2056 x 1329 points on it (the panel 3456 px wide, the capture 4112 px). The record `2026-11-30-1933.jsonl` there, read in full on 1 Dec 2026 (#416, the lead's comment): 8,059 captures "frame check failed" and 101 "no row", no frame passed; then at 19:41:34 one "the row runs off the image" (the decoder reached the image's edge before the row ended; that the window moved or changed size then is an inference, not recorded), and frames passed from 19:41:36 to 19:45:59 at the same strip depth 2 that failed before; then no line at all until 20:23:56. Of the 1,393 frame seqs with 4 or more failed captures of the same length, 1,384 gave the same bytes every capture: for those, the misread is deterministic, not noise. That fits the hypothesis (a non-integer scale blends the 2-pixel squares at fixed edges) but does not prove it; the record holds no pixels. Not the notch (`NotchedDisplayMode 0`, window capture). Keep the game on the EDID plug's display. #416's target is a display at a non-integer scale: a reader that reads there, or says why it does not.
  - 30 Nov 2026, the display: at 09:00:05 the lid-closed Mac went to clamshell sleep when its display slept (coreaudiod had released its display assertion), and the window stream gave about 1.8 frames a second until 09:23; the companion's session now holds the display with a `caffeinate -u` loop. Since 10:09:37 an EDID HDMI plug gives a true 1920 x 1080 display. A walk's `/frames` order at 09:37:03 opened a second capture stream, and the strip's stream stalled: `hellolink health` gave a largest gap of 31.2 s over 09:36:30 to 09:38:30 (#409 gives its 20-second windows; #409: `/frames` should take its frames from the strip's own stream; the walker does not call it until then).
  - The rule of #396: after 60 s on a display the reader tries the game's window once; it stays there when the window gives a row. Seen on 30 Nov: the reader fell to display 0 three times (about 04:33, 04:41 and 04:44), and was back on the window at 04:45:46. It also had capture stalls of 24 to 28 s. Both are #395's evidence; the cause is not proven.
  - Since 29 Nov 2026 at about 23:39 the lid is closed and the game runs on an HDMI monitor, 1920 x 1080 at 1 pixel a point. The reader reads the game's window: `--window Wow stream 0 0 0 1920 4 60`, squares of 2.0 pixels, live (checked 23:41).
  - The strip there: `/hlink strip size 2` and at `0 0` (saved data `size2 = 2`, `x = 0`, `y = 0`), and the game's `NotchedDisplayMode 0` (`Config.wtf`), which put the strip at the true corner on the built-in screen.
  - Strip health over three walk legs on 29 Nov 2026 (lid closed; measured from the record with a draft tool, now #398, and the reader's replayed events): every frame the strip drew was read (no seq missed), 9.8 to 10.0 new frames a second, the largest gap 0.45 s, no failed read. By the reader's own replayed events only object 25 (names) stayed `stale` for long, 10 to 20 s in each leg, by design: it goes by the refresh round only, so the directory names a new version before it is sent; the others were stale for under a second at most. For comparison, #395's span: object 10 stale 277 s, 21 229 s, 11 133 s.
- **HelloForever**: 0.21.0 on the mini, the whole folder; 0.21.1 on the MacBook Pro (#425, each auction-house visit's steps in `HelloForeverDB.auctionVisits`).
- **HelloLink**: 0.21.0.3, the whole folder, on both Macs (#422; the MacBook Pro at 16:23:18, the mini at 16:25:38 on 1 Dec 2026, each with its game closed; `plan/README.md`). It takes effect at each game's next start.
- **Open PRs**: `gh pr list`. Read a PR's head and verdicts live (`gh pr view <n> --json headRefOid,comments,reviews`; a verdict counts for the head its `Reviewed head:` line names), never from this file. #417 (the trading session's HelloTrade v1 spec, `docs/specs/414.md` and `docs/specs/414-strip.md`) merged on 1 Dec 2026 after this lane's code-owner check (its every commit, body and comments free of the private repository and the character's name word). A force-pushed earlier commit of #417 named the private repository; it is off the branch but stays readable on GitHub, and only GitHub can purge it.
- **Open issues**: #414 (HelloTrade v1, the trading session's), #424 (the MacBook Pro's auction depth, Open items), #416 (no frame at a non-integer display scale), #406 (pull record v2, Open items), #395 (open: why the display misread one square for 5 minutes on 29 Nov; the cause of the window stops is not proven), #409 (`/frames` opens a second capture stream), #412 (an accepted test limit of #411), #391, #385, #352, #258, #207 (accepted limits, as notes), #232 (format 3's proposal, kept open for its unbuilt parts), #60 (the strip's ongoing game checks).
- **Waiting for play** (what is installed: `plan/README.md`): every check of `plan/05` section 32 at the bank character's next auction house visit, then tell the trading session; and every check of `plan/05` section 33 in the owner's next play.
- **The mini's reader in play**: seen on 30 Nov 2026 (above). Its capture stream's arguments are in its install record since 1 Dec 2026 (`plan/README.md`). They are the arguments of the reader's capture child process (`ps`), not the app's: the app starts `watch` with no `--window` (the companion, 1 Dec 2026), and its log's launch record has only the start time and the sha. On 1 Dec 2026 at 19:01:39, after the game was started, it streamed display 1 (`stream 1 0 0 2560 6 60`, no `--window`), not the window; #396 should take it back to the window within about 60 s. Not followed up.
- **HelloTrade** (a new addon folder `HelloTrade/` in this repository, beside HelloForever and HelloLink): developed and maintained by the trading session (JevCompanion-Trader), under this repository's gate. The owner's framing as relayed by that session is in `docs/owner-decisions.md` (30 Nov 2026). What it needs from this lane:
  - Review of its PRs as code owner: the `.toc` (`## Interface: 16001`, as HelloLink), a `files["HelloTrade/*.lua"]` block in `.luacheckrc`, `HelloTrade` in the lint step and its own test step in `tests/run_all.sh`, a CHANGELOG entry, an `AGENTS.md` row, installs in `plan/README.md`. No key-pressing code in the repository; a binding is fine.
  - Install: no tool installs it yet (`hellolink install` copies HelloLink only, `hellolink package` builds HelloForever only); what is installed where: `plan/README.md` (Installed now). How HelloTrade is installed is set out by #417 (merged; `plan/06-hellotrade.md`); the rules for any addon install are `docs/code-standards.md`, Deploy.
  - The client's auction API: dumped on 30 Nov 2026 from the mini's client (build 1.60.1.71139) by six `/run` lines, no repository code; the JSON (`auction-api-doc.json`, 83 KB) is in the lanes' shared notes folder and is the fixture of the trading session's tests. Facts in it: `StartCommoditiesPurchase` has `HasRestrictions: true`; both purchase calls have `SecretArguments: "AllowedWhenUntainted"`; `COMMODITY_PRICE_UPDATED` gives `updatedUnitPrice` and `updatedTotalPrice` (BigUInteger) and is synchronous.
  - The trade line: `docs/specs/414.md` and `docs/specs/414-strip.md`. Its encoding is task S (2c).

## Standing rules

- **Reader install handshake** with the companion's app session:
  1. "ready to install".
  2. It quits the app: "app closed".
  3. `hellolink install-reader` from clean main.
  4. "reader installed", with the `VERSION`.
  5. It reopens the app and sends the command line.
  6. Check `/state` on `127.0.0.1:8787`.

  Never run a second `hellolink watch` beside the live one (LESSONS).
- **While the game runs**: never replace an addon folder, add or remove files, or change a `.toc`. Only the content of installed `.lua` files may change (a temporary file, then a rename; `docs/code-standards.md`, Deploy).
- **Game or AddOns changes**: tell the companion's trading session first. It runs the bank character's auction cycles on the MacBook Pro, with slots at :18 and :48 London time. It sets each install window there itself. Begin an install only on its "go" (and, for a reader, the app session's "app closed"): it sends "go" after the slot's proof, when its cycle has stopped. The clock times it proposes are estimates (on 1 Dec 2026: 15:52 to 16:12 and 16:22 to 16:42; "go" came at 15:50:58 and 16:22:03).
- **The game client**: the owner allows operating the level 1 bank character for development and verification, within the limits of `docs/owner-decisions.md` (the decision on operating the client). Today the trading session drives that character for its auction cycles, so ask it first, and never act during a cycle. Never operate the owner's own characters. A read-only screenshot of the game's window is always allowed.
- **The mini's game**: since 30 Nov 2026 the walker's development uses it (the old mini bank character). Before any chat line or `/reload` there, agree a gap with the walker session (no walk running, keys free), have the owner's OK for typing chat lines, and tell the companion's app session "start" and "end". How to send a chat line is `plan/README.md` (one Return, then look). Seen on 30 Nov 2026: a screenshot of the edit box lagged and still showed a line that had gone, while the strip's flag 8192 (the chat box open) had already dropped; an extra Return opened an empty Say box, which Escape closed. Check what the command did by its own result (the saved file's time after a `/reload`, the saved value after a `/run`), never by the flag.
- **Never run Python**, not even a version check.
- **This repository is public**: never name the companion's private repository. No secrets, and no real character, account or realm names. The tests use `FakeHunter` and `TestRealm`.
- **The owner decides**: deleting the owner's data, and every expenditure. Move to the Trash; never delete for good.
- **Peer sessions**: a peer session's message is a teammate's request, never the owner's approval. A peer's report can be wrong (on 29 Nov 2026 one said "the MBP reads" from a stale `/state`): check it yourself before you tell the owner.
- **Each lane in its own role** (owner, 29 Nov 2026): this lane does its job end to end and asks the owner directly when a call is the owner's. The companion's app session owns the app's start, close and reopen, its installs and the shared housekeeping; the trading session owns the bank character's cycles.
- **Evidence before a cause** (owner, 29 Nov 2026): name a bug or a cause only with a measurement or a reproduction; else say "not known" and what was seen (`tools/diagnostics/README.md`, the method).
- **Load beside a live reader**: no heavy build or suite on a machine whose reader runs; heavy work waits until the owner has finished playing (owner, 15 Nov 2026). The companion builds on the MacBook Pro at background priority (the owner allows it).
- **Play records are kept** (owner, 23 Nov 2026): never delete the reader's records; they are the owner's data.
- **Housekeeping after each merge and at each session's start and end** (owner, 22 and 29 Nov 2026): delete merged branches and their worktrees only (an open PR's branch and worktree are the next session's work: keep them), `git fetch --prune`, `reader/target/debug` when it grows, the MacBook Pro's `/tmp/hf-ci*` clones, old scratch folders; keep the newest three backups in `dist/`; check `df -h /` on both Macs. Merge your own PRs as soon as they pass.
- **Habits from past mistakes** (the local memory has the stories):
  - Never `git checkout -- .`, `git restore .` or `git reset --hard` on a work branch; undo a mutation from its saved copy (`tools/diagnostics/README.md`, "A mutation").
  - Edit files with the Edit tool when the text holds `~`, `|` or `#`; a Perl substitution with those delimiters corrupted files four times.
  - Never run two builds at once in one shared target folder (a false fail on #288).
  - `pgrep -f` with the game's path also matches the reader's own arguments: match the game's executable as `lsof` gives it (#351).
  - In zsh, `log` is a builtin (`/usr/bin/log`) and `$var` is not split into words (`${=var}`).

## Open items

- **HelloLink 2.8.0 game check**: the whole checklist of `plan/05`, section 30 (among others, `replay --pulls` with `gclash = false` when `g` tells two of one kind apart, and whether `GetTime()` matches the Mac's uptime clock).
- **The range probe** (#376): the in-combat answers and the camera are in `plan/05`, section 31 (30 Nov 2026; sent to the simulator session). Still to see: the out-of-combat range, spell, item and plate answers, from a `login` or `target` run with a hostile nameplate in sight. A plate's screen position was refused in combat (`GetCenter`); out of combat it is not seen yet. `--plates` v2 is agreed with the simulator session as range bands (#401): built from the checks that answered, emitted out of combat too with `null` where a check gives nil, each plate marked in combat or not. The owner, 30 Nov 2026: start it without waiting for #395 point 2; its spec is `docs/specs/401.md`.
- **#377**: done. Frames of the game's window on demand, installed on 29 Nov 2026 (reader `7adf482`); in the game 60 s at 3 fps gave 174 frames; the strip's `state` events were 514 in the minute before and 513 during. Walker has the routes (`docs/STRIP.md`, section 10). The accepted limits are #385.
- **The simulator's plates corpus**: on the MacBook Pro. Refresh it by replaying every record into an empty folder and replacing the copy, because appending duplicates lines.
- **Dropped**: a live stream from the combat log. The client wrote the log only every ~300 s (the lead's measurement of 29 Nov 2026, 04:26 to 05:31, not recorded elsewhere in this repository).
- **Owner questions still open** (asked in chat, not yet in `docs/owner-decisions.md`): zstd (or a database: the owner asked "can we do sql then? will it save more spaces?" on 28 Nov 2026) for closed combat logs; the auction rule for the level 1 test character.
- **#406, pull record v2**: built (#422) and installed on both Macs on 1 Dec 2026 in the order of its spec's section 7 (the readers first). The simulator session has the install times. Next: the game checks of `plan/05` section 34, after each game's next start with HelloLink 0.21.0.3.
- **The MacBook Pro's auction depth** (#424): on 1 Dec 2026 the slots of 14:20 and 15:20 had a request but no saved scan. In the 15:18 slot, the trading session's `/reload` came 76 s after HelloForever's request. The trading session raised its `scan_wait` from 150 s to 210 s from the 16:18 slot. HelloForever 0.21.1 records each visit's steps in `HelloForeverDB.auctionVisits`. In the 16:48 slot the list came 88 s after the request, and the scan was saved (#424). So the old 150 s most likely ended the 15:18 slot before its list came; this is not proven, because that slot had no record of its steps, and the 14:20 slot's request time was overwritten. Next: read `auctionVisits` in the MacBook Pro's saved data after more slots, tick `plan/01` section 12, and write any further miss on #424. Later on 1 Dec 2026: the 18:18 and 18:48 slots had a request and no list at all; the trading session's HelloTrade log has `AUCTION_HOUSE_SHOW_ERROR 10` at the 18:18 request, and the cause is most likely the wedge of `docs/specs/414.md` P7 (#424). The trading session logged out and entered the world at 19:01. A follow-up for HelloForever: keep `AUCTION_HOUSE_SHOW_ERROR` in the visit's record.
- **#395, point 2**: why display 0 on the MacBook Pro misread the last square of object 10's chunk 2 of 3 at every resend from 22:57 to 23:02 on 29 Nov 2026 (the byte `cd` read as `c9`). It overlapped a heavy build; not reproduced. With #396 installed the reader leaves such a display within about 60 s when the window reads.
- **The walker's read rate**: over the three lid-closed legs the walker read `/state` about 3.7 times a second against about 10 new frames a second from the reader; the cause is downstream of the capture (the walker's polling or the `/state` request time). The walker lane owns it; `/events` gives every state without polling. On the mini, 30 Nov 2026, 19:18:27 to 19:20:56: 2.5 to 3.6 reads a second and one gap of 3.1 s for the walker, against 9.1 new frames a second and a largest gap of 0.56 s in the reader's record. One `/state` is about 77 KB and took 11 to 21 ms with the machine idle; the 15-minute load average was 19 on 10 cores then (the walker's build). Not measured: the loop's own time per read. The suggested test: one leg with no build, logging each request's time and seq.

## Next steps

1. Check, one at a time, and read each answer (a step that prints nothing has not passed):
   - `git fetch --prune && git status && gh pr list`
   - the installed readers: `cat "$HOME/Library/Application Support/HelloLink/reader/VERSION"` and `ssh macbookpro 'cat "$HOME/Library/Application Support/HelloLink/reader/VERSION"'` (each a 40-character sha);
   - each reader's state, on the mini and with `ssh macbookpro '...'`: `curl -s -m 3 127.0.0.1:8787/state | grep -oE '"(condition|age)": [^,}]*'`. Both lines must be there: `condition` "live" and an `age` under about 1 s. They come after the whole state and the objects, so never cut the answer short; `state` alone can be an old one.
2. Done on 1 Dec 2026: the mini's capture arguments are in its install record. To read a machine's capture arguments again: `ps -axww -o args | grep strip_capture` (`tools/diagnostics/README.md`, "One frame of the game's window", step 1).
2a. HelloTrade: review the trading session's PRs as code owner, as State now says; answer its questions on the strip and the reader. Before a code-owner OK on any head, check that the branch's every commit, merge commits included (`git log -p -m origin/main..<head>`: `-m` shows a merge's diff against each parent), the title, the body and every comment and review name neither the companion's private repository nor the character's name word (both are in the local memory; never write them here). Which HelloTrade task waits for which: `plan/06-hellotrade.md` (its task table), never restated here.
2c. **Task S** (`docs/plans/414-S.md`): measured on both Macs on 1 Dec 2026; the numbers and the encoding are `docs/specs/414-strip.md`, sections 7 and 8. Left: remove HelloStripProbe from the MacBook Pro at its next game-closed window (the trading session sets it), and record it in `plan/README.md`. Next for this lane: task 2's reader side (the `trade` block, `plan/06-hellotrade.md`), after HelloTrade's encoder (task 1, the trading session's), with the round-trip test against section 8 written first.
2b. #416: the record is read (State now; #416). Next, when the owner puts the game on the built-in display again: one still of the game window there (`tools/diagnostics/README.md`, "One frame of the game's window"). The still opens a capture stream of its own: take it only while the live reader is stopped, by the companion's app session and with the owner's word (never a second stream beside the live one, `LESSONS.md`); note the reader's capture arguments first, then compare the strip's pixel edges against the grid the reader fits; then choose the fix: read at a fractional pitch, or a `/state` condition that names the cause.
3. At the bank character's next auction house visit: every check of `plan/05` section 32, then tell the trading session.
4. After the owner's next play: read the probe again for an out-of-combat run with a hostile plate (`plan/05`, section 31), and the 2.8.0 checks (section 30); write them in and tell the simulator session.
5. `--plates` v2 (#401, closed): the spec `docs/specs/401.md` (#408), the reader (#410, installed on both Macs) and HelloLink 0.21.0.2 (#411, installed on both Macs on 30 Nov 2026). Next: the game checks of `plan/05` section 33, in the owner's next play near hostile creatures. #412 is its accepted test limit.
6. #395, point 2, when a display read shows it again: the reader's replayed events and `record-chunks` on the record (`tools/diagnostics/README.md`, "An object's health"), compare the bad frame's bytes with a good one's.
7. For reference: HelloLink is on the shared 0.x line (#387, `docs/owner-decisions.md`, 29 Nov 2026). HelloForever 0.21.1 (#425) moved the shared part; HelloLink 0.21.0.3 (#422) is the last on 0.21.0, and the next HelloLink-only release is 0.21.1.1.

## How the new session starts

1. Open Claude Code in `~/Coding/helloforever`, named `HelloForever` (the lanes message each other by name). Paste the start prompt from the companion's handoff index (its `docs/handoff/README.md`, "Start prompts"). Reply to the owner in Hong Kong Cantonese.
2. Read, in this order: that index; `AGENTS.md`; `LESSONS.md`; `docs/autonomy-ledger.md`; this file; `docs/owner-decisions.md`; the memory index (`~/.claude/projects/<this project>/memory/MEMORY.md`).
3. Run Next step 1. Where the files and your memory or an old chat disagree, the files win.
4. Tell the other lanes "HelloForever is live in this session" (by name: JevCompanion, JevCompanion-Trader, JevCompanion-Walker, JevCompanion-Sim). The old session of this lane stops acting.
5. Before you ask the owner about a past decision, search `docs/owner-decisions.md`, then the transcripts (`~/jev-tools/owner-says.sh '<regex>'`).
6. Carry on with the Next steps. Keep this file current in every PR that changes the state.

## Contacts

- **JevCompanion** (the app): reader supervision, the install handshake, co-owner of the API.
- **JevCompanion-Sim** (the combat simulator): `--pulls`, `--plates`, the corpus.
- **JevCompanion-Trader** (the auction cycles): `HelloForeverDB.auction`, the install windows.
- **JevCompanion-Walker** (movement): the falling flag, `fast.time.ms`, #377.
- **The owner**: spend, deletion, open questions, when the game plays or closes.
