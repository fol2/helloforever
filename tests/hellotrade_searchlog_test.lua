-- HelloTrade 0.4.11: the search probe log (414 section 15.1), on tests/hellotrade_test.lua's test double (its set-up
-- part, up to its first case). Facts only: a bare key's query writes a marker before its call and opens a 30 s window
-- in which the auction channel's events and each COMMODITY_SEARCH_RESULTS_UPDATED go to the log as `probe` lines; the
-- window's close writes `probe end`; a one-number search's `noanswer` says what the client held (gear on or off).
-- Run: lua5.1 tests/hellotrade_searchlog_test.lua
local f = assert(io.open("tests/hellotrade_test.lua"))
local src = f:read("*a")
f:close()
local cut = assert(src:find("\n-- 0. The test double refuses what the client does not do.", 1, true),
  "tests/hellotrade_test.lua: its first case is not where this test expects it")

local cases = [==[
local function since(n) return table.concat(HelloTradeDB.log, "\n", n + 1) end
local function count(text, pat) local n = 0; for _ in text:gmatch(pat) do n = n + 1 end; return n end
local function open()   -- a fresh install, mode on, gear off, the house open
  reset()
  fire("AUCTION_HOUSE_SHOW")
end
local search0 = C_AuctionHouse.SendSearchQuery

-- A search whose query the client sends inside the call (a synchronous SENT): the marker comes first.
open()
tiers[2589] = false   -- the client holds no results for it: the search sends its query
rawset(C_AuctionHouse, "SendSearchQuery", function(...)
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
  return search0(...)
end)
local n0 = #HelloTradeDB.log
local s = ht("search 2589")
rawset(C_AuctionHouse, "SendSearchQuery", search0)
local lines = since(n0)
local mark = lines:find("probe query t=[%d.]+ item=2589 seq=" .. s .. "\n")
local sent = lines:find("probe AUCTION_HOUSE_THROTTLED_MESSAGE_SENT t=", 1, true)
check("a bare key's query: its marker, with the item and the seq", res(s) == "pending" and #calls == 1 and mark ~= nil)
check("... before a send inside the call", mark ~= nil and sent ~= nil and mark < sent)
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED")
check("gear off, in the window: the channel's events are logged with their time, not as L1",
  since(n0):find("probe AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED t=[%d.]+") ~= nil and since(n0):find("L1 ") == nil
  and HelloTrade.GEAR ~= true)
advance(10.2)
check("noanswer at 10 s, its line: the item's info and no results",
  res(s) == "noanswer" and since(n0):find("search 2589 noanswer: item info true, results held false", 1, true) ~= nil)
advance(2.3)
tiers[2589] = { { 50, 3 } }
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED")
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2590)
lines = since(n0)
check("in the window: each results event with its time and item, whatever the item",
  lines:find("probe COMMODITY_SEARCH_RESULTS_UPDATED t=[%d.]+ item=2589") ~= nil
  and lines:find("probe COMMODITY_SEARCH_RESULTS_UPDATED t=[%d.]+ item=2590") ~= nil
  and lines:find("probe AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED t=") ~= nil)
check("no delay is computed by HelloTrade", lines:find("search delay", 1, true) == nil)
local r = ht("search 2589")
check("the retry ends ok at once: nothing sent, no new marker",
  res(r) == "ok" and #calls == 1 and count(since(n0), "probe query ") == 1)
advance(17.4)
check("the window open just before 30 s: no end yet", since(n0):find("probe end", 1, true) == nil)
advance(0.2)
lines = since(n0)
check("30 s after the query: one `probe end` line with its cutoff and its time", count(lines, "probe end at=[%d.]+ t=[%d.]+") == 1)
local n1 = #HelloTradeDB.log
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
check("after the window: nothing is logged", #HelloTradeDB.log == n1)

-- A newer query moves the window: the older query's close writes nothing; one end, 30 s after the newer query.
open()
tiers[2589], tiers[2590] = false, false
n0 = #HelloTradeDB.log
s = ht("search 2589")
advance(10.2)
local s2 = ht("search 2590")
advance(20)
lines = since(n0)
check("a newer query in the window: its own marker", lines:find("probe query t=[%d.]+ item=2590 seq=" .. s2) ~= nil)
check("... the older query's close writes no end", lines:find("probe end", 1, true) == nil)
n1 = #HelloTradeDB.log
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
check("... and the window is still open", since(n1):find("probe AUCTION_HOUSE_THROTTLED_MESSAGE_SENT", 1, true) ~= nil)
advance(10.2)
check("... one end, 30 s after the newer query", count(since(n0), "probe end at=") == 1)

-- The review of the redesign, round 1. A new query after the window closed, before its timer ran: the closed window's
-- end comes first, with its cutoff (an update after the cutoff and before the new query is not logged).
open()
n0 = #HelloTradeDB.log
local t0 = GetTime()
ht("price 2589")
ht("cancel")
-- the clock past the cutoff (t0 + 30) with the window's timer not yet run: the double runs timers only in advance()
local clock0 = GetTime
GetTime = function() return t0 + 30.05 end
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
local s2 = ht("price 2590")
GetTime = clock0
lines = since(n0)
local e1 = lines:find(("probe end at=%.3f t=%.3f"):format(t0 + 30, t0 + 30.05), 1, true)
local m2 = lines:find("probe query t=[%d.]+ item=2590 seq=" .. s2)
check("a new query after the cutoff: the closed window's end first, with its cutoff", e1 ~= nil and m2 ~= nil and e1 < m2)
check("... the update after the cutoff is not logged", lines:find("item=2589\n", 1, true) == nil
  and lines:find("COMMODITY_SEARCH_RESULTS_UPDATED t=[%d.]+ item=2589") == nil)

-- Two bare-key queries in one frame: one window, one end.
open()
n0 = #HelloTradeDB.log
ht("price 2589")
ht("cancel")
local p2 = ht("price 2590")
advance(30.2)
lines = since(n0)
check("two queries in one frame: both markers, one end", count(lines, "probe query ") == 2
  and count(lines, "probe end at=") == 1 and res(p2) ~= nil)

-- The channel's restart (THROTTLED_SYSTEM_READY) is a channel event: in the window, with its time.
open()
n0 = #HelloTradeDB.log
ht("price 2589")
fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
check("THROTTLED_SYSTEM_READY in the window: a probe line with its time",
  since(n0):find("probe AUCTION_HOUSE_THROTTLED_SYSTEM_READY t=[%d.]+") ~= nil)

-- With gear on and no window: a commodity update gives no L1 line (only the window adds results lines).
open()
ht("gear on")
n0 = #HelloTradeDB.log
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
check("gear on, no window: a commodity update adds no line", #HelloTradeDB.log == n0)
ht("gear off")

-- A gear search (a key with an item level) opens no window, and its noanswer has no line.
open()
ht("gear on")
n0 = #HelloTradeDB.log
s = ht("search 9 5 0")
ht("gear off")
n1 = #HelloTradeDB.log
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
-- 0.4.36: the open's own 30 s window logs the event as `open` (tests/hellotrade_openlog_test.lua); no `probe` line here
check("a gear key's query opens no window", since(n1):find("probe ", 1, true) == nil and since(n0):find("query t=", 1, true) == nil)
advance(10.2)
check("... and its noanswer has no line", res(s) == "noanswer" and since(n0):find("noanswer:", 1, true) == nil)

-- `price` sends a bare key's query too: its marker and its window.
open()
n0 = #HelloTradeDB.log
local p = ht("price 2589")
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
lines = since(n0)
check("price's query: its marker and the results in its window",
  lines:find("probe query t=[%d.]+ item=2589 seq=" .. p) ~= nil
  and lines:find("probe COMMODITY_SEARCH_RESULTS_UPDATED t=[%d.]+ item=2589") ~= nil)

-- An item the client has no info for (item 3 in the double, which gives results held for it): both reads.
open()
n0 = #HelloTradeDB.log
s = ht("search 3")
advance(10.2)
check("noanswer of an item with no info: its line gives both reads",
  res(s) == "noanswer" and since(n0):find("search 3 noanswer: item info false, results held true", 1, true) ~= nil)

-- Gear on: a one-number search of a commodity (its request's 10 s) and of a non-commodity (a listing search of its
-- bare key, which no listing answers) both give the noanswer line.
open()
ht("gear on")
tiers[2589] = false
n0 = #HelloTradeDB.log
s = ht("search 2589")
advance(10.2)
check("gear on, a commodity: noanswer logs its reads",
  res(s) == "noanswer" and since(n0):find("search 2589 noanswer: item info true, results held false", 1, true) ~= nil)
check("... its marker is an L1 line", since(n0):find("L1 query t=[%d.]+ item=2589 seq=" .. s) ~= nil)
n0 = #HelloTradeDB.log
s = ht("search 9")
advance(10.2)
check("gear on, a non-commodity's bare key: noanswer logs its reads",
  res(s) == "noanswer" and since(n0):find("search 9 noanswer: item info true, results held true", 1, true) ~= nil)

-- Reads that raise from 10 s on (by the mock clock): the search still ends noanswer, and the line says so.
open()
tiers[2589] = false
local has0 = C_AuctionHouse.HasSearchResults
local t0 = GetTime()
rawset(C_AuctionHouse, "HasSearchResults", function(...)
  if GetTime() - t0 >= 10 then error("the client raised") end
  return has0(...)
end)
n0 = #HelloTradeDB.log
s = ht("search 2589")
advance(10.6)
rawset(C_AuctionHouse, "HasSearchResults", has0)
check("reads that raise at the deadline: still noanswer", res(s) == "noanswer")
check("... and its line says the reads failed", since(n0):find("search 2589 noanswer: the reads failed", 1, true) ~= nil)

-- A search that ends ok never logs a noanswer line.
open()
n0 = #HelloTradeDB.log
check("a search that ends at once: ok", res(ht("search 2589")) == "ok")
check("... and no noanswer line", since(n0):find("noanswer:", 1, true) == nil)

-- The client fills a bare key's item level once it holds the item's info (live, 4 Dec 2026: a retry after a noanswer
-- had no marker): each one-number search and price is marked all the same, and its lines give the key's real level.
local make0 = C_AuctionHouse.MakeItemKey
rawset(C_AuctionHouse, "MakeItemKey", function(id, level, suffix) return make0(id, level or 35, suffix or 7) end)
open()
tiers[2589] = false
n0 = #HelloTradeDB.log
s = ht("search 2589")
lines = since(n0)
check("a cached item's bare key (level 35): its marker all the same",
  res(s) == "pending" and lines:find("probe query t=[%d.]+ item=2589 seq=" .. s .. "\n") ~= nil)
check("... its call line gives the key's real level", lines:find("item=2589 level=35 suffix=7", 1, true) ~= nil)
advance(10.2)
check("... and its noanswer line comes", res(s) == "noanswer"
  and since(n0):find("search 2589 noanswer: item info true", 1, true) ~= nil)
advance(30)
n0 = #HelloTradeDB.log
s = ht("price 2589")
lines = since(n0)
check("a price of a cached item: its marker, its call line with the real level",
  lines:find("probe query t=[%d.]+ item=2589 seq=" .. s .. "\n") ~= nil
  and lines:find("item=2589 level=35 suffix=7 (price)", 1, true) ~= nil)
advance(30)
ht("gear on")
n0 = #HelloTradeDB.log
s = ht("search 9")   -- a non-commodity, its bare key filled (level 35, suffix 7): its listings search
advance(10.2)
lines = since(n0)
ht("gear off")
check("gear on, a cached non-commodity's bare key: its L1 marker, its call line's level and suffix, its noanswer line",
  lines:find("L1 query t=[%d.]+ item=9 seq=" .. s .. "\n") ~= nil and lines:find("item=9 level=35 suffix=7", 1, true) ~= nil
  and res(s) == "noanswer" and lines:find("search 9 noanswer: item info true", 1, true) ~= nil)
rawset(C_AuctionHouse, "MakeItemKey", make0)

check("no addon error (search log)", #errors == 0 and #violations == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_searchlog_test"))
chunk()
