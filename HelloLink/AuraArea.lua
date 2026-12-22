-- The aura area (docs/specs/719.md): beside the strip, below the trade area's band at its largest, one cell for
-- each row of ns.AURA_CELLS. Each cell is a slot of the client's own aura container: in combat the client shows
-- and fills its bar, which the add-on can never read (docs/SECRETS.md 4.1). HelloLink makes and places the cells
-- out of combat only, as every setup call on a slot's button is refused in combat (plan/01 section 31), and it
-- never reads a button or a bar. Any re-layout hides the area at once and shows it 0.2 s later, with a marker
-- that names the layout (section 3), so that a reader never reads a hidden or moved area; in combat, where nothing
-- moves, a re-layout shows layout 0 (no layout) on the marker until the end of combat. Strip object 32 is the
-- manifest (section 6). Strip.lua calls ns.AuraArea.place at each layout of its row.
local _, ns = ...
ns = ns or {}
local K = ns.ProbeKit
local floor, ceil, concat = math.floor, math.ceil, table.concat

local A = {}
ns.AuraArea = A
A.L, A.H, A.G, A.MARK, A.DELAY = 100, 2, 4, 10, 0.2
local MAX_SQUARES = 4000   -- the trade area at its largest (docs/specs/414-strip.md, section 8)
local WHITE = "Interface\\Buttons\\WHITE8X8"

-- The area's place below the row, and its cells a row, in game pixels and squares (section 3).
function A.geometry(side, width, x)
    local top = 8 + ceil(MAX_SQUARES / floor(width / side)) * side + 2 * side
    local across = floor((width - x) / side)
    return { top = top, across = across, perRow = math.max(1, floor((across + A.G) / (A.L + A.G))) }
end

local want                 -- the place asked: { x, y, side, width, unit }
local token, layoutN, generation = 0, 0, 0
local pendingLayout, pendingIds = false, false
local area, built, rows, manifest, state
local cells, marks, containers, unitError = {}, {}, {}, {}

local function store()
    if type(_G.HelloLinkDB) ~= "table" then _G.HelloLinkDB = {} end
    if type(_G.HelloLinkDB.auraArea) ~= "table" then _G.HelloLinkDB.auraArea = {} end
    return _G.HelloLinkDB.auraArea
end
local function combat()
    local f = K.lookup("InCombatLockdown")
    return type(f) == "function" and f() == true
end
local function samePlace(a, b)
    if not (a and b) then return false end
    for i = 1, 5 do if a[i] ~= b[i] then return false end end
    return true
end
local function plainOf(kind, ok, v) return ok and K.kind(v) == kind and v or nil end
-- A client function by its dotted path, called safely: false when it is absent or raises.
local function call(path, ...)
    local f = K.lookup(path)
    if type(f) ~= "function" then return false end
    return pcall(f, ...)
end

