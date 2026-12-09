# The auction scan's time at a trading slot: a study

Date: 9 Dec 2026. Status: research only. Nothing in the add-ons, the reader or a machine changed for it.

The owner asked for it: "i don't expect we can speed up the scan but it's worthy for a study". The trading slots are
at :18 and :48 on the MacBook Pro. The trading session reports that a scan takes about 50 to 90 s.

## Summary

- The scan is HelloForever's replicate scan (`HelloForever/Snapshot.lua`, section 7). A visit makes one
  `C_AuctionHouse.ReplicateItems()` request when 900 s have passed since the last recorded call. If no list event
  comes in 30 s, it makes one retry, which skips that check. At the first list event, it reads the list that is
  visible then. Whether that list is whole is not measured. HelloTrade cuts the scan into chunks for the trade strip
  (`HelloTrade/Strip.lua`). So it is already a getAll-style scan. It has no pages.
- The trading session's `scan_s` runs from its interact key to its "scan complete". Over 85 slots (6 to 9 Dec), its
  median was 35.6 s. Its range was 25 to 168 s. From 18:00 to 23:59 the median was 103 s.
- Request to save took 13 to 156 s. This interval holds the server's wait and the client's read of the list. Its
  median share of `scan_s` was 65 % (51 to 93 %), and it holds nearly all of the spread. It grows with the house's
  listing count, and it is longer in the evening.
- The rest of `scan_s` was 10.5 to 15.5 s (median 12.5 s). It holds about 2 s to the request, about 6 s to send the
  scan on the strip, and the trading session's own 5 s settle.
- The server's share of request to save is not separated for the 85 slots. For 9 slots with a whole visit record,
  the read (first list to save) took 1 to 2 s, in whole seconds.
- No option in this study is shown to shorten request to save. Option D (an earlier visit) hides it, but that is a
  slot-time decision for the owner. Option E (the browse results that the client already gets) is the one option
  worth more study. Its first step uses existing records only (section 4).

## 1. Where the time goes, measured

### 1.1 The steps and where each is recorded

| Step | What happens | Record | Clock |
|---|---|---|---|
| Slot key | The trading session's first key at :18:00 or :48:00 | The trading session's action log (`pressed`) | The Mac's |
| Interact | The trading session's interact key on the auctioneer, about 3 s later | The action log: `t` less `scan_s` on the `scan_end` line | The Mac's |
| House open | `AUCTION_HOUSE_SHOW` | `HelloForeverDB.auctionVisits[i].opened`; HelloTrade's log (`house open`, whole seconds) | Server; the Mac's |
| Request | `ReplicateItems()`, 2 s after the open (scan fast, 0.23.2) | `auctionVisits[i].asked`; `HelloForeverDB.auction.asked`; the market store's depth copy | Server |
| Retry | A second request when no list came in 30 s (0.23.5) | `auctionVisits[i].retried` | Server |
| First list | The first `REPLICATE_ITEM_LIST_UPDATE` after the request; the read starts | `auctionVisits[i].listed`, `read`, `n` | Server |
| Save | The read ends; the scan is saved | `auctionVisits[i].saved` = `HelloForeverDB.auction.at` = the scan id in the strip header | Server |
| Last chunk | The reader holds every chunk of the scan | The reader's `Scan.at` (`reader/hellolink/src/trade_state.rs`), served in `/trade/scan` and `/state`; the market store's strip copy keeps it (one file a scan id, field `at`) | The Mac's |
| Scan end | The trading session sees the complete scan, waits its settle (5 s) and records the end | The action log: `scan_end`, `scan_s` | The Mac's |

Notes on the records:

- `auctionVisits` keeps the last 8 visits of an account. About half of them are the orders' visit 2 min after the
  slot. The 15-minute gate skips that visit's request (`skip` `gate`). So the full split exists only for the last 4
  or 5 slots of each machine.
- For older slots this study joins three records by the scan id. The market store's depth copies give `asked`, `at`
  and `listings`. Its strip copies give `at` of the last chunk. The action log gives `scan_s`.
