-- The aura area's fight cells (HelloLink/FightCells.lua, the `value` rows of HelloLink/AuraCells.lua): bars of
-- HelloLink's own that show an enemy's cast and health, whose values the client keeps secret. A secret goes from the
-- client's call straight to the bar; every use of one by the add-on raises here. Off by default.
--   lua5.1 tests/hellolink_fightcells_test.lua
local fails, checks = 0, 0
local function check(ok, what)
    checks = checks + 1
    if not ok then fails = fails + 1; print("FAIL " .. what) end
end

-- A secret: any comparison, index, arithmetic, call or text of it raises.
local function boom() error("a secret value was used", 2) end
local secrets = {}
local function secretOf(what)
    local s = setmetatable({}, { __tostring = boom, __index = boom, __newindex = boom, __eq = boom, __lt = boom, __le = boom,
        __concat = boom, __call = boom, __unm = boom, __add = boom, __sub = boom, __mul = boom, __div = boom, __mod = boom })
    secrets[s] = what
    return s
end
_G.issecretvalue = function(v) return v ~= nil and secrets[v] ~= nil end
_G.Enum = { StatusBarTimerDirection = { ElapsedTime = 0, RemainingTime = 1 }, SpellBookSpellBank = { Player = 0 },
    SpellBookItemType = { Spell = 1 }, LuaCurveType = { Linear = 0, Step = 1 } }
_G.UIParent = { GetEffectiveScale = function() return 1 end }
_G.UnitClass = function() return "Priest", "PRIEST" end
_G.C_Spell = { GetSpellName = function() return nil end }
_G.C_SpellBook = { GetNumSpellBookSkillLines = function() return 0 end }
local inCombat = false
_G.InCombatLockdown = function() return inCombat end
local timers = {}
_G.C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
local function runTimers()
    local due = timers
    timers = {}
    for _, fn in ipairs(due) do fn() end
end

-- The game: which units are there, and what each casts: { id = the cast bar id, channel, spell (plain or secret) }.
local here, casts, refuse, asked = {}, {}, {}, 0
local HEALTH = { UnitHealthMissing = "missing", UnitHealthMax = "max", UnitHealthPercent = "percent" }
local curveOf   -- the curve given with the per cent
for name, what in pairs(HEALTH) do
    _G[name] = function(unit, _, curve)
        asked = asked + 1
        if refuse[name] then error("refused " .. name) end
        if name == "UnitHealthPercent" then curveOf = curve end
        return secretOf(what .. " " .. unit)
    end
end
_G.UnitExists = function(unit) return here[unit] == true end
local function duration(name, channel)
    _G[name] = function(unit)
        asked = asked + 1
        if refuse[name] then error("refused " .. name) end
        local c = casts[unit]
        if not c or (c.channel or false) ~= channel then return end   -- MayReturnNothing
        c.object = c.object or { GetTotalDuration = function() return secretOf("length " .. unit) end }
        return c.object
    end
end
duration("UnitCastingDuration", false)
duration("UnitChannelDuration", true)
local function s() return secretOf("cast info") end
_G.UnitCastingInfo = function(unit)
    local c = casts[unit]
    if not c or c.channel then return end
    return s(), s(), s(), s(), s(), false, s(), s(), c.spell or s(), c.id, 0
end
_G.UnitChannelInfo = function(unit)
    local c = casts[unit]
    if not c or not c.channel then return end
    return s(), s(), s(), s(), s(), false, s(), c.spell or s(), false, 0, c.id
