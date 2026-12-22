-- HelloForever / LinkProbe.lua
-- 0.23.10, one time (#778): do the auction rows' links give the level and the suffix of a piece of gear? After a
-- saved scan, one pass over the same replicate list reads each gear row's link; the rows with none are looked at up to
-- twice more. Counts and samples go to HelloForeverDB.auctionLinks (docs/SCHEMA.md). It runs where scan fast is on (the
-- trading machine, whose app types no `/hello` line), until one pass is done, at most TRIES visits. Beside it, each
-- link that the client gives together with the house's own item key (a search result, an own auction, a bag slot) is
-- compared with that key. Read only: no request to the auction house, and the saved scan does not change. The file
-- goes when its question is answered (plan/01, section 41).
local addonName, ns = ...

local type, tonumber, pcall, pairs, ipairs = type, tonumber, pcall, pairs, ipairs
local floor, max, min = math.floor, math.max, math.min
local call, isSecret = ns.Call, ns.IsSecret

local FRAME_MS, CHECK, FRAME_ROWS = 20, 100, 2000  -- CPU ms a frame, looked at every CHECK rows; rows with no CPU clock
local MAX_MS = 3000                                -- CPU ms of a whole pass: it ends there, for good (#778)
local TRIES, LOOKS, WAIT = 3, 3, 5                 -- visits; looks at a row with no key; s between two looks
local SAMPLE_IDS = 12                              -- item ids to sample, two suffixes each
local HOUSE_KEYS, HOUSE_ROWS, BAGS = 200, 50, 5    -- keys compared; rows of one search; the last bag
local GEAR = { [2] = true, [4] = true }            -- the client's item classes: weapon, armour
local BONUS = "item:" .. ("[^:|]*:"):rep(12) .. "([^|]*)"   -- a link's fields after the 12th: its bonuses

local running      -- the pass under way
local gearIds = {}

local function serverNow() return call(_G.GetServerTime) or time() end

local function isGear(id)
    local gear = gearIds[id]
    if gear == nil then
        local _, _, _, _, _, class = call(_G.C_Item.GetItemInfoInstant, id)
        gear = GEAR[class] == true
        gearIds[id] = gear
    end
    return gear
end

-- A link's item id, level and suffix (its 7th field, empty for none). `levels`: the level is asked once for each id,
-- suffix and bonus part; a piece's unique id has no part in it. nil id: no link; nil level: the client gave none.
local function linkKey(levels, link)
    if isSecret(link) or type(link) ~= "string" then return end
    local id, suffix = link:match("item:(%d+):[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:(%-?%d*)")
    if not id then return end
    local kind = id .. ":" .. suffix .. ":" .. (link:match(BONUS) or "")
    local level = levels[kind]
    if not level then
        level = call(_G.C_Item.GetDetailedItemLevelInfo, link)
        if type(level) ~= "number" then level = nil end
        levels[kind] = level
    end
    return tonumber(id), level, tonumber(suffix) or 0
end

local function keyText(id, level, suffix) return id .. ":" .. level .. ":" .. suffix end

----------------------------------------------------------------------
-- The house's own key beside the link's
----------------------------------------------------------------------
-- `pieces`: { { key = <the house's item key>, link = <the link> }, ... }, all that `from` has of their keys now.
-- For each key the fullest look stays: an update with fewer rows takes nothing away.
local function compare(house, from, pieces)
    local levels, got = {}, {}
    for _, piece in ipairs(pieces) do
        local key = piece.key
        if type(key) == "table" and isGear(key.itemID) then
            local text = keyText(key.itemID, key.itemLevel, key.itemSuffix)
            local g = got[text] or { n = 0, same = 0, differ = 0 }
            got[text], g.n = g, g.n + 1
            local id, level, suffix = linkKey(levels, piece.link)
            if level then   -- neither same nor differ: no link, or no level yet
                local ours = keyText(id, level, suffix)
                if ours == text then g.same = g.same + 1 else g.differ, g.link = g.differ + 1, ours end
            end
        end
    end
    local held = 0
    for _ in pairs(house) do held = held + 1 end
    for text, g in pairs(got) do
        if not house[text] and held < HOUSE_KEYS then house[text], held = {}, held + 1 end
        local of = house[text]
        if of and not (of[from] and of[from].n > g.n) then of[from] = g end
    end
end

local function ownPieces(house)
    local ah, bags = _G.C_AuctionHouse, _G.C_Container
    local pieces = {}
    for i = 1, call(ah.GetNumOwnedAuctions) or 0 do
        local a = call(ah.GetOwnedAuctionInfo, i)
        if type(a) == "table" then pieces[#pieces + 1] = { key = a.itemKey, link = a.itemLink } end
    end
    compare(house, "own", pieces)
    if type(bags) ~= "table" or type(_G.ItemLocation) ~= "table" then return end
    pieces = {}
    for bag = 0, BAGS do
        for slot = 1, call(bags.GetContainerNumSlots, bag) or 0 do
            local info = call(bags.GetContainerItemInfo, bag, slot)
            if type(info) == "table" and isGear(info.itemID) then
                local at = _G.ItemLocation:CreateFromBagAndSlot(bag, slot)
                pieces[#pieces + 1] = { key = call(ah.GetItemKeyFromItem, at), link = info.hyperlink }
            end
        end
    end
    compare(house, "bag", pieces)
end

-- The results of a search that another program asked for: this one asks for none.
ns.On("ITEM_SEARCH_RESULTS_UPDATED", function(key)
    local links, ah = _G.HelloForeverDB and _G.HelloForeverDB.auctionLinks, _G.C_AuctionHouse
    if type(links) ~= "table" or type(links.house) ~= "table" or not ns.ScanFast() then return end
    pcall(function()
        local pieces = {}
        for i = 1, min(ah.GetNumItemSearchResults(key), HOUSE_ROWS) do
            local r = ah.GetItemSearchResultInfo(key, i)
            if r then pieces[#pieces + 1] = { key = r.itemKey, link = r.itemLink } end
        end
        compare(links.house, "search", pieces)
    end)
end)

----------------------------------------------------------------------
-- The pass over the list
----------------------------------------------------------------------
local function count(p, id, level, suffix, price, link)
    local text = keyText(id, level, suffix)
    local of = p.byId[id]
    if not of then
        of = { keys = 0, level = level, suffixes = {} }
        p.byId[id] = of
    end
    if level ~= of.level then of.levels = true end
    if suffix == 0 then of.bare = true end
    local k = p.byKey[text]
    if not k then
        k = { id = id, level = level, suffix = suffix, low = price, auctions = 0, link = link }
        p.byKey[text], of.keys = k, of.keys + 1
        if suffix ~= 0 then of.suffixes[#of.suffixes + 1] = k end
    end
    k.auctions = k.auctions + 1
    if price < k.low then k.low = price end
end

local function readRow(p, i)
    local out, ah = p.out, _G.C_AuctionHouse
    local _, _, n, _, _, _, _, _, _, buyout, _, _, _, _, _, _, id = ah.GetReplicateItemInfo(i)
    if isSecret(n) or isSecret(buyout) or isSecret(id) or type(id) ~= "number" or type(n) ~= "number" or n <= 0
        or type(buyout) ~= "number" or buyout <= 0 or not isGear(id) then return end
    if not p.again then out.rows = out.rows + 1 end
    local link = ah.GetReplicateItemLink(i)
    local linkId, level, suffix = linkKey(p.levels, link)
    if level then return count(p, linkId, level, suffix, floor(buyout / n), link) end
    local which = linkId and "noLevel" or "noLink"
    p.look[which] = p.look[which] + 1
    p.missed[#p.missed + 1], p.missedIds[#p.missedIds + 1] = i, id
end

-- Two suffixes of each of the SAMPLE_IDS ids whose second suffix has the most auctions: keys worth a search.
local function samples(p)
    local ids, out = {}, {}
    for id, of in pairs(p.byId) do
        local a, b
        for _, k in ipairs(of.suffixes) do
            if not a or k.auctions > a.auctions then a, b = k, a
            elseif not b or k.auctions > b.auctions then b = k end
        end
        if b then ids[#ids + 1] = { id = id, a = a, b = b } end
    end
    table.sort(ids, function(x, y)
        if x.b.auctions ~= y.b.auctions then return x.b.auctions > y.b.auctions end
        return x.id < y.id
    end)
    for i = 1, min(#ids, SAMPLE_IDS) do
        for _, k in ipairs({ ids[i].a, ids[i].b }) do
            out[#out + 1] = { id = k.id, level = k.level, suffix = k.suffix, low = k.low, auctions = k.auctions,
                name = k.link:match("%[(.-)%]") }
        end
    end
    return out
end

local function summary(p)
    local out = p.out
    for _, k in pairs(p.byKey) do
        out.keys = out.keys + 1
        if k.suffix ~= 0 then
            out.suffixKeys, out.suffixRows = out.suffixKeys + 1, out.suffixRows + k.auctions
        end
    end
    for _, of in pairs(p.byId) do
        out.ids, out.mostKeys = out.ids + 1, max(out.mostKeys, of.keys)
        if #of.suffixes > 0 then out.suffixIds = out.suffixIds + 1 end
        if #of.suffixes > 0 and of.bare then out.mixedIds = out.mixedIds + 1 end
        if of.levels then out.levelIds = out.levelIds + 1 end
    end
    for r, look in ipairs(out.looks) do   -- of its rows with no key, those of an id that has a suffix elsewhere
        for _, id in ipairs(p.ids[r]) do
            if p.byId[id] and #p.byId[id].suffixes > 0 then look.suffixed = look.suffixed + 1 end
        end
    end
    out.samples = samples(p)
    pcall(ownPieces, out.house)   -- an extra: a fault here does not lose the pass
end

-- Runs one frame's work and keeps its CPU time.
local function timed(p, work)
    local clock, out = _G.debugprofilestop, p.out
    local start = clock and clock()
    work(p, clock, start)
    if not clock then return end
    local ms = clock() - start
    p.ms, p.maxMs = p.ms + ms, max(p.maxMs, ms)
    out.ms, out.maxMs = floor(p.ms + 0.5), floor(p.maxMs * 10 + 0.5) / 10
end

-- how: `done` (every look made), `cut` (the list changed) or `over` (MAX_MS), with its value.
local function finish(p, how, value)
    ns.After(0, function()
        running = nil
        timed(p, summary)
        p.out[how] = value
    end)
end

local function rows(p, clock, start)
    local first, last = p.i, p.again and #p.again or p.out.n
    repeat
        if not pcall(readRow, p, p.again and p.again[p.i + 1] or p.i) then
            p.out.raised = (p.out.raised or 0) + 1
        end
        p.i = p.i + 1
    until p.i >= last or (p.i % CHECK == 0
        and (clock and clock() - start >= FRAME_MS or p.i - first >= FRAME_ROWS))
    p.whole = p.i >= last
end

local function startLook(p, again)
    p.again, p.i, p.missed, p.missedIds = again, 0, {}, {}
    p.look = { at = serverNow(), noLink = 0, noLevel = 0, suffixed = 0 }
    p.out.looks[#p.out.looks + 1], p.ids[#p.ids + 1] = p.look, p.missedIds
end

local function frame(p, again)   -- again: the rows of a new look
    local out, ah = p.out, _G.C_AuctionHouse
    if type(ah) ~= "table" or call(ah.GetNumReplicateItems) ~= out.n then   -- the list went away or changed
        return finish(p, "cut", p.i)
    end
    if again then startLook(p, again) end
    timed(p, rows)
    out.frames = out.frames + 1
    if p.ms >= MAX_MS then return finish(p, "over", p.i) end
    if not p.whole then return ns.After(0, function() frame(p) end) end
    if #p.missed == 0 or #out.looks >= LOOKS then return finish(p, "done", serverNow()) end
    ns.After(WAIT, function() frame(p, p.missed) end)
end

-- Snapshot.lua calls it when a scan is saved. The first frame is the next one, not the save's.
function ns.StartLinkProbe()
    local db, ah, item = _G.HelloForeverDB, _G.C_AuctionHouse, _G.C_Item
    local last = type(db.auctionLinks) == "table" and db.auctionLinks or {}
    local tries = tonumber(last.tries) or 0
    if running or not ns.ScanFast() or tries >= TRIES or last.done or last.over
        or type(ah.GetReplicateItemLink) ~= "function" or type(item) ~= "table"
        or type(item.GetDetailedItemLevelInfo) ~= "function" or type(item.GetItemInfoInstant) ~= "function" then
        return
    end
    local n = call(ah.GetNumReplicateItems)
    if type(n) ~= "number" or n < 1 then return end
    local p = { ms = 0, maxMs = 0, levels = {}, byId = {}, byKey = {}, ids = {} }
    p.out = { v = 1, tries = tries + 1, at = serverNow(), scan = db.auction.at, n = n, frames = 0, rows = 0, keys = 0,
        ids = 0, suffixKeys = 0, suffixRows = 0, suffixIds = 0, mixedIds = 0, levelIds = 0, mostKeys = 0, looks = {},
        house = type(last.house) == "table" and last.house or {} }
    db.auctionLinks, running = p.out, p
    startLook(p)
    ns.After(0, function() frame(p) end)
end

ns.On("REPLICATE_ITEM_LIST_UPDATE", function()   -- the client may change the list under the pass
    if running and running.out.frames > 0 then running.out.lists = (running.out.lists or 0) + 1 end
end)
