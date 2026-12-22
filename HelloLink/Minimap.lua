-- /hlink probe minimap (docs/SECRETS.md section 4.4, #794): do the marks that the client draws on the
-- minimap answer an add-on by point? Minimap:UpdateMouseoverAtPoint(x, y) asks for one point and
-- C_TooltipInfo.GetMinimapMouseover() gives the tooltip's data there: a mark's name, and the point is its
-- place. The client's documentation does not say the point's unit, so a grid over the minimap is asked in
-- each of four units, one point a frame. The answer is read at once and again one frame later, in case the
-- client answers late. The addon never compares or indexes a value that may be secret. All goes to
-- HelloLinkDB.minimapProbe (/reload writes it); plan/01 section 43 reads it beside a picture.
local _, ns = ...
ns = ns or {}
local K = ns.ProbeKit

local GRID, HITS = 21, 60   -- points across the minimap (closer than a mark is wide); the hits kept for each unit
-- A point (dx, dy) in UI units from the minimap's centre, right and up, as each unit has it. `centre` is
-- what the client's own code gives Minimap:PingLocation, `cursor` what GetCursorPosition gives.
local UNITS = {
    { "centre", function(dx, dy) return dx, dy end },
    { "ui", function(dx, dy, m) return m.x + dx, m.y + dy end },
    { "cursor", function(dx, dy, m) return (m.x + dx) * m.scale, (m.y + dy) * m.scale end },
    { "part", function(dx, dy, m) return 0.5 + dx / m.width, 0.5 + dy / m.width end },
}

local frame

-- The tooltip's lines as text, a secret by its name only.
local function text(data)
    if type(data) ~= "table" then return K.kind(data) end
    local lines = data.lines
    if K.secret(lines) then return "secret lines" end
    if type(lines) ~= "table" then return "no lines" end
    local out = {}
    for _, line in ipairs(lines) do
        local left = "secret"
        if not K.secret(line) then left = type(line) == "table" and line.leftText or nil end
        if K.secret(left) then left = "secret" end
        if type(left) == "string" then out[#out + 1] = left end
    end
    return table.concat(out, " | ")
end

local function read(results, unit, when, point)
    local key = unit .. ", " .. when .. ", " .. K.state()
    local r = results[key] or { asked = 0, failed = 0, nothing = 0, secret = 0, data = 0, hits = {} }
    results[key] = r
    r.asked = r.asked + 1
    local ok, data = point.ok, point.error
    if ok then ok, data = pcall(function() return K.need("C_TooltipInfo.GetMinimapMouseover")() end) end
    if not ok then
        r.failed = r.failed + 1
        r.error = r.error or K.errtext(data)
    elseif K.secret(data) then
        r.secret = r.secret + 1
    elseif data == nil then
        r.nothing = r.nothing + 1
    else
        r.data = r.data + 1
        if #r.hits < HITS then
            local okT, t = pcall(text, data)
            r.hits[#r.hits + 1] = { point.dx, point.dy, okT and t or K.errtext(t) }
        end
    end
end

-- What the hits are read with: a value that is not plain stays out.
local function plain(call, ...)
    local ok, v = pcall(call, ...)
    if ok and not K.secret(v) then return v end
end
local function context(m)
    local db = { at = plain(K.lookup("time") or error), width = m.width, scale = m.scale, tracking = {} }
    db.radius = plain(function() return K.need("C_Minimap.GetViewRadius")() end)
    db.zoom = plain(function() return _G.Minimap:GetZoom() end)
    db.zoomLevels = plain(function() return _G.Minimap:GetZoomLevels() end)
    db.rotate = plain(function() return K.need("GetCVar")("rotateMinimap") end)
    db.trackingTypes = plain(function() return K.need("C_Minimap.GetNumTrackingTypes")() end)
    for i = 1, db.trackingTypes or 0 do
        local name = plain(function()
            local info = K.need("C_Minimap.GetTrackingInfo")(i)
            return info.active and info.name or nil
        end)
        db.tracking[#db.tracking + 1] = name
    end
    db.map = plain(function() return K.need("C_Map.GetBestMapForUnit")("player") end)
    local position = plain(function() return K.need("C_Map.GetPlayerMapPosition")(db.map, "player") end)
    db.x = plain(function() return (position:GetXY()) end)
    db.y = plain(function() return (select(2, position:GetXY())) end)
    return db
end

-- The grid's points inside the minimap's circle, as parts of its radius (right and up).
local function points()
    local out = {}
    for row = 1, GRID do
        for column = 1, GRID do
            local dx, dy = (2 * column - 1) / GRID - 1, (2 * row - 1) / GRID - 1
            if dx * dx + dy * dy <= 1 then out[#out + 1] = { dx, dy } end
        end
    end
    return out
end

function ns.ProbeMinimap(say)
    local map = _G.Minimap
    if not map or type(map.UpdateMouseoverAtPoint) ~= "function" then
        return "probe minimap: this client has no Minimap:UpdateMouseoverAtPoint."
    end
    local m = {}
    local ok, e = pcall(function()
        m.width, m.scale = map:GetWidth(), map:GetEffectiveScale()
        m.x, m.y = map:GetCenter()
        assert(m.width * m.scale > 0 and m.x + m.y, "the minimap has no place")   -- a secret or no number: an error here
    end)
    if not ok then return "probe minimap: " .. K.errtext(e) end
    if type(_G.HelloLinkDB) ~= "table" then _G.HelloLinkDB = {} end
    local db, grid = context(m), points()
    db.results = {}
    _G.HelloLinkDB.minimapProbe = db

    local at, last = 0, nil
    frame = frame or _G.CreateFrame("Frame")
    frame:SetScript("OnUpdate", function()
        if last then read(db.results, last.unit, "after", last) end
        local unit, point = UNITS[math.floor(at / #grid) + 1], grid[at % #grid + 1]
        if not unit then
            frame:SetScript("OnUpdate", nil)
            return say("probe minimap: done; /reload writes HelloLinkDB.minimapProbe.")
        end
        at = at + 1
        last = { unit = unit[1], dx = point[1], dy = point[2] }
        local half = m.width / 2
        last.ok, last.error = pcall(map.UpdateMouseoverAtPoint, map, unit[2](last.dx * half, last.dy * half, m))
        read(db.results, last.unit, "now", last)
    end)
    return ("probe minimap: %d points, one a frame; stand still, keep the mouse off the minimap, and take a "
        .. "picture of the window."):format(#UNITS * #grid)
end
