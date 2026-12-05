-- HelloTrade 0.4.25: a gear-form search (`search ITEM LEVEL SUFFIX`) of a commodity is `refused` (414 section 15.1),
-- on tests/hellotrade_test.lua's test double (its set-up part, up to its first case).
-- Run: lua5.1 tests/hellotrade_gearcommodity_test.lua
local f = assert(io.open("tests/hellotrade_test.lua"))
local src = f:read("*a")
f:close()
local cut = assert(src:find("\n-- 0. The test double refuses what the client does not do.", 1, true),
  "tests/hellotrade_test.lua: its first case is not where this test expects it")

local cases = [==[
local function open()   -- a fresh install, mode on, gear on, the house open
  reset()
  ht("gear on")
  fire("AUCTION_HOUSE_SHOW")
end
local function notDone(s)   -- the `not done` message of a seq, or nil
  for _, m in ipairs(HelloTrade.messages) do
    if m.kind == "not done" and m.seq == s then return m end
  end
end
local info0 = C_AuctionHouse.GetItemKeyInfo
local known3   -- what the client knows of item 3 (the double: nothing)
rawset(C_AuctionHouse, "GetItemKeyInfo", function(k)
  if k.itemID == 3 and known3 ~= nil then
    return { itemID = 3, battlePetSpeciesID = 0, itemName = "Item3", quality = 1, iconFileID = 134400, isPet = false,
      isCommodity = known3, isEquipment = not known3 }
  end
  return info0(k)
end)
local function finals(s)   -- the seq's results other than `pending`
  local o = {}
  for _, x in ipairs(HelloTrade.messages) do
    if x.kind == "result" and x.seq == s and x.result ~= "pending" then o[#o + 1] = x.result end
  end
  return o
end
local s, m

-- Live on 5 Dec 2026 a gear-form search of a commodity (item 10308, level 60) got only the item's commodity results,
-- ended `noanswer` at 10 s, and its retry was `busy`. A commodity the client knows: `refused` at once, nothing sent.
open()
s = ht("search 2589 60 0")
m = notDone(s)
check("search ITEM LEVEL SUFFIX of a known commodity: refused at once, nothing sent",
  res(s) == "refused" and #calls == 0)
check("... after a not done: verb 5 search, the item, why 27", m ~= nil and m.verb == 5 and m.id == 2589 and m.why == 27)
check("... no request in flight", S().inflight == nil)

-- The client does not know the item yet: the query goes; once the client knows it as a commodity, its commodity
-- results end the search `refused`, and the retry is refused at once, not `busy`.
open()
known3 = nil
s = ht("search 3 60 0")
check("search ITEM LEVEL SUFFIX of an unknown item: the query goes", res(s) == "pending" and calls[1] == "search 3 60 0 false")
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
check("... another item's commodity results: still pending", res(s) == "pending")
known3 = true
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 3)
m = notDone(s)
check("... its own item's commodity results, the client knowing it as a commodity: refused",
  res(s) == "refused" and m ~= nil and m.verb == 5 and m.id == 3 and m.why == 27)
check("... its request no longer in flight", S().inflight == nil)
advance(10.5)
check("... past its 10 s: one end only, refused", #finals(s) == 1 and finals(s)[1] == "refused")
local n = #calls
local r = ht("search 3 60 0")
check("... the retry: refused at once, not busy, nothing sent", res(r) == "refused" and #calls == n)

-- Its own item's commodity results after its 10 s (before the deadline's timer runs), or after its house closed and
-- opened again: `noanswer` at its 10 s, as before, never `refused`.
open()
known3 = nil
s = ht("search 3 60 0")
now = now + 10.1   -- the clock past the deadline, no timer run yet
known3 = true
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 3)
check("search ITEM LEVEL SUFFIX: its item's commodity results after its 10 s: not refused", notDone(s) == nil)
advance(0.5)
check("... noanswer, one end only", #finals(s) == 1 and finals(s)[1] == "noanswer")
open()
known3 = nil
s = ht("search 3 60 0")
fire("AUCTION_HOUSE_CLOSED")
fire("AUCTION_HOUSE_SHOW")
known3 = true
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 3)
check("... after its house closed and opened again: not refused", notDone(s) == nil)
advance(10.2)
check("... noanswer at 10 s, one end only", #finals(s) == 1 and finals(s)[1] == "noanswer")

-- The item's commodity results with the client knowing it as gear (or not at all) change nothing.
open()
known3 = nil
s = ht("search 3 60 0")
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 3)
check("search ITEM LEVEL SUFFIX: its item's commodity results, the item not known: still pending", res(s) == "pending")
known3 = false
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 3)
check("... the item known as gear: still pending", res(s) == "pending" and notDone(s) == nil)
advance(10.2)
check("... then noanswer at 10 s as before", res(s) == "noanswer")

-- A gear item is not refused: the query goes as before.
open()
s = ht("search 9 5 0")
check("search ITEM LEVEL SUFFIX of a gear item: the query goes", res(s) == "pending" and calls[1] == "search 9 5 0 false")

known3 = nil
check("no addon error (gear commodity 0.4.25)", #errors == 0 and #violations == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_gearcommodity_test"))
chunk()
