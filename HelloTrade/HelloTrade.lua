-- HelloTrade v1 (docs/specs/414.md): runs the trading app's commands in the game and keeps the
-- live state that the trade strip sends. HelloTrade decides nothing: each `/ht <seq> <verb> <args>`
-- does what it names and no more (section 10). It presses no key and casts nothing
-- (docs/code-standards.md, rule 3).
--
-- The trade strip (Strip.lua, docs/specs/414-strip.md section 8) reads two things and nothing else:
--   HelloTrade.state     the header (section 5.2); it calls HelloTrade.refresh() before each frame
--   HelloTrade.messages  each with a number `n` and a kind; the strip carries the kinds of 414-strip
--                        section 8 (result, quote, listing, bid, mail taken, sold, refused, deposit, posted,
--                        unposted, not done, expired, bagged, hover, price, bags, emptied, keys, ownkeys, invoice, sent,
--                        mail left, mail row)
--                        with its fields
-- state.mode true: draw the whole area; state.tail true: draw the header and messages (section 4).
-- state.owned: the newest owned-list snapshot (section 14.3), a new table for each snapshot; nil before the first.
-- state.ownedCommand: the newest snapshot an `owned` command made (also state.owned until a newer one comes).
--
-- Restricted calls (StartCommoditiesPurchase, PlaceBid, PostCommodity, CancelAuction) run only inside the slash
-- command's own hardware event; ConfirmCommoditiesPurchase runs only inside COMMODITY_PRICE_UPDATED (P2).
-- HelloTrade never calls ConfirmPostCommodity (section 14.2).
-- Section 8's lifecycle table is the only rule for cancel, mode off, a time-out and a reload: see
-- stop() (cancel and mode off), expire() (no answer in 10 s); a reload drops everything but
-- HelloTradeDB, so a running command ends with no result.

local WAIT, WEDGE, TAIL = 10, 20, 2                     -- s: an answer, the channel, the header tail
local MAIL_TICK, MAIL_PENDING, MAIL_MONEY, MAIL_SETTLE, MAIL_KEPT = 0.4, 10, 60, 5, 600 -- s
local MAIL_TAKE_MAX = 75     -- s: 0.4.37, a take's effect at the latest (an Accept dialog's 60, a pending 10, a settle 5)
local MAIL_INBOX_WAIT = 15   -- s: 0.4.27, no inbox update and an empty inbox: the latest wait (414 section 15.18)
local PAID_WAIT = 10   -- s: 0.4.40, a buy's purse fall after its success event, then the quote's total (414 section 6)
local SELL_TICK, SALE_WAIT, BAGS, BAG_WAIT, SEARCH_POLL = 0.2, 1, 5, 1, 0.2 -- s; s; bags 0 (the backpack) to 5 (the reagent bag)
local KEYS_MAX, RESERVE = 12, 128   -- 15.11: the most keys a `keys` message lists; the strip's message reserve (bytes)
local WINDOW, LOG_MAX, MSG_MAX = 1024, 500, 64
local LIST_ROWS = 16   -- 0.4.46: `mail list`'s rows a tick: this list and the reader keep the last 64 messages (MSG_MAX)
-- 15.19 (0.4.26): `send`: at most SEND_MAX pieces; POSTAGE copper a piece, at least one (a guess: plan/06 L34); the proof's
-- end (s); the fixed subject. `vendor`: the vendor option's icon (proved live on this client, plan/06 L35; the client's
-- options name no kind since 10.0, so the icon is the only sign); the merchant's end (s).
local SEND_MAX, POSTAGE, SEND_WAIT, SUBJECT = 12, 30, 5, "HelloTrade"
local SEND_SLOTS = 12   -- the client's ATTACHMENTS_MAX_SEND (Blizzard_MailFrame): the send form's attachment slots
local VENDOR_ICON, VENDOR_WAIT = 132060, 8   -- 0.4.45: 8 s, the companion's own wait for the merchant (was 3)
local FPS_MAX = 240                                     -- per-minute frame-rate records kept (4 h of mode on)
local LIST_MAX, U32, U48 = 1000, 2 ^ 32 - 1, 2 ^ 48 - 1 -- the owned list's rows and its number limits (14.3)
-- The answers a post or unpost can get during its own call (14.3, step 5): held until the call returns.
local HOLD = { AUCTION_HOUSE_AUCTION_CREATED = true, AUCTION_HOUSE_SHOW_ERROR = true, AUCTION_HOUSE_POST_ERROR = true,
    AUCTION_HOUSE_POST_WARNING = true, AUCTION_CANCELED = true }

BINDING_HEADER_HELLOTRADE = "HelloTrade"
BINDING_NAME_HELLOTRADE_MODE = "Trader mode on or off"

HelloTrade = {
    GEAR = false,   -- search and bid answer `unsupported` until plan task L1 passes (spec section 3)
    messages = {},
    state = { mode = false, tail = false, house = false, mailbox = false, merchant = false, gossip = false, money = 0,
        free = 0, seq = 0, age = 0, channel = "ok", mailMoney = false, mailSeq = 0 },
}
local H, S = HelloTrade, HelloTrade.state

local cmd           -- the running command: { seq, verb, phase = "quote"|"money"|"search"|"owned"|"ticker", req, ... }
local req           -- HelloTrade's auction request in flight:
                    -- { kind = "start"|"confirm"|"bid"|"search"|"post"|"owned"|"unpost", at }
