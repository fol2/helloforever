# plan/ — work for someone with the game client or more GitHub access

Tasks the cloud session that reviewed 0.6.0 (11 Nov 2026) could not do itself: they need
the WoW Forever client, or GitHub permissions it did not have. Each file says what to do,
why, and how to tell it is done. Delete a file (and its line here) when its task is
finished.

| File | Task | Needs |
|------|------|-------|
| [01-in-game-verification.md](01-in-game-verification.md) | Verify the fight capture in the client (written for 0.6.0; 0.19.0 is installed), starting with `/hello selftest` | the game, with fights |
| [03-release.md](03-release.md) | Publish the release that task 01 verified (`v0.5.0` is the last tag) | task 01 finished |
| [04-matty-hunter-contract.md](04-matty-hunter-contract.md) | Matty Hunter is recorded (`status = ok`); still to check: the two commands, the key against the hint on screen, and that MH is never written to | the game, with MH |
| [05-assistant-link.md](05-assistant-link.md) | The record of what the game showed for the assistant's two channels (the slots, the live-state strip), the fight baseline and the probes of `docs/specs/115.md`; the open boxes are what is still to see | the game; the owner's play for fights |
| [06-hellotrade.md](06-hellotrade.md) | HelloTrade (#414): the work order from the merged spec to unattended trading, with the live checks still open (developed by the Trader lane) | the spec merged; the bank character for the live checks |

Done on 11 Nov 2026: the CI workflow (now `.github/workflows/ci.yml`), the `v0.5.0` tag,
and the GitHub housekeeping (merged branches deleted, head branches deleted on merge).

The order of the work is in [`docs/roadmap.md`](../docs/roadmap.md).

## Open at the end of the session of 16 Nov 2026

- **#161 (HelloLink 0.5.1, object 17's step)** was merged after the brownout (19:21 UTC, 16 Nov
  2026) and installed; the local program was told that `step` is `null` past the list.
- **The owner's decision, made.** GitHub blocks `pull_request_target` by default from 2 Dec 2026 (its changelog of 2 Nov
  2026). On 24 Nov 2026 the owner allowed it (in chat: "I'll allow it"): the repository's Actions policy
  `allow-ai-sdlc-pull_request_target` (id 17366, active) targets `.github/workflows/ai-sdlc-checks.yml` and
  `ai-sdlc-checks-impl.yml`, and allows the default events and `pull_request_target`. The list first saved had no
  `pull_request_target` (an active list without it blocks the event); at the owner's word the agent added
  it and the second path by the REST API (`PUT repos/fol2/helloforever/actions/policies/17366`, 09:58 UTC) and read it
  back. The workflow reads the PR as data and never runs its code.
