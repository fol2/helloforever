-- /hlink probe where on [object id] | off (docs/SECRETS.md section 4.4): where things are, as the
-- client itself draws it. Two questions for the game:
-- 1. A map frame that the client fills (UnitPositionFrame): a pin for the player (white), the target
--    (yellow) and each nameplate (red), each with its facing. Does the client draw a hostile unit's pin?
--    The frame is ZOOM times a clipped window at the top right and kept with the player's map point at
--    the window's centre, so a pin's offset from the centre is its place around the player.
-- 2. The nearest creature with the target's id (taken from its GUID while that is plain) and the nearest
--    object with the id given at `on`: ClosestUnitPosition and ClosestGameObjectPosition hand x, y and
--    distance straight to font strings in the window. Do they answer an add-on, in a fight?
-- Every 0.2 s. The addon never compares, indexes or does arithmetic on a value that may be secret. Each
-- call is counted on its own by combat state in HelloLinkDB.whereProbe (/reload writes it); a screenshot
-- of the window beside the game shows whether the pins and numbers are right (plan/01 section 30).
local _, ns = ...
ns = ns or {}
local K = ns.ProbeKit

local WIN, ZOOM, PIN, TOP, RIGHT, EVERY, PLATES = 240, 16, 6, 160, 20, 0.2, 20
local WHITE = "Interface\\Buttons\\WHITE8X8"
local COLOURS = { player = { 1, 1, 1 }, target = { 1, 1, 0 }, nameplate = { 1, 0, 0 } }

local clip, map, mapError, rows, results, wait, unit, objectID, creatureID, mapID

local function tally(name, st)
    local key = name .. ", " .. st
    local r = results[key] or { ok = 0, failed = 0, reads = {}, drawn = 0, empty = 0, drawFailed = 0 }
    results[key] = r
    return r
end
local function failed(r, e)
    r.failed = r.failed + 1
    r.error = r.error or K.errtext(e)
end
local function read(r, v) r.reads[K.kind(v)] = (r.reads[K.kind(v)] or 0) + 1 end

local function present(u)
    local ok, e = pcall(function() return K.need("UnitExists")(u) end)
    return ok and not K.secret(e) and rawequal(e, true)
end

-- The player's map, and the map frame placed so that the player's point is the window's centre. A secret
-- or missing position leaves the frame where it was.
local function centre(st)
    local r = tally("map position", st)
    local ok, e = pcall(function()
        local id = K.need("C_Map.GetBestMapForUnit")("player")
        if K.secret(id) or type(id) ~= "number" then return read(r, id) end
        if id ~= mapID then
            map:SetUiMapID(id)
            mapID = id
        end
        local p = K.need("C_Map.GetPlayerMapPosition")(id, "player")
        if K.secret(p) or type(p) ~= "table" then return read(r, p) end
        local x, y = p:GetXY()
        if K.secret(x) or type(x) ~= "number" then return read(r, x) end
        if K.secret(y) or type(y) ~= "number" then return read(r, y) end
        read(r, x)
        local half, size = WIN * unit / 2, WIN * ZOOM * unit
        map:ClearAllPoints()
        map:SetPoint("TOPLEFT", clip, "TOPLEFT", half - x * size, -(half - y * size))
        r.ok = r.ok + 1
    end)
    if not ok then failed(r, e) end
end

-- The pins, cleared and added again each update; each unit kind counted on its own.
local function pins(st)
    local okC, eC = pcall(map.ClearUnits, map)
    if not okC then return failed(tally("finalize", st), eC) end
    local function pin(u, group)
        if not present(u) then return end
        local r, c = tally("pin " .. group, st), COLOURS[group]
        local ok, e = pcall(map.AddUnit, map, u, WHITE, PIN * unit, PIN * unit, c[1], c[2], c[3], 1, 1, true)
        if ok then r.ok = r.ok + 1 else failed(r, e) end
    end
    pin("player", "player")
    pin("target", "target")
    for i = 1, PLATES do pin("nameplate" .. i, "nameplate") end
    local r = tally("finalize", st)
    local ok, e = pcall(map.FinalizeUnits, map)
    if ok then r.ok = r.ok + 1 else failed(r, e) end
end

-- The target's creature id while its GUID is plain (type-0-server-instance-zone-npc-spawn); else the last.
local function targetID()
    local ok, g = pcall(function() return K.need("UnitGUID")("target") end)
    if not ok or K.secret(g) or type(g) ~= "string" then return end
    local id = g:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
    if id then creatureID = tonumber(id) end
