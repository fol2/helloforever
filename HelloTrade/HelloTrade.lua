-- HelloTrade (#414, docs/specs/414.md): buys auctions listed under their NPC sell price.
-- 1. While the auction house is open it reads HelloForever's scan (HelloForeverDB.auction, read
--    only) every 2 s. Each new complete scan, at most 300 s old, gives the candidates: per item,
--    the price levels under the NPC price, kept when their gain reaches the gate and the purse
--    pays them.
-- 2. The bound key (HELLOTRADE_BUY) runs one step a press. One request is in flight at a time. A commodity: start the purchase, then
--    confirm it only when the game's price still gives the gain; else cancel it. Gear (a single
--    listing): search the item, then buy out one listing under the NPC price a press.
-- 3. Every step is printed and kept in HelloTradeDB.log (500 lines at most).
-- HelloTrade presses no key: it acts only when its binding is pressed (docs/code-standards.md, rule 3).
local _, ns = ...
local TICK, FRESH, WAIT, KEY, LOG_MAX = 2, 300, 10, "F7", 500

BINDING_HEADER_HELLOTRADE = "HelloTrade"
BINDING_NAME_HELLOTRADE_BUY = "Buy step (start, confirm or buy out)"

local open, ticker, lastAt, scanAt = false, nil, nil, nil
local candidates = {}

-- HelloTradeDB with its defaults; read after the saved data has loaded.
local function db()
    if type(HelloTradeDB) ~= "table" then HelloTradeDB = {} end
    local d = HelloTradeDB
    if type(d.settings) ~= "table" then d.settings = {} end
    if type(d.settings.gate) ~= "number" then d.settings.gate = 200 end  -- copper of gain, at least
    if type(d.settings.keep) ~= "number" then d.settings.keep = 3000 end -- copper the purse keeps
    -- item ids never bought (owner, 30 Nov 2026): a vendor price the client still reports but the
    -- vendor no longer pays (Blinding Powder, 5530)
    if type(d.settings.ban) ~= "table" then d.settings.ban = { [5530] = true } end
    if type(d.log) ~= "table" then d.log = {} end
    return d
end

