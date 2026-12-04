-- HelloTrade 0.4.12: `empty SLOT` and `bag ITEM SLOT` (414 section 15.9), on tests/hellotrade_test.lua's test double
-- (its set-up part, up to its first case). `empty` moves a bag's items into empty slots of the other general bags in
-- the command's own hardware event; `bag ITEM SLOT` puts a bag into that bag slot, swapping out an empty bag.
-- Run: lua5.1 tests/hellotrade_swap_test.lua
local f = assert(io.open("tests/hellotrade_test.lua"))
local src = f:read("*a")
f:close()
local cut = assert(src:find("\n-- 0. The test double refuses what the client does not do.", 1, true),
  "tests/hellotrade_test.lua: its first case is not where this test expects it")

local cases = [==[
local function addTo(ns, t, name, fn) rawset(t, name, checked(ns .. "." .. name, fn)) end
local function inSlash(name) if not hw then violations[#violations + 1] = name .. " outside the slash command" end end

-- The bags (as tests/hellotrade_040_test.lua): ids 4500 to 4599 are bags; bag slot b is inventory id 30 + b.
-- bags[b] exists (4 slots, the main double) for the backpack and each equipped bag. family[b]: the bag's bagFamily
-- ("nil": the client gives none). An item's GUID: its table's `guid`, else the table's own name; eqGuid[inv]: the
-- GUID of the bag in a bag slot. cursor: { id, bag, slot, guid, the item's table, eq = picked from a bag slot }.
-- A pickup with the cursor empty takes the slot's item; with the cursor full onto an empty slot it puts the item down
-- there (the move). Flags: downFails (the client refuses a put-down; a number: the put-downs it takes first),
-- downRaises, pickFails (raises before), pickRaises (takes the item, then raises), lockOnDown (a moved item stays
-- locked until the test clears it), clearFails (ClearCursor does nothing), readFails (GetContainerItemInfo raises),
-- guidBlank (every GUID ""), eqBlank (a bag slot's GUID ""), putRefused (PutItemInBag does nothing),
-- swapToCursor (the client puts the old bag on the cursor instead of where the new one was).
NUM_BAG_SLOTS = 4
local equipped, eqGuid, family, cursor, picks, f = {}, {}, {}, nil, true, {}
local downs = 0
rawset(ItemLocation, "CreateFromEquipmentSlot", function(_, inv) return { equipmentSlotIndex = inv } end)
local function guidOf(i) return i and (i.guid or tostring(i)) or "" end
addTo("C_Container", C_Container, "ContainerIDToInventoryID", function(b) return 30 + b end)
addTo("C_Container", C_Container, "GetContainerNumFreeSlots", function(b)
  local n = 0
  if bags[b] then for s = 1, 4 do if not bags[b][s] then n = n + 1 end end end
  if family[b] == "nil" then return n, nil end
  return n, family[b] or 0
end)
local info0 = C_Container.GetContainerItemInfo
addTo("C_Container", C_Container, "GetContainerItemInfo", function(b, s)
  if f.readFails then error("the client raised") end
  return info0(b, s)
end)
addTo("C_Container", C_Container, "PickupContainerItem", function(b, s)
  inSlash("PickupContainerItem")
  rec("pickup " .. b .. " " .. s)
  if f.pickFails then error("the client raised") end
  if cursor then
    if f.downRaises then error("the client raised") end
    if f.downFails == true or (f.downFails and downs >= f.downFails) or bags[b][s] then return end
    downs = downs + 1
    bags[b][s], bags[cursor[2]][cursor[3]], cursor = cursor[5], nil, nil
    if f.lockOnDown then bags[b][s].isLocked = true end
  elseif picks == "other" then cursor = { 2589, 0, 4, "other" }
  elseif picks and bags[b][s] then
    local i = bags[b][s]
    cursor = { i.itemID, b, s, guidOf(i), i }
    if f.pickRaises then error("the client raised") end
  end
end)
addTo("C_Item", C_Item, "GetItemInfoInstant", function(id)
  return id, "Container", "Bag", (id >= 4500 and id < 4600) and "INVTYPE_BAG" or "", 1, 1, 0
end)
addTo("C_Item", C_Item, "GetItemGUID", function(loc)
  if f.guidBlank then return "" end
  if loc.guid then return loc.guid end
  if loc.equipmentSlotIndex then return f.eqBlank and "" or eqGuid[loc.equipmentSlotIndex] or "" end
  return guidOf(bags[loc.bagID] and bags[loc.bagID][loc.slotIndex])
end)
C_Cursor = api("C_Cursor", { GetCursorItem = function()
  if cursor then return { guid = cursor[4], IsBagAndSlot = function() return not cursor.eq end } end
end })
InCombatLockdown = checked("InCombatLockdown", function() return combat end)
CursorHasItem = checked("CursorHasItem", function() return cursor ~= nil end)
ClearCursor = checked("ClearCursor", function() rec("clear"); if not f.clearFails then cursor = nil end end)
GetInventoryItemID = checked("GetInventoryItemID", function(_, inv) return equipped[inv] end)
-- PutItemInBag: the cursor's bag goes into the bag slot; a bag already there goes where the new one was (a swap).
PutItemInBag = checked("PutItemInBag", function(inv)
  inSlash("PutItemInBag")
  rec("put " .. inv)
  if not cursor or f.putRefused then return end
  local old, oldGuid, new = equipped[inv], eqGuid[inv], cursor
  equipped[inv], eqGuid[inv], bags[inv - 30] = new[1], new[4], {}
  bags[new[2]][new[3]], cursor = nil, nil
  if old and f.swapToCursor then cursor = { old, nil, nil, oldGuid, eq = true }
  elseif old then bags[new[2]][new[3]] = item(old); bags[new[2]][new[3]].guid = oldGuid end
  return false
end)
local function fresh()
  reset()
  equipped, eqGuid, family, cursor, picks, f, downs = {}, {}, {}, nil, true, {}, 0
  -- four general bags of 4 slots, equipped; the backpack's slot 1 holds 2589
  for b = 1, 4 do equipped[30 + b], eqGuid[30 + b], bags[b] = 4400 + b, "bag" .. b, {} end
  bags[0] = { [1] = item(2589, 5) }
end
local function nd(s)
  local m = msg("not done", s)
  return m and (m.verb .. " " .. m.id .. " " .. m.why .. " " .. m.error)
end
local function before(s, kind)
  local k, r
  for i, m in ipairs(HelloTrade.messages) do
    if m.seq == s and m.kind == kind then k = i end
    if m.seq == s and m.kind == "result" then r = i end
  end
  return k ~= nil and r ~= nil and k < r
end
local function emptied(s)   -- a seq's `emptied` as "slot moved left"
  local m = msg("emptied", s)
  return m and (m.slot .. " " .. m.moved .. " " .. m.left)
end
local function ends(s)   -- a seq's results other than `pending`, and its emptied messages
  local r, e = 0, 0
  for _, m in ipairs(HelloTrade.messages) do
    if m.seq == s and m.kind == "result" and m.result ~= "pending" then r = r + 1 end
    if m.seq == s and m.kind == "emptied" then e = e + 1 end
  end
  return r .. " " .. e
end
local function at(b, sl) return bags[b][sl] and bags[b][sl].itemID end
local function logged(text)   -- the log holds a line that ends with this text
  for _, l in ipairs(HelloTradeDB.log) do if l:sub(-#text) == text then return true end end
  return false
end

-- `empty SLOT`: the moves, in order, into the room (bag 0 up, slot 1 up, across bags), then ok at the bag update.
fresh()
bags[0][3], bags[0][4] = item(3), item(4)   -- the backpack's one empty slot is 2; then bag 2 (bag 1 is the source)
bags[1] = { [1] = item(100), [3] = item(101, 2) }
local s = ht("empty 1")
check("empty: picks each item up and puts it in the next empty slot of the other bags, in order",
  res(s) == "pending" and table.concat(calls, ",") == "pickup 1 1,pickup 0 2,pickup 1 3,pickup 2 1")
check("empty: another command while it runs is busy", res(ht("empty 2")) == "busy" and res(ht("bag 4501")) == "busy")
fire("BAG_UPDATE_DELAYED")
check("empty: at the bag update the bag is empty: ok, an emptied message first (slot 1, 2 moved, 0 left)",
  res(s) == "ok" and before(s, "emptied") and emptied(s) == "1 2 0")
check("empty: the items are in the room, the bag holds none", at(0, 2) == 100 and at(2, 1) == 101
  and next(bags[1]) == nil and cursor == nil and count("^clear") == 0)
fire("BAG_UPDATE_DELAYED")
advance(1)
check("empty: one result and one emptied, however many ends come", ends(s) == "1 1")
check("empty: its log line: 2 of 2 moved, stopped: none", logged(("empty %d: 2 of 2 moved; stopped: none"):format(s)))

-- The end waits for the server: a moved item still locked is not done.
fresh()
bags[1] = { [1] = item(100) }
f.lockOnDown = true
s = ht("empty 1")
fire("BAG_UPDATE_DELAYED")
check("empty: the bag empty but its moved item still locked: not done at the bag update", res(s) == "pending")
bags[0][2].isLocked = false
fire("BAG_UPDATE_DELAYED")
check("empty: ... the lock gone: ok at the next bag update", res(s) == "ok" and emptied(s) == "1 1 0")

fresh()
bags[1] = { [1] = item(100) }
f.lockOnDown = true
s = ht("empty 1")
advance(0.9)
check("empty: still running at 0.9 s", res(s) == "pending")
advance(0.1)
check("empty: at 1 s its moved item still locked: failed, emptied 1 1 0", res(s) == "failed" and emptied(s) == "1 1 0")

-- The room: not the bag itself, not a profession bag, not a bag whose family the client does not give, never the
-- reagent bag (5).
fresh()
bags[0] = { [1] = item(1), [2] = item(2), [3] = item(3), [4] = item(4) }
bags[1] = { [1] = item(21), [2] = item(22), [3] = item(23), [4] = item(24) }
bags[2] = { [1] = item(100) }
equipped[35], bags[5] = 4599, {}   -- the reagent bag, empty
family[3] = 8                      -- bag 3 a profession bag, empty
s = ht("empty 2")
check("empty: the room skips the bag itself, a profession bag and the reagent bag: bag 4 slot 1",
  table.concat(calls, ",") == "pickup 2 1,pickup 4 1" and at(4, 1) == 100)
advance(1)
check("empty: no bag update in 1 s, the bag empty: ok, with emptied", res(s) == "ok" and emptied(s) == "2 1 0")
fresh()
bags[0] = { [1] = item(1), [2] = item(2), [3] = item(3), [4] = item(4) }
bags[1] = { [1] = item(21), [2] = item(22), [3] = item(23), [4] = item(24) }
bags[2] = { [1] = item(100) }
bags[4] = { [1] = item(41), [2] = item(42), [3] = item(43), [4] = item(44) }
family[3] = "nil"   -- empty slots, but the client gives no family
calls = {}
s = ht("empty 2")
check("empty: a bag whose family the client does not give is no room: why 17", res(s) == "refused"
  and nd(s) == "7 2 17 0" and #calls == 0)

-- The checks before any call: refused, `not done` verb 7, the id is the slot, nothing called; in the spec's order.
local function refusedWith(line, why)
  calls = {}
  local q = ht(line)
  return res(q) == "refused" and nd(q) == ("7 " .. line:match("%d+$") .. " " .. why .. " 0") and #calls == 0
    and msg("emptied", q) == nil
end
fresh()
bags[1] = { [1] = item(100) }
bags[1][1].isLocked = true
cursor = { 2589, 0, 1, tostring(bags[0][1]), bags[0][1] }
combat = true
check("empty: in combat (the cursor full and an item locked too): why 11", refusedWith("empty 1", 11))
combat = false
check("empty: the cursor holds an item (an item locked too): why 13, left there", refusedWith("empty 1", 13)
  and cursor ~= nil)
cursor = nil
equipped[32] = nil
check("empty: no bag in the slot: why 19", refusedWith("empty 2", 19))
check("empty: an item in it is locked: why 18", refusedWith("empty 1", 18))
bags[1][1].isLocked = false
bags[0] = { [1] = item(1), [2] = item(2), [3] = item(3), [4] = item(4) }
bags[2] = { [1] = item(5), [2] = item(6), [3] = item(7), [4] = item(8) }
bags[3] = { [1] = item(9), [2] = item(10), [3] = item(11), [4] = item(12) }
bags[4] = { [1] = item(13), [2] = item(14), [3] = item(15) }
bags[1][2] = item(101)
equipped[35], bags[5] = 4599, {}   -- the reagent bag's 4 empty slots are no room
check("empty: two items, one empty slot in the room: why 17, nothing moved", refusedWith("empty 1", 17)
  and at(1, 1) == 100 and at(1, 2) == 101)
local all = true
for _, line in ipairs({ "empty", "empty 0", "empty 5", "empty x", "empty 1 2" }) do
  local q = ht(line)
  if res(q) ~= "bad" then all = false; out("  not bad: " .. line .. " -> " .. tostring(res(q))) end
end
check("empty: lines that do not parse, or a slot outside 1 to NUM_BAG_SLOTS, are bad", all)

fresh()
s = ht("empty 3")
check("empty: a bag with no item: ok at once, emptied 3 0 0, nothing called",
  res(s) == "ok" and before(s, "emptied") and emptied(s) == "3 0 0" and #calls == 0 and ends(s) == "1 1")

-- A move that fails stops the moves; its own item goes back from the cursor.
fresh()
bags[1] = { [1] = item(100), [2] = item(101) }
f.downFails = true
s = ht("empty 1")
check("empty: the put-down leaves the item on the cursor: the moves stop, the item put back (ClearCursor)",
  table.concat(calls, ",") == "pickup 1 1,pickup 0 2,clear" and cursor == nil)
fire("BAG_UPDATE_DELAYED")
check("empty: a bag update while items remain does not end it", res(s) == "pending")
advance(1)
check("empty: items left at 1 s: failed, emptied 1 0 2", res(s) == "failed" and before(s, "emptied")
  and emptied(s) == "1 0 2")
check("empty: its log line names the stop", logged(("empty %d: 0 of 2 moved; stopped: the put-down did not take"):format(s)))

-- Part of the moves made: the first put-down taken (its item locked until the server takes it), the second refused.
fresh()
bags[1] = { [1] = item(100), [2] = item(101) }
f.downFails, f.lockOnDown = 1, true
s = ht("empty 1")
check("empty: the second put-down refused: the moves stop after one, its item put back",
  table.concat(calls, ",") == "pickup 1 1,pickup 0 2,pickup 1 2,pickup 0 3,clear" and cursor == nil)
fire("BAG_UPDATE_DELAYED")
advance(1)
check("empty: ... failed at 1 s, emptied 1 1 1", res(s) == "failed" and emptied(s) == "1 1 1")
bags[0][2].isLocked, f.downFails, f.lockOnDown = false, nil, nil
local s2 = ht("empty 1")
fire("BAG_UPDATE_DELAYED")
check("empty again (a new seq) once the lock is gone: moves the item left, ok, emptied 1 1 0",
  res(s2) == "ok" and emptied(s2) == "1 1 0" and at(0, 3) == 101 and next(bags[1]) == nil)

fresh()
bags[1] = { [1] = item(100) }
picks = "other"
s = ht("empty 1")
check("empty: the pickup gives the cursor another item: no put-down, the other item left there",
  table.concat(calls, ",") == "pickup 1 1" and cursor ~= nil and cursor[4] == "other")
advance(1)
check("empty: ... failed at 1 s, emptied 1 0 1, still no clear", res(s) == "failed" and emptied(s) == "1 0 1"
  and count("^clear") == 0)

for _, how in ipairs({ "guidBlank" }) do   -- the client documents no nil GUID (the fixture)
  fresh()
  bags[1] = { [1] = item(100) }
  f[how] = true
  s = ht("empty 1")
  check("empty: the client gives " .. how .. ": no pickup", #calls == 0)
  advance(1)
  check("empty: ... failed at 1 s, emptied 1 0 1 (" .. how .. ")", res(s) == "failed" and emptied(s) == "1 0 1")
end

fresh()
bags[1] = { [1] = item(100) }
f.pickFails = true
s = ht("empty 1")
local raised = #errors
advance(1)
check("empty whose PickupContainerItem raises: failed at 1 s with emptied; the next one is not busy",
  raised == 1 and res(s) == "failed" and emptied(s) == "1 0 1" and res(ht("empty 2")) ~= "busy")
table.remove(errors)

fresh()
bags[1] = { [1] = item(100) }
f.pickRaises = true   -- the pickup takes the item, then raises
s = ht("empty 1")
raised = #errors
check("empty whose pickup takes the item and raises: the item on the cursor until the end", raised == 1
  and cursor ~= nil)
advance(1)
check("empty: ... failed at 1 s, its item put back (ClearCursor)", res(s) == "failed" and count("^clear") == 1
  and cursor == nil)
table.remove(errors)

fresh()
bags[1] = { [1] = item(100) }
f.downRaises = true
s = ht("empty 1")
raised = #errors
check("empty whose put-down raises: its item stays on the cursor until the end", raised == 1 and cursor ~= nil)
advance(1)
check("empty: ... failed at 1 s with emptied 1 0 1, its item put back (ClearCursor)",
  res(s) == "failed" and emptied(s) == "1 0 1" and count("^clear") == 1 and cursor == nil)
table.remove(errors)

fresh()
bags[1] = { [1] = item(100) }
f.downFails, f.clearFails = true, true   -- the clear after the stop leaves the item on the cursor
s = ht("empty 1")
check("empty: a clear that leaves its item on the cursor", count("^clear") == 1 and cursor ~= nil)
f.clearFails = false
advance(1)
check("empty: ... the end clears it again", res(s) == "failed" and count("^clear") == 2 and cursor == nil)

fresh()
bags[1] = { [1] = item(100) }
f.downFails = true
s = ht("empty 1")
f.readFails = true   -- the bag cannot be read at the end
advance(1)
f.readFails = false
check("empty: a bag that cannot be read at 1 s: failed, emptied 1 0 255; the next one is not busy",
  res(s) == "failed" and emptied(s) == "1 0 255" and ends(s) == "1 1" and res(ht("empty 2")) ~= "busy")

for _, how in ipairs({ "cancel", "mode off" }) do
  fresh()
  bags[1] = { [1] = item(100) }
  s = ht("empty 1")
  ht(how)
  advance(1)
  check("empty, " .. how .. " while it runs: emptied, then cancelled, once; the move made stays",
    res(s) == "cancelled" and before(s, "emptied") and emptied(s) == "1 1 0" and at(0, 2) == 100 and ends(s) == "1 1")
end

-- `bag ITEM SLOT`: into that bag slot; an empty bag there is swapped out.
fresh()
bags[0][2] = item(4501)
s = ht("bag 4501 2")
check("bag ITEM SLOT: an empty bag in the slot: pickup, then PutItemInBag of that slot",
  res(s) == "pending" and table.concat(calls, ",") == "pickup 0 2,put 32")
fire("BAG_UPDATE_DELAYED")
local m = msg("bagged", s)
check("bag ITEM SLOT: the slot holds it: ok, bagged first; the old bag where the new one was, no clear",
  res(s) == "ok" and before(s, "bagged") and m.inv == 32 and equipped[32] == 4501 and at(0, 2) == 4402
  and count("^clear") == 0 and cursor == nil)

-- The slot holds a bag of the same item id: only the new bag's own GUID in the slot ends it ok.
fresh()
equipped[32] = 4501
bags[0][2] = item(4501)
f.putRefused = true
s = ht("bag 4501 2")
fire("BAG_UPDATE_DELAYED")
check("bag ITEM SLOT: the same item id already there, the swap refused: not ok at the bag update", res(s) == "pending")
advance(1)
check("bag ITEM SLOT: ... failed at 1 s, its new bag put back (ClearCursor)", res(s) == "failed"
  and count("^clear") == 1 and cursor == nil and equipped[32] == 4501)

fresh()
bags[0][2] = item(4501)
f.swapToCursor = true   -- the client leaves the old bag on the cursor
s = ht("bag 4501 2")
fire("BAG_UPDATE_DELAYED")
check("bag ITEM SLOT: the old bag left on the cursor: not ok at the bag update", res(s) == "pending")
advance(1)
check("bag ITEM SLOT: ... failed at 1 s, the old bag put back (ClearCursor)", res(s) == "failed"
  and count("^clear") == 1 and cursor == nil)

fresh()
equipped[31], bags[1] = nil, nil   -- an earlier bag slot empty too
equipped[33], bags[3] = nil, nil
bags[0][2] = item(4501)
s = ht("bag 4501 3")
check("bag ITEM SLOT: an empty bag slot: that slot, not the first empty one",
  table.concat(calls, ",") == "pickup 0 2,put 33")
fire("BAG_UPDATE_DELAYED")
check("bag ITEM SLOT: ... ok when it holds the bag", res(s) == "ok" and equipped[33] == 4501)

fresh()
bags[0][2] = item(4501)
bags[2] = { [4] = item(100) }
calls = {}
s = ht("bag 4501 2")
check("bag ITEM SLOT: the bag in the slot holds an item: refused, not done verb 4 why 16, nothing called",
  res(s) == "refused" and nd(s) == "4 4501 16 0" and #calls == 0)
bags[2][4].isLocked = true
calls = {}
s = ht("bag 4501 2")
check("bag ITEM SLOT: a locked item counts as an item: why 16", nd(s) == "4 4501 16 0" and #calls == 0)
bags[2] = {}
combat = true
check("bag ITEM SLOT: in combat: why 11", nd(ht("bag 4501 2")) == "4 4501 11 0")
combat = false
check("bag ITEM SLOT: not in the bags: why 1", nd(ht("bag 4509 2")) == "4 4509 1 0")
check("bag ITEM SLOT: not a bag: why 12", nd(ht("bag 2589 2")) == "4 2589 12 0")
cursor = { 2589, 0, 1, tostring(bags[0][1]), bags[0][1] }
check("bag ITEM SLOT: the cursor holds an item: why 13", nd(ht("bag 4501 2")) == "4 4501 13 0")
cursor = nil
f.guidBlank = true
calls = {}
check("bag ITEM SLOT: the new bag's GUID empty: why 14, nothing called", nd(ht("bag 4501 2")) == "4 4501 14 0"
  and #calls == 0)
f.guidBlank, f.eqBlank = false, true
calls = {}
check("bag ITEM SLOT: the old bag's GUID empty: why 14, nothing called", nd(ht("bag 4501 2")) == "4 4501 14 0"
  and #calls == 0)
f.eqBlank = false
all = true
for _, line in ipairs({ "bag 4501 0", "bag 4501 5", "bag 4501 x", "bag 4501 2 3" }) do
  local q = ht(line)
  if res(q) ~= "bad" then all = false; out("  not bad: " .. line .. " -> " .. tostring(res(q))) end
end
check("bag ITEM SLOT: a slot outside 1 to NUM_BAG_SLOTS, or more words, is bad", all)
check("bag ITEM with no slot and every slot full: why 10, unchanged", nd(ht("bag 4501")) == "4 4501 10 0")

-- The strip: kind 17 emptied, the body in the spec's order.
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
check("the strip: emptied is kind 17: seq, slot, moved, left",
  E.message({ kind = "emptied", n = 302, seq = 9, slot = 2, moved = 3, left = 1 }) == bytes(302, 17, { 9, 2, 3, 1 }))

check("no addon error", #errors == 0)
check("no restricted call outside the slash command", #violations == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_swap_test"))
chunk()
