-- HelloTrade v1 (docs/specs/414.md, section 12): the command parser, section 8's lifecycle table cell
-- by cell, each verb in each state, the buy's checks, the mail and sell tickers, the channel monitor.
-- The client is a test double held to the client's own documentation (tests/fixtures/).
-- Run: lua5.1 tests/hellotrade_test.lua
local results, failed = 0, 0
local function out(s) io.write(s, "\n") end
date = os.date
local function check(name, cond)
  results = results + 1
  if not cond then failed = failed + 1 end
  out((cond and "PASS " or "FAIL ") .. name)
end

local now = 100.0
local frames, timers = {}, {}
local eventPayload   -- the documented payload of an event; set once the fixture is loaded
CreateFrame = function()
  local f = { scripts = {}, events = {} }
  function f:SetScript(k, fn) self.scripts[k] = fn end
  function f:RegisterEvent(e)   -- the client registers only an event it has
    if not eventPayload(e) then error("fixture: the client documents no event " .. tostring(e) .. " to register", 0) end
    self.events[e] = true
  end
  function f:UnregisterEvent(e) self.events[e] = nil end
  -- the widget calls the trade strip makes (Strip.lua): the area and its squares
  f.textures, f.shown = {}, true
  function f:SetFrameStrata() end
  function f:SetFrameLevel() end
  function f:SetSize() end
  function f:ClearAllPoints() end
  function f:SetPoint() end
  function f:Show() self.shown = true end
  function f:Hide() self.shown = false end
  function f:CreateTexture()
    local t = {}
    function t:SetSize() end
    function t:ClearAllPoints() end
    function t:SetPoint() end
    function t:Hide() t.hidden = true end
    function t:Show() t.hidden = false end
    function t.SetColorTexture(_, r, g, b) t.rgb = { r, g, b }; f.writes = (f.writes or 0) + 1 end
    f.textures[#f.textures + 1] = t
    return t
  end
  frames[#frames + 1] = f
  return f
end
local uiScale = 1
UIParent = { GetEffectiveScale = function() return uiScale end }

-- The fixture: the auction-house part generated from the in-game dump, the rest hand-entered.
local API = dofile("tests/fixtures/auction_api_16001.lua")
local MORE = dofile("tests/fixtures/client_api_16001.lua")
local overlap = false
for _, part in ipairs({ "functions", "events", "tables" }) do
  for k, v in pairs(MORE[part]) do
    overlap = overlap or API[part][k] ~= nil
    API[part][k] = v
  end
end
check("the two fixture files name no call, event or structure twice", not overlap)
local LUA = {   -- the Lua type of each documented type HelloTrade meets
  number = "number", BigUInteger = "number", luaIndex = "number", fileID = "number", bool = "boolean",
  cstring = "string", string = "string", table = "table", WOWGUID = "string", ItemQuality = "number",
  AuctionHouseTimeLeftBand = "number", AuctionHouseError = "number", AuctionHouseSortOrder = "number",
  ItemInfo = { number = true, string = true }, BagIndex = "number", UnitToken = "string", BankType = "number",
  TimerCallback = "function", TickerCallback = { ["function"] = true, table = true },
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
eventPayload = function(e) return API.events[e] end
local documented = {}
for _, n in ipairs(API.names) do documented["C_AuctionHouse." .. n] = true end
for name in pairs(API.functions) do
  if not name:find("^C_AuctionHouse%.") then documented[name] = true end
end

-- The hardware event: only the slash command (the test's slash()) sets it. A restricted call
-- outside it, or a confirm outside the price event, is refused and recorded.
local hw, inEvent, restrictedCalls, maxRestricted = false, nil, 0, 0
local violations, errors = {}, {}
local function pack(...) return { n = select("#", ...), ... } end
local function checked(name, impl)
  local doc = API.functions[name]
  if not (doc and documented[name]) then error("fixture: the client documents no " .. name, 0) end
  return function(...)
    local n = select("#", ...)
    if n > #doc.args then error(("fixture: %s: %d arguments, the client takes %d"):format(name, n, #doc.args), 0) end
    local a = { ... }
    for i, s in ipairs(doc.args) do conform(name, s, a[i]) end
    if doc.restricted then
      if not hw then
        violations[#violations + 1] = name .. " outside a hardware event"
        error("fixture: " .. name .. " is restricted: only in a hardware event", 0)
      end
      restrictedCalls = restrictedCalls + 1
    end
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

-- Timers and tickers run when the test moves the clock.
C_Timer = api("C_Timer", {
  After = function(sec, fn) timers[#timers + 1] = { at = now + sec, fn = fn } end,
  NewTicker = function(sec, fn)
    local t = { at = now + sec, every = sec }
    function t.Cancel() t.cancelled = true end
    t.fn = function() fn(t) end
    timers[#timers + 1] = t
    return t
  end,
})
local function run(fn, ...)   -- an addon error fails the run, not the test script
  local ok, err = pcall(fn, ...)
  if not ok then errors[#errors + 1] = tostring(err); out("ERROR " .. tostring(err)) end
end
local function advance(sec)
  local stop, due = now + sec, now + sec + 1e-6   -- due: a timer at the stop time runs
  while true do
    local nextI
    for i, t in ipairs(timers) do
      if not t.cancelled and t.at <= due and (not nextI or t.at < timers[nextI].at) then nextI = i end
    end
    if not nextI then break end
    local t = timers[nextI]
    if t.at > now then now = math.min(t.at, stop) end
    if t.every then t.at = t.at + t.every else table.remove(timers, nextI) end
    run(t.fn)
  end
  now = stop
end

-- The double's state; each case sets what it needs (reset()).
local money, free, pending, inbox, bags, calls
local refuses = {}   -- item id -> true: the vendor will not buy it (no money); "gone": the slot empties, no money;
                     -- "stays": money comes but the item stays
local function rec(s) calls[#calls + 1] = s end
local function key(id, level, suffix)
  return { itemID = id, itemLevel = level or 0, itemSuffix = suffix or 0, battlePetSpeciesID = 0 }
end
local found = {}   -- the search results: { auctionID, buyoutAmount }
GetTime = checked("GetTime", function() return now end)
GetMoney = checked("GetMoney", function() return money end)
local framerate = function() return 60 end   -- the frame rate the client reports; a case may replace it
GetFramerate = checked("GetFramerate", function() return framerate() end)
ERR_VENDOR_DOESNT_BUY = "The merchant doesn't want that item."   -- the client's global string
C_Item = api("C_Item", {
  GetItemInfo = function(id)   -- sell price 7 copper an item
    return "Item" .. id, "|Hitem:" .. id .. "|h", 1, 1, 1, "Trade Goods", "Trade Goods", 200, "", 134400,
      7, 7, 0, 0, 0, nil, false, ""
  end,
})
C_AuctionHouse = api("C_AuctionHouse", {
  -- 9 is gear (a single listing); 3 is not cached yet
  GetItemKeyInfo = function(k)
    if k.itemID == 3 then return nil end
    return { itemID = k.itemID, battlePetSpeciesID = 0, itemName = "Item" .. k.itemID, quality = 1,
      iconFileID = 134400, isPet = false, isCommodity = k.itemID ~= 9, isEquipment = k.itemID == 9 }
  end,
  MakeItemKey = function(id, level, suffix) return key(id, level, suffix) end,
  StartCommoditiesPurchase = function(id, qty) rec("start " .. id .. " " .. qty) end,
  ConfirmCommoditiesPurchase = function(id, qty)
    if inEvent ~= "COMMODITY_PRICE_UPDATED" then violations[#violations + 1] = "a confirm outside the price event" end
    rec("confirm " .. id .. " " .. qty)
  end,
  CancelCommoditiesPurchase = function() rec("cancel") end,
  SendSearchQuery = function(k, sorts, separate)
    for i, s in ipairs(sorts) do conform("SendSearchQuery sorts[" .. i .. "]", { "sort", "AuctionHouseSortType", false }, s) end
    rec("search " .. k.itemID .. " " .. k.itemLevel .. " " .. k.itemSuffix .. " " .. tostring(separate))
  end,
  GetNumItemSearchResults = function() return #found end,
  GetItemSearchResultInfo = function(k, i)
    local r = found[i]
    return r and { itemKey = k, owners = {}, totalNumberOfOwners = 1, timeLeft = 2, auctionID = r[1], quantity = 1,
      containsOwnerItem = false, containsAccountItem = false, containsSocketedItem = false, buyoutAmount = r[2] }
  end,
  PlaceBid = function(auction, amount) rec("bid " .. auction .. " " .. amount) end,
})
local function item(id, count, noValue)   -- a bag slot as the client describes it
  return { iconFileID = 1, stackCount = count or 1, isLocked = false, quality = 1, isReadable = false,
    hasLoot = false, hyperlink = "|Hitem:" .. id .. "|h", isFiltered = false, hasNoValue = noValue or false,
    itemID = id, isBound = false, itemName = "Item" .. id }
end
C_Container = api("C_Container", {
  CalculateTotalNumberOfFreeBagSlots = function() return free end,
  GetContainerNumSlots = function(bag) return bags[bag] and 4 or 0 end,
  GetContainerItemInfo = function(bag, slot)   -- nothing for an empty slot
    local i = bags[bag] and bags[bag][slot]
    if i then return i end
  end,
  UseContainerItem = function(bag, slot)   -- sells at 7 copper an item
    rec("use " .. bag .. " " .. slot)
    local i = bags[bag][slot]
    if refuses[i.itemID] == "gone" then bags[bag][slot] = nil   -- the slot empties, no money comes
    elseif refuses[i.itemID] == "stays" then money = money + 1   -- money from elsewhere, the item stays
    elseif refuses[i.itemID] == "late" then   -- the slot empties now, the money 0.3 s later
      bags[bag][slot] = nil
      timers[#timers + 1] = { at = now + 0.3, fn = function() money = money + 7 * i.stackCount end }
    elseif not refuses[i.itemID] then money = money + 7 * i.stackCount; bags[bag][slot] = nil end
  end,
})
C_Mail = api("C_Mail", { IsCommandPending = function() return pending end })
-- inbox[i] = { money, cod, items, count, id, player }
GetInboxNumItems = checked("GetInboxNumItems", function() return #inbox, #inbox end)
GetInboxHeaderInfo = checked("GetInboxHeaderInfo", function(i)
  local m = inbox[i]
  return nil, 1, m.player and "Someone" or "Auction House", "subject", m.money or 0, m.cod or 0, 30, m.items,
    false, false, false, m.player or false, false, m.count, m.id and ("|Hitem:" .. m.id .. ":0|h") or nil
end)
AutoLootMailItem = checked("AutoLootMailItem", function(i)
  rec("loot " .. i)
  local m = table.remove(inbox, i)
  if not m.player then money = money + (m.money or 0) end   -- a player's gold waits for its dialog
  if m.id then   -- its item lands in bag 4
    bags[4] = bags[4] or {}
    bags[4][#bags[4] + 1] = item(m.id, m.count)
  end
end)
GetInboxInvoiceInfo = checked("GetInboxInvoiceInfo", function(i)   -- an invoice: the auction house's mail
  if inbox[i].invoice then return "seller", "Item", "Someone", 0, 0, 0, 0, 0, 0, 0, 1, false end
end)
GetPhysicalScreenSize = checked("GetPhysicalScreenSize", function() return 1920, 1080 end)

-- HelloForever's saved data: HelloTrade never writes it.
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
HelloForeverDB = guard({ auction = guard({ v = 1, at = 1795900000, done = true, items = guard({ [1] = "5,10,5" }) }) })
local hfBefore = dump(HelloForeverDB)

local f
local function fire(event, ...)   -- the client delivers a documented event to a frame that registered it
  local payload = eventPayload(event)
  if not payload then error("fixture: the client documents no event " .. event, 0) end
  local n = select("#", ...)
  if n > #payload then error(("fixture: %s: %d values, the client sends %d"):format(event, n, #payload), 0) end
  local a = { ... }
  for i, s in ipairs(payload) do conform(event, s, a[i]) end
  if f then
    inEvent = event
    for _, fr in ipairs(frames) do   -- every frame that registered it, in the order they did
      if fr.events[event] then run(fr.scripts.OnEvent, fr, event, ...) end
    end
    inEvent = nil
  end
end
local function copy(v)   -- the client writes HelloTradeDB out and reads it back on a reload
  if type(v) ~= "table" then return v end
  local t = {}
  for k, x in pairs(v) do t[k] = copy(x) end
  return t
end
local function load()   -- the client loads the addon: on a /reload, all but HelloTradeDB is new
  frames, timers, SlashCmdList, HelloTrade, HelloTradeDB = {}, {}, {}, nil, copy(HelloTradeDB)
  local chunk, err = loadfile("./HelloTrade/HelloTrade.lua")
  if not chunk then error(err) end
  run(chunk, "HelloTrade", {})
  chunk, err = loadfile("./HelloTrade/Strip.lua")
  if not chunk then error(err) end
  run(chunk, "HelloTrade", {})
  f = frames[1]
  fire("ADDON_LOADED", "HelloTrade", true)
end
local function slash(line)   -- a typed slash command: the hardware event
  hw, restrictedCalls = true, 0
  run(SlashCmdList.HELLOTRADE, line)
  hw = false
  if restrictedCalls > maxRestricted then maxRestricted = restrictedCalls end
end
local seqN = 0
local function ht(rest)   -- `/ht <next seq> <rest>`; returns the seq
  seqN = seqN + 1
  slash(seqN .. " " .. rest)
  return seqN
end
local function msg(kind, seq)   -- the last message of a kind (and seq)
  local q = HelloTrade.messages
  for i = #q, 1, -1 do
    if q[i].kind == kind and (seq == nil or q[i].seq == seq) then return q[i] end
  end
end
local function res(seq)   -- the last result reported for a seq
  local m = msg("result", seq)
  return m and m.result
end
local function S() return HelloTrade.refresh() end
local function count(pat)
  local n = 0
  for _, c in ipairs(calls) do if c:find(pat) then n = n + 1 end end
  return n
end
local function reset()   -- a fresh install: mode on, nothing open
  money, free, pending, inbox, bags, calls, found, refuses = 100000, 12, false, {}, {}, {}, {}, {}
  HelloTradeDB = nil
  load()
  ht("mode on")
end

-- 0. The test double refuses what the client does not do.
reset()
local function refused(fn, ...) local ok, err = pcall(fn, ...); return not ok and tostring(err):find("^fixture:") ~= nil end
check("the double refuses an item id where the client takes an item key", refused(C_AuctionHouse.GetItemKeyInfo, 9))
check("the double refuses a buyout with no amount", refused(function() hw = true; C_AuctionHouse.PlaceBid(11) end))
hw = false
check("the double refuses a price that is not a number", refused(fire, "COMMODITY_PRICE_UPDATED", "1", 10))
check("the double refuses an event the client does not document", refused(fire, "AUCTION_HOUSE_BUYOUT_DONE"))
check("the double refuses a call the client does not document",
  refused(checked, "C_AuctionHouse.GetItemCommodityStatusByID", function() end))
check("the double refuses a call it does not hold", refused(function() C_Mail.IsCommandPending = nil end))
check("the double refuses a return the client does not give",
  refused(checked("GetMoney", function() return 30, 1 end)))
check("the double refuses a missing return", refused(checked("C_Mail.IsCommandPending", function() end)))
check("the double refuses a bag slot with a field the client does not send",
  refused(conform, "slot", { "s", "ContainerItemInfo", false }, (function() local i = item(1); i.price = 1; return i end)()))
check("the double refuses a mail header with a missing value",
  refused(checked("GetInboxHeaderInfo", function() return nil, 1, "x", "s" end), 1))
check("the double refuses to register an event the client does not document",
  refused(function() CreateFrame("Frame"):RegisterEvent("AUCTION_HOUSE_BUYOUT_DONE") end))
check("the double refuses a restricted call outside a hardware event",
  refused(C_AuctionHouse.StartCommoditiesPurchase, 1, 1) and #violations == 1)
violations = {}
do
  local got, real = false, f.scripts.OnEvent
  f.scripts.OnEvent, f.events.MAIL_SHOW = function() got = true end, nil
  fire("MAIL_SHOW")
  f.scripts.OnEvent, f.events.MAIL_SHOW = real, true
  check("the double delivers no event to a frame that did not register it", not got)
end

-- 1. Loading.
do
  local need = { "ADDON_LOADED", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "MAIL_SHOW", "MAIL_CLOSED",
    "MERCHANT_SHOW", "MERCHANT_CLOSED", "COMMODITY_PRICE_UPDATED", "COMMODITY_PRICE_UNAVAILABLE",
    "COMMODITY_PURCHASE_SUCCEEDED", "COMMODITY_PURCHASE_FAILED", "AUCTION_HOUSE_PURCHASE_COMPLETED",
    "AUCTION_HOUSE_SHOW_ERROR", "ITEM_SEARCH_RESULTS_UPDATED", "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT",
    "AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED", "AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED",
    "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", "AUCTION_HOUSE_THROTTLED_SYSTEM_READY",
    "SECURE_TRANSFER_CONFIRM_TAKE_MAIL_MONEY", "SECURE_TRANSFER_CANCEL", "PLAYER_MONEY", "UI_ERROR_MESSAGE" }
  local all = true
  for _, e in ipairs(need) do all = all and f.events[e] == true end
  check("HelloTrade registers each event it handles", all)
  HelloTradeDB = nil
  load()
  check("mode is off by default, saved in HelloTradeDB.settings.mode",
    HelloTrade.state.mode == false and HelloTradeDB.settings.mode == nil and SlashCmdList.HELLOTRADE ~= nil)
  check("the header starts with no result and draws nothing", S().seq == 0 and S().result == nil and S().tail == false)
end

-- 2. The parser.
reset()
slash("0 ping"); check("seq 0 is bad (answered as seq 0)", res(0) == "bad" and S().seq == 0)
slash("65536 ping"); check("seq 65536 is bad", S().seq == 0 and S().result == "bad")
slash("x ping"); check("a seq that is not a number is bad", S().seq == 0 and S().result == "bad")
slash(""); check("an empty line is bad", S().result == "bad")
check("an unknown verb is bad, with its seq", res(ht("fly")) == "bad")
fire("AUCTION_HOUSE_SHOW")
do
  local bad = { "buy 1 2", "buy 1 2 3 4", "buy 1 0 5", "buy 1 -2 5", "buy 1 1.5 5", "buy 0 1 5", "buy 1 2 x",
    "mode maybe", "mode", "cancel now", "ping x", "mail x", "sell", "sell a", "sell 1 2", "bid 1", "bid 1 x",
    "search 1 2", "search 0 1 1" }
  local all = true
  for _, line in ipairs(bad) do
    local s = ht(line)
    if res(s) ~= "bad" then all = false; out("  not bad: " .. line .. " -> " .. tostring(res(s))) end
  end
  check("bad arguments of each verb answer bad and call nothing", all and #calls == 0)
end
check("buy of an item that is not a commodity is bad", res(ht("buy 9 1 5")) == "bad" and #calls == 0)
check("buy of an item the client has not cached is bad", res(ht("buy 3 1 5")) == "bad" and #calls == 0)
do
  local s = ht("buy 1 5 10")
  check("buy starts the purchase once, in the slash command", res(s) == "pending" and calls[1] == "start 1 5")
  slash(s .. " buy 1 5 10")
  check("a repeated seq while pending is answered pending and not run again",
    res(s) == "pending" and count("^start") == 1 and S().seq == s)
  fire("COMMODITY_PRICE_UPDATED", 10, 50)
  fire("COMMODITY_PURCHASE_SUCCEEDED")
  slash(s .. " buy 1 5 10")
  check("a repeated seq after its result is answered with the recorded result", res(s) == "ok" and count("^start") == 1)
  check("and with what the buy paid: its units and total", msg("result", s).units == 5 and msg("result", s).total == 50)
  slash(s .. " ping")
  check("a repeated seq is answered whatever verb comes with it", res(s) == "ok" and count("^start") == 1)
end
do   -- the window of the last 1 024 seqs
  ht("mode off")
  local first = ht("ping")
  check("ping answers off while mode is off", res(first) == "off")
  ht("mode on")
  for _ = 1, 1022 do ht("ping") end
  slash(first .. " ping")
  check("a seq 1 024 seqs back is still answered with its recorded result", res(first) == "off")
  ht("ping")
  slash(first .. " ping")
  check("a seq 1 025 seqs back runs again", res(first) == "ok")
  check("the window holds 1 024 seqs", #HelloTradeDB.seen.list == 1024)
end
do   -- across a /reload
  reset()
  fire("AUCTION_HOUSE_SHOW")
  local done = ht("ping")
  local s = ht("buy 1 5 10")
  load()
  check("after a reload the header keeps the last seq and result", S().seq == s and S().result == "pending")
  check("after a reload mode is kept", S().mode == true)
  calls = {}
  fire("AUCTION_HOUSE_SHOW")
  slash(s .. " buy 1 5 10")
  slash(done .. " ping")
  check("a seq repeated across a reload is answered with its recorded result, not run again",
    res(s) == "pending" and res(done) == "ok" and #calls == 0)
end

-- 3. Trader mode and the header-only tail (section 4).
reset()
ht("mode off")
do
  local p, b, m, l, c = ht("ping"), ht("buy 1 1 1"), ht("mail"), ht("sell 7"), ht("cancel")
  check("mode off: ping, buy, mail and sell answer off; cancel is accepted (none)",
    res(p) == "off" and res(b) == "off" and res(m) == "off" and res(l) == "off" and res(c) == "none" and #calls == 0)
  local on = ht("mode on")
  check("mode on answers ok and is saved", res(on) == "ok" and S().mode and HelloTradeDB.settings.mode == true)
  check("the answers given while nothing was drawn are still in the messages", msg("result", p).result == "off")
end
do
  local off = ht("mode off")
  check("mode off answers ok; the header is drawn alone", res(off) == "ok" and S().mode == false and S().tail == true)
  advance(1.9)
  check("the header stays 1.9 s after the last result", S().tail == true)
  advance(0.2)
  check("then nothing is drawn (2 s after the last result)", S().tail == false)
  local before = S().seq
  HelloTrade_Mode()
  check("the binding turns mode on (answered as seq 0 in the header)",
    S().mode == true and res(0) == "ok" and S().seq == 0 and before ~= nil)
  HelloTrade_Mode()
  check("the binding turns mode off", S().mode == false)
end
do   -- a command that still runs keeps the header drawn
  reset()
  fire("AUCTION_HOUSE_SHOW")
  local s = ht("buy 1 2 10")
  fire("COMMODITY_PRICE_UPDATED", 10, 20)
  ht("mode off")
  advance(5)
  check("after mode off the header stays while a command runs", S().tail == true and S().inflight == "confirm")
  fire("COMMODITY_PURCHASE_SUCCEEDED")
  check("its result follows after mode off", res(s) == "ok")
  advance(2.1)
  check("the header goes 2 s after that result", S().tail == false)
end

-- 4. buy in each state (closed, busy, wedged, idle) and its checks.
reset()
check("buy with the house closed answers closed", res(ht("buy 1 1 10")) == "closed" and #calls == 0)
fire("AUCTION_HOUSE_SHOW")
do
  local s = ht("buy 1 5 10")
  check("buy: a request in flight (start)", S().inflight == "start" and S().age == 0)
  advance(1)
  check("the request's age is in the header", S().age >= 1)
  check("a second buy while one runs answers busy", res(ht("buy 2 1 10")) == "busy" and count("^start") == 1)
  check("search and bid answer unsupported (plan task L1)",
    res(ht("search 9 5 0")) == "unsupported" and res(ht("bid 4 10")) == "unsupported")
  fire("COMMODITY_PRICE_UPDATED", 10, 50)
  check("a quote with unit = max, total = unit x qty and total <= money is confirmed in the price event",
    calls[2] == "confirm 1 5" and S().inflight == "confirm" and res(s) == "pending")
  fire("COMMODITY_PURCHASE_SUCCEEDED")
  local _, m = res(s), msg("result", s)
  check("its ok carries the units and the total paid", res(s) == "ok" and m.units == 5 and m.total == 50)
  check("the quote is a message with the item", msg("quote", s).item == 1 and msg("quote", s).unit == 10)
end
local function quote(unit, total, qty, max)
  calls = {}
  local s = ht("buy 1 " .. qty .. " " .. max)
  fire("COMMODITY_PRICE_UPDATED", unit, total)
  return s
end
do
  local s = quote(11, 55, 5, 10)
  check("unit above max: cancel, over, no confirm", res(s) == "over" and calls[2] == "cancel" and count("^confirm") == 0)
  local m = msg("result", s)
  check("an over result carries no units or total: 0 and 0 on the strip", m.units == nil and m.total == nil
    and HelloTrade.strip.message(m):sub(-2) == "\0\0")
  s = quote(10, 40, 5, 10)
  check("total not unit x qty: cancel, over, no confirm", res(s) == "over" and calls[2] == "cancel" and count("^confirm") == 0)
  money = 49
  s = quote(10, 50, 5, 10)
  check("total above money: cancel, money, no confirm", res(s) == "money" and calls[2] == "cancel" and count("^confirm") == 0)
  money = 50
  s = quote(10, 50, 5, 10)
  check("total equal to money is confirmed", calls[2] == "confirm 1 5")
  fire("COMMODITY_PURCHASE_FAILED")
  check("COMMODITY_PURCHASE_FAILED answers failed", res(s) == "failed")
  money = 100000
  calls = {}
  s = ht("buy 1 1 10")
  fire("COMMODITY_PRICE_UNAVAILABLE")
  check("COMMODITY_PRICE_UNAVAILABLE answers failed", res(s) == "failed" and S().inflight == nil)
end
do   -- wedged
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
  advance(20.1)
  calls = {}
  check("buy while the channel is wedged answers wedged and sends nothing",
    res(ht("buy 1 1 10")) == "wedged" and #calls == 0)
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED")
end

-- 5. Section 8's lifecycle table, cell by cell.
local function buying(qty)   -- a fresh install with a buy in quote wait
  reset()
  fire("AUCTION_HOUSE_SHOW")
  return ht("buy 1 " .. (qty or 2) .. " 10")
end
-- Quote wait
do
  local s = buying()
  local c = ht("cancel")
  check("quote wait, cancel: both answered cancelled, CancelCommoditiesPurchase now",
    res(s) == "cancelled" and res(c) == "cancelled" and calls[2] == "cancel" and S().seq == c)
  check("quote wait, cancel: the start is still in flight; a new buy is busy",
    S().inflight == "start" and res(ht("buy 1 1 10")) == "busy")
  fire("COMMODITY_PRICE_UPDATED", 10, 20)
  check("quote wait, cancel: the late quote gets a cancel, never a confirm",
    count("^cancel") == 2 and count("^confirm") == 0 and res(s) == "cancelled")
  fire("COMMODITY_PRICE_UPDATED", 10, 20)
  check("only that quote: a later quote (another addon's) is not cancelled", count("^cancel") == 2)
end
do
  local s = buying()
  local o = ht("mode off")
  check("quote wait, mode off: cancelled, CancelCommoditiesPurchase now, mode off",
    res(s) == "cancelled" and res(o) == "ok" and calls[2] == "cancel" and S().mode == false)
  fire("COMMODITY_PRICE_UPDATED", 10, 20)
  check("quote wait, mode off: the late quote gets a cancel, never a confirm",
    count("^cancel") == 2 and count("^confirm") == 0)
end
do
  local s = buying()
  advance(9.9)
  check("quote wait: no result before 10 s", res(s) == "pending")
  advance(0.1)
  check("quote wait, 10 s: noanswer; nothing in flight", res(s) == "noanswer" and S().inflight == nil)
  fire("COMMODITY_PRICE_UPDATED", 10, 20)
  check("quote wait, 10 s: the late quote gets a cancel, never a confirm",
    count("^cancel") == 1 and count("^confirm") == 0)
end
do
  local s = buying()
  load()
  fire("AUCTION_HOUSE_SHOW")
  calls = {}
  fire("COMMODITY_PRICE_UPDATED", 10, 20)
  slash(s .. " buy 1 2 10")
  check("quote wait, reload: no result, the quote is never confirmed, the seq is not run again",
    count("^confirm") == 0 and count("^start") == 0 and res(s) == "pending")
  check("quote wait, reload: the quote is reported raw", msg("event").event == "COMMODITY_PRICE_UPDATED")
end
-- Money may move
local function confirming()
  local s = buying()
  fire("COMMODITY_PRICE_UPDATED", 10, 20)
  return s
end
do
  local s = confirming()
  local c = ht("cancel")
  check("money may move, cancel: late; no cancel call", res(c) == "late" and count("^cancel") == 0 and res(s) == "pending")
  fire("COMMODITY_PURCHASE_SUCCEEDED")
  check("money may move, cancel: the command's own result follows", res(s) == "ok")
end
do
  local s = confirming()
  ht("mode off")
  check("money may move, mode off: mode is off, the command runs", S().mode == false and res(s) == "pending")
  fire("COMMODITY_PURCHASE_FAILED")
  check("money may move, mode off: the command's own result follows", res(s) == "failed")
end
do
  local s = confirming()
  advance(10)
  check("money may move, 10 s: noanswer", res(s) == "noanswer" and S().inflight == nil)
  fire("COMMODITY_PURCHASE_SUCCEEDED")
  check("money may move, 10 s: a later success is reported raw and changes nothing",
    res(s) == "noanswer" and msg("event").event == "COMMODITY_PURCHASE_SUCCEEDED")
end
do
  local s = confirming()
  load()
  fire("AUCTION_HOUSE_SHOW")
  calls = {}
  slash(s .. " buy 1 2 10")
  check("money may move, reload: the seq is never sent again", #calls == 0 and res(s) == "pending")
end
-- Search sent (the gated code, with HelloTrade.GEAR turned on for the test)
local function searching()
  reset()
  HelloTrade.GEAR = true
  fire("AUCTION_HOUSE_SHOW")
  return ht("search 9 5 0")
end
do
  local s = searching()
  check("search: SendSearchQuery for the item key, by price", calls[1] == "search 9 5 0 false" and S().inflight == "search")
  local c = ht("cancel")
  check("search sent, cancel: cancelled", res(s) == "cancelled" and res(c) == "cancelled")
  check("search sent, cancel: still in flight; another search is busy", res(ht("search 9 5 0")) == "busy")
  fire("ITEM_SEARCH_RESULTS_UPDATED", key(9, 5, 0), nil)
  check("search sent, cancel: listings that still come are reported raw",
    res(s) == "cancelled" and msg("event").event == "ITEM_SEARCH_RESULTS_UPDATED" and S().inflight == nil)
end
do
  local s = searching()
  ht("mode off")
  check("search sent, mode off: cancelled, mode off", res(s) == "cancelled" and S().mode == false)
end
do
  local s = searching()
  advance(10)
  check("search sent, 10 s: noanswer", res(s) == "noanswer")
end
do
  local s = searching()
  load()
  check("search sent, reload: no result; the gate is closed again", res(s) == nil and HelloTrade.GEAR == false)
end
-- mail or sell ticker
local function mailing(n)
  reset()
  fire("MAIL_SHOW")
  for i = 1, n do inbox[i] = { money = 100 * i, invoice = true } end   -- the auction house's
  return ht("mail")
end
do
  local s = mailing(3)
  advance(0.4)
  local c = ht("cancel")
  local m = msg("result", s)
  check("ticker, cancel: cancelled, what was taken is reported", res(s) == "cancelled" and res(c) == "cancelled"
    and m.taken == 1 and m.money == 300 and m.sold == nil)
  advance(2)
  check("ticker, cancel: the ticker stops", count("^loot") == 1)
end
do
  local s = mailing(3)
  ht("mode off")
  advance(2)
  check("ticker, mode off: cancelled, the ticker stops", res(s) == "cancelled" and count("^loot") == 0 and S().mode == false)
end
do
  local s = mailing(3)
  load()
  advance(2)
  check("ticker, reload: the ticker ends with no result", count("^loot") == 0 and res(s) == nil)
end
-- Idle
do
  reset()
  check("idle, cancel: none", res(ht("cancel")) == "none")
  check("idle, mode off: mode is off", res(ht("mode off")) == "ok" and S().mode == false and #calls == 0)
end

-- 6. Named events, gear (gated), the one request in flight.
do
  local s = searching()
  fire("ITEM_SEARCH_RESULTS_UPDATED", key(9, 6, 0), nil)
  check("search results of another item key are reported raw and end nothing",
    res(s) == "pending" and S().inflight == "search" and msg("event").a1 == 9)
  found = { { 41, 500 }, { 42, 700 } }
  fire("ITEM_SEARCH_RESULTS_UPDATED", key(9, 5, 0), nil)
  local m = msg("result", s)
  check("its own key's results end the search with the listings",
    res(s) == "ok" and #m.listings == 2 and m.listings[2].buyout == 700)
  calls = {}
  check("bid of an auction not in the last results is bad", res(ht("bid 43 500")) == "bad")
  check("bid with another buyout than listed is bad", res(ht("bid 41 499")) == "bad" and #calls == 0)
  money = 600
  check("bid above money answers money", res(ht("bid 42 700")) == "money" and #calls == 0)
  local b = ht("bid 41 500")
  check("bid: PlaceBid with the listed buyout, in the slash command", calls[1] == "bid 41 500" and S().inflight == "bid")
  fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 0)
  check("a purchase of another auction is reported raw and ends nothing", res(b) == "pending" and S().inflight == "bid")
  check("a buy while a bid is in flight is busy", res(ht("buy 1 1 10")) == "busy")
  fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 41)
  check("its own auction ends the bid: ok", res(b) == "ok" and S().inflight == nil)
  b = ht("bid 42 700")
  check("money is read again at each bid", res(b) == "money")
  money = 100000
  b = ht("bid 42 700")
  fire("AUCTION_HOUSE_SHOW_ERROR", 3)
  check("an auction-house error ends the bid: failed", res(b) == "failed")
  b = ht("bid 42 700")
  advance(10)
  check("a bid with no answer in 10 s: noanswer", res(b) == "noanswer")
end
check("no addon error so far", #errors == 0)

-- 7. mail (section 6).
reset()
check("mail with the mailbox closed answers closed", res(ht("mail")) == "closed")
do
  local s = mailing(3)
  inbox[3].id, inbox[3].count, inbox[3].items, inbox[3].player = 17, 4, 1, true
  advance(0.39)
  check("mail: nothing before the first tick", #calls == 0 and res(s) == "pending")
  advance(0.01)
  check("mail takes the last mail first", calls[1] == "loot 3")
  advance(0.4)
  local m = msg("mail taken", s)
  check("mail taken: the item by the bag change, with the sender kind (2 a player)",
    m.sender == 2 and m.item == 17 and m.count == 4 and m.money == 0)
  check("one mail every 0.4 s, from the last down", calls[2] == "loot 2")
  advance(0.4)
  m = msg("mail taken", s)
  check("mail taken: the money by the rise in GetMoney(), item 0, sender kind 1 (an invoice)",
    calls[3] == "loot 1" and m.item == 0 and m.count == 0 and m.money == 200 and m.sender == 1)
  advance(0.4)
  local r = msg("result", s)
  check("an empty inbox stops it: ok, with what was taken", res(s) == "ok" and r.taken == 3)
  check("its money is what arrived, not the player's gold still waiting for its dialog", r.money == 300)
end
do
  local s = mailing(3)
  inbox[2].cod = 50
  advance(2)
  check("a COD mail stops it", calls[1] == "loot 3" and #calls == 1 and res(s) == "ok" and msg("result", s).stop == "cod")
end
do
  local s = mailing(2)
  inbox[1] = { money = 0 }   -- a letter: nothing to take
  advance(0.8)
  check("a mail with nothing to take is passed over", calls[1] == "loot 2" and #calls == 1)
  advance(0.4)
  check("then the inbox is done", res(s) == "ok")
end
do
  local s = mailing(3)
  advance(0.4)
  fire("MAIL_CLOSED")
  advance(0.4)
  check("a closed mailbox stops it: closed", res(s) == "closed" and #calls == 1)
end
do
  local s = mailing(3)
  pending = true
  advance(9.9)
  check("mail waits while a mail command is pending", #calls == 0 and res(s) == "pending")
  pending = false
  advance(0.4)
  check("and goes on once it is not", calls[1] == "loot 3")
  pending = true
  advance(10.4)
  check("pending for 10 s stops it: noanswer", res(s) == "noanswer" and #calls == 1)
end
do
  local s = mailing(3)
  advance(0.4)
  fire("SECURE_TRANSFER_CONFIRM_TAKE_MAIL_MONEY")
  check("the mail-money dialog: the flag with the running mail's seq", S().mailMoney and S().mailSeq == s)
  advance(2)
  check("mail waits while the dialog shows", #calls == 1)
  fire("PLAYER_MONEY")
  check("the money arriving clears the flag", S().mailMoney == false and S().mailSeq == 0)
  advance(0.4)
  check("and the mail goes on", calls[2] == "loot 2")
  fire("SECURE_TRANSFER_CONFIRM_TAKE_MAIL_MONEY")
  fire("SECURE_TRANSFER_CANCEL")
  check("SECURE_TRANSFER_CANCEL clears the flag", S().mailMoney == false and S().mailSeq == 0)
  fire("SECURE_TRANSFER_CONFIRM_TAKE_MAIL_MONEY")
  advance(59.9)
  check("the dialog: no result before 60 s", res(s) == "pending")
  advance(1)
  check("the dialog for 60 s stops it: failed; the flag's seq goes to 0",
    res(s) == "failed" and S().mailMoney == true and S().mailSeq == 0 and #calls == 2)
  fire("SECURE_TRANSFER_CANCEL")
  fire("SECURE_TRANSFER_CONFIRM_TAKE_MAIL_MONEY")
  check("a dialog with no mail running has seq 0", S().mailMoney and S().mailSeq == 0)
end
do
  local s = mailing(1)
  advance(0.4)
  fire("SECURE_TRANSFER_CONFIRM_TAKE_MAIL_MONEY")
  check("the flag's seq is the running mail's", S().mailSeq == s)
  ht("cancel")
  check("the flag's seq goes to 0 when that mail ends", S().mailMoney and S().mailSeq == 0)
end
do
  local s = mailing(1)
  fire("MERCHANT_SHOW")
  check("sell while mail runs answers busy", res(ht("sell 7")) == "busy" and res(s) == "pending")
end

-- 8. sell (section 6).
local function selling(arg)
  reset()
  fire("MERCHANT_SHOW")
  bags[0] = { item(7, 5), item(8), item(7, 2) }
  bags[1] = { nil, item(7, 1) }
  return ht("sell " .. arg)
end
reset()
check("sell with the merchant closed answers closed", res(ht("sell 7")) == "closed")
do
  local s = selling("7")
  advance(0.2)
  check("sell uses the first matching slot after 0.2 s", calls[1] == "use 0 1")
  check("no sold message before the merchant took it", msg("sold", s) == nil)
  advance(0.2)
  local m = msg("sold", s)
  check("sold once the slot changed and the money rose: item, count, money", m.item == 7 and m.count == 5 and m.money == 35)
  advance(0.2)
  check("one slot every 0.2 s, only the matching ones", calls[2] == "use 0 3" and calls[3] == "use 1 2")
  advance(0.2)
  local r = msg("result", s)
  check("then ok, with what was sold", res(s) == "ok" and r.sold == 3 and r.money == 56 and #calls == 3)
end
do
  local s = selling("7")
  bags[0][3] = item(9)   -- the slot changed after the command
  advance(0.8)
  check("a slot read again and found changed is skipped", calls[1] == "use 0 1" and calls[2] == "use 1 2" and #calls == 2)
  local r = msg("refused", s)
  check("the skip is a refused message, why 3", r.item == 7 and r.count == 2 and r.why == 3)
end
do
  local s = selling("7")
  bags[0][1] = item(7, 5, true)   -- the vendor pays nothing for it: never used
  advance(0.8)
  check("a slot the vendor pays nothing for is skipped", calls[1] == "use 0 3" and #calls == 2)
  local r = msg("refused", s)
  check("it is a refused message, why 2", r.item == 7 and r.count == 5 and r.why == 2)
end
do
  local s = selling("7")
  advance(0.2)
  fire("UI_ERROR_MESSAGE", 50, "The merchant doesn't want that item.")
  local e = msg("refused", s)
  check("a vendor's refusal is a refused message at once, why 1", e and e.item == 7 and e.why == 1 and msg("sold", s) == nil)
  fire("MERCHANT_CLOSED")
  advance(1)
  check("a closed merchant stops it: closed", res(s) == "closed" and #calls == 1)
end
do
  reset()
  fire("MERCHANT_SHOW")
  HelloTradeDB.settings.sellList = { [7] = true, [8] = true }
  bags[0] = { item(7), item(8), item(9) }
  local s = ht("sell list")
  advance(1)
  check("sell list sells the items of settings.sellList", calls[1] == "use 0 1" and calls[2] == "use 0 2"
    and #calls == 2 and res(s) == "ok")
end
do
  local s = selling("7")
  fire("AUCTION_HOUSE_SHOW")
  check("buy while sell runs answers busy", res(ht("buy 1 1 10")) == "busy" and res(s) == "pending")
end

-- 9. The auction channel (section 9).
reset()
do
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
  advance(19.9)
  check("sent with no response: ok before 20 s", S().channel == "ok")
  advance(0.2)
  check("sent with no response for 20 s: wedged", S().channel == "wedged")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED")
  check("a response: back to ok", S().channel == "ok")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
  advance(20.1)
  check("queued with nothing sent for 20 s: wedged", S().channel == "wedged")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
  check("a send ends the queue wait", S().channel == "ok")
  advance(20.1)
  check("then 20 s with no response: wedged again", S().channel == "wedged")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED")
  fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
  check("a response: ok", S().channel == "ok")
end

-- 10. Typed by a person: mode and cancel need no seq (section 4: `/ht mode off`).
reset()
do
  slash("mode off")
  check("/ht mode off with no seq turns mode off (answered as seq 0)", S().mode == false and res(0) == "ok")
  slash("mode on")
  check("/ht mode on with no seq turns mode on", S().mode == true)
  slash("cancel")
  check("/ht cancel with no seq is answered as seq 0", res(0) == "none")
  slash("ping")
  check("any other verb still needs a seq", S().seq == 0 and S().result == "bad")
  fire("AUCTION_HOUSE_SHOW")
  calls = {}
  slash("buy 1 1 10")
  check("a buy with no seq is bad and calls nothing", S().result == "bad" and #calls == 0)
  local s = ht("buy 1 2 10")
  slash("cancel")
  check("/ht cancel with no seq cancels the running command", res(s) == "cancelled" and res(0) == "cancelled")
  check("a seq-less command is not kept in the window", HelloTradeDB.seen.result[0] == nil)
end

-- 11. The header tail does not come back; after mode on the answers given while off are in the messages (section 4).
reset()
do
  ht("mode off")
  advance(2.1)
  check("the tail is over", S().tail == false)
  local p = ht("ping")
  check("an off answer while nothing is drawn does not start the tail again", res(p) == "off" and S().tail == false)
  local c = ht("cancel")
  check("nor does a none answer", res(c) == "none" and S().tail == false)
  local on = ht("mode on")
  check("mode on: its own answer in the header (section 6); the none given while off stays in the messages",
    S().mode == true and S().seq == on and S().result == "ok" and msg("result", c).result == "none")
end

-- 12. Mail and sell money: what truly arrived (GetMoney() at the end minus at the start).
do
  reset()
  fire("MAIL_SHOW")
  inbox = { { money = 100 }, { money = 500, player = true } }
  local s = ht("mail")
  advance(0.4)
  fire("SECURE_TRANSFER_CONFIRM_TAKE_MAIL_MONEY")
  advance(1)
  money = money + 500   -- the app clicks Accept: the gold arrives
  fire("PLAYER_MONEY")
  advance(0.8)
  check("mail: the player's gold counts once its dialog is accepted", res(s) == "ok" and msg("result", s).money == 600)
  reset()
  fire("MAIL_SHOW")
  inbox = { { money = 100 }, { money = 500, player = true } }
  s = ht("mail")
  advance(0.4)
  fire("SECURE_TRANSFER_CONFIRM_TAKE_MAIL_MONEY")
  advance(1)
  ht("cancel")
  check("mail cancelled while the dialog shows: the waiting gold is not counted",
    res(s) == "cancelled" and msg("result", s).money == 0 and msg("result", s).taken == 1)
end
do
  local s = selling("7")
  refuses[7] = true
  advance(0.2)
  fire("UI_ERROR_MESSAGE", 50, "The merchant doesn't want that item.")
  local function refusals() local n = 0 for _, x in ipairs(HelloTrade.messages) do if x.kind == "refused" then n = n + 1 end end return n end
  local e = msg("refused", s)
  check("sell: a refusal names the refused item, why 1", refusals() == 1 and e.item == 7 and e.count == 5 and e.why == 1)
  fire("UI_ERROR_MESSAGE", 50, "The merchant doesn't want that item.")
  check("a second error with no new sale refuses nothing more", refusals() == 1)
  advance(0.2)
  fire("UI_ERROR_MESSAGE", 50, "The merchant doesn't want that item.")
  advance(0.2)
  check("a sale with no error and no money: no message before 1 s", refusals() == 2 and #calls == 3)
  advance(1.4)
  local r = msg("result", s)
  check("then refused too; nothing sold, no money", refusals() == 3 and msg("sold", s) == nil
    and res(s) == "ok" and r.sold == 0 and r.money == 0)
end
do
  local s = selling("7")
  refuses[7] = "gone"
  advance(0.4)
  check("a slot that empties with no money in 1 s is no sale", msg("sold", s) == nil and msg("refused", s) == nil)
  advance(1)
  local r = msg("refused", s)
  check("it is refused (why 1) after 1 s", r and r.why == 1 and msg("sold", s) == nil)
end
do
  local s = selling("7")
  refuses[7] = "stays"
  advance(1.6)
  check("money that rises while the item stays in its slot is no sale", msg("sold", s) == nil and msg("refused", s).why == 1)
end
do
  local s = selling("7")
  advance(0.2)
  fire("UI_ERROR_MESSAGE", 51, "You don't have enough money.")
  check("another error during sell (e.g. a repair) refuses no sale", msg("refused", s) == nil)
  advance(0.6)
  check("so every stack stays counted as sold", msg("result", s).sold == 3)
end
do
  reset()
  fire("MERCHANT_SHOW")
  bags[5] = { item(7, 3) }
  local s = ht("sell 7")
  advance(0.4)
  check("sell reaches the reagent bag (5)", calls[1] == "use 5 1" and res(s) == "ok" and msg("result", s).money == 21)
end

-- 13. A response clears both channel timers; a quote past its 10 s is never confirmed.
reset()
do
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED")
  advance(20.1)
  check("a response ends the queue wait too", S().channel == "ok")
end
do
  local s = buying()
  now = now + 10   -- the 10 s timer has not run yet (a late callback)
  fire("COMMODITY_PRICE_UPDATED", 10, 20)
  check("a quote handled after its 10 s: noanswer, cancelled, never confirmed",
    res(s) == "noanswer" and count("^confirm") == 0 and count("^cancel") == 1)
  advance(1)
  check("the late timer then changes nothing", res(s) == "noanswer" and count("^cancel") == 1)
end

-- 14. The trade strip as drawn (Strip.lua, docs/specs/414-strip.md section 8): the squares read back.
local floor = math.floor
local function area() return frames[3] end   -- HelloTrade's frame, the strip's loader, the area
local function readArea()   -- the squares as a reader names them, then the frame's fields
  local a = area()
  if not (a and a.shown and #a.textures > 0) then return nil end
  local t = a.textures
  local function digit(i) local c = t[i].rgb; return c[1] * 4 + c[2] * 2 + c[3] end
  local finder = {}
  for i = 1, 8 do finder[i] = digit(i) end
  local bits = digit(9) == 7 and 9 or 6
  local start = bits == 9 and 31 or 73
  local acc, have, bytes = 0, 0, {}
  for i = start + 1, #t do
    local c = t[i].rgb
    local code
    if bits == 9 then
      local function lv(v) return math.max(0, floor((v - 0.29) / (0.71 / 7) + 0.5)) end
      code = (lv(c[1]) * 8 + lv(c[2])) * 8 + lv(c[3])
    else
      code = (floor(c[1] * 3 + 0.5) * 4 + floor(c[2] * 3 + 0.5)) * 4 + floor(c[3] * 3 + 0.5)
    end
    acc, have = acc * 2 ^ bits + code, have + bits
    while have >= 8 do
      local unit = 2 ^ (have - 8)
      bytes[#bytes + 1] = floor(acc / unit)
      acc, have = acc % unit, have - 8
    end
  end
  local p = 1
  local function u(n) local v = 0 for _ = 1, n do v = v * 256 + bytes[p]; p = p + 1 end return v end
  local function var() local v, m = 0, 1 repeat local b = bytes[p]; p = p + 1; v = v + b % 128 * m; m = m * 128 until b < 128 return v end
  local function sums(a, b) local s1, s2 = 0, 0 for i = a, b do s1 = (s1 + bytes[i]) % 255; s2 = (s2 + s1) % 255 end return s1, s2 end
  local r = { finder = table.concat(finder), bits = bits, format = u(1), session = u(2), seq = u(2), side = u(1), lines = u(1),
    per = u(2), flags = u(1), money = u(6), bagSlots = u(1), lastSeq = u(2), lastResult = u(1), request = u(1),
    age = u(1), mailSeq = u(2), scanId = u(4), cut = u(1), chunks = u(2), messages = {} }
  for _ = 1, u(1) do
    local m = { n = u(2), kind = u(1), body = {} }
    local stop = p + u(1)
    while p < stop do m.body[#m.body + 1] = var() end
    r.messages[#r.messages + 1] = m
  end
  local at = p
  r.index, r.length = u(2), u(2)
  if r.index ~= 65535 then
    p = p + r.length
    local s1, s2 = sums(at, p - 1)
    r.chunkOk = s1 == bytes[p] and s2 == bytes[p + 1]
    p = p + 2
  end
  local s1, s2 = sums(1, p - 1)
  r.checkOk = s1 == bytes[p] and s2 == bytes[p + 1]
  return r
end
local function frameNow() advance(0.1); return readArea() end
local function kinds(r, kind, seq)   -- a frame's messages of a kind (and seq: its first body value)
  local out = {}
  for _, m in ipairs(r and r.messages or {}) do
    if m.kind == kind and (seq == nil or m.body[1] == seq) then out[#out + 1] = m end
  end
  return out
end

HelloLinkDB = { size2 = 2, y = 0 }   -- the MacBook Pro's strip: squares of 2 pixels at the top
do
  reset()
  local r = frameNow()
  check("mode on: the area is drawn: the finder, the depth digit 7, a frame with good checks",
    r and r.finder == "42170635" and r.bits == 9 and r.format == 1 and r.checkOk)
  check("the header: session, side 2, 960 a line, 5 lines (4,000 squares), flag 1",
    r.session == HelloTradeDB.session and r.side == 2 and r.per == 960 and r.lines == 5 and r.flags % 2 == 1)
  check("the header: money, bag slots, the last seq and result (mode on's ok)",
    r.money == 100000 and r.bagSlots == 12 and r.lastSeq == seqN and r.lastResult == 1)
  check("the area is 4,000 squares", #area().textures == 4000)
  local seq0 = r.seq
  r = frameNow()
  check("a new frame each 0.1 s: seq one more", r.seq == (seq0 + 1) % 65536)
  local before = area().writes
  frameNow()
  check("only the squares whose colour changes are written (a few for a new seq and check)", area().writes - before < 40)
  local p = ht("ping")
  r = frameNow()
  local m = kinds(r, 1, p)[1]
  check("a result is a message too: kind 1, seq, result, units, total",
    m and m.body[2] == 1 and m.body[3] == 0 and m.body[4] == 0 and r.lastSeq == p)
  local inFrames = 1
  for _ = 1, 3 do if #kinds(frameNow(), 1, p) > 0 then inFrames = inFrames + 1 end end
  check("a message stays in 3 frames, then goes", inFrames == 3)
  local session = HelloTradeDB.session
  load()
  ht("mode on")
  r = frameNow()
  check("the session is one more after a UI load", r.session == session % 65535 + 1)
end
do   -- the scan's carousel (414 section 5.1)
  reset()
  local items = {}
  for id = 1, 300 do items[id] = "3," .. (100 + id) .. ",1;" .. (200 + id) .. ":2" end
  local real = HelloForeverDB
  HelloForeverDB = guard({ auction = guard({ v = 1, at = 1796000000, done = true, items = guard(items) }) })
  slash("strip bits 7")
  check("strip bits takes 9 or 6 only", S().result == "bad" and HelloTradeDB.settings.bits == nil)
  slash("strip squares 4001")
  check("strip squares takes 1,000 to 4,000", S().result == "bad" and HelloTradeDB.settings.squares == nil)
  slash("strip squares 1000")
  local r = frameNow()
  check("a scan: its id, cut 1, its chunks, chunk 0 with a good check",
    r.scanId == 1796000000 and r.cut == 1 and r.chunks == 4 and r.index == 0 and r.chunkOk and r.checkOk)
  local idx = {}
  for i = 1, 4 do idx[i] = frameNow().index end
  check("the chunks go round", table.concat(idx, ",") == "1,2,3,0")
  slash("strip bits 6")
  r = frameNow()
  check("bits 6: the depth digit 5, a new cut, the frame reads", r.bits == 6 and r.cut == 2 and r.checkOk and r.chunkOk)
  slash("strip bits 9")
  slash("strip squares 4000")
  r = frameNow()
  check("bits 9 and 4,000 squares (one new geometry): one chunk, cut 3", r.chunks == 1 and r.cut == 3 and r.chunkOk)
  for _ = 1, 20 do ht("ping") end
  r = frameNow()
  local n = 0
  for _ in ipairs(r.messages) do n = n + 1 end
  check("messages over the 128-byte reserve: no chunk in that frame", n >= 20 and r.index == 65535 and r.checkOk)
  frameNow(); frameNow()
  r = frameNow()
  check("the chunk comes back once the messages have shown", r.index == 0 and r.chunkOk)
  HelloForeverDB = real
end
do   -- mode off: the tail, then nothing; answers given meanwhile drawn first at mode on
  reset()
  fire("AUCTION_HOUSE_SHOW")
  local b = ht("buy 1 2 10")
  local r = frameNow()
  check("a request in flight: flag 64, request 2 (buy start)", floor(r.flags / 64) % 2 == 1 and r.request == 2)
  fire("COMMODITY_PRICE_UPDATED", 10, 20)
  local off = ht("mode off")
  r = frameNow()
  check("after mode off: flag 128, not flag 1, no chunk, request 3 (confirm)",
    floor(r.flags / 128) == 1 and r.flags % 2 == 0 and r.index == 65535 and r.request == 3 and #kinds(r, 2, b) == 1)
  advance(5)
  fire("COMMODITY_PURCHASE_SUCCEEDED")
  r = frameNow()
  local m = kinds(r, 1, b)[1]
  check("a buy that ends in the tail: its result message with units and total", m and m.body[2] == 1 and m.body[3] == 2
    and m.body[4] == 20 and r.lastSeq == b and floor(r.flags / 128) == 1)
  advance(1.95 - 0.1)
  local late = ht("cancel")
  local inFrames = 0
  for _ = 1, 5 do if #kinds(frameNow(), 1, late) > 0 then inFrames = inFrames + 1 end end
  check("a result given late in the tail is a message in 3 frames", inFrames == 3)
  advance(1.4)
  r = readArea()
  check("and the tail shows it for 2 s from it: still drawn 1.9 s after, with that result in the header",
    r and r.lastSeq == late and r.lastResult == 14 and floor(r.flags / 128) == 1)
  advance(0.3)
  check("then nothing is drawn", readArea() == nil and off > 0)
  local hidden = {}
  for i = 1, 20 do hidden[i] = ht("ping") end
  advance(1)
  check("answers given while nothing is drawn do not draw the area", readArea() == nil)
  local on = ht("mode on")
  local seen = {}
  for _ = 1, 3 do
    for _, x in ipairs(frameNow().messages) do if x.kind == 1 then seen[#seen + 1] = x.body[1] end end
  end
  check("mode on: the 16 newest hidden answers are drawn first, then mode on's own ok",
    seen[1] == hidden[5] and seen[16] == hidden[20] and seen[17] == on)
end
do   -- mail and sell on the strip
  local s = mailing(1)
  inbox[1].id, inbox[1].count = 17, 4
  advance(0.8)
  local r = readArea()
  local got = kinds(r, 5, s)
  check("mail taken on the strip: kind 5, the item and the money as two messages",
    #got == 2 and got[1].body[3] == 17 and got[1].body[4] == 4 and got[2].body[3] == 0 and got[2].body[5] == 100)
  s = selling("7")
  advance(0.4)
  r = readArea()
  local sold = kinds(r, 6, s)[1]
  check("sold on the strip: kind 6, item, count, money", sold and sold.body[2] == 7 and sold.body[3] == 5 and sold.body[4] == 35)
end
HelloLinkDB = nil

-- 15. Review round 1 of #431: a repeat across a reload with what it paid; the UI scale and fewer squares;
-- a merchant that closes while a sale settles.
HelloLinkDB = { size2 = 2, y = 0 }
do
  reset()
  fire("AUCTION_HOUSE_SHOW")
  local s = ht("buy 1 3 10")
  fire("COMMODITY_PRICE_UPDATED", 10, 30)
  fire("COMMODITY_PURCHASE_SUCCEEDED")
  load()
  slash(s .. " buy 1 3 10")
  local m = msg("result", s)
  check("a repeated seq after a reload: ok with its units and total", m.result == "ok" and m.units == 3 and m.total == 30)
end
do
  reset()
  local items = {}
  for id = 1, 300 do items[id] = "3," .. (100 + id) .. ",1" end
  local real = HelloForeverDB
  HelloForeverDB = guard({ auction = guard({ v = 1, at = 1796000000, done = true, items = guard(items) }) })
  local r = frameNow()
  local cut = r.cut
  uiScale = 0.8
  r = frameNow()
  check("a new UI scale at the same resolution: a new geometry, a new cut", r.cut == cut + 1 and r.chunkOk)
  uiScale = 1
  local visible = function() local n = 0 for _, t in ipairs(area().textures) do if not t.hidden then n = n + 1 end end return n end
  check("4,000 squares drawn", visible() == 4000)
  slash("strip squares 1000")
  r = frameNow()
  check("fewer squares: the squares past the new area are hidden", visible() == 1000 and r.lines == 2 and r.checkOk)
  HelloForeverDB = real
end
do
  local s = selling("7")
  refuses[7] = "late"
  bags[0] = { item(7, 5) }
  bags[1] = nil
  advance(0.2)
  fire("MERCHANT_CLOSED")
  advance(0.2)
  check("the merchant closes while a sale settles: no result yet, nothing refused", res(s) == "pending" and msg("refused", s) == nil)
  advance(0.4)
  local m = msg("sold", s)
  check("the money comes: sold, then closed", m and m.money == 35 and res(s) == "closed" and msg("refused", s) == nil)
end
do
  local s = selling("7")
  refuses[7] = "late"
  advance(0.2)
  fire("MERCHANT_CLOSED")
  fire("MERCHANT_SHOW")   -- open again before the payment lands
  advance(1)
  check("closed and opened again while a sale settles: only that stack sold, result closed",
    calls[1] == "use 0 1" and #calls == 1 and msg("sold", s).money == 35 and res(s) == "closed")
end
HelloLinkDB = nil

-- 15b. Section 9's frame rate: one record for each full minute of mode on (min, mean, samples with the house open).
HelloTradeDB = nil
load()   -- a fresh install: mode off
do
  local live = 0
  for _, t in ipairs(timers) do if t.every == 1 and not t.cancelled then live = live + 1 end end
  check("mode off at load: no frame-rate ticker", live == 0)
end
reset()
do
  local i = 0
  framerate = function() i = i + 1; return i <= 30 and 40 or 25 end
  fire("AUCTION_HOUSE_SHOW")
  advance(60)
  local r = HelloTradeDB.fps and HelloTradeDB.fps[1]
  check("a full minute of mode on: one frame-rate record with its min, mean and house-open count",
    #HelloTradeDB.fps == 1 and r.n == 60 and r.min == 25 and r.mean == 32.5 and r.house == 60 and type(r.at) == "string")
  advance(30)
  ht("mode off")
  local live = 0
  for _, t in ipairs(timers) do if t.every == 1 and not t.cancelled then live = live + 1 end end
  check("mode off cancels the frame-rate ticker", live == 0)
  advance(90)
  check("a partial minute is dropped at mode off; nothing is recorded while mode is off", #HelloTradeDB.fps == 1)
  -- off and on between two ticks: the two part-minutes are not joined; a new minute starts at mode on
  framerate = function() return 29.99 end
  ht("mode on")
  advance(30.5)
  ht("mode off")
  ht("mode on")
  advance(30)
  check("a quick off and on starts a new minute", #HelloTradeDB.fps == 1)
  advance(30)
  local r2 = HelloTradeDB.fps[2]
  check("a minute at 29.99 fps reads 29.9, never 30", #HelloTradeDB.fps == 2 and r2.min == 29.9 and r2.n == 60)
  -- a repeated mode on (mode already on) keeps the minute that runs
  advance(59)
  ht("mode on")
  advance(1)
  check("a repeated mode on keeps the minute that runs", #HelloTradeDB.fps == 3)
  framerate = function() return 60 end
end

-- 15c. plan/06 L1's gear switch and trace: off at load; `gear on` turns search on for the session and logs the
-- auction channel with GetTime(); `gear off` and a reload turn it off.
reset()
do
  check("gear is off at load: search answers unsupported", res(ht("search 9 5 0")) == "unsupported")
  local g = ht("gear on")
  check("gear on answers ok", res(g) == "ok" and HelloTrade.GEAR == true)
  fire("AUCTION_HOUSE_SHOW")
  local n0 = #HelloTradeDB.log
  local s = ht("search 9 5 0")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED")
  fire("ITEM_SEARCH_RESULTS_ADDED", key(9, 5, 0))
  fire("ITEM_SEARCH_RESULTS_UPDATED", key(9, 5, 0), nil)
  local lines = table.concat(HelloTradeDB.log, "\n", n0 + 1)
  check("gear on: the search and the channel are traced",
    lines:find("L1 SendSearchQuery called %(it returns nothing%) t=[%d.]+ item=9 level=5 suffix=0") ~= nil
    and lines:find("L1 AUCTION_HOUSE_THROTTLED_MESSAGE_SENT t=") ~= nil
    and lines:find("L1 AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED t=") ~= nil
    and lines:find("L1 ITEM_SEARCH_RESULTS_ADDED t=[%d.]+ item=9") ~= nil
    and lines:find("L1 ITEM_SEARCH_RESULTS_UPDATED t=[%d.]+ item=9") ~= nil
    and res(s) == "ok")
  check("gear off answers ok; nothing is traced after it", res(ht("gear off")) == "ok" and HelloTrade.GEAR == false)
  local n1 = #HelloTradeDB.log
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
  check("gear off: the channel is not traced", #HelloTradeDB.log == n1)
  check("gear takes on or off only", res(ht("gear")) == "bad" and res(ht("gear maybe")) == "bad")
  ht("gear on")
  load()
  check("a reload turns gear off (never saved)", HelloTrade.GEAR == false)
end

-- 16. The whole run.
check("no restricted call outside a hardware event, no confirm outside the price event", #violations == 0)
check("at most one restricted call a command", maxRestricted == 1)
check("no addon error", #errors == 0)
check("HelloForeverDB is never written", dump(HelloForeverDB) == hfBefore)
check("the log is in HelloTradeDB and capped at 500 lines", #HelloTradeDB.log > 0 and #HelloTradeDB.log <= 500)
for _, v in ipairs(violations) do out("  " .. v) end

out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
