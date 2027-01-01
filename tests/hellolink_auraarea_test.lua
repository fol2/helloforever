-- The aura area (HelloLink/AuraArea.lua, HelloLink/AuraCells.lua; docs/specs/719.md): cells beside the strip that
-- the client's own aura containers fill, set up and placed out of combat only, with a marker that names the layout
-- and a manifest (strip object 32) that tells a reader what each cell means and where it is.
--   lua5.1 tests/hellolink_auraarea_test.lua
local fails, checks = 0, 0
local function check(ok, what)
    checks = checks + 1
    if not ok then fails = fails + 1; print("FAIL " .. what) end
end

_G.issecretvalue = function() return false end
_G.Enum = { StatusBarTimerDirection = { ElapsedTime = 0, RemainingTime = 1 }, SpellBookSpellBank = { Player = 0 },
    SpellBookItemType = { Spell = 1 } }
_G.time = function() return 1794600000 end
_G.UIParent = { GetEffectiveScale = function() return 1 end }

local inCombat = false
_G.InCombatLockdown = function() return inCombat end
local class = "HUNTER"
_G.UnitClass = function() return "Hunter", class end

-- The spellbook: Serpent Sting ranks 1 and 2, Hunter's Mark, Rapid Fire, Mend Pet; ids to names.
local NAMES = { [1978] = "Serpent Sting", [13549] = "Serpent Sting", [13550] = "Serpent Sting", [1130] = "Hunter's Mark",
    [3045] = "Rapid Fire", [136] = "Mend Pet", [75] = "Auto Shot" }
