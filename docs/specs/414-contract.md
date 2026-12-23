# Spec: #414 HelloTrade's contract table (results, whys, limits)

On 6 Dec 2026 the owner asked the trading session and this lane to redesign the trade automation together, so that it
holds over time and is not patched after each incident. A reader of the trade strip met results and whys live that it
had no rule for (why 2, 35, 36, 37). The cause: the contract was spread over sections 6 to 15 of `docs/specs/414.md`,
and each why was a bare number at its call site. This file and two tables put the contract in one place:

- `docs/specs/414-contract.tsv`: one row for each outcome a command can end in, by verb, result and why.
- `docs/specs/414-limits.tsv`: each named wait and limit, with its value and what it bounds.
- `tests/hellotrade_contract_test.lua` (CI): the tables against `HelloTrade/HelloTrade.lua`,
  `HelloTrade/Strip.lua` and `HelloForever/Snapshot.lua`.

**The rule.** A PR that adds, removes or changes a result, a why, a message kind or a named limit changes the tables
in the same PR. The test fails when they drift: a why the code can send that the table lacks, a why in the table that
the code never sends, a result code or a message kind that the strip does not have, a limit whose value differs from
the code's constant. Where the code and the spec disagree, the table holds the code's behaviour, and the disagreement
is listed below until the spec is decided.

## 1. How to read `414-contract.tsv`

Tab-separated, UTF-8, a header line, 15 columns. Parse by the header's names: a later column may be added.

| Column | Meaning |
|---|---|
| `verb` | The slash-command verb; `*` for the common rules (bad, off, pending, a repeated `seq`). |
| `verb_code` | The `not done` verb number (14.4: 1 post, 2 unpost, 3 buy, 4 bag, 5 search, 6 price, 7 empty, 8 send, 9 vendor, 10 mail, 11 destroy); `-` for none. |
| `result`, `result_code` | The result's name (section 7) and its code in the strip header (414-strip section 8). `*` and `-`: a message that comes inside a command at any end (`sell`'s per-slot `refused`). |
| `why` | The why number, or `-`. |
| `message_kind` | The strip message kinds the outcome posts, joined by `+` (1 result, 7 refused, 11 not done, and so on: 414-strip section 8). A kind with `?` can come zero or more times (a search's listings, a mail's invoices and takes, a sale's `sold` and `refused`); a kind with no `?` always comes. |
| `purse`, `bags`, `inbox`, `auctions`, `owned` | What the outcome can change: `none` (nothing that changes it was called), `may`, `yes`; a `+` or `-` gives the expected sign. `owned` is a snapshot made by this command; passive snapshots (`seq` 0) can come at any time. |
| `maybe_done` | `y` where sections 8, 14.5 or 15.19 tell the app to treat the outcome as maybe done, and where this table is stricter (below). |
| `resend` | `y`: the app may send the same command again at once. `n`: a result still follows, or the state may have changed. A row with any state cell not `none` is `n`; the test checks it. Then the app reads money, bags, the inbox and the owned list first. After that read, it never sends a `buy`, `bid`, `post`, `unpost`, `send` or `destroy` again for the same row (sections 6, 8, 14.5, 15.19). A new command is a new decision. A plain `mail`, `mail item` or `mail money` may run again. It takes what is left. A `mail first N` stays unresolved after any take: N counts calls, and the strip does not give that count. Its why 35 comes before any take, so that one may be sent again. |
| `section` | The 414 section that defines the row. |
| `meaning` | One sentence, at most 120 characters. |

`(recorded)` with `1-16`: a repeated `seq` of a command that ended, answered with its recorded result and not run.
A `/reload`, a logout or a disconnect gives no result, so it has no row (section 8, last column): for a buy after its
confirm, a bid, a post, an unpost or a send, the app treats it as maybe done and never sends it again.

**The reader's key.** A reader tells two outcomes apart only by what the strip shows: the verb (by its `seq`), the
result, the why and the messages that always come. Rows with the same verb, result, why and required kinds are one
row (the test checks it), with the stricter state, `maybe_done` and `resend` of the cases it covers. A quote message
stays at least 10 frames and goes when newer messages need the reserve, and a repeated `seq` gives the result with no quote. So a reader cannot be sure that no quote
came: every `buy failed` and `buy noanswer` row is maybe done.

**Where the table is stricter than the spec.** An event that names no request can come from a person's action or
another add-on, so these rows are maybe done, with the state that may have changed:

- `bid failed`: `AUCTION_HOUSE_SHOW_ERROR` names no request (section 8 says this of a post and an unpost).
- `buy ok`: `COMMODITY_PURCHASE_SUCCEEDED` names no request, and the result's units are the quote's. Its total is
  the purse's fall since the confirm (HelloTrade 0.4.40; the quote's total only when the purse shows no fall in `PAID_WAIT`, 10 s,
  414 section 6, "The total paid"). The app settles it by the purse and the mail. A reader can miss the quote, so `buy ok` is one row:
  the result's units tell a purchase (over 0) from an `upto` with nothing to buy (0).
