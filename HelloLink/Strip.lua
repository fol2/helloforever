-- HelloLink / Strip.lua
-- The live-state strip, format 3 (docs/specs/232.md): one row of squares at the top edge of the
-- game that a program outside reads from the screen (docs/STRIP.md). Formats 1 and 2 are legacy
-- (the owner, 22 Nov 2026): the addon draws format 3 only; the reader still reads all three.
--
-- This file only shows what the client lets an addon read or what the client colours itself.
-- It presses no key, casts nothing and moves nothing.
local _, ns = ...

-- The frame, groups 15 and 16 of the fast part, the objects of format 2 (docs/specs/213.md) and
-- the order in which objects are sent, as `ns.Strip2`. In a block of its own at the head
-- of this file: its locals end with the block, so they do not count against the main chunk's
-- 200 (it has no room for another), and no file is added to the TOC, which the client reads
-- only at its start (a /reload loads this file anew, but not a file new to the TOC).
do
    local floor, max, min = math.floor, math.max, math.min

    local S2 = {}
    ns.Strip2 = S2

    S2.CHUNK = 128          -- the most bytes of chunk a frame (decision 7)
    -- a refresh chunk on every 6th decision that counts, the largest share the perf checks allow
    -- (docs/specs/232.md, section 4 A): a round of the 75 chunks of the owner's play of
    -- 22 Nov 2026 in about 51 s, not 70 (an estimate)
    S2.REFRESH_EVERY = 6
    -- The further level triples (section 8): always five, black for a unit that is not there, so
    -- the row's layout does not move when a party forms.
    S2.MORE = { "targettarget", "party1", "party2", "party3", "party4" }

    -- The groups of the fast section (docs/specs/232.md, section 6): those of format 1, then
    -- targettarget and pettarget.
    local GROUPS = {
        { "clock", { "clock", 2 } },
        { "health", { "healthMax", 3 } },
        { "power", { "powerMax", 3 }, { "powerType", 1 } },
        { "level", { "level", 1 }, { "xp", 3 }, { "xpMax", 3 } },
        { "state", { "flags", 2 } },
        { "cast", { "spell", 3 }, { "tenths", 1 } },
        { "target", { "level", 1 }, { "flags", 1 }, { "nameHash", 2 } },
        { "pet", { "healthMax", 3 } },
        { "position", { "map", 2 }, { "x", 2 }, { "y", 2 }, { "facing", 1 } },
        { "purse", { "money", 4 }, { "bagFree", 1 } },
        { "hand", { "item", 3 }, { "enchant", 2 } },
        { "loot", { "counter", 1 }, { "item", 3 }, { "quantity", 1 } },
        { "uiError", { "error", 2 }, { "counter", 1 } },
        { "threat", { "player", 1 }, { "pet", 1 } },
        { "targettarget", { "level", 1 }, { "flags", 1 }, { "nameHash", 2 } },
        { "pettarget", { "level", 1 }, { "flags", 1 }, { "nameHash", 2 } },
    }
    S2.GROUPS = GROUPS
    local BIT = {}
    for i = 1, 24 do BIT[i] = 2 ^ (24 - i) end

    -- As Strip.lua's `put`: a whole number of `size` bytes, most significant first, at bytes[at + 1].
    local TOP = { 255, 65535, 16777215, 4294967295 }
    local function put(bytes, at, value, size)
        value = floor(max(0, min(value or 0, TOP[size])))
        for k = size, 1, -1 do
            bytes[at + k] = value % 256
            value = floor(value / 256)
        end
        return at + size
    end
    S2.put = put

    ----------------------------------------------------------------------
    -- Groups 15 and 16: a unit's level, flags and name hash, as group 7 for the target.
    ----------------------------------------------------------------------
    local unitValues = { targettarget = {}, pettarget = {} }

    -- `r` holds Strip.lua's reads: read, get, num, flag, nameHash, CLASSIFICATION.
    function S2.unitGroups(state, r)
        for unit, g in pairs(unitValues) do
            state[unit] = nil
            local ok, exists = r.read("UnitExists", unit)
            if ok and exists then
                local level, name, class = r.num(r.get("UnitLevel", unit)), r.get("UnitName", unit), r.get("UnitClassification", unit)
                local f = type(class) == "string" and r.CLASSIFICATION[class] or nil
                f = r.flag(f, 128, "UnitCanAttack", "player", unit)
                f = r.flag(f, 64, "UnitIsDead", unit)
                f = r.flag(f, 8, "UnitIsTapDenied", unit)
                f = r.flag(f, 4, "UnitIsPlayer", unit)
                f = r.flag(f, 2, "UnitIsUnit", unit .. "target", "player")
                f = r.flag(f, 1, "UnitIsUnit", unit .. "target", "pet")
                if level and f and type(name) == "string" then
                    g.level, g.flags, g.nameHash = level < 0 and 255 or level, f, r.nameHash(name)
                    state[unit] = g
                end
            end
        end
    end

    ----------------------------------------------------------------------
    -- Which chunk goes next (section 7)
    ----------------------------------------------------------------------
    -- The carousel's own state. `car` is the carousel's own send (its last chunk), apart from the row's chunk, which may
    -- be object 30's; `since` counts the carousel's decisions since object 30's last forced turn (docs/plans/449.md,
    -- section 2.1). Tests read it as S2.carousel.
    local S = { idle = 0, nextAt = 0, rid = 0, rk = 0, rver = nil, scan = 0, tick = 0, look = 0, car = nil, since = 0 }
    S2.carousel = S
    local current = {}   -- the table handed back for a chunk; Strip.lua keeps it as `sending`

    -- After a login or a reload, object 10 (the character, its GUID) goes whole once again every LOGIN_EVERY s for
    -- LOGIN_FOR s. A reader whose capture gave no frame for a while after the first one (about 20 s, 15 to 17 Dec 2026)
    -- lost the login's new send and its send once again, and had the GUID only at the next round (60 to 100 s). The
    -- window is the carousel's state but not its send's: resetSending does not end it. Each send costs object 10's
    -- chunks times the dwell.
    S2.LOGIN_FOR, S2.LOGIN_EVERY = 60, 5
    function S2.login(now) S.loginUntil, S.loginNext = now + S2.LOGIN_FOR, now + S2.LOGIN_EVERY end

    function S2.resetSending()
        S.idle, S.nextAt, S.rid, S.rk, S.rver, S.scan, S.tick, S.look = 0, 0, 0, 0, nil, 0, 0, 0
        S.car, S.since = nil, 0
        if ns.Fights then ns.Fights.cut() end   -- object 30's send starts again from chunk 1, a new version
    end

    -- Strip.lua's layout ran: the row's chunk is dropped, and so is the carousel's send; object 30's cursor learns
    -- the chunk length (a send of another length is cut: it leaves the directory, and starts again at its next turn).
    function S2.laidOut(chunkLen)
        S.car = nil
        if ns.Fights then ns.Fights.laidOut(chunkLen) end
    end

    local function hand(id, o, chunks, index, new)
        -- one table, refilled (#175): Strip.lua keeps it as `sending` and sets its `till`
        current.id, current.version, current.chunks, current.index, current.new, current.till = id, o.version, chunks, index, new, nil
        current.again = nil
        return current
    end

    -- whether a version may begin to go, on any path: object 29 says no for a read that is not the newest
    -- of the open visit (review of #482, redesign note 2, rule 1). A send begun goes on.
    local function mayStart(o) return not o.stale or not o.stale(o) end
    -- The looks, at every decision: the objects built also while another object's chunks go. `sending` is the
    -- carousel's own send: each guard keeps an object's own new send from a newer version.
    local function looks(sending, ids, objects, refresh, now)
        -- the merchant's whole read (29, #481) is looked for every 0.5 s, also while another object's
        -- chunks go and during a refresh round (review of #482, redesign note 3), but not while its own
        -- new send or send once again goes: a newer version in the directory would make a reader drop
        -- the rest of it (section 11). A round is never a 29 version's first delivery (`wholeFirst`), so a
        -- version built during one cuts only a resend. A look that finds the same read builds nothing.
        local o29 = ids >= 29 and objects[29]
        if o29 and now >= S.look
            and not (sending and sending.new and sending.id == 29 and sending.index < #sending.chunks) then
            S.look = now + 0.5
            o29.dirty = true
            refresh(29, now)
        end
        -- a target lost (2): built at once, not at its turn in the scan (up to about 5 s), also while another object's
        -- chunks go, but not while its own new send goes (as 29 above). A reader saw object 2 keep the last target 4.5 s
        -- after the fast block's flags lost it (7 Dec 2026). Only a loss: a build at every target change paints over
        -- rule 4's bars in the perf test's play (761 and 1026 squares a second). `refresh` builds at most once a second
        -- (`every`); the mark stays until it has built, and that version goes first (`first`, below; a later version of object 2 does not).
        -- HelloCast's manifest (31, #685) is looked for at each decision, as 29 (not while its own new send goes): a
        -- reader presses no key until it holds the manifest of byte 3's generation. The text function's key is the
        -- manifest table, so a look that finds the same table builds nothing.
        -- The aura area's manifest (32, #719) the same way: a reader reads no cell until it holds the manifest of
        -- the marker's layout.
        for id = 31, math.min(ids, 32) do
            local o = objects[id]
            if o and not (sending and sending.new and sending.id == id and sending.index < #sending.chunks) then
                o.dirty = true
                refresh(id, now)
            end
        end
        -- 33 on: the feeds and the sheet. The other add-ons' feeds (#735) are marked by their add-on's own callback and
        -- by the safety net, the sheet (34, #489) by its stats events and the safety net; each is built at the next
        -- decision when marked, not while its own new send goes (as 31 above). `every` and `gap` bound the reads, and
        -- the sheet waits until its newest version has gone whole (`waitSent`); a mark held back stays until it is built.
        for id = S2.FEEDS, ids do
            local o = objects[id]
            if o and o.dirty and not (sending and sending.new and sending.id == id and sending.index < #sending.chunks) then
                refresh(id, now)
            end
        end
        -- the login's window (S2.login): object 10's version as it is, asked to go once again; a send once again
        -- already asked for this version is not asked twice
        local o10 = ids >= 10 and objects[10]
        if S.loginUntil and now < S.loginUntil and now >= S.loginNext and o10 and o10.obj then
            S.loginNext = now + S2.LOGIN_EVERY
            if not (o10.againAt and o10.againVer == o10.version) then
                o10.againAt, o10.againVer, o10.againSince = now, o10.version, now
            end
        end
        local o2 = ids >= 2 and objects[2]
        if o2 and o2.soon and not (sending and sending.new and sending.id == 2 and sending.index < #sending.chunks) then
            refresh(2, now)
            if not o2.dirty then o2.soon, o2.first = nil, o2.sent ~= o2.version and o2.version or nil end
        end
    end
    -- The carousel's decision: its send's next chunk, the counters, the refresh round, new versions, sends once
    -- again. `sending` is its own last chunk, or nil.
    local function carousel(sending, ids, objects, refresh, chunks, now, dwell)
        if sending and sending.new then
            if sending.index < #sending.chunks then
                sending.index, sending.till = sending.index + 1, nil
                return sending
            end
            -- a version sent whole; the question (object 1) goes twice, then leaves
            local o = objects[sending.id]
            if o and o.version == sending.version then
                if o.rounds then
                    o.rounds = o.rounds - 1
                    if o.rounds <= 0 then o.obj, o.rounds = nil, nil end
                else
                    o.sent = o.version
                    -- format 3: a new version goes whole once again 1 s later (docs/specs/232.md)
                    -- (a send once again that began before a later request leaves that request
                    -- waiting: a stall during it asks for one more; an earlier due time stays)
                    if sending.again then
                        if (o.againSince or 0) <= (sending.startedAt or 0) then o.againAt = nil end
                    elseif not (o.againAt and o.againVer == o.version and o.againAt <= now + 1) then
                        o.againAt, o.againVer, o.againSince = now + 1, o.version, now
                    end
                end
            end
        end
        if not sending and now < S.nextAt then return nil end
        S.nextAt = now + dwell
        -- One id every second decision is built afresh, in turn (Strip.lua's refresh: only when it was
        -- marked changed). Each id comes round in about 4.6 s, as format 1's carousel reads them: no
        -- more memory or work than format 1 (tests/strip_perf_test.lua).
        S.tick = S.tick + 1
        -- the unit table (24) is built every 5th decision, besides its turn: party and raid units
        -- are asked for every 0.2 to 0.5 s (#213)
        if ids >= 24 and S.tick % 5 == 0 then refresh(24, now) end
        -- the guide's waypoint (7) is asked for every 5th decision too, besides its turn in the scan
        -- (about 5 s): the local program saw it a step behind 11 (23 Nov 2026). It is built only when
        -- marked (each second) and a second has passed. Not 11 (the steps): built that often its text
        -- asks for 12.3 KB a second in the perf test's play, over rule 4's 11.2. Not 5 (the quests):
        -- the quest log's event comes often in play, and with it each second the read asks for 12.6 KB
        -- (review of #319); a quest's speed needs a cheaper read first
        if ids >= 7 and S.tick % 5 == 2 then refresh(7, now) end
        if S.tick % 2 == 0 then
            S.scan = S.scan % min(ids, S2.SCAN) + 1   -- not 29: it has its own look every 0.5 s (above)
            -- the names (25) go by the refresh only: not built while the round sends them, or the
            -- directory names a newer version and the reader drops the rest of the send (spec 232,
            -- section 11). The mark stays, so they are built at their next turn.
            if not (S.scan == 25 and S.rid == 25 and S.rlist and S.rk < #S.rlist) then refresh(S.scan, now) end
        end
        -- every 6th decision is the refresh's, so that changes that never stop cannot starve it
        S.idle = S.idle + 1
        if S.idle % S2.REFRESH_EVERY == 0 then
            -- the version the round began is sent to its end, also when a newer one came
            -- meanwhile (a large object that changes often would never be sent whole)
            if S.rlist and S.rk < #S.rlist then
                S.rk = S.rk + 1
                local o = objects[S.rid]
                if o then
                    current.id, current.version, current.chunks, current.index, current.new, current.till =
                        S.rid, S.rver, S.rlist, S.rk, false, nil
                    current.again = nil
                    return current
                end
            end
            for step = 0, ids do
                local id = step == 0 and S.rid or (S.rid + step - 1) % ids + 1
                local o = id >= 1 and objects[id]
                -- `wholeFirst` (29): a round never begins on a version that has not gone whole (redesign note 3)
                local list = o and o.obj and mayStart(o) and not (o.wholeFirst and o.sent ~= o.version) and chunks(o)
                if list and step == 0 then list = nil end   -- the object the round was on: done
                if list then
                    S.rid, S.rk, S.rver, S.rlist = id, 1, o.version, list
                    return hand(id, o, list, 1, false)
                end
            end
        end
        -- a version not yet sent whole: object 24 first, then the one that waits longest
        local best, bestAt
        for id = 1, ids do
            local o = objects[id]
            if o and not o.obj then o = nil end
            -- object 25 (names) goes by the refresh only (section 7)
            if o and id ~= 25 and o.sent ~= o.version and mayStart(o) and chunks(o) then
                if id == 2 and o.first == o.version then o.first, best = nil, id break end   -- the lost target's version first
                if id == 24 then best = id break end
                if not best or (o.changedAt or 0) < bestAt then best, bestAt = id, o.changedAt or 0 end
            end
        end
        if best then
            local o = objects[best]
            return hand(best, o, chunks(o), 1, true)
        end
        -- format 3: a version due to go once again, after every new one (the refresh keeps its
        -- decisions above)
        for id = 1, ids do
            local o = objects[id]
            if o and o.againAt and o.againVer ~= o.version then o.againAt = nil end
            if o and o.obj and o.againAt and now >= o.againAt and mayStart(o) and chunks(o) then
                local c = hand(id, o, chunks(o), 1, true)
                c.again, c.startedAt = true, now
                return c
            end
        end
        return nil
    end

    -- The chunk to draw next, or nil for none. `sending` is the chunk whose time is up, or nil.
    -- `refresh(id)` gives the object's newest version (Strip.lua's `refresh`), `chunks(o)` its
    -- chunks. Decided once a dwell (`now`, `dwell` seconds).
    -- `cursor` (HelloLink/Outbox.lua, object 30), when given, shares the decisions (docs/plans/449.md, section 2.1):
    -- after the looks, a forced turn when object 30 has work and the carousel has decided twice since the last
    -- one; else the carousel decides, and an empty decision goes to object 30. The carousel keeps its own send
    -- (`S.car`), so the looks' guards and its next chunk never read object 30's. Without a cursor, as before #449.
    function S2.nextSend(sending, ids, objects, refresh, chunks, now, dwell, cursor)
        if not cursor then
            looks(sending, ids, objects, refresh, now)
            return carousel(sending, ids, objects, refresh, chunks, now, dwell)
        end
        looks(S.car, ids, objects, refresh, now)
        local due = cursor.due()
        if due and S.since >= 2 then
            S.since = 0
            return cursor.take()
        end
        S.since = S.since + 1
        S.car = carousel(S.car, ids, objects, refresh, chunks, now, dwell)
        if S.car or not due then return S.car end
        return cursor.take()
    end

    ----------------------------------------------------------------------
    -- Objects 24 to 27 (section 7): units, names, auras, cooldowns; 25 in JSON, the others in
    -- binary. Every value from the client goes through `r.plain` (a secret one is nil) before
    -- anything else: before `type`, a comparison or a sum.
    ----------------------------------------------------------------------
    -- A JSON string; most here (references, tokens, class names) need no escape, and so ask
    -- for no memory (Strip.lua's jsonString makes a function each call).
    local function q(r, s)
        if s:find("[%c\"\\]") then return r.jsonString(s) end
        return "\"" .. s .. "\""
    end
    -- A number the client gave, or nil when it is secret or no number.
    local function n(r, v)
        return r.num(r.plain(v))
    end
    S2.SECRET = {}   -- a text function's answer for format 253: the client keeps it secret now
    S2.IDS = 37      -- the object ids, 1 to this (37: the answer to a waypoint from outside, #799) (36: the account and its characters, #768) (35: the talent tree's shape, read once a UI session) (28: the open windows, #232 part D item 4; 29: the merchant's whole read, #481;
                     -- 30: the fight records, #449, sent by their own cursor, HelloLink/Outbox.lua; 31: HelloCast's
                     -- manifest, #685; 32: the aura area's manifest, #719; 33: Syndicator's bank and mail, #735;
                     -- 34: the sheet, #489)
    S2.SCAN = 28     -- the ids the scan builds in turn when marked; 29, 31 and 32 have their own looks (#481, #685, #719)
    S2.FEEDS = 33    -- the first of the other add-ons' feeds (#735): each built at the next decision when marked; the
                     -- sheet (34) the same way
    -- Object 34's marks (docs/specs/489.md section 4): a stats event of the player or the pet sets the mark to 1 s
    -- after it, never later than 2 s after the first event not yet marked. `sheetMark` (each update) marks it then.
    function S2.sheetEvent(unit, now)
        unit = S2.reads.plain(unit)
        if unit ~= "player" and unit ~= "pet" then return end
        S2.sheetFirst = S2.sheetFirst or now
        S2.sheetDue = min(now + 1, S2.sheetFirst + 2)
    end
    function S2.sheetMark(now, mark)
        if S2.sheetDue and now >= S2.sheetDue then
            S2.sheetDue, S2.sheetFirst = nil, nil
            mark(34)
        end
    end
    local names, nameCount = {}, 0   -- "C:740" -> { name, hash, seen }: what object 25 sends
    local NAME_LIFE, NAMES_MAX = 300, 200

    -- A reference "<kind>:<id>:<hash>" for a creature, a spell or an item with a name; the name is
    -- kept for object 25 while there is room (a full list never costs a reference). nil when the
    -- id or the name cannot be read.
    -- A reference's id and hash, its name kept for object 25; nil for a thing with no id or name.
    -- Binary objects write the two numbers (`refB`); `ref` gives the text.
    function S2.refParts(r, kind, id, name, now)
        id, name = r.plain(id), r.plain(name)
        if type(id) == "string" then id = tonumber(id) end   -- a creature's id comes from its GUID as text
        id = r.num(id)
        if not id or id < 1 or type(name) ~= "string" or name == "" then return nil end
        id = floor(id)
        local nameKey = kind .. ":" .. id
        local hash = r.nameHash(name)
        local kept = names[nameKey]
        if not kept and nameCount < NAMES_MAX then
            kept = {}
            names[nameKey], nameCount = kept, nameCount + 1
        end
        if kept then kept.name, kept.hash, kept.seen = name, hash, now end
        return id, hash, nameKey
    end
    local function ref(r, kind, id, name, now)
        local whole, hash, nameKey = S2.refParts(r, kind, id, name, now)
        if not whole then return nil end
        return nameKey .. ":" .. hash
    end

    -- A unit's reference: a creature by its npc id; a player, or a player's pet, by a hash of its
    -- GUID with no name (decision 13).
    -- Gives the reference's text, then its kind, id and hash (format 3's binary objects). Last, the
    -- check of section 3 over its GUID (object 24's `g`, HelloLink 2.8.0).
    local function who(r, unit, now)
        local guid = r.plain(r.get("UnitGUID", unit))
        if type(guid) ~= "string" then return nil end
        if guid:match("^Player%-") or guid:match("^Pet%-") then
            local h = r.nameHash(guid)
            return ("P:%d:0"):format(h), "P", h, 0, h
        end
        local cid = r.creatureId(guid)
        local id, hash, nameKey = S2.refParts(r, "C", cid, r.get("UnitName", unit), now)
        if not id then return nil end
        return nameKey .. ":" .. hash, "C", id, hash, r.nameHash(guid)
    end

    local UNITS = { "focus", "mouseover" }
    for i = 1, 4 do UNITS[#UNITS + 1] = "party" .. i end
    for i = 1, 4 do UNITS[#UNITS + 1] = "partypet" .. i end
    for i = 1, 40 do UNITS[#UNITS + 1] = "raid" .. i end
    for i = 1, 5 do UNITS[#UNITS + 1] = "boss" .. i end
    local FAST_UNITS = { "player", "pet", "target" }   -- a target that is one of these is named so
    local PLATES = {}
    for i = 1, 40 do PLATES[i] = "nameplate" .. i end

    -- tables kept for the reads of every unit (#175): no new table a unit
    local classValues, castValues, channelValues = {}, {}, {}
    -- One unit's values, read into the kept table U (#175), for the binary writer. Nil when the
    -- unit has no reference.
    local U = {}
    local function unitRead(r, unit, now, byGuid)
        local id, kind, wid, whash, g = who(r, unit, now)
        if not id then return nil end
        U.kind, U.wid, U.whash, U.g = kind, wid, whash, g
        local level = n(r, r.get("UnitLevel", unit))
        U.level = level and (level < 0 and -1 or floor(level)) or -1
        local okClass, classes = r.readInto(classValues, "UnitClass", unit)
        local file = okClass and r.plain(classes[2]) or nil
        U.file = type(file) == "string" and file or nil
        local classification = r.plain(r.get("UnitClassification", unit))
        U.class = type(classification) == "string" and classification or nil
        local f = 0
        f = r.flag(f, 1, "UnitIsDead", unit)
        f = r.flag(f, 2, "UnitAffectingCombat", unit)
        f = r.flag(f, 4, "UnitCanAttack", "player", unit)
        f = r.flag(f, 8, "UnitIsConnected", unit)
        U.flags = f and floor(f) or nil
        local tguid = r.plain(r.get("UnitGUID", unit .. "target"))
        U.target = nil
        if type(tguid) == "string" then
            U.target = byGuid[tguid] or who(r, unit .. "target", now)
        end
        local threat = n(r, r.get("UnitThreatSituation", "player", unit))
        U.threat = threat and floor(threat) or nil
        local petThreat = n(r, r.get("UnitThreatSituation", "pet", unit))   -- nil: no pet, none, or secret
        U.petThreat = petThreat and floor(petThreat) or nil
        local mark = n(r, r.get("GetRaidTargetIndex", unit))
        U.mark = mark and floor(mark) or nil
        local okCast, cast = r.readInto(castValues, "UnitCastingInfo", unit)
        local sid, shash
        if okCast then sid, shash = S2.refParts(r, "S", cast[9], cast[1], now) end
        if not sid then
            local okChannel, channel = r.readInto(channelValues, "UnitChannelInfo", unit)
            if okChannel then sid, shash = S2.refParts(r, "S", channel[8], channel[1], now) end
        end
        U.sid, U.shash = sid, shash
        return U
    end

    -- The units that exist, all of them first, so that a unit's target names any of them by its
    -- token (a party member that targets a later one).
    local byGuid, present, presentCount = {}, {}, 0
    local function unitsPresent(r)
        for k in pairs(byGuid) do byGuid[k] = nil end
        for _, unit in ipairs(FAST_UNITS) do
            local g = r.plain(r.get("UnitGUID", unit))
            if type(g) == "string" then byGuid[g] = unit end
        end
        presentCount = 0
        for _, unit in ipairs(UNITS) do
            local ok, exists = r.read("UnitExists", unit)
            if ok and exists then
                presentCount = presentCount + 1
                present[presentCount] = unit
                local g = r.plain(r.get("UnitGUID", unit))
                if type(g) == "string" and not byGuid[g] then byGuid[g] = unit end
            end
        end
    end

    -- The names the fast data names (section 7): the target's, the target of target's, the pet's
    -- target, the cast, the main hand and the last loot. Noted once a second.
    local fastCast = {}
    function S2.noteFast(now)
        local r = S2.reads
        for _, unit in ipairs({ "target", "targettarget", "pettarget" }) do
            local guid = r.plain(r.get("UnitGUID", unit))
            local id = type(guid) == "string" and r.creatureId(guid)
            if id then ref(r, "C", id, r.get("UnitName", unit), now) end
        end
        local okCast, cast = r.readInto(fastCast, "UnitCastingInfo", "player")
        if okCast then ref(r, "S", cast[9], cast[1], now) end
        local okChannel, channel = r.readInto(fastCast, "UnitChannelInfo", "player")
        if okChannel then ref(r, "S", channel[8], channel[1], now) end
        local mainHand = r.get("GetInventoryItemID", "player", 16)
        if mainHand then ref(r, "I", mainHand, r.get("C_Item.GetItemNameByID", mainHand), now) end
        local looted = S2.lootItem and S2.lootItem()
        if looted then ref(r, "I", looted, r.get("C_Item.GetItemNameByID", looted), now) end
    end

    -- Object 25: the names named in the last 5 minutes. Sent by the refresh only (section 7).
    -- The names still alive, their keys in order; the old ones forgotten.
    local function namesList()
        local now, list = _G.GetTime and _G.GetTime() or 0, {}
        for nameKey, kept in pairs(names) do
            if now - kept.seen > NAME_LIFE then
                names[nameKey], nameCount = nil, nameCount - 1
            else
                list[#list + 1] = nameKey
            end
        end
        table.sort(list)
        return list
    end
    function S2.namesText()
        local list = namesList()
        local r = S2.reads
        for i, nameKey in ipairs(list) do
            list[i] = ("%s: [%s, %d]"):format(q(r, nameKey), q(r, names[nameKey].name), names[nameKey].hash)
        end
        return "{" .. table.concat(list, ", ") .. "}"
    end

    -- Object 26: the player's, the target's and the pet's auras, helpful first. The client refuses the read
    -- in combat (an error, seen 20 Nov 2026), and a secret aura is refused too: format 253.
    local AURA_UNITS, AURA_FILTERS = { "player", "target", "pet" }, { "HELPFUL", "HARMFUL" }

    ----------------------------------------------------------------------
    -- Format 3's objects in binary (object format 2; docs/specs/232.md, part E). The shapes are
    -- reader/hellolink-format/src/objects.rs; tests/vectors/objects3.json holds both sides to the
    -- same bytes. Each writer puts its value at b[n + 1] on and gives the place after it.
    ----------------------------------------------------------------------
    local function uvar(b, at, v)   -- LEB128 of a whole number of 0 or more
        -- not a finite number of 0 or more (NaN, infinity): 0, so that the loop always ends. Up to 2^54:
        -- the zigzag of a whole number up to 2^53 (twice it, exact in a double; review of #262)
        if v ~= v or v < 0 or v > 2 ^ 54 then v = 0 end
        v = floor(v)
        repeat
            local low = v % 128
            v = floor(v / 128)
            at = at + 1
            b[at] = v > 0 and low + 128 or low
        until v == 0
        return at
    end
    local function svar(b, at, v) return uvar(b, at, v >= 0 and 2 * v or -2 * v - 1) end   -- zigzag
    -- ten times a number with one decimal, rounded as `%.1f` rounds it (as the JSON of formats 1
    -- and 2 did); a number that is not finite as 0 (it would never end the LEB128 loop)
    local function tenthsOf(v)
        if v ~= v or v >= 2 ^ 49 or v <= -2 ^ 49 then v = 0 end   -- not finite, or too large: 0
        return floor(tonumber(("%.1f"):format(v)) * 10 + 0.5)
    end
    local function tenths(b, at, v) return svar(b, at, tenthsOf(v)) end
    local function text(b, at, s)
        at = uvar(b, at, #s)
        for i = 1, #s do b[at + i] = s:byte(i) end
        return at + #s
    end
    -- a reference's id and hash: the id (LEB128), then the hash, 16 bits little-endian
    local function refB(b, at, id, hash)
        at = uvar(b, at, id)
        b[at + 1], b[at + 2] = hash % 256, floor(hash / 256)
        return at + 2
    end
    S2.bin = { uvar = uvar, svar = svar, tenths = tenths, tenthsOf = tenthsOf, text = text, ref = refB }

    -- Object 26 in binary, its reads kept in place a build (#175).
    local A = { id = {}, hash = {}, stacks = {}, dur = {}, exp = {}, src = {}, pn = {}, pv = {} }
    -- An aura's `points` (shape revision 2, #489, docs/specs/489.md section 6) as the k-th aura's: A.pn[k] its count of
    -- values, each in A.pv[k]; -1 for null (no table, or a value that is not a finite number). False when the table or
    -- a value in it is secret: the whole object is then format 253. Each value is asked about before anything else.
    -- The one rule for `points` (docs/specs/489.md section 6; the redesign note on #743): one pass of pairs asks
    -- every value whether it is secret (any, or a secret table: false, the whole object 253), counts the keys (n)
    -- and notes whether each is a whole number of at least 1, and the highest (top). The table is a list only if
    -- every key is such a number and top == n: its keys are then exactly 1 to n. Else null, with no loop to top.
    -- A list whose values are all finite numbers is encoded whole (`{}` gives []); any other value: null. No cap.
    local function pointsOf(r, p, k)
        if r.secret(p) then return false end
        A.pn[k] = -1
        if type(p) ~= "table" then return true end
        local keys, top, whole = 0, 0, true
        for key, v in pairs(p) do
            if r.secret(v) then return false end
            keys = keys + 1
            if type(key) == "number" and key >= 1 and key == floor(key) then
                if key > top then top = key end
            else
                whole = false
            end
        end
        if not whole or top ~= keys then return true end
        local list = A.pv[k] or {}
        A.pv[k] = list
        for i = 1, keys do
            local v = p[i]
            if type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then return true end
            list[i] = v
        end
        A.pn[k] = keys
        return true
    end
    function S2.aurasBin(b)
        local r, now = S2.reads, _G.GetTime and _G.GetTime() or 0
        local get = r.lookup("C_UnitAuras.GetAuraDataByIndex")
        if type(get) ~= "function" then return nil end
        -- the pet's list only while UnitExists("pet") is plain true (shape revision 2: presence bit 2)
        local okPet, pet = r.read("UnitExists", "pet")
        local units = (okPet and pet == true) and 3 or 2
        b[1] = units == 3 and 7 or 3                 -- presence: player and target, and the pet
        local at = 1
        for u = 1, units do
            local unit = AURA_UNITS[u]
            local count = 0
            for _, filter in ipairs(AURA_FILTERS) do
                for i = 1, 40 do
                    local ok, a = pcall(get, unit, i, filter)
                    if not ok then return S2.SECRET end
                    if r.secret(a) then return S2.SECRET end
                    if type(a) ~= "table" then break end
                    if r.secret(a.spellId) or r.secret(a.name) or r.secret(a.expirationTime) then return S2.SECRET end
                    -- points before the aura can be skipped (a name "" gives no reference): a secret one makes the
                    -- whole object secret all the same (review of #743); the slot is the next aura's
                    if not pointsOf(r, a.points, count + 1) then return S2.SECRET end
                    local id, hash = S2.refParts(r, "S", a.spellId, a.name, now)
                    if id then
                        count = count + 1
                        local stacks, duration, expires = n(r, a.applications), n(r, a.duration), n(r, a.expirationTime)
                        local source = r.plain(a.sourceUnit)
                        A.id[count], A.hash[count] = id, hash
                        A.stacks[count] = stacks and floor(stacks) or 0
                        A.dur[count], A.exp[count] = duration or 0, expires or 0
                        A.src[count] = type(source) == "string" and source or false
                    end
                end
            end
            at = uvar(b, at, count)
            for k = 1, count do
                at = refB(b, at, A.id[k], A.hash[k])
                at = svar(b, at, A.stacks[k])
                at = tenths(b, at, A.dur[k])
                at = tenths(b, at, A.exp[k])
                if A.src[k] then
                    b[at + 1] = 1
                    at = text(b, at + 1, A.src[k])
                else
                    at = at + 1
                    b[at] = 0
                end
                if A.pn[k] < 0 then
                    at = at + 1
                    b[at] = 0
                else
                    b[at + 1] = 1
                    at = uvar(b, at + 1, A.pn[k])
                    for j = 1, A.pn[k] do at = tenths(b, at, A.pv[k][j]) end
                end
            end
        end
        return at
    end

    -- Object 24 in binary: a record of the 55 unit tokens and "nameplates" (56 presence bits in
    -- 7 bytes), each unit as `unitRead` read it. Shape revision 2 (HelloLink 2.8.0): each unit has
    -- g and the pet's threat at its end, so the object goes as object format 4 (5 deflated).
    local UNIT_AT = {}
    for i, unit in ipairs(UNITS) do UNIT_AT[unit] = i - 1 end   -- a token's field, from 0
    local function whoB(b, at, kind, id, hash)
        b[at + 1] = kind:byte()
        return refB(b, at + 1, id, hash)
    end
    S2.bin.who = whoB
    local function optText(b, at, s)
        if not s then b[at + 1] = 0 return at + 1 end
        b[at + 1] = 1
        return text(b, at + 1, s)
    end
    local function optInt(b, at, v)
        if not v then b[at + 1] = 0 return at + 1 end
        b[at + 1] = 1
        return svar(b, at + 1, v)
    end
    S2.bin.optText, S2.bin.optInt = optText, optInt
    local function unitBin(b, at)
        at = whoB(b, at, U.kind, U.wid, U.whash)
        at = svar(b, at, U.level)
        at = optText(b, at, U.file)
        at = optText(b, at, U.class)
        at = optInt(b, at, U.flags)
        at = optText(b, at, U.target)
        at = optInt(b, at, U.threat)
        at = optInt(b, at, U.mark)
        if U.sid then
            b[at + 1] = 1
            at = whoB(b, at + 1, "S", U.sid, U.shash)
        else
            at = at + 1
            b[at] = 0
        end
        -- shape revision 2 (object format 4, HelloLink 2.8.0): g and the pet's threat at the end
        at = optInt(b, at, U.g)
        return optInt(b, at, U.petThreat)
    end
    -- #401 (docs/specs/401.md, section 3): a hostile creature plate's six range answers, each true,
    -- false or nil (the client gave nil, an error or a secret, or has no such function), in the order
    -- CheckInteractDistance 3, 2, 1, 4; Auto Shot (75); the item 18904 (35 yd). In binary a Packed
    -- of six Opt(Bool): a byte of present bits (bit 0 the first), then a byte for each answer there.
    local ANS = {}   -- kept: one plate's answers (#175)
    local function answer(v) if v == true or v == false then return v end return nil end
    local function rangeBin(b, at, r, unit, asked)
        if asked then
            ANS[1] = answer(r.get("CheckInteractDistance", unit, 3))
            ANS[2] = answer(r.get("CheckInteractDistance", unit, 2))
            ANS[3] = answer(r.get("CheckInteractDistance", unit, 1))
            ANS[4] = answer(r.get("CheckInteractDistance", unit, 4))
            ANS[5] = answer(r.get("C_Spell.IsSpellInRange", 75, unit))
            ANS[6] = answer(r.get("C_Item.IsItemInRange", 18904, unit))
        else
            for i = 1, 6 do ANS[i] = nil end
        end
        local bits = 0
        for i = 1, 6 do if ANS[i] ~= nil then bits = bits + 2 ^ (i - 1) end end
        at = at + 1
        b[at] = bits
        for i = 1, 6 do
            if ANS[i] ~= nil then at = at + 1; b[at] = ANS[i] and 1 or 0 end
        end
        return at
    end
    local function optTenths(b, at, v)
        if not v then b[at + 1] = 0 return at + 1 end
        b[at + 1] = 1
        return tenths(b, at + 1, v)
    end
    S2.RANGE_SPELL = 75
    S2.ANCHOR_AGE = 5   -- seconds: the build's frame may be this old at most (it is one frame old, 0.1 s, in play)

    local plateBuf = {}
    -- Object 24 in shape revision 3 (object format 6, #401). `k`, when given, gets the key of the
    -- version (S2.refreshBin): the bytes up to `plateMax` and the half-hour of the build's wall clock,
    -- so a change of `seq`, `clock` or `me` alone makes no new version, and one is never older than 30 min.
    function S2.unitsBin(b, k)
        local r, now = S2.reads, _G.GetTime and _G.GetTime() or 0
        unitsPresent(r)
        for i = 1, 8 do b[i] = 0 end
        local at = 8
        for i = 1, presentCount do
            local unit = present[i]
            if unitRead(r, unit, now, byGuid) then
                local field = UNIT_AT[unit]
                local byte = 1 + floor(field / 8)
                b[byte] = b[byte] + 2 ^ (field % 8)
                at = unitBin(b, at)
            end
        end
        b[7] = b[7] + 2 ^ (#UNITS % 8)                 -- "nameplates": always there
        local count, len, anyAsked = 0, 0, false
        for i = 1, 40 do
            local unit = PLATES[i]
            local ok, exists = r.read("UnitExists", unit)
            if ok and exists and unitRead(r, unit, now, byGuid) then
                count = count + 1
                len = unitBin(plateBuf, len)
                -- asked only for a plate `--plates` keeps: a creature that can be attacked, not dead
                local f = U.flags
                local asked = U.kind == "C" and f ~= nil and f % 8 >= 4 and f % 2 == 0
                anyAsked = anyAsked or asked
                len = rangeBin(plateBuf, len, r, unit, asked)
            end
        end
        at = uvar(b, at, count)
        for i = 1, len do b[at + i] = plateBuf[i] end
        at = at + len
        -- `range` (field 56, always there): [autoMin, autoMax, plateMax, seq, clock, me]
        b[8] = b[8] + 1
        local info = r.plain(r.get("C_Spell.GetSpellInfo", S2.RANGE_SPELL))
        info = type(info) == "table" and info or nil
        at = optTenths(b, at, info and n(r, rawget(info, "minRange")))
        at = optTenths(b, at, info and n(r, rawget(info, "maxRange")))
        local cvar = r.get("GetCVar", "nameplateMaxDistance")
        at = optTenths(b, at, n(r, type(cvar) == "string" and tonumber(cvar) or cvar))
        -- seq, clock and me of one frame: the last that went up. None (0, 0 and null) before the
        -- first, or when that frame went up over S2.ANCHOR_AGE s ago on the client's GetTime (a row
        -- too narrow to draw for long; a monotonic clock, so no wrap): an old frame is no anchor. Whether
        -- there is one is in the key, so a fresh frame after none makes a new version (review of #411)
        local nowClock = _G.time() % 65536
        local seqNow, clock, drawnAt = S2.lastFrame()
        if not drawnAt or now - drawnAt > S2.ANCHOR_AGE then seqNow, clock = nil, nil end
        local keyLen
        if k then
            for i = 1, at do k[i] = b[i] end
            k[at + 1], k[at + 2] = floor(nowClock / 1800), seqNow and 1 or 0
            keyLen = at + 2
        end
        at = svar(b, at, seqNow or 0)
        at = svar(b, at, clock or 0)
        local map, x, y
        if anyAsked and seqNow then map, x, y = S2.lastPosition() end
        if map and x and y then
            b[at + 1] = 1
            at = svar(b, svar(b, svar(b, at + 1, map), x), y)
        else
            at = at + 1
            b[at] = 0
        end
        return at, keyLen
    end

    -- Object 27: the first 48 used action slots, `[slot, what, active, onGCD, start, duration]`.
    -- `what` is the spell (a macro's spell), or the item; null for anything else. The times are
    -- null while the client keeps them secret (in combat).
    local infoValues, nameValues, cdValues, macroValues = {}, {}, {}, {}   -- kept for 120 slots a build (#175)
    -- The used slots' values, read into kept tables (#175), for the binary writer.
    -- The number of slots read.
    local C = { slot = {}, what = {}, kind = {}, id = {}, hash = {}, active = {}, gcd = {}, start = {}, dur = {} }
    local function cooldownsRead(r, now)
        local count = 0
        for slot = 1, 180 do
            local okInfo, info = r.readInto(infoValues, "GetActionInfo", slot)
            local kind = okInfo and r.plain(info[1])
            if type(kind) == "string" then
                local id = n(r, info[2])
                if kind == "macro" and id then
                    -- Forever gives a macro's spell as ("macro", spellId, "spell"); else the id is
                    -- the macro's, and GetMacroSpell gives its spell
                    if r.plain(info[3]) ~= "spell" then
                        local okMacro, macro = r.readInto(macroValues, "GetMacroSpell", id)
                        id = okMacro and n(r, macro[1])
                    end
                    kind = "spell"
                end
                local wid, whash, wkind
                if kind == "spell" and id then
                    local okName, spellName = r.readInto(nameValues, "C_Spell.GetSpellName", id)
                    wid, whash = S2.refParts(r, "S", id, okName and spellName[1], now)
                    wkind = "S"
                elseif kind == "item" and id then
                    wid, whash = S2.refParts(r, "I", id, r.get("C_Item.GetItemNameByID", id), now)
                    wkind = "I"
                end
                local okCd, cd = r.readInto(cdValues, "C_ActionBar.GetActionCooldown", slot)
                local c = okCd and r.plain(cd[1])
                c = type(c) == "table" and c or nil
                local active, gcd = c and r.plain(c.isActive), c and r.plain(c.isOnGCD)
                count = count + 1
                C.slot[count] = slot
                C.what[count] = wid ~= nil
                C.kind[count], C.id[count], C.hash[count] = wkind, wid, whash
                C.active[count], C.gcd[count] = active == true, gcd == true
                C.start[count] = c and n(r, c.startTime) or false
                C.dur[count] = c and n(r, c.duration) or false
                if count >= 48 then break end
            end
        end
        return count
    end
    -- Object 27 in binary: a record of "slots", each slot packed: one byte of bits, then its values
    -- (objects.rs, `Packed`). Bits from 0: slot is zero, what is there, active, onGCD, start is
    -- there, start is zero, duration is there, duration is zero.
    function S2.cooldownsBin(b)
        local r, now = S2.reads, _G.GetTime and _G.GetTime() or 0
        local count = cooldownsRead(r, now)
        b[1] = 1                                     -- presence: "slots"
        local at = S2.bin.uvar(b, 1, count)
        for k = 1, count do
            local st = C.start[k] and S2.bin.tenthsOf(C.start[k])
            local du = C.dur[k] and S2.bin.tenthsOf(C.dur[k])
            local bits = (C.slot[k] == 0 and 1 or 0) + (C.what[k] and 2 or 0) + (C.active[k] and 4 or 0)
                + (C.gcd[k] and 8 or 0) + (st and 16 or 0) + (st == 0 and 32 or 0) + (du and 64 or 0) + (du == 0 and 128 or 0)
            at = at + 1
            b[at] = bits
            if C.slot[k] ~= 0 then at = S2.bin.svar(b, at, C.slot[k]) end
            if C.what[k] then at = S2.bin.who(b, at, C.kind[k], C.id[k], C.hash[k]) end
            if st and st ~= 0 then at = S2.bin.svar(b, at, st) end
            if du and du ~= 0 then at = S2.bin.svar(b, at, du) end
        end
        return at
    end

    -- When objects 24 to 27 are marked changed: units twice a second, auras and cooldowns once,
    -- names every 5 s; the fast data's names once a second.
    local since = { units = 0, each = 0, names = 0 }
    function S2.marks(elapsed, mark)
        since.units, since.each, since.names = since.units + elapsed, since.each + elapsed, since.names + elapsed
        if since.units >= 0.5 then since.units = 0; mark(24) end
        if since.each >= 1 then
            since.each = 0
            mark(26); mark(27)
            S2.noteFast(_G.GetTime and _G.GetTime() or 0)
        end
        if since.names >= 5 then since.names = 0; mark(25) end
    end

    -- When each of the last 512 frames went up, by the addon's clock, with its seq: kept in the
    -- saved data (`HelloLinkDB.frames`), to set against the reader's record (#213: frames that
    -- no capture saw). One ring of numbers, filled in place: no memory a frame.
    local RING = 512
    function S2.noteFrame(db, seq, session)
        local ring = db.frames
        -- one session's frames only: a new UI session (a /reload) starts the ring afresh
        if type(ring) ~= "table" or type(ring.at) ~= "number" or ring.session ~= session then
            ring = { at = 0, t = {}, seq = {}, session = session }
            db.frames = ring
        end
        ring.at = ring.at % RING + 1
        ring.t[ring.at] = _G.GetTime and _G.GetTime() or 0
        ring.seq[ring.at] = seq
    end

    -- The square's side in pixels, 1 to 4 (`size2`: `size` was format 1's, never under 2).
    function S2.side(db)
        return db.size2 or 1
    end

    -- The chunks' length changed (size, place, depth): every object gets a new version, so that a
    -- reader that holds a version cut the old way takes the new chunks (review of #227).
    local lastChunkLen
    function S2.rechunked(objects, chunkLen)
        if chunkLen == lastChunkLen then return end
        lastChunkLen = chunkLen
        for _, o in pairs(objects or {}) do
            if o.obj then o.version, o.sent = ((o.version or 0) + 1) % 65536, nil end
            -- an object with a lighter form chooses again against the new room (review of #325, round 2)
            if o.lite then o.dirty, o.from = true, nil end
        end
    end

    -- How often the level triples are coloured: the four main ones and the target of target on
    -- every second call (10 a second, the frames' rate), the party's on every fourth.
    local levelCalls = 0
    -- After the row starts afresh, the next call colours every triple (review of #227).
    function S2.resetLevels()
        levelCalls = -1
    end
    function S2.levelTurn()
        levelCalls = levelCalls + 1
        return levelCalls % 2 == 0, levelCalls % 4 == 0
    end

    ----------------------------------------------------------------------
    -- Format 3 (docs/specs/232.md, section 6): every frame whole, with the carousel above.
    ----------------------------------------------------------------------
    S2.VERSION3 = 3
    S2.nextFrame = 0      -- the one clock: the next frame is built at or after this time
    -- The back-off (section 4 B): while the game draws fewer than SLOW_FPS frames a second (`slow`, read
    -- once a second at `rateAt`), a chunk begun then stays two frames (`need`, counted in frames, not time); the fixed part
    -- still goes every frame.
    S2.SLOW_FPS, S2.slow, S2.rateAt = 20, false, 0
    -- `fps` is that read for the rate section (id 7, HelloLink 0.23.1.5): floored, at most 255; nil when not known
    S2.fps = nil
    -- The head before a chunk at most: the frame head, the fast section, a directory of objects 1 to 29 and 34 (each
    -- version that may be there from the load; the sheet, #489, is never absent), the event ring at its longest, the
    -- fixed check, the chunk's head and its check. Object 31 (HelloCast's manifest, #685) adds its 3 bytes only once it
    -- exists in this load (S2.castHead): without HelloCast the chunks are as long as before it (review of #689). Object
    -- 32 (the aura area's manifest, #719) the same way, once the area has its first manifest (S2.auraHead). Object 30
    -- (the fight records, #449) the same way, once HelloForever's outbox is a table in this load (S2.fightHead).
    S2.HEAD3_BASE = 8 + 2 + 67 + 2 + 3 * 30 + 3 + 8 * 6 + 4 + 2 + 6 + 2   -- 4: the time section (2.8.0); 8 * 6: 8 actions (#406).
    S2.HEAD3 = S2.HEAD3_BASE
    -- The soft section (0.23.1.6) is not in it either: a frame too long for its row leaves it out after the rate section
    -- Nor are the speed, pitch and breath sections (0.23.1.9) and the party section (0.23.1.10): trimmed the same way
    -- The focus section (0.23.1.3) is not in it: a frame too long for its row leaves it out first (S2.frame3);
    -- so is the rate section (0.23.1.5), which goes before it

    -- The fast section's 67 bytes at bytes[at + 1]: the mask, then every group at full size, an
    -- unknown one as 0, so that every group is always at the same place. The place after it.
    function S2.packFast3(bytes, at, state)
        local mask, to = 0, at + 3
        for i = 1, #GROUPS do
            local g = GROUPS[i]
            local values = state[g[1]]
            if values then mask = mask + BIT[i] end
            for f = 2, #g do to = put(bytes, to, values and values[g[f][1]], g[f][2]) end
        end
        put(bytes, at, mask, 3)
        return to
    end

    local function sums(bytes, first, last)
        local s1, s2 = 0, 0
        for i = first, last do
            s1 = (s1 + bytes[i]) % 255
            s2 = (s2 + s1) % 255
        end
        return s1, s2
    end

    -- The frame at bytes[1] on: the number of bytes. The fixed check's two bytes are left 0 at
    -- `S2.fx + 1` and `S2.fx + 2` (Strip.lua's `show` writes them once the seq is set); the
    -- chunk's own check is written here. `ids` objects go in the directory. `ring` (S2.ringNow)
    -- gives the event ring, after the directory, less its first `skip` events; without it the
    -- frame has none. `state.focus`, when known and `focus` is set, is the focus section (id 5, HelloLink 0.23.1.3).
    -- `state.soft`, when known and `soft` is set, is the soft section (id 8, HelloLink 0.23.1.6): kind, entry; its
    -- `nameHash`, when known, the soft name section (id 9, HelloLink 0.23.1.7) right after it.
    -- `state.rate`, when known and `rate` is set, is the rate section (id 7, HelloLink 0.23.1.5), but only when the whole
    -- frame with it fits `fit` (when given): that is known before the chunk is packed, so a row with no room for it
    -- packs the frame once (review of #619). With `motion` set, `state.speed`, `state.pitch` and `state.breath`, each
    -- when known, are the speed, pitch and breath sections (ids 10, 11, 12, HelloLink 0.23.1.9), after the soft
    -- sections and before the rate section. With `party` set, `state.party`, when known, is the party section (id 13,
    -- HelloLink 0.23.1.10): follow, roster, keys, the units byte, then flags, known and auras for each set bit (1 the
    -- player, 2 to 5 party1 to party4), right after the directory and before the ring; S2.partyIn says whether the frame
    -- has it. `ms`, when
    -- given, is the time section (id 4, HelloLink 2.8.0): the client's milliseconds modulo 65536, after the others.
    local PARTY_BIT = { 1, 2, 4, 8, 16 }
    local function build3(bytes, session, dwell, seq, state, sending, objects, ids, ring, skip, ms, focus, rate, fit, soft,
                          motion, party)
        bytes[1] = S2.VERSION3
        local to = put(bytes, 1, session, 2)
        bytes[to + 1] = dwell
        to = put(bytes, to + 1, seq, 2) + 2          -- fixedLen at bytes 7 and 8, set below
        bytes[to + 1], bytes[to + 2] = 1, 67
        to = S2.packFast3(bytes, to + 2, state)
        local dir = to + 2
        local m = dir
        local fights = ns.Fights   -- object 30 (#449): in the directory only while its send runs, from its cursor
        for id = 1, ids do
            local o = objects[id]
            local version = o and o.obj and o.version or id == 30 and fights and fights.version()
            if version then
                bytes[m + 1] = id
                m = put(bytes, m + 1, version, 2)
            end
        end
        bytes[to + 1], bytes[to + 2] = 2, m - dir
        local p = party and state.party
        S2.partyIn = p and true or false
        S2.framedKeys = p and p.keys or 0   -- byte 3 of this frame, for HelloCast's hold (S2.castFramed)
        -- the party section (id 13, HelloLink 0.23.1.10) right after the directory (the format keeps the fast section
        -- first and the directory second) and before the ring: the ring's length changes with each event, and every
        -- byte after it moves and is painted again (rule 4)
        if p then
            local at, units = m, p.units
            bytes[m + 1], bytes[m + 3], bytes[m + 4], bytes[m + 5], bytes[m + 6] = 13, p.follow, p.roster, p.keys, units
            m = m + 6
            for i = 1, 5 do
                local bit = PARTY_BIT[i]
                if units % (2 * bit) >= bit then
                    bytes[m + 1], bytes[m + 2], bytes[m + 3] = p.flags[i], p.known[i], p.auras[i]
                    m = m + 3
                end
            end
            bytes[at + 2] = m - at - 2
            -- the threat section (id 14, HelloLink 0.23.1.13; spec 685, A6) right after it, only with it: the mob,
            -- then state and per cent for the player, the pet and party1 to party4
            local t = state.threatSection   -- `state.threat` is format 2's threat group
            if t then
                bytes[m + 1], bytes[m + 2], bytes[m + 3] = 14, 13, t.mob
                for i = 1, 12 do bytes[m + 3 + i] = t.units[i] end
                m = m + 15
                -- the fight section (id 15, HelloLink 0.23.1.17; RA2) right after it, only with it: flags, known, then
                -- the state against the target for the player and the pet
                local fs = state.fightSection
                if fs then
                    bytes[m + 1], bytes[m + 2], bytes[m + 3], bytes[m + 4] = 15, 4, fs.flags, fs.known
                    bytes[m + 5], bytes[m + 6] = fs.units[1], fs.units[2]
                    m = m + 6
                end
            end
        end
        if ring then
            local at = m
            bytes[m + 1], bytes[m + 3] = 3, S2.ringCount
            m = m + 3
            for i = skip + 1, #ring do
                local e = ring[i]
                local sizes = S2.KINDS[e[2]]
                bytes[m + 1] = e[2]
                m = m + 1
                for k = 1, #sizes do m = put(bytes, m, e[k + 2], sizes[k]) end
            end
            bytes[at + 2] = m - at - 2
        end
        if focus and state.focus then   -- the focus section (id 5, HelloLink 0.23.1.3), before the time section
            bytes[m + 1], bytes[m + 2], bytes[m + 3] = 5, 1, state.focus
            m = m + 3
            if state.gains then   -- the gains section (id 6, HelloLink 0.23.1.4) with it
                bytes[m + 1], bytes[m + 2], bytes[m + 3] = 6, 1, state.gains
                m = m + 3
            end
        end
        if soft and state.soft then   -- the soft section (id 8, HelloLink 0.23.1.6), before the rate section
            bytes[m + 1], bytes[m + 2], bytes[m + 3] = 8, 4, state.soft.kind
            m = put(bytes, m + 3, state.soft.entry, 3)
            if state.soft.nameHash then   -- the soft name section (id 9, HelloLink 0.23.1.7) right after it, with it
                bytes[m + 1], bytes[m + 2] = 9, 2
                m = put(bytes, m + 2, state.soft.nameHash, 2)
            end
        end
        if motion then   -- the speed, pitch and breath sections (ids 10, 11, 12, HelloLink 0.23.1.9), each when known
            if state.speed then
                bytes[m + 1], bytes[m + 2] = 10, 2
                m = put(bytes, m + 2, state.speed, 2)
            end
            if state.pitch then
                bytes[m + 1], bytes[m + 2] = 11, 2
                m = put(bytes, m + 2, state.pitch, 2)
            end
            local b = state.breath
            if b then
                bytes[m + 1], bytes[m + 2] = 12, 5
                m = put(bytes, put(bytes, m + 2, b.left, 2), b.max, 2)
                bytes[m + 1] = b.flags
                m = m + 1
            end
        end
        -- the bytes after the rate section: the time section, the fixed check, and the chunk (8 + its part) or its 0
        -- a chunk is a table of bytes, or (object 30, #449) `len` bytes of the string `str` from `at`, read here
        local part = sending and sending.chunks and sending.chunks[sending.index]
        local size = part and #part or sending and sending.len
        local after = (ms and 4 or 0) + 2 + (sending and 8 + size or 1)
        if rate and state.rate and (not fit or m + 3 + after <= fit) then   -- the rate section (id 7, 0.23.1.5), before the time section
            bytes[m + 1], bytes[m + 2], bytes[m + 3] = 7, 1, state.rate
            m = m + 3
        end
        if ms then
            bytes[m + 1], bytes[m + 2] = 4, 2
            m = put(bytes, m + 2, ms, 2)
        end
        put(bytes, 6, m - 8, 2)
        S2.fx = m
        bytes[m + 1], bytes[m + 2] = 0, 0
        to = m + 2
        if not sending then
            bytes[to + 1] = 0
            return to + 1
        end
        local at = to
        bytes[to + 1] = sending.id
        to = put(bytes, to + 1, sending.version, 2)
        bytes[to + 1], bytes[to + 2], bytes[to + 3] = sending.index - 1, part and #sending.chunks or sending.count, size
        to = to + 3
        if part then
            for i = 1, size do bytes[to + i] = part[i] end
        else
            local str, from = sending.str, sending.at - 1
            for i = 1, size do bytes[to + i] = str:byte(from + i) end
        end
        to = to + size
        bytes[to + 1], bytes[to + 2] = sums(bytes, at + 1, to)
        return to + 2
    end
    -- The frame (build3). With `fit`, the bytes the row has room for, a frame too long for it first leaves out
    -- the rate section (0.23.1.5; not in HEAD3): the reader then has no rate, not known.
    -- Next the speed, pitch and breath sections together (0.23.1.9; not in HEAD3): the reader then has none, not known.
    -- Next the soft section with its soft name section (0.23.1.6, 0.23.1.7; not in HEAD3): the reader then has no soft
    -- target, not known.
    -- Next the party section (0.23.1.10; not in HEAD3): the reader then has no party state, not known. It goes before
    -- the focus section: a program that presses keys needs the focus bit most (docs/specs/685.md, A3).
    -- Next the focus section and the gains section with it (0.23.1.3, 0.23.1.4; not in HEAD3): the reader then has no focus, not known, never a stale 0.
    -- Then a ring too long for it keeps its newest events and its counter: the reader says the rest lost, and
    -- the fast state still goes.
    -- When even the counter alone does not fit (a full directory on a short row), the frame has no
    -- ring; the next frame that has one says what came in between.
    function S2.frame3(bytes, session, dwell, seq, state, sending, objects, ids, ring, fit, ms)
        local skip, focus, soft = 0, state.focus ~= nil, state.soft ~= nil
        local motion = state.speed ~= nil or state.pitch ~= nil or state.breath ~= nil
        local party = state.party ~= nil
        local len = build3(bytes, session, dwell, seq, state, sending, objects, ids, ring, skip, ms, focus, true, fit, soft,
            motion, party)
        -- still too long: the rate section is already out (build3 left it out); it stays out as the rest is trimmed
        while fit and len > fit and (motion or soft or party or focus or ring) do
            if motion then motion = false elseif soft then soft = false elseif party then party = false
            elseif focus then focus = false elseif skip < #ring then skip = skip + 1 else ring = nil end
            len = build3(bytes, session, dwell, seq, state, sending, objects, ids, ring, skip, ms, focus, false, nil, soft,
                motion, party)
        end
        return len
    end

    -- Builds an object of format 3 in binary (object format 2): its payload into a kept table,
    -- a new version only when the bytes changed, and a new table only then (#175). The client
    -- keeps it secret: format 253; it cannot be read: 255. `check` is Strip.lua's sums. When the
    -- bytes pass `limit`, what one version may send (a raid with its nameplates), they go
    -- deflated by the client (`deflate`, Strip.lua's): object format 3, still binary (#251).
    local binBuf, piece = {}, {}
    local function deflated(len, deflate)
        local strings = {}
        for i = 1, len, 4000 do   -- `unpack` takes a few thousand values at most
            for k = i, math.min(i + 3999, len) do piece[k - i + 1] = binBuf[k] end
            strings[#strings + 1] = string.char(unpack(piece, 1, math.min(4000, len - i + 1)))
        end
        return deflate(table.concat(strings))
    end
    local keyBuf = {}
    function S2.refreshBin(o, now, check, limit, deflate)
        local ok, len, keyLen = pcall(o.bin, binBuf, keyBuf)
        local old, bytes = o.obj
        -- the object format: 2, deflated 3; an object with a later shape revision names its own (24: 6, 7; 26: 4, 5)
        local plain = o.binFormat or 2
        if ok and type(len) == "number" then
            -- a writer that gives a key (the bags' and the gear's: the bytes without the ammunition's
            -- count, #44): no new version while the key is the newest version's
            -- (a key that changed always makes a new version, also when the bytes are the same: another
            -- ammunition; the same key keeps the version only while its encoding still suits the limit)
            local keyChanged
            if type(keyLen) == "number" then
                local k = o.keyRaw
                local rawLen = o.rawLen or 0
                local suits = old and (old[1] == plain and rawLen + 3 <= limit or old[1] == plain + 1 and rawLen + 3 > limit)
                if suits and k and o.keyLen == keyLen then
                    local same = true
                    for i = 1, keyLen do
                        if k[i] ~= keyBuf[i] then same = false break end
                    end
                    if same then return end
                end
                keyChanged = true
                k = k or {}
                for i = 1, keyLen do k[i] = keyBuf[i] end
                o.keyRaw, o.keyLen = k, keyLen
            end
            -- the payload of the newest version again, in the encoding that still suits the limit
            -- (plain while it fits, deflated while it does not): nothing to build, no table
            local raw = o.raw
            local fits = len + 3 <= limit
            if not keyChanged and old and (old[1] == plain and fits or old[1] == plain + 1 and not fits) and raw and o.rawLen == len then
                local same = true
                for i = 1, len do
                    if raw[i] ~= binBuf[i] then same = false break end
                end
                if same then return end
            end
            raw = raw or {}
            for i = 1, len do raw[i] = binBuf[i] end
            o.raw, o.rawLen = raw, len
            -- deflated when it is too large for one version
            local z = len + 3 > limit and deflated(len, deflate)
            if z then
                bytes = { plain + 1 }
                for i = 1, #z do bytes[i + 1] = z:byte(i) end
            else
                bytes = { plain }
                for i = 1, len do bytes[i + 1] = binBuf[i] end
            end
        else
            local kind = (ok and len == S2.SECRET) and 253 or 255
            if old and #old == 3 and old[1] == kind then return end
            bytes = { kind }
        end
        local s1, s2 = check(bytes)
        bytes[#bytes + 1], bytes[#bytes + 2] = s1, s2
        o.version = ((o.version or math.random(0, 65535)) + 1) % 65536
        o.obj, o.changedAt, o.rounds = bytes, now, o.want
        o.from, o.packer, o.method, o.chunks, o.key = false, nil, nil, nil, nil
    end

    -- The game stopped for `gap` seconds: every version that had a chunk up in the second before
    -- the stop is sent whole once again (section 6).
    function S2.stall(objects, ids, now, gap)
        for id = 1, ids do
            local o = objects[id]
            if o and o.upAt and o.upAt >= now - gap - 1 then o.againAt, o.againVer, o.againSince = now, o.version, now end
        end
    end

    -- The event ring (section 6, section 3): the last 8 events of the last 10 s, and a counter
    -- of every event. Kinds and the bytes after the kind byte: 1 loot (item 3, quantity 1),
    -- 2 UI error (number 2), 3 money gained (copper 4), 4 money lost (copper 4), 5 XP gained (3),
    -- 6 a new level (1), 7 death (none), 8 an action used (slot 1, type 1, id 3; docs/specs/406.md),
    -- 9 a quest turned in (id 3), 10 a loading screen (spell 3, seconds since it 1, summons 1), 11 kills (NPC 3,
    -- by 1, count 1), 12 the killer (NPC 3, its death's clock 2): #787, HelloLink 0.23.1.25.
    -- Taken from the client's events and from what the addon reads anyway. An event of the client is
    -- stamped with the time of the next frame (S2.ringNow), so that it costs no GetTime (rule 4).
    S2.KINDS = { { 3, 1 }, { 2 }, { 4 }, { 4 }, { 3 }, { 1 }, {}, { 1, 1, 3 }, { 3 }, { 3, 1, 1 }, { 3, 1, 1 }, { 3, 2 } }
    -- An action leaves the ring's head after 3 s, the others after 10 s (docs/specs/406.md, section 3).
    S2.RING_KEEP, S2.RING_KEEP_ACTION, S2.RING_MAX = 10, 3, 8
    S2.ring, S2.ringCount, S2.ringWas = {}, 0, {}
    function S2.happen(now, kind, a, b, c)
        local r = S2.ring
        S2.ringCount = (S2.ringCount + 1) % 256
        if #r == S2.RING_MAX then table.remove(r, 1) end
        r[#r + 1] = { now, kind, a, b, c }
    end
    -- What changed since the state before: XP and money. A group that is unknown now keeps the
    -- value before it, so a group that comes back says only the change. A level and a death come
    -- from the client's events (PLAYER_LEVEL_UP, PLAYER_DEAD), not from the state.
    function S2.noteRing(state, now)
        local w, l, p = S2.ringWas, state.level, state.purse
        if l and l.level and l.xp then
            if w.level and l.level == w.level and l.xp > w.xp then
                S2.happen(now, 5, l.xp - w.xp)
            elseif w.level and l.level == w.level + 1 and w.xpMax and w.xpMax > w.xp then
                S2.happen(now, 5, w.xpMax - w.xp + l.xp)   -- one level up: the rest of the old and the new
            end
            w.level, w.xp, w.xpMax = l.level, l.xp, l.xpMax
        end
        if p and p.money then
            if w.money and p.money ~= w.money then
                S2.happen(now, p.money > w.money and 3 or 4, math.abs(p.money - w.money))
            end
            w.money = p.money
        end
        -- a level of the client's PLAYER_LEVEL_UP goes after the XP that made it
        if S2.levelUp then
            S2.happen(now, 6, S2.levelUp)
            S2.levelUp = nil
        end
    end
    -- Kills are counted here, { npc, by, count } for each NPC and killer, oldest first (#787). They go in the ring
    -- one entry a second, and only while it has room and holds none of these: a level, a death, a quest, a loading
    -- screen, a killer. So a burst of kills pushes no event out, and none of these five is ever behind a kill's push.
    local FIRST = { [6] = true, [7] = true, [9] = true, [10] = true, [12] = true }
    S2.kills = {}
    function S2.killed(npc, by)
        for _, k in ipairs(S2.kills) do
            if k[1] == npc and k[2] == by then k[3] = k[3] + 1 return end
        end
        S2.kills[#S2.kills + 1] = { npc, by, 1 }
    end
    local function addKill(r, now)
        local k = S2.kills[1]
        if not k or #r >= S2.RING_MAX or S2.killAt and now - S2.killAt < 1 then return end
        for i = 1, #r do if FIRST[r[i][2]] then return end end
        local some = math.min(k[3], 255)
        S2.happen(now, 11, k[1], k[2], some)
        S2.killAt, k[3] = now, k[3] - some
        if k[3] == 0 then table.remove(S2.kills, 1) end
    end
    -- The ring's entries still kept at `now`, oldest first; an event not yet stamped takes `now`.
    function S2.ringNow(now)
        local r = S2.ring
        for i = 1, #r do r[i][1] = r[i][1] or now end
        -- only the head leaves, so the kept events stay the last ones (the reader counts on it)
        while r[1] and r[1][1] < now - (r[1][2] == 8 and S2.RING_KEEP_ACTION or S2.RING_KEEP) do
            table.remove(r, 1)
        end
        addKill(r, now)
        return r
    end
end

local floor, ceil, min, max = math.floor, math.ceil, math.min, math.max
local concat = table.concat

local FINDER = { 4, 2, 1, 7, 0, 6, 3, 5 }
-- squares from the row's start; the layout square (DEPTH_AT + 2) puts the session and the palette
-- one square further on than in format 1
local LEVELS_AT, DEPTH_AT, SESSION_AT, PALETTE_AT = 8, 20, 22, 28
local MAX_CHUNKS = 12
local LOOKS = { 30, 60, 120, 300 }                                 -- seconds after the UI loaded; then every 600

----------------------------------------------------------------------
-- Values from the client. A secret value is never tested, compared or computed on: `plain`
-- hands it to issecretvalue and to nothing else, and gives nil in its place.
----------------------------------------------------------------------
local function plain(v)
    local isSecret = _G.issecretvalue
    if type(isSecret) == "function" and isSecret(v) then return nil end
    return v
end

-- A path is split once and its parts kept (#175): the fast block asks for some forty values
-- ten times a second. The value itself is looked up afresh every time: another addon may
-- have replaced the function since.
local PARTS = {}
local function lookup(path)
    local parts = PARTS[path]
    if parts == nil then
        parts = false
        if path:find(".", 1, true) then
            parts = {}
            for part in path:gmatch("[^%.]+") do parts[#parts + 1] = part end
        end
        PARTS[path] = parts
    end
    if not parts then return _G[path] end
    local v = _G
    for i = 1, #parts do
        if type(v) ~= "table" then return nil end
        v = v[parts[i]]
    end
    return v
end

-- `ok, value` for the first value `path(...)` returns. `ok` is false when the value cannot be
-- used: the function is missing, it failed, or the value is secret. A value of nil with `ok`
-- true is the client saying "nothing" (no target, no cast).
local function read(path, ...)
    local fn = lookup(path)
    if type(fn) ~= "function" then return false end
    local ok, v = pcall(fn, ...)
    if not ok then return false end
    local isSecret = _G.issecretvalue
    if type(isSecret) == "function" and isSecret(v) then return false end
    return true, v
end

-- The first value, or nil when it cannot be used or is nothing.
local function get(path, ...)
    local ok, v = read(path, ...)
    if ok then return v end
    return nil
end

-- Fills `out` with the values, `out.n` their count; what it held before is gone. Nothing is
-- written when a value is secret.
local function fill(out, ok, ...)
    if not ok then return false end
    local isSecret = _G.issecretvalue
    local n = select("#", ...)
    if type(isSecret) == "function" then
        for i = 1, n do
            if isSecret((select(i, ...))) then return false end
        end
    end
    for i = 1, n do out[i] = (select(i, ...)) end
    for i = n + 1, out.n or 0 do out[i] = nil end
    out.n = n
    return true, out
end

local function gather(ok, ...)
    return fill({}, ok, ...)
end

-- `ok, values` for everything `path(...)` returns, by position, with `values.n` their count.
-- `ok` is false when the function is missing or failed, or any of the values is secret.
local function readAll(path, ...)
    local fn = lookup(path)
    if type(fn) ~= "function" then return false end
    return gather(pcall(fn, ...))
end

-- The same into a table the caller keeps, for what is read ten times a second (#175). The
-- values are good until the caller's next read into that table.
local function readInto(out, path, ...)
    local fn = lookup(path)
    if type(fn) ~= "function" then return false end
    return fill(out, pcall(fn, ...))
end

local function num(v)
    return type(v) == "number" and v or nil
end

-- A whole number of a size JSON and the reader can take: not NaN, not infinite.
local function finite(v)
    return type(v) == "number" and v == v and v > -2147483648 and v < 2147483648
end

-- Ring kind 8 (docs/specs/406.md, section 3): each call of UseAction (an action bar's button) as the
-- slot, the type (1 spell, 2 item, 3 macro, 0 not known) and the id (a macro's spell; 0 not known,
-- never the macro's index). Read after the call; the hook calls only GetActionInfo and, for a
-- macro, GetMacroSpell, and puts no table: the values go in the ring's own entry.
local ACTION_TYPES = { spell = 1, item = 2, macro = 3 }
local actionValues, actionMacro = {}, {}
local function actionWhole(v, top)
    return finite(v) and v == floor(v) and v >= 1 and v <= top and v or 0
end
local function actionUsed(slot)
    slot = actionWhole(plain(slot), 255)
    local kind, id = 0, 0
    if slot > 0 then
        local ok, info = readInto(actionValues, "GetActionInfo", slot)
        kind = ok and ACTION_TYPES[plain(info[1])] or 0
        if kind > 0 then
            id = num(plain(info[2]))
            if kind == 3 and id and plain(info[3]) ~= "spell" then
                local okMacro, macro = readInto(actionMacro, "GetMacroSpell", id)
                id = okMacro and num(plain(macro[1])) or nil
            end
            id = actionWhole(id, 16777215)
        end
    end
    ns.Strip2.happen(nil, 8, slot, kind, id)
end
-- Registered and run under pcall: a client with no UseAction, or a refused hook, leaves kind 8 out
-- and HelloLink runs on; an error in the hook never reaches its caller.
if type(_G.hooksecurefunc) == "function" and type(rawget(_G, "UseAction")) == "function" then
    pcall(_G.hooksecurefunc, "UseAction", function(slot) pcall(actionUsed, slot) end)
end

----------------------------------------------------------------------
-- Bytes (sections 4, 5 and 7)
----------------------------------------------------------------------
local function check(bytes, first, last)
    local s1, s2 = 0, 0
    for i = first or 1, last or #bytes do
        s1 = (s1 + bytes[i]) % 255
        s2 = (s2 + s1) % 255
    end
    return s1, s2
end

-- Bytes to squares (section 3): `bits` a square, most significant first, the last filled with 0.
-- The first `n` bytes go into `out`, a table the caller keeps; the count of squares is returned.
local function squaresInto(out, bytes, n, bits)
    local count, acc, have = 0, 0, 0
    local whole = 0
    if bits == 6 then
        -- three bytes are four squares of 6 bits: the same squares as the loop below gives,
        -- without its powers (#175). What is left over, one or two bytes, goes through the loop.
        whole = n - n % 3
        for i = 1, whole, 3 do
            local a, b, c = bytes[i], bytes[i + 1], bytes[i + 2]
            local bLow, cLow = b % 16, c % 64
            out[count + 1] = (a - a % 4) / 4
            out[count + 2] = a % 4 * 16 + (b - bLow) / 16
            out[count + 3] = bLow * 4 + (c - cLow) / 64
            out[count + 4] = cLow
            count = count + 4
        end
    end
    for i = whole + 1, n do
        acc, have = acc * 256 + bytes[i], have + 8
        while have >= bits do
            local unit = 2 ^ (have - bits)
            local s = floor(acc / unit)
            count = count + 1
            out[count] = s
            acc, have = acc - s * unit, have - bits
        end
    end
    if have > 0 then
        count = count + 1
        out[count] = acc * 2 ^ (bits - have)
    end
    return count
end

local function squaresOf(bytes, bits)
    local out = {}
    squaresInto(out, bytes, #bytes, bits)
    return out
end

----------------------------------------------------------------------
-- JSON for the objects (section 6): the keys in the order given, nothing else.
----------------------------------------------------------------------
local function jsonString(s)
    s = tostring(s):gsub('[%c"\\]', function(c)
        if c == '"' then return '\\"' end
        if c == "\\" then return "\\\\" end
        if c == "\n" then return "\\n" end
        return ("\\u%04x"):format(c:byte())
    end)
    return '"' .. s .. '"'
end

local function jsonNumber(n)
    return ("%d"):format(floor(n))
end

----------------------------------------------------------------------
-- State kept between frames
----------------------------------------------------------------------
local db                                  -- HelloLinkDB
local session, seq, depth = 0, 0, 4
local loadedAt, lookIndex, looking = nil, 1, true
local lootOpen = false
local auctionOpen = false                 -- the auction house frame (32768, HelloLink 0.21.0.1)
local loot = { counter = 0, item = 0, quantity = 0 }
local uiError = { error = 0, counter = 0 }

local function clock()
    return _G.GetTime()
end

----------------------------------------------------------------------
-- The fast state (section 5)
----------------------------------------------------------------------
local hashedName, hashOfName   -- the last name and its hash: a target keeps its name (#175)
local function nameHash(name)
    if name ~= hashedName then
        local s1, s2 = 0, 0
        for i = 1, #name do
            s1 = (s1 + name:byte(i)) % 255
            s2 = (s2 + s1) % 255
        end
        hashedName, hashOfName = name, s1 * 256 + s2
    end
    return hashOfName
end

-- The cast group, and whether the player casts or channels. The second value is nil when
-- the client does not say (then the state group is unknown too).
local castValues, castGroup = {}, {}   -- kept between reads (#175)
local function castNow()
    local ok, c = readInto(castValues, "UnitCastingInfo", "player")
    if not ok then return nil, nil end
    local spell = c[9]
    if c[1] == nil then
        ok, c = readInto(castValues, "UnitChannelInfo", "player")
        if not ok then return nil, nil end
        if c[1] == nil then return nil, false end
        spell = c[8]
    end
    if not num(spell) or not num(c[5]) then return nil, true end
    local tenths = ceil((c[5] / 1000 - clock()) * 10)
    castGroup.spell, castGroup.tenths = spell, tenths > 254 and 255 or max(0, tenths)
    return castGroup, true
end

local CLASSIFICATION = { normal = 0, trivial = 0, minus = 0, elite = 32, rareelite = 48, worldboss = 32, rare = 16 }

-- Adds `bit` to the sum when `path(...)` is true. Returns the sum, or nil when the client's
-- answer cannot be used: one unreadable flag makes the whole group unknown.
local function flag(sum, bit, path, ...)
    if sum == nil then return nil end
    local ok, v = read(path, ...)
    if not ok then return nil end
    return sum + (v and bit or 0)
end

-- A flag whose function a client may not have: a missing function counts as false (#101).
local function flagIfAny(sum, bit, path, ...)
    if type(lookup(path)) ~= "function" then return sum end
    return flag(sum, bit, path, ...)
end

-- A unit's threat on the target as a whole per cent, 0 when the unit is not on the target's
-- list (the client then returns nothing), nil when the client's answer cannot be used.
local threatValues = {}
local function threatOf(who)
    local ok, t = readInto(threatValues, "UnitDetailedThreatSituation", who, "target")
    if not ok then return nil end
    if t.n == 0 or t[3] == nil then return 0 end
    return num(t[3]) and min(100, floor(t[3] + 0.5)) or nil
end

-- A group is in the state only when every one of its fields was read: a missing function, a
-- failed call or a secret value leaves the group unknown, never a zero that looks known.
-- The state and its groups are kept between reads and written afresh by each (#175): the frame
-- is packed from them at once, and nothing else holds them.
local fastState = {}
-- #401 (docs/specs/401.md, section 3): what object 24's `range` takes of the frame loop, all of one
-- frame: the last frame that went up (a frame too large for the row is not drawn and is not it). Its
-- seq, its fast block's clock and when it went up on the client's GetTime (nothing before the first), and its position (map, x, y; nothing while
-- it is unknown). The build comes after it, so it is the build's nearest past frame.
ns.Strip2.lastFrame = function()
    local S2 = ns.Strip2
    return S2.drawnSeq, S2.drawnClock, S2.drawnAt
end
ns.Strip2.lastPosition = function()
    local S2 = ns.Strip2
    return S2.drawnMap, S2.drawnX, S2.drawnY
end
-- the frame that went up now: its seq, clock and position (its fast block's sample)
ns.Strip2.noteDrawn = function()
    local p, c, S2 = fastState.position, fastState.clock, ns.Strip2
    S2.drawnSeq, S2.drawnClock, S2.drawnAt = seq, c and c.clock, S2.frameNow   -- the update's monotonic clock
    S2.castFramed()   -- a frame up: HelloCast's hold counts from one with byte 3 at 0 (#685, B3)
    if p then S2.drawnMap, S2.drawnX, S2.drawnY = p.map, p.x, p.y else S2.drawnMap, S2.drawnX, S2.drawnY = nil, nil, nil end
end
-- Keyboard focus gains (section 6 of format 3, HelloLink 0.23.1.4), for an app reader: each update of the game, a
-- box that gains the keyboard (none before, one now) counts one, mod 256, so a box opened and closed between two strip
-- frames is still seen. An update the client cannot answer (missing, failing, secret) after a known one counts one
-- too: a box may have opened then. So does a span the addon did not watch: the strip turned on again, or more than
-- FOCUS_GAP s with no update (the strip hidden with the interface, a long hitch). Each counts once, at the first update
-- after it, whose read is the new baseline. `focusNow` is the last update's answer (true, false, or nil when not
-- known); the frame's focus section is built from it, so box and gains come from one read.
local FOCUS_GAP = 0.5
local focusNow, focusAt, focusGap, focusGains = nil, nil, false, 0
local function focusTick(at)
    local ok, box = read("GetCurrentKeyBoardFocus")
    local now
    if ok then now = box ~= nil end
    if focusGap or (focusAt and at - focusAt > FOCUS_GAP)
        or (now == true and focusNow ~= true) or (now == nil and focusNow ~= nil) then
        focusGains = (focusGains + 1) % 256
    end
    focusGap, focusAt, focusNow = false, at, now
end

local G = { clock = {}, health = {}, power = {}, level = {}, state = {}, target = {}, threat = {}, pet = {},
    position = {}, purse = {}, hand = {} }
local xyValues, enchantValues = {}, {}
-- The client's soft interact target (section 8 of format 3, HelloLink 0.23.1.6): UnitGUID("softinteract") as
-- { kind, entry }. Kind 0 none, 1 GameObject, 2 Creature, 3 Pet, 4 Vehicle, 5 Player, 255 another kind; entry the GUID's
-- sixth field (Kind-0-server-instance-zone-ENTRY-spawn) for kinds 1 to 4, at most 3 bytes, else 0. nil (not known) when
-- the call is missing, fails or is secret, or a kind 1 to 4 GUID has no entry. Parsed only when the GUID changes.
-- Its `nameHash` (HelloLink 0.23.1.7), for a game object only: UnitName("softinteract")'s hash, as the target's
-- (nameHash), 0 for no name, nil (no soft name section) when that call is missing, fails, is secret or gives no string.
-- A game object's entry differs from the data's object id, one for each mailbox (live, 7 Dec 2026); a creature's is its
-- NPC id, so other kinds send no name and their frames stay as long as before.
-- In ns.Strip2, not a local: the main chunk is at Lua's 200 locals.
do
    local SOFT_KINDS = { GameObject = 1, Creature = 2, Pet = 3, Vehicle = 4, Player = 5 }
    local SOFT_NONE = { kind = 0, entry = 0 }
    local softGuid, softLast
    function ns.Strip2.softNow()
        local ok, g = read("UnitGUID", "softinteract")
        if not ok then return nil end
        if g == nil then return SOFT_NONE end
        if type(g) ~= "string" then return nil end
        if g ~= softGuid then
            local kind = SOFT_KINDS[g:match("^(%a+)%-") or ""] or 255
            local entry = 0
            if kind <= 4 then entry = tonumber(g:match("^%a+%-[^%-]*%-[^%-]*%-[^%-]*%-[^%-]*%-(%d+)%-")) end
            softGuid, softLast = g, entry and { kind = kind, entry = math.min(entry, 16777215) } or nil
        end
        if softLast and softLast.kind == 1 then   -- a game object only: its entry is not the data's id (7 Dec 2026)
            local nameOk, name = read("UnitName", "softinteract")
            softLast.nameHash = nameOk and (name == nil and 0 or type(name) == "string" and nameHash(name)) or nil
        end
        return softLast
    end
end
-- The speed, pitch and breath sections (sections 10, 11 and 12 of format 3, HelloLink 0.23.1.9), for a walk that swims,
-- rides or dives. Each nil (its section left out, not known) when its call is missing, fails or is secret; the speed is
-- secret in combat (the probe, plan/05). `speed`: GetUnitSpeed("player")'s current speed, yards a second, in hundredths.
-- `pitch`: GetUnitPitch("player") as a 65536th of a turn, modulo 65536, as the facing. `breath`: the BREATH mirror
-- timer, its left (GetMirrorTimerProgress) and max in tenths of a second, rounded up, and flags: draining 1 (a scale
-- under 0), paused 2; all zeros when the client lists no BREATH timer (not under water). In ns.Strip2: Lua's 200 locals.
do
    local TURN = 65536 / (2 * math.pi)
    local BREATH_NONE = { left = 0, max = 0, flags = 0 }
    local breath, timer = {}, {}
    local function breathNow()
        for i = 1, 3 do   -- the client's three mirror timers (MIRRORTIMER_NUMTIMERS)
            if not readInto(timer, "GetMirrorTimerInfo", i) then return nil end
            if timer[1] == "BREATH" then
                local ok, left = read("GetMirrorTimerProgress", "BREATH")
                local full, scale, paused = timer[3], num(timer[4]), timer[5]
                -- paused as the client gives it, a number or a boolean; anything else: not known, never "running"
                local ptype = type(paused)
                if not (ok and finite(left) and finite(full) and scale and (ptype == "number" or ptype == "boolean")) then
                    return nil
                end
                breath.left, breath.max = ceil(left / 100), ceil(full / 100)
                breath.flags = (scale < 0 and 1 or 0) + ((paused == true or (ptype == "number" and paused ~= 0)) and 2 or 0)
                return breath
            end
        end
        return BREATH_NONE
    end
    function ns.Strip2.motionNow(state)
        local ok, v = read("GetUnitSpeed", "player")
        state.speed = ok and finite(v) and floor(max(0, v) * 100 + 0.5) or nil
        ok, v = read("GetUnitPitch", "player")
        state.pitch = ok and finite(v) and floor(v * TURN + 0.5) % 65536 or nil
        state.breath = breathNow()
    end
end
-- The party section (section 13 of format 3, HelloLink 0.23.1.10; docs/specs/685.md, part A), for a program that heals
-- a party it follows. Each frame: the units there (bit 0 the player, bits 1 to 4 party1 to party4), and for each its
-- flags and known bits: a flags bit counts only when its known bit is 1, set when the client answered this frame (a
-- boolean, or for aggro a plain number 0 to 3); missing, failing or secret leaves both bits 0. The player's range bits
-- are never known. Heal range is C_Spell.IsSpellInRange(2050) alone: UnitInRange answers another question. The magic
-- and disease bits and the auras byte come from the kept aura scan, whole or not known. Follow comes from the GUID kept
-- at AUTOFOLLOW_BEGIN, roster counts GROUP_ROSTER_UPDATE, keys is HelloCast's binding generation. The section is left
-- out (not known) when a party slot's presence cannot be read. Kept tables only: no table a frame (#175).
-- In ns.Strip2: Lua's 200 locals.
do
    local S2 = ns.Strip2
    local UNITS = { "player", "party1", "party2", "party3", "party4" }
    local SLOT = { player = 1, party1 = 2, party2 = 3, party3 = 4, party4 = 5 }
    local BIT = { 1, 2, 4, 8, 16 }
    -- the auras byte (spec 685, A2): each rank 1 spell id and the bit its name sets when found on the unit
    local AURA_IDS = { 1243, 21562, 14752, 27681, 976, 27683, 588, 6788, 139 }
    local AURA_BITS = { 1, 1, 2, 2, 4, 4, 8, 16, 32 }
    local FILTERS = { "HELPFUL", "HARMFUL" }
    local party = { follow = 255, roster = 0, keys = 0, units = 1, flags = {}, known = {}, auras = {} }
    -- the kept aura scan of each slot: whole (true) or dropped (false), its magic and disease answers and auras byte
    local scanned, magic, disease, aurasOf = {}, {}, {}, {}
    local names, hit = {}, {}
    -- follow: the GUID kept at AUTOFOLLOW_BEGIN, or nil; `followOff` after AUTOFOLLOW_END. At load neither: 255
    local followGuid, followOff = nil, false

    local function secret(v)
        local f = _G.issecretvalue
        return type(f) == "function" and f(v) and true or false
    end
    -- true or false when the client answered with a boolean; nil when not known (missing, failing, secret, other)
    local function yes(path, ...)
        local ok, v = read(path, ...)
        if ok and type(v) == "boolean" then return v end
        return nil
    end
    local function drop()
        for i = 1, 5 do scanned[i] = false end
    end
    drop()

    -- A whole aura scan of the unit at `slot`, or false: every aura of both filters read, each with a readable name and
    -- dispel type (none is no type); any failed, secret or missing read makes it not known. Run under pcall.
    local function scan(slot, unit)
        local auraAt = lookup("C_UnitAuras.GetAuraDataByIndex")
        if type(auraAt) ~= "function" then return false end
        for k = 1, #AURA_IDS do   -- the client's names of the rank 1 spells: any rank and the group version match
            local ok, name = read("C_Spell.GetSpellName", AURA_IDS[k])
            if not (ok and type(name) == "string") then return false end
            names[k] = name
        end
        for k = 1, 32 do hit[k] = nil end
        local m, d = false, false
        for f = 1, 2 do
            local filter, whole = FILTERS[f], false
            for i = 1, 255 do
                local ok, a = pcall(auraAt, unit, i, filter)
                if not ok or secret(a) then return false end
                if a == nil then whole = true break end
                if type(a) ~= "table" then return false end
                local name, kind = a.name, a.dispelName
                if secret(name) or secret(kind) or type(name) ~= "string" or (kind ~= nil and type(kind) ~= "string") then
                    return false
                end
                if f == 2 then
                    if kind == "Magic" then m = true elseif kind == "Disease" then d = true end
                end
                for k = 1, #names do
                    if names[k] == name then hit[AURA_BITS[k]] = true end
                end
            end
            if not whole then return false end
        end
        magic[slot], disease[slot] = m, d
        -- missing: Fortitude 1, Divine Spirit 2, Shadow Protection 4, Inner Fire 8 (the player only); on: Weakened
        -- Soul 16, Renew 32; 128: known
        aurasOf[slot] = 128 + (hit[1] and 0 or 1) + (hit[2] and 0 or 2) + (hit[4] and 0 or 4)
            + ((slot == 1 and not hit[8]) and 8 or 0) + (hit[16] and 16 or 0) + (hit[32] and 32 or 0)
        return true
    end

    local function record(slot, unit, combat)
        local f, k = 0, 0
        local v = yes("UnitIsDeadOrGhost", unit)
        if v ~= nil then f, k = f + (v and 1 or 0), k + 1 end
        v = yes("UnitIsConnected", unit)
        if v ~= nil then f, k = f + (v and 0 or 2), k + 2 end
        local ok, t = read("UnitThreatSituation", unit)
        if ok and (t == 0 or t == 1 or t == 2 or t == 3) then f, k = f + (t >= 2 and 4 or 0), k + 4 end
        if slot > 1 then   -- the range bits do not apply to the player
            v = yes("C_Spell.IsSpellInRange", 2050, unit)   -- Lesser Heal, 40 yards; no fall-back
            if v ~= nil then f, k = f + (v and 8 or 0), k + 8 end
            v = yes("CheckInteractDistance", unit, 4)       -- 28 yards
            if v ~= nil then f, k = f + (v and 16 or 0), k + 16 end
            v = yes("CheckInteractDistance", unit, 3)       -- 10 yards
            if v ~= nil then f, k = f + (v and 32 or 0), k + 32 end
        end
        -- out of combat, a dropped scan is made again now; in combat none is made (the client refuses it)
        if not combat and not scanned[slot] then
            local okScan, whole = pcall(scan, slot, unit)
            scanned[slot] = okScan and whole == true
        end
        if scanned[slot] then
            f, k = f + (magic[slot] and 64 or 0) + (disease[slot] and 128 or 0), k + 192
            party.auras[slot] = aurasOf[slot]
        else
            party.auras[slot] = 0
        end
        party.flags[slot], party.known[slot] = f, k
    end

    -- 1 to 4 for the present party slot whose GUID is the kept one, 5 when none; 255 when none is kept or a present
    -- member's GUID cannot be read (a failure, a secret, nil or not a string): it might be the one followed
    local function followNow(units)
        if followOff then return 0 end
        if not followGuid then return 255 end
        local slot = 5
        for i = 2, 5 do
            if units % (2 * BIT[i]) >= BIT[i] then
                local ok, g = read("UnitGUID", UNITS[i])
                if not ok or type(g) ~= "string" or g == "" then return 255 end
                if g == followGuid and slot == 5 then slot = i - 1 end
            end
        end
        return slot
    end

    -- The threat section (section 14 of format 3, HelloLink 0.23.1.13; docs/specs/685.md, A6), built with the party
    -- section: `mob`, which unit the target's target is (0 none, 1 to 10 MOB_UNITS, 11 another unit, 255 not known),
    -- and for each of THREAT_UNITS its threat state and its per cent on the target (254 nil, 255 not known). The paint
    -- probe read these plain in combat for the player and the pet (plan/01 section 28). A kept table.
    local MOB_UNITS = { "player", "pet", "party1", "party2", "party3", "party4", "partypet1", "partypet2", "partypet3",
        "partypet4" }
    local THREAT_UNITS = { "player", "pet", "party1", "party2", "party3", "party4" }
    local threat = { mob = 255, units = {} }
    local function third(ok, _, _, v) return ok, v end   -- the third value of a pcall's results, no table made

    local function mobNow()
        local here = yes("UnitExists", "target")
        if here == nil then return 255 end
        if not here then return 0 end
        here = yes("UnitExists", "targettarget")
        if here == nil then return 255 end
        if not here then return 0 end
        local unknown = false
        for i = 1, #MOB_UNITS do
            local v = yes("UnitIsUnit", "targettarget", MOB_UNITS[i])
            if v == true then return i end   -- a unit is one unit: a true settles it
            if v == nil then unknown = true end
        end
        return unknown and 255 or 11
    end

    local function threatNow()
        threat.mob = mobNow()
        local u, fn, detail = threat.units, lookup("UnitThreatSituation"), lookup("UnitDetailedThreatSituation")
        for i = 1, #THREAT_UNITS do
            local unit = THREAT_UNITS[i]
            local ok, s = false, nil
            if type(fn) == "function" then ok, s = pcall(fn, unit) end
            if not ok or secret(s) then
                u[2 * i - 1] = 255
            elseif s == nil then
                u[2 * i - 1] = 254
            else
                u[2 * i - 1] = (s == 0 or s == 1 or s == 2 or s == 3) and s or 255
            end
            local okP, p = false, nil
            if type(detail) == "function" then okP, p = third(pcall(detail, unit, "target")) end
            if not okP or secret(p) then
                u[2 * i] = 255
            elseif p == nil then
                u[2 * i] = 254
            else
                u[2 * i] = (type(p) == "number" and p >= 0 and p <= 100) and floor(p) or 255
            end
        end
        return threat
    end

    -- The fight section (section 15 of format 3, HelloLink 0.23.1.17; RA2, docs/SECRETS.md section 3), built with the
    -- threat section: flags and known (1 the pet dead, 2 the target in the client's interact distance 4; a bit is known
    -- only for a plain boolean), then for each of FIGHT_UNITS its threat state against the target (254 nil, 255 not
    -- known: secret, failed or another value). The paint probe read these plain in combat for the player and the pet
    -- (plan/01 section 28); party units are not measured. 4 bytes: with its id and length a whole number of squares at
    -- 6 bits, so the bytes after it keep their squares (rule 4 of docs/specs/232.md). A kept table.
    local FIGHT_UNITS = { "player", "pet" }
    local fight = { flags = 0, known = 0, units = {} }
    local function fightNow()
        local f, k = 0, 0
        local v = yes("UnitIsDeadOrGhost", "pet")
        if v ~= nil then f, k = f + (v and 1 or 0), k + 1 end
        v = yes("CheckInteractDistance", "target", 4)
        if v ~= nil then f, k = f + (v and 2 or 0), k + 2 end
        fight.flags, fight.known = f, k
        for i = 1, #FIGHT_UNITS do
            local ok, s = read("UnitThreatSituation", FIGHT_UNITS[i], "target")
            if not ok then
                fight.units[i] = 255
            elseif s == nil then
                fight.units[i] = 254
            else
                fight.units[i] = (s == 0 or s == 1 or s == 2 or s == 3) and s or 255
            end
        end
        return fight
    end

    function S2.partyNow(state)
        state.threatSection, state.fightSection = nil, nil   -- only with the party section (A6), and with each other
        -- combat first: only a plain false allows a scan; nil, a secret or a failure counts as in combat, and every
        -- frame in combat drops the scans (a known "no" never outlives its conditions), also a frame with no section
        local okCombat, inCombat = read("UnitAffectingCombat", "player")
        local combat = not (okCombat and inCombat == false)
        if combat then drop() end
        -- each slot's presence a plain boolean, or the frame has no party section (not known)
        local units = 1
        for i = 2, 5 do
            local ok, here = read("UnitExists", UNITS[i])
            if not ok or type(here) ~= "boolean" then state.party = nil return end
            if here then units = units + BIT[i] end
        end
        for i = 1, 5 do
            if units % (2 * BIT[i]) >= BIT[i] then record(i, UNITS[i], combat) else scanned[i] = false end
        end
        party.units, party.follow = units, followNow(units)
        local cast = rawget(_G, "HelloCast")
        local g = type(cast) == "table" and rawget(cast, "generation")
        party.keys = type(g) == "number" and g >= 1 and g <= 255 and g == floor(g) and g or 0
        state.party = party
        state.threatSection = threatNow()
        state.fightSection = fightNow()
    end
    -- The client's events (the EVENTS table below)
    function S2.partyRoster()   -- GROUP_ROSTER_UPDATE: the party's level triples are held black (S2.partyHold)
        party.roster = (party.roster + 1) % 256
        drop()
        S2.partyHold = 1
    end
    function S2.partyAura(unit)   -- UNIT_AURA: that unit's scan only
        local slot = SLOT[plain(unit)]
        if slot then scanned[slot] = false end
    end
    S2.partyCombat = drop   -- PLAYER_REGEN_DISABLED: aura reads may fail from now
    -- AUTOFOLLOW_BEGIN: a follow begun on the target (`/follow` with a target), kept by its GUID only when the target's
    -- name is the event's; a name alone cannot name a unit
    function S2.followBegin(name)
        name = plain(name)
        local okTarget, here = read("UnitExists", "target")
        local okName, targetName = read("UnitName", "target")
        local okGuid, guid = read("UnitGUID", "target")
        local same = okTarget and here and type(name) == "string" and okName and targetName == name
        followGuid, followOff = same and okGuid and type(guid) == "string" and guid or nil, false
    end
    function S2.followEnd() followGuid, followOff = nil, true end
    -- 1: from GROUP_ROSTER_UPDATE until a frame with the new roster byte is built; 2: until the next party level turn
    S2.partyHold = nil
    function S2.partyFramed()
        if S2.partyHold == 1 and S2.partyIn then S2.partyHold = 2 end
    end
end

local function sample()
    local state = fastState
    local g = G.clock
    g.clock = _G.time() % 65536
    state.clock = g
    local healthMax = num(get("UnitHealthMax", "player"))
    g = G.health
    g.healthMax = healthMax
    state.health = healthMax and g
    local powerMax, powerType = num(get("UnitPowerMax", "player")), num(get("UnitPowerType", "player"))
    g = G.power
    g.powerMax, g.powerType = powerMax, powerType
    state.power = powerMax and powerType and g
    local level, xp, xpMax = num(get("UnitLevel", "player")), num(get("UnitXP", "player")), num(get("UnitXPMax", "player"))
    g = G.level
    g.level, g.xp, g.xpMax = level, xp, xpMax
    state.level = level and xp and xpMax and g
    state.target, state.threat, state.position, state.hand = nil, nil, nil, nil

    local okTarget, hasTarget = read("UnitExists", "target")
    local okPet, hasPet = read("UnitExists", "pet")
    local cast, casting = castNow()
    state.cast = cast
    local flags = okTarget and okPet and casting ~= nil and 0 or nil
    flags = flag(flags, 128, "UnitAffectingCombat", "player")
    flags = flag(flags, 64, "UnitIsDeadOrGhost", "player")
    flags = flag(flags, 32, "IsMounted")
    flags = flag(flags, 16, "IsResting")
    flags = flag(flags, 8, "UnitIsAFK", "player")
    -- Seen 15 Nov 2026: all three false outdoors on the ground, indoors true in a building, flying
    -- false on a flight path; none secret. The client gives no height (UnitPosition's z was 0):
    -- these are hints about where the player is, not a level.
    flags = flagIfAny(flags, 512, "IsIndoors")
    flags = flagIfAny(flags, 1024, "IsSwimming")
    flags = flagIfAny(flags, 2048, "IsFlying")
    -- on a flight path (4096, HelloLink 2.1.0): IsFlying is false there; a reader holds its planner
    -- for the whole ride by it
    flags = flagIfAny(flags, 4096, "UnitOnTaxi", "player")
    -- falling (16384, HelloLink 2.8.0): a jump, a fall, a knockback. Only a readable true sets it:
    -- missing, failing or secret, the bit is 0 and the group stays known (#372)
    local okFall, falling = read("IsFalling")
    if flags and okFall and falling then flags = flags + 16384 end
    -- A chat input is open (8192): the client's active chat edit box, or nil. Seen 15 Nov 2026:
    -- the box's IsShown and IsVisible stay true when it is closed; only the active window tells.
    -- Missing or failing, the whole group is unknown, not false: a program that types into the
    -- game refuses on an unknown (agreed with the local program, 15 Nov 2026).
    local okChat, chatBox = read("ChatEdit_GetActiveWindow")
    if not okChat then flags = nil end
    g = G.state
    g.flags = flags and flags + (casting and 4 or 0) + (hasTarget and 2 or 0) + (hasPet and 1 or 0)
        + (lootOpen and 256 or 0) + (chatBox ~= nil and 8192 or 0) + (auctionOpen and 32768 or 0)
    state.state = flags and g
    -- keyboard focus (section 5 of format 3, HelloLink 0.23.1.3), for an app reader: any edit box that has
    -- the keyboard (chat, the auction search, mail, a macro), not only the chat's. 1 or 0; missing, failing
    -- or secret: nil, so the frame has no focus section (not known), and the state group is not touched.
    -- The last update's read (focusTick), not a second one: box and gains agree (0.23.1.4).
    if focusNow == nil then state.focus = nil else state.focus = focusNow and 1 or 0 end
    state.gains = focusGains
    -- the game's frame rate (section 7 of format 3, HelloLink 0.23.1.5): the back-off's last read, at most 1 s old;
    -- nil before the first read or when the call is missing, fails or is secret, so the frame has no rate section
    state.rate = ns.Strip2.fps
    -- the soft interact target (section 8 of format 3, HelloLink 0.23.1.6), for a walk that ends facing an object:
    -- nil when not known, so the frame has no soft section
    state.soft = ns.Strip2.softNow()
    -- speed, pitch and breath (sections 10, 11 and 12 of format 3, HelloLink 0.23.1.9), for a walk that swims or dives:
    -- each nil when not known, so the frame has no such section
    ns.Strip2.motionNow(state)
    -- the party (section 13 of format 3, HelloLink 0.23.1.10), for a program that heals a party it follows: nil when a
    -- party slot's presence cannot be read, so the frame has no party section
    ns.Strip2.partyNow(state)

    if okTarget and hasTarget then
        local tl, name, class = num(get("UnitLevel", "target")), get("UnitName", "target"), get("UnitClassification", "target")
        local tf = type(class) == "string" and CLASSIFICATION[class] or nil
        tf = flag(tf, 128, "UnitCanAttack", "player", "target")
        tf = flag(tf, 64, "UnitIsDead", "target")
        tf = flag(tf, 8, "UnitIsTapDenied", "target")
        tf = flag(tf, 4, "UnitIsPlayer", "target")
        tf = flag(tf, 2, "UnitIsUnit", "targettarget", "player")
        if okPet and hasPet then tf = flag(tf, 1, "UnitIsUnit", "targettarget", "pet") elseif not okPet then tf = nil end
        if tl and tf and type(name) == "string" then
            g = G.target
            g.level, g.flags, g.nameHash = tl < 0 and 255 or tl, tf, nameHash(name)
            state.target = g
        end
        local mine, pets = threatOf("player"), nil
        if okPet then
            if hasPet then pets = threatOf("pet") else pets = 0 end   -- no pet: 0; a pet whose threat cannot be read: unknown
        end
        g = G.threat
        g.player, g.pet = mine, pets
        state.threat = mine and pets and g
    end
    local petMax = okPet and hasPet and num(get("UnitHealthMax", "pet"))
    g = G.pet
    g.healthMax = petMax
    state.pet = petMax and g

    local map = num(get("C_Map.GetBestMapForUnit", "player"))
    local pos = map and get("C_Map.GetPlayerMapPosition", map, "player")
    local facing = num(get("GetPlayerFacing"))
    if type(pos) == "table" and type(pos.GetXY) == "function" and facing then
        local ok, xy = fill(xyValues, pcall(pos.GetXY, pos))
        if ok and num(xy[1]) and num(xy[2]) then
            g = G.position
            g.map, g.x, g.y = map, floor(xy[1] * 65535 + 0.5), floor(xy[2] * 65535 + 0.5)
            g.facing = floor(facing / (2 * math.pi) * 256 + 0.5) % 256
            state.position = g
        end
    end

    local money, free = num(get("GetMoney")), 0
    for bag = 0, 4 do
        local slots = num(get("C_Container.GetContainerNumFreeSlots", bag))
        free = free and slots and free + slots
    end
    g = G.purse
    g.money, g.bagFree = money, free
    state.purse = money and free and g

    -- the main hand: an empty slot is item 0; no enchant is 0 seconds
    local okItem, item = read("GetInventoryItemID", "player", 16)
    local okEnchant, enchant = readInto(enchantValues, "GetWeaponEnchantInfo")
    if okItem and (item == nil or num(item)) and okEnchant and (not enchant[1] or num(enchant[2])) then
        g = G.hand
        g.item, g.enchant = item or 0, enchant[1] and max(1, ceil(enchant[2] / 1000)) or 0
        state.hand = g
    end
    state.loot = loot
    state.uiError = uiError.error and uiError   -- unknown while the last error's number could not be read
    ns.Strip2.unitGroups(state, ns.Strip2.reads)   -- groups 15 and 16
    return state
end

----------------------------------------------------------------------
-- Objects and the carousel (section 6)
----------------------------------------------------------------------
-- id -> { text = fn or bin = fn (binary), every = seconds between versions, dirty,
--         obj = the newest version's bytes, version, changedAt }; the question (1) also has value,
--         want and rounds
local objects = {}
local sending        -- { id, version, chunks, index, till = when the chunk may change } or nil
local chunkLen = 0

-- The client's compressor and its method now, or nil when the client has none.
local function compressor()
    local EU = _G.C_EncodingUtil
    if type(EU) ~= "table" or type(EU.CompressString) ~= "function" then return nil end
    return EU.CompressString, lookup("Enum.CompressionMethod.Deflate") or 0
end

-- The compressed text with the compressor and the method that made it, or nil when it is not
-- shorter or could not be made (the call failed; the answer was secret, no string, or empty).
-- After a nil the same text is tried again at the next refresh, as before #175: only a
-- compressed text that was used counts as this compressor's answer for the text.
local function deflate(text)
    local fn, method = compressor()
    if not fn then return nil end
    local ok, z = pcall(fn, text, method)
    z = ok and plain(z)
    if type(z) == "string" and #z > 0 and #z < #text then return z, fn, method end
    return nil
end

-- The object bytes for a text (nil: the addon cannot read the object now).
local function objectBytes(text)
    local bytes, fn, method
    if text == nil then
        bytes = { 255 }
    elseif text == ns.Strip2.SECRET then
        bytes = { 253 }   -- format 2: secret now, keep the last copy (docs/specs/213.md, section 7)
    else
        local z
        z, fn, method = deflate(text)
        local from = z or text
        bytes = { z and 1 or 0 }
        for i = 1, #from do bytes[i + 1] = from:byte(i) end
    end
    local s1, s2 = check(bytes)
    bytes[#bytes + 1], bytes[#bytes + 2] = s1, s2
    return bytes, fn, method
end

-- Whether the object's newest version was made from this text in a way that gives the same
-- bytes again (#175): no text at all, or a text that went compressed by the compressor that is
-- there now. A text that went as it is (the compressor failed, or gave nothing shorter) is
-- tried again, as before.
local function madeFrom(o, text)
    if not o.obj or o.from ~= (text or false) then return false end
    if text == nil then return true end
    local fn, method = compressor()
    return fn ~= nil and o.packer == fn and o.method == method
end

local function chunksOf(bytes)
    if chunkLen < 3 then return nil end -- not even the three bytes of format 254 fit one chunk
    if #bytes > MAX_CHUNKS * chunkLen then
        local s1, s2 = check({ 254 })
        bytes = { 254, s1, s2 }
    end
    local out = {}
    for i = 1, #bytes, chunkLen do
        local part = {}
        for j = i, min(i + chunkLen - 1, #bytes) do part[#part + 1] = bytes[j] end
        out[#out + 1] = part
    end
    return out
end

local function sameBytes(a, b)
    if not a or not b or #a ~= #b then return false end
    for i = 1, #a do
        if a[i] ~= b[i] then return false end
    end
    return true
end

-- Builds the object's newest version when it is marked changed, at most once every
-- `o.every` seconds (a version number then cannot come round while a reader holds a piece).
local function refresh(id, now)
    local o = objects[id]
    if not o then return nil end
    -- `gap`, when an object has one, is the least time between two reads, whether or not the
    -- read changed anything (objects 21 and 22: their reads are not cheap). `waitSent` (34, the sheet): not built again
    -- while its newest version has not gone whole once, so that no version is replaced before it is sent; the mark
    -- stays (docs/specs/489.md section 4).
    if o.dirty and not (o.waitSent and o.obj and o.sent ~= o.version)
        and (not o.changedAt or now - o.changedAt >= o.every) and (not o.gap or not o.readAt or now - o.readAt >= o.gap) then
        o.dirty, o.readAt = false, now
        -- format 3: an object with a binary form is built in it (object format 2, #232); when its
        -- bytes pass what one version may send, they go deflated (object format 3, #251)
        if o.bin then
            ns.Strip2.refreshBin(o, now, check, MAX_CHUNKS * chunkLen, deflate)
            return o.obj and o
        end
        -- `key`, when the text function gives one, is what counts as a change in place of
        -- the bytes: the text without what moves too often to send for (the bags' ammunition).
        local ok, text, key = pcall(o.text, o)
        if not ok then text, key = nil, nil end
        -- The bytes are made only when they can be needed (#175): not when the key says
        -- nothing changed, and not when the newest version was made from this very text
        -- (`madeFrom`). `from` is that text, false for no text; `packer` and `method` the
        -- compressor that answered for it.
        local same, bytes, fn, method
        if key ~= nil then
            same = key == o.key
        elseif madeFrom(o, text) then
            same = true
        end
        if not same then
            bytes, fn, method = objectBytes(text)
            -- an object with a lighter form (11: the steps without their lines, 2.3.0) takes it when the
            -- full one would not fit its chunks: format 254 would lose the whole object (review of #325); `lites`
            -- (default 1): how many lighter forms it has, each asked for by its number until one fits (#768)
            local cut = 0
            while o.lite and cut < (o.lites or 1) and chunkLen > 0 and #bytes > MAX_CHUNKS * chunkLen do
                cut = cut + 1
                local okLite, lite = pcall(o.lite, o, cut)
                text, key = okLite and lite or nil, nil
                bytes, fn, method = objectBytes(text)
                same = sameBytes(bytes, o.obj)
            end
            if key == nil then same = sameBytes(bytes, o.obj) end
            if same then o.from, o.packer, o.method = text or false, fn, method end   -- the same bytes: now known to come from this text
        end
        if not same then
            o.version = ((o.version or math.random(0, 65535)) + 1) % 65536
            o.obj, o.changedAt, o.rounds = bytes, now, o.want
            o.from, o.packer, o.method, o.chunks = text or false, fn, method, nil
        end
        o.key = key
    end
    return o.obj and o
end

local IDS = 23      -- the objects the safety net marks, 2 to this (24 to 27: Strip2.marks)

-- Moves the carousel on when the chunk on the row has been up for `dwell`. Returns true when
-- the row must be drawn again. A chunk's time starts when it is drawn (drawFrame sets
-- `till`), so no chunk is passed over before it was on the row.
local function advance(now)
    if sending and (not sending.till or now < sending.till) then return false end
    -- format 3's back-off: a chunk begun while the game was slow stays its two frames (section 4 B)
    if sending and (sending.frames or 1) < (sending.need or 1) then return false end
    local was = sending
    sending = ns.Strip2.nextSend(sending, ns.Strip2.IDS, objects, refresh, ns.Strip2.chunksOf, now, db.dwell / 100,
        ns.Fights)   -- object 30's cursor (HelloLink/Outbox.lua, #449)
    return sending ~= nil or was ~= nil
end

local function mark(id)
    if objects[id] then objects[id].dirty = true end
end

-- What each object says (section 6). A function returns the text, or nil when the addon
-- cannot read the object now.
-- The creature's id is the sixth part of its GUID (seen 14 Nov 2026 on a creature out of
-- combat: "Creature-0-<server>-<instance>-<zone>-1984-<spawn>", not secret), as a string of at
-- most 9 digits; nil for a player, a pet and other things.
local function creatureId(guid)
    local kindOf, id
    if type(guid) == "string" then kindOf, id = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-([1-9]%d*)%-%x+$") end
    if kindOf ~= "Creature" and kindOf ~= "Vehicle" or (id and #id > 9) then return nil end
    return id
end

-- Ring kinds 9 to 12 (#787): what a journey view needs. 0 is not known (the reader says null). The times are the
-- last frame's (S2.frameNow), so an event costs no GetTime (rule 4).
do
    local S2 = ns.Strip2
    local ID_MAX = 16777215
    local SUMMON_FOR = 30        -- s: an accepted summons brings its loading screen in this time, or none
    local KILLER_FOR = 300       -- s: how long the record of a death is asked for
    local SAME_DEATH = 5         -- s: the record's newest damage and PLAYER_DEAD, by the computer's clock

    function S2.questDone(id) S2.happen(nil, 9, actionWhole(plain(id), ID_MAX)) end

    -- The last spell the player cast, a secret one as 0.
    function S2.casted(who, spell)
        if plain(who) ~= "player" then return end
        S2.castSpell, S2.castAt = actionWhole(plain(spell), ID_MAX), S2.frameNow
    end
    -- C_SummonInfo.ConfirmSummon is what the client's own dialog calls. No hook: 255, not known.
    local summon = _G.C_SummonInfo
    if type(_G.hooksecurefunc) == "function" and type(summon) == "table" and type(summon.ConfirmSummon) == "function" then
        S2.summonHooked = pcall(_G.hooksecurefunc, summon, "ConfirmSummon", function() S2.summonAt = S2.frameNow end)
    end
    function S2.loading()
        local now, at, summoned = S2.frameNow, S2.castAt, S2.summonAt
        S2.summonAt = nil
        S2.happen(nil, 10, S2.castSpell or 0, now and at and math.min(math.floor(now - at), 254) or 255,
            not S2.summonHooked and 255 or now and summoned and now - summoned <= SUMMON_FOR and 1 or 0)
    end

    -- PARTY_KILL: by 1 the player, 2 the pet, 0 not known. Another's kill and a target that is no NPC are left out.
    function S2.partyKill(attacker, target)
        attacker, target = plain(attacker), plain(target)
        local by = 0
        if attacker ~= nil then
            local me, okPet, pet = ns.MyGuid(), read("UnitGUID", "pet")
            by = attacker == me and 1 or okPet and attacker == pet and 2 or 0
            -- the player's pet can be secret: then only another player is known to be another
            if by == 0 and me and (okPet or type(attacker) == "string" and attacker:find("^Player%-")) then return end
        end
        local npc = creatureId(target)
        if target ~= nil and not npc then return end
        S2.killed(actionWhole(tonumber(npc), ID_MAX), by)
    end

    -- The killer: the source of the newest damage in the client's record of the player's last death (no id: the last,
    -- as the client's own death dialog asks). It can be secret or absent until the fight ends, so it is asked for once
    -- a second. Its newest damage must be of the time of this death. A new death takes the place of one not read yet.
    function S2.playerDied() S2.died = { at = num(get("time")) } end
    function S2.readKiller(now)
        local d = S2.died
        if not d or d.next and now < d.next then return end
        d.next, d.stop = now + 1, d.stop or now + KILLER_FOR
        if not d.at or now > d.stop then S2.died = nil return end
        if get("C_DeathRecap.HasRecapEvents") ~= true then return end
        local list = get("C_DeathRecap.GetRecapEvents")
        local newest = type(list) == "table" and plain(list[1])   -- newest first: 54 of 54 saved records
        local at = type(newest) == "table" and num(plain(newest.timestamp))
        if not at or math.abs(at - d.at) > SAME_DEATH then return end
        local isSecret = _G.issecretvalue
        if type(isSecret) == "function" and isSecret(newest.sourceGUID) then return end
        S2.died = nil
        S2.happen(nil, 12, actionWhole(tonumber(creatureId(newest.sourceGUID)), ID_MAX), d.at % 65536)
    end
end

do
-- The target as read, kept in place a build (#175). `targetRead` gives true, false for no target
-- (the object is null), or nil when it cannot be read (a failed or secret read: format 255).
local T = {}
local function targetRead()
    local ok, exists = read("UnitExists", "target")
    if not ok then return nil end
    if not exists then return false end
    local name, class, level = get("UnitName", "target"), get("UnitClassification", "target"), num(get("UnitLevel", "target"))
    local okKind, kind = read("UnitCreatureType", "target")
    if type(name) ~= "string" or type(class) ~= "string" or not level or not okKind then return nil end
    -- The reaction to the player is 1 to 8 (seen: 4). `get` gives nil for a value that is
    -- secret or cannot be read.
    local guid, reaction = get("UnitGUID", "target"), get("UnitReaction", "target", "player")
    local id = creatureId(guid)
    if type(reaction) ~= "number" or reaction < 1 or reaction > 8 or reaction ~= floor(reaction) then reaction = nil end
    T.name, T.kind, T.class, T.level = name, type(kind) == "string" and kind or nil, class, floor(level)
    T.id, T.reaction = id and tonumber(id) or nil, reaction
    return true
end

-- Object 2 in binary (docs/specs/232.md, part E; the shape is reader/hellolink-format/src/objects.rs):
-- no target as one byte 0; else 1, then the record of its six fields, all present, a null as an Opt.
ns.Strip2.targetBin = function(b)
    local B = ns.Strip2.bin
    local r = targetRead()
    if r == nil then return nil end
    if not r then b[1] = 0 return 1 end
    b[1], b[2] = 1, 63
    local at = B.text(b, 2, T.name)
    at = B.optText(b, at, T.kind)
    at = B.text(b, at, T.class)
    at = B.svar(b, at, T.level)
    at = B.optInt(b, at, T.id)
    return B.optInt(b, at, T.reaction)
end
end

-- True when `s` is well-formed UTF-8: a reader refuses an object whose text is not.
local function utf8ok(s)
    local i, n = 1, #s
    while i <= n do
        local c = s:byte(i)
        local more = c < 0x80 and 0 or (c >= 0xC2 and c <= 0xDF) and 1 or (c >= 0xE0 and c <= 0xEF) and 2
            or (c >= 0xF0 and c <= 0xF4) and 3
        if not more then return false end
        for k = 1, more do
            local b = s:byte(i + k)
            if not b or b < 0x80 or b > 0xBF then return false end
        end
        local second = s:byte(i + 1)
        if (c == 0xE0 and second < 0xA0) or (c == 0xED and second > 0x9F) or (c == 0xF0 and second < 0x90)
            or (c == 0xF4 and second > 0x8F) then return false end
        i = i + more + 1
    end
    return true
end

-- The instance's facts beside the place (#91). Seen 14 Nov 2026 in a city: IsInInstance gave
-- false and "none"; GetInstanceInfo gave the continent's name, "none" and, eighth, 0, none of
-- them secret. Not seen inside an instance. A function that is missing, fails or gives a secret
-- value leaves its keys null; the place itself stays.
do
-- The place as read, kept in place a build (#175); `placeRead` says false when it cannot be read.
local P = {}
local function placeRead()
    local map = num(get("C_Map.GetBestMapForUnit", "player"))
    local zone = get("GetRealZoneText")
    local okSub, sub = read("GetSubZoneText")
    -- a map that is no whole number under 2^31 (`finite`) cannot be read, in both formats (review of #264)
    if not map or not finite(map) or type(zone) ~= "string" or not okSub
        or (sub ~= nil and type(sub) ~= "string") then return false end
    local okIn, inside = readAll("IsInInstance")
    local okInfo, info = readAll("GetInstanceInfo")
    local inIt                              -- not `okIn and inside[1]`: a failed read is no `false`
    if okIn then inIt = inside[1] end
    local kind = okInfo and info[2]
    local imap = okInfo and info[8]
    local name = okInfo and info[1]
    if type(inIt) ~= "boolean" then inIt = nil end
    if type(kind) ~= "string" or #kind > 16 or not kind:match("^%a+$") then kind = nil end
    if type(imap) ~= "number" or imap < 0 or imap > 65535 or imap ~= floor(imap) then imap = nil end
    if type(name) ~= "string" or #name > 200 or not utf8ok(name) then name = nil end
    P.map, P.zone, P.sub, P.inside, P.kind, P.imap, P.name = floor(map), zone, sub or "", inIt, kind, imap, name
    return true
end

-- Object 3 in binary (docs/specs/232.md, part E; the shape is reader/hellolink-format/src/objects.rs):
-- the record of its seven fields, all present; the instance's four as Opts.
ns.Strip2.placeBin = function(b)
    local B = ns.Strip2.bin
    if not placeRead() then return nil end
    b[1] = 127
    local at = B.svar(b, 1, P.map)
    at = B.text(b, at, P.zone)
    at = B.text(b, at, P.sub)
    if P.inside == nil then b[at + 1] = 0 at = at + 1 else b[at + 1], b[at + 2] = 1, P.inside and 1 or 0 at = at + 2 end
    at = B.optText(b, at, P.kind)
    at = B.optInt(b, at, P.imap)
    return B.optText(b, at, P.name)
end
end

-- True when `t` is a table an addon may index: not secret, and readable where the client has
-- a say in that (canaccesstable). Nothing is done with `t` before the client was asked.
local function usable(t)
    local isSecret = _G.issecretvalue
    if type(isSecret) == "function" and isSecret(t) then return false end
    if type(t) ~= "table" then return false end
    local can = _G.canaccesstable
    if type(can) == "function" then
        local ok, yes = pcall(can, t)
        if not ok or not yes then return false end
    end
    return true
end

-- A field of a table the client returned: `ok, value`. `ok` is false when the table may not
-- be indexed or the value is secret.
local function field(t, key)
    if not usable(t) then return false end
    local v = t[key]
    local isSecret = _G.issecretvalue
    if type(isSecret) == "function" and isSecret(v) then return false end
    return true, v
end

-- A key decides a change of the bags (objects 4 and 15, see refresh): the object with the
-- ammunition's count left out. Each shot takes one from that count; without the key the object
-- was sent again about every two seconds of a fight (seen 13 Nov 2026, #44). So the
-- ammunition's count in the object, and the slot a stack of it freed, are those of the last
-- other change of the bags, or in object 4 of the shot that passed 200 or 50 (bagsWrite).
-- `ok, id` of the ammunition (inventory slot 0): id nil with none. `ok` false when the client
-- cannot say: then a shot cannot be told from another change, and the object is not read (#138).
local function ammoId()
    local ok, id = read("GetInventoryItemID", "player", 0)
    if not ok or (id ~= nil and not num(id)) then return false end
    -- this client gives 0 for an empty ammunition slot (seen 22 Nov 2026): none, as nil
    if id ~= nil and num(id) == 0 then id = nil end
    return true, id
end

do
-- The bags as read, kept in place a build (#175): each item's count, the ids in order, the free
-- slots of bags 0 to 4, the slots that hold ammunition, and the ammunition's id. False: cannot be read.
local BG = { count = {}, ids = {} }
local function bagsRead()
    local count, ids = BG.count, BG.ids
    for id in pairs(count) do count[id] = nil end
    for i = #ids, 1, -1 do ids[i] = nil end
    local free, ammoSlots = 0, 0
    local okAmmo, ammo = ammoId()
    if not okAmmo then return false end
    -- Bag 5 is this client's sixth bag (8 slots, seen 13 Nov 2026): herbs and cloth go there.
    -- Its items count; `free` stays that of bags 0 to 4, the fast block's bagFree, because
    -- what bag 5 may hold is not known. A client without it answers 0 slots.
    for bag = 0, 5 do
        local okFree, freeHere = read("C_Container.GetContainerNumFreeSlots", bag)
        local okSlots, slots = read("C_Container.GetContainerNumSlots", bag)
        if not okFree or not okSlots or not num(freeHere) or not num(slots) then return false end
        if bag <= 4 then free = free + freeHere end
        for slot = 1, slots do
            local okInfo, info = read("C_Container.GetContainerItemInfo", bag, slot)
            if not okInfo then return false end
            if info ~= nil then                -- nil is an empty slot
                local okId, id = field(info, "itemID")
                local okStack, stack = field(info, "stackCount")
                if not okId or not okStack or not num(id) or not num(stack) then return false end
                count[id] = (count[id] or 0) + stack
                if id == ammo then ammoSlots = ammoSlots + 1 end
            end
        end
    end
    for id in pairs(count) do ids[#ids + 1] = id end
    table.sort(ids)
    BG.free, BG.ammoSlots, BG.ammo = free, ammoSlots, ammo
    return true
end

-- Object 4 in binary (docs/specs/232.md, part E): the record of free and items, each item a
-- tuple of id and count. Into `k` the key (#44): the slots that hold the ammunition counted as
-- free, and in place of its count 0, 1 under 200 or 2 under 50. So the shot that passes a mark of
-- a reader's "low" sends the count, and no other shot does.
local function bagsWrite(b, forKey)
    local B = ns.Strip2.bin
    local left = BG.ammo and BG.count[BG.ammo] or 0
    local band = left < 50 and 2 or left < 200 and 1 or 0
    b[1] = 3
    local at = B.svar(b, 1, floor(BG.free + (forKey and BG.ammoSlots or 0)))
    at = B.uvar(b, at, #BG.ids)
    for _, id in ipairs(BG.ids) do
        at = B.svar(b, at, floor(id))
        at = B.svar(b, at, (forKey and id == BG.ammo) and band or floor(BG.count[id]))
    end
    return at
end
ns.Strip2.bagsBin = function(b, k)
    if not bagsRead() then return nil end
    return bagsWrite(b, false), k and bagsWrite(k, true) or nil
end
end

-- An item string's fields after "item:" (warcraft.wiki.gg, ItemLink): 1 the item id, 2 the
-- permanent enchant, 7 the random suffix (negative: ItemRandomSuffix; positive: the older
-- ItemRandomProperties). An empty field is none.
-- `ok, enchant, suffix`: `ok` false when the link is not an item link or a field is not a
-- number. Later fields (a crafter's GUID, for one) are not read.
local function linkFields(link)
    local body = type(link) == "string" and link:match("|Hitem:(.-)|h")
    if not body then return false end
    local fields, i = {}, 0
    for part in (body .. ":"):gmatch("([^:]*):") do
        i = i + 1
        if i == 2 or i == 7 then
            if part ~= "" and not tonumber(part) then return false end
            fields[i] = tonumber(part)
        end
        if i == 7 then break end
    end
    return true, fields[2], fields[7]
end

-- Object 14: the equipped gear, slots 1 to 19 (#138). Each: the item, its permanent enchant and
-- random suffix from its link, and its durability [current, max] (null for an item without).
-- Slot 0 is the ammunition, `{"item": id, "count": n}` (seen 18 Nov 2026: 3030 and 2783), left
-- out when empty. A shot takes one from its count, so the key leaves the count out (as object
-- 15's does, #44; object 4's keeps two marks of it): the count sent is that of the last other change of the gear.
-- nil (cannot read) when a call fails or answers a secret.
do
-- The gear as read, kept in place a build (#175): by slot 1 to 19, the item (false: empty), its
-- enchant and suffix (false: none) and durability (false: none); the ammunition and its count.
local GR = { id = {}, enchant = {}, suffix = {}, cur = {}, full = {} }
local function gearRead()
    local okAmmo, ammo = ammoId()
    if not okAmmo then return false end
    GR.ammo = ammo and num(ammo)
    if ammo then
        local okCount, count = read("GetInventoryItemCount", "player", 0)
        if not okCount or not finite(count) or count < 0 then return false end
        GR.ammoCount = count
    end
    for slot = 1, 19 do
        local okId, id = read("GetInventoryItemID", "player", slot)
        if not okId or (id ~= nil and not num(id)) then return false end
        GR.id[slot] = id ~= nil and num(id) or false
        if id then
            local okLink, link = read("GetInventoryItemLink", "player", slot)
            if not okLink then return false end
            local okFields, enchant, suffix = linkFields(link)
            if not okFields then return false end
            local okDur, dur = readAll("GetInventoryItemDurability", slot)
            if not okDur then return false end
            local cur, full = num(dur[1]), num(dur[2])
            GR.enchant[slot], GR.suffix[slot] = enchant or false, suffix or false
            GR.cur[slot], GR.full[slot] = (cur and full) and cur or false, (cur and full) and full or false
        end
    end
    return true
end

-- Object 14 in binary (docs/specs/232.md, part E): the record "slots" of the fields "0" to "19"
-- (three presence bytes), "0" the ammunition {item, count}, each other a worn item {item,
-- enchant, suffix, dur}. Into `k` the key (#44): the ammunition's count as 0.
local function gearWrite(b, forKey)
    local B = ns.Strip2.bin
    local bits = GR.ammo and 1 or 0
    for slot = 1, 19 do
        if GR.id[slot] then bits = bits + 2 ^ slot end
    end
    b[1], b[2], b[3], b[4] = 1, bits % 256, floor(bits / 256) % 256, floor(bits / 65536)
    local at = 4
    if GR.ammo then
        b[at + 1] = 3
        at = B.svar(b, at + 1, floor(GR.ammo))
        at = B.svar(b, at, forKey and 0 or floor(GR.ammoCount))
    end
    for slot = 1, 19 do
        local id = GR.id[slot]
        if id then
            b[at + 1] = 15
            at = B.svar(b, at + 1, floor(id))
            at = B.optInt(b, at, GR.enchant[slot] and floor(GR.enchant[slot]) or nil)
            at = B.optInt(b, at, GR.suffix[slot] and floor(GR.suffix[slot]) or nil)
            if GR.cur[slot] then
                b[at + 1] = 1
                at = B.svar(b, at + 1, floor(GR.cur[slot]))
                at = B.svar(b, at, floor(GR.full[slot]))
            else
                at = at + 1
                b[at] = 0
            end
        end
    end
    return at
end
ns.Strip2.gearBin = function(b, k)
    if not gearRead() then return nil end
    return gearWrite(b, false), k and gearWrite(k, true) or nil
end
end

-- One container as `{"bag": n, "size": n, "slots": [[slot, item, count], ...]}`, empty slots
-- left out, and the same with the ammunition's counts left out (the key of a change: a shot
-- takes one from its count, #44). nil when it cannot be read. With `withFamily` the container
-- also says what it may hold: `"family"`, the second value of GetContainerNumFreeSlots (0 any
-- item; seen 18 Nov 2026: 0 for bags, 1 for a quiver). A family that cannot be read is nil.
local function containerJson(bag, ammo, withFamily)
    local okSlots, size = read("C_Container.GetContainerNumSlots", bag)
    if not okSlots or not num(size) then return nil end
    local family = ""
    if withFamily and size > 0 then
        local okFree, free = readAll("C_Container.GetContainerNumFreeSlots", bag)
        if not okFree or not finite(free[2]) then return nil end
        family = (', "family": %s'):format(jsonNumber(free[2]))
    end
    local slots, keys = {}, {}
    for slot = 1, size do
        local okInfo, info = read("C_Container.GetContainerItemInfo", bag, slot)
        if not okInfo then return nil end
        if info ~= nil then
            local okId, id = field(info, "itemID")
            local okStack, stack = field(info, "stackCount")
            if not okId or not okStack or not num(id) or not num(stack) then return nil end
            slots[#slots + 1] = ("[%d, %s, %s]"):format(slot, jsonNumber(id), jsonNumber(stack))
            keys[#keys + 1] = id == ammo and ("[%d, %s]"):format(slot, jsonNumber(id)) or slots[#slots]
        end
    end
    local head = ('{"bag": %d, "size": %s%s, "slots": ['):format(bag, jsonNumber(size), family)
    return head .. concat(slots, ", ") .. "]}", head .. concat(keys, ", ") .. "]}", size
end

-- Object 15: the bags, slot by slot (#138): the keyring (-1) when the client has one, the
-- backpack (0), bags 1 to 4 and the reagent bag (5) (this client's indices: its UI source,
-- BagIndexConstants, 1.60.1). A container of no slots is left out.
local function bagSlotsText()
    local okAmmo, ammo = ammoId()
    if not okAmmo then return nil end
    local texts, keys = {}, {}
    for bag = -1, 5 do
        local text, key, size = containerJson(bag, ammo, true)
        if not text then return nil end
        if size > 0 then texts[#texts + 1], keys[#keys + 1] = text, key end
    end
    return ('{"bags": [%s]}'):format(concat(texts, ", ")), ('{"bags": [%s]}'):format(concat(keys, ", "))
end

-- Object 16: the bank's purchased tabs while the bank is open (#138): the character's, then the
-- account's (C_Bank.FetchPurchasedBankTabIDs), each as a container of object 15. "null" while
-- it is closed: the last bank seen is not kept. A bank too large for one object is sent as
-- too large (section 6), and object 15 still goes.
local bankOpen = false

-- The bank's purchased tabs as container ids, the character's then the account's; nil when a
-- list cannot be read. Every read must succeed: a bank with one type missing is not the whole bank.
local function bankBags()
    local bags = {}
    for _, kind in ipairs({ "Character", "Account" }) do
        local bankType = lookup("Enum.BankType." .. kind)
        if bankType == nil then return nil end
        local okIds, ids = read("C_Bank.FetchPurchasedBankTabIDs", bankType)
        if not okIds or not usable(ids) then return nil end
        for i = 1, #ids do
            local okBag, bag = field(ids, i)
            if not okBag or not num(bag) then return nil end
            bags[#bags + 1] = bag
        end
    end
    return bags
end

local function bankText()
    if not bankOpen then return "null" end
    local bags = bankBags()
    if not bags then return nil end
    local tabs = {}
    for i, bag in ipairs(bags) do
        tabs[i] = containerJson(bag, nil)
        if not tabs[i] then return nil end
    end
    return ('{"tabs": [%s]}'):format(concat(tabs, ", "))
end

-- The quest log, read from the client now. The states are those of docs/SCHEMA.md: failed
-- when the client says so; ready when it says complete, or every objective is finished;
-- in_progress when an objective has moved; accepted when none has; unknown when the client
-- gives neither a flag nor objectives. Finished objectives decide, not summed counts.
-- `ok, value` for a yes-or-no the client may not have a function for. A missing function is
-- the client saying nothing (ok, nil); a failed call or a secret answer is not ok.


-- A field of another addon's table, read without running any code of that addon: rawget, so
-- no `__index` is called. nil when the table may not be indexed or the value is secret.
local function rawField(t, key)
    if not usable(t) then return nil end
    return plain(rawget(t, key))
end

-- A text of another addon for the JSON: a string that is not empty, at most `limit` bytes
-- and well-formed UTF-8; else nil.
local function guideText(v, limit)
    if type(v) == "string" and v ~= "" and #v <= limit and utf8ok(v) then return v end
    return nil
end

-- Object 17: the trainer window while it is open (#141), read as this client's own trainer UI
-- reads it (Blizzard_TrainerUI, forever branch). GetTrainerServiceInfo gives the name, the state
-- ("available", "unavailable", "used"), an icon, the required level and the rank text; the step
-- service (GetTrainerServiceStepIndex) is the stage a profession trainer teaches. The window's
-- filter decides which services the client lists; the addon does not change it, so the object
-- carries it. A pet trainer's costs are pet training points, not copper (the client's UI shows
-- them so for Enum.TrainerType.Pet): `pet` says which. "null" while no trainer window is open. A
-- failed or secret read: nil.
local trainerOpen = false
local TRAINER_FILTERS = { "available", "unavailable", "used" }
local function trainerText()
    if not trainerOpen then return "null" end
    local okGuid, guid = read("UnitGUID", "npc")
    local okN, n = read("GetNumTrainerServices")
    local okStep, step = read("GetTrainerServiceStepIndex")
    local okTrade, trade = read("IsTradeskillTrainer")
    local okType, kind = read("C_Trainer.GetTrainerType")
    local petType = lookup("Enum.TrainerType.Pet")
    if not okType or not num(kind) or not num(petType) then return nil end
    if not okGuid or not okN or not num(n) or not okStep or (step ~= nil and not num(step)) or not okTrade then return nil end
    -- `step` is an index in the services, or none: the client once gave a step past its list,
    -- most likely after a service was bought (seen 16 Nov 2026, #160); a reader would take it as an index.
    if step ~= nil and (step < 1 or step > n or step ~= floor(step)) then step = nil end
    local skill
    if trade and n > 0 then
        local okSkill, line = read("GetTrainerServiceSkillLine", step or 1)
        if not okSkill or (line ~= nil and not guideText(line, 60)) then return nil end
        skill = line
    end
    local filter = {}
    for _, f in ipairs(TRAINER_FILTERS) do
        local ok, on = read("GetTrainerServiceTypeFilter", f)
        if not ok then return nil end
        filter[#filter + 1] = ('"%s": %s'):format(f, on and "true" or "false")
    end
    local services = {}
    for i = 1, n do
        local ok, info = readAll("GetTrainerServiceInfo", i)
        if not ok then return nil end
        local name, state, reqLevel, rank = info[1], info[2], info[4], info[5]
        if not guideText(name, 80) or (state ~= "available" and state ~= "unavailable" and state ~= "used") then return nil end
        if (reqLevel ~= nil and not num(reqLevel)) or (rank ~= nil and rank ~= "" and not guideText(rank, 60)) then return nil end
        local okReq, req = readAll("GetTrainerServiceSkillReq", i)
        if not okReq then return nil end
        local reqText = "null"
        if req[1] ~= nil then
            if not guideText(req[1], 60) or not num(req[2]) then return nil end
            reqText = ("[%s, %s]"):format(jsonString(req[1]), jsonNumber(req[2]))
        end
        local okCost, cost = read("GetTrainerServiceCost", i)
        if not okCost or (cost ~= nil and not num(cost)) then return nil end
        services[i] = ("[%s, %s, %s, %s, %s, %s]"):format(jsonString(name), (rank and rank ~= "") and jsonString(rank) or "null",
            jsonString(state), reqLevel and jsonNumber(reqLevel) or "null", reqText, cost and jsonNumber(cost) or "null")
    end
    return ('{"npc": %s, "pet": %s, "skill": %s, "step": %s, "filter": {%s}, "services": [%s]}'):format(creatureId(guid) or "null",
        kind == petType and "true" or "false", skill and jsonString(skill) or "null", step and jsonNumber(step) or "null", concat(filter, ", "), concat(services, ", "))
end

-- Object 28: the windows open now among a merchant, a loot window and a quest dialogue (#232, part D
-- item 4), read with the getters the 1.15.0 probe saw answer in the game (plan/05, the 1.15.0 box).
-- One object for the three, as each object costs 3 bytes of every frame's directory (section 6).
-- "null" while none is open. A merchant's item is [id, price, stack, available, extended cost]: the
-- id from its link (null while the client has no link yet), available null for no limit (-1). A loot
-- slot is [type, id, quantity, quality]: type 1 an item (its id from the link), 2 money (its amount
-- is only text: id and quantity null), 3 a currency (its id the currency's). A failed or secret
-- read: nil. Not a main-chunk local: that chunk is at Lua's 200 locals.
-- #571: `gossip`, `bank` and `taxi` are { npc, at } while open: the npc's creature id (a string,
-- nil when the client gives none), read at the open event, and `at`, the clock of the first update
-- after it (stampWindows): an event asks no GetTime (rule 4), as the event ring.
ns.Strip2.windows = { merchant = false, loot = false, quest = false, gossip = false, bank = false, taxi = false }
ns.Strip2.NPC_WINDOWS = { "gossip", "bank", "taxi" }
-- A window opens: a show again by the same npc (a gossip's next page) is the same open and keeps its time.
ns.Strip2.npcOpen = function(key)
    local ok, guid = read("UnitGUID", "npc")
    local id = ok and creatureId(guid) or nil
    local w = ns.Strip2.windows
    if not (w[key] and w[key].npc == id) then w[key] = { npc = id } end
end
-- At each update, before anything is built: a window opened since the last one gets this update's
-- clock. Its open event marked object 28, so the object is built after this, with the time.
-- `at` false: not known (opened while the strip was off: no update ran then); it goes as null.
ns.Strip2.stampWindows = function(now)
    local w = ns.Strip2.windows
    for _, key in ipairs(ns.Strip2.NPC_WINDOWS) do
        if w[key] and w[key].at == nil then w[key].at = now end
    end
    ns.Strip2.flightStep(now)
end
-- `flight`: { path, to, at } from the click on the flight map until the landing. `path`: the departure's node id, each
-- hop's and the destination's, false for one not read. The hook runs after the client's own call, also when another
-- add-on makes it; the routes are read as Blizzard_FlightMap reads them. `since`: the first update that saw it.
ns.Strip2.flightTaken = function(slot)
    slot = plain(slot)
    local here, to, ids = false, nil, {}
    local okM, map = read("GetTaxiMapID")
    local okN, nodes = read("C_TaxiMap.GetAllTaxiNodes", okM and map or 0)
    for _, node in ipairs(okN and usable(nodes) and nodes or {}) do
        local okI, id = field(node, "nodeID")
        local okS, at = field(node, "slotIndex")
        local okT, state = field(node, "state")
        local okW, name = field(node, "name")
        if okI and okS and finite(id) and finite(at) then
            ids[at] = id
            if okT and state == 0 then here = id end   -- Enum.FlightPathState.Current
            if at == slot and okW then to = name end
        end
    end
    local path = { here, slot and ids[slot] or false }
    local okR, routes = read("GetNumRoutes", slot)
    if okR and finite(routes) and routes > 1 then
        path = { here }
        for r = 1, routes do
            local ok, stop = read("TaxiGetNodeSlot", slot, r, false)
            path[r + 1] = ok and stop and ids[stop] or false
        end
        path[routes + 1] = ids[slot] or false
    end
    if to == nil and slot then to = get("TaxiNodeName", slot) end
    ns.Strip2.flight, ns.Strip2.flightSince, ns.Strip2.flown = { path = path, to = guideText(to, 200) }, nil, false
    ns.Strip2.flightWait = 20
    mark(28)
end
-- At each update: the click's time, and the end: the landing, or 20 s with no take-off. Saved for a /reload in the air.
ns.Strip2.flightStep = function(now)
    local S2 = ns.Strip2
    local f = S2.flight
    if not f then return end
    if f.at == nil then f.at = now end
    if not S2.flightSince then S2.flightSince, db.flight = now, f end
    local ok, on = read("UnitOnTaxi", "player")
    if ok and on then
        S2.flown = true
    elseif ok and S2.flown or not S2.flown and now - S2.flightSince >= S2.flightWait then
        S2.flight, db.flight = nil, nil
        mark(28)
    end
end
-- After each loading screen. A /reload keeps the client's clock and the saved flight; a login does not.
ns.Strip2.flightBack = function(isReload)
    local f = ns.Strip2.flight or isReload and db.flight
    db.flight = nil
    if type(f) ~= "table" or type(f.path) ~= "table" or #f.path < 2 then return end
    if f.at and not finite(f.at) then f.at = false end
    ns.Strip2.flight, ns.Strip2.flightSince, ns.Strip2.flown = f, nil, false
    ns.Strip2.flightWait = 3   -- the taxi flag may come a moment after the loading screen
    mark(28)
end
ns.Strip2.flightText = function(f)
    local ids = {}
    for i, id in ipairs(f.path) do ids[i] = finite(id) and jsonNumber(id) or "null" end
    return ('{"path": [%s], "to_name": %s, "at": %s}'):format(concat(ids, ", "), f.to and jsonString(f.to) or "null",
        f.at and ("%.3f"):format(f.at) or "null")
end
if type(_G.hooksecurefunc) == "function" and type(rawget(_G, "TakeTaxiNode")) == "function" then
    pcall(_G.hooksecurefunc, "TakeTaxiNode", function(slot) pcall(ns.Strip2.flightTaken, slot) end)
end
-- The strip turns on (review of #572): its row was hidden, so no update ran since a window opened
-- unstamped, and its open time is not known.
ns.Strip2.unknownOpens = function()
    local w = ns.Strip2.windows
    for _, key in ipairs(ns.Strip2.NPC_WINDOWS) do
        if w[key] and w[key].at == nil then w[key].at = false end
    end
    local f = ns.Strip2.flight
    if f and f.at == nil then f.at = false end
end
ns.Strip2.windowText = function()
    local w = ns.Strip2.windows
    local flight = ns.Strip2.flight
    if not (w.merchant or w.loot or w.quest or w.gossip or w.bank or w.taxi or flight) then return "null" end
    local function npcWindow(v)
        if not v then return "null" end
        return ('{"npc": %s, "at": %s}'):format(v.npc or "null", v.at and ("%.3f"):format(v.at) or "null")
    end
    local function n(v) return v ~= nil and jsonNumber(v) or "null" end
    local function link(path, i)   -- ok, and the item id of a link (nil when there is none)
        local ok, l = read(path, i)
        if not ok or (l ~= nil and type(l) ~= "string") then return false end
        return true, l and tonumber(l:match("|Hitem:(%d+)"))
    end
    local merchant, lootText, quest = "null", "null", "null"
    if w.merchant then
        local okG, guid = read("UnitGUID", "npc")   -- not a probed getter: when it fails, npc is null
        local okN, count = read("GetMerchantNumItems")
        if not okN or not finite(count) then return nil end
        local items = {}
        for i = 1, count do
            local okI, info = read("C_MerchantFrame.GetItemInfo", i)
            local okL, id = link("GetMerchantItemLink", i)
            if not okI or not usable(info) or not okL then return nil end
            local okP, price = field(info, "price")
            local okS, stack = field(info, "stackCount")
            local okA, avail = field(info, "numAvailable")
            local okE, ext = field(info, "hasExtendedCost")
            if not (okP and okS and okA and okE) or not finite(price) or not finite(stack) or not finite(avail) then return nil end
            items[i] = ("[%s, %s, %s, %s, %s]"):format(n(id), jsonNumber(price), jsonNumber(stack),
                avail >= 0 and jsonNumber(avail) or "null", ext == true and "true" or "false")
        end
        merchant = ('{"npc": %s, "items": [%s]}'):format(okG and creatureId(guid) or "null", concat(items, ", "))
    end
    if w.loot then
        local okN, count = read("GetNumLootItems")
        if not okN or not finite(count) then return nil end
        local slots = {}
        for i = 1, count do
            local ok, info = readAll("GetLootSlotInfo", i)
            local okT, kind = read("GetLootSlotType", i)
            if not ok or not okT or not finite(kind) then return nil end
            local qty, currency, quality = info[3], info[4], info[5]
            for k = 3, 5 do if info[k] ~= nil and not finite(info[k]) then return nil end end
            local id
            if kind == 1 then
                local okL, item = link("GetLootSlotLink", i)
                if not okL then return nil end
                id = item
            elseif kind == 3 then
                id = currency
            elseif kind == 2 then
                qty = nil
            end
            slots[i] = ("[%s, %s, %s, %s]"):format(jsonNumber(kind), n(id), n(qty), n(quality))
        end
        lootText = "[" .. concat(slots, ", ") .. "]"
    end
    if w.quest then
        local okI, id = read("GetQuestID")
        local okT, title = read("GetTitleText")
        local okX, xp = read("GetRewardXP")
        local okM, money = read("GetRewardMoney")
        local okR, rewards = read("GetNumQuestRewards")
        local okC, choices = read("GetNumQuestChoices")
        if not (okI and okT and okX and okM and okR and okC) then return nil end
        if not (finite(id) and finite(xp) and finite(money) and finite(rewards) and finite(choices)) then return nil end
        quest = ('{"page": "%s", "id": %s, "title": %s, "xp": %s, "money": %s, "rewards": %s, "choices": %s}'):format(w.quest, jsonNumber(id),
            guideText(title, 200) and jsonString(title) or "null", jsonNumber(xp), jsonNumber(money), jsonNumber(rewards), jsonNumber(choices))
    end
    return ('{"merchant": %s, "loot": %s, "quest": %s, "gossip": %s, "bank": %s, "taxi": %s%s}'):format(merchant, lootText, quest,
        npcWindow(w.gossip), npcWindow(w.bank), npcWindow(w.taxi), flight and ', "flight": ' .. ns.Strip2.flightText(flight) or "")
end

-- Object 29: the open merchant's whole list as HelloForever read it (#481). HelloForever states it,
-- unsaved, in HelloForeverLive (HelloForever/Snapshot.lua): `merchantVisit`, one more at each
-- MERCHANT_SHOW before its first read, and `merchant` = { seq, visit, npc, block }, its last whole read
-- (`block` is the entry it saves, docs/SCHEMA.md). A part is never there (#478). This object sends
-- `block` with read = seq only while that read's visit is the open visit and its npc is the open npc:
-- it infers nothing from times or the saved data (review of #482, round 2). The text function's key is
-- the `merchant` table: HelloForever makes a new one at each read, and a check with the same key
-- builds nothing (Strip.lua's refresh), so the look every 0.5 s costs little.
do
    -- a number JSON and the reader take whole: a price may pass 2^31 copper (review of #482)
    local function fits(v) return type(v) == "number" and v == v and v > -2 ^ 53 and v < 2 ^ 53 end
    local function str(v) return type(v) == "string" and jsonString(v) or "null" end
    -- a list with keys 1 to #t and no other: `#` of a list with a hole may name either border, so the
    -- keys are counted (review of #482)
    local function dense(t)
        local n = 0
        for _ in pairs(t) do n = n + 1 end
        return n == #t
    end
    -- a version that must not begin to go, on any path (nextSend's mayStart): its read is not HelloForever's
    -- newest (a newer one waits for the next look), or its visit has ended (the window closed, or another
    -- opened). It may be built while another object's chunks go (review of #482, redesign note 2).
    ns.Strip2.merchantStale = function(o)
        local m, live = o.key, _G.HelloForeverLive
        if type(m) ~= "table" then return false end
        return not ns.Strip2.windows.merchant or type(live) ~= "table" or m ~= live.merchant or m.visit ~= live.merchantVisit
    end
    ns.Strip2.merchantText = function(o)
        if not ns.Strip2.windows.merchant then return "null", "null" end
        local live = _G.HelloForeverLive
        local m = type(live) == "table" and live.merchant
        if type(m) ~= "table" or not fits(m.seq) or not fits(m.visit) or m.visit ~= live.merchantVisit then
            return "null", "null"
        end
        local okG, guid = read("UnitGUID", "npc")
        local npc = okG and tonumber(creatureId(guid))
        if not npc or m.npc ~= npc then return "null", "null" end
        if m == o.key then return nil, m end   -- built already: refresh sees the same key
        local e = m.block
        -- a block whose rows are not its count is not whole (HelloForever saves `count` rows): format 255
        if type(e) ~= "table" or type(e.items) ~= "table" or not fits(e.count) or e.count ~= #e.items
            or not dense(e.items) then return nil end
        local rows = {}
        for i = 1, e.count do
            local r = e.items[i]
            if type(r) ~= "table" or not (fits(r.id) and fits(r.price) and fits(r.stack) and fits(r.stock)) then return nil end
            local row = ('{"id": %s, "price": %s, "stack": %s, "stock": %s'):format(jsonNumber(r.id), jsonNumber(r.price),
                jsonNumber(r.stack), jsonNumber(r.stock))
            if r.costs ~= nil then
                if type(r.costs) ~= "table" or not dense(r.costs) then return nil end
                local costs = {}
                for j = 1, #r.costs do
                    local c = r.costs[j]
                    if type(c) ~= "table" or not fits(c.count) then return nil end
                    local what
                    if fits(c.item) then what = '"item": ' .. jsonNumber(c.item)
                    elseif fits(c.currency) then what = '"currency": ' .. jsonNumber(c.currency)
                    elseif type(c.name) == "string" then what = '"name": ' .. jsonString(c.name)
                    else return nil end
                    costs[j] = ("{%s, \"count\": %s}"):format(what, jsonNumber(c.count))
                end
                row = row .. ', "costs": [' .. concat(costs, ", ") .. "]"
            end
            rows[i] = row .. "}"
        end
        return ('{"read": %d, "npc": %d, "at": %s, "realm": %s, "faction": %s, "class": %s, "name": %s, "filter": %s, "count": %s, "items": [%s]}')
            :format(m.seq, npc, fits(e.at) and jsonNumber(e.at) or "null", str(e.realm), str(e.faction), str(e.class), str(e.name),
                fits(e.filter) and jsonNumber(e.filter) or "null", jsonNumber(e.count), concat(rows, ", ")), m
    end
end

-- Object 31: HelloCast's manifest, the keys bound now (docs/specs/685.md, B3). HelloCast keeps `HelloCast.manifest`
-- = { generation, mods = { unit = modifier }, rows = { {key, spell, units}, ... } }, a new table at each set of
-- bindings, nil while no set is in force, and `HelloCast.everSet`, true from its first set of the load. Sent as
-- compact JSON in its order, each unit's modifier with it (a key string is mods[unit] .. key), so that a full priest
-- table fits a narrow row's 12 chunks (review of #689); null when no set is in force; format 255 (nil) for a manifest
-- not in that shape, never a part. Absent (no directory entry, no 3 bytes in HEAD3) while `everSet` is not true: the
-- object's key starts false. The key is the manifest table: a look that finds it again builds nothing.
do
    local UNITS = { "player", "party1", "party2", "party3", "party4" }
    local KNOWN = { player = true, party1 = true, party2 = true, party3 = true, party4 = true }
    local function whole(v, top) return type(v) == "number" and v == floor(v) and v >= 1 and v <= top end
    local function dense(t)   -- keys 1 to #t and no other (`#` of a list with a hole may name either border)
        local n = 0
        for _ in pairs(t) do n = n + 1 end
        return n == #t
    end
    local function set(cast) return type(cast) == "table" and rawget(cast, "everSet") == true end
    -- HEAD3 takes object 31's 3 directory bytes once HelloCast has made a set in this load: true at that change
    -- (the update then lays the row out again: shorter chunks)
    ns.Strip2.castHead = function()
        local S2 = ns.Strip2
        if S2.castHeaded or not set(rawget(_G, "HelloCast")) then return false end
        S2.castHeaded, S2.HEAD3 = true, S2.HEAD3 + 3
        return true
    end
    -- HEAD3 takes object 32's 3 directory bytes once the aura area has its first manifest (docs/specs/719.md,
    -- section 6), as object 31's: true at that change
    ns.Strip2.auraHead = function()
        local S2 = ns.Strip2
        if S2.auraHeaded or not (ns.AuraArea and ns.AuraArea.made()) then return false end
        S2.auraHeaded, S2.HEAD3 = true, S2.HEAD3 + 3
        return true
    end
    -- HEAD3 takes object 30's 3 directory bytes once HelloForever's outbox is a table in this load (docs/plans/449.md,
    -- section 2.2), as object 31's: true at that change. Without HelloForever the chunks are as long as before #449.
    ns.Strip2.fightHead = function()
        local S2 = ns.Strip2
        if S2.fightHeaded or type(rawget(_G, "HelloForeverOutbox")) ~= "table" then return false end
        S2.fightHeaded, S2.HEAD3 = true, S2.HEAD3 + 3
        return true
    end
    -- a frame put up: HelloCast learns its byte 3 (0 when it has no party section), for its hold (B3)
    ns.Strip2.castFramed = function()
        local cast = rawget(_G, "HelloCast")
        local f = type(cast) == "table" and rawget(cast, "frameBuilt")
        if type(f) == "function" then pcall(f, ns.Strip2.framedKeys or 0) end
    end
    ns.Strip2.castText = function(o)
        local cast = rawget(_G, "HelloCast")
        if not set(cast) then return "null", false end   -- the key's first value: no object
        local m = rawget(cast, "manifest")
        if m == nil then return "null", "null" end
        if m == o.key then return nil, m end   -- built already: refresh sees the same key
        if type(m) ~= "table" or not whole(m.generation, 255) or type(m.mods) ~= "table" or type(m.rows) ~= "table"
            or not dense(m.rows) then return nil, m end
        local mods = {}
        for i, u in ipairs(UNITS) do
            local s = m.mods[u]
            if type(s) ~= "string" or not s:find("^[A-Z%-]*$") then return nil, m end
            mods[i] = ('"%s":"%s"'):format(u, s)
        end
        local rows = {}
        for i = 1, #m.rows do
            local r = m.rows[i]
            if type(r) ~= "table" or type(r.key) ~= "string" or not whole(r.spell, 2 ^ 31) or type(r.units) ~= "table"
                or #r.units == 0 or not dense(r.units) then return nil, m end
            local units = {}
            for j = 1, #r.units do
                if not KNOWN[r.units[j]] then return nil, m end
                units[j] = '"' .. r.units[j] .. '"'
            end
            rows[i] = ('{"key":%s,"spell":%s,"units":[%s]}'):format(jsonString(r.key), jsonNumber(r.spell), concat(units, ","))
        end
        return ('{"generation":%d,"mods":{%s},"rows":[%s]}'):format(m.generation, concat(mods, ","), concat(rows, ",")), m
    end
end

-- A long text of a guide for the JSON: as guideText, but a text over `limit` bytes is cut and
-- ends with an ellipsis, the whole within `limit`. The cut is at a character's border, and
-- not inside a texture code (|T...|t) or the ten characters of a colour code (|cAARRGGBB).
-- An escaped bar (||) is text. It may be inside coloured text: the cut text can lack its closing |r.
local ELLIPSIS = "\226\128\166"

local function cutText(v, limit)
    if type(v) ~= "string" or v == "" or not utf8ok(v) then return nil end
    if #v <= limit then return v end
    local n = limit - #ELLIPSIS
    while n > 0 do                                   -- not between the bytes of one character
        local b = v:byte(n + 1)
        if b < 0x80 or b > 0xBF then break end
        n = n - 1
    end
    -- Walk the codes from the start, so that an escaped bar (||) is never taken for one. Stop
    -- before a code that the cut leaves unfinished: a texture without its |t, a colour code of
    -- fewer than ten characters, a bar with nothing after it.
    local s, i = v:sub(1, n), 1
    while true do
        i = s:find("|", i, true)
        if not i then break end
        local kind = s:sub(i + 1, i + 1)
        if kind == "|" then
            i = i + 2
        elseif kind == "T" then
            local close, j = nil, i + 2              -- the code's |t: an escaped bar in it is text too
            while true do
                j = s:find("|", j, true)
                if not j then break end
                local after = s:sub(j + 1, j + 1)
                if after == "t" then close = j + 1 break end
                j = j + (after == "|" and 2 or 1)
            end
            if not close then s = s:sub(1, i - 1) break end
            i = close + 1
        elseif kind == "c" then
            if i + 9 > #s then s = s:sub(1, i - 1) break end
            i = i + 10
        elseif kind == "" then
            s = s:sub(1, i - 1)
            break
        else
            i = i + 2
        end
    end
    return s .. ELLIPSIS
end

-- Object 7: where a guide addon's arrow points. One addon is read, RestedXP Guides: its
-- table `RXP` holds the arrow, the arrow the element it points at, the element its step
-- (seen 13 and 14 Nov 2026: zone 1434, x 40.6, y 3.5, per cent of the map, no title;
-- step.index 109, step.text with colour and texture codes). Only values are read, with
-- rawget; no code of that addon is called. "null": the addon is not there, or the arrow
-- holds no place.
-- ponytail: whether the arrow is shown is not looked at. Add it when a hidden arrow is seen
-- to keep a place.
local function waypointText()
    local element = rawField(rawField(rawget(_G, "RXP"), "arrowFrame"), "element")
    if not usable(element) then return "null" end
    local map, x, y = rawField(element, "zone"), rawField(element, "x"), rawField(element, "y")
    if not finite(map) or not finite(x) or not finite(y) or map < 0 or map > 65535 or x < 0 or x > 100 or y < 0 or y > 100 then
        return "null"
    end
    local step = rawField(element, "step")
    local title = guideText(rawField(element, "title"), 200) or guideText(rawField(step, "arrowtext"), 200)
        or guideText(rawField(step, "title"), 200)
    local index, text = rawField(step, "index"), cutText(rawField(step, "text"), 600)
    if not finite(index) or index < 0 or index ~= floor(index) then index = nil end
    -- the guide's name (seen 14 Nov 2026: currentGuide.name "29-32 Duskwood")
    local guide = guideText(rawField(rawField(rawget(_G, "RXP"), "currentGuide"), "name"), 200)
    -- RestedXP sets step.active on each step it shows now, a sticky one too, and clears it when the step is done or
    -- passed; a hidden arrow keeps its old element, so false is an arrow left behind
    local active = usable(step) and tostring(rawField(step, "active") == true) or "null"
    return ('{"source": "RXPGuides", "active": %s, "guide": %s, "map": %s, "x": %s, "y": %s, "title": %s, "step": %s, "text": %s}'):format(
        active, guide and jsonString(guide) or "null", jsonNumber(map), jsonNumber(x / 100 * 65535 + 0.5), jsonNumber(y / 100 * 65535 + 0.5),
        title and jsonString(title) or "null", index and jsonNumber(index) or "null", text and jsonString(text) or "null")
end

-- Object 11: the guide's steps: the step that the arrow's element belongs to and the four after
-- it. The guide's list is read with rawget, as object 7 reads the arrow (seen 14 Nov 2026:
-- currentGuide.steps is a list, steps[n].index is n, steps[n].text a text of several lines,
-- steps[n].elements a list whose entries may hold zone, x and y as the arrow's element does;
-- seen 18 Nov 2026: a step has active and completed, an element tag and questId). A step's
-- place is that of its first element that has one, among the first 20 (seen: 12 in one step);
-- its tags and quests are those of the same 20. "null": no guide addon, no list, or no current
-- step. The object also carries RXP's orphaned quests as RXP keeps them, and the names its
-- targeting looks for.
-- At most 200 quest ids and 40 element pairs a step (written as numbers below: this chunk is at
-- Lua's limit of 200 locals). 200 pairs over five steps could make the object too large (254).
local NEXT_STEPS, STEP_TEXT, STEP_ELEMENTS = 4, 400, 20
-- The current step's lines (HelloLink 2.3.0): at most 2, each at most 24 points (the object is
-- deflated and stays within its 12 chunks: about 8 of them held the steps in play on 22 Nov 2026)
local STEP_LINES, LINE_POINTS = 2, 24

-- `{"map": m, "loop": b, "pts": [x, y, ...]}` for a `.line` or `.loop` element of RestedXP
-- (functions.lua: `segments`, x and y pairs in per cent of `zone`, a map id), the points in the
-- 0..65535 units of a step's place; at most LINE_POINTS, taken evenly with the first and the last;
-- `loop` true when RestedXP closes it. nil when the element has no usable points (a secret one
-- among them ends the list there).
local function lineJson(element)
    local map, segs = rawField(element, "zone"), rawField(element, "segments")
    if not finite(map) or map < 0 or map > 65535 or not usable(segs) then return nil end
    local xs, ys = {}, {}
    for i = 1, 800, 2 do   -- 400 points at most read
        local x, y = rawField(segs, i), rawField(segs, i + 1)
        if x == nil then break end
        if not finite(x) or not finite(y) then return nil end
        -- a negative point starts a dashed part in RestedXP (map.lua): the place is its absolute value
        x, y = math.abs(x), math.abs(y)
        if x > 100 or y > 100 then return nil end
        xs[#xs + 1], ys[#ys + 1] = x, y
    end
    local n = #xs
    if n < 2 then return nil end
    local pts = {}
    local keep = min(n, LINE_POINTS)
    for k = 0, keep - 1 do
        local i = keep == 1 and 1 or floor(k * (n - 1) / (keep - 1) + 0.5) + 1
        pts[#pts + 1] = jsonNumber(floor(xs[i] / 100 * 65535 + 0.5))
        pts[#pts + 1] = jsonNumber(floor(ys[i] / 100 * 65535 + 0.5))
    end
    -- closed only when RestedXP draws the last point back to the first (map.lua: `connectPoints`)
    local closed = rawField(element, "connectPoints") == true
    return ('{"map": %s, "loop": %s, "pts": [%s]}'):format(jsonNumber(map), closed and "true" or "false", concat(pts, ", "))
end
local NAMES = 20    -- names in each list of targets

-- The values of a list of another addon, read with rawget, in order and each once: those that
-- `keep(v)` turns into JSON. A secret value is left out, and the list goes on. At most `limit`
-- are kept, counted after the repeats are left out; at most `scan` (default `limit`) looked at.
local function listJson(list, limit, keep, scan)
    local out, seen, isSecret = {}, {}, _G.issecretvalue
    if not usable(list) then return "[]" end
    for i = 1, scan or limit do
        if #out >= limit then break end
        local v = rawget(list, i)
        -- asked whether it is secret before anything else is done with it, a comparison included
        local secret = type(isSecret) == "function" and isSecret(v)
        if not secret then
            if v == nil then break end
            local j = keep(v)
            if j and not seen[j] then seen[j], out[#out + 1] = true, j end
        end
    end
    return "[" .. concat(out, ", ") .. "]"
end

local function questJson(v)
    return finite(v) and v > 0 and v == floor(v) and jsonNumber(v) or nil
end

local function nameJson(v)
    v = cutText(v, 60)
    return v and jsonString(v)
end

-- RXP's targeting asks the names of what to look for (seen 18 Nov 2026: four lists, in the
-- order target, mobs, scan, rares). "null" when it cannot be asked.
local function targetsJson(rxp)
    local fn = rawField(rawField(rxp, "targeting"), "GetCurrentTargets")
    if type(fn) ~= "function" then return "null" end
    local ok, lists = gather(pcall(fn))
    if not ok then return "null" end
    local parts = {}
    for i, key in ipairs({ "target", "mobs", "scan", "rares" }) do
        parts[i] = ('"%s": %s'):format(key, listJson(lists[i], NAMES, nameJson))
    end
    return "{" .. concat(parts, ", ") .. "}"
end

-- RXP's orphaned quests: its table keyed by quest id (QuestLog.lua, GetOrphanedQuests:
-- orphanedList[questID] = { ... }), read raw, the keys sorted. At most 200.
local function orphansJson(list)
    if not usable(list) then return "[]" end
    local ids, isSecret = {}, _G.issecretvalue
    local k = next(list)
    while k ~= nil and #ids < 200 do
        if not (type(isSecret) == "function" and isSecret(k)) and questJson(k) then ids[#ids + 1] = k end
        k = next(list, k)
    end
    table.sort(ids)
    for i, id in ipairs(ids) do ids[i] = jsonNumber(id) end
    return "[" .. concat(ids, ", ") .. "]"
end

local function tagJson(v)
    return type(v) == "string" and #v <= 40 and v:match("^[%w_]+$") and jsonString(v) or nil
end

local function stepsText(_, noLines)
    local rxp = rawget(_G, "RXP")
    local guide = rawField(rxp, "currentGuide")
    local steps = rawField(guide, "steps")
    -- The current step as RXP keeps it for this guide (RXPGuides.lua, SaveGuideProgress:
    -- RXPCData.guideProgress[guide.key].step). The arrow's step is the fall-back only: the arrow
    -- can point at the corpse, a waypoint with no step (map.lua).
    local index = rawField(rawField(rawField(rawget(_G, "RXPCData"), "guideProgress"), rawField(guide, "key")), "step")
    if not finite(index) then
        index = rawField(rawField(rawField(rawField(rxp, "arrowFrame"), "element"), "step"), "index")
    end
    if not usable(steps) or not finite(index) or index < 0 or index ~= floor(index) then return "null" end
    local out = {}
    for n = index, index + NEXT_STEPS do
        local step = rawField(steps, n)
        if not usable(step) then break end
        local text, elements = cutText(rawField(step, "text"), STEP_TEXT), rawField(step, "elements")
        local map, x, y
        local tags, quests, pairList, lines = {}, {}, {}, {}
        for e = 1, STEP_ELEMENTS do
            local element = rawField(elements, e)
            if not usable(element) then break end
            local m, ex, ey = rawField(element, "zone"), rawField(element, "x"), rawField(element, "y")
            if not map and finite(m) and finite(ex) and finite(ey) and m >= 0 and m <= 65535 and ex >= 0 and ex <= 100
                and ey >= 0 and ey <= 100 then
                map, x, y = m, ex, ey
            end
            local tag, quest = rawField(element, "tag"), rawField(element, "questId")
            -- 2.3.0: the current step's patrol lines and loops
            if not noLines and n == index and #lines < STEP_LINES and (tag == "line" or tag == "loop") then
                lines[#lines + 1] = lineJson(element)
            end
            if tag ~= nil then tags[#tags + 1] = tag end
            if quest ~= nil then quests[#quests + 1] = quest end
            -- 0.8.1: the element as [tag, quest id], in order; one pair for each id of a list
            local tagText, listed = tagJson(tag) or "null", false
            -- isOnQuest and isQuestTurnedIn keep a list of ids instead (functions.lua: element.questIds)
            local list = rawField(element, "questIds")
            if usable(list) then
                local isSecret = _G.issecretvalue
                for k = 1, 200 do
                    -- a secret id is a pair with null, not the end of the list (0.8.1)
                    local raw = rawget(list, k)
                    local secret = type(isSecret) == "function" and isSecret(raw)
                    if not secret and raw == nil then break end
                    local id = not secret and raw or nil
                    if id ~= nil then quests[#quests + 1] = id end
                    listed = true
                    if #pairList < 40 then pairList[#pairList + 1] = "[" .. tagText .. ", " .. (questJson(id) or "null") .. "]" end
                end
            end
            if not listed and #pairList < 40 then
                pairList[#pairList + 1] = "[" .. tagText .. ", " .. (questJson(quest) or "null") .. "]"
            end
        end
        out[#out + 1] = ('{"step": %s, "text": %s, "map": %s, "x": %s, "y": %s, "tags": %s, "quests": %s, "done": %s, "elements": [%s]%s}'):format(
            jsonNumber(n), text and jsonString(text) or "null", map and jsonNumber(map) or "null",
            map and jsonNumber(x / 100 * 65535 + 0.5) or "null", map and jsonNumber(y / 100 * 65535 + 0.5) or "null",
            listJson(tags, STEP_ELEMENTS, tagJson), listJson(quests, 200, questJson, 20 * 201),
            rawField(step, "completed") == true and "true" or "false", concat(pairList, ", "),
            n == index and (', "lines": [' .. concat(lines, ", ") .. "]") or "")
    end
    local name = guideText(rawField(guide, "name"), 200)
    -- Only the list as RXP keeps it: RXP.GetOrphanedQuests would write it anew, and is never called.
    return ('{"source": "RXPGuides", "guide": %s, "steps": [%s], "orphans": %s, "targets": %s}'):format(
        name and jsonString(name) or "null", concat(out, ", "), orphansJson(rawField(rxp, "orphanedList")),
        targetsJson(rxp))
end

-- A whole amount that is not negative, or `null`, for the JSON.
local function jsonAmount(v, whole)
    if not finite(v) or v < 0 or (whole and v ~= floor(v)) then return "null" end
    return jsonNumber(v)
end

-- Object 9: the journey the route addon has planned. It is asked through that addon's public
-- interface, ShortestPathForever.API.Journey, which only reads and gives new tables (seen
-- 14 Nov 2026: a goal of map 1415 with x and y as fractions of the map, one leg "walk" of
-- 40 s, owner "RestedXP"). No other function of that addon is called: none that plans, steers
-- or cancels a journey. "null": no such addon, no journey, a plan not ready, or a failure.
-- The interface gives no place for a leg, and none is taken from the addon's inner tables.
local LEGS = 20     -- the legs sent; `legCount` says how many there are
local SCAN = 200    -- the legs counted
do
-- An amount: a whole number of 0 or more (the floor of it), nil when it is no amount (as jsonAmount).
local function amount(v, whole)
    if not finite(v) or v < 0 or (whole and v ~= floor(v)) then return nil end
    return floor(v)
end
-- The journey as read, kept in place a build (#175); `routeRead` fills it and says false for "null".
local R = { mode = {}, seconds = {}, text = {} }
local function routeRead()
    local journey = rawField(rawField(rawget(_G, "ShortestPathForever"), "API"), "Journey")
    if type(journey) ~= "function" then return false end
    local ok, j = pcall(journey)
    j = ok and plain(j)
    local goal = rawField(j, "goal")
    local map, x, y = rawField(goal, "map"), rawField(goal, "x"), rawField(goal, "y")
    if not finite(map) or not finite(x) or not finite(y) or map < 0 or map > 65535 or x < 0 or x > 1 or y < 0 or y > 1 then
        return false
    end
    -- The legs are counted up to SCAN; with more, how many there are is not known (nil).
    local legs, n, count, isSecret = rawField(j, "legs"), 0, 0, _G.issecretvalue
    while usable(legs) and count <= SCAN do
        local leg = rawget(legs, count + 1)
        -- asked whether it is secret before anything else is done with it, a comparison included
        local secret = type(isSecret) == "function" and isSecret(leg)
        if not secret and leg == nil then break end
        count = count + 1
        if not secret and usable(leg) and count <= LEGS then
            local mode = rawField(leg, "mode")
            if type(mode) ~= "string" or #mode > 24 or not mode:match("^%a+$") then mode = nil end
            n = n + 1
            R.mode[n], R.seconds[n], R.text[n] = mode or false, amount(rawField(leg, "seconds")) or false,
                guideText(rawField(leg, "text"), 120) or false
        end
    end
    R.n, R.owner, R.map, R.x, R.y = n, guideText(rawField(j, "owner"), 60), floor(map), floor(x * 65535 + 0.5), floor(y * 65535 + 0.5)
    R.title, R.left, R.index = guideText(rawField(goal, "title"), 200), amount(rawField(j, "secondsLeft")), amount(rawField(j, "index"), true)
    R.guided, R.legCount = rawField(j, "guided") == true, count <= SCAN and count or nil
    return true
end

-- Object 9 in binary (docs/specs/232.md, part E; the shape is reader/hellolink-format/src/objects.rs):
-- null as one byte 0; else 1, then the record of its eight fields, all present, a null as an Opt.
local function routeBin(b)
    local B = ns.Strip2.bin
    if not routeRead() then b[1] = 0 return 1 end
    b[1], b[2] = 1, 255
    local at = B.text(b, 2, "ShortestPathForever")
    at = B.optText(b, at, R.owner)
    b[at + 1] = 15                                    -- the goal: map, x, y, title
    at = B.svar(b, at + 1, R.map)
    at = B.svar(b, at, R.x)
    at = B.svar(b, at, R.y)
    at = B.optText(b, at, R.title)
    at = B.optInt(b, at, R.left)
    at = B.optInt(b, at, R.index)
    b[at + 1] = R.guided and 1 or 0
    at = B.optInt(b, at + 1, R.legCount)
    at = B.uvar(b, at, R.n)
    for i = 1, R.n do
        b[at + 1] = 7                                 -- a leg: mode, seconds, text
        at = B.optText(b, at + 1, R.mode[i] or nil)
        at = B.optInt(b, at, R.seconds[i] or nil)
        at = B.optText(b, at, R.text[i] or nil)
    end
    return at
end
ns.Strip2.routeBin = routeBin
end

-- Object 12: the fight baseline (docs/specs/93.md, section 4). HelloForever leaves the last
-- counted fight in the plain global HelloForeverBaseline, which is not saved, so a reload
-- empties it. It is read with rawget; no code of that addon is called. "null": no such table
-- (no HelloForever, no counted fight yet this session, or after /hello baseline reset), or a
-- table that is not as the spec has it.
local BASELINE_MIN, BASELINE_KEEP = 3, 10   -- earlier fights before a usual value; at most kept

local function whole(v, low, high)
    return finite(v) and v >= low and v <= high and v == floor(v)
end

do
-- A rounded amount: the whole number nearest it; false for nil (null); nil when it is no amount
-- (`finite` holds it under 2^31, so both formats say the same).
local function rounded(v)
    if v == nil then return false end
    if not finite(v) or v < 0 then return nil end
    return floor(v + 0.5)
end

-- `[this fight, usual, how many earlier fights know it]` (for `died`: a yes-or-no, then how
-- many died) into `t3` (has1, v1, has2, v2, n), or nil when the triple is not as the spec has it.
-- The middle is null under 3.
local function tripleRead(t, died, t3)
    if not usable(t) then return nil end
    local this, usual, n = rawField(t, 1), rawField(t, 2), rawField(t, 3)
    if not whole(n, 0, BASELINE_KEEP) then return nil end
    -- Every value is checked first; only then is the middle left out under 3 (review of #110).
    if died then
        if this ~= nil and type(this) ~= "boolean" then return nil end
        if usual ~= nil and not whole(usual, 0, n) then return nil end
        t3.has1, t3.v1, t3.has2, t3.v2 = this ~= nil, this, usual ~= nil, usual
    else
        local a, b = rounded(this), rounded(usual)
        if a == nil or b == nil then return nil end
        t3.has1, t3.v1, t3.has2, t3.v2 = a ~= false, a, b ~= false, b
    end
    if n < BASELINE_MIN then t3.has2 = false end
    t3.n = n
    return true
end

-- The baseline as read, kept in place a build (#175); `baselineRead` says false for "null".
local K = { "dur", "dps", "taken", "died" }
local Bt = { triples = { {}, {}, {}, {} } }
local function baselineRead()
    local b = rawget(_G, "HelloForeverBaseline")
    if not usable(b) then return false end
    local fight, rev, counted = rawField(b, "fight"), rawField(b, "rev"), rawField(b, "counted")
    if type(fight) ~= "string" or #fight > 64 or not fight:match("^[%w%-]+$") or not whole(rev, 1, 2147483647) then
        return false
    end
    Bt.fight, Bt.rev, Bt.counted = fight, rev, false
    if counted == false then return true end
    local id, level = rawField(b, "id"), rawField(b, "level")
    if counted ~= true or not whole(id, 1, 999999999) or not whole(level, 1, 255) then return false end
    for i, k in ipairs(K) do
        if not tripleRead(rawField(b, k), k == "died", Bt.triples[i]) then return false end
    end
    Bt.counted, Bt.id, Bt.level, Bt.name = true, id, level, guideText(rawField(b, "name"), 200)
    return true
end

-- Object 12 in binary (docs/specs/232.md, part E; the shape is reader/hellolink-format/src/objects.rs):
-- null as one byte 0; else 1, then the record: an uncounted fight has its first three fields only,
-- a counted one all ten (two presence bytes); each triple a tuple of Opt, Opt and the count.
ns.Strip2.baselineBin = function(b)
    local B = ns.Strip2.bin
    if not baselineRead() then b[1] = 0 return 1 end
    b[1], b[2], b[3] = 1, Bt.counted and 255 or 7, Bt.counted and 3 or 0
    local at = B.text(b, 3, Bt.fight)
    at = B.svar(b, at, Bt.rev)
    b[at + 1] = Bt.counted and 1 or 0
    at = at + 1
    if not Bt.counted then return at end
    at = B.svar(b, at, Bt.id)
    at = B.svar(b, at, Bt.level)
    at = B.optText(b, at, Bt.name)
    for i = 1, 4 do
        local t = Bt.triples[i]
        if not t.has1 then
            b[at + 1] = 0
            at = at + 1
        elseif i == 4 then                            -- died: a yes-or-no
            b[at + 1], b[at + 2] = 1, t.v1 and 1 or 0
            at = at + 2
        else
            b[at + 1] = 1
            at = B.svar(b, at + 1, t.v1)
        end
        at = B.optInt(b, at, t.has2 and t.v2 or nil)
        at = B.svar(b, at, t.n)
    end
    return at
end
end

-- Object 13: the acknowledgement of the assistant's way in (docs/specs/115.md, section 6): what
-- the game took from the companion, and its last question. From HelloForever's plain table
-- (read with rawget; no code of it is called) and HelloLinkAssist (Assist.lua). "null" when
-- HelloForever's table is absent or not as the spec has it, or its assistant is off.
do
-- The acknowledgement as read, kept in place a build (#175); `assistRead` says false for "null".
local A = {}
local function assistRead()
    local hf = rawget(_G, "HelloForeverAssist")
    if not usable(hf) or rawField(hf, "on") ~= true then return false end
    local lang, shown, ask = rawField(hf, "lang"), rawField(hf, "shown"), rawField(hf, "ask")
    if type(lang) ~= "string" or not lang:match("^[%a%-]+$") or #lang > 8 then return false end
    if shown ~= nil and (type(shown) ~= "string" or #shown > 28 or not shown:match("^[%w%-:]+$")) then return false end
    A.askN = nil
    if ask ~= nil then
        if not usable(ask) then return false end
        local n, topic, t = rawField(ask, "n"), rawField(ask, "topic"), rawField(ask, "t")
        if not whole(n, 1, 65535) or type(topic) ~= "string" or #topic > 24 or not topic:match("^[%a%-]+$")
            or not whole(t, 0, 2 ^ 53) then return false end
        A.askN, A.topic, A.t = n, topic, t
    end
    local st = ns.AssistState or {}
    A.lang, A.shown, A.seq, A.re, A.left = lang, shown, st.seq, st.re, st.left
    A.taken, A.refused = st.taken or 0, st.refused or 0
    return true
end
-- Object 13 in binary (docs/specs/232.md, part E; the shape is reader/hellolink-format/src/objects.rs):
-- null as one byte 0; else 1, then the record of its nine fields (two presence bytes), all present.
local function whole0(v) return v and floor(v) end
ns.Strip2.assistBin = function(b)
    local B = ns.Strip2.bin
    if not assistRead() then b[1] = 0 return 1 end
    b[1], b[2], b[3], b[4] = 1, 255, 1, 1             -- present; fields 1 to 8, field 9; on: true
    local at = B.text(b, 4, A.lang)
    at = B.optInt(b, at, whole0(A.seq))
    at = B.optInt(b, at, whole0(A.re))
    if A.askN then
        b[at + 1], b[at + 2] = 1, 7                   -- ask there: n, topic, t
        at = B.svar(b, at + 2, floor(A.askN))
        at = B.text(b, at, A.topic)
        at = B.svar(b, at, floor(A.t))
    else
        at = at + 1
        b[at] = 0
    end
    at = B.optInt(b, at, whole0(A.left))
    at = B.svar(b, at, floor(A.taken))
    at = B.svar(b, at, floor(A.refused))
    return B.optText(b, at, A.shown)
end
end

-- Object 8: the rested XP. The client gives nothing when there is none (seen 13 Nov 2026).
-- A value that is no amount (negative, NaN, infinite) is "cannot be read", not 0.
do
-- The rested XP as a whole number, or nil when it cannot be read.
local function restRead()
    local ok, rested = read("GetXPExhaustion")
    if not ok or (rested ~= nil and (not finite(rested) or rested < 0)) then return nil end
    return floor(rested or 0)
end
-- Object 8 in binary: the record of its one field (docs/specs/232.md, part E)
ns.Strip2.restBin = function(b)
    local rested = restRead()
    if not rested then return nil end
    b[1] = 1
    return ns.Strip2.bin.svar(b, 1, rested)
end
end

-- Object 18: the hearthstone (#180): where it is bound and when it is ready. `readyAt` is the
-- end of its cooldown in the client's time() (the fast block's clock), worked out once for each
-- cooldown start: a countdown would be a new version every second, a fixed end is not. A
-- cooldown of 1.5 s or less is the global cooldown, not the hearthstone's. Not seen in the
-- game (18 Nov 2026): whether this client answers these calls, or keeps them secret. A failed,
-- empty or secret count or cooldown: nil; a bind that cannot be read is null.
local HEARTH = 6948
local hearthAt = { start = nil, endsAt = nil, readyAt = 0 }
local function either(a, b)
    if type(lookup(a)) == "function" then return a end
    return b
end
local function hearthText()
    local okCount, count = read(either("C_Item.GetItemCount", "GetItemCount"), HEARTH)
    count = okCount and num(count)       -- no answer is not "none in the bags"
    if not count or not finite(count) then return nil end
    if count < 1 then return "null" end
    local okCd, cd = readAll(either("C_Container.GetItemCooldown", "GetItemCooldown"), HEARTH)
    local start, duration = okCd and num(cd[1]), okCd and num(cd[2])
    if not start or not duration or not finite(start) or not finite(duration) then return nil end
    -- The same start is the same cooldown: its end is the one taken at its start, whatever
    -- duration is told since, even 1.5 s. Only another start is looked at again.
    if start <= 0 or start ~= hearthAt.start then
        if duration <= 1.5 or start <= 0 then   -- no cooldown, or the global one
            hearthAt.start, hearthAt.endsAt, hearthAt.readyAt = nil, nil, 0
        else                                -- a new cooldown: its end is taken once, as told now
            local nowTime = num(get("time"))
            if not nowTime then return nil end
            hearthAt.start, hearthAt.endsAt = start, start + duration
            hearthAt.readyAt = floor(nowTime + (start + duration - clock()) + 0.5)
        end
    end
    if hearthAt.endsAt and hearthAt.endsAt <= clock() then hearthAt.readyAt = 0 end
    local bind = guideText(get("GetBindLocation"), 200)
    return ('{"bind": %s, "item": %d, "readyAt": %s}'):format(bind and jsonString(bind) or "null", HEARTH,
        jsonNumber(hearthAt.readyAt))
end

-- Object 10: which character is in the game: the first name and the realm's display name,
-- which make the key of HelloForever's saved data (seen 14 Nov 2026; the client's own folders
-- of saved files have other names).
-- The name and the realm as object 10 sends them; nil when either cannot be read.
local function whoNames()
    -- Since 20 Nov 2026 this client gives "" for the realm (GetRealmName, GetNormalizedRealmName,
    -- GetPlayerInfoByGUID; seen 22 Nov). An empty realm is the client's answer, not a failed read:
    -- HelloLink's keys (seen, looks) are the GUID from 1.18.0; "Name-" only while the client gives
    -- no GUID (docs/SCHEMA.md, Character key).
    local name, raw = guideText(get("UnitName", "player"), 60), get("GetRealmName")
    local realm = raw == "" and "" or guideText(raw, 60)
    if not name or not realm then return nil end
    return name, realm
end

-- The player's GUID ("Player-<server id>-<hex>"), or nil (spec 276, step 2). The key of `seen` and
-- `looks` (HelloLink 1.18.0), and of `fullNames` (0.8.1): two characters can share a first name.
function ns.MyGuid()
    local g = get("UnitGUID", "player")
    if type(g) == "string" and g:match("^Player%-%d+%-%x+$") then return g end
    return nil
end

-- The realm HelloForever saved for this character before the client stopped giving one (20 Nov 2026;
-- spec 276): the realm part of the "<name>-<realm>" key of the HelloForever record that holds this
-- GUID (HelloForever 0.19.0), whatever the name (a renamed character). The split "<name>-" record has
-- no realm part, so it never counts. nil when HelloForever has none
-- (HelloLink 1.19.0, object 10's realmSaved).
function ns.SavedRealm(guid)
    local hf = rawget(_G, "HelloForeverDB")
    local chars = type(hf) == "table" and rawget(hf, "characters")
    if not guid or type(chars) ~= "table" then return nil end
    for key, rec in pairs(chars) do
        -- any "<name>-<realm>" key: a renamed character keeps its old record (review of #285); a
        -- name has no hyphen, and a GUID key ("Player-...") is no name key
        local realm = type(rec) == "table" and rawget(rec, "guid") == guid and type(key) == "string"
            and not key:match("^Player%-") and key:match("^[^-]+%-(.+)$")
        if realm then return guideText(realm, 60) end
    end
    return nil
end

-- The full name the player's own loot gave (0.8.1), or nil. Kept under the player's GUID: two
-- characters can share a first name and a realm. Only while its first word is still `name`.
function ns.SavedFullName(name)
    local me = ns.MyGuid()   -- a GUID of "" or of no player's form is no key (#201)
    local saved = type(me) == "string" and type(db.fullNames) == "table" and db.fullNames[me]
    local full = type(saved) == "table" and saved.source == "loot" and guideText(saved.fullName, 60)
    if full and full:match("^(%S+)%s+%S") == name then return full end
    return nil
end

-- The bought talent nodes (HelloLink 2.4.0, for the local program's talent-aware gear score: a
-- node's own effect, such as Careful Aim's attack power from Intellect, is not in a tab's points):
-- each `[spell, rank, most]`, by spell id, as HelloForever's snapshot reads them (C_Traits' tree
-- nodes; an entry's definition gives the spell; seen in its saved data: 10 and 11 nodes whose
-- ranks add up to the points spent). The safety net builds object 10 every 30 s, and a read is a
-- hundred calls: the nodes are read again only after a talent event (`ns.talentsChanged`) or when
-- `key` (the config and the tabs' points) changes. "null" when a read fails or is secret, or when
-- the ranks do not add up to `spent`. A field of `ns`: the main chunk has no local to spare.
function ns.TalentNodes(config, tree, spent, key)
    local kept = ns.nodesKept
    if kept and kept.key == key and not ns.talentsChanged then return kept.text end
    ns.talentsChanged = false
    local text, list, sum = "null", {}, 0
    local okIds, ids = read("C_Traits.GetTreeNodes", tree)
    local good = okIds and usable(ids)
    for i = 1, good and min(#ids, 400) or 0 do
        local okId, id = field(ids, i)
        local okInfo, info = false, nil
        if okId and finite(id) then okInfo, info = read("C_Traits.GetNodeInfo", config, id) end
        local okActive, active = field(info, "activeRank")
        local okBought, bought = field(info, "ranksPurchased")
        local rank = okActive and finite(active) and active or okBought and finite(bought) and bought or nil
        if not okInfo or not okActive or not okBought or not rank then good = false break end
        if rank > 0 then
            -- a value the client keeps secret fails the nodes; only a value that is nil falls back
            -- (the first entry for no active one, the spell for no override; review of 2.4.0)
            local okMost, most = field(info, "maxRanks")
            local okEntry, entry = field(info, "activeEntry")
            local okEntryId, entryId = true, nil
            if entry ~= nil then okEntryId, entryId = field(entry, "entryID") end
            if okEntry and entry == nil then   -- no active entry: the first; an active one without an id fails
                local okFirsts, firsts = field(info, "entryIDs")
                okEntryId, entryId = false, nil
                if okFirsts then okEntryId, entryId = field(firsts, 1) end
            end
            local okDef, def = false, nil
            if okEntry and okEntryId and finite(entryId) then
                local okEi, ei = read("C_Traits.GetEntryInfo", config, entryId)
                local okDefId, defId = field(ei, "definitionID")
                if okEi and okDefId and finite(defId) then okDef, def = read("C_Traits.GetDefinitionInfo", defId) end
            end
            local okOver, over = field(def, "overriddenSpellID")
            local okSpell, spell = field(def, "spellID")
            spell = okOver and okSpell and (finite(over) and over or over == nil and finite(spell) and spell) or nil
            if not (okMost and finite(most) and okDef and spell) then good = false break end
            list[#list + 1], sum = { spell, rank, most }, sum + rank
        end
    end
    if good and sum == spent and #list <= 80 then
        table.sort(list, function(a, b) return a[1] < b[1] end)
        for i, n in ipairs(list) do list[i] = ("[%s, %s, %s]"):format(jsonNumber(n[1]), jsonNumber(n[2]), jsonNumber(n[3])) end
        text = "[" .. concat(list, ", ") .. "]"
    end
    -- a null is not kept: a read that failed once is tried again at the next build (review of 2.4.0)
    ns.nodesKept = text ~= "null" and { key = key, text = text } or nil
    return text
end

-- `config, tree`: the active spec group's combat config and its talent tree, or nil when a read fails or is secret.
-- When the group cannot be read, the active config, not group 1 (a second spec would give the first one's points;
-- review of #323). Objects 10 and 35 read their config and tree here.
function ns.TalentTree()
    local okGroup, group = read("C_SpecializationInfo.GetActiveSpecGroup")
    local ok, config = false, nil
    if okGroup and finite(group) then ok, config = read("C_SpecializationInfo.GetCombatConfigIDForSpecGroup", group) end
    if not ok or not finite(config) then ok, config = read("C_ClassTalents.GetActiveConfigID") end
    if not ok or not finite(config) then return nil end
    local okInfo, info = read("C_Traits.GetConfigInfo", config)
    local okTrees, trees = field(info, "treeIDs")
    local okTree, tree = field(trees, 1)
    if not okInfo or not okTrees or not okTree or not finite(tree) then return nil end
    return config, tree
end

-- Object 35's helpers in a block of their own: the main chunk has no local to spare.
do
-- A number of the client's or "null" for nil; `false` when the value is there and is no finite number.
local function treeNumber(v)
    if v == nil then return "null" end
    return finite(v) and jsonNumber(v) or false
end

-- The ids of a list of the client's (a node's or an entry's `conditionIDs`) into `cs`, once each, and each new one into
-- `all` (`all.seen` holds them). False when the list or an id cannot be read.
local function treeConds(list, cs, all)
    if not usable(list) then return false end
    for i = 1, min(#list, 8) do
        local ok, id = field(list, i)
        if not ok or not finite(id) then return false end
        if not cs.seen[id] then cs.seen[id], cs[#cs + 1] = true, jsonNumber(id) end
        if not all.seen[id] and #all < 100 then all.seen[id], all[#all + 1] = true, id end
    end
    return true
end

-- The text of one node of the tree (object 35, below), or nil when a read fails or is secret: `[node, tab, x, y, most,
-- [spell of each entry], [[target, edge type] of each edge out], [condition ids of the node and its entries]]`.
local function treeNode(config, id, tabOf, all)
    local okN, n = read("C_Traits.GetNodeInfo", config, id)
    local okX, x = field(n, "posX")
    local okY, y = field(n, "posY")
    local okMost, most = field(n, "maxRanks")
    local okGroups, groups = field(n, "groupIDs")
    local okEdges, edges = field(n, "visibleEdges")
    local okConds, conds = field(n, "conditionIDs")
    local okEntries, entries = field(n, "entryIDs")
    if not (okN and okX and finite(x) and okY and finite(y) and okMost and finite(most) and okGroups and usable(groups)
        and okEdges and usable(edges) and okEntries and usable(entries) and okConds) then return nil end
    local tab = 0   -- 0: in no tab the tree shows
    for g = 1, min(#groups, 8) do
        local okG, gid = field(groups, g)
        if not okG then return nil end
        if tabOf[gid] then tab = tabOf[gid] break end
    end
    local cs = { seen = {} }
    if not treeConds(conds, cs, all) then return nil end
    local spells = {}
    for e = 1, min(#entries, 4) do
        local okE, eid = field(entries, e)
        local okEi, ei = false, nil
        if okE and finite(eid) then okEi, ei = read("C_Traits.GetEntryInfo", config, eid) end
        local okDefId, defId = field(ei, "definitionID")
        local okEc, ec = field(ei, "conditionIDs")
        if not (okEi and okDefId and okEc) or not treeConds(ec, cs, all) then return nil end
        local spell = "null"   -- no definition (a sub-tree's choice): no spell
        if defId ~= nil then
            local okDef, def = false, nil
            if finite(defId) then okDef, def = read("C_Traits.GetDefinitionInfo", defId) end
            local okOver, over = field(def, "overriddenSpellID")
            local okSpell, s = field(def, "spellID")
            if not (okDef and okOver and okSpell) then return nil end
            -- the spell as object 10's nodes give it (an override's, else the definition's), so the two join by spell
            spell = treeNumber(over ~= nil and over or s)
            if not spell then return nil end
        end
        spells[e] = spell
    end
    local to = {}
    for k = 1, min(#edges, 8) do
        local okEd, ed = field(edges, k)
        local okT, target = field(ed, "targetNode")
        local okTy, ty = field(ed, "type")
        if not (okEd and okT and finite(target) and okTy and finite(ty)) then return nil end
        to[k] = ("[%s, %s]"):format(jsonNumber(target), jsonNumber(ty))
    end
    return ("[%s, %s, %s, %s, %s, [%s], [%s], [%s]]"):format(jsonNumber(id), jsonNumber(tab), jsonNumber(x), jsonNumber(y),
        jsonNumber(most), concat(spells, ", "), concat(to, ", "), concat(cs, ", "))
end

-- Object 35, the talent tree's shape (HelloLink 0.23.1.23, for the local program's talent advice): every node of the
-- class's tree, bought or not, as this client's C_Traits gives it, with the tabs, the conditions the nodes name and the
-- tree's gates. The calls and fields are those of the client's API documentation and its Camelot talent frame (the
-- forever-branch UI source mirror `Ketho/wow-ui-source-forever` at 28a0b34, "1.60.1 (71427)"); the ranks bought are
-- object 10's (`nodes`, by spell). The shape changes only with the client's data, at a patch, which needs a new UI
-- session: so it is read once for each tree in a UI session (some 250 calls), not again at the 30 s safety net or a
-- talent event. "null" when a read fails or is secret, or the tree has more than 200 nodes; a null is not kept.
-- Object 35 is absent (no directory entry, no chunks) until its first whole read in this UI session, as objects 31 to
-- 33: in that read's frame the head does not yet hold its 3 directory bytes. The read is kept; at the next frame
-- `treeHead` takes the 3 bytes, lays the row out again and marks object 35, which is then built from the kept text.
-- After that, a read that fails gives "null" with the object present.
local function treeRead(config, tree)
    -- the tree's gates first: one call, so a client without GetTreeInfo costs no node reads
    local okInfo, info = read("C_Traits.GetTreeInfo", config, tree)
    local okGates, gates = field(info, "gates")
    if not okInfo or not okGates or not usable(gates) then return "null" end
    local gateList, gateConds = {}, {}
    for i = 1, min(#gates, 20) do
        local okG, g = field(gates, i)
        local okTop, top = field(g, "topLeftNodeID")
        local okCond, cond = field(g, "conditionID")
        if not (okG and okTop and finite(top) and okCond and finite(cond)) then return "null" end
        gateList[i], gateConds[i] = ("[%s, %s]"):format(jsonNumber(top), jsonNumber(cond)), cond
    end
    local okShown, shown = read("C_Traits.GetGroupDisplayInfoByTreeID", tree)
    if not okShown or not usable(shown) then return "null" end
    local tabs, tabOf, groupIds = {}, {}, {}
    for i = 1, min(#shown, 8) do
        local okRow, row = field(shown, i)
        local okId, gid = field(row, "groupID")
        local okName, name = field(row, "displayName")
        if not okRow or not okId or not finite(gid) or not okName then return "null" end
        name = guideText(name, 40)
        tabs[i], tabOf[gid], groupIds[i] = { gid, name and jsonString(name) or "null", "null" }, i, gid
    end
    -- each tab's currency, where the client gives one: it leaves out a group with nothing spent (seen in object 10)
    if #groupIds > 0 then
        local okSpent, spent = read("C_Traits.GetGroupCurrencyInfo", config, groupIds)
        if not okSpent or not usable(spent) then return "null" end
        for i = 1, min(#spent, 8) do
            local okRow, row = field(spent, i)
            local okId, gid = field(row, "traitNodeGroupID")
            local okInfos, infos = field(row, "currencyInfos")
            local okFirst, first = field(infos, 1)
            local okCur, cur = field(first, "traitCurrencyID")
            if not (okRow and okId and okInfos and okFirst and okCur) then return "null" end
            cur = treeNumber(cur)
            if not cur then return "null" end
            if tabOf[gid] then tabs[tabOf[gid]][3] = cur end
        end
    end
    for i, t in ipairs(tabs) do tabs[i] = "[" .. concat(t, ", ") .. "]" end
    local okIds, ids = read("C_Traits.GetTreeNodes", tree)
    if not okIds or not usable(ids) or #ids > 200 then return "null" end
    local all, nodes = { seen = {} }, {}
    for i = 1, #ids do
        local okId, id = field(ids, i)
        nodes[i] = okId and finite(id) and treeNode(config, id, tabOf, all)
        if not nodes[i] then return "null" end
    end
    for _, cond in ipairs(gateConds) do   -- the gates' conditions after the nodes'
        if not all.seen[cond] and #all < 100 then all.seen[cond], all[#all + 1] = true, cond end
    end
    local conds = {}
    for i, cid in ipairs(all) do
        local okC, c = read("C_Traits.GetConditionInfo", config, cid)
        local okType, ty = field(c, "type")
        local okCur, cur = field(c, "traitCurrencyID")
        local okSpent, spent = field(c, "spentAmountRequired")
        local okLevel, level = field(c, "playerLevel")
        local okGate, gate = field(c, "isGate")
        if not (okC and okType and okCur and okSpent and okLevel and okGate) or type(gate) ~= "boolean" then return "null" end
        ty, cur, spent, level = treeNumber(ty), treeNumber(cur), treeNumber(spent), treeNumber(level)
        if not (ty and ty ~= "null" and cur and spent and level) then return "null" end
        conds[i] = ("[%s, %s, %s, %s, %s, %s]"):format(jsonNumber(cid), ty, cur, spent, level, gate and "true" or "false")
    end
    return ('{"tree": %s, "tabs": [%s], "nodes": [%s], "conds": [%s], "gates": [%s]}'):format(jsonNumber(tree),
        concat(tabs, ", "), concat(nodes, ", "), concat(conds, ", "), concat(gateList, ", "))
end

-- The text and the key for object 35's build: key false keeps it absent (refresh: no change from its first key)
function ns.Strip2.treeText()
    local S2 = ns.Strip2
    local absent = nil
    if not S2.treeHeaded then absent = false end
    local config, tree = ns.TalentTree()
    if not config then return "null", absent end
    local kept = ns.treeKept
    if not (kept and kept.tree == tree) then
        local text = treeRead(config, tree)
        if text == "null" then return "null", absent end
        kept = { tree = tree, text = text }
        ns.treeKept = kept
    end
    if not S2.treeHeaded then return "null", false end   -- the head takes the 3 bytes first (treeHead)
    return kept.text
end

-- HEAD3 takes object 35's 3 directory bytes once a whole read is kept, as object 31's (S2.castHead): true at that change
function ns.Strip2.treeHead()
    local S2 = ns.Strip2
    if S2.treeHeaded or not ns.treeKept then return false end
    S2.treeHeaded, S2.HEAD3 = true, S2.HEAD3 + 3
    return true
end
end

-- The character's talents (HelloLink 2.2.0, for the local program's gear score; spec 232, part D
-- 5): the points spent and unspent, and the points of each tab (a tree's group: "Beast Mastery",
-- ...), as HelloForever's snapshot reads them on this client (C_SpecializationInfo's combat config,
-- C_Traits' groups; seen in its saved data: a hunter with 30 points at level 39 and 31 at 40, over
-- three tabs, none unspent). The old calls (GetNumTalentTabs) are absent here. "null" when any read
-- fails or is secret, or when the points do not add up to the tabs.
local function talentsJson()
    local config, tree = ns.TalentTree()
    if not config then return "null" end
    local okShown, shown = read("C_Traits.GetGroupDisplayInfoByTreeID", tree)
    if not okShown or not usable(shown) then return "null" end
    local tabs, ids, at = {}, {}, {}
    for i = 1, min(#shown, 8) do
        local okRow, row = field(shown, i)
        local okId, id = field(row, "groupID")
        local okName, tabName = field(row, "displayName")
        if not okRow or not okId or not finite(id) or not okName then return "null" end
        tabs[i], ids[i], at[id] = { name = guideText(tabName, 40), points = 0 }, id, i
    end
    if #ids > 0 then
        local okSpent, spent = read("C_Traits.GetGroupCurrencyInfo", config, ids)
        if not okSpent or not usable(spent) then return "null" end
        for i = 1, #spent do   -- a group with nothing spent is left out by the client
            local okRow, row = field(spent, i)
            local okId, id = field(row, "traitNodeGroupID")
            local okInfos, infos = field(row, "currencyInfos")
            local okFirst, first = field(infos, 1)
            local okPoints, points = field(first, "spent")
            if not (okRow and okId and okInfos and okFirst and okPoints) or not finite(points) then return "null" end
            -- points in a group the tabs do not show: the tabs would not add up (review of #323)
            if not at[id] and points > 0 then return "null" end
            if at[id] then tabs[at[id]].points = points end
        end
    end
    local okTotal, total = read("C_Traits.GetTreeCurrencyInfo", config, tree, false)
    local okCur, cur = field(total, 1)
    local okSum, sum = field(cur, "spent")
    local okLeft, left = field(cur, "quantity")
    if not okTotal or not okCur or not okSum or not okLeft or not finite(sum) or not finite(left) then return "null" end
    -- the tabs add up to the points spent, or the answer is incomplete (review of #323, round 2)
    local tabsSum = 0
    for _, tab in ipairs(tabs) do tabsSum = tabsSum + tab.points end
    if tabsSum ~= sum then return "null" end
    local list, key = {}, { config }
    for i, tab in ipairs(tabs) do
        list[i] = ('{"name": %s, "points": %s}'):format(tab.name and jsonString(tab.name) or "null", jsonNumber(tab.points))
        key[i + 1] = tab.points
    end
    return ('{"spent": %s, "unspent": %s, "tabs": [%s], "nodes": %s}'):format(jsonNumber(sum), jsonNumber(left),
        concat(list, ", "), ns.TalentNodes(config, tree, sum, concat(key, " ")))
end

-- Object 10's spellbook (2.6.0, spec 232 part D item 5), read with the getters HelloLink 2.5.1's probe
-- saw answer (plan/05, the 2.5.1 box). In object 10, not an object of their own: each object costs 3
-- bytes of every frame's directory, and the character's object changes seldom. The professions are
-- object 6's already (skill lines with their ranks). "null" when a read fails, raises or is secret, and
-- in object 10's lighter form, when the whole would not fit the row (review of #340). Read again only
-- after a spell event (`ns.bookChanged`): object 10 is built every 30 s by the safety net, and the book
-- is about a hundred calls. A null is not kept. Not main-chunk locals (that chunk is at 200).
ns.bookChanged = true
ns.Strip2.spellsJson = function()
    local okN, n = read("C_SpellBook.GetNumSpellBookSkillLines")
    if not okN or not finite(n) or n < 0 or n > 20 then return "null" end
    local bank = lookup("Enum.SpellBookSpellBank.Player")
    if not finite(bank) then bank = 0 end   -- the probe asked bank 0 and it answered (23 Nov 2026)
    local lines = {}
    for l = 1, n do
        local okL, info = read("C_SpellBook.GetSpellBookSkillLineInfo", l)
        if not okL or not usable(info) then return "null" end
        local okName, name = field(info, "name")
        local okOff, off = field(info, "itemIndexOffset")
        local okCount, count = field(info, "numSpellBookItems")
        if not (okName and okOff and okCount) or not finite(off) or off < 0 or not finite(count) or count < 0 or count > 300 then
            return "null"
        end
        local items = {}
        for i = off + 1, off + count do
            local okI, item = read("C_SpellBook.GetSpellBookItemInfo", i, bank)
            if not okI or not usable(item) then return "null" end
            local okS, spell = field(item, "spellID")
            local okT, kind = field(item, "itemType")
            local okP, passive = field(item, "isPassive")
            if not (okS and okT and okP) or (spell ~= nil and not finite(spell)) or not finite(kind) then return "null" end
            items[#items + 1] = ("[%s, %s, %s]"):format(spell and jsonNumber(spell) or "null", jsonNumber(kind), passive == true and "true" or "false")
        end
        lines[l] = ("[%s, [%s]]"):format(guideText(name, 60) and jsonString(name) or "null", concat(items, ", "))
    end
    return "[" .. concat(lines, ", ") .. "]"
end
ns.Strip2.bookJson = function()
    local kept = ns.bookKept
    if kept and not ns.bookChanged then return kept end
    ns.bookChanged, ns.bookKept = false, nil   -- a read that fails must not leave the old book (review of #340)
    local ok, spells = pcall(ns.Strip2.spellsJson)
    spells = ok and spells or "null"
    if spells ~= "null" then ns.bookKept = spells end
    return spells
end

local function whoText(_, lite)   -- lite: without the spellbook, when the whole does not fit (2.6.0)
    local name, realm = whoNames()
    if not name then return nil end
    -- The class and the race as the client's file names ("HUNTER", "NightElf"): the second value
    -- of UnitClass and of UnitRace (#138). null when the client gives none; a failed or secret
    -- read, or a value that is no name, makes the object unreadable.
    local okClass, class = readAll("UnitClass", "player")
    local okRace, race = readAll("UnitRace", "player")
    if not okClass or not okRace then return nil end
    class, race = class[2], race[2]
    if class ~= nil and not guideText(class, 40) or race ~= nil and not guideText(race, 40) then return nil end
    -- The name with the family name, as the player's own loot gave it (0.8.1; kept in the saved data).
    local full = ns.SavedFullName(name)
    -- The GUID (HelloLink 1.18.0): the character's identity, as HelloForever 0.19.0 keeps it.
    local guid = ns.MyGuid()
    -- The realm HelloForever saved for it (1.19.0): "realm" stays the client's own answer.
    local saved = ns.SavedRealm(guid)
    return ('{"name": %s, "realm": %s, "class": %s, "race": %s, "fullName": %s, "fullNameSource": %s, "guid": %s, '
        .. '"realmSaved": %s, "talents": %s%s}'):format(
        jsonString(name), jsonString(realm), class and jsonString(class) or "null", race and jsonString(race) or "null",
        full and jsonString(full) or "null", full and '"loot"' or "null", guid and jsonString(guid) or "null",
        saved and jsonString(saved) or "null", talentsJson(),
        -- the lighter form leaves the key out: object 10 as before 2.6.0, never larger (review of #340, round 2)
        lite and "" or (', "spells": %s'):format(ns.Strip2.bookJson()))
end

-- Object 19: the quests this character has completed (seen 18 Nov 2026: 480 ids in 21 ms), by
-- id. Read only when marked: at login and when a quest is turned in, never on a timer. A failed
-- or secret read, or an id that is no whole number: nil.
local function doneText()
    local ok, ids = read("C_QuestLog.GetAllCompletedQuestIDs")
    if not ok or not usable(ids) then return nil end
    local out = {}
    for i = 1, #ids do
        local okId, id = field(ids, i)
        if not okId or not finite(id) or id < 1 or id ~= floor(id) then return nil end
        out[i] = id
    end
    table.sort(out)
    for i, id in ipairs(out) do out[i] = jsonNumber(id) end
    return ('{"ids": [%s]}'):format(concat(out, ", "))
end

-- Object 20: where the corpse lies, on the player's map, x and y as the fast block's position.
-- "null" when the client gives no place (the player is alive). Not seen while dead (18 Nov 2026).
local function corpseText()
    local okMap, map = read("C_Map.GetBestMapForUnit", "player")
    if not okMap or not finite(map) then return nil end
    local ok, pos = read("C_DeathInfo.GetCorpseMapPosition", map)
    if not ok then return nil end
    if pos == nil then return "null" end
    local okFn, getXY = field(pos, "GetXY")
    if not okFn or type(getXY) ~= "function" then return nil end
    local okXY, xy = gather(pcall(getXY, pos))
    local x, y = okXY and xy[1], okXY and xy[2]
    if not finite(x) or not finite(y) or x < 0 or x > 1 or y < 0 or y > 1 then return nil end
    return ('{"map": %s, "x": %s, "y": %s}'):format(jsonNumber(map), jsonNumber(x * 65535 + 0.5), jsonNumber(y * 65535 + 0.5))
end

-- Object 21: the reputations, in the client's order, headers included (seen 18 Nov 2026:
-- C_Reputation.GetFactionDataByIndex gives factionID, name, reaction, currentStanding,
-- currentReactionThreshold, nextReactionThreshold, isWatched, isHeader). A field the client
-- does not give is null; a failed or secret read makes the object unreadable.
local REP_FIELDS = { { "id", "factionID" }, { "name", "name" }, { "standing", "reaction" }, { "value", "currentStanding" },
    { "min", "currentReactionThreshold" }, { "max", "nextReactionThreshold" }, { "watched", "isWatched" }, { "header", "isHeader" } }
local function repText()
    local okN, n = read("C_Reputation.GetNumFactions")
    if not okN or not finite(n) then return nil end
    local rows = {}
    for i = 1, n do
        local ok, info = read("C_Reputation.GetFactionDataByIndex", i)
        if not ok or not usable(info) then return nil end
        local parts = {}
        for k, f in ipairs(REP_FIELDS) do
            local okField, v = field(info, f[2])
            if not okField then return nil end
            local j
            if f[1] == "name" then
                j = guideText(v, 100) and jsonString(v)
            elseif type(v) == "boolean" then
                j = tostring(v)
            elseif finite(v) then
                j = jsonNumber(v)
            end
            parts[k] = ('"%s": %s'):format(f[1], j or "null")
        end
        rows[#rows + 1] = "{" .. concat(parts, ", ") .. "}"
    end
    return "[" .. concat(rows, ", ") .. "]"
end

-- Object 22: what Auctionator last saw the player's items sell for (the owner approved this
-- feed, 18 Nov 2026). The items are those of the bags (0 to 5), of the bank while it is open, and
-- of the worn gear (slots 0 to 19), each once, by id; then those of the bank and the mail as
-- Syndicator last saw them (object 33's read, #769), as many as fit. Auctionator is asked through its public
-- interface (Auctionator.API.v1) and told once to say when its prices change. "null" without
-- Auctionator; a failed or secret read of the bags, the open bank or the gear: nil.
local ahRegistered = false

-- Adds the item ids of a container to `ids`; false when it cannot be read.
local function itemsOf(bag, ids)
    local okSlots, size = read("C_Container.GetContainerNumSlots", bag)
    if not okSlots or not num(size) then return false end
    for slot = 1, size do
        local okInfo, info = read("C_Container.GetContainerItemInfo", bag, slot)
        if not okInfo then return false end
        if info ~= nil then
            local okId, id = field(info, "itemID")
            if not okId or not num(id) then return false end
            ids[id] = true
        end
    end
    return true
end

local function ahText(o)
    local api = rawField(rawField(rawget(_G, "Auctionator"), "API"), "v1")
    local price, age = rawField(api, "GetAuctionPriceByItemID"), rawField(api, "GetAuctionAgeByItemID")
    if type(price) ~= "function" or type(age) ~= "function" then return "null" end
    if not ahRegistered then
        ahRegistered = true
        local register = rawField(api, "RegisterForDBUpdate")
        if type(register) == "function" then pcall(register, "HelloLink", function() mark(22) end) end
    end
    local ids = {}
    for bag = 0, 5 do
        if not itemsOf(bag, ids) then return nil end
    end
    if bankOpen then
        local bags = bankBags()
        if not bags then return nil end
        for _, bag in ipairs(bags) do
            if not itemsOf(bag, ids) then return nil end
        end
    end
    for slot = 0, 19 do
        local ok, id = read("GetInventoryItemID", "player", slot)
        if not ok or (id ~= nil and not num(id)) then return nil end
        if id then ids[id] = true end
    end
    -- the items of the stored bank and mail (object 33's own read, #769) that are not in the above; none when that
    -- read fails, so that a fault there leaves the prices as they were
    local okStored, stored = pcall(ns.Strip2.storedIds)
    local more   -- no table without stored items: a build then asks for no more memory than before (rule 4)
    if okStored and stored then
        more = {}
        for id in pairs(stored) do
            if not ids[id] then more[#more + 1] = id end
        end
        table.sort(more)
    end
    o.price, o.age, o.ids, o.more = price, age, ids, more
    return ns.Strip2.ahPrices(o, 0)
end

-- Object 22's text, the items of ahText's read priced. `cut` (refresh's lite, 1 to 4): so many quarters of the stored
-- items left out, the highest ids first, until it fits the row's chunks; 4 is the items of the bags, the open bank and
-- the gear alone. ponytail: up to four more pricings and deflates a build while the stock is too large; start at the last
-- build's cut if it costs
function ns.Strip2.ahPrices(o, cut)
    local list = {}
    for id in pairs(o.ids) do list[#list + 1] = id end
    for i = 1, o.more and floor(#o.more * (4 - cut) / 4) or 0 do list[#list + 1] = o.more[i] end
    table.sort(list)
    for i, id in ipairs(list) do
        local okP, p = pcall(o.price, "HelloLink", id)
        local okA, a = pcall(o.age, "HelloLink", id)
        p, a = okP and plain(p), okA and plain(a)
        list[i] = ("[%s, %s, %s]"):format(jsonNumber(id), jsonAmount(p, true), jsonAmount(a, true))
    end
    return ('{"source": "Auctionator", "prices": [%s]}'):format(concat(list, ", "))
end

-- Object 33: the bank and the mail as Syndicator last saw them, also while they are closed (#735,
-- docs/specs/735.md). Read through its public interface only (API/Main.lua): GetCurrentCharacter gives the
-- key, GetByCharacterFullName the record. Each list is [item id, count], summed by id and sorted, as object 4.
-- Absent (key false, no 3 bytes in HEAD3) without Syndicator, as objects 31 and 32 (review of #689); a failed,
-- secret or non-plain read: nil (format 255), never part of the data. Told once to mark 33 (and 22, their prices) on its
-- BagCacheUpdate and MailCacheUpdate for the current character (an event whose registration failed: again at
-- the next build). In ns.Strip2, not main-chunk locals: that chunk
-- is at Lua's 200 locals.
do
    local registered, owner = {}, {}

    -- Syndicator's two read functions, or nil without them.
    local function syndicatorApi()
        local api = rawField(rawget(_G, "Syndicator"), "API")
        local current, byName = rawField(api, "GetCurrentCharacter"), rawField(api, "GetByCharacterFullName")
        if type(current) ~= "function" or type(byName) ~= "function" then return nil end
        return current, byName
    end

    -- Whether the client keeps a value secret: issecretvalue is the only thing that touches it.
    local function secret(v)
        local isSecret = _G.issecretvalue
        return type(isSecret) == "function" and isSecret(v) and true or false
    end

    -- `ok, value`: a field of another add-on's table by rawget (no `__index` runs); not ok when it is secret.
    local function rawRead(t, key)
        local v = rawget(t, key)
        if secret(v) then return false end
        return true, v
    end

    -- Adds a list of Syndicator's slots ({itemID, itemCount, ...}) to `sums`. Only `{}` is an empty slot, as
    -- Syndicator writes it (Tracking/BagCache.lua, `bag[slotID] = {}`). False for a list or slot that is no table,
    -- an id or count that is secret or no finite number, or a slot with fields but no item id.
    local function addSlots(slots, sums)
        if not usable(slots) then return false end
        for _, slot in next, slots do
            if not usable(slot) then return false end
            local okId, id = rawRead(slot, "itemID")
            local okCount, count = rawRead(slot, "itemCount")
            if not okId or not okCount then return false end
            if id ~= nil or next(slot) ~= nil then
                if not finite(id) or not finite(count) then return false end
                sums[id] = (sums[id] or 0) + count
            end
        end
        return true
    end

    -- The sums as [[id, count], ...], sorted by id; "null" for none kept.
    local function sumsJson(sums)
        if not sums then return "null" end
        local ids = {}
        for id in pairs(sums) do ids[#ids + 1] = id end
        table.sort(ids)
        for i, id in ipairs(ids) do ids[i] = ("[%s, %s]"):format(jsonNumber(id), jsonNumber(sums[id])) end
        return "[" .. concat(ids, ", ") .. "]"
    end

    -- `ok, sums`: the bank of a record: bankTabs[i].slots when any tab has a slot, else `bank`'s bags; no sums with neither.
    local function storedBank(record)
        local okTabs, tabs = rawRead(record, "bankTabs")
        local okBags, bags = rawRead(record, "bank")
        if not okTabs or not okBags or (tabs ~= nil and not usable(tabs)) or (bags ~= nil and not usable(bags)) then
            return false
        end
        local lists = {}
        for _, tab in next, tabs or {} do
            if not usable(tab) then return false end
            local okSlots, slots = rawRead(tab, "slots")
            if not okSlots or (slots ~= nil and not usable(slots)) then return false end
            if slots and next(slots) ~= nil then lists[#lists + 1] = slots end
        end
        if #lists == 0 then
            if bags == nil then return true end
            for _, bag in next, bags do lists[#lists + 1] = bag end
        end
        local sums = {}
        for _, slots in ipairs(lists) do
            if not addSlots(slots, sums) then return false end
        end
        return true, sums
    end

    -- `ok, bank, mail`: the current character's stored bank and mail as sums, each nil when there is none kept (or no
    -- character yet); not ok for a failed, secret or non-plain read. The one read of Syndicator's record: objects 33 and 22.
    local function storedSums(current, byName)
        local okKey, key = pcall(current)
        if not okKey or secret(key) then return false end
        if key == nil then return true end   -- Syndicator knows no character yet
        if type(key) ~= "string" then return false end
        local okRecord, record = pcall(byName, key)
        if not okRecord or secret(record) then return false end
        if record == nil then return true end
        if not usable(record) then return false end
        local okBank, bank = storedBank(record)
        local okMail, mail = rawRead(record, "mail")
        if not okBank or not okMail then return false end
        if mail ~= nil then
            local sums = {}
            if not addSlots(mail, sums) then return false end
            mail = sums
        end
        return true, bank, mail
    end

    -- The items of the stored bank and mail, as a set of ids, for object 22; nil without Syndicator or a readable record.
    ns.Strip2.storedIds = function()
        local current, byName = syndicatorApi()
        if not current then return nil end
        local ok, bank, mail = storedSums(current, byName)
        if not ok then return nil end
        local ids = bank or {}
        for id in pairs(mail or {}) do ids[id] = true end
        return ids
    end

    ns.Strip2.storesText = function()
        local current, byName = syndicatorApi()
        if not current then return "null", false end
        -- Each event is registered once; one not yet registered (no registry, or a call that failed) is tried
        -- again at the next build, with no loop of its own.
        if not (registered.BagCacheUpdate and registered.MailCacheUpdate) then
            local registry = rawField(rawget(_G, "Syndicator"), "CallbackRegistry")
            local register = rawField(registry, "RegisterCallback")
            if type(register) == "function" then
                -- the callback gets the owner, then the character's key (Syndicator's Tracking/BagCache.lua, MailCache.lua)
                local function changed(_, character)
                    local ok, key = pcall(current)
                    key, character = ok and plain(key), plain(character)
                    if type(key) == "string" and key == character then mark(33) mark(22) end   -- 22: their prices
                end
                for _, event in ipairs({ "BagCacheUpdate", "MailCacheUpdate" }) do
                    if not registered[event] then registered[event] = pcall(register, registry, event, changed, owner) end
                end
            end
        end
        local ok, bank, mail = storedSums(current, byName)
        if not ok then return nil end
        return ('{"source": "Syndicator", "bank": %s, "mail": %s}'):format(sumsJson(bank), sumsJson(mail))
    end

    -- HEAD3 takes object 33's 3 directory bytes from the first frame with Syndicator's interface, as object 31's
    -- (S2.castHead): true at that change
    ns.Strip2.storesHead = function()
        local S2 = ns.Strip2
        if S2.storesHeaded or not syndicatorApi() then return false end
        S2.storesHeaded, S2.HEAD3 = true, S2.HEAD3 + 3
        return true
    end
end

-- Object 34: the sheet (#489 step 2, docs/specs/489.md sections 2 and 3), compact JSON. The player's UnitStat 1 to 5
-- (each its first four returns), UnitAttackPower and UnitRangedAttackPower (three each), the six chances in hundredths
-- of a per cent and UnitArmor (two); the pet's level, UnitStat, UnitAttackPower and UnitArmor while UnitExists("pet")
-- is plain true. One getter is one value: missing, failing, or with a return that is not a finite number, it is null;
-- with a secret return it is null and its path goes into `secret`. Each return is asked about before anything else
-- reads it. `at` and `ms` are the read's time; the key is the text without them, so a re-read with the same values
-- makes no new version. In ns.Strip2, not main-chunk locals: that chunk is at Lua's 200 locals.
do
    local secrets, parts = {}, {}
    local CHANCES = { { "crit", "GetCritChance" }, { "rcrit", "GetRangedCritChance" }, { "hit", "GetHitModifier" },
        { "dodge", "GetDodgeChance" }, { "parry", "GetParryChance" }, { "block", "GetBlockChance" } }

    local function isSecret(v)
        local f = _G.issecretvalue
        return type(f) == "function" and f(v) and true or false
    end

    -- The first `count` returns of a call (`ok, ...` as pcall gives them) as JSON, each times `scale`, rounded to the
    -- nearest whole number: one number, or a list when count > 1.
    local function returns(path, count, scale, ok, ...)
        if not ok then return "null" end
        for i = 1, count do
            if isSecret((select(i, ...))) then
                secrets[#secrets + 1] = '"' .. path .. '"'
                return "null"
            end
        end
        for i = 1, count do
            local v = select(i, ...)
            if type(v) ~= "number" or v ~= v then return "null" end
            v = floor(v * scale + 0.5)
            if not finite(v) then return "null" end
            parts[i] = ("%d"):format(v)
        end
        if count == 1 then return parts[1] end
        return "[" .. concat(parts, ",", 1, count) .. "]"
    end
    local function value(path, count, scale, name, ...)
        local fn = lookup(name)
        if type(fn) ~= "function" then return "null" end
        return returns(path, count, scale, pcall(fn, ...))
    end
    local function stats(unit)
        local s = {}
        for i = 1, 5 do s[i] = value(unit .. ".stat." .. i, 4, 1, "UnitStat", unit, i) end
        return "[" .. concat(s, ",") .. "]"
    end

    -- the text without `at` and `ms`; every value read in the order of the text, so `secret` is in that order too
    local function body()
        for i = #secrets, 1, -1 do secrets[i] = nil end
        local p = {}
        p[1] = '"player":{"stat":' .. stats("player")
        p[2] = ',"ap":' .. value("player.ap", 3, 1, "UnitAttackPower", "player")
        p[3] = ',"rap":' .. value("player.rap", 3, 1, "UnitRangedAttackPower", "player")
        for _, c in ipairs(CHANCES) do p[#p + 1] = ',"' .. c[1] .. '":' .. value("player." .. c[1], 1, 100, c[2]) end
        p[#p + 1] = ',"armor":' .. value("player.armor", 2, 1, "UnitArmor", "player") .. '},"pet":'
        local fn, ok, exists = lookup("UnitExists"), false, nil
        if type(fn) == "function" then ok, exists = pcall(fn, "pet") end
        if ok and isSecret(exists) then
            secrets[#secrets + 1] = '"pet"'
            p[#p + 1] = "null"
        elseif ok and exists == true then
            p[#p + 1] = '{"level":' .. value("pet.level", 1, 1, "UnitLevel", "pet")
            p[#p + 1] = ',"stat":' .. stats("pet")
            p[#p + 1] = ',"ap":' .. value("pet.ap", 3, 1, "UnitAttackPower", "pet")
            p[#p + 1] = ',"armor":' .. value("pet.armor", 2, 1, "UnitArmor", "pet") .. "}"
        else
            p[#p + 1] = "null"
        end
        return '"secret":[' .. concat(secrets, ",") .. "]," .. concat(p)
    end

    -- the text and its key
    ns.Strip2.sheetText = function()
        local key = body()
        local t, g = num(get("time")), num(get("GetTime"))
        local at = t and finite(t) and ("%d"):format(floor(t)) or "null"
        local ms = g and g >= 0 and g < 2 ^ 40 and ("%.0f"):format(floor(g * 1000)) or "null"
        return '{"at":' .. at .. ',"ms":' .. ms .. "," .. key .. "}", key
    end
end

-- Object 23: the pet's experience, [current, needed], or "null" without a pet (HasPetUI). The
-- pet's happiness is not sent: this client has no GetPetHappiness (seen 18 Nov 2026).
local function petText()
    local okUI, ui = read("HasPetUI")
    if not okUI then return nil end
    if not ui then return "null" end
    local ok, xp = readAll("GetPetExperience")
    if not ok or not finite(xp[1]) or not finite(xp[2]) or xp[1] < 0 or xp[2] < 0 then return nil end
    return ('{"xp": [%s, %s]}'):format(jsonNumber(xp[1]), jsonNumber(xp[2]))
end

-- Saved, not on the strip (docs/STRIP.md, section 11): which characters were in the game, so a
-- program knows which account folder holds the live character. One entry for each character. Object 36 sends
-- the entries under a GUID. `newLevel`: PLAYER_LEVEL_UP's own, which UnitLevel may not give yet.
local function recordSeen(newLevel)
    local name, realm = whoNames()
    if not name then return end
    if type(db.seen) ~= "table" then db.seen = {} end
    -- under the GUID from 1.18.0 (spec 276); "Name-Realm" only while the client gives none
    local guid = ns.MyGuid()
    -- what the client does not give now keeps the same character's last value (#768)
    local old = guid and db.seen[guid]
    if type(old) ~= "table" then old = {} end
    local _, class = readAll("UnitClass", "player")
    local _, race = readAll("UnitRace", "player")
    db.seen[guid or (name .. "-" .. realm)] = { name = name, realm = realm, guid = guid, at = num(get("time")),
        fullName = ns.SavedFullName(name),
        class = class and guideText(class[2], 30) or old.class, race = race and guideText(race[2], 30) or old.race,
        level = newLevel or num(get("UnitLevel", "player")) or old.level,
        faction = guideText(get("UnitFactionGroup", "player"), 30) or old.faction }
    mark(36)
end

-- Object 36: the account's BattleTag and the register of its characters (#768). The BattleTag is BNGetInfo's second
-- value (its first, the presence, was nil in the game on 22 Nov 2026); null until the client has it, and for a failed or
-- secret read, so that the register still goes. It is private: on the strip only, never in the saved data or a log. The
-- register is the entries of `seen` under a GUID (an older one under a name may be the same character again), the
-- latest seen first. Read again when marked: the client's BN_CONNECTED and BN_INFO_CHANGED, each write of an entry
-- (recordSeen) and the 30 s safety net. Absent (key false, no 3 bytes in HEAD3) on a client with no BNGetInfo.
do
    local MOST = 20   -- the characters sent at most

    local function text(v, limit)
        v = guideText(v, limit)
        return v and jsonString(v) or "null"
    end

    -- `cut`: how often the list was halved to fit the row's chunks (refresh's lite): 20, 10, 5, 2, 1
    function ns.Strip2.accountText(cut)
        if type(lookup("BNGetInfo")) ~= "function" then return "null", false end
        local ok, info = readAll("BNGetInfo")
        local seen, list = type(db.seen) == "table" and db.seen or {}, {}
        for guid, s in pairs(seen) do
            if type(s) == "table" and type(guid) == "string" and guid:find("^Player%-%d+%-%x+$") then list[#list + 1] = guid end
        end
        local function at(guid) return finite(seen[guid].at) and seen[guid].at or 0 end
        table.sort(list, function(a, b)
            if at(a) ~= at(b) then return at(a) > at(b) end
            return a < b
        end)
        local out = {}
        for i = 1, math.min(#list, floor(MOST / 2 ^ (cut or 0))) do
            local s = seen[list[i]]
            out[i] = ('{"guid": %s, "name": %s, "fullName": %s, "class": %s, "race": %s, "level": %s, "faction": %s, "at": %s}')
                :format(jsonString(list[i]), text(s.name, 60), text(s.fullName, 80), text(s.class, 30), text(s.race, 30),
                    jsonAmount(s.level, true), text(s.faction, 30), jsonAmount(s.at, true))
        end
        return ('{"tag": %s, "characters": [%s]}'):format(text(ok and info[2], 60), concat(out, ", "))
    end

    -- HEAD3 takes object 36's 3 directory bytes at the first frame of a client with BNGetInfo, as object 33's
    function ns.Strip2.accountHead()
        local S2 = ns.Strip2
        if S2.accountHeaded or type(lookup("BNGetInfo")) ~= "function" then return false end
        S2.accountHeaded, S2.HEAD3 = true, S2.HEAD3 + 3
        return true
    end
end

-- Object 37: the answer to a waypoint from outside (Way.lua's text, #799). Absent until the first request of this UI
-- session was taken; then HEAD3 takes its 3 directory bytes, as object 35's (S2.treeHead).
function ns.Strip2.wayText()
    if not ns.Strip2.wayHeaded then return nil, false end
    return ns.WayText()
end
function ns.Strip2.wayHead()
    local S2 = ns.Strip2
    if S2.wayHeaded or not (ns.WayText and ns.WayText()) then return false end
    S2.wayHeaded, S2.HEAD3 = true, S2.HEAD3 + 3
    return true
end

local function yesNo(path, ...)
    if type(lookup(path)) ~= "function" then return true, nil end
    return read(path, ...)
end

local function questsText()
    local okCount, count = read("C_QuestLog.GetNumQuestLogEntries")
    if not okCount or not num(count) or type(lookup("C_QuestLog.GetInfo")) ~= "function" then return nil end
    local rows = {}
    for i = 1, count do
        local okInfo, info = read("C_QuestLog.GetInfo", i)
        if not okInfo then return nil end
        if info ~= nil then
            local okId, id = field(info, "questID")
            local okTitle, title = field(info, "title")
            local okHead, header = field(info, "isHeader")
            if not okId or not okTitle or not okHead then return nil end
            if not header and num(id) and type(title) == "string" then
                -- the objectives must be read: a quest whose objectives cannot be read is not
                -- a quest without objectives
                local okObjs, objs = read("C_QuestLog.GetQuestObjectives", id)
                if not okObjs or (objs ~= nil and not usable(objs)) then return nil end
                local parts, done, moved = {}, 0, false
                for n = 1, objs and #objs or 0 do
                    local o = objs[n]
                    local okText, text = field(o, "text")
                    local okFin, finished = field(o, "finished")
                    local okHave, have = field(o, "numFulfilled")
                    local okNeed, need = field(o, "numRequired")
                    if not (okText and okFin and okHave and okNeed) or (text ~= nil and type(text) ~= "string") then return nil end
                    if not (num(have) and num(need) and need > 0) then have, need = nil, nil end
                    if finished then done = done + 1 end
                    if finished or (have and have > 0) then moved = true end
                    parts[#parts + 1] = ('{"text": %s, "have": %s, "need": %s, "done": %s}'):format(
                        jsonString(text or ""), have and jsonNumber(have) or "null",
                        need and jsonNumber(need) or "null", finished and "true" or "false")
                end
                local okFailed, failed = yesNo("C_QuestLog.IsFailed", id)
                local okComplete, complete = yesNo("C_QuestLog.IsComplete", id)
                if not okFailed or not okComplete then return nil end   -- a secret flag is not "no"
                local state = failed and "failed" or (complete or (#parts > 0 and done == #parts)) and "ready"
                    or #parts == 0 and "unknown" or moved and "in_progress" or "accepted"
                rows[#rows + 1] = { id, ('{"id": %s, "title": %s, "state": "%s", "objectives": [%s]}'):format(
                    jsonNumber(id), jsonString(title), state, concat(parts, ", ")) }
            end
        end
    end
    table.sort(rows, function(a, b) return a[1] < b[1] end)
    for i, r in ipairs(rows) do rows[i] = r[2] end
    return "[" .. concat(rows, ", ") .. "]"
end

-- The skill lines, read from the client now.
local function skillsText()
    local okCount, count = read("C_SkillInfo.GetNumSkillLines")
    if not okCount or not num(count) then return nil end
    local rows = {}
    for i = 1, count do
        local okInfo, info = read("C_SkillInfo.GetSkillLineInfo", i)
        if not okInfo then return nil end
        if info ~= nil then
            local okName, name = field(info, "name")
            local okHead, header = field(info, "isHeader")
            local okRank, rank = field(info, "rank")
            if okRank and rank == nil then okRank, rank = field(info, "skillRank") end
            local okMax, top = field(info, "maxRank")
            if okMax and top == nil then okMax, top = field(info, "skillMaxRank") end
            local okId, id = field(info, "skillID")
            if not (okName and okHead and okRank and okMax and okId) then return nil end
            if not header then
                -- a line needs all four: a missing rank, maximum or id is not a zero
                if type(name) ~= "string" or not num(rank) or not num(top) or not num(id) then return nil end
                rows[#rows + 1] = { id, name, ('{"id": %s, "name": %s, "rank": %s, "max": %s}'):format(
                    jsonNumber(id), jsonString(name), jsonNumber(rank), jsonNumber(top)) }
            end
        end
    end
    table.sort(rows, function(a, b)
        if a[1] ~= b[1] then return a[1] < b[1] end
        return a[2] < b[2]
    end)
    for i, r in ipairs(rows) do rows[i] = r[3] end
    return "[" .. concat(rows, ", ") .. "]"
end

----------------------------------------------------------------------
-- The row on screen (section 3)
----------------------------------------------------------------------
local row, cells, shownColour = nil, {}, {}
local unit, capacity = 1, 0   -- UI units in a physical pixel; frame squares that fit
local curves                  -- three step colour curves for a level square triple
local LEVEL_SOURCES = { { "player", "UnitHealthPercent", true }, { "player", "UnitPowerPercent", nil, false },
    { "target", "UnitHealthPercent", true }, { "pet", "UnitHealthPercent", true } }

local function digitColour(d)
    return d >= 4 and 1 or 0, d % 4 >= 2 and 1 or 0, d % 2
end

-- The palette's colours and the names `paint` knows them by (#175), made again only when the
-- row's palette changes (`ns.Strip2.palette`).
local PALETTE_KEY, PALETTE_R, PALETTE_G, PALETTE_B = {}, {}, {}, {}

-- The computed palette (docs/specs/232.md, part C): a ramp row draws level k of L at
-- lo + k × (1 − lo) / (L − 1) of full. LO is the floor, settled by the floor screenshots of
-- 22 Nov 2026 (spec 232, part C): `/hlink probe depth 4 1 4 29` and `8 1 4 29` read 0 wrong.
ns.Strip2.LO = 0.29

-- Colour `i` (0 to L³ − 1): red level floor(i / L²), green floor(i / L) mod L, blue i mod L. The
-- drawn palette is L 4 with no floor: level k at k / 3.
ns.Strip2.palette = function(levels, lo)
    local made = levels .. ":" .. lo
    if PALETTE_KEY.made == made then return end
    PALETTE_KEY.made = made
    local prefix = lo == 0 and "p" or "r" .. levels .. ":"
    local function level(k) return lo + k * (1 - lo) / (levels - 1) end
    for i = 0, levels * levels * levels - 1 do
        PALETTE_KEY[i] = prefix .. i
        PALETTE_R[i], PALETTE_G[i], PALETTE_B[i] = level(floor(i / (levels * levels))), level(floor(i / levels) % levels), level(i % levels)
    end
end

-- `depth` is the levels a channel: 2 (3 bits a square), 4 (6 bits) or 8 (9 bits, format 3 with
-- the ramp only). The levels of a row with a ramp: 8 at 9 bits, 4 at 6 bits with
-- `/hlink strip ramp on` (format 3 only); nil for a drawn palette or 3 bits.
ns.Strip2.rampLevels = function()
    if depth == 8 or depth == 4 and db.ramp then return depth end
end

-- The depth the settings start a session at: 8 for `/hlink strip bits 9` (with the ramp, in
-- format 3, and depth auto: a fixed depth 4 keeps 6 bits), 2 for depth 2, else 4.
ns.Strip2.top = function()
    if db.depth == 2 then return 2 end
    return db.depth == "auto" and db.ramp and db.bits == 9 and 8 or 4
end

-- The squares from the session to `more`: the levels square and the ramp, the drawn palette, or none.
ns.Strip2.span = function()
    local L = ns.Strip2.rampLevels()
    return L and 1 + 3 * (L - 1) + 1 or depth == 4 and 64 or 0
end

-- The bits a square now.
ns.Strip2.bits = function() return depth == 8 and 9 or depth == 4 and 6 or 3 end

-- Lanes (docs/specs/232.md, part C): `/hlink strip lanes 1-4`, format 3 at 1 pixel a square only;
-- else one lane. Lane k is the k-th screen line of the row, from under the frame's first square.
-- A square of lane k (from 0) is the cell `column + k × LANE`; `per` is the frame squares a lane
-- (set by `layout`). The frame's squares run along lane 1 to its end, then lane 2, and so on.
ns.Strip2.LANE = 65536
ns.Strip2.per = 0
ns.Strip2.lanes = function()
    local n = db.lanes
    return ns.Strip2.side(db) == 1 and (n == 2 or n == 3 or n == 4) and n or 1
end
-- The cell of frame square `k` (from 1) past lane 1; `first` is the cell before the frame.
ns.Strip2.at = function(first, k)
    local per = ns.Strip2.per
    return first + 1 + (k - 1) % per + floor((k - 1) / per) * ns.Strip2.LANE
end
-- Puts cell `i` at its column and lane.
ns.Strip2.place = function(t, i, side)
    local lane = floor((i - 1) / ns.Strip2.LANE)
    t:SetPoint("TOPLEFT", row, "TOPLEFT", (i - 1 - lane * ns.Strip2.LANE) * side, lane > 0 and -lane * side or 0)
end

local function cell(i)
    local t = cells[i]
    if not t then
        t = row:CreateTexture(nil, "OVERLAY")
        cells[i] = t
        local side = ns.Strip2.side(db) * unit
        t:SetSize(side, side)
        ns.Strip2.place(t, i, side)
    end
    return t
end

-- Colours square `i` (from 1) unless it already has that colour.
local function paint(i, key, r, g, b)
    if shownColour[i] == key then return end
    shownColour[i] = key
    local t = cell(i)
    t:SetColorTexture(r, g, b, 1)
    t:Show()
end

local function paintDigit(i, d)
    paint(i, d, digitColour(d))
end

local function makeCurves()
    if type(lookup("C_CurveUtil.CreateColorCurve")) ~= "function" or type(_G.CreateColor) ~= "function"
        or lookup("Enum.LuaCurveType.Step") == nil or type(_G.UnitHealthPercent) ~= "function" then
        return nil
    end
    local set = {}
    for part = 1, 3 do
        local curve = _G.C_CurveUtil.CreateColorCurve()
        curve:SetType(_G.Enum.LuaCurveType.Step)
        local last
        for level = 0, 127 do
            local d = part == 1 and floor(level / 16) or part == 2 and floor(level / 2) % 8 or (level % 2 == 1 and 6 or 2)
            if d ~= last then
                curve:AddPoint(level / 128, _G.CreateColor(d >= 4 and 1 or 0, d % 4 >= 2 and 1 or 0, d % 2, 1))
                last = d
            end
        end
        set[part] = curve
    end
    return set
end

-- The level squares (section 5): the client colours them. The colour goes from the client's
-- function straight to the texture; nothing here looks at it.
local function colourFromClient(t, fn, who, a, b, curve)
    if b == nil then t:SetColorTexture(fn(who, a, curve):GetRGBA())
    else t:SetColorTexture(fn(who, a, b, curve):GetRGBA()) end
end

local levelUp = {}   -- the level squares that are shown: a shown square is not shown again (#175)
-- With `black`, only the party's four triples, black (GROUP_ROSTER_UPDATE's handler). While ns.Strip2.partyHold is set
-- they stay black; a party turn with it at 2 (a frame with the new roster byte built) colours them again (spec 685, A2).
local function paintLevels(black)
    local mainTurn, partyTurn
    if black then mainTurn, partyTurn = false, true else mainTurn, partyTurn = ns.Strip2.levelTurn() end
    if not mainTurn and not partyTurn then return end
    if partyTurn and not black and ns.Strip2.partyHold == 2 then ns.Strip2.partyHold = nil end
    local held = ns.Strip2.partyHold ~= nil
    for v = 1, mainTurn and #LEVEL_SOURCES or 0 do
        local source = LEVEL_SOURCES[v]
        local who, fn, a, b = source[1], _G[source[2]], source[3], source[4]
        local live = curves and type(fn) == "function" and get("UnitExists", who)
        for part = 1, 3 do
            local i = LEVELS_AT + (v - 1) * 3 + part
            local t = cell(i)
            if not (live and pcall(colourFromClient, t, fn, who, a, b, curves[part])) then t:SetColorTexture(0, 0, 0, 1) end
            shownColour[i] = nil
            if not levelUp[i] then
                levelUp[i] = true
                t:Show()
            end
        end
    end
    local base, fn = (PALETTE_AT + ns.Strip2.span()) + 2, _G.UnitHealthPercent
    for v = 1, #ns.Strip2.MORE do
        local who = ns.Strip2.MORE[v]
        if v == 1 and not mainTurn or v > 1 and not partyTurn then who = nil end
        local live = who and curves and type(fn) == "function" and not (v > 1 and held) and get("UnitExists", who)
        for part = 1, who and 3 or 0 do
            local i = base + (v - 1) * 3 + part
            local t = cell(i)
            if not (live and pcall(colourFromClient, t, fn, who, true, nil, curves[part])) then t:SetColorTexture(0, 0, 0, 1) end
            shownColour[i] = nil
            if not levelUp[i] then
                levelUp[i] = true
                t:Show()
            end
        end
    end
end

local function frameStart()
    return PALETTE_AT + ns.Strip2.span() + 2 + 3 * #ns.Strip2.MORE   -- `more` and its triples
end

-- Sizes in physical pixels (measured exact on 12 Nov 2026), and what fits the game's width.
local function layout()
    local width, height = _G.GetPhysicalScreenSize()
    unit = 768 / height / UIParent:GetEffectiveScale()
    local side = ns.Strip2.side(db) * unit
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", UIParent, "TOPLEFT", db.x * unit, -db.y * unit)
    row:SetSize(1, 1)
    for i, t in pairs(cells) do
        t:SetSize(side, side)
        t:ClearAllPoints()
        ns.Strip2.place(t, i, side)
    end
    ns.Strip2.per = max(0, floor((width - db.x) / ns.Strip2.side(db)) - frameStart())
    capacity = ns.Strip2.per * ns.Strip2.lanes()   -- the frame's squares over all its lanes
    chunkLen = max(0, min(ns.Strip2.CHUNK, floor(capacity * ns.Strip2.bits() / 8) - ns.Strip2.HEAD3))
    ns.Strip2.rechunked(objects, chunkLen)
    sending = nil
    ns.Strip2.laidOut(chunkLen)   -- the carousel's own send too; object 30's cursor learns the length (#449)
    -- the aura area follows the row (docs/specs/719.md, section 5): a new place hides it in this same call
    if ns.AuraArea then ns.AuraArea.place(db.x, db.y, ns.Strip2.side(db), width, unit) end
end

-- Everything on the row but the level squares and the frame: finder, depth, session, palette.
local function paintFixed()
    for i = 1, #FINDER do paintDigit(i, FINDER[i]) end
    -- the depth square has the digit 5 (6 bits) or 7 (3 bits), then the layout square (the lanes
    -- less one); `more` follows the palette. A ramp row has the
    -- digit 1, then after the session the levels square (the digit L − 1) and the ramp.
    local L = ns.Strip2.rampLevels()
    paintDigit(DEPTH_AT + 1, L and 1 or depth == 4 and 5 or 7)
    paintDigit(DEPTH_AT + 2, ns.Strip2.lanes() - 1)
    if L then
        -- the ramp (docs/specs/232.md, part C): code 0, then each channel rising alone, red, green, blue
        local at = PALETTE_AT + 1
        paintDigit(at, L - 1)
        paint(at + 1, PALETTE_KEY[0], PALETTE_R[0], PALETTE_G[0], PALETTE_B[0])
        for c, step in ipairs({ L * L, L, 1 }) do
            for k = 1, L - 1 do
                local i = k * step
                paint(at + 1 + (c - 1) * (L - 1) + k, PALETTE_KEY[i], PALETTE_R[i], PALETTE_G[i], PALETTE_B[i])
            end
        end
    end
    local base, more = PALETTE_AT + ns.Strip2.span(), #ns.Strip2.MORE
    paintDigit(base + 1, floor(more / 8))
    paintDigit(base + 2, more % 8)
    local digits = squaresOf({ 0, floor(session / 256), session % 256 }, 3)
    for k = 1, 6 do paintDigit(SESSION_AT + k, digits[k + 2]) end
    if depth == 4 and not L then
        for i = 0, 63 do paint(PALETTE_AT + 1 + i, PALETTE_KEY[i], PALETTE_R[i], PALETTE_G[i], PALETTE_B[i]) end
    end
end

-- `lastBody` is true while a frame has been built since the row was started afresh. The frame
-- is built in `body`, a table kept between frames (#175); `shown` and `shownLen` are the frame
-- on the row, with its seq and its check sum, to tell whether anything changed.
local lastBody, lastSquares = nil, 0
local body, shown, shownLen, squares = {}, {}, 0, {}

-- Whether `body`'s first `n` bytes are the frame on the row, but for the seq (bytes 5 and 6) and,
-- the fixed check (written by `show` once the seq is set).
local function unchanged(n)
    if not lastBody or n ~= shownLen then return false end
    local fx = ns.Strip2.fx
    for i = 1, n do
        if body[i] ~= shown[i] and i ~= 5 and i ~= 6 and i ~= fx + 1 and i ~= fx + 2 then return false end
    end
    return true
end

-- Builds the frame for the state and the chunk now on the row, and recolours what changed.
local function drawFrame(now)
    local S2 = ns.Strip2
    S2.frameNow = now   -- the update's clock, for the frame that goes up (#401: object 24's anchor age)
    if sending and not sending.till then   -- the chunk is on the row from now
        sending.till, sending.frames = now + db.dwell / 100, 0
        sending.need = S2.slow and 2 or 1   -- frames it stays (the back-off)
    end
    if sending then sending.frames = (sending.frames or 0) + 1 end
    if sending and objects[sending.id] then objects[sending.id].upAt = now end   -- for a stall
    local state = sample()
    S2.noteRing(state, now)
    S2.readKiller(now)
    local n = S2.frame3(body, session, db.dwell, (seq + 1) % 65536, state, sending, objects, S2.IDS,
        S2.ringNow(now), floor(capacity * S2.bits() / 8), floor(now * 1000) % 65536)
    S2.partyFramed()   -- a frame with the new roster byte built: the party's triples may be coloured again
    if unchanged(n) then return S2.castFramed() end  -- nothing changed: the same seq stays up, with this byte 3
    seq = (seq + 1) % 65536
    return S2.show(n)
end

-- Puts the frame built in `body` (n bytes, its seq set here) on the row: the fixed check, inside
-- the frame, the squares, the colours that changed. A field of ns: Strip.lua's main chunk has no
-- room for another local.
ns.Strip2.show = function(n)
    body[5], body[6] = floor(seq / 256), seq % 256
    local fx = ns.Strip2.fx
    body[fx + 1], body[fx + 2] = check(body, 1, fx)
    local first = frameStart()
    local per, at = ns.Strip2.per, ns.Strip2.at   -- a square past lane 1 is in a lane under it
    -- At 6 bits, three bytes are four squares. A frame of the same length is drawn three bytes
    -- at a time, only where they changed: most of format 3's frame stays (docs/specs/232.md,
    -- section 4 B), and the rest of the row is not looked at.
    local count = ceil(n * 4 / 3)
    if depth == 4 and lastBody and ns.Strip2.drawn and count <= capacity then
        local old, up, on = shown, shownColour, shownLen
        for i = 1, n, 3 do
            local a, b, c = body[i], i + 1 <= n and body[i + 1] or 0, i + 2 <= n and body[i + 2] or 0
            if i + 2 > on or a ~= old[i] or b ~= old[i + 1] or c ~= old[i + 2] then
                local bLow, cLow = b % 16, c % 64
                local s = (i - 1) / 3 * 4
                for k = 1, min(4, count - s) do
                    local v = k == 1 and (a - a % 4) / 4 or k == 2 and a % 4 * 16 + (b - bLow) / 16
                        or k == 3 and bLow * 4 + (c - cLow) / 64 or cLow
                    local key, q = PALETTE_KEY[v], s + k
                    q = q <= per and first + q or at(first, q)
                    if up[q] ~= key then paint(q, key, PALETTE_R[v], PALETTE_G[v], PALETTE_B[v]) end
                end
            end
        end
        for i = count + 1, lastSquares do paint(i <= per and first + i or at(first, i), 0, 0, 0, 0) end  -- black after the frame's end
        body, shown, shownLen, lastBody, lastSquares = shown, body, n, true, count
        ns.Strip2.noteDrawn()
        return ns.Strip2.noteFrame(db, seq, session)
    end
    body, shown, shownLen, lastBody = shown, body, n, true   -- the other table is the next frame's
    count = squaresInto(squares, shown, n, ns.Strip2.bits())
    -- the game is too narrow for this frame: it is not drawn, so the row still shows an older one
    -- (the next frame is drawn whole, not by what changed from this one)
    ns.Strip2.drawn = count <= capacity
    if count > capacity then return end
    if depth >= 4 then   -- 6 or 9 bits: the palette, drawn or computed
        local up = shownColour
        for i = 1, count do
            local s = squares[i]
            local key, q = PALETTE_KEY[s], i <= per and first + i or at(first, i)
            if up[q] ~= key then paint(q, key, PALETTE_R[s], PALETTE_G[s], PALETTE_B[s]) end
        end
    else
        for i = 1, count do paintDigit(i <= per and first + i or at(first, i), squares[i]) end
    end
    for i = count + 1, lastSquares do paint(i <= per and first + i or at(first, i), 0, 0, 0, 0) end  -- black after the frame's end
    lastSquares = count
    ns.Strip2.noteDrawn()
    ns.Strip2.noteFrame(db, seq, session)   -- only a frame that went up
end

-- Starts the row afresh: after a change of size, place, depth or UI scale.
local function repaint()
    for _, t in pairs(cells) do t:Hide() end
    shownColour, levelUp, lastBody, lastSquares = {}, {}, nil, 0
    ns.Strip2.resetSending()
    ns.Strip2.resetLevels()
    local L = ns.Strip2.rampLevels()
    ns.Strip2.palette(L or 4, L and ns.Strip2.LO or 0)
    layout()
    paintFixed()
end

----------------------------------------------------------------------
-- The fall-back (section 3)
----------------------------------------------------------------------
local function setDepth(to, why)
    if depth == to then return end
    depth = to
    repaint()
    if why then ns.say(why) end
end

-- The strip's bits a square now, and the depth that draws a number of bits: 9 bits are a ramp
-- row of 8 levels (docs/specs/232.md, part C).
local DEPTH_OF = { [3] = 2, [6] = 4, [9] = 8 }
local function bitsNow() return ns.Strip2.bits() end

-- The bits a reader's request asks for: `bits`, or `depth = 2` as 3 (the old request).
-- Only fewer bits than now: a request never steps up. Nil for no request to take.
local function askedBits(ask)
    if type(ask) ~= "table" or ask.session ~= session then return nil end
    local want = ask.bits or (ask.depth == 2 and 3)
    if DEPTH_OF[want] and want < bitsNow() then return want end
end

-- HelloForever's assistant is on: its plain table, read with rawget (docs/specs/115.md, section 6).
local function assistOn()
    local a = rawget(_G, "HelloForeverAssist")
    return type(a) == "table" and rawget(a, "on") == true
end

local function inCombat()
    local f = _G.InCombatLockdown
    return type(f) == "function" and f() and true or false
end

local owed       -- a look that fell due in a fight: false, or true for a question's look
local lastLookAt -- the clock of the last look: one look a moment at most

-- A look loads the next slot. It serves the strip's fall-back and the assistant at once
-- (docs/specs/115.md, section 6, "When HelloLink looks"). `question`: a look after a question,
-- the only kind made when 20 slots or fewer are left. `moment`: a rest or a level up, which
-- looks only for the assistant. `forWay`: the world map opened (ns.MapLook), a look also when neither the strip nor the
-- assistant wants one. Never in a fight: it is made after it.
local function look(question, moment, forWay)
    if not db.on then return end -- the strip off: no look for either
    local forStrip = not moment and looking and bitsNow() > 3 and db.depth == "auto"
    local forAssist = assistOn()
    if not forStrip and not forAssist and not forWay then return end
    if inCombat() then
        owed = owed == true or question == true -- one look after the fight; a question's if any was
        return
    end
    local left = ns.AssistLeft and ns.AssistLeft()
    if not question and left and left <= 20 then return end
    lastLookAt = clock()
    local inbox = ns.loadNextSlot and ns.loadNextSlot()
    if inbox == nil then
        looking = false                                -- the session's slots are used up
        if ns.AssistNoSlot then ns.AssistNoSlot() end
        return
    end
    local want = forStrip and askedBits(type(inbox) == "table" and inbox.strip)
    if want then
        local had = bitsNow()
        setDepth(DEPTH_OF[want], ("the strip falls back to %d bits a square for this session: the reader could not read %d."):format(want, had))
        looking = bitsNow() > 3 -- a lower step is still there to ask for
    end
    if db.on and ns.AssistTake then ns.AssistTake(inbox, session, _G.time()) end
    if db.on and ns.WayTake then ns.WayTake(inbox, session, _G.time()) end
end

-- The world map opened (Way.lua, #799): a look, because a waypoint may wait in the slots. Each look uses a slot up, so
-- none in a fight, none within 20 s of another look, and none with 60 slots or fewer left (they stay for the others).
function ns.MapLook()
    if not db or inCombat() or lastLookAt and clock() - lastLookAt < 20 then return end
    local left = ns.AssistLeft and ns.AssistLeft()
    if left and left <= 60 then return end
    look(nil, nil, true)
end

-- A question of HelloForever's (its table's `ask.n`): looks 3, 8 and 20 s after it, until a
-- set of this session answers it (`re`).
local QUESTION_LOOKS = { 3, 8, 20 }
local lastAsk, askAt, askLooks
local function followQuestion(now)
    local a = rawget(_G, "HelloForeverAssist")
    local ask = type(a) == "table" and rawget(a, "ask")
    local n = type(ask) == "table" and rawget(ask, "n")
    if type(n) == "number" and n ~= lastAsk then
        lastAsk, askAt, askLooks = n, now, 1
    end
    if not askLooks then return end
    local st = ns.AssistState
    if st and st.re == lastAsk then askLooks = nil return end
    if lastLookAt == now then return end -- a look was made this moment: the next one waits
    local due = QUESTION_LOOKS[askLooks]
    if not due then askLooks = nil return end
    if now - askAt >= due then
        askLooks = askLooks + 1
        look(true)
    end
end

----------------------------------------------------------------------
-- Running
----------------------------------------------------------------------
local sinceLevels, sinceSlow = 0, 0

local sinceGuide, sinceRoute = 0, 0
local function onUpdate(_, elapsed)
    if not db or not db.on then return end
    local now = clock()
    ns.Strip2.stampWindows(now)   -- #571: a window's open time
    focusTick(now)   -- every update, not only a frame's (0.23.1.4)
    elapsed = elapsed or 0
    sinceLevels, sinceSlow = sinceLevels + elapsed, sinceSlow + elapsed
    if sinceLevels >= 0.05 or lastBody == nil then
        sinceLevels = 0
        paintLevels()
    end
    if sinceSlow >= 30 then  -- a safety net for an event this client does not send
        sinceSlow = 0
        for id = 2, IDS do
            if id ~= 19 then mark(id) end   -- the completed quests: only at login and a turn-in
        end
        for id = ns.Strip2.FEEDS, ns.Strip2.IDS do mark(id) end   -- 33 on: the feeds and the sheet (#735, #489)
    end
    sinceGuide = sinceGuide + elapsed
    ns.Strip2.marks(elapsed, mark)   -- objects 24 to 27
    if sinceGuide >= 1 then  -- the guide addon's arrow is in its memory: no client event tells of it
        sinceGuide = 0
        mark(7)
        mark(12)                 -- and HelloForever's baseline table: no client event tells of it either
        mark(13)                 -- and the assistant's two tables
        mark(18)                 -- and the hearthstone: no event of this client is known for a bind
        mark(37)                 -- and the answer to a waypoint, in Way.lua
    end
    if owed ~= nil and not inCombat() then -- before the question's own times: one look, not two
        local q = owed
        owed = nil
        look(q)
    end
    if sinceGuide == 0 then followQuestion(now) end -- once a second, with the reads above
    sinceRoute = sinceRoute + elapsed
    if sinceRoute >= 2 then  -- the route is asked of the route addon: no client event tells of it
        sinceRoute = 0
        mark(9)
        mark(11)                 -- and the guide's list is in the guide addon's memory
    end
    local S2 = ns.Strip2
    S2.sheetMark(now, mark)   -- the sheet's debounce (34, #489): its mark when due
    -- one clock (docs/specs/232.md, section 6); a stop of the game sends again
    if elapsed > 0.25 then S2.stall(objects, S2.IDS, now, elapsed) end
    -- the back-off (section 4 B): the game's frame rate, read once a second
    if now >= S2.rateAt then
        S2.rateAt = now + 1
        local fps = num(get("GetFramerate"))
        S2.slow = fps ~= nil and fps < S2.SLOW_FPS
        -- the same read is the rate section (0.23.1.5): floored, at most 255; nil when not known (NaN or below 0 too)
        S2.fps = fps and fps >= 0 and math.min(255, math.floor(fps)) or nil
    end
    if now >= S2.nextFrame or lastBody == nil then
        if S2.castHead() then layout() end   -- HelloCast's first set: object 31's 3 bytes in HEAD3, shorter chunks
        if S2.auraHead() then layout() end   -- the aura area's first manifest: object 32's 3 bytes, the same way
        if S2.storesHead() then layout() end   -- Syndicator's interface there: object 33's 3 bytes, the same way
        if S2.fightHead() then layout() end   -- HelloForever's outbox there: object 30's 3 bytes, the same way (#449)
        if S2.treeHead() then layout() mark(35) end   -- the talent tree read whole: object 35's 3 bytes, then its build
        if S2.accountHead() then layout() end   -- a client with BNGetInfo: object 36's 3 bytes, the same way (#768)
        if S2.wayHead() then layout() mark(37) end   -- a waypoint from outside taken: object 37's, as object 35's (#799)
        S2.nextFrame = now + db.dwell / 100
        advance(now)
        drawFrame(now)
    end
    local due = false   -- the row hidden for hours: one look for all the times that passed, not a slot for each
    while now - loadedAt >= (LOOKS[lookIndex] or (LOOKS[#LOOKS] + 600 * (lookIndex - #LOOKS))) do
        lookIndex, due = lookIndex + 1, true
    end
    if due then look() end
end

----------------------------------------------------------------------
-- Saved, not on the strip: the character's own appearance choices (#168; docs/STRIP.md,
-- section 11). The client gives them only at a barber, so they are taken when the barber's
-- window opens and when a new appearance is applied, and kept in HelloLinkDB.looks for a
-- program that reads the saved file. Every field is checked: an API can differ on this client.
----------------------------------------------------------------------
local function id(v)
    return num(plain(v))
end

local function tableOf(v)
    v = plain(v)
    return type(v) == "table" and v or nil
end

-- The client's answer (a list of categories) as `models, choices`: models[category id] is the
-- category's model id or false, choices[option id] the id of the option's current choice. An
-- option with no current choice is left out. nil when the answer holds no choice at all.
function ns.LooksFrom(categories)
    local models, choices, any = {}, {}, false
    for _, category in pairs(tableOf(categories) or {}) do
        category = tableOf(category)
        local categoryID = category and id(category.id)
        if categoryID then
            models[categoryID] = id(category.chrModelID) or false
            for _, option in pairs(tableOf(category.options) or {}) do
                option = tableOf(option)
                local optionID, at = option and id(option.id), option and id(option.currentChoiceIndex)
                local list = optionID and at and tableOf(option.choices)
                local choice = list and tableOf(list[at])
                local choiceID = choice and id(choice.id)
                if choiceID then choices[optionID], any = choiceID, true end
            end
        end
    end
    if not any then return nil end
    return models, choices
end

-- Nothing from the client (away from a barber, or no character set up) keeps the older record.
local function recordLooks()
    local models, choices = ns.LooksFrom(get("C_BarberShop.GetAvailableCustomizations"))
    -- under the GUID (1.18.0, spec 276), as HelloForever 0.19.0 knows the character
    local name, realm = whoNames()
    if not models or not name then return end
    local okRace, race = readAll("UnitRace", "player")
    race = okRace and race[2]
    if type(db.looks) ~= "table" then db.looks = {} end
    db.looks[ns.MyGuid() or (name .. "-" .. realm)] = {
        at = num(get("time")), race = type(race) == "string" and race or nil, sex = num(get("UnitSex", "player")),
        models = models, choices = choices,
    }
end

local EVENTS = {
    -- a lost target is built at the next decision (S2.nextSend, `soon`), not at its turn in the scan
    PLAYER_TARGET_CHANGED = function()
        mark(2)
        local ok, exists = read("UnitExists", "target")
        -- a target back before the build: no priority; object 2 stays marked for its turn
        if ok and objects[2] then objects[2].soon = not exists or nil end
    end,
    ZONE_CHANGED = function() mark(3) end,
    ZONE_CHANGED_NEW_AREA = function() mark(3) mark(20) end,
    ZONE_CHANGED_INDOORS = function() mark(3) end,
    BAG_UPDATE_DELAYED = function() mark(4) mark(15) mark(16) mark(22) end,
    BAG_UPDATE = function() mark(4) mark(15) mark(16) mark(22) end,
    PLAYER_EQUIPMENT_CHANGED = function() mark(14) mark(22) end,
    UPDATE_INVENTORY_DURABILITY = function() mark(14) end,
    UNIT_INVENTORY_CHANGED = function() mark(14) end,   -- an enchant put on worn gear; any unit: a cheap read
    BANKFRAME_OPENED = function() bankOpen = true mark(16) mark(22) ns.Strip2.npcOpen("bank") mark(28) end,
    BANKFRAME_CLOSED = function() bankOpen = false mark(16) mark(22) ns.Strip2.windows.bank = false mark(28) end,
    GOSSIP_SHOW = function() ns.Strip2.npcOpen("gossip") mark(28) end,   -- #571
    GOSSIP_CLOSED = function() ns.Strip2.windows.gossip = false mark(28) end,
    TAXIMAP_OPENED = function() ns.Strip2.npcOpen("taxi") mark(28) end,
    TAXIMAP_CLOSED = function() ns.Strip2.windows.taxi = false mark(28) end,
    TRAINER_SHOW = function() trainerOpen = true mark(17) end,
    TRAINER_UPDATE = function() mark(17) end,
    TRAINER_SERVICE_INFO_NAME_UPDATE = function() mark(17) end,   -- a name the client had not yet
    TRAINER_CLOSED = function() trainerOpen = false mark(17) end,
    PLAYERBANKSLOTS_CHANGED = function() mark(16) mark(22) end,
    BANK_TABS_CHANGED = function() mark(16) mark(22) end,
    QUEST_LOG_UPDATE = function() mark(5) end,
    QUEST_TURNED_IN = function(quest) mark(19) ns.Strip2.questDone(quest) end,
    UNIT_SPELLCAST_SUCCEEDED = function(who, _, spell) ns.Strip2.casted(who, spell) end,
    LOADING_SCREEN_ENABLED = function() ns.Strip2.loading() end,
    PARTY_KILL = function(attacker, target) ns.Strip2.partyKill(attacker, target) end,
    PLAYER_DEAD = function() mark(20) ns.Strip2.happen(nil, 7) ns.Strip2.playerDied() end,
    PLAYER_ALIVE = function() mark(20) end,
    PLAYER_UNGHOST = function() mark(20) end,
    UPDATE_FACTION = function() mark(21) end,
    -- the sheet (34) too, for unit player only (docs/specs/489.md section 4): the player's pet changed
    UNIT_PET = function(who)
        mark(23)
        if ns.Strip2.reads.plain(who) == "player" then ns.Strip2.sheetEvent(who, clock()) end
    end,
    -- the sheet (34, #489): each for unit player or pet; marked 1 s after, at most 2 s after the first (S2.sheetEvent)
    UNIT_STATS = function(who) ns.Strip2.sheetEvent(who, clock()) end,
    UNIT_ATTACK_POWER = function(who) ns.Strip2.sheetEvent(who, clock()) end,
    UNIT_RANGED_ATTACK_POWER = function(who) ns.Strip2.sheetEvent(who, clock()) end,
    UNIT_RESISTANCES = function(who) ns.Strip2.sheetEvent(who, clock()) end,
    UNIT_PET_EXPERIENCE = function() mark(23) end,
    PET_UI_UPDATE = function() mark(23) end,
    SKILL_LINES_CHANGED = function() mark(6) end,
    CHAT_MSG_SKILL = function() mark(6) end,
    UPDATE_EXHAUSTION = function() mark(8) end,
    PLAYER_XP_UPDATE = function() mark(8) end,
    PLAYER_UPDATE_RESTING = function()
        mark(8)
        if get("IsResting") == true then look(false, true) end   -- a moment: the character starts resting
    end,
    PLAYER_LEVEL_UP = function(level)
        level = num(plain(level))
        if level then   -- into the ring at the next frame, after its XP; one still waiting goes in first
            if ns.Strip2.levelUp then ns.Strip2.happen(nil, 6, ns.Strip2.levelUp) end
            ns.Strip2.levelUp = level
        end
        recordSeen(level)
        look(false, true)
    end,
    -- the account (36, #768): the client may give the BattleTag only some time after the login; its own friends window
    -- reads it again at these two
    BN_CONNECTED = function() mark(36) end,
    BN_INFO_CHANGED = function() mark(36) end,
    -- the talents in object 10 (2.2.0): a trait config or the talent points changed
    -- and object 35 (the tree's shape): read at once if it is not yet read whole, else nothing is read
    TRAIT_CONFIG_UPDATED = function() mark(10) mark(35) ns.talentsChanged = true end,
    PLAYER_TALENT_UPDATE = function() mark(10) ns.talentsChanged = true end,
    CHARACTER_POINTS_CHANGED = function() mark(10) ns.talentsChanged = true end,
    ACTIVE_TALENT_GROUP_CHANGED = function() mark(10) ns.talentsChanged = true end,   -- a dual-spec switch (2.4.0)
    SPELLS_CHANGED = function() mark(10) ns.bookChanged = true end,      -- a spell learned (2.6.0)
    LEARNED_SPELL_IN_SKILL_LINE = function() mark(10) ns.bookChanged = true end,   -- as the client's spellbook listens
    LEARNED_SPELL_IN_TAB = function() mark(10) ns.bookChanged = true end,
    PLAYER_ENTERING_WORLD = function(isLogin, isReload)   -- after every loading screen: an instance too
        mark(3) mark(10) mark(20) mark(21) mark(35)
        ns.Strip2.flightBack(plain(isReload) == true)
        -- the completed quests and the login's record only at a login or a reload, not at each instance
        if plain(isLogin) == true or plain(isReload) == true then
            mark(19)
            recordSeen()
            ns.Strip2.login(clock())
        end
        -- #201: the GUID back after a reload with none: its seen entry from the cache, once (review of #298)
        local g = ns.MyGuid()
        local s = g and type(db.seen) == "table" and db.seen[g]
        if g and (not s or s.fullName == nil) and ns.SavedFullName((whoNames())) then recordSeen() end
    end,
    BARBER_SHOP_OPEN = function() recordLooks() end,
    BARBER_SHOP_APPEARANCE_APPLIED = function() recordLooks() end,
    LOOT_OPENED = function() lootOpen = true ns.Strip2.windows.loot = true mark(28) end,
    LOOT_CLOSED = function() lootOpen = false ns.Strip2.windows.loot = false mark(28) end,
    AUCTION_HOUSE_SHOW = function() auctionOpen = true end,     -- 32768 (HelloLink 0.21.0.1): the frame's own events
    AUCTION_HOUSE_CLOSED = function() auctionOpen = false end,
    LOOT_SLOT_CLEARED = function() mark(28) end,
    MERCHANT_SHOW = function() ns.Strip2.windows.merchant = true mark(28) mark(29) end,
    MERCHANT_UPDATE = function() mark(28) end,
    MERCHANT_CLOSED = function() ns.Strip2.windows.merchant = false mark(28) mark(29) end,
    QUEST_DETAIL = function() ns.Strip2.windows.quest = "detail" mark(28) end,
    QUEST_PROGRESS = function() ns.Strip2.windows.quest = "progress" mark(28) end,   -- a quest turned in: its pages
    QUEST_COMPLETE = function() ns.Strip2.windows.quest = "complete" mark(28) end,
    LOOT_SLOT_CHANGED = function() mark(28) end,
    GET_ITEM_INFO_RECEIVED = function() if ns.Strip2.windows.merchant then mark(28) end end,   -- a merchant item's link that came late
    QUEST_FINISHED = function() ns.Strip2.windows.quest = false mark(28) end,
    -- the party section (HelloLink 0.23.1.10, docs/specs/685.md part A)
    GROUP_ROSTER_UPDATE = function()
        ns.Strip2.partyRoster()
        -- the party's level triples black now, in the handler: a capture never pairs the new roster with old colours
        if row and db.on then paintLevels(true) end
    end,
    UNIT_AURA = function(who) ns.Strip2.partyAura(who) end,
    PLAYER_REGEN_DISABLED = function() ns.Strip2.partyCombat() end,
    -- a strip move held in the fight (docs/specs/719.md, section 5): applied now, the aura area with it
    PLAYER_REGEN_ENABLED = function()
        local h = ns.Strip2.held
        ns.Strip2.held, ns.Strip2.heldNow = nil, nil
        if h then ns.StripSet(h[1], h[2], h[3]) end
    end,
    AUTOFOLLOW_BEGIN = function(name) ns.Strip2.followBegin(name) end,
    AUTOFOLLOW_END = function() ns.Strip2.followEnd() end,
    UI_SCALE_CHANGED = function() if row then repaint() end end,
    DISPLAY_SIZE_CHANGED = function() if row then repaint() end end,
    UI_ERROR_MESSAGE = function(kind)
        -- the count goes on; a number that cannot be read leaves the group unknown until the next error
        uiError = { error = num(plain(kind)), counter = (uiError.counter + 1) % 256 }
        if uiError.error then ns.Strip2.happen(nil, 2, uiError.error) end
    end,
    CHAT_MSG_LOOT = function(text, ...)
        -- Whose loot: by GUID (argument 12 of the event), never by name. The name in the
        -- message can have a family name that UnitName does not have (seen 13 Nov 2026).
        -- Only a GUID of the player's form counts: "" is no GUID (#201).
        local who, me = plain((select(11, ...))), ns.MyGuid()
        text = plain(text)
        if type(text) ~= "string" or type(who) ~= "string" or who ~= me then return end
        -- The full name (0.8.1): argument 2, when it is the first name, a space and a family name,
        -- at most 60 bytes. Kept under the GUID (argument 12, the player's: checked above).
        local full, name = guideText(plain((...)), 60), whoNames()
        if full and name and full:match("^(%S+)%s+%S") == name then
            if type(db.fullNames) ~= "table" then db.fullNames = {} end
            local saved = db.fullNames[who]
            if type(saved) ~= "table" or saved.fullName ~= full then
                db.fullNames[who] = { fullName = full, source = "loot", at = num(get("time")) }
                mark(10)
            end
            -- seen's entry under the GUID, also when the cache already had this name: a reload
            -- with no GUID wrote seen under "<name>-<realm>" only (#201)
            local s = type(db.seen) == "table" and db.seen[who]
            if type(s) ~= "table" or s.fullName ~= full then recordSeen() end
        end
        local item = tonumber(text:match("|Hitem:(%d+)"))
        if not item then return end
        loot = { counter = (loot.counter + 1) % 256, item = item, quantity = tonumber(text:match("|h|rx(%d+)")) or 1 }
        ns.Strip2.happen(nil, 1, item, loot.quantity)
        mark(4)
    end,
}

local function start()
    if type(_G.HelloLinkDB) ~= "table" then _G.HelloLinkDB = {} end
    db = _G.HelloLinkDB
    for k, v in pairs({ on = true, x = 0, y = 0, depth = "auto", dwell = 10, ramp = false, bits = 6, lanes = 1 }) do
        if db[k] == nil then db[k] = v end
    end
    -- format 3 only since HelloLink 2.0.0 (the owner, 22 Nov 2026: formats 1 and 2 are legacy): a
    -- saved format 1 or 2 is format 3 now
    db.format, db.formatRelease = 3, 3
    if db.size2 == nil then db.size2 = 1 end
    -- what Strip2.lua needs of this file (docs/specs/213.md)
    ns.Strip2.reads = { read = read, get = get, num = num, flag = flag, nameHash = nameHash, CLASSIFICATION = CLASSIFICATION,
        plain = plain, readAll = readAll, readInto = readInto, lookup = lookup, jsonString = jsonString, creatureId = creatureId }
    ns.Strip2.lootItem = function() return loot.item ~= 0 and loot.item or nil end
    ns.Strip2.reads.secret = function(v)
        local f = _G.issecretvalue
        return type(f) == "function" and f(v) and true or false
    end
    ns.Strip2.chunksOf = function(o)
        if o.chunks == nil or o.chunksOf ~= o.obj or o.chunksAt ~= chunkLen then
            o.chunks, o.chunksOf, o.chunksAt = chunksOf(o.obj) or false, o.obj, chunkLen
        end
        return o.chunks or nil
    end
    -- the session number: a counter kept across UI loads (section 4)
    db.session = (num(db.session) or math.random(1, 65535)) % 65535 + 1
    session, depth, loadedAt = db.session, ns.Strip2.top(), clock()
    looking = db.depth == "auto"
    if ns.AssistStrip then ns.AssistStrip(db.on) end
    curves = makeCurves()
    objects = {
        [1] = { text = function(o) return o.value end, every = 1 },   -- the question; nothing until one is typed
        [2] = { bin = function(b) return ns.Strip2.targetBin(b) end, every = 1, dirty = true }, [3] = { bin = function(b) return ns.Strip2.placeBin(b) end, every = 1, dirty = true },
        [4] = { bin = function(b, k) return ns.Strip2.bagsBin(b, k) end, every = 1, dirty = true }, [5] = { text = questsText, every = 2, dirty = true },
        [6] = { text = skillsText, every = 1, dirty = true },
        [7] = { text = waypointText, every = 1, dirty = true }, [8] = { bin = function(b) return ns.Strip2.restBin(b) end, every = 1, dirty = true },
        [9] = { bin = function(b) return ns.Strip2.routeBin(b) end, every = 2, dirty = true },
        [10] = { text = whoText, lite = function(o) return whoText(o, true) end, every = 1, dirty = true },
        [11] = { text = stepsText, lite = function(o) return stepsText(o, true) end, every = 2, dirty = true },
        [12] = { bin = function(b) return ns.Strip2.baselineBin(b) end, every = 1, dirty = true },
        [13] = { bin = function(b) return ns.Strip2.assistBin(b) end, every = 1, dirty = true },
        [14] = { bin = function(b, k) return ns.Strip2.gearBin(b, k) end, every = 2, dirty = true },
        [15] = { text = bagSlotsText, every = 2, dirty = true },
        [16] = { text = bankText, every = 2, dirty = true },
        [17] = { text = trainerText, every = 2, dirty = true },
        [18] = { text = hearthText, every = 1, dirty = true },
        [19] = { text = doneText, every = 2 },   -- not read until PLAYER_ENTERING_WORLD marks it
        [20] = { text = corpseText, every = 1, dirty = true },
        [21] = { text = repText, every = 2, gap = 2, dirty = true },
        [22] = { text = ahText, lite = function(o, cut) return ns.Strip2.ahPrices(o, cut) end, lites = 4, every = 2, gap = 2, dirty = true },
        [23] = { text = petText, every = 1, dirty = true },
        -- objects 24 to 27 (docs/specs/213.md, section 7)
        [24] = { bin = function(b, k) return ns.Strip2.unitsBin(b, k) end, binFormat = 6, every = 0.5, dirty = true },
        [25] = { text = function() return ns.Strip2.namesText() end, every = 5, dirty = true },
        -- 26 in shape revision 2 (#489): the pet's list and each aura's points, object format 4 (5 deflated)
        [26] = { bin = function(b) return ns.Strip2.aurasBin(b) end, binFormat = 4, every = 1, dirty = true },
        [27] = { bin = function(b) return ns.Strip2.cooldownsBin(b) end, every = 1, dirty = true },
        [28] = { text = function() return ns.Strip2.windowText() end, every = 1, dirty = true },   -- the open windows (#232, part D item 4)
        [29] = { text = function(o) return ns.Strip2.merchantText(o) end,
            stale = function(o) return ns.Strip2.merchantStale(o) end, wholeFirst = true, every = 0.5, dirty = true },   -- the merchant's whole read (#481)
        -- 30: the fight records (docs/specs/449.md), not here: its own cursor, HelloLink/Outbox.lua (ns.Fights).
        -- 31: HelloCast's manifest (#685). `key` false: "no change" until HelloCast's
        -- first set, so without it object 31 is never built and the frames are as before it (no directory entry, no chunks)
        [31] = { text = function(o) return ns.Strip2.castText(o) end, every = 0, dirty = true, key = false },
        -- 32: the aura area's manifest (docs/specs/719.md, section 6); absent (key false) until its first manifest
        [32] = { text = function(o)
            if not ns.AuraArea then return "null", false end
            return ns.AuraArea.manifestText(o)
        end, every = 0, dirty = true, key = false },
        -- 33: Syndicator's bank and mail (docs/specs/735.md), the first feed (S2.FEEDS); absent (key false) without Syndicator
        [33] = { text = function() return ns.Strip2.storesText() end, every = 2, gap = 2, dirty = true, key = false },
        -- 34: the sheet (docs/specs/489.md), present from the load; built at the next decision when marked (as 33), not
        -- again while its newest version has not gone whole (`waitSent`)
        [34] = { text = function() return ns.Strip2.sheetText() end, every = 1, dirty = true, waitSent = true },
        -- 35: the talent tree's shape, built as the feeds (marked by a login, a talent event and the safety net); its
        -- text is kept for the UI session once read whole, so a mark after that reads nothing. Absent (key false) until
        -- that first whole read, as 31 to 33 (S2.treeHead)
        [35] = { text = function() return ns.Strip2.treeText() end, every = 2, dirty = true, key = false },
        -- 36: the account and the register of its characters (#768); absent (key false) with no BNGetInfo; four lighter
        -- forms, each half the characters of the one before
        [36] = { text = function() return ns.Strip2.accountText() end, lite = function(_, cut) return ns.Strip2.accountText(cut) end,
            lites = 4, every = 2, dirty = true, key = false },
        -- 37: the answer to a waypoint from outside (#799); absent (key false) before the first request (S2.wayHead)
        [37] = { text = function() return ns.Strip2.wayText() end, every = 0, dirty = true, key = false },
    }
    row = CreateFrame("Frame", nil, UIParent)
    row:SetFrameStrata("TOOLTIP")
    row:SetFrameLevel(9000)
    repaint()
    row:SetScript("OnUpdate", onUpdate)
    if not db.on then row:Hide() end
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function(_, event, ...)
    if event == "ADDON_LOADED" then
        if ... ~= "HelloLink" or db then return end
        start()
        for name in pairs(EVENTS) do pcall(events.RegisterEvent, events, name) end
        return
    end
    local handler = EVENTS[event]
    if handler and db then handler(...) end
end)

----------------------------------------------------------------------
-- What HelloLink.lua calls
----------------------------------------------------------------------
-- /hlink send <text>: the question, object 1, sent in two rounds.
function ns.StripQuestion(text)
    if not db or not db.on then return false end
    local o = objects[1]        -- kept for the whole session: its version only ever counts up
    o.value, o.want, o.dirty = text, 2, true
    o.obj = nil                 -- the same text typed again is a new question
    return true
end

-- Sets one of the strip's settings as /hlink strip does, without a word in chat; false when the
-- words are none of its settings (the settings window calls it too).
function ns.StripSet(word, a, b)
    if not db then return false end
    -- the row's place or side in a fight, with the aura area on or still shown: held to the end of combat, as the
    -- area can move only then (docs/specs/719.md, section 5); the last one asked wins. A move made at once drops
    -- any held one, so that the end of combat never puts back an older place.
    local move = word == "at" and tonumber(a) and tonumber(b) or word == "size" and (a == "1" or a == "2" or a == "3" or a == "4")
    if move and inCombat() and ns.AuraArea and ns.AuraArea.holdsMoves() then
        ns.Strip2.held, ns.Strip2.heldNow = { word, a, b }, true
        return true
    end
    if move then ns.Strip2.held = nil end
    if word == "on" or word == "off" then
        local was = db.on
        db.on = word == "on"
        if db.on and not was then   -- only off to on (review of #572, round 2)
            ns.Strip2.unknownOpens()
            focusGap, focusNow = true, nil   -- the updates while off were not watched (0.23.1.4)
        end
        if db.on then row:Show(); repaint() else row:Hide() end
        if ns.AssistStrip then ns.AssistStrip(db.on) end
    elseif word == "at" and tonumber(a) and tonumber(b) then
        db.x, db.y = max(0, floor(tonumber(a))), max(0, floor(tonumber(b)))
        repaint()
    elseif word == "size" and (a == "1" or a == "2" or a == "3" or a == "4") then
        db.size2 = tonumber(a)
        repaint()
    elseif word == "depth" and (a == "auto" or a == "2" or a == "4") then
        db.depth = a == "auto" and "auto" or tonumber(a)
        looking = a == "auto"
        setDepth(ns.Strip2.top())
    elseif word == "ramp" and (a == "on" or a == "off") or word == "bits" and (a == "6" or a == "9" and db.ramp) then
        -- a row with a ramp (docs/specs/232.md, part C), off until its hour on the stream; 9 bits
        -- only with the ramp, so the ramp off is 6 bits again. A change starts at the settings' top.
        if word == "ramp" then db.ramp = a == "on" else db.bits = tonumber(a) end
        if not db.ramp then db.bits = 6 end
        looking = db.depth == "auto"
        depth = ns.Strip2.top()
        repaint()
    elseif word == "lanes" and (a == "1" or (a == "2" or a == "3" or a == "4") and ns.Strip2.side(db) == 1) then
        -- lanes (docs/specs/232.md, part C), 1 until their hour on the stream: more room for a
        -- frame, not more squares painted
        db.lanes = tonumber(a)
        repaint()
    elseif word == "dwell" and tonumber(a) and tonumber(a) >= 5 and tonumber(a) <= 100 then
        db.dwell = floor(tonumber(a))
    else
        return false
    end
    return true
end

-- The strip's settings now, for the settings window; nil before the strip is loaded.
function ns.StripState()
    if not db then return nil end
    return { on = db.on, x = db.x, y = db.y, size = ns.Strip2.side(db), depth = db.depth, dwell = db.dwell, depthNow = depth, format = db.format,
        ramp = db.ramp, bits = db.bits, lanes = db.lanes, room = chunkLen }
end

function ns.StripCommand(rest)
    if not db then return ns.say("the strip is not loaded yet.") end
    local word, a, b = rest:match("^(%S*)%s*(%S*)%s*(%S*)")
    -- refused, not the ramp turned on with it: the ramp is a switch of its own, under its own measure
    if word == "bits" and a == "9" and not db.ramp then
        return ns.say("9 bits a square needs the ramp: type /hlink strip ramp on first.")
    end
    if word == "lanes" and (a == "2" or a == "3" or a == "4") and ns.Strip2.side(db) ~= 1 then
        return ns.say("more than one lane needs squares of 1 pixel: type /hlink strip size 1 first.")
    end
    ns.Strip2.heldNow = nil
    if not ns.StripSet(word, a, b) then
        return ns.say("use /hlink strip on | off | at <x> <y> | size <1|2|3|4> | depth <auto|2|4> | dwell <5-100> | ramp <on|off> | bits <6|9> | lanes <1-4> (9 bits need the ramp; lanes need size 1)")
    end
    if ns.Strip2.heldNow then
        ns.Strip2.heldNow = nil
        return ns.say(("strip %s held to the end of combat: the aura area moves with the row then."):format(word))
    end
    ns.say(("strip %s at (%d, %d), %d pixels a square, depth %s (now %d), ramp %s, top %d bits, lanes %d, a chunk stays %.2f s, session %d."):format(
        db.on and "on" or "off", db.x, db.y, ns.Strip2.side(db), tostring(db.depth), depth, db.ramp and "on" or "off",
        db.bits, db.lanes, db.dwell / 100, session))
    -- the row's place, size and lanes leave no byte for a chunk: no object reaches a reader
    if db.on and chunkLen == 0 then
        ns.say("the row has no room for a chunk here, so no object reaches a reader: move it left (/hlink strip at) or, at 1 pixel, add lanes (/hlink strip lanes 4).")
    end
end
