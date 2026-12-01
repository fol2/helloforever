-- HelloTrade v1 (docs/specs/414.md): runs the trading app's commands in the game and keeps the
-- live state that the trade strip sends. HelloTrade decides nothing: each `/ht <seq> <verb> <args>`
-- does what it names and no more (section 10). It presses no key and casts nothing
-- (docs/code-standards.md, rule 3).
--
-- The trade strip encoder (Strip.lua, plan task 2) reads two things and nothing else:
--   HelloTrade.state     the header (section 5.2); call HelloTrade.refresh() before each frame
--   HelloTrade.messages  quotes, results and raw events (section 5.3), each with a number `n`
-- state.mode true: draw the whole area; state.tail true: draw the header only (section 4); else nothing.
--
-- Restricted calls (StartCommoditiesPurchase, PlaceBid) run only inside the slash command's own
-- hardware event; ConfirmCommoditiesPurchase runs only inside COMMODITY_PRICE_UPDATED (P2).
-- Section 8's lifecycle table is the only rule for cancel, mode off, a time-out and a reload: see
-- stop() (cancel and mode off), expire() (no answer in 10 s); a reload drops everything but
-- HelloTradeDB, so a running command ends with no result.

local WAIT, WEDGE, TAIL = 10, 20, 2                     -- s: an answer, the channel, the header tail
local MAIL_TICK, MAIL_PENDING, MAIL_MONEY = 0.4, 10, 60 -- s
local SELL_TICK, BAGS = 0.2, 5                          -- s; bags 0 (the backpack) to 5 (the reagent bag)
local WINDOW, LOG_MAX, MSG_MAX = 1024, 500, 64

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

local function db()
    if type(HelloTradeDB) ~= "table" then HelloTradeDB = {} end
    local d = HelloTradeDB
    if type(d.settings) ~= "table" then d.settings = {} end
    if type(d.settings.sellList) ~= "table" then d.settings.sellList = {} end   -- item id -> true
    -- the last WINDOW seqs received, oldest first, and each one's result ("pending" until it has one)
    if type(d.seen) ~= "table" or type(d.seen.list) ~= "table" or type(d.seen.result) ~= "table" then
        d.seen = { list = {}, result = {} }
    end
    if type(d.log) ~= "table" then d.log = {} end
    return d
end

