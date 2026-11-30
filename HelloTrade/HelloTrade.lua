-- HelloTrade (#414, docs/specs/414.md): buys auctions listed under their NPC sell price.
-- 1. While the auction house is open it reads HelloForever's scan (HelloForeverDB.auction, read
--    only) every 2 s. Each new complete scan, at most 300 s old, gives the candidates: per item,
--    the price levels under the NPC price, kept when their gain reaches the gate and the purse
--    pays them.
-- 2. The bound key (HELLOTRADE_BUY) runs one step a press. A commodity: start the purchase, then
--    confirm it only when the game's price still gives the gain; else cancel it. Gear (a single
--    listing): search the item, then buy out one listing under the NPC price a press.
-- 3. Every step is printed and kept in HelloTradeDB.log (500 lines at most).
-- HelloTrade presses no key: it acts only when its binding is pressed (docs/code-standards.md, rule 3).
local TICK, FRESH, WAIT, KEY, LOG_MAX = 2, 300, 10, "F7", 500

BINDING_HEADER_HELLOTRADE = "HelloTrade"
BINDING_NAME_HELLOTRADE_BUY = "Buy step (start, confirm or buy out)"

local open, ticker, lastAt, scanAt = false, nil, nil, nil
local candidates, pending = {}, nil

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

-- Gear: the search's listings under the NPC price, cheapest first (the search is sorted by price).
local function takeResults(p, key)
    local api, bids, gain = C_AuctionHouse, {}, 0
    for i = 1, api.GetNumItemSearchResults(key) or 0 do
        local r = api.GetItemSearchResultInfo(key, i)
        local b = type(r) == "table" and r.buyoutAmount
        if type(b) == "number" and b < p.vendor and not r.containsOwnerItem then
            bids[#bids + 1] = { auction = r.auctionID, buyout = b }
            gain = gain + p.vendor - b
        end
    end
    if #bids == 0 or gain < db().settings.gate then
        pending = nil
        if #bids == 0 then
            log("%d: no listing under %d", p.id, p.vendor)
        else
            log("%d: gain %d under the gate", p.id, gain)
        end
        return
    end
    p.bids = bids
    log("%d: %d listings under %d, gain %d", p.id, #bids, p.vendor, gain)
end

-- The bound key: one step a press.
function HelloTrade_Press()
    if not open then return end
    local s, api, p = db().settings, C_AuctionHouse, pending
    if p and p.priced then
        local live, ok = api.GetQuoteDurationRemaining() > 0, not s.ban[p.id]
        if live and ok and p.total <= p.qty * p.vendor - s.gate and p.total <= GetMoney() - s.keep then
            p.priced, p.confirmed, p.since = false, true, GetTime()
            api.ConfirmCommoditiesPurchase(p.id, p.qty)
            log("confirm %d x%d for %d (gain %d)", p.id, p.qty, p.total, p.qty * p.vendor - p.total)
        else
            pending = nil
            api.CancelCommoditiesPurchase()
            log("cancel %d: price %d for %d%s%s", p.id, p.total, p.qty, live and "" or ", the quote expired",
                ok and "" or ", banned")
        end
    elseif p and p.bids and not p.bidding and s.ban[p.id] then
        pending = nil
        log("%d is banned: no buyout", p.id)
    elseif p and p.bids and not p.bidding then
        local b = table.remove(p.bids, 1)
        if b.buyout <= GetMoney() - s.keep then
            p.bidding, p.since = b.auction, GetTime()
            api.PlaceBid(b.auction, b.buyout)
            log("buy out %d: auction %d for %d", p.id, b.auction, b.buyout)
        else
            log("skip auction %d: %d, the purse keeps %d", b.auction, b.buyout, s.keep)
            if #p.bids == 0 then pending = nil end
        end
    elseif p and GetTime() - p.since >= WAIT then
        pending = nil
        if not (p.gear or p.confirmed) then api.CancelCommoditiesPurchase() end
        log("no answer for %d in %d s: cleared", p.id, WAIT)
    elseif p then
        log("waiting for the game's answer on %d", p.id)
    elseif #candidates > 0 and GetServerTime() - scanAt > FRESH then
        candidates = {}
        log("the scan of %d is over %d s old: candidates dropped", scanAt, FRESH)
    else
        while #candidates > 0 do
            local c = table.remove(candidates, 1)
            if s.ban[c.id] then
                log("%d is banned: skipped", c.id)
            elseif c.cost <= GetMoney() - s.keep then
                pending = { id = c.id, qty = c.qty, vendor = c.vendor, gear = c.gear, since = GetTime() }
                if c.gear then
                    pending.key = api.MakeItemKey(c.id)
                    local price = Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price or 0
                    api.SendSearchQuery(pending.key, { { sortOrder = price, reverseSort = false } }, true)
                    log("search %d (gear, listed %d)", c.id, c.cost)
                else
                    api.StartCommoditiesPurchase(c.id, c.qty)
                    log("start %d x%d (listed %d)", c.id, c.qty, c.cost)
                end
                return
            else
                log("skip %d: cost %d, the purse keeps %d", c.id, c.cost, s.keep)
            end
        end
        log("no candidate")
    end
end

-- The end of one gear buyout: the next press takes the next listing, or the item is done.
local function bidDone(p, what)
    log("%s auction %d (%d)", what, p.bidding, p.id)
    p.bidding = nil
    if #p.bids == 0 then pending = nil end
end

local f = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "COMMODITY_PRICE_UPDATED",
    "COMMODITY_PRICE_UNAVAILABLE", "COMMODITY_PURCHASE_SUCCEEDED", "COMMODITY_PURCHASE_FAILED",
    "ITEM_SEARCH_RESULTS_UPDATED", "AUCTION_HOUSE_PURCHASE_COMPLETED", "AUCTION_HOUSE_SHOW_ERROR" }) do
    f:RegisterEvent(e)