- `buy failed` and `buy noanswer` before the quote: a reader that may have missed the quote cannot tell them from the
  same results after the confirm.
- `buy failed` after the confirm: `COMMODITY_PURCHASE_FAILED` names no request. O1 says such a
  failure costs nothing; that is not proven live.
- `sell` why 1: the sale's proof did not come in time, or the vendor refused an item; the sale may still have been
  made.
- `send` refused why 30 and failed why 14, 23, 24, 34: pieces may have left the bags (the draft or the cursor) before
  the failure; the code tries to clear the draft, and does not check that it did.
- `destroy failed`: a read can raise before the call, or the proof fails after it; the strip shows both the same.
- `mail taken` item rows (kind 5): a bag rise names no mail, so a row's sender kind is the kind of the mail taken
  last before the read that saw it. Since HelloTrade 0.4.39 the next take waits for all of the last take's units
  (`MAIL_SETTLE` after the client was last busy, `MAIL_TAKE_MAX` in all; 414 section 15.18). Units that show only
  after that bound carry the next take's kind, and so do units that show after a rise of the same id from another
  source filled the count (the next take then starts early). A reader cannot tell such a row from a row of the next mail's own item
  with the same id, or from a rise of another source: a kind 3 item row is not proof of a returned auction.

## 2. Why numbers

Two namespaces carry a why: kind 11 `not done` (with a verb) and kind 7 `refused` (no verb). They overlap at 1, 2
and 3 with different meanings. Kind 22 `mail left` (414 section 15.21) carries a why of its own, in its own field: 1 a mail was left for room, 2 the cap of `mail first N`, 3 another cause; it is not in the table below.
Kind 23 `mail row` (414 section 15.22, `mail list`) carries no why.

| Why | Kind | Meaning | Verbs (code) |
|---|---|---|---|
| 1 | 11 | Too few in the bags (post); the item is not in the bags (bag) | post, bag |
| 1 | 7 | The vendor refused it (code: also no sale proven in 1 s, section 4, item 3) | sell |
| 2 | 11 | The client will not sell it (`IsSellItemValid` false) | post |
| 2 | 7 | It has no value (`hasNoValue`) | sell |
| 3 | 11 | Not a commodity; for post also commodity status 0, not known (15.10) | buy, search, price, post |
| 3 | 7 | The slot (item, or key for the key form) changed before the sale | sell |
| 4 | 11 | The client asks for a confirmation | post |
| 5 | 11 | No deposit figure | post |
| 6 | 11 | Not an active auction in the newest snapshot | unpost |
| 7 | 11 | The client cannot cancel it | unpost |
| 8 | 11 | The server's error (error field: `AuctionHouseError` + 1, or 255) | post, unpost |
| 9 | 11 | No item key info | buy |
| 10 | 11 | No empty bag slot | bag |
| 11 | 11 | In combat | bag, empty, send, destroy |
| 12 | 11 | Not a bag | bag |
| 13 | 11 | The cursor holds an item | bag, empty, send, destroy |
| 14 | 11 | Two meanings: the GUID is blank (before any call), or the cursor did not get it (after the pickup) | bag, empty, send, destroy |
| 15 | 11 | `buy ... upto` with no commodity results held | buy |
| 16 | 11 | The bag slot holds a bag | bag |
| 17 | 11 | No place in another general bag | empty |
| 18 | 11 | The bag's first item is locked | empty |
| 19 | 11 | No bag in that slot | empty |
| 20 | 11 | Below the vendor price, or that price not known | post (item path) |
| 21 | 11 | No unlocked piece with that key | post (item path) |
| 22 | 11 | The place (bag slot or empty slot) filled during the pickup | bag, empty |
| 23 | 11 | The client raised | bag, empty, send (failed before `SendMail`, noanswer inside it), vendor |
| 24 | 11 | The put-down did not take | bag, empty, send |
| 25 | 11 | The end did not see the move or the proof (bag, empty: the move; send: no proof, noanswer; vendor: no merchant in 8 s, 3 s before 0.4.45) | bag, empty, send, vendor |
| 26 | 11 | The client asks to bind the bag | bag |
| 27 | 11 | Gear-form search of a commodity | search |
| 28 | 7 | No unlocked piece of that key | send |
| 29 | 7 | A bound piece | send |
| 30 | 7 | Money and postage above the purse | send |
| 31 | 7 | No vendor option | vendor |
| 32 | 11 | The client asked a person to confirm the send | send |
| 33 | 7 | A draft in the send form | send |
| 34 | 11 | An attachment slot does not show its piece | send |
| 35 | 11 | No inbox update in 15 s and an empty inbox | mail |
| 36 | 11 | The client does not hold the item's data | search, price (destroy in 0.4.32 only; the code no longer gives it for destroy) |
| 37 | 11 | The stack has a vendor value | destroy |
| 38 | 11 | No unlocked stack of exactly that key and count | destroy |
| 39 | 11 | A take showed no effect (no item of its own in the bags, no money off the mail, no Accept cancelled or seen) within 5 s after the client was last free, and 75 s after the take at most | mail |

