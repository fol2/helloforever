-- HelloTrade 0.4.30: `search ITEM` and `price ITEM` end at the item's COMMODITY_SEARCH_RESULTS_UPDATED when the client's
-- state then holds what ends them, not at the next 0.2 s look (414 section 15.1, 15.7); on tests/hellotrade_test.lua's
-- test double (its set-up part, up to its first case). The update only wakes the same look: the client's state decides.
-- Run: lua5.1 tests/hellotrade_searchfast_test.lua
local f = assert(io.open("tests/hellotrade_test.lua"))
local src = f:read("*a")
f:close()
local cut = assert(src:find("\n-- 0. The test double refuses what the client does not do.", 1, true),
  "tests/hellotrade_test.lua: its first case is not where this test expects it")

local cases = [==[
local function open()   -- a fresh install, mode on, the house open
  reset()
  fire("AUCTION_HOUSE_SHOW")
end
local s, r

-- `price 3`: its results come 0.05 s after the call; it ends ok at that update, with its price.
open()
tiers[3] = false
s = ht("price 3")
advance(0.05)
tiers[3] = { { 40, 2 } }
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 3)
r = msg("price", s) or {}
check("price ITEM: ok at its item's results update, 0.05 s after the call, with its price", res(s) == "ok" and r.unit == 40)

-- `search 4`, its results not held: the query; it ends ok at its item's update.
open()
tiers[4] = false
s = ht("search 4")
check("search ITEM, results not held: the query, pending", res(s) == "pending")
advance(0.05)
tiers[4] = { { 30, 1 } }
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 4)
check("... ok at its item's results update", res(s) == "ok")

-- Another item's update ends nothing.
open()
tiers[3] = false
s = ht("price 3")
advance(0.05)
tiers[3] = { { 40, 2 } }
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 8)
check("price ITEM: another item's update: still pending", res(s) == "pending")

-- An update while the client does not yet hold the results: still pending; the 0.2 s look ends it once it holds them.
open()
tiers[3] = false
s = ht("price 3")
advance(0.05)
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 3)
check("price ITEM: an update with no results held: still pending", res(s) == "pending")
tiers[3] = { { 40, 2 } }
advance(0.2)
check("... the next look ends it ok", res(s) == "ok")

check("no addon error (search fast 0.4.30)", #errors == 0 and #violations == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_searchfast_test"))
chunk()
