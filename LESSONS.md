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

### Merge an add-on first, install it on the trading Mac after; never put unmerged code under live trades
- Cause: on 9 Dec 2026 #672 (HelloTrade 0.4.39) merged at 07:37:32 (London time, UTC in December) and went to the mini at 07:37:48. The MacBook Pro, the trading machine, kept 0.4.38 under the once-a-day rule. The trading session's slot check then compared each installed add-on with main's head, so at 07:42:02 it read "installed 0.4.38, main 0.4.39" and refused the 07:48 slot. The install on the MacBook Pro at 07:56:54 came before the 08:18 slot. The trading session named the cause as its check's reference (main's head), not the merge. Its fix makes the check trust the install that its features gate proved, by a fingerprint of the installed files. While that fingerprint still matches, a main ahead of the MacBook Pro gives only a notice.
- Fix: #672's install on the MacBook Pro (07:56:54, every file equal to 3b7864d's); the trading session's slot check change; this entry (#673, corrected in this PR)
- Done right: merge first. Install on the trading Mac after, in the once-a-day swap after a :18 batch. A live-fault fix that the trading session asks for may go earlier. Every install there goes through its script, which checks for a free window right before it starts (`docs/handoff.md`, the MacBook Pro's rules). Never install an unmerged add-on on the trading Mac, for any reason, a live-fault fix included: that puts unreviewed code under live trades. Tell the trading session at the merge, so that it knows main is ahead. The slot check goes by the fingerprint of the proved install. A comparison with main (`installed-vs-main.sh`, in the entry on a machine's new role below) is a diagnosis only.
- Seen: 1× (2026-12-09)

### Change code files (Rust and Lua) only with Edit or Write, never perl or sed
- Cause: three times a file was changed with a shell tool, against the lane's rule (perl on markdown only). The content was right each time, and each time the lead reported it after the fact.
  - #662 (8 Dec 2026): a mechanical change to a `.rs` test file was made with perl or sed.
  - #666 (9 Dec 2026): the World's `window_size` value and a test helper's rename, in `tests/processes/follow.rs`, were made with perl or sed.
  - #676 (9 Dec 2026): a subagent changed a `.lua` file's version string with sed. It also added text to a document with a heredoc.
  - #684 (9 Dec 2026, the red commit e0aa5970): a test was appended to a `.rs` file with a heredoc, then rewritten with Edit before the commit.
  - #687 (10 Dec 2026): a subagent ran a heredoc append on a `.rs` test file that added 0 bytes (no change).
- Fix: #662, #666 and #676 (each reported to the lead); this entry (#667, widened to Lua in the PR that records the MacBook Pro's 0.23.7); #684 and #687 disclosed the departure in their PR bodies
- Done right: for a rename in a `.rs` or `.lua` file, use Edit with `replace_all`; for a signature or version change, use Edit at each place. Apply rustfmt's diffs with Edit too. Put this rule in every subagent's brief.
- Seen: 2× (2026-12-08, 2026-12-09)

