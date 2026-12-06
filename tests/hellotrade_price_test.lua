-- HelloTrade 0.4.7: `price ITEM` (414 section 15.7), on tests/hellotrade_test.lua's test double (its set-up part, up to
-- its first case). It sends the commodity search and ends `ok` only with rows the client updated after the command
-- started (COMMODITY_SEARCH_RESULTS_UPDATED for the item in a later frame), with a `price` message first: the lowest
-- unit price in the client's rows, the units at it, the character's own units at it, and all units listed.
-- Run: lua5.1 tests/hellotrade_price_test.lua
local f = assert(io.open("tests/hellotrade_test.lua"))
local src = f:read("*a")
f:close()
local cut = assert(src:find("\n-- 0. The test double refuses what the client does not do.", 1, true),
  "tests/hellotrade_test.lua: its first case is not where this test expects it")

local cases = [==[
local function count(p) local n = 0; for _, c in ipairs(calls) do if c:find(p) then n = n + 1 end end; return n end
local function mm(kind, seq) return msg(kind, seq) or {} end   -- a missing message fails its check, not the run
local function open()   -- a fresh install, mode on, the house open
  reset()
  fire("AUCTION_HOUSE_SHOW")
end
local function before(s, kind)   -- a seq's message of a kind comes before its result
  local k, r
  for i, m in ipairs(HelloTrade.messages) do
    if m.seq == s and m.kind == kind then k = i end
    if m.seq == s and m.kind == "result" then r = i end
  end
  return k ~= nil and r ~= nil and k < r
end
-- the sort of each SendSearchQuery, and a query that raises
local sorted, raises
local search0 = C_AuctionHouse.SendSearchQuery
rawset(C_AuctionHouse, "SendSearchQuery", function(k, sorts, separate)
  sorted = tostring(sorts[1].sortOrder) .. " " .. tostring(sorts[1].reverseSort)
  if raises then error("the client raised") end
  return search0(k, sorts, separate)
end)
-- known[id]: what GetItemKeyInfo gives for an item the main double does not know (3): nil until set
local known = {}
local keyInfo0 = C_AuctionHouse.GetItemKeyInfo
rawset(C_AuctionHouse, "GetItemKeyInfo", checked("C_AuctionHouse.GetItemKeyInfo", function(k)
  if k.itemID == 3 then return known[3] end
  return keyInfo0(k)
end))
local s, m

-- The case: rows held before the command are not the answer; the first update after it is.
open()
tiers[1] = { { 70, 5 } }   -- rows held before the command: never its answer
s = ht("price 1")
check("price ITEM: SendSearchQuery for the bare key, by price; it runs",
  res(s) == "pending" and calls[1] == "search 1 0 0 false" and #calls == 1)
check("... by price, ascending", sorted == "0 false")
check("... its query counted for its key", HelloTradeDB.searches["1:0:0"] == 1)
check("... another command while it runs is busy", res(ht("price 2")) == "busy")
advance(0.4)
check("... rows the client held before it do not end it", res(s) == "pending" and msg("price", s) == nil)
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2)
advance(0.2)
check("... another item's update does not end it", res(s) == "pending")
tiers[1], totals[1] = { { 120, 10 }, { 90, 3, 1 }, { 95, 6 }, { 90, 4, 2 } }, 500   -- the update's rows
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 1)
advance(0.2)
m = mm("price", s)
check("... its item's update after it started: ok", res(s) == "ok")
check("... the price message from the rows at the end: the lowest unit, its units, own units at it, the client's total",
  m.item == 1 and m.unit == 90 and m.qty == 7 and m.own == 3 and m.total == 500)
check("... the price message comes before the result", before(s, "price"))
check("... then buy ... upto counts the same rows, less own units", res(ht("buy 1 20 100 upto")) == "pending"
  and calls[#calls] == "start 1 10")

-- An update in the command's own frame (the same GetTime) may answer an earlier query: not counted.
open()
tiers[1] = { { 90, 3 } }
s = ht("price 1")
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 1)
advance(0.4)
check("an update in the command's own frame does not end it", res(s) == "pending")
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 1)
advance(0.2)
check("... a later one does", res(s) == "ok" and mm("price", s).unit == 90)

-- No rows listed: ok with a price message of zeros.
open()
tiers[1] = nil   -- the client holds results with no rows
s = ht("price 1")
advance(0.2)
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 1)
advance(0.2)
m = mm("price", s)
check("no rows listed: ok, price 0, 0, 0, 0", res(s) == "ok" and m.unit == 0 and m.qty == 0 and m.own == 0 and m.total == 0)

-- The client holds no results even after an update: noanswer at 10 s, no price message.
open()
tiers[1] = false
s = ht("price 1")
advance(0.2)
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 1)
advance(9.6)
check("no results held: still running at 9.8 s", res(s) == "pending")
advance(0.4)
check("... noanswer at 10 s, no price message", res(s) == "noanswer" and msg("price", s) == nil)
check("... the next command is not busy", res(ht("price 1")) == "pending")

