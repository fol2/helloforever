-- HelloTrade 0.4.12: `empty SLOT` and `bag ITEM SLOT` (414 section 15.9), on tests/hellotrade_test.lua's test double
-- (its set-up part, up to its first case). `empty` moves one thing (the bag's first item, else the bag itself) into
-- the first empty slot of another general bag, in the command's own hardware event; `bag ITEM SLOT` puts a bag into
-- an empty bag slot (1 to 5). No swap, and the end never touches the cursor.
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
-- bags[b] exists (4 slots, the main double) for the backpack and each equipped bag; family[b] its bagFamily ("nil":
-- the client gives none). GUIDs live beside the client's tables: gid[item table] (else the table's own name) and
-- eqG[inventory id] for the bag in a bag slot. cursor: { id, guid, t = the item's table, b, s } for an item picked
-- from a bag slot, or { id, guid, inv } for a bag picked from its bag slot. A pickup with the cursor empty takes the
-- slot's item; with the cursor full onto an empty slot it puts the thing down there (the move).
-- Flags f: downFails (a put-down not taken), pickFails (raises, takes nothing), pickRaises (takes it, then raises),
-- downRaises, fillOnPick = { b, s } (that slot filled during the pickup), lockOnDown (a moved thing locked until the
-- test clears it), clearFails (ClearCursor does nothing), readFails (GetContainerItemInfo raises), slotsFail
-- (GetContainerNumSlots raises), guidBlank (every GUID ""), cursorBlank (the cursor's GUID ""), cursorRaises.
-- For `bag`: putRefused (the client keeps the bag on the cursor, as for a bag a slot does not take), putOther (the
-- slot gets another copy: another GUID), fillInvOnPick = inventory id (that bag slot filled during the pickup),
-- invFails (GetInventoryItemID raises), invSeq = { inv = id, ... } (that slot's reads give these ids in turn),
-- swapGuid (a put-down item gets another GUID), watchTimer (the first pickup records whether a 1 s end is armed).
-- putError = { type, text } (0.4.18: the client says an error during PutItemInBag, as UI_ERROR_MESSAGE).
-- bindAsk (0.4.19: the bag binds when equipped: PutItemInBag fires EQUIP_BIND_CONFIRM and keeps it on the cursor, pending;
-- EquipPendingItem(slot) equips it), equipRaises, putRaises (PutItemInBag raises), askOnClear (ClearCursor and
-- EquipPendingItem fire a bind confirmation for slot 35 first).
NUM_BAG_SLOTS = 4
local equipped, eqG, family, cursor, picks, f = {}, {}, {}, nil, true, {}
local pend   -- 0.4.19: the bag slot of a put that waits for the bind confirmation
local gid = setmetatable({}, { __mode = "k" })
local function guidOf(t) return t and (gid[t] or tostring(t)) or "" end
rawset(ItemLocation, "CreateFromEquipmentSlot", function(_, inv) return { equipmentSlotIndex = inv } end)
addTo("C_Container", C_Container, "ContainerIDToInventoryID", function(b) return 30 + b end)
addTo("C_Container", C_Container, "GetContainerNumFreeSlots", function(b)
  local n = 0
  if bags[b] then for s = 1, 4 do if not bags[b][s] then n = n + 1 end end end
  if family[b] == "nil" then return n, nil end
  return n, family[b] or 0
end)
local info0, slots0 = C_Container.GetContainerItemInfo, C_Container.GetContainerNumSlots
addTo("C_Container", C_Container, "GetContainerItemInfo", function(b, s)
  if f.readFails then error("the client raised") end
  return info0(b, s)
end)
addTo("C_Container", C_Container, "GetContainerNumSlots", function(b)
  if f.slotsFail then error("the client raised") end
  return slots0(b)
end)
addTo("C_Container", C_Container, "PickupContainerItem", function(b, s)
  inSlash("PickupContainerItem")
  rec("pickup " .. b .. " " .. s)
  if cursor then
    if f.downRaises then error("the client raised") end
    if f.downFails or bags[b][s] then return end
    if cursor.inv then   -- a bag from its bag slot
      local t = item(cursor.id)
      gid[t], bags[b][s] = cursor.guid, t
      equipped[cursor.inv], eqG[cursor.inv], bags[cursor.inv - 30] = nil, nil, nil
    else
      bags[b][s], bags[cursor.b][cursor.s] = cursor.t, nil
    end
    if f.lockOnDown then bags[b][s].isLocked = true end
    if f.swapGuid then gid[bags[b][s]] = "copy" end
    cursor = nil
    return
  end
  if f.watchTimer and f.armed == nil then
    f.armed = false
    for _, t in ipairs(timers) do if not t.every and math.abs(t.at - (now + 1)) < 1e-9 then f.armed = true end end
  end
  if f.pickFails then error("the client raised") end
  if picks == "other" then cursor = { id = 2589, guid = "other", t = bags[0][1], b = 0, s = 1 }
  elseif bags[b][s] then
    local t = bags[b][s]
    cursor = { id = t.itemID, guid = guidOf(t), t = t, b = b, s = s }
  end
  if f.fillOnPick then bags[f.fillOnPick[1]][f.fillOnPick[2]] = item(999) end
  if f.fillInvOnPick then equipped[f.fillInvOnPick], eqG[f.fillInvOnPick] = 4498, "filled" end
  if f.pickRaises then error("the client raised") end
end)
PickupBagFromSlot = checked("PickupBagFromSlot", function(inv)
  inSlash("PickupBagFromSlot")
  rec("pickbag " .. inv)
  if equipped[inv] then cursor = { id = equipped[inv], guid = eqG[inv], inv = inv } end
end)
addTo("C_Item", C_Item, "GetItemInfoInstant", function(id)
  return id, "Container", "Bag", (id >= 4500 and id < 4600) and "INVTYPE_BAG" or "", 1, 1, 0
end)
addTo("C_Item", C_Item, "GetItemGUID", function(loc)
  if f.guidBlank then return "" end
  if loc.cursor then
    if f.cursorRaises then error("the client raised") end
    return f.cursorBlank and "" or loc.cursor.guid
  end
  if loc.equipmentSlotIndex then return eqG[loc.equipmentSlotIndex] or "" end
  return guidOf(bags[loc.bagID] and bags[loc.bagID][loc.slotIndex])
end)
C_Cursor = api("C_Cursor", { GetCursorItem = function()
  if cursor then
    local c = cursor
    return { cursor = c, IsBagAndSlot = function() return c.inv == nil end }
  end
end })
InCombatLockdown = checked("InCombatLockdown", function() return combat end)
CursorHasItem = checked("CursorHasItem", function() return cursor ~= nil end)
ClearCursor = checked("ClearCursor", function() rec("clear"); if f.askOnClear then fire("EQUIP_BIND_CONFIRM", 35, ItemLocation:CreateFromBagAndSlot(0, 2)) end; if not f.clearFails then cursor = nil end end)
GetInventoryItemID = checked("GetInventoryItemID", function(_, inv)
  if f.invFails then error("the client raised") end
  if f.invSeq and inv == f.invSeq.inv and #f.invSeq > 0 then return table.remove(f.invSeq, 1) end
  return equipped[inv]
end)
PutItemInBag = checked("PutItemInBag", function(inv)   -- equips the cursor's bag into an empty bag slot
  inSlash("PutItemInBag")
  rec("put " .. inv)
  if f.putRaises then error("the client raised") end
  if f.putError then fire("UI_ERROR_MESSAGE", f.putError[1], f.putError[2]) end
  if f.bindAsk and cursor and not equipped[inv] then
    pend = inv
    fire("EQUIP_BIND_CONFIRM", inv, ItemLocation:CreateFromBagAndSlot(cursor.b, cursor.s))
    return
  end
  if equipped[inv] then violations[#violations + 1] = "PutItemInBag onto a bag slot that holds a bag (a swap)"; return end
  if not cursor or f.putRefused then return end
  equipped[inv], eqG[inv], bags[inv - 30] = cursor.id, f.putOther and "copy" or cursor.guid, {}
  bags[cursor.b][cursor.s], cursor = nil, nil
  return false
end)
EquipPendingItem = checked("EquipPendingItem", function(inv)   -- the EQUIP_BIND dialog's Accept
  inSlash("EquipPendingItem")
  rec("equip " .. inv)
  if f.askOnClear then fire("EQUIP_BIND_CONFIRM", 35, ItemLocation:CreateFromBagAndSlot(0, 2)) end
  if f.equipRaises then error("the client raised") end
  if pend ~= inv or not cursor then return end
  equipped[inv], eqG[inv], bags[inv - 30] = cursor.id, cursor.guid, {}
  bags[cursor.b][cursor.s], cursor, pend = nil, nil, nil
end)
local function fresh()
  reset()
  equipped, eqG, family, cursor, picks, f = {}, {}, {}, nil, true, {}
  pend = nil
  for b = 1, 4 do equipped[30 + b], eqG[30 + b], bags[b] = 4400 + b, "bag" .. b, {} end
  bags[0] = { [1] = item(2589, 5) }   -- the backpack: slot 1 full, 2 to 4 empty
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
local function emptied(s)   -- a seq's `emptied` as "slot item left bag"
  local m = msg("emptied", s)
  return m and (m.slot .. " " .. m.item .. " " .. m.left .. " " .. m.bag)
end
local function ends(s, kind)   -- a seq's results other than `pending`, and its messages of that kind
  local r, e = 0, 0
  for _, m in ipairs(HelloTrade.messages) do
    if m.seq == s and m.kind == "result" and m.result ~= "pending" then r = r + 1 end
    if m.seq == s and m.kind == kind then e = e + 1 end
  end
  return r .. " " .. e
end
local function order(s, ...)   -- 0.4.18: a seq's messages of these kinds, in this order, each once
  local want, n = { ... }, 0
  for _, m in ipairs(HelloTrade.messages) do
    if m.seq == s and not (m.kind == "result" and m.result == "pending") then
      n = n + 1
      if m.kind ~= want[n] then return false end
    end
  end
  return n == #want
end
local function at(b, sl) return bags[b] and bags[b][sl] and bags[b][sl].itemID end
local function logged(text)   -- the log holds a line that holds this text
  for _, l in ipairs(HelloTradeDB.log) do if l:find(text, 1, true) then return true end end
  return false
end

-- `empty SLOT`: one item, the bag's first, to the first empty slot of another general bag; ok once it is there.
fresh()
bags[1] = { [2] = item(100), [3] = item(101) }
local s = ht("empty 1")
check("empty: the bag's first item picked up and put in the first empty slot (bag 0 slot 2)",
  res(s) == "pending" and table.concat(calls, ",") == "pickup 1 2,pickup 0 2" and at(0, 2) == 100)
check("empty: its log line", logged(("empty %d: item 100 to bag 0 slot 2; stopped: none"):format(s)))
check("empty: another command while it runs is busy", res(ht("empty 2")) == "busy" and res(ht("bag 4501")) == "busy")
fire("BAG_UPDATE_DELAYED")
check("empty: at the bag update the item is in its place: ok, emptied first (slot 1, item 100, 1 left, bag 4401)",
  res(s) == "ok" and before(s, "emptied") and emptied(s) == "1 100 1 4401")
fire("BAG_UPDATE_DELAYED")
advance(1)
check("empty: one result and one emptied, after the event and the timer", ends(s, "emptied") == "1 1")
s = ht("empty 1")
fire("BAG_UPDATE_DELAYED")
check("empty again: the next item (101) to the next empty slot", res(s) == "ok" and emptied(s) == "1 101 0 4401"
  and at(0, 3) == 101 and next(bags[1]) == nil)

-- The bag itself, once it holds no item: picked up from its bag slot, put down in the first empty slot.
s = ht("empty 1")
check("empty, the bag empty: the bag from its bag slot (PickupBagFromSlot) to the first empty slot",
  table.concat(calls, ",", #calls - 1) == "pickbag 31,pickup 0 4" and at(0, 4) == 4401 and equipped[31] == nil)
fire("BAG_UPDATE_DELAYED")
check("empty: ... ok, emptied 1 4401 0 0 (the slot now empty)", res(s) == "ok" and emptied(s) == "1 4401 0 0")
check("empty: ... the bag keeps its GUID in its new place", guidOf(bags[0][4]) == "bag1")
check("empty: no bag left in the slot: why 19", nd(ht("empty 1")) == "7 1 19 0")

-- The end waits for the server: the thing still locked in its place is not there yet.
fresh()
bags[1] = { [1] = item(100) }
f.lockOnDown = true
s = ht("empty 1")
fire("BAG_UPDATE_DELAYED")
check("empty: its item still locked in its place: not done at the bag update", res(s) == "pending")
bags[0][2].isLocked = false
fire("BAG_UPDATE_DELAYED")
check("empty: ... the lock gone: ok at the next bag update", res(s) == "ok" and emptied(s) == "1 100 0 4401")
fresh()
bags[1] = { [1] = item(100) }
f.lockOnDown = true
s = ht("empty 1")
advance(0.9)
check("empty: still running at 0.9 s", res(s) == "pending")
advance(0.1)
check("empty: at 1 s still locked: failed, emptied 1 0 0 4401 (no item counted moved)", res(s) == "failed"
  and emptied(s) == "1 0 0 4401" and ends(s, "emptied") == "1 1")

-- The place: never its own bag, a profession bag, a bag with no family given, or the reagent bag (5).
fresh()
bags[0] = { [1] = item(1), [2] = item(2), [3] = item(3), [4] = item(4) }
bags[1] = { [1] = item(21), [2] = item(22), [3] = item(23), [4] = item(24) }
bags[2] = { [1] = item(100) }
equipped[35], eqG[35], bags[5] = 4599, "bag5", {}
family[3] = 8
bags[4] = { [1] = item(41) }
s = ht("empty 2")
check("empty: its place skips its own bag, a profession bag and the reagent bag: bag 4 slot 2",
  table.concat(calls, ",") == "pickup 2 1,pickup 4 2" and at(4, 2) == 100)
fresh()
bags[0] = { [1] = item(1), [2] = item(2), [3] = item(3), [4] = item(4) }
bags[1] = { [1] = item(21), [2] = item(22), [3] = item(23), [4] = item(24) }
bags[2] = { [1] = item(100) }
bags[4] = { [1] = item(41), [2] = item(42), [3] = item(43), [4] = item(44) }
family[3] = "nil"
calls = {}
s = ht("empty 2")
check("empty: a bag whose family the client does not give is no place: why 17, nothing called",
  nd(s) == "7 2 17 0" and #calls == 0)
fresh()
equipped[35], eqG[35], bags[5] = 4599, "bag5", { [1] = item(300) }
s = ht("empty 5")
check("empty 5: the reagent bag's item to the first empty slot", table.concat(calls, ",") == "pickup 5 1,pickup 0 2")

-- The checks before any call: refused, `not done` verb 7, the id is the slot; nothing called; in the spec's order.
local function refusedWith(line, why)
  calls = {}
  local q = ht(line)
  return res(q) == "refused" and nd(q) == ("7 " .. line:match("%d+$") .. " " .. why .. " 0") and #calls == 0
    and msg("emptied", q) == nil
end
fresh()
bags[1] = { [1] = item(100) }
bags[1][1].isLocked = true
cursor = { id = 2589, guid = guidOf(bags[0][1]), t = bags[0][1], b = 0, s = 1 }
combat = true
check("empty: in combat (the cursor full, an item locked): why 11", refusedWith("empty 1", 11))
combat = false
check("empty: the cursor holds an item (an item locked): why 13, left there", refusedWith("empty 1", 13)
  and cursor ~= nil)
cursor = nil
equipped[32], bags[2] = nil, nil
check("empty: no bag in the slot: why 19", refusedWith("empty 2", 19))
check("empty: its first item locked: why 18", refusedWith("empty 1", 18))
bags[1][1].isLocked = false
bags[0] = { [1] = item(1), [2] = item(2), [3] = item(3), [4] = item(4) }
bags[3] = { [1] = item(9), [2] = item(10), [3] = item(11), [4] = item(12) }
bags[4] = { [1] = item(13), [2] = item(14), [3] = item(15), [4] = item(16) }
check("empty: no empty slot in another general bag: why 17", refusedWith("empty 1", 17))
bags[4][4] = nil
f.guidBlank = true
check("empty: the thing's GUID empty: why 14", refusedWith("empty 1", 14))
f.guidBlank = false
local all = true
for _, line in ipairs({ "empty", "empty 0", "empty 6", "empty x", "empty 1 2" }) do
  local q = ht(line)
  if res(q) ~= "bad" then all = false; out("  not bad: " .. line .. " -> " .. tostring(res(q))) end
end
check("empty: lines that do not parse, or a slot outside 1 to 5, are bad", all)

-- A move that stops: its own thing back from the cursor at once (by its GUID only); the end never touches it.
local function stopped(set, want, clears, text)
  fresh()
  bags[1] = { [1] = item(100) }
  set()
  local q = ht("empty 1")
  local n = #errors
  local ok1 = table.concat(calls, ",") == want and count("^clear") == clears
    and logged(("empty %d: item 100 to bag 0 slot 2; stopped: %s"):format(q, text))
  if not ok1 then out("  calls " .. table.concat(calls, ",")) end
  f = {}
  advance(1)
  return ok1 and n == 0 and res(q) == "failed" and emptied(q) == "1 0 1 4401" and ends(q, "emptied") == "1 1"
end
check("empty: the put-down not taken: its item back (ClearCursor), failed",
  stopped(function() f.downFails = true end, "pickup 1 1,pickup 0 2,clear", 1, "the put-down did not take")
  and cursor == nil)
check("empty: the pickup gives the cursor another item: no put-down, no clear, the other item left there",
  stopped(function() picks = "other" end, "pickup 1 1", 0, "the cursor did not get it") and cursor ~= nil
  and cursor.guid == "other")
check("empty: its place filled during the pickup: no put-down, its item back, the other item untouched",
  stopped(function() f.fillOnPick = { 0, 2 } end, "pickup 1 1,clear", 1, "its place filled") and at(0, 2) == 999
  and at(1, 1) == 100 and cursor == nil)
check("empty: the pickup raises before taking it: no clear, no addon error",
  stopped(function() f.pickFails = true end, "pickup 1 1", 0, "the client raised:"))
check("empty: the pickup takes it, then raises: its item back at once",
  stopped(function() f.pickRaises = true end, "pickup 1 1,clear", 1, "the client raised:")
  and cursor == nil)
check("empty: the put-down raises: its item back at once",
  stopped(function() f.downRaises = true end, "pickup 1 1,pickup 0 2,clear", 1, "the client raised:")
  and cursor == nil)
check("empty: the cursor's GUID blank: unknown, nothing cleared",
  stopped(function() f.cursorBlank = true end, "pickup 1 1", 0, "the cursor did not get it") and cursor ~= nil)
check("empty: the cursor's GUID read raises: unknown, nothing cleared",
  stopped(function() f.cursorRaises = true end, "pickup 1 1", 0, "the cursor did not get it") and cursor ~= nil)

fresh()
bags[1] = { [1] = item(100) }
f.downFails, f.clearFails = true, true
s = ht("empty 1")
f.downFails = false
advance(1)
check("empty: a clear that leaves its item on the cursor: one clear only, failed, a log line at the end",
  count("^clear") == 1 and cursor ~= nil and res(s) == "failed"
  and logged(("empty %d: its item is on the cursor at the end (left there)"):format(s)))

fresh()
bags[1] = { [1] = item(100) }
s = ht("empty 1")
cursor = { id = 100, guid = guidOf(bags[0][2]), t = bags[0][2], b = 0, s = 2 }   -- a person picks it up again
bags[0][2].isLocked = true   -- a picked-up item stays in its slot, locked, until it is put down
advance(1)
check("empty: a person picks its item up during the wait: failed, and the end leaves the cursor alone",
  res(s) == "failed" and count("^clear") == 0 and cursor ~= nil)

fresh()
bags[1] = { [1] = item(100) }
s = ht("empty 1")
f.readFails = true
advance(1)
f.readFails = false
check("empty: its read raises at the end: failed, emptied 1 0 255 255, once; the next is not busy",
  res(s) == "failed" and emptied(s) == "1 0 255 255" and ends(s, "emptied") == "1 1" and res(ht("empty 2")) ~= "busy")

for _, how in ipairs({ "cancel", "mode off" }) do
  fresh()
  bags[1] = { [1] = item(100) }
  s = ht("empty 1")
  ht(how)
  fire("BAG_UPDATE_DELAYED")
  advance(1)
  check("empty, " .. how .. " while it runs: emptied, then cancelled, once; the move made stays",
    res(s) == "cancelled" and before(s, "emptied") and emptied(s) == "1 100 0 4401" and ends(s, "emptied") == "1 1")
end

-- `bag ITEM SLOT`: into that bag slot, which must be empty; 1 to 5.
fresh()
equipped[31], eqG[31], bags[1] = nil, nil, nil   -- an earlier bag slot empty too
equipped[33], eqG[33], bags[3] = nil, nil, nil
bags[0][2] = item(4501)
s = ht("bag 4501 3")
check("bag ITEM SLOT: an empty bag slot: that slot, not the first empty one", table.concat(calls, ",") == "pickup 0 2,put 33")
fire("BAG_UPDATE_DELAYED")
advance(1)
check("bag ITEM SLOT: ... ok when it holds the bag; one bagged, one result", res(s) == "ok" and equipped[33] == 4501
  and before(s, "bagged") and ends(s, "bagged") == "1 1")

fresh()
bags[0][2] = item(4599)
s = ht("bag 4599 5")
check("bag ITEM 5: a reagent bag into the reagent bag slot", table.concat(calls, ",") == "pickup 0 2,put 35")

fresh()
bags[0][2] = item(4501)
calls = {}
s = ht("bag 4501 2")
check("bag ITEM SLOT: a bag in the slot (even an empty one): refused, why 16, nothing called",
  res(s) == "refused" and nd(s) == "4 4501 16 0" and #calls == 0)
equipped[32], eqG[32], bags[2] = nil, nil, nil
combat = true
check("bag ITEM SLOT: in combat: why 11", nd(ht("bag 4501 2")) == "4 4501 11 0")
combat = false
check("bag ITEM SLOT: not in the bags: why 1", nd(ht("bag 4509 2")) == "4 4509 1 0")
check("bag ITEM SLOT: not a bag: why 12", nd(ht("bag 2589 2")) == "4 2589 12 0")
cursor = { id = 2589, guid = guidOf(bags[0][1]), t = bags[0][1], b = 0, s = 1 }
check("bag ITEM SLOT: the cursor holds an item: why 13", nd(ht("bag 4501 2")) == "4 4501 13 0")
cursor = nil
f.guidBlank = true
calls = {}
check("bag ITEM SLOT: the bag's GUID empty: why 14, nothing called", nd(ht("bag 4501 2")) == "4 4501 14 0"
  and #calls == 0)
f.guidBlank = false
all = true
for _, line in ipairs({ "bag 4501 0", "bag 4501 6", "bag 4501 x", "bag 4501 2 3" }) do
  local q = ht(line)
  if res(q) ~= "bad" then all = false; out("  not bad: " .. line .. " -> " .. tostring(res(q))) end
end
check("bag ITEM SLOT: a slot outside 1 to 5, or more words, is bad", all)
s = ht("bag 4501 2")
f.slotsFail = true
fire("BAG_UPDATE_DELAYED")
f.slotsFail = false
local m = msg("bagged", s)
check("bag: the bags unreadable at its end: bagged with 255 after, then ok, once", res(s) == "ok" and m ~= nil
  and m.after == 255 and ends(s, "bagged") == "1 1")
fresh()
bags[0][2] = item(4501)
check("bag ITEM with no slot and every slot full: why 10, unchanged", nd(ht("bag 4501")) == "4 4501 10 0")

-- Round 1 of the redesign's review (#530). `bag ITEM SLOT` puts its own bag back only in its own hardware event: the
-- client refuses a bag a slot does not take (a normal bag in slot 5) and keeps it on the cursor.
local function refusedPut(how)
  fresh()
  bags[0][2] = item(4501)
  f.putRefused = true
  local q = ht("bag 4501 5")
  local own = table.concat(calls, ",") == "pickup 0 2,put 35,clear" and cursor == nil
    and logged(("bag %d: item 4501 to bag slot 35; stopped: the put-down did not take"):format(q))
  calls = {}
  cursor = { id = 4501, guid = guidOf(bags[0][2]), t = bags[0][2], b = 0, s = 2 }   -- a person picks it up again
  bags[0][2].isLocked = true
  if how then ht(how) else fire("BAG_UPDATE_DELAYED"); advance(1) end
  return own and count("^clear") == 0 and cursor ~= nil and ends(q, "bagged") == "1 1" and before(q, "bagged")
    and equipped[35] == nil and res(q) == (how and "cancelled" or "failed")
    and logged(("bag %d: its bag is on the cursor at the end (left there)"):format(q))
end
check("bag ITEM 5, a normal bag the slot refuses: put back in its own event; failed at 1 s; a person's re-pick of it stays",
  refusedPut())
check("... the same at a cancel", refusedPut("cancel"))
check("... the same at mode off; then mode is off", refusedPut("mode off") and res(ht("bags")) == "off")

-- The bag slot read again just before PutItemInBag: filled during the pickup, no put (never a swap), its bag back.
fresh()
bags[0][2] = item(4501)
equipped[33], eqG[33], bags[3] = nil, nil, nil
f.fillInvOnPick = 33
s = ht("bag 4501 3")
check("bag ITEM SLOT: the slot filled during the pickup: no PutItemInBag, its bag back at once",
  table.concat(calls, ",") == "pickup 0 2,clear" and cursor == nil and at(0, 2) == 4501
  and logged(("bag %d: item 4501 to bag slot 33; stopped: its slot filled"):format(s)))
f.fillInvOnPick = nil
advance(1)
check("... failed at 1 s (another bag holds the slot)", res(s) == "failed" and ends(s, "bagged") == "1 1")

-- A read that raises before any call: one `failed`, nothing called, nothing running; the seq keeps that result.
for _, line in ipairs({ "bag 4501 3", "empty 1" }) do
  fresh()
  bags[0][2] = item(4501)
  bags[1] = { [1] = item(100) }
  equipped[33], eqG[33], bags[3] = nil, nil, nil
  f.readFails = true
  s = ht(line)
  f.readFails = false
  check(line .. ": a read raises before any call: failed once, nothing called, a log line",
    res(s) == "failed" and ends(s, "bagged") == "1 0" and ends(s, "emptied") == "1 0" and #calls == 0
    and logged(("%s %d: a read raised:"):format(line:match("^%a+"), s)))
  check("... the next command is not busy; the same seq again answers failed",
    res(ht("bag 4509")) == "refused" and (function() slash(s .. " " .. line); return res(s) == "failed" end)())
end

-- The end's read raises: `bagged` and one `failed` at 1 s; the command ends.
fresh()
bags[0][2] = item(4501)
equipped[33], eqG[33], bags[3] = nil, nil, nil
f.putRefused = true
s = ht("bag 4501 3")
f.invFails = true
fire("BAG_UPDATE_DELAYED")
advance(1)
f.invFails = false
check("bag: the bag slot unreadable at the bag update and at 1 s: bagged, failed, once; the next is not busy",
  res(s) == "failed" and ends(s, "bagged") == "1 1" and res(ht("bag 4509")) == "refused" and #errors == 0)

-- The proof is this very bag (its GUID in the slot): another copy there is not its end.
fresh()
bags[0][2] = item(4501)
equipped[33], eqG[33], bags[3] = nil, nil, nil
f.putOther = true
s = ht("bag 4501 3")
fire("BAG_UPDATE_DELAYED")
advance(1)
check("bag: the slot holds another copy of the bag (another GUID): failed, not ok", res(s) == "failed"
  and equipped[33] == 4501)
fresh()
bags[1] = { [1] = item(100) }
f.swapGuid = true
s = ht("empty 1")
fire("BAG_UPDATE_DELAYED")
advance(1)
check("empty: its place holds the same item id with another GUID: failed, emptied item 0", res(s) == "failed"
  and emptied(s) == "1 0 0 4401")

-- The 1 s end is armed before the first call.
for _, line in ipairs({ "bag 4501 3", "empty 1" }) do
  fresh()
  bags[0][2] = item(4501)
  bags[1] = { [1] = item(100) }
  equipped[33], eqG[33], bags[3] = nil, nil, nil
  f.watchTimer = true
  ht(line)
  check(line .. ": its 1 s end is armed before the pickup", f.armed == true)
end

-- The place: room only in the reagent bag is no room; no room comes before a blank GUID.
fresh()
bags[0] = { [1] = item(1), [2] = item(2), [3] = item(3), [4] = item(4) }
bags[1] = { [1] = item(100) }
for b = 2, 4 do bags[b] = { [1] = item(b), [2] = item(b), [3] = item(b), [4] = item(b) } end
equipped[35], eqG[35], bags[5] = 4599, "bag5", {}
check("empty: room only in the reagent bag: why 17", refusedWith("empty 1", 17))
f.guidBlank = true
check("empty: no room and a blank GUID: why 17 (room first)", refusedWith("empty 1", 17))

-- `emptied` comes from the read that decided the end: a later read that differs changes nothing.
fresh()
bags[1] = { [1] = item(100) }
s = ht("empty 1")
f.invSeq = { inv = 31, 4401, 777 }
fire("BAG_UPDATE_DELAYED")
check("empty: emptied from the deciding read (bag 4401), not a second one", res(s) == "ok" and emptied(s) == "1 100 0 4401")

-- Cancel and mode off with a person holding its thing again: nothing cleared; after mode off, trade commands are off.
for _, how in ipairs({ "cancel", "mode off" }) do
  fresh()
  bags[1] = { [1] = item(100) }
  f.downFails = true
  s = ht("empty 1")
  f.downFails = false
  calls = {}
  cursor = { id = 100, guid = guidOf(bags[1][1]), t = bags[1][1], b = 1, s = 1 }
  bags[1][1].isLocked = true
  ht(how)
  check("empty, " .. how .. ", a person holding its item again: cancelled, nothing cleared",
    res(s) == "cancelled" and count("^clear") == 0 and cursor ~= nil
    and res(ht("bags")) == (how == "mode off" and "off" or "ok"))
end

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
check("the strip: emptied is kind 17: seq, slot, item, left, bag",
  E.message({ kind = "emptied", n = 302, seq = 9, slot = 2, item = 100, left = 3, bag = 4402 })
    == bytes(302, 17, { 9, 2, 100, 3, 4402 }))

-- HelloTrade 0.4.18: a `bag` or `empty` that ends `failed` at its 1 s end says why in the strip: `not done` (verb 4 or
-- 7) before `bagged` or `emptied`, why 22 its place filled, 23 the client raised, 24 the put-down did not take, 25 the
-- calls ran and the end did not see the move; error: the last client error (UI_ERROR_MESSAGE's errorType) while it ran.
fresh()
bags[0][2] = item(4501)
f.putRefused, f.putError = true, { 641, "That item does not go in that container." }
s = ht("bag 4501 5")
f.putError = nil
check("0.4.18 bag: the client's error during the put is logged as information",
  logged(("bag %d: the client said (%d): That item does not go in that container."):format(s, 641)))
check("0.4.18 bag: no not done while it runs", nd(s) == nil)
advance(1)
check("0.4.18 bag ITEM 5, the put-down not taken, the client's error 641: failed with not done 4 4501 24 641 first",
  res(s) == "failed" and nd(s) == "4 4501 24 641" and order(s, "not done", "bagged", "result"))
fresh()
bags[0][2] = item(4501)
equipped[33], eqG[33], bags[3] = nil, nil, nil
f.fillInvOnPick = 33
s = ht("bag 4501 3")
f.fillInvOnPick = nil
advance(1)
check("0.4.18 bag: its slot filled during the pickup: not done why 22, error 0", res(s) == "failed"
  and nd(s) == "4 4501 22 0")
fresh()
bags[0][2] = item(4501)
equipped[33], eqG[33], bags[3] = nil, nil, nil
f.putOther = true
s = ht("bag 4501 3")
advance(1)
check("0.4.18 bag: the calls ran, another copy in the slot: not done why 25", res(s) == "failed"
  and nd(s) == "4 4501 25 0")
fresh()
bags[0][2] = item(4501)
equipped[33], eqG[33], bags[3] = nil, nil, nil
s = ht("bag 4501 3")
fire("BAG_UPDATE_DELAYED")
advance(1)
check("0.4.18 bag: ok: no not done", res(s) == "ok" and nd(s) == nil)
fresh()
bags[0][2] = item(4501)
f.putRefused = true
s = ht("bag 4501 5")
ht("cancel")
check("0.4.18 bag: cancelled: no not done", res(s) == "cancelled" and nd(s) == nil)
for _, c in ipairs({ { "downFails", 24 }, { "pickRaises", 23 }, { "downRaises", 23 }, { "cursorBlank", 14 } }) do
  fresh()
  bags[1] = { [1] = item(100) }
  f[c[1]] = true
  s = ht("empty 1")
  f = {}
  advance(1)
  check(("0.4.18 empty, %s: not done 7 1 %d 0 before emptied"):format(c[1], c[2]),
    res(s) == "failed" and nd(s) == ("7 1 %d 0"):format(c[2]) and order(s, "not done", "emptied", "result"))
end
fresh()
bags[1] = { [1] = item(100) }
f.fillOnPick = { 0, 2 }
s = ht("empty 1")
f = {}
advance(1)
check("0.4.18 empty: its place filled: why 22", res(s) == "failed" and nd(s) == "7 1 22 0")
fresh()
bags[1] = { [1] = item(100) }
fire("UI_ERROR_MESSAGE", 50, "The merchant doesn't want that item.")
s = ht("empty 1")
fire("BAG_UPDATE_DELAYED")
check("0.4.18 empty: an error before the command is not its error; ok, no not done", res(s) == "ok" and nd(s) == nil)


fresh()
bags[0][2] = item(4501)
f.putRefused, f.putError = true, { 641, "first" }
s = ht("bag 4501 5")
f.putError = nil
fire("UI_ERROR_MESSAGE", 700, "second")
advance(1)
check("0.4.18 bag: two client errors while it runs: the last one (700)", nd(s) == "4 4501 24 700")
fire("UI_ERROR_MESSAGE", 50, "after its end")
bags[0][2] = item(4501)
f.putRefused = true
s = ht("bag 4501 5")
advance(1)
check("0.4.18 bag: an error after an earlier command's end is not the next one's: failed, error 0",
  res(s) == "failed" and nd(s) == "4 4501 24 0")

-- HelloTrade 0.4.19: a bag that binds when equipped. The client asks first (EQUIP_BIND_CONFIRM) and keeps it on the
-- cursor; with no `bind` word the bag goes back and the end says why 26; with `bind` the command accepts at once
-- (EquipPendingItem, as the dialog's Accept does) in its own hardware event.
fresh()
bags[0][2] = item(4501)
f.bindAsk = true
s = ht("bag 4501 5")
check("0.4.19 bag ITEM 5, a bag that binds, no bind word: no equip, put back at once",
  table.concat(calls, ",") == "pickup 0 2,put 35,clear" and cursor == nil and at(0, 2) == 4501
  and logged(("bag %d: item 4501 to bag slot 35; stopped: the client asks to bind it"):format(s)))
advance(1)
check("0.4.19 ... failed with not done 4 4501 26 0, then bagged", res(s) == "failed" and nd(s) == "4 4501 26 0"
  and order(s, "not done", "bagged", "result") and equipped[35] == nil)
fresh()
bags[0][2] = item(4501)
f.bindAsk = true
s = ht("bag 4501 5 bind")
check("0.4.19 bag ITEM 5 bind: the bind accepted in its own event; the bag in slot 5, nothing on the cursor",
  table.concat(calls, ",") == "pickup 0 2,put 35,equip 35" and cursor == nil and equipped[35] == 4501
  and res(s) == "pending")
fire("BAG_UPDATE_DELAYED")
check("0.4.19 ... ok at the bag update, no not done", res(s) == "ok" and nd(s) == nil)
fresh()
bags[0][2] = item(4501)
equipped[33], eqG[33], bags[3] = nil, nil, nil
f.bindAsk = true
s = ht("bag 4501 bind")
fire("BAG_UPDATE_DELAYED")
check("0.4.19 bag ITEM bind (no slot): the first empty bag slot (33)", res(s) == "ok" and equipped[33] == 4501
  and table.concat(calls, ",") == "pickup 0 2,put 33,equip 33")
fresh()
bags[0][2] = item(4501)
equipped[33], eqG[33], bags[3] = nil, nil, nil
s = ht("bag 4501 3 bind")
fire("BAG_UPDATE_DELAYED")
check("0.4.19 bag ITEM SLOT bind, a bag that does not bind: no confirmation, no equip call, ok",
  res(s) == "ok" and table.concat(calls, ",") == "pickup 0 2,put 33")
fresh()
bags[0][2] = item(4501)
f.bindAsk, f.equipRaises = true, true
s = ht("bag 4501 5 bind")
f.equipRaises = false
check("0.4.19 bag ... bind, the accept raises: put back at once", cursor == nil and at(0, 2) == 4501
  and logged(("bag %d: item 4501 to bag slot 35; stopped: the client raised:"):format(s)))
advance(1)
check("0.4.19 ... failed, not done why 23", res(s) == "failed" and nd(s) == "4 4501 23 0")
for _, line in ipairs({ "bag 4501 5 bound", "bag 4501 bind 5", "bag bind", "bag 4501 5 bind bind" }) do
  fresh()
  bags[0][2] = item(4501)
  check(("0.4.19 %q: bad"):format(line), res(ht(line)) == "bad" and #calls == 0)
end
fresh()
bags[0][2] = item(4501)
equipped[33], eqG[33], bags[3] = nil, nil, nil
f.putRefused = true
s = ht("bag 4501 3")
fire("EQUIP_BIND_CONFIRM", 31, ItemLocation:CreateFromBagAndSlot(0, 1))
check("0.4.19 a bind confirmation while a bag waits, after its put: not its own (no log line)",
  not logged(("bag %d: the client asks to bind it"):format(s)))
advance(1)
fresh()
fire("EQUIP_BIND_CONFIRM", 35, ItemLocation:CreateFromBagAndSlot(0, 2))
check("0.4.19 a bind confirmation with no command: nothing called, nothing posted", #calls == 0 and #errors == 0)


-- Round 1 of #544: a stopped move is not made by the command, whoever puts the bag in during the wait.
for _, how in ipairs({ "update", "timer" }) do
  fresh()
  bags[0][2] = item(4501)
  f.bindAsk = true
  s = ht("bag 4501 5")
  f.bindAsk = false
  local t = bags[0][2]   -- a person equips the returned bag by hand before the end
  equipped[35], eqG[35], bags[5], bags[0][2] = 4501, guidOf(t), {}, nil
  if how == "update" then fire("BAG_UPDATE_DELAYED") end
  advance(1)
  check("0.4.19 round 1: no bind, a person equips it before the end (" .. how .. "): failed, why 26, not ok",
    res(s) == "failed" and nd(s) == "4 4501 26 0" and ends(s, "bagged") == "1 1")
end
fresh()
bags[0][2] = item(4501)
f.putRaises = true
s = ht("bag 4501 5")
f.putRaises = false
fire("EQUIP_BIND_CONFIRM", 35, ItemLocation:CreateFromBagAndSlot(0, 2))
check("0.4.19 round 1: the put raises; a later confirmation is not its own", res(s) == "pending"
  and not logged(("bag %d: the client asks to bind it"):format(s)))
advance(1)
check("0.4.19 round 1: ... failed, why 23", res(s) == "failed" and nd(s) == "4 4501 23 0")


-- Round 2 of #544: the gate is open only through PutItemInBag, not through the accept or the clear.
for _, line in ipairs({ "bag 4501 3", "bag 4501 3 bind" }) do
  fresh()
  bags[0][2] = item(4501)
  equipped[33], eqG[33], bags[3] = nil, nil, nil
  f.putRefused, f.askOnClear = line == "bag 4501 3", true
  if line ~= "bag 4501 3" then f.bindAsk, f.askOnClear = true, true end
  s = ht(line)
  f.askOnClear = false
  local n = 0
  for _, l in ipairs(HelloTradeDB.log) do if l:find(("bag %d: the client asks to bind it (slot 35)"):format(s), 1, true) then n = n + 1 end end
  check(("0.4.19 round 2, %s: a confirmation during the clear or the accept is not its own"):format(line), n == 0)
  advance(1)
end


check("no addon error", #errors == 0)
check("no restricted call outside the slash command", #violations == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_swap_test"))
chunk()