- The server's clock and the Mac's clock differ by about 1 s. (The open was 10:18:02 by the server and 10:18:03 in
  HelloTrade's log.) So a step from a server time to a Mac time has an error of 1 to 2 s.
- The scan has no pages. Each chunk's time is not measured. The reader's records
  (`~/Library/Application Support/HelloLink/records/`) keep HelloLink's frames only, not the trade strip's chunks.
  One record line per chunk in the reader (scan id, cut, index, time) would measure it.
- The chunk count of a cut is in the strip header. The live `/state` shows it (`trade.scan`: `scan id`, `cut`,
  `chunks`, `have`). No historical record keeps it: not the strip copies, not the depth copies, not the action log.
- Whether the list is whole at the first list event is not measured. The read takes `GetNumReplicateItems()` at that
  event and saves that count. A visit raises 10,000 to 19,000 list events in all (`lists`). The count at the save and
  at the close (as `nEnd` does for a request that was never read) would measure it.

**How the join picks a completion.** A new UI session can send a saved scan again, and the reader then gives it a
new `Scan.at` (`docs/specs/414-strip.md`, section 8, "The scan with mode off"). The market store writes a strip copy
once for each scan id: at the first complete scan that it can prove, and never again for that id. So the copy's
`at` is the first completion that the market store saw, which is not always the original visit's.

- For all 85 slots in section 1.3, the copy's `at` came 5.0 to 6.1 s before `scan_end`. That gap is the trading
  session's 5 s settle after the completion that it saw. So in these slots the copy's `at` is the completion of the
  slot's own visit.
- The 6 Dec 14:48 slot is not among them. Its interact was at 14:48:00. Its scan was saved at 14:49:02. The trading
  session's wait ended `timeout` at 14:51:31, and at a timeout the trading session reloads the UI. The copy's `at`
  is 14:51:44, 13 s after the timeout and 162 s after the save. So that `at` is most likely the new UI session's
  resend, not the original visit's completion. The original visit's completion is not in any record. Its cause is
  not measured here.

### 1.2 Nine slots step by step

Times are seconds after the request. "Wait" is from the request to the first list. "Read" is from the first list to
the save. "Send" is from the save to the last chunk. "Settle" is from the last chunk to the scan end.

| Machine, slot | Interact | Open | Request | Retry | Wait | Read | Send | Settle | `scan_s` | Listings |
|---|---|---|---|---|---|---|---|---|---|---|
| MacBook Pro, 9 Dec 08:48 | 08:48:06.6 | 08:48:05 | 08:48:07 | none | 18 | 1 | 6.3 | 5.1 | 30.8 | 206,447 |
| MacBook Pro, 9 Dec 09:18 | 09:18:08.9 | 09:18:08 | 09:18:10 | none | 15 | 1 | 6.6 | 5.0 | 28.7 | 212,825 |
| MacBook Pro, 9 Dec 09:48 | 09:48:03.1 | 09:48:03 | 09:48:05 | none | 25 | 1 | 5.5 | 5.1 | 38.5 | 221,617 |
| MacBook Pro, 9 Dec 10:18 | 10:18:03.6 | 10:18:02 | 10:18:04 | none | 25 | 2 | 5.9 | 5.1 | 38.4 | 233,336 |
| mini, 7 Dec 19:18 | 19:18:07.8 | 19:18:08 | 19:18:10 | +30 | 53 | 1 | 6.4 | 5.7 | 68.3 | 373,840 |
| mini, 7 Dec 19:48 | 19:48:04.8 | 19:48:04 | 19:48:06 | +30 | 54 | 1 | 6.6 | 5.3 | 68.1 | 387,862 |
| mini, 7 Dec 20:18 | 20:18:09.5 | 20:18:10 | 20:18:11 | +30 | 124 | 2 | 6.4 | 5.3 | 139.2 | 401,396 |
| mini, 7 Dec 21:48 | 21:48:05.5 | 21:48:05 | 21:48:07 | +30 | 104 | 2 | 5.5 | 6.1 | 119.0 | 418,372 |
| mini, 7 Dec 22:18 | not recorded | 22:18:12 | 22:18:14 | +30 | 101 | 2 | 6.5 | not recorded | not recorded | 420,263 |

Sources:

- `auctionVisits` in each machine's HelloForever save: the open, the request, the retry, the first list, the save
  and the listings.
- The market store's strip copies: the last chunk.
- The action log: the interact and `scan_s`.

The mini's 22:18 slot has no `scan_end` line. The trading session stopped at 22:20:09 for another reason. (Its log
says that it had no reader.)

