-- HelloLink / Outbox.lua
-- Object 30 (docs/specs/449.md section 3, docs/plans/449.md section 2.1): the fight records HelloForever stored this
-- session, sent on the strip. HelloForever keeps them in the plain global table `HelloForeverOutbox` (its
-- Outbox.lua); this file reads it with rawget and never calls HelloForever's code.
--
-- This file is object 30's cursor: which entry goes next, its object bytes, each chunk cut from those bytes at its
-- turn, the send's version, and after each send the entry's `sends`, `nextAt`, its removal and the counts.
-- Strip.lua's S2.nextSend decides which decisions object 30 takes (the share rule) and asks this cursor for a chunk.
-- Object 30 is not in Strip.lua's `objects`: the carousel, its refresh round and its stall never see it.
local _, ns = ...
ns = ns or {} -- a test may load this file alone

local byte, char, sub, ceil, min = string.byte, string.char, string.sub, math.ceil, math.min

local F = { room = 0 }   -- `room`: the row's chunk length now; Strip.lua's layout sets it (S2.laidOut)
ns.Fights = F

F.ID = 30
F.MAX_CHUNKS = 64        -- object 30 only; the other objects keep 12 (docs/specs/449.md, section 3 A)
F.AGAIN = { 30, 300 }    -- seconds from the end of the first send to the second, and of the second to the third
F.SENDS = 3              -- after the third send the entry leaves the outbox

local send        -- the send under way: entry, rev, data, obj (the object bytes), len, count, index, version, why
local waiting     -- the entry due next, found by F.due at this decision
local version     -- object 30's last version: random at the first send of the load, then one up each send
-- The one table handed for a chunk: Strip.lua keeps it as `sending` and sets its `till`. The chunk is the bytes
-- `at` to `at + len - 1` of `str`, read at the frame's build (Strip.lua's build3): no table of the bytes.
local chunk = { id = F.ID, new = true }

local function box()
    local b = rawget(_G, "HelloForeverOutbox")
    return type(b) == "table" and b or nil
end

local function secret(v)
    local f = _G.issecretvalue
    return type(f) == "function" and f(v) and true or false
end

-- Strip.lua's check over a string: the object's two check bytes.
local function sums(s)
    local s1, s2 = 0, 0
    for i = 1, #s do
        s1 = (s1 + byte(s, i)) % 255
        s2 = (s2 + s1) % 255
    end
    return s1, s2
end

-- The object bytes for a stored blob, by its form: `d1:` (base64 of the deflated JSON) as object format 1, the
-- deflated bytes; `j1:` (the JSON text) as format 0. A blob that cannot be decoded is format 255, and one over 64
-- chunks at the row's chunk length `room` format 254. The second value names the count it adds to, if any.
local function objectOf(data, room)
    local form, fmt, content = sub(data, 1, 3), nil, nil
    if form == "d1:" then
        local EU = _G.C_EncodingUtil
        local fn = type(EU) == "table" and EU.DecodeBase64
        if type(fn) == "function" then
            local ok, raw = pcall(fn, sub(data, 4))
            if ok and not secret(raw) and type(raw) == "string" and #raw > 0 then fmt, content = 1, raw end
        end
    elseif form == "j1:" then
        fmt, content = 0, sub(data, 4)
    end
    local why
    if not fmt then
        fmt, content, why = 255, "", "bad"
    elseif 1 + #content + 2 > F.MAX_CHUNKS * room then
        fmt, content, why = 254, "", "tooLarge"
    end
    local s = char(fmt) .. content
    local s1, s2 = sums(s)
    return s .. char(s1, s2), why
end

-- The due entry that goes next: entries never sent first (oldest `storedAt`), then retries (oldest `nextAt`).
local function pick(b, now)
    local first, retry
    for i = 1, #b do
        local e = b[i]
        local at = type(e) == "table" and e.nextAt
        if type(at) == "number" and at <= now and type(e.data) == "string" then
            if (e.sends or 0) == 0 then
                if not first or (e.storedAt or 0) < (first.storedAt or 0) then first = e end
            elseif not retry or at < retry.nextAt then
                retry = e
            end
        end
    end
    return first or retry
end

-- A new version of `entry` from chunk 1, cut at the chunk length now. A cut send starts here again too.
local function begin(entry)
    local obj, why = objectOf(entry.data, F.room)
    version = ((version or math.random(0, 65535)) + 1) % 65536
    send = { entry = entry, rev = entry.rev, data = entry.data, obj = obj, why = why, len = F.room,
        count = ceil(#obj / F.room), index = 0, version = version }
end

-- The send's last chunk has been up: it counts. The entry goes again 30 s, then 5 min after, and leaves after its
-- third send. An entry stored again meanwhile (a higher rev, in place) is a new entry: this send does not touch it.
local function finish()
    local s, e, b = send, send.entry, box()
    send = nil
    if e.rev ~= s.rev or e.data ~= s.data then return end
    local sends = (e.sends or 0) + 1
    e.sends = sends
    local counts = b and rawget(b, "counts")
    if sends == 1 and s.why and type(counts) == "table" then counts[s.why] = (counts[s.why] or 0) + 1 end
    if sends < F.SENDS then
        e.nextAt = _G.time() + F.AGAIN[sends]
        return
    end
    for i = 1, b and #b or 0 do
        if b[i] == e then
            table.remove(b, i)
            return
        end
    end
end

-- At each decision, before the share rule: ends a send whose last chunk has been up, and says whether object 30
-- has work: a send runs, or an entry is due.
function F.due()
    if send and not send.cut and send.index >= send.count then finish() end
    waiting = nil
    if F.room < 3 then return false end   -- not even the three bytes of format 254 fit one chunk
    if send then return true end
    local b = box()
    waiting = b and pick(b, _G.time())
    return waiting ~= nil
end

-- Whether the send under way still goes on: not cut (a new chunk length, the row started afresh) and its entry not
-- stored again (a higher rev). A send that does not go on starts again at object 30's next chunk.
local function goesOn(s)
    return not s.cut and s.entry.rev == s.rev and s.entry.data == s.data
end

-- Object 30's next chunk, or nil. A send is cut, and starts again from chunk 1 as a new version of the same entry,
-- only at a new chunk length, at F.cut (S2.resetSending), or when its entry got a higher rev; `sends` stays.
function F.take()
    if not send then
        if not waiting then return nil end
        begin(waiting)
        waiting = nil
    elseif not goesOn(send) then
        begin(send.entry)
    end
    local s = send
    s.index = s.index + 1
    local at = (s.index - 1) * s.len + 1
    chunk.version, chunk.index, chunk.count, chunk.till = s.version, s.index, s.count, nil
    chunk.str, chunk.at, chunk.len = s.obj, at, min(s.len, #s.obj - at + 1)
    return chunk
end

-- The row started afresh (S2.resetSending): the send under way starts again at its next turn.
function F.cut()
    if send then send.cut = true end
end

-- The row was laid out (S2.laidOut): the chunk length now. A send of another length is cut, also when the length
-- comes back before its next turn (a reader dropped its part in the gap).
function F.laidOut(len)
    if send and send.len ~= len then send.cut = true end
    F.room = len
end

-- The version for the directory while a send runs (its first to its last chunk's frame), else nil: a cut send is
-- not named; the next send's version is, from its first chunk.
function F.version()
    return send and goesOn(send) and send.version or nil
end
