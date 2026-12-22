-- The one-time probe of the auction rows' links (#778, HelloForever/LinkProbe.lua): a mock client with a replicate list,
-- its links, the character's own auctions and bags. It proves the probe's logic; what the game's links hold is the live
-- check (plan/01, section 41).
-- Run: lua5.1 tests/linkprobe_test.lua
local results, failed = 0, 0
local function check(name, cond)
  results = results + 1
  if not cond then failed = failed + 1 end
  print((cond and "PASS " or "FAIL ") .. name)
end

local now, server = 100.0, 1795900000
time = function() return server end
GetTime = function() return now end
GetServerTime = function() return server end
function GetBuildInfo() return "1.60.1", "70862", "Nov 3 2026", 16001 end
C_AddOns = { GetAddOnMetadata = function(_, field) return field == "Version" and "0.23.10" or nil end }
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
-- Runs the timers due in `sec` s, at most `most` of them (nil: all).
local function advance(sec, most)
  local stop, ran = now + sec, 0
  while not most or ran < most do
    local nextI
    for i, t in ipairs(timers) do
      if t.at <= stop and (not nextI or t.at < timers[nextI].at) then nextI = i end
    end
    if not nextI then break end
    local t = table.remove(timers, nextI)
    if t.at > now then server = server + (t.at - now); now = t.at end
    ran = ran + 1
    t.fn()
  end
  if not most then server = server + (stop - now); now = stop end
end
InCombatLockdown = function() return false end
function UnitName() return "FakeHunter" end
function GetRealmName() return "TestRealm" end
function UnitFactionGroup() return "Alliance", "Alliance" end
function UnitGUID(u) return u == "npc" and "Creature-0-18712-1-11274290-8719-2B7A5CD096" or nil end
local SECRET = 777
_G.issecretvalue = function(v) return v == SECRET end
local cpuMs = 0
_G.debugprofilestop = function() return cpuMs end

-- An item link as the client writes it; `u` is the piece's own unique id, which no key may depend on.
local function link(id, suffix, u, bonus, name)
  return ("|cff1eff00|Hitem:%d::::::%s:%d:60::::%s|h[%s]|h|r"):format(id, suffix == 0 and "" or suffix, u or 0,
    bonus or "", name or ("Item " .. id .. (suffix ~= 0 and " of the Test" or "")))
end
-- 10051: gear with suffixes. 2508: gear with none. 2589: cloth. The level comes from the link's bonus part.
local class = { [10051] = 4, [2508] = 2, [2589] = 7, [9001] = 4, [9002] = 2 }
local levelCalls = 0
C_Item = {
  GetItemInfoInstant = function(id) if class[id] then return id, "", "", "", 1, class[id], 0 end end,
  GetDetailedItemLevelInfo = function(l)
    levelCalls = levelCalls + 1
    local id = tonumber(l:match("item:(%d+)"))
    if id == 9002 then return nil end   -- the client has no level for it
    return l:find(":1:77|h", 1, true) and 40 or 35, false, 35
  end,
}

local rows, asks, linkCalls, onLink = {}, 0, 0, nil   -- a row: { id, count, buyout, link }
local keyAsked, owned, bagItems = {}, {}, {}
local forbidden = 0
local function no() forbidden = forbidden + 1 end
C_AuctionHouse = {
  ReplicateItems = function() asks = asks + 1 end,
  GetNumReplicateItems = function() return #rows end,
  GetReplicateItemInfo = function(i)
    local r = rows[i + 1]
    if r.raises then error("the client raised") end
    return "name", 1, r[2], 2, true, 30, "", 0, 0, r[3], 0, nil, nil, "o", "o", 0, r[1], true
  end,
  GetReplicateItemLink = function(i)
    linkCalls = linkCalls + 1
    if onLink then onLink(i) end
    return rows[i + 1][4]
  end,
  MakeItemKey = function(id, level, suffix)
    return { itemID = id, itemLevel = level or 0, itemSuffix = suffix or 0, battlePetSpeciesID = 0 }
  end,
  GetItemKeyInfo = function(k)   -- nil at the first ask, as for an item that the client loads
    local s = k.itemID .. ":" .. k.itemLevel .. ":" .. k.itemSuffix
    if not keyAsked[s] then keyAsked[s] = true; return nil end
    return { itemName = "Item " .. k.itemID .. " of the Test" }
  end,
  GetNumOwnedAuctions = function() return #owned end,
  GetOwnedAuctionInfo = function(i) return owned[i] end,
  GetItemKeyFromItem = function(loc) return bagItems[loc.slot].key end,
  SendSearchQuery = no, SendBrowseQuery = no, SendSellSearchQuery = no, QueryOwnedAuctions = no, PlaceBid = no,
  PostItem = no, CancelAuction = no, StartCommoditiesPurchase = no,
}
C_Container = {
  GetContainerNumSlots = function(bag) return bag == 0 and #bagItems or 0 end,
  GetContainerItemInfo = function(_, slot)
    return bagItems[slot] and { itemID = bagItems[slot].id, hyperlink = bagItems[slot].link }
  end,
}
ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot } end }

