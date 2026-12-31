# Handoff

The state a new lead session needs to take over this repository. It restates no rule: each rule line points to the record that governs it, and each state line names its source. A PR that changes what is installed, what is open or what comes next updates this file in the same PR. History goes to `docs/handoff-history.md`, `CHANGELOG.md`, `plan/README.md` (Installed now) or `docs/solutions/`, never here.

Last updated: 31 Dec 2026, about 10:15 London (this lane is live on the Mac Studio).

The lanes' common rules are in the companion's handoff index on this Mac (`docs/handoff/README.md` in the companion's private repository under `~/Coding`; the local memory names it). Read it first. Talk to the owner in Hong Kong Cantonese; write all repo text in UK English, ASD-STE100 style.

**The earlier handoff, whole** (up to 13 Dec 2026, 115 KB): `docs/handoff-history.md`, with the same section names. Other documents cite its sections as "`docs/handoff.md`, <section>": read that section there. Among them: Standing rules, the reader install handshake (steps 1 to 6, Live build), Game or AddOns changes, While the game runs, Where (the add-ons, Before either), the MacBook Pro's rules, and each open item's full record.

## Role and scope

Code owner and lead of this repository under AI-SDLC v3, at the levels of `docs/autonomy-ledger.md`. Owned: HelloForever, HelloLink, HelloCast and the reader (`reader/hellolink`); HelloTrade is reviewed as code owner (`AGENTS.md` routes each). A strip or reader format change is agreed with the session that reads it before it is built (`docs/handoff-history.md`, Role and scope).

## Rules that govern the work now

- The owner's grant of 13 Dec 2026: `docs/owner-decisions.md`, "2026-12-13: Every lane may do every task that helps the goal, without asking the owner".
- The add-on merge and install order on the trading Mac: `LESSONS.md`, the entry "Merge an add-on or reader change only in the swap that installs it".
- Builds and the suite beside a live reader: `docs/code-standards.md`, hard rule 13 and rule 9.
- Review rounds and the merge: `REVIEW.md`; the commands: `docs/code-standards.md`, Commands.
- Installs on the mini and the handshake: `docs/handoff-history.md`, Standing rules (the reader install handshake; While the game runs).
- Merges after an install on the mini: `docs/code-standards.md`, This machine, the line on "probe passed".

## State now

- **This lane runs on the Mac Studio** since 30 Dec 2026, about 15:00 (the owner's word of 14:50, relayed by the lead session). The game, its add-ons, the live reader and its records stay on the mini for good; the mini does no development. The old session of this lane on the mini stops acting when it gets the new one's "live" message.
  - Work here: `~/Coding/helloforever`, with worktrees in `.claude/worktrees/` (ignored by Git). On the Studio run no reader, no app and no game.
  - Every install stays on the mini, over SSH (`ssh mini`), and needs the lead session's word first. The local skill `helloforever-ops`: on the Studio `state.sh mini` reads the mini over SSH (seen 30 Dec, 14:56); its install and build scripts stop on the Studio and run on the mini itself. The way back of 24 Dec (`dist/swap10/swap10.sh back`) runs there too.
  - The clone at `~/Coding/helloforever` on the mini stays: on `main`, clean. Each trade slot's add-on check reads it: do not move, change or delete it. The fetch and fast-forward of an install happen inside that install's window.
  - On the mini: light reads only, never a build, and nothing at all from :12 to :24 and from :42 to :54 (the trade slots at :18 and :48). The reader of a swap comes from CI (`tools/reader-artifact.sh`), so no build is needed there.
  - **The Studio's tools** (30 Dec, 14:56): `gh`, `codex` and `cursor-agent` are signed in; `grok` is not installed (the review's first fall-back does not run here). Rust 1.98.1 is installed, but `cargo` is not on `PATH` (`/opt/homebrew/opt/rustup/bin`). `luajit` and `luacheck` are installed (30 Dec, with the owner's yes). No reader runs on the Studio, so hard rule 13 does not stop the suite here, and hard rule 9 asks for it before a push. Before each run, `pgrep -fl "hellolink watch"` must list no reader (hard rule 13). Then: `PATH="/opt/homebrew/opt/rustup/bin:$PATH" RUSTUP_TOOLCHAIN=1.98.1 sh tests/run_all.sh`.
- **Open pull requests** (30 Dec, by `gh pr list`; all are drafts, their branches are on GitHub):
  - #848, HelloLink 0.23.1.29, the ammunition's count at 200 and at 50 (#847): head 7513e65b, approved, CI green. It merges only in the swap that installs the next HelloLink release, on the lead session's word; then its live check, `plan/01` section 47.
  - #843, `lag` in `/state`: head eeaa3280. It waits for the swap in which a program reads it, on the lead session's word, and needs a new review and a rehearsed swap first.
  - #830 (parked, over the strip's paint limit) and #807 (`feat/fight-cells`): left unmerged, both in conflict with `main`.
- **On GitHub as history only**, with no open pull request (pushed 30 Dec): `fix/ra8-two-looks` (its content is in #776 and #781) and `feat/sheet-context-2` (in #817). Nothing in them waits to be merged.
- **The MacBook Pro is off; the mini is the trading Mac** (13 Dec 2026, about 02:20): `docs/handoff-history.md`, State now, first entry.
- **Installed on the mini** (`plan/README.md`, Installed now, its 14, 17, 19, 21, 22, 23 and 24 Dec lines): HelloCast 0.1.0, HelloForever 0.24.0, HelloLink 0.23.1.28 (23 Dec 19:26:41, #836), HelloTrade 0.4.50 (24 Dec 03:26:31, #840) and reader 2afa1edd (23 Dec 19:26:40, #836). The readers since 22 Dec 00:57:51 are built and signed by CI (#766). `installed-vs-main.sh` on 24 Dec at 03:26:32: all GREEN; first slot: 04:18. Checked again on 30 Dec at 14:23 and 14:55: all GREEN against 34e862db. Parked on 23 Dec (its PR): #830, object 10 again for 120 s after a login, over the strip's paint limit. The live results of #776: `plan/01`, sections 39 and 40. Object 35's live result: `plan/01`, section 38. HelloLink 0.23.1.22's live result: `plan/01`, section 37. HelloTrade 0.4.44 went in alone at 08:30:45 (a live-fault fix, #751). The 14:48 slot refused (HelloForever merged and not installed); the 14:30 swap's probe was the 15:18 slot. Since 14 Dec an add-on or reader change merges only in the swap that installs it (`LESSONS.md`). The next swap: `docs/code-standards.md`, This machine.

## Open items

The ids in brackets (RA, PK) are labels of the companion lead session's roadmap draft of 13 Dec 2026; the sources named are the records.

- **The aura area** (RA4, PK1): `docs/specs/719.md`. Step 2, the reader: done (#732, installed 21:36:25 with c9bfe2cc).
- **The plain fight values** (RA2): done (#731, strip section 15; installed 17:03:45). Open: the values `docs/SECRETS.md` section 3 still names.
- **#489** (RA3): step 2 done (#738 the spec, #743 the code: strip object 34 `sheet`, the pet in object 26; HelloLink 0.23.1.20, installed 21:36:51). #449 (object 30, fight records) after it.
- **The add-on data bus** (RA16): done (#736, object 33 `stores`, Syndicator's bank and mail; installed 18:15:20).
- **The saved trade log** (RA20): done (#737, HelloTrade 0.4.41, installed 17:26:42). The live check that settles what one buyout buys: `plan/06` L51 (with the trading session).
- **The sale to the NPC** (the owner, 13 Dec 2026, 21:02: top priority): the 19:18 slot's `vendor` (seq 11249) refused why 31; the 20:48 slot's (seq 11400) ended why 25, no merchant within 3 s (#748's PR body, from the trading session's report); whether the merchant showed later is not known. The icon match is proved live (`plan/06` L35). Installed: HelloTrade 0.4.42 (each option's fields; a why 31 logs the count of options) and 0.4.43 (`trade.gossip` in `/state`: the menu shown with n options; the trading session's batch waits on it). Installed 14 Dec 14:30: HelloTrade 0.4.45 (#750 with #748: the merchant bound 8 s, the companion's own; a log line at each merchant show); its live check, L53, waits for a `vendor` run. Open: whether `SelectOption` works outside the slash command (spec 414 section 15.19 guesses it is not protected; L35 proves a select from the slash command only). If it does, HelloTrade could wait for the options itself; that needs this live check first.
- **Hard rule 12's hook** (#739): a Bash hook denies the usual writes to a code file; review stays the control. Open (P2 of its last round): one more test, `out=$(printf "a \")" | tee x.rs)`.
- **#475** (RA5): closed on 13 Dec 2026. Its last open point (can a scaled window stream read the trade area) is met by #725, proved live on the mini (the issue's closing comment).
- **Other display scales** (RA6, #416): the known limit in `docs/STRIP.md` section 1 (1.25, 1.5 and 1.75).
- **#651's follow-ups** (RA7): the window by the game's process is installed and seen live (#823; `plan/README.md`, Installed now, 23 Dec). No code is left to write. Open, live only, in `docs/plans/651.md`: the 30 s wait (#829), the `--pid` `list` by hand, and the MacBook Pro's one-day reading (parked while it is off). Nothing of it needs RA6.
- **The capture service restart** (RA8): the reader does it by itself, gated (#770, #777; `tools/diagnostics/README.md`). Proved live on 22 Dec 2026: by the rule of 3 failed captures at 05:16:33 and 07:18:51, and by the rule of 2 looks at 14:16:19 (source of all three: the `capture service: restarted` lines at 954.47, 8292.38 and 33340.38 s in the reader's log of the run that started at 05:00:39). Open: the cause of the stalls: a stream that is slow to start (#813 waits 15 s for it) and a running stream that goes silent (5 on 22 Dec, from the gaps in the reader's records: 04:16:48, 07:17:50, 10:48:50, 14:18:52 and 16:17:09; cause not known). #819, in #823, logs what macOS still sent; its first line in play: `plan/README.md`, Installed now, 23 Dec. Before: `docs/handoff-history.md`, Open items, the mini's window stream (9 Dec 2026).
- **lua5.1 on the mini** (RA9): done: with no `lua5.1` on `PATH`, `tests/run_all.sh` puts `luajit` there under that name for its own run. One light test by hand: `luajit tests/<test>.lua`. Hard rule 13 stays: no suite or group beside a live reader.
- **Game checks at a slot** (RA10, RA11): `plan/06` L49; `plan/01` section 24; `docs/specs/414-strip.md` section 8 (the decode time).
- **Game checks that need combat** (PK1): `plan/01` section 30 (#714); `plan/05` sections 30, 31, 33 and 34.
- **The healer's live boxes** (PK2): `plan/01` sections 26 and 27.
- **Parked while the MacBook Pro is off** (PK3): #448, #395 point 2 (`docs/handoff-history.md`, Open items).
- **Closed combat logs** (RA23): decided by measured size on 13 Dec 2026: compressed files, not a database (`docs/notes/combat-log-storage.md`). Open: the database of parsed fights for the app. The archive job is the companion's.
- **Owner question** (PK12): the level 1 test character's auction rule (`docs/handoff-history.md`, Open items). Under the owner's grant this lane decides each and records it.
- **From the old session's last messages** (24 to 30 Dec 2026):
  - The game's pauses in a slot (24 Dec, 05:18: 24 pauses, 13.8 s) and at the first walk after a login (1 to 3 s): the cause is not proven. On 24 Dec the reader and the capture tool together took about 13 % of one core and 25 MB. macOS's file watcher (`fseventsd`) held 35 GB on 26 Dec, by that session's report. A restart of the Mac would test the memory; it is the owner's to do. On 30 Dec at 14:55 the mini was up 38 days. After a restart, read the first slot's existing logs once its window has closed; start nothing on the mini in the window. A log taken during a slot (`slotwatch.sh`, in the old session's notes there) needs the lead session's word first.
  - A sale or an expiry inside an `owned` read: tested (#845), not seen live.
  - #848: no test crosses a mark with the count over two stacks (accepted, in its PR body).
  - The next swap kit takes `dist/swap10/swap10.sh` as its template. Its backup step of the saved variables was only checked for syntax: rehearse it.
  - Branches of closed pull requests are still on the mini's clone. Leave them: a branch goes only after its merge.

## Next steps

0. Now (31 Dec 2026): nothing is half done. No add-on or reader goes to the mini on 31 Dec (the lead session). Wait for the lead session's word on the next swap (#848, and #843 when a program reads `lag`). Rehearse that swap's kit before it. Then the live checks: `plan/01` sections 37 and 42 to 47, `plan/05` section 35, `plan/06` L55, and those of #829 and #833. For #449 step d: no fight record is on the mini yet (30 Dec, 14:23: no `fights` folder).
1. Installed 14 Dec 14:30 (#750: HelloTrade 0.4.45 and the reader of format 4); its probe is the 15:18 slot (14:48 refused: HelloForever 0.23.9 merged and not installed). Then its live checks, `plan/06` L53 and L54; L55 needs why 1.
2. #449 (RA3) by `docs/plans/449.md` (#752): steps a (#753), b and c (#756, #754 joined into it) merged and installed on the mini (14 Dec 14:48 and 16:31). Next: d, the live check (a fight on the character, the reader run with `--fights DIR`; the app must pass that flag: without it the reader drops object 30; the app's change that passes it, with `~/Library/Application Support/HelloLink/fights/`, is merged on the app's side and goes live at the lead session's next app install, which sends "app installed"; the first record may wait for the owner's own play, because the trade character seldom fights), then e (the app). Then: RA15 (reader frames by default for live walks); RA6 (RA9 is done; RA7 has live checks only, above).
3. Done on 13 Dec 2026: RA2 (#731), RA16 (#736), RA20 (#737), RA23 (#733), #489's spec (#738), hard rule 12's hook (#739); RA1 (above); RA5 (#475 closed); RA12 (this file); RA13 (`LESSONS.md` has 15 entries; its first `###` heading is the entry template); RA14, the local ops scripts (outside this repository): all executable, `build-reader-mini.sh`'s stop time works under sh and zsh, `install-reader.sh` runs `installed-vs-main.sh` after an install on the mini.

## How the new session starts

1. Open Claude Code in `~/Coding/helloforever` on the Mac Studio, named `HelloForever`. A worktree for an open branch: `git worktree add .claude/worktrees/<name> <branch>`.
2. Read, in this order: the companion's handoff index; `AGENTS.md`; `LESSONS.md`; `docs/autonomy-ledger.md`; this file; `docs/owner-decisions.md`; the local memory index.
3. Check, and read each answer: on a new machine or checkout, first `git config --local user.email` (it must be the GitHub noreply address; `docs/owner-decisions.md`, 2026-12-01); `git fetch --prune && git status && gh pr list`; on the mini, outside the slot windows, `sh tools/diagnostics/installed-vs-main.sh` (exit 0; no fetch by hand there). It compares with `main` as the mini last fetched it, so read the commit on its first line: when that is not the Studio's `origin/main`, `git diff --name-only <that commit> origin/main` on the Studio must show no add-on or reader change; the reader's `/state` (`docs/handoff-history.md`, Next steps, step 1, says how to read it). The local skill `helloforever-ops` (`state.sh`) reads the reader in one call.
4. Tell the other lanes "HelloForever is live in this session".
5. Carry on with Next steps. Keep this file short and current.

## Contacts

`docs/handoff-history.md`, Contacts. Only the companion lead session messages the owner (`docs/owner-decisions.md`, the entry of 2026-12-13).
