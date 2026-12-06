-- HelloTrade 0.4.32: `destroy ITEM LEVEL SUFFIX COUNT` (414 section 15.20), on tests/hellotrade_test.lua's test double
-- (its set-up part, up to its first case). It destroys one whole stack of exactly that item key and count, by the
-- stack's GUID (`C_Item.DeleteItem`, restricted: in the slash command), only for an item with no vendor value. Its
-- result is proved by the bags 1 s later: no slot holds that GUID and the item's count fell by COUNT.
-- Run: lua5.1 tests/hellotrade_destroy_test.lua
local f = assert(io.open("tests/hellotrade_test.lua"))
local src = f:read("*a")
f:close()
local cut = assert(src:find("\n-- 0. The test double refuses what the client does not do.", 1, true),
  "tests/hellotrade_test.lua: its first case is not where this test expects it")

local cases = [==[
local function addTo(ns, t, name, fn) rawset(t, name, checked(ns .. "." .. name, fn)) end
local function inSlash(name) if not hw then violations[#violations + 1] = name .. " outside the slash command" end end

-- Item keys by slot: levels["bag:slot"] = { level, suffix }. GUIDs: the item tables' own names. price[id]: the sell
-- price (default 7); notHeld[id]: the client does not hold the item's data. d.keep: DeleteItem takes nothing away;
-- d.raise: it raises; d.refill: a new stack of the item comes in its place; d.other: it takes another stack (the slot
-- named) instead; d.blank: the stack has a blank GUID; d.armed: a 1 s timer was armed when it was called. held: the cursor
-- holds an item.
local levels, price, notHeld, d, held = {}, {}, {}, {}, false
addTo("C_AuctionHouse", C_AuctionHouse, "GetItemKeyFromItem", function(loc)
  local l = levels[loc.bagID .. ":" .. loc.slotIndex] or {}
  return { itemID = bags[loc.bagID][loc.slotIndex].itemID, itemLevel = l[1] or 0, itemSuffix = l[2] or 0,
    battlePetSpeciesID = 0 }
end)
local function guidOf(t) return t and tostring(t) or "" end
addTo("C_Item", C_Item, "GetItemGUID", function(loc)
  if d.blank then return "" end
  return guidOf(bags[loc.bagID] and bags[loc.bagID][loc.slotIndex]) end)
local info0 = C_Item.GetItemInfo
addTo("C_Item", C_Item, "GetItemInfo", function(id)
  if notHeld[id] then return end
  local r = { info0(id) }
  r[11] = price[id] or 7
  return unpack(r, 1, 18)
end)
addTo("C_Item", C_Item, "DeleteItem", function(guid)
  inSlash("DeleteItem")
  rec("delete " .. guid)
  for _, x in ipairs(timers) do if not x.cancelled and not x.every and x.at == now + 1 then d.armed = true end end
  if d.raise then error("the client raised") end
  if d.keep then return end
  if d.other then bags[0][d.other] = nil; return end
  for b, slots in pairs(bags) do
    for s, t in pairs(slots) do if guidOf(t) == guid then slots[s] = nil end end
  end
  if d.refill then bags[0][d.refill] = item(5530, 1) end
end)
CursorHasItem = checked("CursorHasItem", function() return held end)
local function start(stacks)   -- mode on, a fresh install; stacks: { [bag] = { [slot] = item } }
  reset()
  bags = stacks
  levels, price, notHeld, d, held = {}, { [5530] = 0 }, {}, {}, false
end
local function whyOf(s) local m = msg("not done", s); return m and m.verb == 11 and m.why end
local s, t

-- One piece of 5530, level 1, suffix 0, no vendor value: deleted by its GUID in the slash command; ok at 1 s.
start({ [0] = { [2] = item(5530, 1) } })
levels["0:2"] = { 1, 0 }
t = bags[0][2]
s = ht("destroy 5530 1 0 1")
check("destroy: pending, DeleteItem with that stack's GUID, in the slash command, its 1 s end armed first",
  res(s) == "pending" and calls[#calls] == "delete " .. guidOf(t) and #violations == 0 and d.armed == true)
advance(1.1)
check("... ok at 1 s: the stack is gone", res(s) == "ok" and bags[0][2] == nil)
check("... a log line", table.concat(HelloTradeDB.log, "\n"):find(("destroy %d: item 5530 x1"):format(s), 1, true) ~= nil)

-- Refusals, each with nothing deleted: a vendor value (37); no stack of exactly that key and count (38), as a
-- bigger stack, another level, a locked stack; the item's data not held (36); the cursor holds an item (13);
-- in combat (11).
local function refused(stacks, line, prep)
  start(stacks)
  levels["0:2"] = { 1, 0 }
  if prep then prep() end
  local q = ht(line)
  return res(q) == "refused" and #calls == 0 and whyOf(q)
end
check("a vendor value: why 37", refused({ [0] = { [2] = item(5530, 1) } }, "destroy 5530 1 0 1",
  function() price[5530] = 3 end) == 37)
check("a stack of 3 for a count of 1 (never a split): why 38", refused({ [0] = { [2] = item(5530, 3) } },
  "destroy 5530 1 0 1") == 38)
check("another item level: why 38", refused({ [0] = { [2] = item(5530, 1) } }, "destroy 5530 2 0 1") == 38)
local locked = item(5530, 1)
locked.isLocked = true
check("a locked stack: why 38", refused({ [0] = { [2] = locked } }, "destroy 5530 1 0 1") == 38)
check("no such item in the bags: why 38", refused({ [0] = {} }, "destroy 5530 1 0 1") == 38)
local other = item(5531, 1)
check("another item of that key and count: why 38", refused({ [0] = { [2] = other } }, "destroy 5530 1 0 1") == 38)
check("another suffix: why 38", refused({ [0] = { [2] = item(5530, 1) } }, "destroy 5530 1 0 1",
  function() levels["0:2"] = { 1, 5 } end) == 38)
check("a blank GUID: why 14", refused({ [0] = { [2] = item(5530, 1) } }, "destroy 5530 1 0 1",
  function() d.blank = true end) == 14)
check("the item's data not held: why 36", refused({ [0] = { [2] = item(5530, 1) } }, "destroy 5530 1 0 1",
  function() notHeld[5530] = true end) == 36)
check("the cursor holds an item: why 13", refused({ [0] = { [2] = item(5530, 1) } }, "destroy 5530 1 0 1",
  function() held = true end) == 13)
check("in combat: why 11", refused({ [0] = { [2] = item(5530, 1) } }, "destroy 5530 1 0 1",
  function() combat = true end) == 11)

-- Two stacks of that key and count: only the first is deleted.
start({ [0] = { [2] = item(5530, 1), [3] = item(5530, 1) } })
levels["0:2"], levels["0:3"] = { 1, 0 }, { 1, 0 }
t = bags[0][3]
s = ht("destroy 5530 1 0 1")
advance(1.1)
check("two such stacks: the first deleted, the second stays, ok", res(s) == "ok" and bags[0][2] == nil and bags[0][3] == t
  and #calls == 1)

-- The client takes nothing away: failed at 1 s. DeleteItem raises: failed at 1 s, a log line.
start({ [0] = { [2] = item(5530, 1) } })
levels["0:2"] = { 1, 0 }
d.keep = true
s = ht("destroy 5530 1 0 1")
advance(1.1)
check("the stack still there at 1 s: failed", res(s) == "failed" and bags[0][2] ~= nil)
start({ [0] = { [2] = item(5530, 1) } })
levels["0:2"] = { 1, 0 }
d.raise = true
s = ht("destroy 5530 1 0 1")
advance(1.1)
check("DeleteItem raises: failed at 1 s, logged", res(s) == "failed"
  and table.concat(HelloTradeDB.log, "\n"):find("the client raised", 1, true) ~= nil)

-- Each half of the proof alone is not enough: the GUID gone but a new stack of the item in its place (the count did
-- not fall); the count fell but the GUID still held (another stack went).
start({ [0] = { [2] = item(5530, 1) } })
levels["0:2"] = { 1, 0 }
d.refill = 4
s = ht("destroy 5530 1 0 1")
advance(1.1)
check("the GUID gone, the count not fallen: failed", res(s) == "failed" and bags[0][2] == nil)
start({ [0] = { [2] = item(5530, 1), [3] = item(5530, 1) } })
levels["0:2"], levels["0:3"] = { 1, 0 }, { 2, 0 }
d.other = 3
s = ht("destroy 5530 1 0 1")
advance(1.1)
check("the count fallen, the GUID still held: failed", res(s) == "failed" and bags[0][2] ~= nil)

-- cancel and mode off: cancelled; its 1 s end never ends a later command.
for _, how in ipairs({ "cancel", "mode off" }) do
  start({ [0] = { [2] = item(5530, 1), [3] = item(5530, 1) } })
  levels["0:2"], levels["0:3"] = { 1, 0 }, { 1, 0 }
  s = ht("destroy 5530 1 0 1")
  ht(how)
  local cancelled = res(s) == "cancelled"
  if how == "mode off" then ht("mode on") end
  advance(0.5)
  d.keep = true
  local s2 = ht("destroy 5530 1 0 1")
  advance(0.6)
  local open = res(s2) == "pending"
  advance(0.5)
  check("destroy, " .. how .. ": cancelled; at the first one's 1 s the next still runs; it ends at its own",
    cancelled and open and res(s2) == "failed")
end

-- 0.4.33: `force` as a fifth word lifts why 37 alone: the merchant may refuse an item the client prices (6 Dec 2026:
-- 5530 at 125 c, `sell` refused why 2). Every other guard stands.
start({ [0] = { [2] = item(5530, 1) } })
levels["0:2"] = { 1, 0 }
price[5530] = 125
t = bags[0][2]
s = ht("destroy 5530 1 0 1 force")
check("force: a vendor value passes, DeleteItem with that stack's GUID", res(s) == "pending"
  and calls[#calls] == "delete " .. guidOf(t) and #violations == 0)
advance(1.1)
check("... ok at 1 s", res(s) == "ok" and bags[0][2] == nil)
check("force: a stack of 3 for a count of 1 is still why 38", refused({ [0] = { [2] = item(5530, 3) } },
  "destroy 5530 1 0 1 force", function() price[5530] = 125 end) == 38)
check("force: the item's data not held is still why 36", refused({ [0] = { [2] = item(5530, 1) } },
  "destroy 5530 1 0 1 force", function() notHeld[5530] = true end) == 36)
check("force: in combat is still why 11", refused({ [0] = { [2] = item(5530, 1) } }, "destroy 5530 1 0 1 force",
  function() combat = true end) == 11)
start({ [0] = { [2] = item(5530, 1) } })
levels["0:2"] = { 1, 0 }
local forceBad = true
for _, line in ipairs({ "destroy 5530 1 0 1 forced", "destroy 5530 1 0 force", "destroy 5530 1 0 1 force force",
  "destroy force 5530 1 0 1" }) do
  if res(ht(line)) ~= "bad" then forceBad = false; out("  not bad: " .. line) end
end
check("force: only as the fifth word, spelt so: else bad", forceBad and #calls == 0)

-- A command running: busy. Bad arguments: bad.
start({ [0] = { [2] = item(5530, 1) } })
levels["0:2"] = { 1, 0 }
s = ht("destroy 5530 1 0 1")
check("another destroy while one runs: busy", res(ht("destroy 5530 1 0 1")) == "busy")
advance(1.1)
local all = true
for _, line in ipairs({ "destroy", "destroy 5530 1 0", "destroy 5530 1 0 0", "destroy x 1 0 1", "destroy 0 1 0 1",
  "destroy 5530 1 0 1 2" }) do
  if res(ht(line)) ~= "bad" then all = false; out("  not bad: " .. line) end
end
check("destroy: a missing, zero or extra number: bad", all)

check("no addon error (destroy 0.4.32)", #errors == 0 and #violations == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_destroy_test"))
chunk()
