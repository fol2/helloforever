-- HelloTrade v1 (docs/specs/414.md): runs the trading app's commands in the game and keeps the
-- live state that the trade strip sends. HelloTrade decides nothing: each `/ht <seq> <verb> <args>`
-- does what it names and no more (section 10). It presses no key and casts nothing
-- (docs/code-standards.md, rule 3).
--
-- The trade strip (Strip.lua, docs/specs/414-strip.md section 8) reads two things and nothing else:
--   HelloTrade.state     the header (section 5.2); it calls HelloTrade.refresh() before each frame
--   HelloTrade.messages  each with a number `n` and a kind; the strip carries the kinds of 414-strip
--                        section 8 (result, quote, listing, bid, mail taken, sold, refused) with its fields
-- state.mode true: draw the whole area; state.tail true: draw the header and messages (section 4).
--
-- Restricted calls (StartCommoditiesPurchase, PlaceBid) run only inside the slash command's own
-- hardware event; ConfirmCommoditiesPurchase runs only inside COMMODITY_PRICE_UPDATED (P2).
-- Section 8's lifecycle table is the only rule for cancel, mode off, a time-out and a reload: see
-- stop() (cancel and mode off), expire() (no answer in 10 s); a reload drops everything but
-- HelloTradeDB, so a running command ends with no result.

local WAIT, WEDGE, TAIL = 10, 20, 2                     -- s: an answer, the channel, the header tail
local MAIL_TICK, MAIL_PENDING, MAIL_MONEY = 0.4, 10, 60 -- s
local SELL_TICK, SALE_WAIT, BAGS = 0.2, 1, 5             -- s; s; bags 0 (the backpack) to 5 (the reagent bag)
local WINDOW, LOG_MAX, MSG_MAX = 1024, 500, 64
local FPS_MAX = 240                                     -- per-minute frame-rate records kept (4 h of mode on)

BINDING_HEADER_HELLOTRADE = "HelloTrade"
BINDING_NAME_HELLOTRADE_MODE = "Trader mode on or off"

HelloTrade = {
    GEAR = false,   -- search and bid answer `unsupported` until plan task L1 passes (spec section 3)
    messages = {},
    state = { mode = false, tail = false, house = false, mailbox = false, merchant = false, money = 0,
        free = 0, seq = 0, age = 0, channel = "ok", mailMoney = false, mailSeq = 0 },
}
local H, S = HelloTrade, HelloTrade.state

local cmd           -- the running command: { seq, verb, phase = "quote"|"money"|"search"|"ticker", req, ... }
local req           -- HelloTrade's auction request in flight: { kind = "start"|"confirm"|"bid"|"search", at }
local cancelQuote   -- a buy was cancelled or timed out before its quote: the quote gets a cancel
local listed = {}   -- auction id -> buyout, from the last search's results
local chan = {}     -- the auction channel: wait = first send with no response, queued = first queue
local resultAt, msgN = -math.huge, 0   -- resultAt: when the header tail last (re)started
local fps = { n = 0 }   -- this minute's frame-rate samples: n, sum, min, house (samples with the house open)
local fpsTicker         -- the once-a-second sampler; it runs only while mode is on (section 4: off runs no ticker)

local function db()
    if type(HelloTradeDB) ~= "table" then HelloTradeDB = {} end
    local d = HelloTradeDB
    if type(d.settings) ~= "table" then d.settings = {} end
    if type(d.settings.sellList) ~= "table" then d.settings.sellList = {} end   -- item id -> true
    -- the last WINDOW seqs received, oldest first, and each one's result ("pending" until it has one)
    if type(d.seen) ~= "table" or type(d.seen.list) ~= "table" or type(d.seen.result) ~= "table" then
        d.seen = { list = {}, result = {} }
    end
    if type(d.seen.paid) ~= "table" then d.seen.paid = {} end   -- seq -> { units, total } of a buy's ok
    if type(d.log) ~= "table" then d.log = {} end
    return d
end