-- The rows of this character's cells: the class rows of its class only (nil while the class cannot be read).
local function myRows()
    if rows then return rows end
    local ok, _, file = call("UnitClass", "player")
    local class = ok and K.kind(file) == "string" and file or nil
    if not class then return nil end
    rows = {}
    for _, r in ipairs(ns.AURA_CELLS or {}) do
        local wanted = not r.value or store().fight   -- the fight cells (docs/specs/802.md): off by default
        if wanted and (not r.class or r.class == class) then rows[#rows + 1] = r end
    end
    return rows
end

local function spellName(id)
    local f = K.lookup("C_Spell.GetSpellName")
    return type(f) == "function" and plainOf("string", pcall(f, id)) or nil
end

-- The spellbook's spell ids by name; nil when the book cannot be read.
local function bookByName()
    local n = plainOf("number", call("C_SpellBook.GetNumSpellBookSkillLines"))
    if not n then return nil end
    local bank = K.lookup("Enum.SpellBookSpellBank.Player") or 0
    local SPELL = K.lookup("Enum.SpellBookItemType.Spell") or 1
    local byName = {}
    for l = 1, n do
        local line = plainOf("table", call("C_SpellBook.GetSpellBookSkillLineInfo", l))
        local first, count = line and line.itemIndexOffset, line and line.numSpellBookItems
        if K.kind(first) ~= "number" or K.kind(count) ~= "number" then return nil end
        for i = first + 1, first + count do
            local item = plainOf("table", call("C_SpellBook.GetSpellBookItemInfo", i, bank))
            if not item then return nil end
            local id, kind = item.spellID, item.itemType
            if K.kind(kind) ~= "number" then return nil end
            if kind == SPELL then
                -- any spell not read whole fails the whole book: a rank missed must not drop from a cell's ids
                local name = K.kind(id) == "number" and spellName(id)
                if not name then return nil end
                byName[name] = byName[name] or {}
                byName[name][#byName[name] + 1] = id
            end
        end
    end
    return byName
end

-- A spell row's ids: every rank of its name in the book, in order; an empty list for a spell not known; nil when
-- the book or the spell's name cannot be read (not the same as not known).
local function idsOf(byName, row)
    local name = spellName(row.spell)
    if not (byName and name) then return nil end
    local list = {}
    for _, id in ipairs(byName[name] or {}) do list[#list + 1] = id end
    table.sort(list)
    return list
end
local function idSet(list)
    local s = {}
    for _, id in ipairs(list) do s[id] = true end
    return s
end

----------------------------------------------------------------------
-- The manifest (section 6)
----------------------------------------------------------------------
local function jsonString(s)
    return '"' .. tostring(s):gsub('[%c"\\]', function(c)
        if c == '"' or c == "\\" then return "\\" .. c end
        return ("\\u%04x"):format(c:byte())
    end) .. '"'
end

local function cellJson(row, cell)
    local parts = { '"unit":' .. jsonString(row.unit), '"filter":' .. jsonString(row.filter) }
    if row.value then parts[#parts + 1] = '"value":' .. jsonString(row.value) end
    if row.dispel then parts[#parts + 1] = '"dispel":' .. jsonString(row.dispel) end
    if row.spell then
        local name = spellName(row.spell)
        parts[#parts + 1] = '"name":' .. (name and jsonString(name) or "null")
        parts[#parts + 1] = '"ids":[' .. concat(cell and cell.ids or {}, ",") .. "]"
    end
    parts[#parts + 1] = '"bar":' .. jsonString(row.bar)
    if row.max then parts[#parts + 1] = '"max":' .. row.max end
    local failed = cell and (cell.failed or cell.idsFailed)
    if failed then parts[#parts + 1] = '"failed":' .. jsonString(failed) end
    return "{" .. concat(parts, ",") .. "}"
end

local function newManifest(st)
    state, generation = st, generation + 1
    local p = want or { 0, 0, 1, 1, 1 }
    local g = A.geometry(p[3], p[4], p[1])
    local list = {}
    for i, row in ipairs(myRows() or {}) do list[i] = cellJson(row, cells[i]) end
    manifest = { text = ('{"generation":%d,"layout":%d,"state":"%s","side":%d,"width":%d,"row":[%d,%d],"top":%d,'
        .. '"cell":[%d,%d,%d],"perRow":%d,"cells":[%s]}'):format(generation, layoutN, st, p[3], p[4], p[1], p[2], g.top,
        A.L, A.H, A.G, g.perRow, concat(list, ",")) }
end

-- Object 32's text and key (Strip.lua, refresh): absent (key false) until the first manifest.
function A.manifestText(o)
    if not manifest then return "null", false end
    if manifest == o.key then return nil, manifest end
    return manifest.text, manifest
end
function A.made() return manifest ~= nil end
-- Strip.lua holds a move of the row in a fight while this is true: the area is on, or still shown (an off in a
-- fight hides it only at the end of combat).
local displayed = false
function A.holdsMoves() return displayed or not store().off end

----------------------------------------------------------------------
-- Setup and layout, out of combat only (section 5)
----------------------------------------------------------------------
local function step(cell, name, fn)
    if cell.failed then return false end
    local ok, e = pcall(fn)
    if not ok then cell.failed = name .. ": " .. K.errtext(e) end
    return ok
end

local function container(unit)
    if containers[unit] or unitError[unit] then return containers[unit] end
    local ok, c = pcall(_G.CreateFrame, "AuraContainer", nil, area, "CustomAuraContainerTemplate")
    if ok then ok, c = pcall(function() c:SetAllPoints() c:SetUnit(unit) return c end) end
    if ok then containers[unit] = c else unitError[unit] = "container: " .. K.errtext(c) end
    return containers[unit]
end

local function cellOptions(row, cell)
    if row.dispel then return { candidateFilters = { includeDispelTypes = { [row.dispel] = true } } } end
    if row.spell then return { candidateFilters = { includeSpellIDs = idSet(cell.ids) } } end
    return nil
end

-- An aura row's cell: a slot of the unit's container, and the bar that the client fills in it.
local function slotCell(i, row, cell)
    local c = container(row.unit)
    if not c then cell.failed = unitError[row.unit] end
    step(cell, "slot", function() cell.button = c:AddAuraSlot("cell" .. i, row.filter, cellOptions(row, cell)) end)
    step(cell, "bar", function()
        local b = _G.CreateFrame("StatusBar", nil, cell.button)
        b:SetAllPoints(cell.button)
        b:SetStatusBarTexture(WHITE)
        b:SetStatusBarColor(1, 1, 1)
        local back = b:CreateTexture(nil, "BACKGROUND")
        back:SetAllPoints()
        back:SetColorTexture(0.5, 0.5, 0.5, 1)
        if row.bar == "stacks" then
            cell.button:SetApplicationBar(b, { maxApplications = row.max })
        else
            cell.button:SetDurationBar(b, { direction = K.lookup("Enum.StatusBarTimerDirection.RemainingTime") })
        end
    end)
end

local function build()
    built = true
    area = _G.CreateFrame("Frame", nil, _G.UIParent)
    area:SetFrameStrata("TOOLTIP")
    area:SetFrameLevel(8990)
    area:Hide()
    for k = 1, A.MARK do marks[k] = area:CreateTexture(nil, "ARTWORK") end
    local byName = bookByName()
    for i, row in ipairs(myRows() or {}) do
        local cell = {}
        if row.spell then
            cell.ids = idsOf(byName, row)
            if not cell.ids then cell.ids, cell.idsFailed = {}, "ids: the spellbook could not be read" end
        end
        cells[i] = cell
        cell.backdrop = area:CreateTexture(nil, "BACKGROUND")
        cell.backdrop:SetColorTexture(0, 0, 0, 1)
        if row.value then
            step(cell, "bar", function() ns.FightCells.make(area, row, cell) end)
        else
            slotCell(i, row, cell)
        end
    end
    if store().fight then
        store().fightSeen = {}
        ns.FightCells.start(myRows() or {}, cells, store().fightSeen)
    end
end

-- The marker's colours: white, grey, then layout n's 8 bits, the highest first. Layout 0 (all grey) is no layout
-- (section 3): a reader reads no cell by it. A colour is no setup call: it works in combat too.
local function paintMarker(n)
    for k, t in ipairs(marks) do
        local white = k == 1 or k > 2 and floor(n / 2 ^ (A.MARK - k)) % 2 == 1
        local v = white and 1 or 0.5
        t:SetColorTexture(v, v, v, 1)
    end
end

local function layOut(p)
    local x, y, side, width, unit = p[1], p[2], p[3], p[4], p[5]
    local g, px = A.geometry(side, width, x), side * unit
    area:ClearAllPoints()
    area:SetPoint("TOPLEFT", _G.UIParent, "TOPLEFT", x * unit, -(y + g.top) * unit)
    area:SetSize(g.across * px, (1 + ceil(#cells / g.perRow)) * (A.H + A.G) * px)
    layoutN = layoutN + 1
    if layoutN % 256 == 0 then layoutN = layoutN + 1 end   -- 0 mod 256 is no layout
    paintMarker(layoutN % 256)
    for k, t in ipairs(marks) do
        t:SetSize(px, A.H * px)
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", area, "TOPLEFT", (k - 1) * px, 0)
    end
    for i, cell in ipairs(cells) do
        local cx = ((i - 1) % g.perRow) * (A.L + A.G) * px
        local cy = -(1 + floor((i - 1) / g.perRow)) * (A.H + A.G) * px
        cell.backdrop:SetSize(A.L * px, A.H * px)
        cell.backdrop:ClearAllPoints()
        cell.backdrop:SetPoint("TOPLEFT", area, "TOPLEFT", cx, cy)
        step(cell, "place", function()
            cell.button:SetSize(A.L * px, A.H * px)
            cell.button:ClearAllPoints()
            cell.button:SetPoint("TOPLEFT", area, "TOPLEFT", cx, cy)
        end)
    end
    area:Show()
    displayed = true
end

local function anyFailed()
    for _, cell in ipairs(cells) do if cell.failed or cell.idsFailed then return true end end
    return false
end

local relayout
local function apply(mine)
    if mine ~= token or store().off then return end
    if combat() then pendingLayout = true return end
    if not myRows() then return end
    if not built then build() end
    layOut(want)
    newManifest(anyFailed() and "partial" or "set")
end

-- A new token cancels any step still waiting. Out of combat: hide now, lay out 0.2 s later. In combat: nothing
-- moves, but the marker shows layout 0 at once, so a reader reads no cell before the manifest's stale comes; the
-- manifest says waiting (nothing made yet) or stale, and the end of combat lays out again.
relayout = function()
    token = token + 1
    if combat() then
        pendingLayout = true
        if built then paintMarker(0) end
        if store().off then return end
        if not built then
            if state ~= "waiting" then newManifest("waiting") end
        elseif state == "set" or state == "partial" then
            newManifest("stale")
        end
        return
    end
    if area then area:Hide() end
    displayed = false
    if store().off then
        if state ~= "off" then newManifest("off") end
        return
    end
    local mine = token
    call("C_Timer.After", A.DELAY, function() apply(mine) end)
end

-- Strip.lua's layout: the row's place and side, the window's width in game pixels, and the UI unit.
function A.place(x, y, side, width, unit)
    local p = { x, y, side, width, unit }
    if samePlace(p, want) then return end
    want = p
    relayout()
end

-- Ids again (a rank learned, or a book that could not be read before): only the spell cells whose ids changed or
-- failed; the layout and the marker stay. A book still not readable changes nothing; a refused filter names the cell.
local function setIds()
    local byName = bookByName()
    local changed = false
    for i, row in ipairs(myRows() or {}) do
        local cell = cells[i]
        local live = row.spell and cell and cell.button and not cell.failed
        local ids = live and idsOf(byName, row)
        if live and not ids and not cell.idsFailed then   -- not read: the filter stays, the cell is named
            cell.idsFailed, changed = "ids: the spellbook could not be read", true
        end
        if ids and (cell.idsFailed or concat(ids, ",") ~= concat(cell.ids, ",")) then
            local c = containers[row.unit]
            local ok, e = pcall(c.SetAuraSlotCandidateFilters, c, "cell" .. i, { includeSpellIDs = idSet(ids) })
            if ok then
                cell.ids, cell.idsFailed = ids, nil
            else
                cell.idsFailed = "ids: " .. K.errtext(e)
            end
            changed = true
        end
    end
    if not changed then return end
    if state == "set" or state == "partial" then newManifest(anyFailed() and "partial" or "set") else newManifest(state) end
end

local function refresh(unit)
    local c = containers[unit]
    if c then pcall(c.UpdateAllAuras, c) end
end

local events = _G.CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "PLAYER_TARGET_CHANGED", "UNIT_PET",
    "SPELLS_CHANGED" }) do
    pcall(events.RegisterEvent, events, e)
end
events:SetScript("OnEvent", function(_, event, who)
    if event == "PLAYER_ENTERING_WORLD" then
        -- the setup's own time (section 5): a step that ran too early (no class yet) is tried again; in a fight it
        -- waits for the end of combat. Ids that could not be read are read again.
        if want and not built then relayout() end
        if built then
            if combat() then pendingIds = true else setIds() end
        end
    elseif event == "PLAYER_REGEN_ENABLED" then
        if pendingIds then pendingIds = false setIds() end
        if pendingLayout then pendingLayout = false relayout() end
    elseif event == "PLAYER_TARGET_CHANGED" then
        refresh("target")
    elseif event == "UNIT_PET" then
        if who == "player" then refresh("pet") end
    elseif event == "SPELLS_CHANGED" and built then
        if combat() then pendingIds = true else setIds() end
    end
end)

-- /hlink auras on | off (saved; on by default), and fight on | off (saved; off by default; the cells are made once).
function A.command(arg)
    local word, what = (arg or ""):lower():match("^%s*(%S*)%s*(%S*)")
    if word == "fight" and (what == "on" or what == "off") then
        store().fight = what == "on" or nil
        return "auras: the fight cells are " .. what .. " from the next /reload."
    elseif word == "off" then
        store().off = true
        relayout()
        return combat() and "auras: off; the area hides at the end of combat." or "auras: off."
    elseif word == "on" then
        store().off = nil
        relayout()
        return combat() and "auras: on; the area is laid out at the end of combat." or "auras: on."
    end
    return "use /hlink auras on | off, or /hlink auras fight on | off"
end