end
f:SetScript("OnEvent", function(_, e, a1, a2)
    local p = pending
    if e == "PLAYER_LOGIN" then
        if (GetBindingAction(KEY) or "") == "" then
            SetBinding(KEY, "HELLOTRADE_BUY")
            SaveBindings(GetCurrentBindingSet())
        end
        log("ready; %s = %s", KEY, GetBindingAction(KEY) or "")
    elseif e == "AUCTION_HOUSE_SHOW" then
        open = true
        if ticker then ticker:Cancel() end
        ticker = C_Timer.NewTicker(TICK, poll)
        poll()
    elseif e == "AUCTION_HOUSE_CLOSED" then
        open, candidates, pending = false, {}, nil
        if ticker then ticker:Cancel(); ticker = nil end
    elseif not p then
        return
    elseif p.gear then
        if e == "ITEM_SEARCH_RESULTS_UPDATED" and not p.bids and sameKey(a1, p.key) and GetTime() - p.since < WAIT then
            takeResults(p, a1)
        elseif e == "AUCTION_HOUSE_PURCHASE_COMPLETED" and p.bidding and a1 == p.bidding then
            bidDone(p, "bought")
        elseif e == "AUCTION_HOUSE_SHOW_ERROR" and p.bidding then
            bidDone(p, "error " .. tostring(a1) .. " on")
        end
    elseif e == "COMMODITY_PRICE_UPDATED" then
        if not p.confirmed and type(a2) == "number" and GetTime() - p.since < WAIT then
            -- a second price never lowers the first: the buy is judged on the higher one
            p.priced, p.total = true, math.max(p.total or 0, a2)
            log("priced %d: unit %s total %d", p.id, tostring(a1), a2)
        end
    elseif e == "COMMODITY_PURCHASE_SUCCEEDED" and p.confirmed then  -- a buy only after the confirm
        log("bought %d x%d", p.id, p.qty)
        pending = nil
    elseif e == "COMMODITY_PURCHASE_FAILED" or e == "COMMODITY_PRICE_UNAVAILABLE" then
        log("%s for %d", e, p.id)
        pending = nil
    end
end)