local function log(fmt, ...)
    local l = db().log
    l[#l + 1] = date("%Y-%m-%d %H:%M:%S ") .. string.format(fmt, ...)
    while #l > LOG_MAX do table.remove(l, 1) end
end

local function post(m)
    msgN = msgN + 1
    m.n, m.t = msgN, GetTime()
    local q = H.messages
    q[#q + 1] = m
    while #q > MSG_MAX do table.remove(q, 1) end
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
local function report(seq, result, m)
    m = m or {}
    m.kind, m.seq, m.result = "result", seq, result
    post(m)
    S.seq, S.result = seq, result
    if seq > 0 then db().seen.result[seq] = result end
    log("%d %s", seq, result)
    H.refresh()
end

local function finish(result, m)
    local c = cmd
    cmd = nil
    m = m or {}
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

-- Mode on or off, answered (section 4): mode off starts the header tail. Answers given while nothing
-- was drawn (`off`, `none`) stay in HelloTrade.messages, which the strip sends before the scan, so
-- they are read first after mode on; the header shows mode on's own answer (section 6).
local function setMode(seq, on)
    if not on then stop() end
    S.mode = on
    db().settings.mode = on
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
    c.i = math.min(c.i, (GetInboxNumItems()))
    if c.i < 1 then return finish("ok") end
    local _, _, _, _, money, cod, _, items, _, _, _, canReply, _, count, link = GetInboxHeaderInfo(c.i)
    if cod > 0 then return finish("ok", { stop = "cod" }) end
    if money > 0 or (items or 0) > 0 then
        c.last = link and tonumber(link:match("item:(%d+)"))
        AutoLootMailItem(c.i)
        c.taken = c.taken + 1   -- gold from a player arrives only once its dialog is accepted
        post({ kind = "mail", seq = c.seq, sender = canReply and "player" or "system", item = c.last,
            count = count, items = items, listed = money })
    end
    c.i = c.i - 1
end

-- Sell: one slot a tick, read again just before (section 6, `sell`).
local function sellTick()
    local c = cmd
    if not S.merchant then return finish("closed") end
    local s = table.remove(c.q, 1)
    if not s then return finish("ok") end
    local info = C_Container.GetContainerItemInfo(s.bag, s.slot)
    if not info or info.itemID ~= s.id or info.hasNoValue then   -- changed, or the vendor pays nothing
        return post({ kind = "sell", seq = c.seq, item = s.id, skipped = info and info.itemID == s.id and "novalue" or "changed" })
    end
    c.last = s.id
    C_Container.UseContainerItem(s.bag, s.slot)
    c.sold = c.sold + 1   -- until a UI error says the vendor refused it
    post({ kind = "sell", seq = c.seq, item = s.id, count = info.stackCount,
        listed = (select(11, C_Item.GetItemInfo(s.id)) or 0) * info.stackCount })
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
        cmd = { seq = seq, verb = "bid", phase = "money" }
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
        return "pending"
    end,
    mail = function(seq, a)
        if #a > 0 then return "bad" end
        if not S.mailbox then return "closed" end
        if cmd then return "busy" end
        cmd = { seq = seq, verb = "mail", phase = "ticker", i = (GetInboxNumItems()), taken = 0, money0 = GetMoney() }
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
                if info and want[info.itemID] then q[#q + 1] = { bag = bag, slot = slot, id = info.itemID } end
            end
        end
        cmd = { seq = seq, verb = "sell", phase = "ticker", q = q, sold = 0, money0 = GetMoney() }
        cmd.ticker = C_Timer.NewTicker(SELL_TICK, sellTick)
        return "pending"
    end,
}

-- `/ht <seq> <verb> <args>` (section 6). The slash command is the hardware event.
local function run(line)
    local seq, verb, rest = line:match("^%s*(%d+)%s+(%a+)(.*)$")
    if not seq then   -- typed by a person: `/ht mode on|off` and `/ht cancel` need no seq (answered as 0)
        verb, rest = line:match("^%s*(%a+)(.*)$")
        if verb ~= "mode" and verb ~= "cancel" then return report(0, "bad") end
        seq = 0
    else
        seq = tonumber(seq)
        if seq < 1 or seq > 65535 then return report(0, "bad") end
        local w = db().seen
        if w.result[seq] then return report(seq, w.result[seq]) end   -- a repeat: answered, not run
        w.list[#w.list + 1], w.result[seq] = seq, "pending"
        while #w.list > WINDOW do w.result[table.remove(w.list, 1)] = nil end
    end
    local a = {}
    for word in rest:gmatch("%S+") do a[#a + 1] = word end
    local v = VERBS[verb]
    if not v then return report(seq, "bad") end
    if not S.mode and verb ~= "mode" and verb ~= "cancel" then return report(seq, "off") end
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
    end,
    AUCTION_HOUSE_SHOW = function() S.house = true end,
    AUCTION_HOUSE_CLOSED = function() S.house, cancelQuote = false, false end,
    MAIL_SHOW = function() S.mailbox = true end,
    MAIL_CLOSED = function() S.mailbox = false end,
    MERCHANT_SHOW = function() S.merchant = true end,
    MERCHANT_CLOSED = function() S.merchant = false end,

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
        if answered("bid") then return finish("failed", { error = err }) end
        raw("AUCTION_HOUSE_SHOW_ERROR", err)
    end,
    ITEM_SEARCH_RESULTS_UPDATED = function(key, newAuction)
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
            end
        end
        finish("ok", { item = key.itemID, listings = out })
    end,

    -- The auction channel (section 9), whoever sent the request.
    AUCTION_HOUSE_THROTTLED_MESSAGE_SENT = function() chan.queued, chan.wait = nil, chan.wait or GetTime() end,
    AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED = function() chan.wait, chan.queued = nil, nil end,
    AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED = function() chan.queued = chan.queued or GetTime() end,
    AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED = function() log("auction message dropped") end,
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
        -- only the vendor's own refusal undoes the last sale (another error, e.g. a repair, does not)
        local refused = cmd.verb == "sell" and cmd.last ~= nil and message == ERR_VENDOR_DOESNT_BUY
        post({ kind = "uierror", seq = cmd.seq, verb = cmd.verb, item = cmd.last, error = message, refused = refused })
        log("%s: %s (item %s)", cmd.verb, message, tostring(cmd.last))
        if refused then cmd.sold, cmd.last = cmd.sold - 1, nil end
    end,
}

local f = CreateFrame("Frame")
for e in pairs(ON) do f:RegisterEvent(e) end
f:SetScript("OnEvent", function(_, e, ...) ON[e](...) end)
