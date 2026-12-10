-- HelloCast (docs/specs/685.md, part B): keys that cast one spell on one unit. Out of combat, and only after
-- `/hcast on` (saved per character, off by default), each row of KEYS binds its key, with each unit's modifier, to a
-- named secure action button that casts the highest rank the character knows. A program outside the game reads what
-- is bound from HelloLink's strip: the party section's byte 3 (`HelloCast.generation`) and object 30
-- (`HelloCast.manifest`). A change of the bindings goes in three steps (B3, the hold): the generation goes to 0,
-- HOLD seconds pass, then the bindings change and only then is the new generation published (0 stays for off).
local addonName = ...

local HOLD = 0.5

-- B2: the key, the spell families in order of preference (each by its rank 1 id), and the units.
local ALL = { "player", "party1", "party2", "party3", "party4" }
local SELF = { "player" }
-- each unit's modifier, in the client's order of modifiers (ALT-CTRL-SHIFT-)
local MOD = { player = "", party1 = "SHIFT-", party2 = "CTRL-", party3 = "ALT-", party4 = "ALT-SHIFT-" }
local KEYS = {
    { key = "NUMPAD1", spells = { 2050 }, units = ALL },          -- Lesser Heal
    { key = "NUMPAD2", spells = { 2054 }, units = ALL },          -- Heal
    { key = "NUMPAD3", spells = { 2060 }, units = ALL },          -- Greater Heal
    { key = "NUMPAD4", spells = { 2061 }, units = ALL },          -- Flash Heal
    { key = "NUMPAD5", spells = { 139 }, units = ALL },           -- Renew
    { key = "NUMPAD6", spells = { 17 }, units = ALL },            -- Power Word: Shield
    { key = "NUMPAD7", spells = { 527 }, units = ALL },           -- Dispel Magic
    { key = "NUMPAD8", spells = { 552, 528 }, units = ALL },      -- Abolish Disease when known, else Cure Disease
    { key = "NUMPAD9", spells = { 1243 }, units = ALL },          -- Power Word: Fortitude
    { key = "NUMPAD0", spells = { 14752 }, units = ALL },         -- Divine Spirit
    { key = "NUMPADDECIMAL", spells = { 976 }, units = ALL },     -- Shadow Protection
    { key = "NUMPADPLUS", spells = { 2006 }, units = ALL },       -- Resurrection
    { key = "NUMPADMINUS", spells = { 588 }, units = SELF },      -- Inner Fire
    { key = "NUMPADMULTIPLY", spells = { 586 }, units = SELF },   -- Fade
    { key = "NUMPADDIVIDE", spells = { 13908 }, units = SELF },   -- Desperate Prayer
}

-- generation: 1 to 255 while a set is in force, else 0. manifest: { generation, keys = { {key, spell, unit}, ... } },
-- a new table at each set made, nil while no set is in force. HelloLink reads both and never changes them.
HelloCast = { generation = 0, manifest = nil }

local function secret(v) return issecretvalue ~= nil and issecretvalue(v) end
local function plain(v, kind) return type(v) == kind and not secret(v) end
-- a client call: true and its value, or false when the call fails or gives a secret
local function read(fn, ...)
    if type(fn) ~= "function" then return false end
    local ok, v = pcall(fn, ...)
    if not ok or secret(v) then return false end
    return true, v
end

