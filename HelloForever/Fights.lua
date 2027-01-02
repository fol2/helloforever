-- HelloForever / Fights.lua
-- Lossless per-session fight capture from Blizzard's C_DamageMeter (fight log v4).
--
-- Source: Gethe/wow-ui-source `forever`, Blizzard_APIDocumentationGenerated/.
-- * Every meter type (Enum.DamageMeterType 0..10), every source of every type
--   (GetCombatSessionFromID) and every source's spell breakdown incl. per-target details
--   (GetCombatSessionSourceFromID) are copied field by field.
-- * Death recaps via C_DeathRecap, checked for secrets like Details' GetRecapInfoSafe.
-- * Reads start the moment combat ends: PLAYER_REGEN_ENABLED, and
--   ADDON_RESTRICTION_STATE_CHANGED(Combat -> Inactive). The session getters are documented
--   SecretWhenInCombat; if values are still secret a 0.25 s poll retries for 10 s. Unread
--   sessions stay queued and are retried on every later trigger, never dropped.
-- * Session start/end are stamped from DAMAGE_METER_COMBAT_SESSION_UPDATED as Details does.
--   The in-combat handler only writes into a table; no API calls in combat.
-- * A session that vanishes unread (meter reset, relog, list truncation) is logged as a gap
--   record so nothing disappears silently.
-- * A session that is updated after it was read is read again; it is stored as a new
--   revision only if its content actually changed. A re-read is a DIFFERENT fight on a
--   recycled id, and gets its own key instead of overwriting, when the player's own
--   cumulative totals went down, or when the id had left the client's list and came back
--   with other content. A shorter duration alone is not: that is a correction.
-- * A re-read in which a meter type failed that the stored record has is not stored over
--   the good record; it is retried a few times first.
-- * Each record also carries what its pull cost and used (`pull`): XP, health, mana and pet
--   health before and after, the target, and cast counts. Read from plain unit functions at
--   the two combat events and from UNIT_SPELLCAST_SUCCEEDED; a value the client keeps secret
--   is left out. The meter has none of this.
-- * Each record is SerializeJSON -> CompressString(Deflate) -> EncodeBase64, verified by a
--   decode round trip, else stored as JSON text / a plain table. The pipeline exports one
--   file per fight; the in-game log is only trimmed past a size budget, oldest days first,
--   never days newer than FL_KEEP_DAYS.
local addonName, ns = ...

local type, pairs, ipairs, tostring, tonumber, pcall, next = type, pairs, ipairs, tostring, tonumber, pcall, next
local floor, max, min, abs = math.floor, math.max, math.min, math.abs
local sort, concat = table.sort, table.concat
local time = time
local call, isSecret, plain = ns.Call, ns.IsSecret, ns.Plain

local FL_VERSION = 4
local FL_KEEP_DAYS = 7         -- never trim a day newer than this (pipeline runs daily)
local FL_POLL_SEC = 0.25
local FL_POLL_MAX = 40         -- 10 s of fallback polling while values are secret
local FL_CALLS_PER_STEP = 30   -- C_DamageMeter calls per frame step (hitch budget)
local FL_STEP_MS = 6           -- ...and a time budget for the same step
local FL_SUMMARY_KEEP = 50
local FL_TRIMMED_KEEP = 120    -- trimmed-day receipts kept for the pipeline
local FL_DONE_GONE_SEC = 3600  -- forget a read session this long after it left the list
local FL_STALE_MAX = 3         -- re-reads of an "updated" session that found nothing new
local FL_BAD_MAX = 3           -- re-reads that came back worse (a type failed) before one is stored anyway
local FL_BAD_WAIT = 5          -- seconds between such retries
local PULL_LEAD_SEC = 2        -- a session announced this long before combat starts is that pull's
local REGEN_WAIT_SEC = 3       -- the longest wait for the end of combat after the restriction lifted
local CAST_LEAD_SEC = 3        -- a cast that landed this long before combat starts opened the pull
local CAST_RECENT_MAX = 8      -- out-of-combat casts remembered for that
local CAST_SPELLS_MAX = 40     -- different spells counted per pull (player and pet together)
local NAMES_MAX = 60           -- spell names stored with one record
-- Fields documented as SecretValue = true (always secret).
local ALWAYS_SECRET = { specIconID = true }

local function enumValue(enumName, field, documented)
    local E = _G.Enum
    local t = type(E) == "table" and E[enumName]
    local v = type(t) == "table" and t[field]
    if type(v) == "number" then return v end
    return documented
end

local DOC_DM_TYPES = {
    { 0, "DamageDone" }, { 1, "Dps" }, { 2, "HealingDone" }, { 3, "Hps" }, { 4, "Absorbs" },
    { 5, "Interrupts" }, { 6, "Dispels" }, { 7, "DamageTaken" }, { 8, "AvoidableDamageTaken" },
    { 9, "Deaths" }, { 10, "EnemyDamageTaken" },
}

