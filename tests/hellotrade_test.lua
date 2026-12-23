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
  ItemLocation = "table", AuctionStatus = "number", ItemCommodityStatus = "number", AuctionHouseNotification = "number",
  ItemInfo = { number = true, string = true }, BagIndex = "number", UnitToken = "string", BankType = "number",
  LuaValueReference = { string = true, number = true, boolean = true, table = true, ["function"] = true, userdata = true },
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
-- The post, owned and unpost double (414 section 14); reset() sets it. copper: SupportsCopperValues(); ready:
-- IsThrottledMessageSystemReady(); deposit: CalculateCommodityDeposit's figure (nil: none); postCount: nil for the
-- bags' count; valid, status: IsSellItemValid, GetItemCommodityStatus; needs: PostCommodity's return; during: the
-- events the client sends inside PostCommodity or CancelAuction; owned, num, full: the client's owned list;
-- canCancel, cost: CanCancelAuction, GetCancelCost.
local ah, fire   -- fire: the client delivers an event (below)
local refuses = {}   -- item id -> true: the vendor will not buy it (no money); "gone": the slot empties, no money;
                     -- "stays": money comes but the item stays
local function rec(s) calls[#calls + 1] = s end
local function key(id, level, suffix)
  return { itemID = id, itemLevel = level or 0, itemSuffix = suffix or 0, battlePetSpeciesID = 0 }
end
local found = {}   -- the search results: { auctionID, buyoutAmount, quantity (1 when left out) }
-- the client's commodity results (`buy ... upto`, 414 section 6): tiers[id] = { { unitPrice, quantity[, numOwnerItems] }, ... };
-- false: the client holds no results for that item (HasSearchResults false); no entry: results with no rows
local tiers = {}
local totals = {}   -- item id -> the client's own count of every unit listed (0.4.7 `price`); none: the rows' sum
GetTime = checked("GetTime", function() return now end)
GetMoney = checked("GetMoney", function() return money end)
-- 0.4.6 `hover` (414 section 15.3): what the mouse is over. mouseUnit: UnitExists("mouseover"); tip: GameTooltip shown,
-- its owner, its primary info (the client's GameTooltipDataMixin: { getterName = "GetWorldCursor" } for a world object
-- under the cursor, nil while a tooltip fades) and its first line; tip.raise: IsShown raises; secret: issecretvalue
-- says the text is secret; combat: InCombatLockdown(). reset() clears them.
local mouseUnit, tip, secret, combat = false, { shown = false }, false, false
UnitExists = checked("UnitExists", function(u) return u == "mouseover" and mouseUnit end)
issecretvalue = checked("issecretvalue", function() return secret end)
InCombatLockdown = checked("InCombatLockdown", function() return combat end)
GameTooltip = {   -- a widget and the client's Lua mixin, plain tables
  IsShown = function() if tip.raise then error("IsShown raised", 0) end return tip.shown end,
  GetOwner = function() return tip.owner end,
  GetPrimaryTooltipInfo = function() return tip.info end,
}
GameTooltipTextLeft1 = { GetText = function() return tip.text end }
local framerate = function() return 60 end   -- the frame rate the client reports; a case may replace it
GetFramerate = checked("GetFramerate", function() return framerate() end)
ERR_VENDOR_DOESNT_BUY = "The merchant doesn't want that item."   -- the client's global string
ERR_INV_FULL = "Inventory is full."   -- the client's global string (0.4.15, `mail`)
C_Item = api("C_Item", {
  GetItemInfo = function(id)   -- sell price 7 copper an item
    return "Item" .. id, "|Hitem:" .. id .. "|h", 1, 1, 1, "Trade Goods", "Trade Goods", 200, "", 134400,
      7, 7, 0, 0, 0, nil, false, ""
  end,
  -- by id; a name is not in the item cache here (0.4.20's invoice reads an item id by name)
  GetItemInfoInstant = function(v)
    if type(v) == "number" then return v, "Trade Goods", "Trade Goods", "", 134400, 7, 0 end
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
  HasSearchResults = function(k) return tiers[k.itemID] ~= false end,
  GetNumCommoditySearchResults = function(id) return tiers[id] and #tiers[id] or 0 end,
  GetCommoditySearchResultsQuantity = function(id)   -- every unit listed (0.4.7 `price`): totals[id], else the rows' sum
    if totals[id] then return totals[id] end
    local n = 0
    for _, t in ipairs(tiers[id] or {}) do n = n + t[2] end
    return n
  end,
  GetCommoditySearchResultInfo = function(id, i)
    local t = tiers[id] and tiers[id][i]
    if not t then return nil end
    return { itemID = id, quantity = t[2], unitPrice = t[1], auctionID = 1000 + i, owners = {}, totalNumberOfOwners = 1,
      numOwnerItems = t[3] or 0, containsOwnerItem = (t[3] or 0) > 0, containsAccountItem = false }
  end,
  SendSearchQuery = function(k, sorts, separate)
    for i, s in ipairs(sorts) do conform("SendSearchQuery sorts[" .. i .. "]", { "sort", "AuctionHouseSortType", false }, s) end
    rec("search " .. k.itemID .. " " .. k.itemLevel .. " " .. k.itemSuffix .. " " .. tostring(separate))
  end,
  GetNumItemSearchResults = function() return #found end,
  -- the client's house frame's own item searches (Blizzard_AuctionHouseFrame.lua: QueryItem, RefreshSearchResults)
  SendSellSearchQuery = function(k) rec("sell search " .. k.itemID) end,
  RefreshItemSearchResults = function(k) rec("refresh " .. k.itemID) end,
  GetItemSearchResultInfo = function(k, i)
    local r = found[i]
    return r and { itemKey = k, owners = {}, totalNumberOfOwners = 1, timeLeft = 2, auctionID = r[1], quantity = r[3] or 1,
      containsOwnerItem = false, containsAccountItem = false, containsSocketedItem = false, buyoutAmount = r[2] }
  end,
  -- ah.bidSpend: the purse falls by that much inside the call (a test's own step, not a client fact: when the client
  -- takes a buyout is not measured; it proves that a read "at the call" comes before the call, 0.4.41)
  PlaceBid = function(auction, amount)
    rec("bid " .. auction .. " " .. amount)
    money = money - (ah.bidSpend or 0)
  end,
  PostCommodity = function(loc, duration, qty, unit)
    ah.unit = unit   -- the raw argument, before any formatting
    rec(("post %d:%d %d %d %.0f"):format(loc.bagID, loc.slotIndex, duration, qty, unit))
    for _, e in ipairs(ah.during) do fire(unpack(e)) end
    if ah.raise then error("the client raised in PostCommodity") end
    money = money - (ah.spend or 0)   -- the client takes the deposit after its events, still inside the call
    return ah.needs
  end,
  ConfirmPostCommodity = function() violations[#violations + 1] = "ConfirmPostCommodity" end,
  CalculateCommodityDeposit = function(id, duration, qty) rec(("deposit %d %d %d"):format(id, duration, qty)); return ah.deposit end,
  GetAvailablePostCount = function(loc)
    if ah.postCount then return ah.postCount end
    local n, id = 0, bags[loc.bagID][loc.slotIndex].itemID
    for _, b in pairs(bags) do for _, i in pairs(b) do if i.itemID == id then n = n + i.stackCount end end end
    return n
  end,
  IsSellItemValid = function(_, displayError) if displayError ~= false then violations[#violations + 1] = "displayError" end return ah.valid end,
  GetItemCommodityStatus = function() return ah.status end,
  SupportsCopperValues = function() return ah.copper end,
  IsThrottledMessageSystemReady = function() return ah.ready end,
  QueryOwnedAuctions = function(sorts)
    for i, s in ipairs(sorts) do conform("QueryOwnedAuctions sorts[" .. i .. "]", { "sort", "AuctionHouseSortType", false }, s) end
    rec(("query %d %s %d"):format(sorts[1] and sorts[1].sortOrder or -1, tostring(sorts[1] and sorts[1].reverseSort), #sorts))
  end,
  GetNumOwnedAuctions = function() return ah.num or #ah.owned end,
  GetOwnedAuctionInfo = function(i) return ah.owned[i] end,
  HasFullOwnedAuctionResults = function() return ah.full end,
  CancelAuction = function(id)
    rec(("unpost %.0f"):format(id))
    for _, e in ipairs(ah.during) do fire(unpack(e)) end
    money = money - (ah.spend or 0)   -- the client takes the cancel cost after its events, still inside the call
  end,
  CanCancelAuction = function() rec("cancancel"); return ah.canCancel end,
  GetCancelCost = function() return ah.cost end,
})
local function item(id, count, noValue)   -- a bag slot as the client describes it
  return { iconFileID = 1, stackCount = count or 1, isLocked = false, quality = 1, isReadable = false,
    hasLoot = false, hyperlink = "|Hitem:" .. id .. "|h", isFiltered = false, hasNoValue = noValue or false,
    itemID = id, isBound = false, itemName = "Item" .. id }
end
C_Container = api("C_Container", {
  CalculateTotalNumberOfFreeBagSlots = function() return free end,
  GetContainerNumFreeSlots = function(bag) if bag == 0 then return free, 0 end return 0, 0 end,   -- `free`: the backpack's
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
-- inbox.hidden: mails the client holds but does not show (a full inbox): the second value only
GetInboxNumItems = checked("GetInboxNumItems", function() return #inbox, #inbox + (inbox.hidden or 0) end)
GetInboxHeaderInfo = checked("GetInboxHeaderInfo", function(i)
  local m = inbox[i]
  return nil, 1, m.player and "Someone" or "Auction House", "subject", m.money or 0, m.cod or 0, 30, m.items,
    false, false, false, m.player or false, false, m.count, m.link or m.id and not m.noLink and ("|Hitem:" .. m.id .. ":0|h") or nil
end)
-- inbox[i].bagLate: the bags show its item that many s after the take (live, 5 Dec 2026: a row came after later
-- mails' invoices, and a last mail's item got no row).
-- inbox[i] = { money, cod, items, count, id, player, late, keeps, noLink, attach, link }: link: the header's link as given
-- (another kind than an item's, for one). attach: the id GetInboxItem
-- gives for the first attachment (default: id). noLink: the header gives no first-item link (live,
-- 5 Dec 2026, a purchase: its invoice's item id was 0; GetInboxItem's id for such a mail is not measured yet).
-- inbox[i] = { money, cod, items, count, id, player, late, keeps }: late: its money reaches GetMoney() that many s
-- after the take (live, 3 Dec 2026); keeps: the client takes the items but leaves the money in the mail. full: the
-- client refuses the take with its inventory-full error (0.4.15); fullLate: the same, the error 0.1 s after the call.
-- otherFull: the take succeeds, and the client's inventory-full error (a person's take) comes 0.1 s after the call.
-- rest = { count, after }: the bags show its units in two counts: rest.count of them rest.after s after the call, the
-- others as before; with no rest.after, the rest never show (live, 9 Dec 2026: one purchase of 117 came as 40 and 77).
local prompted   -- the player's mail whose gold waits for the Accept dialog: the last one a take left so
AutoLootMailItem = checked("AutoLootMailItem", function(i)
  rec("loot " .. i)
  local m = inbox[i]
  if m.inert then return end   -- 0.4.37: the client does nothing at the take: no item, no money, the mail stays
  if m.full then return fire("UI_ERROR_MESSAGE", 3, ERR_INV_FULL) end   -- 0.4.15: the client refuses: bags full
  if m.fullLate then   -- the same refusal, its error 0.1 s after the call returns
    timers[#timers + 1] = { at = now + 0.1, fn = function() fire("UI_ERROR_MESSAGE", 3, ERR_INV_FULL) end }
    return
  end
  if m.otherFull then timers[#timers + 1] = { at = now + 0.1, fn = function() fire("UI_ERROR_MESSAGE", 3, ERR_INV_FULL) end } end
  if m.id then   -- its item lands in bag 4 (bagLate: that many s after the call)
    local id, n = m.id, m.count
    local function lands(k) return function() bags[4] = bags[4] or {}; bags[4][#bags[4] + 1] = item(id, k) end end
    if m.rest then
      n = n - m.rest.count
      if m.rest.after then timers[#timers + 1] = { at = now + m.rest.after, fn = lands(m.rest.count) } end
    end
    local land = lands(n)
    if m.bagLate then timers[#timers + 1] = { at = now + m.bagLate, fn = land } else land() end
    m.id, m.items = nil, 0
  end
  if m.player and (m.money or 0) > 0 then   -- a player's gold waits for its dialog (acceptGold)
    prompted = m
    fire("SECURE_TRANSFER_CONFIRM_TAKE_MAIL_MONEY")   -- inside the call: the client documents it as synchronous
    return
  end
  if m.keeps then return end
  table.remove(inbox, i)
  if m.late then timers[#timers + 1] = { at = now + m.late, fn = function() money = money + m.money end }
  else money = money + (m.money or 0) end
end)
-- The mail-money dialog's Accept: its button calls C_SecureTransfer.TakeMailMoney (Blizzard_SecureTransferUI.lua,
-- L147-158), and the gold of the player's mail it was shown for leaves that mail for the purse.
C_SecureTransfer = api("C_SecureTransfer", {
  TakeMailMoney = function()
    for i, m in ipairs(inbox) do
      if m == prompted then
        prompted = nil
        money = money + m.money
        table.remove(inbox, i)
        return fire("PLAYER_MONEY")
      end
    end
  end,
})
local function acceptGold()   -- a person or the app clicks Accept: a hardware event
  hw = true
  C_SecureTransfer.TakeMailMoney()
  hw = false
end
-- A person's mail calls in the client's own mail frame (Blizzard_MailFrame/MailFrame.lua).
DeleteInboxItem = checked("DeleteInboxItem", function(i) table.remove(inbox, i) end)
ReturnInboxItem = checked("ReturnInboxItem", function(i) table.remove(inbox, i) end)
TakeInboxMoney = checked("TakeInboxMoney", function(i)
  local m = inbox[i]
  if m.player and (m.money or 0) > 0 then   -- a player's gold: the Accept dialog, inside the call
    prompted = m
    return fire("SECURE_TRANSFER_CONFIRM_TAKE_MAIL_MONEY")
  end
  money, m.money = money + (m.money or 0), 0
end)
TakeInboxItem = checked("TakeInboxItem", function(i)
  local m = inbox[i]
  if m.id then
    bags[4] = bags[4] or {}
    bags[4][#bags[4] + 1] = item(m.id, m.count)
    m.id, m.items = nil, 0
  end
end)
-- hooksecurefunc([table,] name, hook), the client's post-hook: the hook runs after the function, with its arguments,
-- and changes nothing it returns. A /reload (load()) starts from the double's own functions again.
local hooked, hookFails = {}, 0
-- refuseHook[name]: the client refuses a hook on that name every time (the hypothesis for the Accept button's
-- C_SecureTransfer.TakeMailMoney: Blizzard_SecureTransferUI's .toc says `UseSecureEnvironment: 1`; plan/06 L19)
local refuseHook = {}
hooksecurefunc = function(t, name, fn)
  if type(t) == "string" then t, name, fn = _G, t, name end
  if refuseHook[name] then error("hooksecurefunc(): the test refused " .. tostring(name) .. " (secure)", 2) end
  if hookFails > 0 then   -- a test makes the next registrations fail
    hookFails = hookFails - 1
    error("hooksecurefunc(): the test refused " .. tostring(name), 2)
  end
  local orig = t[name]
  if type(orig) ~= "function" then error("hooksecurefunc(): " .. tostring(name) .. " is not a function", 2) end
  hooked[#hooked + 1] = { t, name, rawget(t, name) }
  rawset(t, name, function(...)
    local r = pack(orig(...))
    fn(...)
    return unpack(r, 1, r.n)
  end)
end
GetInboxInvoiceInfo = checked("GetInboxInvoiceInfo", function(i)   -- an invoice: the auction house's mail
  if inbox[i].invoice then return "seller", "Item", "Someone", 0, 0, 0, 0, 0, 0, 0, 1, false end
end)
-- inbox[i].attachments: { [slot] = id } in place of slot 1's `attach or id`; attachRaises: every read of it raises.
GetInboxItem = checked("GetInboxItem", function(i, a)   -- an attachment: as the client's mail frame reads it
  local m = inbox[i]
  if m.attachRaises then error("the client raised") end
  if m.attachments then
    if m.attachments[a] then return nil, m.attachments[a], nil, m.count or 1, nil, true, false end
    return
  end
  if a == 1 and (m.attach or m.id) then return nil, m.attach or m.id, nil, m.count or 1, nil, true, false end
end)
GetPhysicalScreenSize = checked("GetPhysicalScreenSize", function() return 1920, 1080 end)
-- Blizzard_ObjectAPI's ItemLocation (U5): a UI mixin, not in the generated documentation.
ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bagID = bag, slotIndex = slot } end }
AUCTION_DURATION_ONE, AUCTION_DURATION_TWO, AUCTION_DURATION_THREE = "Short text", "Medium text", "Long text"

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

local inboxSilent = false   -- 0.4.23: true: a MAIL_SHOW brings no MAIL_INBOX_UPDATE (the client has not sent the inbox)
local f
fire = function(event, ...)   -- the client delivers a documented event to a frame that registered it
  local payload = eventPayload(event)
  if not payload then error("fixture: the client documents no event " .. event, 0) end
  local n = select("#", ...)
  if n > #payload then error(("fixture: %s: %d values, the client sends %d"):format(event, n, #payload), 0) end
  local a = { ... }
  for i, s in ipairs(payload) do conform(event, s, a[i]) end
  -- the server charges a commodity purchase when it succeeds: the quote's total unless ah.paid says what it took (the
  -- live 12 Dec 2026 upto buy was quoted 9300 and took 8500); ah.paidLate: the purse falls later, at a PLAYER_MONEY the
  -- case fires itself (the order of the two is not known, so each case says it)
  if event == "COMMODITY_PRICE_UPDATED" then ah.quoted = a[2] end
  if event == "COMMODITY_PURCHASE_SUCCEEDED" and not ah.paidLate then
    money = money - (ah.paid or ah.quoted or 0)
  end
  if f then
    inEvent = event
    for _, fr in ipairs(frames) do   -- every frame that registered it, in the order they did
      if fr.events[event] then run(fr.scripts.OnEvent, fr, event, ...) end
    end
    inEvent = nil
  end
  if event == "MAIL_SHOW" and not inboxSilent then fire("MAIL_INBOX_UPDATE") end   -- the client sends the inbox on open
end
local function copy(v)   -- the client writes HelloTradeDB out and reads it back on a reload
  if type(v) ~= "table" then return v end
  local t = {}
  for k, x in pairs(v) do t[k] = copy(x) end
  return t
end
local function load()   -- the client loads the addon: on a /reload, all but HelloTradeDB is new
  frames, timers, SlashCmdList, HelloTrade, HelloTradeDB = {}, {}, {}, nil, copy(HelloTradeDB)
  for i = #hooked, 1, -1 do rawset(hooked[i][1], hooked[i][2], hooked[i][3]) end
  hooked = {}   -- hookFails stays: a test can make a load's hooks fail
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
  money, free, pending, inbox, bags, calls, found, refuses, tiers, totals = 100000, 12, false, {}, {}, {}, {}, {}, {}, {}
  inboxSilent = false
  mouseUnit, tip, secret, combat = false, { shown = false }, false, false
  ah = { copper = true, ready = true, deposit = 60, valid = true, status = 2, needs = false, during = {}, owned = {},
    full = true, canCancel = true, cost = 0 }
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
  inboxSilent = true   -- 0.4.23: only MAIL_SHOW here, not the update the double sends after it
  fire("MAIL_SHOW")
  inboxSilent = false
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
    "SECURE_TRANSFER_CONFIRM_TAKE_MAIL_MONEY", "SECURE_TRANSFER_CANCEL", "UI_ERROR_MESSAGE" }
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
local function moneyMsgs(s)   -- a seq's money messages as "money/sender", in order
  local out = {}
  for _, m in ipairs(HelloTrade.messages) do
    if m.seq == s and m.kind == "mail taken" and m.money > 0 then out[#out + 1] = m.money .. "/" .. m.sender end
  end
  return table.concat(out, " ")
end
do
  local s = mailing(3)
  inbox[3].id, inbox[3].count, inbox[3].items, inbox[3].player = 17, 4, 1, true
  advance(0.39)
  check("mail: nothing before the first tick", #calls == 0 and res(s) == "pending")
  advance(0.01)
  check("mail takes the last mail first", calls[1] == "loot 3")
  advance(0.4)
  check("mail waits while the dialog shows: no next take", #calls == 1)
  acceptGold()
  advance(0.4)
  local m = msg("mail taken", s)
  check("then the mail's money by its header, item 0, sender kind 2 (a player), once the mail is gone",
    m.item == 0 and m.count == 0 and m.money == 300 and m.sender == 2 and calls[2] == "loot 2")
  local it   -- 0.4.20: the next take's invoice can follow it, so it is found by its item, not its place
  for _, x in ipairs(HelloTrade.messages) do if x.kind == "mail taken" and x.item == 17 then it = x end end
  check("mail taken: the item by the bag change, with the sender kind (2 a player)",
    it and it.count == 4 and it.sender == 2)
  advance(0.4)
  check("mail taken: an invoice's money by its header, sender kind 1", moneyMsgs(s) == "300/2 200/1" and calls[3] == "loot 1")
  advance(0.4)
  local r = msg("result", s)
  check("an empty inbox stops it: ok, with what was taken and the purse's change",
    res(s) == "ok" and r.taken == 3 and r.money == 600 and moneyMsgs(s) == "300/2 200/1 100/1")
end
do   -- live, 3 Dec 2026: a sale's money reached GetMoney() after the client's mail command had ended
  local s = mailing(2)
  inbox[1].late, inbox[2].late = 3, 0.2
  advance(1.2)
  local r = msg("result", s)
  check("money that reaches the purse late: each mail's money by its header all the same, then ok",
    moneyMsgs(s) == "200/1 100/1" and res(s) == "ok" and msg("mail taken", s).n < r.n)
  check("... the result's money is the purse's change so far", r.money == 200)
end
do
  local s = mailing(2)
  inbox[2].keeps = true   -- the client leaves the money in the mail
  advance(5.2)
  check("a mail that keeps its money: no money message; the next take waits up to 5 s", #calls == 1 and moneyMsgs(s) == "")
  advance(0.4)
  check("... then noanswer (0.4.37: a take with no effect), no next take; that money is never reported",
    res(s) == "noanswer" and #calls == 1 and moneyMsgs(s) == "")
end
do
  local s = mailing(2)
  inbox[2].player = true
  advance(0.4)
  fire("SECURE_TRANSFER_CANCEL")
  advance(5.2)
  check("a cancelled Accept dialog: the gold stays in its mail, no money message", moneyMsgs(s) == "")
  advance(0.8)
  check("... the next mail after 5 s", calls[2] == "loot 1" and res(s) == "ok" and moneyMsgs(s) == "100/1")
end
do
  local s = mailing(2)
  advance(0.4)
  local c = ht("cancel")
  check("a cancel right after a take: that mail's money under its own seq, before cancelled",
    moneyMsgs(s) == "200/1" and res(s) == "cancelled" and res(c) == "cancelled")
  local s2 = mailing(1)
  advance(0.8)
  check("... and the next mail command reports only its own", moneyMsgs(s2) == "100/1" and res(s2) == "ok")
end
do
  local s = mailing(2)
  advance(0.4)
  fire("MAIL_CLOSED")
  advance(0.4)
  check("a closed mailbox right after a take: closed, no money message (the inbox is not shown)",
    res(s) == "closed" and moneyMsgs(s) == "")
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
  inbox[3].player = true   -- a player's gold: its take opens the dialog, inside the call (0.4.3)
  advance(0.4)
  check("the mail-money dialog: the flag with the running mail's seq", S().mailMoney and S().mailSeq == s)
  advance(2)
  check("mail waits while the dialog shows", #calls == 1)
  money = money + 300   -- other money (a late sale's) changes nothing for the dialog (0.4.3)
  fire("PLAYER_MONEY")
  check("money arriving does not clear the flag", S().mailMoney == true and S().mailSeq == s)
  acceptGold()
  check("the Accept's call clears the flag", S().mailMoney == false and S().mailSeq == 0)
  advance(0.4)
  check("and the mail goes on", calls[2] == "loot 2")
  fire("SECURE_TRANSFER_CONFIRM_TAKE_MAIL_MONEY")   -- a dialog no take of this mail opened (a person's)
  check("a dialog this mail's take did not open: seq 0", S().mailMoney and S().mailSeq == 0)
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
  inbox[1].player = true
  advance(0.4)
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
  check("a queued message dropped: nothing waits, so no wedge after 20 s", S().channel == "ok")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED")
  fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
  advance(20.1)
  check("a queued message, then the channel ready: nothing waits, so no wedge after 20 s", S().channel == "ok")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED")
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
  advance(1)
  acceptGold()   -- the app clicks Accept: the gold arrives
  advance(0.8)
  check("mail: the player's gold counts once its dialog is accepted", res(s) == "ok" and msg("result", s).money == 600)
  reset()
  fire("MAIL_SHOW")
  inbox = { { money = 100 }, { money = 500, player = true } }
  s = ht("mail")
  advance(0.4)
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

-- 13. A response ends the sent-without-response wait and starts a waiting queue's 20 s again (section 9, as amended
-- in #462); a quote past its 10 s is never confirmed.
reset()
do
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED")
  advance(15)
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED")
  advance(19.9)
  check("a response while a message is queued: its 20 s start again (ok 19.9 s after the response)",
    S().channel == "ok")
  advance(0.2)
  check("a queued message still not sent 20 s after the response: wedged", S().channel == "wedged")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED")
  check("once it is sent and answered: ok", S().channel == "ok")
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
  if r.format >= 2 then r.listId, r.listChunks = u(4), u(2) end
  if r.format >= 3 then r.gossip = u(1) end   -- 0.4.43: the gossip byte
  if r.format >= 4 then r.panels = u(1) end   -- 0.4.45: the panels byte
  for _ = 1, u(1) do
    local m = { n = u(2), kind = u(1), body = {} }
    local stop = p + u(1)
    while p < stop do m.body[#m.body + 1] = var() end
    r.messages[#r.messages + 1] = m
  end
  local at = p
  if r.format >= 2 then r.stream = u(1) end
  r.index, r.length = u(2), u(2)
  if r.index ~= 65535 then
    r.data = { unpack(bytes, p, p + r.length - 1) }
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
    r and r.finder == "42170635" and r.bits == 9 and r.format == 4 and r.checkOk)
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
  -- 0.4.48: the last result stays. Live, 22 Dec 2026, 16:20: the reader had no capture for 1.5 s, so it never saw the 3
  -- frames with a buy's units and total; the header said only "ok".
  local function frames(n, kind, s)   -- how many of the next n frames carry it, and whether the last one does
    local had, last = 0, false
    for _ = 1, n do last = #kinds(frameNow(), kind, s) > 0; had = had + (last and 1 or 0) end
    return had, last
  end
  check("the last result stays in every frame", frames(30, 1, p) == 30)
  local again = kinds(frameNow(), 1, p)[1]
  check("... with its own number each time", again and again.n == m.n)
  local q = ht("ping")
  local both = frameNow()
  -- 0.4.49: the messages before it stay too, while the newest ones fit in 128 bytes. Live, 23 Dec 2026, 06:22: the reader
  -- had no capture for 1.48 s, so it got a price read's result and never its price, the message just before it.
  check("... with a newer one behind it, both stay", #kinds(both, 1, p) == 1 and #kinds(both, 1, q) == 1
    and frames(30, 1, p) == 30 and frames(30, 1, q) == 30)
  local h = HelloTrade.messages   -- a hover is state, not an event: it goes after 3 frames and pushes no message out
  h[#h + 1] = { kind = "hover", n = h[#h].n + 0.5, seq = 0, what = 0, text = "" }
  local had, last = frames(5, 14)
  check("... a hover has its 3 frames, then goes", had == 3 and not last and #kinds(frameNow(), 1, q) == 1)
  fire("AUCTION_HOUSE_SHOW")
  local s = ht("buy 1 3 10")
  frameNow()
  fire("COMMODITY_PRICE_UPDATED", 10, 30)
  fire("COMMODITY_PURCHASE_SUCCEEDED")
  advance(2)   -- no frame read for 2 s, over the quote and the result
  r = readArea()
  local quote = kinds(r, 2, s)[1]
  m = nil
  for _, x in ipairs(kinds(r, 1, s)) do if x.body[2] == 1 then m = x end end
  check("a gap of 2 s at a buy's end: the first good frame after it has the units and the total", m and m.body[3] == 3 and m.body[4] == 30)
  check("... and the quote that came before them", quote and quote.n < m.n)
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
  local pings = {}
  for i = 1, 20 do pings[i] = ht("ping") end
  local shown = 0   -- the frames in a row that carry all 20 (over the reserve: no chunk)
  repeat
    r = frameNow()
    local all = #kinds(r, 1, pings[1]) == 1 and #kinds(r, 1, pings[20]) == 1
    if all then
      shown = shown + 1
      if shown == 1 then
        check("messages over the 128-byte reserve: no chunk in that frame", #r.messages >= 20 and r.index == 65535 and r.checkOk)
      end
    end
  until not all or shown > 50
  check("each of them has 10 frames (1 s at least), the reserve or not", shown == 10)
  check("the chunk comes back once the messages have shown", r.index == 0 and r.chunkOk)
  local bytes = 0
  for _, m in ipairs(r.messages) do bytes = bytes + 4 + #m.body end   -- at least: number, kind, length, a byte a value
  check("... beside the newest messages, as many as the reserve holds: the oldest went",
    bytes <= 128 and #kinds(r, 1, pings[20]) == 1 and #kinds(r, 1, pings[15]) == 1 and #kinds(r, 1, pings[1]) == 0)
  for _ = 1, 30 do r = frameNow() end
  check("... and both stay so", r.index == 0 and #kinds(r, 1, pings[15]) == 1)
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
  for _ = 1, 12 do if #kinds(frameNow(), 1, late) > 0 then inFrames = inFrames + 1 end end
  check("a result given late in the tail is a message in 10 frames (1 s at least)", inFrames == 10)
  advance(0.7)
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
  -- 0.4.36: inside the open's 30 s window the event is an `open` line (tests/hellotrade_openlog_test.lua), never `L1`
  check("gear off: the channel is not traced", table.concat(HelloTradeDB.log, "\n", n1 + 1):find("L1 ", 1, true) == nil)
  check("gear takes on or off only", res(ht("gear")) == "bad" and res(ht("gear maybe")) == "bad")
  ht("gear on")
  load()
  check("a reload turns gear off (never saved)", HelloTrade.GEAR == false)
end

-- 17. post, owned and unpost (docs/specs/414.md section 14, Amendment 1; plan/06 task 8).
local function posting()   -- mode on, the house open, 20 of item 2589 in bag 0, slot 2
  reset()
  fire("AUCTION_HOUSE_SHOW")
  bags[0] = { [2] = item(2589, 20) }
  calls, restrictedCalls = {}, 0
end
local function last(kind) return msg(kind) end
local function why(s) local m = msg("not done", s); return m and m.why end
local function row(id, itemId, qty, price, left, status)   -- an OwnedAuctionInfo as the client gives it
  return { auctionID = id, itemKey = key(itemId), quantity = qty, buyoutAmount = price, timeLeft = left,
    status = status or 0 }
end
local function snap() return HelloTrade.state.owned end

check("L8: HelloTrade logs AUCTION_DURATION_ONE, _TWO and _THREE at load",
  table.concat(HelloTradeDB.log, "\n"):find("durations: 1 Short text, 2 Medium text, 3 Long text", 1, true) ~= nil)
check("HelloTrade registers the events of section 14", f.events.AUCTION_HOUSE_AUCTION_CREATED and f.events.AUCTION_CANCELED
  and f.events.AUCTION_HOUSE_POST_ERROR and f.events.AUCTION_HOUSE_POST_WARNING and f.events.OWNED_AUCTIONS_UPDATED
  and f.events.AUCTION_HOUSE_AUCTIONS_EXPIRED)

-- 14.3 Numbers and post's step 1 (the arguments), before anything else.
posting()
do
  local bad = { "post", "post 2589 2 1500", "post 2589 2 1500 3 9", "post 2589 2 1500 4", "post 2589 2 1500 0",
    "post 0 2 1500 3", "post 2589 0 1500 3", "post 2589 2 0 3", "post 2589 2 1.5 3", "post 2589 2 x 3",
    "post 2589 2 -1 3", "post 2589 2 1234567890123456 3", "post 1234567890123456 1 100 1", "owned 1 2", "owned x",
    "owned 0", "owned 4294967296", "owned 1234567890123456", "unpost", "unpost 0", "unpost x", "unpost 1 2",
    "unpost 1234567890123456" }
  local all = true
  for _, line in ipairs(bad) do
    local s = ht(line)
    if res(s) ~= "bad" then all = false; out("  not bad: " .. line .. " -> " .. tostring(res(s))) end
  end
  check("post, owned and unpost: bad arguments (16 digits, owned above 2^32 - 1 too) answer bad and call nothing",
    all and #calls == 0)
  ah.deposit = 10 ^ 9
  local s = ht("post 2589 2 123456789012345 3")
  check("15 digits are a number (this one then meets the deposit check: money)", res(s) == "money" and #calls == 1)
  ah.deposit, ah.copper = 61, false
  calls = {}
  s = ht("post 2589 2 1550 3")
  check("no copper values: a price that is not whole silver is bad, never rounded; nothing called",
    res(s) == "bad" and #calls == 0)
  s = ht("post 2589 2 1500 3")
  check("no copper values: whole silver posts; the deposit 61 is rounded up to 100 in its message",
    res(s) == "pending" and last("deposit").deposit == 100 and calls[2] == "post 0:2 3 2 1500")
  fire("AUCTION_HOUSE_AUCTION_CREATED", 5)
end

-- post's step 2 (the needs), in order: closed, busy, wedged, then the throttled channel (busy).
posting()
do
  fire("AUCTION_HOUSE_CLOSED")
  check("post with the house closed: closed", res(ht("post 2589 2 1500 3")) == "closed")
  fire("AUCTION_HOUSE_SHOW")
  local b = ht("buy 1 1 10")
  check("post while a command runs: busy", res(ht("post 2589 2 1500 3")) == "busy")
  fire("COMMODITY_PRICE_UNAVAILABLE")
  check("the buy ended", res(b) == "failed")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
  check("a throttled message (anyone's) waits for its response: post, owned and unpost answer busy",
    res(ht("post 2589 2 1500 3")) == "busy" and res(ht("owned")) == "busy" and res(ht("unpost 5")) == "busy")
  advance(21)
  check("the channel wedged: wedged (before the throttled check)", res(ht("post 2589 2 1500 3")) == "wedged"
    and res(ht("owned")) == "wedged" and res(ht("unpost 5")) == "wedged")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED")
  check("a queued message: busy", res(ht("post 2589 2 1500 3")) == "busy")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")   -- the queue empty, no message waits for its response
  ah.ready = false
  check("IsThrottledMessageSystemReady() false: post answers busy", res(ht("post 2589 2 1500 3")) == "busy")
  ah.ready = true
  check("none of these called the client's post or deposit", count("^post") == 0 and count("^deposit") == 0)
end

-- post's steps 3 and 4: each check in order; the first that fails gives refused and its why.
posting()
do
  bags[0] = { [1] = item(7, 5), [2] = item(2589, 20) }
  bags[0][2].isLocked = true
  ah.postCount, ah.valid, ah.status, ah.deposit = 1, false, 0, nil
  local s = ht("post 2589 2 1500 3")
  check("why 1: the only slot of the item is locked (no slot)", res(s) == "refused" and why(s) == 1
    and msg("not done", s).verb == 1 and msg("not done", s).id == 2589 and msg("not done", s).error == 0)
  bags[0][2].isLocked = false
  s = ht("post 2589 2 1500 3")
  check("why 1: GetAvailablePostCount below the quantity", res(s) == "refused" and why(s) == 1)
  ah.postCount = nil
  s = ht("post 2589 2 1500 3")
  check("why 2: the client will not sell it (IsSellItemValid, before the commodity check)",
    res(s) == "refused" and why(s) == 2)
  ah.valid = true
  s = ht("post 2589 2 1500 3")
  check("why 3: neither a commodity nor an item (status 0; an item posts, 15.10)", res(s) == "refused" and why(s) == 3)
  ah.status = 2
  s = ht("post 2589 2 1500 3")
  check("why 5: no deposit figure; no deposit message", res(s) == "refused" and why(s) == 5 and msg("deposit", s) == nil)
  ah.deposit = 100001
  s = ht("post 2589 2 1500 3")
  local d = msg("deposit", s)
  check("money: the deposit above the purse, after its deposit message (the bags' count of the item)",
    res(s) == "money" and d and d.deposit == 100001 and d.bags == 20 and d.item == 2589 and d.qty == 2
    and d.unit == 1500 and d.duration == 3)
  check("no post was called, and no posted message, for any of them", count("^post") == 0 and msg("posted") == nil
    and restrictedCalls == 0)
  ah.deposit = 60
  bags[1] = { [3] = item(2589, 4) }
  s = ht("post 2589 2 1500 3")
  check("all checks pass: PostCommodity from the first unlocked slot, at exactly the price named",
    res(s) == "pending" and calls[#calls] == "post 0:2 3 2 1500" and S().inflight == "post")
  check("the deposit message: the bags' count over bags 0 to 5", msg("deposit", s).bags == 24)
end

-- post's step 5: the answers, the results and the posted message after every call.
posting()
do
  local s = ht("post 2589 2 1500 3")
  check("a post: pending, request 5 in flight", res(s) == "pending" and S().inflight == "post")
  check("another command while it runs: busy", res(ht("owned")) == "busy")
  money = money - 60
  bags[0][2] = item(2589, 18)
  fire("AUCTION_HOUSE_AUCTION_CREATED", 777)
  local p = msg("posted", s)
  check("AUCTION_HOUSE_AUCTION_CREATED: ok; posted: item, quantity, price, duration, result, auction id",
    res(s) == "ok" and p and p.item == 2589 and p.qty == 2 and p.unit == 1500 and p.duration == 3 and p.result == "ok"
    and p.auction == 777)
  check("posted: bags 20 at the call, 18 at the end, the purse 60 lower; own calls 1, sends 0 (a call that sent nothing)",
    p.bagsCall == 20 and p.bagsEnd == 18 and p.fall == 60 and p.own == 1 and p.sends == 0)
  check("the request is no longer in flight", S().inflight == nil)
  fire("AUCTION_HOUSE_AUCTION_CREATED", 778)
  check("a later AUCTION_HOUSE_AUCTION_CREATED is raw and ends nothing", msg("event").event == "AUCTION_HOUSE_AUCTION_CREATED"
    and #(function() local n = {} for _, m in ipairs(HelloTrade.messages) do if m.kind == "posted" then n[#n + 1] = m end end return n end)() == 1)

  s = ht("post 2589 2 1500 3")
  money = money + 5   -- money from elsewhere: the purse did not fall
  fire("AUCTION_HOUSE_SHOW_ERROR", 12)
  check("AUCTION_HOUSE_SHOW_ERROR: failed; not done why 8 with the error + 1; posted failed, purse fall 0",
    res(s) == "failed" and why(s) == 8 and msg("not done", s).error == 13 and msg("posted", s).result == "failed"
    and msg("posted", s).fall == 0)
  s = ht("post 2589 2 1500 3")
  fire("AUCTION_HOUSE_POST_ERROR")
  check("AUCTION_HOUSE_POST_ERROR: failed; not done why 8, error 255; posted", res(s) == "failed" and why(s) == 8
    and msg("not done", s).error == 255 and msg("posted", s).result == "failed")
  s = ht("post 2589 2 1500 3")
  advance(9.9)
  check("no answer for 9.9 s: still pending", res(s) == "pending")
  advance(0.2)
  check("no answer in 10 s: noanswer; posted noanswer", res(s) == "noanswer" and msg("posted", s).result == "noanswer"
    and S().inflight == nil)

  ah.needs = true
  s = ht("post 2589 2 1500 3")
  check("PostCommodity returns true (a confirmation asked): refused, why 4; never confirmed; posted refused",
    res(s) == "refused" and why(s) == 4 and msg("posted", s).result == "refused" and S().inflight == nil)
  fire("AUCTION_HOUSE_POST_WARNING")
  check("a POST_WARNING that follows is raw", msg("event").event == "AUCTION_HOUSE_POST_WARNING" and res(s) == "refused")
  ah.during = { { "AUCTION_HOUSE_AUCTION_CREATED", 790 } }
  s = ht("post 2589 2 1500 3")
  check("true returned, but an answer came during the call: the answer settles it (ok)", res(s) == "ok"
    and why(s) == nil and msg("posted", s).auction == 790)
  ah.needs = false
  ah.during, ah.spend = { { "AUCTION_HOUSE_AUCTION_CREATED", 791 } }, 60   -- the purse falls after the event, in the call
  s = ht("post 2589 2 1500 3")
  ah.spend = nil
  check("an answer during the restricted call is held and settled after it: ok, the header and the window too",
    res(s) == "ok" and S().result == "ok" and S().seq == s and HelloTradeDB.seen.result[s] == "ok"
    and msg("posted", s).auction == 791 and S().inflight == nil)
  check("the held answer is settled only when the call returns: posted sees the purse fall made later in the call",
    msg("posted", s).fall == 60)
  ah.during = { { "AUCTION_HOUSE_SHOW_ERROR", 0 } }
  s = ht("post 2589 2 1500 3")
  check("an error during the call: failed after it, error 1", res(s) == "failed" and msg("not done", s).error == 1)
  ah.during = {}
  check("ConfirmPostCommodity is never called; every price passed was the one named", #violations == 0
    and count("^post 0:2 3 2 1500$") == count("^post"))
  ah.during = { { "AUCTION_HOUSE_AUCTION_CREATED", 793 } }
  s = ht("post 2589 2 1551 3")   -- copper values: a price not whole silver goes to the client as it is
  ah.during = {}
  check("with copper values, 1551 copper reaches PostCommodity unchanged (the raw number)", res(s) == "ok"
    and ah.unit == 1551)
  ah.during, ah.raise = { { "AUCTION_HOUSE_SHOW_ERROR", 0 } }, true
  local raised = ht("post 2589 2 1500 3")   -- an answer during the call, then the call raises
  ah.during, ah.raise = {}, nil
  local err = table.remove(errors)
  ah.during = { { "AUCTION_HOUSE_AUCTION_CREATED", 795 } }
  s = ht("post 2589 2 1500 3")
  ah.during = {}
  check("a call that raised: its error still raised, the answer held during it settled (failed); the next post's " ..
    "result comes only from its own events (ok, auction 795)", err and err:find("raised") and res(raised) == "failed"
    and res(s) == "ok" and msg("posted", s).auction == 795)
  ah.raise = true
  local alone = ht("post 2589 2 1500 3")   -- the call raises with no answer during it
  ah.raise = nil
  err = table.remove(errors)
  local before = msg("event")
  fire("AUCTION_HOUSE_POST_WARNING")
  local warned = msg("event")
  warned = warned ~= before and warned
  fire("AUCTION_HOUSE_AUCTION_CREATED", 796)
  check("after a raised call unwinds, events take the normal path: POST_WARNING raw, AUCTION_CREATED ends it ok",
    err and err:find("raised") and warned and warned.event == "AUCTION_HOUSE_POST_WARNING" and res(alone) == "ok"
    and msg("posted", alone).auction == 796)
end

-- Section 8's lifecycle: a post or unpost sent.
posting()
do
  local s = ht("post 2589 2 1500 3")
  local c = ht("cancel")
  check("cancel while a post is sent: late; the post still runs", res(c) == "late" and res(s) == "pending"
    and S().inflight == "post")
  fire("AUCTION_HOUSE_AUCTION_CREATED", 800)
  check("its own result follows (ok), with posted", res(s) == "ok" and msg("posted", s).result == "ok")
  s = ht("post 2589 2 1500 3")
  local off = ht("mode off")
  check("mode off while a post is sent: mode is off; the post still runs", res(off) == "ok" and S().mode == false
    and res(s) == "pending")
  advance(10.1)
  check("its own result follows after mode off (noanswer), with posted", res(s) == "noanswer"
    and msg("posted", s).result == "noanswer")
  ht("mode on")
  s = ht("post 2589 2 1500 3")
  calls = {}
  load()
  check("a reload while a post is sent: no result; the seq stays pending", S().seq == s and S().result == "pending"
    and HelloTradeDB.seen.result[s] == "pending")
  fire("AUCTION_HOUSE_SHOW")
  slash(s .. " post 2589 2 1500 3")
  check("the same seq again after the reload is answered pending and not sent again", res(s) == "pending" and #calls == 0)
  fire("AUCTION_HOUSE_AUCTION_CREATED", 801)
  check("an answer after the reload is raw", msg("event").event == "AUCTION_HOUSE_AUCTION_CREATED")
end

-- owned: passive snapshots; the command ends only at its 10 s.
posting()
do
  ah.owned = { row(900, 2589, 2, 3000, 3), row(901, 2592, 1, nil, nil, 1) }
  fire("OWNED_AUCTIONS_UPDATED")
  local o = snap()
  check("an update with no command: a passive snapshot (seq 0, item 0, bag count 0)", o and o.seq == 0 and o.item == 0
    and o.bags == 0 and o.count == 2 and o.full and o.missing == 0)
  check("its rows: auction id, item id, quantity, price (nil: 0), time left (nil: 255), status",
    o.rows[1].auction == 900 and o.rows[1].item == 2589 and o.rows[1].qty == 2 and o.rows[1].price == 3000
    and o.rows[1].left == 3 and o.rows[2].price == 0 and o.rows[2].left == 255 and o.rows[2].status == 1)
  local s = ht("owned 2589")
  check("owned: QueryOwnedAuctions once with the price sort, pending, request 6", res(s) == "pending"
    and calls[#calls] == "query 0 false 1" and count("^query") == 1
    and S().inflight == "owned" and restrictedCalls == 0)
  advance(2)
  fire("OWNED_AUCTIONS_UPDATED")
  check("an update while it runs: a passive snapshot; owned does not end", snap().seq == 0 and res(s) == "pending"
    and S().inflight == "owned")
  check("another command meanwhile: busy", res(ht("unpost 900")) == "busy")
  advance(7.9)
  check("still pending at 9.9 s", res(s) == "pending")
  bags[0][2] = item(2589, 17)
  advance(0.2)
  o = snap()
  check("at its 10 s: ok and the command's snapshot (its seq, the item, its bag count now)", res(s) == "ok"
    and o.seq == s and o.item == 2589 and o.bags == 17 and S().inflight == nil)
  local before = snap()
  fire("OWNED_AUCTIONS_UPDATED")
  s = ht("owned")
  advance(10.1)
  check("no update after the call (one came before it): noanswer, and no snapshot of its own",
    res(s) == "noanswer" and snap() ~= before and snap().seq == 0)
  s = ht("owned")
  local c = ht("cancel")
  check("cancel: cancelled; the request stays in flight (busy for others)", res(c) == "cancelled"
    and res(s) == "cancelled" and S().inflight == "owned" and res(ht("owned")) == "busy")
  fire("OWNED_AUCTIONS_UPDATED")
  check("an update after the cancel: a passive snapshot", snap().seq == 0)
  local n = #HelloTrade.messages
  advance(10.1)
  local again = false
  for i = n + 1, #HelloTrade.messages do
    local m = HelloTrade.messages[i]
    again = again or (m.kind == "result" and m.seq == s)
  end
  check("at its 10 s: no second result, no snapshot of its own; the request slot is free",
    not again and snap().seq == 0 and S().inflight == nil)
  s = ht("owned")
  ht("mode off")
  check("mode off while owned runs: cancelled, then mode is off", res(s) == "cancelled" and S().mode == false)
  ht("mode on")
  advance(10.1)
  s = ht("owned")
  fire("OWNED_AUCTIONS_UPDATED")
  load()
  check("a reload while owned runs: no result; the snapshot is gone", S().result == "pending" and snap() == nil)
end

-- owned: missing and full.
posting()
do
  local rows = {}
  for i = 1, 1003 do rows[i] = row(1000 + i, 2589, 1, 100, 2) end
  rows[2] = nil
  rows[3] = row(2 ^ 32, 2589, 1, 100, 2)
  rows[4] = row(1004, 2589, 1, 2 ^ 48, 2)
  rows[5] = row(1005, 2 ^ 32, 1, 100, 2)
  rows[6] = row(1006, 2589, 2 ^ 32, 100, 2)
  rows[7] = row(2 ^ 32 - 1, 2589, 2 ^ 32 - 1, 2 ^ 48 - 1, 2)
  ah.owned, ah.num = rows, 1003
  fire("OWNED_AUCTIONS_UPDATED")
  local o = snap()
  check("missing: a nil row, ids, item ids and quantities above 2^32 - 1, a price above 2^48 - 1, the rows past 1,000",
    o.missing == 5 + 3 and o.count == 1000 - 5 and not o.full)
  check("the largest numbers kept: 2^32 - 1 and 2^48 - 1", o.rows[2].auction == 2 ^ 32 - 1 and o.rows[2].qty == 2 ^ 32 - 1
    and o.rows[2].price == 2 ^ 48 - 1)
  ah.owned, ah.num = { row(1, 2589, 1, 100, 2) }, nil
  ah.full = false
  fire("OWNED_AUCTIONS_UPDATED")
  check("HasFullOwnedAuctionResults() false: full 0 with missing 0", not snap().full and snap().missing == 0)
  ah.owned, ah.full = {}, true
  fire("OWNED_AUCTIONS_UPDATED")
  check("an empty list: count 0, full", snap().count == 0 and snap().full)
end

-- unpost.
posting()
do
  ah.canCancel = false
  local s = ht("unpost 900")
  ah.canCancel = true
  check("why 6 before why 7: no snapshot yet (CanCancelAuction not asked)", count("^cancancel") == 0 and why(s) == 6)
  check("why 6: no snapshot yet", res(s) == "refused" and why(s) == 6 and msg("not done", s).verb == 2
    and msg("not done", s).id == 900)
  ah.owned = { row(900, 2589, 2, 3000, 3), row(901, 2592, 1, 500, 2, 1) }
  fire("OWNED_AUCTIONS_UPDATED")
  s = ht("unpost 901")
  check("why 6: a sold auction (status 1)", res(s) == "refused" and why(s) == 6)
  s = ht("unpost 902")
  check("why 6: not in the newest snapshot", res(s) == "refused" and why(s) == 6)
  ah.canCancel = false
  s = ht("unpost 900")
  check("why 7: CanCancelAuction false", res(s) == "refused" and why(s) == 7)
  ah.canCancel, ah.cost = true, 100001
  s = ht("unpost 900")
  check("money: the cancel cost above the purse; no unposted message", res(s) == "money" and msg("unposted") == nil
    and count("^unpost") == 0)
  ah.cost = 40
  ah.during = { { "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT" } }
  s = ht("unpost 900")
  ah.during = {}
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED")
  check("unpost: CancelAuction(900) once in the slash command; pending; request 7", res(s) == "pending"
    and calls[#calls] == "unpost 900" and S().inflight == "unpost" and restrictedCalls == 1)
  -- #483: this client's AUCTION_CANCELED id is not the owned list's auction id (111 for 410303281, 3 Dec 2026)
  money = money - 40
  fire("AUCTION_CANCELED", 111)
  local u = msg("unposted", s)
  check("#483: AUCTION_CANCELED with another id while the unpost is in flight: ok; unposted: auction id, result, "
    .. "cancel cost, purse fall, sends, own calls",
    res(s) == "ok" and u and u.auction == 900 and u.result == "ok" and u.cost == 40 and u.fall == 40 and u.sends == 1
    and u.own == 1)
  check("#483: the event's id goes to the log", table.concat(HelloTradeDB.log, "\n"):find("unpost 900: AUCTION_CANCELED 111", 1, true) ~= nil)
  ah.during, ah.spend = { { "AUCTION_CANCELED", 111 } }, 40   -- the purse falls after the event, in the call
  s = ht("unpost 900")
  check("an AUCTION_CANCELED during the call is held: ok after it", res(s) == "ok" and S().result == "ok"
    and msg("unposted", s).result == "ok")
  check("the held answer is settled only when CancelAuction returns: unposted sees the fall made later in the call",
    msg("unposted", s).fall == 40)
  ah.during, ah.spend = {}, nil
  s = ht("unpost 900")
  fire("AUCTION_HOUSE_SHOW_ERROR", 0)
  check("AUCTION_HOUSE_SHOW_ERROR: failed; not done verb 2, why 8, error 1; unposted failed", res(s) == "failed"
    and why(s) == 8 and msg("not done", s).verb == 2 and msg("not done", s).error == 1
    and msg("unposted", s).result == "failed")
  s = ht("unpost 900")
  local c = ht("cancel")
  advance(10.1)
  check("cancel while an unpost is sent: late; then noanswer at 10 s, unposted", res(c) == "late" and res(s) == "noanswer"
    and msg("unposted", s).result == "noanswer")
  fire("AUCTION_CANCELED", 0)   -- as during a buy on 2 Dec 2026 at 23:58:36
  check("#483: AUCTION_CANCELED with no unpost in flight: raw, ends nothing", msg("event").event == "AUCTION_CANCELED"
    and msg("event").a1 == 0 and res(s) == "noanswer" and S().inflight == nil)
end

-- 14.6: the window's counts (sends from any source, own calls), over each window and its retries.
posting()
do
  ah.owned = { row(900, 2589, 2, 3000, 3) }
  fire("OWNED_AUCTIONS_UPDATED")
  check("before any post or unpost: check of 0, sends 0, own calls 0", snap().checkOf == 0 and snap().sends == 0
    and snap().own == 0)
  ah.owned = { row(901, 2589, 1, 5000, nil) }
  ah.owned[1].timeLeftSeconds = 7140
  fire("OWNED_AUCTIONS_UPDATED")
  check("#483: the snapshot logs its first row's band and timeLeftSeconds (a fresh auction gave no band, 3 Dec 2026)",
    snap().count == 1 and table.concat(HelloTradeDB.log, "\n"):find("owned row 1: band nil, seconds 7140", 1, true) ~= nil)
  ah.owned = { row(900, 2589, 2, 3000, 3) }
  fire("OWNED_AUCTIONS_UPDATED")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")   -- another source, before the call: not in the window
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED")
  ah.during = { { "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT" } }   -- during the call
  local p = ht("post 2589 2 1500 3")
  ah.during = {}
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")   -- another source, after the call
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED")
  fire("AUCTION_HOUSE_AUCTION_CREATED", 950)
  local m = msg("posted", p)
  check("posted: sends 2 (during and after the call, not before), own calls 1", m.sends == 2 and m.own == 1)
  local o1 = ht("owned 2589")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
  fire("OWNED_AUCTIONS_UPDATED")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED")
  advance(10.1)
  local o = snap()
  check("the check: check of the post's seq; sends 3, own calls 2 (the post and the query), to this snapshot",
    res(o1) == "ok" and o.seq == o1 and o.checkOf == p and o.sends == 3 and o.own == 2)
  local o2 = ht("owned 2589")   -- a retry that sends nothing
  advance(10.1)
  check("a retry that sends nothing: noanswer; a passive update after it keeps the window (sends 3, own calls 3)",
    res(o2) == "noanswer" and (function() fire("OWNED_AUCTIONS_UPDATED"); return snap().checkOf == p and snap().sends == 3
      and snap().own == 3 end)())
  local b = ht("buy 1 1 10")
  fire("COMMODITY_PRICE_UPDATED", 10, 10)
  fire("COMMODITY_PURCHASE_SUCCEEDED")
  fire("OWNED_AUCTIONS_UPDATED")
  check("the requests of section 8 count as own calls too (a buy's start and confirm: 5)", res(b) == "ok"
    and snap().own == 5 and snap().checkOf == p)
  local u = ht("unpost 900")
  fire("AUCTION_CANCELED", 900)
  fire("OWNED_AUCTIONS_UPDATED")
  check("the next unpost opens a new window: check of its seq, sends 0, own calls 1", snap().checkOf == u
    and snap().sends == 0 and snap().own == 1 and msg("unposted", u).own == 1)
end

-- expired.
posting()
do
  local before = S().seq
  fire("AUCTION_HOUSE_AUCTIONS_EXPIRED", 777)
  local m = last("expired")
  check("AUCTION_HOUSE_AUCTIONS_EXPIRED: an expired message, seq 0, its auction id; no result", m and m.seq == 0
    and m.auction == 777 and S().seq == before)
end

-- The owned list and the new messages on the strip (format 2, 414-strip section 8, "The owned list").
HelloLinkDB = { size2 = 2, y = 0 }
do
  posting()
  local items = {}
  for id = 1, 300 do items[id] = "3," .. (100 + id) .. ",1;" .. (200 + id) .. ":2" end
  local real = HelloForeverDB
  HelloForeverDB = guard({ auction = guard({ v = 1, at = 1796000000, done = true, items = guard(items) }) })
  slash("strip squares 1000")
  local r = frameNow()
  check("format 4 (format 2's owned list, the gossip byte and the panels byte): list id 0 and no list chunks before a snapshot; scan chunks are stream 0",
    r.format == 4 and r.listId == 0 and r.listChunks == 0 and r.stream == 0 and r.chunkOk and r.checkOk)
  local rows = {}
  for i = 1, 150 do rows[i] = row(500000 + i, 2589, i, 100 * i, i % 4) end
  ah.owned = rows
  fire("OWNED_AUCTIONS_UPDATED")
  local streams, list = {}, {}
  for i = 1, 40 do
    r = frameNow()
    streams[i] = r.stream
    if r.stream == 1 then list[r.index] = r.data end
  end
  check("a new snapshot: list id 1, its chunks counted in the header", r.listId == 1 and r.listChunks == 2)
  -- one counter over the frames with a chunk (the scan's frame before took count 0): odd counts may carry the list
  check("the list takes the odd counts for its first three rounds (6 chunks), then one odd count in five",
    table.concat(streams, "", 1, 11) == "10101010101"
    and table.concat(streams, "", 12, 40) == "00000000010000000001000000000")
  -- the list read back from its two chunks
  local bytes = {}
  for i = 0, 1 do for _, b in ipairs(list[i]) do bytes[#bytes + 1] = b end end
  local p = 1
  local function u(n) local v = 0 for _ = 1, n do v = v * 256 + bytes[p]; p = p + 1 end return v end
  local function var() local v, m = 0, 1 repeat local x = bytes[p]; p = p + 1; v = v + x % 128 * m; m = m * 128 until x < 128 return v end
  local h = { seq = u(2), full = u(1), count = u(2), missing = u(2), checkOf = u(2), sends = u(1), own = u(1),
    item = var(), bags = var() }
  local ok = h.seq == 0 and h.full == 1 and h.count == 150 and h.missing == 0 and h.item == 0
  local n = 0
  while p <= #bytes do
    n = n + 1
    local a = { var(), var(), var(), var(), var(), var() }
    ok = ok and a[1] == 500000 + n and a[2] == 2589 and a[3] == n and a[4] == 100 * n and a[5] == n % 4 and a[6] == 0
  end
  check("the list's chunks read back: the head, then the 150 auctions whole, in the client's order", ok and n == 150)
  fire("OWNED_AUCTIONS_UPDATED")
  r = frameNow()
  check("another snapshot: list id 2, sent at once", r.listId == 2 and r.stream == 1 and r.index == 0)
  slash("strip bits 6")
  r = frameNow()
  local r2 = frameNow()
  check("a new geometry: a new list id (3), cut anew; its chunk 0 at the next odd count",
    r.listId == 3 and r.stream == 0 and r2.listId == 3 and r2.stream == 1 and r2.index == 0 and r2.chunkOk)
  slash("strip bits 9")
  frameNow()
  local s = ht("owned")
  r = frameNow()
  check("the header: request 6 while owned runs", r.request == 6)
  advance(9.8)
  fire("OWNED_AUCTIONS_UPDATED")   -- an update after the call: the command ends ok at its 10 s
  advance(0.2)
  check("owned ok: its snapshot (seq) is made", res(s) == "ok" and snap().seq == s)
  local cmdSnap = snap()
  fire("OWNED_AUCTIONS_UPDATED")   -- a passive update at once: it waits while the command's goes round three times
  -- The passive list active before it gives way at the end of the round it is in; then the command's list goes round
  -- three times (6 chunks); then the waiting passive one.
  local order, chunks, cmdId = {}, {}, nil
  for _ = 1, 40 do
    r = frameNow()
    if r.listId ~= order[#order] then order[#order + 1] = r.listId end
    if r.stream == 1 then
      chunks[r.listId] = (chunks[r.listId] or 0) + 1
      if r.index == 0 and r.data[1] * 256 + r.data[2] == s then cmdId = r.listId end
    end
  end
  check("a command's snapshot stays active three rounds (6 chunks), then the waiting passive one: list ids " ..
    table.concat(order, ","), cmdSnap ~= snap() and cmdId and chunks[cmdId] == 6 and order[#order] == cmdId + 1
    and order[#order - 1] == cmdId)
  advance(1)
  ht("unpost 1")
  r = frameNow()
  local nd = kinds(r, 11)[1]
  check("not done on the strip: kind 11, seq, verb 2, id, why 6, error 0; the result refused (16)",
    nd and nd.body[2] == 2 and nd.body[3] == 1 and nd.body[4] == 6 and nd.body[5] == 0 and r.lastResult == 16)
  ah.during = { { "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT" } }
  local pq = ht("post 2589 2 1500 3")
  r = frameNow()
  local dp = kinds(r, 8, pq)[1]
  check("deposit on the strip: kind 8, seq, item, quantity, unit price, duration, deposit, bag count; request 5",
    dp and table.concat(dp.body, " ") == pq .. " 2589 2 1500 3 60 20" and r.request == 5)
  fire("AUCTION_HOUSE_AUCTION_CREATED", 4242)
  r = frameNow()
  local pm = kinds(r, 9, pq)[1]
  check("posted on the strip: kind 9, its twelve fields", pm and table.concat(pm.body, " ") ==
    pq .. " 2589 2 1500 3 1 4242 20 20 0 1 1")
  fire("AUCTION_HOUSE_AUCTIONS_EXPIRED", 4242)
  r = frameNow()
  local ex = kinds(r, 12)[1]
  check("expired on the strip: kind 12, seq 0, auction id", ex and ex.body[1] == 0 and ex.body[2] == 4242)
  local session = HelloTradeDB.session
  load()
  ht("mode on")
  fire("OWNED_AUCTIONS_UPDATED")
  r = frameNow()
  check("a new session: the list id is 1 again", r.session == session % 65535 + 1 and r.listId == 1)
  HelloForeverDB = real
end
HelloLinkDB = nil

-- Review round 1 of #462: a verb ends at a space; a queued message keeps the channel busy after an earlier response;
-- a command's snapshot made by a late update is still drawn first.
posting()
do
  local a, b = ht("post2589 2 1500 3"), ht("buy1 1 10")
  slash("mode1")
  check("a verb ends at a space: `post2589 ...` and `buy1 ...` are bad and call nothing; so is `mode1`",
    res(a) == "bad" and res(b) == "bad" and S().seq == 0 and S().result == "bad" and #calls == 0)
end
posting()   -- the queue from a clean state: no command, no request in flight
do
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED")
  check("sent, queued, the first one's response: the queued message still waits (busy), the channel not wedged",
    res(ht("unpost 900")) == "busy" and res(ht("post 2589 2 1500 3")) == "busy" and res(ht("owned")) == "busy"
    and S().channel == "ok")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")   -- two queued, one dropped: the second still waits
  check("two queued, one dropped: the second still waits, so post, owned and unpost answer busy",
    res(ht("unpost 900")) == "busy" and res(ht("post 2589 2 1500 3")) == "busy" and res(ht("owned")) == "busy")
  advance(19.8)
  check("the second still waits: ok before 20 s from its queue", S().channel == "ok")
  advance(0.3)
  check("the second still waits 20 s after the queue began: wedged", S().channel == "wedged")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED")   -- two wait again
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED")
  check("two queued, one sent and answered: the other still waits, so post, owned and unpost answer busy",
    S().channel == "ok" and res(ht("unpost 900")) == "busy" and res(ht("post 2589 2 1500 3")) == "busy"
    and res(ht("owned")) == "busy")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED")
  local o = ht("owned")
  check("once it is sent and answered: owned runs", res(o) == "pending")
  advance(10.1)
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
  check("a queued message dropped no longer waits", res(ht("owned")) == "pending")
  advance(10.1)
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED")
  fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED")
  check("the channel ready again: nothing waits", res(ht("owned")) == "pending")
  advance(10.1)
end
HelloLinkDB = { size2 = 2, y = 0 }
do
  posting()
  ah.owned = { row(900, 2589, 2, 3000, 3) }
  local s = ht("owned")
  fire("OWNED_AUCTIONS_UPDATED")
  advance(9.99)
  now = now + 0.02   -- the 10 s have passed; the timer has not run yet
  fire("OWNED_AUCTIONS_UPDATED")   -- a late update: it ends owned (ok, the command's snapshot), then makes a passive one
  check("a late update: owned ends ok; the newest snapshot is the passive one", res(s) == "ok" and snap().seq == 0)
  local r = frameNow()
  local seqs = {}
  for _ = 1, 8 do
    if r.stream == 1 and r.index == 0 then seqs[#seqs + 1] = r.data[1] * 256 + r.data[2] end
    r = frameNow()
  end
  check("the strip draws the command's snapshot first (its seq in the list's head), the passive one after its three rounds",
    table.concat(seqs, ","):gsub("^" .. s .. ",", ""):gsub("^" .. s .. ",", "") == "0,0" and seqs[1] == s)
end
HelloLinkDB = nil

-- The rules decided after review round 2 of #462 (414-strip section 8, helloforever#465): two waiting places,
-- one for a command's snapshot and one for the newest passive one; the command's becomes active first, and a waiting
-- passive one made before it is dropped (helloforever#465). `newer`: passive updates come after the second command.
HelloLinkDB = { size2 = 2, y = 0 }
local function twoCommands(newer)
  posting()
  slash("strip squares 1000")
  slash("strip bits 6")   -- 520-byte chunks: a 1,000-auction list of about 25 chunks takes over 10 s for 3 rounds
  local rows = {}
  for i = 1, 1000 do rows[i] = row(3000000000 + i, 2589, 1000 + i, 100000 + i, 2) end
  ah.owned = rows
  local function ownedOk()
    local s = ht("owned")
    advance(9.8)
    fire("OWNED_AUCTIONS_UPDATED")
    advance(0.25)
    return s, res(s)
  end
  local heads, ids = {}, {}
  local function watch(frames)
    for _ = 1, frames do
      local r = frameNow()
      if r.listId ~= ids[#ids] then ids[#ids + 1] = r.listId end
      if r.stream == 1 and r.index == 0 then
        local h = r.data[1] * 256 + r.data[2]
        if h ~= heads[#heads] then heads[#heads + 1] = h end
      end
    end
  end
  local s1, r1 = ownedOk()
  local before = ht("owned")   -- the list active before it is still in its round: the command's snapshot waits
  check("owned while a command's snapshot waits (the active list is in its round): busy", res(before) == "busy")
  local listChunks
  for _ = 1, 60 do   -- the active list ends its round; the command's snapshot becomes active (its seq in chunk 0)
    local r = frameNow()
    if r.stream == 1 and r.index == 0 and r.data[1] * 256 + r.data[2] == s1 then listChunks = r.listChunks; break end
  end
  local s2, r2 = ownedOk()   -- the first command's snapshot still goes round (held); the second one's waits
  frameNow()
  local third = ht("owned")
  check("owned while the second command's snapshot waits behind the first: busy (one waits at most, none lost)",
    res(third) == "busy")
  if newer then
    fire("OWNED_AUCTIONS_UPDATED")   -- a passive update: it waits in its own place
    ah.owned = { row(1, 2589, 1, 100, 2), row(2, 2589, 1, 100, 2) }
    fire("OWNED_AUCTIONS_UPDATED")   -- a newer passive one: it replaces the older in that place
  end
  watch(400)
  if not newer then   -- the passive snapshot made during the second command (before its own) is dropped
    check("a passive snapshot made before the waiting command's is dropped when that one becomes active: heads " ..
      table.concat(heads, ","), table.concat(heads, ",") == s1 .. "," .. s2 and r2 == "ok"
      and readArea().listId == ids[#ids])
    advance(10.1)
    return
  end
  check("a long list (over 20 chunks) and two commands in a row: both ok", r1 == "ok" and r2 == "ok" and listChunks > 20)
  check("the second command's snapshot waits behind the first and is not erased by passive updates: heads " ..
    table.concat(heads, ","), table.concat(heads, ",") == s1 .. "," .. s2 .. ",0")
  check("then the newest passive snapshot, never the older waiting one: three list ids in turn",
    snap().count == 2 and readArea().listChunks == 1 and #ids >= 3 and ids[#ids] == ids[#ids - 1] + 1)
  local after = ht("owned")
  check("once no command's snapshot waits: owned runs", res(after) == "pending")
  advance(10.1)
end
twoCommands(true)
twoCommands(false)
HelloLinkDB = nil

-- A command's snapshot past its three rounds gives way at the end of the round it is in (helloforever#465). `extra`:
-- the chunks of the fourth round sent before a passive snapshot starts to wait; 0: between two rounds, so it takes
-- the place at once.
HelloLinkDB = { size2 = 2, y = 0 }
local function pastThree(extra)
  posting()
  local rows = {}
  for i = 1, 1000 do rows[i] = row(3000000000 + i, 2589, 1000 + i, 100000 + i, 2) end
  ah.owned = rows
  local s = ht("owned")
  advance(9.8)
  fire("OWNED_AUCTIONS_UPDATED")
  advance(0.25)
  local cmdId, n, sent, r
  for _ = 1, 400 do   -- the command's list: wait until it has sent three rounds and one chunk more
    r = frameNow()
    if r.stream == 1 and r.index == 0 and r.data[1] * 256 + r.data[2] == s then cmdId, n = r.listId, r.listChunks end
    if cmdId and r.stream == 1 and r.listId == cmdId then sent = (sent or 0) + 1 end
    if sent and sent == 3 * n + extra then break end
  end
  ah.owned = { row(1, 2589, 1, 100, 2) }
  fire("OWNED_AUCTIONS_UPDATED")   -- a passive snapshot now waits
  local after = {}
  for _ = 1, 400 do
    r = frameNow()
    if r.stream == 1 then after[#after + 1] = r.listId == cmdId and r.index or -1 end
    if after[#after] == -1 then break end
  end
  local want = {}
  if extra > 0 then for i = extra, n - 1 do want[#want + 1] = i end end   -- the rest of the round it is in
  want[#want + 1] = -1
  check("past its three rounds, a command's list ends the round it is in, then the waiting one (" .. n ..
    " chunks, " .. extra .. " sent of the fourth round): " ..
    table.concat(after, ","), res(s) == "ok" and n > 1 and table.concat(after, ",") == table.concat(want, ","))
  advance(1)
end
pastThree(1)
pastThree(0)
HelloLinkDB = nil

-- 414 section 14.3: the list id names the list the strip shows. It goes up by one each time a snapshot becomes
-- active; a snapshot replaced while it waits never takes an id.
HelloLinkDB = { size2 = 2, y = 0 }
do
  load()
  posting()
  ah.owned = { row(11, 2589, 1, 100, 2) }
  fire("OWNED_AUCTIONS_UPDATED")
  ah.owned = { row(11, 2589, 1, 100, 2), row(12, 2589, 1, 100, 2) }
  fire("OWNED_AUCTIONS_UPDATED")   -- before the first frame: it replaces the first, which never shows
  local r, count = frameNow(), nil
  local first = r.listId
  for _ = 1, 4 do   -- chunk 0 of the list (a scan chunk may come first)
    if r.stream == 1 and r.index == 0 then count = r.data[4] * 256 + r.data[5]; break end
    r = frameNow()
  end
  check("two passive updates before the first frame: the one shown has list id 1 (the newer, 2 auctions)",
    first == 1 and r.listId == 1 and count == 2)
  ah.owned = { row(13, 2589, 1, 100, 2) }
  fire("OWNED_AUCTIONS_UPDATED")
  local id
  for _ = 1, 10 do r = frameNow(); if r.listId ~= 1 then id = r.listId; break end end
  check("the next snapshot to become active has list id 2", id == 2)
end
HelloLinkDB = nil

-- 16. The whole run.
check("no restricted call outside a hardware event, no confirm outside the price event", #violations == 0)
check("at most one restricted call a command", maxRestricted == 1)
check("no addon error", #errors == 0)
check("HelloForeverDB is never written", dump(HelloForeverDB) == hfBefore)
check("the log is in HelloTradeDB and capped at 500 lines", #HelloTradeDB.log > 0 and #HelloTradeDB.log <= 500)
for _, v in ipairs(violations) do out("  " .. v) end

out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
