-- HelloCast (docs/specs/685.md, part B): keys that cast one spell on one unit. Out of combat, and only after
-- `/hcast on` (saved per character, off by default), each row of KEYS binds its key, with each unit's modifier, to a
-- named secure action button that casts the highest rank the character knows. A program outside the game reads what
-- is bound from HelloLink's strip: the party section's byte 3 (`HelloCast.generation`) and object 31
-- (`HelloCast.manifest`). A change of the bindings goes in three steps (B3, the hold): the generation goes to 0; a
-- strip frame with byte 3 at 0 goes up, and HOLD seconds pass; then the bindings change and only then is the new
-- generation published (0 stays for off).
local addonName = ...

local HOLD = 0.5
-- HelloLink puts a frame up at least once a second (its slowest dwell, 100). With no new frame for GONE seconds a hold
-- ends (never sooner than HOLD after it began): a reader presses only after a new frame (a new seq) within its last
-- 0.3 s, so a strip that stopped, or still shows its old pixels, allows no press (B3).
local GONE = 1.5
-- The generations of a load: 1 to LIMIT, never again. After the LIMIT-th set no set is made until a /reload (keys 0,
-- no bindings, no manifest), so a generation names one set within a load (B3: a reader needs no gap rule).
local LIMIT = 255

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

