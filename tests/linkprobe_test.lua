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
local found, owned, bagItems = {}, {}, {}   -- found: the results of the search that another program asked for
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
  GetNumItemSearchResults = function() return #found end,
  GetItemSearchResultInfo = function(_, i) return found[i] end,
  GetItemKeyInfo = no,   -- it may ask the server for an item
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
    { 10051, 1, 90, nil },                               -- no link, of an item that has suffixes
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
local calls
local scan = HelloForeverDB.auction
local p =HelloForeverDB.auctionLinks or {}
check("the pass starts after the save's frame", scan.at == server and p.scan == scan.at and linkCalls == 0
  and p.done == nil and p.tries == 1)
advance(1)
local looks = p.looks or {}
check("the first look: its version, the list's count, not done while a row has no key", p.v == 1 and p.n == 13
  and p.done == nil and p.cut == nil and #looks == 1)
check("rows: the gear with a buyout (10051 five times, 2508 twice, 9001, 9002)", p.rows == 9)
check("a link's unique id asks no level again", levelCalls <= 5)
calls = linkCalls
rows[9][4] = link(9001, 3, 21)   -- the client loaded the item meanwhile
advance(5)
check("the second look, 5 s later: only the 3 rows with no key", #looks == 2 and linkCalls == calls + 3
  and looks[2].at >= looks[1].at + 5)
rows[13][4] = link(10051, 9, 22)
advance(10)
check("done after the third look, and no fourth", p.done and #looks == 3 and linkCalls == calls + 5)
local function look(i, noLink, noLevel, suffixed)
  local l = looks[i] or {}
  return l.noLink == noLink and l.noLevel == noLevel and l.suffixed == suffixed
end
check("looks: the rows with no link, with no level, and those of an id that has a suffix elsewhere",
  look(1, 2, 1, 2) and look(2, 1, 1, 1) and look(3, 0, 1, 0))
check("rows count once, whatever the looks", p.rows == 9)
check("keys: 35/1210, 35/-44, 40/1210, 35/9 of 10051, 35/0 of 2508, 35/3 of 9001", p.keys == 6 and p.ids == 3)
check("suffixKeys, suffixRows, suffixIds: only a suffix other than 0", p.suffixKeys == 5 and p.suffixRows == 6
  and p.suffixIds == 2)
check("mostKeys: the largest count of keys of one id; levelIds: the ids with two levels", p.mostKeys == 4
  and p.levelIds == 1)
check("mixedIds: no id has both a suffix and none", p.mixedIds == 0)
local s = p.samples and p.samples[1] or {}
check("samples: two suffixes of an id, the one with the most auctions first, none of an id with one suffix",
  p.samples and #p.samples == 2 and s.id == 10051 and s.level == 35 and s.suffix == 1210 and s.low == 300
  and s.auctions == 2 and s.name == "Item 10051 of the Test" and p.samples[2].id == 10051
  and p.samples[2].auctions == 1)
local house = p.house or {}
local function same(key, from, n, equal, differ, other)
  local g = house[key] and house[key][from] or {}
  return g.n == n and g.same == equal and g.differ == differ and g.link == other
end
check("house: the own auctions, by the house's key, equal and not", same("10051:35:1210", "own", 1, 1, 0)
  and same("10051:35:1", "own", 1, 0, 1, "10051:35:-44"))
check("... and the gear in the bags; nothing that is not gear", same("10051:35:7", "bag", 1, 1, 0)
  and house["2589:0:0"] == nil)
check("the frames and the CPU time are kept", p.frames == 3 and p.ms == 0 and p.maxMs == 0)
check("no request of the probe's own", forbidden == 0 and asks == 2)

-- The results of a search that another program asked for.
local function result(key, l) return { itemKey = key, itemLink = l, auctionID = 1, quantity = 1 } end
local k44, k9 = C_AuctionHouse.MakeItemKey(10051, 35, -44), C_AuctionHouse.MakeItemKey(10051, 35, 9)
found = { result(k44, link(10051, -44, 1)), result(k44, link(10051, -44, 2)), result(k44, nil) }
fire("ITEM_SEARCH_RESULTS_UPDATED", k44)
check("a search's results: each link against the house's key; one with no link is neither",
  same("10051:35:-44", "search", 3, 2, 0))
found = { result(k44, link(10051, -44, 1)) }
fire("ITEM_SEARCH_RESULTS_UPDATED", k44)
check("... an update with fewer rows takes nothing away", same("10051:35:-44", "search", 3, 2, 0))
found = { result(k9, link(10051, 9, 1)), result(k9, link(10051, 8, 1)) }
fire("ITEM_SEARCH_RESULTS_UPDATED", k9)
check("... a link that is not the key is said", same("10051:35:9", "search", 2, 1, 1, "10051:35:8"))
local cloth = C_AuctionHouse.MakeItemKey(2589, 0, 0)
found = { result(cloth, link(2589, 0)) }
fire("ITEM_SEARCH_RESULTS_UPDATED", cloth)
C_AuctionHouse.GetItemSearchResultInfo = function() error("the client raised") end
local quiet = pcall(fire, "ITEM_SEARCH_RESULTS_UPDATED", k44)
C_AuctionHouse.GetItemSearchResultInfo = function(_, i) return found[i] end
check("... not of a thing that is not gear; a fault stays in the probe", house["2589:0:0"] == nil and quiet)
found = {}
local equal = true
for k, v in pairs(plain.items) do if scan.items[k] ~= v then equal = false end end
for k in pairs(scan) do if plain[k] == nil then equal = false end end
check("the saved scan is as without the probe", equal and scan.listings == plain.listings
  and scan.bidOnly == plain.bidOnly and scan.skipped == plain.skipped)
close()

-- 3. One time: the next visit makes no pass, and the record stays.
calls = linkCalls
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
check("... maxMs: the longest frame", p.maxMs >= 20 and p.maxMs <= 31)
check("... every row in it", p.rows == 1000 and p.keys == 10 and p.mostKeys == 10)
close()
HelloForeverDB.auctionLinks = nil
onLink = function() cpuMs = cpuMs + 5 end   -- 5,000 ms in all
calls = linkCalls
visit(); advance(20); close()
p = HelloForeverDB.auctionLinks
check("3 s of CPU: the pass ends there, with what it has", p.over and p.over < 1000 and p.done == nil
  and p.ms >= 3000 and p.ms <= 3500 and p.keys == 10)
calls = linkCalls
visit(); advance(20); close()
check("... for good: no pass at the next visit", linkCalls == calls and HelloForeverDB.auctionLinks == p)
onLink = function() cpuMs = cpuMs + 0.1 end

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

-- 7. The own pieces are extra: a client without them still ends the pass.
C_Container, ItemLocation = nil, nil
visit(); advance(30); close()
p = HelloForeverDB.auctionLinks
check("no bags: the pass is done all the same", p and p.done and p.keys == 2 and #p.samples == 2)
HelloForeverDB.auctionLinks = nil
ItemLocation = { CreateFromBagAndSlot = function() error("the client raised") end }
C_Container = { GetContainerNumSlots = function() return 1 end,
  GetContainerItemInfo = function() return { itemID = 10051, hyperlink = link(10051, 7, 20) } end }
visit(); advance(1); close()
p = HelloForeverDB.auctionLinks
check("a bag slot that raises: the pass is done all the same", p and p.done and p.house["10051:35:1210"].own.same == 1)
p.done, p.tries, p.house.kept = nil, 1, {}
rows[2][4] = nil
visit(); advance(1)
rows = {}
advance(30)
p = HelloForeverDB.auctionLinks
check("the list gone before the second look: `cut`, the first look's counts, no empty second look",
  p.cut and p.done == nil and p.tries == 2 and #p.looks == 1 and p.looks[1].noLink == 1 and p.keys == 2)
check("a new try keeps what the house's keys showed", p.house.kept ~= nil)
close()

-- 8. The bounds: 12 ids of two suffixes in the samples, those with the most auctions; 200 keys of the house.
HelloForeverDB.auctionLinks = nil
rows = {}
for id = 20001, 20015 do
  class[id] = 4
  for suffix = 1, 3 do
    for _ = 1, suffix == 3 and 1 or id - 20000 do rows[#rows + 1] = { id, 1, 100, link(id, suffix) } end
  end
end
visit(); advance(1)
p = HelloForeverDB.auctionLinks
local lowest = 99999
for _, x in ipairs(p.samples) do lowest = math.min(lowest, x.id) end
check("samples: 24 keys of the 12 ids with the most auctions of a second suffix", #p.samples == 24
  and p.samples[1].id == 20015 and p.samples[1].auctions == 15 and p.samples[2].auctions == 15 and lowest == 20004)
for suffix = 1, 250 do
  local key = C_AuctionHouse.MakeItemKey(10051, 35, suffix)
  found = { result(key, link(10051, suffix)) }
  fire("ITEM_SEARCH_RESULTS_UPDATED", key)
end
local held = 0
for _ in pairs(p.house) do held = held + 1 end
check("house: at most 200 keys", held == 200)
close()

print(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
