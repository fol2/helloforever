-- The aura area's fight cells (docs/specs/802.md): bars of HelloLink's own for the rows of ns.AURA_CELLS that have a
-- `value`. The client keeps an enemy's cast and health secret; it still draws them. Each value goes from the client's
-- call straight to the bar: nothing here compares, indexes or does arithmetic on one. AuraArea.lua makes the area,
-- calls `make` for each row and `start` once, out of combat, and places the bars. After that only values and colours
-- change, on the client's events: no frame script, no timer.
local _, ns = ...
ns = ns or {}
local K = ns.ProbeKit

local F = {}
ns.FightCells = F
local WHITE = "Interface\\Buttons\\WHITE8X8"

-- A cell's looks: the level behind the bar and the bar's own. A reader calls a mean level of at most 0.1 "not there" and
-- one between 0.1 and 0.25 "not known" (docs/specs/719.md, section 7): `unknown` is that on purpose.
local LOOKS = { none = { 0, 0 }, unknown = { 0.18, 0.18 }, there = { 0.5, 1 } }

-- `cast state` (docs/specs/802.md, section 4); nil: not known.
local NO_CAST, CASTING, CHANNELLING, FINISHED, INTERRUPTED, ENDED, FAILED = 0, 1, 2, 3, 4, 5, 6
-- What each end event says, the place of castBarID in its payload, and the one kind of cast it can end (nil: any).
local ENDS = {
    UNIT_SPELLCAST_SUCCEEDED = { code = FINISHED, at = 4, of = CASTING },   -- a channel's comes at its start
    UNIT_SPELLCAST_FAILED = { code = FAILED, at = 4, of = CASTING },
    UNIT_SPELLCAST_INTERRUPTED = { code = INTERRUPTED, at = 5 },
    UNIT_SPELLCAST_STOP = { code = ENDED, at = 4, of = CASTING },
    UNIT_SPELLCAST_CHANNEL_STOP = { code = ENDED, at = 5, of = CHANNELLING },
}
-- Where a running cast is read: its time, its details, and the places of the spell id and castBarID in them.
local CASTS = {
    { "UnitCastingDuration", "UnitCastingInfo", 9, 10, CASTING },
    { "UnitChannelDuration", "UnitChannelInfo", 8, 11, CHANNELLING },
}

-- The curve of `health fine`: up over 10 per cent of health, down over the next 10, and so on.
local curve
local function zigzag()
    if curve then return curve end
    local c = K.need("C_CurveUtil.CreateCurve")()
    c:SetType(_G.Enum.LuaCurveType.Linear)
    for k = 0, 10 do c:AddPoint(k / 10, k % 2) end
    curve = c
    return c
end

-- Each value: the events that change it, and its draw, which gives the look.
local function health(read)
    return { group = "health", draw = function(bar, unit)
        bar:SetValue(read(unit))
        return "there"
    end }
end
local function ofCast(set)
    return { group = "cast", draw = function(bar, _, cast)
        if not cast.time then return cast.state and "none" or "unknown" end
        set(bar, cast.time)
        return "there"
    end }
