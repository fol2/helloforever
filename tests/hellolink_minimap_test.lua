-- /hlink probe minimap (HelloLink/Minimap.lua, docs/SECRETS.md section 4.4): a grid of points over the
-- minimap, one a frame, in each of four units for a point (Minimap:UpdateMouseoverAtPoint), and what the
-- minimap's tooltip data says at once and one frame later (C_TooltipInfo.GetMinimapMouseover). A secret is
-- never compared or indexed; the counts and the hits go to HelloLinkDB.minimapProbe.
--   lua5.1 tests/hellolink_minimap_test.lua
local fails, checks = 0, 0
local function check(ok, what)
    checks = checks + 1
    if not ok then fails = fails + 1; print("FAIL " .. what) end
end

local function boom() error("a secret value was used") end
local function secretOf() return setmetatable({}, { __tostring = boom, __index = boom, __eq = boom, __lt = boom,
    __le = boom, __concat = boom, __len = boom, __call = boom, __unm = boom, __add = boom, __sub = boom,
    __mul = boom, __div = boom }) end
local SDATA, STEXT = secretOf(), secretOf()
local secrets = { [SDATA] = true, [STEXT] = true }
_G.issecretvalue = function(v) return secrets[v] == true end
_G.time = function() return 1794600000 end
local inCombat = false
_G.UnitAffectingCombat = function() return inCombat end
_G.GetCVar = function(name) return name == "rotateMinimap" and "0" or nil end

-- The minimap: 200 wide, its centre at (1000, 700), the scale 0.5. One herb at 40 right and 20 up of the
-- centre, 12 wide. The client takes a point in the unit `truth`; an answer comes `late` or at once.
local W, CX, CY, SCALE = 200, 1000, 700, 0.5
local truth, late, refuse, answer = "centre", false, nil, nil
local calls, mouse, nextMouse = 0, false, nil
local function overHerb(x, y)
    local dx, dy
    if truth == "centre" then dx, dy = x, y
    elseif truth == "ui" then dx, dy = x - CX, y - CY
    elseif truth == "cursor" then dx, dy = x / SCALE - CX, y / SCALE - CY
    else dx, dy = (x - 0.5) * W, (y - 0.5) * W end
    return math.abs(dx - 40) <= 6 and math.abs(dy - 20) <= 6
end
local methods = {
    GetWidth = function() return W end,
    GetEffectiveScale = function() return SCALE end,
    GetCenter = function() return CX, CY end,
    GetZoom = function() return 2 end,
    GetZoomLevels = function() return 6 end,
    UpdateMouseoverAtPoint = function(_, x, y)
        calls = calls + 1
        if refuse then error(refuse) end
        if late then nextMouse = overHerb(x, y) else mouse = overHerb(x, y) end
    end,
}
_G.Minimap = setmetatable({}, { __index = methods })   -- the client's methods sit on a metatable
_G.C_Minimap = {
    GetViewRadius = function() return 150 end,
    GetNumTrackingTypes = function() return 3 end,
    GetTrackingInfo = function(i)
        return ({ { name = "Find Herbs", active = true }, { name = "Mailbox", active = false } })[i]   -- 3: nil
    end,
}
_G.C_Map = {
    GetBestMapForUnit = function() return 1429 end,
    GetPlayerMapPosition = function() return { GetXY = function() return 0.5, 0.25 end } end,
}
_G.C_TooltipInfo = { GetMinimapMouseover = function()
    if not mouse then return end
    if answer then return answer end
    return { type = 21, lines = { { leftText = "Silverleaf" }, { leftText = STEXT }, { rightText = "x" } } }
end }

local frame
_G.CreateFrame = function()
    frame = {}
    function frame:SetScript(_, fn) self.onUpdate = fn end
    return frame
end

local function load()
    local ns = {}
    assert(loadfile("HelloLink/Paint.lua"))("HelloLink", ns)   -- the shared probe helpers (ns.ProbeKit)
    assert(loadfile("HelloLink/Minimap.lua"))("HelloLink", ns)
    return ns
end
-- One frame of the client: a late answer comes first, then the add-on's update.
local function tick()
    if nextMouse ~= nil then mouse, nextMouse = nextMouse, nil end
    frame.onUpdate(frame, 0.016)
end
local said
local function run(ns)
    said, calls, mouse, nextMouse = nil, 0, false, nil
    local reply = ns.ProbeMinimap(function(text) said = text end)
    local frames, most = 0, 0
    while frame and frame.onUpdate and frames < 5000 do
        local before = calls
        tick()
        frames, most = frames + 1, math.max(most, calls - before)
    end
    return reply, frames, most, _G.HelloLinkDB and _G.HelloLinkDB.minimapProbe
