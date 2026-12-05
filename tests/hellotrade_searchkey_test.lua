-- HelloTrade 0.4.29: `search ITEM` and `price ITEM` send no query while the client does not hold the item's data: a
-- `not done` (why 36) at once, so the app can try again (414 section 15.1); on tests/hellotrade_test.lua's test double
-- (its set-up part, up to its first case).
-- Live on 5 Dec 2026 (seq 1508) a `search 11186` called SendSearchQuery with the key's item level 0: no
-- AUCTION_HOUSE_THROTTLED_MESSAGE_SENT was recorded after it, and it ended `noanswer` at 10 s. Its retry 14 s later
-- (seq 1509) had item level 1; a throttled message and the item's results update came 0.16 s after its call; `ok`.
-- Run: lua5.1 tests/hellotrade_searchkey_test.lua
local f = assert(io.open("tests/hellotrade_test.lua"))
local src = f:read("*a")
f:close()
local cut = assert(src:find("\n-- 0. The test double refuses what the client does not do.", 1, true),
  "tests/hellotrade_test.lua: its first case is not where this test expects it")

local cases = [==[
local function logged(text) return table.concat(HelloTradeDB.log or {}, "\n"):find(text, 1, true) ~= nil end
local function open()   -- a fresh install, mode on, the house open
  reset()
  fire("AUCTION_HOUSE_SHOW")
end
local function sent(id)   -- the SendSearchQuery calls for an item, as the double records them
  local o = {}
  for _, c in ipairs(calls) do if c:find("^search " .. id .. " ") then o[#o + 1] = c end end
  return o
end
-- Items 5 and 7: the client does not hold their data at first. C_Item.GetItemInfo gives nil and asks for it; item 5's
-- data comes 0.3 s after the first ask, item 7's never. Until then MakeItemKey fills no item level (0); then 15.
-- A query with item level 0 goes nowhere: no results come for it.
local held, askedAt = {}, {}
local function holds(id)
  if id ~= 5 and id ~= 7 then return true end
  if not held[id] and id == 5 and askedAt[id] and now - askedAt[id] >= 0.3 then held[id] = true end
  return held[id] == true
end
local info0 = C_Item.GetItemInfo
rawset(C_Item, "GetItemInfo", checked("C_Item.GetItemInfo", function(id)
  if not holds(id) then askedAt[id] = askedAt[id] or now; return end   -- not cached: no values (the client)
  return info0(id)
end))
local make0 = C_AuctionHouse.MakeItemKey
rawset(C_AuctionHouse, "MakeItemKey", checked("C_AuctionHouse.MakeItemKey", function(id, level, suffix)
  if (id == 5 or id == 7) and level == nil then return make0(id, holds(id) and 15 or 0, 0) end
  return make0(id, level, suffix)
end))
local search0 = C_AuctionHouse.SendSearchQuery
rawset(C_AuctionHouse, "SendSearchQuery", function(k, sorts, separate)
  search0(k, sorts, separate)
  if (k.itemID == 5 or k.itemID == 7) and k.itemLevel > 0 then tiers[k.itemID] = { { 40, 2 } } end   -- its results
end)
local function notDone(s)   -- the `not done` message of a seq, or nil
  for _, m in ipairs(HelloTrade.messages) do if m.kind == "not done" and m.seq == s then return m end end
end
local s, r, nd

-- `search 5`, the item's data not held: refused at once with why 36, no query; the client is asked for the data. The
-- app's next `search 5`, once the client holds it, sends the query with its item level, in its own slash command.
open()
tiers[5], tiers[7] = false, false
s = ht("search 5")
nd = notDone(s) or {}
check("search ITEM, the item's data not held: refused at once, no query sent", res(s) == "refused" and #sent(5) == 0)
check("... a `not done`: verb 5, id 5, why 36", nd.verb == 5 and nd.id == 5 and nd.why == 36)
check("... the client was asked for the item's data", askedAt[5] ~= nil)
advance(0.4)
s = ht("search 5")
check("... the next search, the data held: the query at once, with its item level",
  res(s) == "pending" and #sent(5) == 1 and sent(5)[1] == "search 5 15 0 false")
advance(0.4)
check("... then ok", res(s) == "ok")

-- `price 5`: the same, verb 6.
open()
held[5], askedAt[5], tiers[5] = nil, nil, false
s = ht("price 5")
nd = notDone(s) or {}
check("price ITEM, the item's data not held: refused at once, why 36, no query", res(s) == "refused" and #sent(5) == 0
  and nd.verb == 6 and nd.why == 36)
advance(0.4)
s = ht("price 5")
check("... the next price: the query at once", res(s) == "pending" and sent(5)[1] == "search 5 15 0 false")
advance(0.2)   -- its update comes after the command
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 5)
advance(0.4)
r = msg("price", s) or {}
check("... then its price and ok", res(s) == "ok" and r.unit == 40)

-- The data never comes: each search refused at once, never a query with item level 0.
open()
tiers[7] = false
s = ht("search 7")
advance(1)
s = ht("search 7")
check("search ITEM, the data never comes: refused again, no query sent", res(s) == "refused" and #sent(7) == 0)

-- An item whose data the client holds: the query at the slash command, as before (the double's bare key: level 0),
-- with a log line when its key has item level 0 (a live check: does such a query get an answer?).
open()
tiers[1] = false
s = ht("search 1")
check("search ITEM, the data held: the query at once", res(s) == "pending" and sent(1)[1] == "search 1 0 0 false")
check("... a log line names the item level 0", logged(("%d: query of item 1 with item level 0; its data held"):format(s)))

-- #587's review: the line comes only with a query. A search that ends at once on results the client holds, and a
-- price of a non-commodity (why 3), send none and log none.
open()
s = ht("search 2")
local p = ht("price 9")
check("search ITEM ended at once on held results, price of a non-commodity: no query, no log line",
  res(s) == "ok" and res(p) == "refused" and #sent(2) == 0 and #sent(9) == 0 and not logged("query of item 2")
  and not logged("query of item 9"))

check("no addon error (search key 0.4.29)", #errors == 0 and #violations == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_searchkey_test"))
chunk()