-- The spells the character knows, in book order: { {id, name}, ... }. Nil when any read fails or is secret: then no
-- row is bound, as a failed read of a rank must not bind a lower one.
local function book()
    local SB = C_SpellBook
    if type(SB) ~= "table" or type(C_Spell) ~= "table" then return nil end
    local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0
    local SPELL = Enum and Enum.SpellBookItemType and Enum.SpellBookItemType.Spell or 1
    local ok, lines = read(SB.GetNumSpellBookSkillLines)
    if not ok or not plain(lines, "number") then return nil end
    local known = {}
    for l = 1, lines do
        local okL, line = read(SB.GetSpellBookSkillLineInfo, l)
        if not okL or type(line) ~= "table" then return nil end
        local first, count = line.itemIndexOffset, line.numSpellBookItems
        if not (plain(first, "number") and plain(count, "number")) then return nil end
        for i = first + 1, first + count do
            local okI, item = read(SB.GetSpellBookItemInfo, i, bank)
            if not okI or type(item) ~= "table" or not plain(item.itemType, "number") then return nil end
            if item.itemType == SPELL then   -- not a future spell (not learned), a flyout or a pet's
                local id = item.spellID
                local okN, name = read(C_Spell.GetSpellName, id)
                if not (plain(id, "number") and okN and plain(name, "string")) then return nil end
                known[#known + 1] = { id = id, name = name }
            end
        end
    end
    return known
end

-- The rank to bind of a family (its rank 1 id), found in the book by the client's name of that id: the highest
-- "Rank N" when every rank known has one, else the last in book order. False: the family is not known. Nil: a read
-- failed or was secret, so the row binds nothing.
local function rank(known, first)
    local okN, name = read(C_Spell.GetSpellName, first)
    if not okN or not plain(name, "string") then return nil end
    local best, bestN, last, ranked = nil, -1, nil, true
    for _, s in ipairs(known) do
        if s.name == name then
            local okS, sub = read(C_Spell.GetSpellSubtext, s.id)
            if not okS then return nil end
            local n = type(sub) == "string" and tonumber(sub:match("(%d+)%s*$"))
            if n then
                if n > bestN then best, bestN = s.id, n end
            else
                ranked = false
            end
            last = s.id
        end
    end
    if not last then return false end
    return ranked and best or last
end

-- The set of bindings asked for now, in KEYS' order and each row's units' order: { {key, spell, unit}, ... }.
local function wanted()
    if not (type(HelloCastDB) == "table" and HelloCastDB.on) then return {} end
    local known = book()
    if not known then return {} end
    local set = {}
    for _, row in ipairs(KEYS) do
        local id
        for _, first in ipairs(row.spells) do
            id = rank(known, first)
            if id ~= false then break end   -- known, or not readable: the next family is not asked
        end
        if id then
            for _, u in ipairs(row.units) do set[#set + 1] = { key = MOD[u] .. row.key, spell = id, unit = u } end
        end
    end
    return set
end

local function same(a, b)
    if #a ~= #b then return false end
    for i, k in ipairs(a) do
        local o = b[i]
        if k.key ~= o.key or k.spell ~= o.spell or k.unit ~= o.unit then return false end
    end
    return true
end

local owner = CreateFrame("Frame")   -- the events' frame, and the owner of the override bindings
local buttons, bound, made, holding = {}, {}, 0, false   -- bound: the set in force; made: the last generation made

-- Out of combat only: the bindings of `set` in place of the ones in force, then its generation published.
local function apply(set)
    ClearOverrideBindings(owner)
    for i, k in ipairs(set) do
        local name = "HelloCastButton" .. i
        local b = buttons[i]
        if not b then
            b = CreateFrame("Button", name, UIParent, "SecureActionButtonTemplate")
            b:RegisterForClicks("AnyDown", "AnyUp")   -- the edge the client's ActionButtonUseKeyDown selects casts
            buttons[i] = b
        end
        b:SetAttribute("type", "spell")
        b:SetAttribute("spell", k.spell)
        b:SetAttribute("unit", k.unit)
        SetOverrideBindingClick(owner, true, k.key, name, "LeftButton")
    end
    bound = set
    if #set > 0 then
        made = made % 255 + 1   -- 255, then 1: never 0, never set back within a load
        HelloCast.manifest = { generation = made, keys = set }
        HelloCast.generation = made
    end
end

-- The hold's end: the set is read again (a change during the hold is taken). Combat that began during the hold
-- stops it: the generation stays 0, and PLAYER_REGEN_ENABLED asks again.
local function finish()
    holding = false
    if InCombatLockdown() then return end
    apply(wanted())
end

-- A change asked for. In combat nothing changes (PLAYER_REGEN_ENABLED asks again); during the hold its end reads
-- the set again. A set equal to the one in force, published, changes nothing.
local function request()
    if holding or InCombatLockdown() then return end
    local set = wanted()
    if same(set, bound) and (HelloCast.generation ~= 0 or #bound == 0) then return end
    holding = true
    HelloCast.generation, HelloCast.manifest = 0, nil
    C_Timer.After(HOLD, finish)
end

owner:RegisterEvent("ADDON_LOADED")
owner:RegisterEvent("PLAYER_LOGIN")
owner:RegisterEvent("PLAYER_ENTERING_WORLD")
owner:RegisterEvent("SPELLS_CHANGED")
owner:RegisterEvent("LEARNED_SPELL_IN_TAB")
owner:RegisterEvent("PLAYER_REGEN_ENABLED")
owner:SetScript("OnEvent", function(_, event, name)
    if event == "ADDON_LOADED" then
        if name == addonName then
            if type(HelloCastDB) ~= "table" then HelloCastDB = {} end
            HelloCastDB.on = HelloCastDB.on == true
        end
        return
    end
    request()
end)

SLASH_HELLOCAST1 = "/hcast"
SlashCmdList.HELLOCAST = function(msg)
    local word = tostring(msg or ""):lower():match("^%s*(%S*)")
    if (word == "on" or word == "off") and type(HelloCastDB) == "table" then
        HelloCastDB.on = word == "on"
        request()
    end
    local keys = {}
    for _, k in ipairs(bound) do keys[#keys + 1] = ("%s %d %s"):format(k.key, k.spell, k.unit) end
    local on = type(HelloCastDB) == "table" and HelloCastDB.on
    DEFAULT_CHAT_FRAME:AddMessage(("HelloCast: %s, generation %d%s; keys bound: %s"):format(on and "on" or "off",
        HelloCast.generation, InCombatLockdown() and " (a change waits for the combat's end)" or "",
        #keys > 0 and table.concat(keys, ", ") or "none"))
end
