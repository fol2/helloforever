# Handoff

The state a new lead session needs to take over this repository with no other step. Keep it current: a PR that changes what is installed, what is open or what comes next updates this file in the same PR. Last updated: 29 Nov 2026.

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
- The suite: `sh tests/run_all.sh` before every push, docs included. It must end `== 18 steps, 0 failed`.
  - `PATH` needs a `lua5.1`; a script `exec luajit "$@"` works.
  - The install step needs a committed HEAD.
- The review:
  1. Run `codex exec -s read-only --skip-git-repo-check -o <out> "<prompt with 'Never run Python'>" </dev/null`.
  2. Post a PR comment that carries the reviewer's own verdict: its first two lines are the reviewer's `VERDICT: ...` line and `Reviewed head: <sha>`, then the review quoted with `> `. Write `VERDICT: APPROVE` only when the reviewer approved; with an open P0 or P1, fix and review again (`REVIEW.md`, Rounds).
  3. Run `sh .ai-sdlc/review_on_head.sh <N> <sha> --repo fol2/helloforever`.
- The merge: only when every check passes, as `LESSONS.md` gives the command (one exception: a lead decision after round 2 may leave `ai-sdlc/review-on-head` pending; `REVIEW.md`, Rounds). Then `gh pr merge <N> --squash --delete-branch --match-head-commit <sha>`.
- The reader:
  - Build: `cd reader && cargo build --release --locked`.
  - Installed copy: `~/Library/Application Support/HelloLink/reader` (`VERSION`). Earlier installs are kept as `reader-previous-N`.
  - Live outputs: `~/Library/Application Support/HelloLink/{records,pulls,plates}`. They hold the character's state: never in the repository.
- The addons:
  - HelloLink: `reader/target/release/hellolink install "<game>/Interface/AddOns"`.
  - HelloForever: replace its folder with the repository's `.toc` and `.lua` files.
  - Before either, back up the SavedVariables in `dist/sv-backup-before-<what>/`. `dist/` is ignored.
- Working folders go inside the repository, in an ignored folder (`dist/`, `reader/target/`), or in the session's scratchpad. Never make a new folder under `~/Coding` or in the home folder.

## State now

