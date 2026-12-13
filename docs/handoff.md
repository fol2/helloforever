# Handoff

The state a new lead session needs to take over this repository. Keep it short: state now, open items and next steps only. A PR that changes what is installed, what is open or what comes next updates this file in the same PR. History goes to `docs/handoff-history.md`, `CHANGELOG.md`, `plan/README.md` (Installed now) or `docs/solutions/`, never here.

Last updated: 13 Dec 2026, about 16:00 London.

The lanes' common rules (account switch, one live session per lane, the owner-stop marker, the start order) are in the companion's handoff index on this Mac (`docs/handoff/README.md` in the companion's private repository under `~/Coding`; the local memory names it). Read it first. Talk to the owner in Hong Kong Cantonese. Write all repo text in UK English, ASD-STE100 style.

**The full text of the earlier handoff** (up to 13 Dec 2026, 115 KB) is `docs/handoff-history.md`, with the same section names. Other documents cite its sections as "`docs/handoff.md`, <section>": read that section there. Among them: Standing rules, the reader install handshake (steps 1 to 6, Live build), Game or AddOns changes, While the game runs, Where (the add-ons, Before either), and each Open item's full record.

## Role and scope

The lead session is code owner and lead of this repository under AI-SDLC v3: level 4 for every task type except expenditure (level 0, `docs/autonomy-ledger.md`). It merges without asking once the review and the checks pass.

It owns HelloForever (the data add-on), HelloLink (the strip and the API probe), HelloCast (the healer's keys) and the reader (Rust `hellolink`). HelloTrade belongs to the trading session; this lane reviews its PRs as code owner. The strip and reader API is owned jointly with the companion's app session, which starts and supervises the reader. A format change (`docs/STRIP.md`, `docs/PULLS.md`, `docs/PLATES.md`, `docs/SCHEMA.md`) is agreed by message with the session that reads it before it is built.

## State now

- **The owner is away until about 3 Jan 2027 (13 Dec 2026)**. His grant to every lane: all tasks that help the goal are approved; no questions to him; he is not at the desktop. Items that need his play are done another way (captured frames, the trading character's own trips, a walk leg) or parked with a record. Only the companion's lead session messages him.
- **The mini is the only game Mac** (since 13 Dec 2026, about 02:20; the MacBook Pro is off). It runs 24/7 and is the trading Mac, so the trading Mac's rules apply to it (`LESSONS.md`, the entry on the add-on merge order). Merge first. Install after a slot's batch, in the once-a-day swap, through the scripts that check for a free window right before they start. A live-fault fix that the trading session asks for may go earlier. Tell the trading session at each add-on merge. The slot times are the trading session's (they changed on 13 Dec 2026; the `:18` and `:48` of older records are the MacBook Pro's). Each slot opens and closes its own game client. The game between slots may be used for checks: ask the trading session for the gap ("taking game", "game back"), one holder at a time.
- **Installed on the mini, all GREEN against main 60e0628** (`installed-vs-main.sh`, 13 Dec 2026, 15:52): HelloCast 0.1.0, HelloForever 0.23.8, HelloLink 0.23.1.16, HelloTrade 0.4.40, reader 10f752b5 (#725). Install times: `plan/README.md`, Installed now.
- **Reader 10f752b5** reads the row and the trade area on the mini's 4K display set to look like 2560 x 1440 (the game draws 3840 pixels in a 5120 window, scale 4/3; #706, #725). Proved live at the 11:48 slot (`market.stripStored` at 11:48:49; `trade` in `/state` at 11:51:35).
- **Builds**: no build, suite or suite group on a Mac whose reader runs, except the build in the companion's build window (`docs/code-standards.md`, hard rule 13). The mini's reader runs, so CI on the pushed commit stands for the suite (rule 9), and the PR says so. A reader build for an install: `build-reader-mini.sh` in the build window, then the handshake.

## Open items

Each has its full record in `docs/handoff-history.md`, Open items, unless it is new. The roadmap ids (RA, PK) are the companion's draft roadmap of 13 Dec 2026.

- **The aura area** (`docs/specs/719.md`; RA4, PK1). The add-on half is live (HelloLink 0.23.1.16). The spec's order (section 9) is step 1's live measure (the bar's direction and scale, the grey and white levels, `plan/01` section 32) before step 2, the reader. A lane decision of 13 Dec 2026 changes it: step 2's code is built first, on captured frames, with the direction and the levels as constants that the measure sets later, because no combat capture can be made while the owner is away. Step 2's live check and step 3 still wait for the measure. The PR of step 2 records the divergence in `docs/plans/719.md`.
- **The plain fight values on the strip** (RA2; `docs/SECRETS.md` section 3; owner, 12 Dec 2026): target's target, dead, interact distance, threat state and per cent. Much is already on the strip: the threat section (id 14, `docs/STRIP.md` section 8) carries `mob` (whose unit the target's target is) and the threat state and per cent of the player, the pet and party1 to party4; the party section (id 13) carries dead and the interaction distances. The threat section is built only with the party section. Open: which values a solo player and pet lack, and the threat against the target; carry only that gap, then mark each `docs/SECRETS.md` row "Carried".
- **#489 and #449** (RA3): stats and auras per change, and fight records on the strip, for the simulator. After RA2's format.
- **#475** (RA5): on a display's stream `trade.why` gives the reason. On the window's stream it stays `null` when the stream gives no frame or the trade area does not decode (`docs/STRIP.md` section 10): only the last frame's `at` and a growing `age` show it.
- **Other display scales** (RA6, #416): 4/3 reads. At 1.25, 1.5 and 1.75 the finder's edges blend into digits of their own, so no finder is found (a known limit, `docs/STRIP.md` section 1; `reader/hellolink/tests/scaled.rs`).
- **#651's follow-ups** (RA7): the capture tool picks the game window by application name, not by process id; two P2s.
- **The capture service** (RA8): whether the reader may restart replayd itself on its "3 times in a row" hint is not decided. Until then a person may run `killall replayd` under the conditions in the history file (the mini's window stream, 9 Dec 2026), and the procedure in `tools/diagnostics/README.md`.
- **lua5.1 on the mini** (RA9): the mini has luajit only, so the suite's lua5.1 steps run on CI only.
- **Game checks that wait for a slot** (RA10, RA11): HelloTrade 0.4.39 (`plan/06` L49); HelloForever 0.23.8 (`plan/01` section 24); the 4K per-capture decode time (`docs/specs/414-strip.md` section 8).
- **Game checks that need combat** (PK1): the where probe in combat (#714, `plan/01` section 30); HelloLink 2.8.0 (`plan/05` section 30); the range probe (section 31); plates v2 (section 33); pulls v2 (section 34).
- **The healer's live boxes** (PK2): `plan/01` sections 26 and 27. They need a party.
- **Parked while the MacBook Pro is off** (PK3): #448, #395 point 2, the daily swap there.
- **Owner questions** (PK12): zstd or a database for closed combat logs (28 Nov 2026), and the level 1 test character's auction rule. With the owner away, this lane decides each by measurement and records it here as a lane decision, not an owner decision.
- **The ops scripts** (RA14): run them with `sh`; `build-reader-mini.sh`'s stop-at-UNTIL test fails under zsh.

## Next steps

1. Start-now items of the roadmap: RA2, RA4 (code on captured frames). RA1 (GREEN, above) and RA12 (this file) are done. RA13 needs no work: `LESSONS.md` has 15 entries (its first `###` heading is the entry template).
2. Then by trigger: RA3 after RA2; RA5, RA6, RA7, RA9 in that order; RA14.
3. At each install on the mini: the handshake (history file, the reader install handshake), `installed-vs-main.sh` after it, and the line "trade path changed: <what>" to the trading session's analysis lane.

## How the new session starts

1. Open Claude Code in `~/Coding/helloforever`, named `HelloForever`. Reply to the owner in Hong Kong Cantonese.
2. Read, in this order: the companion's handoff index; `AGENTS.md`; `LESSONS.md`; `docs/autonomy-ledger.md`; this file; `docs/owner-decisions.md`; the local memory index.
3. Check, and read each answer: `git fetch --prune && git status && gh pr list`; `sh tools/diagnostics/installed-vs-main.sh` (exit 0, all GREEN); the reader's `/state` (`curl -s -m 3 127.0.0.1:8787/state | grep -oE '"(condition|age)": [^,}]*'`: `live` and an `age` under about 1 s while the game runs, `waiting` with the game closed). The local skill `helloforever-ops` (`state.sh`) does the reader part in one call.
4. Tell the other lanes "HelloForever is live in this session". The old session of this lane stops acting.
5. Before you ask about a past decision, search `docs/owner-decisions.md`, then the transcripts (`owner-says.sh '<regex>'`, where the local instructions name it).
6. Carry on with Next steps. Keep this file current and short.

## Contacts

- **The app session** (the companion's lead): reader supervision, the install handshake, the build window, co-owner of the API, the roadmap.
- **The trading session** and its analysis lane: HelloTrade, the slots, the game gaps, "trade path changed".
- **The walk session**: movement, the falling flag, frames on demand (#377).
- **The simulator** (now the lead's subagents): `--pulls`, `--plates`, #489, #449.
- **The owner**: away; spend and deletion stay his. The lead session sends him one daily report.