end
local UNITS = { "centre", "ui", "cursor", "part" }

-- The answer comes at once, the point counts from the centre.
_G.HelloLinkDB = nil
local ns = load()
local reply, frames, most, db = run(ns)
check(type(reply) == "string" and reply:find("probe minimap", 1, true) ~= nil, "the command's reply names the probe")
check(frames < 5000 and frame.onUpdate == nil, "the scan ends by itself")
check(most == 1, "one point a frame")
check(type(said) == "string" and said:find("/reload", 1, true) ~= nil, "the end is said, with /reload")
local asked = db.results["centre, now, out"].asked
check(asked > 150 and calls == 4 * asked, "each unit asks the same points, a circle of the grid")
for _, u in ipairs(UNITS) do
    local now, after = db.results[u .. ", now, out"], db.results[u .. ", after, out"]
    check(now and after and now.asked == asked and after.asked == asked, u .. ": each point read at once and a frame later")
end
local r = db.results["centre, now, out"]
check(r.data >= 1 and r.data + r.nothing == asked and #r.hits == r.data, "the herb's points are hits, the others nothing")
local hit = r.hits[1]
check(math.abs(hit[1] - 0.4) <= 0.07 and math.abs(hit[2] - 0.2) <= 0.07,
    "a hit's place is a part of the minimap's radius, right and up")
check(hit[3] == "Silverleaf | secret", "a hit's text: the plain line, a secret line by its name only")
for _, u in ipairs({ "ui", "cursor", "part" }) do
    check(db.results[u .. ", now, out"].data == 0, u .. ": no hit in a unit that the client does not take")
end
check(db.at == 1794600000 and db.radius == 150 and db.zoom == 2 and db.zoomLevels == 6 and db.width == W
    and db.scale == SCALE and db.rotate == "0", "the time, the view radius, the zoom, the size and the rotation are saved")
check(db.map == 1429 and db.x == 0.5 and db.y == 0.25, "the player's map point is saved")
check(#db.tracking == 1 and db.tracking[1] == "Find Herbs" and db.trackingTypes == 3, "the active tracking is saved by name")

-- Each other unit, when the client takes that one.
for _, u in ipairs({ "ui", "cursor", "part" }) do
    truth = u
    local _, _, _, d = run(ns)
    check(d.results[u .. ", now, out"].data >= 1, u .. ": the herb is found when the client takes this unit")
end
truth = "centre"

-- An answer one frame late is found by the second read, at the point that asked for it.
late = true
_, _, _, db = run(ns)
r = db.results["centre, after, out"]
check(r.data >= 1 and math.abs(r.hits[1][1] - 0.4) <= 0.07 and math.abs(r.hits[1][2] - 0.2) <= 0.07,
    "a late answer belongs to the point before")
late = false

-- In combat, the data itself secret: counted, never opened.
inCombat, answer = true, SDATA
_, _, _, db = run(ns)
r = db.results["centre, now, in"]
check(r.secret >= 1 and r.data == 0 and #r.hits == 0, "secret data is counted by state and never opened")
answer = { type = 21, lines = STEXT }
_, _, _, db = run(ns)
check(db.results["centre, now, in"].hits[1][3] == "secret lines", "secret lines are never indexed")
inCombat, answer = false, nil

-- The client refuses the call: counted with its text, the scan still ends.
refuse = "Minimap: restricted"
_, frames, _, db = run(ns)
r = db.results["centre, now, out"]
check(frames < 5000 and r.failed == asked and r.error:find("restricted", 1, true) ~= nil, "a refusal is counted with its text")
refuse = nil

-- A second command during a scan starts again; no two scans run beside each other.
ns.ProbeMinimap(function() end)
tick()
_, _, most, db = run(ns)
check(most == 1 and db.results["centre, now, out"].asked == asked, "a second command starts the scan again")

-- A mark list is bounded: a client that answers everywhere does not fill the saved file.
mouse = true
local real = methods.UpdateMouseoverAtPoint
methods.UpdateMouseoverAtPoint = function() calls = calls + 1; mouse = true end
_, _, _, db = run(ns)
r = db.results["centre, now, out"]
check(r.data == asked and #r.hits == 60, "at most 60 hits a unit are kept, all are counted")
methods.UpdateMouseoverAtPoint = real

-- A client with no such call says so and starts nothing.
methods.UpdateMouseoverAtPoint = nil
frame = nil
reply = load().ProbeMinimap(function() end)
check(reply:find("no Minimap:UpdateMouseoverAtPoint", 1, true) ~= nil and frame == nil, "no such call: the reply says so")

print(("== %d checks, %d failed"):format(checks, fails))
os.exit(fails == 0 and 0 or 1)