end
local VALUES = {
    ["cast"] = ofCast(function(bar, time) bar:SetTimerDuration(time) end),
    ["cast length"] = ofCast(function(bar, time) bar:SetValue(time:GetTotalDuration()) end),
    ["cast state"] = { group = "cast", draw = function(bar, _, cast)
        if not cast.state then return "unknown" end
        bar:SetValue(cast.state)
        return "there"
    end },
    ["health missing"] = health(function(unit) return K.need("UnitHealthMissing")(unit) end),
    ["health max"] = health(function(unit) return K.need("UnitHealthMax")(unit) end),
    ["health fine"] = health(function(unit) return K.need("UnitHealthPercent")(unit, true, zigzag()) end),
}
local EVENTS = {
    cast = { "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_DELAYED", "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_CHANNEL_UPDATE" },
    health = { "UNIT_HEALTH", "UNIT_MAXHEALTH" },
}
for event in pairs(ENDS) do EVENTS.cast[#EVENTS.cast + 1] = event end

local seen = {}   -- counts for the live check only (HelloLinkDB.auraArea.fightSeen): no name, no id
local function note(what) seen[what] = (seen[what] or 0) + 1 end

local function show(cell, look)
    if cell.look == look then return end
    cell.look = look
    local back, bar = LOOKS[look][1], LOOKS[look][2]
    cell.back:SetColorTexture(back, back, back, 1)
    cell.button:SetStatusBarColor(bar, bar, bar, 1)
end

-- The row's bar on the area's frame, its whole range set once.
function F.make(area, row, cell)
    local value = VALUES[row.value]
    if not value then error("no such value: " .. row.value, 0) end
    local bar = _G.CreateFrame("StatusBar", nil, area)
    bar:SetStatusBarTexture(WHITE)
    bar:SetMinMaxValues(0, row.full or row.max or 1)
    cell.back = bar:CreateTexture(nil, "BACKGROUND")
    cell.back:SetAllPoints()
    cell.button = bar
    show(cell, "unknown")
end

-- The cast that the unit has now. `started`: an event said that one began, so nothing from the client is "not known",
-- never "no cast".
local function readCast(unit, started)
    for _, c in ipairs(CASTS) do
        local ok, time = pcall(function() return (K.need(c[1])(unit)) end)
        if not ok then
            note(c[1] .. ": " .. K.errtext(time))
            return {}
        end
        if not rawequal(time, nil) then
            local _, spell, id = pcall(function()
                local info = K.need(c[2])
                return (select(c[3], info(unit))), (select(c[4], info(unit)))
            end)
            note(K.kind(spell) == "number" and "spell plain" or "spell " .. K.kind(spell))
            return { time = time, state = c[5], kind = c[5], id = K.kind(id) == "number" and id or nil }
        end
    end
    return { state = not started and NO_CAST or nil }
end

-- One end event for the unit's cast: whether it changed anything. A result counts only for the cast that its
-- castBarID names; a stop with no id still ends the one cast there is, with no claim how.
local function ended(cast, e, ...)
    local id = select(e.at, ...)
    if K.kind(id) ~= "number" then id = nil end
    note(not id and "end with no id" or id == cast.id and "end by id" or "end of another cast")
    if not cast.kind or e.of and e.of ~= cast.kind then return false end
    if e.code == ENDED then
        if not cast.time or id and cast.id and id ~= cast.id then return false end
    elseif not id or id ~= cast.id then
        return false
    elseif e.code ~= INTERRUPTED and not cast.time and cast.state ~= ENDED then
        return false   -- the first result stands; only an interrupt wins over it
    end
    cast.time, cast.state = nil, e.code
    return true
end

-- The unit's cells of one group. gone: its nameplate has gone, whatever the client still says of the unit.
local function draw(u, group, gone)
    local ok, here = pcall(function() return K.need("UnitExists")(u.unit) end)
    local known = ok and K.kind(here) == "boolean"
    for _, c in ipairs(u.cells) do
        local value = VALUES[c.row.value]
        if value.group == group and not c.cell.failed then
            local look
            if gone or known and not here then
                look = "none"
            elseif not known then
                look = "unknown"
            else
                local drawn, answer = pcall(value.draw, c.cell.button, u.unit, u.cast)
                if not drawn then note(c.row.value .. ": " .. K.errtext(answer)) end
                look = drawn and answer or "unknown"
            end
            show(c.cell, look)
        end
    end
end

local function drawAll(u, gone)
    if not u then return end
    u.cast = gone and {} or readCast(u.unit)
    draw(u, "cast", gone)
    draw(u, "health", gone)
end

local function onUnitEvent(u, event, ...)
    if event == "UNIT_HEALTH" or event == "UNIT_MAXHEALTH" then return draw(u, "health") end
    if ENDS[event] then
        if ended(u.cast, ENDS[event], ...) then draw(u, "cast") end
        return
    end
    u.cast = readCast(u.unit, true)
    draw(u, "cast")
end

-- The client sends a unit's events to a frame that asked for that unit, so no payload needs a look for whose it is.
-- An event that the client refuses fails the unit's cells of its group: they would never change.
local function listen(u)
    u.frame = _G.CreateFrame("Frame")
    u.frame:SetScript("OnEvent", function(_, event, ...) onUnitEvent(u, event, ...) end)
    local asked, refused = {}, {}
    for _, c in ipairs(u.cells) do
        local group = VALUES[c.row.value].group
        if not asked[group] then
            asked[group] = true
            for _, event in ipairs(EVENTS[group]) do
                local ok, e = pcall(u.frame.RegisterUnitEvent, u.frame, event, u.unit)
                if not ok then refused[group] = "events: " .. K.errtext(e) end
            end
        end
        c.cell.failed = refused[group]
    end
end

-- Once, after every row has its cell. `counts`: the saved table for `note`.
function F.start(rows, cells, counts)
    seen = counts
    local units = {}
    for i, row in ipairs(rows) do
        if row.value and not cells[i].failed then
            local u = units[row.unit] or { unit = row.unit, cells = {}, cast = {} }
            units[row.unit] = u
            u.cells[#u.cells + 1] = { row = row, cell = cells[i] }
        end
    end
    for _, u in pairs(units) do
        listen(u)
        drawAll(u)
    end
    local events = _G.CreateFrame("Frame")
    for _, e in ipairs({ "PLAYER_TARGET_CHANGED", "UNIT_PET", "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED" }) do
        pcall(events.RegisterEvent, events, e)
    end
    events:SetScript("OnEvent", function(_, event, who)
        if event == "PLAYER_TARGET_CHANGED" then return drawAll(units.target) end
        if K.kind(who) ~= "string" then return end
        if event == "UNIT_PET" then
            if who == "player" then drawAll(units.pet) end
        else
            drawAll(units[who], event == "NAME_PLATE_UNIT_REMOVED")
        end
    end)
end