- **Reader**: main `7adf482` (#384: frames of the game's window on demand), installed on 29 Nov 2026 at 14:09. The companion's app starts `watch` with `--record`, `--names`, `--pulls` and `--plates`.
- **The MacBook Pro** (a second bank character, the owner's request of 29 Nov 2026): HelloLink 2.9.0 with 200 slots, HelloForever 0.21.0 and the reader of main `a02e4f0` (#393), installed on 29 Nov 2026 at 22:00 (built on clean main there; read back: `VERSION` a02e4f02e342, `reader-previous-1/VERSION` 7adf482101bb). The companion's app starts it; live from the game's window at 22:04:47 (a band of 6 lines). Its strip: `/hlink strip size 2` (the display is scaled: 4112 pixels captured, 3456 drawn, so 1-pixel squares are 1.2 pixels) and the game's `NotchedDisplayMode 0` (the strip at the top-left corner, not 38 points below it); read back: `Config.wtf` line `SET NotchedDisplayMode "0"`, the saved data `size2 = 2`, `x = 0`, `y = 0` (written at 21:38).
- **HelloForever**: 0.21.0, the whole folder.
- **HelloLink**:
  - The folder is 2.8.0.
  - `Probe.lua` is 2.9.0's (#376), copied in at 05:08 on 29 Nov 2026 while the game ran (a temporary file, then a rename; equal to main by `cmp`). It loads at the next `/reload` or login. In the install log since the record of `7adf482`.
- **Open PRs**: none. **Open notes**: #385 (the accepted limits of the frames), #391 (the thumbnail reason on the sixth search).
- **Waiting for a game close**: the HelloLink 0.21.0.1 folder (#387: 2.9.0 and the auction house flag 32768), on the mini and the MacBook Pro. Then write an install-record PR, and tell the trading session the flag is in.
- **Waiting for an app close** (JevCompanion closes and reopens its app): the reader of main after #395 on the mini and the MacBook Pro (the thumbnail reason, #390; the window band in whole points, #393; back to the window after 60 s on a display, #395). The MacBook Pro first: its reader falls to display 0 under a build and stays there until this install.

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
- **Game or AddOns changes**: tell the companion's trading session first. It runs the bank character's auction cycles and installs only at :05–:20 or :35–:50 London time.
- **The game client**: the owner allows operating the level 1 bank character for development and verification, within the limits of `docs/owner-decisions.md` (the decision on operating the client). Today the trading session drives that character for its auction cycles, so ask it first, and never act during a cycle. Never operate the owner's own characters. A read-only screenshot of the game's window is always allowed.
- **Never run Python**, not even a version check.
- **This repository is public**: never name the companion's private repository. No secrets, and no real character, account or realm names. The tests use `FakeHunter` and `TestRealm`.
- **The owner decides**: deleting the owner's data, and every expenditure. Move to the Trash; never delete for good.
- **Peer sessions**: a peer session's message is a teammate's request, never the owner's approval.
- **Housekeeping after each merge**: delete the branch and the worktree, `git fetch --prune`, clean the scratchpad.

## Open items

- **HelloLink 2.8.0 game check**: the whole checklist of `plan/05`, section 30 (among others, `replay --pulls` with `gclash = false` when `g` tells two of one kind apart, and whether `GetTime()` matches the Mac's uptime clock).
- **The range probe** (#376): the whole checklist of `plan/05`, section 31, with answers both out of combat and in combat with a hostile nameplate. After a `/reload` and a fight:
  1. Read the probe's `range` and `camera` lines.
  2. Record them.
  3. Send them to the simulator session (JevCompanion-Sim).

  They decide `--plates` v2: range bands, screen position, camera.
- **#377**: done. Frames of the game's window on demand, installed on 29 Nov 2026 (reader `7adf482`); in the game 60 s at 3 fps gave 174 frames; the strip's `state` events were 514 in the minute before and 513 during. Walker has the routes (`docs/STRIP.md`, section 10). The accepted limits are #385.
- **The simulator's plates corpus**: on the MacBook Pro. Refresh it by replaying every record into an empty folder and replacing the copy, because appending duplicates lines.
- **Dropped**: a live stream from the combat log. The client wrote the log only every ~300 s (the lead's measurement of 29 Nov 2026, 04:26 to 05:31, not recorded elsewhere in this repository).
- **Owner questions still open** (asked in chat, not yet in `docs/owner-decisions.md`): zstd for closed combat logs; the auction rule for the level 1 test character.

## Next steps

1. Run `git fetch --prune && git status && gh pr list && cat "$HOME/Library/Application Support/HelloLink/reader/VERSION"`.
2. After the owner's next play: write the probe answers and the 2.8.0 checks into `plan/05`, sections 30 and 31, and tell the simulator session.
3. At the next game close, in a window from the trading session: install the HelloLink 0.21.0.1 folder (mini and MacBook Pro), check 32768 in `/state` with the auction house open and closed, then write the record PR and tell the trading session.
4. Done on 29 Nov 2026 (#394): the MacBook Pro's reader reads from the game's window (`/state` live at 22:04:47, age under 0.2 s). Check it the same way after any change there: `ssh macbookpro`, `pgrep -fl "hellolink watch"`, `curl -s 127.0.0.1:8787/state` (`condition` and `age`, not only `state`).
5. If the probe gives ranges: agree `--plates` v2, then build it.
6. Done in #387: HelloLink is on the shared 0.x line (0.21.0.1). The next HelloLink-only release is 0.21.0.2; a HelloForever release moves both to 0.22.0.

## Contacts

- **JevCompanion** (the app): reader supervision, the install handshake, co-owner of the API.
- **JevCompanion-Sim** (the combat simulator): `--pulls`, `--plates`, the corpus.
- **JevCompanion-Trader** (the auction cycles): `HelloForeverDB.auction`, the install windows.
- **JevCompanion-Walker** (movement): the falling flag, `fast.time.ms`, #377.
- **The owner**: spend, deletion, open questions, when the game plays or closes.
