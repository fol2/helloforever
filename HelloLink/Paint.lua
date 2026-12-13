-- /hlink probe paint on|off (#685, A5; docs/SECRETS.md): which combat values that the client keeps
-- secret can still reach the screen as a colour or a bar length that the client draws itself, and
-- which reads stay plain in a fight. While on, a panel 160 units from the top has a row for each unit
-- (player, pet, party1 to party4, partypet1 to partypet4, target, targettarget), its token at the
-- left, then the squares, then the bars, in the order of CANDIDATES below. Every 0.2 s each candidate
-- reads its call, then hands the values straight to its square or bar: the addon never compares,
-- indexes or does arithmetic on a value that may be secret. A unit that is not there at that update
-- (no pet, a pet dismissed, a party slot empty), or whose presence is secret, has its row painted
-- black and empty and is not counted. A "read" candidate has no widget: only
-- what came back is counted. For each candidate and combat state, HelloLinkDB.paintProbe counts the
-- reads with what came back (a type, "secret", a plain flag), the draws, each with its first error,
-- and the same by unit kind (player, pet, party, partypet, target, targettarget); /reload writes it.
-- A screenshot or a recording of the panel beside the game's own frames shows whether the colours and
-- lengths are right (plan/01, section 28).
local _, ns = ...
ns = ns or {}

local UNITS = { "player", "pet", "party1", "party2", "party3", "party4",
    "partypet1", "partypet2", "partypet3", "partypet4", "target", "targettarget" }
local LABEL, CELL, BAR, GAP, TOP, EVERY = 70, 8, 60, 2, 160, 0.2
local HP_FULL, DIST_FULL, SPEED_FULL = 2000, 1600, 14   -- full bars: 2000 hit points; 40 yards squared; 14 yards a second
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

-- A flag (a "checked" second value, a plain boolean read): its plain value, or its kind.
local function flag(x, yes, no)
    if not secret(x) and type(x) == "boolean" then return x and yes or no end
    return yes .. " " .. kind(x)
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

-- Reads.
local function call(p, ...)
    local args = { ... }
    return function(u) return need(p)(u, unpack(args)) end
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
local function pair(p) return function(u) return need(p)(u), need(p .. "Max")(u) end end

-- Labels: what the values are.
local function first(v) return kind(v) end
local function both(v, c) return kind(v) .. ", " .. flag(c, "checked", "not checked") end
local function second(_, c) return flag(c, "checked", "not checked") end
local function said(_, what) return what end
local function truth(v) return flag(v, "true", "false") end
local function kinds(v, m) return kind(v) .. " of " .. kind(m) end

-- Draws.
local function fromBool(yes, no)
    return function(t, v)
        t:SetColorTexture(1, 1, 1, 1)
        t:SetVertexColorFromBoolean(v, colour(unpack(yes)), colour(unpack(no)))
    end
end
local GREEN, RED, WHITE_RGB, GREY = { 0, 1, 0 }, { 1, 0, 0 }, { 1, 1, 1 }, { 0.3, 0.3, 0.3 }
local function secondFromBool(t, _, c) fromBool(WHITE_RGB, GREY)(t, c) end
-- A draw that only clears its widget (nothing to show) says "empty", so it is not counted as drawn.
local function typeSquare(t, c)
    if rawequal(c, nil) then
        t:SetColorTexture(0, 0, 0, 1)
        return "empty"
    end
    t:SetColorTexture(rgba(c))
end
local function bar(full)
    return function(b, v)
        b:SetMinMaxValues(0, full)
        if rawequal(v, nil) then
            b:SetValue(0)
            return "empty"
        end
        b:SetValue(v)
    end
end
local function ofMax(b, v, m)   -- the value against its own maximum, both straight from the client
    b:SetMinMaxValues(0, m)
    b:SetValue(v)
end
local function timer(b, d)
    b:SetMinMaxValues(0, 1)
    if rawequal(d, nil) then
        b:SetValue(0)
        return "empty"
    end
    b:SetTimerDuration(d)
end

-- Name; widget ("square", "bar" or "read": no widget); read(unit) gives the call's values; label(values)
-- says what they are; draw(widget, values) paints straight from them. Squares come first on a row, then
-- bars, each in this order. Green: in range, the mob's target, dead. White: checked.
local CANDIDATES = {
    { "range, vertex colour", "square", call("UnitInRange"), both, fromBool(GREEN, RED) },
    { "range, colour", "square", call("UnitInRange"), both, function(t, r)
        t:SetColorTexture(rgba(need("C_CurveUtil.EvaluateColorFromBoolean")(r, colour(0, 1, 0), colour(1, 0, 0))))
    end },
    { "range checked", "square", call("UnitInRange"), second, secondFromBool },
    { "distance checked", "square", call("UnitDistanceSquared"), second, secondFromBool },
    { "dispel colour", "square", debuff("HARMFUL|RAID"), said, typeSquare },
    { "debuff colour", "square", debuff("HARMFUL"), said, typeSquare },
    { "mob's target", "square", function(u) return need("UnitIsUnit")("targettarget", u) end, truth, fromBool(GREEN, RED) },
    { "dead", "square", call("UnitIsDeadOrGhost"), truth, fromBool(GREEN, RED) },
    { "distance", "bar", call("UnitDistanceSquared"), both, bar(DIST_FULL) },
    { "threat", "bar", call("UnitThreatSituation"), first, bar(3) },
    { "threat on target", "bar", call("UnitThreatSituation", "target"), first, bar(3) },
    { "threat per cent", "bar", function(u)
        return (select(3, need("UnitDetailedThreatSituation")(u, "target")))
    end, first, bar(100) },
    { "health", "bar", pair("UnitHealth"), kinds, ofMax },
    { "power", "bar", pair("UnitPower"), kinds, ofMax },
    { "health missing", "bar", call("UnitHealthMissing"), first, bar(HP_FULL) },
    { "heals coming", "bar", call("UnitGetIncomingHeals"), first, bar(HP_FULL) },
    { "absorbs", "bar", call("UnitGetTotalAbsorbs"), first, bar(HP_FULL) },
    { "cast", "bar", call("UnitCastingDuration"), first, timer },
    { "channel", "bar", call("UnitChannelDuration"), first, timer },
    { "speed", "bar", call("GetUnitSpeed"), first, bar(SPEED_FULL) },
    { "connected", "read", call("UnitIsConnected"), truth },
    { "interact 28 yd", "read", call("CheckInteractDistance", 4), truth },
}

local panel, rows, results, wait = nil, {}, nil, 0

local function blank(w, form)
    if form == "square" then
        w:SetColorTexture(0, 0, 0, 1)
    elseif form == "bar" then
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

-- The helpers another probe shares (Where.lua): they never look inside a secret.
ns.ProbeKit = { lookup = lookup, secret = secret, kind = kind, need = need, errtext = errtext, state = state }

-- The counts of one candidate: reads (ok, failed, what came back, the first error) and draws (drawn,
-- empty: only cleared, failed, the first error).
local function counts()
    return { ok = 0, failed = 0, reads = {}, drawn = 0, empty = 0, drawFailed = 0 }
end

local function entry(name, st)
    local key = name .. ", " .. st
    local r = results[key] or counts()
    r.byUnit = r.byUnit or {}
    results[key] = r
    return r
end

-- The same counts, for the candidate and state and for the unit's kind within them.
local function count(sets, field, what, err)
    for _, t in ipairs(sets) do
        t[field] = t[field] + 1
        if what then t.reads[what] = (t.reads[what] or 0) + 1 end
        if err then
            local key = field == "failed" and "error" or "drawError"
            t[key] = t[key] or err
        end
    end
end

-- One candidate for one unit: the read, then the draw, each counted on its own.
local function try(c, w, u, st)
    local r, group = entry(c[1], st), u:gsub("%d", "")
    r.byUnit[group] = r.byUnit[group] or counts()
    local sets = { r, r.byUnit[group] }
    local okR, a, b = pcall(c[3], u)
    if not okR then
        count(sets, "failed", nil, errtext(a))
        if w then pcall(blank, w, c[2]) end
        return
    end
    local okL, what = pcall(c[4], a, b)
    count(sets, "ok", okL and what or "unknown")
    if not w then return end
    local okD, e = pcall(c[5], w, a, b)
    if not okD then
        count(sets, "drawFailed", nil, errtext(e))
        pcall(blank, w, c[2])
    elseif rawequal(e, "empty") then
        count(sets, "empty")
    else
        count(sets, "drawn")
    end
end

local function update()
    local st = state()
    for i, u in ipairs(UNITS) do
        local okE, e = pcall(function() return need("UnitExists")(u) end)
        local here = okE and not secret(e) and rawequal(e, true)
        for j, c in ipairs(CANDIDATES) do
            local w = rows[i][j]
            if here then try(c, w, u, st) elseif w then pcall(blank, w, c[2]) end
        end
    end
end

local function build(unit)
    panel = _G.CreateFrame("Frame", nil, _G.UIParent)
    panel:SetFrameStrata("TOOLTIP")
    panel:SetSize(1, 1)
    panel:ClearAllPoints()
    panel:SetPoint("TOPLEFT", _G.UIParent, "TOPLEFT", 0, -TOP * unit)
    for i, u in ipairs(UNITS) do
        local row, x, y = {}, LABEL, -(i - 1) * (CELL + GAP) * unit
        local label = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        label:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, y)
        label:SetText(u)
        for j, c in ipairs(CANDIDATES) do
            local w
            if c[2] == "square" then
                w = panel:CreateTexture(nil, "OVERLAY")
                w:SetSize(CELL * unit, CELL * unit)
                w:SetPoint("TOPLEFT", panel, "TOPLEFT", x * unit, y)
                x = x + CELL + GAP
            elseif c[2] == "bar" then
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
            if w then blank(w, c[2]) end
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
    return "probe paint: on. A row a unit, its token at the left. Squares: range (vertex colour), range (colour), "
        .. "range checked, distance checked, dispel type (yours), debuff type (any), the mob's target, dead. Bars: "
        .. "distance (40 yd), threat (0 to 3), threat on the target (0 to 3), threat per cent, health, power, health "
        .. "missing (2000), heals coming (2000), absorbs (2000), cast, channel, speed (14 yd/s). /hlink probe paint off ends it."
end
