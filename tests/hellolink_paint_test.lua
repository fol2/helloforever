-- /hlink probe paint (HelloLink/Paint.lua, #685 A5, docs/SECRETS.md): each candidate hands the
-- call's value straight to a square or a bar, never compares, indexes or does arithmetic on a
-- secret; one failing or missing call stays in its own count; a unit that is not there gets a
-- black square and an empty bar and no count; counts go by combat state; updates come every 0.2 s.
--   lua5.1 tests/hellolink_paint_test.lua
local fails, checks = 0, 0
local function check(ok, what)
    checks = checks + 1
    if not ok then fails = fails + 1; print("FAIL " .. what) end
end

local function boom() error("a secret value was used") end
local function secretOf() return setmetatable({}, { __tostring = boom, __index = boom, __eq = boom, __lt = boom,
    __le = boom, __concat = boom, __len = boom, __call = boom, __unm = boom, __add = boom }) end
local SECRET, SECRET_BOOL, SECRET_COLOUR, SECRET_OBJECT = secretOf(), secretOf(), secretOf(), secretOf()
local secrets = { [SECRET] = true, [SECRET_BOOL] = true, [SECRET_COLOUR] = true, [SECRET_OBJECT] = true }
local refuseTimer, secretObject = false, false   -- later: the timer refuses a secret; the colour comes as a secret object
_G.issecretvalue = function(v) return secrets[v] == true end
_G.time = function() return 1794516378 end
_G.GetPhysicalScreenSize = function() return 1920, 1080 end

-- Widgets that record what they were given (a secret is kept by reference, never looked at).
local made = { textures = {}, bars = {}, labels = {} }
local function texture()
    local t = { calls = {} }
    function t:SetColorTexture(...) self.colour = { ... }; self.calls[#self.calls + 1] = "colour" end
    function t:SetVertexColorFromBoolean(b, yes, no) self.fromBool = b; self.calls[#self.calls + 1] = "fromBool" end
    function t:SetVertexColor() end
    function t:SetSize() end
    function t:SetPoint() end
    function t:SetAllPoints() end
    function t:Show() end
    made.textures[#made.textures + 1] = t
    return t
end
local function frame(kind)
    local f = { kind = kind, shown = false }
    function f:CreateTexture() return texture() end
    function f:CreateFontString()
        local s = {}
        function s:SetPoint() end
        function s:SetText(text) made.labels[#made.labels + 1] = text end
        return s
    end
    function f:SetSize() end
    function f:SetPoint() end
    function f:ClearAllPoints() end
    function f:SetFrameStrata() end
    function f:SetScript(_, fn) self.onUpdate = fn end
    function f:Show() self.shown = true end
    function f:Hide() self.shown = false end
    if kind == "StatusBar" then
        function f:SetStatusBarTexture() end
        function f:SetStatusBarColor() end
        function f:SetMinMaxValues(lo, hi) self.lo, self.hi = lo, hi end
        function f:SetValue(v) self.value = v; self.timer = nil end
        function f:SetTimerDuration(d)
            if refuseTimer then error("a secret argument is refused") end
            self.timer = d
        end
        made.bars[#made.bars + 1] = f
    end
    return f
end
_G.CreateFrame = function(kind) local f = frame(kind); if kind == "Frame" then made.panel = f end; return f end
_G.UIParent = { GetEffectiveScale = function() return 1 end }
_G.CreateColor = function(r, g, b, a)
    return { r = r, g = g, b = b, a = a, GetRGBA = function(c) return c.r, c.g, c.b, c.a end }
end
_G.Enum = { LuaCurveType = { Step = 1 } }
local curvePoints
_G.C_CurveUtil = {
    CreateColorCurve = function()
        curvePoints = {}
        return { SetType = function() end, AddPoint = function(_, x, c) curvePoints[#curvePoints + 1] = { x, c } end }
    end,
    EvaluateColorFromBoolean = function(b, yes, no)
        if secrets[b] then return { GetRGBA = function() return SECRET_COLOUR, SECRET_COLOUR, SECRET_COLOUR, 1 end } end
        return b and yes or no
    end,
}

-- The game: player and party1 are there, party2 is not, party3's presence is secret, target is there.
-- No pet: its row is asked for (the hunter's pet may hold the aggro) and painted empty.
local here = { player = true, pet = false, party1 = true, party2 = false, party3 = SECRET_BOOL, party4 = false, target = true }
local existsAsked = {}
local inCombat = false
local asked = {}
local function ask(name) asked[name] = (asked[name] or 0) + 1 end
_G.UnitExists = function(u) existsAsked[u] = true; return here[u] end
_G.UnitAffectingCombat = function() return inCombat end
_G.UnitInRange = function(u) ask("UnitInRange"); return SECRET_BOOL, SECRET_BOOL end
-- the target's distance comes with checkedDistance false: counted as not checked, painted grey
_G.UnitDistanceSquared = function(u) ask("UnitDistanceSquared"); return u == "player" and 0 or 400, u ~= "target" end
-- With a mob given, a plain 2 (so a call that drops the mob reads the secret, and the test sees it)
_G.UnitThreatSituation = function(u, mob)
    ask("UnitThreatSituation")
    if mob == "target" then return 2 end
    if u == "target" then return nil end
    return SECRET
end
_G.UnitHealthMissing = function() ask("UnitHealthMissing"); return SECRET end
-- UnitGetIncomingHeals is missing on this client: its candidate counts "absent", the others still run
_G.UnitCastingDuration = function(u) ask("UnitCastingDuration"); if u == "player" then return SECRET end end
-- UnitGetTotalAbsorbs is missing too; the rest of the candidates' calls:
_G.UnitChannelDuration = function() end
_G.UnitIsUnit = function(a, b) ask("UnitIsUnit " .. a); return SECRET_BOOL end
_G.UnitIsDeadOrGhost = function() return false end
_G.UnitDetailedThreatSituation = function(u, mob) ask("threat " .. mob); return false, 0, 55, 66, SECRET end   -- scaled 55, raw 66
local HEALTH, HEALTH_MAX = secretOf(), secretOf()
secrets[HEALTH], secrets[HEALTH_MAX] = true, true
_G.UnitHealth = function() return HEALTH end
_G.UnitHealthMax = function() return HEALTH_MAX end
_G.UnitPower = function() return 50 end
_G.UnitPowerMax = function() return 100 end
_G.GetUnitSpeed = function(u) return u == "player" and 7 or 0, 7, 4.5, 4.7 end
_G.UnitIsConnected = function() return true end
_G.CheckInteractDistance = function(u, i) ask("interact " .. i); return true end
_G.C_UnitAuras = {
    GetUnitAuraInstanceIDs = function(u, filter)
        ask("GetUnitAuraInstanceIDs")
        ask("filter " .. filter)
        if u == "player" then return {} end
        if u == "target" then return SECRET end
        return { 77 }
    end,
    GetAuraDispelTypeColor = function(u, id, curve)
        ask("GetAuraDispelTypeColor")
        if inCombat then error("Auras cannot be accessed when secret while tainted by 'HelloLink'") end
        if secretObject then return SECRET_OBJECT end
        return { GetRGBA = function() return SECRET_COLOUR, SECRET_COLOUR, SECRET_COLOUR, 1 end }
    end,
}

_G.HelloLinkDB = nil
local ns = {}
assert(loadfile("HelloLink/Paint.lua"))("HelloLink", ns)
check(type(ns.ProbePaint) == "function", "Paint.lua gives ns.ProbePaint")

-- A word that is not on or off changes nothing.
check(ns.ProbePaint("maybe"):find("use /hlink probe paint on|off", 1, true) ~= nil, "a wrong word gives the usage")
check(made.panel == nil, "... and makes no panel")

-- On: a panel, one update at once.
local said = ns.ProbePaint("on")
check(said:find("probe paint: on", 1, true) ~= nil, "on says so")
check(made.panel and made.panel.shown, "on shows the panel")
check(type(made.panel.onUpdate) == "function", "on sets the update")
local db = _G.HelloLinkDB and _G.HelloLinkDB.paintProbe
check(type(db) == "table" and db.at == 1794516378 and type(db.results) == "table", "on starts HelloLinkDB.paintProbe")
check(#made.bars == 12 * 12, "twelve bars a unit, twelve units")
check(#made.labels == 12 and made.labels[1] == "player" and made.labels[7] == "partypet1" and made.labels[12] == "targettarget",
    "each row labelled with its unit token")
made.panel.onUpdate(made.panel, 0.01)   -- the first frame after on updates at once
local r = db.results
check(existsAsked.pet and existsAsked.partypet1 and existsAsked.partypet4 and existsAsked.targettarget,
    "the pet's, the party's pets' and the target's target's rows are asked for")
local function res(name, st) return r[name .. ", " .. st] end
local function barWith(field, v) for _, b in ipairs(made.bars) do if rawequal(b[field], v) then return b end end end

-- Out of combat: the counts by candidate; player, party1 and target counted (3 units), party2 and party3 not.
check(res("range, vertex colour", "out") and res("range, vertex colour", "out").ok == 3, "range (vertex colour): 3 units counted")
check(res("range, vertex colour", "out").reads["secret, checked secret"] == 3, "... each read a secret, its checked flag too")
check(res("range, vertex colour", "out").drawn == 3, "... and each drawn")
check(res("range, colour", "out").ok == 3 and res("range, colour", "out").reads["secret, checked secret"] == 3,
    "range (colour): 3 secret reads")
check(res("range checked", "out").reads["checked secret"] == 3, "range checked: 3 secret flags")
check(res("distance", "out").ok == 3 and res("distance", "out").reads["number, checked"] == 2, "distance: 2 plain and checked")
check(res("distance", "out").reads["number, not checked"] == 1, "... the target's not checked, counted so")
check(res("distance checked", "out").reads.checked == 2 and res("distance checked", "out").reads["not checked"] == 1,
    "distance checked: 2 checked, 1 not")
check(res("threat", "out").reads.secret == 2 and res("threat", "out").reads["nil"] == 1, "threat: 2 secret, the target's nil")
check(res("health missing", "out").reads.secret == 3, "health missing: 3 secret")
check(res("heals coming", "out").ok == 0 and res("heals coming", "out").failed == 3, "heals coming: 3 failed")
check(res("heals coming", "out").error == "absent: UnitGetIncomingHeals", "... as absent, by name")
check(res("cast", "out").reads.secret == 1 and res("cast", "out").reads["nil"] == 2, "cast: the player's secret, 2 with none")
check(res("dispel colour", "out").reads.none == 1, "dispel: the player has no aura")
check(res("dispel colour", "out").reads["id number"] == 1, "dispel: party1's aura id is a plain number")
check(res("dispel colour", "out").reads["ids secret"] == 1, "dispel: the target's id list is secret, not indexed")
check(res("debuff colour", "out").reads["id number"] == 1 and res("debuff colour", "out").reads.none == 1,
    "debuff (any kind): the same reads, through its own filter")
check(asked["filter HARMFUL|RAID"] == 3 and asked["filter HARMFUL"] == 3, "each debuff square asks with its own filter")
check(res("range, vertex colour", "in") == nil, "nothing counted in combat yet")

-- The further candidates.
check(res("mob's target", "out").reads["true secret"] == 3 and asked["UnitIsUnit targettarget"] == 3,
    "the mob's target: UnitIsUnit(targettarget, unit), a secret flag")
check(res("dead", "out").reads["false"] == 3, "dead: a plain false")
check(res("threat on target", "out").reads.number == 3, "threat on the target: asked with the target as the mob")
check(barWith("value", 2) and barWith("value", 2).hi == 3, "... its bar holds 2 of 3")
check(res("threat per cent", "out").reads.number == 3 and asked["threat target"] == 3, "threat per cent: against the target")
local pct = barWith("value", 55)
check(pct and pct.hi == 100 and barWith("value", 66) == nil, "... the third value (scaled, 55), not the fourth (raw, 66)")
local dsp = res("dispel colour", "out")
check(dsp.drawn == 1 and dsp.empty == 2, "a square only cleared (no aura, a secret id list) is empty, not drawn")
check(res("health", "out").reads["secret of secret"] == 3, "health: a secret against a secret maximum")
local function barOf(v, m) for _, b in ipairs(made.bars) do if rawequal(b.value, v) and rawequal(b.hi, m) then return b end end end
check(barOf(HEALTH, HEALTH_MAX) ~= nil, "a bar holds the secret health against the secret maximum, both untouched")
check(res("power", "out").reads["number of number"] == 3, "power: plain numbers")
check(res("absorbs", "out").error == "absent: UnitGetTotalAbsorbs", "absorbs: absent, by name")
check(res("channel", "out").reads["nil"] == 3, "channel: none")
check(res("speed", "out").reads.number == 3, "speed: plain numbers")
check(res("connected", "out").reads["true"] == 3, "connected: a read with no widget, counted")
check(res("interact 28 yd", "out").reads["true"] == 3 and asked["interact 4"] == 3, "interact distance 4 (28 yards)")

-- By unit kind.
local tg = res("threat", "out").byUnit
check(tg.player.reads.secret == 1 and tg.party.reads.secret == 1 and tg.target.reads["nil"] == 1,
    "threat by unit: player, party, target apart")
check(tg.player.drawn == 1 and tg.target.empty == 1, "... with each kind's draws: drawn, or only cleared")
local hp = res("heals coming", "out").byUnit.party
check(hp.failed == 1 and type(hp.error) == "string", "a failed read counted by unit kind, with its own first error")
local dsg = res("dispel colour", "out").byUnit
check(dsg.player.empty == 1 and dsg.party.drawn == 1, "the dispel square by unit: empty for the player, drawn for party1")

-- The widgets got the values straight from the calls.
local function sawFromBool(v) for _, t in ipairs(made.textures) do if t.fromBool == v then return true end end end
check(sawFromBool(SECRET_BOOL), "a square's vertex colour came from the secret boolean itself")
local missing = barWith("value", SECRET)
check(missing ~= nil, "a bar's value is the secret itself")
check(barWith("timer", SECRET) ~= nil, "the player's cast bar runs from the secret duration")
local dist = barWith("value", 400)
check(dist and dist.hi == 1600, "a distance bar holds 400 of 1600 (40 yards squared)")
local function colouredBy(v) for _, t in ipairs(made.textures) do if t.colour and rawequal(t.colour[1], v) then return true end end end
check(colouredBy(SECRET_COLOUR), "a square's colour is the client's secret colour")
check(#curvePoints == 8 and curvePoints[1][1] == 0 and curvePoints[8][1] == 7, "the dispel curve has a step a type, 0 to 7")

-- Updates come every 0.2 s, not every frame.
local before = asked.UnitInRange
made.panel.onUpdate(made.panel, 0.1)
check(asked.UnitInRange == before, "0.1 s later: no update")
made.panel.onUpdate(made.panel, 0.1)
check(asked.UnitInRange == before + 3 * 3, "0.2 s after the last: an update (three range candidates, 3 units)")

-- In combat: counts go to "in"; a call that raises keeps its first text and the other candidates still run.
inCombat = true
made.panel.onUpdate(made.panel, 0.2)
local d = res("dispel colour", "in")
check(d and d.failed == 1 and d.error:find("Auras cannot be accessed", 1, true) ~= nil, "in combat: the dispel colour's error kept")
check(res("range, vertex colour", "in").ok == 3, "in combat: range still counted")
check(res("range, vertex colour", "out").ok == 6, "out of combat's counts stay")

-- A secret combat state counts as unknown.
inCombat = SECRET_BOOL
made.panel.onUpdate(made.panel, 0.2)
check(res("distance", "unknown") and res("distance", "unknown").ok == 3, "a secret combat state: counts under unknown")
inCombat = false

-- A draw that fails keeps the read's kind: the timer refuses the secret duration; the colour comes as a secret object.
refuseTimer, secretObject = true, true
made.panel.onUpdate(made.panel, 0.2)
local cast = res("cast", "out")
check(cast.reads.secret == 3 and cast.drawFailed == 1, "cast: the secret read counted, the refused draw apart")
check(cast.drawError and cast.drawError:find("refused", 1, true) ~= nil, "... the draw's error kept")
local dispel = res("dispel colour", "out")
check(dispel.reads["id number"] == 3 and dispel.drawFailed == 1, "dispel: the read counted, the draw failed")
check(dispel.drawError == "a secret colour object", "... a secret colour object is not asked for its parts")
check(res("threat", "out").drawn == 6 and res("threat", "out").empty == 3,
    "the other candidates still drew (the target's nil threat only cleared)")
refuseTimer, secretObject = false, false

-- Off hides the panel and stops the updates; the counts stay.
check(ns.ProbePaint("off"):find("off", 1, true) ~= nil, "off says so")
check(not made.panel.shown and made.panel.onUpdate == nil, "off hides the panel and stops the update")
check(_G.HelloLinkDB.paintProbe.results["distance, out"].ok == 9, "the counts stay after off")

-- On again: new counts, the same panel and widgets.
local bars = #made.bars
ns.ProbePaint("on")
check(#made.bars == bars, "on again makes no new widgets")
check(next(_G.HelloLinkDB.paintProbe.results) == nil, "on again starts new counts")

-- A pet that comes and goes: counted while there; not counted, and its bars emptied, once gone.
here.pet = true
made.panel.onUpdate(made.panel, 0.01)
local speedNow = _G.HelloLinkDB.paintProbe.results["speed, out"]
check(speedNow.byUnit.pet and speedNow.byUnit.pet.reads.number == 1, "a pet that is there is counted under pet")
local petBars = {}
for _, b in ipairs(made.bars) do if b.value == 0 and b.hi == 14 then petBars[#petBars + 1] = b end end
check(#petBars >= 1, "the pet's speed bar holds its speed (0) of 14")
here.pet = false
made.panel.onUpdate(made.panel, 0.2)
check(speedNow.byUnit.pet.reads.number == 1 and speedNow.reads.number == 7, "the pet gone: no further count (3 + 1 + 3)")
local emptied = 0
for _, b in ipairs(petBars) do if b.hi == 1 and b.value == 0 then emptied = emptied + 1 end end
check(emptied >= 1, "the gone pet's bar is emptied (0 of 1)")
here.pet = false

-- Without GetPhysicalScreenSize: refused.
_G.GetPhysicalScreenSize = nil
local ns2 = {}
assert(loadfile("HelloLink/Paint.lua"))("HelloLink", ns2)
check(ns2.ProbePaint("on"):find("no GetPhysicalScreenSize", 1, true) ~= nil, "no screen size: refused")

print(("hellolink paint probe: %d checks, %d failed"):format(checks, fails))
os.exit(fails == 0 and 0 or 1)
