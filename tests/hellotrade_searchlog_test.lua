-- HelloTrade 0.4.11: the delay of a one-number search's answer, in the log (414 section 15.1, "The search delay log"),
-- on tests/hellotrade_test.lua's test double (its set-up part, up to its first case). For 30 s after the query of a
-- bare key, the auction channel's events go to the log as with `gear on`, and each COMMODITY_SEARCH_RESULTS_UPDATED of
-- its item gives its time after the query; a `noanswer` says whether the client had the item's info and its results.
-- Run: lua5.1 tests/hellotrade_searchlog_test.lua
local f = assert(io.open("tests/hellotrade_test.lua"))
local src = f:read("*a")
f:close()
local cut = assert(src:find("\n-- 0. The test double refuses what the client does not do.", 1, true),
  "tests/hellotrade_test.lua: its first case is not where this test expects it")

local cases = [==[
local function since(n) return table.concat(HelloTradeDB.log, "\n", n + 1) end
local function open()   -- a fresh install, mode on, gear off, the house open
  reset()
  fire("AUCTION_HOUSE_SHOW")
end

-- A search whose results come late: noanswer at 10 s, then the results at 12.5 s, logged with their delay.
open()
tiers[2589] = false   -- the client holds no results for it: the search sends its query
local n0 = #HelloTradeDB.log
local s = ht("search 2589")
check("a one-number search of a commodity with no results held sends its query", res(s) == "pending" and #calls == 1)
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED")
advance(1)
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
local lines = since(n0)
check("gear off, after a bare key's query: the channel's events are logged with their time",
  lines:find("probe AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED t=[%d.]+") ~= nil
  and lines:find("probe AUCTION_HOUSE_THROTTLED_MESSAGE_SENT t=[%d.]+") ~= nil)
check("... with the query itself", lines:find("probe SendSearchQuery called %(it returns nothing%) t=[%d.]+ item=2589") ~= nil)
check("... and not as L1 (gear stays off)", lines:find("L1 ") == nil and HelloTrade.GEAR ~= true)
advance(9.2)
check("noanswer at 10 s", res(s) == "noanswer")
check("... its log line says the client had the item's info and no results",
  since(n0):find("search 2589 noanswer: item info true, results held false", 1, true) ~= nil)
advance(2.3)
tiers[2589] = { { 50, 3 } }
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED")
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
lines = since(n0)
check("the late results are logged with their delay after the query and its seq",
  lines:find("search delay: results for 2589 12.500 s after the query of seq " .. s, 1, true) ~= nil)
check("... and the response with them", lines:find("probe AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED t=") ~= nil)
local n1 = #HelloTradeDB.log
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2590)
check("another item's results give no delay line", since(n1):find("search delay", 1, true) == nil)
local r = ht("search 2589")
check("the retry ends ok at once, nothing sent", res(r) == "ok" and #calls == 1)

-- 30 s after the query the probe ends: the channel is not logged, and its item's results give no line.
advance(18)
n1 = #HelloTradeDB.log
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
check("30 s after the query: nothing is logged", #HelloTradeDB.log == n1)

-- A gear search (a key with an item level) starts no probe: gear off, its channel is not logged.
open()
ht("gear on")
ht("search 9 5 0")
ht("gear off")
n1 = #HelloTradeDB.log
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
check("a gear search's key starts no probe", #HelloTradeDB.log == n1)

-- `price` sends a bare key's query too: its results are timed the same way.
open()
n0 = #HelloTradeDB.log
local p = ht("price 2589")
advance(3)
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
check("price's query: its results logged with their delay",
  since(n0):find("search delay: results for 2589 3.000 s after the query of seq " .. p, 1, true) ~= nil)

-- An item the client has no info for (item 3 in the double, which gives results held for it): both read at 10 s.
open()
n0 = #HelloTradeDB.log
s = ht("search 3")
advance(10.2)
check("noanswer of an item with no info: its line gives both reads",
  res(s) == "noanswer" and since(n0):find("search 3 noanswer: item info false, results held true", 1, true) ~= nil)

-- A search that ends ok never logs a noanswer line.
open()
n0 = #HelloTradeDB.log
check("a search that ends at once: ok", res(ht("search 2589")) == "ok")
check("... and no noanswer line", since(n0):find("noanswer:", 1, true) == nil)

check("no addon error (search log)", #errors == 0 and #violations == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_searchlog_test"))
chunk()
