-- /hlink probe aura (HelloLink/Aura.lua, docs/SECRETS.md section 4.1): the client's own aura container,
-- made by HelloLink. One container for the target (your debuffs) and one for the player (buffs); in each,
-- a slot for the first aura and, with a spell id given at `on`, a slot for that spell. Each slot's button
-- gets an icon, a bar for the time left and a bar for the stacks; the client fills them. The addon only
-- asks whether each button is shown and what kind its bar's value is, counted by combat state in
-- HelloLinkDB.auraProbe. A secret is never compared, indexed or used in arithmetic.
--   lua5.1 tests/hellolink_aura_test.lua
local fails, checks = 0, 0
local function check(ok, what)
    checks = checks + 1
    if not ok then fails = fails + 1; print("FAIL " .. what) end
end

local function boom() error("a secret value was used") end
local function secretOf() return setmetatable({}, { __tostring = boom, __index = boom, __eq = boom, __lt = boom,
    __le = boom, __concat = boom, __len = boom, __call = boom, __unm = boom, __add = boom, __sub = boom,
    __mul = boom, __div = boom }) end
local SSHOWN, SVALUE = secretOf(), secretOf()
local secrets = { [SSHOWN] = true, [SVALUE] = true }
local asked = {}   -- value -> times issecretvalue was asked about it (the guard before any test of a read)
_G.issecretvalue = function(v)
    asked[v] = (asked[v] or 0) + 1
    return secrets[v] == true
end
-- The client's timer direction for a bar (SimpleStatusBarConstantsDocumentation.lua).
_G.Enum = { StatusBarTimerDirection = { ElapsedTime = 0, RemainingTime = 1 } }
local realRawequal, secretCompares = rawequal, 0
_G.rawequal = function(a, b)
    if secrets[a] or secrets[b] then secretCompares = secretCompares + 1 end
    return realRawequal(a, b)
end
_G.time = function() return 1794600000 end
_G.GetPhysicalScreenSize = function() return 1366, 768 end   -- one unit, one pixel
_G.UIParent = { GetEffectiveScale = function() return 1 end }

