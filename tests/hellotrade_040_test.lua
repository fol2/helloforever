-- HelloTrade 0.4.0 (docs/specs/414.md, section 15): `search ITEM` for a commodity and `bag ITEM`, on the test double of
-- tests/hellotrade_test.lua (its set-up part, up to its first case), with the calls 0.4.0 adds held to the same fixtures.
-- Run: lua5.1 tests/hellotrade_040_test.lua
local f = assert(io.open("tests/hellotrade_test.lua"))
local src = f:read("*a")
f:close()
local cut = assert(src:find("\n-- 0. The test double refuses what the client does not do.", 1, true),
  "tests/hellotrade_test.lua: its first case is not where this test expects it")

local cases = [==[
-- The doubles 0.4.0 adds. The commodity search results: { quantity, unitPrice } a row.
local crows, cfull = {}, true
local function addTo(ns, t, name, fn) rawset(t, name, checked(ns .. "." .. name, fn)) end
addTo("C_AuctionHouse", C_AuctionHouse, "GetNumCommoditySearchResults", function() return #crows end)
addTo("C_AuctionHouse", C_AuctionHouse, "GetCommoditySearchResultsQuantity", function()
  local n = 0
  for _, r in ipairs(crows) do n = n + r[1] end
  return n
end)
addTo("C_AuctionHouse", C_AuctionHouse, "GetCommoditySearchResultInfo", function(id, i)
  local r = crows[i]
  return r and { itemID = id, quantity = r[1], unitPrice = r[2], auctionID = 500 + i, owners = {},
    totalNumberOfOwners = 1, numOwnerItems = 0, containsOwnerItem = false, containsAccountItem = false } or nil
end)
addTo("C_AuctionHouse", C_AuctionHouse, "HasFullCommoditySearchResults", function() return cfull end)

-- The bags: item ids 4500 to 4599 are bags. Bag slot b is inventory id 30 + b (the client's CONTAINER_BAG_OFFSET).
-- equipped: inventory id -> item id; cursor: the bag slot picked up; equips: PutItemInBag equips the cursor's bag.
NUM_BAG_SLOTS = 4
local equipped, cursor, combat, equips = {}, nil, false, true
addTo("C_Container", C_Container, "ContainerIDToInventoryID", function(b) return 30 + b end)
addTo("C_Container", C_Container, "PickupContainerItem", function(b, s) rec("pickup " .. b .. " " .. s); cursor = { b, s } end)
addTo("C_Item", C_Item, "GetItemInfoInstant", function(id)
  return id, "Container", "Bag", (id >= 4500 and id < 4600) and "INVTYPE_BAG" or "", 1, 1, 0
end)
InCombatLockdown = checked("InCombatLockdown", function() return combat end)
CursorHasItem = checked("CursorHasItem", function() return cursor ~= nil end)
ClearCursor = checked("ClearCursor", function() rec("clear"); cursor = nil end)
GetInventoryItemID = checked("GetInventoryItemID", function(_, inv) return equipped[inv] end)
PutItemInBag = checked("PutItemInBag", function(inv)
  rec("put " .. inv)
  if not (cursor and equips) then return end
  local b, s = cursor[1], cursor[2]
  equipped[inv], bags[b][s], bags[inv - 30], cursor = bags[b][s].itemID, nil, {}, nil
  return false
end)
local function fresh()
  reset()
  crows, cfull, equipped, cursor, combat, equips = {}, true, {}, nil, false, true
end
local function nd(s)   -- a seq's `not done` as "verb id why error"
  local m = msg("not done", s)
  return m and (m.verb .. " " .. m.id .. " " .. m.why .. " " .. m.error)
end
local function before(s, kind)   -- a seq's message of a kind comes before its result
  local k, r
  for i, m in ipairs(HelloTrade.messages) do
    if m.seq == s and m.kind == kind then k = i end
    if m.seq == s and m.kind == "result" then r = i end
  end
  return k ~= nil and r ~= nil and k < r
end

-- 15.1 `search ITEM`: a commodity, by item id, with gear search off.
fresh()
check("search ITEM: the house closed is closed", res(ht("search 2589")) == "closed" and #calls == 0)
fire("AUCTION_HOUSE_SHOW")
local s = ht("search 2589")
check("search ITEM: SendSearchQuery for the bare item key, by price, in flight",
  res(s) == "pending" and calls[1] == "search 2589 0 0 false" and S().inflight == "search")
check("search ITEM: another search while it runs is busy", res(ht("search 2590")) == "busy")
crows = { { 20, 150 }, { 5, 160 } }
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2590)
check("search ITEM: the results of another item are raw; it still runs",
  res(s) == "pending" and msg("event") ~= nil and msg("event").event == "COMMODITY_SEARCH_RESULTS_UPDATED"
    and msg("event").a1 == 2590)
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
local m = msg("found", s)
check("search ITEM: ok, with a found message first",
  res(s) == "ok" and before(s, "found") and S().inflight == nil)
check("search ITEM: found holds item 2589, quantity 25, lowest unit 150, rows 2, full 1",
  m ~= nil and m.item == 2589 and m.qty == 25 and m.unit == 150 and m.rows == 2 and m.full == 1)

fresh()
fire("AUCTION_HOUSE_SHOW")
cfull = false
s = ht("search 2589")
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
m = msg("found", s)
check("search ITEM: no rows: unit 0, rows 0, quantity 0; not full: 0",
  res(s) == "ok" and m ~= nil and m.qty == 0 and m.unit == 0 and m.rows == 0 and m.full == 0)

-- Not a commodity: known at once (refused, nothing sent), or by the client's answer for an item it did not know.
fresh()
fire("AUCTION_HOUSE_SHOW")
s = ht("search 9")
check("search ITEM: gear the client knows is refused, not done verb 5 why 3, nothing sent",
  res(s) == "refused" and nd(s) == "5 9 3 0" and before(s, "not done") and #calls == 0)
s = ht("search 3")
check("search ITEM: an item the client does not know yet is searched", res(s) == "pending" and calls[1] == "search 3 0 0 false")
fire("ITEM_SEARCH_RESULTS_UPDATED", key(3))
check("search ITEM: item results for it: refused, not done verb 5 why 3",
  res(s) == "refused" and nd(s) == "5 3 3 0" and before(s, "not done") and S().inflight == nil)
s = ht("search 3")
advance(10)
check("search ITEM: no answer in 10 s is noanswer", res(s) == "noanswer" and S().inflight == nil)

-- The line: one number of at most 15 digits; two numbers stay bad (the gear form takes three).
fresh()
fire("AUCTION_HOUSE_SHOW")
local all = true
for _, line in ipairs({ "search", "search x", "search 0", "search 1234567890123456", "search 1 2" }) do
  local q = ht(line)
  if res(q) ~= "bad" then all = false; out("  not bad: " .. line .. " -> " .. tostring(res(q))) end
end
check("search ITEM: lines that do not parse are bad", all and #calls == 0)
check("search ITEM: gear search with three numbers is still unsupported while gear is off",
  res(ht("search 9 5 0")) == "unsupported")

-- 15.2 `bag ITEM`: the first bag of that item id into the first empty bag slot; the house need not be open.
fresh()
bags[0] = { [1] = item(4501), [2] = item(2589, 5) }
bags[1] = { [1] = item(4502) }
equipped[31] = 4400   -- bag slot 1 holds a bag; slot 2 (inventory id 32) is the first empty one
s = ht("bag 4502")
check("bag: picks the item up from its bag slot and puts it in the first empty bag slot",
  res(s) == "pending" and calls[1] == "pickup 1 1" and calls[2] == "put 32" and #calls == 2)
check("bag: another bag while it runs is busy", res(ht("bag 4501")) == "busy")
fire("AUCTION_HOUSE_SHOW")
check("bag: a search while it runs is busy", res(ht("search 2589")) == "busy")
fire("BAG_UPDATE_DELAYED")
m = msg("bagged", s)
check("bag: at the bag update the slot holds it: ok, with a bagged message first",
  res(s) == "ok" and before(s, "bagged") and equipped[32] == 4502)
check("bag: bagged holds item 4502, inventory id 32, slots 8 before and 12 after",
  m ~= nil and m.item == 4502 and m.inv == 32 and m.before == 8 and m.after == 12)
check("bag: nothing on the cursor, so no clear", count("^clear") == 0)

fresh()
bags[0] = { [1] = item(4501) }
equips = false   -- the client does not equip it: the bag stays on the cursor
s = ht("bag 4501")
fire("BAG_UPDATE_DELAYED")
check("bag: a bag update while the slot is still empty does not end it", res(s) == "pending")
advance(1)
m = msg("bagged", s)
check("bag: 1 s with the slot empty: failed, with a bagged message first",
  res(s) == "failed" and before(s, "bagged") and m ~= nil and m.inv == 31 and m.before == 4 and m.after == 4)
check("bag: the bag left on the cursor is put back (ClearCursor)", count("^clear") == 1 and cursor == nil)

-- The checks before any call: refused with `not done`, verb 4, and nothing done.
fresh()
bags[0] = { [1] = item(4501), [2] = item(2589, 5) }
local function refused(line, why)
  calls = {}
  local q = ht(line)
  return res(q) == "refused" and nd(q) == ("4 " .. line:match("%d+$") .. " " .. why .. " 0") and #calls == 0
end
check("bag: not in the bags: why 1", refused("bag 4509", 1))
check("bag: not a bag: why 12", refused("bag 2589", 12))
combat = true
check("bag: in combat: why 11", refused("bag 4501", 11))
combat = false
equipped = { [31] = 4400, [32] = 4400, [33] = 4400, [34] = 4400 }
check("bag: no empty bag slot: why 10", refused("bag 4501", 10))
all = true
for _, line in ipairs({ "bag", "bag x", "bag 0", "bag 1 2", "bag 1234567890123456" }) do
  local q = ht(line)
  if res(q) ~= "bad" then all = false; out("  not bad: " .. line .. " -> " .. tostring(res(q))) end
end
check("bag: lines that do not parse are bad", all)


-- The strip carries both new messages (414-strip section 8): kind 13 found, kind 14 bagged, the body in the spec's order.
local E = HelloTrade.strip
local function bytes(n, kind, vals)
  local body = {}
  for _, v in ipairs(vals) do E.varint(body, v) end
  local o = { math.floor(n / 256), n % 256, kind, #body }
  for _, b in ipairs(body) do o[#o + 1] = b end
  local p = {}
  for i, b in ipairs(o) do p[i] = string.char(b) end
  return table.concat(p)
end
check("the strip: found is kind 13: seq, item, quantity, lowest unit, rows, full",
  E.message({ kind = "found", n = 300, seq = 7, item = 2589, qty = 25, unit = 150, rows = 2, full = 1 })
    == bytes(300, 13, { 7, 2589, 25, 150, 2, 1 }))
check("the strip: bagged is kind 14: seq, item, inventory id, slots before, slots after",
  E.message({ kind = "bagged", n = 301, seq = 8, item = 4502, inv = 32, before = 8, after = 12 })
    == bytes(301, 14, { 8, 4502, 32, 8, 12 }))

check("no addon error", #errors == 0)
check("no restricted call outside the slash command", #violations == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_040_test"))
chunk()
