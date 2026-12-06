-- HelloTrade 0.4.0 (docs/specs/414.md, section 15): `search ITEM` for a commodity and `bag ITEM`, on the test double of
-- tests/hellotrade_test.lua (its set-up part, up to its first case), with the calls 0.4.0 adds held to the same fixtures.
-- Run: lua5.1 tests/hellotrade_040_test.lua
local f = assert(io.open("tests/hellotrade_test.lua"))
local src = f:read("*a")
f:close()
local cut = assert(src:find("\n-- 0. The test double refuses what the client does not do.", 1, true),
  "tests/hellotrade_test.lua: its first case is not where this test expects it")

local cases = [==[
local function addTo(ns, t, name, fn) rawset(t, name, checked(ns .. "." .. name, fn)) end
-- The three action calls 0.4.0 makes must run inside the slash command (the hardware event), whatever the fixture marks.
local function inSlash(name) if not hw then violations[#violations + 1] = name .. " outside the slash command" end end
local search0 = C_AuctionHouse.SendSearchQuery
local searchFails, putFails, guidBlank, pickFails, guidFails   -- errors the client raises; a GUID given as ""
rawset(C_AuctionHouse, "SendSearchQuery", function(...)
  inSlash("SendSearchQuery")
  if searchFails then error("the client raised") end
  return search0(...)
end)
-- unknown[id]: the client has no item key info for it yet (the main double: only item 3; 9 is gear)
local unknown = {}
local keyInfo0 = C_AuctionHouse.GetItemKeyInfo
addTo("C_AuctionHouse", C_AuctionHouse, "GetItemKeyInfo", function(k)
  if unknown[k.itemID] then return nil end
  return keyInfo0(k)
end)

-- The bags: item ids 4500 to 4599 are bags. Bag slot b is inventory id 30 + b (the client's CONTAINER_BAG_OFFSET).
-- equipped: inventory id -> item id; cursor: { id, bag, slot, guid } of what the cursor holds, picked up from that place;
-- equips: PutItemInBag equips the cursor's bag; picks: PickupContainerItem takes the slot's item.
NUM_BAG_SLOTS = 4
local equipped, cursor, combat, equips, picks = {}, nil, false, true, true
local eqG = {}   -- 0.4.12: inventory id -> the GUID of the bag in that bag slot (the end proves its own bag by it)
rawset(ItemLocation, "CreateFromEquipmentSlot", function(_, inv) return { equipmentSlotIndex = inv } end)
addTo("C_Container", C_Container, "ContainerIDToInventoryID", function(b) return 30 + b end)
addTo("C_Container", C_Container, "PickupContainerItem", function(b, s)
  inSlash("PickupContainerItem")
  rec("pickup " .. b .. " " .. s)
  if pickFails then error("the client raised") end
  if picks == "other" then cursor = { 2589, 0, 2, "other" }   -- the client gives the cursor another item
  elseif picks then cursor = { bags[b][s].itemID, b, s, tostring(bags[b][s]) } end
end)
addTo("C_Item", C_Item, "GetItemInfoInstant", function(id)
  return id, "Container", "Bag", (id >= 4500 and id < 4600) and "INVTYPE_BAG" or "", 1, 1, 0
end)
-- An item's GUID: the bag slot table's own name (each item is its own table); the cursor's, its fourth value.
addTo("C_Item", C_Item, "GetItemGUID", function(loc)
  if guidBlank then return "" end
  if guidFails and loc.guid then error("the client raised") end   -- the cursor's lookup
  if loc.guid then return loc.guid end
  if loc.equipmentSlotIndex then return eqG[loc.equipmentSlotIndex] or "" end
  local i = bags[loc.bagID] and bags[loc.bagID][loc.slotIndex]
  return i and tostring(i) or ""
end)
C_Cursor = api("C_Cursor", { GetCursorItem = function()   -- Blizzard_ObjectAPI's ItemLocation (the call HelloTrade uses)
  if cursor then return { guid = cursor[4] or "none", IsBagAndSlot = function() return true end } end
end })
InCombatLockdown = checked("InCombatLockdown", function() return combat end)
CursorHasItem = checked("CursorHasItem", function() return cursor ~= nil end)
ClearCursor = checked("ClearCursor", function() rec("clear"); cursor = nil end)
GetInventoryItemID = checked("GetInventoryItemID", function(_, inv) return equipped[inv] end)
PutItemInBag = checked("PutItemInBag", function(inv)
  inSlash("PutItemInBag")
  rec("put " .. inv)
  if putFails then error("the client raised") end
  if not (cursor and equips) then return end
  local id, b, s = cursor[1], cursor[2], cursor[3]
  eqG[inv] = cursor[4]
  equipped[inv], bags[b][s], bags[inv - 30], cursor = id, nil, {}, nil
  return false
end)
local function fresh()
  reset()
  unknown, equipped, cursor, combat, equips, picks = {}, {}, nil, false, true, true
  eqG = {}
  searchFails, putFails, guidBlank, pickFails, guidFails = false, false, false, false, false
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
local function seqMsgs(s)   -- the kinds of a seq's messages after its `pending`, in order
  local out = {}
  for _, m in ipairs(HelloTrade.messages) do
    if m.seq == s and m.result ~= "pending" then out[#out + 1] = m.kind end
  end
  return table.concat(out, " ")
end

-- 15.1 `search ITEM`: a commodity by item id, with gear search off. It ends by the client's state (GetItemKeyInfo).
fresh()
check("search ITEM: the house closed is closed", res(ht("search 2589")) == "closed" and #calls == 0)
fire("AUCTION_HOUSE_SHOW")
local s = ht("search 2589")
check("search ITEM: a commodity the client knows: ok at once, nothing sent", res(s) == "ok" and #calls == 0)
s = ht("search 9")
check("search ITEM: gear the client knows: refused, not done verb 5 why 3, nothing sent",
  res(s) == "refused" and nd(s) == "5 9 3 0" and before(s, "not done") and #calls == 0)

unknown[7001] = true
s = ht("search 7001")
check("search ITEM: an item the client does not know: SendSearchQuery for the bare key, by price; it runs",
  res(s) == "pending" and calls[1] == "search 7001 0 0 false" and #calls == 1)
check("search ITEM: another search while it runs is busy", res(ht("search 7002")) == "busy")
fire("ITEM_SEARCH_RESULTS_UPDATED", key(7001))
advance(0.4)
check("search ITEM: no event ends it, only the state: still running while the client has no info",
  res(s) == "pending" and msg("not done", s) == nil)
unknown[7001] = nil
advance(0.2)
check("search ITEM: once the client knows it as a commodity: ok, with no other message",
  res(s) == "ok" and seqMsgs(s) == "result")

unknown[9] = true
s = ht("search 9")
unknown[9] = nil
advance(0.2)
check("search ITEM: once the client knows it as gear: refused, not done verb 5 why 3",
  res(s) == "refused" and nd(s) == "5 9 3 0" and before(s, "not done"))

unknown[7003] = true
s = ht("search 7003")
advance(9.8)
check("search ITEM: still running at 9.8 s", res(s) == "pending")
unknown[7003] = nil   -- the info comes just at the deadline: the deadline wins
advance(0.2)
check("search ITEM: no info in 10 s: noanswer", res(s) == "noanswer")
advance(1)
check("search ITEM: no second result after it ended", seqMsgs(s) == "result")

for _, how in ipairs({ "cancel", "mode off" }) do
  fresh()
  fire("AUCTION_HOUSE_SHOW")
  unknown[7004] = true
  s = ht("search 7004")
  ht(how)
  unknown[7004] = nil
  advance(1)
  check("search ITEM, " .. how .. " while it runs: cancelled, and no second result", res(s) == "cancelled"
    and seqMsgs(s) == "result")
end

-- Results name a key, never a request (the reviews of #498): the bare key (item level 0) belongs to `search ITEM`
-- alone, so the gear form needs an item level of 1 or more, and a one-number search's results, however late, can never
-- be a gear search's.
fresh()
fire("AUCTION_HOUSE_SHOW")
ht("gear on")
check("gear form with item level 0: bad (the bare key is search ITEM's)", res(ht("search 9 0 0")) == "bad")
unknown[9] = true
ht("search 9")
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED")   -- the client holds its query
ht("cancel")
-- 0.4.2: with gear on the one-number search has its request in flight (section 8: a cancelled search's request waits
-- for its answer or its 10 s, one auction request at a time)
check("0.4.2: a gear search right after the cancel: busy while its request is in flight",
  res(ht("search 9 5 0")) == "busy")
advance(10.2)
s = ht("search 9 5 0")
check("a gear search of the same item after it: not busy", res(s) == "pending")
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED")
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))   -- the one-number search's late results
check("... the one-number search's late results are raw: the gear search still waits", res(s) == "pending")
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9, 5, 0))
check("... its own key ends it ok", res(s) == "ok")

-- An error the client raises in the action call: the command's deadline was armed first, so it still ends.
fresh()
fire("AUCTION_HOUSE_SHOW")
unknown[7001] = true
searchFails = true
s = ht("search 7001")
local raised = #errors
advance(10.2)
searchFails = false
check("search ITEM whose SendSearchQuery raises: noanswer at its 10 s; the next one is not busy",
  raised == 1 and res(s) == "noanswer" and res(ht("search 2589")) ~= "busy")
table.remove(errors)

-- 14.6: a one-number search that sends counts as an own call in the open window, at its call.
fresh()
fire("AUCTION_HOUSE_SHOW")
bags[0] = { [2] = item(2589, 20) }
ah.during = { { "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT" } }
local p = ht("post 2589 2 1500 3")
ah.during = {}
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED")
fire("AUCTION_HOUSE_AUCTION_CREATED", 950)
check("the post's window: own calls 1", res(p) == "ok" and msg("posted", p).own == 1)
unknown[7010] = true
ht("search 7010")
fire("OWNED_AUCTIONS_UPDATED")
check("a one-number search that sends: own calls 2 in the window", HelloTrade.state.owned.own == 2)
ht("cancel")
advance(10)
ht("search 2589")   -- known: ends at once, sends nothing
fire("OWNED_AUCTIONS_UPDATED")
check("a one-number search that sends nothing: still 2", HelloTrade.state.owned.own == 2)

-- A gear search (`gear on`) still matches its own key only.
fresh()
fire("AUCTION_HOUSE_SHOW")
ht("gear on")
s = ht("search 9 5 0")
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9, 6, 0))
check("gear search: results for another key of the same item are raw", res(s) == "pending")
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9, 5, 0))
check("gear search: its own key ends it ok, with no not done", res(s) == "ok" and msg("not done", s) == nil)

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
cursor = { 2589, 0, 2 }   -- the player picks something up before the bag update
fire("BAG_UPDATE_DELAYED")
local m = msg("bagged", s)
check("bag: at the bag update the slot holds it: ok, with a bagged message first",
  res(s) == "ok" and before(s, "bagged") and equipped[32] == 4502)
check("bag: bagged holds item 4502, inventory id 32, slots 8 before and 12 after",
  m ~= nil and m.item == 4502 and m.inv == 32 and m.before == 8 and m.after == 12)
check("bag: the player's own item on the cursor is never cleared", count("^clear") == 0 and cursor ~= nil)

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
check("bag: its own bag left on the cursor is put back (ClearCursor)", count("^clear") == 1 and cursor == nil)

-- A second copy of the same bag: the player puts this one back and picks the other up; it is never cleared.
local function secondCopy(how, same)
  fresh()
  bags[0] = { [1] = item(4501), [2] = item(4501) }
  equips = false
  s = ht("bag 4501")
  calls = {}   -- 0.4.12: its own bag went back in its own hardware event; the end clears nothing
  cursor = same and { 4501, 0, 1, "copy" } or { 4501, 0, 2, tostring(bags[0][2]) }
  if how then ht(how) else advance(1) end
  return res(s) ~= "pending" and before(s, "bagged") and count("^clear") == 0 and cursor ~= nil and cursor[4] ~= nil
end
check("bag: a second copy of the same bag on the cursor at the 1 s end stays there", secondCopy())
check("bag: ... and at a cancel", secondCopy("cancel"))
check("bag: ... and at mode off", secondCopy("mode off"))
-- The reviewer's case (#498): a second copy put in the same slot and picked up from there: another GUID.
check("bag: a second copy picked up from the same slot at the 1 s end stays there", secondCopy(nil, true))
check("bag: ... and at a cancel", secondCopy("cancel", true))
check("bag: ... and at mode off", secondCopy("mode off", true))

-- Review of #498: PutItemInBag raises; the 1 s end was armed first, so the command ends. 0.4.12: the error is caught
-- and its own bag goes back at once, in the same hardware event.
fresh()
bags[0] = { [1] = item(4501) }
putFails = true
s = ht("bag 4501")
local raisedBag = #errors
advance(1)
putFails = false
check("bag whose PutItemInBag raises: failed at 1 s, its bag put back from the cursor; the next one is not busy",
  raisedBag == 0 and res(s) == "failed" and count("^clear") == 1 and cursor == nil and res(ht("bag 4501")) ~= "busy")

-- Review of #498: PickupContainerItem raises, or the cursor's GUID lookup at the end does; the command still ends.
fresh()
bags[0] = { [1] = item(4501) }
pickFails = true
s = ht("bag 4501")
local raisedPick = #errors
advance(1)
pickFails = false
check("bag whose PickupContainerItem raises: failed at 1 s with bagged, no clear",
  raisedPick == 0 and res(s) == "failed" and before(s, "bagged") and count("^clear") == 0)
fresh()
bags[0] = { [1] = item(4501) }
equips = false
s = ht("bag 4501")
calls, cursor = {}, { 4501, 0, 1, "copy" }   -- 0.4.12: a person picks a bag up after the command's event
guidFails = true
advance(1)
guidFails = false
check("bag whose cursor GUID lookup raises at the end: failed, the cursor left as it is",
  res(s) == "failed" and before(s, "bagged") and count("^clear") == 0 and cursor ~= nil and #errors == 0)

-- The bag's slot reused: the player puts another item there and picks it up; it is never cleared.
local function reused(how)
  fresh()
  bags[0] = { [1] = item(4501) }
  equips = false
  s = ht("bag 4501")
  calls = {}
  cursor = { 2589, 0, 1 }   -- cloth from the same slot
  if how then ht(how) else advance(1) end
  return res(s) ~= "pending" and count("^clear") == 0 and cursor ~= nil and cursor[1] == 2589
end
check("bag: another item from the same slot on the cursor at the 1 s end stays there", reused())
check("bag: ... and at a cancel", reused("cancel"))
check("bag: ... and at mode off", reused("mode off"))

-- Cancel and mode off while it runs: bagged, then cancelled; an equip that already happened stays.
for _, how in ipairs({ "cancel", "mode off" }) do
  fresh()
  bags[0] = { [1] = item(4501) }
  equips = false
  s = ht("bag 4501")
  ht(how)
  check("bag, " .. how .. " while it runs: bagged, then cancelled; its bag back from the cursor",
    res(s) == "cancelled" and before(s, "bagged") and count("^clear") == 1 and cursor == nil)
  fresh()
  bags[0] = { [1] = item(4501) }
  s = ht("bag 4501")
  ht(how)
  check("bag, " .. how .. " after the equip, before the bag update: cancelled, the bag stays in its slot, no clear",
    res(s) == "cancelled" and equipped[31] == 4501 and count("^clear") == 0)
end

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
cursor = { 2589, 0, 2 }
check("bag: the cursor holds the player's item: why 13, the item left there", refused("bag 4501", 13) and cursor[1] == 2589)
cursor = nil
equipped = { [31] = 4400, [32] = 4400, [33] = 4400, [34] = 4400 }
check("bag: no empty bag slot: why 10", refused("bag 4501", 10))
equipped = {}
picks = false   -- the pickup gives the cursor nothing
calls = {}
s = ht("bag 4501")
check("bag: the pickup does not give the cursor the bag: refused, why 14, no equip",
  res(s) == "refused" and nd(s) == "4 4501 14 0" and calls[1] == "pickup 0 1" and count("^put") == 0 and #calls == 1)
picks = "other"
calls = {}
s = ht("bag 4501")
check("bag: the pickup gives the cursor another item: why 14, no equip, the cursor left as it is",
  res(s) == "refused" and nd(s) == "4 4501 14 0" and count("^put") == 0 and count("^clear") == 0 and cursor[1] == 2589)
cursor, picks = nil, true
guidBlank = true   -- review of #498: two empty GUIDs would match
calls = {}
s = ht("bag 4501")
check("bag: the client gives an empty GUID: why 14 before any pickup",
  res(s) == "refused" and nd(s) == "4 4501 14 0" and #calls == 0 and cursor == nil)
guidBlank = false
all = true
for _, line in ipairs({ "bag", "bag x", "bag 0", "bag 1 2 3", "bag 1234567890123456" }) do
  local q = ht(line)
  if res(q) ~= "bad" then all = false; out("  not bad: " .. line .. " -> " .. tostring(res(q))) end
end
check("bag: lines that do not parse are bad", all)

-- The strip carries the new message (414-strip section 8): kind 13 bagged, the body in the spec's order.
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
check("the strip: bagged is kind 13: seq, item, inventory id, slots before, slots after",
  E.message({ kind = "bagged", n = 301, seq = 8, item = 4502, inv = 32, before = 8, after = 12 })
    == bytes(301, 13, { 8, 4502, 32, 8, 12 }))

check("no addon error", #errors == 0)
check("no restricted call outside the slash command", #violations == 0)
-- HelloTrade 0.4.2 (the trading session, 3 Dec 2026): a non-commodity whose key has item level 0 (a bag, a recipe) has
-- no gear form (level 0 is `bad`), so with `gear on` the one-number `search ITEM` lists its auctions, as the gear form
-- does for its own key. The bare key stays with one form. With gear search off it is refused as before (why 3).
fresh()
fire("AUCTION_HOUSE_SHOW")
ht("gear on")
s = ht("search 9")
check("0.4.2: gear on, a non-commodity the client knows: SendSearchQuery for the bare key; it runs",
  res(s) == "pending" and calls[1] == "search 9 0 0 false" and #calls == 1 and S().inflight == "search")
found = { { 51, 900 }, { 52, 1200 } }
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))
local r = msg("result", s)
check("0.4.2: ... its bare key's results end it ok with the listings, no not done",
  res(s) == "ok" and #r.listings == 2 and r.listings[1].auction == 51 and msg("not done", s) == nil)
check("0.4.2: ... and the next command is not busy", res(ht("search 2589")) == "ok")

fresh()
fire("AUCTION_HOUSE_SHOW")
ht("gear on")
unknown[9] = true
s = ht("search 9")
check("0.4.2: gear on, an item the client does not know: it runs, with its request in flight",
  res(s) == "pending" and calls[1] == "search 9 0 0 false" and S().inflight == "search")
unknown[9] = nil
advance(0.2)
check("0.4.2: ... the client knows it as a non-commodity: it waits for its listings", res(s) == "pending")
found = { { 53, 800 } }
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))
check("0.4.2: ... which end it ok", res(s) == "ok" and #msg("result", s).listings == 1)

fresh()
fire("AUCTION_HOUSE_SHOW")
ht("gear on")
unknown[9] = true
s = ht("search 9")
found = { { 54, 700 } }
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))   -- the listings come before the client's item info
check("0.4.2: listings before the item info end it ok", res(s) == "ok" and #msg("result", s).listings == 1)
unknown[9] = nil
advance(1)
check("0.4.2: ... with no second result", seqMsgs(s) == "listing result")

fresh()
fire("AUCTION_HOUSE_SHOW")
ht("gear on")
unknown[7020] = true
s = ht("search 7020")
unknown[7020] = nil
advance(0.2)
check("0.4.2: gear on, an unknown item that is a commodity: ok by the state", res(s) == "ok" and S().inflight == nil)
check("0.4.2: ... and the next command is not busy", res(ht("search 9 5 0")) == "pending")

fresh()
fire("AUCTION_HOUSE_SHOW")
ht("gear on")
unknown[9] = true
s = ht("search 9")
unknown[9] = nil
advance(10.2)
check("0.4.2: a non-commodity whose listings never come: noanswer at 10 s", res(s) == "noanswer")

fresh()
fire("AUCTION_HOUSE_SHOW")
ht("gear off")
s = ht("search 9")
check("0.4.2: gear off: a non-commodity is still refused (why 3), nothing sent",
  res(s) == "refused" and nd(s) == "5 9 3 0" and #calls == 0)
check("no addon error (0.4.2)", #errors == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_040_test"))
chunk()