HelloForeverDB, HelloTradeDB = nil, nil
local ns = {}
for _, f in ipairs({ "Core", "Snapshot", "LinkProbe" }) do
  local chunk = loadfile("./HelloForever/" .. f .. ".lua")
  if chunk then chunk("HelloForever", ns) end
  if f == "Core" then ns.InitDB() end
end
check("the probe's file loads", type(ns.StartLinkProbe) == "function")
local function fire(event, ...) ns.eventFrame.scripts.OnEvent(ns.eventFrame, event, ...) end
-- A visit up to the list: the request comes, the list is read in the event and the scan is saved.
local function visit()
  advance(1000)
  fire("AUCTION_HOUSE_SHOW")
  advance(21)
  fire("REPLICATE_ITEM_LIST_UPDATE")
end
local function close() fire("AUCTION_HOUSE_CLOSED"); advance(30) end

local function list()
  return {
    { 2589, 20, 2000, link(2589, 0) },
    { 10051, 1, 500, link(10051, 1210, 11) },
    { 10051, 2, 600, link(10051, 1210, 12) },            -- the same key, two pieces: 300 each
    { 10051, 1, 900, link(10051, -44, 13) },             -- a negative suffix
    { 10051, 1, 950, link(10051, 1210, 14, "1:77") },    -- the same suffix, level 40 by its bonus
    { 10051, 1, 0, link(10051, 1210, 15) },              -- bid only: not a price
    { 2508, 1, 70, link(2508, 0, 16) },
    { 2508, 1, 60, link(2508, 0, 17) },
    { 9001, 1, 80, nil },                                -- no link
    { 9002, 1, 85, link(9002, 5, 18) },                  -- no level
    { 10051, SECRET, 90, link(10051, 1, 19) },           -- a secret count
    { 777777, 1, 90, link(777777, 0) },                  -- an item the client does not know: not gear
  }
end

-- 1. Not the machine of scan fast: no pass, and nothing is stored.
rows = list()
ns.settings.scanFast = false
visit(); advance(30); close()
check("scan fast off: no pass, nothing stored", HelloForeverDB.auction and HelloForeverDB.auctionLinks == nil
  and linkCalls == 0)
local plain = HelloForeverDB.auction

-- 2. Scan fast on: one whole pass, with no typed line.
ns.settings.scanFast = true
owned = {
  { auctionID = 1, itemKey = C_AuctionHouse.MakeItemKey(10051, 35, 1210), itemLink = link(10051, 1210, 11) },
  { auctionID = 2, itemKey = C_AuctionHouse.MakeItemKey(2589, 0, 0), itemLink = link(2589, 0) },   -- not gear
  { auctionID = 3, itemKey = C_AuctionHouse.MakeItemKey(10051, 35, 1), itemLink = link(10051, -44, 3) },   -- not equal
}
bagItems = {
  { id = 10051, link = link(10051, 7, 20), key = C_AuctionHouse.MakeItemKey(10051, 35, 7) },
  { id = 2589, link = link(2589, 0), key = C_AuctionHouse.MakeItemKey(2589, 0, 0) },
}
rows = list()
visit()
local scan = HelloForeverDB.auction
local p = HelloForeverDB.auctionLinks or {}
check("the pass starts after the save's frame", scan.at == server and p.scan == scan.at and linkCalls == 0
  and p.done == nil and p.tries == 1)
advance(1)
check("done: its version, the list's count", p.v == 1 and p.done and p.cut == nil and p.n == 12)
check("rows: the gear with a buyout (10051 four times, 2508 twice, 9001, 9002)", p.rows == 8)
check("missing: the row with no link", p.missing == 1)
check("noLevel: the row whose link gave no level", p.noLevel == 1)
check("keys: 35/1210, 35/-44, 40/1210 of 10051, 35/0 of 2508", p.keys == 4 and p.ids == 2)
check("suffixKeys, suffixRows, suffixIds: only a suffix other than 0", p.suffixKeys == 3 and p.suffixRows == 4
  and p.suffixIds == 1)
check("mostKeys: the largest count of keys of one id; levelIds: the ids with two levels", p.mostKeys == 3
  and p.levelIds == 1)
check("mixedIds: no id has both a suffix and none", p.mixedIds == 0)
check("a link's unique id asks no level again", levelCalls <= 8)
local s = p.samples and p.samples[1] or {}
check("a sample: the first suffixed key of an id, its lowest price and its auctions", p.samples and #p.samples == 1
  and s.id == 10051 and s.level == 35 and s.suffix == 1210 and s.low == 300 and s.auctions == 2)
check("... the link's name and the house's name of that key", s.name == "Item 10051 of the Test" and s.keyName == s.name)
check("own: gear only, auctions and bags; equal and not", p.own and p.own.same == 2 and p.own.differ == 1
  and p.own.suffixed == 3)