Unused: none. Every number 1 to 39 is emitted by the current code (36 not for destroy).

Reused with two meanings: 1, 2 and 3 (kind 7 against kind 11); 14 (blank GUID against cursor not given the thing,
both kind 11, same verbs); 3 inside kind 11 (not a commodity against status 0, not known, for post); 25 (a move not
seen, against a proof not seen, against no merchant); 23 and 25 end `failed` for bag, empty and vendor, but 23, 25
and 32 end `noanswer` for send after `SendMail`. The app must key a why by (kind, verb, why, result), never by the
number alone.

Results reused with a second meaning (spec-defined): `none` for `cached` (not cached; section 7: a cancel with
nothing running); `noanswer` for `ownkeys` (list not whole, at once), `send` (5 s) and `mail` why 35 (15 s) and why 39 (5 s after a take)
(section 7: no answer in 10 s).

## 3. Limits (`414-limits.tsv`)

Columns: `name` (the constant in the code), `file`, `value`, `unit`, `bounds`, `section`. The test reads each
constant's value from its `local` line in its file. A reader's own wait for an answer is the limit plus a margin.
The scan's list time is a spread, not a limit: measure it from `HelloForeverDB.auctionVisits` (on 6 Dec 2026 15 to
16 s after the request, 35 s once; before scan fast 53 to 95 s).

Still to do (no change in this PR): `WAIT` bounds five things and `MAIL_SETTLE` three; each is to become one
constant a purpose. These waits are bare numbers still: the scan request's 2 s after the open
(`HelloForever/Snapshot.lua`, `ns.After(2, ...)`), the frame-rate sampler's 1 s, a day's 86,400 s for a mail's days
left, and the owned row's time-left bands (1,800, 7,200, 43,200 s).

## 4. Where the code and the spec disagree

The table holds the code's behaviour. Each item is open until the spec is decided. Line numbers are those of
`HelloTrade/HelloTrade.lua` at commit 923f368.

1. **`pending` is the first answer of a command that goes on running.** `run()` L1781-1782 reports a verb's
   `"pending"` return as a `result` message and header result 15. A verb that ends in its own call (a refused `send`,
   `vendor`, `post` or `unpost`, for one) gives its end result instead. 414-strip section 8 defines 15 only as "the answer to a
   repeated `seq` whose command still runs"; 414 section 7 has no `pending`. The tests expect it
   (`tests/hellotrade_040_test.lua` L94). An app that takes any `result` message as final reads 15 as the end.