local function log(fmt, ...)
    local l = db().log
    l[#l + 1] = date("%Y-%m-%d %H:%M:%S ") .. string.format(fmt, ...)
    while #l > LOG_MAX do table.remove(l, 1) end
end

-- plan/06 L1: while the gear switch is on, an auction channel event goes to the log with GetTime() (the log line's
-- prefix carries the wall clock), so one minute of L1 shows what the client sent and answered.
local function trace(name, extra)
    if H.GEAR then log("L1 %s t=%.3f%s", name, GetTime(), extra and (" " .. tostring(extra)) or "") end
end

local function post(m)
    msgN = msgN + 1
    m.n, m.t = msgN, GetTime()
    local q = H.messages
    q[#q + 1] = m
    while #q > MSG_MAX do table.remove(q, 1) end
    if H.wake then H.wake() end   -- the strip draws it (Strip.lua)
end

local function raw(e, a1, a2)
    post({ kind = "event", event = e, a1 = a1, a2 = a2 })
    log("%s %s %s (raw)", e, tostring(a1), tostring(a2))
end

function H.refresh()
    local now = GetTime()
    S.money = GetMoney()
    S.free = C_Container.CalculateTotalNumberOfFreeBagSlots()
    local wedged = (chan.wait and now - chan.wait >= WEDGE) or (chan.queued and now - chan.queued >= WEDGE)
    S.channel = wedged and "wedged" or "ok"
    S.inflight, S.age = req and req.kind, req and now - req.at or 0
    S.tail = not S.mode and (cmd ~= nil or now - resultAt < TAIL)
    return S
end

-- One result for one seq: a message carries it, the window records it, the header shows it.
-- Only a finishing command and mode off (re)start the header tail (section 4).
-- A result carries units and a total only for a buy's `ok` (414-strip section 8): 0 and 0 otherwise. A result
-- given while the header still shows (trader mode off, the tail drawn) shows for 2 s from it.
local function report(seq, result, m)
    m = m or {}
    m.kind, m.seq, m.result = "result", seq, result
    if result ~= "ok" then m.units, m.total = nil, nil end
    local now = GetTime()
    if not S.mode and (cmd or now - resultAt < TAIL or H.drawn) then resultAt = now end
    post(m)
    S.seq, S.result = seq, result
    if seq > 0 then
        local w = db().seen
        w.result[seq] = result
        if m.units then w.paid[seq] = { m.units, m.total } end
    end
    log("%d %s", seq, result)
    H.refresh()
end

-- Item id -> count over bags 0 to BAGS.
local function bagCounts()
    local n = {}
    for bag = 0, BAGS do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info then n[info.itemID] = (n[info.itemID] or 0) + info.stackCount end
        end
    end
    return n
end

-- Mail: what the client has handed over since the last look, as `mail taken` messages (414-strip
-- section 8): each item by the bag change, the money by the rise in GetMoney(); the sender kind of
-- the mail taken last (1 the auction house, 2 a player, 3 another). A player's gold comes after its
-- dialog, while the ticker waits on it, so it is still the mail taken last.
local function mailTaken(c)
    local now = bagCounts()
    for id, n in pairs(now) do
        local more = n - (c.bags[id] or 0)
        if more > 0 then post({ kind = "mail taken", seq = c.seq, sender = c.sender, item = id, count = more, money = 0 }) end
    end
    local purse = GetMoney()
    if purse > c.purse then
        post({ kind = "mail taken", seq = c.seq, sender = c.sender, item = 0, count = 0, money = purse - c.purse })
    end
    c.bags, c.purse = now, purse
end

-- Sell: the last sale is `sold` only once the merchant took it (the slot changed and the money rose);
-- `refused` (why 1) when that has not happened within SALE_WAIT, or at once when `force`. Returns
-- false while it still waits.
local function settle(c, force)
    local p = c.sale
    if not p then return true end
    local info = C_Container.GetContainerItemInfo(p.bag, p.slot)
    local rise = GetMoney() - p.purse
    if (not info or info.itemID ~= p.id) and rise > 0 then
        c.sold = c.sold + 1
        post({ kind = "sold", seq = c.seq, item = p.id, count = p.count, money = rise })
    elseif not force and GetTime() - p.at < SALE_WAIT then
        return false
    else
        post({ kind = "refused", seq = c.seq, item = p.id, count = p.count, why = 1 })
    end
    c.sale = nil
    return true
end

local function finish(result, m)
    local c = cmd
    cmd = nil
    m = m or {}
    if c.verb == "mail" then mailTaken(c) end
    if c.verb == "sell" then settle(c, true) end
    if c.verb == "bid" then post({ kind = "bid", seq = c.seq, auction = c.auction, result = result }) end
    if c.ticker then   -- what was taken or sold, and the money it truly brought in
        c.ticker:Cancel()
        -- ponytail: the purse change over the command; a purchase the player makes meanwhile counts against
        -- it (rare: the app sends nothing else while mail or sell runs)
        m.taken, m.sold, m.money = c.taken, c.sold, GetMoney() - c.money0
    end
    resultAt = GetTime()
    if c.verb == "mail" then S.mailSeq = 0 end
    report(c.seq, result, m)
end

-- No answer in 10 s (section 8, fourth column).
local function expire()
    local r = req
    req = nil
    log("%s: no answer in %d s", r.kind, WAIT)
    if cmd and cmd.req == r then
        if r.kind == "start" then cancelQuote = true end
        finish("noanswer")
    end
end

local function send(kind, r)
    r = r or {}
    r.kind, r.at, req = kind, GetTime(), r
    C_Timer.After(WAIT, function() if req == r then expire() end end)
    log("%s sent", kind)
    return r
end

-- The answer of the request in flight of this kind: true when the running command waited on it.
local function answered(kind, matches)
    if req and GetTime() - req.at >= WAIT then expire() end   -- its 10 s ran out first (a late timer)
    if not (req and req.kind == kind and matches ~= false) then return false end
    local r = req
    req = nil
    return cmd ~= nil and cmd.req == r
end

-- `cancel` and mode off (section 8, second and third columns); returns the cancel's own answer.
local function stop()
    if not cmd then return "none" end
    if cmd.phase == "money" then return "late" end   -- the command's own result follows
    if cmd.phase == "quote" then
        C_AuctionHouse.CancelCommoditiesPurchase()
        cancelQuote = true
    end
    finish("cancelled")
    return "cancelled"
end

-- 414-strip.md section 9's frame-rate target (at least 30 fps with the house open, the trade area drawn): while mode is on,
-- the client's own frame rate once a second; each full minute's min and mean go to HelloTradeDB.fps (house: how many
-- of its samples had the house open). A partial minute is dropped when mode goes off. The min is rounded down only, so a
-- 29.99 never reads as 30.
local function fpsTick()
    local r = GetFramerate()
    fps.n, fps.sum, fps.min = fps.n + 1, (fps.sum or 0) + r, math.min(fps.min or r, r)
    if S.house then fps.house = (fps.house or 0) + 1 end
    if fps.n < 60 then return end
    local d = db()
    if type(d.fps) ~= "table" then d.fps = {} end
    d.fps[#d.fps + 1] = { at = date("%Y-%m-%d %H:%M:%S"), min = math.floor(fps.min * 10) / 10,
        mean = math.floor(fps.sum / fps.n * 10 + 0.5) / 10, n = fps.n, house = fps.house or 0 }
    while #d.fps > FPS_MAX do table.remove(d.fps, 1) end
    fps = { n = 0 }
end

-- The sampler on or off with mode: a new minute starts when mode turns on from off (setMode keeps a running minute).
local function sampleFps(on)
    if fpsTicker then fpsTicker:Cancel() end
    fpsTicker, fps = on and C_Timer.NewTicker(1, fpsTick) or nil, { n = 0 }
end

-- Mode on or off, answered (section 4): mode off starts the header tail. Answers given while nothing
-- was drawn (`off`, `none`) stay in HelloTrade.messages, which the strip sends before the scan, so
-- they are read first after mode on; the header shows mode on's own answer (section 6).
local function setMode(seq, on)
    if not on then stop() end
    local was = S.mode
    S.mode = on
    db().settings.mode = on
    if on ~= was then sampleFps(on) end   -- a repeated mode on keeps the minute that runs (#447 review)
    if not on then resultAt = GetTime() end
    report(seq, "ok")
end

local function needAuction()
    if not S.house then return "closed" end
    if cmd or req then return "busy" end
    if H.refresh().channel == "wedged" then return "wedged" end
end

local function sameKey(a, b)
    return type(a) == "table" and a.itemID == b.itemID and a.itemLevel == b.itemLevel
        and a.itemSuffix == b.itemSuffix and a.battlePetSpeciesID == b.battlePetSpeciesID
end

-- Mail: one mail a tick from the last down (section 6, `mail`).
local function mailTick()
    local c, now = cmd, GetTime()
    if not S.mailbox then return finish("closed") end
    if S.mailMoney then   -- the client's Accept dialog: a person or the app clicks it
        c.dialog = c.dialog or now
        if now - c.dialog >= MAIL_MONEY then return finish("failed") end
        return
    end
    c.dialog = nil
    if C_Mail.IsCommandPending() then
        c.pending = c.pending or now
        if now - c.pending >= MAIL_PENDING then return finish("noanswer") end
        return
    end
    c.pending = nil
    mailTaken(c)
    c.i = math.min(c.i, (GetInboxNumItems()))
    if c.i < 1 then return finish("ok") end
    local _, _, _, _, money, cod, _, items, _, _, _, canReply = GetInboxHeaderInfo(c.i)
    if cod > 0 then return finish("ok", { stop = "cod" }) end
    if money > 0 or (items or 0) > 0 then
        c.sender = canReply and 2 or GetInboxInvoiceInfo(c.i) and 1 or 3
        AutoLootMailItem(c.i)
        c.taken = c.taken + 1
    end
    c.i = c.i - 1
end

-- Sell: one slot a tick, read again just before (section 6, `sell`).
local function sellTick()
    local c = cmd
    if not S.merchant then c.closed = true end   -- a close ends the command, also if the merchant opens again
    if not settle(c) then return end   -- a sale asked for settles first
    if c.closed then return finish("closed") end
    local s = table.remove(c.q, 1)
    if not s then return finish("ok") end
    local info = C_Container.GetContainerItemInfo(s.bag, s.slot)
    if not info or info.itemID ~= s.id then   -- the slot changed before the sale
        return post({ kind = "refused", seq = c.seq, item = s.id, count = s.count, why = 3 })
    end
    if info.hasNoValue then   -- the vendor pays nothing: never used (it could be used, not sold)
        return post({ kind = "refused", seq = c.seq, item = s.id, count = info.stackCount, why = 2 })
    end
    c.sale = { bag = s.bag, slot = s.slot, id = s.id, count = info.stackCount, purse = GetMoney(), at = GetTime() }
    C_Container.UseContainerItem(s.bag, s.slot)
end

local function uint(s) return s and s:match("^%d+$") and tonumber(s) end
local function nums(a, n)   -- exactly n unsigned integers, or nothing
    if #a ~= n then return end
    local out = {}
    for i = 1, n do
        out[i] = uint(a[i])
        if not out[i] then return end
    end
    return unpack(out, 1, n)
end

-- Each verb returns its result, or "pending" when it now runs (its result follows); mode answers itself.
local VERBS = {
    mode = function(seq, a)
        if #a ~= 1 or (a[1] ~= "on" and a[1] ~= "off") then return "bad" end
        setMode(seq, a[1] == "on")
    end,
    cancel = function(_, a)
        if #a > 0 then return "bad" end
        return stop()
    end,
    ping = function(_, a) return #a == 0 and "ok" or "bad" end,
    -- plan/06 L1's test switch: gear search and bid for this session only (`gear on|off`; never saved, off again after
    -- a reload) while L1 is measured; while it is on, the auction channel's events go to HelloTradeDB.log (trace).
    gear = function(_, a)
        if #a ~= 1 or (a[1] ~= "on" and a[1] ~= "off") then return "bad" end
        H.GEAR = a[1] == "on"
        log("gear %s (plan/06 L1 test switch)", a[1])
        return "ok"
    end,
    -- the trade strip's settings (414-strip section 8): `strip bits 9|6`, `strip squares 1000..4000`
    strip = function(_, a)
        local n = uint(a[2])
        if #a == 2 and a[1] == "bits" and (n == 9 or n == 6) then db().settings.bits = n
        elseif #a == 2 and a[1] == "squares" and n and n >= 1000 and n <= 4000 then db().settings.squares = n
        else return "bad" end
        return "ok"
    end,
    buy = function(seq, a)
        local id, qty, max = nums(a, 3)
        if not id or id < 1 or qty < 1 then return "bad" end
        local why = needAuction()
        if why then return why end
        local info = C_AuctionHouse.GetItemKeyInfo(C_AuctionHouse.MakeItemKey(id))
        if not (info and info.isCommodity) then return "bad" end
        cancelQuote = false
        cmd = { seq = seq, verb = "buy", phase = "quote", id = id, qty = qty, max = max }
        cmd.req = send("start")
        C_AuctionHouse.StartCommoditiesPurchase(id, qty)
        return "pending"
    end,
    bid = function(seq, a)
        local auction, buyout = nums(a, 2)
        if not auction then return "bad" end
        if not H.GEAR then return "unsupported" end
        local why = needAuction()
        if why then return why end
        if buyout < 1 or listed[auction] ~= buyout then return "bad" end
        if buyout > GetMoney() then return "money" end
        cmd = { seq = seq, verb = "bid", phase = "money", auction = auction }
        cmd.req = send("bid", { auction = auction })
        C_AuctionHouse.PlaceBid(auction, buyout)
        return "pending"
    end,
    search = function(seq, a)
        local id, level, suffix = nums(a, 3)
        if not id or id < 1 then return "bad" end
        if not H.GEAR then return "unsupported" end
        local why = needAuction()
        if why then return why end
        local key = C_AuctionHouse.MakeItemKey(id, level, suffix)
        cmd = { seq = seq, verb = "search", phase = "search" }
        cmd.req = send("search", { key = key })
        C_AuctionHouse.SendSearchQuery(key, { { sortOrder = 0, reverseSort = false } }, false)
        trace("SendSearchQuery called (it returns nothing)", "item=" .. id .. " level=" .. level .. " suffix=" .. suffix)
        return "pending"
    end,
    mail = function(seq, a)
        if #a > 0 then return "bad" end
        if not S.mailbox then return "closed" end
        if cmd then return "busy" end
        cmd = { seq = seq, verb = "mail", phase = "ticker", i = (GetInboxNumItems()), taken = 0, money0 = GetMoney(),
            bags = bagCounts(), purse = GetMoney(), sender = 3 }
        cmd.ticker = C_Timer.NewTicker(MAIL_TICK, mailTick)
        return "pending"
    end,
    sell = function(seq, a)
        local want
        if #a == 1 and a[1] == "list" then
            want = db().settings.sellList
        else
            local id = nums(a, 1)
            if not id then return "bad" end
            want = { [id] = true }
        end
        if not S.merchant then return "closed" end
        if cmd then return "busy" end
        local q = {}
        for bag = 0, BAGS do
            for slot = 1, C_Container.GetContainerNumSlots(bag) do
                local info = C_Container.GetContainerItemInfo(bag, slot)
                if info and want[info.itemID] then
                    q[#q + 1] = { bag = bag, slot = slot, id = info.itemID, count = info.stackCount }
                end
            end
        end
        cmd = { seq = seq, verb = "sell", phase = "ticker", q = q, sold = 0, money0 = GetMoney() }
        cmd.ticker = C_Timer.NewTicker(SELL_TICK, sellTick)
        return "pending"
    end,
}

-- `/ht <seq> <verb> <args>` (section 6). The slash command is the hardware event. A person may leave
-- out the seq for `mode`, `cancel` and `strip` (answered as seq 0).
local function run(line)
    local seq, verb, rest = line:match("^%s*(%d+)%s+(%a+)(.*)$")
    if not seq then   -- typed by a person: `/ht mode on|off` and `/ht cancel` need no seq (answered as 0)
        verb, rest = line:match("^%s*(%a+)(.*)$")
        if verb ~= "mode" and verb ~= "cancel" and verb ~= "strip" then return report(0, "bad") end
        seq = 0
    else
        seq = tonumber(seq)
        if seq < 1 or seq > 65535 then return report(0, "bad") end
        local w = db().seen
        if w.result[seq] then   -- a repeat: answered with its recorded result (and what a buy paid), not run
            local paid = w.paid[seq]
            return report(seq, w.result[seq], paid and { units = paid[1], total = paid[2] })
        end
        w.list[#w.list + 1], w.result[seq] = seq, "pending"
        while #w.list > WINDOW do
            local old = table.remove(w.list, 1)
            w.result[old], w.paid[old] = nil, nil
        end
    end
    local a = {}
    for word in rest:gmatch("%S+") do a[#a + 1] = word end
    local v = VERBS[verb]
    if not v then return report(seq, "bad") end
    if not S.mode and verb ~= "mode" and verb ~= "cancel" and verb ~= "strip" then return report(seq, "off") end
    local result = v(seq, a)
    if result then report(seq, result) end
end
SLASH_HELLOTRADE1 = "/ht"
SlashCmdList.HELLOTRADE = run

-- The binding (Bindings.xml): mode on or off, with no seq (answered as seq 0). It fires on key down only.
function HelloTrade_Mode() setMode(0, not S.mode) end

local ON = {
    ADDON_LOADED = function(name)
        if name ~= "HelloTrade" then return end
        local d = db()
        S.mode = d.settings.mode == true
        local last = d.seen.list[#d.seen.list]   -- the header keeps the last seq and result
        if last then S.seq, S.result = last, d.seen.result[last] end
        H.refresh()
        sampleFps(S.mode)
    end,
    AUCTION_HOUSE_SHOW = function() S.house = true end,
    AUCTION_HOUSE_CLOSED = function() S.house, cancelQuote = false, false end,
    MAIL_SHOW = function() S.mailbox = true end,
    MAIL_CLOSED = function() S.mailbox = false end,
    MERCHANT_SHOW = function() S.merchant = true end,
    MERCHANT_CLOSED = function()
        S.merchant = false
        if cmd and cmd.verb == "sell" then cmd.closed = true end
    end,

    COMMODITY_PRICE_UPDATED = function(unit, total)
        if answered("start") then   -- the running buy's quote
            local c = cmd
            post({ kind = "quote", seq = c.seq, item = c.id, qty = c.qty, unit = unit, total = total })
            if unit > c.max or total ~= unit * c.qty then
                C_AuctionHouse.CancelCommoditiesPurchase()
                return finish("over", { unit = unit, total = total })
            end
            if total > GetMoney() then
                C_AuctionHouse.CancelCommoditiesPurchase()
                return finish("money", { unit = unit, total = total })
            end
            c.phase, c.total = "money", total
            c.req = send("confirm")
            C_AuctionHouse.ConfirmCommoditiesPurchase(c.id, c.qty)
            return log("confirm %d x%d for %d", c.id, c.qty, total)
        end
        raw("COMMODITY_PRICE_UPDATED", unit, total)
        if cancelQuote then   -- the quote of a cancelled or timed-out buy (section 8)
            cancelQuote = false
            C_AuctionHouse.CancelCommoditiesPurchase()
            log("late quote cancelled")
        end
    end,
    COMMODITY_PRICE_UNAVAILABLE = function()
        cancelQuote = false
        if answered("start") then return finish("failed") end
        raw("COMMODITY_PRICE_UNAVAILABLE")
    end,
    COMMODITY_PURCHASE_SUCCEEDED = function()
        if answered("confirm") then return finish("ok", { units = cmd.qty, total = cmd.total }) end
        raw("COMMODITY_PURCHASE_SUCCEEDED")
    end,
    COMMODITY_PURCHASE_FAILED = function()
        if answered("confirm") then return finish("failed") end
        raw("COMMODITY_PURCHASE_FAILED")
    end,
    AUCTION_HOUSE_PURCHASE_COMPLETED = function(auction)
        if answered("bid", req and req.auction == auction) then return finish("ok", { auction = auction }) end
        raw("AUCTION_HOUSE_PURCHASE_COMPLETED", auction)
    end,
    AUCTION_HOUSE_SHOW_ERROR = function(err)
        trace("AUCTION_HOUSE_SHOW_ERROR", err)
        if answered("bid") then return finish("failed", { error = err }) end
        raw("AUCTION_HOUSE_SHOW_ERROR", err)
    end,
    ITEM_SEARCH_RESULTS_UPDATED = function(key, newAuction)
        trace("ITEM_SEARCH_RESULTS_UPDATED", "item=" .. tostring(key.itemID))
        if not answered("search", req and sameKey(key, req.key)) then
            return raw("ITEM_SEARCH_RESULTS_UPDATED", key.itemID, newAuction)
        end
        local out = {}
        listed = {}
        for i = 1, C_AuctionHouse.GetNumItemSearchResults(key) do
            local r = C_AuctionHouse.GetItemSearchResultInfo(key, i)
            if r then
                out[#out + 1] = { auction = r.auctionID, qty = r.quantity, buyout = r.buyoutAmount,
                    own = r.containsOwnerItem, link = r.itemLink }
                listed[r.auctionID] = r.buyoutAmount
                post({ kind = "listing", seq = cmd.seq, item = key.itemID, auction = r.auctionID, qty = r.quantity,
                    buyout = r.buyoutAmount or 0 })
            end
        end
        finish("ok", { item = key.itemID, listings = out })
    end,

    ITEM_SEARCH_RESULTS_ADDED = function(key) trace("ITEM_SEARCH_RESULTS_ADDED", "item=" .. tostring(key.itemID)) end,

    -- The auction channel (section 9), whoever sent the request.
    AUCTION_HOUSE_THROTTLED_MESSAGE_SENT = function()
        trace("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
        chan.queued, chan.wait = nil, chan.wait or GetTime()
    end,
    AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED = function()
        trace("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED")
        chan.wait, chan.queued = nil, nil
    end,
    AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED = function()
        trace("AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED")
        chan.queued = chan.queued or GetTime()
    end,
    AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED = function() trace("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED"); log("auction message dropped") end,
    AUCTION_HOUSE_THROTTLED_SYSTEM_READY = function() log("auction channel ready") end,

    -- The client's mail-money Accept dialog (section 5.2): the seq of the `mail` that showed it.
    SECURE_TRANSFER_CONFIRM_TAKE_MAIL_MONEY = function()
        S.mailMoney, S.mailSeq = true, cmd and cmd.verb == "mail" and cmd.seq or 0
        post({ kind = "mailmoney", seq = S.mailSeq })
    end,
    SECURE_TRANSFER_CANCEL = function() S.mailMoney, S.mailSeq = false, 0 end,
    PLAYER_MONEY = function() if S.mailMoney then S.mailMoney, S.mailSeq = false, 0 end end,
    UI_ERROR_MESSAGE = function(_, message)   -- e.g. a vendor that refuses an item
        if not (cmd and cmd.phase == "ticker") then return end
        log("%s: %s", cmd.verb, message)
        -- the vendor's own refusal of the last sale: refused at once (another error, e.g. a repair, is not one)
        local p = cmd.verb == "sell" and cmd.sale
        if p and message == ERR_VENDOR_DOESNT_BUY then
            post({ kind = "refused", seq = cmd.seq, item = p.id, count = p.count, why = 1 })
            cmd.sale = nil
        end
    end,
}

local f = CreateFrame("Frame")
for e in pairs(ON) do f:RegisterEvent(e) end
f:SetScript("OnEvent", function(_, e, ...) ON[e](...) end)
