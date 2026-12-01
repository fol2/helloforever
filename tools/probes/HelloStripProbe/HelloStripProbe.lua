-- HelloStripProbe: a temporary test area for the trade strip's measurements (docs/plans/414-S.md).
-- It draws frames of a known layout and measures their paint. Never shipped; removed after the measurements.
--
-- A frame, square by square: the finder (the strip's eight digits); the references (the 8 colours at 3 bits,
-- the 64 at 6 bits, the 8-level ramp of red, green and blue at 9 bits); a header (the frame id in two bytes and
-- the strip's check over them, as 3-bit squares), twice; the payload (a Park-Miller stream chosen by the frame
-- id, and the check over it) at the run's bits; black to the end. The payloads are made at `on`; the paint timer
-- covers the packing, the colour lookup and the texture writes only.
local _, ns = ...
local floor, min = math.floor, math.min

local FINDER = { 4, 2, 1, 7, 0, 6, 3, 5 }
local HEADER = 11          -- squares: 4 bytes at 3 bits (32 bits; the last square filled with 0)
local POOL = 16            -- payloads made at `on`; frame id `f` takes payload `f % POOL`
local DWELL = 0.1          -- s a frame stays, as the strip's
local MODULUS = 2147483647 -- Park-Miller: x * 16807 stays under 2^53, so Lua 5.1 and Rust agree
local SENT_MAX, PAINTS_MAX = 20000, 3000

ns.FINDER, ns.HEADER, ns.POOL, ns.DWELL = FINDER, HEADER, POOL, DWELL

-- The strip's check (docs/STRIP.md, section 3): two sums modulo 255.
local function check(bytes, first, last)
    local s1, s2 = 0, 0
    for i = first, last do
        s1 = (s1 + bytes[i]) % 255
        s2 = (s2 + s1) % 255
    end
    return s1, s2
end
ns.check = check

-- Bytes to squares ("Bytes from squares", docs/STRIP.md section 2): as HelloLink's squaresInto.
local function squaresInto(out, bytes, n, bits)
    local count, acc, have, whole = 0, 0, 0, 0
    if bits == 6 then
        whole = n - n % 3
        for i = 1, whole, 3 do
            local a, b, c = bytes[i], bytes[i + 1], bytes[i + 2]
            local bLow, cLow = b % 16, c % 64
            out[count + 1] = (a - a % 4) / 4
            out[count + 2] = a % 4 * 16 + (b - bLow) / 16
            out[count + 3] = bLow * 4 + (c - cLow) / 64
            out[count + 4] = cLow
            count = count + 4
        end
    end
    for i = whole + 1, n do
        acc, have = acc * 256 + bytes[i], have + 8
        while have >= bits do
            local unit = 2 ^ (have - bits)
            local s = floor(acc / unit)
            count = count + 1
            out[count] = s
            acc, have = acc - s * unit, have - bits
        end
    end
    if have > 0 then
        count = count + 1
        out[count] = acc * 2 ^ (bits - have)
    end
    return count
end
ns.squaresInto = squaresInto

-- The colour of square value `s` at `bits`: one table each, made once, so the paint compares tables.
local COLOURS = {}
for _, bits in ipairs({ 3, 6, 9 }) do
    local t = {}
    for s = 0, 2 ^ bits - 1 do
        if bits == 3 then t[s] = { floor(s / 4), floor(s / 2) % 2, s % 2 }
        elseif bits == 6 then t[s] = { floor(s / 16) / 3, floor(s / 4) % 4 / 3, s % 4 / 3 }
        else t[s] = { floor(s / 64) / 7, floor(s / 8) % 8 / 7, s % 8 / 7 } end
    end
    COLOURS[bits] = t
end
local BLACK = COLOURS[3][0]
ns.COLOURS = COLOURS