-- generation: 1 to 255 while a set is in force (each once in a load), else 0. manifest: { generation, mods = { unit = modifier },
-- rows = { {key, spell, units}, ... } } (a key string is mods[unit] .. key), a new table at each set made, nil while
-- no set is in force. everSet: true from the first set of this load. HelloLink reads them and changes none of them,
-- and calls frameBuilt(keys) each time it puts a frame up (keys: that frame's byte 3, 0 without a party section).
HelloCast = { generation = 0, manifest = nil, everSet = false }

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
-- "Rank N". A spell with no rank ("", or a text with no number) is bound only when it is the book's one spell of
-- that name. False: the family is not known. Nil: the row binds nothing (a subtext that is nil, fails or is secret;
-- a spell with no rank beside another of its name).
local function rank(known, first)
    local okN, name = read(C_Spell.GetSpellName, first)
    if not okN or not plain(name, "string") then return nil end
    local best, bestN, count, unranked = nil, -1, 0, false
    for _, s in ipairs(known) do
        if s.name == name then
            local okS, sub = read(C_Spell.GetSpellSubtext, s.id)
            if not okS or type(sub) ~= "string" then return nil end
            local n = tonumber(sub:match("(%d+)%s*$"))
            if n then
                if n > bestN then best, bestN = s.id, n end
            else
                best, unranked = s.id, true
            end
            count = count + 1
        end
    end
    if count == 0 then return false end
    if unranked and count > 1 then return nil end
    return best
end

-- The rows asked for now, in KEYS' order: { {key, spell, units}, ... }.
local function wanted()
    if not (type(HelloCastDB) == "table" and HelloCastDB.on) then return {} end
    local known = book()
    if not known then return {} end
    local rows = {}
    for _, row in ipairs(KEYS) do
        local id
        for _, first in ipairs(row.spells) do
            id = rank(known, first)
            if id ~= false then break end   -- known, or not readable: the next family is not asked
        end
        if id then rows[#rows + 1] = { key = row.key, spell = id, units = row.units } end
    end
    return rows
end

local function same(a, b)
    if #a ~= #b then return false end
    for i, r in ipairs(a) do
        if r.key ~= b[i].key or r.spell ~= b[i].spell then return false end   -- a row's units are KEYS' own table
    end
    return true
end

local owner = CreateFrame("Frame")   -- the events' frame, and the owner of the override bindings
local buttons, bound, made = {}, {}, 0   -- bound: the rows in force; made: the last generation made
local holding, zeroAt, lastFrame = false, nil, nil   -- zeroAt: the first frame up with byte 3 at 0 in this hold

-- Out of combat only: the bindings of `rows` in place of the ones in force, then its generation published.
local function apply(rows)
    ClearOverrideBindings(owner)
    local n = 0
    for _, r in ipairs(rows) do
        for _, u in ipairs(r.units) do
            n = n + 1
            local name = "HelloCastButton" .. n
            local b = buttons[n]
            if not b then
                b = CreateFrame("Button", name, UIParent, "SecureActionButtonTemplate")
                b:RegisterForClicks("AnyDown", "AnyUp")   -- the edge the client's ActionButtonUseKeyDown selects casts
                buttons[n] = b
            end
            b:SetAttribute("type", "spell")
            b:SetAttribute("spell", r.spell)
            b:SetAttribute("unit", u)
            SetOverrideBindingClick(owner, true, MOD[u] .. r.key, name, "LeftButton")
        end
    end
    bound = rows
    if n > 0 then
        made = made + 1   -- 1 to LIMIT, never set back within a load: each generation names one set of the load
        HelloCast.manifest = { generation = made, mods = MOD, rows = rows }
        HelloCast.generation, HelloCast.everSet = made, true
    end
end

-- The hold's end: the rows are read again (a change during the hold is taken). Combat that began during the hold
-- stops it: the generation stays 0, and PLAYER_REGEN_ENABLED asks again.
local function finish()
    holding = false
    if InCombatLockdown() then return end
    apply(made >= LIMIT and {} or wanted())
end

-- Ends the hold when it may: HOLD after the first frame put up with byte 3 at 0 since the hold began; or, with no
-- frame from HelloLink for GONE seconds, at once (no reader sees a strip). Else it looks again when one may hold.
local check
check = function()
    if not holding then return end
    local now = GetTime()
    if zeroAt then
        if now - zeroAt >= HOLD - 1e-6 then finish() end   -- else frameBuilt's own wait is pending
    elseif not lastFrame or now - lastFrame >= GONE - 1e-6 then
        finish()
    else
        C_Timer.After(GONE - (now - lastFrame), check)   -- HelloLink may have stopped: never wait for a frame alone
    end
end

-- HelloLink: a frame put up, its byte 3 `keys`.
function HelloCast.frameBuilt(keys)
    local now = GetTime()
    lastFrame = now
    if holding and keys == 0 and not zeroAt then
        zeroAt = now
        C_Timer.After(HOLD, check)
    end
end

-- A change asked for. In combat nothing changes (PLAYER_REGEN_ENABLED asks again); during the hold its end reads
-- the rows again. Rows equal to the ones in force, published, change nothing. After the LIMIT-th set the only change
-- is to none.
local function request()
    if holding or InCombatLockdown() then return end
    local rows = wanted()
    if same(rows, bound) and (HelloCast.generation ~= 0 or #bound == 0) then return end
    if made >= LIMIT and #bound == 0 then return end   -- the hold's end makes none (finish)
    holding, zeroAt = true, nil
    HelloCast.generation, HelloCast.manifest = 0, nil
    C_Timer.After(HOLD, check)
end

-- The handler and the command first: an event the client does not know must not stop the load.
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
    for _, r in ipairs(bound) do
        for _, u in ipairs(r.units) do keys[#keys + 1] = ("%s %d %s"):format(MOD[u] .. r.key, r.spell, u) end
    end
    local on = type(HelloCastDB) == "table" and HelloCastDB.on
    DEFAULT_CHAT_FRAME:AddMessage(("HelloCast: %s, generation %d%s%s; keys bound: %s"):format(on and "on" or "off",
        HelloCast.generation, InCombatLockdown() and " (a change waits for the combat's end)" or "",
        made >= LIMIT and " (generation limit: /reload)" or "", #keys > 0 and table.concat(keys, ", ") or "none"))
end

-- A learned spell comes with SPELLS_CHANGED.
for _, event in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "SPELLS_CHANGED", "PLAYER_REGEN_ENABLED" }) do
    pcall(owner.RegisterEvent, owner, event)
end
