# 06 — HelloTrade: the work order (spec `docs/specs/414.md`, trade strip `docs/specs/414-strip.md`)

Written 1 Dec 2026 by the Trader lane (the trading session), which develops HelloTrade (owner, 30 Nov: "we do helloTrade
... Still in the helloforever set, but you'll be for the developing"). HelloForever owns the strip, the reader and
installs. The evidence behind each step: the trading session's notes (owner framing, live probe,
research). Delete this file when task 6 is done.

Rules for every task: no code before the spec is merged (owner: "go for spec, and ask codex review, before write
code"); validate a guess before the design leans on it, and a review finding before it gates (owner: "you need to
validate before gate"); live steps on the bank character only right after a slot's proof and finished 15 minutes before
the next slot (an auction visit starts Auctionator's autoscan, which would block the next scan).

| Task | What | Who | Needs | Done when |
|---|---|---|---|---|
| 0 | Merge the spec PR (#417): `414.md`, `414-strip.md`, this plan | Trader | a Codex review, its findings validated | merged on main |
| S | Trade strip measurements and encoding (`414-strip.md` sections 7–8) | HelloForever | task 0 | section 8 filled from measured numbers on both Macs; reviewed and merged |
| L | Live checks (below) | Trader, supervised, the bank character | task 0 for L1, L2, L5, L6 (with the probe addon); task 1 for L3, L4; task 2 for L7 | each result recorded in the trading session's notes and summarised on #414 |
| 1 | HelloTrade addon v1: commands, actions, channel monitor, SavedVariables log; offline tests with the client API fixture (`tests/fixtures/auction_api_16001.lua` from branch `hellotrade-v1` at `a391dab`) | Trader | task 0; L1 for `search` (else it stays `unsupported`) | tests pass in CI; one Codex review; merged |
| 2 | The trade strip encoder (`HelloTrade/Strip.lua`) and the reader's trade block | HelloForever (reader), Trader (encoder) | tasks S and 1 | the round-trip test passes; the reader exposes `trade` in `/state`; the acceptance of `414-strip.md` section 9 measured live (built and installed 1 Dec 2026: #431, #437, #438; measured on #414; the game's frame rate with the house open measured on 2 Dec 2026 (min 55.8, mean 57.3, #414); the largest area (4,000 squares at 9 bits, HelloTrade's defaults) was the one drawn in that minute; open: the paint time and the per-capture decode time at that size (only the frame rate and the reader's CPU were measured), a resize seen live) |
| 3 | The app side (the trading session, Rust): the command sender (types `/ht ...` only when the strip says the chat box is open), the trade block reader, decisions (gain gate, `vendor-refused.txt`, purse), the wedge recovery (`/logout`, Enter World), mail and vendor trips (Walker's trip API) | Trader | tasks 1 and 2 | the trading session's PRs merged with their own reviews |
| 4 | Install HelloTrade on the bank character's Mac | HelloForever (install rules: game closed, hashes checked) | tasks 1–3 | installed, hashes recorded |
| 5 | Supervised live trial: one slot, small amounts, every command type once | Trader with the owner's go | task 4 | a trial record with each command's result and the purse before and after |
| 6 | Unattended trading | Trader | task 5, every task L check recorded, the owner's go | the owner's word recorded in `docs/owner-decisions.md` (both repositories) |
| 7 | Retire Auctionator's autoscan on the bank character | Trader | the market store fed from the trade strip's scans at parity with Auctionator's (the companion's single market store) | the owner's decision |

## Task L: live checks (each one supervised, small amounts)

| # | Check | Why | Status (2 Dec 2026, #414) |
|---|---|---|---|
| L1 | An addon's own `SendSearchQuery` for a gear item key: from a key binding, from a slash command, and after a Blizzard browse of the same item; watch `AUCTION_HOUSE_THROTTLED_MESSAGE_SENT` | Probe 7: sent nothing from a slash command; gear search needs it (414 section 6, `search`) | From a slash command: sent after a client browse of the same item (11:24, `ok` with listings), not sent without one (10:56); a key binding untested |
| L2 | A price change between start and confirm (a level bought by another player first): the confirm fails, purse unchanged | Owner fact O1, not yet seen live | Closed on the owner's word: "No need to proof, i'll confirm you, won't deduct, just fail to buy." (2 Dec 14:14) |
| L3 | `/ht <seq> buy id qty max` end to end, typed by the app: confirm in the price event; `over` when the quote is above max | 414 section 6 | Passed typed by hand (13:55: quote 4 c, `ok`, purse −4 c); typed by the app and `over` not yet seen; a first try answered `bad` on an item key not yet cached |
| L4 | The channel monitor in normal use: no false `wedged` across a full slot with Auctionator's and HelloForever's own requests | 414 section 9 | Passed across the 11:18 slot: no `wedged` |
| L5 | Gold from another player in the mail: the client's Accept dialog, clicked by the app through its own `mail` command and the header flag's `seq`; a prompt left from an ended `mail` command is not clicked | 414 `mail` | The owner: "I can do that, probably send 10s or 1g" (2 Dec 14:14); a time to agree |
| L6 | `sell` of an item the vendor refuses (Blinding Powder): reported, nothing sold | 414 `sell` | The owner, 2 Dec: buy one Blinding Powder, check the refusal, then list it on the house below the going price ("the worst case 100% loss is acceptable") |
| L7 | The real encoder's paint cost and the game's frame rate with the house open | `414-strip.md` section 7 | The frame-rate target met: min 55.8, mean 57.3 fps at 4,000 squares, house open (03:23-03:25); the encoder's paint cost is still to measure |

Do not hand-make auction requests with `/run` (it wedged the channel on 30 Nov 23:44). If the channel wedges, recover
with `/logout` and Enter World.
