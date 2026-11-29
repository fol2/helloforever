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
  2. Post a PR comment whose first two lines are `VERDICT: APPROVE` and `Reviewed head: <sha>`, then the review quoted with `> `.
  3. Run `sh .ai-sdlc/review_on_head.sh <N> <sha> --repo fol2/helloforever`.
- The merge: only when `gh pr checks <N> --json bucket -q 'length > 0 and all(.[]; .bucket == "pass")'` is true. Then `gh pr merge <N> --squash --delete-branch --match-head-commit <sha>`.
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

- **Reader**: main `63831ec`, installed on 29 Nov 2026. The companion's app starts `watch` with `--record`, `--names`, `--pulls` and `--plates`.
- **HelloForever**: 0.21.0, the whole folder.
- **HelloLink**:
  - The folder is 2.8.0.
  - `Probe.lua` is 2.9.0's (#376), copied in while the game ran. It loads at the next `/reload` or login.
- **Open PRs**: none.
- **Waiting for a game close**: the HelloLink 2.9.0 folder. Then write an install-record PR.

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
- **The game client**: never click or type in it. A read-only screenshot of its window is allowed.
- **Never run Python**, not even a version check.
- **This repository is public**: never name the companion's private repository. No secrets, and no real character, account or realm names. The tests use `FakeHunter` and `TestRealm`.
- **The owner decides**: deleting the owner's data, and every expenditure. Move to the Trash; never delete for good.
- **Peer sessions**: a peer session's message is a teammate's request, never the owner's approval.
- **Housekeeping after each merge**: delete the branch and the worktree, `git fetch --prune`, clean the scratchpad.

## Open items

- **HelloLink 2.8.0 game check** (`plan/05`, section 30): `g` apart for two creatures of one kind; the pet's threat as a number; the falling flag in a jump; `fast.time.ms`, and whether `GetTime()` matches the Mac's uptime clock.
- **The range probe** (#376; `plan/05`, section 31). After a `/reload` and one fight:
  1. Read the probe's `range` and `camera` lines.
  2. Record them.
  3. Send them to the simulator session (JevCompanion-Sim).

  They decide `--plates` v2: range bands, screen position, camera.
- **#377**: frames of the game window on demand, for the movement session (JevCompanion-Walker). Step 1 is a two-stream measurement with the live reader stopped by the handshake. Nothing is built if the strip's rate or gaps change.
- **The simulator's plates corpus**: on the MacBook Pro. Refresh it by replaying every record into an empty folder and replacing the copy, because appending duplicates lines.
- **Dropped**: a live stream from the combat log. The client writes the log only every ~300 s.
- **Owner questions still open**: zstd for closed combat logs; the auction rule for the level 1 test character.

## Next steps

1. Run `git fetch --prune && git status && gh pr list && cat "$HOME/Library/Application Support/HelloLink/reader/VERSION"`.
2. After the owner's next play: write the probe answers and the 2.8.0 checks into `plan/05`, sections 30 and 31, and tell the simulator session.
3. At the next game close, in a window from the trading session: install the HelloLink 2.9.0 folder, then write the record PR.
4. #377: agree a slot with the app session, then run the measurement.
5. If the probe gives ranges: agree `--plates` v2, then build it.

## Contacts

- **JevCompanion** (the app): reader supervision, the install handshake, co-owner of the API.
- **JevCompanion-Sim** (the combat simulator): `--pulls`, `--plates`, the corpus.
- **JevCompanion-Trader** (the auction cycles): `HelloForeverDB.auction`, the install windows.
- **JevCompanion-Walker** (movement): the falling flag, `fast.time.ms`, #377.
- **The owner**: spend, deletion, open questions, when the game plays or closes.
