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
    if r.n > #doc.returns then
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
local calls = {}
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
  StartCommoditiesPurchase = function(id, qty) calls[#calls + 1] = "start " .. id .. " " .. qty end,
  ConfirmCommoditiesPurchase = function(id, qty) calls[#calls + 1] = "confirm " .. id .. " " .. qty end,
  CancelCommoditiesPurchase = function() calls[#calls + 1] = "cancel" end,
  GetQuoteDurationRemaining = function() return quoteLeft end,
  -- gear: a search by item key, its results, a buyout by auction id
  MakeItemKey = function(id) return key(id) end,
  SendSearchQuery = function(k, sorts, separate)
    for i, s in ipairs(sorts) do conform("SendSearchQuery sorts[" .. i .. "]", { "sort", "AuctionHouseSortType", false }, s) end
    calls[#calls + 1] = "search " .. k.itemID .. " " .. tostring(#sorts > 0 and separate)
  end,
  GetNumItemSearchResults = function() return #found end,
  GetItemSearchResultInfo = function(k, i) return found[i] and row(k, found[i]) end,
  PlaceBid = function(auction, amount) calls[#calls + 1] = "bid " .. auction .. " " .. amount end,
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
local before = dump(HelloForeverDB)

HelloTradeDB = nil
local chunk = loadfile("./HelloTrade/HelloTrade.lua")
check("HelloTrade/HelloTrade.lua loads", chunk ~= nil)
if chunk then chunk("HelloTrade", {}) end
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
local press = function() if HelloTrade_Press then HelloTrade_Press() end end
local function last() return calls[#calls] end

-- 1. The binding: F7 is free, so HelloTrade takes it.
fire("PLAYER_LOGIN")
check("F7 bound to HELLOTRADE_BUY when free", bindings.F7 == "HELLOTRADE_BUY" and saved == 1)
check("the settings get their defaults", HelloTradeDB ~= nil and HelloTradeDB.settings.gate == 200 and HelloTradeDB.settings.keep == 3000)

-- 2. A press with the house closed does nothing.
lines = {}
press()
check("a press with the house closed calls and logs nothing", #calls == 0 and #lines == 0)

-- 3. The house opens with an old scan: no candidate.
lines = {}
fire("AUCTION_HOUSE_SHOW")
advance(2)
press()
check("a scan older than 300 s is not read", #calls == 0 and not said("candidates %(gate"))
check("old scan: HelloForeverDB unchanged", dump(HelloForeverDB) == before)

-- 4. A scan in progress (not done): not used.
scan(server, { [1] = "5,10,5" }, false)
advance(2)
press()
check("a scan not done is not used", #calls == 0)

-- 5. A new complete scan.
--  1: 100 NPC; 10x5 and 60x3 under, 120 over: qty 8, cost 230, gain 570.
--  2: 50 NPC; 49x100 under: gain 100 < 200: below the gate.
--  3: no NPC price: skipped.
--  4: 1000 NPC; 500x200: cost 100000 > purse - keep: skipped.
--  5: 100 NPC; 1x10: gain 990: best.
--  6: 100 NPC; 100x50 not under (equal): nothing.
--  9: gear, a single listing: 1x400, gain 100 < 200: below the gate.
--  5530: 100 NPC; 10x10: gain 900, the best, but on the ban list: never listed.
scan(server, {
  [1] = "10,10,5;60:3;120:2", [2] = "100,49,100", [3] = "4,1,4", [4] = "200,500,200",
  [5] = "10,1,10", [6] = "50,100,50", [9] = "1,400,1", [5530] = "10,10,10",
})
before = dump(HelloForeverDB)
lines = {}
advance(2)
check("candidates printed: 2, the best first",
  said("2 candidates") and said("5 Item5 x10 cost 10 gain 990") and said("1 Item1 x8 cost 230 gain 570"))
check("item 2 under the gate, 3 with no price, 4 over the purse, 9 gear under the gate: none listed",
  not said(" Item2 ") and not said(" Item3 ") and not said(" Item4 ") and not said(" Item9 "))
check("5530, on the ban list, is not listed though under its NPC price", not said(" Item5530 "))

-- 6. The press steps: start, priced, confirm.
press()
check("press 1 starts the best candidate", last() == "start 5 10")
press()
check("a press while the price is awaited starts nothing more", #calls == 1)
fire("COMMODITY_PRICE_UPDATED", 1, 10)
press()
check("press with the price under the gate confirms", last() == "confirm 5 10")
press()
check("a press while the confirm is awaited does nothing", #calls == 2)
fire("COMMODITY_PURCHASE_SUCCEEDED")
check("the buy is logged", said("bought 5"))

-- 7. The price moved: cancel.
press()
check("the next press starts the next candidate", last() == "start 1 8")
fire("COMMODITY_PRICE_UPDATED", 80, 640)   -- gain 160 < 200
press()
check("a price that moved past the gate is cancelled", last() == "cancel")
press()
check("no candidate left: nothing called", #calls == 4)

-- 8. One scan is acted on once.
advance(10)
press()
check("the same scan gives no new candidates", #calls == 4)

-- 9. The 10 s limit: a start with no answer is cancelled.
scan(server, { [5] = "10,1,10" })
advance(2)
press()
check("a new scan gives a new candidate", last() == "start 5 10")
advance(9)
press()
check("still waiting before 10 s", #calls == 5)
advance(2)
press()
check("after 10 s with no price the start is cancelled", last() == "cancel" and said("no answer"))

-- 10. The purse: it fell under the cost since the scan.
scan(server, { [1] = "10,10,5;60:3" })
advance(2)
money = 3100   -- 3100 - 3000 keep = 100 < 230
press()
check("a candidate the purse no longer pays is skipped", #calls == 6 and said("skip 1"))
money = 100000

-- 11. A confirm that the purse cannot pay at the price is cancelled.
scan(server, { [1] = "10,10,5;60:3" })
advance(2)
press()
check("start again", last() == "start 1 8")
fire("COMMODITY_PRICE_UPDATED", 30, 230)
money = 3200
press()
check("a priced buy over the purse is cancelled", last() == "cancel")
money = 100000

-- 12. The house closes: the state is cleared, the ticker stops.
scan(server, { [5] = "10,1,10" })
advance(2)
press()
check("start before the close", last() == "start 5 10")
fire("AUCTION_HOUSE_CLOSED")
fire("COMMODITY_PRICE_UPDATED", 1, 10)
press()
check("after the close a press calls nothing", #calls == 9)
fire("AUCTION_HOUSE_SHOW")
advance(2)
press()
check("a reopened house has no pending buy and no old candidate", #calls == 9)

-- 13. A failed purchase and a price that is unavailable end the pending buy.
scan(server, { [5] = "10,1,10", [1] = "10,10,5;60:3" })
advance(2)
press()
fire("COMMODITY_PURCHASE_FAILED")
press()
check("after a failure the next press starts the next candidate", last() == "start 1 8")
fire("COMMODITY_PRICE_UNAVAILABLE")
press()
check("after an unavailable price nothing is pending and no candidate is left", #calls == 11)

local n0
-- 13a. Gear (a single listing): a search, then one buyout a press for each listing under the NPC price.
--  9: 500 NPC; the scan has 2x100 and 1x450: gain 850, a candidate.
scan(server, { [9] = "3,100,2;450:1" })
advance(2)
n0 = #calls
press()
check("gear: press 1 searches the item, sorted, own auctions apart", last() == "search 9 true")
press()
check("gear: a press while the search is awaited does nothing", #calls == n0 + 1)
found = {
  { auctionID = 11, buyoutAmount = 100, quantity = 1 },
  { auctionID = 12, buyoutAmount = 100, quantity = 1, containsOwnerItem = true },
  { auctionID = 13, buyoutAmount = 480, quantity = 1 },
  { auctionID = 14, buyoutAmount = 600, quantity = 1 },
  { auctionID = 15, bidAmount = 10, quantity = 1 },
}
fire("ITEM_SEARCH_RESULTS_UPDATED", key(4))
press()
check("gear: another item's results are not taken", #calls == n0 + 1)
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))
check("gear: the listings under the NPC price are logged (gain 420)", said("9: 2 listings under 500, gain 420"))
press()
check("gear: the cheapest listing is bought out", last() == "bid 11 100")
press()
check("gear: a press while the buyout is awaited does nothing", #calls == n0 + 2)
fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 11)
check("gear: the buyout is logged", said("bought auction 11"))
press()
check("gear: the next listing; own, over the NPC price and bid-only ones are left", last() == "bid 13 480")
fire("AUCTION_HOUSE_SHOW_ERROR", 1)
lines = {}
press()
check("gear: after the last listing nothing is pending", #calls == n0 + 3 and said("no candidate"))
-- The search's own gain under the gate: nothing is bought.
scan(server, { [9] = "1,100,1" })
advance(2)
press()
found = { { auctionID = 21, buyoutAmount = 450, quantity = 1 } }
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))
press()
check("gear: a search whose gain is under the gate buys nothing", last() == "search 9 true"
  and said("gain 50 under the gate"))

-- The purse: a listing it no longer pays is skipped.
scan(server, { [9] = "2,100,2" })
advance(2)
press()
found = { { auctionID = 31, buyoutAmount = 100, quantity = 1 }, { auctionID = 32, buyoutAmount = 150, quantity = 1 } }
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))
money = 3120   -- 120 over the 3000 kept
press()
check("gear: a listing the purse pays is bought out", last() == "bid 31 100")
fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 31)
press()
check("gear: a listing over the purse is skipped", last() == "bid 31 100" and said("skip auction 32"))
money = 100000

-- Another variant's results and another auction's completion are not taken.
scan(server, { [9] = "2,100,2" })
advance(2)
n0 = #calls
press()
found = { { auctionID = 41, buyoutAmount = 100, quantity = 1 }, { auctionID = 42, buyoutAmount = 100, quantity = 1 } }
fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 9, itemLevel = 5, itemSuffix = 0, battlePetSpeciesID = 0 })
press()
check("gear: another variant's results are not taken", #calls == n0 + 1)
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))
press()
check("gear: the item key's results are taken", last() == "bid 41 100")
fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 999)
press()
check("gear: another auction's completion does not end the wait", #calls == n0 + 2)
fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 41)
press()
check("gear: this auction's completion does", last() == "bid 42 100")
fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 42)

-- An empty search, even with a gate of 0, ends the item.
if HelloTradeDB then HelloTradeDB.settings.gate = 0 end
scan(server, { [9] = "1,100,1" })
advance(2)
press()
found = {}
lines = {}
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))
local ok = pcall(press)
check("gear: an empty search ends the item, with its reason", ok and last() == "search 9 true" and said("no candidate")
  and said("9: no listing under 500") and not said("gain 0 under the gate"))
if HelloTradeDB then HelloTradeDB.settings.gate = 200 end

-- A price that comes after the 10 s limit is not confirmed.
scan(server, { [5] = "10,1,10" })
advance(2)
press()
advance(11)
fire("COMMODITY_PRICE_UPDATED", 1, 10)
lines = {}
press()
check("a price after 10 s: the start is cancelled, not confirmed", last() == "cancel" and said("no answer"))

-- A quote that expired is not confirmed.
scan(server, { [5] = "10,1,10" })
advance(2)
press()
fire("COMMODITY_PRICE_UPDATED", 1, 10)
quoteLeft = 0
press()
check("an expired quote is cancelled", last() == "cancel" and said("the quote expired"))
quoteLeft = 30

-- Candidates expire with their scan.
scan(server, { [5] = "10,1,10" })
advance(2)
advance(300)
n0 = #calls
press()
check("candidates of a scan over 300 s old are dropped", #calls == n0 and said("candidates dropped"))

-- 13b. A gear search result after the 10 s limit sets up no buyout.
scan(server, { [9] = "2,100,2" })
advance(2)
press()
check("gear: the search starts", last() == "search 9 true")
advance(11)
found = { { auctionID = 51, buyoutAmount = 100 } }
lines = {}
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))
n0 = #calls
press()
check("gear: a search result after 10 s is not taken; the press clears the search", #calls == n0 and said("no answer"))

-- 13c. A commodity: a success before the confirm is no buy; a lower second price does not undo one past the gate.
scan(server, { [1] = "10,10,5;60:3" })
advance(2)
press()
check("start 1 for the price checks", last() == "start 1 8")
lines = {}
fire("COMMODITY_PURCHASE_SUCCEEDED")
press()
check("a success before the confirm is not a buy, and the start still waits", not said("bought") and said("waiting"))
fire("COMMODITY_PRICE_UPDATED", 80, 640)   -- gain 160 < 200
fire("COMMODITY_PRICE_UPDATED", 30, 240)   -- a second, lower price
press()
check("a second, lower price does not undo a price past the gate: cancel", last() == "cancel")

-- 13d. The ban list is read again at each step.
local function ban(id, v) if HelloTradeDB then HelloTradeDB.settings.ban[id] = v end end
scan(server, { [1] = "10,10,5;60:3", [5] = "10,1,10" })
advance(2)
ban(5, true)   -- banned after the scan: 5 is the best candidate
lines = {}
press()
check("a candidate banned after the scan is not started", last() == "start 1 8" and said("5 is banned"))
fire("COMMODITY_PRICE_UPDATED", 30, 230)
ban(1, true)
press()
check("a priced buy banned before the confirm is cancelled", last() == "cancel")
ban(1, nil); ban(5, nil)
scan(server, { [9] = "2,100,2" })
advance(2)
press()
found = { { auctionID = 61, buyoutAmount = 100 } }
fire("ITEM_SEARCH_RESULTS_UPDATED", key(9))
ban(9, true)
n0 = #calls
lines = {}
press()
check("a gear listing banned before the buyout is not bought, and the item ends", #calls == n0 and said("9 is banned"))
ban(9, nil)
lines = {}
press()
check("after the ban nothing is pending", said("no candidate"))

local banned = false
for _, c in ipairs(calls) do if c:find("5530") then banned = true end end
check("5530 is never started, searched or bought, the whole run", not banned and #calls > 20)
check("the ban list starts with 5530, in the saved settings", HelloTradeDB ~= nil and type(HelloTradeDB.settings.ban) == "table" and HelloTradeDB.settings.ban[5530] == true)

-- 14. No write to HelloForeverDB, the whole run.
local same = #scans == 20
for _, s in ipairs(scans) do same = same and dump(s.db) == s.before end
check("HelloForeverDB unchanged, every scan", same)

-- 15. The log is kept and capped.
check("the log is kept", HelloTradeDB ~= nil and #HelloTradeDB.log > 10)
for _ = 1, 600 do press() end
check("the log keeps 500 lines at most", HelloTradeDB ~= nil and #HelloTradeDB.log == 500)

-- 16. F7 taken by another action: kept.
bindings.F7 = "TOGGLEBACKPACK"
fire("PLAYER_LOGIN")
check("F7 taken: left as it is", bindings.F7 == "TOGGLEBACKPACK" and saved == 1)

-- 17. An item whose key the client has not cached is skipped.
uncached[9] = true
scan(server, { [9] = "1,1,1" })
lines = {}
advance(2)
local n1 = #calls
press()
check("an uncached item key: the item is skipped", #calls == n1 and said("0 candidates"))

out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
