-- /hlink probe where (HelloLink/Where.lua, docs/SECRETS.md section 4.4): a map frame that the client
-- fills (UnitPositionFrame) with a pin for the player, the target and each nameplate, zoomed and kept
-- centred on the player inside a clipped window; and the nearest creature (the target's id) and the
-- nearest object (an id given at `on`) by ClosestUnitPosition and ClosestGameObjectPosition, handed
-- straight to font strings. A secret is never compared, indexed or used in arithmetic; each call is
-- counted on its own by combat state in HelloLinkDB.whereProbe.
--   lua5.1 tests/hellolink_where_test.lua
local fails, checks = 0, 0
local function check(ok, what)
    checks = checks + 1
    if not ok then fails = fails + 1; print("FAIL " .. what) end
end

local function boom() error("a secret value was used") end
local function secretOf() return setmetatable({}, { __tostring = boom, __index = boom, __eq = boom, __lt = boom,
    __le = boom, __concat = boom, __len = boom, __call = boom, __unm = boom, __add = boom, __sub = boom,
    __mul = boom, __div = boom }) end
local SX, SY, SD, SPOS, SGUID = secretOf(), secretOf(), secretOf(), secretOf(), secretOf()
local secrets = { [SX] = true, [SY] = true, [SD] = true, [SPOS] = true, [SGUID] = true }
_G.issecretvalue = function(v) return secrets[v] == true end
-- rawequal passes no metamethod, so a guard counts each compare that touches a secret (the client may refuse it).
local realRawequal, secretCompares = rawequal, 0
_G.rawequal = function(a, b)
    if secrets[a] or secrets[b] then secretCompares = secretCompares + 1 end
    return realRawequal(a, b)
end
_G.time = function() return 1794600000 end
_G.GetPhysicalScreenSize = function() return 1366, 768 end   -- one unit, one pixel
_G.UIParent = { GetEffectiveScale = function() return 1 end }

-- Widgets that record what they were given (a secret is kept by reference, never looked at).
local made = { texts = {}, frames = {} }
local refusePin = {}        -- unit token -> an error AddUnit raises for it
local noPositionFrame = false
local function base(kind)
    local f = { kind = kind, shown = false, points = {} }
    function f:CreateTexture()
        local t = {}
        function t:SetAllPoints() end
        function t:SetColorTexture() end
        return t
    end
    function f:CreateFontString()
        local s = { text = nil, sets = 0 }
        function s:SetPoint() end
        function s:SetText(v) self.text = v; self.sets = self.sets + 1 end
        made.texts[#made.texts + 1] = s
        return s
    end
    function f:SetSize(w, h) self.w, self.h = w, h end
    function f:SetPoint(...) self.points[#self.points + 1] = { ... } end
    function f:ClearAllPoints() self.points = {} end
    function f:SetFrameStrata() end
    function f:SetClipsChildren(c) self.clips = c end
    function f:SetScript(_, fn) self.onUpdate = fn end
    function f:Show() self.shown = true end
    function f:Hide() self.shown = false end
    return f
end
_G.CreateFrame = function(kind, _, parent)
    if kind == "UnitPositionFrame" then
        if noPositionFrame then error("Unknown frame type 'UnitPositionFrame'") end
        local m = base(kind)
        m.parent, m.added, m.cleared, m.finalized = parent, {}, 0, 0
        function m:SetUiMapID(id) self.mapID = id end
        function m:ClearUnits() self.cleared = self.cleared + 1; self.added = {} end
        function m:AddUnit(u, asset, w, h, r, g, b, a, sub, facing)
            if refusePin[u] then error(refusePin[u]) end
            self.added[#self.added + 1] = { unit = u, asset = asset, w = w, h = h, facing = facing }
        end
        function m:FinalizeUnits() self.finalized = self.finalized + 1 end
        made.map = m
        return m
    end
    local f = base(kind)
    if not made.clip then made.clip = f end
    made.frames[#made.frames + 1] = f
    return f
end

-- The game: the player, a target and nameplate1 are there; nameplate2 is not, nameplate3's presence is
-- secret. The map position is plain until `secretPosition`.
local here = { player = true, target = true, nameplate1 = true, nameplate2 = false, nameplate3 = SGUID }
_G.UnitExists = function(u) return here[u] end
local inCombat = false
_G.UnitAffectingCombat = function() return inCombat end
local guid = "Creature-0-1465-0-2105-1234-00ABCDEF"   -- type-0-server-instance-zone-npc-spawn
_G.UnitGUID = function(u) if u == "target" then return guid end end
local secretPosition = false
_G.C_Map = {
    GetBestMapForUnit = function() return 1429 end,
    GetPlayerMapPosition = function(map, u)
        if secretPosition then return SPOS end
        return { GetXY = function() return 0.5, 0.25 end }
    end,
}
local askedUnit, askedObject, nothing = {}, {}, false
_G.ClosestUnitPosition = function(id) askedUnit[#askedUnit + 1] = id; if nothing then return end; return SX, SY, SD end
_G.ClosestGameObjectPosition = function(id) askedObject[#askedObject + 1] = id; return SX, SY, SD end

_G.HelloLinkDB = nil
local ns = {}
assert(loadfile("HelloLink/Paint.lua"))("HelloLink", ns)   -- the shared probe helpers (ns.ProbeKit)
assert(loadfile("HelloLink/Where.lua"))("HelloLink", ns)
check(type(ns.ProbeWhere) == "function", "Where.lua gives ns.ProbeWhere")

-- A word that is not on or off changes nothing.
check(ns.ProbeWhere("maybe"):find("/hlink probe where on", 1, true) ~= nil and made.clip == nil,
    "an unknown word gives the usage and builds nothing")

-- On, with an object id: a clipped window, the map frame in it, the player's map set.
local reply = ns.ProbeWhere("on 1617")
check(made.clip ~= nil and made.clip.clips == true and made.clip.shown, "on: a shown window that clips its children")
check(made.map ~= nil and made.map.parent == made.clip, "on: the map frame is made inside the window")
check(type(reply) == "string" and reply:find("probe where: on", 1, true) ~= nil, "on: the reply says on")
local function tick() made.clip.onUpdate(made.clip, 0.25) end
tick()
check(made.map.mapID == 1429, "the map frame shows the player's map")
check(made.map.cleared == 1 and made.map.finalized == 1, "each update clears the pins, then finalizes them")
local units = {}
for _, p in ipairs(made.map.added) do units[p.unit] = p end
check(units.player and units.target and units.nameplate1, "pins for the player, the target and a nameplate that is there")
check(not units.nameplate2 and not units.nameplate3, "no pin for a nameplate that is not there, or whose presence is secret")
check(units.nameplate1 and units.nameplate1.facing == true, "a pin shows its facing")

-- The map frame is ZOOM x the window and placed so that the player's point is the window's centre.
local m, c = made.map, made.clip
local px, py = m.points[#m.points][4], m.points[#m.points][5]
check(m.w == c.w * 16 and m.h == c.h * 16, "the map frame is 16 times the window")
check(px == c.w / 2 - 0.5 * m.w and py == -(c.h / 2 - 0.25 * m.h), "the player's map point sits at the window's centre")

-- The nearest creature: the target's id from its plain GUID; the nearest object: the id given at on.
check(askedUnit[#askedUnit] == 1234 and askedObject[#askedObject] == 1617, "the nearest calls get the target's id and the object id")
local handed = 0
for _, s in ipairs(made.texts) do
    if realRawequal(s.text, SX) or realRawequal(s.text, SY) or realRawequal(s.text, SD) then handed = handed + 1 end
end
check(handed == 6, "both calls' x, y and distance go straight to their texts (six)")

-- In combat: the GUID is secret (the last plain id is kept), the position is secret (the map stays),
-- the target's pin is refused (counted, the nameplate still gets its pin), a nearest call gives nothing.
inCombat, guid, secretPosition, nothing = true, SGUID, true, true
refusePin.target = "AddUnit: the unit is restricted"
local before = #m.points
tick()
units = {}
for _, p in ipairs(m.added) do units[p.unit] = p end
check(askedUnit[#askedUnit] == 1234, "a secret GUID keeps the last plain id")
check(#m.points == before, "a secret map position leaves the map frame where it was")
check(not units.target and units.player and units.nameplate1, "a refused pin is skipped; the others are added")
local r = HelloLinkDB.whereProbe.results
check(r["pin target, in"] and r["pin target, in"].failed == 1 and r["pin target, in"].error:find("restricted", 1, true),
    "the refusal is counted with its text, in combat")
check(r["pin nameplate, in"] and r["pin nameplate, in"].ok == 1, "the nameplate's pin is counted, in combat")
check(r["map position, in"] and r["map position, in"].reads.secret == 1, "the secret position is counted as secret")
check(r["map position, out"] and r["map position, out"].reads.number == 1 and r["map position, out"].ok == 1,
    "the plain position was counted out of combat, and its placing as ok")
check(r["nearest creature, in"] and r["nearest creature, in"].empty == 1, "a nearest call with nothing is counted empty")
check(r["nearest creature, out"] and r["nearest creature, out"].drawn == 1, "out of combat it was drawn")
check(r["nearest object, in"] and r["nearest object, in"].drawn == 1, "the object's call drew in combat")
check(HelloLinkDB.whereProbe.at == 1794600000 and HelloLinkDB.whereProbe.object == 1617, "the run's time and object id are saved")

-- Off: hidden, no more updates.
check(ns.ProbeWhere("off"):find("off", 1, true) ~= nil and not made.clip.shown and made.clip.onUpdate == nil,
    "off hides the window and stops the updates")

-- A client with no UnitPositionFrame: the reply says so; the nearest texts still run.
made = { texts = {}, frames = {} }
noPositionFrame = true
local ns2 = {}
assert(loadfile("HelloLink/Paint.lua"))("HelloLink", ns2)
assert(loadfile("HelloLink/Where.lua"))("HelloLink", ns2)
reply = ns2.ProbeWhere("on")
check(reply:find("UnitPositionFrame", 1, true) ~= nil and made.map == nil, "no UnitPositionFrame: the reply names it")
inCombat, guid, nothing = false, "Creature-0-1465-0-2105-99-00", false
made.clip.onUpdate(made.clip, 0.25)
check(askedUnit[#askedUnit] == 99, "with no map frame the nearest creature still runs")

check(secretCompares == 0, "no secret is ever compared, even with rawequal (" .. secretCompares .. ")")

print(("== %d checks, %d failed"):format(checks, fails))
os.exit(fails == 0 and 0 or 1)