end
_G.C_CurveUtil = { CreateCurve = function()
    return { points = {}, SetType = function(self, t) self.type = t end,
        AddPoint = function(self, x, y) self.points[#self.points + 1] = { x, y } end }
end }

-- Widgets that record what they were given; a layout call in combat raises, as on a slot's button.
local frames, bars
local refuseBars = false
local function widget(kind, parent)
    local f = { kind = kind, parent = parent, events = {}, unitEvents = {}, points = {}, shown = true, calls = 0 }
    local function layout(name, fn)
        f[name] = function(...)
            if inCombat then error("layout in combat: " .. name) end
            return fn(...)
        end
    end
    layout("SetSize", function(self, w, h) self.w, self.h = w, h end)
    layout("SetPoint", function(self, ...) self.points = { ... } end)
    layout("ClearAllPoints", function() end)
    layout("SetAllPoints", function() end)
    layout("Show", function(self) self.shown = true end)
    layout("Hide", function(self) self.shown = false end)
    layout("CreateTexture", function(self)
        local t = widget("Texture", self)
        function t:SetColorTexture(r) self.level = r end
        self.textures = self.textures or {}
        self.textures[#self.textures + 1] = t
        return t
    end)
    function f:SetFrameStrata() end
    function f:SetFrameLevel() end
    function f:SetScript(name, fn) self[name] = fn end
    function f:RegisterEvent(e) self.events[e] = true end
    function f:RegisterUnitEvent(e, unit)
        if refuse[e] then error("unknown event " .. e) end
        self.unitEvents[e] = unit
    end
    function f:SetStatusBarTexture() end
    function f:SetStatusBarColor(r) self.level = r end
    function f:SetMinMaxValues(lo, hi) self.lo, self.hi = lo, hi end
    function f:SetValue(v)
        assert(type(v) == "number" or secrets[v], "SetValue needs a number")
        self.value, self.calls = v, self.calls + 1
    end
    function f:SetTimerDuration(d)
        assert(type(d) == "table", "SetTimerDuration needs a duration")
        self.timer, self.calls = d, self.calls + 1
    end
    return f
end
_G.CreateFrame = function(kind, _, parent)
    if inCombat then error("a frame made in combat") end
    if kind == "StatusBar" and refuseBars then error("no bar") end
    local f = widget(kind, parent)
    if kind == "AuraContainer" then
        function f:SetUnit() end
        function f:UpdateAllAuras() end
        function f:AddAuraSlot()
            local b = widget("AuraButton", self)
            function b:SetDurationBar() end
            function b:SetApplicationBar() end
            return b
        end
    end
    frames[#frames + 1] = f
    if kind == "StatusBar" and parent.kind == "Frame" then bars[#bars + 1] = f end   -- HelloLink's own, not a slot's
    return f
end

local function load(saved)
    _G.HelloLinkDB = saved or {}
    frames, bars, timers = {}, {}, {}
    local ns = {}
    for _, file in ipairs({ "Paint", "FightCells", "AuraCells", "AuraArea" }) do
        assert(loadfile("HelloLink/" .. file .. ".lua"))("HelloLink", ns)
    end
    ns.AuraArea.place(0, 0, 1, 3840, 1)
    runTimers()
    return ns.AuraArea
end
local function text(A) return (A.manifestText({ key = false })) end
local function has(str, part) return str:find(part, 1, true) ~= nil end

-- What the client sends: a unit's event to the frames that asked it for that unit, any other to all that asked it.
local function fire(event, ...)
    local unit, n = ..., 0
    for _, f in ipairs(frames) do
        if f.events[event] or f.unitEvents[event] ~= nil and f.unitEvents[event] == unit then
            n = n + 1
            f.OnEvent(f, event, ...)
        end
    end
    return n
end
-- A cast event: the cast's GUID and spell are secret, its bar id is not.
local function castEvent(event, unit, id)
    if event == "UNIT_SPELLCAST_INTERRUPTED" or event == "UNIT_SPELLCAST_CHANNEL_STOP" then
        return fire(event, unit, s(), s(), s(), id)
    end
    return fire(event, unit, s(), s(), id)
end

-- The new cells in order, by "unit value": read back from the manifest, whose order is the bars' own.
local function cellsOf(A)
    local by, n = {}, 0
    for unit, value in text(A):gmatch('"unit":"(%w+)","filter":"","value":"([%a ]+)"') do
        n = n + 1
        by[unit .. " " .. value] = bars[n]
    end
    return by, n
end
-- What a reader says of a cell, from its two levels (docs/specs/719.md, section 7; auras.rs THERE and NOT_THERE):
-- whatever the fill's length, the mean level is between the background's and the fill's.
local function reads(bar)
    local back, fill = bar.textures[1].level, bar.level
    local lo, hi = math.min(back, fill), math.max(back, fill)
    if hi <= 0.1 then return "false" end
    if lo > 0.1 and hi < 0.25 then return "null" end
    if back == 0.5 and fill == 1 then return "true" end
    return "mixed"
end

----------------------------------------------------------------------
-- Off by default: nothing new is made
----------------------------------------------------------------------
local A = load()
local plain = text(A)
check(#bars == 0 and not has(plain, '"value"'), "off by default: no new bar, no new cell in the manifest")
check(has(A.command("fight on"), "/reload") and _G.HelloLinkDB.auraArea.fight == true, "fight on: saved, from the next /reload")
check(text(A) == plain and #bars == 0, "fight on changes nothing before the /reload")
check(has(A.command("fight off"), "/reload") and _G.HelloLinkDB.auraArea.fight == nil, "fight off: saved")
check(has(A.command("fight"), "/hlink auras on"), "fight alone: the usage")

----------------------------------------------------------------------
-- On: the cells and the manifest
----------------------------------------------------------------------
local function on() return { auraArea = { fight = true } } end
here = { target = true, pet = true }
A = load(on())
local m = text(A)
local by, n = cellsOf(A)
check(n == 19 and #bars == 19, "19 cells: 6 of the target, 1 of the pet, 3 of each of 4 nameplates (" .. n .. ")")
check(has(m, '"state":"set"'), "every cell made")
check(m:sub(1, #plain - 2):gsub('^{"generation":%d+,', "") == plain:sub(1, -3):gsub('^{"generation":%d+,', ""),
    "the older cells keep their places and their text; the new ones come after them")
check(has(m, '{"unit":"target","filter":"","value":"cast","bar":"time"}'), "the manifest: the cast's progress")
check(has(m, '{"unit":"target","filter":"","value":"cast length","bar":"stacks","max":10000}'), "the cast's length in milliseconds")
check(has(m, '{"unit":"target","filter":"","value":"cast state","bar":"stacks","max":6}'), "the cast's state")
check(has(m, '{"unit":"target","filter":"","value":"health missing","bar":"stacks","max":5000}'), "the missing health in hit points")
check(has(m, '{"unit":"nameplate4","filter":"","value":"cast state","bar":"stacks","max":6}'), "the fourth nameplate")
local kinds = true
for bar in m:gmatch('"bar":"(%a+)"') do kinds = kinds and (bar == "time" or bar == "stacks") end
check(kinds, "only the two bars that the reader knows (auras.rs)")
local cast, length, state = by["target cast"], by["target cast length"], by["target cast state"]
local missing, most, fine = by["target health missing"], by["target health max"], by["target health fine"]
check(cast.w == 100 and cast.h == 2 and cast.points[1] == "TOPLEFT", "a new cell is placed like an old one")

----------------------------------------------------------------------
-- Health: straight from the client's call to the bar
----------------------------------------------------------------------
check(secrets[missing.value] == "missing target" and missing.hi == 5000 and reads(missing) == "true", "the target's missing health")
check(secrets[most.value] == "max target" and most.hi == 10000, "the target's maximum")
check(secrets[by["pet health missing"].value] == "missing pet", "the pet's missing health")
check(secrets[fine.value] == "percent target" and fine.hi == 1 and curveOf.type == 0 and #curveOf.points == 11,
    "the fine per cent goes through a straight-line curve of 11 points")
local zigzag = true
for k, p in ipairs(curveOf.points) do zigzag = zigzag and math.abs(p[1] - (k - 1) / 10) < 1e-9 and p[2] == (k - 1) % 2 end
check(zigzag, "the curve goes up and down once in each 20 per cent: no jump")
local calls = missing.calls
fire("UNIT_HEALTH", "target")
check(missing.calls == calls + 1 and by["pet health missing"].calls == 1, "a health event redraws its own unit only")
local other = cast.calls + length.calls + state.calls
fire("UNIT_HEALTH", "target")
check(cast.calls + length.calls + state.calls == other, "a health event does not touch the cast's cells")

----------------------------------------------------------------------
-- A cast: no cast, casting, finished
----------------------------------------------------------------------
check(reads(cast) == "false" and reads(length) == "false" and reads(state) == "true" and state.value == 0,
    "no cast: the progress is not there, and the state says 0")
inCombat = true
casts.target = { id = 41 }
castEvent("UNIT_SPELLCAST_START", "target", 41)
check(cast.timer == casts.target.object and reads(cast) == "true", "a cast starts in a fight: the client's own timer on the bar")
check(secrets[length.value] == "length target" and length.hi == 10 and reads(length) == "true", "its length, full at 10 s")
check(state.value == 1 and state.hi == 6, "the state says casting")
casts.target = { id = 41 }
castEvent("UNIT_SPELLCAST_DELAYED", "target", 41)
check(cast.timer == casts.target.object and state.value == 1, "a cast pushed back: the new time")
-- the end's two events come in either order
casts.target = nil
castEvent("UNIT_SPELLCAST_SUCCEEDED", "target", 41)
castEvent("UNIT_SPELLCAST_STOP", "target", 41)
check(state.value == 3 and reads(cast) == "false" and reads(length) == "false", "finished, then stop: finished")
local function castThen(...)
    casts.target = { id = 50 }
    castEvent("UNIT_SPELLCAST_START", "target", 50)
    casts.target = nil
    for _, e in ipairs({ ... }) do castEvent("UNIT_SPELLCAST_" .. e, "target", 50) end
    return state.value
end
check(castThen("STOP", "SUCCEEDED") == 3, "stop, then finished: finished")
check(castThen("STOP", "INTERRUPTED") == 4 and castThen("INTERRUPTED", "STOP") == 4, "interrupted, in either order")
check(castThen("FAILED", "INTERRUPTED") == 4 and castThen("INTERRUPTED", "FAILED") == 4, "interrupted wins over failed")
check(castThen("FAILED", "STOP") == 6, "failed")
check(castThen("SUCCEEDED", "FAILED") == 3, "a failure after the success: finished stands")
check(castThen("STOP") == 5, "a stop with no other word: ended, how is not known")

-- An instant spell of the same creature, and an older cast's late end, do not end this cast.
casts.target = { id = 60 }
castEvent("UNIT_SPELLCAST_START", "target", 60)
castEvent("UNIT_SPELLCAST_SUCCEEDED", "target", nil)
castEvent("UNIT_SPELLCAST_SUCCEEDED", "target", 61)
castEvent("UNIT_SPELLCAST_STOP", "target", 59)
castEvent("UNIT_SPELLCAST_INTERRUPTED", "target", nil)
check(state.value == 1 and reads(cast) == "true", "events of another cast or of no named cast leave this one")

-- A channel: its success comes at its start; its stop does not say why.
casts.target = { id = 70, channel = true }
castEvent("UNIT_SPELLCAST_CHANNEL_START", "target", 70)
castEvent("UNIT_SPELLCAST_SUCCEEDED", "target", 70)
check(state.value == 2 and cast.timer == casts.target.object, "a channel, and its success at its start does not end it")
casts.target = nil
castEvent("UNIT_SPELLCAST_CHANNEL_STOP", "target", 70)
check(state.value == 5 and reads(cast) == "false", "a channel's end: ended, how is not known")

-- A cast whose bar id is missing: its end is still seen, its result is not claimed.
casts.target = {}
castEvent("UNIT_SPELLCAST_START", "target", nil)
casts.target = nil
castEvent("UNIT_SPELLCAST_SUCCEEDED", "target", nil)
castEvent("UNIT_SPELLCAST_STOP", "target", nil)
check(state.value == 5, "no bar id: ended, how is not known")

----------------------------------------------------------------------
-- Not known is never "no cast"
----------------------------------------------------------------------
refuse.UnitCastingDuration = true
casts.target = { id = 80 }
castEvent("UNIT_SPELLCAST_START", "target", 80)
check(reads(cast) == "null" and reads(length) == "null" and reads(state) == "null", "a refused read: not known in all three")
refuse.UnitCastingDuration = nil
casts.target = nil
castEvent("UNIT_SPELLCAST_START", "target", 81)
check(reads(cast) == "null" and reads(state) == "null", "a start with no time from the client: not known")
refuse.UnitHealthMissing = true
fire("UNIT_HEALTH", "target")
check(reads(missing) == "null" and reads(most) == "true", "one refused health call: its own cell only")
refuse.UnitHealthMissing = nil
fire("UNIT_HEALTH", "target")
check(reads(missing) == "true", "the next answer brings it back")
local seen = _G.HelloLinkDB.auraArea.fightSeen
local refused = 0
for key, count in pairs(seen) do if key:find("refused", 1, true) then refused = refused + count end end
check(refused == 2 and seen["spell secret"] > 0 and not seen["spell plain"], "the saved counts: the refusals, and the secret spell ids")
check(seen["end by id"] > 0 and seen["end with no id"] > 0 and seen["end of another cast"] == 2,
    "and how often an end event named its cast")
casts.target = { id = 82, spell = 133 }
castEvent("UNIT_SPELLCAST_START", "target", 82)
check(seen["spell plain"] == 1, "a spell id that the client gives plain is counted apart")

----------------------------------------------------------------------
-- Units that come and go, in a fight
----------------------------------------------------------------------
casts.target = { id = 90 }
fire("PLAYER_TARGET_CHANGED")
check(state.value == 1 and cast.timer == casts.target.object, "a new target in the middle of a cast: casting")
casts.target = nil
fire("PLAYER_TARGET_CHANGED")
check(state.value == 0 and reads(state) == "true" and reads(cast) == "false", "a new target that casts nothing: 0, not the last one's end")
here.target = nil
fire("PLAYER_TARGET_CHANGED")
check(reads(state) == "false" and reads(cast) == "false" and reads(missing) == "false", "no target: every cell of it not there")
here.pet = nil
fire("UNIT_PET", "party1")
check(reads(by["pet health missing"]) == "true", "another's pet: nothing")
fire("UNIT_PET", "player")
check(reads(by["pet health missing"]) == "false", "the pet gone: not there")

local plate = by["nameplate2 cast state"]
check(reads(plate) == "false", "no second nameplate: not there")
here.nameplate2, casts.nameplate2 = true, { id = 7 }
fire("NAME_PLATE_UNIT_ADDED", "nameplate2")
check(plate.value == 1 and by["nameplate2 cast"].timer == casts.nameplate2.object, "a nameplate that comes in the middle of a cast")
casts.nameplate2 = nil
castEvent("UNIT_SPELLCAST_INTERRUPTED", "nameplate2", 7)
check(plate.value == 4 and reads(state) == "false", "its end is its own")
fire("NAME_PLATE_UNIT_REMOVED", "nameplate2")   -- the unit may still answer while its plate goes
check(reads(plate) == "false", "the nameplate gone: not there")
fire("NAME_PLATE_UNIT_ADDED", "nameplate9")
check(reads(plate) == "false", "a plate with no cells: nothing")

-- No work with no event: no frame script, no timer.
local quiet = #timers == 0
for _, f in ipairs(frames) do quiet = quiet and f.OnUpdate == nil end
local before = asked
check(quiet and asked == before, "no script runs each frame, and no timer waits")
inCombat = false

----------------------------------------------------------------------
-- A setup that fails: named in the manifest, the others work
----------------------------------------------------------------------
here, casts = { target = true, pet = true }, {}
refuse.UNIT_HEALTH = true
A = load(on())
m, by = text(A), cellsOf(A)
check(has(m, '"state":"partial"') and has(m, '"value":"health missing","bar":"stacks","max":5000,"failed":"events: '),
    "an event that the client refuses: partial, the health cells named")
check(has(m, '"value":"cast","bar":"time"}') and reads(by["target cast state"]) == "true", "the cast's cells still work")
refuse.UNIT_HEALTH = nil
refuseBars = true
A = load(on())
check(has(text(A), '"value":"cast","bar":"time","failed":"bar: '), "a bar that cannot be made: its cell named")
refuseBars = false

print(("%d checks, %d failed"):format(checks, fails))
if fails > 0 then os.exit(1) end