-- All meter types: from Enum at runtime (so new types are picked up), else the documented
-- list. Built once; the enum cannot change during a session.
local typeList
local function meterTypes()
    if typeList then return typeList end
    local E = _G.Enum
    local t = type(E) == "table" and E.DamageMeterType
    local out = {}
    if type(t) == "table" then
        for name, v in pairs(t) do
            if type(name) == "string" and type(v) == "number" then out[#out + 1] = { v, name } end
        end
    end
    if #out == 0 then
        for i, p in ipairs(DOC_DM_TYPES) do out[i] = { p[1], p[2] } end
    end
    sort(out, function(a, b) return a[1] < b[1] end)
    typeList = out
    return out
end

local RESTRICT_COMBAT = enumValue("AddOnRestrictionType", "Combat", 0)

local issecrettable = _G.issecrettable
local isSecretTable = type(issecrettable) == "function" and issecrettable or function() return false end

local function num(v)
    if type(v) == "number" and not isSecret(v) then return v end
    return nil
end

local SECRET = {} -- sentinel: "a value we need is still secret"

-- Deep copy of an API result. Returns SECRET if anything except an ALWAYS_SECRET field is secret.
local function clean(v, depth, skipped, key)
    if isSecret(v) then
        if key and ALWAYS_SECRET[key] then
            skipped[key] = (skipped[key] or 0) + 1
            return nil
        end
        return SECRET
    end
    local tv = type(v)
    if tv == "table" then
        if isSecretTable(v) then return SECRET end
        if depth > 10 then return nil end
        local out = {}
        for k, x in pairs(v) do
            if isSecret(k) then return SECRET end
            local tk = type(k)
            if tk == "string" or tk == "number" then
                local cv = clean(x, depth + 1, skipped, tk == "string" and k or nil)
                if cv == SECRET then return SECRET end
                if cv ~= nil then out[k] = cv end
            end
        end
        return out
    elseif tv == "number" or tv == "string" or tv == "boolean" then
        return v
    end
    return nil
end

local flStatus = {
    state = "idle", lastReason = nil, lastAt = nil, steps = 0, waits = 0, polls = 0,
    stored = 0, gaps = 0, errors = 0, lastError = nil, encode = nil, lastMs = nil, maxMs = 0,
    pending = 0, unchanged = 0, rekeyed = 0, badReads = 0,
}
ns.fightStatus = flStatus

local flChar

local function flDB()
    local c = ns.Char()
    if c == flChar then return c end
    local f = c.fightLog
    if type(f) ~= "table" then
        f = { v = FL_VERSION }
        c.fightLog = f
    end
    f.days = f.days or {}
    f.index = f.index or {}
    f.trimmed = f.trimmed or {}
    local tr = c.fightTrack
    if type(tr) ~= "table" then
        tr = {}
        c.fightTrack = tr
    end
    tr.sessions = tr.sessions or {}
    tr.done = tr.done or {}
    tr.maxDone = tr.maxDone or 0
    tr.resets = tr.resets or 0
    c.fightSummary = c.fightSummary or {}
    flChar = c
    return c
end

local function track()
    return flDB().fightTrack
end

-- Last session id handled while in combat. The meter event repeats for the same id all
-- fight long; once it has been noted, the repeats return at once.
local hotSid

-- What the character went into the current pull with: { ctx = context ids, mh = MH sample },
-- taken at PLAYER_REGEN_DISABLED and dropped when combat ends. Each session that starts
-- during the pull keeps a reference, so a fight read late (chain pull, /reload catch-up)
-- still carries its own pre-pull context and not the latest one. `st` is the pull stats table.
-- (`pull` itself is declared with the cast handler above.)
-- The most recent pull's stamp, kept after combat ends: the best guess for a fight that
-- turns out, at read time, to be a different one on a recycled session id.
local lastPull

----------------------------------------------------------------------
-- Pull stats: what the meter does not have. One table per pull (PLAYER_REGEN_DISABLED to
-- PLAYER_REGEN_ENABLED), shared by every session that starts in it, like the context stamp.
----------------------------------------------------------------------
-- Health, mana and XP right now. Plain unit reads; a secret or missing value is nil.
local function vitals()
    local v = {
        xp = call(_G.UnitXP, "player"), xpMax = call(_G.UnitXPMax, "player"),
        level = call(_G.UnitLevel, "player"),
        hp = call(_G.UnitHealth, "player"), hpMax = call(_G.UnitHealthMax, "player"),
        mp = call(_G.UnitPower, "player"), mpMax = call(_G.UnitPowerMax, "player"),
    }
    if call(_G.UnitExists, "pet") then
        v.petHp, v.petHpMax = call(_G.UnitHealth, "pet"), call(_G.UnitHealthMax, "pet")
    end
    for k, x in pairs(v) do
        if type(x) ~= "number" then v[k] = nil end
    end
    return v
end

-- The target when combat starts: usually the mob that was pulled. Nil without a target.
local function targetNow()
    if not call(_G.UnitExists, "target") then return nil end
    local name = call(_G.UnitName, "target")
    if type(name) ~= "string" then return nil end
    local level, cls, kind = call(_G.UnitLevel, "target"), call(_G.UnitClassification, "target"),
        call(_G.UnitCreatureType, "target")
    return {
        name = name,
        level = type(level) == "number" and level or nil,
        classification = type(cls) == "string" and cls or nil,
        creatureType = type(kind) == "string" and kind or nil,
    }
end

-- Out-of-combat player casts, newest last: { at = GetTime(), id = spellID }.
local recentCasts = {}

local function countCast(st, unit, id)
    local field = unit == "pet" and "petCasts" or "casts"
    local t = st[field]
    local k = tostring(id)
    if t and t[k] then
        t[k] = t[k] + 1
    elseif (st.nSpells or 0) < CAST_SPELLS_MAX then
        if not t then
            t = {}
            st[field] = t
        end
        t[k] = 1
        st.nSpells = (st.nSpells or 0) + 1
    else
        st.castsDropped = (st.castsDropped or 0) + 1
    end
end

local function newPullStats()
    local st = { t0 = time(), start = vitals(), target = targetNow() }
    -- A cast that landed just before combat started opened this pull (a cast-time shot
    -- completes, then the mob reacts). Older casts belong to no pull.
    local now = _G.GetTime()
    for i = 1, #recentCasts do
        local c = recentCasts[i]
        if now - c.at <= CAST_LEAD_SEC then
            countCast(st, "player", c.id)
            st.lead = (st.lead or 0) + 1
        end
    end
    recentCasts = {}
    return st
end

-- True from PLAYER_REGEN_DISABLED to PLAYER_REGEN_ENABLED, and when the addon loads in combat.
-- Kept apart from the stats table: a pull whose stats could not be read is still combat.
local fighting = false

-- UNIT_SPELLCAST_SUCCEEDED. In combat: table writes only, no API call; a cast in a combat
-- without a stats table is dropped, never kept as an opener for a later pull.
local pull -- defined below; the handler needs the upvalue
local function onCast(unit, _, spellID)
    unit = plain(unit)
    if unit ~= "player" and unit ~= "pet" then return end
    spellID = plain(spellID)
    if type(spellID) ~= "number" then return end
    if fighting then
        local st = pull and pull.st
        if st then countCast(st, unit, spellID) end
    elseif unit == "player" then
        local n = #recentCasts
        if n >= CAST_RECENT_MAX then
            table.remove(recentCasts, 1)
            n = n - 1
        end
        recentCasts[n + 1] = { at = _G.GetTime(), id = spellID }
    end
end

-- Names of the spells in a record: the player's damage and damage-taken rows and the casts.
-- Called when the record is read (out of combat). Reports then need no spell database.
local function spellNames(rec)
    local names, n = {}, 0
    local function add(id)
        id = tonumber(id)
        if not id or id <= 0 or n >= NAMES_MAX then return end
        local k = tostring(id)
        if names[k] then return end
        local name = ns.SpellName(id)
        if type(name) == "string" and name ~= "" then
            names[k] = name
            n = n + 1
        end
    end
    local p = rec.pull
    if type(p) == "table" then
        for k in pairs(p.casts or {}) do add(k) end
        for k in pairs(p.petCasts or {}) do add(k) end
    end
    for _, typeName in ipairs({ "DamageDone", "DamageTaken" }) do
        local ty = rec.types and rec.types[typeName]
        if type(ty) == "table" and type(ty.combatSources) == "table" and type(ty.bySource) == "table" then
            for i, src in ipairs(ty.combatSources) do
                local by = src.isLocalPlayer and ty.bySource[i]
                if type(by) == "table" and type(by.combatSpells) == "table" then
                    for _, sp in ipairs(by.combatSpells) do add(sp.spellID) end
                end
            end
        end
    end
    return n > 0 and names or nil
end

-- The current gear / talents / pet hashes as a new table, with the newest read of the sheet and the
-- auras (Sheet.lua). Table copies, and a blob put in the saved data when it is new: no API calls.
local function contextNow(c)
    local ids = c.contextIds
    if type(ids) ~= "table" then return nil end
    local ctx = { gear = ids.gear, talents = ids.talents, pet = ids.pet }
    pcall(ns.StampState, c, ctx)   -- an extra, as the pull stats: a fault in it never costs the fight
    return ctx
end

-- DAMAGE_METER_CURRENT_SESSION_UPDATED (Details treats it as "new session").
function ns.FightsNewCurrent()
    hotSid = nil
    track().newPending = time()
end

-- Called from DAMAGE_METER_COMBAT_SESSION_UPDATED (also in combat): O(1), no API calls.
-- Returns true when a session that was already read has changed since.
function ns.FightsSeen(sid)
    local c = flDB()
    local tr = c.fightTrack
    local s = tr.sessions[sid]
    local d = tr.done[sid]
    local seen = s and s.was or d
    if seen then seen.proof = nil end   -- it changes: what a look at its length proved is over (prove)
    -- Known id: same session still updating, unless a new session was announced and this id
    -- was already read (ids restarted, e.g. after a meter reset): then it's a new fight.
    if s and not (tr.newPending and d) then
        if d then
            s.dirty = true
            return true
        end
        return false
    end
    local now = time()
    -- A session we are not tracking (or one announced as new) under an id that carries a
    -- "read" marker. If the client announced a new session, the marker belongs to an
    -- earlier fight: drop it. If not, keep it and let the read decide (`re`). The client also announces
    -- a session it just ended again: the dropped marker stays on the new one (`was`) for finishRecord.
    local was
    if d and (s or tr.newPending) then
        was = d
        tr.done[sid] = nil
        d = nil
    end
    tr.newPending = nil
    -- the previous open session ended when this one started
    for osid, os in pairs(tr.sessions) do
        if osid < sid and not os.stop then os.stop = now end    end
    -- Outside a pull (the meter event can beat PLAYER_REGEN_DISABLED) the hashes of this
    -- very moment are the pre-pull context; MH is then sampled when the fight is read.
    local ctx, mh, st
    if pull then ctx, mh, st = pull.ctx, pull.mh, pull.st else ctx = contextNow(c) end
    tr.sessions[sid] = { start = now, re = d and true or nil, ctx = ctx, mh = mh, pull = st, was = was,
        joined = s and s.joined }
    return false
end

local function stampStop(now)
    for _, s in pairs(track().sessions) do
        if not s.stop then s.stop = now end
    end
end

local function fightsBlocked()
    -- `fighting` too: the client ends its lockdown just before PLAYER_REGEN_ENABLED, which stamps the end.
    if fighting or ns.InCombat() then return "combat" end
    local RA = _G.C_RestrictedActions
    if type(RA) == "table" and type(RA.GetAddOnRestrictionState) == "function" then
        local ok, state = pcall(RA.GetAddOnRestrictionState, RESTRICT_COMBAT)
        if not ok then return "restriction_err" end
        if isSecret(state) then return "restriction_secret" end
        if type(state) == "number" and state > 0 then return "restricted" end
    end
    return nil
end

----------------------------------------------------------------------
-- Encoding: JSON -> Deflate -> Base64, verified by decoding again.
----------------------------------------------------------------------
local DEFLATE = enumValue("CompressionMethod", "Deflate", 0)
-- Records are written once and kept for days: spend the extra encode time on size.
local LEVEL_SIZE = enumValue("CompressionLevel", "OptimizeForSize", 2)
local levelOK = true

-- Returns blob, bytes, how, and the JSON text (nil for a plain table).
local function encodeRecord(rec)
    local EU = _G.C_EncodingUtil
    if type(EU) == "table" and type(EU.SerializeJSON) == "function"
        and type(EU.CompressString) == "function" and type(EU.EncodeBase64) == "function" then
        local ok, json = pcall(EU.SerializeJSON, rec)
        if ok and type(json) == "string" and json ~= "" then
            local ok2, z
            if levelOK then
                ok2, z = pcall(EU.CompressString, json, DEFLATE, LEVEL_SIZE)
                if not ok2 or type(z) ~= "string" then levelOK = false end
            end
            if not levelOK then ok2, z = pcall(EU.CompressString, json, DEFLATE) end
            local ok3, b64 = false, nil
            if ok2 and type(z) == "string" then ok3, b64 = pcall(EU.EncodeBase64, z) end
            if ok3 and type(b64) == "string" and b64 ~= "" then
                local verified = false
                if type(EU.DecodeBase64) == "function" and type(EU.DecompressString) == "function" then
                    local okd, raw = pcall(EU.DecodeBase64, b64)
                    local oku, back = false, nil
                    if okd and type(raw) == "string" then oku, back = pcall(EU.DecompressString, raw, DEFLATE) end
                    verified = oku and back == json
                end
                if verified then
                    local blob = "d1:" .. b64
                    return blob, #blob, "deflate", json
                end
            end
            -- compression unavailable or round trip failed: keep the JSON text itself
            local blob = "j1:" .. json
            return blob, #blob, "json", json
        end
    end
    -- last resort: the plain Lua table (always lossless, just bigger)
    return rec, 4000, "table"
end

-- Decode a stored blob back into a record table (used by the fight window, on demand).
local function decodeBlob(blob)
    if type(blob) == "table" then return blob end
    if type(blob) ~= "string" then return nil, "no data" end
    local EU = _G.C_EncodingUtil
    if type(EU) ~= "table" or type(EU.DeserializeJSON) ~= "function" then return nil, "no decoder" end
    local tag = blob:sub(1, 3)
    local json
    if tag == "d1:" then
        local okd, raw = pcall(EU.DecodeBase64, blob:sub(4))
        if not okd or type(raw) ~= "string" then return nil, "base64" end
        local oku, back = pcall(EU.DecompressString, raw, DEFLATE)
        if not oku or type(back) ~= "string" then return nil, "inflate" end
        json = back
    elseif tag == "j1:" then
        json = blob:sub(4)
    else
        return nil, "unknown format"
    end
    local ok, rec = pcall(EU.DeserializeJSON, json)
    if not ok or type(rec) ~= "table" then return nil, "json" end
    return rec
end

local function dayOf(t) return date("%Y-%m-%d", t or time()) end

----------------------------------------------------------------------
-- Storage: per-day buckets, a running byte total, budget trim
----------------------------------------------------------------------
local function budgetBytes()
    local mb = tonumber(ns.settings and ns.settings.budgetMB) or ns.DEFAULTS.budgetMB
    if mb < 1 then mb = 1 elseif mb > 20 then mb = 20 end
    return mb * 1024 * 1024
end
ns.FightsBudgetBytes = budgetBytes

-- The byte total is recounted once per session (older saves may not carry it) and kept
-- up to date by deltas afterwards, instead of walking every day on each store.
local syncedLog

local function syncBytes(f)
    if syncedLog == f and type(f.bytes) == "number" then return end
    local total = 0
    for _, b in pairs(f.days) do total = total + (b.bytes or 0) end
    f.bytes = total
    syncedLog = f
end

local function dropDay(f, d, how)
    local b = f.days[d]
    if not b then return 0 end
    local keys = b.keys or {}
    f.trimmed[d] = { n = #keys, bytes = b.bytes, at = time(), keys = concat(keys, ","), how = how }
    for i = 1, #keys do f.index[keys[i]] = nil end
    f.days[d] = nil
    f.bytes = (f.bytes or 0) - (b.bytes or 0)
    return #keys
end

-- Receipts of trimmed days are for the pipeline's own bookkeeping; keep the newest ones.
local function capTrimmed(f)
    local days = {}
    for d in pairs(f.trimmed) do days[#days + 1] = d end
    if #days <= FL_TRIMMED_KEEP then return end
    sort(days)
    for i = 1, #days - FL_TRIMMED_KEEP do
        f.trimmed[days[i]] = nil
        f.trimmedDropped = (f.trimmedDropped or 0) + 1
    end
end

local function trimFightLog(c)
    local f = c.fightLog
    syncBytes(f)
    local budget = budgetBytes()
    if f.bytes <= budget then return end
    local days = {}
    for d in pairs(f.days) do days[#days + 1] = d end
    sort(days)
    local cutoff = dayOf(time() - FL_KEEP_DAYS * 86400)
    local dropped = false
    for i = 1, #days do
        local d = days[i]
        if f.bytes <= budget or d >= cutoff then break end
        dropDay(f, d)
        dropped = true
    end
    if dropped then capTrimmed(f) end
end

-- Manual purge: drop every day older than `days` days, whatever the budget says.
-- Returns fights dropped, day buckets dropped.
function ns.FightsPurge(days)
    local c = flDB()
    local f = c.fightLog
    syncBytes(f)
    local cutoff = dayOf(time() - days * 86400)
    local old = {}
    for d in pairs(f.days) do
        if d < cutoff then old[#old + 1] = d end
    end
    local fights = 0
    for i = 1, #old do fights = fights + dropDay(f, old[i], "purge") end
    if #old > 0 then capTrimmed(f) end
    return fights, #old
end

local function deflatedBytes(blob)
    if type(blob) ~= "string" or blob:sub(1, 3) ~= "d1:" then return nil end
    local b64 = blob:sub(4)
    local pads = #(b64:match("=*$"))
    return #b64 / 4 * 3 - pads
end

-- What the strip takes of one record, less the format byte and the 2-byte check: 64 chunks of 63 bytes, the shortest
-- row that holds the largest record measured, and of 128, the full row (docs/specs/449.md section 3 A).
local STRIP_FITS = { 64 * 63 - 3, 64 * 128 - 3 }

local function contentBytes(blob) return deflatedBytes(blob) or #blob - 3 end

-- The strip's copy of a stored record (Outbox.lua, #449): the same text; but where only the sheet and the auras (#489)
-- push the record past a limit, a text without them, so a record that went before they came still goes.
local function putStrip(rec, blob, how, json)
    local ctx = rec.context
    if type(blob) == "string" and ctx and (ctx.sheet or ctx.auras) and contentBytes(blob) > STRIP_FITS[1] then
        local lean = {}
        for k, v in pairs(rec) do lean[k] = v end
        lean.context = { gear = ctx.gear, talents = ctx.talents, pet = ctx.pet, approx = ctx.approx }
        local b, _, h, j = encodeRecord(lean)
        for _, fit in ipairs(STRIP_FITS) do
            if type(b) == "string" and contentBytes(blob) > fit and contentBytes(b) <= fit then blob, how, json = b, h, j end
        end
    end
    ns.OutboxPut(rec.key, rec.rev, blob, how, json)
end

-- Put a record into its day bucket; replaces in place if the key already exists (newer rev).
local function storeRecord(c, rec)
    local f = c.fightLog
    syncBytes(f)
    local blob, size, how, json = encodeRecord(rec)
    flStatus.encode = how
    putStrip(rec, blob, how, json)
    local day = f.index[rec.key]
    local b, idx
    if day and f.days[day] then
        b = f.days[day]
        local keys = b.keys
        for i = #keys, 1, -1 do
            if keys[i] == rec.key then idx = i break end
        end
    end
    if not idx then
        day = dayOf(rec.start)
        b = f.days[day]
        if not b then
            b = { keys = {}, data = {}, sizes = {}, bytes = 0 }
            f.days[day] = b
        end
        idx = #b.keys + 1
        b.keys[idx] = rec.key
    end
    local delta = size - (b.sizes[idx] or 0)
    b.bytes = (b.bytes or 0) + delta
    b.data[idx] = blob
    b.sizes[idx] = size
    f.index[rec.key] = day
    f.bytes = f.bytes + delta
    trimFightLog(c)
end

-- `/hello fights test big` (docs/specs/449.md section 5): a synthetic record of at least BIG_BYTES deflated bytes
-- (the largest record measured), handed to the outbox only: the fight log never holds it, and its `test` field
-- tells every reader what it is. Its padding is a fixed pseudo-random text that Deflate cannot shrink much; a
-- binary search finds the shortest padding that gives BIG_BYTES, so the record also fits 64 chunks of 63 bytes.
local BIG_BYTES, BIG_PAD_MAX = 4010, 8192
local BIG_ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
local bigSeq = 0
local bigPad

function ns.FightsTestBig()
    local why = fightsBlocked()   -- up to 15 compressions: never in combat or under its restriction (#753 review)
    if why then
        _G.print(ns.PREFIX .. ": no test record now (" .. why .. "): try again out of combat.")
        return
    end
    if not bigPad then
        local x, out = 20261214, {}
        for i = 1, BIG_PAD_MAX do
            x = x * 16807 % 2147483647   -- Park-Miller: exact in a double
            local j = x % 64 + 1
            out[i] = BIG_ALPHABET:sub(j, j)
        end
        bigPad = concat(out)
    end
    bigSeq = bigSeq + 1
    local now = time()
    local rec = { v = FL_VERSION, key = ns.MakeFightKey(nil, now, 0, bigSeq), rev = 1, test = "big",
        name = "HelloForever test record", start = now, stop = now, dur = 0, char = ns.CharKey() }
    local function encodeWith(n)
        rec.pad = bigPad:sub(1, n)
        local blob, _, how, json = encodeRecord(rec)
        return deflatedBytes(blob), blob, how, json
    end
    local most = encodeWith(BIG_PAD_MAX)
    if not most or most < BIG_BYTES then
        _G.print(ns.PREFIX .. ": no test record: the client's compression is not there, or gave too few bytes.")
        return
    end
    local lo, hi = 0, BIG_PAD_MAX   -- encodeWith(hi) gives BIG_BYTES or more
    while lo < hi do
        local mid = floor((lo + hi) / 2)
        local got = encodeWith(mid)
        if got and got >= BIG_BYTES then hi = mid else lo = mid + 1 end
    end
    local bytes, blob, how, json = encodeWith(hi)
    if not bytes or bytes < BIG_BYTES then   -- the last compression failed or fell short: put nothing (#753 review)
        _G.print(ns.PREFIX .. ": no test record: the last compression failed.")
        return
    end
    ns.OutboxPut(rec.key, rec.rev, blob, how, json)
    _G.print(("%s: test record %s, %d deflated bytes, in the outbox."):format(ns.PREFIX, rec.key, bytes))
end

function ns.FightLine(r)
    if r.gap then
        return ("%s |cffff8800GAP|r session %s (%s)"):format(date("%H:%M", r.t or 0), tostring(r.key), tostring(r.gap))
    end
    return ("%s %s %ss dmg %s (%s dps)%s heal %s taken %s%s%s"):format(
        date("%H:%M", r.t or 0), tostring(r.name), tostring(r.dur or 0),
        ns.FmtNum(r.dmg), tostring(floor((r.dps or 0) * 10 + 0.5) / 10),
        (r.pet or 0) > 0 and (" pet " .. ns.FmtNum(r.pet)) or "",
        ns.FmtNum(r.heal), ns.FmtNum(r.taken),
        r.died and " |cffff4040DIED|r" or "",
        (r.rev or 1) > 1 and (" rev" .. r.rev) or "")
end

local function mine(rec, typeName)
    local ty = rec.types and rec.types[typeName]
    if type(ty) ~= "table" or type(ty.combatSources) ~= "table" then return nil, nil end
    for i, src in ipairs(ty.combatSources) do
        if src.isLocalPlayer then return src, ty.bySource and ty.bySource[i] end
    end
    return nil, nil
end

----------------------------------------------------------------------
-- Baseline (docs/specs/93.md): the last fights against one enemy at one player level.
-- Reads only the saved record (plain numbers); calls no client function.
----------------------------------------------------------------------
local BL_KEEP, BL_KEYS = 10, 200
local stripKey -- the fight the strip's object 12 was last set for (setStrip, below)

-- Start order of two fights, from their keys (the key holds the start, the session id and seq).
local function keyStart(key)
    local p = ns.ParseFightKey(key)
    if not p then return 0, 0, 0 end
    return p.start or 0, p.sid or 0, p.seq or 0
end
local function startsBefore(a, b)
    local s1, i1, q1 = keyStart(a)
    local s2, i2, q2 = keyStart(b)
    if s1 ~= s2 then return s1 < s2 end
    if i1 ~= i2 then return i1 < i2 end
    return q1 < q2
end

-- The baseline key, the enemy's name and the fight to store; nil when the fight does not count.
local function baselineOf(rec)
    local p = rec.pull
    if type(p) ~= "table" or p.approx or type(p.start) ~= "table" then return nil end
    local lvl = p.start.level
    if type(lvl) ~= "number" then return nil end
    -- Evidence of no level change since the pull started: its stop level, else the read level.
    local stop = type(p.stop) == "table" and p.stop.level or nil
    if stop ~= nil then
        if stop ~= lvl then return nil end
    elseif rec.lvl ~= lvl then
        return nil
    end
    local en = rec.types and rec.types.EnemyDamageTaken
    local list = type(en) == "table" and en.combatSources
    if type(list) ~= "table" or #list ~= 1 or type(list[1]) ~= "table" then return nil end
    local id = list[1].sourceCreatureID
    if type(id) ~= "number" or id <= 0 then return nil end

    local dur = rec.dur
    if type(dur) ~= "number" or dur <= 0 or dur ~= dur then dur = nil end -- NaN is not a length
    local function total(typeName)
        local row = mine(rec, typeName)
        local v = row and row.totalAmount
        if type(v) == "number" and v >= 0 then return v end
        return nil
    end
    local dmg = total("DamageDone")
    local died -- unknown unless the Deaths type was read
    local dt = rec.types.Deaths
    if type(dt) == "table" and type(dt.combatSources) == "table" then
        local row = mine(rec, "Deaths")
        died = row ~= nil and type(row.deathRecapID) == "number" and row.deathRecapID ~= 0
    end
    local name = type(list[1].name) == "string" and list[1].name or rec.name
    return tostring(id) .. ":" .. tostring(lvl), name, {
        key = rec.key, dur = dur, dps = (dmg and dur) and dmg / dur or nil, taken = total("DamageTaken"), died = died,
    }
end

-- Put a record's fight into c.baseline, as its last revision says.
-- Returns the baseline key, the enemy's name, the fight and the key's earlier fights (the
-- fights stored before this one went in, without it), or nil when the fight does not count
-- or started before the last reset.
local function updateBaseline(c, rec)
    local bl = c.baseline
    if type(bl) ~= "table" then
        bl = {}
        c.baseline = bl
    end
    -- A fight is in the table at most once: drop what an earlier revision stored.
    for k, e in pairs(bl) do
        local fs = type(e) == "table" and e.fights
        if type(fs) ~= "table" then
            bl[k] = nil
        else
            local n = #fs
            for i = n, 1, -1 do
                if type(fs[i]) ~= "table" or fs[i].key == rec.key then table.remove(fs, i) end
            end
            if #fs == 0 then
                bl[k] = nil
            elseif #fs < n then
                e.t = (keyStart(fs[#fs].key)) -- the latest fight may have left
            end
        end
    end
    local bkey, name, fight = baselineOf(rec)
    if not bkey then return nil end
    -- The earlier fights, taken before this one goes in: an eleventh fight is compared with
    -- the ten before it, not with the nine left after the oldest leaves.
    local earlier = {}
    local old = bl[bkey]
    if old then
        for i, x in ipairs(old.fights) do earlier[i] = x end
    end
    local resetAt = c.baselineResetAt
    if type(resetAt) == "number" and keyStart(rec.key) < resetAt then return nil end -- left out: not counted
    local e = bl[bkey]
    if not e then
        local n, oldK, oldT = 0, nil, nil
        for k, x in pairs(bl) do
            n = n + 1
            local t = tonumber(x.t) or 0
            if not oldT or t < oldT then oldK, oldT = k, t end
        end
        if n >= BL_KEYS then bl[oldK] = nil end
        e = { fights = {} }
        bl[bkey] = e
    end
    local fs = e.fights
    local at = #fs + 1
    while at > 1 and startsBefore(fight.key, fs[at - 1].key) do at = at - 1 end
    table.insert(fs, at, fight)
    while #fs > BL_KEEP do table.remove(fs, 1) end -- the 10 that started last stay
    e.name = name
    e.t = (keyStart(fs[#fs].key)) -- the start of its latest fight
    return bkey, name, fight, earlier
end
ns.FightsBaseline = updateBaseline

-- /hello baseline reset: empty the table; a fight that started before now is not put in again.
function ns.FightsBaselineReset()
    local c = ns.Char()
    c.baseline = {}
    c.baselineResetAt = time()
    _G.HelloForeverBaseline, stripKey = nil, nil -- the strip's object 12 says null again
end

-- The median of one number over the earlier fights that know it, and how many know it.
-- With an even count it is the mean of the two middle values.
local function median(fights, field)
    local v = {}
    for _, x in ipairs(fights) do
        local n = x[field]
        if type(n) == "number" then v[#v + 1] = n end
    end
    sort(v)
    local n = #v
    if n == 0 then return nil, 0 end
    if n % 2 == 1 then return v[(n + 1) / 2], n end
    return (v[n / 2] + v[n / 2 + 1]) / 2, n
end

local BL_MIN = 3        -- earlier fights that must know a number before it is compared
local BL_DOT = " \194\183 " -- " · " between the parts of the line

-- How many of the earlier fights died, and how many know whether they died.
local function deaths(earlier)
    local died, known = 0, 0
    for _, x in ipairs(earlier) do
        if type(x.died) == "boolean" then
            known = known + 1
            if x.died then died = died + 1 end
        end
    end
    return died, known
end

-- The numbers of a fight against its earlier fights: the chat line and the assistant's `fight`
-- card are both made from this (docs/specs/115.md, section 4). Plain numbers only.
-- parts: { field, this, usual } for each of dur, dps, taken that this fight knows; usual is
-- nil when fewer than BL_MIN earlier fights know it. died: this fight died; diedUsual and
-- diedKnown: how many earlier fights died, when at least BL_MIN know it.
function ns.BaselineCompare(fight, earlier)
    local cmp = { parts = {}, compared = false, earlier = #earlier, died = fight.died == true }
    for _, field in ipairs({ "dur", "dps", "taken" }) do
        local this = fight[field]
        if type(this) == "number" then -- a number this fight does not know is left out
            local usual, n = median(earlier, field)
            if n < BL_MIN then usual = nil else cmp.compared = true end
            cmp.parts[#cmp.parts + 1] = { field = field, this = this, usual = usual }
        end
    end
    local died, known = deaths(earlier)
    if known >= BL_MIN then cmp.diedUsual, cmp.diedKnown = died, known end
    return cmp
end

-- The usual numbers of one key, before a fight (the assistant's `target` card): the median
-- length and damage taken of its fights when at least BL_MIN know each, and the deaths. nil
-- when the key holds fewer than BL_MIN fights. Plain numbers from the saved table only.
function ns.BaselineUsual(bkey)
    local c = ns.Char()
    local e = type(c.baseline) == "table" and c.baseline[bkey]
    local fs = type(e) == "table" and e.fights
    if type(fs) ~= "table" or #fs < BL_MIN then return nil end
    local u = { n = #fs, name = e.name }
    local dur, nd = median(fs, "dur")
    local taken, nt = median(fs, "taken")
    if nd >= BL_MIN then u.dur = dur end
    if nt >= BL_MIN then u.taken = taken end
    local died, known = deaths(fs)
    if known >= BL_MIN then u.died, u.known = died, known end
    u.anyDied = died > 0 -- a death seen, also when fewer than BL_MIN fights know whether they died
    return u
end

local BL_FMT = { dur = { "%s s", "%s s" }, dps = { "%s dps", "%s" }, taken = { "taken %s", "%s" } }

-- The chat line after a counted fight (docs/specs/93.md, section 3).
function ns.BaselineLine(bkey, name, fight, earlier)
    local level = tostring(bkey):match(":(%-?%d+)$") or "?"
    local head = ("%s (lvl %s): "):format(tostring(name or "?"), level)
    local cmp = ns.BaselineCompare(fight, earlier)
    local parts = {}
    for i, p in ipairs(cmp.parts) do
        local fmt = BL_FMT[p.field]
        parts[i] = fmt[1]:format(ns.FmtNum(p.this))
        if p.usual then parts[i] = parts[i] .. ", usual " .. fmt[2]:format(ns.FmtNum(p.usual)) end
    end
    local out
    if cmp.compared then
        out = head .. concat(parts, BL_DOT) .. (" (%d fights)"):format(cmp.earlier)
    else
        out = head .. ("first fights, %d so far"):format(cmp.earlier + 1)
    end
    if cmp.died then
        out = out .. BL_DOT .. "DIED"
        if cmp.diedKnown then out = out .. (" (usual: %d of %d died)"):format(cmp.diedUsual, cmp.diedKnown) end
    end
    return out
end

-- The strip's object 12 (docs/specs/93.md, section 4). HelloLink reads this plain global with
-- rawget and calls nothing here. It is not saved: a reload leaves it nil until the next counted
-- fight. `stripKey` is the key of the fight it was last set for, also when that went to
-- `counted = false`, so that a revision of that fight sets it again.
local function triple(fight, earlier, field)
    local usual, n = median(earlier, field)
    return { fight[field], n >= BL_MIN and usual or nil, n }
end
local function setStrip(rec, bkey, name, fight, earlier)
    stripKey = rec.key
    local b = { fight = rec.key, rev = rec.rev or 1, counted = bkey ~= nil }
    if bkey then
        local id, level = tostring(bkey):match("^(%d+):(%-?%d+)$")
        local died, known = deaths(earlier)
        b.id, b.level, b.name = tonumber(id), tonumber(level), name
        b.dur, b.dps, b.taken = triple(fight, earlier, "dur"), triple(fight, earlier, "dps"), triple(fight, earlier, "taken")
        b.died = { fight.died, known >= BL_MIN and died or nil, known }
    end
    _G.HelloForeverBaseline = b
end

-- Compact row for /hello fights and the fight window (no decoding needed to list fights).
local function summarize(c, rec)
    local s = { key = rec.key, t = rec.start, dur = rec.dur, name = rec.name, rev = rec.rev, gap = rec.gap }
    local d, dsp = mine(rec, "DamageDone")
    s.dmg = d and d.totalAmount or 0
    s.dps = d and d.amountPerSecond or 0
    local pet = 0
    if type(dsp) == "table" and type(dsp.combatSpells) == "table" then
        for _, sp in ipairs(dsp.combatSpells) do
            if type(sp.creatureName) == "string" and sp.creatureName ~= "" then pet = pet + (sp.totalAmount or 0) end
        end
    end
    s.pet = pet
    local h = mine(rec, "HealingDone")
    s.heal = h and h.totalAmount or 0
    local tk = mine(rec, "DamageTaken")
    s.taken = tk and tk.totalAmount or 0
    local dd = mine(rec, "Deaths")
    s.died = (dd and type(dd.deathRecapID) == "number" and dd.deathRecapID ~= 0) or false

    local sum = c.fightSummary
    local inRing, prev = false, nil
    for i = #sum, 1, -1 do
        if sum[i].key == s.key then
            prev, sum[i], inRing = sum[i], s, true
            break
        end
    end
    if not inRing then
        sum[#sum + 1] = s
        ns.TrimHead(sum, FL_SUMMARY_KEEP, 0)
    end
    local bkey, bname, bfight, earlier
    if not s.gap then bkey, bname, bfight, earlier = updateBaseline(c, rec) end
    -- A later revision of a fight is not a new fight, even if its row left the ring.
    local isNew = not inRing and (rec.rev or 1) == 1
    if isNew and ns.settings and ns.settings.announce and not s.gap then
        pcall(print, ns.PREFIX .. " " .. ns.FightLine(s))
    end
    -- The baseline line: only for a counted new fight. A display line never breaks the record path.
    if isNew and bkey and ns.settings and ns.settings.baseline then
        pcall(function() print(ns.PREFIX .. " " .. ns.BaselineLine(bkey, bname, bfight, earlier)) end)
    end
    -- The strip's object 12: a counted new fight, or any revision of the fight it was last set for.
    if not s.gap and ((isNew and bkey) or (stripKey ~= nil and rec.key == stripKey)) then
        pcall(setStrip, rec, bkey, bname, bfight, earlier)
    end
    -- The assistant's fight card (docs/specs/115.md): after the record is saved, never in its way.
    if isNew and not s.gap and ns.AssistFight then
        pcall(ns.AssistFight, bkey, bname, bfight, earlier)
    end
    ns.Notify("FIGHT", s, isNew, prev)
    return s
end

local function uniqueKey(c, start, sid)
    local inst = ns.InstallId()
    local idx = c.fightLog.index
    local seq, key = 1, ns.MakeFightKey(inst, start, sid, 1)
    while idx[key] do -- never overwrite a different fight that happens to share the key
        seq = seq + 1
        key = ns.MakeFightKey(inst, start, sid, seq)
    end
    return key
end

-- A tracked session goes before it was read. One announced again outside a pull may be the fight already
-- read: its marker comes back, to compare with if the session is listed again. Any other is a gap; one from just
-- before a pull (`lead`), or in it with no restart of the ids seen, may be either, so it gets both. So another
-- fight on that id, outside the player's combat and never listed again, leaves no gap record.
local function storeGap(c, sid, s, why)
    if s.was and (not s.was.restart or not s.pull or s.lead) then
        c.fightTrack.done[sid] = s.was
        if not s.pull then return end
    end
    local key = uniqueKey(c, s.start or time(), sid)
    local rec = { v = FL_VERSION, key = key, sid = sid, start = s.start, stop = s.stop, gap = why,
        char = ns.CharKey(), noted = time() }
    ns.ExportMeta(rec, true)
    storeRecord(c, rec)
    summarize(c, rec)
    flStatus.gaps = flStatus.gaps + 1
end

----------------------------------------------------------------------
-- Reader: a job spread over frames
----------------------------------------------------------------------
-- In-memory job state (a /reload mid-job just restarts the session read).
local job = nil        -- { todo = {avail...}, rec = staging, ti = next type index, types = list }
local stepScheduled = false
local pollTicker = nil
local pollCount = 0
local needRead = false
local dirtyKick = false

local function stopPoll()
    if pollTicker and type(pollTicker.Cancel) == "function" then pollTicker:Cancel() end
    pollTicker = nil
end

local runStep -- forward

local function nextFrameStep()
    stepScheduled = false
    runStep("next_frame")
end

local function scheduleStep()
    if stepScheduled then return end
    stepScheduled = true
    ns.After(0, nextFrameStep)
end

local function pollTick()
    pollCount = pollCount + 1
    flStatus.polls = flStatus.polls + 1
    if pollCount >= FL_POLL_MAX then stopPoll() end
    runStep("poll")
end

local function startPoll()
    if pollTicker then return end
    pollCount = 0
    pollTicker = ns.Ticker(FL_POLL_SEC, pollTick, FL_POLL_MAX)
end

-- Build the work list. Returns todo list or nil, reason.
-- A reset or a restart of the numbering does not prove the client dropped its sessions: at
-- login it announces a reset and still lists the fights of the last session, with the same
-- ids. Throwing the read markers away then filed every one of them again as a new fight.
-- So the markers stay and are marked as having left the list. A session that is listed
-- afterwards goes down the "left and came back" path: it is read and compared with what was
-- stored (same content: nothing is stored; other content: another fight, its own key). A
-- marker whose session never returns is forgotten after FL_DONE_GONE_SEC, as always.
local function expireDone()
    local tr, now = track(), time()
    for sid, d in pairs(tr.done) do
        if d.gone and now - d.gone > FL_DONE_GONE_SEC then tr.done[sid] = nil end
    end
end

local function markDoneGone(tr, now, since)   -- `since`: the numbering restarted then or later
    for _, s in pairs(tr.sessions) do
        if s.was then s.was.restart = since end   -- announced before the list showed the restart
    end
    for _, d in pairs(tr.done) do
        d.restart = since                         -- until it is read again; `gone` can be a hiccup of the list
        if not d.gone then d.gone = now end
        -- A session that had stopped changing is looked at afresh after a reset: without
        -- this, a later change to it would stay unread (the stale counter is spent).
        d.stale = nil
    end
    -- The hour's limit must not depend on a later successful read of the session list.
    ns.After(FL_DONE_GONE_SEC + 1, expireDone)
end

-- In a group a session goes on over the player's next pull, and the client announces it again. When its length reaches back
-- to before the earlier read (`seen`, the read marker), it is the same one: another fight on this id can only have started
-- after that read. Not asked once the id left the list or the numbering restarted. The proof is for this length, until the
-- id is updated (FightsSeen): a later look knows less, because the length of a session that is over stands still.
local function prove(seen, a)
    local dur = num(a.durationSeconds) or 0
    if not seen.at or seen.gone or seen.left or seen.restart then
        seen.proof = nil
    elseif time() - dur <= seen.at - 1 then   -- 1: `time` gives whole seconds
        seen.proof = dur
    elseif seen.proof ~= dur then
        seen.proof = nil
    end
end

local function plan(c, DM)
    local ok, avail = pcall(DM.GetAvailableCombatSessions)
    if not ok or type(avail) ~= "table" then return nil, "sessions_err" end
    if isSecretTable(avail) then return nil, "secret" end
    local tr = c.fightTrack
    local list, present, maxId = {}, {}, 0
    for _, a in ipairs(avail) do
        if type(a) == "table" and num(a.sessionID) then
            if isSecret(a.name) or isSecret(a.durationSeconds) then return nil, "secret" end
            list[#list + 1] = a
            present[a.sessionID] = true
            if a.sessionID > maxId then maxId = a.sessionID end
        end
    end
    flStatus.sessions, flStatus.maxSid = #list, maxId
    -- Ids went backwards: the client restarted numbering (relog / reset). The read markers are
    -- not thrown away (see markDoneGone): an id that is listed is read again and compared.
    -- An empty list proves nothing (it can be empty for a moment across a loading screen);
    -- if numbering really restarted, the first new session shows it.
    if #list > 0 and maxId < tr.maxDone then
        for sid, d in pairs(tr.done) do
            local s = tr.sessions[sid]
            if s and not s.was and not s.re then   -- these two are not read yet
                d.again = s.dirty                  -- updated since its read: maybe as another fight
                tr.sessions[sid] = nil
            end
        end
        markDoneGone(tr, time(), tr.maxAt or 0)
        tr.maxDone = 0
        tr.resets = tr.resets + 1
    end
    -- Tracked sessions that vanished before we read them: record a gap, then forget them.
    for sid, s in pairs(tr.sessions) do
        if not present[sid] then
            if not tr.done[sid] or s.was then storeGap(c, sid, s, "vanished") end   -- `was`: not read, whatever its marker
            tr.sessions[sid] = nil
        end
    end
    -- "Read" markers of sessions the client has dropped from its list are kept for a
    -- while (so a list that is briefly empty does not make every fight look new when it
    -- comes back) and then forgotten, so the table does not grow for ever in SavedVariables.
    local now = time()
    for sid, d in pairs(tr.done) do
        if present[sid] then
            -- It left the list and is back: the same session after a hiccup, or another
            -- fight on a recycled id (e.g. numbering restarted at a relog). Read it and compare.
            if d.gone then d.gone, d.back, d.left = nil, true, true end
        elseif not d.gone then
            d.gone = now
        elseif now - d.gone > FL_DONE_GONE_SEC then
            tr.done[sid] = nil
        end
    end
    sort(list, function(a, b) return a.sessionID < b.sessionID end)
    local todo = {}
    for _, a in ipairs(list) do
        local sid = a.sessionID
        local d = tr.done[sid]
        local dur = num(a.durationSeconds) or 0
        local seen = tr.sessions[sid] and tr.sessions[sid].was or d
        if seen then prove(seen, a) end
        if d and a.name ~= d.name then
            -- same id, different fight: ids restarted without a reset we saw. Read as new.
            tr.done[sid] = nil
            tr.sessions[sid] = nil
            d = nil
        end
        if not d then
            todo[#todo + 1] = a
        else
            local s = tr.sessions[sid]
            -- Longer: a chained pull merged into it. Shorter: the client corrected the
            -- length, or another fight took the id; the re-read tells which (finishRecord).
            local resized = abs(dur - (d.dur or 0)) > 0.5
            local dirty = s and s.dirty and (d.stale or 0) < FL_STALE_MAX
            local waiting = d.badAt and now - d.badAt < FL_BAD_WAIT -- a failed re-read cools off
            if (resized or dirty or d.back) and not waiting then
                a._rev = (d.rev or 1) + 1
                a._key = d.key
                a._prev = d
                todo[#todo + 1] = a
            elseif s and not waiting and not d.errs then
                s.joined = nil   -- unchanged: the last pull was not in it
            end
        end
    end
    return todo
end

local function newRecord(c, a)
    local tr = c.fightTrack
    local sid = a.sessionID
    local s = tr.sessions[sid]
    local dur = num(a.durationSeconds)
    local now = time()
    local start, approx = s and s.start, s and s.approx or nil
    if not start then
        -- No tracked session (it left the client's list for a moment, or the addon never
        -- saw it start). A re-read under an existing key keeps that key's start: the key
        -- and the record's start must stay the same fight's. Otherwise estimate it.
        local parsed = a._key and ns.ParseFightKey(a._key)
        if parsed then
            start, approx = parsed.start, a._prev and a._prev.approx or nil
        else
            start = floor(now - (dur or 0) + 0.5)
            approx = true
        end
        s = { start = start, stop = now, approx = approx }
        -- Never announced, but read as the last pull ends (so the estimate holds), as long as it, and with no later
        -- session started in it: fought in that pull.
        -- shortcut: a nearby fight as long as the pull, when the pull has no session of its own, passes too; use the
        -- session's end time when the client gives one.
        local p = not a._key and lastPull and lastPull.st
        local from = p and p.t0 - PULL_LEAD_SEC
        if p and p.t1 and now - p.t1 <= 1 and start >= from and start <= p.t0 + PULL_LEAD_SEC then
            local newest = true
            for osid, os in pairs(tr.sessions) do
                local own = os.pull and os.pull.t0 == p.t0 and (not os.was or os.was.restart)   -- not an earlier fight seen again in it
                if own or osid > sid and (os.start or 0) >= from then newest = false end
            end
            for _, b in ipairs(job.todo) do   -- a later one not announced either
                local at = floor(now - (num(b.durationSeconds) or 0) + 0.5)
                if b.sessionID > sid and not tr.sessions[b.sessionID] and at >= from then newest = false end
            end
            if newest then s.ctx, s.mh, s.pull = lastPull.ctx, lastPull.mh, p end
        end
        tr.sessions[sid] = s
    end
    local CM = _G.C_Map
    -- Stamped when the session was first seen. A session this addon never saw start
    -- (catch-up read) gets the current hashes / a late MH sample, marked approx.
    local ctx, mh = s.ctx, s.mh
    if not ctx then
        ctx = contextNow(c)
        if ctx then ctx.approx = true end
    end
    if ctx then pcall(ns.LateState, c, ctx, start) end
    if not mh then
        mh = ns.SampleMH()
        mh.approx = true
    end
    return ns.ExportMeta({
        v = FL_VERSION,
        key = a._key or uniqueKey(c, start, sid),
        rev = a._rev or 1,
        sid = sid,
        name = a.name,
        start = start,
        startApprox = approx,
        stop = s.stop,
        dur = dur,
        char = ns.CharKey(),
        lvl = call(UnitLevel, "player"),
        zone = call(GetRealZoneText) or call(GetZoneText),
        subzone = call(GetSubZoneText),
        mapID = type(CM) == "table" and call(CM.GetBestMapForUnit, "player") or nil,
        context = ctx,
        mh = mh,
        -- The pull this session started in. A later revision read after the session was
        -- forgotten keeps the block of the revision before it (the read marker holds it).
        -- Absent when the addon never saw the session start.
        pull = s.pull or (a._prev and a._prev.pull) or nil,
        types = {},
        recaps = {},
        skipped = {},
        read = { at = now, reason = flStatus.lastReason },
    }, true)
end

-- Read one meter type's session table (1 call). Returns cleaned table, raw sources | SECRET
local function readTypeSession(DM, sid, typeValue, skipped)
    local ok, sess = pcall(DM.GetCombatSessionFromID, sid, typeValue)
    if not ok then return { err = tostring(sess) }, nil end
    local cs = clean(sess, 0, skipped)
    if cs == SECRET then return SECRET end
    if type(cs) ~= "table" then return { none = true }, nil end
    cs.bySource = {}
    local raw = type(sess) == "table" and sess.combatSources or nil
    if type(raw) ~= "table" or type(DM.GetCombatSessionSourceFromID) ~= "function" then raw = nil end
    return cs, raw
end

-- One source's spell breakdown (1 call). Returns cleaned table | SECRET
local function readTypeSource(DM, sid, typeValue, src, skipped)
    local ok, ss = pcall(DM.GetCombatSessionSourceFromID, sid, typeValue, src.sourceGUID, src.sourceCreatureID)
    if not ok then return { err = tostring(ss) } end
    local c2 = clean(ss, 0, skipped)
    if c2 == SECRET then return SECRET end
    return c2 or false
end

-- Death recaps for every source with a non-zero deathRecapID. Returns false while secret.
local function readRecaps(rec)
    local DR = _G.C_DeathRecap
    if type(DR) ~= "table" or type(DR.GetRecapEvents) ~= "function" then return true end
    if not rec.skipped then rec.skipped = {} end
    for _, ty in pairs(rec.types) do
        if type(ty) == "table" and type(ty.combatSources) == "table" then
            for _, src in ipairs(ty.combatSources) do
                local rid = src.deathRecapID
                if type(rid) == "number" and rid ~= 0 and rec.recaps[tostring(rid)] == nil then
                    local r = { who = src.name, guid = src.sourceGUID }
                    local okh, has = pcall(DR.HasRecapEvents, rid)
                    -- a secret boolean cannot even be tested: wait for it instead
                    if okh and isSecret(has) then return false end
                    r.has = (okh and has) and true or false
                    if r.has then
                        local oke, ev = pcall(DR.GetRecapEvents, rid)
                        local ce = oke and clean(ev, 0, rec.skipped) or nil
                        if ce == SECRET then return false end
                        r.events = ce
                        local okm, mh = pcall(DR.GetRecapMaxHealth, rid)
                        if okm then
                            if isSecret(mh) then return false end
                            r.maxHealth = mh
                        end
                        local okl, link = pcall(DR.GetRecapLink, rid)
                        if okl and not isSecret(link) then r.link = link end
                    end
                    rec.recaps[tostring(rid)] = r
                end
            end
        end
    end
    return true
end

-- A cheap fingerprint of a record's content: per type "total:sources:spells".
local function signature(rec)
    local types = meterTypes()
    local parts = {}
    for i = 1, #types do
        local ty = rec.types[types[i][2]]
        local total, nsrc, nsp = 0, 0, 0
        if type(ty) == "table" then
            total = tonumber(ty.totalAmount) or 0
            local by = ty.bySource
            nsrc = type(ty.combatSources) == "table" and #ty.combatSources or 0
            if type(by) == "table" then
                for j = 1, nsrc do
                    local b = by[j]
                    if type(b) == "table" and type(b.combatSpells) == "table" then nsp = nsp + #b.combatSpells end
                end
            end
        end
        parts[i] = ("%.0f:%d:%d"):format(total, nsrc, nsp)
    end
    return concat(parts, "|")
end

-- Identity of a record's meter content: all of it, except the rates (`amountPerSecond`, which
-- the client recomputes on a later read), and independent of the order the client returns
-- rows in. Two reads of the same finished session give the same fingerprint; another fight
-- on the same id does not (the coarse `signature` above is totals and row counts only).
-- A value in canonical form: a table's entries sorted, array positions dropped.
local function canon(v)
    if type(v) ~= "table" then return tostring(v) end
    local parts, n = {}, 0
    for k, x in pairs(v) do
        if k ~= "amountPerSecond" then
            n = n + 1
            parts[n] = (type(k) == "number" and "" or (tostring(k) .. "=")) .. canon(x)
        end
    end
    sort(parts)
    return "{" .. concat(parts, ",") .. "}"
end

local function fingerprint(rec)
    local out, n = {}, 0
    for name, ty in pairs(rec.types) do
        if type(ty) == "table" then
            -- A source and its spell breakdown belong together (same index in the two lists):
            -- they are joined before the rows are sorted.
            local srcs, by = ty.combatSources, ty.bySource
            local rows, m = {}, 0
            for j = 1, type(srcs) == "table" and #srcs or 0 do
                m = m + 1
                rows[m] = canon(srcs[j]) .. "+" .. canon(type(by) == "table" and by[j] or nil)
            end
            sort(rows)
            local rest, r = {}, 0
            for k, x in pairs(ty) do
                if k ~= "combatSources" and k ~= "bySource" and k ~= "amountPerSecond" then
                    r = r + 1
                    rest[r] = tostring(k) .. "=" .. canon(x)
                end
            end
            sort(rest)
            n = n + 1
            out[n] = tostring(name) .. ":" .. concat(rest, ",") .. "[" .. concat(rows, ";") .. "]"
        end
    end
    sort(out)
    local text = concat(out, "|")
    return ns.Hash(text) .. ":" .. #text
end

-- The fingerprint of the damage alone, done and taken by each side; nil with no damage.
-- One fight keeps it when a heal or an interrupt comes after the damage.
local function damagePrint(rec)
    local t = rec.types
    local function total(ty) return type(ty) == "table" and tonumber(ty.totalAmount) or 0 end
    if total(t.DamageDone) + total(t.DamageTaken) + total(t.EnemyDamageTaken) <= 0 then return nil end
    return fingerprint({ types = { DamageDone = t.DamageDone, DamageTaken = t.DamageTaken, EnemyDamageTaken = t.EnemyDamageTaken } })
end

-- The player's own total for one meter type, or nil when this read cannot say (the type
-- failed, or the player has no row in it).
local function ownTotal(rec, typeName)
    local ty = rec.types[typeName]
    if type(ty) ~= "table" or ty.err or ty.none then return nil end
    local sources = ty.combatSources
    if type(sources) ~= "table" then return nil end
    for i = 1, #sources do
        local src = sources[i]
        if src.isLocalPlayer then return tonumber(src.totalAmount) end
    end
    return nil
end

-- Totals that can only grow while one session continues: the player's own damage done,
-- healing done and damage taken. (Session-wide totals are not used: they can fall when
-- another source's row goes away.)
local function ownTotals(rec)
    return { d = ownTotal(rec, "DamageDone"), h = ownTotal(rec, "HealingDone"), t = ownTotal(rec, "DamageTaken") }
end

-- True when a total that both reads know went down.
local function wentDown(now, before)
    if type(before) ~= "table" then return false end
    for k, v in pairs(now) do
        local old = before[k]
        if type(old) == "number" and v < old - 0.5 then return true end
    end
    return false
end

-- Meter types whose read failed, as ",Name,Name," (nil when every type was read).
local function failedTypes(rec)
    local out
    for name, ty in pairs(rec.types) do
        if type(ty) == "table" and ty.err then out = (out or ",") .. name .. "," end
    end
    return out
end

-- True when this read failed on a type the earlier read had.
local function worseThan(errs, before)
    if not errs then return false end
    if type(before) ~= "string" then return true end
    for name in errs:gmatch("[^,]+") do
        if not before:find("," .. name .. ",", 1, true) then return true end
    end
    return false
end

local retryPending = false

local function retryRead()
    retryPending = false
    if not ns.InCombat() then ns.FightsKick("retry") end
end

-- The pull in which the player joined a session that was open before it (another player of the group started it, or it is
-- a nearby fight): only with a total of the player's own in it, and when it was not over by then.
-- `s.joined`, { st = the pull, unsure }, lives from the pull's start to the first read or look after it that tells.
local function joinedPull(s, rec, mono)
    local j = s.joined
    local p = j and j.st
    if not p or (mono.d or 0) + (mono.h or 0) + (mono.t or 0) <= 0 or p.t0 >= rec.start + (rec.dur or 0) + 1
        or p.t1 and p.t1 < rec.start then return nil end
    -- By its length it can have started after the pull was over: another fight on the id, or a late read.
    local late = p.t1 and rec.read.at + 1 - (rec.dur or 0) > p.t1   -- 1: `time` gives whole seconds
    if not j.unsure and not late then return p end
    local guess = {}
    for k, v in pairs(p) do guess[k] = v end
    guess.approx = true
    return guess
end

-- Store a finished record. `prev` is the "done" marker of the earlier read when this is a
-- re-read. Returns false when nothing was stored (nothing new, or a worse read to retry).
local function finishRecord(c, rec, prev)
    local tr = c.fightTrack
    local sid = rec.sid
    local s = tr.sessions[sid]
    if rec.skipped and next(rec.skipped) == nil then rec.skipped = nil end
    local sig, mono, errs = signature(rec), ownTotals(rec), failedTypes(rec)
    local fp, hit = fingerprint(rec), damagePrint(rec)
    -- Announced or listed again with the same damage: the fight already read. Its next revision, with its own stamps.
    local was, known = s and s.was or prev and prev.back and prev, false
    -- The client gives an id again only after its numbering restarts. Seen in a pull since then, this may be another
    -- fight with the same damage (a training dummy): it is stored apart, with `rekeyOf`. A second copy can be dropped
    -- later, a lost fight cannot.
    local p = was and was.restart and (s and (s.pull or joinedPull(s, rec, mono)) or was.again and lastPull and lastPull.st)
    local another = p and p.t0 >= was.restart
    if another and not prev and hit and was.hit == hit then rec.rekeyOf = was.key end
    local more = was and not errs and rec.name == was.name and not wentDown(mono, was.mono)
    local grown = more and was.proof and not was.restart
    if was and not prev and errs and rec.name == was.name and not another and not rec.error then
        -- A type failed, so this read may not tell: the marker comes back for the retry below.
        was.back, s.re, prev, tr.done[sid] = true, true, was, was
    end
    if was and (grown or was.fp and hit and was.hit == hit) and not another and not rec.error then
        local old = ns.FightsLoad(was.key)
        if old then
            known, prev, was.back, was.stale = true, was, true, nil   -- `back` until it is stored: a retry knows it too
            rec.key, rec.rev = was.key, (was.rev or 1) + 1
            rec.start, rec.startApprox, rec.stop = old.start, old.startApprox, old.stop or rec.stop   -- none: read while it went on
            rec.context, rec.mh, rec.pull = old.context, old.mh, old.pull
            rec.lvl, rec.zone, rec.subzone, rec.mapID = old.lvl, old.zone, old.subzone, old.mapID
            rec.spellNames = spellNames(rec)
            s = { start = old.start, approx = old.startApprox, stop = rec.stop, ctx = old.context, mh = old.mh, pull = old.pull,
                joined = s and (s.joined or s.pull and { st = s.pull }) }
            tr.sessions[sid], tr.done[sid] = s, was
        end
    end
    -- No proof, no restart seen: another fight, or a second copy with more in it. Filed apart, and it says so.
    if more and not prev and not was.restart then rec.rekeyOf = was.key end
    local own = s and s.pull
    if was and not known and not was.proof and own and own.t1 and rec.read.at + 1 - (rec.dur or 0) > own.t1 then
        -- By its length it can have started after its pull was over: another fight took the id, or the read came late.
        s.joined, s.pull, s.approx = { st = own, unsure = true }, nil, true
        rec.pull, rec.startApprox = nil, true
        rec.spellNames = spellNames(rec)
    end
    if prev and not rec.error then
        local now = time()
        if worseThan(errs, prev.errs) and (prev.bad or 0) + 1 < FL_BAD_MAX then
            -- A type the stored record has failed this time. Keep the good record and try
            -- again shortly; only after FL_BAD_MAX such reads is the result stored as it is.
            prev.bad = (prev.bad or 0) + 1
            prev.badAt = now
            flStatus.badReads = flStatus.badReads + 1
            if not retryPending then
                retryPending = true
                ns.After(FL_BAD_WAIT + 0.5, retryRead)
            end
            return false
        end
        local back = prev.back
        local equal = sig == prev.sig and abs((rec.dur or 0) - (prev.dur or 0)) <= 0.5
        -- An id that left the list (a hiccup, a reset, a login) may hold another fight with the
        -- same name, length and totals. Only a proven identical record is "nothing new" then;
        -- a marker without a fingerprint (written before 0.7.1) proves nothing, so the record
        -- is stored under its own key rather than dropped.
        if equal and back and (another or not (prev.fp and prev.fp == fp)) then equal = false end
        if equal then
            -- nothing new
            prev.back, prev.left, prev.restart, prev.again, prev.bad, prev.badAt = nil, nil, nil, nil, nil, nil
            if not back then prev.stale = (prev.stale or 0) + 1 end
            if s then s.dirty, s.joined = nil, nil end
            flStatus.unchanged = flStatus.unchanged + 1
            return false
        elseif not known and (back or wentDown(mono, prev.mono)) then
            -- Not the fight we read before: the id left the list and came back with other
            -- content, or the player's own totals went down. Keep the old record and file
            -- this one under its own key. (Guarded so a retried finish does not re-key twice.)
            if not rec.rekeyOf then
                rec.rekeyOf = rec.key
                rec.rev = 1
                if s and s.re and s.start then
                    rec.start, rec.startApprox = s.start, s.approx -- stamped from the meter event
                    rec.pull = s.pull -- its own pull, or none: never the earlier fight's
                else
                    -- The id was reused without the client announcing a new session, so the
                    -- tracked session (and the context stamped on it) is the earlier fight's.
                    -- This fight was most likely the latest pull: use that stamp, marked approx.
                    rec.start = floor(now - (rec.dur or 0) + 0.5)
                    rec.startApprox = true
                    local from, ctx = lastPull and lastPull.ctx or contextNow(c), nil
                    if from then
                        ctx = {}
                        for k, v in pairs(from) do ctx[k] = v end
                        ctx.approx = true
                        pcall(ns.LateState, c, ctx, rec.start)   -- late by this fight's start, not by the pull's
                    end
                    local mh = {}
                    for k, v in pairs(lastPull and lastPull.mh or ns.SampleMH()) do mh[k] = v end
                    mh.approx = true
                    rec.context, rec.mh = ctx, mh
                    local st
                    if lastPull and lastPull.st then
                        st = {}
                        for k, v in pairs(lastPull.st) do st[k] = v end
                        st.approx = true
                    end
                    rec.pull = st
                    s = { start = rec.start, stop = now, approx = true, ctx = ctx, mh = mh, pull = st }
                    tr.sessions[sid] = s
                end
                rec.spellNames = spellNames(rec)
                rec.key = uniqueKey(c, rec.start, sid)
                flStatus.rekeyed = flStatus.rekeyed + 1
            end
        end
    end
    if s and not rec.pull then
        rec.pull = joinedPull(s, rec, mono)
        if rec.pull then rec.spellNames = spellNames(rec) end
    end
    if s and not errs then s.joined = nil end   -- with a failed type the read does not tell yet
    storeRecord(c, rec)
    summarize(c, rec)
    tr.done[sid] = { key = rec.key, dur = rec.dur or 0, name = rec.name, rev = rec.rev, sig = sig, mono = mono, errs = errs,
        approx = rec.startApprox, pull = rec.pull, fp = fp, hit = hit, at = rec.read.at }
    if s then s.dirty, s.re, s.was = nil, nil, nil end
    if sid >= tr.maxDone then tr.maxDone, tr.maxAt = sid, time() end
    flStatus.stored = flStatus.stored + 1
    return true
end

local profile = _G.debugprofilestop
if type(profile) ~= "function" then profile = nil end

local function advanceJob()
    job.todo.i = (job.todo.i or 1) + 1
    job.rec, job.errs = nil, 0
    job.cur, job.raw, job.si = nil, nil, nil
    if job.todo.i > #job.todo then job = nil end
end

local function rawStep(reason)
    local DM = _G.C_DamageMeter
    if type(DM) ~= "table" or type(DM.GetAvailableCombatSessions) ~= "function"
        or type(DM.GetCombatSessionFromID) ~= "function" then
        flStatus.state = "no_api"
        stopPoll()
        return
    end
    flStatus.lastReason = reason or flStatus.lastReason
    local why = fightsBlocked()
    if why == "combat" then
        flStatus.state = "wait:combat" -- nothing at all in combat; REGEN_ENABLED re-kicks
        stopPoll()
        return
    elseif why then
        flStatus.state = "wait:" .. why
        flStatus.waits = flStatus.waits + 1
        startPoll()
        return
    end
    local t0 = profile and profile() or nil
    local c = flDB()
    if not job then
        local todo, r = plan(c, DM)
        if not todo then
            flStatus.state = "wait:" .. tostring(r)
            flStatus.waits = flStatus.waits + 1
            if r == "secret" then startPoll() end
            return
        end
        if #todo == 0 then
            flStatus.state = "idle"
            flStatus.pending = 0
            needRead = false
            stopPoll()
            return
        end
        todo.i = 1
        job = { todo = todo, types = meterTypes() }
    end
    flStatus.pending = #job.todo - job.todo.i + 1
    flStatus.steps = flStatus.steps + 1
    local calls = 0
    while job and calls < FL_CALLS_PER_STEP do
        local a = job.todo[job.todo.i]
        if not job.rec then
            job.rec = newRecord(c, a)
            job.ti = 1
        end
        local rec = job.rec
        if job.ti <= #job.types then
            -- Cursor: one session call per type, then one call per source; a big pull is
            -- spread over several frames at FL_CALLS_PER_STEP calls each.
            local tv = job.types[job.ti]
            local data
            if not job.cur then
                calls = calls + 1
                local raw
                data, raw = readTypeSession(DM, a.sessionID, tv[1], rec.skipped)
                if data ~= SECRET then job.cur, job.raw, job.si = data, raw, 1 end
            elseif job.raw and job.si <= #job.raw then
                calls = calls + 1
                data = readTypeSource(DM, a.sessionID, tv[1], job.raw[job.si], rec.skipped)
                if data ~= SECRET then
                    job.cur.bySource[job.si] = data
                    job.si = job.si + 1
                end
            else
                rec.types[tv[2]] = job.cur
                job.cur, job.raw, job.si = nil, nil, nil
                job.ti = job.ti + 1
            end
            if data == SECRET then
                -- restart this type from its session call next time (values may have changed)
                job.cur, job.raw, job.si = nil, nil, nil
                flStatus.state = "wait:secret"
                flStatus.waits = flStatus.waits + 1
                startPoll()
                return
            end
            if t0 and profile() - t0 > FL_STEP_MS then break end
        else
            if not readRecaps(rec) then
                flStatus.state = "wait:secret_recap"
                flStatus.waits = flStatus.waits + 1
                startPoll()
                return
            end
            rec.read.steps = flStatus.steps
            rec.spellNames = spellNames(rec)
            finishRecord(c, rec, a._prev)
            advanceJob()
        end
    end
    if t0 then
        local ms = profile() - t0
        flStatus.lastMs = floor(ms * 100 + 0.5) / 100
        if ms > flStatus.maxMs then flStatus.maxMs = flStatus.lastMs end
    end
    flStatus.lastAt = time()
    if job then
        flStatus.state = "reading"
    else
        -- re-plan once more: a new session may have appeared meanwhile
        flStatus.state = "idle"
        flStatus.pending = 0
    end
    scheduleStep()
end

-- All steps run under pcall. A session that keeps throwing is stored with its error after
-- 3 tries (with whatever was read), so one bad session can't block the queue.
runStep = function(reason)
    local ok, err = pcall(rawStep, reason)
    if ok then return end
    flStatus.errors = flStatus.errors + 1
    flStatus.lastError = tostring(err)
    flStatus.state = "error"
    if job and job.rec then
        job.errs = (job.errs or 0) + 1
        if job.errs >= 3 then
            local rec = job.rec
            rec.error = tostring(err)
            pcall(finishRecord, flDB(), rec, nil)
            advanceJob()
        end
        -- try again next frame instead of waiting for the next fight to re-kick the queue
        if not ns.InCombat() then scheduleStep() end
    else
        job = nil
    end
end

-- Entry point for all triggers. Runs the first step immediately (same frame).
function ns.FightsKick(reason)
    needRead = true
    runStep(reason)
end

function ns.FightsCombatStart()
    fighting = true
    hotSid = nil
    stopPoll()
    -- A half-read session may keep changing during this fight: drop the staging copy and
    -- plan again afterwards (sessions persist in the client list).
    job = nil
    -- Context ids: O(1) table copy from the last OOC snapshot (no snapshot APIs).
    -- MH: cheap read-only sample (IsAddOnLoaded + lastDecision copy); never call MH.
    local c = flDB()
    -- The pull stats are an extra: if reading them ever throws, the fight is captured without.
    local ok, st = pcall(newPullStats)
    pull = { ctx = contextNow(c), mh = ns.SampleMH(), st = ok and st or nil }
    lastPull = pull
    -- The meter can announce the session just before this event: such a session is still
    -- open and has no MH sample yet. It belongs to this pull only if it started within the
    -- last moments; an older open session (a fight nearby the player was not part of) is
    -- left alone and gets an approx sample when it is read.
    local done, now, newest = c.fightTrack.done, time(), nil
    for sid, s in pairs(c.fightTrack.sessions) do
        if not newest or (s.start or 0) > (newest.start or 0) then newest = s end
        if not s.stop and (s.re or not done[sid]) and now - (s.start or 0) <= PULL_LEAD_SEC then
            if not s.mh then s.mh = pull.mh end
            if not s.ctx then s.ctx = pull.ctx end
            if not s.pull then s.pull, s.lead = pull.st, true end
        end
    end
    -- An older session may still go on: a fight of the group, or a nearby one. Its read tells (joinedPull).
    -- One that waits for its read since an earlier pull may be of either pull.
    if newest and pull.st then
        local j = newest.joined or newest.was and newest.pull and newest.pull ~= pull.st and { st = newest.pull }
        if j then
            j.unsure, newest.joined = true, j
        elseif not newest.pull then
            newest.joined = { st = pull.st }
        end
    end
end

local function lateRegen()
    if flStatus.state ~= "wait:combat" or fighting then return end   -- read by now, or the next pull's end reads
    if ns.InCombat() then return ns.After(0.5, lateRegen) end
    ns.FightsKick("regen_late")
end

function ns.FightsCombatEnd()
    fighting = false
    hotSid = nil
    if pull and pull.st then
        -- Before anything is read: the sessions of this pull share this table.
        local ok, v = pcall(vitals)
        pull.st.t1, pull.st.stop = time(), ok and v or nil
    end
    pull = nil
    stampStop(time())
    ns.FightsKick("regen")
    -- Lockdown normally ends before this event; if the client still reported combat, look
    -- again shortly instead of waiting for the next trigger.
    if flStatus.state == "wait:combat" then ns.After(0.5, lateRegen) end
end

function ns.FightsRestriction(rtype, state)
    if plain(rtype) ~= RESTRICT_COMBAT then return end
    state = plain(state)
    if type(state) == "number" and state == 0 then
        if fighting then
            -- PLAYER_REGEN_ENABLED comes next and reads. If it does not, read without the end of combat.
            local p = pull
            local function late()
                if not fighting or pull ~= p then return end
                if ns.InCombat() then return ns.After(REGEN_WAIT_SEC, late) end
                fighting, pull = false, nil
                stampStop(time())
                ns.FightsKick("regen_lost")
            end
            ns.After(REGEN_WAIT_SEC, late)
            return
        end
        ns.FightsKick("restriction_off")
    else
        stopPoll()
    end
end

local function dirtyRead()
    dirtyKick = false
    if not ns.InCombat() then ns.FightsKick("meter_update") end
end

function ns.FightsMeterUpdated(_, sid)
    sid = plain(sid)
    if sid ~= nil and sid == hotSid then return end
    local dirty = false
    if type(sid) == "number" and sid > 0 then
        dirty = ns.FightsSeen(sid)
        -- Planned before this update: its length, key and values may not be of one fight. Drop it, the next plan has it again.
        for k = job and #job.todo or 0, job and job.todo.i or 1, -1 do
            if job.todo[k].sessionID == sid then
                if k > job.todo.i then table.remove(job.todo, k) else job = nil end
                break
            end
        end
    end
    if ns.InCombat() then
        hotSid = sid
        return
    end
    hotSid = nil
    if needRead then
        scheduleStep()
    elseif dirty and not dirtyKick then
        -- a session we already stored was updated: look again once the burst settles
        dirtyKick = true
        ns.After(1, dirtyRead)
    end
end

function ns.FightsMeterReset()
    -- Blizzard (or Details) announced a wipe. Sessions not read yet are logged as gaps; the
    -- read markers are kept and compared if their sessions are still listed (markDoneGone).
    local c = flDB()
    local tr = c.fightTrack
    for sid, s in pairs(tr.sessions) do
        if not tr.done[sid] or s.was then storeGap(c, sid, s, "reset") end
    end
    tr.sessions = {}
    markDoneGone(tr, time(), time())
    tr.maxDone = 0
    tr.resets = tr.resets + 1
    job = nil
    hotSid = nil
end

----------------------------------------------------------------------
-- Queries and reports
----------------------------------------------------------------------
local function fightLogStats(c)
    local f = c.fightLog
    syncBytes(f)
    local n, days, oldest = 0, 0, nil
    for d, b in pairs(f.days) do
        days = days + 1
        n = n + #b.keys
        if not oldest or d < oldest then oldest = d end
    end
    local trimmedDays = 0
    for _ in pairs(f.trimmed) do trimmedDays = trimmedDays + 1 end
    return n, days, oldest, f.bytes, trimmedDays
end

-- fights, days, oldest day, bytes, trimmed days, budget bytes
function ns.FightsStats()
    local n, days, oldest, bytes, trimmedDays = fightLogStats(flDB())
    return n, days, oldest, bytes, trimmedDays, budgetBytes()
end

-- The summary ring (newest last). Read-only for callers.
function ns.FightsSummary()
    return flDB().fightSummary
end

-- Decode one stored record by key. Returns record | nil, reason.
function ns.FightsLoad(key)
    local f = flDB().fightLog
    local day = f.index[key]
    local b = day and f.days[day]
    if not b then return nil, "not in the log (trimmed or exported)" end
    for i = #b.keys, 1, -1 do
        if b.keys[i] == key then return decodeBlob(b.data[i]) end
    end
    return nil, "not in the log"
end

function ns.PrintFights(n)
    local c = flDB()
    local s = c.fightSummary
    local total, days = fightLogStats(c)
    print(("%s fights: %d stored in %d day(s); %s. Last %d:")
        :format(ns.PREFIX, total, days, flStatus.state, min(n, #s)))
    if #s == 0 then
        print("  (none yet; read starts the moment combat ends)")
        return
    end
    for i = #s, max(1, #s - n + 1), -1 do
        print("  " .. ns.FightLine(s[i]))
    end
end

function ns.PrintExport()
    local c = flDB()
    local n, days, oldest, bytes, trimmedDays = fightLogStats(c)
    local budget = budgetBytes()
    print(("%s fight log: %d fights, %d day(s) since %s, %.0f KB of %.0f KB budget, %d day(s) trimmed.")
        :format(ns.PREFIX, n, days, tostring(oldest or "-"), bytes / 1024, budget / 1024, trimmedDays))
    print("  Saved to disk only on /reload or logout. Export with /hello export after combat,")
    print("  or let an external offline pipeline pull SavedVariables. Only days older than "
        .. FL_KEEP_DAYS .. " days are ever trimmed, and only past the budget.")
end

function ns.FightsDebugLine()
    local DM = _G.C_DamageMeter
    local api = type(DM) == "table" and type(DM.GetAvailableCombatSessions) == "function"
        and type(DM.GetCombatSessionFromID) == "function"
        and type(DM.GetCombatSessionSourceFromID) == "function"
    local avail, why = "?", ""
    if type(DM) == "table" and type(DM.IsDamageMeterAvailable) == "function" then
        local a, reason = call(DM.IsDamageMeterAvailable)
        if a ~= nil then
            avail = tostring(a)
            why = (reason and reason ~= "") and (" (" .. tostring(reason) .. ")") or ""
        end
    end
    local c = flDB()
    local tr = c.fightTrack
    local n, days, _, bytes = fightLogStats(c)
    local nt, nd = 0, 0
    for _ in pairs(tr.sessions) do nt = nt + 1 end
    for _ in pairs(tr.done) do nd = nd + 1 end
    return ("  fights: api=%s meter=%s%s enc=%s deathRecap=%s state=%s reason=%s pending=%s sessions=%s maxSid=%s tracked=%d done=%d maxDone=%s resets=%s stored=%d/%dd %.0fKB gaps=%d unchanged=%d rekeyed=%d bad=%d waits=%d polls=%d steps=%d ms=%s/%s err=%d%s")
        :format(tostring(api), avail, why, tostring(flStatus.encode or (type(_G.C_EncodingUtil) == "table" and "ready" or "none")),
            tostring(type(_G.C_DeathRecap) == "table"),
            flStatus.state, tostring(flStatus.lastReason), tostring(flStatus.pending),
            tostring(flStatus.sessions), tostring(flStatus.maxSid), nt, nd, tostring(tr.maxDone), tostring(tr.resets),
            n, days, bytes / 1024, flStatus.gaps, flStatus.unchanged, flStatus.rekeyed, flStatus.badReads,
            flStatus.waits, flStatus.polls, flStatus.steps,
            tostring(flStatus.lastMs), tostring(flStatus.maxMs), flStatus.errors,
            flStatus.lastError and (" lastErr=" .. tostring(flStatus.lastError)) or "")
end

----------------------------------------------------------------------
-- Events
----------------------------------------------------------------------
-- Entering combat: stop polling; do nothing in combat.
ns.On("UNIT_SPELLCAST_SUCCEEDED", onCast)
ns.On("PLAYER_REGEN_DISABLED", ns.FightsCombatStart)
-- Combat over: read now (same frame) if readable, else wait for the restriction to lift.
ns.On("PLAYER_REGEN_ENABLED", ns.FightsCombatEnd)
-- Documented on forever; ns.On returns false (and nothing breaks) on a client without them.
ns.On("ADDON_RESTRICTION_STATE_CHANGED", ns.FightsRestriction)
-- (type, sessionID); fires in combat too: only a table write then.
ns.On("DAMAGE_METER_COMBAT_SESSION_UPDATED", ns.FightsMeterUpdated)
ns.On("DAMAGE_METER_CURRENT_SESSION_UPDATED", ns.FightsNewCurrent)
ns.On("DAMAGE_METER_RESET", ns.FightsMeterReset)

local worldPending = false

ns.On("PLAYER_ENTERING_WORLD", function()
    -- Logged in or reloaded mid-fight: there is no pull table, but this is combat.
    fighting = ns.InCombat() and true or false
    if worldPending then return end
    worldPending = true
    -- Catch-up (e.g. after /reload); does nothing if in combat.
    ns.After(3, function()
        worldPending = false
        ns.FightsKick("entering_world")
    end)
end)
