-- The aura area's cells (docs/specs/719.md, section 4): one row a cell, in order. A new cell is a new row: the
-- area makes it and the manifest (strip object 32) tells a reader what it is. Fields:
--   unit, filter  the container's unit and the slot's filter string (PLAYER: your own casts only)
--   bar           "time" (the duration bar) or "stacks" (the stack bar, `max` its top)
--   dispel        a dispel type name: the slot admits only auras of that type
--   spell         a rank 1 spell id: the slot admits every rank of that name in the player's spellbook
--   class         the player's class file name; the row is made only for that class
--   value         a fight cell (docs/specs/802.md): no aura, but a bar of HelloLink's own that shows this value of the
--                 unit (FightCells.lua, VALUES); made only with /hlink auras fight on. Its filter is empty. `max` is
--                 what a full bar means to a reader; `full` the bar's top in the client's unit, when it is another
local _, ns = ...
ns = ns or {}

ns.AURA_CELLS = {
    { unit = "target", filter = "HARMFUL|PLAYER", bar = "time" },
    { unit = "target", filter = "HARMFUL|PLAYER", bar = "stacks", max = 5 },
    { unit = "player", filter = "HARMFUL", dispel = "Magic", bar = "time" },
    { unit = "player", filter = "HARMFUL", dispel = "Curse", bar = "time" },
    { unit = "player", filter = "HARMFUL", dispel = "Disease", bar = "time" },
    { unit = "player", filter = "HARMFUL", dispel = "Poison", bar = "time" },
    { unit = "target", filter = "HARMFUL|PLAYER", spell = 1978, bar = "time", class = "HUNTER" },   -- Serpent Sting
    { unit = "target", filter = "HARMFUL|PLAYER", spell = 1130, bar = "time", class = "HUNTER" },   -- Hunter's Mark
    { unit = "player", filter = "HELPFUL|PLAYER", spell = 3045, bar = "time", class = "HUNTER" },   -- Rapid Fire
    { unit = "pet", filter = "HELPFUL|PLAYER", spell = 136, bar = "time", class = "HUNTER" },       -- Mend Pet
}

local function fight(unit, value, bar, max, full)
    ns.AURA_CELLS[#ns.AURA_CELLS + 1] = { unit = unit, filter = "", value = value, bar = bar, max = max, full = full }
end
local function cast(unit)
    fight(unit, "cast", "time")
    fight(unit, "cast length", "stacks", 10000, 10)   -- milliseconds; the client gives seconds
    fight(unit, "cast state", "stacks", 6)
end
cast("target")
fight("target", "health missing", "stacks", 5000)   -- hit points
fight("target", "health max", "stacks", 10000)      -- hit points
fight("target", "health fine", "stacks", 100, 1)    -- the zigzag of docs/specs/802.md, section 5
fight("pet", "health missing", "stacks", 5000)
for i = 1, 4 do cast("nameplate" .. i) end
