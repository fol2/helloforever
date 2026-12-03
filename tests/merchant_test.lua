-- Each merchant's whole list (#478): a mock client's merchant window, read into
-- HelloForeverDB.merchants, with the player's merchant filter left as it is.
-- Run: lua5.1 tests/merchant_test.lua
local results, failed = 0, 0
local function check(name, cond)
  results = results + 1
  if not cond then failed = failed + 1 end
  print((cond and "PASS " or "FAIL ") .. name)
end

local now, server = 100.0, 1797300000
time = function() return server end
GetTime = function() return now end
GetServerTime = function() return server end
function GetBuildInfo() return "1.60.1", "70862", "Nov 3 2026", 16001 end
C_AddOns = { GetAddOnMetadata = function(_, field) return field == "Version" and "0.23.0" or nil end }
CreateFrame = function()
  local f = { scripts = {} }
  function f:SetScript(k, fn) self.scripts[k] = fn end
  function f:RegisterEvent() end
  function f:UnregisterEvent() end
  return f
end
local timers = {}
C_Timer = {
  After = function(sec, fn) timers[#timers + 1] = { at = now + sec, fn = fn } end,
  NewTicker = function() return { Cancel = function() end } end,
}
local function advance(sec)
  local stop = now + sec
  while true do
    local nextI
    for i, t in ipairs(timers) do
      if t.at <= stop and (not nextI or t.at < timers[nextI].at) then nextI = i end
    end
    if not nextI then break end
    local t = table.remove(timers, nextI)
    if t.at > now then server = server + (t.at - now); now = t.at end
    t.fn()
  end
  server = server + (stop - now); now = stop
end
InCombatLockdown = function() return false end

local SECRET = 4242
_G.issecretvalue = function(v) return v == SECRET end

-- The vendor: a gold row, a row for honour (a currency) and marks (an item), a row whose cost has
-- only a name, and a limited row.
local function itemLink(id) return ("|cff1eff00|Hitem:%d::::::::60:::::|h[Item %d]|h|r"):format(id, id) end
local rows = {
  { id = 2901, price = 81, stack = 1, avail = -1 },
  { id = 220822, price = 0, stack = 1, avail = -1, costs = {
    { 136000, 2000, "|cffffffff|Hcurrency:1901:0|h[Honor]|h|r", "Honor" },
    { 136001, 30, itemLink(20558), nil } } },
  { id = 220900, price = 0, stack = 1, avail = -1, costs = { { 136002, 5, nil, "Old Coin" } } },
  { id = 4470, price = 38, stack = 5, avail = 3 },
}
local npcGuid, filter, setFilter, reads = "Creature-0-1-0-1-12777-0000ABCDEF", 2, 0, 0
local brokenLink, brokenInfo, brokenCost
UnitGUID = function(u) return u == "npc" and npcGuid or nil end
UnitName = function(u) return u == "npc" and "Captain Dirgehammer" or "Player" end
UnitFactionGroup = function() return "Alliance", "Alliance" end
UnitClass = function() return "Hunter", "HUNTER", 3 end
GetRealmName = function() return "" end   -- this client's answer since 20 Nov 2026
GetMerchantNumItems = function() reads = reads + 1; return #rows end
GetMerchantItemLink = function(i)
  if i == brokenLink then return nil end
  return rows[i] and itemLink(rows[i].id)
end
C_MerchantFrame = { GetItemInfo = function(i)
  local r = rows[i]
  if i == brokenInfo then error("no info") end
  local ext = r.ext
  if ext == nil then ext = r.costs ~= nil end
  return { name = "Item " .. r.id, price = r.price, stackCount = r.stack, numAvailable = r.avail,
    isPurchasable = true, isUsable = true, hasExtendedCost = ext }
end }
GetMerchantItemCostInfo = function(i)
  if rows[i].costCount then return rows[i].costCount end
  local n = 0
  for _, c in pairs(rows[i].costs or {}) do if not c.empty then n = n + 1 end end
  return n
end
GetMerchantItemCostItem = function(i, j)
  local c = rows[i].costs and rows[i].costs[j]   -- slot j; nil or `empty`: an empty slot
  if i == brokenCost then return nil, nil, nil, nil end
  if not c or c.empty then return nil, 0, nil, nil end   -- an empty slot: no texture, a quantity of 0
  return c[1], c[2], c[3], c[4]
end
GetMerchantFilter = function() return filter end
SetMerchantFilter = function() setFilter = setFilter + 1 end
LE_LOOT_FILTER_ALL, LE_LOOT_FILTER_CLASS = 1, 2

HelloForeverDB = nil
local ns = {}
assert(loadfile("./HelloForever/Core.lua"))("HelloForever", ns)
ns.InitDB()
assert(loadfile("./HelloForever/Snapshot.lua"))("HelloForever", ns)
local function fire(event, ...) ns.eventFrame.scripts.OnEvent(ns.eventFrame, event, ...) end
local function block() return HelloForeverDB.merchants and HelloForeverDB.merchants.npcs[12777] end

-- 1. The window opens: the whole list is read at once.
fire("MERCHANT_SHOW")
local m = HelloForeverDB.merchants
local b = block()
check("the block is saved by creature id", type(m) == "table" and m.v == 1 and type(b) == "table")
check("the read's time, realm, faction, class, name, filter and count",
  b and b.at == server and b.realm == "" and b.faction == "Alliance" and b.class == "HUNTER"
  and b.name == "Captain Dirgehammer" and b.filter == 2 and b.count == 4)
local it = b and b.items or {}
check("a gold row: id, price, stack, stock, and no costs",
  #it == 4 and it[1].id == 2901 and it[1].price == 81 and it[1].stack == 1 and it[1].stock == -1 and it[1].costs == nil)
local c = it[2] and it[2].costs
check("a row for honour and marks: price 0, a currency cost and an item cost",
  it[2] and it[2].id == 220822 and it[2].price == 0 and c and #c == 2
  and c[1].currency == 1901 and c[1].count == 2000 and c[1].item == nil and c[1].name == nil
  and c[2].item == 20558 and c[2].count == 30 and c[2].currency == nil)
check("a cost with no link keeps its name",
  it[3] and it[3].costs and it[3].costs[1].name == "Old Coin" and it[3].costs[1].count == 5
  and it[3].costs[1].item == nil and it[3].costs[1].currency == nil)
check("a limited row's stock and stack", it[4] and it[4].stock == 3 and it[4].stack == 5)
check("the merchant filter is never changed", setFilter == 0)
local L = HelloForeverLive
check("#481: the same read in memory for HelloLink: seq 1, visit 1, the npc, the saved block",
  L.merchantVisit == 1 and L.merchant.seq == 1 and L.merchant.visit == 1 and L.merchant.npc == 12777 and L.merchant.block == b)

-- 2. A burst of updates while open: at most one read a second, the last one with the later data.
reads = 0
rows[1].price = 90
for _ = 1, 5 do advance(0.1); fire("MERCHANT_UPDATE"); fire("GET_ITEM_INFO_RECEIVED", 2901, true) end
check("no second read within the second", reads == 0)
advance(1)
check("one trailing read", reads == 1 and block().items[1].price == 90)

-- 3. A part read is never saved: a missing link, a failed getter, a cost that cannot be read.
local before = block()
for _, case in ipairs({ { "a link the client has not yet", "link" }, { "a failed item read", "info" },
    { "a cost with no value", "cost" } }) do
  brokenLink, brokenInfo, brokenCost = nil, nil, nil
  if case[2] == "link" then brokenLink = 3 elseif case[2] == "info" then brokenInfo = 4 else brokenCost = 2 end
  advance(2)
  fire("MERCHANT_UPDATE")
  check(case[1] .. ": the previous block stays", block() == before)
  check(case[1] .. ": the read in memory stays (#481)", HelloForeverLive.merchant.block == before)
end
brokenLink, brokenInfo, brokenCost = nil, nil, nil

-- 4. Closed: an update after the close reads nothing; the next visit replaces the block.
fire("MERCHANT_CLOSED")
reads = 0
advance(2)
fire("MERCHANT_UPDATE")
advance(2)
check("nothing is read while no merchant is open", reads == 0 and block() == before)
rows[4] = nil
filter = 1
fire("MERCHANT_SHOW")
check("the next visit replaces that NPC's block", block() ~= before and block().count == 3 and #block().items == 3
  and block().filter == 1)
check("#481: the next visit's read in memory has the new visit", L.merchantVisit == 2 and L.merchant.visit == 2 and L.merchant.block == block())
do local t = io.open("HelloForever/HelloForever.toc"):read("*a")
  check("#481: HelloForeverLive is never saved (not in the .toc's SavedVariables)", t:find("SavedVariables") and not t:find("HelloForeverLive")) end

-- 5. Another NPC is kept beside it; a window with no creature (a player's or an object's) is not saved.
fire("MERCHANT_CLOSED")
npcGuid = "Creature-0-1-0-1-5049-0000000001"
advance(2)
fire("MERCHANT_SHOW")
check("each NPC keeps its own block", block() ~= nil and HelloForeverDB.merchants.npcs[5049] ~= nil)
fire("MERCHANT_CLOSED")
npcGuid = "Player-1-0000ABCD"
advance(2)
local count = 0
for _ in pairs(HelloForeverDB.merchants.npcs) do count = count + 1 end
fire("MERCHANT_SHOW")
local after = 0
for _ in pairs(HelloForeverDB.merchants.npcs) do after = after + 1 end
check("no creature id: nothing saved", count == 2 and after == 2)

-- 6. A secret value is a part read too.
fire("MERCHANT_CLOSED")
npcGuid = "Creature-0-1-0-1-12777-0000ABCDEF"
local keep = block()
rows[1].price = SECRET
advance(2)
fire("MERCHANT_SHOW")
check("a secret price: the previous block stays", block() == keep)
rows[1].price = 81

-- 7. Review of #479: an extended cost that cannot be read whole is a part read; sparse slots are read.
local function visit()
  fire("MERCHANT_CLOSED"); advance(2); fire("MERCHANT_SHOW")
end
rows[2].costCount = 0
visit()
check("an extended cost with no cost slots: the previous block stays", block() == keep)
rows[2].costCount = nil
rows[2].ext = SECRET
visit()
check("a secret extended-cost flag: the previous block stays", block() == keep)
rows[2].ext = nil
local honour = rows[2].costs[1][3]
rows[2].costs[1][3] = SECRET
visit()
check("a secret cost link (with a name): the previous block stays", block() == keep)
rows[2].costs[1][3] = honour
rows[2].costs = { rows[2].costs[1], { empty = true }, rows[2].costs[2] }
visit()
local sc = block().items[2].costs
check("sparse cost slots: both costs read",
  block() ~= keep and #sc == 2 and sc[1].currency == 1901 and sc[2].item == 20558)

-- 8. Review of #479: a vendor opened and closed within the last one's wait is still read.
fire("MERCHANT_UPDATE")          -- the update after the open: this visit waits a second
fire("MERCHANT_CLOSED")
npcGuid = "Creature-0-1-0-1-9999-0000000002"
fire("MERCHANT_SHOW")
fire("MERCHANT_CLOSED")
check("a vendor opened within the last one's wait is read at once", HelloForeverDB.merchants.npcs[9999] ~= nil)

-- 9. Review of #479, round 2: the last visit's wait, ending while the next vendor is open, reads nothing.
advance(2)
npcGuid = "Creature-0-1-0-1-12777-0000ABCDEF"
fire("MERCHANT_SHOW")
fire("MERCHANT_UPDATE")          -- this visit waits a second
advance(0.2)
fire("MERCHANT_CLOSED")
npcGuid = "Creature-0-1-0-1-9999-0000000002"
reads = 0
fire("MERCHANT_SHOW")            -- read at once
advance(1)                       -- the last visit's wait ends here
check("an earlier visit's wait does not read the next vendor", reads == 1)
fire("MERCHANT_CLOSED")

print(("%d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
