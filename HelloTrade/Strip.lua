-- The trade strip (docs/specs/414-strip.md, section 8): HelloTrade's live state, its messages and
-- HelloForever's scan as squares the reader reads from the same capture as today's strip.
-- Format 4 frames (0.4.45): format 2's (414-strip section 8, "The owned list": the owned list, 414 section 14.3, is a
-- second chunk stream beside the scan) with the gossip byte ("The gossip byte", format 3) and the panels byte ("The
-- panels byte") in the header.
-- A frame every 0.1 s while it draws; only the squares whose colour changes are written.
--
-- What it draws (414 section 4): in trader mode the whole frame; after mode off the header and the
-- messages (flag 128, no chunk) while a command runs, the last result is under 2 s old or a message
-- has not shown in 10 frames; else nothing (the area hidden). Messages posted while nothing is drawn
-- are kept, the 16 newest, and drawn first when it draws again.
-- The pure parts (bytes, squares, the scan's chunks) are HelloTrade.strip, for the tests and the
-- vectors in tests/vectors/trade/.

local H = HelloTrade
local floor, ceil, min, max = math.floor, math.ceil, math.min, math.max
local DWELL, RESERVE, HIDDEN, BUILD = 0.1, 128, 16, 500   -- s; bytes; messages; items a frame
local SHOWN, HOVER = 10, 3   -- the frames that a message shows in at least; a hover's
local FINDER = { 4, 2, 1, 7, 0, 6, 3, 5 }
local START = { [9] = 31, [6] = 73 }   -- the first data square: finder, depth, references
local RESULT = { ok = 1, over = 2, money = 3, busy = 4, closed = 5, unsupported = 6, noanswer = 7, failed = 8,
    wedged = 9, bad = 10, off = 11, cancelled = 12, late = 13, none = 14, pending = 15, refused = 16 }
local REQUEST = { search = 1, start = 2, confirm = 3, bid = 4, post = 5, owned = 6, unpost = 7 }
-- each message kind: its number, then the fields of HelloTrade.messages that make its body, in order
local KINDS = {
    result = { 1, "seq", "result", "units", "total" },
    quote = { 2, "seq", "item", "qty", "unit", "total" },
    listing = { 3, "seq", "item", "auction", "qty", "buyout" },
    bid = { 4, "seq", "auction", "result" },
    ["mail taken"] = { 5, "seq", "sender", "item", "count", "money" },
    sold = { 6, "seq", "item", "count", "money" },
    refused = { 7, "seq", "item", "count", "why" },
    deposit = { 8, "seq", "item", "qty", "unit", "duration", "deposit", "bags" },
    posted = { 9, "seq", "item", "qty", "unit", "duration", "result", "auction", "bagsCall", "bagsEnd", "fall", "sends",
        "own" },
    unposted = { 10, "seq", "auction", "result", "cost", "fall", "sends", "own" },
    ["not done"] = { 11, "seq", "verb", "id", "why", "error" },
    expired = { 12, "seq", "auction" },
    bagged = { 13, "seq", "item", "inv", "before", "after" },   -- 414 section 15.5
    hover = { 14, "seq", "what", "text" },   -- 414 section 15.3; the text: its byte count, then each byte
    price = { 15, "seq", "item", "unit", "qty", "own", "total" },   -- 414 section 15.7
    bags = { 16, "seq", "list" },   -- 414 section 15.8; the list: the count of slots, then slot, item, slots each
    emptied = { 17, "seq", "slot", "item", "left", "bag" },   -- 414 section 15.9
    keys = { 18, "seq", "item", "total", "rows" },   -- 414 section 15.11; the rows: their count, then level, suffix, count, locked each
    ownkeys = { 19, "seq", "item", "total", "list" },   -- 414 section 15.12; the list: its count, then auction id, level, suffix each
    invoice = { 20, "seq", "type", "item", "count", "bid", "buyout", "deposit", "cut", "text" },   -- 414 section 15.16
    sent = { 21, "seq", "copper", "postage", "items" },   -- 414 section 15.19; the items: their count, then item id, count each
    ["mail left"] = { 22, "seq", "left", "why", "free", "pieces", "total" },   -- 414 section 15.21 (0.4.44; total 0.4.47); not `items`: a group
    ["mail row"] = { 23, "seq", "row", "sender", "cod", "money", "returned", "items", "hours" },   -- 414 section 15.22 (0.4.46; hours 0.4.47)
}

----------------------------------------------------------------------
-- Bytes (section 8 and docs/STRIP.md, sections 2 and 3)
----------------------------------------------------------------------
local E = {}
H.strip = E

function E.varint(out, n)
    n = max(0, floor(tonumber(n) or 0))
    while n >= 128 do
        out[#out + 1] = n % 128 + 128
        n = floor(n / 128)
    end
    out[#out + 1] = n
end

function E.put(out, n, width)   -- big-endian
    for i = width - 1, 0, -1 do out[#out + 1] = floor(n / 256 ^ i) % 256 end
end

function E.check(t, first, last)
    local s1, s2 = 0, 0
    for i = first, last do
        s1 = (s1 + t[i]) % 255
        s2 = (s2 + s1) % 255
    end
    return s1, s2
end

local function add(out, s) for i = 1, #s do out[#out + 1] = s:byte(i) end end
local function str(t) local p = {} for i, b in ipairs(t) do p[i] = string.char(b) end return table.concat(p) end

local GROUP = { list = 3, rows = 4, items = 2 }   -- a list field: the values a group holds
-- A message as its bytes: number (2), kind (1), length (1), body (varints); nil for a kind the strip
-- does not carry (raw events stay in HelloTrade's log only).
function E.message(m)
    local k = KINDS[m.kind]
    if not k then return end
    local body = {}
    for i = 2, #k do
        local v = m[k[i]]
        if k[i] == "result" then v = RESULT[v] or 0 end
        if GROUP[k[i]] then   -- groups of 3 (bags, ownkeys), 4 (keys) or 2 (sent)
            E.varint(body, #v / GROUP[k[i]])
            for j = 1, #v do E.varint(body, v[j]) end
        elseif k[i] == "text" then
            v = tostring(v or "")
            E.varint(body, #v)
            for j = 1, #v do E.varint(body, v:byte(j)) end
        else
            E.varint(body, v)
        end
    end
    local out = {}
    E.put(out, m.n % 65536, 2)
    out[#out + 1], out[#out + 2] = k[1], #body
    for _, b in ipairs(body) do out[#out + 1] = b end
    return str(out)
end

-- One scan item after its id (HelloForever's "units,lowest,atLowest;price:units;..."): units, lowest
-- price, units at it, the count of further levels, each (its price less the one before, units),
-- the vendor price, the commodity flag. nil for an entry that is not a depth string.
function E.item(text, vendor, flag)
    local units, low, atLow, rest = tostring(text):match("^(%d+),(%d+),(%d+)(.*)$")
    if not units then return end
    local out, levels = {}, {}
    for p, u in rest:gmatch(";(%d+):(%d+)") do levels[#levels + 1] = { tonumber(p), tonumber(u) } end
    E.varint(out, units); E.varint(out, low); E.varint(out, atLow); E.varint(out, #levels)
    local prev = tonumber(low)
    for _, l in ipairs(levels) do
        E.varint(out, l[1] - prev); E.varint(out, l[2])
        prev = l[1]
    end
    E.varint(out, vendor); E.varint(out, flag)
    return str(out)
end

-- The scan's chunks: whole items of at most `size` bytes, each chunk's first id from 0. `items` is
-- { { id, bytes }, ... } sorted by id. A scan with no items is one chunk of no bytes.
function E.cut(items, size)
    local chunks, cur, n, last = {}, {}, 0, 0
    for _, it in ipairs(items) do
        local head = {}
        E.varint(head, it[1] - last)
        local s = str(head) .. it[2]
        if n > 0 and n + #s > size then
            chunks[#chunks + 1] = table.concat(cur)
            cur, n = {}, 0
            head = {}
            E.varint(head, it[1])
            s = str(head) .. it[2]
        end
        cur[#cur + 1], n, last = s, n + #s, it[1]
    end
    chunks[#chunks + 1] = table.concat(cur)
    return chunks
end

-- A frame's bytes. `f`: the header's fields (section 8's names, camel case), `messages` (strings from
-- E.message), `chunk` { index, data } or nil (index 65535: no chunk). `f.format` 2 (the owned list beside the
-- scan, "The owned list"): `listId` and `listChunks` after `chunks`, and the chunk's `stream` (0 the scan, 1 the
-- owned list) before its index, inside its check; 1 when nil. `f.format` 3 ("The gossip byte"): format 2's, and
-- `gossip` after `listChunks`. `f.format` 4 ("The panels byte"): format 3's, and `panels` after `gossip`.
function E.frame(f)
    local format = f.format or 1
    local two = format >= 2
    local t = { format }
    E.put(t, f.session, 2); E.put(t, f.seq, 2); t[#t + 1] = f.side; t[#t + 1] = f.lines
    E.put(t, f.perLine, 2); t[#t + 1] = f.flags; E.put(t, f.money, 6); t[#t + 1] = f.bagSlots
    E.put(t, f.lastSeq, 2); t[#t + 1] = f.lastResult; t[#t + 1] = f.request; t[#t + 1] = f.requestAge
    E.put(t, f.mailSeq, 2); E.put(t, f.scanId, 4); t[#t + 1] = f.cut; E.put(t, f.chunks, 2)
    if two then E.put(t, f.listId, 4); E.put(t, f.listChunks, 2) end
    if format >= 3 then t[#t + 1] = f.gossip end
    if format >= 4 then t[#t + 1] = f.panels end
    t[#t + 1] = #f.messages
    for _, m in ipairs(f.messages) do add(t, m) end
    if f.chunk then
        local at = #t + 1
        if two then t[#t + 1] = f.chunk.stream end
        E.put(t, f.chunk.index, 2); E.put(t, #f.chunk.data, 2); add(t, f.chunk.data)
        local s1, s2 = E.check(t, at, #t)
        t[#t + 1], t[#t + 2] = s1, s2
    else
        if two then t[#t + 1] = 0 end
        E.put(t, 65535, 2); E.put(t, 0, 2)
    end
    local s1, s2 = E.check(t, 1, #t)
    t[#t + 1], t[#t + 2] = s1, s2
    return t
end

-- Bytes to squares, `bits` a square, most significant first, the last filled with 0 bits.
function E.squares(bytes, bits)
    local out, acc, have = {}, 0, 0
    for i = 1, #bytes do
        acc, have = acc * 256 + bytes[i], have + 8
        while have >= bits do
            local unit = 2 ^ (have - bits)
            local s = floor(acc / unit)
            out[#out + 1] = s
            acc, have = acc - s * unit, have - bits
        end
    end
    if have > 0 then out[#out + 1] = acc * 2 ^ (bits - have) end
    return out
end

-- The references: at 9 bits the ramp (code 0, then levels 1 to 7 of red, green, blue), at 6 bits
-- the drawn palette (the 64 codes in order).
E.REFERENCES = { [9] = { 0 }, [6] = {} }
for _, step in ipairs({ 64, 8, 1 }) do
    for k = 1, 7 do E.REFERENCES[9][#E.REFERENCES[9] + 1] = k * step end
end
for c = 0, 63 do E.REFERENCES[6][c + 1] = c end
E.FINDER, E.START = FINDER, START

-- A frame's bytes room for `area` squares at `bits`, and the chunk size: the room with no message
-- less the header (32), the chunk's index, length and check (6), the frame check (2) and the reserve.
-- Format 2 holds 7 bytes less a chunk: its header's list id and list chunks (6) and the chunk's stream byte;
-- format 3 one more, its gossip byte; format 4 one more again, its panels byte.
local MORE = { [2] = 7, [3] = 8, [4] = 9 }   -- each format's bytes a chunk holds less than format 1's
function E.room(area, bits) return floor((area - START[bits]) * bits / 8) end
function E.chunkSize(area, bits, format)
    return E.room(area, bits) - 32 - 6 - 2 - RESERVE - (MORE[format] or 0)
end

-- The owned list's chunks (format 2, "The owned list"): chunk 0 begins with the head (seq 2, flags 1 with 1 `full`,
-- count 2, missing 2, check of 2, sends 1, own calls 1, then item and bag count as varints); then whole auctions of
-- at most `size` bytes a chunk, each: auction id, item id, quantity, price, time left, status as varints. `o` is a
-- snapshot of HelloTrade.state.owned (HelloTrade.lua); an empty list is chunk 0 with the head alone.
function E.ownedChunks(o, size)
    local h = {}
    E.put(h, o.seq, 2); h[#h + 1] = o.full and 1 or 0; E.put(h, min(o.count, 65535), 2)
    E.put(h, min(o.missing, 65535), 2)
    E.put(h, o.checkOf, 2); h[#h + 1] = min(o.sends, 255); h[#h + 1] = min(o.own, 255)
    E.varint(h, o.item); E.varint(h, o.bags)
    local chunks, cur, n = {}, { str(h) }, #h
    for _, r in ipairs(o.rows) do
        local b = {}
        E.varint(b, r.auction); E.varint(b, r.item); E.varint(b, r.qty); E.varint(b, r.price); E.varint(b, r.left)
        E.varint(b, r.status)
        if n > 0 and n + #b > size then
            chunks[#chunks + 1] = table.concat(cur)
            cur, n = {}, 0
        end
        cur[#cur + 1], n = str(b), n + #b
    end
    chunks[#chunks + 1] = table.concat(cur)
    return chunks
end

----------------------------------------------------------------------
-- The scan (414 section 5.1): HelloForever's, read only, with the vendor price and commodity flag.
----------------------------------------------------------------------
local scan = { id = 0, cut = 0, chunks = {}, next = 0, sent = 0, quota = 0, last = 0 }   -- what the carousel sends;
-- sent: its chunks drawn, any mode; quota: the count the transfer with mode off draws to; last: its last chunk's time
local build                                               -- a scan being prepared over frames
-- 0.4.9 (414-strip section 8, "The scan with mode off"): with `strip scan on` and mode off, a new scan is drawn for
-- ROUNDS rounds of its chunks, then the area hides; WATCH: how often a hidden strip looks for one; REPEAT: then one
-- more round REPEAT seconds after the scan's last chunk, for a reader that started after them (a reader that has the
-- scan ignores it).
local ROUNDS, WATCH, REPEAT = 2, 0.2, 300
-- The owned list (414 section 14.3) in the carousel (414-strip section 8, "The owned list"). `list` is the active
-- snapshot, the one the header names in every frame: its list id counts from 1 within this session (a UI load); a
-- new active snapshot, or a new geometry (the bits, the squares, the place), is a new list id, cut anew. `sent`: its
-- chunks sent. An `owned` command's snapshot (seq not 0) stays active until it has gone round three times; a passive
-- one until the end of a whole round. A new snapshot waits in one of two places: one for a command's snapshot (one
-- at most: a command runs alone), one for the newest passive one (a newer passive one replaces only it). When the
-- active one may give way, the waiting command snapshot becomes active first (a waiting passive one made before it
-- is dropped), then the waiting passive one. The active one gives way only at the end of a whole round, and a
-- command's not before its third. `slot` counts the frames with a chunk, across list ids. At most 64 chunks a
-- list: 1,000 auctions of at most 25 bytes at the smallest chunk (520 bytes: 1,000 squares at 6 bits) are 49.
local list, listN, slot = { id = 0, chunks = {}, next = 0, sent = 0 }, 0, 0
local waitCommand, waitPassive, taken, takenCommand   -- the two waiting places; the newest snapshots seen

-- True while a command's snapshot waits (or is not yet taken): a new `owned` then answers busy (414 section 14.3),
-- so at most one waits and none is lost.
function H.commandWaits()
    local c = H.state.ownedCommand
    return waitCommand ~= nil or (c ~= nil and c ~= takenCommand)
end

local function listStep(size, geometry)
    local c, o = H.state.ownedCommand, H.state.owned
    if c and c ~= takenCommand then waitCommand, takenCommand = c, c end
    if o and o ~= taken then
        taken = o
        if o.seq == 0 then waitPassive = o end
    end
    local n, sent = #list.chunks, list.sent
    local held = list.snap and (sent == 0 or sent % n ~= 0 or list.snap.seq ~= 0 and sent < 3 * n)
    local snap = list.snap
    if not held and waitCommand then
        snap, waitCommand = waitCommand, nil
        if waitPassive and waitPassive.n < snap.n then waitPassive = nil end   -- made before the command's: stale
    elseif not held and waitPassive then
        snap, waitPassive = waitPassive, nil
    end
    if snap and (snap ~= list.snap or geometry ~= list.geometry) then
        listN = listN + 1
        list = { id = listN, snap = snap, geometry = geometry, chunks = E.ownedChunks(snap, size), next = 0, sent = 0 }
    end
end

local function newScan()   -- HelloForever's complete scan when the carousel does not have it and is not building it
    local a = type(HelloForeverDB) == "table" and HelloForeverDB.auction
    if type(a) == "table" and a.done == true and type(a.at) == "number" and type(a.items) == "table"
        and a.at ~= scan.id and not (build and build.at == a.at) then return a end
end

-- 0.4.9: true when the current cut owes the transfer with mode off a chunk. Never while a newer scan waits or is built
-- (its old chunks would publish an old scan); ROUNDS rounds after a cut; then one more round REPEAT seconds after the
-- scan's last chunk drawn, in any mode (so rounds drawn in trader mode count)
local function owed()
    if build or newScan() or #scan.chunks == 0 then return false end
    if scan.sent < scan.quota then return true end
    if GetTime() - scan.last >= REPEAT then
        scan.quota = scan.sent + #scan.chunks
        return true
    end
    return false
end

-- The frame's one chunk ("Sharing the chunk slot"). While both streams have something to send, a frame whose count
-- is even carries the scan and one whose count is odd may carry the list: the list takes its odd frames for the
-- active snapshot's first three rounds, then one odd frame in five. One stream alone takes every frame with a chunk.
local function nextChunk(scanOnly)   -- scanOnly: the transfer with mode off carries the scan alone
    local l, hasScan = list, #scan.chunks > 0 and (not scanOnly or owed())
    local useList = not scanOnly and #l.chunks > 0
        and (not hasScan or (slot % 2 == 1 and (l.sent < 3 * #l.chunks or (slot - 1) / 2 % 5 == 0)))
    local chunk
    if useList then
        chunk = { stream = 1, index = l.next, data = l.chunks[l.next + 1] }
        l.next, l.sent = (l.next + 1) % #l.chunks, l.sent + 1
    elseif hasScan then
        chunk = { stream = 0, index = scan.next, data = scan.chunks[scan.next + 1] }
        scan.next, scan.sent, scan.last = (scan.next + 1) % #scan.chunks, scan.sent + 1, GetTime()
    end
    if chunk then slot = slot + 1 end
    return chunk
end

local function vendorPrice(id)
    local p = select(11, C_Item.GetItemInfo(id))
    return type(p) == "number" and p >= 0 and floor(p) or 0
end

local function commodity(id)   -- 1 a commodity, 0 not, 2 not known (not cached)
    local info = C_AuctionHouse.GetItemKeyInfo(C_AuctionHouse.MakeItemKey(id))
    if type(info) ~= "table" or info.isCommodity == nil then return 2 end
    return info.isCommodity and 1 or 0
end

-- 0.4.9: `strip scan on` with mode off: true while a scan waits or is built, or the current cut is owed a chunk
local function transfer()
    local s = type(HelloTradeDB) == "table" and HelloTradeDB.settings
    return type(s) == "table" and s.scan == true and (build ~= nil or newScan() ~= nil or owed())
end

local function scanStep(size, geometry)
    local a = newScan()
    if a then
        local ids = {}
        for id, text in pairs(a.items) do
            if type(id) == "number" and type(text) == "string" then ids[#ids + 1] = id end
        end
        table.sort(ids)
        build = { at = a.at, items = a.items, ids = ids, done = {}, i = 0 }
    end
    if build then   -- BUILD items a frame
        for _ = 1, BUILD do
            build.i = build.i + 1
            local id = build.ids[build.i]
            if not id then break end
            local b = E.item(build.items[id], vendorPrice(id), commodity(id))
            if b then build.done[#build.done + 1] = { id, b } end
        end
        if build.i > #build.ids then
            scan = { id = build.at, cut = 0, items = build.done, next = 0, sent = 0, quota = 0, last = 0, chunks = {} }
            build = nil
        end
    end
    if scan.id ~= 0 and scan.geometry ~= geometry then   -- a new cut for a new scan or a new geometry
        scan.chunks, scan.cut, scan.next, scan.sent, scan.geometry = E.cut(scan.items, size), scan.cut % 255 + 1, 0, 0,
            geometry
        scan.quota = ROUNDS * #scan.chunks
    end
end

----------------------------------------------------------------------
-- Drawing
----------------------------------------------------------------------
local function level9(k) return 0.29 + k * 0.71 / 7 end
local COLOUR = {}   -- key -> { r, g, b }: digits 1000 + d, 9-bit codes c, 6-bit codes 2000 + c, black -1
for d = 0, 7 do COLOUR[1000 + d] = { floor(d / 4), floor(d / 2) % 2, d % 2 } end
for c = 0, 511 do COLOUR[c] = { level9(floor(c / 64)), level9(floor(c / 8) % 8), level9(c % 8) } end
for c = 0, 63 do COLOUR[2000 + c] = { floor(c / 16) / 3, floor(c / 4) % 4 / 3, c % 4 / 3 } end
COLOUR[-1] = { 0, 0, 0 }

local area, cells, shown, unit = nil, {}, {}, 1
local session, seq, lastN, drawn, ticker = 0, 0, 0, false, nil
local pending = {}   -- messages to draw: { n, bytes, times }
local where          -- the geometry the cells are placed for

local function settings()
    local s = HelloTradeDB and HelloTradeDB.settings or {}
    local bits = s.bits == 6 and 6 or 9
    return bits, min(4000, max(1000, floor(tonumber(s.squares) or 4000)))
end

local function paint(i, key, side, per)
    if shown[i] == key then return end
    shown[i] = key
    local t = cells[i]
    if not t then
        t = area:CreateTexture(nil, "OVERLAY")
        t:SetSize(side * unit, side * unit)
        t:SetPoint("TOPLEFT", area, "TOPLEFT", (i - 1) % per * side * unit, -floor((i - 1) / per) * side * unit)
        cells[i] = t
    end
    local c = COLOUR[key]
    t:SetColorTexture(c[1], c[2], c[3], 1)
end

local function pull()   -- new messages of the kinds the strip carries
    for _, m in ipairs(H.messages) do
        if m.n > lastN then
            lastN = m.n
            local b = E.message(m)
            if b and m.kind == "hover" then   -- state: a newer hover replaces one not yet shown 3 times
                for i = #pending, 1, -1 do if pending[i][2]:byte(3) == 14 then table.remove(pending, i) end end
            end
            if b then
                pending[#pending + 1] = { m.n, b, 0, hover = m.kind == "hover" }
            end
        end
    end
end

-- 0.4.49 (section 8, "Messages"): a message shows in 10 frames (1 s at least). In trader mode it then stays while it and
-- the newer ones fit in the reserve, so a reader that saw no frame for a while still gets a command's messages with its
-- result, and the chunk keeps its place. A hover is state: it goes after 3 frames.
local function drop(whole)
    local bytes = 0
    for i = #pending, 1, -1 do
        local p = pending[i]
        if p.hover and p[3] >= HOVER then
            table.remove(pending, i)
        else
            bytes = bytes + #p[2]
            if p[3] >= SHOWN and not (whole and bytes <= RESERVE) then table.remove(pending, i) end
        end
    end
end

-- 0.4.43 (section 8, "The gossip byte"): 0 with no gossip window (S.gossip, set at GOSSIP_SHOW and GOSSIP_CLOSED);
-- 1 + n with one open, n the options GetOptions() lists now (at most 254). Read at each frame while the window is
-- open, never while it is closed; a read that raises or gives no table counts as no option.
local function gossip(S)
    if not S.gossip then return 0 end
    local ok, options = pcall(function() return C_GossipInfo.GetOptions() end)
    return 1 + (ok and type(options) == "table" and min(#options, 254) or 0)
end

-- 0.4.45 (section 8, "The panels byte"): bit 1 (value 1) while the client's game menu (GameMenuFrame) shows; the other
-- bits are reserved, 0. Read at each frame; a missing frame or a read that raises counts as not shown.
local function panels()
    local ok, menu = pcall(function() return GameMenuFrame and GameMenuFrame:IsShown() end)
    return ok and menu and 1 or 0
end

local function step()
    local S = H.refresh()
    pull()
    local whole = S.mode
    drop(whole)
    local moving = not whole and transfer()   -- 0.4.9: drawn only to send the scan
    if not (whole or moving or S.tail or (drawn and #pending > 0)) then   -- nothing drawn
        if drawn then area:Hide() end
        drawn, H.drawn = false, false
        while #pending > HIDDEN do table.remove(pending, 1) end
        if ticker then ticker:Cancel(); ticker = nil end
        return
    end
    local bits, squares = settings()
    local link = type(HelloLinkDB) == "table" and HelloLinkDB or {}
    local side = min(4, max(1, floor(tonumber(link.size2) or 1)))
    local y = max(0, floor(tonumber(link.y) or 0)) + 8
    local width, height = GetPhysicalScreenSize()
    local per = floor(width / side)
    local scale = 768 / height / UIParent:GetEffectiveScale()   -- UI units a pixel
    local geometry = table.concat({ bits, squares, side, per, y, scale }, ":")
    if where ~= geometry then   -- place the area and its cells again; repaint everything
        unit = scale
        area:ClearAllPoints()
        area:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, -y * unit)
        for i, t in pairs(cells) do
            if i > squares then   -- fewer squares: the cells past the area go
                t:Hide()
                cells[i] = nil
            else
                t:SetSize(side * unit, side * unit)
                t:ClearAllPoints()
                t:SetPoint("TOPLEFT", area, "TOPLEFT", (i - 1) % per * side * unit, -floor((i - 1) / per) * side * unit)
            end
        end
        shown, where = {}, geometry
    end
    if not drawn then area:Show() end
    drawn, H.drawn = true, true
    local size = E.chunkSize(squares, bits, 4)
    scanStep(size, geometry)
    listStep(size, geometry)
    -- messages first, as many as fit; a chunk only in trader mode and with messages within the reserve
    local room, used, msgs = E.room(squares, bits) - 40 - 5 - 2, 0, {}
    for _, p in ipairs(pending) do
        if used + #p[2] > room then break end
        msgs[#msgs + 1], used = p[2], used + #p[2]
        p[3] = p[3] + 1
    end
    local chunk = (whole or moving) and used <= RESERVE and nextChunk(not whole) or nil
    seq = (seq + 1) % 65536
    local flags = (whole and 1 or 128) + (S.house and 2 or 0) + (S.mailbox and 4 or 0) + (S.merchant and 8 or 0)
        + (S.mailMoney and 16 or 0) + (S.channel == "wedged" and 32 or 0) + (S.inflight and 64 or 0)
    local bytes = E.frame({ format = 4, session = session, seq = seq, side = side, lines = ceil(squares / per), perLine = per,
        flags = flags, money = S.money, bagSlots = min(255, S.free), lastSeq = S.seq, lastResult = RESULT[S.result] or 0,
        request = REQUEST[S.inflight] or 0, requestAge = S.inflight and min(255, floor(S.age * 10)) or 0,
        mailSeq = S.mailSeq, scanId = scan.id, cut = scan.id ~= 0 and scan.cut or 0, chunks = #scan.chunks,
        listId = list.id, listChunks = #list.chunks, gossip = gossip(S), panels = panels(), messages = msgs,
        chunk = chunk })
    -- the squares: finder, depth, references, data, black to the area's end
    for i = 1, 8 do paint(i, 1000 + FINDER[i], side, per) end
    paint(9, 1000 + (bits == 9 and 7 or 5), side, per)
    local base = bits == 9 and 0 or 2000
    for i, c in ipairs(E.REFERENCES[bits]) do paint(9 + i, base + c, side, per) end
    local data = E.squares(bytes, bits)
    for i, c in ipairs(data) do paint(START[bits] + i, base + c, side, per) end
    for i = START[bits] + #data + 1, squares do paint(i, -1, side, per) end
end

-- HelloTrade.lua calls this when it posts a message (a result too): the strip starts its frames.
function H.wake()
    if not ticker and area then ticker = C_Timer.NewTicker(DWELL, step) end
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function(_, _, name)
    if name ~= "HelloTrade" or area then return end
    if type(HelloTradeDB) ~= "table" then HelloTradeDB = {} end
    HelloTradeDB.session = (tonumber(HelloTradeDB.session) or 0) % 65535 + 1   -- one more at every UI load
    session = HelloTradeDB.session
    area = CreateFrame("Frame", nil, UIParent)
    area:SetFrameStrata("TOOLTIP")
    area:SetFrameLevel(9000)
    area:SetSize(1, 1)
    area:Hide()
    H.wake()
    -- 0.4.9: a hidden strip looks for a scan to send (`strip scan on`, mode off): a few table reads, 5 times a second
    C_Timer.NewTicker(WATCH, function()
        if not ticker and not (H.state and H.state.mode) and transfer() then H.wake() end
    end)
end)