### Never end a retry path on an event that may not come while the target runs; give it a working fall-back
- Cause: on 8 Dec 2026 reader 6c90d83 (#651) had 3 failed window starts. After them, the wait never ended, and the MacBook Pro missed the 18:18 slot. Both Macs were rolled back (18:27:44 and 18:29:16).
- Fix: #660 (after 3 failed window starts, the reader falls back to the old search)
- Done right: end every retry path in a path that still works (here the old search). Before a retry path waits for an event, ask whether the event can fail to come while the target runs; if it can, give the path a fall-back, and test that case.
- Seen: 1× (2026-12-08)

### Before a machine takes a new role, compare each installed addon's version with main
- Cause: on 6 Dec 2026 the trading account moved from the MacBook Pro to the mini when the owner paused the MacBook Pro. From 3 Dec the HelloTrade and HelloForever installs went to the MacBook Pro only, so the mini still had HelloTrade 0.3.2 (installed 3 Dec) and HelloForever 0.23.1 (installed 3 Dec, behind main since 0.23.2 on 5 Dec). The trading session's 17:48 and 18:18 slots on the mini gave no `trade.complete` (cause not proven), and its batch used 0.4.x verbs. This lane first named a missing setting from the account's saves before it read the installed `.toc`; the trading session found the version. Seen before on 11 Nov 2026 (`docs/solutions/check-the-loaded-version.md`): the plan assumed 0.6.0 could be checked in the client, but the game loaded 0.5.0 through a symbolic link, with the game running.
- Fix: #6 (2026-11-11); the mini's addons brought to main 4fbee23 at 18:43 to 18:44 with the game closed (#624, `plan/README.md`, Installed now); a check for each slot, `tools/diagnostics/installed-vs-main.sh` (7 Dec 2026)
- Done right: when a machine starts a job that it did not run before, before each trade slot, or before any cause is named for an addon's behaviour there, run `tools/diagnostics/installed-vs-main.sh`: it compares each installed file with main's (a `.toc` version alone misses a change with no bump). Replace an addon folder or a `.toc` only while the game is closed (`docs/code-standards.md`, This machine). An install record names each machine; a machine left out is stated as behind in `docs/handoff.md`.
- Seen: 2× (2026-11-11, 2026-12-06)

### Hand a worker a copy of a capture sample, never the sample
- Cause: on 6 Dec 2026 #409's capture tool made each JPEG with Core Image from the stream's own sample. The CI double faked the encoder, so every check passed. Live on the mini, an order at `every` 20 stopped the window stream after 3 saved frames in each tool: a hypothesis, not measured: the stream had no surface left. The strip fell to 1.2 new frames a second, and the reader replaced the tool every 9 to 10 s.
- Fix: #622 (the handler copies a taken sample's pixels; Core Graphics and ImageIO encode the copy)
- Done right: in a capture handler, copy what a worker needs and let the sample go before the handler returns. A path that a test double fakes is unproven until its live check: name that check in the PR.
- Seen: 1× (2026-12-06)

### Never state what the server does from the client's UI source; it shows what is sent, not what is sold
- Cause: on 5 Dec 2026 #580 wrote in 414 D2 that an item auction's `buyoutAmount` is the whole auction's price, all its `quantity`. The evidence was Blizzard's UI source: its Buyout button sends `buyoutAmount` to `PlaceBid` unchanged. That shows what the client sends, not what the server sells for it. Live at 18:48 the same day, a row of item 10051 with `quantity` 2 and `buyoutAmount` 19,394 was bought at that amount, and the purse fell 19,394. One unit came by mail at 19:21, with no invoice; the trading session ties it to the purchase by its item id. No second unit came. The claim was withdrawn.
- Fix: #582 (the claim withdrawn from D2 and section 6 `bid`; L38's result recorded, its meaning open)
- Done right: from client source, state only what the client does (which call, which arguments). State what the server does in return only from a live result, and until then write it as open, with the live check that settles it. When a peer asks a money question, answer what is proven and what is inferred apart.
- Seen: 1× (2026-12-05)

### Stage every edit of a file taken from another ref before the red commit
- Cause: on 5 Dec 2026 #566 took its test file from #565's branch (`git checkout <branch> -- <file>`, which stages that version), then edited it, and committed without staging the edit. The red commit held #565's test, the edit went into the code commit, and the test-first lock failed after the review had approved; the PR body's red run (19 checks) was of the working tree, not of the commit (14).
- Fix: #567 (the full test file committed first again, `git show --stat` read before the code)
- Done right: after `git checkout <ref> -- <file>` and any later edit, `git add` the file again before the commit. Before pushing a red commit, read `git show --stat HEAD` and run the test from the commit's own content (`git stash` is not allowed; `git status --short` must show no change to the test file).
- Seen: 1× (2026-12-05)

### Never take an order claim from a test double that applies a client effect at once
- Cause: 414 section 15.16 (0.4.20, #550) said a mail's `mail taken` messages come after its invoice and before the next mail's. The test double adds a taken item to the bags inside `AutoLootMailItem`, so the next tick always saw it, and the tests passed. Live on 5 Dec 2026 (`mail` seq 1060) a bag rise with the same item id and count as an earlier purchase invoice was reported after three later mails' invoices, an order the double never gives for the item of the take just mocked, which it adds to the bags at once; where the rise came from is not known.
- Fix: #555 (the spec states the order only where the code serialises it; item id and count give candidates, ambiguous rows stay unassigned); L30 recorded
- Done right: before a spec states an order between our messages and a client effect (bags, money, an event), check whether the double applies that effect at once. If it does, the tests prove nothing about the order: state the order only for what our code serialises (here a money row before the next take), and give the reader a key that does not depend on order, with what it cannot tell apart.
- Seen: 1× (2026-12-05)

### Never tie a client event that names no command to one; check before the act instead
- Cause: on 4 Dec 2026 #537 (HelloTrade 0.4.15, `mail` stops when the bags fill) first read the client's "Inventory is full." error as the command's refused take. The error names no mail and no command: a take by hand, a loot or a purchase can raise it too. Three review rounds asked for changes, with P1s of two kinds: whose error it was (a take by hand while the addon's take was open), and a refused take handled in more than one place (a cancel, mode off or a mailbox close that ended the command before the next tick handled a refusal it had already received; a refused take with its money left). Two redesign notes followed; the fourth round approved.
- Fix: #537 (551f9a3: a mail is taken only when its items fit the free slots of the general bags; the client error is only logged)
- Done right: when a client event carries nothing that ties it to our call, build no state on it. Check the condition before the act (here: the free slots), so that the case cannot happen, and log the event as information. Before a design that guesses an event's owner, ask whether a check before the act prevents the case.
- Seen: 1× (2026-12-04)

### Never merge main into a fix branch when main changed its locked test files; commit the red tests again on main
- Cause: on 3 Dec 2026 #507's locked test double (`tests/hellotrade_test.lua`) and fixture were also changed by #504 on main. Merging main into #507 (b5dc59c) changed those locked files, and the lock check failed. An earlier commit on #507 (09c62d1) had also changed the locked `tests/run_all.sh`, to register a second test file. The review of #507's head b5dc59c accepted the design and found only the lock; the PR had to be replaced.
- Fix: #508 (the same files as b5dc59c on current main: the test files, `tests/run_all.sh` among them, committed first, then the code)
- Done right: before updating a fix branch from main, check `git diff --name-only <merge-base> origin/main` against the files of the branch's first test commit. When they meet, open a new branch from main, commit the test files first (red), then the code, and close the old PR with a note. Put every test file the fix will need, the runner's line too, in that first commit.
- Seen: 1× (2026-12-03)

### Read a Mac's install rules in the handoff before any build or install there; let the script wait for a free window
- Cause: on 2 Dec 2026 this lane copied HelloForever 0.23.0's `.lua` files into the MacBook Pro's AddOns at 23:49 without the trading session's "go", and built reader 624f76d there under `mbp-run.sh` without the companion's request (`docs/handoff.md`, "Game or AddOns changes" and "Live build"). The version-line rule allowed the copy while the game ran, so the machine's own rule was not read. The review of #480 found both. On 10 Dec 2026, on the mini, this lane started `build-reader-mini.sh` for reader bb0552c without the app session's "build go" (`docs/handoff.md`, the reader's install, step 1), and replaced the HelloLink folder (and installed HelloCast, a new folder) with no SavedVariables backup first (`docs/handoff.md`, "Before either"). The review of #690 found both.
- Fix: #480 (both departures recorded; the trading session told afterwards); the lane's install and build scripts then refused the MacBook Pro unless the go or the request was named (until 3 Dec 2026; since then they wait for a free window instead, `docs/handoff.md`, Game or AddOns changes; a build while the reader runs still needs the companion's request); #690 (the mini's two departures recorded); this entry (widened to the mini, #691)
- Done right: before any change on either Mac (an addon file, a reader, a build), read `docs/handoff.md`'s rules for that machine, not only the script's own checks: on the MacBook Pro the scripts wait for a free window (since 3 Dec 2026, Game or AddOns changes), and a build while its reader runs needs the companion's request; on the mini, the companion's "build go" before a build and the SavedVariables backup before an add-on swap. Name in the install record the time the script found the machine free, and each go or request.
- Seen: 2× (2026-12-02, 2026-12-10)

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
- Again on 4 Dec 2026: the MacBook Pro's earlier reader (3dae604) fell back to display 0 at 18:19:22. It read the game's window again at 19:26:37. An off-screen menu window of the game was then measured at 19:51:09 (macOS log) and 19:54:58 (the window list), and the fixed reader a59cf68 was installed at 20:33:03. The first record of that install (#548) put the 18:19:22 fall-back down to the menu window, which no measurement at 18:19 showed. Two review rounds asked for changes, then a redesign note: an install record by the facts' own times, each with its source, the 18:19:22 cause left open.
- Done right: before naming a cause, put the times in order (the failure, the event offered as its cause) and read what the game and the reader say at the failure's time. Treat that macOS reminder as information, never as a blocker. A cause measured at one time is not proven for an earlier event: write each observation apart, with its time and source, and the earlier event's cause as not measured.
- Seen: 2× (2026-12-02, 2026-12-04)

### Check the game again after any wait that comes between the game check and a capture
- Cause: in #438 (round 2 of its review) a new call that lists the game's window, which may wait up to 3 s, was put between the loop's game check and the start of a window stream. A game that ended during the list would still have got a stream: the gate of #348 went stale, as in the search of #349.
- Again on 9 Dec 2026: the review of #666 (round 2) found the `--remember` write after the last game check before a stream of the search, and a look whose time left was taken before its game check.
- Fix: #438 (the game checked again after the list; a test with a game that ends during it, red first); #667 (a game check after the write; the look's time taken after its check)
- Done right: when a change adds any call that can wait (a process, a list, a lock, a file write) before a capture, put a game check right after it, as the search does, and test a game that ends during that call.
- Seen: 2× (2026-12-01, 2026-12-09)