- **Installed now:**
  - **31 Dec 2026, 20:55:13 to 20:55:24: HelloForever 0.24.1, HelloLink 0.23.1.30, HelloTrade 0.4.51 and the reader be95b696 on the
    mini** (#855, which joins #848, #853, #854, #858, #861 and #864). By the lead session's message, its app closed at 20:55:07, after
    the 20:48 slot ended well; that message is the go too. The swap script's log (`dist/swap11` there): at 20:55:14 the game closed and no reader running; #855
    merged; the parts in at 20:55:22 to 20:55:24; `installed-vs-main.sh` after that: all GREEN. The saved files were copied first (hard
    rule 11). The reader is the first one built and signed on the Mac Studio (`docs/owner-decisions.md`, 2026-12-31); its provenance was
    verified. The first slot, 21:18, by the lead session's message: done, the identity read at 21:15:57, the features gate passed, a
    scan and orders, the game closed at 21:21:50. The way back: `sh dist/swap11/swap11.sh mini "$PWD" back`; the earlier add-ons stand in
    `_forever_/Interface/*-before-swap11`, the earlier reader in the newest `reader-previous-*`.
  - **31 Dec 2026, 20:00:03 to 20:00:08: the same parts on the Mac Studio**, where the owner plays; no trade runs there. The go: the
    lead session's message (no app, reader, assistant or game there at 19:59:54). The swap script's log: at 20:00:03 the game closed and no
    reader or assistant running; the saved files copied first; all in at 20:00:08. The reader was built there from b80d203e, whose add-on and reader files equal main's be95b696. All GREEN. Not seen yet: these parts with the game open
    on that Mac.
  - **24 Dec 2026, 03:26:30 to 03:26:32: HelloTrade 0.4.50 on the mini** (#840: `owned` ends in the frame of its own answer, else at
    its 10 s, #837). The reader and the other add-ons did not change. By the lead session's message, the game was closed from
    03:25:50 and its app at 03:26:15. The swap script's log: at 03:26:25 the game closed and no reader running; #840 merged, main
    c784afa3, at 03:26:30; the add-on in at 03:26:31, the game closed at that line too; `installed-vs-main.sh` after that: all GREEN
    (HelloForever 0.24.0, HelloLink 0.23.1.28, HelloCast 0.1.0, reader 2afa1edd). The features gate passed (104 rows). By git, main's
    tree equals the reviewed head b6d4ba36's. The earlier add-on stands in `_forever_/Interface/HelloTrade-before-swap10`.
    The go: that message of the lead session. A departure from hard rule 11: the swap script makes no SavedVariables backup.
    The first slots: 04:18, a probe, and 05:18, with posts and no buys, both to their end. `plan/06` L60 has the result.
  - **23 Dec 2026, 19:26:33 to 19:26:43: the reader 2afa1edd and HelloLink 0.23.1.28 on the mini** (#836, which joins #832 and #834:
    the reader waits 30 s for a stream's first frame, #829; the learnt recipes of each profession, saved, #833). By the lead session's
    message, its app closed at 19:26:21. The swap script's log: at 19:26:34 the game closed and no reader running; #836 merged,
    main 2afa1edd, at 19:26:40; the reader in at 19:26:40 (the earlier one in `reader-previous-53`); the HelloLink folder in at
    19:26:41, the game closed at that line too; `installed-vs-main.sh` after that: all GREEN (HelloForever 0.24.0, HelloTrade 0.4.49
    and HelloCast 0.1.0 not changed). By git, main's tree equals the reviewed head c9647f7e's. `hellolink built-from` prints
    964708c8325359e8. The earlier HelloLink stands in `_forever_/Interface/HelloLink-before-swap9`.
    The go: that message of the lead session. A departure from hard rule 11: the swap script makes no SavedVariables backup.
    The reader before it, f3d929a2, had eight game starts from 12:15 to 19:16. By its log, seven had the strip's first frame 28 to
    38 s after the game's window was listed. The eighth, 14:16, took 72 s, with one restart of the capture service at 14:16:22. By
    the service's own log, a stream asked at 14:16:06.291 opened at 14:16:22.886, 16.6 s later: the reader had stopped waiting at
    15 s, and it restarted a service that did answer. #829's 30 s covers that wait.
    The first game start with it, for the 20:18 slot: the window listed at 20:15:33, the strip's first frame 33.4 s later, the first
    decided state 0.07 s after that; 32 looks, all with a frame, the longest 6.64 s; no `no frame in` line and no restart of the
    capture service. The slot was a probe and its scan was proved (the trading session's slot log). No wait went over 15 s, so this
    start does not test the 30 s. HelloLink's saved file, written at 20:21:00, has no `recipes` and no `recipesUnread`: no profession
    window was reported opened in that session.
    Live checks open: `plan/01` section 46 and `docs/plans/651.md` (the 30 s wait).
  - **23 Dec 2026, 11:22:02 to 11:22:12: the reader f3d929a2 and HelloTrade 0.4.49 on the mini** (#828, which joins #825 and #827: a
    message stays 1 s on the strip and the newest longer, #824; the assistant writes only the slot files that the add-on can still
    read, #826). By the lead session's message, its app closed at 11:20:12. The swap script's log: at 11:22:02 the game closed and
    no reader running; #828 merged, main f3d929a2, at 11:22:08; the reader in at 11:22:09 (the earlier one in
    `reader-previous-52`); the HelloTrade folder in at 11:22:10, the game closed at that line too; `installed-vs-main.sh` after that:
    all GREEN (HelloForever 0.24.0, HelloLink 0.23.1.27 and HelloCast 0.1.0 not changed). By git, main's tree equals the reviewed
    head 5647b9e8's. The reader is CI's signed build of 5647b9e8 (`gh run list`: run 51271792539 of `reader-artifact.yml`);
    `hellolink built-from` prints 5d23294ec601bb18. The earlier HelloTrade stands in `_forever_/Interface/HelloTrade-before-swap8`.
    The go: that message of the lead session. A departure from hard rule 11: no SavedVariables backup is recorded.
    With no game open, 0 files written in the AddOns folder in 5 minutes (11:22:21 to 11:27:26), before 1,010 (#826).
    The slot before it, 11:18, on the reader a21798d8, had no GUID: the strip was live 102 s after its first frame. The study and
    the fix: #829.
  - **23 Dec 2026, 03:41:50 to 03:42:02: the reader a21798d8 on the mini, alone** (#823, which joins #819: the capture tool takes
    the window of the game's own process, #651; one log line at a stream that gives no picture, #818). By the lead session's
    message, its app closed at 03:41:39. The swap script's log: at 03:41:50 the game closed and no reader running; #823 merged,
    main a21798d8, and the reader in at 03:41:58 (the earlier one in `reader-previous-51`); `installed-vs-main.sh` after that: all
    GREEN, the add-ons not changed. By git, main's tree equals the reviewed head eb7cfd9d's. The reader is CI's signed build of
    eb7cfd9d (`gh run view`: run 51189197402 of `reader-artifact.yml`); `hellolink built-from` prints 74414e567428043d.
    The first slot on it, 04:18, a probe. The reader's log: started 03:42:12; the game's window listed 2001.46 s after that, the
    first state at 2033.54 s. The process list at 04:16:08: the capture tool ran with `--pid 80343`, and 80343 was the one game
    process. The reader's log has no `window: process` line, so the choice by the name was not used, and no `capture service:` line.
    The trading app's slot log: `MISSED` with `proved` at 04:18:43, its features gate passed at 04:19:35, no orders asked, the game
    closed at 04:20:03.
    One stall: the reader's record `2026-12-23-0342.jsonl` has no frame for 28.4 s from 04:17:15. The reader's log, at 2125.94 s:
    `quiet: no picture for 13.1 s (samples since: idle 0, blank 0, suspended 0, other 0); load 88.7`, then `no frame in 15 s`; the
    stream answered again at 2133.76 s, with no restart of the service. The cause is not known. Two more `quiet:` lines came at
    2251.99 s and 2268.23 s, each with `suspended 1`, in the 20 s before the game closed.
    That stall also shows #813's wait in play: the reader gave a stream with no first frame its 15 s, then started the next one.
    Live checks open: `plan/01` section 45 and `plan/06` L58.
  - **22 Dec 2026, 21:26:21 to 21:26:29: the reader 26bb3f80, HelloForever 0.24.0 and HelloTrade 0.4.48 on the mini** (#817, which
    joins #812, #813 and #816: the last result stays on the strip, #811; a slow stream is waited for, #804; after a silence the
    stream starts with no look, #810; the sheet and the auras a fight was pulled with, #489). By the lead session's message, its
    app closed at 21:26:09. The swap script's log: at 21:26:21 the game closed and no reader running; #817 merged, main 26bb3f80,
    at 21:26:27; the reader in at 21:26:27 (the earlier one in `reader-previous-50`); the two add-on folders in at 21:26:28, the
    game closed at that line too; `installed-vs-main.sh` after that: all GREEN (HelloLink 0.23.1.27 and HelloCast 0.1.0 not
    changed). By git, main's tree equals the reviewed head f3195518's. The reader is CI's signed build of f3195518
    (`gh run list`: run 51126513851 of `reader-artifact.yml`); `hellolink built-from` prints 0a6e576cedc60366 (21:26:32). The
    earlier add-on folders stand in `_forever_/Interface/<add-on>-before-swap5`.
    The first slot on it, 21:48. The reader's log: started 21:26:42; the game's window listed 1142.91 s after that, the first
    state at 1176.01 s; no restart of the capture service. The reader's record `2026-12-22-2126.jsonl`: from 21:47:35 to the last
    frame at about 21:51:31 the longest gap was 2.40 s. The trading app's slot log: the scan proved at 21:49:00, its features
    gate passed at 21:49:47, no orders run (the probe had this scan) at 21:51:27, the game closed at 21:52:10. The reader's log at
    1511.31 s has the new wait's line, `no frame in 15 s`: about 21:51:53, 17 s before the slot log's closed line; its cause is not known.
    Live checks open then: `plan/01` section 45, `plan/06` L58, and #813's wait at a slow start in play (seen on 23 Dec, above).
  - **22 Dec 2026, 16:24:17 to 16:24:25: the reader c692dd5d, HelloLink 0.23.1.27, HelloForever 0.23.11 and HelloTrade 0.4.47 on
    the mini** (#801: four journey records, #787; the one-time link probe out, #778; the minimap probe, #794; the reader's line
    when frames come back, #792; `hours` and `total` in the mail messages, #797; a waypoint from outside, #799). The swap
    script's log: at 16:24:17 the game closed and no reader running; #801 merged at 16:24:23, main c692dd5d; the reader in at
    16:24:24 (the earlier one in `reader-previous-49`); the three add-on folders in at 16:24:25, the game closed at that line
    too; `installed-vs-main.sh` after that: all GREEN. By git, main's tree equals the reviewed head c7581f62's. The reader is
    CI's signed build of c7581f62 (`gh run list`: run 51059507772 of `reader-artifact.yml`). The earlier add-on
    folders stand in `_forever_/Interface/<add-on>-before-swap4` (`ls`, 17:00).
    The first slot on it, 16:48 (the reader's log and its record `2026-12-22-1624.jsonl`): the reader started at 16:24:37; the
    game's window listed at 16:45:35, the first state at 16:46:07; from then to the last capture at 16:51:19 one gap over 0.8 s
    (1.03 s, up to that last capture), no `stale` line for the state and no restart of the capture service. The trading app's
    batch history: start 16:48:55, end 16:49:31, no stop. Its batch rows have no `buy`, `post` or `mail`, so the mail messages'
    new values were not read. Live checks open: `plan/01` sections 42 to 44, `plan/06` L56 and L57.
  - **22 Dec 2026, 05:00:19 to 05:00:27: the reader 3c3e376d, HelloForever 0.23.10 and HelloTrade 0.4.46 on the mini**
    (#786: the reader restarts the capture service after two looks with no frame, #777; the one-time probe of the auction
    rows' links, #778; `mail list` and `mail kind K`, #783). By the lead session's message, its app closed at 05:00:08,
    after the 04:48 slot. The swap script's own lines: at 05:00:19 the game closed (`lib.sh`'s game check) and no reader
    running (`pgrep -f 'hellolink watch'`); #786 merged (GitHub: 05:00:23), main 3c3e376d, whose tree equals the reviewed
    head c3f09896's; `install-reader.sh mini 3c3e376d --prebuilt` done at 05:00:26 (the earlier reader in
    `reader-previous-49`); the two add-on folders in at 05:00:26, from `git archive` of c3f09896 (the earlier ones in
    `_forever_/Interface/HelloForever-before-swap2` and `HelloTrade-before-swap2`), the game closed at that line too;
    `installed-vs-main.sh`, ended at 05:00:27: exit 0, all GREEN (HelloCast 0.1.0, HelloForever 0.23.10, HelloLink 0.23.1.24,
    HelloTrade 0.4.46, reader 3c3e376). The reader is CI's signed build: run 50963113588 of `reader-artifact.yml`, at commit
    c3f09896 (`gh attestation verify` on the installed file, 22 Dec, about 05:13; the build of main 3c3e376d, run 50976977579, gave
    the same file, so it names both); `hellolink built-from` prints c7c322f114346ceb.
    By the lead session's message, its app opened again at 05:00:43.
    The first game start on it, 05:15 (the reader's log and its record `2026-12-22-0500.jsonl`): the window first seen, not
    listed yet, at 05:15:21; the first state at 05:16:06, from a look at the window, then stale after 1.5 s, three times: no stream
    gave a frame (the start note: the stream's first frame fed at 973.04 s). At 05:16:33
    `capture service: restarted (3 failed captures in a row, the last: the capture stream does not answer (no
    frame in 5 s))`; replayd's start time went from 18 Dec 22:15:02 to 22 Dec 05:16:35 (`ps`). One more state at 05:16:48, stale at
    05:16:50. The new stream's first frame at 05:16:52 (offset 973.04 s), and no `stale` or `waiting` line after it, to the log's last
    line at 05:22:40 (offset 1321.04 s). That is the first live proof of #770's restart, by its rule of 3 failed captures. The
    rule of 2 looks (#777) was not used. Why the service stalled is not known.
    The probe, the 05:18 slot: `slot.end` at 05:22:53 with the end `PROBE` (the trading app's own slot record). Live checks: the
    rows' links, `plan/01` section 41; `mail list`, `plan/06` L56, not run yet.
  - **22 Dec 2026, 00:57:44 to 00:57:52: the reader 7b3fca18 and HelloLink 0.23.1.24 on the mini** (#776: strip object
    36, the account and its characters, #768; object 22's prices of the stored bank and mail, #769; the reader restarts
    macOS's capture service by itself, #770). The first install of a reader that CI built and signed (#766): run
    50935878164 of `reader-artifact.yml`, at commit 3a51f4bc, is in the installed file's provenance
    (`gh attestation verify`); `hellolink built-from` prints the source digest 87b2665dc8b9984c. By the lead session's
    message, its app closed at 00:57:39, after the 00:48 slot. The swap script's own lines: at 00:57:44 the game closed
    (`lib.sh`'s game check) and no reader running (`pgrep -f 'hellolink watch'`); #776 merged (GitHub: 00:57:48), main 7b3fca18, whose tree equals the
    reviewed head 3a51f4bc's; `install-reader.sh mini 7b3fca18 --prebuilt` done at 00:57:51 (the earlier reader in
    `reader-previous-48`); HelloLink's folder in at 00:57:51, from `git archive` of 3a51f4bc (the earlier one in
    `_forever_/Interface/HelloLink-before-0.23.1.24`), the game closed at that line too; `installed-vs-main.sh` at
    00:57:52: exit 0, all GREEN (HelloCast 0.1.0, HelloForever 0.23.9, HelloLink 0.23.1.24, HelloTrade 0.4.45, reader 7b3fca1).
    By the lead session's message: the probe, the 01:18 slot, passed (the features gate at 01:19:37, the scan proved, one
    try, the game closed at 01:23:07). Live checks: `plan/01`, sections 39 and 40.
  - **21 Dec 2026, 15:28:03 to 15:28:04: the reader 8620fc0f and HelloLink 0.23.1.23 on the mini** (#764: strip
    object 35, the talent tree's shape). The build: `build-reader-mini.sh` of #764's head 20f1f0a8, run in the PR's
    worktree (`HF_REPO`), with the main checkout's build folder cloned into it (`cp -c`). Its first try, from 14:30:46
    (the game closed, 268 s with no input), stopped at its own 14:43 bound; the game check "closed" at 14:44:07.
    `slot-wait.sh 14:48` read "14:48 MISSED" at its 15:00:01 end; its cause is not measured here. The second try built
    from 15:00:01 (the game closed, 876 s with no input) to 15:11:04, and "ready" went to the lead session. By its
    message, the app closed at 15:27:48 (the 15:18 slot's DONE at 15:27:18, the game closed). At 15:27:54 the game
    check "closed" and no `hellolink watch` process; #764 merged (its head 20f1f0a8), main 8620fc0f, whose tree equals
    20f1f0a8's (`git diff --quiet`), so the built program's source digest holds for it. `install-reader.sh mini
    8620fc0f --prebuilt` at 15:28:03 (the earlier reader in `reader-previous-47`). HelloLink at 15:28:04:
    `Strip.lua` by `install-hf-lua.sh` (backup `before-HelloLink-0.23.1.23-lua-20261221T152804`) and the `.toc` with
    the game closed (backup `before-HelloLink-toc-20261221T152804`), each file's SHA-256 equal to 8620fc0f's.
    `installed-vs-main.sh` at 15:28:04: exit 0, all GREEN (HelloCast 0.1.0, HelloForever 0.23.9, HelloLink
    0.23.1.23, HelloTrade 0.4.45, reader 8620fc0). By the lead session's messages: the app reopened at 15:28:26, its
    reader check exit 0 at 15:30:06 (the strip's first frame 78.29 s after the reader's start; its register 52
    green, 0 red); the probe, the 15:48 slot, passed (GUID ok 15:46:08, scan proved 15:48:40, the features gate
    passed at 15:49:51 on client 1.60.1.71542, the game closed at 15:53:45). Object 35's live check: `plan/01`,
    section 38.
  - **19 Dec 2026, 18:25:09: the reader 29359ebd on the mini** (#762: `/state` ends with `started` and `beatAge`, a
    sign of life for the app's supervisor, `docs/STRIP.md` section 10). Two gaps, named by the lead session. Gap A:
    the slot log's "17:48 game closed" line at 17:54:30, with "17:48 DONE" in the log's end; the game check of
    `lib.sh` "closed" at 17:54:31; #762 merged (its head d5a4630d), main 29359ebd at 17:54:38. The build script's
    first try at 17:54:38 refused: human input 20 s before (its 120 s idle gate). Its second try built from 17:56:24
    to 18:07:02 (its own checks at 17:56:24: the game closed, 125 s with no input). Gap B: by the lead session's message, its app closed at
    18:25:03 (no reader, the game closed); the game check "closed" and no `hellolink watch` process (`pgrep -fl`, the
    same check matched the live reader, pid 48215, between 18:07:05 and the install) at 18:25:09; `install-reader.sh mini 29359ebd
    --prebuilt` at 18:25:09 (the earlier reader in `reader-previous-46`). `installed-vs-main.sh` at 18:25:11: exit 0,
    all GREEN (HelloCast 0.1.0, HelloForever 0.23.9, HelloLink 0.23.1.22, HelloTrade 0.4.45, reader 29359eb). The
    reader started again at 18:25:21 (`ps`, pid 31615). Live check of #762 here, with the game closed: `/state` at
    18:27:47 and 18:27:50 gave `started` 1797704721.39 (18:25:21, as `ps`) and `beatAge` 0.16 and 1.16, `condition`
    `waiting`. By the lead session's messages: its reader check passed at 18:28 (exit 0), and the 18:48 slot, the
    probe, passed (the features gate at 18:49:35, the game closed at 18:49:50).
  - **17 Dec 2026, 15:30:17: HelloLink 0.23.1.22 on the mini** (#760, main 3b6e71fe: after a login or a reload,
    object 10 goes whole once again every 5 s for 60 s). In the gap after the 15:18 slot: its "game closed" line at
    15:30:07 (the slot log); `pgrep -x "World of Warcraft"` empty at 15:30:12; #760 merged (its head e87a6e19); the
    whole folder installed at 15:30:17, every file's SHA-256 equal to 3b6e71fe's, the old folder in
    `backups/before-HelloLink-20261217T153017`. `installed-vs-main.sh` at 15:30:19: exit 0, all GREEN (HelloCast
    0.1.0, HelloForever 0.23.9, HelloLink 0.23.1.22, HelloTrade 0.4.45, reader c09b116). By the lead session's messages: its
    trade-path mark at 15:30:29 (the mark's own Unix time, 1797521429), macOS's capture service (replayd) killed at
    15:30:26 (the new one started at 15:30:28, `ps`), and its app installed in the same gap (its time is not in this
    record). The probe, the 15:48 slot: GUID ok at 15:46:07, scan proved at 15:48:37,
    features gate passed at 15:49:20, no orders by plan. The live result: `plan/01`, section 37.
  - **14 Dec 2026, 16:31:11 to 16:31:12: reader c09b116a and HelloLink 0.23.1.21 on the mini** (#756, main f2aa1794:
    #449 steps b and c; HelloLink sends HelloForever's fight records as strip object 30, up to 64 chunks; the reader
    writes them with `--fights DIR`, `docs/FIGHTS.md`). In the gap the companion lead session opened after its own app
    install (app 589f98e6 at 16:30:37, "app closed (mini)" at 16:30:45, next game open 16:45). In time order: the
    reader of c09b116a (#756's approved head, #754 joined into it) built from 15:59:05 (the game closed at 15:57:19,
    idle 124 s) to 16:00:21. #756 merged at 16:31:04 as f2aa1794; its `reader/` and `tools/strip_capture.swift` equal
    c09b116a's. `install-reader.sh mini c09b116a... --prebuilt` at 16:31:11: VERSION read back c09b116a; the earlier
    reader kept in `reader-previous-45`. HelloLink at 16:31:12, the whole folder: every file's SHA-256 equal to
    f2aa1794's; the old folder in `backups/before-HelloLink-20261214T163112`. `installed-vs-main.sh` at 16:31:17
    against f2aa1794: exit 0, all GREEN (HelloCast 0.1.0, HelloForever 0.23.9, HelloLink 0.23.1.21, HelloTrade 0.4.45,
    reader c09b116a). The lead session's `reader-check.sh` from 16:31:25 to 16:32:51: PASS (the strip's first frame
    at 46.33 s, the first decided state at 46.45 s; 9 looks, 0 failed; its add-on line "installed-vs-main exit 0");
    register 50 green, 0 red. `trade-path-mark.sh` at 16:33:16. The probe, the 16:48 slot (the slot log, read with `slot-result.sh`): its scan proved at 16:48:43 and its features gate passed at 16:49:24; it ran no orders, by plan. The next slot with orders, 18:18, ended DONE at 18:26:07. Not checked live yet:
    a fight record on the strip and in a `--fights` file (plan 449, step d).
  - **14 Dec 2026, 14:48:03: HelloForever 0.23.9 on the mini** (main b41fcad4, #753: the outbox of #449 step a), by
    the companion lead session's incident run, not by this lane. The 14:48 slot refused at its add-on check: "RED
    HelloForever: installed 0.23.8, main 0.23.9". This lane had merged #753 at about 14:21 and left it out of the
    14:30 swap. Why the RED line refused now and not at 14:18 is the lead session's account (its message of about
    14:51), not read in the check's own log by this lane: the slot check (`trader-slot.sh`) passes a RED line only for
    a pinned reader or a proved install, and the 14:30 swap changed the installed files' fingerprint (`LESSONS.md`,
    the merge entry, 14 Dec). Checked by this lane after it: every installed file equal to b41fcad4's (HISTORY.md is not shipped);
    `installed-vs-main.sh` all GREEN (HelloCast 0.1.0, HelloForever 0.23.9, HelloLink 0.23.1.20, HelloTrade 0.4.45,
    reader 22857098). Live effect: none sent (HelloLink 0.23.1.20 does not read the outbox); each stored record is
    also held in memory (at most 300) and its key in `fightStrip.stored` (at most 2,000, cleared at login). Cost: the
    14:48 slot; 15:18 became the probe of the 14:30 swap.
  - **14 Dec 2026, 14:30:23 to 14:30:27: reader 22857098 and HelloTrade 0.4.45 on the mini** (main 22857098, #750:
    the trade strip's format 4, the `panels` byte and `/state` `trade.game_menu`, with #748's vendor merchant bound of
    8 s and a log line at each merchant show; #748 was closed into #750 after main took 0.4.44). The daily swap. In
    time order: `build-reader-mini.sh` first tried at 12:55:54 and refused (human input 23 s before); it ran from
    12:57:36 (game closed, idle 121 s) to 13:07:24. The gap after the 13:18 slot passed: that batch ran until
    13:36:39. The companion lead session opened the next gap right after its own app install (app daf1e8d3 at
    14:30:04, "app closed (mini)" at 14:30:15, next game open 14:45). `install-reader.sh mini 22857098... --prebuilt` at 14:30:23: VERSION read back
    22857098. HelloTrade at 14:30:27, the whole folder: every file's SHA-256 equal to the commit's; the old folder in
    `backups/before-HelloTrade-20261214T143027`. `installed-vs-main.sh` at 14:30:28 against main b41fcad4: GREEN
    HelloCast 0.1.0, HelloLink 0.23.1.20, HelloTrade 0.4.45, reader 22857098; RED HelloForever (installed 0.23.8,
    main 0.23.9: #753, the outbox of #449 step a, held back by plan until HelloLink's step b ships). The lead
    session's `reader-check.sh` from 14:30:38 to 14:31:56: PASS (the strip's first frame at 45.14 s, the first decided
    state at 45.24 s; 12 looks, 0 failed); register 51 green, 0 red. `trade-path-mark.sh` at 14:32:17. The 14:48 slot refused (the HelloForever line above); the probe: the
    15:18 slot.
  - **14 Dec 2026, 08:30:45: HelloTrade 0.4.44 on the mini** (main ce99c01c, #751: `mail` leaves a mail that does not
    fit and goes on; the `mail left` message, strip kind 22). Why before the daily swap: a live fault that the trading
    session asked to fix, the floor case of the once-a-day rule. From about 05:48 each `mail` stopped at one purchase
    of 9 stacks with 7 free general slots, and 45 to 48 mails, the sale money among them, stayed in the inbox. Merged
    first (08:30:33), then installed. The game check (lib.sh) said closed before the install. The whole folder from
    `git archive`: every file's SHA-256 equal to ce99c01c's; the old folder in
    `backups/before-HelloTrade-20261214T083045`. `installed-vs-main.sh` at 08:30: every line GREEN (HelloCast 0.1.0,
    HelloForever 0.23.8, HelloLink 0.23.1.20, HelloTrade 0.4.44, reader c9bfe2cc). `trade-path-mark.sh` at 08:31:10.
    The lead session's note at 12:50: the inbox is clear since the 09:18 slot; the leave-and-go-on path has not run
    live yet, so L55 stays open.
  - **13 Dec 2026, 21:36:25 to 21:36:51: reader c9bfe2cc, HelloLink 0.23.1.20 and HelloTrade 0.4.43 on the mini**
    (main c9bfe2cc: #732 the aura reader, #743 strip object 34 `sheet` and the pet in object 26, #746 HelloTrade
    0.4.42's vendor log, #747 HelloTrade 0.4.43 and the trade strip's format 3, the `gossip` byte). Why now: the
    companion lead session paused the slots from 21:18 (the owner, 21:02: fix the sale to the NPC first) and sent
    "gap open". Squash merging left each next PR in conflict on CHANGELOG and a `.toc`: main was merged into each,
    every new head's tree checked against the approved head's (equal, or main's docs only), and a merge check
    approved each new head. `build-reader-mini.sh` from 21:12:17 (game closed, idle 283 s) to 21:35:20. The app
    closed at 21:35:46; the game check (lib.sh) said closed before each step. `install-reader.sh mini c9bfe2cc...
    --prebuilt` at 21:36:25: VERSION read back c9bfe2cc. HelloLink and HelloTrade at 21:36:51, whole folders:
    every file's SHA-256 equal to the commit's; the old folders in `backups/before-HelloLink-20261213T213651` and
    `backups/before-HelloTrade-20261213T213651`. `installed-vs-main.sh` at 21:36:52: every line GREEN. The
    companion's first start after it (21:37:08) showed a capture stream that gave no frame until its restart (the
    first frame fed at 60.57 s, `reader.log`); the same symptom ("the capture stream does not answer (no frame in 5 s)") is in the 18:18 start on e67d1a3c (`reader.log`, the start of 18:18:41, at 1628.88 s); a common cause is not shown. The probe: the
    21:48 slot, "features gate passed (1.60.1.71346 145bdf8fa448)" at 21:50:39 ("probe passed").
  - **13 Dec 2026, 18:15:20: reader e67d1a3c and HelloLink 0.23.1.18 on the mini** (main e67d1a3c: #736, strip
    object 33 `stores`, Syndicator's bank and mail, and the reader's stale count of 32 objects, 115.2 s; then #738,
    docs only, so `git diff e1db3796 e67d1a3c -- reader HelloLink` is empty). Why now: #736 merged at about 17:43; the
    companion reported to this lane at about 17:45 that the 17:48 slot's add-on check was red (installed 0.23.1.17
    against main 0.23.1.18) and that it paused 17:48, later 18:18 too. The build: `build-reader-mini.sh` from 17:56:32 stopped itself at its stop time 18:03
    (18:04:04); the companion had lifted that limit. Seen: a second run started at 18:03:56 while the first run's
    cargo (pid 19270) still ran (this lane's check had missed it, `LESSONS.md`, first entry); the first run stopped at
    18:04:04; `ps` at 18:04:05 showed one cargo (pid 74932, the second run's); the second run ended at 18:09:17.
    Not measured: whether the two cargo processes compiled at once in those 8 s (cargo locks its build folder, so the
    second may have waited; that is an inference). The app closed at 18:15:05;
    the game check (lib.sh) said closed at 18:15:18. `install-reader.sh mini e67d1a3c... --prebuilt` and HelloLink's
    folder at 18:15:20: VERSION read back e67d1a3c; every HelloLink file's SHA-256 equal to the commit's; the old
    folder in `backups/before-HelloLink-20261213T181520`. `installed-vs-main.sh` at 18:15:21: every line GREEN. The
    probe: the 18:48 slot.
  - **13 Dec 2026, 17:26:42: HelloTrade 0.4.41 on the mini** (main 37e4b6d9, #737: each listing row and every end of
    a bid in the saved log; no strip, message, result or limit change). On the companion's go (the game closed since
    17:23:22, no slot busy): the game check (lib.sh) said closed at 17:26:41; every file's SHA-256 equal to the
    commit's; the old folder in `backups/before-HelloTrade-20261213T172641`. `installed-vs-main.sh` at 17:26:42:
    every line GREEN. The trade path marker: `trade-path-mark.sh` (the companion's).
  - **13 Dec 2026, 17:03:45: reader facdda38 and HelloLink 0.23.1.17 on the mini** (main facdda38, #731: strip
    section 15 `fight`, pet dead, the target within interact range, the threat state against the target). The game
    closed at 16:56:36; `build-reader-mini.sh` (IDLE=20: the first try stopped on "human input 16 s ago") built it by
    17:03:07; the app closed at 17:03:30; the game check (lib.sh) said closed at 17:03:37, the same check that matched
    the running game (pid 37762) at 16:53. `install-reader.sh mini facdda38... --prebuilt` at 17:03:38 (the earlier
    install is `reader-previous-41`); HelloLink's folder at 17:03:45, every file's SHA-256 equal; the old folder in
    `backups/before-HelloLink-20261213T170344`. `installed-vs-main.sh`: every line GREEN.
  - **13 Dec 2026, 11:31:42: reader 10f752b5 on the mini** (main 10f752b5, #725: the trade area read in a capture
    scaled up 4/3, the mini's 4K display set to look like 2560 x 1440; the first band 16 lines). Why: on 13 Dec, client
    58996, the row read (square 1.3333) but `/state` had no `trade` key, so the 10:18 scan and the 10:48 slot had no
    trade data. On the companion's "build go (mini)" (the 11:18 slot ended at 11:23:36, the game closed):
    `build-reader-mini.sh` built it at background priority, done at 11:31:11; the window ran to 11:40. Seen: the
    script, run as `zsh build-reader-mini.sh ... 11:38`, printed `build-reader-mini.sh:23: condition expected: >`
    seven times; line 23 is its stop-at-UNTIL test (`[ ... \> "$until" ]`). Inferred: that test did not work under zsh
    (the script is `#!/bin/sh`). The build ended at 11:31:11, before 11:38. The game check was
    `pgrep -x "World of Warcraft"`: no process at 11:23:50 (before the build) and at 11:31:42 (right before the
    swap). The app closed at 11:31:33 for the swap;
    `install-reader.sh mini 10f752b5... --prebuilt` at 11:31:42; the earlier install is `reader-previous-40`
    (30025ec). At 11:32:20 `state.sh mini`: VERSION 10f752b5, reader pid 69756, `waiting` (the game closed). The live
    check passed: the companion reports `market.stripStored` at 11:48:49 (lag 617 ms) on the first scan of the 11:48
    client (a fresh client on the scaled display; a probe slot); at 11:51:35 `state.sh mini` read `trade` in `/state`
    (last seq 10490, `res` ok, 110 s old). The MacBook Pro: off, not changed.
  - **13 Dec 2026, 02:36:50: HelloLink 0.23.1.16 on the mini** (main cff26612, #721: the aura area beside the strip
    and strip object 32; HelloTrade and the reader unchanged). The companion's go at 02:36: the game closed and the
    mini's slots paused while the owner moves the mini to account B. The game's state: the check at 02:36:49 and after the install used a pattern that
    never matches the game (`pgrep -x "World of Warcra"`; the process is "World of Warcraft"), so it showed nothing.
    Seen in macOS's log (`log show`): loginwindow's `appDeath` for com.blizzard.worldofwarcraft at 02:21:29.450,
    no line from process "World of Warcraft" from 02:22 to 02:37, and a new process (19670) at 02:38:22. Inferred, not
    proved: no game ran at the install. The SavedVariables first: `HelloLink.lua` and its `.bak` for both accounts (4 files) in
    `dist/sv-backup-before-hellolink-0.23.1.16/`. The folder from `git archive cff26612 HelloLink`; the old one kept
    as `Interface/HelloLink-before-20261213T023650`; each of the 10 files' SHA-256 equal to the commit's; the `.toc`
    reads 0.23.1.16. `installed-vs-main.sh` after it: all GREEN (HelloCast 0.1.0, HelloForever 0.23.8, HelloLink
    0.23.1.16, HelloTrade 0.4.40, reader 30025ec). The MacBook Pro: off, not changed. The live check: `plan/01`
    section 32, not run yet.
  - **13 Dec 2026, 02:27:40: HelloTrade 0.4.40 on the mini** (main ca1d1496, #713: a buy's `ok` total is the purse's
    first fall, or the quote's total when no fall is measured within 10 s). Why now: the owner shut the MacBook Pro down "for a while" (about 02:20), so the mini runs the trading on
    account B and needs the whole trade set; the companion asked for it (its message, 02:2x). The game's state: the check before and after used the same pattern that never matches
    (see the 02:36:50 entry). Seen in macOS's log, as there: the game's `appDeath` at 02:21:29.450 and no line from it
    until 02:38. Inferred, not proved: no game ran at the install. The SavedVariables first: `HelloTrade.lua` for both accounts in
    `dist/sv-backup-before-hellotrade-0.4.40/`. The folder from `git archive ca1d1496 HelloTrade`; the old 0.4.39 one
    kept as `Interface/HelloTrade-before-20261213T022740`; each file's SHA-256 equal to the commit's; the `.toc` reads
    0.4.40. Between the 02:18 and 02:48 slots. `installed-vs-main.sh` after it: all GREEN (HelloCast 0.1.0,
    HelloForever 0.23.8, HelloLink 0.23.1.15, HelloTrade 0.4.40, reader 30025ec). The MacBook Pro: off, not changed.
  - **13 Dec 2026, 01:15:47: HelloLink 0.23.1.15 on the mini** (main 04d40f90, #717: `/hlink probe aura`, a probe only;
    the strip and the reader unchanged, reader 30025ec stays). A waiter on the game's process (`caffeinate -w`) ran the
    install after the owner quit the game (the game seen ended at 01:15:46, 3 s after the waiter returned; the
    quit's own time not measured). The SavedVariables first: `HelloLink.lua` and its `.bak` for
    both accounts (4 files) in `dist/sv-backup-before-hellolink-0.23.1.15/`. The folder from `git archive 04d40f90
    HelloLink`; the old one kept as `Interface/HelloLink-before-20261213T011547`; each of the 8 files' SHA-256 equal to
    the commit's; the `.toc` reads 0.23.1.15. The MacBook Pro: not changed (HelloLink 0.23.1.15, HelloTrade 0.4.40
    and reader 30025ec go with its once-a-day swap). The probe's result: `plan/01` section 31.
  - **13 Dec 2026, 00:13:56: HelloLink 0.23.1.14 on the mini** (main b1068a76, #714: `/hlink probe where`, a probe only;
    the strip and the reader unchanged, reader 30025ec stays). The game closed (no game process at the check). The
    SavedVariables first: `HelloLink.lua` and its `.bak` for each of the two accounts that have them (4 files) in
    `dist/sv-backup-before-hellolink-0.23.1.14/`. The folder from `git archive b1068a76 HelloLink`, moved in whole; the
    old 0.23.1.13 folder kept as `Interface/HelloLink-before-20261213T001356`; each of the 7 files' SHA-256 equal to
    the commit's. The companion's regression register after it and its app d7c1d6f (00:42, as it reported): 48 green,
    2 red (W13, an older row). The MacBook Pro: not changed; HelloLink 0.23.1.14 and HelloTrade 0.4.40 (#713, not
    installed anywhere yet) go with its once-a-day swap, with reader 30025ec. The probe's result: `plan/01` section 30.
  - **12 Dec 2026, 16:29:22: reader 30025ec on the mini** (main 30025ec7, #710: a start's looks read the window's top
    64 lines, the whole window once in ten; a look with no frame says so; the capture tool's `fail()` cannot abort).
    Built on the MacBook Pro under `mbp-run.sh` (15:26:58), copied to the mini. The companion's app closed at 16:29:15
    for this and its own install, and reopened at 16:30:25, with the owner's game (pid 63548) in the world (the app
    session's messages to this lane at those times).
    `install-reader.sh mini 30025ec... --prebuilt`; the earlier install is `reader-previous-39` (0697026). The reader
    (launch 16:30:12) listed the window at 10.53 s; its first look (one, with a frame, 1.17 s) saw the row; the first
    decided state at 11.78 s, then states about every 0.1 s (the reader's own log, `reader.log`). No crash report of
    the tool after 14:09:23 in `~/Library/Logs/DiagnosticReports` (read at 18:22). The MacBook Pro keeps reader c195cd47 until its once-a-day swap.
  - **12 Dec 2026, 14:09:25: reader 0697026 on the mini** (#709, the start's look waits 15 s; #706, squares of 1 pixel
    in a scaled-up capture; #707, the look-dump). It stayed blind until 14:13:36: macOS's capture service, replayd (up
    since 10 Dec 22:06, before the display change of 12 Dec), gave every capture 0 frames (`screenframeCount=0`). With
    the owner's yes, `kill` of replayd's process (launchd started a new one); the strip read `live` at 14:13:44 (the reader's
    log); this lane's `state.sh mini` reads from 14:16 to 14:17:48 gave `live`, age 0.01 to 0.09 s, seq 10542 to 11349. The procedure: `tools/diagnostics/README.md`, "The window gives no frame at all".
  - **11 Dec 2026, 12:23 and 12:24: HelloForever 0.23.8 on the mini and the MacBook Pro** (main 2fa79455, #700: the
    probe's default item removed). Both games were closed, so each `.toc` went in with its `.lua` files.
    - The mini: `install-hf-lua.sh mini` copied `Commands.lua`, `Core.lua` and `Snapshot.lua` at 12:23:11, each
      SHA-256 read back equal; the `.toc` at 12:23:14. `installed-vs-main.sh`: every add-on and the reader GREEN.
    - The MacBook Pro: the once-a-day swap of this lane (no reader change). `install-hf-lua.sh mbp` found it free
      (`mbp-free.sh`) at 12:24:33 and copied the same three files at 12:24:36, each read back equal; the `.toc` at
      12:24:50 (the game check found no game). `installed-vs-main.sh` on the MacBook Pro: every add-on and the reader
      GREEN, exit 0. The trade-path mark was written, and the trading and analysis sessions were told.
    - Live check: `plan/01` section 24, the check of 0.23.8, after the next visit with a scan on each Mac.
  - **10 Dec 2026, 18:27: reader c195cd47, HelloLink 0.23.1.13 and HelloCast 0.1.0 on the MacBook Pro** (main c195cd47,
    #695), its once-a-day swap after the 18:18 batch (the trading session: done 18:22:57, game closed).
    - The build: the companion asked at 18:23 ("MBP swap is go now"); `build-reader-mbp.sh` under the companion's
      `mbp-run.sh`, done 18:27:05. Main was then at af67be57 (#696, docs only); the build was made from c195cd47, the
      mini's commit, with the checkout detached at it for the build and back on main after.
      `mbp-run.sh 10` waited for and checked the free window itself before the build; the time it passed is not in
      the output kept here (only the build's end). The MacBook Pro's reader was not sampled during the build; the
      companion was installing its app there then. So the build may have run beside a live reader: the "Live
      build" route of `docs/handoff.md` (a departure, at the companion's request), recorded as such.
    - The SavedVariables first: HelloLink's two files (one for each account there) copied on the MacBook Pro to a
      backup folder in its home at 18:23:56.
    - "app closed (MacBook Pro)" at 18:27:19. Each act ran its own free-window check right before it started:
      the reader by `install-reader.sh mbp --prebuilt` (free 18:27:25, installed 18:27:27, `VERSION` read back equal to
      the commit, the earlier install kept as `reader-previous-20`); HelloLink by `install-addon-mbp.sh` (free
      18:27:28, installed 18:27:28, every file equal to the commit's, the old 0.23.1.8 kept outside AddOns);
      HelloCast the same way too (free 18:27:38, installed 18:27:39), from this file's swap list.
    - HelloCast out and back: the companion first wrote (18:29) that HelloCast goes on a Mac only when the healer
      plays there, so at 18:29:37 (free check passed, the game closed) the folder was moved out of AddOns. Its next
      message, written before it knew of the move, said HelloCast stays: its proof at 18:27:38 had passed with it. At
      18:30:16 (free check passed, the game closed) the folder went back into AddOns, both files equal to the commit's.
      The game did not start while it was out. Both Macs now have the same set.
    - The reader's start (the companion's reader check from 18:27:38, as it reported): the window listed at 15.16 s,
      the strip's first frame at 39.97 s, the first decided state at 40.03 s; its acceptance check all green.
  - **10 Dec 2026, 16:58: reader c195cd47 and HelloLink 0.23.1.13 on the mini** (main c195cd47, #695: the threat section, `fast.aggro`).
    - The build: `build-reader-mini.sh` from 16:46:13 to 16:57:39, after the companion's "build go" (14:13). The
      script's input guard refused at 14:13:40 and at 16:46:09 (input 21 s before). The owner said at 16:45, relayed by
      the companion, that the mini "is free for anything"; on that word the guard was set to 0 (`IDLE=0`): a departure
      from the idle rule, on the owner's word.
    - The checks: "app closed (mini)" at 16:57:50; at 16:58:07 no game process, no reader, the main checkout clean at
      c195cd47.
    - The SavedVariables first: four files in all (`HelloLink.lua` and its `.bak` for each of the two accounts) copied to
      `dist/sv-backup-before-hellolink-0.23.1.13/`; the old 0.23.1.12 folder kept outside AddOns as
      `Interface/HelloLink-before-20261210T165808`.
    - The reader: `install-reader.sh mini c195cd47 --prebuilt` at 16:58:12; `VERSION` read back equal to the commit;
      the earlier install kept as `reader-previous-35`.
    - The add-on: `hellolink install` (the installed reader) at 16:58:16, as `docs/handoff.md` gives it, with the 200
      slots; each of the 6 files' SHA-256 equal to the commit's; the `.toc` reads 0.23.1.13. HelloCast 0.1.0
      unchanged.
    - The reader's start (handshake step 6, the companion's reader check, 16:58 to 17:00, as it reported): pinned
      from the installed folder; the window listed at 32.25 s, the strip's first frame at 70.06 s, the first decided
      state at 70.18 s. The report gives no `/state` condition or age.
    - The same report: no party section seen. Separately, the game was on another character. The cause of the
      missing section is open (not measured).
    - Still to prove: `plan/01` section 29 (`fast.aggro` in a fight).
    - The MacBook Pro: not changed; reader c195cd47 and HelloLink 0.23.1.13 go with its once-a-day swap.
  - **10 Dec 2026, 10:26:54: HelloLink 0.23.1.12 on the mini** (main 44acbdbd, #692: `/hlink probe paint`).
    - The checks: no game process right before the backup and again right before the swap; an add-on-only
      install, so no build and no build go; the reader not touched (bb0552c stays).
    - The SavedVariables first: the four files (`HelloLink.lua` and its `.bak` for each of the two accounts) copied from
      the WTF folder to `dist/sv-backup-before-hellolink-0.23.1.12/`.
    - Departure: the folder was swapped by hand from `git archive`, not by `hellolink install` as
      `docs/handoff.md` gives it (the same way as at 03:58). The hash check below shows the result equal to
      the commit. Skipped with it: `hellolink install` also writes the 200 slot add-ons' manifests and empties
      their inboxes (`reader/hellolink/src/slots.rs`); the swap did not. All 200 slots still have both files.
    - The add-on: HelloLink as a whole folder from `git archive 44acbdbd`; the old 0.23.1.11 kept outside AddOns
      as `HelloLink-before-20261210T102654`; each of the 6 files' SHA-256 equal to the commit's; the `.toc` reads
      0.23.1.12. HelloCast 0.1.0 unchanged.
    - Still to prove: `plan/01` section 28, the paint probe in a few fights (the owner's hunter with its pet).
    - The MacBook Pro: not changed; 0.23.1.12 goes with its once-a-day swap, with bb0552c's set.
  - **10 Dec 2026, 03:58: reader bb0552c, HelloLink 0.23.1.11 and HelloCast 0.1.0 on the mini** (main bb0552c:
    #684 speed, pitch and breath; #687 the party section; #689 HelloCast and object 31).
    - The checks: the mini idle 12157 s, the game closed (no game process) at 03:56:00; the build by
      `build-reader-mini.sh bb0552c` from 03:56:00 to 03:57:46, with the app and its reader still running.
    - Departures: the build started without the app session's "build go" (`docs/handoff.md`, the reader's
      install, step 1); the app session was told "ready" after the build and agreed to the swap. No SavedVariables
      backup was made before the add-on swap (`docs/handoff.md`, "Before either"); the swap moved only the two
      add-on folders, and the WTF folder was not touched.
    - The add-ons at 03:58:09, the game closed: HelloLink and HelloCast as whole folders from `git archive bb0552c`;
      the old HelloLink 0.23.1.8 kept outside AddOns as `HelloLink-before-20261210T035809`; each file's SHA-256 equal
      to the commit's. HelloCast is new and stays off until a character types `/hcast on`.
    - The reader at 03:58:13, by `install-reader.sh mini bb0552c --prebuilt`, after the app session's "app closed
      (mini)" at 03:58:07 (the app closed for the swap only); `VERSION` read back equal; the earlier reader kept in
      `reader-previous-34`. The app session was told at once, before its 04:18 slot work, and reopened the app at
      03:58:21 (its report: the reader serving, condition waiting with the game closed). Read at about 04:00: the
      `hellolink watch` pid 135 started at 03:58:21 from `~/Library/Application Support/HelloLink/reader/`, after
      the install; `/state` gave `condition` "waiting" and `age` null (no frame yet: the game closed).
    - Still to prove: the reader's first game start on the mini (the party section and object 31 live), in a gap
      when the mini is free.
    - After: `installed-vs-main.sh` gave GREEN for HelloCast 0.1.0, HelloForever 0.23.7, HelloLink 0.23.1.11,
      HelloTrade 0.4.39 and the reader.
    - The MacBook Pro keeps its earlier versions until its once-a-day swap. Live checks: `plan/01` sections 25
      (speed, pitch, breath; the walk session), 26 (the party) and 27 (HelloCast's keys; a priest in a party, under
      an envelope from the owner).
  - **9 Dec 2026, 15:29: HelloForever 0.23.7 (0d2bc78, #677) on the MacBook Pro**, after the 15:18 batch ended at
    15:26:04, on the app session's "addon go (mbp)".
    - The window: the day's once-a-day swap was the reader's, at 04:21:26 (below); HelloTrade 0.4.39 at 07:56:54
      was a live-fault exception. This was a second planned swap that day. The app session, which coordinates the
      MacBook Pro's swaps, sent the go after the analysis lane's freeze of six slots ended.
    - The checks: the game was closed at 15:28:50 (`pgrep -x`). The trading account's saved file (written 15:25)
      held no `scanProbe`, so the probe runs on 279938 by the build's default.
    - The copy: `install-hf-lua.sh mbp 0d2bc78` ran `mbp-free.sh 2`, which found the machine free at 15:29:00. It
      copied `Commands.lua`, `Core.lua` and `Snapshot.lua` at 15:29:02, each hash equal to the commit's (backup of
      the old `.lua` files: `before-HelloForever-0.23.7-lua-20261209T152902`).
    - The `.toc`: written beside the old file and renamed at 15:29:07. A game check (`pgrep -x`) ran right before
      it. No `mbp-free.sh` ran again before it (a departure from the handoff's Game or AddOns changes); it came 7 s
      after the script's check, inside that check's 2 minutes.
    - Not done (a departure from the handoff's addons rule): no copy of the SavedVariables in `dist/` before the
      install. The `.lua` copy and the `.toc` write do not touch the saved files; the game writes them.
    - The result: `installed-vs-main.sh` on the MacBook Pro (main 6c817ac) gave HelloForever 0.23.7, HelloLink
      0.23.1.8, HelloTrade 0.4.39 and reader 3d80749 GREEN, exit 0. The game loads 0.23.7 at its next start, for
      the 15:48 slot.
  - **9 Dec 2026: HelloForever 0.23.6, then 0.23.7, on the mini** (#676, #677; `plan/01` section 24). Each went in
    by `install-hf-lua.sh mini`, which copied the changed `.lua` files: 0.23.6 (70f2df5) at 14:00:02 (backup
    `before-HelloForever-0.23.6-lua-20261209T140002`), 0.23.7 (0d2bc78) at 14:08:41 (backup
    `before-HelloForever-0.23.7-lua-20261209T140841`; the copy ended at 14:08:42). The game was closed at each
    install: the lane checked it before the script ran and again after it. Then, with the game still closed, it
    wrote the release's `.toc` beside the old file and renamed it. Between 15:20 and 15:29, after the account
    switch, `installed-vs-main.sh` (main f88a493) gave HelloForever 0.23.7, HelloLink 0.23.1.8, HelloTrade 0.4.39
    and reader 3d80749 GREEN. The MacBook Pro kept 0.23.5 until 15:29:07 (the entry above).
  - **9 Dec 2026: HelloTrade 0.4.39 (#672) on both Macs; reader 3d80749 on the MacBook Pro too**. 0.4.39 makes the
    next `mail` take wait until all of the last take's units show in the bags. When some never show, it logs the
    take as incomplete with the missing units and goes on at the wait's limit (414 section 15.18).
    - The mini: 07:37:48, with the game closed. `HelloTrade.lua` went in by `install-hf-lua.sh` (backup
      `before-HelloTrade-0.4.39-lua-20261209T073748`), then the `.toc` was written beside its copy and renamed.
      `installed-vs-main.sh` gave HelloTrade 0.4.39 GREEN.
    - The MacBook Pro: 07:56:54, by `install-hellotrade-mbp.sh` (the game closed since 07:51:30, the machine free);
      every file equal to 3b7864d's. This was a live-fault exception to the once-a-day rule, which the trading
      session asked for. The 07:48 slot was refused at 07:42:02 because main had 0.4.39 and the MacBook Pro 0.4.38
      (LESSONS, 9 Dec 2026).
    - Reader 3d80749 on the MacBook Pro: 04:21:26, by the handshake (the app closed at 04:21:19, after the 04:18
      batch; 8173df7 kept in `reader-previous-19`). The app session's check after it: C − B 0.05 s, seq 3,
      D − C 0.35 s, 25 looks all with a frame, no capture decline, no interrupted stream.
  - **9 Dec 2026: reader 3d80749 (#670) on the mini** (history: the MacBook Pro got 3d80749 at 04:21:26, above). #651's goal is met, by the lead's decision:
    C - B was 0.10 s and 0.12 s at the mini's two game starts with 3d80749 (`docs/plans/651.md`, Outcome). The
    one-day reading of #651's acceptance, on both Macs, is still to do. All
    times are London. The times of a start are seconds from the reader's launch: A the window listed, B the strip's
    first frame (from 7933174 on, with the window listed: the end of the first look that saw the row; with 8173df7,
    the strip frame's own display time), C the first decided state,
    D the stream's first frame fed (`docs/STRIP.md`).
    - The MacBook Pro: 8173df7 was installed at 00:21:18. The earlier reader (f2b4cef) is kept in
      `reader-previous-18`. Its game start: the window was listed at 17.59 s. macOS declined the capture (TCC)
      at 17.65 s and 17.95 s: the binary was new. Three window starts failed, and the reader fell back to the old
      search. A frame of the window came at 60.86 s. B was 61.16 s (seq 6), C 61.29 s.
    - History: the MacBook Pro kept 8173df7 until 04:21:26, when it got 3d80749 in the day's one swap (above).
    - The mini, 8173df7: installed at 00:29:44 (`reader-previous-30` = 47b9c74). Its game start: the window was
      listed at 15.59 s. The window's stream was opened again at 35.30 s. It was interrupted at 38.75 s, 42.18 s
      and 46.05 s. macOS declined the capture (TCC) at 54.20 s. B and C were both 62.08 s (seq 152).
    - The mini, 7933174 (#667): installed at 02:16:51 (`reader-previous-31` = 8173df7). At 02:17 the game's realm
      was down. The game start at 02:51: the window was listed at 1906.84 s. B was 1945.82 s (seq 10), C 1949.90 s
      (C - B 4.08 s). 7 looks, all with a frame. No `interrupted` after the row was seen. The CPU in 70 s:
      hellolink +0.55 s, its child +0.07 s, `replayd` +2.43 s.
    - The mini, b81573f (#668): installed at 03:04:53 (`reader-previous-32` = 7933174). Its game start: the window
      was listed at 15.69 s. B was 57.99 s (seq 4), C 60.38 s (C - B 2.39 s). 9 looks. No `interrupted`.
    - The mini, 3d80749 (#670): installed at 03:39:57 (`reader-previous-33` = b81573f).
      - The first game start: A 24.07 s, B 58.26 s (seq 52), C 58.36 s (C - B 0.10 s), D 60.40 s. 7 looks in
        20.50 s (the longest 3.03 s). 18 listings (11 not listed; 4 of them said "declined TCCs": the binary was
        new) in 5.05 s. The CPU of `replayd`: +2.15 s in 75 s.
      - The second game start, the same binary: A 149.16 s, B 180.77 s (seq 6), C 180.89 s (C - B 0.12 s),
        D 183.13 s. 8 looks in 26.32 s (the longest 5.03 s). 15 listings (7 not listed) in 2.83 s. No TCC decline.
        The CPU in 54 s: hellolink +0.38 s, `replayd` +2.06 s.
    - In these starts, macOS declined the capture (TCC) only at a new binary's first game start. The declines' effect on the start is not measured.
  - **8 Dec 2026: reader f2b4cef (#660) on both Macs, after a rollback of 6c90d83** (history: replaced by the
    entry above). All times are London.
    - The fault in 6c90d83: after 3 failed window starts, the wait never ended. The MacBook Pro missed the 18:18
      slot.
    - The rollbacks: the MacBook Pro went back to a70a913 at 18:27:44. The mini went back to 010000f at 18:29:16.
    - #660 (f2b4cef): after 3 failed window starts, the reader falls back to the old search.
    - The mini: f2b4cef was installed at 19:33:35. The earlier reader (010000f) is kept in `reader-previous-28`.
    - The mini, after the install. All times are seconds from the launch.
      - The window was listed at 32.82 s.
      - The window stream failed from 35 s to 57 s.
      - The reader fell back to the old search at 57.16 s.
      - The looks worked from 63.29 s.
      - The `start:` note gave B 80.36 s (seq 124) and C 81.23 s.
    - The MacBook Pro: the app session reported the app closed on the MacBook Pro at 20:24:22. The install script
      waited on a slot-busy from 20:24:29. It found the Mac free at 20:27:09. f2b4cef was installed at 20:27:11.
      The earlier reader (a70a913) is kept in `reader-previous-17`.
    - The MacBook Pro, a real game start at 20:27. All times are seconds from the launch.
      - The window was not listed at 8.42 s.
      - The window was listed at 19.32 s.
      - The window stream gave "interrupted" at 20.66 s, 21.36 s and 21.95 s.
      - The reader fell back to the old search at 21.95 s.
      - The window gave no row at 22.80 s.
      - Display 0 gave a row at 44.93 s.
      - The strip's first frame came at 45.28 s (seq 21).
      - The `start:` note came at 45.30 s.
    - On both Macs the window stream failed during the game's load. Then the reader used the old search.
    - The real start latency is not measured. The old search samples at intervals.
    - The next fix is deb0bcb (#662). With it, the reader opens the window's own stream again at the first window
      frame. It is merged. It is not installed yet.
    - Open from #662's round 2 review: a pid change does not end a running display stream. Main had this before,
      on the display path only.
    - Also open from that review: the first retry after a re-streamed display fails has no pause.
  - **8 Dec 2026: reader 6c90d83 (#651: #653 and #655) on both Macs, by the handshake** (history: rolled back on
    both Macs at 18:27:44 and 18:29:16, then f2b4cef, the entry above).
    - The capture tool is built from the reader's own source. So the tool's `band` line came with each reader.
    - The mini: the app session gave its build go. The mini was idle then: the game was closed, with no input.
      The build ended at 07:33:32. The app session closed the app at 07:33:40. The reader was installed at
      07:33:46. The earlier reader is kept in `reader-previous-27`.
    - The mini after the install: the app session reopened the app at 07:34:05. The reader started at 07:34:06,
      and its local API answered. The app session's acceptance check gave green on all its rows (K1 to K6).
      The `VERSION` read back 6c90d83 at 18:03.
    - The MacBook Pro: the app session gave its build go after the 08:18 slot. The build ran there under the
      companion's `mbp-run.sh` and ended at 08:39. The app session closed the app at 17:59:48. The free-window
      check gave the window at 17:59:56. The reader was installed at 17:59:58. The earlier reader is kept in
      `reader-previous-16`.
    - The MacBook Pro after the install: the app session reopened the app at 18:00:04. The reader waited, with
      no game (the app session's report of 18:00; no `/state` read of mine). The acceptance check gave green on all rows but K6 (the app's version, from another session's
      install). The `VERSION` read back 6c90d83 at 18:03.
    - The verbs gate on the MacBook Pro (`live-features.pl`, `STRICT=1`, the trading log of that Mac). Each
      run's exit status was not kept: the output went through `tail`.
      - After the 07:23 probe (its run time was not kept), main 4242a1c, the old reader a70a913, the game open.
        21 rows: the T rows of the probe (mode, strip, ping, cancel, bags, keys, cached, ownkeys, owned, price,
        search, tradestrip), S-fast, S-time, S-rate and the R rows state, events, clients, frames, scan and owned.
        GREEN 13, RED 0, NONE 8.
      - About 07:52, main 6c90d83, the old reader. 13 rows: the T rows of the first run, with post. GREEN 9, NONE 3, RED 1. The RED row was
        `T-tradestrip`: it reads `/state` now, and the game was closed (game check at 07:51:51).
      - About 08:22, main 6c90d83, the old reader. 7 rows: T-search, T-buy, T-mail, T-owned, T-mode,
        T-tradestrip and R-state. GREEN 5, NONE 0, RED 2. The RED rows were `T-tradestrip` and `R-state`. The
        game check in the same command, right after the gate, gave closed.
      - Proved by live use on 8 Dec: ping, cancel, bags, keys, cached, mode, owned, price, post, search, buy
        and mail. Not proved yet: ownkeys and strip.
    - Open: the new reader's `start:` notes at each game start over one day, on both Macs. #651's acceptance is
      under 1 s from the strip's first frame to the first decided state. The note has limits (#655): its clock
      can leave out time in the capture queue; the fall-back note leaves out the first look; a start with no
      decided state gives no note. So each game start of that day must be accounted for, with or without a
      note. Also open: the reader's CPU while the whole window streams at login and loading.
  - **8 Dec 2026, 02:20 to 02:22: the MacBook Pro brought to main a70a913 (the trading role moved back there)**.
    - Before: the `.toc` versions were HelloForever 0.22.0, HelloLink 0.21.0.3 and HelloTrade 0.4.3, and the
      reader was cf65564. Some `.lua` files there were newer than their `.toc` (the earlier records).
    - The reader a70a913 (#650) was built there under the companion's `mbp-run.sh`. The build paused from
      02:14:10 to 02:19:12 for a slot and ended at 02:20:03.
    - The companion's app session closed the app at 02:20:29. The reader was installed at 02:20:50. Its
      `VERSION` read back equal.
    - The three add-ons came from `git archive a70a913`. Each went in as a whole folder with the game closed, at
      02:21:35, 02:21:37 and 02:21:40. The free-window check ran before each. HelloForever's saved variables
      were copied to the backups first.
    - HelloForever also got `HISTORY.md`, which the package leaves out. It was moved out at 02:22:03.
    - `tools/diagnostics/installed-vs-main.sh` ran there at 02:22 (main f7fbebe): GREEN for the three add-ons
      and the reader, exit 0.
    - Open: every capability is unproved there until the trading session's read-only probe batch and
      `live-features.pl` with `STRICT=1` (`SINCE` 1796696500). That check can exit 0 with MANUAL rows, so each
      MANUAL row stays open until it is checked by hand.
  - **7 Dec 2026, 22:24: reader 010000f on the mini again (a rollback)**. The 22:18 slot was the first on da9d25e.
    The app's worker stopped it with its no-reader stop at 22:20:09. Before a key, the worker's last state from
    `/events` stayed older than its limit for the whole 3 s wait. `/state` was fresh then. Source: the app session's
    stop record. The reader's record of that run (`2026-12-07-2203.jsonl`, replayed) holds about 8 decided states a
    second from 22:19:40 to 22:20:20, with no gap over 0.6 s and one session. The diff from 010000f to da9d25e (#647)
    changes no line of `watch`, the API or its flags. The cause is not proven. The reader logs no `/events` client and
    no drop. At the app session's request, and by the handshake ("app closed (mini)" 22:24:42), the folder
    `reader-previous-25` (`VERSION` 010000f) was copied back as `reader` at 22:24:50. The binary is byte-equal to it,
    and the capture source is equal to da9d25e's. da9d25e is kept as `reader-previous-26`. No build. At 22:26
    `installed-vs-main.sh` gave HelloForever 0.23.5, HelloLink 0.23.1.8 and HelloTrade 0.4.38 GREEN, and the reader
    RED (010000f: its reader files differ from main's), as this rollback makes it.
  - **7 Dec 2026, 22:01: reader da9d25e on the mini** (#647: `hellolink serve` removed, with the `hinted` path of
    `rows_of_images` that only `serve` used; `watch`, its routes, its flags and the strip format are unchanged; trade
    path changed: none). Main moved at 21:20 with no install. At 21:21 `installed-vs-main.sh` gave the reader RED; the
    trading lane saw the same at 21:51 (its row C18). The build ran on the mini, under the owner's allowances of 3 Dec
    (a build on an idle mini) and 6 Dec (builds on the mini at any time while the MacBook Pro is paused), both in
    `docs/owner-decisions.md`. It started on the app session's "build go" (21:54: the 21:48 slot's "trade done", the
    game closed). It waited for 120 s with no human input, then built at background priority with the app and its
    reader running (`build-reader-mini.sh`, done 22:01:17). The app session closed the app at 22:01:24 for the swap
    only. `install-reader.sh mini da9d25e --prebuilt` installed it; `VERSION` read back at 22:01:30. The earlier reader
    is kept in `HelloLink/reader-previous-25`. Right after, `installed-vs-main.sh` gave every line GREEN, exit 0. The
    app session reopened the app at 22:01:37. The MacBook Pro is paused.
  - **7 Dec 2026, 04:37: HelloTrade 0.4.38 on the mini** (#636: in its inbox wait, while no inbox update has come,
    a `mail` reads `C_Mail.CanCheckInbox()` at each tick until it says yes, then calls `CheckInbox()` once; the reads
    stop after that call, also when it raises; a failed Accept hook logs the
    types of `C_SecureTransfer` and its `TakeMailMoney`; 414 section 15.18; the trading session's 04:18 report). In the
    window of the trading session's "game closed" (04:21:18, next open 04:44), with the game closed (the game check by
    the executable's path, `closed` at 04:37:11), `HelloTrade.lua` and `HelloTrade.toc` of main d5569f8 were written
    beside their copies and renamed at 04:37:12; all four files' SHA-256 equal the commit's; the `.toc` says 0.4.38.
    Backup `before-HelloTrade-0.4.38-20261207-043711`. The install wrote only those two files in the addon folder,
    so the trading account's saved settings were not touched. The MacBook Pro is paused and keeps 0.4.35. Live check
    `plan/06` L48.
  - **7 Dec 2026, 04:21: HelloLink 0.23.1.8 on the mini** (#634: a lost target's object 2 is built with priority at the next
    decision its once-a-second limit allows, and its `null` goes before other waiting versions once the send under way
    and at most one refresh decision end; before, it waited for its turn in the scan, up to about 5 s;
    `docs/STRIP.md` section 6; the walk session's report). On the trading session's "game closed" (04:21:18), with the game closed (the
    game check by the executable's path, `closed` at 04:21:32), HelloLink's `Strip.lua` and `HelloLink.toc` of main
    94897cd were written beside their copies and renamed at 04:21:33; all five files' SHA-256 equal the commit's; the
    `.toc` says 0.23.1.8. Backup `before-HelloLink-0.23.1.8-20261207-042132`. No reader change (010000f stays). Live
    check `plan/01` section 23. The MacBook Pro, paused, is unchanged.
  - **7 Dec 2026, 02:58: reader 010000f and HelloLink 0.23.1.7 on the mini** (#631: the soft name section,
    `docs/STRIP.md` section 8; the walk session's request). The reader of main 010000f was built under the mini lock
    (02:51:30 to 02:54:38) and installed with `install-reader.sh mini 010000f --prebuilt` at 02:58:13, after the app
    session's "app closed (mini)" at 02:58:08; the earlier reader is kept in `reader-previous-24`; `VERSION` says
    010000f0c9468a1496d449ee127eaf1278072f1d. On the trading session's "game closed" (since 02:53:07), with the game
    closed (the game check by the executable's path, `closed` at 02:58:24), HelloLink's `Strip.lua` and
    `HelloLink.toc` of main 010000f were written beside their copies and renamed at 02:58:24; all five files' SHA-256
    equal the commit's; the `.toc` says 0.23.1.7. Backup `before-HelloLink-0.23.1.7-20261207-025824`. Whether the
    client names a game object for `UnitName("softinteract")` is not yet seen: in-game check `plan/01` section 22.
    The MacBook Pro, paused, is unchanged.
  - **7 Dec 2026, 00:52 to 00:54: reader 933f823 and HelloLink 0.23.1.6 on the mini** (#629: the soft section,
    `docs/STRIP.md` section 8; the walk session's request). The reader of main 933f823 was built under the mini
    lock (00:45:29) and installed with `install-reader.sh mini 933f823 --prebuilt` at 00:52:42, after the app
    session's "app closed (mini)" at 00:52:36; the earlier reader is kept in `reader-previous-23`; `VERSION` says
    933f823c54fbf53ae8cc1e46911166e1bdae316c. On the trading session's "game closed 00:50", with the game closed
    (the game check by the executable's path, `closed` at 00:53:57), HelloLink's `Strip.lua` and `HelloLink.toc` of
    main 933f823 were written beside their copies and renamed at 00:53:57; all five files' SHA-256 equal the
    commit's; the `.toc` says 0.23.1.6. Backup `before-HelloLink-0.23.1.6-20261207-005357`. Whether Forever answers
    `UnitGUID("softinteract")` is not yet seen: in-game check `plan/01` section 21. The MacBook Pro, paused,
    keeps its reader and 0.23.1.5's `Strip.lua`; its `.toc` line still waits there (`docs/handoff.md`).
  - **6 Dec 2026, 23:51: HelloTrade 0.4.37 on the mini** (#627: a `mail` ends `noanswer`, why 39, at the first take
    with no effect; the mailbox open and close in the log; 414 section 15.18). On the trading session's "game closed
    23:51", with the game closed (this lane's game check by the executable's path, `closed` at 23:51:23),
    `HelloTrade.lua` and `HelloTrade.toc` of main 22dd584 were written beside their copies and renamed at 23:51:23;
    all four files' SHA-256 equal the commit's; the `.toc` says 0.4.37. Backup
    `before-HelloTrade-0.4.37-20261206-235123`. The trading account's saved settings were not touched. The MacBook
    Pro is paused and keeps 0.4.35. Live check `plan/06` L47.

  - **6 Dec 2026, 22:23: HelloTrade 0.4.36 on the mini** (#625: the house-open log, 414 section 15.1). At the trading
    session's request, with the game closed (this lane's game check by the executable's path, `closed` at 22:23:23,
    a wait from 22:14 while the 22:18 slot ran), `HelloTrade.lua` and `HelloTrade.toc` of main 757a43c were written
    beside their copies and renamed at 22:23:23; all four files' SHA-256 equal the commit's; the `.toc` says 0.4.36.
    Backup `before-HelloTrade-0.4.36-20261206T222323`. The trading account's saved settings were not touched. The
    MacBook Pro is paused and keeps 0.4.35. Live check `plan/06` L46.

  - **6 Dec 2026, 18:43: the mini's addons brought to main 4fbee23.** The trading session found the mini's
    HelloTrade still 0.3.2 (the 3 Dec install below) while its batch used 0.4.x verbs, and no `trade.complete` in its
    17:48 and 18:18 slots. Also stale: HelloForever 0.23.1 and HelloLink's `.toc` 0.23.1. The mini's game was closed
    (this lane's game check by the executable's path, `closed`); the companion was told before. HelloTrade 0.4.35:
    the whole folder from `git archive`, moved in at 18:43:55, the old one kept beside AddOns
    (`HelloTrade-before-0.4.35-20261206T184355`). HelloForever 0.23.5: `install-hf-lua.sh mini` copied `Commands.lua`,
    `Core.lua` and `Snapshot.lua` at 18:44:11 (backup `before-HelloForever-0.23.5-lua-20261206T184411`), after a copy of
    each account's `HelloForever.lua` save (`sv-before-hf-0.23.5-…`); HelloLink's `.lua` were already 0.23.1.5's
    (13:17:55, below). Both `.toc` files at 18:44:18 (backup `before-toc-20261206T1844…`). Every installed file's
    SHA-256 equals the commit's (`HISTORY.md` not installed). Why the 17:48 and 18:18 slots gave no
    `trade.complete` is not proven. Observed: HelloTrade 0.3.2 has no `strip scan` setting (0.4.9 added it), and the
    trading account's saved settings had no `scan = true`; at 17:48:49 `GET /state` gave a trade header (format 2,
    2 lines of 2,560 squares) with scan id 0 and 0 chunks, which shows only that the reader read a header then.
    Under 0.4.35, `scan = true` is the condition for a scan drawn with trader mode off (`Strip.lua`, `transfer()`;
    414-strip section 8). The trading session reports that, with the game closed, it added `["scan"] = true` to
    that account's saved HelloTrade settings (a backup kept); it loads at the next login. Live check: the next slot's
    `trade.complete`, or the trade header and the slot's scan end.

  - **6 Dec 2026, 15:33: the mini's reader 32d6190 with `--frames`** (#622: the capture tool copies a saved frame's
    pixels; `docs/specs/409.md` section 6). The live run is on the mini, not the MacBook Pro, by the owner's choice
    ("Sure use mini"): the MacBook Pro's load average was about 31, the mini's about 5, and the walker records on the
    mini. The build route was the companion's ("route as written ... `build-reader-mbp.sh 32d6190` on the MBP under
    mbp-run now"): `mbp-run.sh` waited past the 15:18 slot by itself, and the build ended at 15:33, beside the MacBook Pro's live reader (a departure, as at 13:18; that
    reader was not sampled during the build). The handshake: "app closed (mini)" 15:33:25; `install-reader.sh mini
    32d6190 --prebuilt` found no reader running and installed at 15:33:31, `VERSION` equal, the old one kept as
    `reader-previous-22`; "reader ready 32d6190, built" and "reader installed 32d6190…" sent; the companion reopened at 15:33:39. Its marker `frames-on` makes
    its app pass `--frames`. The mini's readers of 32d6190 (`ps` start, command line, `GET /frames`):
    15:33:40 `--frames` (the void run below); 15:44:10 without; 15:50:15 `--frames` (step 2, the first on band and
    step 4); 15:55:36 without (the off band); 15:56:28 `--frames`, live, age 0.06 s at 15:56:53 (now). The MacBook Pro
    still runs cf65564 without `--frames` (below).
    Section 11 on the mini, live, the character still in the game. The run of 15:38 is void: an iOS Simulator booted
    at 15:37 to 15:39 and the load average rose to 343.
    - Step 1, cf65564 (14:44 to 14:57; readers 21081, 37310 with `--frames`, 44463): new frames a second A 8.90,
      B 9.02, A' 8.91; 0 seq missed; no gap over 0.5 s; no failed read or `layout` failure. The game's frame rate by
      minute: A 51.5, 52.0, 52.5; B 49.0, 49.5, 49.9; A' 51.9, 50.0, 52.0 (B 4.81 to 4.95 % under A, the limit 5 %).
      CPU: the tool 3.2 %, the reader 2.7 %, `replayd` 3.1 to 3.2 % in all three. Passed.
    - Step 2, cf65564 (14:59): failed. In each tool the stream stopped after 3 saved frames; 13 tools in 120 s,
      39 JPEGs; the strip fell to 1.17 frames a second, with gaps up to 8.2 s. #622 fixed it.
    - Step 2, 32d6190 (order 15:52:00 to 15:54:00, `every` 20, `scale` 0.5; reader 15:50:15, tool pid 16417): one
      tool line and its end line, the same pid; `eligible` 5742, `selected` 288 (= ceil(5742 / 20)), `saved` 288, no
      drop line, `strip_dropped` 0; 288 JPEGs and 288 lines, one for one; `display_ns` strictly rises; the first
      `strip.jsonl` line 0.001 s after `on_ns`, the last 0.469 s before `through_ns`, the largest gap 0.541 s (the
      limit 1 s); 287 of 288 joins usable (one line with no strip line). `hellolink health`: 8.97 new frames a second
      in the minute before, 8.89 in the order, 8.93 in the 30 s after; no gap, 0 seq missed, no failed read or
      `layout` failure. The tool's selection began at its first eligible sample, 0.001 s after `on_ns`;
      `callback_ns - display_ns` 0.49 to 9.43 ms. The strip numbers are compared with step 1's B (cf65564: the
      reader's strip path did not change in #622). Not complete: the game's frame rate in the order was not sampled.
    - Step 3, partly. The bands were taken on (15:51:06), off (15:56:00), on (15:56:53), not off, on, off; the off/off
      pair is open. Every band decodes with no check failed, every alpha byte is equal, and the aligned pairs have
      1488 and 2399 equal pixels, against 300 to 851 when one band is shifted by 1 or 2 pixels (off/off and on/on at
      other times: 1220 and 1279). Checks (a) and (b) by decoded value, and the trade area's own check, were not run
      (the squares are 1 pixel on the mini, so (d) has nothing inside an edge). Open: the full step 3, off, on, off.
    - Step 4 (`every` 1, `scale` 1.0, 30 s, reported only): 425 of 1412 saved, the rest busy drops; the strip 8.97
      frames a second, no gap.
    The walker uses `--frames` on the mini from 6 Dec 2026, 16:00, on steps 1 and 4, step 2 but for the game's rate, and the strip's own
    health (the lead's call; step 2's game rate and step 3's full form are open). Next: those two, 32d6190 on the MacBook Pro, then the
    default.
  - **6 Dec 2026, 13:56: both readers of main cf65564** (history: the mini runs 32d6190 since 15:33:31, above; the
    MacBook Pro still runs cf65564 without `--frames`) (#618, #617: frames of the game's window from the strip's own
    stream, `docs/specs/409.md`; #619, #620: the rate section). The frames capability is off: neither command line has
    `--frames`, so the strip's path is as before; `GET /frames` answers `"capability": false`. A live build, at the
    companion's request ("reader cf65564 route = live build on the MacBook Pro under mbp-run.sh, at background
    priority"), a departure from `docs/code-standards.md` (The MacBook Pro, Builds there): `build-reader-mbp.sh` from
    13:18:10 to 13:55:04, the compilers paused by `mbp-run.sh` from 13:47:16 to 13:54:18 for a slot. The MacBook Pro's
    reader read `live` before (13:18:06, age 0.11) and after (13:55:14, age 0.05); it was not sampled during the build.
    The build gave one `unused_imports` warning on macOS that Linux CI does not show; its source line is not yet located. The mini:
    "app closed (mini)" (13:55:31; its game closed), `install-reader.sh mini cf65564 --prebuilt` installed at
    13:55:35, `VERSION` equal, the old one kept as `reader-previous-21`; the reader started at 13:55:41 (`ps`),
    `waiting` (no game, so no frame age). Neither machine's reader was sampled during the build. The MacBook Pro: "app closed (MacBook Pro)" (13:55:56), `mbp-free.sh` free at 13:56:02,
    installed at 13:56:04, `VERSION` equal, the old one kept as `reader-previous-14`; the reader started at 13:56:17
    (`ps`), `live` at 13:56:53 (the companion); this lane's later `/state` read `live`, age 0.08 s. Next: the live baseline of `docs/specs/409.md` section 11 on the MacBook Pro (in a window
    the companion picks, with a `/reload` first so that HelloLink 0.23.1.5 loads); `--frames` on the mini only after section 11's live
    steps 1 to 3 pass (the walker does not call `/frames` before that, section 11; the full-rate run is reported only). The 44212bf entry below is history.
  - **6 Dec 2026, 13:17 and 13:24: HelloLink 0.23.1.5's `Strip.lua` on both Macs** (main cf65564, #619 and #620: the
    rate section, the game's frame rate in the strip). `HF_ADDON=HelloLink install-hf-lua.sh`: the mini at 13:17:55,
    the MacBook Pro at 13:24:15 (after `mbp-free.sh`); each SHA-256 read back equal; the old files in the HelloLink
    backups folder. It loads at each game's next `/reload`; the `.toc`'s version line goes in at the next close.
  - **6 Dec 2026, 03:57: both readers of main 44212bf** (#601: the gains section, keyboard focus gains for an app
    reader; `docs/STRIP.md` section 8). Built once with `build-reader-mbp.sh` under the companion's `mbp-run.sh`, at its
    request (the gains field: "Until it lands, keys stay off."). The mini: "app closed (mini)" (the companion, app closed
    03:57:00; its game closed), `install-reader.sh mini 44212bf --prebuilt` (the main checkout at that commit) installed
    at 03:57:07, `VERSION` read back equal, the old one kept as `reader-previous-20`; the app started the reader at
    03:57:15 (`ps`). The MacBook Pro: "app closed (MacBook Pro)" (03:57:23), `mbp-free.sh` free at 03:57:27, installed
    at 03:57:29, `VERSION` equal, the old one kept as `reader-previous-13`; the reader started at 03:57:36 (`ps`); about
    04:00 its `/state` gave `"focus": {"box": 0, "gains": 9}` (that Mac's game had loaded HelloLink 0.23.1.4). Not yet
    seen: a gain between two frames with `box` 0 on both, nor `"box": 1` (`plan/01` section 19). The mini's `/state`
    with `gains` is not yet read: its game was closed at the install (the companion, 03:57:00); by the companion's
    report of about 03:58 it sends the mini's `/state` focus when the owner next starts the game. Still open from a59cf68's record (44212bf keeps its layer-0 filter): what opens the
    game's off-screen menu window, and whether one caused the 4 Dec 18:19:22 fall-back to display 0; and the check that
    the reader still reads the game's window while such a menu window is open (a live one has not been seen since the
    fix).
  - **6 Dec 2026, 03:43: HelloLink 0.23.1.4's `Strip.lua` on both Macs** (main 44212bf, #601). `install-hf-lua.sh`
    with `HF_ADDON=HelloLink`: the mini at 03:43:14 (backup `before-HelloLink-0.23.1.4-lua-20261206T034314`); the
    MacBook Pro at 03:43:15 (`mbp-free.sh` free at 03:43:14; backup `before-HelloLink-0.23.1.4-lua-20261206T034315`).
    Each SHA-256 (`724b4789738da8cd...`) matched that at `44212bf`. The `.toc` version line (0.23.1.4) was to wait for each
    game's close (history: 0.23.1.5's line is the one that waits now); the `.lua` loads at its next `/reload`. The MacBook Pro's game had loaded it by about 04:00.
  - **6 Dec 2026, 02:58 and 03:06: both readers of main 5d77141** (#598: the focus section, keyboard focus for an app
    reader; `docs/STRIP.md` section 8). (history: 44212bf replaced both at 03:57:07 and 03:57:29) Built once with `build-reader-mbp.sh` under the companion's `mbp-run.sh`, at its
    request ("Use the written procedure"), the MacBook Pro held from 02:56:48. The mini: "app closed (mini)" (the
    companion, app closed 02:58:27), no reader running (`pgrep`), `install-reader.sh mini 5d77141 --prebuilt` (the main
    checkout at that commit) installed at 02:58:42, `VERSION` read back equal, the old one kept as `reader-previous-19`;
    the app started the reader at 02:58:51 (`ps`); `/state` answered with a moving `time.ms`. The MacBook Pro: "app
    closed (MacBook Pro)" (app closed 03:06:18), `mbp-free.sh` free at 03:06:25, installed at 03:06:27, `VERSION` equal,
    the old one kept as `reader-previous-12`; the reader started at 03:06:38 (`ps`); `/state` `live`, age 0.03 s, with
    `"focus": {"box": 0}` (that Mac's game had loaded HelloLink 0.23.1.3). Its open checks moved to 44212bf's record.
  - **6 Dec 2026, 01:48 and 01:59: HelloLink 0.23.1.3's `Strip.lua` on both Macs** (main 5d77141, #598).
    (history: 0.23.1.4 replaced this file at 03:43:14 and 03:43:15)
    `install-hf-lua.sh` with `HF_ADDON=HelloLink`: the mini at 01:48:39 (backup
    `before-HelloLink-0.23.1.3-lua-20261206T014839`); the MacBook Pro at 01:59:21 (`mbp-free.sh` free at 01:59:18;
    backup `before-HelloLink-0.23.1.3-lua-20261206T015921`). Each SHA-256 (`d2be4f81e44057f7...`) matched that at
    `5d77141`. The `.toc` version line to install at each game's close is now 0.23.1.5's (history: 0.23.1.4's).
  - **6 Dec 2026, 09:30: HelloForever 0.23.5's `.lua` on the MacBook Pro** (main 63d1900, #613, `docs/SCHEMA.md`,
    "Auction-house depth", `retried`). `mbp-free.sh` found the machine free at 09:30:15 for 2 min. `install-hf-lua.sh`
    with `HF_ADDON=HelloForever` then copied `Core.lua` and `Snapshot.lua` at 09:30:17. Each file's SHA-256 matched
    that at `63d1900` (`Core.lua` `5d92536a200481b7...`, `Snapshot.lua` `5789d0e3ff049f24...`). Backup
    `before-HelloForever-0.23.5-lua-20261206T093017`. The `.toc` version line (0.23.5) waits for the game's close; the
    `.lua` loads at the trading session's next `/reload`. Live check: `plan/01` section 18's 0.23.5 items.
  - **6 Dec 2026, 09:11: HelloTrade 0.4.35's `.lua` on the MacBook Pro** (main 1ca0143, #609, 414 section 15.18).
    `mbp-free.sh` found the machine free at 09:11:31 for 2 min; `install-hf-lua.sh` with `HF_ADDON=HelloTrade` copied
    `HelloTrade.lua` at 09:11:32. Its SHA-256 (`4db97411311fb601...`) matched that at `1ca0143`. Backup
    `before-HelloTrade-0.4.35-lua-20261206T091132`. The `.toc` version line (0.4.35) waits for the game's close; the
    `.lua` loads at the next `/reload`. Live check `plan/06` L45. 0.4.35 keeps 0.4.34's `mail item` and 0.4.33's
    `destroy`, so `plan/06` L43 and L44 stand (L43: its log line and an addon-error check are not
    yet reported).
  - **6 Dec 2026, 04:54: HelloTrade 0.4.34's `.lua` on the MacBook Pro** (main 27306cc, #605, 414 section 6 `mail`).
    (history: 0.4.35 replaced this file at 09:11:32)
    `mbp-free.sh` found the machine free at 04:54:08 for 2 min; `install-hf-lua.sh` with `HF_ADDON=HelloTrade` copied
    `HelloTrade.lua` at 04:54:09. Its SHA-256 (`3e63aed89313a464...`) matched that at `27306cc`. Backup
    `before-HelloTrade-0.4.34-lua-20261206T045409`. The `.toc` version line to install at the game's close is now
    0.4.35's. The `.lua` loaded at the trading session's `/reload` of its 05:18 cycle (in world 05:19:53, its report). Live check
    `plan/06` L44 (one run at 08:19, still open). L43's open items moved to 0.4.35's entry.
  - **6 Dec 2026, 02:54: HelloTrade 0.4.33's `.lua` on the MacBook Pro** (main ad92237, #599, 414 section 15.20).
    (history: 0.4.34 replaced this file at 04:54:09)
    `mbp-free.sh` found the machine free at 02:54:05 for 2 min; `install-hf-lua.sh` with `HF_ADDON=HelloTrade` copied
    `HelloTrade.lua` at 02:54:07. Its SHA-256 (`b2985893fae209a1...`) matched that at `ad92237`. Backup
    `before-HelloTrade-0.4.33-lua-20261206T025407`. It ran: `plan/06` L43's `destroy` at 03:21:56 gave `ok` (the
    trading session's report); L43's open items moved to 0.4.34's entry.
  - **6 Dec 2026, 01:29: HelloTrade 0.4.32's `.lua` on the MacBook Pro** (main 2e458a2, #596, 414 section 15.20).
    (history: 0.4.33 replaced this file at 02:54:07)
    `mbp-free.sh` found the machine free at 01:29:21 for 2 min. `install-hf-lua.sh` with `HF_ADDON=HelloTrade` then
    copied `HelloTrade.lua` at 01:29:23. Its SHA-256 (`a0c5f3595609bcfa...`) matched that at `2e458a2`. The old file is in the MacBook Pro's HelloLink backups, as
    `before-HelloTrade-0.4.32-lua-20261206T012923`.
  - **6 Dec 2026, 00:54: HelloTrade 0.4.31's `.lua` on the MacBook Pro** (main c500304, #594, 414 section 14.3).
    (history: 0.4.32 replaced this file at 01:29:23 and keeps its log of each owned update, so `plan/06` L42 stands)
    `mbp-free.sh` found the machine free at 00:54:09 for 2 min. `install-hf-lua.sh` with `HF_ADDON=HelloTrade` then
    copied `HelloTrade.lua` at 00:54:12. Its SHA-256 (`34f894befb7ddfae...`) matched that at `c500304`. The old file is in the MacBook Pro's HelloLink backups, as
    `before-HelloTrade-0.4.31-lua-20261206T005412`. `plan/06` L42 stays open.
  - **6 Dec 2026, 00:43: HelloForever 0.23.4's `.lua` on the MacBook Pro** (main 394299c, #593, `docs/SCHEMA.md`,
    "Auction-house depth").
    (history: 0.23.5 replaced these files at 09:30:17)
    `mbp-free.sh` found the machine free at 00:43:54 for 2 min. `install-hf-lua.sh` then copied
    `Core.lua` and `Snapshot.lua` at 00:43:56. Each file's SHA-256 matched that at `394299c`. The old
    files are in the MacBook Pro's HelloLink backups, as `before-HelloForever-0.23.4-lua-20261206T004356`. The `.toc`
    version line to install at the game's close is now 0.23.5's. HelloForever 0.23.4 ran. The source is `HelloForeverDB.auctionVisits`, saved 08:51:37.
    The four scans that completed from 06:48 to 08:18 record `ms` and `frames`. At 08:18: 923 ms, 5 frames. The gated
    visits record neither. `plan/01` section 18's 0.23.4 item is not yet ticked.
  - **6 Dec 2026, 00:04: HelloTrade 0.4.30's `.lua` on the MacBook Pro** (main b13b895, #591, 414 sections 15.1, 15.7).
    `mbp-free.sh` found the machine free at 00:04:42 for 2 min. `install-hf-lua.sh` with `HF_ADDON=HelloTrade` then
    copied `HelloTrade.lua` at 00:04:44. Its SHA-256 (`ed6264fd2ab31021...`) matched that at `b13b895`. The old file is in the MacBook Pro's HelloLink backups, as
    `before-HelloTrade-0.4.30-lua-20261206T000444`. History: 0.4.31 replaced this file at 00:54:12; it keeps
    0.4.30's look at the update, so `plan/06` L41 stands.
  - **5 Dec 2026, 23:40: HelloForever 0.23.3's `.lua` on the MacBook Pro** (main 7cd1c84, #589, `docs/SCHEMA.md`,
    "Auction-house depth").
    `mbp-free.sh` found the machine free at 23:40:31 for 2 min. `install-hf-lua.sh` then copied
    `Commands.lua`, `Core.lua` and `Snapshot.lua` at 23:40:34. Each file's SHA-256 matched that at `7cd1c84`. The old
    files are in the MacBook Pro's HelloLink backups, as `before-HelloForever-0.23.3-lua-20261205T234034`. History: 0.23.4 replaced `Core.lua` and
    `Snapshot.lua` at 00:43:56; the 00:18 slot ran 0.23.3 (`plan/01` section 18).
  - **5 Dec 2026, 23:24: HelloTrade 0.4.29's `.lua` on the MacBook Pro** (main 7ae9d00, #587, 414 section 15.1).
    `mbp-free.sh` found the machine free at 23:24:48 for 2 min. `install-hf-lua.sh` with `HF_ADDON=HelloTrade` then
    copied `HelloTrade.lua` at 23:24:50. Its SHA-256 (`e58650a2fce14aa2...`) matched that at `7ae9d00`. The old file is in the MacBook Pro's HelloLink backups, as
    `before-HelloTrade-0.4.29-lua-20261205T232450`. History: 0.4.30 replaced this file at 00:04:44; it keeps
    0.4.29's why 36, so `plan/06` L40 stands.
  - **5 Dec 2026, 23:08: HelloForever 0.23.2's `.lua` on the MacBook Pro** (main e07769f, #585, `docs/SCHEMA.md`,
    "Auction-house depth").
    `mbp-free.sh` found the machine free at 23:08:26. `install-hf-lua.sh` then copied
    `Commands.lua`, `Core.lua` and `Snapshot.lua` at 23:08:29. Each file's SHA-256 matched that at `e07769f`. The old
    files are in the MacBook Pro's HelloLink backups, as `before-HelloForever-0.23.2-lua-20261205T230829`. History: 0.23.3 replaced these files at
    23:40:34.
  - **5 Dec 2026, 22:40: HelloTrade 0.4.28's `.lua` on the MacBook Pro** (main 088a87a, #583, 414 section 6, `mail`).
    `mail money` takes only the mails with money and no item; every mail with an item stays in the inbox.
    `mbp-free.sh` found the machine free at 22:40:05. `install-hf-lua.sh` with `HF_ADDON=HelloTrade` then copied
    `HelloTrade.lua` at 22:40:07. The SHA-256 of `HelloTrade.lua` matched that at `088a87a`. `Strip.lua` is unchanged
    since 0.4.26. The old file is in the MacBook Pro's HelloLink backups, as
    `before-HelloTrade-0.4.28-lua-20261205T224007`. The `.toc` version line (0.4.28) waits for the game's close. The
    `.lua` loads at the trading session's next `/reload`. Not yet seen running: `plan/06` L39.
  - **5 Dec 2026, 15:55: HelloTrade 0.4.27's `.lua` on the MacBook Pro** (main 109dd31, #578, 414 section 15.18). A `mail`
    with no inbox update and 0 mails shown at 5 s waits up to 15 s. An update in that time lets it go on. With none,
    and 0 mails shown at 15 s, it gives `not done` why 35 and `noanswer`. The trading session said "trade done" for its 15:48 slot (15:54:23).
    `mbp-free.sh` found the machine free at 15:55:33. `install-hf-lua.sh` with `HF_ADDON=HelloTrade` then copied
    `HelloTrade.lua` at 15:55:36. The SHA-256 of `HelloTrade.lua` matched that at `109dd31`. `Strip.lua` is unchanged
    since 0.4.26. The old file is in the MacBook Pro's HelloLink
    backups, as `before-HelloTrade-0.4.27-lua-20261205T155536`. The `.toc` version line (0.4.27) waits for the game's
    close. The `.lua` loads at the trading session's next `/reload`. Not yet seen running: `plan/06` L37.
  - **5 Dec 2026, 13:32: HelloTrade 0.4.26's `.lua` on the MacBook Pro** (main 248af7a, #575 and #576: `send`,
    `vendor` and `sell ITEM LEVEL SUFFIX`, 414 section 15.19). The trading session said "trade done" for its 13:18
    slot. `mbp-free.sh` found the machine free at 13:32:11. `install-hf-lua.sh` with `HF_ADDON=HelloTrade` then copied
    `HelloTrade.lua` and `Strip.lua` at 13:32:13. The SHA-256 hashes of both files matched those at `248af7a`. The old
    files are in the MacBook Pro's HelloLink backups, as `before-HelloTrade-0.4.26-lua-20261205T133213`. A first try
    at 13:25:03 stopped with nothing written, because #575's `.toc` also changed its Notes line. #576 put that line
    back. The `.toc` version line (0.4.26) waits for the game's close. The `.lua` loads at the trading session's next
    `/reload`. Not yet seen running: `plan/06` L34 to L36.
  - **5 Dec 2026, 12:09: HelloLink 0.23.1.2's `.lua` on both Macs** (main 3a58b3f, #572, #571: object 28's `gossip`,
    `bank` and `taxi`, each `{npc, at}`; the probe's `hunter` line asks `GetBindingKey("INTERACTTARGET")` and
    `GetCVar("SoftTargetInteract")`). `install-hf-lua.sh` with `HF_ADDON=HelloLink` copied `Probe.lua` and
    `Strip.lua`: the mini at 12:09:22 (its game closed); the MacBook Pro at 12:09:29 (`mbp-free.sh` free at
    12:09:28). On each Mac, the SHA-256 hashes of both files matched those at `3a58b3f`. The old files are kept under each Mac's
    HelloLink backups as `before-HelloLink-0.23.1.2-lua-<time>`. (History for `Strip.lua` and the `.toc` line: 0.23.1.3 and then 0.23.1.4
    replaced `Strip.lua` on both Macs on 6 Dec 2026, and 0.23.1.5 later; 0.23.1.5's `.toc` line is the one that waits; `Probe.lua` is still 0.23.1.2's.)
    Not yet seen running: `plan/01` section 17.
  - **4 Dec 2026, 20:33: the MacBook Pro's reader of main a59cf68 (supersedes that Mac's 3dae604 line below)** (#547:
    (history: superseded by 5d77141 on 6 Dec 2026 at 03:06:27)
    the capture tool's `--window` takes only the game's layer-0 windows). Before it, apart: the earlier reader
    (3dae604) read display 0 from 18:19:22 (`/state`'s `trade.why`), cause not measured; the game's window again at
    19:26:37 (the reader log); display 0 again from 19:49:39. At 19:51:09 the tool's window filter held a 2333 x 3057
    rectangle at 162,965 (macOS log); at 19:54:58 the game's window list held window 9340, layer 101, off the screen,
    with that size, larger than the game's own (layer 0, 1920 x 1080). Built with `build-reader-mbp.sh` at the
    companion's request ("Go on with the layer-0 fix"), done by 20:32:47 (`date` right after the script's end).
    "app closed (mbp)" 20:32:57 (the companion's message); `mbp-free.sh` free at 20:33:02; `install-reader.sh mbp
    a59cf68ba3b72b574898857e3fa01c1238bf1aa6 --prebuilt` at 20:33:03 (the old one kept as `reader-previous-11`); `VERSION` read back
    a59cf68ba3b72b574898857e3fa01c1238bf1aa6. At 23:03:07 (`ps`, `/state`, the window list): the reader process 49837, started 22:24:23; the new tool `strip_capture-4b1dd9bfec124bea` streams `--window Wow stream 0 0 0
    1920 18 60`; `/state` `live`, `trade.age` 0.01 s, `trade.why` null; all the game's windows at layer 0. Its open
    questions now stand under the 44212bf entry above. The mini's reader was then unchanged: its `VERSION` read 3dae604
    at 23:13:21 on 4 Dec.
  - **3 Dec 2026, 22:28: the reader of main 3dae604 (supersedes the f39ba34 reader line below)** (#516: `/state`'s
    (history: both Macs' readers superseded, the mini's by 5d77141 on 6 Dec 2026 at 02:58:42)
    `trade.hover`, the newest `hover` kept apart from the 64 messages, its `age` on the monotonic clock) on both Macs,
    by the handshake; on the MacBook Pro before HelloTrade 0.4.6 (414 section 15.5). The companion chose the written procedure (route b,
    about 22:05). Built once on the MacBook Pro with `build-reader-mbp.sh` under `mbp-run.sh`, which paused the build for
    a slot or a hold from 22:09:11 to 22:09:28 and from 22:11:32 to 22:11:47; the binary was copied back to the mini;
    never built on the mini. The MacBook Pro: "app closed (MacBook Pro)" 22:24:06; `mbp-free.sh` free at 22:24:16;
    `install-reader.sh mbp --prebuilt` at 22:24:18 (the old one kept as `reader-previous-10`); its process 92971 from
    22:24:44, from the installed folder; `/state` at 22:25:15: `condition` `live`, `age` 0.1 s. The mini: "app closed
    (mini)" 22:25:01; installed at 22:25:10 (`reader-previous-15`); its process 99008 from 22:28:04, started by the
    companion's app (pid 97893, from 22:26:33); `/state` at 22:28:18: `live`, `age` 0.03 s. The app started 91 s
    before the reader; where that time went was not found (on 6 Dec 2026 each reader started within 11 s of its install). `VERSION` read back 3dae604149043fd605f0edfca742f06ab709c84d on each.
  - **3 Dec 2026, 12:35: HelloLink 0.23.1.1's `Probe.lua`** (main 9a00819, #490, #489 step 1) on both Macs by the
    version-line rule (`install-hf-lua.sh` with `HF_ADDON=HelloLink`), each file's SHA-256 read back equal to the
    commit's; the `.toc` version lines wait for each game's close. The MacBook Pro at 12:35:05, on the trading
    session's "go 12:25"; it loads at that session's next `/reload`. The mini at 12:35:22 with its game running
    (since 11:08:01, the owner's play); it loads at the next login or `/reload` there. Old files kept in
    `before-HelloLink-0.23.1.1-lua-<time>` under each Mac's HelloLink backups. The in-game check (`plan/01`
    section 16) needs a hunter with a pet: the MacBook Pro's character has none (the trading session, 3 Dec 2026),
    so the answers come from the mini's hunter after a login, a fight and the next logout or `/reload`.
  - **3 Dec 2026 (supersedes the reader and the HelloForever lines below).** The reader of main f39ba34 (#481/#482:
    object 29, `GET /merchant`) on both Macs, by the handshake. Built once on the MacBook Pro with
    `build-reader-mbp.sh` under `mbp-run.sh` at the companion's request and after the trading session's "trade done
    02:58"; it waited in `mbp-run.sh`'s queue from 02:59 behind other lanes' jobs and ended at 04:04; never built on
    the mini. The MacBook Pro reader's condition during the build was not measured by this lane. `install-reader --prebuilt` (on the mini from a temporary worktree at f39ba34, because the script reads
    the checkout's commit): the mini at 04:05:54 ("app closed (mini)" 04:05:29; kept as `reader-previous-14`; its
    process from 04:06:30, `waiting` with the game closed), the MacBook Pro at 04:24:10 ("app closed (mbp)" 04:24:02
    after the trading session's go for the 04:24 window; kept as `reader-previous-9`; its process from 04:24:52;
    `/state` at about 04:25:37: `condition` `live`, `age` 0.06 s, 19 objects). `VERSION` read back f39ba349a685... on each.
  - Addons on the mini, its game closed (this lane's game check by the executable's path, `closed`), whole files
    from main f585fe8 and b265241, every file's SHA-256 equal to the commit's (`HISTORY.md` not installed):
    HelloForever 0.23.1 and HelloLink 0.23.1 (`.lua` 04:06:08, `.toc` 04:06:16), HelloTrade 0.3.1 as a new folder
    (04:06:16; it was not installed on the mini before), then HelloTrade 0.3.2 (04:09:33). They load at the mini's
    next login. Backups under `~/Library/Application Support/HelloLink/backups/` (`before-HelloForever-0.23.1-lua-…`,
    `before-HelloLink-0.23.1-lua-…`, `before-toc-hellotrade-20261203T040616`, `before-HelloTrade-0.3.2-lua-…`).
  - Addons on the MacBook Pro by the version-line rule (`install-hf-lua.sh`, now taking `HF_ADDON`), each with the
    trading session's go: HelloForever 0.23.1 `.lua` and HelloTrade 0.3.1 at 03:24:19 (f585fe8; "app closed (mbp)"
    03:24:04; the reader's build was not ready, so HelloLink 0.23.1 waited for it: install the reader first), then
    HelloLink 0.23.1 `.lua` and HelloTrade 0.3.2 at 04:24:15 (b265241). The trading session reported its `/reload` (its F9
    macro) at 03:24:55 and 04:24:25, each with HelloTrade's saved data rewritten in that minute; which revisions the
    client runs is not verified by this lane (HelloTrade logs no version line). Later evidence for HelloTrade only:
    at 04:53 to 04:58 its owned row showed `time left` 1 (the trading session's report, #414); that report names no
    raw band or seconds for that auction, so "from the seconds, which only 0.3.2 does" is that session's inference,
    in line with the earlier log of this client ("band nil", 03:54). The other addons' `.toc` version lines waited for the game's next close. HelloTrade's waited until 0.4.2's whole install wrote it (3 Dec 2026, 19:54:31); the one HelloTrade `.toc` that waits now is 0.4.25's.
  - HelloTrade 0.3.3 `.lua` (#493: a buy's `bad` says why) on the MacBook Pro at 16:24:23 on 3 Dec 2026 (b1e717f), by
    `install-hf-lua.sh mbp` after `mbp-free.sh` found the machine free at 16:24:21 (the trading session had agreed the
    window, 16:24 to 16:38); SHA-256 read back equal; the old file in `before-HelloTrade-0.3.3-lua-20261203T162423`. The
    trading session reported its `/reload` (its action log: 16:28). At 16:29:35 `/state` showed the trade block's
    session 88 (87 before the copy) with `trade.age` 138.8 s (a frame of about 16:27:17). Which revision the client runs is still open: only its behaviour shows it (`plan/06` L12). At 18:13 on 3 Dec 2026 the `.toc` there read 0.3.0
    (this entry first said 0.3.2, unread). Its update waited for the game's close (history: 0.4.2's whole install wrote the `.toc` at 19:54:31).
  - HelloTrade 0.4.0 `.lua` (#498: `search ITEM`, `bag ITEM`) on the MacBook Pro at 18:08:02 on 3 Dec 2026 (9818b26), by
    `install-hf-lua.sh mbp` after `mbp-free.sh` found the machine free at 18:08:01 (no go asked, `docs/handoff.md`);
    at 18:13 the installed `HelloTrade.lua` matched `9818b26:HelloTrade/HelloTrade.lua` by SHA-256 (7575c334...), and at
    18:22:29 the installed `Strip.lua` matched `9818b26:HelloTrade/Strip.lua` (2ca30b6a...); the old `HelloTrade.lua` and `Strip.lua` in
    `before-HelloTrade-0.4.0-lua-20261203T180802`. In a read that ended at 18:14:08 the trading session's action log's last entry was 18:05:44,
    and at 18:14:12 `/state` showed the trade block's session 92 with `trade.age` 523.6 s (a frame of about 18:05:28,
    before the copy). Which revision the client runs is open: only its behaviour shows it (`plan/06` L13, L14). The
    `.toc` waited for a close until 0.4.2's whole install wrote it (19:54:31).
  - HelloTrade 0.4.2 (#504: with `gear on`, `search ITEM` lists a non-commodity's auctions) on the MacBook Pro on 3 Dec
    2026 (4667ee4). First its `.lua` by `install-hf-lua.sh mbp`: `mbp-free.sh` found the machine free at 19:54:03;
    `HelloTrade.lua` copied at 19:54:06, SHA-256 equal (f9036c21...); the old one in
    `before-HelloTrade-0.4.2-lua-20261203T195406`. At 19:54:21 the game check read `closed` (`state.sh mbp`), so the
    whole folder followed by `install-hellotrade-mbp.sh` (free at 19:54:30, installed 19:54:31): `Bindings.xml`,
    `HelloTrade.lua`, `HelloTrade.toc` (0.4.2) and `Strip.lua` each equal to the commit's by SHA-256.
  - HelloTrade 0.4.3 (#508: each mail's money by its own header) on the MacBook Pro at 19:58:22 on 3 Dec 2026
    (f961f43), the whole folder by `install-hellotrade-mbp.sh` after `mbp-free.sh` found the machine free at 19:58:21,
    the game check reading `closed` (`state.sh mbp`, 19:58:15): `Bindings.xml`, `HelloTrade.lua` (0ac0092f...),
    `HelloTrade.toc` (0.4.3) and `Strip.lua` each equal to the commit's by SHA-256. The 0.3.3 and 0.4.0 entries'
    `.toc` waits had already ended at 0.4.2's whole install (19:54:31, above). Which revision the client runs is open: only its behaviour shows it (`plan/06` L16,
    L17).
  - HelloTrade 0.4.4 (#510: `buy ID QTY MAX upto`; `search ITEM` requests a known commodity's missing rows) on the MacBook Pro on
    3 Dec 2026 (f23dd14), its `.lua` by `install-hf-lua.sh mbp`: `mbp-free.sh` waited from 20:18:19 and found the
    machine free at 20:24:20; `HelloTrade.lua` copied at 20:24:23, SHA-256 equal (bdc4cf94...); the old one in
    `before-HelloTrade-0.4.4-lua-20261203T202423`. The game ran (started 20:15:53, `state.sh mbp` at 20:24:36), so the
    `.toc` (0.4.4) was to wait for a close; later copies replace that wait (the one `.toc` that waits is 0.4.25's, below). Which revision the client
    runs is open: only its behaviour shows it (`plan/06` L18).
  - HelloTrade 0.4.5 (#513: `mail` runs when the client refuses the Accept button's hook) on the MacBook Pro on 3 Dec 2026
    (3abd371), its `.lua` by `install-hf-lua.sh mbp`: `mbp-free.sh` waited from 20:46:51 and found the machine free at
    20:54:07; `HelloTrade.lua` copied at 20:54:09, SHA-256 equal (351b4a18...); the old one in
    `before-HelloTrade-0.4.5-lua-20261203T205409`. The game ran (started 20:15:53, `state.sh mbp` at 20:54:13), so the
    `.toc` (0.4.5) was to wait for a close; later copies replace that wait (the one `.toc` that waits is 0.4.25's, below). Which revision the client runs is open: only its behaviour shows it (`plan/06` L19).
  - HelloTrade 0.4.6 (#516: `hover`, what the mouse is over, 414 section 15.3) on the MacBook Pro on 3 Dec 2026
    (3dae604), its `.lua` by `install-hf-lua.sh mbp`, after that Mac's reader: `mbp-free.sh` free at 22:24:26;
    `HelloTrade.lua` and `Strip.lua` copied at 22:24:28, SHA-256 equal (7ade083d..., ffb14f23...); the old ones in
    `before-HelloTrade-0.4.6-lua-20261203T222428`. The game ran (started 20:15:53). This copy is history: 0.4.7's
    copy (below) replaced its files. L15 (`plan/06`) is still open. The HelloTrade copies above (0.3.1 to 0.4.5) are
    history too: each later copy replaced their files.
  - HelloTrade 0.4.7 (#519: `price ITEM`, a commodity's lowest price from fresh rows, 414 section 15.7) on the
    MacBook Pro on 4 Dec 2026 (681e74b), its `.lua` by `install-hf-lua.sh mbp`: `mbp-free.sh` free at 01:24:27.
    `HelloTrade.lua` and `Strip.lua` copied at 01:24:28, SHA-256 equal (8d6edf78..., 670700f1...). The old ones are in
    `before-HelloTrade-0.4.7-lua-20261204T012428`. No reader change: the reader shows kind 15 raw. This copy is
    history: 0.4.9's copy (below) replaced its files. L20 (`plan/06`) is still open.
  - HelloTrade 0.4.9 (#522: `strip scan on`, the scan's chunks with trader mode off, 414-strip section 8, "The scan
    with mode off") on the MacBook Pro on 4 Dec 2026 (3a2f0b1), its `.lua` by `install-hf-lua.sh mbp`: `mbp-free.sh`
    free at 02:09:47 for 2 min. `HelloTrade.lua` and `Strip.lua` copied at 02:09:49, SHA-256 equal (1324ee83..., 76bbd751...).
    The old ones are in `before-HelloTrade-0.4.9-lua-20261204T020949`. No reader change: the reader takes a scan chunk
    in any frame. The setting is off by default: it acts only after `/ht strip scan on` (the trading session's, after
    its `/reload`). 0.4.9 ran there: `strip scan on` answered `ok` at 02:23. This copy is history: 0.4.10's copy
    (below) replaced its files. L22 (`plan/06`) is still open. 0.4.8 was never released (#521, closed).
  - HelloTrade 0.4.10 (#526: `bags`, each bag slot 1 to 5 with its bag's item id and slots, kind 16, 414 section
    15.8) on the MacBook Pro on 4 Dec 2026 (fcbd9c9), its `.lua` by `install-hf-lua.sh mbp`: `mbp-free.sh` free at
    12:40:57 for 2 min. `HelloTrade.lua` and `Strip.lua` copied at 12:40:59, SHA-256 equal (ee6b7577..., dcd6f7b9...).
    The old ones are in `before-HelloTrade-0.4.10-lua-20261204T124059`. No reader change: the reader shows kind 16
    raw. Its `HelloTrade.lua` is history: 0.4.11's copy (below) replaced it; its `Strip.lua` stayed through 0.4.11
    (which left it unchanged) until 0.4.12's copy (below) replaced it. Whether 0.4.10 ever loaded is not known. L23 (`plan/06`) is still open.
  - HelloTrade 0.4.11 (#528: the search probe log, 414 section 15.1) on the MacBook Pro on 4 Dec 2026 (146d1b3), its
    `.lua` by `install-hf-lua.sh mbp`: `mbp-free.sh` free at 13:12:26 for 2 min. `HelloTrade.lua` copied at 13:12:27,
    SHA-256 equal (f3c3075d...); `Strip.lua` was already equal (0.4.10's). The old one is in
    `before-HelloTrade-0.4.11-lua-20261204T131227`. Log lines only, no reader change. This copy is history: 0.4.12's copy
    (below) replaced its `HelloTrade.lua`, and its `.toc` (0.4.11) was never written; the `.toc` that waits is
    0.4.25's (below). A `probe query` line in the log (L24, `plan/06`) shows that the search probe log ran; 0.4.12 keeps it, so
    it does not name the revision.
  - HelloTrade 0.4.12 (#530: `empty SLOT` and `bag ITEM SLOT`, kind 17, 414 sections 15.2 and 15.9) on the MacBook
    Pro on 4 Dec 2026 (b444fdf), its `.lua` by `install-hf-lua.sh mbp`: `mbp-free.sh` free at 14:29:20 for 2 min.
    `HelloTrade.lua` and `Strip.lua` copied at 14:29:24, SHA-256 equal (a266aea7..., d56bb751...). The old ones are in
    `before-HelloTrade-0.4.12-lua-20261204T142924`. No reader change: the reader shows kind 17 raw. This copy is
    history: 0.4.13's copy (below) replaced its `HelloTrade.lua` and 0.4.14's its `Strip.lua`; its `.toc` (0.4.12) was
    never written. L25 (`plan/06`) is open.
  - HelloTrade 0.4.13 (#534: `post` of a piece that is not a commodity, 414 section 15.10) on the MacBook Pro on 4 Dec
    2026 (2549910), its `.lua` by `install-hf-lua.sh mbp`: `mbp-free.sh` free at 14:43:55 for 2 min. `HelloTrade.lua`
    copied at 14:43:56, SHA-256 equal (c3702d04...); `Strip.lua` was already equal (0.4.12's). The old one is in
    `before-HelloTrade-0.4.13-lua-20261204T144356`. No reader change. This copy is history: 0.4.14's copy (below)
    replaced its `HelloTrade.lua`; its `.toc` (0.4.13) was never written. L26 (`plan/06`) is open.
  - HelloTrade 0.4.14 (#536: `keys ITEM`, kind 18, 414 section 15.11) on the MacBook Pro on 4 Dec 2026 (9d7b9f9), its
    `.lua` by `install-hf-lua.sh mbp`: `mbp-free.sh` free at 14:58:46 for 2 min. `HelloTrade.lua` and `Strip.lua`
    copied at 14:58:48, SHA-256 equal (dbad4f09..., 8f70374c...). The old ones are in
    `before-HelloTrade-0.4.14-lua-20261204T145847`. No reader change: the reader shows kind 18 raw. This copy is history:
    0.4.17's copy (below) replaced both files; its `.toc` (0.4.14) was never written. L27 (`plan/06`) is open.
  - HelloTrade 0.4.17 (#537 0.4.15: `mail` stops when a mail's items do not fit the general bags' free slots, `mail item ITEM`, `mail first N`;
    #538 0.4.16: the `probe query` line, `L1 query` with gear on, before each bare search or price query sent; #539 0.4.17: `ownkeys ITEM`, kind 19, 414
    section 15.12, and `cached ITEM`, 15.13) on the MacBook Pro on 4 Dec 2026 (21aa985), its `.lua` by
    `install-hf-lua.sh mbp`: `mbp-free.sh` free at 15:24:55 for 2 min. `HelloTrade.lua` and `Strip.lua` copied at
    15:24:57, SHA-256 equal (25f0253a..., 27e9e12b...). The old ones are in
    `before-HelloTrade-0.4.17-lua-20261204T152457`. No reader change: the reader shows kind 19 raw. This copy is history:
    0.4.18's copy (below) replaced its `HelloTrade.lua`, and 0.4.18's version line replaced its pending
    `.toc` version line. L24, L27, L28 and L29
    (`plan/06`) are open.
  - HelloTrade 0.4.18 (#542: a `bag` or `empty` that ends `failed` after its calls ran sends a `not done` first, 414 section 15.14) on the
    MacBook Pro on 4 Dec 2026 (9244778), its `.lua` by `install-hf-lua.sh mbp`: `mbp-free.sh` waited from 15:47:52 and
    found the machine free at 16:24:03 for 2 min. `HelloTrade.lua` copied at 16:24:05, SHA-256 equal (05f1afaf...);
    `Strip.lua` was already equal (0.4.17's). The old one is in `before-HelloTrade-0.4.18-lua-20261204T162405`. No
    reader change: kind 11 is known. This copy is history: 0.4.19's copy (below) replaced its `HelloTrade.lua`, and
    0.4.19's version line replaced its pending `.toc` version line. On it the reagent bag's `bag 254079 5` (seq 912)
    gave `not done` why 24, error 0.
  - HelloTrade 0.4.19 (#544: `bag ITEM [SLOT] bind`, a bag that binds when equipped; without `bind`, why 26; 414
    section 15.15) on the MacBook Pro on 4 Dec 2026 (186910d), its `.lua` by `install-hf-lua.sh mbp`: `mbp-free.sh`
    waited from 17:22:05 and found the machine free at 17:24:06 for 2 min. `HelloTrade.lua` copied at 17:24:07,
    SHA-256 equal (525462a8...); `Strip.lua` was already equal (0.4.17's). The old one is in
    `before-HelloTrade-0.4.19-lua-20261204T172407`. No reader change: kind 11 is known. This copy is history: 0.4.20's
    copy (below) replaced its `HelloTrade.lua`, and 0.4.20's pending version line superseded its pending `.toc` version line; 0.4.25's now waits for the next close. A
    `not done` with why 26 showed that 0.4.19 ran. L25's reagent bag passed at 19:31 (seq 941 why 26, seq 948 `ok`, seq 949
    `bags`: slot 5 holds it, 14 slots); the rest of L25 (`plan/06`) is open.
  - HelloTrade 0.4.20 (#550: an `invoice` message, kind 20, for each auction-house mail `mail` takes for which the client
    gives an invoice; 414 section 15.16) on the MacBook Pro on 5 Dec 2026 (fcc677b), its `.lua` by `install-hf-lua.sh mbp`: `mbp-free.sh` free at
    03:37:59 for 2 min. `HelloTrade.lua` and `Strip.lua` copied at 03:38:01, SHA-256 equal (8aeb453b..., 63f4622c...).
    The old ones are in `before-HelloTrade-0.4.20-lua-20261205T033801`. No reader change: the reader passes kind 20
    raw. The `.toc` (0.4.20) was to wait for a close; the installed `.toc` still read 0.4.3 when read back after the copy.
    0.4.21's pending version line superseded it (now 0.4.25's), and 0.4.21's copy (below) replaced its `HelloTrade.lua`;
    its `Strip.lua` is still the one installed. 0.4.20 ran: the first `invoice` message (seq 1045, 03:52) gave item id 0 for a purchase.
  - HelloTrade 0.4.21 (#553: an `invoice` message's item id from the header's link, else the mail's first attachment
    (`GetInboxItem`), else the name; 414 section 15.16) on the MacBook Pro on 5 Dec 2026 (8ca6996), its `.lua` by
    `install-hf-lua.sh mbp`: `mbp-free.sh` free at 04:08:58 for 2 min. `HelloTrade.lua` copied at 04:09:00, SHA-256
    equal (cf843ab2...); `Strip.lua` was already equal (0.4.20's). The old one is in
    `before-HelloTrade-0.4.21-lua-20261205T040900`. No reader change. The `.toc` (0.4.21) was to wait for a close;
    0.4.22's pending version line superseded it (0.4.25's now waits for the next close), and 0.4.22's copy (below)
    replaced its `HelloTrade.lua`: this copy is history. 0.4.21 was not seen running in the game before it. L30 (`plan/06`) is open: the fix holds when a purchase whose header link and name give no item id (as seq
    1045) gives an invoice item id equal to its non-zero `mail taken` item id.
  - HelloTrade 0.4.22 (#557: `mail` reads a mail's attachments before its take, and its two normal ends wait until the
    bags show them or the item deadline; 414 section 15.17) on the MacBook Pro on 5 Dec 2026 (fe013b6), its `.lua` by
    `install-hf-lua.sh mbp`: `mbp-free.sh` free at 05:44:46 for 2 min. `HelloTrade.lua` copied at 05:44:48, SHA-256
    equal (b0d48185...); `Strip.lua` was already equal (0.4.20's). The old one is in
    `before-HelloTrade-0.4.22-lua-20261205T054448`. No reader change. The `.toc` (0.4.22) was to wait for a close;
    0.4.23's pending version line superseded it, and 0.4.23's copy (below) replaced its `HelloTrade.lua`: this copy is
    history. `mail` seq 1073, one item mail, sent at 05:51:47 (the trading session's report), `ok` 1.8 s later;
    `/state`'s messages: 208 result `pending`; 209 invoice (type 1, item 7974, count 28, bid 1876, buyout 28, deposit 0,
    cut 0, a 15-byte name); 211 `mail taken` 7974 x28, sender kind 1; 212 result `ok`; 210 not in `/state`'s list. HelloTrade's
    log, saved at the 06:18 reload: "mail 1073: takes mail 1 (money 0, sender kind 1)" at 05:51:47, "mail 1073: waits for
    item 7974 x28 in the bags" at 05:51:48 (a line only 0.4.22 and later write: 0.4.22 ran), "1073 ok" at 05:51:49, no
    "not seen in the bags" line. L31 (`plan/06`) passed. Message 210 is not known: the saved log keeps no messages,
    and the cause of the gap in `/state`'s list is not measured.
  - HelloTrade 0.4.23 (#559: `mail` counts the inbox at its first tick after a `MAIL_INBOX_UPDATE` since the mailbox
    opened, or at the fall-back; 414 section 15.18) on the MacBook Pro on 5 Dec 2026 (26db5ad), its `.lua` by
    `install-hf-lua.sh mbp`: `mbp-free.sh` waited from 05:52:31 and found the machine free at 05:54:02 for 2 min.
    `HelloTrade.lua` copied at 05:54:04, SHA-256 equal (73fc2f4f...); `Strip.lua` was already equal (0.4.20's). The old
    one is in `before-HelloTrade-0.4.23-lua-20261205T055404`. No reader change. The `.toc` (0.4.23) was to wait for a close;
    0.4.24's pending version line superseded it, and 0.4.24's copy (below) replaced its `HelloTrade.lua`: this copy is
    history. 0.4.23 was not seen running in the game: it is the first version to write "no inbox update since the mailbox
    opened" (0.4.24 writes it too), and searches of the whole saved log, saved at 06:18 and 06:49, before 0.4.24's
    copy, found none. A run after its copy, `mail` seq 1084 (06:21:39), is recorded under L32 (`plan/06`), whether it waited not known; L31 passed under 0.4.22 (above).
  - HelloTrade 0.4.24 (#563: `mail` logs its wait for a mailbox update and its count with the time from the command;
    414 section 15.18) on the MacBook Pro on 5 Dec 2026 (39dfbfd), its `.lua` by `install-hf-lua.sh mbp`: `mbp-free.sh`
    found the machine free at 07:09:28 for 2 min. `HelloTrade.lua` copied at 07:09:30, SHA-256 equal (2861e9c4...);
    `Strip.lua` was already equal (0.4.20's). The old one is in `before-HelloTrade-0.4.24-lua-20261205T070930`. No
    reader change. The `.toc` (0.4.24) was to wait for a close; 0.4.25's pending version line superseded it, and 0.4.25's copy (below)
    replaced its `HelloTrade.lua`: this copy is history. 0.4.24 was not seen running in the game. L32 is not run by hand (the trading session's decision): its batch sends `mail` about 3.9 s after its right click on the mailbox, every run (02:23's run too, 3.86 s); when the update comes is not measured. A run whose log shows "waits for an inbox update (the inbox shows 0)" is an L32 run, and the rest of L32's rule decides whether it passed (`plan/06`); 0.4.25 keeps these lines.
  - Historical (replaced by 0.4.26 at 13:32 on 5 Dec 2026, above): HelloTrade 0.4.25 (#567: a gear-form `search ITEM LEVEL SUFFIX` of a commodity is `refused`, `not done` verb 5,
    why 27; 414 section 15.1) on the MacBook Pro on 5 Dec 2026 (a61d9e4), its `.lua` by `install-hf-lua.sh mbp`:
    `mbp-free.sh` found the machine free at 09:45:26 for 2 min. `HelloTrade.lua` copied at 09:45:28, SHA-256 equal
    (03cabafb...); `Strip.lua` was already equal (0.4.20's). The old one is in
    `before-HelloTrade-0.4.25-lua-20261205T094528`. No reader change. The `.toc` (0.4.25) waited for a close; 0.4.26's version line replaces it.
    0.4.26 includes its code. L33 stays open (`plan/06`), at the trading session's next gear-form search of a commodity.
  - The reader of main 624f76d (#475: `/state`'s `trade.why` on a display's stream; the looks at the game's window
    after 10, 20 and 40 s, then every 60 s) on both Macs, by the handshake with the companion's app session (on the MacBook Pro
    after the trading session's go, as the companion's "app closed (mbp)" message said). Built once on the MacBook Pro
    under `mbp-run.sh` (`build-reader-mbp.sh`: a clone of the commit, Rust 1.98.1, `taskpolicy -b`, 6 jobs; it waited in
    `mbp-run.sh`'s queue first), never on the mini. A departure from `docs/handoff.md` ("Live build"): this lane
    started the build without a request from the companion this time, and did not check whether the MacBook Pro's
    reader ran during it or what that reader showed. Installed with `install-reader --prebuilt`:
    the mini on 2 Dec 2026 at 23:56:01 (the companion's "app closed (mini)" at 23:56; the earlier install kept as
    `reader-previous-13`), the MacBook Pro on 3 Dec 2026 at 00:01:19 ("app closed (mbp)" at 00:01:13; kept as
    `reader-previous-8`); both times by the mini's clock, after which `VERSION` read back 624f76dc15aa... on each. Running:
    each reader process started from the installed folder after its install, the mini at 23:56:20 and the MacBook Pro
    at 00:01:28 (`ps`, each Mac's clock), and the MacBook Pro's `VERSION` read 624f76dc15aa... again then. The mini's
    `/state` had `trade` `null` at about 23:58 (this lane's read); its `AddOns` folder has no HelloTrade (this lane's
    listing); what the running client had loaded was not read. The MacBook Pro's `/state` at 00:02:15 (its clock) was `live` with `trade`
    `null`, on the stream `--window Wow stream 0 0 0 4112 18 60` (`ps`); a display stream's `trade.why` has not been
    seen live yet.
  - HelloForever 0.23.0's `Core.lua` and `Snapshot.lua` (#479, main 68e297a: each merchant's whole list) on both
    Macs by the version-line rule of `docs/code-standards.md` ("This machine"; 0.23.0 changes
    those two files and the `.toc`'s version line only), with `install-hf-lua.sh` (helloforever-ops), with both games running (this lane's game check by the executable's path just before:
    the mini's pid 57251 since 21:17:44, the MacBook Pro's pid 44024 since 19:42:35): each file
    written beside its installed copy and renamed, the old files backed up first, SHA-256 read back equal to the
    commit's (`Core.lua` ccc83180af1589a5..., `Snapshot.lua` 705f5f4eff37f26a...). The MacBook Pro at 23:49:08 by its
    own clock (from 0.22.0; backup `before-hf-0.23.0-lua-20261202T234908/`); the mini at 23:49:29 by its clock (from
    0.21.0, so 0.21.1, 0.21.2 and 0.22.0 came there too; backup `before-hf-0.23.0-lua-20261202T234929/`), at the
    companion's word that the mini's game is the owner's own play and "The mini keeps 0.21.0" was no hold. Both
    backups under `~/Library/Application Support/HelloLink/backups/`. They load at each game's next `/reload`. At
    each Mac's next close the folder is replaced as Deploy says, which brings the `.toc`'s version line (0.22.0 on the
    MacBook Pro, 0.21.0 on the mini, until then). A departure from `docs/handoff.md` ("Game or AddOns changes") on the
    MacBook Pro: the copy was begun without the trading session's "go"; this lane told that session afterwards (a
    message at about 00:07 on 3 Dec 2026, mini clock). Whether a `/reload` there loaded the new files during its cycles is not
    known to this lane.
  - HelloTrade 0.3.0 (#462: post, owned and unpost; format 2 frames) on the MacBook Pro on 2 Dec 2026 at 17:40:44, by
    this lane, with the game closed (the trading session's report: closed at 17:37:53 at the owner's word; the copy's command
    ran `pgrep '^World of Warcra'` first and would have stopped on a game found; its status was not printed) and the trading session's request. Merged as 0c2fcc5 after this lane's
    code-owner check (a PR comment: GitHub refuses an approving review from the PR's own account). The same four files
    as 0.2.3 (none added or removed), each written beside its copy and renamed (a departure from Deploy, which replaces the folder for a changed `.toc`; the hashes below show the same content); the first 16 hex digits of each SHA-256 equal 0c2fcc5's:
    `Bindings.xml` e21570cfaaf00e36..., `HelloTrade.lua` ff821f1e863485ae..., `HelloTrade.toc` fc80393258b254ce...,
    `Strip.lua` d176db62d34ef5ab.... Backup: `~/Library/Application Support/HelloLink/backups/before-ht-0.3.0-20261202T174044/`
    (the 0.2.3 folder and the account's `HelloTrade.lua`). The game was started again at 17:51:40 (the trading
    session's report). The reader streamed the game's window again from 17:52:39 (the capture's start, `ps`); before
    that it read the row from display 0, where it reads no trade area (#475). `/state` read at 17:52:50 had `.trade.at`
    17:52:50, and at 17:52:57 format 2 (seq 458, last seq 83 `ok`, per line 960, lines 5, side 2).
  - HelloForever 0.22.0's `.toc` (a702349bdcaf7e22...) and HelloTrade 0.2.3's `.toc` (be5262f1b29e44cf...) on the
    MacBook Pro at 17:38:35 on 2 Dec 2026, by this lane, with the game closed (the trading session's report; `pgrep '^World of Warcra'` exit 1 at
    17:38:21, and the copy's command ran it again, its status not printed), each written beside its copy and renamed: a departure from Deploy,
    which replaces the folder for a changed `.toc`. Before the copy every other
    installed file of both folders already equalled main by the first 16 hex digits of SHA-256 (`HISTORY.md` is not installed), so the folders
    then equalled main 9584739 whole, as Deploy's folder replacement asks; no package was built (no build on the
    mini). Backup: `~/Library/Application Support/HelloLink/backups/before-hf-0.22.0-toc-20261202T173835/` (both old
    `.toc` files and the three accounts' `HelloForever.lua`). The first calendar blocks had been written by the
    0.22.0 `.lua` before (the newest at 17:28:46 UTC); #466's live acceptance criteria were checked on the newest saved block (#466, comment of 17:39).
  - HelloForever 0.22.0 (#467, the realm's calendar) on the MacBook Pro on 2 Dec 2026, by this lane, with the game
    running (pid 7577 since 04:15:26; read by `state.sh` at 16:24:35, not before the copy): its `Core.lua` and
    `Snapshot.lua` only, at 16:20:27 to 16:20:28 (the backup folder's name and `date` after the copy, both this lane's
    command output), as Deploy's version-line rule allows (0.21.2 to 0.22.0
    changes those two `.lua` files and the `.toc` version line; `HISTORY.md` is not loaded). The installed 0.21.2 files
    were checked first by SHA-256 (`Core.lua` 685dc501..., `Snapshot.lua` 7c7ef9a1..., `.toc` 2e4c0b3c...) and kept in
    `~/Library/Application Support/HelloLink/backups/before-hf-0.22.0-lua-20261202T162027/`. The copies, from main
    df48c28, read back equal: `Core.lua` b4671257583a9391..., `Snapshot.lua` b1925ff43e1778e1.... They load at the
    next `/reload` or login. A departure from Deploy: each file was copied over its installed copy with `cp`, not
    written beside it and renamed; a `/reload` during the copy could have read a part-written file (none is known; the
    hashes read back equal). `docs/plans/466.md` planned the install at a close of the game; the two `.lua` files went
    first by the version-line rule. The `.toc` went in at the close, 17:38:35 (the entry above).
  - The reader of main 1a4bcec (#463: format 2 frames and the owned list) on both Macs on 2 Dec 2026, by the handshake
    with the companion's app session. Built once on the MacBook Pro (15:54:07 to 16:01:59 by this lane's `date`
    around the build; a clone of the commit, Rust 1.98.1, `taskpolicy -b`, 6 jobs, under the companion's `mbp-run.sh`),
    never on the mini (the owner, 2 Dec 2026, relayed by the companion). That build ran while the MacBook Pro's reader
    ran: a departure from the owner decision of 19 Nov 2026 and `tools/diagnostics/README.md`, at the companion's
    request. Seen during the build (the build's share in it is not known), by `hellolink health` over the record `2026-12-02-1554.jsonl` from 15:55:00 to 16:01:59: 9.6
    new frames a second, the largest gap 0.52 s, 12 frames missed, no failed read. The mini: app closed at 16:02:19 (the companion's report), no reader running (`pgrep` exit 1), the main checkout clean at
    1a4bcec; `install-reader --checkout` with it exited 0 at 16:04:11; `VERSION` read back 1a4bcec24666...; the earlier
    6c3a109 kept as `reader-previous-12`; the app reopened at 16:04 (the companion's report; its reader process started at 16:04:25, `ps`). The MacBook Pro: app
    closed at 16:04:36 (the companion's report); the trading session's "go" for this install is not in this lane's
    record (unverified); no reader running, by `install-reader`'s own check (`pgrep` exit 1, else it stops);
    `install-reader` from the clone exited 0 at 16:04:42; `VERSION` the same; `reader-previous-7`; the clone deleted; its reader process started at 16:04:50 (`ps`). Both
    `/state` `live` at 16:24:35. An earlier mini close (15:48:32, the companion's report) was lost: the build ran after
    it, and the app was reopened at 15:59 (the companion's report; the reader's start by `ps`).
  - HelloTrade 0.2.3 (#457: the `gear on|off` test switch and its auction-channel trace, for check L1 of
    `plan/06-hellotrade.md`) on the MacBook Pro on 2 Dec 2026, by the trading session: `HelloTrade.lua` of main 0a8b5c9
    at 09:54:16 (the file's time, read by this lane), SHA-256 9a3ed99e131472ce..., equal to main's; it loaded at the
    10:18 slot's reload (the trading session's report). The .toc of 0.2.3 went in at the close, 17:38:35 (above); 0.3.0 replaced it at 17:40:44. Used for L1 at 10:55 and 11:24 and through L4 (10:55 to 11:25), #414.
  - HelloTrade 0.2.1 and 0.2.2 (#447, #451: the frame rate logged while mode is on, for section 9 of
    `docs/specs/414-strip.md`) on the MacBook Pro on 2 Dec 2026, by the trading session, with the game running at the
    glue screen (the realm down since 01:59). `HelloTrade.lua` of 0.2.1 at 02:10:47, then of 0.2.2 (main ecf100c) at
    02:23:40; `HelloTrade.toc` of 0.2.1 at 02:10:47, its version line the only change. Checked by this lane, by
    SHA-256 against main: at 02:13, `HelloTrade.lua` d6d3a69385f65d59... and `HelloTrade.toc` ee38c577dccb7cb4... (both
    0.2.1, 144f1cd); after 02:23:40, `HelloTrade.lua` 254ee148c543c2e6... (0.2.2, ecf100c) with the .toc still 0.2.1's;
    `Strip.lua` b3fa36d0... and `Bindings.xml` e21570cf..., unchanged. The .toc of 0.2.2 (5019e8fac886fd38...) was to go in at
    the next close (superseded: 0.2.3's and then 0.3.0's went in on 2 Dec 2026, above). A departure from that rule: the 0.2.1 .toc was copied
    while the game ran; its effect is not checked. 0.2.2's .lua was in use by 03:23 (its frame-rate log, #414);
    the login time, 02:28:20, is the trading session's report. Then `HelloTrade.lua` of main 77c3f4c
    (#454, a comment only) at 03:40:17 (the file's time, read by this lane), SHA-256 e36a911ef722f75d...; it loads at the next reload.
  - Task 2 of #414 (the trade strip, both sides) on 1 Dec 2026, by the handshake with the companion's app session: the
    mini at once (its game closed), the MacBook Pro in the trading session's game-closed window (21:22 to 21:44, after
    its 21:18 slot's proof). No one else played.
    - The reader of main 6c3a109 (#437, #438: the trade block) on the mini. The app session closed its app at 21:16:52.
      This lane checked that no reader ran (`pgrep` exit 1), built in the main checkout at background priority
      (`taskpolicy -b nice -n 10`, `RUSTUP_TOOLCHAIN=1.98.1`; the mini's game was closed), and `install-reader` exited 0
      at 21:18:23. The installed `VERSION` was the whole sha of 6c3a109; the earlier a0103b6 is kept as
      `reader-previous-11`. The app started again at 21:18:28; `/state` said `waiting` (no game there).
    - HelloTrade 0.2.0 (#431) on the MacBook Pro at 21:22:08. The trading session closed the game at 21:22:01; this
      lane checked it closed (`pgrep '^World of Warcra'`, each candidate's executable by `lsof`) in the same call. The
      folder from `git archive 6c3a109 HelloTrade`, unpacked beside the AddOns and moved in whole; 0.1.0 moved to
      `Interface/HelloTrade-0.1.0-before-0.2.0` (outside AddOns). SHA-256 equal to main's: `Bindings.xml` e21570cf...,
      `HelloTrade.lua` 91669528..., `HelloTrade.toc` 9634d7af..., `Strip.lua` b3fa36d0.... No other folder touched.
    - The reader of main 6c3a109 on the MacBook Pro. The app session closed its app at 21:22:13. This lane ran the
      procedure of `tools/diagnostics/README.md` ("The suite or an install build on the MacBook Pro") with the install
      build: `pgrep` exited 1 in step 1 and inside the build call; `install-reader` exited 0; `VERSION` read back at
      21:22:36 was the whole sha of 6c3a109; the earlier a0103b6 is kept as `reader-previous-6`. The app started again
      at 21:22:44. The game came back at 21:22:49; the reader's search found the row at 21:23:38.98 and streamed the
      band `--window Wow stream 0 0 0 1920 18 60` (`ps` gives its capture's start as 21:23:48; the record's first frame of it says
      21:23:47.08, on the record's clock; the place file now says 18 lines); `/state` live at
      21:23:49. Section 9's measurements, with trader mode on from about 21:23:58 to 21:40:04: #414.
  - HelloForever 0.21.2 (#433, diagnostics of the depth request) on the MacBook Pro, on 1 Dec 2026 at 20:01:08, in the
    trading session's game-closed window (checked closed by the executable path at 20:01:07). Both accounts'
    `HelloForever.lua` and the old 0.21.1 folder were backed up first in `~/Library/Application Support/HelloLink/backups/`
    (`before-hf-0.21.2-20261201T200107/`), as earlier MacBook Pro installs: a departure from Deploy's
    `dist/sv-backup-before-<version>/`, a folder of a checkout that machine does not keep.
    The folder is the release zip of main e4d11e6 (`hellolink package --no-tests`, as Deploy says), unpacked: `diff -r`
    equal; SHA-256 `HelloForever.toc` 2e4c0b3cbe0abf9a..., `Snapshot.lua` 7c7ef9a199018586..., `Core.lua`
    685dc501229ded2d... The mini keeps 0.21.0.
  - HelloStripProbe (a temporary measuring addon, #428, task S of #414; `docs/plans/414-S.md`), main 9237b0d. The MacBook
    Pro: installed on 1 Dec 2026 at 17:52:04 in the trading session's window (the game closed at 17:51:43, checked by the
    executable path first), `diff -r` equal to main; removed at 19:24:45 in the trading session's next game-closed
    window (the game checked closed the same way first). The mini: installed at 19:00:22 (game closed since 18:43, checked the same way) and
    removed at 19:14:18 after the game was quit. Its saved data (`HelloStripProbe.lua`) stays in each account's
    SavedVariables; it holds the measurements only.
  - #406 (ring kind 8, an action; the pull line's `acts`, `errs` and `lost`) on both Macs on 1 Dec 2026. The order is
    that of `docs/specs/406.md` section 7: the readers first, then HelloLink. Play: the owner was asleep and had asked
    for full autonomy; no one played on either Mac.
    - The reader of main a0103b6 (#422) on the mini, by the handshake. The companion's app session closed its app at
      15:31:47. This lane checked that no reader ran (`pgrep` exit 1). It built the reader in the main checkout with
      `RUSTUP_TOOLCHAIN=1.98.1`. `install-reader` exited 0 at 15:32:14. The installed `VERSION` was the whole sha of
      a0103b6. The earlier 8b69962 is kept as `reader-previous-10`. The app session started its app again at 15:32:22;
      `/state` said `waiting` (no game there).
    - The reader of main a0103b6 on the MacBook Pro, by the handshake. The trading session had proposed 15:52 to 16:12
      for it, after its 15:48 slot. It stopped its cycle at 15:50:58 and sent "go" then, after the slot's proof. The app
      session closed its app at 15:51:14 and said so. The install began on those two messages, before the 15:52 of
      the proposal. This lane ran the procedure of `tools/diagnostics/README.md` ("The suite or an install build on the
      MacBook Pro") with the install build. `pgrep` exited 1 in step 1 and again inside the build call.
      `install-reader` exited 0 at 15:51:42, and the installed `VERSION` was the whole sha of a0103b6. The earlier one
      is kept as `reader-previous-5`. The app session started its app again at 15:51:56. This lane read `/state` at
      15:52:34: the reader read the game. One departure: the procedure's shared build folder did not exist, so the
      build call made it first.
    - HelloLink 0.21.0.3 and 200 slots (`hellolink install`) on the MacBook Pro at 16:23:18, in the window the trading
      session set (16:22 to 16:42, after its 16:18 slot). The trading session closed the game at 16:22:03. This lane
      checked it closed (`pgrep '^World of Warcra'`, then each candidate's executable by `lsof`). It backed up
      HelloLink's saved data and old folder in `~/Library/Application Support/HelloLink/backups/` first. The source was
      a clone of main aa04c2d at the path the installed reader was built from. The trading session's game was in
      world again at 16:28:49: 0.21.0.3 runs there from then.
    - HelloLink 0.21.0.3 and 200 slots on the mini at 16:25:38, from the main checkout (aa04c2d). The mini runs no
      auction cycle; this lane told the companion's app session first. The game was closed (the same check), and the
      saved data and the old folder were backed up first. It takes effect at the mini's next game start.
    - On both Macs `diff -r` gave no difference from main. SHA-256: `Strip.lua` 63cf7f97adeb1b59...,
      `Probe.lua` 06777c7a5f21cf96..., `HelloLink.toc` e35ac6c1c9dc1c66...
  - HelloForever 0.21.1 (#425, each auction-house visit's steps) on the MacBook Pro only, at 16:23:18 in the same
    window. The old folder and both accounts' `HelloForever.lua` were backed up first. A departure from Deploy
    (`docs/code-standards.md`): the folder is main's `HelloForever/` copied whole, not the unpacked `hellolink package`
    zip. It holds `HISTORY.md` as well, which the game does not load; the `.toc` and the `.lua` files are the
    release's. `diff -r` gave no difference from main. SHA-256: `Snapshot.lua` d9f6d1bd52a97228...,
    `HelloForever.toc` 805a8aeebe435078... The next HelloForever install there uses the package. The mini keeps 0.21.0.
    The first slot with it (16:48) saved its scan; its steps are on #424.
  - HelloTrade 0.1.0 (#421, main 079b165) on the MacBook Pro, on 1 Dec 2026 at 10:22:19, in the trading session's
    window: the game closed by that session at 10:22:09 and checked closed first (`pgrep '^World of Warcra'`, each
    candidate's executable path by `lsof`); the folder from `git archive 079b165 HelloTrade`, unpacked beside the AddOns
    and moved in whole. SHA-256: `HelloTrade.lua` 8a60313d..., `HelloTrade.toc` 83a1206c..., `Bindings.xml` e21570cf...,
    equal to main's. No other folder touched. The game came back at 10:32 (a Battle.net reconnect, with the owner's
    word, and a client update first); the trading session saw `HelloTradeDB` written at 10:50 (mode off, no command).
    Not on the mini.
  - HelloLink 0.21.0.2 (#411: the range answers per hostile plate; with 0.21.0.1's auction house flag 32768) on the
    mini, on 30 Nov 2026 at about 11:52, with the game closed (`pgrep -x` empty just before): HelloLink's saved data
    backed up in `dist/` first, then `hellolink install` (HelloLink and 200 slots); the five files' SHA-256 equal the
    repository's at c0b53a5. The mini had 2.8.0 before. The MacBook Pro: the trading session's close after its 12:30
    proof; the game and the app closed at 12:36:13 (`pgrep -x` empty again just before), its saved data backed up in
    `~/Library/Application Support/HelloLink/backups/`, `hellolink install` at 12:36:23 from a clone of c0b53a5 (no
    build; the clone deleted after), the same five SHA-256. It had 2.9.0 before. A client update (1.60.1.71139) ran
    after the close and left the folder as installed (the hashes again at 12:39:29). In world at 12:38:36; seen at
    12:39:29: object 24 as object format 7, `/state` live, and `--plates` lines of `"v": 2` with `bands` (Auto Shot 8 to
    35, the plate cvar 41) and `asked` 0.55 s before the line, `seen` `null` with no hostile plate in sight.
  - The reader of main 8b69962 (#410: object formats 6 and 7, `--plates` format 2), on 30 Nov 2026 by the handshake, on
    both Macs. The mini: the app closed at 10:31:52, `install-reader` from clean main (`VERSION` 8b6996224024, the
    earlier 28b364d2a1e6 kept as `reader-previous-9`), and the app started it at 10:32:27; the game was closed there
    (`waiting`), so its stream was not seen then; seen on 1 Dec 2026 at about 02:26 (the reader started at 00:11:55,
    the game at 02:25:09): `--window Wow stream 0 0 0 2560 6 60` and `/state` live, `age` 0.1 s. The MacBook Pro: built by this lane in a clean temporary clone
    while the reader there still ran, at background QoS with 2 to 4 jobs: a departure from `docs/code-standards.md`
    ("This lane runs no suite or build there while its reader runs"), agreed with the companion's session after a
    missed install window (it set the times: stopped at 10:57 before the bank character's cycle and Walker, resumed after Walker's tests
    at 11:09, done at 11:21). The first build failed: it skipped the procedure of `tools/diagnostics/README.md`, which
    sets `RUSTUP_TOOLCHAIN=1.98.1` (the default 1.88 cannot build this code); built again with 1.98.1. Then the app closed
    at 11:36:08, `install-reader` at 11:39:37 (`VERSION` 8b6996224024), and the app started it at 11:40:17. Seen at
    11:40:47: `--window Wow stream 0 0 0 1920 4 60`, `/state` live (age 0.05 s, no object stale), the record
    `2026-11-30-1140.jsonl` with `at`; over its first 30 s (11:40:17 to 11:40:47) 9.93 new frames a second; and
    `--plates` lines of `"v": 2` with `bands`, `seen` and `asked` `null` (HelloLink 0.21.0.2 not installed there yet).
  - The reader of main 28b364d (#403: each run's first capture line has `at`, the Unix time of that capture), on 30 Nov 2026
    by the handshake, on both Macs from clean main (a60922d and docs only after it). The MacBook Pro: the app closed
    at 06:04:28, `install-reader` from a clean clone (deleted after; `VERSION` 28b364d2a1e6, the earlier fb66c3a78d83
    kept as `reader-previous-3`), and the app started it at 06:05:24. Seen at 06:06: `--window Wow stream 0 0 0 1920
    4 60`, `/state` live (age 0.04 s), and the record `2026-11-30-0605.jsonl` opened at 06:05:25.6 with `at`
    06:05:31.3 on its first capture line: 5.7 s of waiting that `started + t` would have hidden. The mini: the app
    closed at 06:05:57, `install-reader` from clean main (`VERSION` 28b364d2a1e6, the earlier 4f77282da954 kept as
    `reader-previous-8`), and the app started it at 06:06:34; the game has not run there since (`waiting`), so its
    stream is not seen yet.
  - The reader of main 4f77282 on the mini (it holds #396: after 60 s on a display the reader tries the game's
    window once, and stays there when it gives a row), on 30 Nov 2026 by the handshake: `install-reader` at 03:21 (`VERSION` 4f77282da954; the earlier
    one, 7adf482101bb, kept as `reader-previous-7`), and the app started it at 03:21:39 and again at 04:03:41 with
    the same command line. Seen: `hellolink 4f77282da954` in the reader's log; the game has not run there since
    (`waiting`, the game is not running), so its stream is not seen yet.
  - The MacBook Pro's reader of main fb66c3a (the same reader code as 4f77282), on 30 Nov 2026 by the handshake:
    `install-reader` at 04:11 (`VERSION` fb66c3a78d83; the earlier one, a02e4f02e342, kept as `reader-previous-2`),
    and the app started it at 04:17:59. Seen (its log, `/state` and the capture tool's arguments): capture stalls of
    24 to 28 s at about 04:20, 04:23 and 04:24 (the log: "no list of the displays in 15 s" and "capture failed: The
    user declined TCCs for application, window, display capture"; the frame seq kept rising, so the addon sent on);
    the row read from display 0 at 04:33, 04:41 and 04:44; then, sampled each 10 s from 04:45:15 to 04:47:07:
    `stream 0 0 0 1920 4 60` (display 0) until 04:45:36, `--window Wow stream 0 0 0 1920 4 60` from 04:45:46 (#396
    looked at the window again), one search `--window Wow stream 0 0 0 1920 64 30 1` at 04:46:16 (`stale`, 11 s),
    and `live` again from 04:46:26. The stalls and the falls to the display are #395's evidence; their cause is not
    proven.
  - The reader of main 7adf482 (#384: frames of the game's window on demand), on 29 Nov 2026 by the handshake:
    The companion quit its app at 14:08:41, `hellolink install-reader` put the build of clean main in
    `~/Library/Application Support/HelloLink/reader` (`VERSION` begins 7adf482101bb; the earlier one kept as
    `reader-previous-6`), and the app started it again at 14:10:30 with the same command line. Seen: `/state` live,
    `GET /frames` gave no order; a 60 s start at 3 fps and scale 0.5 gave 174 frames of the game's window only
    (1280 × 720, the largest gap 451 ms, no `.part` file left), and the strip's `state` events were 514 in the minute
    before and 513 during. The frames were deleted after the look.
  - The MacBook Pro, for a second bank character (the owner's request through the companion, 29 Nov 2026), with its
    game closed: HelloLink 2.9.0 and 200 slots (`hellolink install`), HelloForever 0.21.0 as a real folder (it had
    been a broken link to a checkout that is no longer there), and the reader of main 7adf482 (`install-reader` from
    a clean clone, deleted after). The addons' `.toc` and `.lua` files equal to main by `cmp`; the reader by `install-reader`'s own check. The SavedVariables `HelloForever.lua` of both
    accounts were copied first to `~/Library/Application Support/HelloLink/sv-backup-before-0.21.0/` there. Not seen
    yet: the reader there (the companion's app starts it after the Screen Recording consent) and the addons in that
    game.
  - The MacBook Pro's reader of main a02e4f0 (#393: the window band in whole points), on 29 Nov 2026 by the
    handshake: the companion quit its app at 21:59:32, `install-reader` from a clean clone of main (deleted after;
    `VERSION` a02e4f02e342, the earlier one, 7adf482101bb, kept as `reader-previous-1`), and the app started it at
    22:04:44. Seen: `/state` live from 22:04:47 to 22:05:20 (age 0.02 to 0.13 s), the stream `--window Wow stream 0
    0 0 4112 6 60`, one stream since the start. The game ran there with the strip set to `size 2` and the game's
    `NotchedDisplayMode 0`.
    Since about 23:39 the same day the MacBook Pro runs with its lid closed on an HDMI monitor (1920 x 1080, 1 pixel
    a point; the companion moved the game there): the reader followed, `--window Wow stream 0 0 0 1920 4 60`,
    squares of 2.0 pixels, live (checked 23:41). No setting changed.
  - HelloLink 2.9.0's `Probe.lua` (#376: the probe asks range, nameplate position and camera), copied over the
    installed 2.8.0 file at 05:08 on 29 Nov 2026 while the game ran (a temporary file, then a rename; equal to main by
    `cmp`, seen again at 12:45). It loads at the next `/reload` or login. The rest of the folder stays 2.8.0 until a
    game close, when the whole 2.9.0 folder goes in.
  - The reader of main 63831ec (#379: `--plates`), on 29 Nov 2026 by the handshake: the companion quit its app at
    10:06:07, `hellolink install-reader` put the build of clean main in `~/Library/Application Support/HelloLink/reader`
    (`VERSION` 63831ec97664, the program equal to the build by `cmp`; the earlier one kept as `reader-previous-5`), and
    the app, at its own version that passes `--plates` only when `watch --help` names it, started it again at 10:11:07.
    Seen: `watch`'s command line ends with `--plates ~/Library/Application Support/HelloLink/plates`; `/state` was
    `live` with object 24 in format 4; the first line of `plates/2026-11-29.jsonl` had `me` and an empty `plates`.
  - The reader of main 22dcd1c (#373: object 24 in object format 4, the time section, the falling flag),
    HelloLink 2.8.0 and HelloForever 0.21.0 (#369: the auction-house depth), on 29 Nov 2026. The reader went first,
    because an older reader drops object format 4: at 04:12 the companion quit its app, `hellolink install-reader`
    put the build of clean main in `~/Library/Application Support/HelloLink/reader` (`VERSION` 22dcd1cff0a7, the
    program equal to the build by `cmp`; the earlier one kept as `reader-previous-4`), and the app ran again at
    04:13:01 with the same command line (`--pulls` included). With HelloLink 2.7.0 still in the game, `/state` was
    `live` and object 24 came as format 2. HelloForever 0.21.0's `Core.lua` and `Snapshot.lua` had gone in at
    01:35 while the game ran (a temporary file, then a rename; SHA-256 equal to main 9d21b01), and the companion's
    `/reload` loaded them. At 04:24 the owner had closed the game for a restart. The saved data of both addons was
    backed up in `dist/`, the HelloForever folder was replaced whole (each file equal to the repository by `cmp`;
    the `.toc` now 0.21.0), and `hellolink install` put HelloLink 2.8.0 and 200 slots in the AddOns (`diff -rq`
    against the repository: no difference). After the owner's login, at 04:26:54, `/state` showed `fast.time.ms`
    (two reads 20 s apart, each with a new value) and object 24 in format 4, a unit with its 11 values (`g` present, the pet's threat `null`).
    Still to see: `plan/05` section 30 (a fight, a jump, the pet out).
  - The reader of main 3e9121c (#362: a record of each pull, `--pulls DIR`; #364: replay timing), HelloForever 0.20.1 and
    HelloLink 2.7.0 (#360: the probe asks what a per-pull record needs): on 28 Nov 2026 the game closed at 14:43
    (`pgrep -f 'Warcraft.app/Contents/MacOS/'`: exit 1). A waiting job then backed up both accounts' `HelloForever.lua`
    (`dist/sv-backup-before-0.20.1`) and installed HelloForever 0.20.1, each file equal to the build by `shasum`.
    `HelloLink.lua` was backed up (`dist/sv-backup-before-hellolink-2.7.0`) and `hellolink install` put HelloLink 2.7.0
    and 200 slots in the game's AddOns (`diff -rq` against the repository: no difference). the companion quit its app
    (`pgrep` then found no `watch` or `assist`), `hellolink install-reader` put the build of clean main in
    `~/Library/Application Support/HelloLink/reader` (`VERSION` 3e9121c13bac, the program equal to the build by `cmp`;
    the earlier one kept as `reader-previous-3`), and the companion started both again at 14:44:28. Its app passes
    `--pulls` only when the installed reader's `watch --help` names it; `watch`'s command line now ends with
    `--pulls ~/Library/Application Support/HelloLink/pulls`. Seen with the game closed: `/state` said
    `"condition": "waiting"`; the run's record (`records/2026-11-28-1444.jsonl`) held only two header lines (14:44:09
    and 14:44:28); the pulls folder is not made until the first pull is written. Still to see: the first pulls of a
    play, and the probe's answers (`plan/05`, section 29).
  - The reader of main f4c8ffd (#351: the game check is the installed game's program, not a command line or a name):
    on 24 Nov 2026 at 13:16, the game closed (`pgrep -l '^World of Warcra'`: exit 1), the companion stopped `watch`
    and `assist` (it quit its app; `pgrep` then found neither), `hellolink install-reader` put the build of clean main
    in `~/Library/Application Support/HelloLink/reader` (`VERSION` f4c8ffd332ad, the program equal to the build by
    `cmp`; the earlier one kept as `reader-previous-2`), and the companion started both again with the absolute
    `--addons` of the game. Seen with the game closed, while two decoys ran for 15 s (a `/bin/sh` whose arguments held
    the installed game's path, which #349's `pgrep -f` counted as the game; a `/bin/sleep` named "World of Warcraft" by
    its `argv[0]`, which a check by name alone counts): `pgrep -lf strip_capture`, sampled once a second, found none;
    the run's record (`records/2026-11-24-1316.jsonl`) held only its header; `/state` said `"condition": "waiting"`.
    Still to see: the installed game found by the check when it starts (the next start of the game). Why a second
    install: at 11:33, with the game closed, the reader of #349 took one capture (`records/2026-11-24-1124.jsonl`, its
    second line), the game's own logs showing no start before 12:38.
  - The reader of main 1573870 (#349: no picture while the game is not running): on 24 Nov 2026 at 11:24, the game closed
    (`pgrep -f 'World of Warcraft.app/Contents/MacOS/World of Warcraft'`: exit 1), the companion stopped `watch` and
    `assist` (it quit its app; `pgrep` then found neither),
    `hellolink install-reader` put the build of clean main in `~/Library/Application Support/HelloLink/reader` (`VERSION`
    1573870003c1, the program equal to the build by `cmp`; the earlier one kept as `reader-previous-18`), and the companion
    started both again: `pgrep -lf` showed `watch` and `assist` with the flags they had at 08:48 (only `--record`'s file
    new). Seen with the game closed: the run's record (`records/2026-11-24-1124.jsonl`) held only its header line after
    12 s and again at 11:28; `pgrep -lf strip_capture`, sampled once a second for 6 s, found none; `/events` gave
    a snapshot with `"condition": "waiting"` (it carries no `why`). Before it, the record of 04:01 grew to 215 KB by
    08:48, the game closed throughout (its saved data last written 01:19). Still to see: the `why` "the game is not
    running" through the API (the snapshot has no such field), and the game found by the check when it starts (the next
    start of the game).
  - HelloLink 2.6.1 (#344: `eventsSessions`, the last 6 sessions' event counts): on 24 Nov 2026 at 01:34:07, the game closed
    (`pgrep -f 'Warcraft.app/Contents/MacOS/'`: exit 1), the five files of main 6db58a7 copied over the installed ones, each
    equal to main by `cmp` (`## Version: 2.6.1`). Loads at the next start of the game. Backups:
    `dist/sv-backup-before-hellolink-2.6.1/`.
  - HelloLink 2.6.0 (#340: object 10's `spells`): on 23 Nov 2026 at 20:35:27, the game closed (`pgrep -f
    'Warcraft.app/Contents/MacOS/'`: exit 1), the five files of main f94d7e1 copied over the installed ones, each equal to
    main by `cmp` (`## Version: 2.6.0`). Seen in the game at 20:37 on the level 1 test character (`plan/05`, the 2.6.0
    box). Backups: `dist/sv-backup-before-hellolink-2.6.0/`.
  - HelloLink 2.5.1's Lua (#337: object 28, the open windows; #338: the spellbook and professions probe): on 23 Nov 2026
    at 19:40:36, the game running (the owner playing, in chat: "don't need to wait for me. if you ened you can ask me to
    reload"),
    `Strip.lua` and `Probe.lua` of main 7e08eb7 copied over the installed ones (each equal to main by `cmp`;
    `Assist.lua` and `HelloLink.lua` were already equal). Loaded by the owner's `/reload`s at about 19:42: `/state`
    has object 28 (`null`: none of the merchant, loot and quest windows open), and the login run of 19:42:18 has the new
    probe lines (`plan/05`, the 2.5.1 box), so the 2.5.1 Lua was loaded while the installed TOC still said 2.4.0. The TOC
    went in at 19:48:26, after the owner closed the game at 19:48:15 (`pgrep -f 'Warcraft.app/Contents/MacOS/'`: exit
    1); then all five files equal main 7e08eb7 by `cmp` (`## Version: 2.5.1`). Backups:
    `dist/sv-backup-before-hellolink-2.5.1/`.
  - The reader of main 91bdb81 (#332: `hellolink history` and `assist --history`, the saved data's usual time): installed
    on 23 Nov 2026 at 15:31, the game closed (`pgrep -f 'Warcraft.app/Contents/MacOS/'`: exit 1 at 14:02 and at 15:34), after
    the local program's session said it had stopped `watch` and `assist` (none ran, by `pgrep`); `VERSION` names 91bdb81, the earlier install is `reader-previous-17`. The local program starts `assist`
    without `--history` for now (its arguments by `ps`: `--addons` and `--reader` only), so the card is as before. `watch`
    did not change. The local program started both again from the install at 15:31:54 (`ps -o lstart`).
  - Before it, the reader of main 765e79f (#321: a game window with no row is searched again, five times, before the displays):
    installed on 23 Nov 2026 at about 04:11, the local program stopped and started it; it runs `strip_capture --window
    Wow stream 0 0 0 2560 6 60`, and the place file holds `{"display": -1, ...}` (by `ps` and the file, 04:12).
    Before it, the reader of main 5bcd97b (#316, #317), installed at about 03:02, read the window too, but after the
    owner's `/reload`s at 03:43 and 03:53 it said "the row is read from display 1, not from the game's window" and
    streamed display 1 (the place file held display 1 at 03:53): #321's cause. The first install, main f718ef0 at
    02:50, had started on a remembered display, fixed by #317. Earlier installs: `reader-previous-14` to `-16`.
  - HelloLink 2.4.0 (#328: object 10's talents gain the bought `nodes`), with 2.3.1 (#326: the names (25) are not
    built while the refresh round sends them): on 23 Nov 2026 at 14:02, the game closed (`pgrep -f
    'Warcraft.app/Contents/MacOS/'`: exit 1, no match), the five files of main 2ce54a4 copied over the five installed
    ones, as for 2.3.0 (`## Version: 2.4.0`; each file equal to main by `cmp`). Loads at the next start of the game.
    Backups: `dist/sv-backup-before-hellolink-2.4.0/` (the addon and `SavedVariables/HelloLink.lua`).
  - HelloLink 2.3.0 (#325: object 11's current step gains `lines`), with 2.2.0 (#323: object 10's `talents`) and
    2.2.1 (#324: the probe counts the quest and talent events, `eventsAtLogout`): on 23 Nov 2026 at 08:54, the game
    closed (`pgrep -f 'Warcraft.app/Contents/MacOS/'`: exit 1, no match), the five files of main bb61998 copied over
    the five installed ones, the TOC included, in place of a folder replacement: the folder holds the same five
    files before and after, none added or removed (`## Version: 2.3.0`; each file equal to main by `cmp`). Loads at the next start of the game.
    Backups: `dist/sv-backup-before-hellolink-2.3.0/` (the addon and `SavedVariables/HelloLink.lua`).
  - HelloLink 2.1.1 (#319: object 7, the waypoint, asked for every 5th decision; the squash title says "(7) and the
    quests (5)", but the code merged asks for 7 only, the review's round 2): on 23 Nov 2026 at 03:51:58, the game
    running, the four Lua files of main 936865b copied in (their times on disk); loaded by the owner's `/reload` at
    about 03:53 (session 21598 in `/state`, live). The TOC goes in when the game next closes (a background wait).
  - HelloLink 2.1.0 (#318: 4096, on a flight path): on 23 Nov 2026 at about 03:24, the game running, the Lua files
    of main b8a95e2 copied in; loaded by the owner's `/reload` at about 03:43 (session 21597, live, 26 objects).
    Backups: `dist/sv-backup-before-hellolink-2.1.0/`.
  - HelloLink 2.0.2 (a line in the chat keeps its "|", #312): on 23 Nov 2026 at about 00:25, the game running, the
    four Lua files of main 3441016 copied in over 2.0.1's; loaded by a `/reload` at about 00:55 (the reader's session 21594
    in `/state`, read by `curl`; the usage line seen in the owner's screenshot: the 2.0.2 box of `plan/05`). The TOC of main goes in when the game next closes (a background wait, now 2.0.2's).
  - HelloLink 2.0.1 (the JSON encoders of the binary objects leave the addon, #310): on 22 Nov 2026 at about
    23:50, the game running, the four Lua files of main 9a94923 copied in over 2.0.0's (never loaded); loaded by
    the owner's `/reload` at about 00:05 on 23 Nov (the 2.0.0 box of `plan/05`). Backups of 1.26.0 and the saved data: `dist/sv-backup-before-hellolink-2.0.0/`.
  - HelloLink 2.0.0 (format 3 only, #309): on 22 Nov 2026 at about 23:37, the game running, the four Lua files
    of main 3de81a3 copied in; replaced by 2.0.1's before any `/reload`.
  - HelloLink 1.26.0 (format 3's refresh on every 6th decision, #308): on 22 Nov 2026 at about 22:30, the game
    closed, every file of main dae880c, the TOC included; the owner's hour of play ran on it (the 1.26.0 box of
    `plan/05`). The 1.25.1 TOC had gone in at 21:13, when the game closed. Backups:
    `dist/sv-backup-before-hellolink-1.26.0/`.
  - HelloLink 1.25.1 (the settings line wraps inside the window, #305): on 22 Nov 2026, the game running,
    `HelloLink.lua` of main 14e197f copied in; loaded by a `/reload` the same day (checked: the 1.25.1 box of
    `plan/05`). The TOC of main went in at 21:13, when the game closed.
    Backups: `dist/sv-backup-before-hellolink-1.25.1/`.
  - HelloLink 1.25.0 (the strip says when its row has no room for a chunk, #303): on 22 Nov 2026, the game running,
    `HelloLink.lua` and `Strip.lua` of main 6bc20dd copied in; loaded by a `/reload` the same day (checked: the
    1.25.0 box of `plan/05`). **The TOC of main goes in when the game next closes** (a background wait; the installed
    TOC still says 1.18.0, since the game has not closed since that install). Backups:
    `dist/sv-backup-before-hellolink-1.25.0/`. The reader is unchanged (6bcb7a5).
  - HelloLink 1.23.0 (#201: an empty GUID is no GUID, #298) and 1.24.0 (lanes behind `/hlink strip lanes`, #299):
    on 22 Nov 2026, the game running, `HelloLink.lua`, `Strip.lua` and `Probe.lua` of main 6bcb7a5 copied in;
    they load at the next login or `/reload`. **When the game next closes, the TOC of main goes in** (a
    background wait copies it then). Backups: `dist/sv-backup-before-hellolink-1.24.0/`. The reader of 6bcb7a5 put in
    by `hellolink install-reader` after the companion stopped the local program (`reader-previous-13` kept);
    The companion started it again.
  - HelloLink 1.22.0 (ramp and 9-bit rows behind switches, #294): on 22 Nov 2026, the game running, `HelloLink.lua`
    and `Strip.lua` of main 8f6c11a copied in; loaded at the next login the same day. The TOC at the next close.
    Backups: `dist/sv-backup-before-hellolink-1.22.0/`. The reader of main 8f6c11a put in by `hellolink install-reader`
    after the companion stopped the local program (`reader-previous-12` kept); the companion started it again.
  - HelloLink 1.21.0 (the probe's floor, #288; the fall-back by bits, #290): on 22 Nov 2026, the game running,
    `HelloLink.lua` and `Strip.lua` of main d6fa792 copied in; loaded at the level 1 test character's next
    login the same day. **When the game next closes, the TOC of main goes in** (1.19.0 and 1.20.0 too).
    Backups: `dist/sv-backup-before-hellolink-1.21.0/`.
  - HelloLink 1.19.0 (object 10's `realmSaved`, #285): on 22 Nov 2026, the game running, `Strip.lua` and
    `Probe.lua` of main 6792e51 copied in (each written beside its copy, then renamed); they load at the
    next `/reload` or login. **When the game next closes, the TOC of main goes in** (the only file that
    differs). Backups: `dist/sv-backup-before-hellolink-1.19.0/`.
  - HelloForever 0.19.0 (a GUID in each record, #280) and HelloLink 1.18.0 (object 10's `guid`;
    `seen` and `looks` under the GUID, #281), spec 276 step 2: on 22 Nov 2026, the game closed.
    HelloForever: the folder replaced with the build of main 6a5a943 (the seven files' SHA-256 equal
    the build's); backups in `dist/sv-backup-before-0.19.0/` (both accounts and the 0.18.4 folder).
    A dry run on a copy of the saved data: both characters with a HelloLink full name claim their
    record by name, both `Name-` records are marked `split`, no new record. HelloLink: `Strip.lua`
    and the TOC of main a6a19a7 copied in; the folder equals main; backups in
    `dist/sv-backup-before-hellolink-1.18.0/`. Both load at the next login (not yet seen).
  - HelloLink 1.17.0 (the probe's `account` line, #278): on 22 Nov 2026, the game closed, `Probe.lua`
    and the TOC of main 477ecd4 copied in (each written beside its copy, then renamed); the HelloLink
    folder equals main. Replaced by 1.18.0 before a login; 1.18.0 keeps its probe line. Backups: `dist/sv-backup-before-hellolink-1.17.0/`.
  - HelloForever 0.18.4 (a character keeps its saved realm when the client gives none, #275): the
    folder replaced with the build of main 8d4e422 on 22 Nov 2026, the game closed. The seven
    installed files' SHA-256 equal the build's. The saved data of both accounts and the 0.18.3
    folder are backed up in `dist/sv-backup-before-0.18.4/`. A dry run of `ns.Char` on a copy of
    the saved data: both characters with a `Name-` record go back to their `Name-<realm>` record,
    and one's fight read state (41 markers) moves once. Not yet seen in the game: the first login
    with 0.18.4 (the key it uses, and no fight filed again). The same day, `HelloLink/Strip.lua` of
    8d4e422 (a comment only) was copied in; the HelloLink folder equals main.
  - HelloForever 0.18.3 (history): the folder replaced with the build on 17 Nov 2026, the game
    closed. Backups in `dist/sv-backup-before-0.18.3/`.
  - HelloLink 0.8.3: the folder replaced with `HelloLink/` of `main` 32186fa (#216) on 20 Nov 2026,
    the game closed. The installed files equal it (`diff -r`). The 200 slots were not changed.
    HelloLink's saved data, one account's, and the 0.8.2 folder are backed up in
    `dist/sv-backup-before-hellolink-0.8.3/`. The format-2 probe (`plan/05`, section 26) ran in the
    play session of 20 Nov 2026 with 0.8.2 (16:03 to 16:06); 0.8.3 is not yet run in the game.
    Not yet run in the game: objects 18 to 23 and the grown 11, 14, 15 (`plan/05-assistant-link.md`,
    sections 22 and 24), and 0.8.1's step elements. Its full name was seen in the reader's `/state`
    on 20 Nov 2026 (object 10, source `loot`); not yet checked in the saved data.
  - The reader in Rust, `main` bcaecdf (#195, the switch): `hellolink`, `strip_capture.swift` and
    `VERSION` in `~/Library/Application Support/HelloLink/reader/`, put there by
    `hellolink install-reader` on 20 Nov 2026 while the local program had stopped its reader. The
    installed program equals the build (`cmp`), and `hellolink built-from` gives 01a70ea368270992.
    The Python install is kept beside it as `reader-previous-1`. The local
    program now starts `hellolink watch` and `hellolink assist` with the options it gave the Python
    files. One play session on it, 20 Nov 2026, 10:54 to about 11:27: at 11:04 `/state` was `live`
    with 22 objects, object 10 with 0.8.1's `fullName` (source `loot`) and object 11 with the guide's
    steps; `watch` used 0.2% CPU and 4.7 MB. The local program restarted both at 11:17; that run
    read the row in 5.6 s and logged 42 lines, none an error. `assist` wrote the 200 slots (last at
    11:28, assist seq 3). The restart overwrote the log of the first run. If the Rust reader fails,
    it is fixed, not replaced: the owner, 19 Nov 2026, "we won't return to python. we'll fix the
    rust instead".
  - HelloLink 0.10.0 (format 2 by setting, objects 24 to 27; #227, #229): its files copied
    into the folder on 20 Nov 2026 with the game running, at the owner's word ("i'll do
    hotload"): every file of `HelloLink/`, the TOC included. 0.9.0 at 23:08: its Lua files were
    loaded by the owner's `/reload` (the reader then read format 2 after `/hlink strip format
    2`). The client reads a TOC only at its start, so the TOC's version 0.9.0 was not loaded
    then; no file is new to the TOC, so the files it lists are the same. 0.10.0 at 23:55; the
    game closed after it, so it is loaded at the next start. The installed
    folder equals main 102e804 (`diff -r`). Backups: `dist/sv-backup-before-hellolink-0.9.0/`
    and `-0.10.0/` (the saved data and the folder before). Format 1 is the default; the owner
    switched to format 2 for the play of `plan/05`, section 27.
  - The reader of main 43f0141 (format 2, #226 and #228): put in by `hellolink install-reader`
    on 20 Nov 2026 at 23:11 while the local program had quit; the program equals the build
    (`cmp`); the earlier install is kept as `reader-previous-2`.
  - The reader of main e87c214 (its first line names its start and its build, #270): put in by
    `hellolink install-reader` on 21 Nov 2026 at 23:25, after the companion stopped the local program
    (`reader-previous-11` kept). the companion now appends `reader.log` with a launch line, so a relaunch
    keeps the runs before it: seen at once, the 29 lines from before unchanged, then the line
    `=== launch 2026-11-21T23:25:07Z` and a reader note that reads `started 2026-11-21T23:25:07+00:00,
    hellolink e87c21434000` (the log puts the seconds and `note` before it).
  - HelloLink 1.16.0 (object 10 with this client's empty realm; an empty ammunition slot left out,
    #273): on 22 Nov 2026, the game closed, `Strip.lua` and the TOC of main ca02282 copied in (the only
    files that changed since 1.15.0; each written beside its copy, then renamed). The installed folder
    equals main (`diff -rq`); it loads at the next game start. No reader change. Backups:
    `dist/sv-backup-before-hellolink-1.16.0/` (the saved data and the folder before).
  - HelloLink 1.15.0 (objects 3, 8, 12, 4 and 14 in binary, the lanes probe, the window probes: #264 to
    #268): on 21 Nov 2026 at 20:33, the game at its character screen. The reader of main c3b5554 went in
    first by `hellolink install-reader`, after the companion stopped the local program
    (`reader-previous-10` kept; the reader before it could not read the new shapes). Then `Strip.lua`,
    `Probe.lua` and `HelloLink.lua` of c3b5554 were copied in (the Lua files that changed since 1.10.0);
    they load at the next login. The TOC: as for 1.6.0 below. Backups:
    `dist/sv-backup-before-hellolink-1.15.0/`.
  - HelloLink 1.10.0 (objects 9, 2 and 13 in binary in format 3, #260, #261, #262): on 21 Nov 2026
    at 18:31, the game at its character screen, the reader of main f7673f8 put in first by
    `hellolink install-reader`, after the companion stopped the local program and said port 8787 was
    free (`reader-previous-9` kept; the reader before it could not read those shapes). Then
    `Strip.lua` of f7673f8 copied in (the only Lua file that changed since 1.7.0); it loads at the next
    login. The TOC: as for 1.6.0 below. Backups: `dist/sv-backup-before-hellolink-1.10.0/`.
  - HelloLink 1.7.0 (the events probe, #259): on 21 Nov 2026 at 17:41, the game at its character
    screen, `Probe.lua` of main ef5a203 copied in (the only Lua file that changed since 1.6.0); it
    loads at the next login. The TOC: as for 1.6.0 below.
  - HelloLink 1.6.0 (the event ring of 1.5.0, #255, and the back-off, #257): on 21 Nov 2026 at
    17:27, the game at its character screen, `Strip.lua` of main 550eefc copied in (the only Lua
    file that changed since 1.4.0); it loads at the next login. **When the game next closes, the TOC
    of main goes in.** Backups: `dist/sv-backup-before-hellolink-1.6.0/`. The reader of main 550eefc
    put in by `hellolink install-reader` at 17:28, after the companion stopped the local program and
    asked for it (`reader-previous-8` kept); the companion started it again.
  - HelloLink 1.4.0 (object 27 in binary, #253): on 21 Nov 2026 at 15:34, the game at its
    character screen, `Strip.lua` of main cc34c56 copied in (the only Lua file that changed) and
    loaded at the level 1 test character's login. **When the game next closes, the TOC of main goes in (history: 1.6.0 above).**
    Backups: `dist/sv-backup-before-hellolink-1.4.0/`. The reader of main cc34c56 put in by
    `hellolink install-reader` while the local program had quit (`reader-previous-7` kept). The
    saved format after the logout: 3.
  - HelloLink 1.3.0 (object 24 in binary; a binary object too large goes deflated, #251): on
    21 Nov 2026 at about 15:00, the game at its character screen, `Strip.lua` of main 22e6765
    copied in (the only Lua file that changed) and loaded at the level 1 test character's login. **When the game
    next closes, the TOC of main goes in (history: 1.4.0 above).** Backups: `dist/sv-backup-before-hellolink-1.3.0/`.
    The reader of main 22e6765 put in by `hellolink install-reader` while the local program had quit
    (`reader-previous-6` kept).
  - HelloLink 1.2.0 (object 26 in binary in format 3, #248): on 21 Nov 2026 at about 14:10, the
    game at its character screen, `Strip.lua` of main 5f480a8 copied in (the only Lua file that
    changed) and loaded at the level 1 test character's login. The TOC: as for 1.3.0 above (history). Backups: `dist/sv-backup-before-hellolink-1.2.0/`. The reader of main 5f480a8 put in by
    `hellolink install-reader` while the local program had quit (`reader-previous-5` kept).
  - HelloLink 1.1.0 (format 3 by default, #246): on 21 Nov 2026 at about 11:45, the game at its
    character screen, the Lua files of `HelloLink/` of main 80ad3cb copied in and loaded at the
    level 1 test character's login (hot-loaded, as the owner decision of 2026-11-12 allows for a changed Lua file;
    no file is new to the TOC). The TOC was copied too, against that decision, and put back to
    1.0.0's minutes later (history: later releases above replaced its Lua; the pending TOC is in the 1.3.0 entry). The saved data moved to format 3 once, and
    says format 3 after the check of `plan/05`, section 28. Backups:
    `dist/sv-backup-before-hellolink-1.1.0/` (the saved data and the folder before), and before
    that `dist/sv-backup-before-hellolink-format3/` (11:00: `Strip.lua` of 86d91e9 alone).
  - The reader of main 86d91e9 (format 3, #243; a read a signal interrupts is read again, #237):
    put in by `hellolink install-reader` on 21 Nov 2026 at about 10:58, while the local program
    had quit at its holder's word; the earlier install is kept as `reader-previous-4`. The local
    program started it again at once.
  - The record for format 2 (#213, step 2): from 20 Nov 2026, 15:45, the local program starts
    `hellolink watch` with `--record ~/Library/Application Support/HelloLink/records/<YYYY-MM-DD-HHMM>.jsonl`
    (the companion's private repository, its #323), a file a reader start, the folder 0700. The first file grew about
    9 KB a second in play (15:56). It stays on this Mac; never commit one.
  - Saved-data backups before an install: HelloForever's in `dist/sv-backup-before-<version>/`,
    HelloLink's in `dist/sv-backup-before-hellolink-<version>/`.
- **Game checks still open:** `plan/05-assistant-link.md`, sections 12 to 20 (an enchanted or
  suffixed item, a class trainer, a trainer filter turned off, the cards' texts, a quiver or
  reagent bag with free slots, the AddOns options pages, the other settings controls), and most
  of `plan/01`. On the hunter's gear none had an enchant or a suffix: the owner to confirm.
- **Driving the game.** Game checks drive the client in the background only (no full-screen
  control; the owner works meanwhile): Battle.net is brought to the front (`open -a` on its app; it
  may sit as a Stage Manager thumbnail) and Play gets one headed click (`agent-desktop mouse-click
  --headed`), as the owner allowed on 21 and 23 Nov 2026 (`docs/owner-decisions.md`); never a
  password; Enter World, clicks,
  keys and chat lines (`Return`, the typed line, a look at the edit box, `Return`) go to the game's
  window in the background; long results are read from the SavedVariables after `/reload`.
  From the evening of 16 Nov 2026 the keys are sent with the `agent-desktop` CLI (`press <key>
  --app Wow`: the game keeps its place behind the other windows). A chat line: the `/` key
  opens the chat (the strip's flag 8192 says so), the rest is pasted (`cmd+v`; the clipboard's
  text is put back), one Return sends it. Typed letter by letter, about one key in forty was
  lost; a second Return after one that did work opens an empty Say box, so Return is pressed
  once and the edit box looked at. A click needs the real pointer and was not used: the AddOns
  options pages and the windows' controls are still to check.
- **Next by the roadmap:** the `quests` card is set aside (the owner, 16 Nov 2026: "please skip
  quest for now"); the `gear` card waits for a probe in fights; line 1 (`/hello selftest`) for
  fights.

The companion list for the offline pipeline is `plan/` in its own (private) repository.