2. **`pending` for a command that no longer runs.** `run()` L1770 stores `pending` before the verb runs; a
   `/reload` that cuts the command leaves it, so a repeated `seq` answers 15 for ever (in the window of 1,024), and
   `ADDON_LOADED` L1795-1796 puts that `pending` in the header after the load. 15.17 accepts it ("the saved result
   stays `pending`"); 414-strip section 8 says 15 means "still runs".
3. **`sell` why 1 also means "no sale proven".** `settle()` L393-408 posts `refused` why 1 when the slot has not
   changed with a purse rise within `SALE_WAIT` (1 s), and at a cancel (`force`, L430). The check reads the proof
   first, so a sale already proven is `sold`. 414-strip section 8 kind 7: "1 the vendor refused it"; 414 section 6
   `sell`: a refused item is reported from `UI_ERROR_MESSAGE`. A sale that the client completes after the check is
   reported as why 1.
4. **A person's Accept dialog pauses `mail`.** `mailTick()` L945-950 waits on `S.mailMoney`, which L2068 sets for any
   dialog it can follow, also a person's (`mailSeq` 0; with the Accept hook refused, no flag is set); the wait can end the command `failed` at 60 s. Section 6 `mail`: a person's
   dialog "its Accept or cancel changes nothing for the running command", but also "the ticker waits while it is
   shown". The spec says both; the code waits on every dialog. This is a spec
   ambiguity, not a contradiction.
5. **`buy`, `bid`, `search`, `price` are `busy` while any command runs.** `needAuction()` L637-641 answers `busy`
   when `cmd or req`. Section 6 (buy, bid, search) and 15.7 (price) say "nothing in flight"; section 8 says a command
   "meeting one in flight answers busy". A running `mail`, `sell` or `bag` (no request in flight) blocks them. 14.3
   says "no command running and no request in flight" for post, owned and unpost, so those agree.
6. **`strip` answers in mode off and takes a `seq`.** `run()` L1760 and L1780 exempt `strip` with `mode` and
   `cancel`. Section 4: "commands other than `mode` and `cancel` answer `off`". 414-strip section 8: strip settings
   take "no `seq`, not app commands" (the code records a `seq` when one is given).
7. **`destroy` cancelled.** 15.20: "`cancel` and mode off end it `cancelled` with no result of its own"; section 8's
   destroy row: `cancelled`. `stop()` L520-528 reports `cancelled` for the destroy's own `seq` (as section 8).
8. **Section 7's result list is narrower than the code (spec internal, the code follows 15.x).** `refused` is not
   listed for `price` (L1306, L1308, L1316) or `destroy` (L1408-1423); `late` is listed for confirm, bid, post and
   unpost only, but `send` gives it too (phase `money`, L1591; 15.19 and section 8 agree); `busy` is "another auction
   request in flight", but the local verbs that check for a running command use it too; `noanswer` is "no answer in 10 s"; see section 2's last paragraph.
   Section 8's list of running commands omits `destroy`, though its table has a `destroy` row.
9. **No 15-digit limit on three forms.** `bid` `nums(a, 2)` L1238, the gear `search` `nums(a, 3)` L1288 and the
   one-number `sell` `nums(a, 1)` L1532 (which also takes item id 0) have no digit limit (the table's rows say so). Most other numbers have a
   15-digit limit (section 6, 14.3, 15.1); `empty` takes one digit, and `strip squares` takes a range of values. The
   spec does not state a limit for these three, so this is a gap, not a contradiction.

## 5. Rows not decided

1. `sell`'s per-slot `refused` whys (1, 2, 3) come inside a command that can end `ok`, `closed` or `cancelled`; the
   table gives them result `*` (any end).
2. A Lua error inside a ticker: `AutoLootMailItem` raising (L1022-1024, re-raised) and `UseContainerItem` (L1058,
   not protected) error in a `C_Timer` callback. Whether the client runs the ticker again after an error is in
   neither the code nor the spec, so the outcome is not known. No row.
3. Restricted or query calls that raise in the slash command (`StartCommoditiesPurchase` L1234, `PlaceBid` L1247,
   `QueryOwnedAuctions` L1730, the post or unpost call re-raised at L812, `SendSearchQuery` L751): the handler errors
   after `cmd` and `req` are set, so no `pending` is reported; the command ends by its 10 s (`noanswer`) or its
   look. The `noanswer` rows cover the end; the missing first answer is not a row.
4. `buy ok` and `bid ok` set `inbox` may+ and `bags` none. The spec gives no rule. 15.16 records live that a
   purchase's items came by mail. D2 records two observations: one live bid, and later a mail with the same item id.
   The mail names no auction, so the link between them is open.
5. `post refused` why 4 is `maybe_done` y: section 8 says every result of a post whose call was made is maybe done;
   14.4 names only `ok`, `failed` and `noanswer`.
6. `mail noanswer` after a pending client mail call (no why): takes may have happened. No spec rule on maybe done;
   marked n. Resend is n until the bags and the inbox are read (section 1).
7. `buy`, `bid`, `send` and `destroy` `ok`: resend n. The action may have been made; another is a new decision.
8. `destroy failed` and `destroy cancelled`: maybe done (section 8: "the stack may be gone"), resend n. A new
   `destroy` can find another stack with the same key and count.
9. A `/reload`, logout or disconnect gives no result (section 8, last column), so no row; for a buy after its
   confirm, a bid, a post, an unpost or a send it is maybe done and never sent again.
10. `mail ok` with `stop` "cod" or "full": the strip has no stop field, so the table has one `mail ok` row. From
    HelloTrade 0.4.44 "full" means a mail was left for room and the command went on; the app tells the cases apart by
    the `mail left` message before the result (414 section 15.21: why 1 room, 2 the cap, 3 another cause).
11. `cancel` during a `mail` whose mailbox closed: the mail ends `closed` (L424) but the cancel's own answer is
    `cancelled` (L527-528). Both are in the table; the pair is not one row.
12. `owned busy` for a command's snapshot that waits: `H.commandWaits()` is in `Strip.lua` L259 and was not traced
    in full.