The 10:18 slot of 9 Dec in full (scan id 1796811511):

- 10:18:00.08: the slot key (action log).
- 10:18:03.55: the interact key (action log).
- 10:18:02: the house open (server time, `auctionVisits`).
- 10:18:04: the request (server time).
- 10:18:04 to 10:18:33: HelloTrade's log has 40 throttled sends. Their mean gap was 0.74 s (0.61 to 1.61 s). After
  each send, the next logged response came 0.1 to 0.3 s later. No send was queued or dropped. This log stops 30 s
  after the open (section 2.1).
- 10:18:29: the first list. It held 233,336 listings.
- 10:18:31: the save. Scan id 1796811511. The read took 5 frames and 969 ms of the client's CPU clock.
- 10:18:36.886: the last chunk at the reader (strip copy `at` 1796811516.886).
- 10:18:41.99: `scan_end` `complete`, `scan_s` 38.4.
- 10:18:42: the house closed.
- 10:20:13: the orders' visit opened (HelloTrade's log). The gate skipped its request.

### 1.3 Eighty-five slots on the MacBook Pro

These are all complete slots with scan fast on, from 6 Dec 00:18 to 9 Dec 10:18. (The MacBook Pro was paused on
7 Dec.) Sources: the action log, the depth copies and the strip copies, joined by scan id.

| Part | Min | Median | 90th % | Max |
|---|---|---|---|---|
| `scan_s` (interact to scan end) | 25.3 | 35.6 | 60.9 | 168.0 |
| Interact to request | 0 | 0 | 1 | 2 |
| Request to save (server wait and client read) | 13 | 23 | 50 | 156 |
| Save to last chunk (send) | 4.4 | 6.0 | 6.6 | 9.3 |
| Last chunk to scan end (settle) | 5.0 | 5.3 | 5.9 | 6.1 |
| `scan_s` less request to save | 10.5 | 12.5 | 15.5 | 15.5 |

"Interact to request" mixes the two clocks. The code asks 2 s after the open. The median share of request to save
in `scan_s` was 65 % (51 to 93 %).

By the time of day (medians, with the range of request to save):

| Slots | Count | Request to save | `scan_s` |
|---|---|---|---|
| 00:00 to 05:59 | 26 | 24 s (16 to 41) | 36.2 s |
| 06:00 to 11:59 | 30 | 18 s (13 to 27) | 29.9 s |
| 12:00 to 17:59 | 20 | 27 s (19 to 131) | 39.0 s |
| 18:00 to 23:59 | 9 | 89 s (40 to 156) | 103.2 s |

By the listing count:

| Listings | Count | Request to save |
|---|---|---|
| 150,000 to 249,999 | 28 | 13 to 27 s |
| 250,000 to 299,999 | 19 | 17 to 25 s |
| 300,000 to 349,999 | 16 | 23 to 40 s |
| 350,000 to 399,999 | 14 | 25 to 131 s |
| 400,000 and more | 8 | 40 to 156 s |

The count alone does not set the time. Both slots had about 401,000 listings. Request to save took 41 s in the
6 Dec 00:18 slot. It took 156 s in the 8 Dec 20:18 slot.

Earlier and failed slots:

- Before scan fast, there were 59 complete slots (4 Dec 11:18 to 5 Dec 23:48). The request came 18 to 69 s after the
  interact (median 54 s). That was the wait for the browse to go quiet. Request to save took 20 to 103 s (median
  30 s). The median `scan_s` was 95.6 s (80.3 s at the 10th %, 137.4 s at the 90th %).
- HelloForever 0.23.2 removed the wait before the request. That era, with today's evening slots, is most likely where
  "50 to 90 s" comes from.