local function log(fmt, ...)
    local line = string.format(fmt, ...)
    print("|cff66ccffHelloTrade|r " .. line)
    local l = db().log
    l[#l + 1] = date("%Y-%m-%d %H:%M:%S") .. " " .. line
    while #l > LOG_MAX do table.remove(l, 1) end
end

-- The client's calls are those of its own documentation (tests/fixtures/auction_api_16001.lua).
local function vendorPrice(id)
    local p = select(11, C_Item.GetItemInfo(id))
    return type(p) == "number" and p or nil
end

-- true for a commodity, false for gear (a single listing, bought by auction), nil when the client
-- cannot say yet (the item key not cached): such an item is skipped.
local function isCommodity(id)
    local api = C_AuctionHouse
    local info = api.GetItemKeyInfo(api.MakeItemKey(id))
    if type(info) == "table" and type(info.isCommodity) == "boolean" then return info.isCommodity end
end

local function sameKey(a, b)
    return type(a) == "table" and a.itemID == b.itemID and a.itemLevel == b.itemLevel
        and a.itemSuffix == b.itemSuffix and a.battlePetSpeciesID == b.battlePetSpeciesID
end

-- "units,p1,k1;p2:k2;..." (docs/SCHEMA.md, "Auction-house depth") -> { { p, k }, ... }
local function levels(s)
    local out = {}
    local p1, k1, rest = s:match("^%d+,(%d+),(%d+)(.*)$")
    if not p1 then return out end
    out[1] = { tonumber(p1), tonumber(k1) }
    for p, k in rest:gmatch(";(%d+):(%d+)") do out[#out + 1] = { tonumber(p), tonumber(k) } end
    return out
end

local function compute(items)
    local s, money, list = db().settings, GetMoney(), {}
    for id, str in pairs(items) do
        local v = type(id) == "number" and type(str) == "string" and not s.ban[id] and vendorPrice(id)
        if v then
            local qty, cost = 0, 0
            for _, l in ipairs(levels(str)) do
                if l[1] < v then qty, cost = qty + l[2], cost + l[1] * l[2] end
            end
            local gain = qty * v - cost
            local commodity
            if qty > 0 and gain >= s.gate and cost <= money - s.keep then commodity = isCommodity(id) end
            if commodity ~= nil then
                list[#list + 1] = { id = id, qty = qty, cost = cost, gain = gain, vendor = v, gear = not commodity }
            end
        end
    end
    table.sort(list, function(a, b) return a.gain > b.gain or (a.gain == b.gain and a.id < b.id) end)
    return list
end

local function poll()
    local a = type(HelloForeverDB) == "table" and HelloForeverDB.auction
    if type(a) ~= "table" or a.done ~= true or type(a.at) ~= "number" or type(a.items) ~= "table"
        or a.at == lastAt or GetServerTime() - a.at > FRESH then return end
    lastAt, scanAt = a.at, a.at
    candidates = compute(a.items)
    local s = db().settings
    log("scan of %d: %d candidates (gate %d, keep %d)", a.at, #candidates, s.gate, s.keep)
    for i = 1, math.min(#candidates, 5) do
        local c = candidates[i]
        log("  %d %s x%d cost %d gain %d%s", c.id, C_Item.GetItemInfo(c.id) or "?", c.qty, c.cost, c.gain,
            c.gear and " (gear)" or "")
    end
end

-- The one request in flight (nil: idle), for both kinds (redesign notes 2 to 4 on #415):
--   commodity: started -> priced -> confirming;  gear: searching -> listed -> bidding -> listed ...
-- Each ends done, failed or cancelled. The client's events name no request. HelloTrade assumes the
-- server sends a price only for the current start (unverified: plan/06-hellotrade.md) and keeps
-- to it: one start at a time, one price a request, a cancel only after the start's answer, and
-- any cancel or failure of a commodity request locks commodities until the house closes, so no
-- start ever follows a cancelled one within a visit. A price with no start of its own locks too.
local req, locked

local function enter(r, state) r.state, r.t = state, GetTime() end

local function lock(why)
    if locked then return end
    locked = true
    log("%s: commodities locked until the house closes", why)
end

local function finish(how, fmt, ...)
    log("%s: " .. fmt, how, ...)
    if how ~= "done" and not req.gear then lock("a commodity request " .. how) end
    req = nil
end

local function cancel(fmt, ...)
    C_AuctionHouse.CancelCommoditiesPurchase()
    finish("cancelled", fmt, ...)
end

-- Gear: the search's listings under the NPC price, cheapest first, whatever the order of the rows.
local function takeResults(r, key)
    local api, bids, gain = C_AuctionHouse, {}, 0
    for i = 1, api.GetNumItemSearchResults(key) do
        local x = api.GetItemSearchResultInfo(key, i)
        local b = x and x.buyoutAmount
        if b and b < r.vendor and not x.containsOwnerItem then
            bids[#bids + 1] = { auction = x.auctionID, buyout = b }
            gain = gain + r.vendor - b
        end
    end
    if #bids == 0 then return finish("done", "%d: no listing under %d", r.id, r.vendor) end
    if gain < db().settings.gate then return finish("done", "%d: gain %d under the gate", r.id, gain) end
    table.sort(bids, function(a, b) return a.buyout < b.buyout end)
    r.bids = bids
    enter(r, "listed")
    log("%d: %d listings under %d, gain %d", r.id, #bids, r.vendor, gain)
end

-- The next candidate: not banned, not a commodity while locked, paid by the purse.
local function nextCandidate()
    local s, api = db().settings, C_AuctionHouse
    if #candidates > 0 and GetServerTime() - scanAt > FRESH then
        candidates = {}
        return log("the scan of %d is over %d s old: candidates dropped", scanAt, FRESH)
    end
    while #candidates > 0 do
        local c = table.remove(candidates, 1)
        if s.ban[c.id] then
            log("%d is banned: skipped", c.id)
        elseif locked and not c.gear then
            log("%d skipped: commodities are locked", c.id)
        elseif c.cost > GetMoney() - s.keep then
            log("skip %d: cost %d, the purse keeps %d", c.id, c.cost, s.keep)
        else
            req = { id = c.id, qty = c.qty, vendor = c.vendor, gear = c.gear }
            if c.gear then
                req.key = api.MakeItemKey(c.id)
                enter(req, "searching")
                local price = Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price or 0
                api.SendSearchQuery(req.key, { { sortOrder = price, reverseSort = false } }, true)
                return log("search %d (gear, listed %d)", c.id, c.cost)
            end
            enter(req, "started")
            api.StartCommoditiesPurchase(c.id, c.qty)
            return log("start %d x%d (listed %d)", c.id, c.qty, c.cost)
        end
    end
    log("no candidate")
end

-- The steps. Each runs at most one API call. Every step that can spend checks the ban list and the
-- purse again (next, confirm, bid).
local STEP = {
    next = nextCandidate,
    wait = function(r)
        log("waiting for the game's answer on %d (%s%s)", r.id, r.state, db().settings.ban[r.id] and ", banned" or "")
    end,
    confirm = function(r)
        local s, api = db().settings, C_AuctionHouse
        if s.ban[r.id] then return cancel("cancel %d: %d is banned", r.id, r.id) end
        local live = api.GetQuoteDurationRemaining() > 0
        if not (live and r.total <= r.qty * r.vendor - s.gate and r.total <= GetMoney() - s.keep) then
            return cancel("cancel %d: price %d for %d%s", r.id, r.total, r.qty, live and "" or ", the quote expired")
        end
        enter(r, "confirming")
        api.ConfirmCommoditiesPurchase(r.id, r.qty)
        log("confirm %d x%d for %d (gain %d)", r.id, r.qty, r.total, r.qty * r.vendor - r.total)
    end,
    bid = function(r)
        local s = db().settings
        if s.ban[r.id] then return finish("cancelled", "%d is banned: no buyout", r.id) end
        local b = table.remove(r.bids, 1)
        if b.buyout > GetMoney() - s.keep then
            log("skip auction %d: %d, the purse keeps %d", b.auction, b.buyout, s.keep)
            if #r.bids == 0 then finish("done", "%d: no listing left", r.id) end
            return
        end
        r.bidding = b.auction
        enter(r, "bidding")
        C_AuctionHouse.PlaceBid(b.auction, b.buyout)
        log("buy out %d: auction %d for %d", r.id, b.auction, b.buyout)
    end,
    timeout = function(r) finish("failed", "no answer for %d in %d s (%s)", r.id, WAIT, r.state) end,
    timeoutCancel = function(r) cancel("cancel %d: its price is over %d s old", r.id, WAIT) end,
    priced = function(r, unit, total)
        log("priced %d: unit %d total %d", r.id, unit, total)
        if total ~= unit * r.qty then   -- not this request's quantity: not its price
            return cancel("cancel %d: the total %d is not %d x %d", r.id, total, unit, r.qty)
        end
        r.total = total
        enter(r, "priced")
    end,
    requoted = function(r, _, total) cancel("cancel %d: the quote changed (%d)", r.id, total) end,
    done = function(r) finish("done", "bought %d x%d", r.id, r.qty) end,
    failed = function(r, a1, _, e) finish("failed", "%s %s for %d", e, tostring(a1 or ""), r.id) end,
    results = function(r, key)   -- the payload must name this request's item key
        if not sameKey(key, r.key) then return log("dropped results of another item key") end
        takeResults(r, key)
    end,
    bought = function(r, auction, _, e)   -- the payload must name this request's auction
        if auction ~= r.bidding then return log("dropped %s of auction %d", e, auction) end
        log("bought auction %d (%d)", auction, r.id)
        r.bidding = nil
        if #r.bids == 0 then finish("done", "%d: done", r.id) else enter(r, "listed") end
    end,
    stray = function(_, _, _, e) log("dropped %s", e); lock("a price with no start of its own") end,
    show = function()
        open = true
        if ticker then ticker:Cancel() end
        ticker = C_Timer.NewTicker(TICK, poll)
        poll()
    end,
    close = function()
        open, candidates, req, locked = false, {}, nil, nil
        if ticker then ticker:Cancel(); ticker = nil end
    end,
}

-- The transition table (redesign notes 3 and 4 on #415): for each state and lock ("open" or
-- "locked"), the inputs it takes and the step each one runs. Every input is an event here: the key
-- press (PRESS), the time-out (EXPIRE), the house's open and close, and the server's events.
-- Nothing else decides; any other input is dropped and changes nothing. A commodity request never
-- runs while locked, so those pairs are absent. docs/specs/414.md, section 4.1, prints the table,
-- and tests/hellotrade_test.lua checks the two agree.
local HOUSE = { AUCTION_HOUSE_SHOW = "show", AUCTION_HOUSE_CLOSED = "close" }
local function row(t) for e, step in pairs(HOUSE) do t[e] = step end return t end
local ACCEPT = {
    ["idle/open"] = row({ PRESS = "next", COMMODITY_PRICE_UPDATED = "stray" }),
    ["idle/locked"] = row({ PRESS = "next" }),
    ["started/open"] = row({ PRESS = "wait", EXPIRE = "timeout",
        COMMODITY_PRICE_UPDATED = "priced", COMMODITY_PRICE_UNAVAILABLE = "failed" }),
    ["priced/open"] = row({ PRESS = "confirm", EXPIRE = "timeoutCancel", COMMODITY_PRICE_UPDATED = "requoted" }),
    ["confirming/open"] = row({ PRESS = "wait", EXPIRE = "timeout", COMMODITY_PRICE_UPDATED = "requoted",
        COMMODITY_PURCHASE_SUCCEEDED = "done", COMMODITY_PURCHASE_FAILED = "failed" }),
    ["searching/open"] = row({ PRESS = "wait", EXPIRE = "timeout", ITEM_SEARCH_RESULTS_UPDATED = "results",
        COMMODITY_PRICE_UPDATED = "stray" }),
    ["searching/locked"] = row({ PRESS = "wait", EXPIRE = "timeout", ITEM_SEARCH_RESULTS_UPDATED = "results" }),
    ["listed/open"] = row({ PRESS = "bid", COMMODITY_PRICE_UPDATED = "stray" }),
    ["listed/locked"] = row({ PRESS = "bid" }),
    ["bidding/open"] = row({ PRESS = "wait", EXPIRE = "timeout", AUCTION_HOUSE_PURCHASE_COMPLETED = "bought",
        AUCTION_HOUSE_SHOW_ERROR = "failed", COMMODITY_PRICE_UPDATED = "stray" }),
    ["bidding/locked"] = row({ PRESS = "wait", EXPIRE = "timeout", AUCTION_HOUSE_PURCHASE_COMPLETED = "bought",
        AUCTION_HOUSE_SHOW_ERROR = "failed" }),
}
local function key() return (req and req.state or "idle") .. "/" .. (locked and "locked" or "open") end
ns.ACCEPT = ACCEPT
ns.state = function() return req and req.state or "idle", locked == true, req end

-- The dispatcher: one input, one event, one step. A request 10 s past its last change in a state
-- that waits (one with an EXPIRE entry) turns the input into EXPIRE: that is the only step taken,
-- and the input itself (a press, a show, a late answer) is consumed.
local function input(e, a1, a2)
    local k = key()
    if req and ACCEPT[k].EXPIRE and GetTime() - req.t >= WAIT and e ~= "AUCTION_HOUSE_CLOSED" then
        log("%s taken as EXPIRE: %d s with no answer", e, WAIT)
        e = "EXPIRE"
    end
    local step = (ACCEPT[k] or {})[e]
    if not step then return log("dropped %s (%s)", e, k) end
    STEP[step](req, a1, a2, e)
end

-- The bound key: one step a press.
function HelloTrade_Press()
    if open then input("PRESS") end
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
local registered = {}
for _, inputs in pairs(ACCEPT) do
    for e in pairs(inputs) do
        if e ~= "PRESS" and e ~= "EXPIRE" and not registered[e] then
            registered[e] = true
            f:RegisterEvent(e)
        end
    end
end
f:SetScript("OnEvent", function(_, e, a1, a2)
    if e ~= "PLAYER_LOGIN" then return input(e, a1, a2) end
    if (GetBindingAction(KEY) or "") == "" then
        SetBinding(KEY, "HELLOTRADE_BUY")
        SaveBindings(GetCurrentBindingSet())
    end
    log("ready; %s = %s", KEY, GetBindingAction(KEY) or "")
end)
