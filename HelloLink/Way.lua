-- HelloLink / Way.lua
-- A waypoint from outside (#799; docs/STRIP.md, section 12): what HelloLink takes from the slot file's `way` part at a
-- look. The client draws it: its own user waypoint (the pin on the map) and its own tracking arrow. HelloLink adds the
-- name, a line at the top of the screen; a click on it clears the waypoint. Object 37 says what became of the request.
--
-- It sets a pin and nothing else: no key, no movement. The player's own pin is never replaced or removed. The client
-- keeps one user waypoint and does not say who set it, so it is ours while it stands where the saved one was set.
local _, ns = ...
ns = ns or {}

local BEFORE, AFTER = 900, 5   -- seconds: how old, and how far in the future, a request's t may be
local NEAR = 5e-4              -- parts of a map: the client keeps a coordinate as a 32-bit number
local MAX_NAME = 60
local RESTRICTIONS = 4         -- the client's kinds 1 to 4: encounter, challenge, PvP match, map (0, combat, has its own flag)

local way         -- our waypoint: { seq, map, x, y, name, resume }; the saved data keeps it over a /reload
local state       -- object 37: { seq, state, why }
local taken       -- the number of the last request taken
local fighting    -- between PLAYER_REGEN_DISABLED and PLAYER_REGEN_ENABLED
local busy        -- this file is changing the waypoint or the tracking now: the client's events of it are ours
local wasTracked, lostAt   -- the arrow pointed at the waypoint; when it stopped doing so
local label

-- A function of the client by its table's and its own name: its first answer, nil when it is not there or fails.
local function ask(space, name, ...)
    local t = _G[space]
    local f = type(t) == "table" and t[name]
    if type(f) ~= "function" then return nil end
    local ok, v = pcall(f, ...)
    if ok then return v end
end

local function tracking() return ask("C_SuperTrack", "IsSuperTrackingUserWaypoint") == true end

local function track(on)
    busy = true
    ask("C_SuperTrack", "SetSuperTrackedUserWaypoint", on)
    busy = nil
    wasTracked, lostAt = tracking(), nil
end

-- True while the client's user waypoint is the one this file set.
local function ours(w)
    if not w or ask("C_Map", "HasUserWaypoint") ~= true then return false end
    local ok, same = pcall(function()
        local p = _G.C_Map.GetUserWaypoint()
        return p.uiMapID == w.map and math.abs(p.position.x - w.x / 1e5) < NEAR and math.abs(p.position.y - w.y / 1e5) < NEAR
    end)
    return ok and same
end

local function restricted()
    if type(_G.IsInInstance) == "function" and _G.IsInInstance() then return true end
    for kind = 1, RESTRICTIONS do
        local s = ask("C_RestrictedActions", "GetAddOnRestrictionState", kind)
        if type(s) == "number" and s ~= 0 then return true end
    end
    return false
end

local function keep(w)
    way = w
    if type(_G.HelloLinkDB) == "table" then _G.HelloLinkDB.way = w end
end

local function answer(seq, name, why) state = { seq = seq, state = name, why = why } end

-- Our waypoint is over: `name` says how. The client's own is removed only while it is ours.
local function finish(name)
    local w = way
    if not w then return end
    keep(nil)
    if ours(w) then
        track(false)
        busy = true
        ask("C_Map", "ClearUserWaypoint")
        busy = nil
    end
    if label then label:Hide() end
    answer(w.seq, name)
end

local function draw()
    if not label then
        label = _G.CreateFrame("Button", nil, _G.UIParent)
        label:SetPoint("TOP", _G.UIParent, "TOP", 0, -100)
        label:SetFrameStrata("HIGH")
        label.name = label:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        label.name:SetPoint("CENTER")
        label:SetScript("OnClick", function() finish("cleared") end)
    end
    label.name:SetText("Waypoint: " .. way.name .. "  (click to clear)")
    label:SetSize(label.name:GetStringWidth() + 16, 22)
    label:Show()
end

-- The name and the arrow, on or off for a fight and a restricted area. The arrow comes back only when it was on.
local function refresh()
    if not way then return end
    local off = fighting or restricted()
    if off then
        if label then label:Hide() end
        if tracking() then
            way.resume = true
            track(false)
        end
    else
        draw()
        if way.resume then
            way.resume = nil
            track(true)
        end
    end
    answer(way.seq, off and "paused" or "shown")
end

-- Why the request `w` cannot be shown, or nil after it was set.
local function set(w, t)
    local whole, text = ns.Check.whole, ns.Check.text
    local name = text(w.name, MAX_NAME, 1)
    if not (name and whole(w.map, 1, 2 ^ 31) and whole(w.x, 0, 1e5) and whole(w.y, 0, 1e5)) then return "bad" end
    if t < -AFTER or t > BEFORE then return "old" end
    if type(ask("UiMapPoint", "CreateFromCoordinates", w.map, 0, 0)) ~= "table"
        or ask("C_Map", "HasUserWaypoint") == nil then return "client" end
    if restricted() then return "restricted" end
    if ask("C_Map", "HasUserWaypoint") == true and not ours(way) then return "own" end
    if ask("C_Map", "CanSetUserWaypointOnMap", w.map) ~= true then return "map" end
    busy = true
    local done = ask("C_Map", "SetUserWaypoint", ask("UiMapPoint", "CreateFromCoordinates", w.map, w.x / 1e5, w.y / 1e5))
    busy = nil
    if done ~= true then return "map" end
    keep({ seq = w.seq, map = w.map, x = w.x, y = w.y, name = name, resume = true })
end

-- Takes the slot file's `way` part: once, for this strip session only. `now` is the client's Unix time.
function ns.WayTake(inbox, session, now)
    local w = type(inbox) == "table" and inbox.way
    local whole = ns.Check.whole
    if type(w) ~= "table" or w.session ~= session or not whole(w.seq, 0, 2 ^ 53) or w.seq == taken then return end
    taken = w.seq
    if not whole(w.t, 0, 2 ^ 53) then return answer(w.seq, "refused", "bad") end
    if w.clear == true then
        finish("cleared")
        return answer(w.seq, "cleared")
    end
    local why = set(w, now - w.t)
    if why then return answer(w.seq, "refused", why) end
    refresh()
end

-- Object 37's text; false, which keeps the object absent, before the first request of this UI session.
function ns.WayText()
    if not state then return nil, false end
    return ('{"seq": %d, "state": "%s", "why": %s}'):format(state.seq, state.state,
        state.why and '"' .. state.why .. '"' or "null")
end

-- The client says it reached the goal it tracks. Its own frame may stop the tracking before this add-on hears of it,
-- so tracking that stopped at this very moment counts too.
local function arrived(onTheWay)
    if onTheWay or not ours(way) then return end
    local kinds = type(_G.Enum) == "table" and _G.Enum.SuperTrackingType
    local mine = tracking() and ask("C_SuperTrack", "GetHighestPrioritySuperTrackingType") == (kinds and kinds.UserWaypoint)
    if mine or lostAt == _G.GetTime() then finish("arrived") end
end

local EVENTS = {
    PLAYER_REGEN_DISABLED = function() fighting = true refresh() end,
    PLAYER_REGEN_ENABLED = function() fighting = false refresh() end,
    ADDON_RESTRICTION_STATE_CHANGED = refresh,
    PLAYER_ENTERING_WORLD = function()
        fighting = _G.InCombatLockdown() == true
        local saved = type(_G.HelloLinkDB) == "table" and _G.HelloLinkDB.way
        if not way and type(saved) == "table" then keep(ours(saved) and saved or nil) end
        wasTracked = tracking()
        refresh()
    end,
    -- the player moved or removed it; what is there now is the player's
    USER_WAYPOINT_UPDATED = function() if way and not busy and not ours(way) then finish("cleared") end end,
    SUPER_TRACKING_CHANGED = function()
        if busy then return end
        local on = tracking()
        if wasTracked and not on then lostAt = _G.GetTime() end
        wasTracked = on
    end,
    NAVIGATION_DESTINATION_REACHED = arrived,
}
local f = _G.CreateFrame("Frame")
for name in pairs(EVENTS) do pcall(f.RegisterEvent, f, name) end
f:SetScript("OnEvent", function(_, event, ...) EVENTS[event](...) end)

-- The world map opened: a request may wait in the slots (Strip.lua makes the look, with its limits)
if type(_G.EventRegistry) == "table" then
    pcall(_G.EventRegistry.RegisterCallback, _G.EventRegistry, "WorldMapOnShow", function() if ns.MapLook then ns.MapLook() end end, ns)
end
