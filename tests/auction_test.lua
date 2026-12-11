-- The auction-house depth (#368): a mock client opens the house, Auctionator's browse runs,
-- HelloForever asks for the replicate list once the browse is quiet and saves each item's depth.
-- Run: lua5.1 tests/auction_test.lua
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
C_AddOns = { GetAddOnMetadata = function(_, field) return field == "Version" and "0.21.0" or nil end }
local frames = {}
CreateFrame = function()
  local f = { scripts = {} }
  function f:SetScript(k, fn) self.scripts[k] = fn end
  function f:RegisterEvent() end
  function f:UnregisterEvent() end
  frames[#frames + 1] = f
  return f
end
-- Timers run when the test moves the clock.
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
function UnitName() return "FakeHunter" end
function GetRealmName() return "TestRealm" end
function UnitFactionGroup() return "Alliance", "Alliance" end
local npcGuid = "Creature-0-18712-1-11274290-8719-2B7A5CD096"
function UnitGUID(u) return u == "npc" and npcGuid or nil end

-- The replicate list: { itemID, count, buyout }. A secret value is a number the mock marks, so a
-- missing secret check would count it as a real one.
local SECRET = 777
_G.issecretvalue = function(v) return v == SECRET end
-- The client's CPU clock in ms (0.23.4: scan fast reads for a time a frame); a test moves it.
local cpuMs = 0
_G.debugprofilestop = function() return cpuMs end
local listings, asks = {}, 0
C_AuctionHouse = {
  ReplicateItems = function() asks = asks + 1 end,
  GetNumReplicateItems = function() return #listings end,
  GetReplicateItemInfo = function(i)
    local l = listings[i + 1]   -- the client's index starts at 0
    return "name", 1, l[2], 1, true, 1, 0, 0, 0, l[3], 0, false, nil, "o", "o", 0, l[1], true
  end,
}

HelloForeverDB = nil
local ns = {}
assert(loadfile("./HelloForever/Core.lua"))("HelloForever", ns)
ns.InitDB()
local probe0 = ns.settings.scanProbe   -- InitDB writes no probe item (section 25)
ns.settings.scanProbe = false          -- sections 1 to 19 run with the probe off
assert(loadfile("./HelloForever/Snapshot.lua"))("HelloForever", ns)
local function fire(event, ...) ns.eventFrame.scripts.OnEvent(ns.eventFrame, event, ...) end

-- 1. A visit: the browse runs for 40 s, then stops; one request comes after 10 quiet seconds.
listings = {
  { 2589, 20, 2000 },   -- 100 a unit
  { 2589, 5, 500 },     -- 100 a unit
  { 2589, 1, 150 },
  { 2589, 10, 1205 },   -- 120.5: 120 (rounded down)
  { 2589, 3, 600 },
  { 2589, 2, 500 },
  { 2589, 4, 1200 },    -- the sixth level: left out
  { 2589, 7, 0 },       -- bid only
  { 4306, 1, 99 },
  { 4306, SECRET, 99 }, -- a secret count
  { 4306, 2, SECRET },  -- a secret buyout
}
fire("AUCTION_HOUSE_SHOW")
for _ = 1, 20 do advance(2); fire("AUCTION_HOUSE_BROWSE_RESULTS_ADDED") end
check("no request while the browse runs", asks == 0)
advance(9)
check("no request before 10 quiet seconds", asks == 0)
advance(3)
check("one request after the browse went quiet", asks == 1)
local asked = HelloForeverDB.auctionAsked
check("the request time is saved", asked == server - 1 or asked == server - 2 or asked == server)
fire("REPLICATE_ITEM_LIST_UPDATE")
advance(1)
local a = HelloForeverDB.auction
check("the scan is saved, done", type(a) == "table" and a.done == true and a.v == 1)
check("items by id: units now, the minimum, its units, then four levels",
  a and a.items[2589] == "45,100,25;120:10;150:1;200:3;250:2")
check("an item with one level", a and a.items[4306] == "1,99,1")
check("listings, bidOnly and skipped", a and a.listings == 11 and a.bidOnly == 1 and a.skipped == 2)
check("asked, at, npc, faction and realm", a and a.asked == asked and a.at >= asked
  and a.npc == 8719 and a.faction == "Alliance" and a.realm == "TestRealm")
fire("REPLICATE_ITEM_LIST_UPDATE")
advance(1)
check("a second update in the same visit is not read again", HelloForeverDB.auction == a)
fire("AUCTION_HOUSE_CLOSED")
local v = HelloForeverDB.auctionVisits
local v1 = v and v[1]
check("visit 1 is recorded: open, request, two list events, the first list's count",
  v1 and #v == 1 and v1.opened == 1795900000 and v1.asked == asked and v1.lists == 2 and v1.n == 11)
check("visit 1: the read, the save and the close", v1 and v1.read >= asked and v1.saved == a.at
  and v1.closed >= v1.saved and v1.skip == nil)

-- 2. A second visit within 15 min: no request.
advance(600)
fire("AUCTION_HOUSE_SHOW")
advance(60)
check("no request within 15 min of the last", asks == 1)
fire("AUCTION_HOUSE_CLOSED")
local v2 = HelloForeverDB.auctionVisits[2]
check("visit 2: no request, by the gate", v2 and v2.skip == "gate" and v2.asked == nil and v2.lists == nil
  and v2.closed)

-- 3. After 15 min: a request; the house closes while the list is read, so the old scan stays.
advance(400)
listings = {}
for i = 1, 4500 do listings[i] = { 10000 + i % 7, 1, 10 } end
fire("AUCTION_HOUSE_SHOW")
advance(21)
check("a request after 15 min", asks == 2)
fire("REPLICATE_ITEM_LIST_UPDATE")
fire("AUCTION_HOUSE_CLOSED")
advance(1)
check("a scan cut short keeps the previous complete one", HelloForeverDB.auction == a)
local v3 = HelloForeverDB.auctionVisits[3]
check("visit 3: asked, a list of 4500, the read started, no save, the close", v3 and v3.asked and v3.lists == 1
  and v3.n == 4500 and v3.read and v3.saved == nil and v3.closed)

-- 4. A browse that never goes quiet: no request after 150 s.
advance(1000)
fire("AUCTION_HOUSE_SHOW")
for _ = 1, 100 do advance(2); fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") end
check("no request while the browse never stops (150 s at most)", asks == 2)
advance(30)
check("still none after the last browse result, past 150 s", asks == 2)
fire("AUCTION_HOUSE_CLOSED")
check("visit 4: no request, the browse never went quiet", HelloForeverDB.auctionVisits[4].skip == "busy")

-- 5. A large list is read over several frames and saved whole.
advance(1000)
fire("AUCTION_HOUSE_SHOW")
advance(21)
check("a request on the next visit", asks == 3)
fire("REPLICATE_ITEM_LIST_UPDATE")
advance(1)
local b = HelloForeverDB.auction
check("4500 listings read whole", b ~= a and b.done == true and b.listings == 4500 and b.skipped == 0)
local units = 0
for _, s in pairs(b.items) do units = units + tonumber(s:match("^(%d+),")) end
check("every unit counted once", units == 4500)
fire("AUCTION_HOUSE_CLOSED")

-- 6. A house with no listings: a complete scan with no items.
advance(1000)
listings = {}
fire("AUCTION_HOUSE_SHOW")
advance(21)
fire("REPLICATE_ITEM_LIST_UPDATE")
advance(1)
local e = HelloForeverDB.auction
check("an empty list is a complete scan with no items", asks == 4 and e ~= b and e.done == true
  and e.listings == 0 and next(e.items) == nil)

-- 7. Only the last 8 visits are kept, oldest out first.
for _ = 1, 3 do
  advance(100)
  fire("AUCTION_HOUSE_SHOW")
  fire("AUCTION_HOUSE_CLOSED")
end
local vs = HelloForeverDB.auctionVisits
check("the last 8 visits, oldest out first", #vs == 8 and vs[1] ~= v1 and vs[1].skip == "gate")

-- 8. A list event before the request, none after it: `listed` stays empty, so the record says that
-- no list came for the request.
advance(1000)
fire("AUCTION_HOUSE_SHOW")
fire("REPLICATE_ITEM_LIST_UPDATE")
advance(21)
fire("AUCTION_HOUSE_CLOSED")
local v8 = HelloForeverDB.auctionVisits[8]
check("visit 1 is recorded when a list follows the request", v1.listed and v1.listed >= v1.asked)
check("a list only before the request: asked, lists 1, nothing listed, read or saved", asks == 5
  and v8.asked and v8.lists == 1 and v8.listed == nil and v8.read == nil and v8.saved == nil)

-- 9. A saved list with a gap or a key that is not a visit starts again, so the limit holds.
HelloForeverDB.auctionVisits = { [1000] = { opened = 1 } }
for _ = 1, 9 do
  advance(10)
  fire("AUCTION_HOUSE_SHOW")
  fire("AUCTION_HOUSE_CLOSED")
end
local count = 0
for _ in pairs(HelloForeverDB.auctionVisits) do count = count + 1 end
check("a saved list with a gap: 8 visits after nine opens", count == 8 and #HelloForeverDB.auctionVisits == 8)
HelloForeverDB.auctionVisits = { { opened = 1 }, "not a visit" }
fire("AUCTION_HOUSE_SHOW")
fire("AUCTION_HOUSE_CLOSED")
check("a saved list with a value that is not a visit: 1 visit", #HelloForeverDB.auctionVisits == 1)

-- 10. A request with no list (#424): the throttle events after it, the house's errors, and the list's count at the
-- close are kept, so a slot with no scan says what the client saw.
advance(1000)
listings = {}
for i = 1, 3 do listings[i] = { 10000 + i, 1, 10 } end
fire("AUCTION_HOUSE_SHOW")
fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY") -- before the request: not counted
fire("AUCTION_HOUSE_SHOW_ERROR", 7)          -- an error is kept even before the request
advance(21)
check("a request was made", HelloForeverDB.auctionAsked == server or HelloForeverDB.auctionAsked >= server - 2)
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED")
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED")
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
fire("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED")
fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
fire("AUCTION_HOUSE_SHOW_ERROR", 10)
advance(5)
fire("AUCTION_HOUSE_CLOSED")
local vs10 = HelloForeverDB.auctionVisits
local v10 = vs10[#vs10]
local th = v10.throttle or {}
check("the throttle events after the request are counted by kind", th.sent == 1 and th.queued == 2
  and th.dropped == 1 and th.response == 1 and th.ready == 1)
check("each error is kept with its number and time", v10.errors and #v10.errors == 2 and v10.errors[1].n == 7
  and v10.errors[2].n == 10 and v10.errors[2].at >= v10.asked)
check("a request with no list: the list's count at the close", v10.nEnd == 3 and v10.closed and v10.listed == nil)

-- 10b. At most five errors a visit: the first five are kept.
advance(1000)
fire("AUCTION_HOUSE_SHOW")
for n = 1, 7 do fire("AUCTION_HOUSE_SHOW_ERROR", n) end
fire("AUCTION_HOUSE_CLOSED")
local e5 = HelloForeverDB.auctionVisits[#HelloForeverDB.auctionVisits].errors
check("at most five errors a visit, the first five", #e5 == 5 and e5[1].n == 1 and e5[5].n == 5)

-- 11. A reload or logout with the house open ends the visit too, with the list's count; HelloForever's other logout
-- handler still runs.
advance(1000)
fire("AUCTION_HOUSE_SHOW")
advance(21)
local pushed, push = nil, ns.PushEvent
ns.PushEvent = function(kind, ...) if kind == "logout" then pushed = true end return push(kind, ...) end
fire("PLAYER_LOGOUT")
ns.PushEvent = push
check("the other logout handler still runs", pushed == true)
local v11 = HelloForeverDB.auctionVisits[#HelloForeverDB.auctionVisits]
check("a logout with the house open: ended, the count, no close", v11.asked and v11.ended and v11.nEnd == 3
  and v11.closed == nil)
fire("AUCTION_HOUSE_CLOSED")
check("a close after the logout changes nothing", v11.closed == nil)

-- 12. 0.23.2: `/hello scan fast on` (the trading machine): the request at the first look, 2 s after the open, while
-- the browse runs. 0.23.4: the list read for 200 ms of the client's CPU clock a frame (it was 10,000 listings), looked
-- at every 500 listings. The 15-minute gate still holds.
advance(1000)
ns.settings.scanFast = true
local asked0 = asks
fire("AUCTION_HOUSE_SHOW")
fire("AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
advance(2)
check("scan fast: the request 2 s after the open, with the browse running", asks == asked0 + 1)
listings = {}
for i = 1, 25000 do listings[i] = { 2589, 1, 100 } end
local reads, get = 0, C_AuctionHouse.GetReplicateItemInfo
C_AuctionHouse.GetReplicateItemInfo = function(i) reads = reads + 1; cpuMs = cpuMs + 0.5; return get(i) end
fire("REPLICATE_ITEM_LIST_UPDATE")
check("scan fast: 500 listings at 0.5 ms each in the first frame (its first look, at 250 ms, is past 200 ms)", reads == 500)
advance(1)
local fastScan = HelloForeverDB.auction
check("scan fast: the whole list saved", reads == 25000 and fastScan.done == true and fastScan.listings == 25000)
local vf = HelloForeverDB.auctionVisits[#HelloForeverDB.auctionVisits]
check("scan fast: the visit records the read's CPU time and frames: 12,500 ms in 50 frames", vf.ms == 12500 and vf.frames == 50)
C_AuctionHouse.GetReplicateItemInfo = get
fire("AUCTION_HOUSE_CLOSED")
fire("AUCTION_HOUSE_SHOW")
advance(4)
check("scan fast: no request within 15 min of the last", asks == asked0 + 1)
fire("AUCTION_HOUSE_CLOSED")
ns.settings.scanFast = nil

-- 13. 0.23.3: no `/hello scan fast` typed (nil), and HelloTrade's `strip scan on` (the trading machine's setting): fast.
-- `/hello scan fast off` (false) keeps the old wait there.
advance(1000)
HelloTradeDB = { settings = { scan = true } }
local asked1 = asks
fire("AUCTION_HOUSE_SHOW")
fire("AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
advance(2)
check("the trading machine's strip scan on, scan fast not set: the request 2 s after the open", asks == asked1 + 1)
fire("AUCTION_HOUSE_CLOSED")
advance(1000)
ns.settings.scanFast = false
fire("AUCTION_HOUSE_SHOW")
fire("AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
advance(4)
check("... scan fast off: no request with the browse running", asks == asked1 + 1)
fire("AUCTION_HOUSE_CLOSED")
ns.settings.scanFast, HelloTradeDB = nil, nil

-- 14. #589's review: HelloTrade's save is read by rawget only; a value behind a metatable does not count, and its
-- __index does not run.
local ran = false
HelloTradeDB = setmetatable({}, { __index = function() ran = true; return { scan = true } end })
check("HelloTradeDB.settings behind __index: not read, scan fast off", ns.ScanFast() == false and not ran)
HelloTradeDB = { settings = setmetatable({}, { __index = function() ran = true; return true end }) }
check("settings.scan behind __index: not read, scan fast off", ns.ScanFast() == false and not ran)
HelloTradeDB = nil

-- 15. #589's review: `/hello scan fast` (a toggle) turns the value in effect: with HelloTrade's strip scan on and the
-- setting not set, it turns scan fast off.
SLASH_HELLOFOREVER1, SlashCmdList = nil, {}
assert(loadfile("./HelloForever/Commands.lua"))("HelloForever", ns)
local print0 = print
print = function() end
HelloTradeDB = { settings = { scan = true } }
SlashCmdList.HELLOFOREVER("scan fast")
check("toggle with strip scan on, not set: off", ns.settings.scanFast == false and ns.ScanFast() == false)
SlashCmdList.HELLOFOREVER("scan fast toggle")
check("... toggle again: on", ns.settings.scanFast == true)
SlashCmdList.HELLOFOREVER("scan fast off")
check("... off: off", ns.settings.scanFast == false)
print = print0
ns.settings.scanFast, HelloTradeDB = nil, nil

-- 16. 0.23.4: a listing whose read raises is skipped, as before; the listings after it in that frame are read.
advance(1000)
listings = {}
for i = 1, 3000 do listings[i] = { 2589, 1, 100 } end
local get16, calls16 = C_AuctionHouse.GetReplicateItemInfo, {}
C_AuctionHouse.GetReplicateItemInfo = function(i)
  calls16[#calls16 + 1] = i
  if i == 1500 then error("the client raised") end
  return get16(i)
end
fire("AUCTION_HOUSE_SHOW")
advance(21)
fire("REPLICATE_ITEM_LIST_UPDATE")
check("a listing that raises: its frame stops there (listings 0 to 1,500 asked)", #calls16 == 1501
  and calls16[1501] == 1500)
advance(1)
check("... the next frame starts after it, at 1,501; listing 1,500 is asked once", calls16[1502] == 1501
  and #calls16 == 3000)
local c16 = HelloForeverDB.auction
check("a listing that raises: skipped; the other 2,999 read", c16.done == true and c16.listings == 3000 and c16.skipped == 1)
local u16 = 0
for _, s in pairs(c16.items) do u16 = u16 + tonumber(s:match("^(%d+),")) end
check("... every other unit counted once", u16 == 2999)
C_AuctionHouse.GetReplicateItemInfo = get16
fire("AUCTION_HOUSE_CLOSED")

-- 17. 0.23.4: scan fast on a client with no `debugprofilestop`: 10,000 listings a frame, as 0.23.2; no `ms`.
advance(1000)
ns.settings.scanFast = true
local clock17 = _G.debugprofilestop
_G.debugprofilestop = nil
listings = {}
for i = 1, 25000 do listings[i] = { 2589, 1, 100 } end
local reads17, get17 = 0, C_AuctionHouse.GetReplicateItemInfo
C_AuctionHouse.GetReplicateItemInfo = function(i) reads17 = reads17 + 1; return get17(i) end
fire("AUCTION_HOUSE_SHOW")
advance(2)
fire("REPLICATE_ITEM_LIST_UPDATE")
check("no CPU clock, scan fast: 10,000 listings in the first frame", reads17 == 10000)
advance(1)
local v17 = HelloForeverDB.auctionVisits[#HelloForeverDB.auctionVisits]
check("... the whole list saved in 3 frames, no `ms`", HelloForeverDB.auction.listings == 25000 and v17.frames == 3
  and v17.ms == nil)
C_AuctionHouse.GetReplicateItemInfo, _G.debugprofilestop, ns.settings.scanFast = get17, clock17, nil
fire("AUCTION_HOUSE_CLOSED")

ns.settings.scanFast, HelloTradeDB = nil, nil

-- 18. 0.23.5: a request with no list 30 s after it is sent once more, once a visit. Live on 6 Dec 2026 (06:18, 08:48)
-- the server answered the request with AUCTION_HOUSE_SHOW_ERROR 10 (DatabaseError) 2 s after it and sent no list; the
-- other visits got their list 15 to 16 s after the request. The error names no request, so the retry looks only at
-- whether a list came.
advance(1000)
ns.settings.scanFast = true
listings = { { 2589, 2, 100 } }
local asks18 = asks
fire("AUCTION_HOUSE_SHOW")
advance(2)
check("scan fast: the request at 2 s", asks == asks18 + 1)
local v18 = HelloForeverDB.auctionVisits[#HelloForeverDB.auctionVisits]
local asked18 = v18.asked
fire("AUCTION_HOUSE_SHOW_ERROR", 10)
advance(29.9)
check("no list: no second request before 30 s", asks == asks18 + 1 and v18.retried == nil)
advance(0.2)
check("no list 30 s after the request: one more request, logged with its time", asks == asks18 + 2
  and v18.retried == asked18 + 30)
check("... the 15-minute gate starts again from it", HelloForeverDB.auctionAsked == v18.retried)
check("... the first request's time is kept", v18.asked == asked18)
advance(120)
check("... still no list: no third request (two a visit at most)", asks == asks18 + 2)
fire("REPLICATE_ITEM_LIST_UPDATE")
advance(1)
check("... its list is read and saved", v18.listed ~= nil and HelloForeverDB.auction.listings == 1
  and HelloForeverDB.auction.at == v18.saved)
fire("AUCTION_HOUSE_CLOSED")

-- A list within 30 s: no second request.
advance(1000)
asks18 = asks
fire("AUCTION_HOUSE_SHOW")
advance(2)
advance(16)
fire("REPLICATE_ITEM_LIST_UPDATE")
advance(60)
local w18 = HelloForeverDB.auctionVisits[#HelloForeverDB.auctionVisits]
check("a list 16 s after the request: no second request", asks == asks18 + 1 and w18.retried == nil)
fire("AUCTION_HOUSE_CLOSED")

-- The house closed before 30 s: no second request (nor in the next visit, within the gate).
advance(1000)
asks18 = asks
fire("AUCTION_HOUSE_SHOW")
advance(10)
fire("AUCTION_HOUSE_CLOSED")
advance(60)
check("the house closed before 30 s: no second request", asks == asks18 + 1)
fire("AUCTION_HOUSE_SHOW")
advance(60)
check("... a new visit 70 s later: the gate, no request", asks == asks18 + 1
  and HelloForeverDB.auctionVisits[#HelloForeverDB.auctionVisits].skip == "gate")
fire("AUCTION_HOUSE_CLOSED")

-- A second request the client refuses (it raises): no `retried`, no error.
advance(1000)
asks18 = asks
local replicate18 = C_AuctionHouse.ReplicateItems
fire("AUCTION_HOUSE_SHOW")
advance(2)
local tries18 = 0
C_AuctionHouse.ReplicateItems = function() tries18 = tries18 + 1; error("the client refused") end
advance(31)
local x18 = HelloForeverDB.auctionVisits[#HelloForeverDB.auctionVisits]
check("a second request that raises: tried once, no `retried`, the gate from the first", tries18 == 1
  and x18.retried == nil
  and HelloForeverDB.auctionAsked == x18.asked)
C_AuctionHouse.ReplicateItems = replicate18
fire("AUCTION_HOUSE_CLOSED")
ns.settings.scanFast = nil

-- 19. 0.23.6: the list's count at the save (`nSave`) and at the close (`nEnd`), for every visit. Live on 9 Dec 2026 the
-- server's commodity search for item 279938 showed a 2-unit lot that the saved scan did not have; a count that grows
-- after the read says the list was not whole at its first event.
advance(1000)
listings = { { 2589, 1, 100 }, { 2589, 2, 300 }, { 4306, 1, 99 } }
fire("AUCTION_HOUSE_SHOW")
advance(21)
fire("REPLICATE_ITEM_LIST_UPDATE")
advance(1)
local v19 = HelloForeverDB.auctionVisits[#HelloForeverDB.auctionVisits]
check("a read visit: the count at the save", v19.saved and v19.n == 3 and v19.nSave == 3)
listings[4] = { 4306, 1, 99 }
fire("AUCTION_HOUSE_CLOSED")
check("... the count at the close, also for a visit that was read", v19.nEnd == 4 and v19.closed)
check("... no probe item set: no probe pass", v19.probe == nil and v19.probeEnd == nil)
fire("AUCTION_HOUSE_SHOW")
advance(3)
fire("AUCTION_HOUSE_CLOSED")
local g19 = HelloForeverDB.auctionVisits[#HelloForeverDB.auctionVisits]
check("a visit with no request (the gate): the count at the close", g19.skip == "gate" and g19.nEnd == 4)

-- 20. 0.23.6: `/hello scan probe ITEM` names one item. After the save and at the close, one pass over the whole list
-- keeps that item's rows. The test double adds the item's 2-unit lot after the read: the saved scan does not have it,
-- the pass at the close does.
local print20 = print
print = function() end
SlashCmdList.HELLOFOREVER("scan probe 279938")
local set20 = ns.settings.scanProbe
SlashCmdList.HELLOFOREVER("scan probe nothing")
print = print20
check("`/hello scan probe 279938` sets the probe item", set20 == 279938)
check("... a word that is not an item id changes nothing", ns.settings.scanProbe == 279938)
local get20 = C_AuctionHouse.GetReplicateItemInfo
C_AuctionHouse.GetReplicateItemInfo = function(i)
  local l = listings[i + 1]
  return "name", 1, l[2], 1, true, 1, 0, 0, 0, l[3], 0, false, nil, l.owner or "o", l.owner or "o", 0, l[1],
    l.all ~= false
end
C_AuctionHouse.GetReplicateItemTimeLeft = function(i) return listings[i + 1].left or 4 end
advance(1000)
listings = {}
for i = 1, 3000 do listings[i] = { 2589, 1, 100 } end
listings[3001] = { 279938, 17, 850, owner = "SellerA", left = 3 }
fire("AUCTION_HOUSE_SHOW")
advance(21)
fire("REPLICATE_ITEM_LIST_UPDATE")
advance(1)
local v20 = HelloForeverDB.auctionVisits[#HelloForeverDB.auctionVisits]
local p20 = v20.probe
check("the pass after the save: done, the item, the count, one row", p20 and p20.done and p20.item == 279938
  and p20.n == 3001 and p20.found == 1 and #p20.rows == 1)
local r20 = p20 and p20.rows[1] or {}
check("... the row: count, buyout, owner, time left, all info", r20.count == 17 and r20.buyout == 850
  and r20.owner == "SellerA" and r20.timeLeft == 3 and r20.hasAllInfo == true)
listings[3002] = { 279938, 2, 200, owner = "SellerB", left = 2, all = false }   -- the 2-unit lot, after the read
fire("REPLICATE_ITEM_LIST_UPDATE")
fire("AUCTION_HOUSE_CLOSED")
advance(1)
local e20 = v20.probeEnd
check("the pass at the close: done, the grown count, both rows", e20 and e20.done and e20.n == 3002
  and e20.found == 2 and #e20.rows == 2 and v20.nSave == 3001 and v20.nEnd == 3002)
local s20 = e20 and e20.rows[2] or {}
check("... the 2-unit lot kept: count, buyout, owner, time left, all info", s20.count == 2 and s20.buyout == 200
  and s20.owner == "SellerB" and s20.timeLeft == 2 and s20.hasAllInfo == false)
local a20 = HelloForeverDB.auction
check("the saved scan has no lot that came after the read", a20.items[279938] == "17,50,17"
  and a20.items[2589] == "3000,100,3000" and a20.listings == 3001 and a20.skipped == 0 and a20.bidOnly == 0)
local keys20 = { v = 1, at = 1, asked = 1, npc = 1, faction = 1, realm = 1, listings = 1, skipped = 1, bidOnly = 1,
  done = 1, items = 1 }
local extra20
for k in pairs(a20) do if not keys20[k] then extra20 = k end end
local ids20 = 0
for _ in pairs(a20.items) do ids20 = ids20 + 1 end
check("... and no other key or item in it", extra20 == nil and ids20 == 2)

-- 21. At most 20 rows are kept; `found` counts them all. A list that changes its count during the pass ends it with
-- `cut` (the listing it reached) and no `done`.
advance(1000)
listings = {}
for i = 1, 25 do listings[i] = { 279938, 1, 50 } end
for i = 26, 5000 do listings[i] = { 2589, 1, 100 } end
fire("AUCTION_HOUSE_SHOW")
advance(21)
fire("REPLICATE_ITEM_LIST_UPDATE")
advance(1)
local v21 = HelloForeverDB.auctionVisits[#HelloForeverDB.auctionVisits]
check("25 rows of the item: 20 kept, 25 found", v21.probe and v21.probe.done and v21.probe.found == 25
  and #v21.probe.rows == 20)
fire("AUCTION_HOUSE_CLOSED")
check("the pass at the close reads its first frame at once", v21.probeEnd and v21.probeEnd.done == nil
  and v21.probeEnd.cut == nil)
listings = { { 2589, 1, 100 } }
advance(1)
local e21 = v21.probeEnd or {}
check("... the list's count changes in the pass: `cut`, no `done`", e21.cut == 2000 and e21.done == nil
  and e21.found == 25)

-- 22. `/hello scan probe off` clears it: no pass.
print = function() end
SlashCmdList.HELLOFOREVER("scan probe off")
print = print20
check("`/hello scan probe off` stores off", ns.settings.scanProbe == false)
advance(1000)
fire("AUCTION_HOUSE_SHOW")
advance(21)
fire("REPLICATE_ITEM_LIST_UPDATE")
advance(1)
fire("AUCTION_HOUSE_CLOSED")
local v22 = HelloForeverDB.auctionVisits[#HelloForeverDB.auctionVisits]
check("... no pass after the save or at the close", v22.saved and v22.probe == nil and v22.probeEnd == nil)

-- 23. #676's review. A close before the save's pass read its first frame: the save's pass ends with `cut` 0 and the
-- close's pass reads the list. A secret value is not saved; a listing that raises is passed over and counted, and the
-- pass goes on after it. The passes send no request.
print = function() end
SlashCmdList.HELLOFOREVER("scan probe 279938")
print = print20
advance(1000)
listings = {}
for i = 1, 1500 do listings[i] = { 2589, 1, 100 } end
listings[1001] = { 279938, 2, 200, owner = SECRET }
local get23, raise23 = C_AuctionHouse.GetReplicateItemInfo, false   -- listing 700 raises in the passes only
C_AuctionHouse.GetReplicateItemInfo = function(i)
  if raise23 and i == 700 then error("the client raised") end
  return get23(i)
end
local asks23
fire("AUCTION_HOUSE_SHOW")
advance(21)
asks23 = asks
fire("REPLICATE_ITEM_LIST_UPDATE")   -- 1,500 listings: read and saved in this frame
raise23 = true
local v23 = HelloForeverDB.auctionVisits[#HelloForeverDB.auctionVisits]
check("the save's pass: its record made at the save, no frame read yet", v23.saved and v23.probe
  and v23.probe.done == nil and v23.probe.cut == nil)
fire("AUCTION_HOUSE_CLOSED")
advance(1)
check("a close before its first frame: the save's pass `cut` 0", v23.probe and v23.probe.cut == 0
  and v23.probe.done == nil)
local e23 = v23.probeEnd or {}
local r23 = e23.rows and e23.rows[1] or {}
check("... the close's pass: done, the row after the listing that raised", e23.done and e23.found == 1
  and e23.raised == 1 and r23.count == 2 and r23.buyout == 200)
check("... a secret owner is not saved", e23.rows and r23.owner == nil)
advance(60)
check("... the passes sent no request", asks == asks23)
C_AuctionHouse.GetReplicateItemInfo = get23

-- 24. #676's review. A list event in the pass is counted (`lists`), and a new visit ends the last visit's pass.
advance(1000)
listings = {}
for i = 1, 5000 do listings[i] = { 2589, 1, 100 } end
fire("AUCTION_HOUSE_SHOW")
advance(21)
fire("REPLICATE_ITEM_LIST_UPDATE")
advance(1)
local v24 = HelloForeverDB.auctionVisits[#HelloForeverDB.auctionVisits]
check("the save's pass: done, no list event in it", v24.probe and v24.probe.done and v24.probe.lists == nil)
fire("AUCTION_HOUSE_CLOSED")
fire("REPLICATE_ITEM_LIST_UPDATE")
fire("AUCTION_HOUSE_SHOW")
advance(1)
local e24 = v24.probeEnd or {}
check("the close's pass: a list event counted, then a new visit ends it at 2,000", e24.lists == 1
  and e24.cut == 2000 and e24.done == nil)
fire("AUCTION_HOUSE_CLOSED")
print = function() end
SlashCmdList.HELLOFOREVER("scan probe off")
print = print20
C_AuctionHouse.GetReplicateItemInfo, C_AuctionHouse.GetReplicateItemTimeLeft = get20, nil

-- 25. 0.23.8: the trial of 0.23.7's default item (279938) ended inconclusive (`plan/01` section 24), so the build has
-- no default: with no choice stored, a visit makes no pass. A stored item id still runs the probe (section 20), and
-- `/hello scan probe off` still stores off.
check("InitDB writes no probe item into the settings", probe0 == nil)
check("... the build has no default probe item", ns.PROBE_DEFAULT == nil)
ns.settings.scanProbe = nil
advance(1000)
listings = { { 2589, 1, 100 }, { 279938, 2, 200 }, { 4306, 1, 99 } }
fire("AUCTION_HOUSE_SHOW")
advance(21)
fire("REPLICATE_ITEM_LIST_UPDATE")
advance(1)
fire("AUCTION_HOUSE_CLOSED")
advance(1)
local v25 = HelloForeverDB.auctionVisits[#HelloForeverDB.auctionVisits]
check("... no choice stored: no pass", v25.saved and v25.probe == nil and v25.probeEnd == nil)
ns.InitDB()
check("... InitDB again: still no probe item written", ns.settings.scanProbe == nil)
local said25 = {}
print = function(...) said25[#said25 + 1] = table.concat({ ... }, " ") end
SlashCmdList.HELLOFOREVER("scan probe")
print = print20
check("... `/hello scan probe` with no choice stored answers off", #said25 == 1
  and said25[1]:find("scan probe = off", 1, true) ~= nil and ns.settings.scanProbe == nil)
print = function() end
SlashCmdList.HELLOFOREVER("scan probe off")
print = print20
ns.InitDB()
check("... off, then InitDB: off stays", ns.settings.scanProbe == false)
advance(1000)
fire("AUCTION_HOUSE_SHOW")
advance(21)
fire("REPLICATE_ITEM_LIST_UPDATE")
advance(1)
fire("AUCTION_HOUSE_CLOSED")
advance(1)
local w25 = HelloForeverDB.auctionVisits[#HelloForeverDB.auctionVisits]
check("... off: no pass", w25 ~= v25 and w25.saved and w25.probe == nil and w25.probeEnd == nil)

print(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