local window        -- 14.6: the last post's or unpost's window { seq, sends, own }, open until the next such call
local ON            -- the event handlers (below)
local made = 0      -- owned-list snapshots made this session (each snapshot's `n`)
local cancelQuote   -- a buy was cancelled or timed out before its quote: the quote gets a cancel
local listed = {}   -- auction id -> buyout, from the last search's results
local function keyStr(k) return ("%s:%s:%s"):format(tostring(k.itemID), tostring(k.itemLevel), tostring(k.itemSuffix)) end
local chan = {}     -- the auction channel: wait = first send with no response, queued = first queue
local resultAt, msgN = -math.huge, 0   -- resultAt: when the header tail last (re)started
-- 0.4.31 (plan/06 L42): the last `owned` call and `post` call ({ seq, at }) and the last throttled response (GetTime()),
-- for the log line of each OWNED_AUCTIONS_UPDATED
local ownedCall, postCall, lastResponse
local function since(c) return c and ("%d +%.3f s"):format(c.seq, GetTime() - c.at) or "none" end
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
-- 15.1 (0.4.11), the search probe log: a bare key's query (a one-number `search`, a `price`) opens a window of PROBE s
-- in which the same events, and each COMMODITY_SEARCH_RESULTS_UPDATED, go to the log as "probe" with gear off. Facts
-- only: results and channel events name no request, so the log's reader times them, never HelloTrade.
local PROBE = 30
local win   -- the window: { close = GetTime() it closes at, ended = its end line written }; nil before the first
local function probing() return win ~= nil and not win.ended and GetTime() < win.close end
-- 0.4.36 (15.1, the house-open log): for OPEN s after each AUCTION_HOUSE_SHOW the four channel events below go to the
-- log as `open`. Live on 6 Dec 2026 an open at 21:51:51 got no owned update at all, and the log held no channel event.
-- SYSTEM_READY (about twice a second, 0.4.34) and the search events stay out: the window's lines are for the channel.
local OPEN, openUntil = 30, -math.huge
local OPEN_EVENTS = { AUCTION_HOUSE_THROTTLED_MESSAGE_SENT = true, AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED = true,
    AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED = true, AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED = true }
local function trace(name, extra)
    local tag = H.GEAR and "L1" or probing() and "probe" or OPEN_EVENTS[name] and GetTime() < openUntil and "open"
    if tag then log("%s %s t=%.3f%s", tag, name, GetTime(), extra and (" " .. tostring(extra)) or "") end
end
-- Its end line, once a window: `at` is the cutoff (nothing after it was logged), `t` when the line was written.
local function endWindow(w)
    if w.ended or GetTime() < w.close then return end
    w.ended = true
    log("probe end at=%.3f t=%.3f", w.close, GetTime())
end
-- A bare key's query: an expired window's end first, then the window open (a new one, or the open one moved on).
local function openWindow()
    if win then endWindow(win) end
    if not win or win.ended then win = { close = 0 } end
    local w = win
    w.close = GetTime() + PROBE
    C_Timer.After(PROBE, function() endWindow(w) end)   -- a moved window's earlier timer finds it still open
end

local function post(m)
    msgN = msgN + 1
    m.n, m.t = msgN, GetTime()
    local q = H.messages
    if m.kind == "hover" then   -- state, not an event (414 section 15.3): only the newest is kept
        for i = #q, 1, -1 do if q[i].kind == "hover" then table.remove(q, i) end end
    end
    q[#q + 1] = m
    local hover = 0   -- the one hover is not one of the MSG_MAX: it pushes out no answer, and none pushes it out
    for _, x in ipairs(q) do if x.kind == "hover" then hover = 1 end end
    while #q > MSG_MAX + hover do table.remove(q, q[1].kind == "hover" and 2 or 1) end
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
local function bagCount(id) return bagCounts()[id] or 0 end
local function slotCount()   -- the bag slots over bags 0 to BAGS (15.2)
    local n = 0
    for bag = 0, BAGS do n = n + C_Container.GetContainerNumSlots(bag) end
    return n
end
local function itemsIn(bag)   -- the items one bag holds (15.9)
    local n = 0
    for s = 1, C_Container.GetContainerNumSlots(bag) do
        if C_Container.GetContainerItemInfo(bag, s) then n = n + 1 end
    end
    return n
end
-- 15.9: the cursor's item GUID; nil when it holds no item or a read raises. A blank one matches nothing: a thing
-- with a blank GUID is refused before any call (why 14).
local function cursorGuid()
    local ok, g = pcall(function()
        local loc = C_Cursor.GetCursorItem()
        return loc and C_Item.GetItemGUID(loc)
    end)
    return ok and g or nil
end
-- 15.9: one read of an `empty`: whether its thing is in its place (that place's GUID, not locked), the items left in
-- its slot's bag and the bag now in that slot (0: none). A read that raises: not there, 255 and 255.
local function settled(c)
    local ok, here, left, bag = pcall(function()
        local i = C_Container.GetContainerItemInfo(c.to[1], c.to[2])
        local g = i and not i.isLocked and C_Item.GetItemGUID(ItemLocation:CreateFromBagAndSlot(c.to[1], c.to[2]))
        return g == c.guid, itemsIn(c.slot), GetInventoryItemID("player", c.inv) or 0
    end)
    if not ok then return { false, 255, 255 } end
    return { here, left, bag }
end
-- 15.2, 15.9: one read of a `bag`: whether its bag slot holds this very bag (that slot's GUID; a second copy of the
-- bag has another). A read that raises: not there.
local function equippedHere(c)
    local ok, here = pcall(function()
        return GetInventoryItemID("player", c.inv) ~= nil
            and C_Item.GetItemGUID(ItemLocation:CreateFromEquipmentSlot(c.inv)) == c.guid
    end)
    return ok and here
end
-- 15.9: a `bag` or `empty` from its first read to its last call. A read that raises before any call gives `failed`,
-- once, with nothing called; the command ends (rule 10).
local function guarded(verb, seq, fn)
    local ok, r = pcall(fn)
    if ok then return r end
    if cmd and cmd.seq == seq then cmd = nil end
    log("%s %d: a read raised: %s", verb, seq, tostring(r))
    return "failed"
end

-- An owned row's band (D5: 0 Short, 1 Medium, 2 Long, 3 Very Long) from its seconds, by the bands' own bounds:
-- under 30 min, to 2 h, to 12 h, over 12 h. This client gives the seconds and no band (L10, #485); 255 for neither.
local function band(secs)
    if not secs then return 255 end
    return secs < 1800 and 0 or secs < 7200 and 1 or secs <= 43200 and 2 or 3
end

-- The owned list (14.3): a new snapshot from the client's own list. `seq` 0 and no item for a passive one.
-- `check of`, `sends` and `own calls` are the open window's (14.6) at this snapshot.
local function snapshot(seq, item)
    local AH = C_AuctionHouse
    local n = AH.GetNumOwnedAuctions()
    local rows, missing = {}, math.max(0, n - LIST_MAX)   -- the rows past the 1,000th are left out
    local first   -- #483: the client's own row behind rows[1], to log which time field it fills
    for i = 1, math.min(n, LIST_MAX) do
        local a = AH.GetOwnedAuctionInfo(i)
        local price = a and a.buyoutAmount or 0
        if a and a.auctionID <= U32 and a.itemKey.itemID <= U32 and a.quantity <= U32 and price <= U48 then
            rows[#rows + 1] = { auction = a.auctionID, item = a.itemKey.itemID, qty = a.quantity, price = price,
                left = a.timeLeft or band(a.timeLeftSeconds), status = a.status }
            first = first or a
        else
            missing = missing + 1
        end
    end
    local w = window or { seq = 0, sends = 0, own = 0 }
    made = made + 1
    if first then log("owned row 1: band %s, seconds %s", tostring(first.timeLeft), tostring(first.timeLeftSeconds)) end
    S.owned = { n = made, seq = seq or 0, full = AH.HasFullOwnedAuctionResults() and missing == 0, count = #rows,
        missing = missing, item = item or 0, bags = item and bagCount(item) or 0, checkOf = w.seq, sends = w.sends,
        own = w.own, rows = rows }
    if (seq or 0) ~= 0 then S.ownedCommand = S.owned end   -- the strip keeps a command's snapshot first (414-strip section 8)
    log("owned list: seq %d, %d rows, %d missing", seq or 0, #rows, missing)
    if H.wake then H.wake() end
end

-- Mail: what the client has handed over since the last look, as `mail taken` messages (414-strip section 8), with
-- the sender kind of the mail taken last (1 the auction house, 2 a player, 3 another): each item by the bag change;
-- the money by the mail's own header (c.took): its header money once the mail is gone or holds no money. The purse is
-- not used: a sale's money can reach GetMoney() after the client's mail command has ended (live, 3 Dec 2026), and a
-- rise names no mail.
local function mailTaken(c)
    local now = bagCounts()
    for id, n in pairs(now) do
        local more = n - (c.bags[id] or 0)
        if more > 0 then
            post({ kind = "mail taken", seq = c.seq, sender = c.sender, item = id, count = more, money = 0 })
            local w = c.wait   -- 0.4.37: the last take moved an item of its own, within its deadline
            if w and w.ids[id] and GetTime() - w.at < MAIL_SETTLE then w.seen = true end
            if w and w.ids[id] then   -- 0.4.39: the units of the last take still to show
                local want = w.ids[id] - more
                w.ids[id] = want > 0 and want or 0
            end
            local left = (c.expect[id] or 0) - more
            c.expect[id] = left > 0 and left or nil
        end
    end
    c.bags = now
end
-- A mail is known by what its header says (sender, subject, money), never by its row or the inbox's count: the client
-- can refill rows and refresh the inbox. The number of mails that still show money and match a key:
local function mailKey(from, subject, money) return table.concat({ tostring(from), tostring(subject), money }, "\n") end
local function mailsLike(key)   -- and the least time left (s) of any of them: a mail can expire instead of paying
    local n, left = 0, math.huge
    for i = 1, (GetInboxNumItems()) do
        local _, _, from, subject, money, _, days = GetInboxHeaderInfo(i)
        if (money or 0) > 0 and mailKey(from, subject, money) == key then
            n, left = n + 1, math.min(left, (days or 0) * 86400)
        end
    end
    return n, left
end
-- The keys of mails a take left unsettled, with GetTime() (the machine's uptime: it goes on across a /reload), kept in
-- HelloTradeDB: such a mail can still pay later, so for MAIL_KEPT s a drop of its key is not tied to a new take. A take
-- writes its key before the client's call and removes it once its money is posted, so a /reload in between keeps it. A
-- time ahead of now (a restarted machine) is stale; stale keys go at each take.
local function fresh(at, now) return type(at) == "number" and now >= at and now - at < MAIL_KEPT end
local function unsettled()
    local d = db()
    if type(d.unsettled) ~= "table" then d.unsettled = {} end
    return d.unsettled
end

-- The client's own mail calls, seen by post-hooks (hooksecurefunc changes nothing for the client), set at a `mail`:
-- `foreign` counts the mail calls this addon did not make (a person's take, delete or send-back); the mail-money
-- dialog's Accept is its button's C_SecureTransfer.TakeMailMoney call. Each hook is set once; one the client refuses is
-- tried again at the next `mail`, which runs only once the five plain mail calls' hooks are set (0.4.5: the Accept's may be
-- refused; hookMail).
local hooks = { set = {}, ours = false, foreign = 0, dialog = false }   -- dialog: the shown one is HelloTrade's take's
local function onAccept()
    S.mailMoney, S.mailSeq = false, 0
    local t = cmd and cmd.verb == "mail" and cmd.took
    if hooks.dialog and t and t.dialog then t.accepted = true end   -- only the take's own dialog
    hooks.dialog = false
    log("mail: Accept seen")   -- plan/06 L16: the secure button's call runs this post-hook
end
local function onMailCall() if not hooks.ours then hooks.foreign = hooks.foreign + 1 end end
local HOOKS = { "AutoLootMailItem", "TakeInboxMoney", "TakeInboxItem", "DeleteInboxItem", "ReturnInboxItem" }
local function hookMail()   -- nil when the five mail calls' hooks are set, else the first error
    for _, name in ipairs(HOOKS) do
        if not hooks.set[name] then
            local ok, err = pcall(hooksecurefunc, name, onMailCall)
            if not ok then return tostring(err) end
            hooks.set[name] = true
        end
    end
    -- 0.4.5: the Accept button's hook may be refused (live, 3 Dec 2026: 0.4.3's `mail` answered `unsupported`; which
    -- hook is plan/06 L19; the hypothesis: Blizzard_SecureTransferUI's `UseSecureEnvironment: 1`). Without it the end
    -- of an Accept dialog cannot be seen: `mail` opens none (a player's mail with money is left), and none is followed.
    if not hooks.set.TakeMailMoney then
        local ok, err = pcall(function() hooksecurefunc(C_SecureTransfer, "TakeMailMoney", onAccept) end)
        if ok then hooks.set.TakeMailMoney, hooks.acceptErr = true, nil else
            -- 0.4.38: what the hook was given, measured (L19: the client's error is a usage error; is the table or the
            -- function missing at that moment?)
            local st = C_SecureTransfer
            local okFn, fn = pcall(function() return st.TakeMailMoney end)
            hooks.acceptErr = ("%s (C_SecureTransfer: %s; its TakeMailMoney: %s)"):format(tostring(err), type(st),
                type(st) ~= "table" and "-" or okFn and type(fn) or "unreadable")
        end
    end
end

-- The money of the mail taken last (c.took): posted once one fewer mail like it shows money (any of them pays the same,
-- from the same sender), only when nothing else can explain that drop. True once it is settled: posted, or no message
-- with a log line that says why. No message: a close (even one the mailbox opens again after: the inbox then shows
-- nothing to tell); this take's Accept dialog cancelled, or shown and its Accept not seen; a mail alike an earlier take
-- left unsettled; a mail call this addon did not make since the take; another player's mail alike in the inbox at the
-- take (a person can send it back); the mail still showing its money MAIL_SETTLE s after the take, or after the first
-- tick that sees the client free when it was busy with it, or at the command's end (`final`); a mail alike whose days left ran out since the take (it can have expired).
-- A full inbox (a mail alike can have moved out of view).
-- The client loads only the newest mails of a full inbox (GetInboxNumItems: shown, total): a refresh can move a mail out
-- of view with its money, and mails in and out of view can arrive and expire meanwhile, so no count tells what left.
local function outOfView()
    local shown, total = GetInboxNumItems()
    return total ~= nil and total > shown
end
local function mailMoney(c, now, final)
    local t = c.took
    if not t then return true end
    local why, moved   -- moved (0.4.37): the take had an effect (c.wait), as the money shows it
    if not S.mailbox or c.closed then
        why = "the mailbox closed before its money was seen taken"
    elseif not t.busy and now - t.at >= MAIL_SETTLE then   -- a drop first seen this late cannot be timed to the take (review of #505)
        why = t.cancelled and "its Accept dialog was cancelled"
            or ("its money was not seen leaving within %d s after the client was last busy"):format(MAIL_SETTLE)
        moved = t.cancelled or t.accepted   -- 0.4.37: a cancel or an Accept seen is the take's answer
    elseif mailsLike(t.key) < t.like then
        moved = true   -- a mail alike left its money, whichever mail it was
        why = t.cancelled and "its Accept dialog was cancelled"
            or (t.dialog and not t.accepted) and "its Accept dialog's Accept was not seen"
            or t.ambiguous and "a mail alike that an earlier take left unsettled can have paid instead"
            or hooks.foreign ~= t.foreign and "a mail call this addon did not make ran meanwhile"
            or (t.sender == 2 and t.like > 1) and "another player's mail alike can have gone instead"
            or now >= t.expires and "a mail alike can have expired meanwhile (the client's days left)"
            or outOfView() and "the inbox holds more mails than it shows: a mail alike can have moved out of view"
        if not why then
            post({ kind = "mail taken", seq = c.seq, sender = t.sender, item = 0, count = 0, money = t.money })
            log("mail %d: mail %d's money %d posted", c.seq, t.i, t.money)   -- plan/06 L16's order
            unsettled()[t.key] = nil
            c.took = nil
            if c.wait then c.wait.seen = true end
            return true
        end
    elseif not final then
        return false
    else
        why = t.cancelled and "its Accept dialog was cancelled"
            or "it still showed its money when the command or its wait (MAIL_TAKE_MAX) ended"
        moved = t.cancelled or t.accepted
    end
    log("mail %d: mail %d, no money message: %s", c.seq, t.i, why)
    -- a declined mail pays only after a new take; else (or with an earlier take's key alike) it can still pay
    unsettled()[t.key] = (not t.cancelled or t.ambiguous) and now or nil
    c.took = nil
    if moved and c.wait then c.wait.seen = true end
    return true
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

-- 15.2, 15.9 (0.4.18): why a move's calls stopped, as the `not done` why of a `failed` end (the client raised: 23)
local STOP = { ["the cursor did not get it"] = 14, ["its slot filled"] = 22, ["its place filled"] = 22,
    ["the put-down did not take"] = 24, none = 25, ["the client asks to bind it"] = 26,
    ["an attachment is not its piece"] = 34 }   -- 15.19
local function stopCode(why) return why:find("^the client raised") and 23 or STOP[why] end
local function stopped(c, verb, id)   -- `not done` as notDone writes it (defined below)
    post({ kind = "not done", seq = c.seq, verb = verb, id = id, why = c.stop, error = c.err or 0 })
    log("%d not done: verb %d, id %s, why %d, error %d", c.seq, verb, tostring(id), c.stop, c.err or 0)
end

-- 0.4.41 (plan/06 L38): the one log line of each end of a `bid`, facts only. A field never read is `none`: the auction
-- and the buyout when the command's words did not parse, the purse at the call when no call was made. The purse is
-- `GetMoney()` as the client shows it; a fall after the end is the strip's header to read.
local function bidLine(seq, auction, buyout, result, purse)
    local function n(v) return v and ("%d"):format(v) or "none" end
    log("%d bid: auction %s, buyout %s, %s; purse at the call %s, at the end %d", seq, n(auction), n(buyout), result,
        n(purse), GetMoney())
end

local function finish(result, m)
    local c = cmd
    cmd = nil
    m = m or {}
    if c.verb == "mail" and c.closed then result = "closed" end   -- a close comes before a cancel or a mode off
    if c.verb == "mail" then
        if not c.list then mailTaken(c) end   -- 0.4.46: a list takes nothing, so a rise in the bags is not its own
        mailMoney(c, GetTime(), true)
        for id, n in pairs(c.expect) do log("mail %d: item %d x%d not seen in the bags", c.seq, id, n) end   -- 0.4.22
        if c.room and result == "ok" and not m.stop then m.stop = "full" end   -- 0.4.44: a mail was left for room
        -- 0.4.44: the mails the client still shows, before the result (none after a close: the inbox shows nothing)
        local left, total = GetInboxNumItems()
        if not c.closed and left > 0 then
            local why = c.room and 1 or c.first and c.taken >= c.first and 2 or 3
            post({ kind = "mail left", seq = c.seq, left = left, why = why, free = c.room and c.room.free or 0,
                pieces = c.room and c.room.items or 0, total = total or left })   -- 0.4.47: the total
        end
    end
    if c.verb == "sell" then settle(c, true) end
    if c.verb == "bid" then   -- a bid whose call was made; one refused before it: run
        post({ kind = "bid", seq = c.seq, auction = c.auction, result = result })
        bidLine(c.seq, c.auction, c.buyout, result, c.purse)
    end
    if c.poll then c.poll:Cancel() end   -- 15.1: a commodity search's look at the client's state
    if result == "noanswer" and c.verb == "search" and c.item then   -- 15.1 (0.4.11): what the client held at the end
        local ok, info, held = pcall(function()   -- a read that raises still lets it end
            local k = C_AuctionHouse.MakeItemKey(c.item)
            return C_AuctionHouse.GetItemKeyInfo(k) ~= nil, C_AuctionHouse.HasSearchResults(k)
        end)
        log("search %d noanswer: %s", c.item, ok and ("item info %s, results held %s"):format(tostring(info),
            tostring(held)) or ("the reads failed: " .. tostring(info)))
    end
    if c.verb == "bag" then   -- 15.2: what it did; its own bag still on the cursor (not equipped) put back
        if result == "failed" and c.stop then stopped(c, 4, c.item) end   -- 0.4.18: why, first
        local ok, after = pcall(slotCount)   -- 15.9: 255 when the bags cannot be read
        post({ kind = "bagged", seq = c.seq, item = c.item, inv = c.inv, before = c.before, after = ok and after or 255 })
        if cursorGuid() == c.guid then log("bag %d: its bag is on the cursor at the end (left there)", c.seq) end
    end
    if c.verb == "empty" then   -- 15.9: from the read that decided its end (a cancel: one read now); never the cursor
        if result == "failed" and c.stop then stopped(c, 7, c.slot) end   -- 0.4.18: why, first
        local r = c.read or settled(c)
        post({ kind = "emptied", seq = c.seq, slot = c.slot, item = r[1] and c.item or 0, left = r[2], bag = r[3] })
        if cursorGuid() == c.guid then log("empty %d: its item is on the cursor at the end (left there)", c.seq) end
    end
    if c.verb == "send" or c.verb == "vendor" then   -- 15.19: why it ended without its proof (verb 8 or 9), as 15.14
        if (result == "failed" or result == "noanswer") and c.stop then stopped(c, c.verb == "send" and 8 or 9, 0) end
        if c.verb == "send" and (result == "failed" or result == "refused") then
            pcall(ClearSendMail)   -- SendMail was never called: what it attached goes back
        elseif c.verb == "send" and result ~= "ok" then   -- SendMail ran: the mail may have gone
            log("send %d: no proof: the draft is left as it is (its state is not known)", c.seq)
        end
    end
    if c.ticker then   -- what was taken or sold, and the money it truly brought in
        c.ticker:Cancel()
        -- ponytail: the purse change over the command; a purchase the player makes meanwhile counts against
        -- it (rare: the app sends nothing else while mail or sell runs)
        m.taken, m.sold, m.money = c.taken, c.sold, GetMoney() - c.money0
    end
    if c.called then   -- every post or unpost whose call was made ends with its message (14.4)
        local w, fall = c.window, math.max(0, c.purse - GetMoney())
        if c.verb == "post" then
            post({ kind = "posted", seq = c.seq, item = c.item, qty = c.qty, unit = c.unit, duration = c.duration,
                result = result, auction = m.auction or 0, bagsCall = c.bags, bagsEnd = bagCount(c.item), fall = fall,
                sends = w.sends, own = w.own })
        else
            post({ kind = "unposted", seq = c.seq, auction = c.auction, result = result, cost = c.cost, fall = fall,
                sends = w.sends, own = w.own })
        end
    end
    resultAt = GetTime()
    if c.verb == "mail" then S.mailSeq = 0 end
    report(c.seq, result, m)
end

-- 0.4.40, section 6: a commodity buy that succeeded ends `ok` with the copper it took, read as the purse's fall since its
-- confirm. The server can take less than its quote (live 12 Dec 2026: quoted 9300, the purse fell 8500), and the purse
-- may fall after the success event, so the result waits for a fall: at the event, at each PLAYER_MONEY, at most PAID_WAIT s.
-- With no fall by then it ends with the quote's total, and the log says so. The quote message keeps the quote's total.
-- ponytail: any fall in that wait counts as the buy's (nothing else spends while a buy runs: commands are serial)
local function settlePaid(c, late)
    local fall = c.purse - GetMoney()
    if fall > 0 then return finish("ok", { units = c.qty, total = fall }) end
    if late then
        log("buy %d: no purse fall in %d s: ok with the quote's total %d (not measured)", c.seq, PAID_WAIT, c.total)
        return finish("ok", { units = c.qty, total = c.total })
    end
    if not c.succeeded then
        c.succeeded = true
        C_Timer.After(PAID_WAIT, function() if cmd == c then settlePaid(c, true) end end)
    end
end

-- No answer in 10 s (section 8, fourth column).
local function expire()
    local r = req
    req = nil
    if r.kind == "owned" then   -- no whole answer (14.3): the command's snapshot when an update came after the call
        log("owned: %d s, %s", WAIT, r.closed and "the house closed" or r.updated and "updated" or "no update")
        if not (cmd and cmd.req == r) then return end   -- cancelled: no snapshot of its own, no second result
        if r.closed or not r.updated then return finish("noanswer") end
        snapshot(cmd.seq, cmd.item)
        return finish("ok")
    end
    log("%s: no answer in %d s", r.kind, WAIT)
    if cmd and cmd.req == r then
        if r.kind == "start" then cancelQuote = true end
        finish("noanswer")
    end
end

local function send(kind, r)
    r = r or {}
    r.kind, r.at, req = kind, GetTime(), r
    if window then window.own = window.own + 1 end   -- 14.6: every own request counts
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

-- 15.19: a `send` is `sent` once the purse fell by exactly its money and the postage the client asked after the
-- attaches (GetSendMailPrice), and no piece's slot holds that piece (its GUID) any more. Read at the send's return and at each BAG_UPDATE_DELAYED and PLAYER_MONEY after
-- it; neither event, nor MAIL_SEND_SUCCESS, names a mail, so each is only a time to read. A read that raises: not yet.
local function sendProof(c)
    local drop
    local ok, gone = pcall(function()   -- a read that raises (the purse too): not yet; never `failed` after SendMail
        drop = c.purse - GetMoney()
        if drop ~= c.copper + c.price then return false end
        for _, p in ipairs(c.pieces) do
            if C_Container.GetContainerItemInfo(p.bag, p.slot)
                and C_Item.GetItemGUID(ItemLocation:CreateFromBagAndSlot(p.bag, p.slot)) == p.guid then return false end
        end
        return true
    end)
    if not (ok and gone) then return end
    local items = {}
    for _, p in ipairs(c.pieces) do items[#items + 1], items[#items + 2] = p.id, p.count end
    post({ kind = "sent", seq = c.seq, copper = c.copper, postage = drop - c.copper, items = items })
    finish("ok")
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

-- 414 section 15.3, `hover`: what the mouse is over, looked at every 0.1 s in trader mode. A change of `what` or `text`
-- posts a message, at most one each 200 ms (in whole ms, so the clock's rounding never lets one go at 199 ms); the
-- newest state goes then. An unchanged state goes again each 1 s, so a reader that missed it gets it back (state).
local HOVER_TICK, HOVER_GAP, HOVER_AGAIN, HOVER_TEXT = 0.1, 200, 1000, 48   -- s; ms; ms; bytes
local hoverTicker, hoverLast, hoverAt, hoverErr = nil, nil, -math.huge, nil

local function cutText(s, n)   -- at most n bytes, whole UTF-8 characters only
    if #s <= n then return s end
    local i = n + 1
    while i > 1 and s:byte(i) >= 128 and s:byte(i) < 192 do i = i - 1 end   -- back to the character's first byte
    return s:sub(1, i - 1)
end

-- A world object is a tooltip whose primary info comes from the world cursor now: when the mouse leaves the object, the
-- client clears that info and fades the tooltip out (GameTooltipDataMixin:SetWorldCursor), so a fading tooltip is 0.
local function look()
    local shown, what, text = GameTooltip:IsShown(), 0, ""
    if UnitExists("mouseover") then what = 1
    elseif shown then
        local info = GameTooltip:GetPrimaryTooltipInfo()
        if info and info.getterName == "GetWorldCursor" then what = 2
        elseif GameTooltip:GetOwner() ~= UIParent then what = 3 end
    end
    if what > 0 and shown and not InCombatLockdown() then
        local t = GameTooltipTextLeft1:GetText()
        if t and not issecretvalue(t) then text = cutText(t, HOVER_TEXT) end   -- a secret value takes no string call
    end
    return what, text
end

local function hoverTick()
    local ok, what, text = pcall(look)   -- a getter that raises, or a secret in a test: nothing, logged once a load
    if not ok then
        if not hoverErr then hoverErr = tostring(what); log("hover: the look failed, nothing posted: %s", hoverErr) end
        what, text = 0, ""
    end
    local state = what .. ":" .. text
    local ms = math.floor((GetTime() - hoverAt) * 1000 + 0.5)
    if ms < HOVER_GAP or (state == hoverLast and ms < HOVER_AGAIN) then return end
    hoverLast, hoverAt = state, GetTime()
    post({ kind = "hover", seq = 0, what = what, text = text })
end

-- The look on or off with mode; mode on posts the state at its first look 0.2 s or more after the last message.
local function watchHover(on)
    if hoverTicker then hoverTicker:Cancel() end
    hoverTicker, hoverLast = on and C_Timer.NewTicker(HOVER_TICK, hoverTick) or nil, nil
end

-- Mode on or off, answered (section 4): mode off starts the header tail. Answers given while nothing
-- was drawn (`off`, `none`) stay in HelloTrade.messages, which the strip sends before the scan, so
-- they are read first after mode on; the header shows mode on's own answer (section 6).
local function setMode(seq, on)
    if not on then stop() end
    local was = S.mode
    S.mode = on
    db().settings.mode = on
    if on ~= was then sampleFps(on); watchHover(on) end   -- a repeated mode on keeps the minute that runs (#447 review)
    if not on then resultAt = GetTime() end
    report(seq, "ok")
end

local function needAuction()
    if not S.house then return "closed" end
    if cmd or req then return "busy" end
    if H.refresh().channel == "wedged" then return "wedged" end
end

-- 14.3: no throttled message of anyone's waiting for its response (section 9's monitor: sent and not answered, or
-- queued); for a post also the client's own ready flag (U4).
-- chan.waiting counts the messages queued and not yet sent or dropped: a response to an earlier message does not
-- send them (section 9).
local function quiet(posting)
    if chan.wait or (chan.waiting or 0) > 0 then return "busy" end
    if posting and not C_AuctionHouse.IsThrottledMessageSystemReady() then return "busy" end
end

-- 15.19: a `refused` message (kind 7) for a `send` or `vendor` that a check refused before any call: why 28 no piece
-- of that key, 29 a bound piece, 30 the money and postage above the purse, 31 no vendor option, 33 a draft in the send form.
local function refuse(seq, id, count, why)
    post({ kind = "refused", seq = seq, item = id, count = count, why = why })
    log("%d refused: item %d, why %d", seq, id, why)
    return "refused"
end

-- A `not done` message (14.4): verb 1 post, 2 unpost, 3 buy, 4 bag, 5 search, 6 price, 7 empty, 8 send, 9 vendor, 10 mail, 11 destroy; why 1 to 27, 32, 34 to 39 (15); error 0 unless the server's.
local function notDone(seq, verb, id, why, err)
    post({ kind = "not done", seq = seq, verb = verb, id = id, why = why, error = err or 0 })
    log("%d not done: verb %d, id %s, why %d, error %d", seq, verb, tostring(id), why, err or 0)
    return "refused"
end

-- 15.1: what the client knows of an item: "ok" a commodity whose rows it holds (0.4.4: `buy ... upto` counts them); for a non-commodity, "list" when `gear` (the gear switch as
-- the command started) is on, else "refused" (with `not done`, verb 5, why 3); nil while it has no item key info. The
-- state, whoever's request loaded it: nothing has to be credited to a request.
local function itemKnown(seq, id, key, gear)
    local info = C_AuctionHouse.GetItemKeyInfo(key)
    if not info then return end
    if info.isCommodity then return C_AuctionHouse.HasSearchResults(key) and "ok" or nil end
    if gear then return "list" end   -- 15.1: with gear search on, its listings (a bag's, a recipe's: item level 0)
    return notDone(seq, 5, id, 3)
end

-- 0.4.25: the client knows the item as a commodity (its bare key's info; nil info: not known)
local function commodity(id)
    local info = C_AuctionHouse.GetItemKeyInfo(C_AuctionHouse.MakeItemKey(id))
    return info ~= nil and info.isCommodity == true
end

-- 15.1: each key's item-search queries whose answer is not proven, HelloTrade's own and the client's (its house frame,
-- seen by post-hooks on the client's search calls), kept in HelloTradeDB.searches so a /reload keeps them. Results name
-- a key, never a query: an update is a running search's answer only when its query is that key's one unproven query, in
-- its 10 s and its house visit. Else the count stays, and a listing search of that key is `busy` until the house closes
-- (the client drops its queries with it).
-- An update that no counted query explains (the client sent it unasked, or it answers a query whose count an earlier
-- update took) can come while a later query of that key waits: a key's listing search also waits WAIT after the key's
-- last query and after its last unexplained update (searchAt), so an earlier query's answer cannot end a later one
-- (review of #504, round 2).
local function searches()
    local d = db()
    if type(d.searches) ~= "table" then d.searches = {} end
    if type(d.searchAt) ~= "table" then d.searchAt = {} end
    return d.searches, d.searchAt
end
local hooked, ours, covered = {}, false, false
local function onSearchCall(key)
    if ours or type(key) ~= "table" then return end
    local q, at = searches()
    local k = keyStr(key)
    q[k], at[k] = (q[k] or 0) + 1, GetTime()
end
local function hookSearch()   -- nil once every hook is set, else the first error (that hook is tried again next time)
    for _, name in ipairs({ "SendSearchQuery", "SendSellSearchQuery", "RefreshItemSearchResults" }) do
        if not hooked[name] then
            local ok, err = pcall(hooksecurefunc, C_AuctionHouse, name, onSearchCall)
            if not ok then return tostring(err) end
            hooked[name] = true
        end
    end
end
local hookErr = hookSearch()   -- at load, before the house frame can search (review of #504, round 2)
local function searchHooks()   -- `unsupported` in a visit that began before every hook was set: its queries are not all seen
    if covered then return end
    log("search: the client's search calls were not all followed from this visit's start: %s", tostring(hookErr))
    return "unsupported"
end
local function busyKey(key)   -- a listing search's key with a query not proven answered, or within WAIT of searchAt
    local q, at = searches()
    local k = keyStr(key)
    if not q[k] and not (at[k] and GetTime() - at[k] <= WAIT) then return false end
    log("search: %s may still answer an earlier query", k)
    return true
end
-- HelloTrade's own query whose answer is not proven yet: its key, its time and its command. While the client holds it
-- queued (a QUEUED after it, before it is sent), `ahead` counts the queued messages that go out first, its own last: no
-- update before it is sent is its answer (review of #504, round 1 of the second redesign). It outlives a cancel, so an
-- ended command's request goes only with its own answer; the house closing drops it (the client drops its queries).
-- A DROPPED or THROTTLED_SYSTEM_READY before it is seen sent drops it too: it can be the message the client lost.
local asked
local function query(key, bare)   -- the running command's SendSearchQuery for one key, by price; counted first
    local q, at = searches()
    local k = keyStr(key)
    q[k], at[k] = (q[k] or 0) + 1, GetTime()
    asked = { key = key, at = GetTime(), cmd = cmd }
    -- 15.1 (0.4.11): a bare key's marker before the call (a send inside the call comes after). Bare by the command,
    -- not by the key: the client fills the key's item level once it holds the item's info (live, 4 Dec 2026)
    if bare then
        openWindow()
        trace("query", ("item=%d seq=%d"):format(key.itemID, cmd and cmd.seq or 0))
        if key.itemLevel == 0 then   -- 0.4.29: L40 reads whether such a query, its item's data held, gets results
            log("%d: query of item %d with item level 0; its data held", cmd and cmd.seq or 0, key.itemID)
        end
    end
    ours = true
    local ok, err = pcall(C_AuctionHouse.SendSearchQuery, key, { { sortOrder = 0, reverseSort = false } }, false)
    ours = false
    if not ok then error(err, 0) end
end

-- 0.4.29 (15.1): a bare key whose item level is 0 while the client does not hold the item's data is not sent: live on
-- 5 Dec 2026 (seq 1508) no throttled message was recorded after such a query and the search ended noanswer at 10 s;
-- the retry with item level 1 had one, and the item's results update 0.16 s after its call. C_Item.GetItemInfo asks the client for the data. The query stays in the slash command's own
-- hardware event (P5), so the command ends at once (a `not done`, why 36) and the app tries again. True: not held.
local function notHeld(id, key) return key.itemLevel == 0 and not C_Item.GetItemInfo(id) end

-- The client's item search for one key, in the slash command: its own key's results end it with the listings
-- (ITEM_SEARCH_RESULTS_UPDATED). A gear item's key (the gear form), or a non-commodity's bare key (15.1).
local function listSearch(seq, key, bare)
    if busyKey(key) then return "busy" end
    -- a bare key's item id kept for its noanswer line (15.1, 0.4.11); a gear key has an item level and none
    cmd = { seq = seq, verb = "search", phase = "search", item = bare and key.itemID or nil, gear = not bare and key or nil, at = GetTime() }
    cmd.req = send("search", { key = key })
    query(key, bare)
    trace("SendSearchQuery called (it returns nothing)", ("item=%s level=%s suffix=%s"):format(
        tostring(key.itemID), tostring(key.itemLevel), tostring(key.itemSuffix)))
    return "pending"
end

-- 15.7 (0.4.7): each commodity's last COMMODITY_SEARCH_RESULTS_UPDATED (GetTime). Results name an item, never a
-- request: rows updated in a frame after a command started are at least as new as the command, whoever asked.
local rowsAt = {}
-- The client's rows of a commodity as a `price` message: the lowest unit price (0: no row), the units at it, the
-- character's own units at it, every unit listed. The rows come by price, but the lowest is taken over all held.
local function postPrice(seq, id)
    local low, qty, own = 0, 0, 0
    for i = 1, C_AuctionHouse.GetNumCommoditySearchResults(id) do
        local r = C_AuctionHouse.GetCommoditySearchResultInfo(id, i)
        if r and (low == 0 or r.unitPrice < low) then low, qty, own = r.unitPrice, 0, 0 end
        if r and r.unitPrice == low then qty, own = qty + r.quantity, own + r.numOwnerItems end
    end
    post({ kind = "price", seq = seq, item = id, unit = low, qty = qty, own = own,
        total = C_AuctionHouse.GetCommoditySearchResultsQuantity(id) })
end

local function failedWith(verb, id, err)   -- the server's error to a post or unpost (why 8)
    notDone(cmd.seq, verb, id, 8, err)
    finish("failed")
end

-- 14.3 step 5: the post's or unpost's restricted call, in the slash command's handler. Its window (14.6) and its
-- request open just before it; an answer that comes during it is held and settled once it returns. Returns the
-- verb's answer: "pending" while it waits, nil when it has already ended (its result is reported).
local function call(kind, r, fn)
    local c = cmd
    window = { seq = c.seq, sends = 0, own = 0 }
    c.window = window   -- the window this call opened: its `posted` or `unposted` reports it
    c.purse, c.called = GetMoney(), true
    c.req = send(kind, r)
    -- The answers during the call go to this call's own buffer, made here and dropped as soon as the call unwinds,
    -- by a return or by an error: an event after it takes the normal path. The pcall changes nothing for the call:
    -- it still runs inside the slash command's hardware event. Its error is raised again once the answers held
    -- during it are settled; the command then waits for a later answer or its 10 s (noanswer).
    c.held = {}
    local ok, needs = pcall(fn)
    local q = c.held
    c.held = nil
    for _, e in ipairs(q) do ON[e[1]](unpack(e, 2, e.n)) end
    if not ok then error(needs, 0) end
    if cmd ~= c then return end   -- an answer during the call ended it
    if needs then   -- the client asks for a confirmation (U3): HelloTrade never gives it
        req = nil
        notDone(c.seq, 1, c.item, 4)
        return finish("refused")
    end
    return "pending"
end

local function sameKey(a, b)
    return type(a) == "table" and a.itemID == b.itemID and a.itemLevel == b.itemLevel
        and a.itemSuffix == b.itemSuffix and a.battlePetSpeciesID == b.battlePetSpeciesID
end

-- 15.10, 15.19: whether the piece at a location has that item key (level, suffix, no pet species)
local function hasKey(loc, lvl, sfx)
    local k = C_AuctionHouse.GetItemKeyFromItem(loc)
    return k.itemLevel == lvl and k.itemSuffix == sfx and k.battlePetSpeciesID == 0
end
-- 15.10, 15.19: the first unlocked slot of an id that `want` takes (nil: any), past the slots in `taken` ("bag:slot")
local function firstSlot(id, want, taken)
    for bag = 0, BAGS do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID == id and not info.isLocked and not (taken and taken[bag .. ":" .. slot]) then
                local l = ItemLocation:CreateFromBagAndSlot(bag, slot)
                if not want or want(l) then return l end
            end
        end
    end
end

-- 0.4.15: the free slots of the general bags (0 to 4, family 0), the room a mail's items can take: a profession bag
-- holds only its own kind, the reagent bag (5) only reagents. A take within it is never refused for room, so the
-- client's inventory-full error (UI_ERROR_MESSAGE) is never this command's: it is only logged.
local function generalFree()
    local n = 0
    for b = 0, BAGS - 1 do
        local free, family = C_Container.GetContainerNumFreeSlots(b)
        if family == 0 then n = n + (free or 0) end
    end
    return n
end

-- Mail: one mail a tick from the last down (section 6, `mail`).
-- 0.4.34: mail I's attachment A: its item id, count and currency flag; or nil and "none" (an empty slot) or
-- "unreadable" (a read that raises, or a secret id: then with its count). Never an error of the command: the match and
-- the take read through it.
local function attachment(i, a)
    local ok, _, id, _, n, _, _, currency = pcall(GetInboxItem, i, a)
    if not ok then return nil, "unreadable" end
    if id == nil then return nil, "none" end   -- the client's issecretvalue refuses nil
    if n ~= nil and issecretvalue(n) then n = nil end
    if issecretvalue(id) then return nil, "unreadable", n end
    if type(id) ~= "number" then return nil, "none" end
    return id, nil, n, currency
end
-- A mail's sender kind (`mail taken`, `mail row`, `mail kind K`): 2 a player (it can be answered), 1 the auction house
-- (an invoice), 3 another.
local function senderKind(i, canReply) return canReply and 2 or GetInboxInvoiceInfo(i) and 1 or 3 end
-- 0.4.20: an auction-house mail's invoice (414 section 15.16), read in the tick that takes the mail, from the same row
-- as its header: type (1 buyer, 2 seller, 3 seller_temp_invoice, 0 another), the item id (the header's link, else the
-- first attachment's id (0.4.21: live, a purchase's header gave no item id and its name none), else by the name in
-- the client's item cache, else 0), count, bid, buyout, deposit, cut and the item name (at most INVOICE_TEXT
-- bytes, cut further at a whole character until the message fits the strip's 128-byte message reserve). nil: none.
local INVOICE, INVOICE_TEXT = { buyer = 1, seller = 2, seller_temp_invoice = 3 }, 48
local function invoiceOf(c, i, link, items)
    local kind, name, _, bid, buyout, deposit, cut, _, _, _, count = GetInboxInvoiceInfo(i)
    if not kind then return end
    name = (type(name) == "string" and not issecretvalue(name)) and name or ""
    local id = tonumber(tostring(link or ""):match("item:(%d+)"))   -- by the whole name: the cache knows no cut one
        or ((items or 0) > 0 and attachment(i, 1))
        or (name ~= "" and C_Item.GetItemInfoInstant(name)) or 0
    name = cutText(name, INVOICE_TEXT)
    local m = { kind = "invoice", seq = c.seq, type = INVOICE[kind] or 0, item = id, count = count or 0, bid = bid or 0,
        buyout = buyout or 0, deposit = deposit or 0, cut = cut or 0, text = name, n = 0 }
    while #m.text > 0 and #H.strip.message(m) > 128 do m.text = cutText(m.text, #m.text - 1) end
    return m
end

-- ATTACHMENTS: the client's ATTACHMENTS_MAX_RECEIVE (Blizzard_MailFrame), the attachment slots a mail can hold.
local ATTACHMENTS = 16

-- 0.4.46, `mail list` (414 section 15.22): how a mail came back. The client's own subject for an expired (2) or a
-- cancelled (3) auction, on a mail no player sent; else the header's "was returned" flag (1); else 0. Whether the client
-- sets that flag on an auction's mail is not known (plan/06 L56).
local function cameBack(kind, subject, flag)
    if kind == 3 and type(subject) == "string" and not issecretvalue(subject) then
        for code, text in pairs({ [2] = AUCTION_EXPIRED_MAIL_SUBJECT, [3] = AUCTION_REMOVED_MAIL_SUBJECT }) do
            local words = text:match("^(.+)%%s")
            if words and subject:sub(1, #words) == words then return code end
        end
    end
    return flag and 1 or 0
end
-- Every mail the client shows, as `mail row` messages, from one read of the inbox. An attachment with no item id (not
-- readable, a currency, or counted by the header and not given) is id 0.
local function mailRows(c)
    local rows, back, flagged = {}, 0, 0   -- back: our own auctions' mails, by their subject; flagged: those with the flag
    for i = 1, (GetInboxNumItems()) do
        local _, _, _, subject, money, cod, days, n, _, flag, _, canReply = GetInboxHeaderInfo(i)
        local items = {}
        for a = 1, (n or 0) > 0 and ATTACHMENTS or 0 do
            local id, _, count, currency = attachment(i, a)
            if id or count then items[#items + 1], items[#items + 2] = id and not currency and id or 0, count or 0 end
        end
        while #items < 2 * (n or 0) do items[#items + 1] = 0 end
        local kind = senderKind(i, canReply)
        rows[i] = { kind = "mail row", seq = c.seq, row = i, sender = kind, cod = cod, money = money,
            returned = cameBack(kind, subject, flag), items = items, hours = math.floor((days or 0) * 24) }   -- 0.4.47: hours
        if rows[i].returned > 1 then back, flagged = back + 1, flagged + (flag and 1 or 0) end
    end
    log("mail %d: lists %d mails; %d expired or cancelled auctions, %d of them with the client's returned flag", c.seq,
        #rows, back, flagged)   -- plan/06 L56
    return rows
end

-- 0.4.22: `done` once the bags show every item the takes moved, or MAIL_SETTLE s after the last take: the client can
-- show a taken item in the bags later than the next tick (live, 5 Dec 2026: a last mail's item got no row).
local inboxSeen = false   -- 0.4.23: a MAIL_INBOX_UPDATE since the mailbox last opened (414 section 15.18)
local function mailDone(c, now)
    if next(c.expect) and now - c.last < MAIL_SETTLE then
        if not c.waits then   -- once: plan/06 L31 reads it
            c.waits = true
            for id, n in pairs(c.expect) do log("mail %d: waits for item %d x%d in the bags", c.seq, id, n) end
        end
        return
    end
    return finish("ok")
end

-- 0.4.37: the first take with no effect ends the command (why 39, 414 section 15.18)
local function noEffect(c, now)
    local w = c.wait
    log("mail %d: mail %d's take showed no effect (%.1f s after it; nothing of it seen moving: an item of its own "
        .. "to the bags, its money off the mail): noanswer", c.seq, w.i, now - w.take)
    notDone(c.seq, 10, 0, 39)
    return finish("noanswer")
end
-- 0.4.35: live on 6 Dec 2026 the first `mail` after a load got no update in 15 s. The client's own mail UI calls
-- CheckInbox at an open when C_Mail.CanCheckInbox allows. 0.4.38: asked at each tick while no update came, until the
-- client allows it once: live on 6 and 7 Dec 2026 the one read gave "not now, in 0.0 s" and no update came; whether
-- the client would have allowed it later is not known (L45, L48). Reading stops after the first CheckInbox call, also
-- one that raises; an answer the same as the last one is not logged again. CheckInbox is called at most once a command.
local function askInbox(c)
    if c.asked then return end
    local ok, can, wait = pcall(C_Mail.CanCheckInbox)
    local said
    if not ok or type(can) ~= "boolean" then
        said = ("mail %d: the client's inbox check is unreadable"):format(c.seq)
    elseif not can then
        said = ("mail %d: the client can check the inbox in %.1f s: does not ask"):format(c.seq, tonumber(wait) or -1)
    else
        c.asked = true
        if pcall(CheckInbox) then
            log("mail %d: the client can check the inbox: asks it (%.1f s after the command)", c.seq, GetTime() - c.start)
        else
            log("mail %d: the client can check the inbox: the call was refused", c.seq)
        end
        return
    end
    if said ~= c.saidInbox then c.saidInbox = said; log("%s", said) end
end
local function mailTick()
    local c, now = cmd, GetTime()
    if not S.mailbox or c.closed then return finish("closed") end
    if not c.counted then   -- 0.4.23: count the inbox only once the client has sent it since the mailbox opened
        if not inboxSeen and now - c.start < MAIL_SETTLE then
            if not c.waitsInbox then   -- 0.4.24: once, with what the inbox shows then (L32 reads it)
                c.waitsInbox = true
                log("mail %d: waits for an inbox update (the inbox shows %d)", c.seq, GetInboxNumItems())
            end
            askInbox(c)
            return
        end
        -- 0.4.27: live on 5 Dec 2026 a `mail` soon after a mailbox opened after a long idle ended ok at 5.5 s with nothing
        -- taken; mails were in the inbox. No update and 0 mails at 5 s is inferred, not measured (15.18). Waits on; then
        -- `noanswer` with why 35, nothing taken.
        if not inboxSeen and (GetInboxNumItems()) == 0 then
            if now - c.start < MAIL_INBOX_WAIT then askInbox(c) return end
            log("mail %d: no inbox update in %d s and the inbox shows 0: noanswer", c.seq, MAIL_INBOX_WAIT)
            notDone(c.seq, 10, 0, 35)
            return finish("noanswer")
        end
        if not inboxSeen then log("mail %d: no inbox update since the mailbox opened: goes on with what it shows", c.seq) end
        local total
        c.i, total = GetInboxNumItems()
        c.counted = true
        log("mail %d: counts the inbox: %d mails, %.1f s after the command; the client holds %s in all", c.seq, c.i,
            now - c.start, tostring(total))   -- 0.4.24; the total 0.4.34
        if c.list then c.list = mailRows(c) end
    end
    if c.list then   -- 0.4.46: LIST_ROWS a tick; nothing is taken
        for _ = 1, math.min(LIST_ROWS, #c.list) do post(table.remove(c.list, 1)) end
        if #c.list == 0 then return finish("ok") end
        return
    end
    -- 0.4.37: the last take must show an effect (an item of its own in the bags, its money off the mail) within
    -- MAIL_SETTLE s after the client was last busy, and within MAIL_TAKE_MAX s in all: a client busy on and off
    -- restarts the first clock. Live on 6 Dec 2026 a `mail`'s takes moved nothing and it went on through the inbox.
    local w = c.wait
    if w and (not w.seen or c.took) and now - w.take >= MAIL_TAKE_MAX then   -- the take settles now, as at an end
        mailTaken(c)
        mailMoney(c, now, true)   -- a drop seen, a cancel or an Accept seen is still an effect (review of #627)
        if not w.seen then return noEffect(c, now) end
    end
    if S.mailMoney then   -- the client's Accept dialog: a person or the app clicks it
        c.dialog = c.dialog or now
        if c.took then c.took.busy = true end   -- MAIL_SETTLE counts from the first tick that sees the client free
        if c.wait then c.wait.busy = true end
        if now - c.dialog >= MAIL_MONEY then return finish("failed") end
        return
    end
    c.dialog = nil
    if C_Mail.IsCommandPending() then
        c.pending = c.pending or now
        if c.took then c.took.busy = true end
        if c.wait then c.wait.busy = true end
        if now - c.pending >= MAIL_PENDING then return finish("noanswer") end
        return
    end
    c.pending = nil
    if c.took and c.took.busy then c.took.at, c.took.busy = now, nil end   -- the Accept or the pending call ended
    if c.wait and c.wait.busy then c.wait.at, c.wait.busy = now, nil end
    mailTaken(c)
    if not mailMoney(c, now) then return end   -- one mail at a time: the next take once this one's money is settled
    if w and not w.seen then   -- and once an effect shows (414 section 15.18)
        if now - w.at < MAIL_SETTLE then return end
        return noEffect(c, now)
    end
    -- 0.4.39: and once the bags show all of its units, within the same bounds: a rise names no mail, and each row
    -- carries the sender kind of the last take (live, 9 Dec 2026: a purchase's 117 showed as 40, then 77 after the
    -- next take, with that take's kind). A partial show is an effect: at the bound the next take goes on.
    if w then
        local missing = {}
        for id, n in pairs(w.ids) do if n > 0 then missing[#missing + 1] = ("item %d x%d"):format(id, n) end end
        if #missing > 0 then
            if now - w.at < MAIL_SETTLE and now - w.take < MAIL_TAKE_MAX then return end
            table.sort(missing)
            log("mail %d: mail %d's take is incomplete: %s not seen in the bags (%.1f s after it): goes on", c.seq, w.i,
                table.concat(missing, ", "), now - w.take)   -- to the next take, or to the end (no mail left, `first N`)
        end
    end
    c.wait = nil
    if c.first and c.taken >= c.first then return mailDone(c, now) end
    c.i = math.min(c.i, (GetInboxNumItems()))
    local from, subject, money, cod, items, canReply, link, _
    local passed, match = c.only and {}, nil   -- 0.4.34: `mail item`'s passes in this tick (one line) and its match
    while c.i >= 1 do   -- `mail item ID`: the mails of another item are passed, all in this tick
        _, _, from, subject, money, cod, _, items, _, _, _, canReply, _, _, link = GetInboxHeaderInfo(c.i)
        if c.moneyOnly then   -- 0.4.28 `mail money`: only a mail with money and no item; the others are passed
            if money > 0 and (items or 0) == 0 then break end
        elseif c.kind then   -- 0.4.46 `mail kind K`: only that sender kind's mails; the others and a COD mail are passed
            if cod == 0 and senderKind(c.i, canReply) == c.kind then break end
        elseif not c.only then break
        else   -- 0.4.34: a header link decides alone; with no link at all (a purchase's, live 5 Dec 2026), any attachment
            local noLink = link == nil or link == ""
            local byLink = not noLink and tonumber(tostring(link):match("item:(%d+)")) or nil
            local has, seen = byLink == c.only, "none"   -- seen: the first attachment as read, for the log
            for a = 1, (items or 0) > 0 and ATTACHMENTS or 0 do
                local id, why = attachment(c.i, a)
                if seen == "none" then seen = id or why end
                if noLink and id == c.only then has = true end
                if has or (not noLink and seen ~= "none") then break end
            end
            local text = ("link %s, attachment %s"):format(byLink and tostring(byLink) or noLink and "none" or "other",
                tostring(seen))
            if has then
                match = ("mail %d: mail %d has item %d (%s)"):format(c.seq, c.i, c.only, text)
                break
            end
            passed[#passed + 1] = ("%d (%s)"):format(c.i, text)
        end
        c.i = c.i - 1
    end
    if passed and #passed > 0 then log("mail %d: passes %d mail(s): %s", c.seq, #passed, table.concat(passed, ", ")) end
    if match then log("%s", match) end   -- after the passes: the next line is its take's (plan/06 L44)
    if c.i < 1 then return mailDone(c, now) end
    if cod > 0 then return finish("ok", { stop = "cod" }) end
    if money > 0 and canReply and not hooks.set.TakeMailMoney then   -- 0.4.5: its Accept dialog's end cannot be seen
        log("mail %d: mail %d (a player's, money %d) left for a person: its Accept dialog cannot be followed", c.seq, c.i,
            money)
    elseif (items or 0) > 0 and items > generalFree() then   -- 0.4.15: no take the bags cannot hold
        -- 0.4.44: that mail stays and the next goes on (live, 14 Dec 2026: one purchase of 9 stacks stopped every
        -- later take, sale money among them); the first such mail's room goes in the `mail left` message
        local free = generalFree()
        log("mail %d: no room for mail %d's %d item(s) (free %d): left; goes on", c.seq, c.i, items, free)
        c.room = c.room or { free = free, items = items }
    elseif money > 0 or (items or 0) > 0 then
        local invoice = not canReply and invoiceOf(c, c.i, link, items)
        -- 0.4.37: this take's own items, one of which must show (an effect); 0.4.39: their units still to show, all of
        -- which the next take waits for
        local ids = {}
        for a = 1, (items or 0) > 0 and ATTACHMENTS or 0 do   -- 0.4.22: what the bags must show before `done`
            local id, _, n, currency = attachment(c.i, a)
            if id and (n or 0) > 0 and not currency then c.expect[id], ids[id] = (c.expect[id] or 0) + n, (ids[id] or 0) + n end
        end
        c.wait = (next(ids) or money > 0) and { i = c.i, ids = ids, at = now, take = now } or nil
        c.last = now
        c.sender = senderKind(c.i, canReply)
        if money > 0 then
            local key = mailKey(from, subject, money)
            local u = unsettled()
            for k, at in pairs(u) do if not fresh(at, now) then u[k] = nil end end
            local like, left = mailsLike(key)
            c.took = { i = c.i, key = key, like = like, expires = now + left, money = money, sender = c.sender, at = now,
                ambiguous = u[key] ~= nil, foreign = hooks.foreign }
            u[key] = now   -- before the client's call: a /reload before it settles keeps it
        end
        log("mail %d: takes mail %d (money %d, sender kind %d)", c.seq, c.i, money, c.sender)   -- plan/06 L16's times
        hooks.ours = true
        local ok, err = pcall(AutoLootMailItem, c.i)
        hooks.ours = false
        if not ok then error(err, 0) end
        if invoice then post(invoice) end   -- before any `mail taken` of this mail: those come at later ticks
        if c.ownDialog then   -- 0.4.5: a dialog whose end cannot be seen: no next take while it may be open
            log("mail %d: its own take opened an Accept dialog that cannot be followed: it stops", c.seq)
            return finish("failed")
        end
        -- a mail command still pending as the call returns: MAIL_SETTLE counts from the first tick that sees it end
        if c.took and C_Mail.IsCommandPending() then c.took.busy = true end
        if c.wait and C_Mail.IsCommandPending() then c.wait.busy = true end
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
    local same = info and info.itemID == s.id
    if same and s.lvl then   -- 15.19: `sell ITEM LEVEL SUFFIX`: the key too (a read that raises: changed)
        local ok, k = pcall(hasKey, ItemLocation:CreateFromBagAndSlot(s.bag, s.slot), s.lvl, s.sfx)
        same = ok and k
    end
    if not same then   -- the slot changed before the sale
        return post({ kind = "refused", seq = c.seq, item = s.id, count = s.count, why = 3 })
    end
    if info.hasNoValue then   -- the vendor pays nothing: never used (it could be used, not sold)
        return post({ kind = "refused", seq = c.seq, item = s.id, count = info.stackCount, why = 2 })
    end
    c.sale = { bag = s.bag, slot = s.slot, id = s.id, count = info.stackCount, purse = GetMoney(), at = GetTime() }
    C_Container.UseContainerItem(s.bag, s.slot)
end

-- An unsigned integer; with `digits`, of at most that many digits (14.3: 15, below 2^53, so exact).
local function uint(s, digits) return s and s:match("^%d+$") and #s <= (digits or math.huge) and tonumber(s) end
local function nums(a, n, digits)   -- exactly n unsigned integers, or nothing
    if #a ~= n then return end
    local out = {}
    for i = 1, n do
        out[i] = uint(a[i], digits)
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
    -- 15.8 (0.4.10): the bag slots 1 to BAGS (the bag slots, then the reagent bag) as a `bags` message: each slot's
    -- number, the item id of its bag and that bag's slots (0 and 0: empty). A read only, so a running command goes on.
    bags = function(seq, a)
        if #a > 0 then return "bad" end
        local list = {}
        for b = 1, BAGS do
            local id = GetInventoryItemID("player", C_Container.ContainerIDToInventoryID(b)) or 0
            list[#list + 1], list[#list + 2], list[#list + 3] = b, id, C_Container.GetContainerNumSlots(b)
        end
        post({ kind = "bags", seq = seq, list = list })
        return "ok"
    end,
    -- 15.11: the item keys (level, suffix) of the pieces of an id in the bags, for `post`'s key (15.10). A read only.
    keys = function(seq, a)
        local id = nums(a, 1, 15)
        if not id or id < 1 then return "bad" end
        local ok, list = pcall(function()
            local by, list = {}, {}
            for bag = 0, BAGS do
                for slot = 1, C_Container.GetContainerNumSlots(bag) do
                    local info = C_Container.GetContainerItemInfo(bag, slot)
                    local k = info and info.itemID == id
                        and C_AuctionHouse.GetItemKeyFromItem(ItemLocation:CreateFromBagAndSlot(bag, slot))
                    if k and k.battlePetSpeciesID == 0 then   -- a caged pet's key is not one `post` names
                        local name = k.itemLevel .. ":" .. k.itemSuffix
                        local r = by[name]
                        if not r then
                            r = { k.itemLevel, k.itemSuffix, 0, 0 }
                            by[name], list[#list + 1] = r, r
                        end
                        r[3] = r[3] + info.stackCount
                        if info.isLocked then r[4] = r[4] + info.stackCount end
                    end
                end
            end
            table.sort(list, function(x, y) return x[1] < y[1] or (x[1] == y[1] and x[2] < y[2]) end)
            return list
        end)
        if not ok then
            log("keys %d: a read raised: %s", seq, tostring(list))
            return "failed"
        end
        local m = { kind = "keys", seq = seq, item = id, total = #list, rows = {} }
        for i = 1, math.min(#list, KEYS_MAX) do   -- the longest prefix whose message fits the reserve (wide numbers)
            local n = #m.rows
            for j = 1, 4 do m.rows[n + j] = list[i][j] end
            m.n = 0
            if H.strip and #H.strip.message(m) > RESERVE then
                for j = 4, 1, -1 do m.rows[n + j] = nil end
                break
            end
        end
        post(m)
        return "ok"
    end,
    -- 15.13 (0.4.17): whether the client holds an item's data now (plan/06 L27's uncached trial): `ok` yes, `none` no
    cached = function(seq, a)
        local id = nums(a, 1, 15)
        if not id or id < 1 then return "bad" end
        local ok, held = pcall(C_Item.IsItemDataCachedByID, id)
        if not ok then
            log("cached %d: a read raised: %s", seq, tostring(held))
            return "failed"
        end
        return held and "ok" or "none"
    end,
    -- 15.12 (0.4.17): a read only of the client's owned list as it holds it (an `owned` refreshes it): each own auction
    -- of the id, by auction id, with its item key's level and suffix; a caged pet's is left out, as in `keys`.
    ownkeys = function(seq, a)
        local id = nums(a, 1, 15)
        if not id or id < 1 then return "bad" end
        local AH = C_AuctionHouse
        local ok, list = pcall(function()
            if not AH.HasFullOwnedAuctionResults() then return "the owned list is not loaded in full" end
            local list = {}
            for i = 1, AH.GetNumOwnedAuctions() do
                local o = AH.GetOwnedAuctionInfo(i)
                if not o then return ("owned row %d of %d is missing"):format(i, AH.GetNumOwnedAuctions()) end
                local k = o.itemKey
                if k.itemID == id and k.battlePetSpeciesID == 0 then
                    list[#list + 1] = { o.auctionID, k.itemLevel, k.itemSuffix }
                end
            end
            table.sort(list, function(x, y) return x[1] < y[1] end)
            return list
        end)
        if not ok then
            log("ownkeys %d: a read raised: %s", seq, tostring(list))
            return "failed"
        end
        if type(list) == "string" then   -- an incomplete list: none of it goes; an `owned` loads it (14.3)
            log("ownkeys %d: %s", seq, list)
            return "noanswer"
        end
        local m = { kind = "ownkeys", seq = seq, item = id, total = #list, list = {} }
        for i = 1, math.min(#list, KEYS_MAX) do   -- the longest prefix whose message fits the reserve, as in `keys`
            local n = #m.list
            for j = 1, 3 do m.list[n + j] = list[i][j] end
            m.n = 0
            if H.strip and #H.strip.message(m) > RESERVE then
                for j = 3, 1, -1 do m.list[n + j] = nil end
                break
            end
        end
        post(m)
        return "ok"
    end,
    -- plan/06 L1's test switch: gear search and bid for this session only (`gear on|off`; never saved, off again after
    -- a reload) while L1 is measured; while it is on, the auction channel's events go to HelloTradeDB.log (trace).
    gear = function(_, a)
        if #a ~= 1 or (a[1] ~= "on" and a[1] ~= "off") then return "bad" end
        H.GEAR = a[1] == "on"
        log("gear %s (plan/06 L1 test switch)", a[1])
        return "ok"
    end,
    -- the trade strip's settings (414-strip section 8): `strip bits 9|6`, `strip squares 1000..4000`, `strip scan on|off` (0.4.9)
    strip = function(_, a)
        local n = uint(a[2])
        if #a == 2 and a[1] == "bits" and (n == 9 or n == 6) then db().settings.bits = n
        elseif #a == 2 and a[1] == "squares" and n and n >= 1000 and n <= 4000 then db().settings.squares = n
        elseif #a == 2 and a[1] == "scan" and (a[2] == "on" or a[2] == "off") then db().settings.scan = a[2] == "on"
        else return "bad" end
        return "ok"
    end,
    buy = function(seq, a)
        local upto = #a == 4 and a[4] == "upto"   -- 0.4.4: buy every listed unit at or below max, at most qty
        if upto then a[4] = nil end
        local id, qty, max = nums(a, 3, 15)
        if not id or id < 1 or qty < 1 then return "bad" end
        local why = needAuction()
        if why then return why end
        -- a `bad` that parsed says why (verb 3): 9 the client gave no item key info (it does not say why), 3 not a
        -- commodity. A commodity whose info the client keeps but with no listing goes on to the quote (`failed`).
        local key = C_AuctionHouse.MakeItemKey(id)
        local info = C_AuctionHouse.GetItemKeyInfo(key)
        if not info then notDone(seq, 3, id, 9); return "bad" end
        if not info.isCommodity then notDone(seq, 3, id, 3); return "bad" end
        if upto then   -- n from the client's rows at or below max, less the character's own units; 15: no rows
            if not C_AuctionHouse.HasSearchResults(key) then notDone(seq, 3, id, 15); return "bad" end
            local n = 0
            for i = 1, C_AuctionHouse.GetNumCommoditySearchResults(id) do
                local r = C_AuctionHouse.GetCommoditySearchResultInfo(id, i)
                if r and r.unitPrice <= max then n = n + r.quantity - r.numOwnerItems end
            end
            qty = math.min(qty, n)
            if qty <= 0 then return "ok" end   -- nothing at or below max: ok with 0 units, nothing sent
        end
        cancelQuote = false
        cmd = { seq = seq, verb = "buy", phase = "quote", id = id, qty = qty, max = max, upto = upto }
        cmd.req = send("start")
        C_AuctionHouse.StartCommoditiesPurchase(id, qty)
        return "pending"
    end,
    bid = function(seq, a)
        local auction, buyout = nums(a, 2, 15)
        if not auction then return "bad" end
        if not H.GEAR then return "unsupported" end
        local why = needAuction()
        if why then return why end
        if buyout < 1 or listed[auction] ~= buyout then return "bad" end
        if buyout > GetMoney() then return "money" end
        cmd = { seq = seq, verb = "bid", phase = "money", auction = auction, buyout = buyout, purse = GetMoney() }   -- before the call
        cmd.req = send("bid", { auction = auction })
        C_AuctionHouse.PlaceBid(auction, buyout)
        return "pending"
    end,
    search = function(seq, a)
        if #a == 1 then   -- a commodity by item id (15.1): it ends by the client's state, never by an event
            local id = nums(a, 1, 15)
            if not id or id < 1 then return "bad" end
            local why = needAuction() or searchHooks()
            if why then return why end
            local key = C_AuctionHouse.MakeItemKey(id)
            if notHeld(id, key) then return notDone(seq, 5, id, 36) end
            local gear = H.GEAR == true   -- the switch as it starts: a later `gear` changes nothing for it
            local known = itemKnown(seq, id, key, gear)
            if known == "list" then return listSearch(seq, key, true) end
            if known then return known end
            if gear and busyKey(key) then return "busy" end
            local c = { seq = seq, verb = "search", phase = "search", item = id, at = GetTime() }
            cmd = c
            -- With gear search on, a non-commodity's listings may answer it, even before the client's item info: its
            -- request waits for them (send counts it, 14.6). Else it counts here, at its call.
            if gear then c.req = send("search", { key = key })
            elseif window then window.own = window.own + 1 end
            c.look = function()   -- every 0.2 s, and at its item's results update (0.4.30)
                if cmd ~= c or not c.poll then return end
                if GetTime() - c.at >= WAIT then return finish("noanswer") end   -- the deadline first
                if c.dropped and gear then return end   -- its house closed: its listings never come; noanswer at 10 s
                local r = itemKnown(c.seq, id, key, gear)
                if r == "list" then   -- a non-commodity: its listings end it, or its request's 10 s
                    c.poll:Cancel()
                    c.poll = nil
                elseif r then
                    if req and req == c.req then req = nil end   -- a commodity: its request ends with it
                    finish(r)
                end
            end
            c.poll = C_Timer.NewTicker(SEARCH_POLL, c.look)
            query(key, true)   -- its deadline armed first
            trace("SendSearchQuery called (it returns nothing)", ("item=%d level=%s suffix=%s"):format(id,
                tostring(key.itemLevel), tostring(key.itemSuffix)))
            return "pending"
        end
        local id, level, suffix = nums(a, 3)
        if not id or id < 1 or level < 1 then return "bad" end   -- 15.1: the bare key (level 0) is `search ITEM`'s alone
        if not H.GEAR then return "unsupported" end
        local why = needAuction() or searchHooks()
        if why then return why end
        -- 0.4.25: a commodity's key takes no item level; its query gets only commodity results, never this key's
        if commodity(id) then return notDone(seq, 5, id, 27) end
        return listSearch(seq, C_AuctionHouse.MakeItemKey(id, level, suffix))
    end,
    -- 15.7 (0.4.7): a commodity's lowest price from rows the client updated after the command started. The query
    -- always goes (rows held from before may be old); it ends ok, with a `price` message first, at the first look
    -- that finds such an update and the client holding its results; noanswer at 10 s.
    price = function(seq, a)
        local id = nums(a, 1, 15)
        if not id or id < 1 then return "bad" end
        local why = needAuction() or searchHooks()
        if why then return why end
        local key = C_AuctionHouse.MakeItemKey(id)
        if notHeld(id, key) then return notDone(seq, 6, id, 36) end
        local info = C_AuctionHouse.GetItemKeyInfo(key)
        if info and not info.isCommodity then return notDone(seq, 6, id, 3) end
        local c = { seq = seq, verb = "price", phase = "search", item = id, at = GetTime() }
        cmd = c
        if window then window.own = window.own + 1 end   -- 14.6: it counts at its call
        c.look = function()   -- every 0.2 s, and at its item's results update (0.4.30)
            if cmd ~= c then return end
            if GetTime() - c.at >= WAIT then return finish("noanswer") end   -- the deadline first
            local i = C_AuctionHouse.GetItemKeyInfo(key)
            if i and not i.isCommodity then return finish(notDone(c.seq, 6, id, 3)) end
            if (rowsAt[id] or -1) > c.at and C_AuctionHouse.HasSearchResults(key) then
                postPrice(c.seq, id)
                finish("ok")
            end
        end
        c.poll = C_Timer.NewTicker(SEARCH_POLL, c.look)
        query(key, true)   -- its deadline armed first
        trace("SendSearchQuery called (it returns nothing)", ("item=%d level=%s suffix=%s (price)"):format(id,
            tostring(key.itemLevel), tostring(key.itemSuffix)))
        return "pending"
    end,
    -- 15.2: the first bag of that item id in the bags into the first empty bag slot, as the client's own bag slot
    -- button does (PutItemInBag with the cursor holding the bag). Ends ok when the slot holds it, else failed at 1 s.
    bag = function(seq, a)
        local bind = a[#a] == "bind"   -- 15.15 (0.4.19): accept the client's bind confirmation, by this word only
        if bind then a = { unpack(a, 1, #a - 1) } end
        if #a ~= 1 and #a ~= 2 then return "bad" end
        local id, slot = nums(a, #a, 15)   -- 15.9: an optional bag slot, 1 to 5 (5: the reagent bag)
        if not id or id < 1 or (slot and (slot < 1 or slot > BAGS)) then return "bad" end
        if cmd then return "busy" end
        return guarded("bag", seq, function()
            if InCombatLockdown() then return notDone(seq, 4, id, 11) end
            local from, to
            for b = 0, BAGS do
                for s = 1, C_Container.GetContainerNumSlots(b) do
                    local i = not from and C_Container.GetContainerItemInfo(b, s)
                    if i and i.itemID == id then from = { b, s } end
                end
            end
            if not from then return notDone(seq, 4, id, 1) end
            if select(4, C_Item.GetItemInfoInstant(id)) ~= "INVTYPE_BAG" then return notDone(seq, 4, id, 12) end
            if slot then   -- 15.9: that bag slot, empty (a bag there: `empty SLOT` moves it out); never a swap
                to = C_Container.ContainerIDToInventoryID(slot)
                if GetInventoryItemID("player", to) then return notDone(seq, 4, id, 16) end
            else
                for b = NUM_BAG_SLOTS, 1, -1 do
                    local inv = C_Container.ContainerIDToInventoryID(b)
                    if inv and not GetInventoryItemID("player", inv) then to = inv end
                end
                if not to then return notDone(seq, 4, id, 10) end
            end
            if CursorHasItem() then return notDone(seq, 4, id, 13) end   -- never move what the player holds
            local guid = C_Item.GetItemGUID(ItemLocation:CreateFromBagAndSlot(from[1], from[2]))
            if not guid or guid == "" then return notDone(seq, 4, id, 14) end   -- no identity to prove the pickup by
            local before = slotCount()
            -- its 1 s end armed before any call (rule 10); the end reads, and never touches the cursor
            local c = { seq = seq, verb = "bag", phase = "bag", item = id, inv = to, before = before, guid = guid, bind = bind }
            cmd = c
            C_Timer.After(BAG_WAIT, function()
                if cmd ~= c then return end
                c.read = not c.stopped and equippedHere(c)   -- #544: a stopped move is never this command's
                finish(c.read and "ok" or "failed")
            end)
            local ok, why = pcall(function()   -- the pickup moves nothing; PutItemInBag is the move
                C_Container.PickupContainerItem(from[1], from[2])
                if cursorGuid() ~= guid then return "the cursor did not get it" end
                if GetInventoryItemID("player", to) then return "its slot filled" end   -- never a swap
                c.putting = true   -- 15.15: a bind confirmation counts only while its own put runs
                PutItemInBag(to)
                c.putting = nil   -- closed as the put returns: not open through the accept or a clear
                if c.ask then   -- the client asks to bind it and holds it pending (EQUIP_BIND_CONFIRM)
                    if not c.bind then return "the client asks to bind it" end
                    EquipPendingItem(c.ask)   -- as the client's EQUIP_BIND dialog's Accept does
                end
                return "none"
            end)
            c.putting = nil   -- #544: closed on a raise too, before the clear
            if not ok then why = "the client raised: " .. tostring(why) end
            if cursorGuid() == guid then   -- still on the cursor: back now, in this hardware event, by its GUID only
                if why == "none" then why = "the put-down did not take" end
                pcall(ClearCursor)
            end
            log("bag %d: item %d to bag slot %d; stopped: %s", seq, id, to, why)   -- plan/06 L25
            c.stop = stopCode(why)
            c.stopped = why ~= "none"   -- #544: a stopped move is never this command's
            if why == "the cursor did not get it" then   -- 15.2: nothing moved; the cursor is not this pickup's
                cmd = nil
                return notDone(seq, 4, id, 14)
            end
            return "pending"
        end)
    end,
    -- 15.20 (0.4.32): one whole stack of exactly that item key and count, by its GUID (C_Item.DeleteItem, restricted:
    -- in this hardware event), for an item with no vendor value only. 0.4.33: the vendor value is the slot's hasNoValue, as for `sell`. ok at 1 s when no bag slot holds that GUID and
    -- the item's count fell by COUNT; else failed.
    destroy = function(seq, a)
        local id, lvl, sfx, count = nums(a, 4, 15)
        if not id or id < 1 or count < 1 then return "bad" end
        if cmd then return "busy" end
        if type(C_Item.DeleteItem) ~= "function" then return "unsupported" end
        return guarded("destroy", seq, function()
            if InCombatLockdown() then return notDone(seq, 11, id, 11) end
            local at
            for bag = 0, BAGS do
                for slot = 1, C_Container.GetContainerNumSlots(bag) do
                    local i = not at and C_Container.GetContainerItemInfo(bag, slot)
                    if i and i.itemID == id and not i.isLocked and i.stackCount == count
                        and hasKey(ItemLocation:CreateFromBagAndSlot(bag, slot), lvl, sfx) then at = { bag, slot } end
                end
            end
            if not at then return notDone(seq, 11, id, 38) end   -- no whole stack of that key and count: never a split
            -- a vendor value by the slot's hasNoValue, as `sell` reads it (0.4.33): `sell` tries to sell it; a stack `sell` skips
            -- (why 2) is one `destroy` takes, whatever GetItemInfo's price
            if not C_Container.GetContainerItemInfo(at[1], at[2]).hasNoValue then return notDone(seq, 11, id, 37) end
            if CursorHasItem() then return notDone(seq, 11, id, 13) end   -- never while the player holds something
            local guid = C_Item.GetItemGUID(ItemLocation:CreateFromBagAndSlot(at[1], at[2]))
            if not guid or guid == "" then return notDone(seq, 11, id, 14) end   -- no identity to prove it by
            local c = { seq = seq, verb = "destroy", phase = "destroy", item = id, before = bagCount(id) }
            cmd = c
            C_Timer.After(BAG_WAIT, function()   -- its 1 s end armed before the call (rule 10)
                if cmd ~= c then return end
                local ok, gone = pcall(function()
                    for bag = 0, BAGS do
                        for slot = 1, C_Container.GetContainerNumSlots(bag) do
                            if C_Container.GetContainerItemInfo(bag, slot)
                                and C_Item.GetItemGUID(ItemLocation:CreateFromBagAndSlot(bag, slot)) == guid then
                                return false
                            end
                        end
                    end
                    return bagCount(id) == c.before - count
                end)
                finish(ok and gone and "ok" or "failed")
            end)
            local ok, err = pcall(C_Item.DeleteItem, guid)
            log("destroy %d: item %d x%d, bag %d slot %d%s", seq, id, count, at[1], at[2],
                ok and "" or ("; the client raised: " .. tostring(err)))
            return "pending"
        end)
    end,
    -- 15.9: one thing out of the bag in a bag slot (its first item, else the bag itself) into the first empty slot of
    -- another general bag, in this hardware event. The app sends it again until the slot is empty.
    empty = function(seq, a)
        local slot = nums(a, 1, 1)
        if not slot or slot < 1 or slot > BAGS then return "bad" end
        if cmd then return "busy" end
        return guarded("empty", seq, function()
            if InCombatLockdown() then return notDone(seq, 7, slot, 11) end
            if CursorHasItem() then return notDone(seq, 7, slot, 13) end   -- never move what the player holds
            local inv = C_Container.ContainerIDToInventoryID(slot)
            local bag = GetInventoryItemID("player", inv)
            if not bag then return notDone(seq, 7, slot, 19) end
            local from, id
            for s = 1, C_Container.GetContainerNumSlots(slot) do
                local i = not from and C_Container.GetContainerItemInfo(slot, s)
                if i and i.isLocked then return notDone(seq, 7, slot, 18) end
                if i then from, id = s, i.itemID end
            end
            -- its place: bag 0 up, slot 1 up; a general bag only (bagFamily 0), never its own bag, never the reagent bag
            local to
            for b = 0, NUM_BAG_SLOTS do
                if not to and b ~= slot and select(2, C_Container.GetContainerNumFreeSlots(b)) == 0 then
                    for s = 1, C_Container.GetContainerNumSlots(b) do
                        if not to and not C_Container.GetContainerItemInfo(b, s) then to = { b, s } end
                    end
                end
            end
            if not to then return notDone(seq, 7, slot, 17) end
            local guid = C_Item.GetItemGUID(from and ItemLocation:CreateFromBagAndSlot(slot, from)
                or ItemLocation:CreateFromEquipmentSlot(inv))
            if not guid or guid == "" then return notDone(seq, 7, slot, 14) end
            -- its 1 s end armed before any call (rule 10); the end reads, and never touches the cursor
            local c = { seq = seq, verb = "empty", phase = "bag", slot = slot, inv = inv, item = id or bag, guid = guid,
                to = to }
            cmd = c
            C_Timer.After(BAG_WAIT, function()
                if cmd ~= c then return end
                c.read = settled(c)
                finish(c.read[1] and "ok" or "failed")
            end)
            local ok, why = pcall(function()   -- a pickup moves nothing; the put-down onto its place is the move
                if from then C_Container.PickupContainerItem(slot, from) else PickupBagFromSlot(inv) end
                if cursorGuid() ~= guid then return "the cursor did not get it" end
                if C_Container.GetContainerItemInfo(to[1], to[2]) then return "its place filled" end
                C_Container.PickupContainerItem(to[1], to[2])
                return "none"
            end)
            if not ok then why = "the client raised: " .. tostring(why) end
            if cursorGuid() == guid then   -- still on the cursor: back now, in this hardware event, by its GUID only
                if why == "none" then why = "the put-down did not take" end
                pcall(ClearCursor)
            end
            log("empty %d: item %d to bag %d slot %d; stopped: %s", seq, c.item, to[1], to[2], why)   -- plan/06 L25
            c.stop = stopCode(why)
            return "pending"
        end)
    end,
    mail = function(seq, a)
        local only, first, moneyOnly, kind, list
        if #a == 2 and a[1] == "item" then only = uint(a[2], 15)
        elseif #a == 2 and a[1] == "first" then first = uint(a[2], 15)
        elseif #a == 1 and a[1] == "money" then moneyOnly = true   -- 0.4.28
        elseif #a == 2 and a[1] == "kind" then kind = tonumber(a[2]:match("^[123]$"))   -- 0.4.46
        elseif #a == 1 and a[1] == "list" then list = {} end   -- 0.4.46
        if #a > 0 and not (moneyOnly or kind or list or (only or 0) > 0 or (first or 0) > 0) then return "bad" end
        if not S.mailbox then return "closed" end
        if cmd then return "busy" end
        local err = hookMail()
        if err then   -- each mail's money needs the client's own mail calls seen (section 6)
            log("mail: the client's mail calls cannot be followed: %s", err)
            return "unsupported"
        end
        if hooks.acceptErr then
            log("mail: the Accept dialog's Accept cannot be followed (a player's mail with money is left): %s",
                hooks.acceptErr)
        end
        cmd = { seq = seq, verb = "mail", phase = "ticker", i = 0, start = GetTime(), taken = 0, money0 = GetMoney(),
            bags = bagCounts(), sender = 3, only = only, first = first, moneyOnly = moneyOnly, kind = kind, list = list,
            expect = {}, last = 0 }
        cmd.ticker = C_Timer.NewTicker(MAIL_TICK, mailTick)
        return "pending"
    end,
    sell = function(seq, a)
        local want, lvl, sfx
        if #a == 1 and a[1] == "list" then
            want = db().settings.sellList
        else
            local id
            if #a == 3 then id, lvl, sfx = nums(a, 3, 15) else id = nums(a, 1) end   -- 15.19: or by item key
            if not id then return "bad" end
            want = { [id] = true }
        end
        if not S.merchant then return "closed" end
        if cmd then return "busy" end
        local q = {}
        for bag = 0, BAGS do
            for slot = 1, C_Container.GetContainerNumSlots(bag) do
                local info = C_Container.GetContainerItemInfo(bag, slot)
                local take = info and want[info.itemID]
                if take and lvl then   -- 15.19: unlocked, of that key; a key read that raises skips the slot
                    local ok, k = true, false
                    if not info.isLocked then ok, k = pcall(hasKey, ItemLocation:CreateFromBagAndSlot(bag, slot), lvl, sfx) end
                    if not ok then log("sell %d: bag %d slot %d: its key read raised: %s", seq, bag, slot, tostring(k)) end
                    take = ok and k
                end
                if take then
                    q[#q + 1] = { bag = bag, slot = slot, id = info.itemID, count = info.stackCount, lvl = lvl, sfx = sfx }
                end
            end
        end
        cmd = { seq = seq, verb = "sell", phase = "ticker", q = q, sold = 0, money0 = GetMoney() }
        cmd.ticker = C_Timer.NewTicker(SELL_TICK, sellTick)
        return "pending"
    end,
    -- 15.19 (0.4.26): `send NAME COPPER [ITEM LEVEL SUFFIX]...`: whole stacks found by item key, attached and sent with
    -- the money, all in this hardware event. NAME is used for the call only: never logged or kept.
    send = function(seq, a)
        local name, copper, n = a[1], uint(a[2], 15), (#a - 2) / 3
        if not copper or n ~= math.floor(n) or n > SEND_MAX or (n == 0 and copper == 0) then return "bad" end
        local want = {}
        for i = 1, n do
            local id, lvl, sfx = nums({ a[3 * i], a[3 * i + 1], a[3 * i + 2] }, 3, 15)
            if not id or id < 1 then return "bad" end
            want[i] = { id = id, lvl = lvl, sfx = sfx }
        end
        if not S.mailbox then return "closed" end
        if cmd then return "busy" end
        return guarded("send", seq, function()   -- a read that raises before the act: `failed`, nothing called
            if InCombatLockdown() then return notDone(seq, 8, 0, 11) end
            if CursorHasItem() then return notDone(seq, 8, 0, 13) end   -- never move what the player holds
            -- a draft the player made (an attachment, money or a COD) is never sent or cleared: why 33
            local draft = GetSendMailMoney() > 0 or GetSendMailCOD() > 0
            for i = 1, SEND_SLOTS do draft = draft or select(2, GetSendMailItem(i)) ~= nil end
            if draft then return refuse(seq, 0, 0, 33) end
            local taken, pieces = {}, {}
            for i, w in ipairs(want) do   -- two pieces of one key take two slots
                local loc = firstSlot(w.id, function(l) return hasKey(l, w.lvl, w.sfx) end, taken)
                if not loc then return refuse(seq, w.id, 0, 28) end
                local info = C_Container.GetContainerItemInfo(loc.bagID, loc.slotIndex)
                if C_Item.IsBound(loc) then return refuse(seq, w.id, info.stackCount, 29) end
                local guid = C_Item.GetItemGUID(loc)
                if not guid or guid == "" then return notDone(seq, 8, w.id, 14) end   -- no identity to guard the cursor by
                taken[loc.bagID .. ":" .. loc.slotIndex] = true
                pieces[i] = { bag = loc.bagID, slot = loc.slotIndex, id = w.id, count = info.stackCount, guid = guid }
            end
            if copper + POSTAGE * math.max(1, n) > GetMoney() then return refuse(seq, 0, 0, 30) end
            -- `money`: money may move from the send on, so a cancel answers `late` (section 8)
            local c = { seq = seq, verb = "send", phase = "money", copper = copper, pieces = pieces, purse = GetMoney(),
                errs = true }
            cmd = c
            C_Timer.After(SEND_WAIT, function()   -- its end armed before any call (rule 10)
                if cmd ~= c then return end
                c.stop = c.ask and 32 or 25
                finish("noanswer")   -- SendMail ran: the mail may have gone, so never `failed`
            end)
            local ok, why = pcall(function()
                for i, p in ipairs(pieces) do
                    C_Container.PickupContainerItem(p.bag, p.slot)
                    if cursorGuid() ~= p.guid then return "the cursor did not get it" end
                    ClickSendMailItemButton(i)
                    if cursorGuid() == p.guid then return "the put-down did not take" end
                end
                for i, p in ipairs(pieces) do   -- each attachment slot holds its piece's item
                    if select(2, GetSendMailItem(i)) ~= p.id then return "an attachment is not its piece" end
                end
                c.price = GetSendMailPrice()   -- the postage the proof needs
                log("send %d: postage the client asks: %d", seq, c.price)   -- plan/06 L34 reads it
                if copper + c.price > GetMoney() then return "postage" end
                SetSendMailCOD(0)   -- as the client's own send button does
                SetSendMailMoney(copper)
                c.sending, c.mailed = true, true   -- a send-mail confirmation counts only inside its own SendMail
                SendMail(name, SUBJECT, "")
                return "none"
            end)
            c.sending = nil
            if not ok then why = "the client raised: " .. tostring(why) end
            local g = cursorGuid()
            for _, p in ipairs(pieces) do   -- still on the cursor: back now, in this hardware event, by its GUID only
                if g == p.guid then pcall(ClearCursor) end
            end
            log("send %d: %d piece(s), copper %d; stopped: %s", seq, n, copper, why)
            if cmd ~= c then return end
            if why == "postage" then return finish(refuse(seq, 0, 0, 30)) end   -- before SendMail: the draft cleared
            if why ~= "none" then   -- a raise inside SendMail can follow a send: `noanswer`; before it, `failed`
                c.stop = stopCode(why)
                return finish(c.mailed and "noanswer" or "failed")
            end
            c.sent = true
            sendProof(c)
            if cmd == c then return "pending" end
        end)
    end,
    -- 15.19 (0.4.26): the open gossip's vendor option, selected in this hardware event; ok once the merchant shows.
    vendor = function(seq, a)
        if #a > 0 then return "bad" end
        if not S.gossip then return "closed" end
        if cmd then return "busy" end
        if S.merchant then return "ok" end
        local n = 0   -- the options read (0.4.42: the line of a why 31 names it; on 13 Dec 2026 a why 31 came 3.6 s after
        -- the interact key, one ok after 4.96 s: whether the gossip showed before its options is not measured, L35)
        local ok, id = pcall(function()   -- each option to the log (plan/06 L35's probe), then the first vendor one
            local found
            for i, o in ipairs(C_GossipInfo.GetOptions()) do
                n = i
                local t = o.name
                t = (type(t) ~= "string" or issecretvalue(t)) and "(not readable)"
                    or (t:find("[^%w%s%p]") or t:find("|", 1, true)) and ("(%d bytes)"):format(#t) or t
                log("vendor %d: option %d: icon %s, override %s, flags %s, status %s, order %s, id %s, name %s", seq, i,
                    tostring(o.icon), tostring(o.overrideIconID), tostring(o.flags), tostring(o.status),
                    tostring(o.orderIndex), tostring(o.gossipOptionID), t)
                if not found and o.icon == VENDOR_ICON then found = o.gossipOptionID end
            end
            return found
        end)
        if not ok then
            log("vendor %d: a read raised: %s", seq, tostring(id))
            return "failed"
        end
        if not id then
            log("vendor %d: %d options, none with the vendor icon: refused, why 31", seq, n)
            return refuse(seq, 0, 0, 31)
        end
        local c = { seq = seq, verb = "vendor", phase = "vendor", errs = true }
        cmd = c
        C_Timer.After(VENDOR_WAIT, function()
            if cmd ~= c then return end
            c.stop = 25
            finish("failed")
        end)
        local okSel, err = pcall(C_GossipInfo.SelectOption, id)
        if not okSel then
            log("vendor %d: SelectOption raised: %s", seq, tostring(err))
            c.stop = 23
            return finish("failed")
        end
        if cmd ~= c then return end   -- the merchant showed inside the call: its result is given
        return "pending"
    end,
    -- Section 14.3, in its order: the arguments, the needs, the slot, the deposit, the call.
    post = function(seq, a)
        local AH = C_AuctionHouse
        if #a ~= 4 and #a ~= 6 then return "bad" end
        local id, qty, unit, dur, lvl, sfx = nums(a, #a, 15)   -- 15.10: an item's level and suffix, as gear `search`
        if not id or id < 1 or qty < 1 or unit < 1 or dur < 1 or dur > 3 then return "bad" end
        if not AH.SupportsCopperValues() and unit % 100 ~= 0 then return "bad" end   -- never rounded (U4)
        local why = needAuction() or quiet(true)
        if why then return why end
        local loc = firstSlot(id)
        if not loc then return notDone(seq, 1, id, 1) end
        -- 15.10: a piece that is not a commodity (status 1) posts alone: the piece the app priced, by its key (O5)
        local status = AH.GetItemCommodityStatus(loc)
        if status == 1 then
            if qty ~= 1 or not lvl then return "bad" end
            loc = firstSlot(id, function(l) return hasKey(l, lvl, sfx) end)
            if not loc then return notDone(seq, 1, id, 21) end
        elseif status == 2 and lvl then
            return "bad"
        end
        if AH.GetAvailablePostCount(loc) < qty then return notDone(seq, 1, id, 1) end
        if not AH.IsSellItemValid(loc, false) then return notDone(seq, 1, id, 2) end
        local deposit
        if status == 1 then
            log("post item %d level %d suffix %d", id, lvl, sfx)
            local sell = select(11, C_Item.GetItemInfo(id))
            if not sell or unit < sell then return notDone(seq, 1, id, 20) end
            deposit = AH.CalculateItemDeposit(loc, dur, 1)
        elseif status == 2 then
            deposit = AH.CalculateCommodityDeposit(id, dur, qty)
        else
            return notDone(seq, 1, id, 3)
        end
        if not deposit then return notDone(seq, 1, id, 5) end
        if not AH.SupportsCopperValues() then deposit = math.ceil(deposit / 100) * 100 end
        local bags = bagCount(id)
        post({ kind = "deposit", seq = seq, item = id, qty = qty, unit = unit, duration = dur, deposit = deposit,
            bags = bags })
        if deposit > GetMoney() then return "money" end
        cmd = { seq = seq, verb = "post", phase = "money", item = id, qty = qty, unit = unit, duration = dur, bags = bags }
        log("post %d x%d at %d a unit, duration %d, deposit %d", id, qty, unit, dur, deposit)
        postCall = { seq = seq, at = GetTime() }
        if status == 1 then return call("post", nil, function() return AH.PostItem(loc, dur, 1, nil, unit) end) end
        return call("post", nil, function() return AH.PostCommodity(loc, dur, qty, unit) end)
    end,
    owned = function(seq, a)
        local item
        if #a > 0 then
            item = nums(a, 1, 15)
            if not item or item < 1 or item > U32 then return "bad" end
        end
        local why = needAuction() or quiet() or (H.commandWaits() and "busy")
        if why then return why end
        cmd = { seq = seq, verb = "owned", phase = "owned", item = item }
        local r = send("owned")
        cmd.req, r.calling = r, true
        ownedCall = { seq = seq, at = GetTime() }
        C_AuctionHouse.QueryOwnedAuctions({ { sortOrder = 0, reverseSort = false } })
        r.calling = nil
        if cmd and cmd.req == r then return "pending" end   -- else its answer during the call ended it
    end,
    unpost = function(seq, a)
        local AH = C_AuctionHouse
        local id = nums(a, 1, 15)
        if not id or id < 1 then return "bad" end
        local why = needAuction() or quiet()
        if why then return why end
        local active = false
        for _, r in ipairs(S.owned and S.owned.rows or {}) do active = active or (r.auction == id and r.status == 0) end
        if not active then return notDone(seq, 2, id, 6) end
        if not AH.CanCancelAuction(id) then return notDone(seq, 2, id, 7) end
        local cost = AH.GetCancelCost(id)
        if cost > GetMoney() then return "money" end
        cmd = { seq = seq, verb = "unpost", phase = "money", auction = id, cost = cost }
        log("unpost %d, cost %d", id, cost)
        return call("unpost", { auction = id }, function() AH.CancelAuction(id) end)
    end,
}

-- `/ht <seq> <verb> <args>` (section 6). The slash command is the hardware event. A person may leave
-- out the seq for `mode`, `cancel` and `strip` (answered as seq 0).
local function run(line)
    local seq, verb, rest = line:match("^%s*(%d+)%s+(%a+)(.*)$")
    if not seq then   -- typed by a person: `/ht mode on|off` and `/ht cancel` need no seq (answered as 0)
        verb, rest = line:match("^%s*(%a+)(.*)$")
    end
    if rest and rest ~= "" and not rest:find("^%s") then verb = "" end   -- a verb ends at a space: `post2589` is no verb
    local a = {}
    for word in (rest or ""):gmatch("%S+") do a[#a + 1] = word end
    -- each result of this command; a `bid` refused before its call writes its one bid line here (0.4.41; a call's: finish)
    local function answer(s, result)
        if verb == "bid" and result ~= "pending" then
            local auction, buyout = nums(a, 2, 15)
            bidLine(s, auction, buyout, result)
        end
        report(s, result)
    end
    if not seq then
        if verb ~= "mode" and verb ~= "cancel" and verb ~= "strip" then return answer(0, "bad") end
        seq = 0
    else
        seq = tonumber(seq)
        if seq < 1 or seq > 65535 then return answer(0, "bad") end
        local w = db().seen
        if w.result[seq] then   -- a repeat: answered with its recorded result (and what a buy paid), not run; no bid line
            local paid = w.paid[seq]
            return report(seq, w.result[seq], paid and { units = paid[1], total = paid[2] })
        end
        w.list[#w.list + 1], w.result[seq] = seq, "pending"
        while #w.list > WINDOW do
            local old = table.remove(w.list, 1)
            w.result[old], w.paid[old] = nil, nil
        end
    end
    local v = VERBS[verb]
    if not v then return report(seq, "bad") end
    if not S.mode and verb ~= "mode" and verb ~= "cancel" and verb ~= "strip" then return answer(seq, "off") end
    local result = v(seq, a)
    if result then answer(seq, result) end
end
SLASH_HELLOTRADE1 = "/ht"
SlashCmdList.HELLOTRADE = run

-- The binding (Bindings.xml): mode on or off, with no seq (answered as seq 0). It fires on key down only.
function HelloTrade_Mode() setMode(0, not S.mode) end

ON = {
    ADDON_LOADED = function(name)
        if name ~= "HelloTrade" then return end
        local d = db()
        S.mode = d.settings.mode == true
        local last = d.seen.list[#d.seen.list]   -- the header keeps the last seq and result
        if last then S.seq, S.result = last, d.seen.result[last] end
        H.refresh()
        sampleFps(S.mode)
        watchHover(S.mode)
        -- plan/06 L8: the hours behind durations 1, 2 and 3 are the client's own strings (14.1, U1)
        log("durations: 1 %s, 2 %s, 3 %s", tostring(AUCTION_DURATION_ONE), tostring(AUCTION_DURATION_TWO),
            tostring(AUCTION_DURATION_THREE))
    end,
    AUCTION_HOUSE_SHOW = function()
        S.house = true
        openUntil = GetTime() + OPEN
        log("house open t=%.3f", GetTime())
        covered = hookErr == nil   -- a visit is followed only when every hook was set before it began (15.1)
        if not covered then hookErr = hookSearch() end   -- for the next visit
    end,
    AUCTION_HOUSE_CLOSED = function()   -- the client drops its queries with the house (15.1)
        S.house, cancelQuote, covered = false, false, false
        log("house closed t=%.3f", GetTime())
        db().searches, db().searchAt = {}, {}
        asked = nil   -- no update of a later visit answers it
        if cmd and cmd.verb == "search" then cmd.dropped = true end
        if req and req.kind == "owned" then req.closed = true end   -- 0.4.50: no list after it counts as its answer
    end,
    MAIL_SHOW = function()
        S.mailbox, inboxSeen = true, false
        log("mailbox open t=%.3f", GetTime())   -- 0.4.37
    end,
    MAIL_INBOX_UPDATE = function() if S.mailbox then inboxSeen = true end end,   -- 0.4.23: the client sent the inbox
    MAIL_CLOSED = function()   -- kept on a running mail: it ends closed even if the mailbox opens before its tick
        S.mailbox = false
        log("mailbox closed t=%.3f", GetTime())   -- 0.4.37
        if cmd and cmd.verb == "mail" then cmd.closed = true end
        -- 15.19: a `send` reads its proof once more; none: `noanswer` (the mail may have gone; the app reads money and bags)
        local c = cmd
        if c and c.verb == "send" then
            if c.sent then sendProof(c) end
            if cmd == c then
                c.stop = c.ask and 32 or 25
                finish("noanswer")
            end
        end
    end,
    -- 15.19: a `vendor` ends `ok` once the merchant shows (its gate: no merchant open before its select)
    MERCHANT_SHOW = function()
        S.merchant = true
        local v = cmd and cmd.verb == "vendor" and cmd.seq   -- 0.4.45: each show's own time in the log (plan/06 L35)
        if v then log("merchant show: vendor %d", v) else log("merchant show: no vendor running") end
        if v then finish("ok") end
    end,
    MERCHANT_CLOSED = function()
        S.merchant = false
        if cmd and cmd.verb == "sell" then cmd.closed = true end
    end,

    COMMODITY_PRICE_UPDATED = function(unit, total)
        if answered("start") then   -- the running buy's quote
            local c = cmd
            post({ kind = "quote", seq = c.seq, item = c.id, qty = c.qty, unit = unit, total = total })
            -- `upto` may span price levels: its guard is total <= qty x max, not total = unit x qty (414 section 6)
            if unit > c.max or (c.upto and total > c.max * c.qty) or (not c.upto and total ~= unit * c.qty) then
                C_AuctionHouse.CancelCommoditiesPurchase()
                return finish("over", { unit = unit, total = total })
            end
            if total > GetMoney() then
                C_AuctionHouse.CancelCommoditiesPurchase()
                return finish("money", { unit = unit, total = total })
            end
            c.phase, c.total, c.purse = "money", total, GetMoney()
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
        if answered("confirm") then return settlePaid(cmd) end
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
        if answered("post") then return failedWith(1, cmd.item, err + 1) end
        if answered("unpost") then return failedWith(2, cmd.auction, err + 1) end
        raw("AUCTION_HOUSE_SHOW_ERROR", err)
    end,
    ITEM_SEARCH_RESULTS_UPDATED = function(key, newAuction)
        trace("ITEM_SEARCH_RESULTS_UPDATED", "item=" .. tostring(key.itemID) .. " level=" .. tostring(key.itemLevel)
            .. " suffix=" .. tostring(key.itemSuffix))   -- plan/06 L13: the full key
        -- the running search's answer only when its query is the key's one unproven query, in its 10 s (15.1); an update
        -- with a new auction id is the client's own addition, not an answer
        local q, at = searches()
        local k = keyStr(key)
        local a = asked
        local own = newAuction == nil and a ~= nil and not a.ahead and sameKey(a.key, key) and GetTime() - a.at < WAIT
            and q[k] == 1
        if own then
            q[k], asked = nil, nil
        elseif newAuction == nil and not q[k] then   -- no counted query explains it: the key waits WAIT from now
            at[k] = GetTime()
            log("search: an update of %s that no counted query explains", k)
        end
        -- the running command's answer; a request whose command ended goes only with that command's own answer too
        local mine = own and cmd ~= nil and cmd == a.cmd
        local orphan = own and req ~= nil and not (cmd and cmd.req == req)
        local got = (mine or orphan) and answered("search", req and sameKey(key, req.key))
        if not (mine and got) then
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
                if #out < MSG_MAX then   -- 0.4.51: the first rows and the result stay among the MSG_MAX messages kept
                    post({ kind = "listing", seq = cmd.seq, item = key.itemID, auction = r.auctionID, qty = r.quantity,
                        buyout = r.buyoutAmount or 0 })
                end
                -- 0.4.41 (plan/06 L38): every row, every quantity, in the saved log too
                -- ponytail: a line a row; a key with hundreds of rows pushes older lines past LOG_MAX
                log("%d listing: item %d, auction %d, quantity %d, buyout %d", cmd.seq, key.itemID, r.auctionID,
                    r.quantity, r.buyoutAmount or 0)
            end
        end
        if #out >= MSG_MAX then log("%d search: %d rows, the first %d on the strip", cmd.seq, #out, MSG_MAX - 1) end
        finish("ok", { item = key.itemID, listings = out })
    end,

    -- 15.2: the bag verb ends at the first bag update after which its bag slot holds the bag
    EQUIP_BIND_CONFIRM = function(slot)   -- 15.15 (0.4.19): only during a `bag`'s own PutItemInBag (synchronous)
        if cmd and cmd.verb == "bag" and cmd.putting then
            cmd.ask = slot
            log("bag %d: the client asks to bind it (slot %s)", cmd.seq, tostring(slot))
        end
    end,
    BAG_UPDATE_DELAYED = function()
        if cmd and cmd.verb == "bag" and not cmd.stopped and equippedHere(cmd) then finish("ok") end   -- 15.9: this very bag, by its GUID
        if cmd and cmd.verb == "empty" then   -- 15.9: ok once its thing is in its place
            local r = settled(cmd)
            if r[1] then cmd.read = r; finish("ok") end
        end
        if cmd and cmd.verb == "send" and cmd.sent then sendProof(cmd) end   -- 15.19: a time to read, nothing more
    end,
    PLAYER_MONEY = function()
        if cmd and cmd.verb == "send" and cmd.sent then sendProof(cmd) end   -- 15.19, as above
        if cmd and cmd.verb == "buy" and cmd.succeeded then settlePaid(cmd) end   -- section 6: the purse's fall (0.4.40)
    end,
    GOSSIP_SHOW = function() S.gossip = true end,   -- 15.19: `vendor` needs it open; the strip's gossip byte (0.4.43)
    GOSSIP_CLOSED = function() S.gossip = false end,   -- the vendor's select closes it: a running `vendor` goes on
    -- 15.19: they name no mail: information only
    MAIL_SEND_SUCCESS = function() log("MAIL_SEND_SUCCESS (names no mail)") end,
    MAIL_FAILED = function(id) log("MAIL_FAILED, item %s (names no mail)", tostring(id)) end,
    -- 15.19: a confirmation the client asks inside a `send`'s own SendMail (synchronous): a person's click only
    SECURE_TRANSFER_CONFIRM_SEND_MAIL = function()
        if cmd and cmd.verb == "send" and cmd.sending then
            cmd.ask = true
            return log("send %d: the client asks a person to confirm the send: nothing confirms it", cmd.seq)
        end
        log("a send-mail confirmation outside a send's call (not followed)")
    end,

    COMMODITY_SEARCH_RESULTS_UPDATED = function(id)
        rowsAt[id] = GetTime()   -- 15.7
        -- 0.4.30: a `search ITEM` or `price ITEM` of this item looks now, not at its next 0.2 s look; its look reads the
        -- client's state, as every 0.2 s (the update only wakes it)
        if cmd and cmd.look and cmd.item == id then cmd.look() end
        -- 0.4.25: a gear-form search of this item ends `refused` once the client knows the item as a commodity (the
        -- item's state, not this update, decides: the update names no query)
        local c = cmd
        if c and c.verb == "search" and c.gear and c.gear.itemID == id and not c.dropped and GetTime() - c.at < WAIT
            and commodity(id) then   -- in its 10 s and its house visit only: else noanswer at 10 s, as before
            if req and req == c.req then req = nil end
            notDone(c.seq, 5, id, 27)
            finish("refused")
        end
        -- 15.1 (0.4.11): in a probe window only (`L1` with gear on), so it displaces no L1 line outside one
        if probing() then trace("COMMODITY_SEARCH_RESULTS_UPDATED", "item=" .. tostring(id)) end
    end,
    ITEM_SEARCH_RESULTS_ADDED = function(key) trace("ITEM_SEARCH_RESULTS_ADDED", "item=" .. tostring(key.itemID)) end,

    -- post, owned and unpost (section 14). The post events name no request (section 8): each result is maybe done.
    AUCTION_HOUSE_AUCTION_CREATED = function(auction)
        if answered("post") then return finish("ok", { auction = auction }) end
        raw("AUCTION_HOUSE_AUCTION_CREATED", auction)
    end,
    AUCTION_HOUSE_POST_ERROR = function()
        if answered("post") then return failedWith(1, cmd.item, 255) end
        raw("AUCTION_HOUSE_POST_ERROR")
    end,
    AUCTION_HOUSE_POST_WARNING = function() raw("AUCTION_HOUSE_POST_WARNING") end,   -- never confirmed (14.2)
    -- this client's id is not the owned list's auction id (111 for 410303281, 0 during a buy; #483): the first
    -- AUCTION_CANCELED while an unpost is in flight is its answer, whatever its id; otherwise raw, and it never
    -- touches another request, not even one past its 10 s whose timer has not run (review of #484)
    AUCTION_CANCELED = function(auction)
        local r = req
        if r and r.kind == "unpost" and answered("unpost") then
            log("unpost %d: AUCTION_CANCELED %s", r.auction, tostring(auction))
            return finish("ok")
        end
        raw("AUCTION_CANCELED", auction)
    end,
    AUCTION_HOUSE_AUCTIONS_EXPIRED = function(auction)
        post({ kind = "expired", seq = 0, auction = auction })
        log("auction %d expired", auction)
    end,
    -- Every update, asked by `owned` or not, makes a passive snapshot. 0.4.50 (14.3, #837): it also ends a running
    -- `owned` when the list is whole and answers its own query. The update names no query, so the channel says whose it
    -- is: nothing waited at the call (quiet()), the client sent the query's message inside the call, no other went out
    -- before the next response, and the update came in that response's frame. An update out of that frame can hold the old
    -- list (live, 23 Dec 2026, seq 35192: before it). An empty list ends nothing: the client also shows none before it has
    -- the list. Any doubt: the 10 s.
    OWNED_AUCTIONS_UPDATED = function()
        local r = req and req.kind == "owned" and req or {}
        log("owned update: owned %s, post %s, response %s, full %s, %d rows, sent %d, own %s", since(ownedCall),
            since(postCall), lastResponse and ("+%.3f s"):format(GetTime() - lastResponse) or "none",
            tostring(C_AuctionHouse.HasFullOwnedAuctionResults()), C_AuctionHouse.GetNumOwnedAuctions(), r.sends or 0,
            r.ownSent and "yes" or "no")
        if req and GetTime() - req.at >= WAIT then expire() end   -- its 10 s ran out first (a late timer)
        r.updated = true
        snapshot(0)
        if req == r and cmd and cmd.req == r and r.answerAt == GetTime() and not r.closed and S.owned.full
            and S.owned.count > 0 then
            log("owned %d: whole at its answer, +%.3f s", cmd.seq, GetTime() - r.at)
            req = nil
            snapshot(cmd.seq, cmd.item)
            finish("ok")
        end
    end,

    -- The auction channel (section 9), whoever sent the request.
    AUCTION_HOUSE_THROTTLED_MESSAGE_SENT = function()
        trace("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
        chan.wait = chan.wait or GetTime()
        chan.waiting = math.max(0, (chan.waiting or 0) - 1)   -- a queued message goes out first (the queue's order)
        if asked and asked.ahead then   -- the queue moved: HelloTrade's own query goes out when its turn comes
            asked.ahead = asked.ahead > 1 and asked.ahead - 1 or nil
            asked.sent = asked.ahead == nil   -- an earlier message's send is not its own
        elseif asked then
            asked.sent = true
        end
        chan.queued = chan.waiting > 0 and GetTime() or nil   -- the queue moved: its 20 s start again while one waits
        if window then window.sends = window.sends + 1 end   -- 14.6: every send, from any source
        if req and req.kind == "owned" then   -- 14.3: its own message is the one the client sends inside the call
            req.sends, req.ownSent = (req.sends or 0) + 1, req.ownSent or req.calling
        end
    end,
    AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED = function()
        trace("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED")
        lastResponse = GetTime()
        -- section 9: a response ends the sent-without-response wait. While queued messages still wait, it starts their
        -- 20 s again and does not end the wait: those messages are not sent by it (P7).
        chan.wait = nil
        chan.queued = (chan.waiting or 0) > 0 and GetTime() or nil
        -- 14.3: the first response after an `owned`'s call is its own when its own message is the only one sent since
        if req and req.kind == "owned" and not req.answerAt then
            req.answerAt = req.ownSent and req.sends == 1 and GetTime() or -1
        end
    end,
    AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED = function()
        trace("AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED")
        chan.queued = chan.queued or GetTime()
        chan.waiting = (chan.waiting or 0) + 1
        if asked and not asked.sent and not asked.ahead then asked.ahead = chan.waiting end   -- it waits, last in the queue
    end,
    AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED = function()
        trace("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
        chan.waiting = math.max(0, (chan.waiting or 0) - 1)
        if chan.waiting == 0 then chan.queued = nil end   -- nothing waits in the queue: no queue wait to time
        if asked and not asked.sent then asked = nil end   -- it can be HelloTrade's own query: no update is its answer
        log("auction message dropped")
    end,
    AUCTION_HOUSE_THROTTLED_SYSTEM_READY = function()
        local waited = (chan.waiting or 0) > 0 or chan.queued ~= nil
        chan.waiting, chan.queued = 0, nil   -- the client's channel starts again: nothing of it waits
        if asked and not asked.sent then asked = nil end   -- a query it held may never be sent
        trace("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")   -- with its GetTime(), as the channel's other events (0.4.11)
        -- 0.4.34: only after a wait; live on 6 Dec 2026 it came about twice a second and filled 270 of the 500 lines
        if waited then log("auction channel ready") end
    end,

    -- The client's mail-money Accept dialog (section 5.2): the seq of the `mail` that showed it.
    SECURE_TRANSFER_CONFIRM_TAKE_MAIL_MONEY = function()
        local err = hookMail()   -- its Accept is seen only by the post-hook: set before the dialog is followed
        if err then return log("mail: an Accept dialog not followed (the client's mail calls cannot be followed: %s)", err) end
        if not hooks.set.TakeMailMoney then   -- 0.4.5: its end cannot be seen, so no flag (a person's dialog: mail opens none)
            if hooks.ours and cmd and cmd.verb == "mail" then   -- its own take opened one anyway: it ends after the call
                cmd.ownDialog = true
                if cmd.took then cmd.took.dialog = true end   -- no money message: its Accept cannot be seen
            end
            return log("mail: an Accept dialog not followed (its Accept cannot be followed: %s)", tostring(hooks.acceptErr))
        end
        -- the client fires it inside the call that opens it (SynchronousEvent): inside HelloTrade's own take it is that
        -- take's dialog, with the running mail's seq; any other (a person's shift-click) has seq 0 and no take
        hooks.dialog = hooks.ours and cmd ~= nil and cmd.verb == "mail" and cmd.took ~= nil
        S.mailMoney, S.mailSeq = true, hooks.dialog and cmd.seq or 0
        if hooks.dialog then cmd.took.dialog, cmd.took.busy = true, true end   -- busy from its event, not a tick's sample
        if hooks.dialog and cmd.wait then cmd.wait.busy = true end   -- 0.4.37: the effect's clock too
        post({ kind = "mailmoney", seq = S.mailSeq })
    end,
    SECURE_TRANSFER_CANCEL = function()   -- the running mail's last take did not pay, when the dialog was its own
        S.mailMoney, S.mailSeq = false, 0
        local t = hooks.dialog and cmd and cmd.verb == "mail" and cmd.took
        if t and t.dialog then t.cancelled = true end
        hooks.dialog = false
    end,
    -- The dialog ends by its Accept (onAccept, the post-hook on its button's call) or SECURE_TRANSFER_CANCEL only: money
    -- arriving names no mail, so PLAYER_MONEY is not followed for it (0.4.3; a `send` reads at it, 15.19).
    UI_ERROR_MESSAGE = function(errorType, message)   -- e.g. a vendor that refuses an item
        if cmd and (cmd.phase == "bag" or cmd.errs) then   -- 15.2, 15.9 (0.4.18), 15.19: information only; nothing ties it to this move
            cmd.err = tonumber(errorType) or 0
            return log("%s %d: the client said (%d): %s", cmd.verb, cmd.seq, cmd.err, tostring(message))
        end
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
f:SetScript("OnEvent", function(_, e, ...)
    if cmd and cmd.held and HOLD[e] then   -- an answer during the running call: settled when it returns
        cmd.held[#cmd.held + 1] = { n = select("#", ...) + 1, e, ... }
        return
    end
    ON[e](...)
end)