-- Widgets that record what they were given.
local made = { containers = {}, buttons = {}, bars = {}, texts = {} }
local noContainer = false     -- the client has no CustomAuraContainerTemplate
local refuseIcon = false      -- SetIcon raises
local refuseBars = false      -- CreateFrame("StatusBar") raises
local shownValue = true       -- what a button's IsShown gives (true, false, or a secret)
local deniedInCombat = false  -- IsShown raises (tainted access denied)
local function base(kind, parent)
    local f = { kind = kind, parent = parent, shown = false, points = {}, events = {} }
    function f:CreateTexture()
        local t = { parent = f }
        function t:SetAllPoints() end
        function t:SetColorTexture() end
        return t
    end
    function f:CreateFontString()
        local s = {}
        function s:SetPoint() end
        function s:SetText(v) self.text = v end
        made.texts[#made.texts + 1] = s
        return s
    end
    function f:SetSize(w, h) self.w, self.h = w, h end
    function f:SetPoint(...) self.points[#self.points + 1] = { ... } end
    function f:SetAllPoints() end
    function f:SetFrameStrata() end
    function f:SetStatusBarTexture() end
    function f:SetStatusBarColor() end
    function f:SetScript(name, fn) self[name] = fn end
    function f:RegisterEvent(e) self.events[e] = true end
    function f:UnregisterEvent(e) self.events[e] = nil end
    function f:Show() self.shown = true end
    function f:Hide() self.shown = false end
    function f:GetValue() return SVALUE end
    function f:IsShown()
        if deniedInCombat then error("tainted access denied") end
        return shownValue
    end
    return f
end
_G.CreateFrame = function(kind, _, parent, template)
    if kind == "AuraContainer" then
        if noContainer or template ~= "CustomAuraContainerTemplate" then error("Couldn't find inherited node") end
        local c = base(kind, parent)
        c.slots, c.refreshed = {}, 0
        function c:SetUnit(u) self.unit = u end
        function c:UpdateAllAuras() self.refreshed = self.refreshed + 1 end
        function c:AddAuraSlot(key, filterString, options)
            local b = base("AuraButton", self)
            b.key, b.filterString, b.options = key, filterString, options
            function b:SetIcon(t)
                if refuseIcon then error("bad object") end
                self.icon = t
            end
            function b:SetDurationBar(bar, opt) self.durationBar, self.durationOptions = bar, opt end
            function b:SetApplicationBar(bar, opt) self.stackBar, self.stackOptions = bar, opt end
            self.slots[key] = b
            made.buttons[#made.buttons + 1] = b
            return b
        end
        made.containers[#made.containers + 1] = c
        return c
    end
    if kind == "StatusBar" and refuseBars then error("StatusBar refused") end
    local f = base(kind, parent)
    if kind == "StatusBar" then made.bars[#made.bars + 1] = f end
    if kind == "Frame" and not made.clip then made.clip = f end
    return f
end

local inCombat = false
_G.UnitAffectingCombat = function() return inCombat end

_G.HelloLinkDB = nil
local ns = {}
assert(loadfile("HelloLink/Paint.lua"))("HelloLink", ns)   -- the shared probe helpers (ns.ProbeKit)
assert(loadfile("HelloLink/Aura.lua"))("HelloLink", ns)
check(type(ns.ProbeAura) == "function", "Aura.lua gives ns.ProbeAura")

check(ns.ProbeAura("maybe"):find("/hlink probe aura on", 1, true) ~= nil and made.clip == nil,
    "an unknown word gives the usage and builds nothing")

-- On with two spell ids: one container per unit, each with an any slot and a spell slot.
local reply = ns.ProbeAura("on 1130 13165")
check(type(reply) == "string" and reply:find("probe aura: on", 1, true) ~= nil, "on: the reply says on")
check(made.clip and made.clip.shown, "on: a shown window")
check(#made.containers == 2, "two containers")
local target, player = made.containers[1], made.containers[2]
check(target.unit == "target" and player.unit == "player", "the first is the target's, the second the player's")
check(target.parent == made.clip and player.parent == made.clip, "both containers are in the window")
check(target.slots.any and target.slots.any.filterString == "HARMFUL|PLAYER" and target.slots.any.options == nil,
    "the target's any slot: your debuffs, no spell filter")
check(player.slots.any and player.slots.any.filterString == "HELPFUL", "the player's any slot: buffs")
local ts, ps = target.slots.spell, player.slots.spell
check(ts and ts.filterString == "HARMFUL" and ts.options.candidateFilters.includeSpellIDs[1130] == true,
    "the target's spell slot admits the first id")
check(ps and ps.filterString == "HELPFUL" and ps.options.candidateFilters.includeSpellIDs[13165] == true,
    "the player's spell slot admits the second id")

-- Each button: an icon, a duration bar and a stack bar, the bars its own children.
local whole = 0
for _, b in ipairs(made.buttons) do
    if b.icon and b.icon.parent == b and b.durationBar and b.durationBar.parent == b and b.stackBar
        and b.stackBar.parent == b and b.stackOptions and b.stackOptions.maxApplications == 5 then
        whole = whole + 1
    end
end
check(whole == 4, "four buttons, each with its icon and two bars as its own children (" .. whole .. ")")
local falling = 0
for _, b in ipairs(made.buttons) do
    if b.durationOptions and b.durationOptions.direction == 1 then falling = falling + 1 end
end
check(falling == 4, "each duration bar shows the time left (RemainingTime), not the time gone (" .. falling .. ")")
check(#made.buttons[1].points > 0 and made.buttons[1].w == 32, "a button is placed and sized")

-- The target changes: the target's container is refreshed (the container does not follow it itself).
check(made.clip.events.PLAYER_TARGET_CHANGED, "the window listens for target changes")
made.clip.OnEvent(made.clip, "PLAYER_TARGET_CHANGED")
check(target.refreshed == 1 and player.refreshed == 0, "a target change refreshes the target's container only")

-- Updates: shown and the bar's value kind, by slot and combat state.
local function tick() made.clip.OnUpdate(made.clip, 0.25) end
tick()
local r = HelloLinkDB.auraProbe.results
check(r["shown target any, out"] and r["shown target any, out"].drawn == 1, "a shown button is counted shown")
check(r["duration target any, out"] and r["duration target any, out"].reads.secret == 1,
    "the duration bar's secret value is counted by kind")
shownValue = false
tick()
check(r["shown player spell, out"].empty == 1, "a hidden button is counted hidden")
inCombat, shownValue = true, SSHOWN
local askedBefore = asked[SSHOWN] or 0
tick()
-- A secret is a table here, so a test of its truth would count it shown: drawn 0 proves the guard held.
check(r["shown target any, in"] and r["shown target any, in"].reads.secret == 1
    and r["shown target any, in"].drawn == 0 and r["shown target any, in"].empty == 0,
    "a secret shown is counted as secret, neither shown nor hidden")
check((asked[SSHOWN] or 0) - askedBefore == 4, "each of the four reads asked issecretvalue before any test of it ("
    .. ((asked[SSHOWN] or 0) - askedBefore) .. ")")
deniedInCombat = true
tick()
check(r["shown target any, in"].failed == 1 and r["shown target any, in"].error:find("denied", 1, true),
    "a denied read is counted with its text")
check(HelloLinkDB.auraProbe.at == 1794600000 and HelloLinkDB.auraProbe.spells[1] == 1130
    and HelloLinkDB.auraProbe.spells[2] == 13165, "the run's time and spell ids are saved")

-- Each setup step is counted on its own.
check(r["setup target any, icon, out"] and r["setup target any, icon, out"].ok == 1, "setup steps are counted")

check(ns.ProbeAura("off"):find("off", 1, true) ~= nil and not made.clip.shown and made.clip.OnUpdate == nil,
    "off hides the window and stops the updates")
check(not made.clip.events.PLAYER_TARGET_CHANGED, "off stops listening for target changes, so the counts stay")
ns.ProbeAura("on")
check(made.clip.events.PLAYER_TARGET_CHANGED and made.clip.OnUpdate ~= nil and #made.containers == 2,
    "on again listens and updates again, with the same containers")
ns.ProbeAura("off")

-- No spell id: only the any slots. A refused icon: counted, the bars still set.
made = { containers = {}, buttons = {}, bars = {}, texts = {} }
refuseIcon, deniedInCombat, inCombat, shownValue = true, false, false, true
local ns2 = {}
assert(loadfile("HelloLink/Paint.lua"))("HelloLink", ns2)
assert(loadfile("HelloLink/Aura.lua"))("HelloLink", ns2)
ns2.ProbeAura("on")
check(#made.buttons == 2 and made.containers[1].slots.spell == nil, "no id: only the two any slots")
r = HelloLinkDB.auraProbe.results
check(r["setup target any, icon, out"] and r["setup target any, icon, out"].failed == 1, "a refused icon is counted")
check(made.buttons[1].durationBar and made.buttons[1].stackBar, "after a refused icon the bars are still set")

-- Refused bars: each counted, the probe goes on (both buttons, the updates still run).
made = { containers = {}, buttons = {}, bars = {}, texts = {} }
refuseIcon, refuseBars = false, true
local ns4 = {}
assert(loadfile("HelloLink/Paint.lua"))("HelloLink", ns4)
assert(loadfile("HelloLink/Aura.lua"))("HelloLink", ns4)
local okOn = pcall(ns4.ProbeAura, "on")
r = HelloLinkDB.auraProbe.results
check(okOn and #made.buttons == 2, "refused bars do not stop the probe: both buttons are made")
check(r["setup player any, duration bar, out"] and r["setup player any, duration bar, out"].failed == 1
    and r["setup player any, stack bar, out"] and r["setup player any, stack bar, out"].failed == 1,
    "each refused bar is counted")
local okTick = pcall(made.clip.OnUpdate, made.clip, 0.25)
check(okTick and r["shown player any, out"] and r["shown player any, out"].drawn == 1,
    "the updates run with no duration bar")
refuseBars = false

-- A client with no custom container: the reply names it; nothing else is built.
made = { containers = {}, buttons = {}, bars = {}, texts = {} }
noContainer = true
local ns3 = {}
assert(loadfile("HelloLink/Paint.lua"))("HelloLink", ns3)
assert(loadfile("HelloLink/Aura.lua"))("HelloLink", ns3)
reply = ns3.ProbeAura("on")
check(reply:find("CustomAuraContainerTemplate", 1, true) ~= nil and #made.buttons == 0,
    "no custom container: the reply names it")
made.clip.OnUpdate(made.clip, 0.25)
check(true, "an update with no container does not fail")

check(secretCompares == 0, "no secret is ever compared, even with rawequal (" .. secretCompares .. ")")

print(("== %d checks, %d failed"):format(checks, fails))
os.exit(fails == 0 and 0 or 1)