- Since scan fast, 3 of 88 slots ended `timeout` (210 s). In the 6 Dec 06:18 and 08:48 slots,
  `AUCTION_HOUSE_SHOW_ERROR` 10 came at the request (HelloForever 0.23.5's history). The 6 Dec 14:48 slot is in the
  join note above.

## 2. The server's limits as observed

### 2.1 What the live records show

- **Request to save.** 13 to 156 s on the MacBook Pro (85 slots). On the mini on the evening of 7 Dec, the request
  to the first list took 53 to 124 s. The time grows with the listing count. It is longest from 18:00 to 23:59
  (section 1.3).
- **The retry.** On the mini on 7 Dec, no list came within 30 s of any of the 5 requests. So each visit asked again.
  The list came 23 to 94 s after the retry. Which request the list answers is not known.
- Group the slots by the loaded version. HelloForever 0.23.5 (the retry) reached the MacBook Pro's `.lua` at
  09:30:17 on 6 Dec and loads at the trading session's next UI reload (`plan/README.md`). So the 6 Dec 15:18 and
  15:48 slots most likely ran with the retry. Their `retried` records are overwritten, so this is not proven.
  - With no retry code (5 Dec 20:48 to 23:48, scan fast off): request to save took 44 to 103 s, at 387,000 to
    410,000 listings.
  - With the retry code (8 Dec 18:48 to 22:18): request to save took 67 to 156 s, at 367,000 to 410,000 listings.
  - These groups differ in the day and in scan fast too. So the records do not show whether the retry lengthens
    the wait.
- **The read.** From the first list to the save took 1 to 2 s, in whole seconds. That is 4 to 8 frames and 801 to
  1,590 ms of the client's CPU clock, for 206,000 to 420,000 listings (`frames`, `ms`). The CPU clock counts only the
  read frames. The final build and save of the scan (`saveDepth`) are outside it.
- **Throttled traffic at the open.** HelloTrade's house-open log writes the channel's events only for 30 s after
  each open (`docs/specs/414.md`, "The house-open log"). It writes no request id, and no `_SYSTEM_READY` outside a
  probe window. In 5 slot visits whose window is whole, it shows 35 to 40 sends. Their mean gap was 0.74 s at 10:18
  on 9 Dec. A response follows each send by 0.1 to 0.3 s, if they pair in order. The log cannot pair them for sure.
- The traffic does not end with that window. HelloForever counts the sends from the request to the close
  (`throttle.sent`). That count was 40 to 51 in the MacBook Pro's visits on 9 Dec, which closed 28 to 40 s after the
  open. It was 62 to 70 in the mini's visits on 7 Dec, which stayed open 67 to 155 s. So the end of the traffic is
  not measured.
- The log names no sender. Auctionator is on for the trading character. Its saved settings have `autoscan_2` true,
  `autoscan_interval` 15 and `replicate_scan_3` false (an Auctionator save in the market store's copies). And
  `plan/06-hellotrade.md` says that a house visit starts its autoscan. So the sender is most likely Auctionator's
  browse autoscan. This is not proven.
- **The channel's pace, one sample window.** Inside a probe window (9 Dec 09:21, 6 samples), `_SYSTEM_READY` came
  0.50 to 0.53 s after each response. That is what was observed. The channel's limit is not measured.
- **Commodity and item queries.** A commodity search (`SendSearchQuery` for a commodity key) gave
  `COMMODITY_SEARCH_RESULTS_UPDATED` 0.17 and 0.23 s after the send (2 samples, 9 Dec 09:21). A gear search from
  addon code was sent only after a client browse of the same item (`plan/06` L1). The replicate list holds both kinds
  in one list.
- **Errors.** In 3 slots on 5 and 6 Dec, `AUCTION_HOUSE_SHOW_ERROR` 10 (`DatabaseError`) came near the request
  (HelloForever 0.23.5's history). The history confirms no list event for 2 of them (5 Dec 23:18 and 6 Dec 08:48).
  For the third (6 Dec 06:18), it does not say. One request that is never answered wedges the channel until a logout
  (414 P7).

### 2.2 What the client code and its documentation say

These are only what the client does, from the client source and our code:

- `ReplicateItems()` takes no argument. The list is read with `GetNumReplicateItems()` and `GetReplicateItemInfo(i)`.
  `Snapshot.lua` uses the count, the buyout and the item id. This client API has no partial or filtered replicate
  request.
- The client API documentation lists a limit of 100 `SendSearchQuery` calls a minute (414 D1). The real limit on
  this client and server is not measured. Its results come in
  `COMMODITY_SEARCH_RESULTS_UPDATED` or `ITEM_SEARCH_RESULTS_UPDATED` (414 D2).
- The browse API (`SendBrowseQuery`, `GetBrowseResults`) gives one row for each item key. A row has the item key, a
  total quantity and a minimum price. It has no price levels. (The client's generated API documentation, `forever`
  branch, `AuctionHouseDocumentation.lua`.) No code here reads it.
- `ReplicateItems` and `SendSearchQuery` have no `HasRestrictions` (414 D1).

### 2.3 The 15-minute gate

As the code has it (`Snapshot.lua`, `askDepth` and `retryDepth`):

- A visit's first call is gated. It goes only when 900 s have passed since `HelloForeverDB.auctionAsked`, the last
  recorded call.
- The retry, 30 s after the first call, does not check the gate. It goes when no list event has come and the house
  is still open, once a visit.
- Both calls set `auctionAsked`. So the next visit's gate counts from the retry when there was one.

The server's side:

- `Snapshot.lua` (`AH_GATE`) says that the server's own gate is 15 min. HelloForever's first calls are always at
  least 900 s after the last recorded call. Its retries are 30 s after a first call. No live result shows a refusal
  that names the server's gate.
- So the server's gate is not measured: not its length, not whether it counts by account or by character, and not
  whether a retry 30 s after a call is served or refused (0.23.5).

### 2.4 Not measured live

- The server's share of request to save.
- Whether the browse traffic at the open delays the replicate list.
- When the browse traffic ends, and the channel's limit.
- Whether the list grows after its first event (section 1.1).

## 3. Options

Today, `scan_s` = about 2 s to the request + request to save (13 to 156 s) + about 6 s to send + about 5 s to
settle. Each option below is set against that.

To compare B and E with today, all three start at the house open. (A probe with no replicate request has no request
time, so the open is the common start.) Each ends when the result is in the client:

- today: the save. The request is 1 to 2 s after the open, so the open to the save is request to save plus about
  2 s: 15 to 158 s in the 85 slots, 15 to 29 s from 06:00 to 11:59, and 42 to 158 s (median 91 s) from 18:00 to
  23:59;
- B: the last search result;
- E: the end of one whole browse.

Each of them must then reach the reader. Today that send takes about 6 s. For B and E the send is not measured.

### A. A full getAll-style scan once a window

- This is today's design (#368; scan fast since 0.23.2). A slot's first call is gated at 900 s after the last
  recorded call. When no list event comes in 30 s, one retry follows. The retry does not check the gate, and it sets
  the time that the next visit's gate uses (section 2.3). On 4 and 5 Dec, before scan fast, the request waited a
  median of 54 s after the interact.
- Gain: 0 s against today.
- An extra call between slots can block the next slot's request. An example:
  1. The slot's request goes at :18:04. No list comes in 30 s, so the retry goes at :18:34.
  2. The gate now counts from :18:34. An extra call can go at :33:34 at the soonest.
  3. If it goes at :33:34, the next slot's request at :48:04 comes 14 min 30 s after it. The gate skips it, and the
     :48 slot has no scan.

  With no retry in the slot, an extra call at :33:04 leaves exactly 15 min before :48:04. Any later extra call
  blocks the next slot.
- Risk: a lost slot, as above. A second call in each 30-minute period gains nothing at :18 unless it comes with
  option D.
- Measurement: none needed.

### B. Only the items the trade analysis wants

- Inputs, and whether each is measured:
  - N, the items the analysis wants in a slot: not measured.
  - c, the time that one commodity search holds the channel: about 0.6 to 0.75 s. This is from 2 search samples and
    6 ready gaps in one probe window. It is not a measured limit.
  - D, how long the searches must wait behind other traffic at the open: not measured. The house-open log shows
    traffic for its whole 30 s window. It does not show that this traffic is the browse, that it holds the channel,
    or how long a search would wait. As an assumption only, D could be near 30 s.
- Time to the last result, from the open: about c × N, plus D.
- Gain in the client = (the open to the save) − (c × N + D). For N = 20, c × N is 12 to 15 s.
  - In the morning (the open to the save 15 to 29 s): from 15 − 15 − D to 29 − 12 − D, so from −D to (17 − D) s.
  - In the evening (42 to 158 s): from (27 − D) to (146 − D) s.
  - If D is near 30 s, the morning gives a loss, and the evening gives from a small loss to about 116 s.
  - These figures leave out the send to the reader, which is not measured for B.
- Risk: high.
  - The market store and the trade analysis lose the whole house (about 7,200 items a scan). The analysis searches
    it for new trades.
  - Gear cannot be searched reliably (L1).
  - More requests mean more exposure to the wedge (P7).
  - The client API documentation lists 100 search calls a minute. If that limit holds here, it caps N near 100 a
    minute. The real limit here is not measured.
- Measurement:
  - N per slot, from the analysis's orders. This needs no live step.
  - c and D, from timed searches. These are active requests. Run them only in a session that cannot affect a trading
    slot: not the trading account and not the trading client (section 4, step 2). In the trading client, a visit can
    start Auctionator's autoscan, which can block the next scan (`plan/06`), and a wedge would last until a logout.

### C. Incremental or partial scans

- The server's part: this client has no partial replicate request, and the list is read at its first event. Gain:
  0 s.
- The read takes 1 to 2 s now, from the first list to the save. With scan fast, each frame reads listings until it
  has used 200 ms of the client's CPU clock. It checks that clock every 500 listings, so a frame can run a little
  over. The final build and save of the scan (`saveDepth`) are outside that budget. A larger budget a frame might
  save up to about 1 s. This is an estimate, not a measurement. It costs the game's frame time.
- The send: a delta from the last scan.
  - Measured: between scans 30 min apart, 76 to 86 % of the items changed. That was 5,492 of 7,217 at 9 Dec 10:18,
    5,572 of 7,211 at 09:48, and 6,368 of 7,376 at 8 Dec 22:18 (strip copies, compared item by item).
  - Not measured: the bytes, the chunks or the time that a delta would save. The strip encodes items at different
    lengths, builds them over several frames and sends whole chunks (`HelloTrade/Strip.lua`).
  - Estimate: if the time falls with the item count, a delta saves about 1 s of the 6 s.
- Risk: a reader that missed the base scan needs the whole one. The strip format (`414-strip.md`, section 8) grows.
- Measurement: the send's parts (the build and each round). This needs one record line per chunk in the reader.

### D. Starting the scan earlier in the slot

- The request goes at about :18:04 now. Suppose that the slot's visit starts X s earlier.
- Assumption: request to save and the send take the same time at the new start as at the old one. This is not
  measured. Request to save changes with the hour (section 1.3), so a shift of minutes can change it.
- If the assumption holds, the scan is ready X s earlier. The scan is X s older when the orders go (about :20 now).
- The largest `scan_s` observed was 168 s. That bounds the wait that a shift would have to hide. It does not measure
  any shift.
- The gate, from slot to slot: if every slot moves by the same X, the slots' calls stay 30 min apart. During the
  first moved slot, the call before it was not moved. A retry adds 30 s. For example, with X = 170 s and a retry at
  :18:34 in the slot before, the next call is at :45:14. That is 26 min 40 s later, well over 900 s. From slot to
  slot alone, any X up to 14 min 30 s keeps each first call 900 s after the last recorded call.
- The gate and the orders' visit: the orders' visit is not part of the shift. It comes when the trade analysis
  sends its orders. Its first call is gated too, 2 s after its open.
  - In the 7 orders' visits kept in `auctionVisits`, the open came 119 to 236 s after the slot's request.
  - Today the gate skips that call, because it comes less than 900 s after the slot's request.
  - After a shift of X, the slot's request is X s earlier. With no retry in the slot, the orders' visit's call is
    skipped only while X + (its open after the slot's request) + 2 s stays under 900 s.
  - If that call goes, it becomes the last recorded call, and it is less than 900 s before the next slot's request.
    So the next slot loses its scan.
  - With the latest open seen (236 s), X must stay under about 662 s (11 min 2 s). A later orders' visit lowers that
    bound. The orders' visit has no fixed time, so the safe shift is only as safe as its latest open.
  - A retry in the slot moves the last recorded call 30 s later, which loosens the bound by 30 s. The case with no
    retry is the binding one.
- A small part with no slot change: send the request at the open, not 2 s after it (`ns.After(2, ...)` in
  `Snapshot.lua`; `414-contract.md` lists it as a bare number). Estimate: up to 2 s.
- Risk: the slot times are the owner's one allowed clock, so a change needs his word.
- Measurement: the cost is the scan's age at the orders. The trade analysis can tell whether a scan 1 to 3 min older
  changes its orders. The assumption can be checked after a change, by the same records as section 1.3.

### E. Reading listings the client has already shown

- The browse results at the open (most likely Auctionator's autoscan) give one row per item key. Each row has a
  minimum price and a total quantity. They do not give the price levels or the units at the lowest price, which the
  scan carries. No code here reads them today.
- Inputs, and whether each is measured:
  - T, the time from the open to the end of one whole browse: not measured. The house-open log shows traffic for
    its whole 30 s window, and HelloForever's counts show traffic after it. Neither shows when a browse ends, or
    that the traffic is a browse.
  - The coverage of one whole browse (the share of the scan's item ids that it returns): not measured.
  - The send of a browse result to the reader: not measured.
- Gain, for the lowest prices only, in the client: (the open to the save) − T.
  - In the morning (15 to 29 s): a gain only if T is under 29 s. Whether a whole browse can end that soon is not
    known.
  - In the evening (42 to 158 s, median 91 s): a gain in every evening slot seen if T is under 42 s. A gain in the
    median slot if T is under 91 s. For example, T = 60 s is about 31 s faster than the median slot, and slower than
    the 3 fastest of the 9.
  - The depth (levels, units at the lowest) still waits for the list. The send to the reader is not in these
    figures.
- Risk:
  - It rests on another add-on's behaviour. `plan/06` task 7 would retire Auctionator's autoscan.
  - A browse of our own would take the channel for each page.
  - The browse's minimum price and the scan's lowest price may differ. That is not measured.
- Other listings already shown give nothing. The trading session opens the game about 6 min before each slot, and
  each slot has a new UI session (the strip's session number grows by one a slot; its action log). So no earlier
  list stays in the client. A list from the last slot would be 30 min old in any case. HelloTrade's own search results
  cover only the items it searched (option B).
- Measurement: section 4.

### Two small parts outside the options

- The trading session's settle: 5.0 to 6.1 s after the last chunk. That wait is the trading session's own. It is not
  in this repository.
- Whether Auctionator's autoscan delays the list is not known. If `plan/06` task 7 retires it, compare request to
  save by listing band before and after. That needs no extra request.

## 4. Which option is worth a test

No option in this study is shown to shorten request to save. Option A is today's design. Options B and C gain little
or cost the whole-house view, and their gains are estimates. The parts outside request to save (10.5 to 15.5 s) are
mostly constants: the 2 s before the request and the 5 s settle. What a change to them would save is an estimate.

Option D is the only large gain. It hides request to save; it does not shorten it. It rests on the assumption in
section 3, D. It is a slot-time decision for the owner, not a test.

Option E is the one worth more study. It matters only in the evening slots (a median `scan_s` of 103 s). It uses
traffic that the visit already has.

**Step 1: existing records only. No live step.**

1. Read Auctionator's source for `TimeOfLastBrowseScan`: is it set at the start or at the end of a browse scan? Its
   save holds that time (for example 22:18:15 on 7 Dec, 1 s after the request at 22:18:14).
2. If it is set at the end, compare it with the open of the same slot. The MacBook Pro's market store keeps 401
   copies of the trading account's Auctionator save (29 Nov to 9 Dec). The open is `opened` where `auctionVisits`
   still holds the visit. Else take the request in the depth copy less 2 s (scan fast). That gives T for many slots,
   from the open, as in section 3.
3. Auctionator's price database cannot give the coverage of one browse. It adds up prices through the day, so it can
   hold items that other visits saw. Coverage needs one whole browse's own result (step 2).
4. Use T to decide whether step 2 is worth it:
   - The 40 s mark is a screen. A whole browse under 40 s from the open would be faster in the client than every
     evening slot seen (the open to the save, 42 to 158 s).
   - A browse under about 91 s would still be faster than the median evening slot. For example, at 60 s it is about
     31 s faster than the median slot.
   - So stop only if T is over about 91 s in the evening slots. Between 40 and 91 s, E gains in some evening slots
     and loses in others.
   - The send to the reader stays unknown in every case.

**Step 2: a live probe, only if step 1 leaves E open, and only if every gate below is confirmed.**

Gates. Confirm each one before the probe. If any one cannot be confirmed, do not run step 2: stop at step 1's
records.

1. The account is not the trading account. The client is not the trading client. No trading slot, and no other job,
   uses that client during the probe.
2. The test account's Auctionator settings are read from its own save: its autoscan is on (else no browse runs), and
   its replicate scan (`replicate_scan_3`) is off.
3. No add-on that can call `ReplicateItems` is on for the probe character, except Auctionator with its replicate scan
   off. On the mini's install three add-ons hold that call: HelloForever (`Snapshot.lua`), Auctionator (its full-scan
   path) and RXPGuides (`ItemUpgrades.lua`). Turn HelloForever and RXPGuides off for that character, with the game
   closed. Then search the add-ons that stay on again for that call.
4. The traffic is the expected browse traffic only. Before the probe, search the add-ons that stay on for other
   auction calls (`SendSearchQuery`, `QueryOwnedAuctions`, `PlaceBid` and the like). After the probe, the probe's
   log must show no `REPLICATE_ITEM_LIST_UPDATE` and no request other than browse pages. If it shows any, the run
   does not count.

What the probe records. It sends nothing itself.

- The house open's time. All times are from it.
- For each `AUCTION_HOUSE_BROWSE_RESULTS_ADDED` and `_UPDATED`: its time, the result count and
  `HasFullBrowseResults()`.
- For each browse row: its item key (item id, item level, suffix, pet species), its minimum price and its total
  quantity.
- The throttled sends and responses, with their times.

If no whole browse runs in that visit (`HasFullBrowseResults()` never true), record that and stop. The probe cannot
show option E there.

How to read it:

1. T is the time from the open to the first event with `HasFullBrowseResults()` true. Set it against the open to the
   save of the trading slots at the same hour (section 3), not against the request.
2. Group the browse rows by item id. The scan keys by item id only, and gear of one id shares one entry (414 H1).
   Take the group's lowest minimum price and the sum of its quantities.
3. Coverage: the share of the item ids in the nearest trading scan (its strip copy) that have a group in this one
   whole browse.
4. Compare each group's lowest price with the scan's `lowest`. This is exploratory only: prices change between the
   slot and the probe.
5. Option E is worth a design if the coverage is at least 95 % and T is under about 91 s in an evening gap. Under
   40 s, it beats every evening slot seen. If not, no option is left, and request to save stays as it is.

## Not measured

- The server's share of request to save.
- The server's replicate gate: its length, and whether it counts by account or by character (no live refusal seen).
- Whether the retry at 30 s is served, refused or lengthens the wait.
- Whether the browse traffic delays the replicate list.
- When the browse traffic ends, and the channel's limit. (HelloTrade's house-open log stops 30 s after the open and
  has no request ids.)
- Whether the list grows after its first event (this needs the count at the save and at the close).
- Each chunk's time, and the chunk count of a cut in past slots (this needs one record line per chunk; the live
  `/state` shows the count).
- The build and the rounds inside the send (the same record).
- The bytes, chunks and time that a delta send would save.
- The original visit's completion in the 6 Dec 14:48 slot, and why it did not come.
- The mini's 22:18 slot on 7 Dec: its interact time and `scan_s` (no `scan_end` line).
- The exact offset between the server's clock and the Mac's (about 1 s, from one pair of times).
- For option B: N per slot, the channel time of one search, the wait behind other traffic at the open, and the real
  search limit here (the client API documentation lists 100 calls a minute).
- For option E: the time from the open to the end of one whole browse, its coverage and the send of its result.
- Whether the retry in the 6 Dec 15:18 and 15:48 slots ran (their `retried` records are overwritten).
- Whether the scan's list is whole when it is read (the read takes the list that is visible at the first list
  event).
- Whether RXPGuides calls `ReplicateItems` at a house open (only the call's presence in its code was checked).
- For option D: whether request to save stays the same at an earlier start.
- The sender of the throttled messages at each open (most likely Auctionator's autoscan).