end

local function clear(row)
    for i = 1, 3 do pcall(row[i].SetText, row[i], "-") end
end

-- One nearest call: its x, y and distance straight to the row's three texts.
local function nearest(name, call, id, row, st)
    row.label:SetText(id and (name .. " " .. id) or (name .. ": no id"))
    if not id then return clear(row) end
    local r = tally(name, st)
    local ok, x, y, d = pcall(function() return K.need(call)(id) end)
    if not ok then
        failed(r, x)
        return clear(row)
    end
    r.ok = r.ok + 1
    read(r, x)
    if not K.secret(x) and x == nil then   -- MayReturnNothing; a secret is tested first, never compared
        r.empty = r.empty + 1
        return clear(row)
    end
    local okD, e = pcall(function()
        row[1]:SetText(x)
        row[2]:SetText(y)
        row[3]:SetText(d)
    end)
    if okD then
        r.drawn = r.drawn + 1
    else
        r.drawFailed = r.drawFailed + 1
        r.drawError = r.drawError or K.errtext(e)
        clear(row)
    end
end

local function update()
    local st = K.state()
    if map then
        centre(st)
        pins(st)
    end
    targetID()
    nearest("nearest creature", "ClosestUnitPosition", creatureID, rows[1], st)
    nearest("nearest object", "ClosestGameObjectPosition", objectID, rows[2], st)
end

local function text(x, y)
    local s = clip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    s:SetPoint("TOPLEFT", clip, "TOPLEFT", x * unit, -y * unit)
    return s
end

local function build()
    clip = _G.CreateFrame("Frame", nil, _G.UIParent)
    clip:SetFrameStrata("TOOLTIP")
    clip:SetSize(WIN * unit, WIN * unit)
    clip:SetPoint("TOPRIGHT", _G.UIParent, "TOPRIGHT", -RIGHT * unit, -TOP * unit)
    clip:SetClipsChildren(true)
    local back = clip:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(0, 0, 0, 0.6)
    local ok, m = pcall(_G.CreateFrame, "UnitPositionFrame", nil, clip)
    if ok then
        map = m
        map:SetSize(WIN * ZOOM * unit, WIN * ZOOM * unit)
        map:SetPoint("TOPLEFT", clip, "TOPLEFT", 0, 0)
    else
        mapError = K.errtext(m)
    end
    rows = {}
    for i = 1, 2 do
        local y = (i - 1) * 24
        rows[i] = { label = text(4, y), text(4, y + 12), text(84, y + 12), text(164, y + 12) }
    end
end

function ns.ProbeWhere(arg)
    if arg == "off" then
        if clip then
            clip:Hide()
            clip:SetScript("OnUpdate", nil)
        end
        return "probe where: off; the counts stay in HelloLinkDB.whereProbe, /reload writes them."
    end
    local word, id = (arg or ""):match("^(%S*)%s*(%d*)$")
    if word ~= "on" then return "use /hlink probe where on [object id] | off" end
    local physical = K.lookup("GetPhysicalScreenSize")
    if type(physical) ~= "function" then return "probe where: this client has no GetPhysicalScreenSize." end
    if not clip then
        local _, height = physical()
        unit = 768 / height / _G.UIParent:GetEffectiveScale()
        build()
    end
    objectID = tonumber(id)
    if type(_G.HelloLinkDB) ~= "table" then _G.HelloLinkDB = {} end
    local okAt, at = pcall(K.lookup("time"))
    results = {}
    _G.HelloLinkDB.whereProbe = { at = okAt and not K.secret(at) and at or nil, object = objectID, results = results }
    wait = EVERY   -- the first frame updates at once
    clip:SetScript("OnUpdate", function(_, elapsed)
        wait = wait + elapsed
        if wait < EVERY then return end
        wait = 0
        update()
    end)
    clip:Show()
    local reply = "probe where: on. Top right: the client's map pins around you (white you, yellow the target, red "
        .. "the nameplates; 16 x zoom), then the nearest creature with the target's id and the nearest object"
        .. (objectID and (" " .. objectID) or " (no id: /hlink probe where on <object id>)")
        .. ": x, y, distance. /hlink probe where off ends it."
    if mapError then reply = reply .. " No UnitPositionFrame: " .. mapError end
    return reply
end