local book = { 75, 1978, 13549, 1130, 3045, 136 }
_G.C_Spell = { GetSpellName = function(id) return NAMES[id] end }
_G.C_SpellBook = {
    GetNumSpellBookSkillLines = function() return 1 end,
    GetSpellBookSkillLineInfo = function() return { itemIndexOffset = 0, numSpellBookItems = #book } end,
    GetSpellBookItemInfo = function(i) return { spellID = book[i], itemType = 1 } end,
}

-- The timer: callbacks kept, run by the test.
local timers = {}
_G.C_Timer = { After = function(s, fn) timers[#timers + 1] = { s = s, fn = fn } end }
local function runTimers()
    local due = timers
    timers = {}
    for _, t in ipairs(due) do t.fn() end
    return #due
end

-- Widgets that record what they were given.
local made
local refuseKey = nil   -- AddAuraSlot raises for this slot key
local refuseFilters = false   -- SetAuraSlotCandidateFilters raises
local function reset() made = { frames = {}, containers = {}, buttons = {}, bars = {}, textures = {} } end
reset()
local function base(kind, parent)
    local f = { kind = kind, parent = parent, shown = true, points = {}, events = {}, hides = 0 }
    function f:CreateTexture(_, layer)
        local t = { parent = f, layer = layer, points = {} }
        function t:SetAllPoints() self.all = true end
        function t:SetColorTexture(r, g, b) self.colour = { r, g, b } end
        function t:SetSize(w, h) self.w, self.h = w, h end
        function t:SetPoint(...) self.points[#self.points + 1] = { ... } end
        function t:ClearAllPoints() self.points = {} end
        made.textures[#made.textures + 1] = t
        return t
    end
    function f:SetSize(w, h) self.w, self.h = w, h end
    function f:SetPoint(...) self.points[#self.points + 1] = { ... } end
    function f:ClearAllPoints() self.points = {} end
    function f:SetAllPoints() self.all = true end
    function f:SetFrameStrata(s) self.strata = s end
    function f:SetFrameLevel(l) self.level = l end
    function f:SetStatusBarTexture() end
    function f:SetStatusBarColor(r, g, b) self.fill = { r, g, b } end
    function f:SetScript(name, fn) self[name] = fn end
    function f:RegisterEvent(e) self.events[e] = true end
    function f:UnregisterEvent(e) self.events[e] = nil end
    function f:Show() self.shown = true end
    function f:Hide() self.shown = false; self.hides = self.hides + 1 end
    return f
end
_G.CreateFrame = function(kind, _, parent, template)
    if kind == "AuraContainer" then
        assert(template == "CustomAuraContainerTemplate")
        local c = base(kind, parent)
        c.slots, c.refreshed, c.filtersSet = {}, 0, {}
        function c:SetUnit(u) self.unit = u end
        function c:UpdateAllAuras() self.refreshed = self.refreshed + 1 end
        -- the client refreshes the container itself after a new slot and new filters (Blizzard_CustomAuraContainer.lua)
        function c:SetAuraSlotCandidateFilters(key, cf)
            if refuseFilters then error("filters refused") end
            self.filtersSet[#self.filtersSet + 1] = { key = key, cf = cf }
            self:UpdateAllAuras()
        end
        function c:AddAuraSlot(key, filterString, options)
            if key == refuseKey then error("slot refused") end
            local b = base("AuraButton", self)
            b.key, b.filterString, b.options = key, filterString, options
            -- every setup call on a slot's button is refused in combat (plan/01 section 31)
            for _, name in ipairs({ "SetSize", "SetPoint", "ClearAllPoints" }) do
                local f = b[name]
                b[name] = function(...)
                    if inCombat then error("Attempt to access forbidden object from code tainted by an AddOn") end
                    return f(...)
                end
            end
            function b:SetDurationBar(bar, opt)
                if inCombat then error("forbidden") end
                self.durationBar, self.durationOptions = bar, opt
            end
            function b:SetApplicationBar(bar, opt)
                if inCombat then error("forbidden") end
                self.stackBar, self.stackOptions = bar, opt
            end
            self.slots[key] = b
            made.buttons[#made.buttons + 1] = b
            self:UpdateAllAuras()
            return b
        end
        made.containers[#made.containers + 1] = c
        return c
    end
    local f = base(kind, parent)
    if kind == "StatusBar" then made.bars[#made.bars + 1] = f end
    if kind == "Frame" then made.frames[#made.frames + 1] = f end
    return f
end

local function load(saved)
    _G.HelloLinkDB = { auraArea = saved or { on = true } }
    timers = {}
    reset()
    local ns = {}
    assert(loadfile("HelloLink/Paint.lua"))("HelloLink", ns)
    assert(loadfile("HelloLink/AuraCells.lua"))("HelloLink", ns)
    assert(loadfile("HelloLink/AuraArea.lua"))("HelloLink", ns)
    return ns, made.frames[1]   -- the module's event frame is its first frame
end
local function fire(events, name, ...) events.OnEvent(events, name, ...) end
local function find(s, part) return type(s) == "string" and s:find(part, 1, true) ~= nil end
local function containerOf(unit)
    for _, c in ipairs(made.containers) do if c.unit == unit then return c end end
end
-- The area frame: the frame whose parent is UIParent and that is not the event frame.
local function areaFrame(events)
    for _, f in ipairs(made.frames) do if f ~= events and f.parent == _G.UIParent then return f end end
end
local function near(a, b) return math.abs(a - b) < 1e-9 end
local WHITE, GREY = { 1, 1, 1 }, { 0.5, 0.5, 0.5 }
local function same(c, want) return c and near(c[1], want[1]) and near(c[2], want[2]) and near(c[3], want[3]) end
-- The marker's 10 textures in x order: those on the area frame at the marker's row, not black.
local function marker(area)
    local list = {}
    for _, t in ipairs(made.textures) do
        if t.parent == area and t.colour and not same(t.colour, { 0, 0, 0 }) then list[#list + 1] = t end
    end
    table.sort(list, function(a, b) return a.points[#a.points][4] < b.points[#b.points][4] end)
    return list
end
local function markerNumber(area)
    local m = marker(area)
    if #m ~= 10 or not same(m[1].colour, WHITE) or not same(m[2].colour, GREY) then return nil end
    local n = 0
    for k = 3, 10 do n = n * 2 + (same(m[k].colour, WHITE) and 1 or 0) end
    return n
end

----------------------------------------------------------------------
-- Geometry (section 3)
----------------------------------------------------------------------
-- Off by default (the owner, 1 Jan 2027): with no choice saved, nothing is made or shown; `on` is saved.
for _, saved in ipairs({ {}, { off = true } }) do
    local off, ev = load(saved)
    off.AuraArea.place(0, 0, 1, 3840, 1)
    runTimers()
    fire(ev, "PLAYER_ENTERING_WORLD")
    runTimers()
    check(not areaFrame(ev) and not off.AuraArea.holdsMoves()
        and find(off.AuraArea.manifestText({ key = false }), '"state":"off"'), "off by default: no area, the manifest says off")
    off.AuraArea.command("on")
    runTimers()
    check(areaFrame(ev).shown and _G.HelloLinkDB.auraArea.on == true, "on: the area shows, the choice saved")
end

local ns, events = load()
local A = ns.AuraArea
check(type(A) == "table" and type(A.place) == "function" and type(A.manifestText) == "function", "AuraArea.lua gives ns.AuraArea")
local g = A.geometry(1, 3840, 0)
check(g.top == 12 and g.perRow == 36, "the mini: top 12, 36 cells a row (37 would need 3,844 pixels)")
g = A.geometry(2, 1920, 0)
check(g.top == 22 and g.perRow == 9, "the MacBook Pro: top 22, 9 cells a row")
check(A.geometry(2, 1920, 200).perRow == 8, "the row at x 200 on the MacBook Pro: 8 cells a row")

----------------------------------------------------------------------
-- The first place, out of combat: hidden, then set up and shown 0.2 s later
----------------------------------------------------------------------
check(select(2, A.manifestText({ key = false })) == false and not A.made(), "before any place: no manifest (object 32 absent)")
A.place(0, 0, 1, 3840, 1)
check(#timers == 1 and timers[1].s == 0.2, "a place: one step 0.2 s later")
check(#made.containers == 0, "nothing is made before the step")
runTimers()
local area = areaFrame(events)
check(area and area.shown and area.strata == "TOOLTIP", "the step: the area made and shown")
check(area and area.points[#area.points][4] == 0 and area.points[#area.points][5] == -12, "the area at (x, y + top)")
local target, player, pet = containerOf("target"), containerOf("player"), containerOf("pet")
check(target and player and pet, "a hunter: containers for the target, the player and the pet")
check(#made.buttons == 10, "a hunter: 10 cells")
local function slotsWith(c, filter)
    local n = 0
    for _, b in pairs(c.slots) do if b.filterString == filter then n = n + 1 end end
    return n
end
check(slotsWith(target, "HARMFUL|PLAYER") == 4, "the target: 4 cells of your own debuffs (any, its stacks, Serpent Sting, Hunter's Mark)")
local dispels = {}
for _, b in pairs(player.slots) do
    local d = b.options and b.options.candidateFilters and b.options.candidateFilters.includeDispelTypes
    if d and b.filterString == "HARMFUL" then for k in pairs(d) do dispels[#dispels + 1] = k end end
end
table.sort(dispels)
check(table.concat(dispels, ",") == "Curse,Disease,Magic,Poison", "the player: one cell for each dispel type")
local sting
for _, b in pairs(target.slots) do
    local ids = b.options and b.options.candidateFilters and b.options.candidateFilters.includeSpellIDs
    if ids and ids[1978] then sting = b end
end
check(sting and sting.options.candidateFilters.includeSpellIDs[13549] == true
    and sting.options.candidateFilters.includeSpellIDs[1130] == nil, "Serpent Sting's cell: every rank in the book, no other spell")
check(slotsWith(player, "HELPFUL|PLAYER") == 1 and slotsWith(pet, "HELPFUL|PLAYER") == 1,
    "Rapid Fire on the player and Mend Pet on the pet: your own casts only")
check(sting and sting.filterString == "HARMFUL|PLAYER",
    "another hunter's Serpent Sting is not admitted to its cell: the client takes only your casts (PLAYER)")
local timeBars, stackBars, children = 0, 0, 0
for _, b in ipairs(made.buttons) do
    if b.durationBar then
        timeBars = timeBars + 1
        if b.durationOptions.direction == 1 then children = children + 1 end
    end
    if b.stackBar and b.stackOptions.maxApplications == 5 then stackBars = stackBars + 1 end
    local bar = b.durationBar or b.stackBar
    if bar and bar.parent == b and bar.all and same(bar.fill, WHITE) then children = children + 1 end
end
check(timeBars == 9 and stackBars == 1, "9 time cells and 1 stacks cell")
check(children == 19, "each bar a white child of its button over the whole cell; each time bar asks the time left")
local greyBacks = 0
for _, t in ipairs(made.textures) do
    if t.parent and t.parent.kind == "StatusBar" and same(t.colour, GREY) then greyBacks = greyBacks + 1 end
end
check(greyBacks == 10, "each bar has a grey background")
local first = made.buttons[1]
check(first.w == 100 and first.h == 2 and first.points[#first.points][4] == 0 and first.points[#first.points][5] == -6,
    "cell 0: 100 by 2 pixels, on the area's second row")
check(markerNumber(area) == 1, "the marker: white, grey, then layout 1")
local text, key = A.manifestText({ key = false })
check(find(text, '"generation":1,"layout":1,"state":"set","side":1,"width":3840,"row":[0,0],"top":12,"cell":[100,2,4],"perRow":36'),
    "the manifest: its head (" .. tostring(text) .. ")")
check(find(text, '{"unit":"target","filter":"HARMFUL|PLAYER","bar":"stacks","max":5}'), "the manifest: the stacks cell")
check(find(text, '{"unit":"player","filter":"HARMFUL","dispel":"Magic","bar":"time"}'), "the manifest: a dispel cell")
check(find(text, '"name":"Serpent Sting","ids":[1978,13549]'), "the manifest: a spell cell's ids")
check(A.made() and type(key) == "table", "the manifest is made; its key is its table")
check(A.manifestText({ key = key }) == nil, "the same manifest again: no change")

----------------------------------------------------------------------
-- Layout changes
----------------------------------------------------------------------
local hides = area.hides
A.place(0, 0, 1, 3840, 1)
check(#timers == 0 and area.hides == hides, "the same place again: nothing")
A.place(200, 0, 1, 3840, 1)
check(not area.shown and #timers == 1, "a new place: hidden at once, a step 0.2 s later")
runTimers()
check(area.shown and markerNumber(area) == 2, "the step: shown with layout 2")
text = A.manifestText({ key = key })
check(find(text, '"layout":2') and find(text, '"row":[200,0]') and find(text, '"perRow":35'), "the manifest: the new layout")

A.place(0, 0, 1, 3840, 1)
A.place(10, 0, 1, 3840, 1)
check(#timers == 2, "two places at once: two steps")
runTimers()
check(markerNumber(area) == 3 and find(A.manifestText({ key = false }), '"row":[10,0]'),
    "only the latest step acts: one new layout, at the latest place")

A.place(0, 0, 1, 3840, 1.25)
runTimers()
check(markerNumber(area) == 4, "a new UI scale with the same pixels: a re-layout all the same")

-- Combat starts during the 0.2 s: hidden until the end of combat.
A.place(0, 0, 1, 3840, 1)
inCombat = true
runTimers()
check(not area.shown and markerNumber(area) == 4, "combat at the step: the area stays hidden, no new layout")
inCombat = false
fire(events, "PLAYER_REGEN_ENABLED")
runTimers()
check(area.shown and markerNumber(area) == 5, "the end of combat: shown with the new layout")

-- A window change in combat: the manifest says stale, the frames are not touched.
inCombat = true
local _, before = A.manifestText({ key = false })
hides = area.hides
A.place(0, 0, 1, 2560, 1)
text = A.manifestText({ key = before })
check(find(text, '"state":"stale"') and area.hides == hides and #timers == 0, "a window change in combat: stale, nothing moved")
check(area.shown and markerNumber(area) == 0, "a window change in combat: the marker shows layout 0 (no layout) at once")
inCombat = false
fire(events, "PLAYER_REGEN_ENABLED")
runTimers()
text = A.manifestText({ key = false })
check(find(text, '"state":"set"') and find(text, '"width":2560') and markerNumber(area) == 6, "the end of combat: placed again")

----------------------------------------------------------------------
-- Ids, refreshes, off and on
----------------------------------------------------------------------
local _, k6 = A.manifestText({ key = false })
book[#book + 1] = 13550
fire(events, "SPELLS_CHANGED")
local set = target.filtersSet[#target.filtersSet]
check(set and set.cf.includeSpellIDs[13550] == true, "a rank learned: the spell cell takes the new ids")
text = A.manifestText({ key = k6 })
check(find(text, '"generation":') and find(text, '"layout":6') and find(text, '13549,13550') and markerNumber(area) == 6,
    "ids alone: a new generation, the same layout and marker")
inCombat = true
NAMES[14323] = "Hunter's Mark"
book[#book + 1] = 14323   -- Hunter's Mark rank 2
local count = #target.filtersSet
fire(events, "SPELLS_CHANGED")
check(#target.filtersSet == count, "a spell change in combat: held")
inCombat = false
fire(events, "PLAYER_REGEN_ENABLED")
runTimers()
check(#target.filtersSet == count + 1, "the end of combat: the held ids set")

local targetBefore, petBefore = target.refreshed, pet.refreshed
fire(events, "PLAYER_TARGET_CHANGED")
check(target.refreshed == targetBefore + 1, "a target change: the target's container updated")
fire(events, "UNIT_PET", "player")
fire(events, "UNIT_PET", "party1")
check(pet.refreshed == petBefore + 1, "the player's pet changed: the pet's container updated")

-- A refused filter names its cell; the next readable book sets it.
refuseFilters = true
book[#book + 1] = 13551
NAMES[13551] = "Serpent Sting"
fire(events, "SPELLS_CHANGED")
text = A.manifestText({ key = false })
check(find(text, '"state":"partial"') and find(text, '"failed":"ids: ') and find(text, 'filters refused"'),
    "a refused filter: partial, its cell named")
refuseFilters = false
fire(events, "SPELLS_CHANGED")
text = A.manifestText({ key = false })
check(find(text, '"state":"set"') and find(text, '13550,13551') and not find(text, "failed"), "filters taken later: set again")

-- An off in a fight: the area stays shown until the end of combat, so the strip still holds its moves.
check(A.holdsMoves(), "on: the strip holds a move in a fight")
inCombat = true
A.command("off")
check(area.shown and A.holdsMoves(), "off in a fight: the area still shown, the strip still holds its moves")
inCombat = false
fire(events, "PLAYER_REGEN_ENABLED")
check(not area.shown and not A.holdsMoves(), "the end of combat: hidden, the strip moves at once again")
A.command("on")
runTimers()

A.place(50, 0, 1, 3840, 1)
check(find(A.command("off"), "off"), "off: the reply")
runTimers()
check(not area.shown, "off cancels the pending step: the area stays hidden")
check(find(A.manifestText({ key = false }), '"state":"off"') and not _G.HelloLinkDB.auraArea.on, "off: saved, the manifest says off")
A.command("on")
runTimers()
check(area.shown and markerNumber(area) == 8 and find(A.manifestText({ key = false }), '"state":"set"'), "on: a re-layout")

----------------------------------------------------------------------
-- A UI load in combat, another class, a refused slot
----------------------------------------------------------------------
ns, events = load()
A = ns.AuraArea
inCombat = true
A.place(0, 0, 1, 3840, 1)
check(find(A.manifestText({ key = false }), '"state":"waiting"') and #made.containers == 0, "a load in combat: waiting, nothing made")
runTimers()
check(#made.containers == 0, "still in combat: nothing made")
inCombat = false
fire(events, "PLAYER_REGEN_ENABLED")
runTimers()
check(#made.containers == 3 and find(A.manifestText({ key = false }), '"state":"set"'), "the end of combat: made")

-- A class that cannot be read yet when the first step runs: tried again at PLAYER_ENTERING_WORLD.
class = nil
ns, events = load()
A = ns.AuraArea
A.place(0, 0, 1, 3840, 1)
runTimers()
check(#made.containers == 0 and not A.made(), "no class yet: nothing made, no manifest")
class = "HUNTER"
fire(events, "PLAYER_ENTERING_WORLD")
runTimers()
check(#made.containers == 3 and find(A.manifestText({ key = false }), '"state":"set"'), "entering the world: made")

-- A spellbook that cannot be read at the setup: its spell cells named, read again later.
local realLines = _G.C_SpellBook.GetNumSpellBookSkillLines
_G.C_SpellBook.GetNumSpellBookSkillLines = function() return nil end
ns, events = load()
A = ns.AuraArea
A.place(0, 0, 1, 3840, 1)
runTimers()
text = A.manifestText({ key = false })
check(find(text, '"state":"partial"') and find(text, '"ids":[],"bar":"time","failed":"ids: the spellbook could not be read"'),
    "a book not readable: partial, the spell cells named, not 'not known'")
_G.C_SpellBook.GetNumSpellBookSkillLines = realLines
fire(events, "SPELLS_CHANGED")
text = A.manifestText({ key = false })
check(find(text, '"state":"set"') and find(text, '"name":"Serpent Sting","ids":[1978,'), "the book readable later: set, with ids")

-- One rank's name not readable: the whole book counts as not read; the cell keeps its filter and is named failed
-- until a read succeeds (a rank must never drop from its ids).
local sting2 = containerOf("target")
local setsBefore = #sting2.filtersSet
local realName = _G.C_Spell.GetSpellName
_G.C_Spell.GetSpellName = function(id) if id == 13549 then return nil end return NAMES[id] end
book[#book + 1] = 1131   -- a book change, so that the cells are read again
NAMES[1131] = "Hunter's Mark"
fire(events, "SPELLS_CHANGED")
text = A.manifestText({ key = false })
check(#sting2.filtersSet == setsBefore and find(text, '"state":"partial"')
    and find(text, '"ids":[1978,13549,13550,13551],"bar":"time","failed":"ids: the spellbook could not be read"'),
    "a rank's name not readable: no filter changed, the old ids kept, the cell named, partial")
_G.C_Spell.GetSpellName = realName
fire(events, "SPELLS_CHANGED")
text = A.manifestText({ key = false })
check(find(text, '"state":"set"') and not find(text, "failed")
    and find(text, '"name":"Hunter\'s Mark","ids":[1130,1131,14323]'), "the name readable again: the new ids set, set again")

class, refuseKey = "PRIEST", "cell4"   -- cell 4: the Curse cell
ns, events = load()
A = ns.AuraArea
A.place(0, 0, 1, 3840, 1)
runTimers()
text = A.manifestText({ key = false })
check(#made.buttons == 5 and containerOf("pet") == nil, "a priest: no class cells, no pet container")
check(find(text, '"state":"partial"') and find(text, '"dispel":"Curse","bar":"time","failed":"slot: '),
    "a refused slot: partial, the cell names its failed step")
check(find(A.command("maybe"), "/hlink auras on"), "an unknown word: the usage")

----------------------------------------------------------------------
-- Layout 0 is no layout (section 3): the numbers skip 0 mod 256
----------------------------------------------------------------------
class, refuseKey = "HUNTER", nil
ns, events = load()
A = ns.AuraArea
for i = 1, 255 do
    A.place(i % 2, 0, 1, 3840, 1)
    runTimers()
end
area = areaFrame(events)
check(markerNumber(area) == 255 and find(A.manifestText({ key = false }), '"layout":255,'), "layout 255")
A.place(5, 0, 1, 3840, 1)
runTimers()
check(markerNumber(area) == 1 and find(A.manifestText({ key = false }), '"layout":257,'),
    "after 255 comes 257: no layout is 0 mod 256")

print(("%d checks, %d failed"):format(checks, fails))
if fails > 0 then os.exit(1) end
