# The auction scan's time at a trading slot: a study

Date: 9 Dec 2026. Status: research only. Nothing in the add-ons, the reader or a machine changed for it.

The owner asked for it: "i don't expect we can speed up the scan but it's worthy for a study". The trading slots are
at :18 and :48 on the MacBook Pro. The trading session reports that a scan takes about 50 to 90 s.

## Summary

- The scan is HelloForever's replicate scan (`HelloForever/Snapshot.lua`, section 7): one
  `C_AuctionHouse.ReplicateItems()` request, then the whole list. HelloTrade cuts it into chunks for the trade strip
  (`HelloTrade/Strip.lua`). It is already a getAll-style scan. It has no pages.
- The trading session's `scan_s` (seconds from its interact key to its "scan complete") had a median of 35.6 s over
  85 slots (6 to 9 Dec), 25 to 168 s in all. From 18:00 to 23:59 the median was 103 s.
- The server's wait for the list is the scan time. It took a median of 65 % of `scan_s` (51 to 93 %) and all of its
  spread: 13 to 156 s. It grows with the house's listing count and is longer in the evening.
- The rest is about 12.5 s and nearly fixed: about 2 s to the request, 1 to 2 s to read the list, about 6 s to send it
  on the strip, and the trading session's own 5 s settle.
- No client option shortens the server's wait. The one large gain is to start the slot's visit earlier: that is a
  slot-time decision for the owner, not a test. The one option worth a gap test is to read the browse results that
  the client already gets in the first 30 s of each visit (section 4).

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

- `auctionVisits` keeps the last 8 visits of an account. About half are the orders' visit 2 min after the slot,
  which the 15-minute gate skips (`skip` `gate`). So the full split exists for the last 4 or 5 slots of each machine.
  For older slots this study joins three records by the scan id: the market store's depth copies (`asked`, `at`,
  `listings`), its strip copies (`at` of the last chunk) and the action log (`scan_s`).
