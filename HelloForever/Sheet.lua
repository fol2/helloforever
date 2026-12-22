-- HelloForever / Sheet.lua
-- The state a fight is pulled with (#489 step 3, docs/plans/489.md): the character sheet and the auras of the player and
-- the pet. Read out of combat on the client's change events, held in memory; a fight's context names the newest read
-- (`ns.StampState`), and only then does its text go into the saved context blobs. docs/SCHEMA.md, "Fight context".
local addonName, ns = ...

local type, pairs, ipairs, pcall, select = type, pairs, ipairs, pcall, select
local floor, huge = math.floor, math.huge
local concat, sort = table.concat, table.sort
local time = time
local isSecret = ns.IsSecret

----------------------------------------------------------------------
-- The sheet: the text of HelloLink's object 34 without its `at` and `ms`, byte for byte (docs/specs/489.md sections 2
-- and 3), so a reader has one format. The two addons load alone, so the code is not shared: tests/sheet_context_test.lua
-- part 11 holds the two texts equal. A change here is a change there.
----------------------------------------------------------------------
local CHANCES = { { "crit", "GetCritChance" }, { "rcrit", "GetRangedCritChance" }, { "hit", "GetHitModifier" },
    { "dodge", "GetDodgeChance" }, { "parry", "GetParryChance" }, { "block", "GetBlockChance" } }