local d = p.own and p.own.notes and p.own.notes[3] or {}
check("... each with the house's key, the link's, and its auctions in the list", p.own and #p.own.notes == 3
  and p.own.notes[1].listed == 2 and p.own.notes[1].from == "own" and p.own.notes[3].from == "bag"
  and d.key == "10051:35:7" and d.link == "10051:35:7")
check("the frames and the CPU time are kept", p.frames == 1 and p.ms == 0)
rows[9][4] = link(9001, 3, 21)   -- the client loaded the item meanwhile
advance(10)
check("late: the missing rows read once more, some seconds later", p.late == 1 and p.missing == 1)
check("no request of the probe's own", forbidden == 0 and asks == 2)
local same = true
for k, v in pairs(plain.items) do if scan.items[k] ~= v then same = false end end
for k in pairs(scan) do if plain[k] == nil then same = false end end
check("the saved scan is as without the probe", same and scan.listings == plain.listings
  and scan.bidOnly == plain.bidOnly and scan.skipped == plain.skipped)
close()

-- 3. One time: the next visit makes no pass, and the record stays.
local calls = linkCalls
visit(); advance(30); close()
check("done once: no pass at the next visit", linkCalls == calls and HelloForeverDB.auctionLinks == p)

-- 4. The CPU budget: a pass takes at most about 20 ms a frame, and goes on in the next one.
HelloForeverDB.auctionLinks = nil
rows = {}
for i = 1, 1000 do rows[i] = { 10051, 1, 1000 + i, link(10051, i % 10 + 1, i) } end
onLink = function() cpuMs = cpuMs + 0.1 end   -- 100 rows are 10 ms
visit(); advance(20)
p = HelloForeverDB.auctionLinks
check("1,000 rows of 0.1 ms: 5 frames of 20 ms, 100 ms in all", p.done and p.frames >= 5 and p.frames <= 6
  and p.ms >= 99 and p.ms <= 101)
check("... every row in it", p.rows == 1000 and p.keys == 10 and p.mostKeys == 10)
close()

-- 5. The list changes its count in the pass: `cut`, and the next visit tries again, three times at most.
HelloForeverDB.auctionLinks = nil
for try = 1, 4 do
  rows = {}
  for i = 1, 1000 do rows[i] = { 10051, 1, 100, link(10051, 5, i) } end
  calls = linkCalls
  visit()
  advance(0, 2)
  fire("REPLICATE_ITEM_LIST_UPDATE")
  rows = {}   -- the client empties the list, as at a close
  advance(30); close()
  p = HelloForeverDB.auctionLinks
  if try <= 3 then
    check("try " .. try .. ": cut at the row it reached, the list events counted, not done", p.tries == try
      and p.cut and p.cut > 0 and p.cut < 1000 and p.lists == 1 and p.done == nil)
  else
    check("no fourth try", p.tries == 3 and linkCalls == calls)
  end
end
onLink = nil

-- 6. A row that raises is counted and passed over; a client with no link function makes no pass.
HelloForeverDB.auctionLinks = nil
rows = { { 10051, 1, 100, link(10051, 5, 1) }, { 10051, 1, 100, link(10051, 5, 2) }, { 10051, 1, 100, link(10051, 6, 3) } }
advance(1000)
fire("AUCTION_HOUSE_SHOW"); advance(21); fire("REPLICATE_ITEM_LIST_UPDATE")
rows[2].raises = true
advance(20)
p = HelloForeverDB.auctionLinks
check("a row that raised: counted, the next one read", p.done and p.raised == 1 and p.rows == 2 and p.keys == 2)
close()
rows[2].raises = nil
HelloForeverDB.auctionLinks = nil
local get = C_AuctionHouse.GetReplicateItemLink
C_AuctionHouse.GetReplicateItemLink = nil
visit(); advance(30); close()
check("no link function: no pass, the scan saved", HelloForeverDB.auctionLinks == nil and HelloForeverDB.auction.at > 0)
C_AuctionHouse.GetReplicateItemLink = get

-- 7. The names and the own pieces are extra: a client without them still ends the pass.
C_Container, ItemLocation = nil, nil
C_AuctionHouse.GetItemKeyInfo = function() error("the client raised") end
visit(); advance(30); close()
p = HelloForeverDB.auctionLinks
check("no bags, a key info that raises: the pass is done all the same", p and p.done and p.keys == 2
  and #p.samples == 1 and p.samples[1].keyName == nil)
HelloForeverDB.auctionLinks = nil
ItemLocation = { CreateFromBagAndSlot = function() error("the client raised") end }
C_Container = { GetContainerNumSlots = function() return 1 end,
  GetContainerItemInfo = function() return { itemID = 10051, hyperlink = link(10051, 7, 20) } end }
rows[2][4] = nil
visit(); advance(1)
p = HelloForeverDB.auctionLinks
check("a bag slot that raises: the pass is done all the same", p and p.done and p.missing == 1 and p.own.same == 1)
rows = {}
advance(30)
check("the list gone before the second look: no `late`, not a 0", p and p.late == nil)
close()

print(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
