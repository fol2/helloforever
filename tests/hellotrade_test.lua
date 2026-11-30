-- HelloTrade (#414, docs/specs/414.md): a mock client saves a scan in HelloForeverDB.auction,
-- HelloTrade reads it while the house is open, lists the commodities under their NPC price and
-- works them one key press a step.
-- Run: lua5.1 tests/hellotrade_test.lua
local results, failed = 0, 0
local function out(s) io.write(s, "\n") end
date = os.date
local function check(name, cond)
  results = results + 1
  if not cond then failed = failed + 1 end
  out((cond and "PASS " or "FAIL ") .. name)
end

local now, server = 100.0, 1795900000
GetTime = function() return now end
GetServerTime = function() return server end
local frames = {}
local eventPayload   -- the documented payload of an event; set once the fixture is loaded
CreateFrame = function()
  local f = { scripts = {}, events = {} }
  function f:SetScript(k, fn) self.scripts[k] = fn end
  function f:RegisterEvent(e)   -- the client registers only an event it has
    if not eventPayload(e) then error("fixture: the client documents no event " .. tostring(e) .. " to register", 0) end
    self.events[e] = true
  end
  function f:UnregisterEvent(e) self.events[e] = nil end
  frames[#frames + 1] = f
  return f
end
-- Timers and tickers run when the test moves the clock.
local timers = {}
C_Timer = {
  After = function(sec, fn) timers[#timers + 1] = { at = now + sec, fn = fn } end,
  NewTicker = function(sec, fn)
    local t = { at = now + sec, every = sec, fn = fn }
    function t.Cancel() t.cancelled = true end
    timers[#timers + 1] = t
    return t
  end,
}
local function advance(sec)
  local stop = now + sec
  while true do
    local nextI
    for i, t in ipairs(timers) do
      if not t.cancelled and t.at <= stop and (not nextI or t.at < timers[nextI].at) then nextI = i end
    end
    if not nextI then break end
    local t = timers[nextI]
    if t.at > now then server = server + (t.at - now); now = t.at end
    if t.every then t.at = t.at + t.every else table.remove(timers, nextI) end
    t.fn()
  end
  server = server + (stop - now); now = stop
end

local lines = {}
print = function(s) lines[#lines + 1] = s end  -- luacheck: ignore 121
local function said(pat)
  for _, l in ipairs(lines) do if l:find(pat) then return true end end
  return false
end

-- The test double of the client's API is held to the client's own documentation
-- (tests/fixtures/auction_api_16001.lua, client 1.60.1.71139): a mocked call or event that the
-- client does not document fails, and so does a call, a return or a payload of another shape.
local API = dofile("tests/fixtures/auction_api_16001.lua")
local LUA = {   -- the Lua type of each documented type HelloTrade meets
  number = "number", BigUInteger = "number", luaIndex = "number", fileID = "number", bool = "boolean",
  cstring = "string", string = "string", table = "table", WOWGUID = "string", ItemQuality = "number",
  AuctionHouseTimeLeftBand = "number", AuctionHouseError = "number", AuctionHouseSortOrder = "number",
  ItemInfo = { number = true, string = true },
}
local function conform(where, spec, v)   -- spec: { name, type, nilable[, default] }
  local name, ty = spec[1], spec[2]
  if v == nil then
    if spec[3] or spec[4] ~= nil then return end
    error(("fixture: %s: %s is missing"):format(where, name), 0)
  end
  local fields = API.tables[ty]
  if fields then
    if type(v) ~= "table" then error(("fixture: %s: %s is not a %s"):format(where, name, ty), 0) end
    local named = {}
    for _, fs in ipairs(fields) do named[fs[1]] = true; conform(where .. "." .. name, fs, v[fs[1]]) end
    for k in pairs(v) do
      if not named[k] then error(("fixture: %s: %s has no field %s"):format(where, ty, tostring(k)), 0) end
    end
    return
  end
  local want = LUA[ty]
  if want == nil then error(("fixture: %s: the test has no rule for type %s"):format(where, ty), 0) end
  if (type(want) == "table" and not want[type(v)]) or (type(want) == "string" and type(v) ~= want) then
    error(("fixture: %s: %s is a %s, the client's %s"):format(where, name, type(v), ty), 0)
  end
end
local OTHER = { PLAYER_LOGIN = {} }   -- events outside the auction documentation, with their payload
eventPayload = function(e) return API.events[e] or OTHER[e] end
local documented = { ["C_Item.GetItemInfo"] = true }
for _, n in ipairs(API.names) do documented["C_AuctionHouse." .. n] = true end
local function pack(...) return { n = select("#", ...), ... } end
local function checked(name, impl)
  local doc = API.functions[name]
  if not (doc and documented[name]) then error("fixture: the client documents no " .. name, 0) end
  return function(...)
    local n = select("#", ...)
    if n > #doc.args then error(("fixture: %s: %d arguments, the client takes %d"):format(name, n, #doc.args), 0) end
    local a = { ... }
    for i, s in ipairs(doc.args) do conform(name, s, a[i]) end
    local r = pack(impl(...))
    if r.n == 0 and doc.mayReturnNothing then return end
    if r.n ~= #doc.returns then   -- fewer or more values than documented
      error(("fixture: %s: %d values returned, the client returns %d"):format(name, r.n, #doc.returns), 0)
    end
    for i, s in ipairs(doc.returns) do conform(name .. " returns", s, r[i]) end
    return unpack(r, 1, r.n)
  end
end
local function api(ns, impls)
  local t = {}
  for k, fn in pairs(impls) do t[k] = checked(ns .. "." .. k, fn) end
  return setmetatable({}, { __index = t,   -- read only: a test changes the double through its state
    __newindex = function(_, k) error("fixture: set " .. ns .. "." .. k .. " in the test double", 0) end })
end

-- Items: id -> NPC sell price (nil: the client has no price yet). 9 is gear (a single listing).
-- 5530 is on the ban list: the client still reports a sell price the vendor no longer pays.
local vendor = { [1] = 100, [2] = 50, [3] = nil, [4] = 1000, [5] = 100, [6] = 100, [9] = 500, [5530] = 100 }
C_Item = api("C_Item", {
  GetItemInfo = function(id)
    if vendor[id] == nil and id ~= 3 then return end
    return "Item" .. id, "|Hitem:" .. id .. "|h", 1, 1, 1, "Trade Goods", "Trade Goods", 200, "", 134400,
      vendor[id] or 0, 7, 0, 0, 0, nil, false, ""
  end,
})
local money = 100000
function GetMoney() return money end
local calls, every = {}, {}   -- this case's calls; every call of the run
local function rec(s) calls[#calls + 1] = s; every[#every + 1] = s end
local found = {}          -- the search results, sparse: the double fills the documented fields
local uncached = {}
local quoteLeft = 30      -- the default path is success: a live quote; a test sets 0
local function key(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end
local function row(k, r)
  return { itemKey = k, owners = {}, totalNumberOfOwners = 1, timeLeft = 2, auctionID = r.auctionID,
    quantity = r.quantity or 1, containsOwnerItem = r.containsOwnerItem or false, containsAccountItem = false,
    containsSocketedItem = false, bidAmount = r.bidAmount, buyoutAmount = r.buyoutAmount }
end
C_AuctionHouse = api("C_AuctionHouse", {
  -- nil while the key is not cached
  GetItemKeyInfo = function(k)
    if uncached[k.itemID] then return nil end
    return { itemID = k.itemID, battlePetSpeciesID = 0, itemName = "Item" .. k.itemID, quality = 1,
      iconFileID = 134400, isPet = false, isCommodity = k.itemID ~= 9, isEquipment = k.itemID == 9 }
  end,
  StartCommoditiesPurchase = function(id, qty) rec("start " .. id .. " " .. qty) end,
  ConfirmCommoditiesPurchase = function(id, qty) rec("confirm " .. id .. " " .. qty) end,
  CancelCommoditiesPurchase = function() rec("cancel") end,
  GetQuoteDurationRemaining = function() return quoteLeft end,
  -- gear: a search by item key, its results, a buyout by auction id
  MakeItemKey = function(id) return key(id) end,
  SendSearchQuery = function(k, sorts, separate)
    for i, s in ipairs(sorts) do conform("SendSearchQuery sorts[" .. i .. "]", { "sort", "AuctionHouseSortType", false }, s) end
    rec("search " .. k.itemID .. " " .. tostring(#sorts > 0 and separate))
  end,
  GetNumItemSearchResults = function() return #found end,
  GetItemSearchResultInfo = function(k, i) return found[i] and row(k, found[i]) end,
  PlaceBid = function(auction, amount) rec("bid " .. auction .. " " .. amount) end,
})
local bindings, saved = { F7 = "" }, 0
function GetBindingAction(key) return bindings[key] or "" end
function SetBinding(key, action) bindings[key] = action; return true end
function SaveBindings() saved = saved + 1 end
function GetCurrentBindingSet() return 2 end

-- HelloForever's saved data: written by HelloForever only. The test compares its serialised form
-- before and after, and a new key raises.
local function dump(v)
  if type(v) ~= "table" then return tostring(v) end
  local keys = {}
  for k in pairs(v) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  local parts = {}
  for _, k in ipairs(keys) do parts[#parts + 1] = tostring(k) .. "=" .. dump(v[k]) end
  return "{" .. table.concat(parts, ",") .. "}"
end
local function guard(t)
  return setmetatable(t, { __newindex = function(_, k) error("write to HelloForeverDB: " .. tostring(k)) end })
end
local scans = {}
local function scan(at, items, done)
  HelloForeverDB = guard({ auctionAsked = at - 9, auction = guard({ v = 1, at = at, asked = at - 9,
    done = done ~= false, listings = 30, skipped = 0, bidOnly = 0, items = guard(items) }) })
  scans[#scans + 1] = { db = HelloForeverDB, before = dump(HelloForeverDB) }
end
scan(server - 1000, { [1] = "5,10,5" })   -- a scan from the saved data, too old to act on

HelloTradeDB = nil
local chunk = loadfile("./HelloTrade/HelloTrade.lua")
check("HelloTrade/HelloTrade.lua loads", chunk ~= nil)
local NS = {}   -- the addon's namespace (the second value the client passes a file)
if chunk then chunk("HelloTrade", NS) end
local f = frames[1] or { scripts = { OnEvent = function() end }, events = {} }
local function fire(event, ...)   -- the client delivers a documented event to a frame that registered it
  local payload = eventPayload(event)
  if not payload then error("fixture: the client documents no event " .. event, 0) end
  local n = select("#", ...)
  if n > #payload then error(("fixture: %s: %d values, the client sends %d"):format(event, n, #payload), 0) end
  local a = { ... }
  for i, s in ipairs(payload) do conform(event, s, a[i]) end
  if f.events[event] then f.scripts.OnEvent(f, event, ...) end
end

-- 0. The test double refuses what the client does not do.
local function refused(fn, ...) local ok, err = pcall(fn, ...); return not ok and tostring(err):find("^fixture:") ~= nil end
check("the double refuses an item id where the client takes an item key",
  refused(C_AuctionHouse.GetItemKeyInfo, 9))
check("the double refuses a buyout with no amount", refused(C_AuctionHouse.PlaceBid, 11))
check("the double refuses a price that is not a number", refused(fire, "COMMODITY_PRICE_UPDATED", "1", 10))
check("the double refuses an event the client does not document", refused(fire, "AUCTION_HOUSE_BUYOUT_DONE"))
check("the double refuses a call the client does not document",
  refused(checked, "C_AuctionHouse.GetItemCommodityStatusByID", function() end))
check("the double refuses a call it does not hold", refused(function() C_AuctionHouse.GetQuoteDurationRemaining = nil end))
local good = row(key(9), { auctionID = 1, buyoutAmount = 5 })
local ok = pcall(conform, "row", { "r", "ItemSearchResultInfo", false }, good)
good.buyout = 1
check("the double takes a whole search result and refuses one with a field the client does not send",
  ok and refused(conform, "row", { "r", "ItemSearchResultInfo", false }, good))
check("the double refuses a return the client does not give",
  refused(checked("C_AuctionHouse.GetQuoteDurationRemaining", function() return 30, 1 end)))
check("the double refuses a missing return",
  refused(checked("C_AuctionHouse.GetQuoteDurationRemaining", function() end)))
check("the double refuses to register an event the client does not document",
  refused(function() CreateFrame("Frame"):RegisterEvent("AUCTION_HOUSE_BUYOUT_DONE") end))
local need = { "PLAYER_LOGIN", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "COMMODITY_PRICE_UPDATED",
  "COMMODITY_PRICE_UNAVAILABLE", "COMMODITY_PURCHASE_SUCCEEDED", "COMMODITY_PURCHASE_FAILED",
  "ITEM_SEARCH_RESULTS_UPDATED", "AUCTION_HOUSE_PURCHASE_COMPLETED", "AUCTION_HOUSE_SHOW_ERROR" }
local all = true
for _, e in ipairs(need) do all = all and f.events[e] == true end
check("HelloTrade registers each event it handles; only those reach it", all)
do
  local got, real, was = false, f.scripts.OnEvent, f.events.AUCTION_HOUSE_SHOW
  f.scripts.OnEvent, f.events.AUCTION_HOUSE_SHOW = function() got = true end, nil
  fire("AUCTION_HOUSE_SHOW")
  f.scripts.OnEvent, f.events.AUCTION_HOUSE_SHOW = real, was
  check("the double delivers no event to a frame that did not register it", not got)
end
check("the double refuses fewer returns than the client gives",
  refused(checked("C_AuctionHouse.GetItemKeyInfo", function() end), key(9)))
check("the double takes no return where the client may give nothing",
  pcall(checked("C_Item.GetItemInfo", function() end), 3))

local press = function() if HelloTrade_Press then HelloTrade_Press() end end
local function last() return calls[#calls] end
local function ban(id, v) if HelloTradeDB then HelloTradeDB.settings.ban[id] = v end end
local function settings() return HelloTradeDB and HelloTradeDB.settings or {} end
local function stateNow() if NS.state then return (NS.state()) end return "?" end
local function locked() if NS.state then return select(2, NS.state()) == true end return nil end
-- Each case starts from a whole fresh auction state: the house closed, 30 s later, the double's
-- state reset, the default settings, then a new scan and the house open again.
local function fresh(items, at)
  fire("AUCTION_HOUSE_CLOSED")
  advance(30)
  calls, found, uncached, quoteLeft, money = {}, {}, {}, 30, 100000
  if HelloTradeDB then   -- the default settings, all of them
    HelloTradeDB.settings.gate, HelloTradeDB.settings.keep, HelloTradeDB.settings.ban = 200, 3000, { [5530] = true }
  end
  if items then scan(at or server, items) end
  lines = {}
  fire("AUCTION_HOUSE_SHOW")
end

-- 1. The binding: F7 is free, so HelloTrade takes it.
fire("PLAYER_LOGIN")
check("F7 bound to HELLOTRADE_BUY when free", bindings.F7 == "HELLOTRADE_BUY" and saved == 1)
check("the settings get their defaults: gate, keep, ban list 5530",
  settings().gate == 200 and settings().keep == 3000 and type(settings().ban) == "table" and settings().ban[5530] == true)

-- 2. A press with the house closed does nothing.
lines = {}
press()
check("a press with the house closed calls and logs nothing", #calls == 0 and #lines == 0)

-- 3. Scans that are not used.
fresh({ [1] = "5,10,5" }, server - 1000)
press()
check("a scan older than 300 s is not read", #calls == 0 and not said("candidates %(gate"))
fresh()
scan(server, { [1] = "5,10,5" }, false)
advance(2)
press()
check("a scan not done is not used", #calls == 0 and not said("candidates %(gate"))

-- 4. Candidates.
--  1: 100 NPC; 10x5 and 60x3 under, 120 over: qty 8, cost 230, gain 570.
--  2: 50 NPC; 49x100 under: gain 100 < 200: below the gate.
--  3: no NPC price: skipped.
--  4: 1000 NPC; 500x200: cost 100000 > purse - keep: skipped.
--  5: 100 NPC; 1x10: gain 990: best.
--  6: 100 NPC; 100x50 not under (equal): nothing.
--  9: gear, 1x400, gain 100 < 200: below the gate.
--  5530: 100 NPC; 10x10: gain 900, but on the ban list: never listed.
local SCAN = { [1] = "10,10,5;60:3;120:2", [2] = "100,49,100", [3] = "4,1,4", [4] = "200,500,200",
  [5] = "10,1,10", [6] = "50,100,50", [9] = "1,400,1", [5530] = "10,10,10" }
fresh(SCAN)
check("candidates printed: 2, the best first",
  said("2 candidates") and said("5 Item5 x10 cost 10 gain 990") and said("1 Item1 x8 cost 230 gain 570"))
check("item 2 under the gate, 3 with no price, 4 over the purse, 9 gear under the gate: none listed",
  not said(" Item2 ") and not said(" Item3 ") and not said(" Item4 ") and not said(" Item9 "))
check("5530, on the ban list, is not listed though under its NPC price", not said(" Item5530 "))

-- 5. A commodity: start, priced, confirm, bought; one request at a time; a done request locks nothing.
fresh(SCAN)
press()
check("press 1 starts the best candidate", last() == "start 5 10")
press()
check("a press while the price is awaited starts nothing more", #calls == 1 and said("waiting"))
fire("COMMODITY_PRICE_UPDATED", 1, 10)
press()
check("press with the price under the gate confirms", last() == "confirm 5 10")
press()
check("a press while the confirm is awaited does nothing", #calls == 2)
fire("COMMODITY_PURCHASE_SUCCEEDED")
check("the buy is logged", said("bought 5 x10"))
press()
check("after a buy the next press starts the next candidate at once", last() == "start 1 8")

-- 6. The price is past the gate: cancel after its answer, and commodities lock for the visit.
fresh({ [1] = "10,10,5;60:3", [5] = "10,1,10" })
press()
fire("COMMODITY_PRICE_UPDATED", 100, 1000)   -- gain 0
press()
check("a price past the gate is cancelled", last() == "cancel")
press()
check("after a cancel no commodity starts in this visit", #calls == 2 and said("1 skipped: commodities are locked"))
fresh({ [1] = "10,10,5;60:3" })
press()
check("the house closed and opened again: commodities start again", last() == "start 1 8")

-- 7. A request takes exactly one price: a further price is a changed quote, so cancel and lock.
fresh({ [1] = "10,10,5;60:3" })
press()
fire("COMMODITY_PRICE_UPDATED", 29, 232)
fire("COMMODITY_PRICE_UPDATED", 30, 240)
check("a further price while priced cancels at once and locks", last() == "cancel" and locked() == true)
fresh({ [1] = "10,10,5;60:3" })
press()
fire("COMMODITY_PRICE_UPDATED", 29, 232)
press()
fire("COMMODITY_PRICE_UPDATED", 30, 240)
check("a further price while confirming cancels and locks", last() == "cancel" and locked() == true)

-- 7a. A price whose total is not its unit price times the request's quantity is not this request's.
fresh({ [5] = "10,1,10" })
press()
fire("COMMODITY_PRICE_UPDATED", 2, 10)   -- 2 x 10 = 20, not 10
check("a total that is not unit x quantity: cancel and lock", last() == "cancel" and locked() == true
  and not said("confirm"))

-- 7b. A price with no start of its own is dropped and locks.
fresh({ [5] = "10,1,10" })
fire("COMMODITY_PRICE_UPDATED", 1, 10)
press()
check("a price while idle is dropped and locks: no start", #calls == 0 and locked() == true)
fresh({ [5] = "10,1,10", [1] = "10,10,5;60:3" })
press(); fire("COMMODITY_PRICE_UPDATED", 1, 10); press(); fire("COMMODITY_PURCHASE_SUCCEEDED")
check("a done request locks nothing", locked() == false)
fire("COMMODITY_PRICE_UPDATED", 1, 10)   -- a later price after the buy
press()
check("a price after a done request is dropped and locks", #calls == 2 and locked() == true)

-- 8. A success before the confirm is no buy.
fresh({ [1] = "10,10,5;60:3" })
press()
check("a fresh start for the success check", #calls == 1 and last() == "start 1 8")
fire("COMMODITY_PURCHASE_SUCCEEDED")
press()
check("a success before the confirm is dropped, and the start still waits",
  not said("bought") and said("dropped COMMODITY_PURCHASE_SUCCEEDED %(started/open%)") and said("waiting"))

-- 9. The time-out runs before any answer: an answer at 10 s or later never moves a request on.
for _, late in ipairs({ 10, 11 }) do
  fresh({ [5] = "10,1,10", [1] = "10,10,5;60:3", [9] = "1,100,1" })
  press()
  advance(9)
  press()
  check(("%d s: still waiting before 10 s"):format(late), #calls == 1)
  advance(late - 9)
  fire("COMMODITY_PRICE_UPDATED", 1, 10)
  check(("%d s: a price at or after 10 s does not price the start; no cancel; commodities locked"):format(late),
    stateNow() == "idle" and locked() == true and #calls == 1 and said("commodities locked"))
  press()
  check(("%d s: while locked no commodity starts; gear goes on"):format(late), last() == "search 9 true"
    and said("1 skipped: commodities are locked"))
end
fresh({ [5] = "10,1,10" })
press(); fire("COMMODITY_PRICE_UPDATED", 1, 10)
advance(10)
fire("COMMODITY_PRICE_UPDATED", 120, 1200)
press()
check("a priced request is cancelled at 10 s, before a later price can count", calls[2] == "cancel"
  and #calls == 2 and said("over 10 s old") and not said("confirm"))
fresh({ [5] = "10,1,10" })
press(); fire("COMMODITY_PRICE_UPDATED", 1, 10); press()
advance(10)
fire("COMMODITY_PURCHASE_SUCCEEDED")
check("a success at 10 s does not end the confirm as a buy: it locks", not said("bought") and locked() == true)
fresh({ [9] = "2,100,2" })
press()
advance(10)
found = { { auctionID = 51, buyoutAmount = 100 } }
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))
press()
check("gear: a search result at 10 s is taken as EXPIRE; no buyout", #calls == 1 and said("no answer")
  and said("ITEM_SEARCH_RESULTS_UPDATED taken as EXPIRE"))
fresh({ [9] = "2,100,2" })
press()
found = { { auctionID = 61, buyoutAmount = 100 }, { auctionID = 62, buyoutAmount = 100 } }
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))
press()
advance(10)
fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 61)
press()
check("gear: a buyout's completion at 10 s is dropped; the item ends, no further buyout", #calls == 2
  and stateNow() == "idle" and locked() == false)

-- 10. No cancel before the start's answer.
fresh({ [1] = "10,10,5;60:3", [5] = "10,1,10" })
press()
ban(5, true)
press()
check("a start banned before its price is not cancelled yet", #calls == 1 and said("banned"))
fire("COMMODITY_PRICE_UPDATED", 1, 10)
press()
check("its answer came: now it is cancelled, and commodities lock", last() == "cancel" and said("5 is banned")
  and locked() == true)

-- 11. The purse: at the start and at the confirm.
fresh({ [1] = "10,10,5;60:3" })
money = 3100   -- 100 over the 3000 kept < 230
press()
check("a candidate the purse no longer pays is skipped", #calls == 0 and said("skip 1"))
if HelloTradeDB then HelloTradeDB.settings.keep = 99999 end   -- a case that changes a setting
fresh({ [1] = "10,10,5;60:3" })
check("fresh() restores the default keep", settings().keep == 3000)
press()
fire("COMMODITY_PRICE_UPDATED", 29, 232)
money = 3200
press()
check("a priced buy over the purse is cancelled", last() == "cancel")

-- 12. An expired quote is not confirmed.
fresh({ [5] = "10,1,10" })
press()
fire("COMMODITY_PRICE_UPDATED", 1, 10)
quoteLeft = 0
press()
check("an expired quote is cancelled", last() == "cancel" and said("the quote expired"))

-- 13. The ban list is read at each step that can spend.
fresh({ [1] = "10,10,5;60:3", [5] = "10,1,10" })
ban(5, true)   -- banned after the scan: 5 is the best candidate
press()
check("a candidate banned after the scan is not started", last() == "start 1 8" and said("5 is banned"))
ban(1, true)
press()
check("a start banned while it waits for its price waits for its answer", #calls == 1)
fire("COMMODITY_PRICE_UPDATED", 29, 232)
ban(1, nil)
press()
check("unbanned before the confirm: confirmed at its own price", last() == "confirm 1 8")
fresh({ [1] = "10,10,5;60:3" })
press()
fire("COMMODITY_PRICE_UPDATED", 29, 232)
ban(1, true)
press()
check("a priced buy banned before the confirm is cancelled", last() == "cancel")

-- 14. A failed confirm and an unavailable price end the request, and lock commodities.
fresh({ [5] = "10,1,10", [1] = "10,10,5;60:3" })
press()
fire("COMMODITY_PRICE_UPDATED", 1, 10)
press()
fire("COMMODITY_PURCHASE_FAILED")
press()
check("after a failed confirm commodities are locked", #calls == 2 and said("1 skipped: commodities are locked"))
fresh({ [5] = "10,1,10" })
press()
fire("COMMODITY_PRICE_UNAVAILABLE")
check("an unavailable price ends the start and locks", stateNow() == "idle" and locked() == true and #calls == 1)

-- 15. The house closes: the state is cleared, the ticker stops.
fresh({ [5] = "10,1,10" })
press()
fire("AUCTION_HOUSE_CLOSED")
fire("COMMODITY_PRICE_UPDATED", 1, 10)
press()
check("after the close a press calls nothing", #calls == 1)
advance(4)
fire("AUCTION_HOUSE_SHOW")
advance(2)
press()
check("a reopened house has no pending buy and no old candidate", #calls == 1)

-- 16. One scan is acted on once; candidates expire with their scan.
fresh({ [5] = "10,1,10" })
press(); fire("COMMODITY_PRICE_UPDATED", 1, 10); press(); fire("COMMODITY_PURCHASE_SUCCEEDED")
advance(10)
press()
check("the same scan gives no new candidates", #calls == 2 and said("no candidate"))
fresh({ [5] = "10,1,10" })
advance(301)
press()
check("candidates of a scan over 300 s old are dropped", #calls == 0 and said("candidates dropped"))

-- 17. Gear (a single listing): a search, then one buyout a press for each listing under the NPC price.
--  9: 500 NPC; the scan has 2x100 and 1x450: gain 850, a candidate.
fresh({ [9] = "3,100,2;450:1" })
press()
check("gear: press 1 searches the item, sorted, own auctions apart", last() == "search 9 true")
press()
check("gear: a press while the search is awaited does nothing", #calls == 1)
found = {
  { auctionID = 11, buyoutAmount = 100 },
  { auctionID = 12, buyoutAmount = 100, containsOwnerItem = true },
  { auctionID = 13, buyoutAmount = 480 },
  { auctionID = 14, buyoutAmount = 600 },
  { auctionID = 15, bidAmount = 10 },
}
fire("ITEM_SEARCH_RESULTS_UPDATED", key(4))
fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 9, itemLevel = 5, itemSuffix = 0, battlePetSpeciesID = 0 })
press()
check("gear: another item's or another variant's results are not taken", #calls == 1)
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))
check("gear: the listings under the NPC price are logged (gain 420)", said("9: 2 listings under 500, gain 420"))
press()
check("gear: the cheapest listing is bought out", last() == "bid 11 100")
press()
check("gear: a press while the buyout is awaited does nothing", #calls == 2)
fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 999)
press()
check("gear: another auction's completion does not end the wait", #calls == 2)
fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 11)
check("gear: the buyout is logged", said("bought auction 11"))
press()
check("gear: the next listing; own, over the NPC price and bid-only ones are left", last() == "bid 13 480")
fire("AUCTION_HOUSE_SHOW_ERROR", 1)
press()
check("gear: an error ends the item", #calls == 3 and said("AUCTION_HOUSE_SHOW_ERROR") and said("no candidate"))

-- 18. Gear searches that buy nothing.
fresh({ [9] = "1,100,1" })
press()
found = { { auctionID = 21, buyoutAmount = 450 } }
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))
press()
check("gear: a search whose gain is under the gate buys nothing", last() == "search 9 true"
  and said("gain 50 under the gate"))
fresh({ [9] = "1,100,1" })
if HelloTradeDB then HelloTradeDB.settings.gate = 0 end
press()
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))
local ok2 = pcall(press)
check("gear: an empty search ends the item, with its reason", ok2 and last() == "search 9 true"
  and said("9: no listing under 500") and said("no candidate") and not said("gain 0 under the gate"))
fresh({ [9] = "2,100,2" })
press()
advance(11)
press()
found = { { auctionID = 51, buyoutAmount = 100 } }
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))
check("gear: a search with no answer in 10 s is cleared by the press; a later result is dropped",
  #calls == 1 and said("no answer") and said("dropped ITEM_SEARCH_RESULTS_UPDATED"))

-- 19. Gear: the purse and the ban list at each buyout.
fresh({ [9] = "2,100,2" })
press()
found = { { auctionID = 31, buyoutAmount = 100 }, { auctionID = 32, buyoutAmount = 150 } }
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))
money = 3120   -- 120 over the 3000 kept
press()
check("gear: a listing the purse pays is bought out", last() == "bid 31 100")
fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 31)
press()
check("gear: a listing over the purse is skipped", last() == "bid 31 100" and said("skip auction 32"))
fresh({ [9] = "2,100,2" })
press()
found = { { auctionID = 61, buyoutAmount = 100 } }
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))
ban(9, true)
press()
check("gear: a listing banned before the buyout is not bought, and the item ends", #calls == 1 and said("9 is banned"))

-- 19a. Gear listings are bought cheapest first, whatever the order of the rows.
fresh({ [9] = "2,100,2" })
press()
found = { { auctionID = 71, buyoutAmount = 250 }, { auctionID = 72, buyoutAmount = 100 } }
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))
press()
check("gear: the cheapest listing first", last() == "bid 72 100")

-- 20. An item whose key the client has not cached is skipped.
fresh()
uncached[9] = true
scan(server, { [9] = "1,1,1" })
advance(2)
press()
check("an uncached item key: the item is skipped", #calls == 0 and said("0 candidates"))

-- 22. The transition table (redesign notes 3 and 4): every input is an event, and one table keyed
-- by state and lock decides. The addon's namespace gives the table (NS.ACCEPT) and the state now
-- (NS.state(): state, locked, request).
local ACC = NS.ACCEPT
local function request() if NS.state then return select(3, NS.state()) end end
local function keyNow() return stateNow() .. "/" .. (locked() and "locked" or "open") end
local KEYS = { "idle/open", "idle/locked", "started/open", "priced/open", "confirming/open", "searching/open",
  "searching/locked", "listed/open", "listed/locked", "bidding/open", "bidding/locked" }
local INPUTS = { "PRESS" }   -- the key press, then every event of the fixture (the house's open and close among them)
for e in pairs(API.events) do INPUTS[#INPUTS + 1] = e end
table.sort(INPUTS)
local ARGS = { COMMODITY_PRICE_UPDATED = { 1, 10 }, ITEM_SEARCH_RESULTS_UPDATED = { key(9) },
  AUCTION_HOUSE_PURCHASE_COMPLETED = { 81 }, AUCTION_HOUSE_SHOW_ERROR = { 1 } }
local function deliver(x) if x == "PRESS" then press() else fire(x, unpack(ARGS[x] or {})) end end
-- A fresh house, then the steps to key k. Idle: 5 (gain 990), gear 9 (800), 1 (570). Commodity
-- states: 5, 10 units. Gear states: 9, a search with two listings (81, 82). A lock comes from a
-- price with no start of its own while idle.
local function driveTo(k)
  local s, lk = k:match("^(%a+)/(%a+)$")
  local items = { [5] = "10,1,10", [1] = "10,10,5;60:3", [9] = "2,100,2" }
  if s == "searching" or s == "listed" or s == "bidding" then items = { [9] = "2,100,2" } end
  fresh(items)
  found = { { auctionID = 81, buyoutAmount = 100 }, { auctionID = 82, buyoutAmount = 100 } }
  if lk == "locked" then fire("COMMODITY_PRICE_UPDATED", 1, 10) end
  if s == "idle" then return end
  press()
  if s == "priced" or s == "confirming" then fire("COMMODITY_PRICE_UPDATED", 1, 10) end
  if s == "confirming" then press() end
  if s == "listed" or s == "bidding" then fire("ITEM_SEARCH_RESULTS_UPDATED", key(9)) end
  if s == "bidding" then press() end
end
-- What each step must do in these set-ups: the state after, the lock after, the request, the calls.
local function wasCommodity(k) return k:match("^started") or k:match("^priced") or k:match("^confirming") end
local EFFECT = {
  next = function(k, st, lk, _, c) return c == 1 and st == (k == "idle/open" and "started" or "searching")
    and lk == (k == "idle/locked") end,
  wait = function(k, st, lk, r, c, before) return c == 0 and keyNow() == k and dump(r) == before end,
  confirm = function(_, st, lk, _, c, _, last1) return c == 1 and st == "confirming" and not lk and last1 == "confirm 5 10" end,
  bid = function(k, st, lk, r, c, _, last1) return c == 1 and st == "bidding" and lk == k:match("locked") ~= nil
    and last1 == "bid 81 100" and r and #r.bids == 1 end,
  timeout = function(k, st, lk, _, c) return c == 0 and st == "idle"
    and lk == (wasCommodity(k) ~= nil or k:match("locked") ~= nil) end,
  timeoutCancel = function(_, st, lk, _, c, _, last1) return c == 1 and last1 == "cancel" and st == "idle" and lk end,
  priced = function(_, st, lk, r, c) return c == 0 and st == "priced" and not lk and r and r.total == 10 end,
  requoted = function(_, st, lk, _, c, _, last1) return c == 1 and last1 == "cancel" and st == "idle" and lk end,
  done = function(_, st, lk, _, c) return c == 0 and st == "idle" and not lk end,
  failed = function(k, st, lk, _, c) return c == 0 and st == "idle"
    and lk == (wasCommodity(k) ~= nil or k:match("locked") ~= nil) end,
  results = function(k, st, lk, r, c) return c == 0 and st == "listed" and r and #r.bids == 2
    and lk == (k:match("locked") ~= nil) end,
  bought = function(k, st, lk, r, c) return c == 0 and st == "listed" and r and #r.bids == 1 and r.bidding == nil
    and lk == (k:match("locked") ~= nil) end,
  stray = function(_, st, lk, r, c, before, _, s0) return c == 0 and st == s0 and lk and dump(r) == before end,
  show = function(k, _, _, r, c, before) return c == 0 and keyNow() == k and dump(r) == before end,
  close = function(_, st, lk, _, c) return c == 0 and st == "idle" and not lk end,
}

local reached = true
for _, k in ipairs(KEYS) do driveTo(k); reached = reached and keyNow() == k end
check("the test reaches every state and lock", reached)

-- Every key x every input, fresh and 10 s later: the table's step and its effect, or a drop that
-- leaves the request, the lock and the calls as they were; and never more than one call an input.
local ok, bad, oneCall = ACC ~= nil, {}, true
for _, k in ipairs(KEYS) do
  for _, late in ipairs({ false, true }) do
    for _, x in ipairs(INPUTS) do
      driveTo(k)
      if late then advance(10) end
      local n0, before, s0 = #calls, dump(request()), stateNow()
      deliver(x)
      local row = ACC and ACC[k] or {}
      local step = row[x]
      if late and row.EXPIRE and x ~= "AUCTION_HOUSE_CLOSED" then step = row.EXPIRE end
      local good
      if step then
        good = EFFECT[step] and EFFECT[step](k, stateNow(), locked(), request(), #calls - n0, before, last(), s0)
      else
        good = keyNow() == k and dump(request()) == before and #calls == n0
      end
      if #calls - n0 > 1 then oneCall = false end
      if not good then
        ok = false
        bad[#bad + 1] = k .. (late and " +10s" or "") .. " + " .. x .. " -> " .. keyNow()
      end
    end
  end
end
check("every state and lock x every input, fresh and at 10 s: the table's step and its effect, or no change at all", ok)
if not ok then out("  " .. table.concat(bad, "; ")) end
check("at most one API call an input, every state and lock x every input", oneCall)

driveTo("started/open")
fire("COMMODITY_PURCHASE_FAILED")
press()
check("a failure before the price does not end the start: it still waits for its own price",
  #calls == 1 and said("waiting"))

-- The table itself.
local function keys(t) local k = {} for x in pairs(t or {}) do k[#k + 1] = x end table.sort(k) return table.concat(k, ",") end
local tableKeys = {}
for k in pairs(ACC or {}) do tableKeys[#tableKeys + 1] = k end
table.sort(tableKeys)
local sortedKEYS = { unpack(KEYS) }
table.sort(sortedKEYS)
check("table: exactly the reachable states and locks (a commodity request never runs locked)",
  table.concat(tableKeys, ",") == table.concat(sortedKEYS, ","))
check("table: a start leaves `started` only on its price, `unavailable`, the time-out or the house's close",
  ACC ~= nil and keys(ACC["started/open"]) ==
  "AUCTION_HOUSE_CLOSED,AUCTION_HOUSE_SHOW,COMMODITY_PRICE_UNAVAILABLE,COMMODITY_PRICE_UPDATED,EXPIRE,PRESS"
  and ACC["started/open"].PRESS == "wait")
local inv = ACC ~= nil
for k, row in pairs(ACC or {}) do
  local s = k:match("^(%a+)/")
  inv = inv and row.AUCTION_HOUSE_SHOW == "show" and row.AUCTION_HOUSE_CLOSED == "close" and row.PRESS ~= nil
  inv = inv and ((row.EXPIRE ~= nil) == (s ~= "idle" and s ~= "listed"))
  local p = row.COMMODITY_PRICE_UPDATED
  if s == "started" then inv = inv and p == "priced"
  elseif s == "priced" or s == "confirming" then inv = inv and p == "requoted"
  elseif k:match("locked") then inv = inv and p == nil
  else inv = inv and p == "stray" end
  for x, step in pairs(row) do
    inv = inv and EFFECT[step] ~= nil and (x == "PRESS" or x == "EXPIRE" or API.events[x] ~= nil)
  end
end
check("table: every state takes the press and the house's open and close; a waiting state times out; a request takes one price, a later one is a changed quote, a stray one locks; every step named", inv)

-- A press in every state and lock, banned and with a poor purse: no spend.
local SPEND = { start = true, confirm = true, bid = true, search = true }
local pressOk, pressBad = true, {}
for _, k in ipairs(KEYS) do
  for _, mode in ipairs({ "banned", "poor" }) do
    driveTo(k)
    local n0 = #calls
    if mode == "banned" then ban(5, true); ban(1, true); ban(9, true) end
    if mode == "poor" then money = 3000 end
    press()
    for i = n0 + 1, #calls do
      local kind = calls[i]:match("^%a+")
      if SPEND[kind] or (kind == "cancel" and k ~= "priced/open") then
        pressOk = false
        pressBad[#pressBad + 1] = k .. "/" .. mode .. ": " .. calls[i]
      end
    end
  end
end
check("every state and lock: a press banned or with a poor purse spends nothing; a cancel only from `priced`", pressOk)
if not pressOk then out("  " .. table.concat(pressBad, "; ")) end

fresh({ [5] = "10,1,10", [1] = "10,10,5;60:3", [9] = "1,100,1" })   -- 5 (990), 1 (570), gear 9 (400)
press(); fire("COMMODITY_PRICE_UPDATED", 1, 10); press()
advance(11)
press()
check("a confirm with no answer: the press is taken as EXPIRE, nothing else", #calls == 2 and locked() == true
  and said("PRESS taken as EXPIRE"))
press()
check("then commodities are locked and gear goes on", last() == "search 9 true" and said("1 skipped: commodities are locked"))
fire("AUCTION_HOUSE_CLOSED")
check("AUCTION_HOUSE_CLOSED clears the lock", locked() == false)
fresh({ [5] = "10,1,10", [9] = "2,100,2" })
press(); fire("COMMODITY_PRICE_UPDATED", 1, 10)
advance(10)
press()
check("an expired quote with gear queued: one press, one step (the cancel only)", #calls == 2 and last() == "cancel")
fresh({ [5] = "10,1,10" })
press()
advance(10)
fire("AUCTION_HOUSE_SHOW")
check("the house shown again at 10 s: the start expires, commodities lock", stateNow() == "idle" and locked() == true)

-- The spec's table is this table, printed (docs/specs/414.md, section 4.1).
local spec, rows = io.open("docs/specs/414.md"):read("*a"), {}
local block = spec:match("<!%-%- accept table %-%->(.-)<!%-%- end accept table %-%->") or ""
for k, x, step in block:gmatch("\n| `([%a/]+)` | `([%u_]+)` | `(%a+)` |") do rows[k .. " " .. x] = step end
local same = ACC ~= nil and next(rows) ~= nil
for k, row in pairs(ACC or {}) do
  for x, step in pairs(row) do same = same and rows[k .. " " .. x] == step; rows[k .. " " .. x] = nil end
end
check("the spec's table is the code's table, entry for entry", same and next(rows) == nil)

-- 21. The whole run.
local banned = false
for _, c in ipairs(every) do if c:find("5530") then banned = true end end
check("5530 is never started, searched or bought, the whole run", not banned and #every > 30)
local same = #scans > 20
for _, s in ipairs(scans) do same = same and dump(s.db) == s.before end
check("HelloForeverDB unchanged, every scan", same)
check("the log is kept", HelloTradeDB ~= nil and #HelloTradeDB.log > 10)
for _ = 1, 600 do press() end
check("the log keeps 500 lines at most", HelloTradeDB ~= nil and #HelloTradeDB.log == 500)
bindings.F7 = "TOGGLEBACKPACK"
fire("PLAYER_LOGIN")
check("F7 taken: left as it is", bindings.F7 == "TOGGLEBACKPACK" and saved == 1)

out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
