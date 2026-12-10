-- /hlink probe paint on|off (#685, A5; docs/SECRETS.md): which combat values that the client keeps
-- secret can still reach the screen as a colour or a bar length that the client draws itself. While
-- on, a panel 160 units from the top has one row a unit (player, pet, party1 to party4, target): six
-- squares (range by vertex colour, range by colour, whether the range was checked, whether the
-- distance was checked, the type of the first debuff the player can dispel, the type of the first
-- debuff of any kind) and five bars (distance, threat, health
-- missing, heals coming, cast). Every 0.2 s each candidate reads its call, then hands the values
-- straight to its square or bar: the addon never compares, indexes or does arithmetic on a value that
-- may be secret. For each candidate and combat state, HelloLinkDB.paintProbe counts the reads, what
-- came back (a type, "secret", a plain "checked" flag) and the draws, each with its first error;
-- /reload writes it. A screenshot of the panel beside the game's own frames shows whether the colours
-- and lengths are right (plan/01, section 28).
local _, ns = ...
ns = ns or {}

local UNITS = { "player", "pet", "party1", "party2", "party3", "party4", "target" }
local CELL, BAR, GAP, TOP, EVERY = 8, 100, 2, 160, 0.2
local HP_FULL, DIST_FULL = 2000, 1600   -- a full bar: 2000 hit points; 40 yards, squared
local WHITE = "Interface\\Buttons\\WHITE8X8"

local function lookup(p)
    local v = _G
    for part in p:gmatch("[^.]+") do
        if type(v) ~= "table" then return nil end
        v = rawget(v, part)
    end
    return v
end

local function secret(v)
    local f = lookup("issecretvalue")
    return type(f) == "function" and f(v) == true
end

-- What a value is, never what it holds.
local function kind(v)
    if secret(v) then return "secret" end
    return type(v)
end

-- A "checked" flag (UnitInRange's and UnitDistanceSquared's second value): its plain value, or its kind.
local function checked(x)
    if not secret(x) and type(x) == "boolean" then return x and "checked" or "not checked" end
    return "checked " .. kind(x)
end

local function need(p)
    local f = lookup(p)
    if type(f) ~= "function" then error("absent: " .. p, 0) end
    return f
end

local function colour(r, g, b) return need("CreateColor")(r, g, b, 1) end

-- A colour object's parts; an object that is itself secret cannot be asked.
local function rgba(c)
    if secret(c) then error("a secret colour object", 0) end
    return c:GetRGBA()
end

-- The dispel type's colour: type k (0 to 7) as the strip's digit k (red 4, green 2, blue 1).
local dispelCurve
local function curve()
    if dispelCurve then return dispelCurve end
    local c = need("C_CurveUtil.CreateColorCurve")()
    local step = lookup("Enum.LuaCurveType.Step")
    if step ~= nil then c:SetType(step) end
    for k = 0, 7 do c:AddPoint(k, colour(k >= 4 and 1 or 0, k % 4 >= 2 and 1 or 0, k % 2)) end
    dispelCurve = c
    return c
end

local function inRange(u) return need("UnitInRange")(u) end
local function distance(u) return need("UnitDistanceSquared")(u) end
local function flagSquare(t, _, flag)   -- white when the flag is true, grey when false
    t:SetColorTexture(1, 1, 1, 1)
    t:SetVertexColorFromBoolean(flag, colour(1, 1, 1), colour(0.3, 0.3, 0.3))
end
-- The first debuff that the filter gives, as the colour of its dispel type ("HARMFUL|RAID": one the
-- player can dispel; "HARMFUL": any, so a class with no dispel still tries the colour).
local function debuff(filter)
    return function(u)
        local ids = need("C_UnitAuras.GetUnitAuraInstanceIDs")(u, filter, 1)
        if secret(ids) or type(ids) ~= "table" then return nil, "ids " .. kind(ids) end
        local id = rawget(ids, 1)
        if rawequal(id, nil) then return nil, "none" end
        return need("C_UnitAuras.GetAuraDispelTypeColor")(u, id, curve()), "id " .. kind(id)
    end
end
local function said(_, what) return what end
local function typeSquare(t, c)
    if rawequal(c, nil) then t:SetColorTexture(0, 0, 0, 1) else t:SetColorTexture(rgba(c)) end
end
local function both(v, c) return kind(v) .. ", " .. checked(c) end
local function flagOnly(_, c) return checked(c) end
local function first(v) return kind(v) end
local function bar(full)
    return function(b, v)
        b:SetMinMaxValues(0, full)
        if rawequal(v, nil) then b:SetValue(0) else b:SetValue(v) end
    end
end

-- Name; widget ("square" or "bar"); read(unit) gives the call's values; label(values) says what they
-- are; draw(widget, values) paints straight from them. Green is in range, red out of it.
local CANDIDATES = {
    { "range, vertex colour", "square", inRange, both, function(t, r)
        t:SetColorTexture(1, 1, 1, 1)
        t:SetVertexColorFromBoolean(r, colour(0, 1, 0), colour(1, 0, 0))
    end },
    { "range, colour", "square", inRange, both, function(t, r)
        t:SetColorTexture(rgba(need("C_CurveUtil.EvaluateColorFromBoolean")(r, colour(0, 1, 0), colour(1, 0, 0))))
    end },
    { "range checked", "square", inRange, flagOnly, flagSquare },
    { "distance checked", "square", distance, flagOnly, flagSquare },
    { "dispel colour", "square", debuff("HARMFUL|RAID"), said, typeSquare },
    { "debuff colour", "square", debuff("HARMFUL"), said, typeSquare },
    { "distance", "bar", distance, both, bar(DIST_FULL) },
    { "threat", "bar", function(u) return need("UnitThreatSituation")(u) end, first, bar(3) },
    { "health missing", "bar", function(u) return need("UnitHealthMissing")(u) end, first, bar(HP_FULL) },
    { "heals coming", "bar", function(u) return need("UnitGetIncomingHeals")(u) end, first, bar(HP_FULL) },
    { "cast", "bar", function(u) return need("UnitCastingDuration")(u) end, first, function(b, d)
        b:SetMinMaxValues(0, 1)
        if rawequal(d, nil) then b:SetValue(0) else b:SetTimerDuration(d) end
    end },
}

local panel, rows, results, wait = nil, {}, nil, 0

local function blank(w, form)
    if form == "square" then
        w:SetColorTexture(0, 0, 0, 1)
    else
        w:SetMinMaxValues(0, 1)
        w:SetValue(0)
    end
end

local function errtext(e)
    if not secret(e) and type(e) == "string" then return #e > 160 and e:sub(1, 160) or e end
    return "error with no text"
end

local function state()
    local ok, c = pcall(function() return need("UnitAffectingCombat")("player") end)
    if not ok or secret(c) then return "unknown" end
    if rawequal(c, true) then return "in" end
    if rawequal(c, false) then return "out" end
    return "unknown"
end

local function entry(name, st)
    local key = name .. ", " .. st
    local r = results[key] or { ok = 0, failed = 0, reads = {}, drawn = 0, drawFailed = 0 }
    results[key] = r
    return r
end

-- One candidate for one unit: the read, then the draw, each counted on its own.
local function try(c, w, u, st)
    local r = entry(c[1], st)
    local okR, a, b = pcall(c[3], u)
    if not okR then
        r.failed = r.failed + 1
        r.error = r.error or errtext(a)
        pcall(blank, w, c[2])
        return
    end
    local okL, what = pcall(c[4], a, b)
    what = okL and what or "unknown"
    r.ok = r.ok + 1
    r.reads[what] = (r.reads[what] or 0) + 1
    local okD, e = pcall(c[5], w, a, b)
    if okD then
        r.drawn = r.drawn + 1
    else
        r.drawFailed = r.drawFailed + 1
        r.drawError = r.drawError or errtext(e)
        pcall(blank, w, c[2])
    end
end

local function update()
    local st = state()
    for i, u in ipairs(UNITS) do
        local okE, e = pcall(function() return need("UnitExists")(u) end)
        local here = okE and not secret(e) and rawequal(e, true)
        for j, c in ipairs(CANDIDATES) do
            if here then try(c, rows[i][j], u, st) else pcall(blank, rows[i][j], c[2]) end
        end
    end
end

local function build(unit)
    panel = _G.CreateFrame("Frame", nil, _G.UIParent)
    panel:SetFrameStrata("TOOLTIP")
    panel:SetSize(1, 1)
    panel:ClearAllPoints()
    panel:SetPoint("TOPLEFT", _G.UIParent, "TOPLEFT", 0, -TOP * unit)
    for i = 1, #UNITS do
        local row, x, y = {}, 0, -(i - 1) * (CELL + GAP) * unit
        for j, c in ipairs(CANDIDATES) do
            local w
            if c[2] == "square" then
                w = panel:CreateTexture(nil, "OVERLAY")
                w:SetSize(CELL * unit, CELL * unit)
                w:SetPoint("TOPLEFT", panel, "TOPLEFT", x * unit, y)
                x = x + CELL + GAP
            else
                w = _G.CreateFrame("StatusBar", nil, panel)
                w:SetSize(BAR * unit, CELL * unit)
                w:SetPoint("TOPLEFT", panel, "TOPLEFT", x * unit, y)
                w:SetStatusBarTexture(WHITE)
                w:SetStatusBarColor(1, 1, 1, 1)
                local back = w:CreateTexture(nil, "BACKGROUND")
                back:SetAllPoints()
                back:SetColorTexture(0.2, 0.2, 0.2, 1)
                x = x + BAR + GAP
            end
            blank(w, c[2])
            row[j] = w
        end
        rows[i] = row
    end
end

function ns.ProbePaint(arg)
    if arg == "off" then
        if panel then
            panel:Hide()
            panel:SetScript("OnUpdate", nil)
        end
        return "probe paint: off; the counts stay in HelloLinkDB.paintProbe, /reload writes them."
    end
    if arg ~= "on" then return "use /hlink probe paint on|off" end
    local physical = lookup("GetPhysicalScreenSize")
    if type(physical) ~= "function" then return "probe paint: this client has no GetPhysicalScreenSize." end
    if not panel then
        local _, height = physical()
        build(768 / height / _G.UIParent:GetEffectiveScale())
    end
    if type(_G.HelloLinkDB) ~= "table" then _G.HelloLinkDB = {} end
    local okAt, at = pcall(lookup("time"))
    results = {}
    _G.HelloLinkDB.paintProbe = { at = okAt and not secret(at) and at or nil, results = results }
    wait = EVERY   -- the first frame updates at once
    panel:SetScript("OnUpdate", function(_, elapsed)
        wait = wait + elapsed
        if wait < EVERY then return end
        wait = 0
        update()
    end)
    panel:Show()
    return "probe paint: on. Rows: player, pet, party1 to party4, target. Squares: range (vertex colour), range (colour), "
        .. "range checked, distance checked, dispel type (yours to dispel), debuff type (any). Bars: distance (40 yd), threat (0 to 3), health missing "
        .. "(2000), heals coming (2000), cast. /hlink probe paint off ends it."
end