local REFERENCES = {}
for _, bits in ipairs({ 3, 6 }) do
    local t = {}
    for s = 0, 2 ^ bits - 1 do t[#t + 1] = COLOURS[bits][s] end
    REFERENCES[bits] = t
end
REFERENCES[9] = {}
for channel = 1, 3 do
    for level = 0, 7 do
        local c = { 0, 0, 0 }
        c[channel] = level / 7
        REFERENCES[9][#REFERENCES[9] + 1] = c
    end
end
ns.REFERENCES = REFERENCES

-- The payload's length in bytes for `squares` at `bits` (its 2 check bytes not counted), nil if none fits.
local function payloadLength(squares, bits)
    local usable = squares - #FINDER - #REFERENCES[bits] - 2 * HEADER
    local n = floor(usable * bits / 8) - 2
    return n >= 1 and n or nil
end
ns.payloadLength = payloadLength

-- Payload `k` (0 to POOL - 1): `n` bytes of the stream seeded by k, then their check.
local function payload(k, n)
    local bytes, x = {}, (k + 1) * 7919 % MODULUS
    for i = 1, n do
        x = x * 16807 % MODULUS
        bytes[i] = x % 256
    end
    bytes[n + 1], bytes[n + 2] = check(bytes, 1, n)
    return bytes
end
ns.payload = payload

local headerBytes, symbols = {}, {}

-- Frame `id` (0 to 65535) into `out` (a colour table a square); returns nothing. The pool is payload(k, n) by k.
local function frame(out, id, squares, bits, pool)
    local i = 0
    for j = 1, #FINDER do i = i + 1; out[i] = COLOURS[3][FINDER[j]] end
    local refs = REFERENCES[bits]
    for j = 1, #refs do i = i + 1; out[i] = refs[j] end
    headerBytes[1], headerBytes[2] = floor(id / 256), id % 256
    headerBytes[3], headerBytes[4] = check(headerBytes, 1, 2)
    local count = squaresInto(symbols, headerBytes, 4, 3)
    for _ = 1, 2 do
        for j = 1, count do i = i + 1; out[i] = COLOURS[3][symbols[j]] end
    end
    local bytes = pool[id % POOL]
    local colours = COLOURS[bits]
    count = squaresInto(symbols, bytes, #bytes, bits)
    for j = 1, count do i = i + 1; out[i] = colours[symbols[j]] end
    for j = i + 1, squares do out[j] = BLACK end
end
ns.frame = frame

----------------------------------------------------------------------
-- The area in the game, and the measurements.
----------------------------------------------------------------------
local area, run = nil, nil  -- the frame the textures hang on; the current run

local function say(msg) print("|cff66ccffHelloStripProbe|r: " .. msg) end

local function db()
    _G.HelloStripProbeDB = type(_G.HelloStripProbeDB) == "table" and _G.HelloStripProbeDB or {}
    local d = _G.HelloStripProbeDB
    d.runs, d.sent = d.runs or {}, d.sent or {}
    return d
end

local function summary(r)
    local paints = {}
    for j = 1, #r.paints do paints[j] = r.paints[j] end
    table.sort(paints)
    local frames = r.frames
    return {
        name = r.name, bits = r.bits, squares = r.squares, size = r.size, x = r.x, y = r.y,
        from = r.from, to = time(), frames = frames,
        paintMs = frames > 0 and r.paintSum / frames or 0,
        paintP95Ms = paints[math.max(1, floor(#paints * 0.95))] or 0,
        paintMaxMs = r.paintMax,
        usPerSquare = (frames > 0 and r.squares > 0) and 1000 * r.paintSum / frames / r.squares or 0,
        writes = frames > 0 and r.writes / frames or 0,
        fpsMean = r.fpsN > 0 and r.fpsSum / r.fpsN or 0, fpsMin = r.fpsMin or 0,
    }
end

local function report(s)
    say(("%s: %d frames, paint %.2f ms (p95 %.2f, max %.2f), %.2f us a square, %.0f writes a frame, fps %.1f (min %.1f)%s")
        :format(s.name, s.frames, s.paintMs, s.paintP95Ms, s.paintMaxMs, s.usPerSquare, s.writes, s.fpsMean,
            s.fpsMin, s.fpsMean < 30 and s.squares > 0 and ", UNDER 30 fps" or ""))
end

local function stop()
    if not run then return end
    local s = summary(run)
    local d = db()
    d.runs[#d.runs + 1] = s
    report(s)
    run = nil
    if area then
        area:Hide()
        area:SetScript("OnUpdate", nil)
    end
end

local function onUpdate(_, elapsed)
    local r = run
    if not r then return end
    r.wait, r.second = r.wait + elapsed, r.second + elapsed
    if r.second >= 1 then
        r.second = r.second - 1
        local fps = _G.GetFramerate and _G.GetFramerate()
        if type(fps) == "number" then
            r.fpsSum, r.fpsN = r.fpsSum + fps, r.fpsN + 1
            r.fpsMin = r.fpsMin and min(r.fpsMin, fps) or fps
        end
        r.tens = r.tens + 1
        if r.tens >= 10 then r.tens = 0; report(summary(r)) end
    end
    if r.wait < DWELL then return end
    r.wait = 0
    r.id = (r.id + 1) % 65536
    local t0 = debugprofilestop()
    local writes = 0
    if r.squares > 0 then
        frame(r.out, r.id, r.squares, r.bits, r.pool)
        local tex, shown, out = r.tex, r.shown, r.out
        for j = 1, r.squares do
            local c = out[j]
            if shown[j] ~= c then
                shown[j] = c
                tex[j]:SetColorTexture(c[1], c[2], c[3], 1)
                writes = writes + 1
            end
        end
    end
    local dt = debugprofilestop() - t0
    r.frames, r.paintSum, r.writes = r.frames + 1, r.paintSum + dt, r.writes + writes
    if dt > r.paintMax then r.paintMax = dt end
    if #r.paints < PAINTS_MAX then r.paints[#r.paints + 1] = dt end
    if r.squares > 0 then
        local sent = db().sent
        if #sent < SENT_MAX then sent[#sent + 1] = { r.id, time() } end
    end
end

local function start(name, x, y, size, squares, bits)
    stop()
    local width, height = _G.GetPhysicalScreenSize()
    local unit = 768 / height / UIParent:GetEffectiveScale()
    if not area then
        area = CreateFrame("Frame", nil, UIParent)
        area:SetFrameStrata("TOOLTIP")
        area:SetFrameLevel(9000)
        area.tex = {}
    end
    area:ClearAllPoints()
    area:SetPoint("TOPLEFT", UIParent, "TOPLEFT", x * unit, -y * unit)
    area:SetSize(1, 1)
    local perLine = floor((width - x) / size)
    local side = size * unit
    for j, t in pairs(area.tex) do if j > squares then t:Hide() end end
    for j = 1, squares do
        local t = area.tex[j]
        if not t then
            t = area:CreateTexture(nil, "OVERLAY")
            area.tex[j] = t
        end
        t:SetSize(side, side)
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", area, "TOPLEFT", (j - 1) % perLine * side, -floor((j - 1) / perLine) * side)
        t:Show()
    end
    local pool = {}
    if squares > 0 then
        local n = payloadLength(squares, bits)
        for k = 0, POOL - 1 do pool[k] = payload(k, n) end
    end
    run = {
        name = name, x = x, y = y, size = size, squares = squares, bits = bits, from = time(),
        id = 0, wait = 0, second = 0, tens = 0, frames = 0, paintSum = 0, paintMax = 0, writes = 0,
        fpsSum = 0, fpsN = 0, paints = {}, out = {}, shown = {}, tex = area.tex, pool = pool,
    }
    area:SetScript("OnUpdate", onUpdate)
    area:Show()
    say(("%s: %d squares of %d px at (%d, %d), %d bits, %d a line."):format(name, squares, size, x, y, bits,
        perLine))
end

----------------------------------------------------------------------
-- The in-client payload (measurement 4): HelloForever's scan with the client's vendor price and commodity flag.
----------------------------------------------------------------------
local function varint(out, n)
    while n >= 128 do
        out[#out + 1] = n % 128 + 128
        n = floor(n / 128)
    end
    out[#out + 1] = n
end
ns.varint = varint

local function vendorPrice(id)
    local get = _G.C_Item and _G.C_Item.GetItemInfo or _G.GetItemInfo
    if type(get) ~= "function" then return 0 end
    local ok, price = pcall(function() return select(11, get(id)) end)
    return ok and type(price) == "number" and price >= 0 and floor(price) or 0
end

-- 1 a commodity, 0 not, 2 not known (not cached).
local function commodity(id)
    local ah = _G.C_AuctionHouse
    if not (ah and ah.GetItemKeyInfo and ah.MakeItemKey) then return 2 end
    local ok, info = pcall(function() return ah.GetItemKeyInfo(ah.MakeItemKey(id)) end)
    if not ok or type(info) ~= "table" or info.isCommodity == nil then return 2 end
    return info.isCommodity and 1 or 0
end

-- Bytes of the whole payload: items by id; each the depth's fields as varints, then the vendor price and the flag.
local function scanPayload(items)
    local ids = {}
    for id in pairs(items) do if type(id) == "number" then ids[#ids + 1] = id end end
    table.sort(ids)
    local out, last, unknown = {}, 0, 0
    for _, id in ipairs(ids) do
        local units, low, atLow, rest = tostring(items[id]):match("^(%d+),(%d+),(%d+)(.*)$")
        if units then
            local levels = {}
            for p, u in rest:gmatch(";(%d+):(%d+)") do levels[#levels + 1] = { tonumber(p), tonumber(u) } end
            varint(out, id - last); last = id
            varint(out, tonumber(units)); varint(out, tonumber(low)); varint(out, tonumber(atLow))
            varint(out, #levels)
            local prev = tonumber(low)
            for _, l in ipairs(levels) do
                varint(out, l[1] - prev); prev = l[1]
                varint(out, l[2])
            end
            varint(out, vendorPrice(id))
            local flag = commodity(id)
            if flag == 2 then unknown = unknown + 1 end
            out[#out + 1] = flag
        end
    end
    return out, #ids, unknown
end
ns.scanPayload = scanPayload

local function measurePayload()
    local scan = type(_G.HelloForeverDB) == "table" and _G.HelloForeverDB.auction
    if type(scan) ~= "table" or type(scan.items) ~= "table" then
        return say("no scan: HelloForeverDB.auction is not loaded.")
    end
    local bytes, items, unknown = scanPayload(scan.items)
    local parts = {}
    for j = 1, #bytes, 4096 do parts[#parts + 1] = string.char(unpack(bytes, j, min(#bytes, j + 4095))) end
    local raw = table.concat(parts)
    local result = { at = time(), items = items, unknownFlag = unknown, raw = #raw }
    local stub = _G.LibStub
    local deflate = type(stub) == "table" and stub("LibDeflate", true)
    if deflate then
        local t0 = debugprofilestop()
        local packed = deflate:CompressDeflate(raw, { level = 5 })
        result.compressMs = debugprofilestop() - t0
        result.compressed = packed and #packed or nil
    end
    db().payload = result
    say(("payload: %d items, %d bytes raw, %s; %d flags not known."):format(items, #raw,
        result.compressed and ("%d bytes deflated in %.0f ms"):format(result.compressed, result.compressMs)
            or "no LibDeflate: compression not measured", unknown))
end

----------------------------------------------------------------------
-- /hsp on <x> <y> <size> <squares> <bits> | base | off | payload
----------------------------------------------------------------------
local function whole(s, low, high)
    local n = tonumber(s)
    return n and n == floor(n) and n >= low and n <= high and n or nil
end

ns.command = function(text)
    local words = {}
    for w in tostring(text or ""):gmatch("%S+") do words[#words + 1] = w end
    local verb = words[1]
    if verb == "on" then
        local x, y, size = whole(words[2], 0, 8000), whole(words[3], 0, 8000), whole(words[4], 1, 8)
        local squares, bits = whole(words[5], 1, 8000), whole(words[6], 3, 9)
        if not (x and y and size and squares and (bits == 3 or bits == 6 or bits == 9)) then
            return say("usage: /hsp on <x> <y> <size 1-8> <squares 1-8000> <bits 3|6|9>")
        end
        if not payloadLength(squares, bits) then
            return say(("%d squares at %d bits leave no room for a payload."):format(squares, bits))
        end
        start(("%d bits, %d squares, %d px"):format(bits, squares, size), x, y, size, squares, bits)
    elseif verb == "base" then
        start("base (no area)", 0, 0, 1, 0, 3)
    elseif verb == "off" then
        if not run then return say("nothing is running.") end
        stop()
    elseif verb == "payload" then
        measurePayload()
    else
        say("/hsp on <x> <y> <size> <squares> <bits> | base | off | payload")
    end
end

_G.SLASH_HELLOSTRIPPROBE1 = "/hsp"
SlashCmdList.HELLOSTRIPPROBE = ns.command