- The server's clock and the Mac's clock differ by about 1 s (the open: 10:18:02 by the server, 10:18:03 in
  HelloTrade's log). So a step from a server time to a Mac time has an error of 1 to 2 s.
- The scan has no pages. Each chunk's time is not measured: the reader's records
  (`~/Library/Application Support/HelloLink/records/`) keep HelloLink's frames only, not the trade strip's chunks. A
  record line a trade chunk in the reader (scan id, cut, index, time) would measure it. The chunk count of a cut is
  in the strip header only, and no record keeps it.
- Whether the list is whole at the first list event is not measured. The read takes `GetNumReplicateItems()` at that
  event and saves that count. A visit raises 10,000 to 19,000 list events in all (`lists`). The count at the save and
  at the close (as `nEnd` does for a request that was never read) would measure it.

### 1.2 Nine slots step by step

Times are seconds after the request. "Wait" is request to first list. "Read" is first list to save. "Send" is save
to last chunk. "Settle" is last chunk to scan end.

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

Sources: `auctionVisits` in each machine's HelloForever save (open, request, retry, first list, save, listings); the
market store's strip copies (last chunk); the action log (interact, `scan_s`). The mini's 22:18 slot has no
`scan_end` line: the trading session stopped at 22:20:09 for another reason (its log says it had no reader).

The 10:18 slot of 9 Dec in full (scan id 1796811511):

- 10:18:00.08 the slot key; 10:18:03.55 the interact key (action log).
- 10:18:02 the house open (server); 10:18:04 the request (`auctionVisits`).
- 10:18:04 to 10:18:33: 40 throttled messages sent, a mean of 0.74 s apart (0.61 to 1.61 s), each answered 0.1 to
  0.3 s later; none queued or dropped (HelloTrade's log).
- 10:18:29 the first list; 233,336 listings; the read took 5 frames and 969 ms of the client's CPU clock.
- 10:18:31 the save: scan id 1796811511.
- 10:18:36.886 the last chunk at the reader (strip copy `at` 1796811516.886).
- 10:18:41.99 `scan_end` `complete`, `scan_s` 38.4. 10:18:42 the house closed.
- The orders' visit opened at 10:20:13 (HelloTrade's log); the gate skipped its request.

### 1.3 Eighty-five slots on the MacBook Pro

All complete slots with scan fast on, 6 Dec 00:18 to 9 Dec 10:18 (the MacBook Pro was paused on 7 Dec). Sources: the
action log, the depth copies and the strip copies, joined by scan id.

| Part | Min | Median | 90th % | Max |
|---|---|---|---|---|
| `scan_s` (interact to scan end) | 25.3 | 35.6 | 60.9 | 168.0 |
| Interact to request | 0 | 0 | 1 | 2 |
| Request to save (wait and read) | 13 | 23 | 50 | 156 |
| Save to last chunk (send) | 4.4 | 6.0 | 6.6 | 9.3 |
| Last chunk to scan end (settle) | 5.0 | 5.3 | 5.9 | 6.1 |
| `scan_s` less request to save | 10.5 | 12.5 | 15.5 | 15.5 |

"Interact to request" mixes the two clocks; the code asks 2 s after the open. The request-to-save share of
`scan_s` had a median of 65 % (51 to 93 %).

By the time of day (request to save, then `scan_s`, medians):

| Slots | Count | Request to save | `scan_s` |
|---|---|---|---|
| 00:00 to 05:59 | 26 | 24 s (16 to 41) | 36.2 s |
| 06:00 to 11:59 | 30 | 18 s (13 to 27) | 29.9 s |
| 12:00 to 17:59 | 20 | 27 s (19 to 131) | 39.0 s |
| 18:00 to 23:59 | 9 | 89 s (40 to 156) | 103.2 s |

By the listing count (request to save):

| Listings | Count | Request to save |
|---|---|---|
| 150,000 to 249,999 | 28 | 13 to 27 s |
| 250,000 to 299,999 | 19 | 17 to 25 s |
| 300,000 to 349,999 | 16 | 23 to 40 s |
| 350,000 to 399,999 | 14 | 25 to 131 s |
| 400,000 and more | 8 | 40 to 156 s |

The count alone does not set the wait. At about 401,000 listings, request to save took 41 s in the 6 Dec 00:18 slot
and 156 s in the 8 Dec 20:18 slot.

Earlier and failed slots:

- Before scan fast (59 complete slots, 4 Dec 11:18 to 5 Dec 23:48), the request came 18 to 69 s after the interact
  (a median of 54 s: the wait for the browse to go quiet). Request to save took 20 to 103 s (median 30 s). `scan_s`
  had a median of 95.6 s (80.3 to 137.4 s from the 10th to the 90th %). HelloForever 0.23.2 removed the wait before
  the request. That is most likely where "50 to 90 s" comes from, with today's evening slots.
- Since scan fast, 3 of 88 slots ended `timeout` (210 s). 6 Dec 06:18 and 08:48: `AUCTION_HOUSE_SHOW_ERROR` 10 at the
  request (HelloForever 0.23.5's history). 6 Dec 14:48: the scan was saved 42 s after the request, but its last chunk
  came 162 s after the save. That slot's cause is not measured here.

## 2. The server's limits as observed

### 2.1 What the live records show

- **The list's wait.** 13 to 156 s on the MacBook Pro (85 slots), 53 to 124 s on the mini on the evening of 7 Dec. It
  grows with the listing count and is longest from 18:00 to 23:59 (section 1.3).
- **The retry.** On the mini on 7 Dec, no list came within 30 s of any of the 5 requests, so each visit asked again.
  The list came 23 to 94 s after the retry. Which request the list answers is not known. Waits over 100 s came both
  without the retry (6 Dec 15:18 and 15:48, before 0.23.5 was on the MacBook Pro) and with it (8 Dec), so the
  retry is not shown to lengthen the wait.
- **The read.** 1 to 2 s from the first list to the save: 4 to 8 frames and 801 to 1,590 ms of the client's CPU clock
  for 206,000 to 420,000 listings (`frames`, `ms`).
- **The throttled channel.** Each slot visit sends 35 to 40 throttled messages in its first 30 s or so (5 slot
  visits whose log is whole), a mean of 0.74 s apart, each answered in 0.1 to 0.3 s (HelloTrade's log, 7 and 9 Dec). `auctionVisits` counts 40 to 70 after
  the request (`throttle`). The log names no sender. Most likely it is Auctionator's autoscan: it is on for the
  trading character, and `plan/06-hellotrade.md` says a house visit starts it. On the mini on 7 Dec these sends ended
  about 30 s after the open, more than a minute before the list came.
- **The channel's pace.** `AUCTION_HOUSE_THROTTLED_SYSTEM_READY` came 0.50 to 0.53 s after each response (6 samples,
  HelloTrade's log, 9 Dec 09:21). So the channel takes one throttled message every 0.6 to 0.75 s at most. This is the
  page throttle as seen from this client.
- **Commodity against item queries.** A commodity search (`SendSearchQuery` for a commodity key) gave
  `COMMODITY_SEARCH_RESULTS_UPDATED` 0.17 and 0.23 s after the send (2 samples, 9 Dec 09:21). A gear search from
  addon code was sent only after a client browse of the same item (`plan/06` L1). The replicate list holds both
  kinds in one list.
- **Errors.** `AUCTION_HOUSE_SHOW_ERROR` 10 (`DatabaseError`) at the request in 3 slots on 5 and 6 Dec, with no list
  (HelloForever 0.23.5's history). One request never answered wedges the channel until a logout (414 P7).

### 2.2 What the client code and its documentation say

From the client source and our code, only what the client does:

- `ReplicateItems()` takes no argument. The list is read with `GetNumReplicateItems()` and
  `GetReplicateItemInfo(i)` (count, buyout and item id are used; `Snapshot.lua`). This client API has no partial or
  filtered replicate request.
- `SendSearchQuery` is limited to 100 calls a minute (414 D1, the API documentation). Its results come in
  `COMMODITY_SEARCH_RESULTS_UPDATED` or `ITEM_SEARCH_RESULTS_UPDATED` (414 D2).
- The browse API (`SendBrowseQuery`, `GetBrowseResults`) gives, for each item key, a minimum price and a total
  quantity, not price levels (the API documentation; no code here reads it).
- `ReplicateItems` and `SendSearchQuery` have no `HasRestrictions` (414 D1).

### 2.3 Not measured live

- **The server's replicate gate.** `Snapshot.lua` (`AH_GATE`) says the server's own gate is 15 min, and HelloForever
  holds its requests 15 min apart. So no live result shows the server's gate, its length, or whether it counts by
  account or by character. Whether the retry inside 15 min is served or refused is not known either (0.23.5).
- Whether the browse traffic in the first 30 s delays the replicate list.
- Whether the list grows after its first event (section 1.1).

## 3. Options

Today's `scan_s` = about 2 s (to the request) + the wait and read (13 to 156 s) + about 6 s (send) + about 5 s
(settle). Each gain below is against that.

### A. A full getAll-style scan once a window

- This is today's design: one `ReplicateItems` request a slot, within the 15-minute gate (#368; scan fast since
  0.23.2). It replaced a 50 to 69 s wait before the request on 4 and 5 Dec.
- Gain: 0 s. A second request in each 30-minute period (at :03 or :33) is possible under the gate, but it changes
  nothing at :18 unless it comes with option D.
- Risk: none new.
- Measurement: none needed.

### B. Only the items the trade analysis wants

- Each commodity search holds the channel about 0.6 to 0.75 s (section 2.1). N items take about 0.7 × N s. While
  Auctionator's autoscan runs, its sends share the channel for the first 30 s or so.
- Gain for N = 20 commodities (about 14 s, or up to about 45 s behind the autoscan): from −30 to +13 s in the
  morning (a wait of 13 to 27 s), and from 0 to +140 s in the evening (a wait of 40 to 156 s).
- Risk: high. The market store and the trade analysis lose the whole house (about 7,200 items a scan), which the
  analysis searches for new trades. Gear cannot be searched reliably (L1). More requests mean more exposure to the
  wedge (P7). The 100-calls-a-minute limit caps N near 100 a minute.
- Measurement: the analysis's N per slot from its orders; and the times of N commodity searches in a gap (sent,
  response, ready), which HelloTrade's probe log already records.

### C. Incremental or partial scans

- The server's part: this client has no partial replicate request, and the list is read at its first event. Gain 0 s.
- The read: 1 to 2 s now. A larger CPU budget a frame (200 ms now) saves at most about 1 s, at a cost to the
  game's frame time.
- The send: a delta from the last scan. Between scans 30 min apart, 76 to 86 % of the items change (5,492 of 7,217
  at 9 Dec 10:18; 5,572 of 7,211 at 09:48; 6,368 of 7,376 at 8 Dec 22:18; strip copies compared item by item). So a
  delta saves at most about 1 s of the 6 s.
- Risk: a reader that missed the base scan needs the whole one; the strip format (`414-strip.md`, section 8) grows.
- Measurement: the send's parts (the build, each round). Each chunk's time is not recorded; a reader record line a
  chunk would give it.

### D. Starting the scan earlier in the slot

- The request goes at about :18:04 now. If the slot's visit starts X s earlier, the scan is ready X s earlier. X can
  be up to the whole wait.
- Gain: X, from 0 to about 170 s. The scan is X s older when the orders go (about :20 now).
- A part of it with no clock change: send the request at the open, not 2 s after (`ns.After(2, ...)` in
  `Snapshot.lua`; `414-contract.md` lists it as a bare number). Gain at most 2 s.
- Risk: the slot times are the owner's one allowed clock, so a change needs his word. Every slot must move alike, or
  a request may fall inside 15 min of the one before. The previous orders' visit ends at about :21 or :51, so there
  is room.
- Measurement: none for the gain. The cost is the scan's age at the orders: the trade analysis can tell whether a
  scan 1 to 3 min older changes its orders.

### E. Reading listings the client has already shown

- The browse results of the first 30 s (most likely Auctionator's autoscan) give a minimum price and a total
  quantity for each item key the browse returned. They do not give the price levels or the units at the lowest
  price, which the scan carries. No code here reads them today.
- Gain, for the lowest prices only: in the evening the browse ends at about 30 s and the list at 40 to 156 s after
  the request, so 10 to 125 s. In the morning the list comes first (13 to 27 s), so none. The depth still waits for
  the list. This holds only if the browse covers the whole house in those 30 s, which is not measured.
- Risk: it rests on another add-on's behaviour, and `plan/06` task 7 would retire Auctionator's autoscan. A browse of
  our own would take the channel about 0.74 s a page. How the browse's minimum price compares with the scan's lowest
  price is not measured.
- Other listings already shown give nothing. The trading session opens the game about 6 min before each slot, and
  each slot has a new UI session (the strip's session number grows by one a slot; its action log). So no earlier
  list stays in the client. A list from the last slot would be 30 min old in any case. HelloTrade's own search results cover only the items it searched
  (option B).
- Measurement: the time of the last browse event, the browse result count and whether the client says the browse
  is full, set against the slot's scan.

### Two small parts outside the options

- The trading session's settle: 5.0 to 6.1 s after the last chunk. That wait is the trading session's own; it is
  not in this repository.
- Whether Auctionator's autoscan delays the list is not known. If `plan/06` task 7 retires it, compare the wait by
  listing band before and after. No extra request is needed.

## 4. Which option is worth a test

The server's wait for the list is the scan time, and no client option shortens it. Option A is today's design.
Options B and C gain little or cost the whole-house view. The fixed part is about 12.5 s. About 8 s of it could go
(the 2 s before the request, the 5 s settle, about 1 s by a delta). None of that needs a live test: the first two are
a constant each, and the delta is measured above.

Option D is the only large gain. It hides the wait; it does not speed the scan. It is a slot-time decision for the
owner, not a test.

Option E is the one worth a test. It matters only for the evening slots (a median `scan_s` of 103 s), and it uses
traffic that the visit already has.

The smallest test that settles it:

1. Where: the MacBook Pro, in a gap, in one visit to the auctioneer that starts after the orders' visit has ended
   and closes before 15 min after the slot's request (before :33 or :03). HelloForever's gate then skips its
   request, so the next slot's request is not blocked. Run it once in a morning gap and once in an evening gap.
2. What: a read-only probe logs each `AUCTION_HOUSE_BROWSE_RESULTS_ADDED` and `_UPDATED` with its time, the browse
   result count and `HasFullBrowseResults()` at each, and the throttled sends. It sends nothing itself. If no
   autoscan runs in that visit, record that and stop: the result then is that a gap visit cannot show it.
3. Read it against the slot's scan (the strip copy of the same hour): the share of the scan's item ids that the
   browse returned, and for those, the share whose minimum price equals the scan's lowest price.
4. It settles option E if both hold: the browse is full within about 35 s of the open, and it covers at least 95 % of
   the scan's items with the same lowest price. If either fails, no option is left, and the wait stays as it is.

## Not measured

- The server's replicate gate: its length, and whether it counts by account or by character (no live refusal seen).
- Whether the retry at 30 s is served, refused or lengthens the wait.
- Whether the browse traffic delays the replicate list.
- Whether the list grows after its first event (needs the count at the save and at the close).
- Each chunk's time and the chunk count of a cut (needs a reader record line a trade chunk).
- The build and the rounds inside the send (the same record).
- The cause of the 6 Dec 14:48 slot's last chunk 162 s after its save.
- The mini's 22:18 slot on 7 Dec: its interact time and `scan_s` (no `scan_end` line).
- The exact offset between the server's clock and the Mac's (about 1 s, from one pair of times).
- The browse's coverage and time (option E), and the trade analysis's N per slot (option B).
- The sender of the 35 to 40 throttled messages at each open (most likely Auctionator's autoscan).