-- The first `count` returns of a call (`ok, ...` as pcall gives them) as JSON, each times `scale` and rounded: one
-- number, or a list. "null" when the call failed or a return is no number of 32 bits; a secret return also puts `path` into
-- `secrets`. Every return is asked about before anything else reads it.
local function returns(secrets, path, count, scale, ok, ...)
    if not ok then return "null" end
    for i = 1, count do
        if isSecret((select(i, ...))) then
            secrets[#secrets + 1] = '"' .. path .. '"'
            return "null"
        end
    end
    local out = {}
    for i = 1, count do
        local v = select(i, ...)
        if type(v) ~= "number" or v ~= v then return "null" end
        v = floor(v * scale + 0.5)
        if v <= -2147483648 or v >= 2147483648 then return "null" end   -- object 34's range (HelloLink, `finite`)
        out[i] = ("%d"):format(v)
    end
    if count == 1 then return out[1] end
    return "[" .. concat(out, ",") .. "]"
end

function ns.SheetText()
    local secrets = {}
    local function value(path, count, scale, fn, ...)
        return returns(secrets, path, count, scale, pcall(fn, ...))   -- a missing getter fails in pcall: null
    end
    local function stats(unit)
        local s = {}
        for i = 1, 5 do s[i] = value(unit .. ".stat." .. i, 4, 1, _G.UnitStat, unit, i) end
        return "[" .. concat(s, ",") .. "]"
    end
    local p = { '"player":{"stat":' .. stats("player"),
        ',"ap":' .. value("player.ap", 3, 1, _G.UnitAttackPower, "player"),
        ',"rap":' .. value("player.rap", 3, 1, _G.UnitRangedAttackPower, "player") }
    for _, c in ipairs(CHANCES) do
        p[#p + 1] = ',"' .. c[1] .. '":' .. value("player." .. c[1], 1, 100, _G[c[2]])
    end
    p[#p + 1] = ',"armor":' .. value("player.armor", 2, 1, _G.UnitArmor, "player") .. '},"pet":'
    local ok, exists = pcall(_G.UnitExists, "pet")
    if ok and isSecret(exists) then
        secrets[#secrets + 1] = '"pet"'
        p[#p + 1] = "null"
    elseif ok and exists == true then
        p[#p + 1] = '{"level":' .. value("pet.level", 1, 1, _G.UnitLevel, "pet")
        p[#p + 1] = ',"stat":' .. stats("pet")
        p[#p + 1] = ',"ap":' .. value("pet.ap", 3, 1, _G.UnitAttackPower, "pet")
        p[#p + 1] = ',"armor":' .. value("pet.armor", 2, 1, _G.UnitArmor, "pet") .. "}"
    else
        p[#p + 1] = "null"
    end
    return '{"secret":[' .. concat(secrets, ",") .. "]," .. concat(p) .. "}"
end

----------------------------------------------------------------------
-- The auras: {"secret":[],"player":[[spell id, stacks, source, points], ...],"pet":[...] or null}, the first 40 helpful
-- and the first 40 harmful together, sorted by spell id. `secret` is ["pet"] when the client keeps secret whether there
-- is a pet, as in the sheet. No time is in it: a renewed buff is the same state. `source` is "player", "pet", "party" (a party
-- or raid member or a pet of one) or null (anyone else, or not known: such a unit's token comes and goes with the
-- player's target and nameplates). `points`: the aura's values, to one decimal; null when not readable.
----------------------------------------------------------------------
local FILTERS = { "HELPFUL", "HARMFUL" }

local function sourceKind(v)
    if isSecret(v) or type(v) ~= "string" then return "null" end
    if v == "player" or v == "pet" then return '"' .. v .. '"' end
    return (v:find("^party") or v:find("^raid")) and '"party"' or "null"
end

local function pointsText(p)
    if isSecret(p) or type(p) ~= "table" then return "null" end
    local out = {}
    for i = 1, #p do
        local v = p[i]
        if isSecret(v) or type(v) ~= "number" or v ~= v or v == huge or v == -huge then return "null" end
        out[i] = ("%.10g"):format(floor(v * 10 + 0.5) / 10)
    end
    return "[" .. concat(out, ",") .. "]"
end

local function bySpell(a, b)
    if a.id ~= b.id then return a.id < b.id end
    return a.text < b.text
end

-- One unit's list, or nil when any of it could not be read (the client refuses aura reads in combat).
local function unitAuras(get, unit)
    local list = {}
    for _, filter in ipairs(FILTERS) do
        for i = 1, 40 do
            local ok, a = pcall(get, unit, i, filter)
            if not ok or isSecret(a) then return nil end
            if type(a) ~= "table" then break end
            local id, stacks = a.spellId, a.applications
            if isSecret(id) or isSecret(stacks) or type(id) ~= "number" then return nil end
            list[#list + 1] = { id = id, text = ("[%d,%d,%s,%s]"):format(id, type(stacks) == "number" and stacks or 0,
                sourceKind(a.sourceUnit), pointsText(a.points)) }
        end
    end
    sort(list, bySpell)
    for i = 1, #list do list[i] = list[i].text end
    return "[" .. concat(list, ",") .. "]"
end

local function aurasText()
    local get = type(_G.C_UnitAuras) == "table" and _G.C_UnitAuras.GetAuraDataByIndex
    if type(get) ~= "function" then return nil end
    local ok, exists = pcall(_G.UnitExists, "pet")
    if not ok then return nil end   -- not known is not "no pet"
    local secret, pet = "", "null"
    if isSecret(exists) then secret = '"pet"' elseif exists == true then pet = unitAuras(get, "pet") end
    local player = unitAuras(get, "player")
    if not player or not pet then return nil end
    return '{"secret":[' .. secret .. '],"player":' .. player .. ',"pet":' .. pet .. "}"
end

----------------------------------------------------------------------
-- The newest read of each kind, in memory: { id, text, at = Unix seconds of the read }
----------------------------------------------------------------------
local PREFIX = { sheet = "s-", auras = "a-" }
local last = {}
local pending = true   -- something changed after the newest read, or a part of that read failed

local function keep(kind, text)
    if not text then return end
    local l = last[kind]
    if not l or l.text ~= text then
        l = { id = PREFIX[kind] .. ns.Hash(text), text = text }
        last[kind] = l
    end
    l.at = time()
end

-- Never in combat: the client refuses the auras there and may keep the stats secret.
local function readState()
    if ns.InCombat() then return end
    keep("sheet", ns.SheetText())
    local auras = aurasText()
    keep("auras", auras)
    pending = auras == nil
end

local function name(c, ctx, kind)
    local l = last[kind]
    if l then ctx[kind], ctx[kind .. "At"] = ns.PutBlob(c, kind, l.id, l.text), l.at end
    return l ~= nil
end

-- Name the newest read on a fight's new context, as it starts. No client call.
function ns.StampState(c, ctx)
    local any = name(c, ctx, "sheet")
    any = name(c, ctx, "auras") or any
    if any and pending then ctx.pending = true end
end

-- When the fight is stored (out of combat): a kind that had no read before the fight gets the first one after it, and
-- `<kind>Late` says so; a stamp made after the start (a fight the addon never saw start) is late too. For a fight on a
-- reused session id, `start` is that fight's own.
function ns.LateState(c, ctx, start)
    for kind in pairs(PREFIX) do
        local missing = not ctx[kind]
        if missing then
            if not last[kind] then readState() end
            name(c, ctx, kind)
        end
        local at = ctx[kind .. "At"]
        -- Set or taken away each time: sessions share a stamp, and a reused session id gets a copy of another fight's.
        ctx[kind .. "Late"] = at and (at > start or missing and at == start) or nil
    end
end

-- For /hello debug: what a fight pulled now would name.
function ns.StateLine()
    local s, a = last.sheet, last.auras
    return ("  context sheet=%s (%ss ago) auras=%s (%ss ago) pending=%s"):format(
        s and s.id or "-", s and time() - s.at or "-", a and a.id or "-", a and time() - a.at or "-", pending and "yes" or "no")
end

----------------------------------------------------------------------
-- When: on a change out of combat (at once, then at most once a second), 2 s after each fight, 3 s after a load
----------------------------------------------------------------------
local function changed()
    pending = true
    if not ns.InCombat() then ns.Debounce("state", 1, readState) end
end

local function unitChanged(unit)
    unit = ns.Plain(unit)
    if unit == "player" or unit == "pet" then changed() end
end

for _, event in ipairs({ "UNIT_AURA", "UNIT_STATS", "UNIT_ATTACK_POWER", "UNIT_RANGED_ATTACK_POWER", "UNIT_RESISTANCES",
    "UNIT_PET" }) do
    ns.On(event, unitChanged)
end
-- crit, hit and the avoidance chances have no event of their own above
for _, event in ipairs({ "PLAYER_EQUIPMENT_CHANGED", "TRAIT_CONFIG_UPDATED", "CHARACTER_POINTS_CHANGED" }) do
    ns.On(event, changed)
end

ns.On("PLAYER_REGEN_ENABLED", function()
    pending = true
    ns.After(2, readState)
end)
ns.On("PLAYER_ENTERING_WORLD", function()
    pending = true
    ns.After(3, readState)
end)
