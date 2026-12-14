-- HelloForever / Outbox.lua
-- The outbox (docs/specs/449.md section 3 B, docs/plans/449.md step (a)): each fight record stored this session,
-- for HelloLink to send on the strip as object 30. A plain global table, never saved: `HelloForeverOutbox`.
-- HelloLink reads it with rawget and sets `sends` and `nextAt`; HelloForever never calls HelloLink.
-- The counts are saved per character (`fightStrip`, docs/SCHEMA.md). Fights.lua hands each stored record here.
local addonName, ns = ...

local type, tostring, floor, format, byte, concat = type, tostring, math.floor, string.format, string.byte, table.concat
local time = time

local OUTBOX_MAX = 300   -- entries: more than an evening's fights
local STORED_MAX = 2000  -- fightStrip.stored: the newest are kept

local testOn = false     -- `/hello fights test on`: print each stored record's key, rev and SHA-256

local function say(msg) _G.print(ns.PREFIX .. ": " .. msg) end

-- The current character's saved counts. HelloLink adds to `tooLarge` and `bad`.
local function strip()
    local c = ns.Char()
    local s = c.fightStrip
    if type(s) ~= "table" then
        s = {}
        c.fightStrip = s
    end
    s.left = s.left or 0
    s.table = s.table or 0
    s.tooLarge = s.tooLarge or 0
    s.bad = s.bad or 0
    if type(s.stored) ~= "table" then s.stored = {} end
    return s
end

local function box()
    local b = _G.HelloForeverOutbox
    if type(b) ~= "table" then
        b = {}
        _G.HelloForeverOutbox = b
    end
    b.counts = strip()
    return b
end

-- Over OUTBOX_MAX: the oldest entry sent at least once leaves; with none sent, the oldest leaves, counted.
local function evict(b)
    local sent, any
    for i = 1, #b do
        local e = b[i]
        if not any or e.storedAt < b[any].storedAt then any = i end
        if (e.sends or 0) >= 1 and (not sent or e.storedAt < b[sent].storedAt) then sent = i end
    end
    if not sent then b.counts.left = b.counts.left + 1 end
    table.remove(b, sent or any)
end

----------------------------------------------------------------------
-- SHA-256 (FIPS 180-2), pure Lua 5.1 with the client's `bit` library. LuaJIT's `bit` gives signed results,
-- other builds unsigned ones: every value is taken mod 2^32 before it is used.
----------------------------------------------------------------------
local M32 = 4294967296
local K = {
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
}

-- The hex digest of string `s`; nil when the client has no `bit` library.
function ns.Sha256(s)
    local bit = _G.bit
    if type(bit) ~= "table" then return nil end
    local band, bor, bxor, bnot, rshift, lshift = bit.band, bit.bor, bit.bxor, bit.bnot, bit.rshift, bit.lshift
    local function ror(x, n) return bor(rshift(x, n), lshift(x, 32 - n)) % M32 end
    local bits = #s * 8
    s = s .. "\128" .. string.rep("\0", (55 - #s) % 64)
        .. string.char(0, 0, 0, floor(bits / 2 ^ 32) % 256, floor(bits / 2 ^ 24) % 256,
            floor(bits / 2 ^ 16) % 256, floor(bits / 256) % 256, bits % 256)
    local H = { 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19 }
    local w = {}
    for p = 1, #s, 64 do
        for i = 1, 16 do
            local a, b, c, d = byte(s, p + i * 4 - 4, p + i * 4 - 1)
            w[i] = ((a * 256 + b) * 256 + c) * 256 + d
        end
        for i = 17, 64 do
            local x, y = w[i - 15], w[i - 2]
            local s0 = bxor(bxor(ror(x, 7), ror(x, 18)), rshift(x, 3))
            local s1 = bxor(bxor(ror(y, 17), ror(y, 19)), rshift(y, 10))
            w[i] = (w[i - 16] + s0 % M32 + w[i - 7] + s1 % M32) % M32
        end
        local a, b, c, d, e, f, g, h = H[1], H[2], H[3], H[4], H[5], H[6], H[7], H[8]
        for i = 1, 64 do
            local S1 = bxor(bxor(ror(e, 6), ror(e, 11)), ror(e, 25)) % M32
            local ch = bxor(band(e, f), band(bnot(e), g)) % M32
            local t1 = h + S1 + ch + K[i] + w[i]
            local S0 = bxor(bxor(ror(a, 2), ror(a, 13)), ror(a, 22)) % M32
            local maj = bxor(bxor(band(a, b), band(a, c)), band(b, c)) % M32
            h, g, f, e, d, c, b, a = g, f, e, (d + t1) % M32, c, b, a, (t1 + S0 + maj) % M32
        end
        H[1], H[2], H[3], H[4] = (H[1] + a) % M32, (H[2] + b) % M32, (H[3] + c) % M32, (H[4] + d) % M32
        H[5], H[6], H[7], H[8] = (H[5] + e) % M32, (H[6] + f) % M32, (H[7] + g) % M32, (H[8] + h) % M32
    end
    local out = {}
    for i = 1, 8 do out[i] = format("%04x%04x", floor(H[i] / 65536), H[i] % 65536) end
    return concat(out)
end

-- The test switch's line for one stored record.
local function testLine(key, rev, json)
    local digest = type(json) == "string" and ns.Sha256(json)
    say(("fight %s rev %s sha256 %s"):format(tostring(key), tostring(rev or 1),
        digest or "none (no JSON text: not put)"))
end

-- Hand one stored record to the outbox: its key, rev (nil for a gap record), the stored blob, how it was
-- stored ("deflate", "json" or "table") and its JSON text. Only a higher rev replaces the entry of its key.
function ns.OutboxPut(key, rev, blob, how, json)
    local b = box()
    local counts = b.counts
    if how == "table" or type(blob) ~= "string" then
        counts.table = counts.table + 1   -- no JSON encoder in the client: it stays in SavedVariables only
        if testOn then testLine(key, rev) end
        return
    end
    local now = time()
    local entry
    for i = 1, #b do
        if b[i].key == key then entry = b[i] break end
    end
    if entry then
        if (rev or 1) <= (entry.rev or 1) then return end
        -- In place: HelloLink sees a higher rev on the entry it sends, and cuts that send.
        entry.rev, entry.data, entry.storedAt, entry.sends, entry.nextAt = rev, blob, now, 0, now
    else
        b[#b + 1] = { key = key, rev = rev, data = blob, storedAt = now, sends = 0, nextAt = now }
        if #b > OUTBOX_MAX then evict(b) end
    end
    local stored = counts.stored
    stored[#stored + 1] = { key = key, rev = rev, storedAt = now }
    ns.TrimHead(stored, STORED_MAX)
    if testOn then testLine(key, rev, json) end
end

function ns.OutboxLine()
    local b, s = box(), strip()
    return ("outbox: %d waiting; left unsent %d, Lua table %d, too large %d, bad %d; stored this session %d; test %s")
        :format(#b, s.left, s.table, s.tooLarge, s.bad, #s.stored, testOn and "on" or "off")
end

-- `/hello fights test on|off`; anything else prints the counts.
function ns.OutboxTest(arg)
    if arg == "on" or arg == "off" then
        testOn = arg == "on"
        say("fight test switch " .. arg .. (testOn and ": each stored record's key, rev and SHA-256 in chat." or "."))
        return
    end
    say(ns.OutboxLine())
    _G.print("  /hello fights test on|off|big")
end

-- A new list of the session's records at each login; the table exists from then on (HelloLink's layout).
ns.On("PLAYER_LOGIN", function()
    strip().stored = {}
    box()
end)