-- The deadline: 0.4.30 looks at the update itself, so an update at 9.9 s ends it ok; one after 10 s is too late.
open()
tiers[1] = { { 90, 3 } }
s = ht("price 1")
advance(10.05)
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 1)
check("an update at 10.05 s: noanswer at 10 s, no price message", res(s) == "noanswer" and msg("price", s) == nil)
open()
tiers[1] = { { 90, 3 } }
s = ht("price 1")
advance(9.9)
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 1)
check("an update at 9.9 s, between the 9.8 s and the 10 s looks: ok at the update, with its price",
  res(s) == "ok" and (msg("price", s) or {}).unit == 90)

-- A query that raises: its deadline was armed first, so it still ends.
open()
raises = true
s = ht("price 1")
local raised = #errors
raises = false
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 1)
advance(10.2)
check("a query that raises: noanswer at 10 s, no price message; the next command is not busy",
  raised == 1 and res(s) == "noanswer" and msg("price", s) == nil and res(ht("price 1")) == "pending")
table.remove(errors)

-- An item the client did not know yet turns out a non-commodity: refused at that look.
open()
s = ht("price 3")
advance(0.2)
check("an unknown item: still running", res(s) == "pending")
known[3] = { itemID = 3, battlePetSpeciesID = 0, itemName = "Item3", quality = 1, iconFileID = 134400, isPet = false,
  isCommodity = false, isEquipment = false }
advance(0.2)
m = mm("not done", s)
check("... known as a non-commodity: refused, not done verb 6 why 3", res(s) == "refused" and m.verb == 6 and m.why == 3)
known[3] = nil

-- Two prices of one key: each counted, each ended by an update after its own start.
open()
tiers[1] = { { 90, 3 } }
local p1 = ht("price 1")
advance(0.2)
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 1)
advance(0.2)
local p2 = ht("price 1")
advance(0.4)
check("a second price of the key: the first update does not end it", res(p1) == "ok" and res(p2) == "pending")
check("... both queries counted", HelloTradeDB.searches["1:0:0"] == 2 and count("^search 1 0 0") == 2)
tiers[1] = { { 85, 1 } }
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 1)
advance(0.2)
check("... its own later update ends it with the new rows", res(p2) == "ok" and mm("price", p2).unit == 85)

-- A non-commodity the client knows: refused, not done verb 6 why 3, nothing sent.
open()
s = ht("price 9")
m = mm("not done", s)
check("price of a non-commodity: refused, not done verb 6 why 3, nothing sent",
  res(s) == "refused" and m.verb == 6 and m.id == 9 and m.why == 3 and #calls == 0)

-- An item the client does not know yet (3): the query goes; its update ends it.
open()
tiers[3] = { { 40, 2 } }
s = ht("price 3")
check("price of an item the client does not know yet: the query goes", res(s) == "pending" and calls[1] == "search 3 0 0 false")
advance(0.2)
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 3)
advance(0.2)
check("... its update ends it ok", res(s) == "ok" and mm("price", s).unit == 40 and mm("price", s).total == 2)

-- cancel and mode off: cancelled, no price message, no second result.
for _, how in ipairs({ "cancel", "mode off" }) do
  open()
  tiers[1] = { { 90, 3 } }
  s = ht("price 1")
  ht(how)
  advance(0.2)
  fire("COMMODITY_SEARCH_RESULTS_UPDATED", 1)
  advance(0.4)
  local n = 0
  for _, x in ipairs(HelloTrade.messages) do if x.seq == s and x.kind == "result" and x.result ~= "pending" then n = n + 1 end end
  check("price, " .. how .. ": cancelled, no price message, one result",
    res(s) == "cancelled" and msg("price", s) == nil and n == 1)
end

-- The checks before any call.
open()
for _, line in ipairs({ "price", "price x", "price 0", "price 1 2", "price 1234567890123456" }) do
  check("'" .. line .. "' is bad, nothing sent", res(ht(line)) == "bad" and #calls == 0)
end
fire("AUCTION_HOUSE_CLOSED")
check("price with the house closed: closed", res(ht("price 1")) == "closed" and #calls == 0)

-- The strip: kind 15, the body in this order (414-strip section 8).
local E = HelloTrade.strip
local b = E.message({ n = 7, kind = "price", seq = 5, item = 2589, unit = 150, qty = 3, own = 1, total = 40 })
check("the strip carries price as kind 15: seq, item, unit, qty, own, total",
  b == string.char(0, 7, 15, 8, 5, 157, 20, 150, 1, 3, 1, 40))

check("no addon error (price)", #errors == 0 and #violations == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_price_test"))
chunk()
