-- A waypoint from outside (HelloLink/Way.lua, #799): what HelloLink takes from the slot file's `way` part, the
-- client's own user waypoint that it sets, the name on the screen, what clears it, and object 37's text.
-- The client here is a double of C_Map's user waypoint and C_SuperTrack, as the client's own code uses them.
-- Usage: lua5.1 tests/hellolink_way_test.lua
local fails, n = 0, 0
local function check(name, cond, detail)
  n = n + 1
  if not cond then fails = fails + 1 end
  print((cond and "PASS " or "FAIL ") .. name .. ((not cond and detail) and ("  -> " .. tostring(detail)) or ""))
end

SlashCmdList, C_Timer = {}, { After = function() end }
UIParent = {}

-- ---------------- the client ----------------
local now, pin, tracked, highest, inside, restriction, fighting, refuseMap = 100, nil, false, nil, false, {}, false, nil
local sets, clears = 0, 0
local listeners = {}
local function fire(event, ...)
  for _, f in ipairs(listeners) do if f.events[event] then f.scripts.OnEvent(f, event, ...) end end
end
function GetTime() return now end
function InCombatLockdown() return fighting end
function IsInInstance() return inside, inside and "party" or "none" end
Enum = { SuperTrackingType = { UserWaypoint = 1, Corpse = 2 } }
C_RestrictedActions = { GetAddOnRestrictionState = function(kind) return restriction[kind] or 0 end }
UiMapPoint = { CreateFromCoordinates = function(map, x, y) return { uiMapID = map, position = { x = x, y = y } } end }
local realMap = {
  CanSetUserWaypointOnMap = function(map) return map ~= 947 end,
  -- the client keeps a coordinate as a 32-bit number: not the very number that was given
  SetUserWaypoint = function(p)
    if refuseMap then return false end
    sets = sets + 1
    pin = { uiMapID = p.uiMapID, position = { x = p.position.x + 1e-8, y = p.position.y - 1e-8 } }
    fire("USER_WAYPOINT_UPDATED")
    return true
  end,
  ClearUserWaypoint = function() clears = clears + 1; pin = nil; fire("USER_WAYPOINT_UPDATED") end,
  HasUserWaypoint = function() return pin ~= nil end,
  GetUserWaypoint = function() return pin end,
}
C_Map = realMap
local function track(on)
  if tracked == on then return end
  tracked = on
  fire("SUPER_TRACKING_CHANGED")
end
C_SuperTrack = {
  SetSuperTrackedUserWaypoint = track,
  IsSuperTrackingUserWaypoint = function() return tracked end,
  GetHighestPrioritySuperTrackingType = function() return highest or tracked and 1 or nil end,
}
local label
function CreateFrame(kind)
  local f = { events = {}, scripts = {}, shown = true }
  function f:RegisterEvent(e) self.events[e] = true end
  function f:SetScript(s, fn) self.scripts[s] = fn end
  function f:Show() self.shown = true end
  function f:Hide() self.shown = false end
  function f:CreateFontString()
    local s = {}
    function s.SetText(_, t) f.text = t end
    function s.GetStringWidth() return 80 end
    return setmetatable(s, { __index = function() return function() end end })
  end
  if kind == "Button" then label = f else listeners[#listeners + 1] = f end
  return setmetatable(f, { __index = function() return function() end end })
end
local mapOpen
EventRegistry = { RegisterCallback = function(_, event, fn, owner)
  if event == "WorldMapOnShow" then mapOpen = function() fn(owner) end end
end }

-- ---------------- the add-on ----------------
local ns
local function load()
  listeners, label, mapOpen = {}, nil, nil
  ns = {}
  for _, file in ipairs({ "HelloLink", "Assist", "Way" }) do
    local chunk = loadfile("HelloLink/" .. file .. ".lua")
    if chunk then chunk("HelloLink", ns) end
  end
  ns.WayTake = ns.WayTake or function() end
  ns.WayText = ns.WayText or function() return "none" end
end
check("HelloLink has Way.lua", loadfile("HelloLink/Way.lua") ~= nil)
HelloLinkDB = {}
load()

dofile("tests/vectors/way_inbox.lua")
local V, T = HelloLink_Inbox, 1794516378
local seq = 12
-- a request like the vector's with the next number, changed by `f`, taken at `at`; object 37's text after it
local function ask(f, at, session)
  seq = seq + 1
  local w = {}
  for k, v in pairs(V.way) do w[k] = v end
  w.seq = seq
  if f then f(w) end
  ns.WayTake({ way = w }, session or 4711, at or T)
  return (ns.WayText())
end
local function text(state, why, s)
  return ('{"seq": %d, "state": "%s", "why": %s}'):format(s or seq, state, why and '"' .. why .. '"' or "null")
end
local function shown() return label ~= nil and label.shown end

-- 1. taken once
check("before a request there is no object 37", ns.WayText() == nil and select(2, ns.WayText()) == false)
ns.WayTake({ seq = 1, text = "" }, 4711, T)
ns.WayTake(nil, 4711, T)
ns.WayTake({ way = "no table" }, 4711, T)
check("a slot file with no request changes nothing", ns.WayText() == nil and pin == nil)
ns.WayTake(V, 4712, T)
check("a request of another session is left alone, with no answer", ns.WayText() == nil and pin == nil)
ns.WayTake(V, 4711, T)
check("the hand-made request sets the client's own waypoint: the map, x and y as parts of it", pin and pin.uiMapID == 1434
  and math.abs(pin.position.x - 0.21823) < 1e-6 and math.abs(pin.position.y - 0.07799) < 1e-6)
check("...the client's arrow points at it", tracked)
check("...its name is on the screen", shown() and label.text and label.text:find('Silverleaf "patch"', 1, true), label and label.text)
check("...and object 37 says so", ns.WayText() == text("shown", nil, 12), ns.WayText())
ns.WayTake(V, 4711, T + 60)
check("the same request at a later look is not taken again", sets == 1)

-- 2. a second request takes the place of the first
check("a new request replaces our own waypoint", ask(function(w) w.x = 50000; w.name = "a |cffff0000red|r camp" end) == text("shown")
  and sets == 2 and math.abs(pin.position.x - 0.5) < 1e-6)
check("a colour code in a name is not drawn", label and label.text and label.text:find("a ||cffff0000red||r camp", 1, true), label and label.text)

-- 3. the refusals; our own waypoint of before stays
local function refused(name, why, f, at)
  local before = pin
  local got = ask(f, at)
  check("refused, " .. why .. ": " .. name, got == text("refused", why) and pin == before, got)
end
refused("written more than 15 minutes ago", "old", nil, T + 901)
refused("written more than 5 s in the future", "old", nil, T - 6)
check("...and at 15 minutes it is taken", ask(nil, T + 900) == text("shown"))
refused("no name", "bad", function(w) w.name = nil end)
refused("a name of more than 60 bytes", "bad", function(w) w.name = ("n"):rep(61) end)
refused("a name of two lines", "bad", function(w) w.name = "a\nb" end)
refused("an x over 100000", "bad", function(w) w.x = 100001 end)
refused("a y that is no whole number", "bad", function(w) w.y = 0.5 end)
refused("no map", "bad", function(w) w.map = nil end)
refused("a map the client takes no waypoint on", "map", function(w) w.map = 947 end)
refuseMap = true
refused("the client does not set it", "map")
refuseMap = nil
inside = true
refused("in an instance", "restricted")
inside = false
restriction[4] = 2
refused("on a map with add-on restrictions", "restricted")
restriction[4] = nil
C_Map = {}
local got = ask()
check("refused, client: a client with no user waypoint", got == text("refused", "client"), got)
C_Map = realMap

-- 4. a click, and a request to clear
ask()
if label and label.scripts.OnClick then label.scripts.OnClick(label) end
check("a click on the name clears the waypoint, the arrow and the name", pin == nil and not tracked and not shown())
check("...and object 37 says cleared", ns.WayText() == text("cleared"), ns.WayText())
local s = ask() and seq
check("a request to clear clears our own", ask(function(w) w.clear = true; w.map, w.x, w.y, w.name = nil, nil, nil, nil end) == text("cleared")
  and pin == nil and not shown() and s == seq - 1)

-- 5. the player's own pin
realMap.SetUserWaypoint({ uiMapID = 1434, position = { x = 0.9, y = 0.9 } })
refused("the player's own pin is there", "own")
check("...a request to clear leaves the player's pin", ask(function(w) w.clear = true end) == text("cleared") and pin ~= nil)
realMap.ClearUserWaypoint()
ask()
realMap.SetUserWaypoint({ uiMapID = 1434, position = { x = 0.9, y = 0.9 } })
check("the player sets a pin of their own: ours is gone, theirs stays", ns.WayText() == text("cleared") and pin ~= nil and not shown())
realMap.ClearUserWaypoint()

-- 6. the arrival: the client's own frame may untrack before or after this add-on hears the event
ask()
fire("NAVIGATION_DESTINATION_REACHED", true)
check("a point on the client's own way there is not the arrival", ns.WayText() == text("shown") and pin ~= nil)
highest = 2
fire("NAVIGATION_DESTINATION_REACHED", false)
check("the arrival at the corpse is not the arrival at the waypoint", ns.WayText() == text("shown") and pin ~= nil)
highest = nil
fire("NAVIGATION_DESTINATION_REACHED", false)
check("the arrival clears it", ns.WayText() == text("arrived") and pin == nil and not shown(), ns.WayText())
ask()
now = now + 5
track(false)
fire("NAVIGATION_DESTINATION_REACHED", false)
check("...also when the client untracked it in the same frame", ns.WayText() == text("arrived") and pin == nil, ns.WayText())
ask()
track(false)
now = now + 5
fire("NAVIGATION_DESTINATION_REACHED", false)
check("a waypoint the player untracked earlier does not arrive with another goal", ns.WayText() == text("shown") and pin ~= nil)

-- 7. off in a fight and in a restricted area, on again after it
track(true)
fire("PLAYER_REGEN_DISABLED")
check("a fight: no arrow, no name, the pin stays on the map", not tracked and not shown() and pin ~= nil)
check("...object 37 says paused", ns.WayText() == text("paused"), ns.WayText())
fire("PLAYER_REGEN_ENABLED")
check("after the fight they are back", tracked and shown() and ns.WayText() == text("shown"))
track(false)
fire("PLAYER_REGEN_DISABLED"); fire("PLAYER_REGEN_ENABLED")
check("an arrow that the player turned off stays off after a fight", not tracked and shown())
track(true)
inside = true
fire("PLAYER_ENTERING_WORLD", false, false)
check("in an instance they are off", not tracked and not shown() and ns.WayText() == text("paused"))
inside = false
fire("PLAYER_ENTERING_WORLD", false, false)
check("...and back outside", tracked and shown())
restriction[1] = 1   -- `Activating`: during the event it is about to hold
fire("ADDON_RESTRICTION_STATE_CHANGED", 1, 1)
check("a restriction of add-ons turns them off", not tracked and not shown())
restriction[1] = nil
fire("ADDON_RESTRICTION_STATE_CHANGED", 1, 0)
check("...and its end on", tracked and shown())

-- 8. a /reload: the client keeps the waypoint, the saved data knows it as ours
local was = seq
load()
check("after a /reload nothing is said before the world is there", ns.WayText() == nil)
fire("PLAYER_ENTERING_WORLD", false, true)
check("after a /reload our own waypoint is known again: its name and its answer", shown() and ns.WayText() == text("shown", nil, was),
  ns.WayText())
load()
pin, tracked = nil, false
fire("PLAYER_ENTERING_WORLD", true, false)
check("a login with no waypoint: no name, no answer, and the saved one is dropped", not shown() and ns.WayText() == nil
  and HelloLinkDB.way == nil)

-- 9. opening the world map makes a look
local looks = 0
ns.MapLook = function() looks = looks + 1 end
if mapOpen then mapOpen() end
check("the world map opened: one look", looks == 1, looks)

print(("== %d checks, %d failed"):format(n, fails))
os.exit(fails == 0 and 0 or 1)
