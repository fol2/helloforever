-- The live-state strip's cost and its picture, in a stub client (#175).
-- Usage: lua tests/strip_perf_test.lua [print]
--
-- Thirty seconds of play at 60 frames a second: the character walks, the clock runs, the bags
-- change once a second, the target changes every five, and the client's compressor fails for
-- the first eight seconds. The strip draws format 3, the only format. Three things are held:
--   1. the picture: a sum over every square's colour after every frame equals the sum the
--      strip gave when it was taken, with what was added since (PICTURE below; `print` shows
--      the sum now);
--   2. the cost: the memory the strip asks for in a second of play stays under BUDGET_KB;
--   3. rule 4 of docs/specs/232.md: no more work than format 2's last measures (below).
-- The stub is the client as tests/strip1_addon_test.lua has it, cut to what the fast block and
-- the objects read. A time is printed and not held: it depends on the machine.
-- 1130383108 until #180; object 18 (the hearthstone) joined the carousel. With it left out of
-- the carousel (IDS 17) the sum is still 1130383108: only the new object changed the frames.
-- 1608759021 until 0.8.0: objects 19 to 23 joined, and object 15's containers gained "family".
-- With IDS 18 and the family left out of object 15 the sum is still 1608759021.
-- 846925534 until 0.8.1: object 10 gained "fullName" and "fullNameSource", object 11's steps
-- "elements". With those three left out the sum is still 846925534.
-- 1415256988 until 1.18.0: object 10 gained "guid" (spec 276). With it left out the sum is still
-- 1415256988.
-- 1793272289 until 1.19.0: object 10 gained "realmSaved". With it left out the sum is still 1793272289.
-- 1838906001 until 22 Nov 2026: those sums were format 1's picture. Formats 1 and 2 are legacy (the
-- owner, 22 Nov 2026): the picture is format 3's since, taken from HelloLink 1.26.0 (the same sum
-- in LuaJIT and Lua 5.5). Format 3's frames are held byte for byte by tests/vectors/strip3.json;
-- this sum holds that a change made for less work paints the same squares.
-- 1871189058 until 2.1.1: object 7 (the guide's waypoint) is asked for every 5th decision too. With
-- that line left out the sum is still 1871189058.
-- 602584988 until 2.2.0: object 10 gained "talents" (null in this stub). With it left out the sum is still
-- 602584988.
-- 1381538499 until 2.5.0: object 28 (the open windows, null in this play) is in every frame's directory.
-- With it left out (`S2.IDS` 27, no object 28) the sum is still 1381538499.
-- 1993121590 until 2.6.0: object 10 gained "spells" (null in this stub). With it left out the sum is still
-- 1993121590.
-- 1291469052 until 2.8.0: each frame has the time section (id 4), and object 24 goes as object format 4,
-- each unit with g and the pet's threat. With those left out the sum is still 1291469052.
-- 949710306 until #401: object 24 goes as object format 6 (shape revision 3), each nameplate with its six
-- range answers and the record's `range` (outside the raid the stub has no UnitIsConnected, so the units' flags are unknown and no plate is asked).
-- 1106220927 until the redesign of #411: `range`'s seq and clock are the last drawn frame's, and the raid's
-- measured time adds a bag item (54321).
-- 328967922 until #481: object 29 (the merchant's whole read, null in this play) is in every frame's directory
-- and looked for every 0.5 s (the scan keeps ids 1 to 28). With it left out (`S2.IDS` 28) the sum is still 328967922.
-- 689977039 until HelloLink 0.23.1.6: the soft section (id 8), the stub's soft interact target a creature of entry 1984,
-- is in every frame. With it left out (no soft section) the sum is still 689977039.
-- 1474164233 until HelloLink 0.23.1.10: the party section (id 13), the player alone in this play, is in every frame,
-- right after the directory.
-- 281092846 until HelloLink 0.23.1.13: the threat section (id 14), 15 bytes, is in every frame right after the party
-- section (the stub's target and threat answers as they are).
-- 887900294 until HelloLink 0.23.1.17: the fight section (id 15), 6 bytes, is in every frame right after the threat
-- section (RA2; the stub's pet, target and threat answers as they are).
-- 563596756 until HelloLink 0.23.1.20: object 34 (the sheet, #489) is in every frame's directory and in every round,
-- and object 26 goes as object format 4 (shape revision 2).
local PICTURE = "1353495988"   -- with a press every 0.5 s (#406)
local BUDGET_KB = 20          -- a second of play; before #175 the strip asked for 133 (LuaJIT, no JIT), 449 (Lua 5.5)
local FPS, SECONDS = 60, 30

if jit then jit.off() end   -- luacheck: ignore 113 (LuaJIT: a compiled trace asks for memory of its own)

local fails, n = 0, 0
local function check(name, cond, detail)
  n = n + 1; if not cond then fails = fails + 1 end
  print((cond and "PASS " or "FAIL ") .. name .. (not cond and detail and ("\n  got: " .. tostring(detail)) or ""))
end

-- ---------------- the stub client ----------------
local now, wall = 1000.0, 1794516378
GetTime = function() return now end
time = function() return wall end
SlashCmdList = {}
C_Timer = { After = function() end }
local SECRET = setmetatable({}, { __tostring = function() return "<secret>" end })
issecretvalue = function(v) return v == SECRET end
-- the client's UseAction and hooksecurefunc (#406): a press every 0.5 s goes in the ring as kind 8
UseAction = function() end
hooksecurefunc = function(name, hook) local f = _G[name]; _G[name] = function(...) f(...); hook(...) end end
GetPhysicalScreenSize = function() return 2560, 1440 end

local textures, frames = {}, {}
local painted = 0   -- (squares painted: the count of SetColorTexture calls, docs/specs/232.md rule 4)
local function widget()
  local w = { shown = true, x = 0, y = 0, r = -1, g = -1, b = -1 }
  for _, m in ipairs({ "SetFrameStrata", "SetFrameLevel", "ClearAllPoints", "RegisterEvent", "UnregisterEvent" }) do w[m] = function() end end
  function w:SetScript(kind, fn) self[kind] = fn end
  function w:GetEffectiveScale() return 0.7 end
  function w:SetSize(a, b) self.w, self.h = a, b end
  function w:SetPoint(point, to, toPoint, x, y) self.point, self.to, self.toPoint, self.x, self.y = point, to, toPoint, x or 0, y or 0 end
  function w:SetColorTexture(r, g, b) self.r, self.g, self.b = r, g, b; painted = painted + 1 end
  function w:Show() self.shown = true end
  function w:Hide() self.shown = false end
  function w:CreateTexture() local t = widget(); t.parent = self; textures[#textures + 1] = t; return t end
  return w
end
CreateFrame = function() local f = widget(); frames[#frames + 1] = f; return f end
UIParent = widget()

local P = { health = 868, healthMax = 1158, power = 1100, powerMax = 1335, level = 29, xp = 2004, xpMax = 64000,
  money = 7800, x = 0.5, free = 12 }
local T = { name = "Wetlands Crocolisk", level = 23, health = 99, healthMax = 803 }
UnitExists = function(u) return u == "player" or u == "target" or u == "pet" or u == "targettarget" end
UnitHealth = function() return SECRET end
UnitHealthMax = function(u) if u == "target" then return SECRET end return u == "pet" and 1355 or P.healthMax end
UnitPower = function() return SECRET end
UnitPowerMax = function() return P.powerMax end
UnitPowerType = function() return 2 end
UnitLevel = function(u) return u == "target" and T.level or P.level end
UnitXP = function() return P.xp end
UnitXPMax = function() return P.xpMax end
UnitAffectingCombat = function() return true end
UnitIsDeadOrGhost = function() return false end
UnitIsDead = function() return false end
IsMounted = function() return false end
IsResting = function() return false end
IsIndoors = function() return false end
IsSwimming = function() return false end
IsFlying = function() return false end
ChatEdit_GetActiveWindow = function() return nil end
UnitIsAFK = function() return false end
UnitGUID = function(u) if u == "player" then return "Player-1-0000ABCD" end return "Creature-0-1-1-1-1984-0000ABCDEF" end
UnitReaction = function() return 4 end
UnitName = function(u) return u == "target" and T.name or "FakeHunter" end
GetRealmName = function() return "TestRealm" end
UnitCanAttack = function() return true end
UnitClassification = function() return "normal" end
UnitCreatureType = function() return "Beast" end
UnitIsTapDenied = function() return false end
UnitIsPlayer = function() return false end
UnitIsUnit = function(a, b) return a == "targettarget" and b == "pet" end
UnitDetailedThreatSituation = function(u) if u == "player" then return false, 1, 57.6, 60, 1000 end return true, 3, 100, 100, 5000 end
UnitCastingInfo = function() end
UnitChannelInfo = function() end
C_Map = { GetBestMapForUnit = function() return 1437 end,
  GetPlayerMapPosition = function() return { GetXY = function() return P.x, 0.25 end } end }
GetPlayerFacing = function() return math.pi / 2 end
GetMoney = function() return P.money end
local BAG = { { itemID = 2318, stackCount = 14 }, { itemID = 4234, stackCount = 3 } }
C_Container = { GetContainerNumFreeSlots = function(b) return b == 0 and P.free or 0, 0 end,   -- free, the family (0.8.0)
  GetContainerNumSlots = function(b) return b == 0 and 16 or 0 end,
  GetContainerItemInfo = function(b, s) return b == 0 and BAG[s] or nil end }
GetInventoryItemID = function(_, slot) if slot == 0 then return nil end return 2504 end
GetInventoryItemLink = function() return "|cff9d9d9d|Hitem:2504::::::::29:::::|h[x]|h|r" end
GetInventoryItemDurability = function() return 50, 60 end
UnitClass = function() return "Hunter", "HUNTER", 3 end
UnitRace = function() return "Night Elf", "NightElf", 4 end
GetWeaponEnchantInfo = function() return true, 598400, 0, 0 end
GetRealZoneText = function() return "Wetlands" end
GetSubZoneText = function() return "Black Channel Marsh" end
IsInInstance = function() return false, "none" end
GetInstanceInfo = function() return "Eastern Kingdoms", "none", 0, "", 0, 0, false, 0, 0 end
Enum = { LuaCurveType = { Step = 1 }, BankType = { Character = 0, Guild = 1, Account = 2 } }
CreateColor = function(r, g, b, a) return { GetRGBA = function() return r, g, b, a end } end
C_CurveUtil = { CreateColorCurve = function()
  local c = { pts = {} }
  function c:SetType() end
  function c:AddPoint(x, colour) self.pts[#self.pts + 1] = { x, colour } end
  function c:at(v) local best = self.pts[1][2]; for _, p in ipairs(self.pts) do if p[1] <= v then best = p[2] end end return best end
  return c
end }
UnitHealthPercent = function(u, _, curve)
  if u == "target" then return curve:at(T.health / T.healthMax) end
  if u == "pet" then return curve:at(1258 / 1355) end
  return curve:at(P.health / P.healthMax)
end
UnitPowerPercent = function(_, _, _, curve) return curve:at(P.power / P.powerMax) end
local QUESTS = { { isHeader = true, title = "Wetlands" },
  { questID = 471, title = "Apprentice's Duties", objectives = { { text = "Giant Crocolisk Skin: 3/6", finished = false, numFulfilled = 3, numRequired = 6 } } } }
C_QuestLog = { GetNumQuestLogEntries = function() return #QUESTS end, GetInfo = function(i) return QUESTS[i] end,
  GetQuestObjectives = function(id) for _, q in ipairs(QUESTS) do if q.questID == id then return q.objectives end end end,
  IsFailed = function() return false end }
local SKILLS = { { isHeader = true, name = "Professions" }, { name = "Skinning", skillRank = 120, skillMaxRank = 150, skillID = 393 } }
C_SkillInfo = { GetNumSkillLines = function() return #SKILLS end, GetSkillLineInfo = function(i) return SKILLS[i] end }
C_AddOns = { LoadAddOn = function() HelloLink_Inbox = { seq = 0, text = "" }; return true end }
-- A compressor that fails for the first eight seconds and then gives a shorter text (not a
-- real Deflate stream: the strip does not look inside). The objects go as they are at first
-- (format 0), and the same texts go again compressed, as new versions, once it answers.
C_EncodingUtil = { CompressString = function(text)
  if now < 1008 then error("the compressor is busy") end
  return text:sub(2)
end }

-- ---------------- the addon ----------------
-- The session number and the objects' first versions: one sequence in every Lua (math.random
-- gives another in Lua 5.1 than in LuaJIT for the same seed).
local seed = 7
math.random = function(low, high)   -- luacheck: ignore 122
  seed = seed * 16807 % 2147483647
  return low + seed % (high - low + 1)
end
local ns = {}
local first = #frames
assert(loadfile("HelloLink/HelloLink.lua"))("HelloLink", ns)
assert(loadfile("HelloLink/Assist.lua"))("HelloLink", ns)
assert(loadfile("HelloLink/Strip.lua"))("HelloLink", ns)
local events, row
for i = first + 1, #frames do
  if frames[i].OnEvent then events = frames[i] end
end
-- a first load: format 3, the only format
HelloLinkDB = {}
events.OnEvent(events, "ADDON_LOADED", "HelloLink")
for i = first + 1, #frames do
  if frames[i].OnUpdate then row = frames[i] end
end
assert(row, "the strip's row")

-- A sum over every square as it is on the screen: where it is and how large (in thousandths
-- of a UI unit; a square hangs by its top left corner from the row's), whether it and the row
-- are shown, and its colour in sixths (the palette's
-- thirds and the digits' halves are whole sixths; the client's colours here too).
local function picture(sum)
  sum = (sum * 31 + (row.shown and 1 or 0) + math.floor(row.x * 1000 + 0.5) * 3 + math.floor(-row.y * 1000 + 0.5) * 5
    + ((row.point == "TOPLEFT" and row.toPoint == "TOPLEFT" and row.to == UIParent) and 0 or 104729)) % 2147483647   -- the row hangs by its top left corner from the screen's
  for i = 1, #textures do
    local t = textures[i]
    local v = t.shown and (math.floor(t.r * 6 + 0.5) * 49 + math.floor(t.g * 6 + 0.5) * 7 + math.floor(t.b * 6 + 0.5) + 1) or 0
    local at = math.floor(t.x * 1000 + 0.5) + math.floor(-t.y * 1000 + 0.5) * 7 + math.floor((t.w or 0) * 1000 + 0.5) * 11
      + math.floor((t.h or 0) * 1000 + 0.5) * 13
      + ((t.point == "TOPLEFT" and t.toPoint == "TOPLEFT" and t.to == row) and 0 or 104729)
    sum = (sum * 31 + v * (at % 65521 + 1)) % 2147483647
  end
  return sum
end

local function frame(k)
  now = now + 1 / FPS
  if k % FPS == 0 then
    wall = wall + 1
    P.free = 12 - (k / FPS) % 3
    events.OnEvent(events, "BAG_UPDATE")
    if (k / FPS) % 5 == 0 then
      T.name = (k / FPS) % 10 == 0 and "Wetlands Crocolisk" or "Mottled Raptor"
      events.OnEvent(events, "PLAYER_TARGET_CHANGED")
    end
  end
  if k % (2 * FPS) < FPS then P.x = 0.3 + (k % 997) / 4000 end   -- walks for a second, stands for a second
  if k % (FPS / 2) == 0 then UseAction(1 + (k / (FPS / 2)) % 12) end   -- a press every 0.5 s (#406)
  row.OnUpdate(row, 1 / FPS)
end

local sum = 0
for k = 1, 5 * FPS do frame(k) sum = picture(sum) end        -- the first seconds: every object is built
collectgarbage("collect")
collectgarbage("stop")
local kb = collectgarbage("count")
local spent = 0
for k = 5 * FPS + 1, (5 + SECONDS) * FPS do
  local c = os.clock()
  frame(k)
  spent = spent + os.clock() - c
  sum = picture(sum)
end
local asked = (collectgarbage("count") - kb) / SECONDS
collectgarbage("restart")

print(("the strip: %.1f KB asked for in a second of play, %.2f ms of work in a second of play"):format(asked, spent / SECONDS * 1000))

-- ---------------- the same play with the 0.8.0 sources full (review of #192) ----------------
-- A guide of 30 steps (RXP and its saved progress, orphans, targets), 60 reputations, 480
-- completed quests, Auctionator with a price for each item, sixteen items in the bags, a pet.
-- The memory a second and the slowest frame are printed; the memory is held to FULL_KB.
local FULL_KB = 30
do
  local reads = { rep = 0, done = 0, ah = 0, targets = 0 }
  local steps = {}
  for i = 1, 30 do
    local elements = {}
    for e = 1, 8 do elements[e] = { tag = e % 2 == 0 and "accept" or "goto", questId = 1000 + i * 10 + e, zone = 1437, x = 40, y = 50 } end
    elements[9] = { tag = "isQuestTurnedIn", questIds = { 2000 + i, 2001 + i } }
    steps[i] = { index = i, text = ("Kill |cFFFF5722Young Tigers|r and go north %d "):format(i):rep(5), elements = elements, completed = i < 5 }
  end
  RXP = { currentGuide = { name = "29-32 Duskwood", key = "RXP|Duskwood", steps = steps },
    arrowFrame = { element = { zone = 1437, x = 40, y = 50, step = steps[5] } },
    orphanedList = { [783] = { questID = 783 }, [33] = { questID = 33 }, [7] = { questID = 7 } },
    targeting = { GetCurrentTargets = function() reads.targets = reads.targets + 1 return { "Defias Thug" }, { "Murloc", "Raptor" }, {}, {} end } }
  RXPCData = { guideProgress = { ["RXP|Duskwood"] = { step = 5 } } }
  local reps = {}
  for i = 1, 60 do reps[i] = { factionID = i, name = "Faction " .. i, reaction = 4 + i % 4, currentStanding = i * 100,
    currentReactionThreshold = 0, nextReactionThreshold = 9000, isWatched = i == 3, isHeader = i % 10 == 1 } end
  C_Reputation = { GetNumFactions = function() reads.rep = reads.rep + 1 return #reps end, GetFactionDataByIndex = function(i) return reps[i] end }
  local done = {}
  for i = 1, 480 do done[i] = 480 * 3 - i * 3 end
  C_QuestLog.GetAllCompletedQuestIDs = function() reads.done = reads.done + 1 return done end
  local onScan
  Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) return id * 7 end,
    GetAuctionAgeByItemID = function(_, id) if id == 3003 then reads.ah = reads.ah + 1 end return 1 end, RegisterForDBUpdate = function(_, fn) onScan = fn end } } }
  for i = 3, 16 do BAG[i] = { itemID = 3000 + i, stackCount = i } end
  HasPetUI = function() return true, true end
  GetPetExperience = function() return 1200, 5600 end
  C_DeathInfo = { GetCorpseMapPosition = function() return nil end }
  events.OnEvent(events, "PLAYER_ENTERING_WORLD", true, false)
  local base = 35 * FPS
  local function fullFrame(k)
    if k % (3 * FPS) == 0 then events.OnEvent(events, "UPDATE_FACTION") end
    if k % (5 * FPS) == 0 and onScan then onScan() end
    frame(k)
  end
  for k = base + 1, base + 5 * FPS do fullFrame(k) end
  collectgarbage("collect")
  collectgarbage("stop")
  local fullKb, slowest, fullSpent = collectgarbage("count"), 0, 0
  for k = base + 5 * FPS + 1, base + (5 + SECONDS) * FPS do
    local c = os.clock()
    fullFrame(k)
    local d = os.clock() - c
    fullSpent, slowest = fullSpent + d, math.max(slowest, d)
  end
  local fullAsked = (collectgarbage("count") - fullKb) / SECONDS
  collectgarbage("restart")
  print(("full sources: %.1f KB asked for in a second of play, %.2f ms of work in a second, the slowest frame %.2f ms")
    :format(fullAsked, fullSpent / SECONDS * 1000, slowest * 1000))
  check(("each full source was read (reputations %d, completed quests %d, Auctionator %d, targets %d)"):format(reads.rep, reads.done, reads.ah, reads.targets),
    reads.rep > 1 and reads.done == 1 and reads.ah > 1 and reads.targets > 1)
  check(("with the 0.8.0 sources full a second of play asks for under %d KB"):format(FULL_KB), fullAsked < FULL_KB, ("%.1f KB"):format(fullAsked))
end
-- ---------------- rule 4: no more work than format 2 (docs/specs/232.md, sections 5 and 7) ----------------
-- Format 3 is the only format (the owner, 22 Nov 2026): it is held to format 2's last measures,
-- fixed bars, not to a run of format 2 beside it.
-- Squares painted and curve calls are the same on every Lua. The bars: format 2 painted 759
-- squares a second in this play and 944 in the raid; it asked the curves 6,300 times in its run of
-- 35 s in the play (180 a second) and 3,600 times in the 30 s of the raid (120 a second).
-- Memory differs by Lua. MEMORY_KB is format 2's 11.2 KB a second in this play (section 7; LuaJIT
-- and the MacBook Pro's Lua 5.1), where format 3 asks for about 8 KB, 28 % under it. CI's Lua 5.1
-- on Ubuntu gives larger numbers (format 2 15.2 KB there): format 3 asked for 10.0 KB there (CI run
-- 45076706204, 22 Nov 2026, after a warm-up of 5 s and with the refresh on every 5th decision,
-- both more work than here), 11 % under the bar, against about 1 % between two runs there
-- (LESSONS, #266). RAID_KB is format 2's 14.1 KB in the raid (section 5, rule 4, measured): format 3
-- asks for about 9.6 KB here and asked for 13.2 KB on CI in that run, 6 % under it.
local SQUARES, CURVES, MEMORY_KB = 759, 180, 11.2            -- the test play: format 2's measures
local RAID_SQUARES, RAID_CURVES, RAID_KB = 1035, 120, 14.6   -- the raid of 40 and 12 nameplates; squares: 944 and
-- the action ring of #406 (a press every 0.5 s: 920 to 994 squares a second, measured 1 Dec 2026; docs/specs/406.md, section 6);
-- KB: 14.1 and the same presses (CI's Lua 5.1 gave 14.3 KB with them, 1 Dec 2026; LuaJIT here 10.4 to 10.6).
-- From #489 the squares checked against RAID_SQUARES are the mean of three runs of the raid's play at three start
-- times: format 2's 944 was one run, two runs differ by about 3 % after the warm-up (below), and one run is a sample
-- of the carousel's phase, not of the work; a mean over phases measures the work.
-- RAID_SQUARES 1020 until #489 (#743). The three phases take the same inputs: the test's own random sequence reset to
-- where the first run began, and the same bag change after each warm-up. Their mean was 1018 on main (1016, 1035,
-- 1005; CI run 49154847925, probe PR #745) and 1032 with #743 (1035, 1022, 1039; CI run 49154790158), a measured
-- cost of +14 a second for #743 as a whole. 1035 is main's mean plus that cost (1018 + 14 = 1032), rounded up to the
-- next 5 (docs/specs/406.md, section 6). The part is not attributed: a run without object 34 alone gave 1013 against
-- 991 with it (CI run 49150107012), inside the spread of about 30 between single runs. An earlier measure, whose
-- extra phases had other inputs, gave 1008 on main (CI run 49151052207, #744) and 1022 with #743 (CI run
-- 49150616389), the same +14, and a bar of 1025 (review of #743 after its approval).
-- Each run's counts start after a warm-up of 20 s. After 5 s the carousel still sends what the run
-- before left it (new versions of large objects, the refresh round's place), and the squares of
-- two runs of the same play differed by up to 9 % (a raid: 887, 966, 1037); after 20 s they differ
-- by about 3 %.
local WARM = 20
do
  local function measure(base, onStart)
    for k = base + 1, base + WARM * FPS do frame(k) end
    if onStart then onStart() end   -- the counts of a run start after its warm-up
    collectgarbage("collect")
    collectgarbage("stop")
    local before, work, paints, slowest = collectgarbage("count"), 0, painted, 0
    for k = base + WARM * FPS + 1, base + (WARM + SECONDS) * FPS do
      local c = os.clock()
      frame(k)
      local d = os.clock() - c
      work, slowest = work + d, math.max(slowest, d)
    end
    local kb = (collectgarbage("count") - before) / SECONDS
    collectgarbage("restart")
    return kb, work / SECONDS * 1000, (painted - paints) / SECONDS, slowest * 1000
  end
  -- in a party of four, the client's colour curve asked no more often (review of #227); the player and the four are
  -- also the party section's five units (HelloLink 0.23.1.10, docs/specs/685.md, A4) in the squares measures below
  local realExists, realPercent, calls = UnitExists, UnitHealthPercent, 0
  local party = { party1 = true, party2 = true, party3 = true, party4 = true }
  UnitExists = function(u) return party[u] or realExists(u) end
  UnitHealthPercent = function(u, a, curve) calls = calls + 1 return realPercent(party[u] and "player" or u, a, curve) end
  -- an action bar of 51 spells, as the hunter's (the probe of 20 Nov 2026), for object 27
  local cooldown = { startTime = 0, duration = 0, isActive = false, isOnGCD = false, isEnabled = true }
  GetActionInfo = function(slot) if slot <= 51 then return "spell", 1000 + slot, "spell" end end
  C_Spell = C_Spell or {}
  C_Spell.GetSpellName = function(id) return "Spell " .. id end
  C_ActionBar = C_ActionBar or {}
  C_ActionBar.GetActionCooldown = function() return cooldown end
  local partyNow, samples, fives = ns.Strip2.partyNow, 0, 0
  ns.Strip2.partyNow = function(state)
    partyNow(state)
    samples, fives = samples + 1, fives + (state.party and state.party.units == 31 and 1 or 0)
  end
  local three, threeMs, threePaints, threeSlow = measure(160 * FPS, function() calls = 0 end)
  ns.Strip2.partyNow = partyNow
  check("the squares are measured with a party section of five units (docs/specs/685.md, A4)",
    samples > 0 and fives == samples and ns.Strip2.partyIn == true, ("%d of %d"):format(fives, samples))
  local threeCalls = calls / SECONDS
  -- the ramp row at 6 bits (docs/specs/232.md, part C): the same play as the drawn row above
  ns.StripSet("ramp", "on")
  local ramp, rampMs, rampPaints = measure(220 * FPS)
  ns.StripSet("bits", "9")      -- the 9-bit row: 8 levels, the same frames in fewer squares
  local nine, nineMs, ninePaints = measure(280 * FPS)
  ns.StripSet("ramp", "off")
  -- 4 lanes on the drawn row at the full width (docs/specs/232.md, part C, "Lanes"): the same play as
  -- the drawn row above, whose frames fit lane 1
  ns.StripSet("lanes", "4")
  local lanes, lanesMs, lanesPaints = measure(340 * FPS)
  ns.StripSet("lanes", "1")
  -- a raid of 40 and 12 nameplates (docs/specs/232.md, rule 4)
  local raid = {}
  for i = 1, 40 do raid["raid" .. i] = true end
  for i = 1, 12 do raid["nameplate" .. i] = true end
  -- the client's deflate here makes a text about a sixth as long (a raid's units: 1,975 bytes of
  -- binary to 279 deflated, part E), so object 24 fits what one version may send and goes whole
  local realGUID, realName, realZip, realLevel, reads, sent = UnitGUID, UnitName, C_EncodingUtil, UnitLevel, {}, {}
  -- the raid's levels change every 5 s: object 24 has new versions to send in the measured time
  UnitLevel = function(u) if raid[u] then return 60 + math.floor(now / 5) % 2 end return realLevel(u) end
  C_EncodingUtil = { CompressString = function(text) return text:sub(1, math.ceil(#text / 6)) end }
  local realNext, bags, objsRef, startBags, keptSlot = ns.Strip2.nextSend, {}, nil, nil, nil
  ns.Strip2.nextSend = function(sending, ids, objects, ...)
    objsRef = objects
    local s = realNext(sending, ids, objects, ...)
    if s and s.id == 24 then   -- each version's object format, chunk count and the chunks drawn
      local v = sent[s.version] or { format = s.chunks[1][1], count = #s.chunks, drawn = {}, n = 0 }
      if not v.drawn[s.index] then v.drawn[s.index], v.n = true, v.n + 1 end
      sent[s.version] = v
    end
    return s
  end
  -- the bags (#401): a chunk counts only when the frame that carries it goes up. frame3 builds a frame
  -- with the chunk being sent; noteFrame comes only for a frame that went up (review of #411)
  local realFrame3, realNote, carried = ns.Strip2.frame3, ns.Strip2.noteFrame, nil
  ns.Strip2.frame3 = function(bytes, session, dwell, seq, state, sending, objects, ...)
    carried = nil
    if sending and sending.id == 4 and sending.chunks and sending.chunks[sending.index] then
      local o = objects[4]
      carried = { version = sending.version, index = sending.index, count = #sending.chunks,
        chunk = sending.chunks[sending.index], obj = o and o.version == sending.version and o.obj or nil }
    end
    return realFrame3(bytes, session, dwell, seq, state, sending, objects, ...)
  end
  ns.Strip2.noteFrame = function(...)
    local c = carried
    if c then
      local v = bags[c.version] or { count = c.count, chunks = {}, n = 0, obj = c.obj }
      if not v.chunks[c.index] then v.chunks[c.index], v.n = c.chunk, v.n + 1 end
      bags[c.version] = v
    end
    return realNote(...)
  end
  -- #401: the twelve plates are hostile creatures (UnitIsConnected given, so their flags are known)
  -- and are asked their six range answers, which change every 5 s (with the raid's levels) while the
  -- player walks
  local realConnected, realCID, realGetCVar = UnitIsConnected, CheckInteractDistance, GetCVar
  local realInRange, realItemInRange, realSpellInfo = C_Spell.IsSpellInRange, C_Item and C_Item.IsItemInRange, C_Spell.GetSpellInfo
  local rangeAsks = {}
  -- each plate's asks by check: the four interaction distances, the spell, the item
  local function asked(u, what)
    local a = rangeAsks[u] or {}
    rangeAsks[u] = a
    a[what] = true
  end
  UnitIsConnected = function() return true end
  CheckInteractDistance = function(u, i) asked(u, i) return (math.floor(now / 5) + i) % 2 == 0 end
  C_Spell.IsSpellInRange = function(_, u) asked(u, "spell") return math.floor(now / 5) % 2 == 0 end
  local autoShot = { minRange = 8, maxRange = 35 }   -- kept: the stub makes no table a call
  C_Spell.GetSpellInfo = function(id) if id == 75 then return autoShot end end
  C_Item = C_Item or {}
  C_Item.IsItemInRange = function(_, u) asked(u, "item") return true end
  GetCVar = function(name) if name == "nameplateMaxDistance" then return "41" end end
  UnitExists = function(u) return raid[u] or realExists(u) end
  UnitGUID = function(u)
    local r, p = u:match("^raid(%d+)$"), u:match("^nameplate(%d+)$")
    if r == "40" or p == "12" then reads[u] = (reads[u] or 0) + 1 end
    if r then return ("Player-1-%08X"):format(tonumber(r)) end
    if p then return ("Creature-0-1-2-3-%d-%010X"):format(1000 + tonumber(p), tonumber(p)) end
    return realGUID(u)
  end
  UnitName = function(u)
    local r, p = u:match("^raid(%d+)$"), u:match("^nameplate(%d+)$")
    return r and ("Member" .. r) or p and ("Raid Dummy " .. p) or realName(u)
  end
  UnitHealthPercent = function(u, a, curve) calls = calls + 1 return realPercent(raid[u] and "player" or u, a, curve) end
  -- the run reads the 40th member and the 12th nameplate, and sends object 24 whole, deflated binary
  local raidSeed = seed   -- the test's own random sequence at the run's start: the phase runs below start from it too
  local raidKb, raidMs, raidPaints, raidSlow = measure(400 * FPS, function()
    calls, reads, sent, bags, rangeAsks = 0, {}, {}, {}, {}
    startBags = objsRef and objsRef[4] and objsRef[4].version
    -- a bag change made in the measured time: an item no earlier version holds (54321, 77 of it)
    keptSlot, BAG[16] = BAG[16], { itemID = 54321, stackCount = 77 }
  end)
  BAG[16] = keptSlot
  local raidCalls = calls / SECONDS
  local formats, whole, refused = {}, false, false
  for _, v in pairs(sent) do
    formats[#formats + 1] = v.format .. ":" .. v.n .. "/" .. v.count
    whole = whole or (v.n == v.count and v.format == 7)   -- object 24 deflated (format 7 from #401; 5, 3 before)
    refused = refused or v.format == 254
  end
  check(("in a raid of 40, the strip reads the 40th member and the 12th nameplate (%d, %d)")
    :format(reads.raid40 or 0, reads.nameplate12 or 0), (reads.raid40 or 0) > 0 and (reads.nameplate12 or 0) > 0)
  check(("in a raid of 40, the strip draws a version of object 24 whole, every chunk, deflated (format:drawn/chunks %s)")
    :format(table.concat(formats, " ")), whole and not refused)
  local platesAsked = 0
  for i = 1, 12 do
    local a, all = rangeAsks["nameplate" .. i] or {}, true
    for _, what in ipairs({ 1, 2, 3, 4, "spell", "item" }) do all = all and a[what] == true end
    if all then platesAsked = platesAsked + 1 end
  end
  check(("in a raid of 40, each of the 12 hostile plates is asked all six range checks (%d of 12, #401)"):format(platesAsked),
    platesAsked == 12)
  local bagsWhole = 0
  for ver, v in pairs(bags) do
    -- a version of the measured time's change, every chunk on a frame that went up, the chunks joined
    -- its bytes: they hold item 54321 and its 77 (zigzag LEB128: e2 d0 06, then 9a 01)
    if ver ~= startBags and v.n == v.count and v.obj then
      local same, at, bytes = true, 0, {}
      for k = 1, v.count do
        local c = v.chunks[k]
        for i = 1, #c do at = at + 1; same = same and c[i] == v.obj[at]; bytes[at] = ("%02x"):format(c[i]) end
      end
      if same and at == #v.obj and table.concat(bytes):find("e2d0069a01", 1, true) then bagsWhole = bagsWhole + 1 end
    end
  end
  check(("in a raid of 40 with changing range answers, a bags version of a change made in it still goes whole (%d, #401)"):format(bagsWhole),
    bagsWhole > 0)
  -- #489: the raid's squares are the mean over three phases of the carousel: the run above (base 400) and the same
  -- play twice more, each with its own warm-up, the same inputs as the first: the test's own random sequence reset to
  -- where the first run began, and the same bag change after the warm-up (bases 460 and 510). They run only after
  -- every check of the first run, whose records (reads, sent, bags, range asks) they would otherwise add to (review of
  -- #743). The KB and the curves keep the first run.
  local function raidSquaresAt(base)
    seed = raidSeed
    local kept
    local _, _, squares = measure(base, function() kept, BAG[16] = BAG[16], { itemID = 54321, stackCount = 77 } end)
    BAG[16] = kept
    return squares
  end
  local raidPhases = { raidPaints, raidSquaresAt(460 * FPS), raidSquaresAt(510 * FPS) }
  local raidMean = (raidPhases[1] + raidPhases[2] + raidPhases[3]) / 3
  UnitGUID, UnitName, C_EncodingUtil, ns.Strip2.nextSend, UnitLevel = realGUID, realName, realZip, realNext, realLevel
  ns.Strip2.frame3, ns.Strip2.noteFrame = realFrame3, realNote
  UnitIsConnected, CheckInteractDistance, GetCVar = realConnected, realCID, realGetCVar
  C_Spell.IsSpellInRange, C_Spell.GetSpellInfo = realInRange, realSpellInfo
  if C_Item then C_Item.IsItemInRange = realItemInRange end
  print(("a raid of 40: %.1f KB, %.2f ms, %.0f squares, %.0f curve calls a second, slowest update %.2f ms")
    :format(raidKb, raidMs, raidPaints, raidCalls, raidSlow))
  check(("in a raid of 40, a second asks for at most %.1f KB (rule 4)"):format(RAID_KB), raidKb <= RAID_KB, ("%.1f KB"):format(raidKb))
  print(("a raid of 40, squares a second at three phases: %.0f, %.0f, %.0f; mean %.0f")
    :format(raidPhases[1], raidPhases[2], raidPhases[3], raidMean))
  check(("in a raid of 40, at most %d squares are painted a second, the mean of three phases (rule 4)"):format(RAID_SQUARES),
    raidMean <= RAID_SQUARES, ("%.0f"):format(raidMean))
  check(("in a raid of 40, the client's colour curves are asked at most %d times a second (rule 4)"):format(RAID_CURVES),
    raidCalls <= RAID_CURVES, raidCalls)
  -- out of combat, the same party of five (docs/specs/685.md, A4): a scan is made for each unit whose kept scan was
  -- dropped. party2's harmful auras fail after a readable one, so its scan is made again every frame.
  local realCombat = UnitAffectingCombat
  local AURA, auraReads = { name = "Shadow Word: Pain", dispelName = "Magic" }, {}   -- kept: the stub makes no table
  UnitAffectingCombat = function() return false end
  C_UnitAuras = { GetAuraDataByIndex = function(u, i, filter)
    auraReads[u] = (auraReads[u] or 0) + 1
    if filter ~= "HARMFUL" then return nil end
    if i == 1 then return AURA end
    if u == "party2" then error("no", 0) end
    return nil
  end }
  UnitExists = function(u) return party[u] or realExists(u) end
  local calm, calmMs, calmPaints = measure(560 * FPS)   -- 460 until #489's two runs of the raid (460, 510)
  -- the section alone, 600 frames with the collector stopped: no table a frame (a table is 32 bytes or more)
  local st = {}
  for _ = 1, 10 do ns.Strip2.partyNow(st) end
  collectgarbage("collect")
  collectgarbage("stop")
  local bytes0, player0, party20 = collectgarbage("count"), auraReads.player or 0, auraReads.party2 or 0
  for _ = 1, 600 do ns.Strip2.partyNow(st) end
  local grown = (collectgarbage("count") - bytes0) * 1024
  collectgarbage("restart")
  local sp = st.party
  check("out of combat, 600 frames of the party section with a scan that fails every frame ask for no table (under 1 KB)",
    grown < 1024, ("%.0f bytes"):format(grown))
  check("out of combat, the failing scan is made again every frame and the whole ones are kept",
    (auraReads.party2 or 0) - party20 >= 600 * 3 and (auraReads.player or 0) == player0,
    ("party2 %d, player %d reads"):format((auraReads.party2 or 0) - party20, (auraReads.player or 0) - player0))
  check("out of combat, the party of five: party1's scan known, party2's not known, its auras 0",
    sp ~= nil and sp.units == 31 and sp.known[2] >= 192 and sp.auras[2] >= 128 and sp.known[3] < 64 and sp.auras[3] == 0,
    sp and ("units %d, known %d %d, auras %d %d"):format(sp.units, sp.known[2], sp.known[3], sp.auras[2], sp.auras[3]))
  UnitAffectingCombat, C_UnitAuras = realCombat, nil
  UnitExists, UnitHealthPercent = realExists, realPercent
  print(("format 3: %.1f KB, %.2f ms, %.0f squares painted a second, %.0f curve calls a second; slowest update %.2f ms")
    :format(three, threeMs, threePaints, threeCalls, threeSlow))
  -- docs/specs/232.md, rule 4. The Lua time is printed, not held: it is the machine's, and format 3
  -- spends it to make every frame whole (section 5, rule 4, as measured).
  check(("a second of play asks for at most %.1f KB (rule 4)"):format(MEMORY_KB), three <= MEMORY_KB, ("%.1f KB"):format(three))
  check(("at most %d squares are painted a second (rule 4)"):format(SQUARES), threePaints <= SQUARES, ("%.0f"):format(threePaints))
  check(("the client's colour curves are asked at most %d times a second (rule 4)"):format(CURVES), threeCalls <= CURVES, threeCalls)
  -- rule 4 for the ramp row, the 9-bit row and lanes: the same bars as the drawn row, and no more
  -- than 5 % over the drawn row's own run (review of #309). They differ from it by about 3 % either
  -- way, the carousel's place in its round, so the margin is 5 %, not the 2 % of format 2's days.
  local function bars(name, kb, paints, squaresToo)
    check(("%s: a second of play asks for at most %.1f KB (rule 4)"):format(name, MEMORY_KB), kb <= MEMORY_KB, ("%.1f KB"):format(kb))
    check(("%s: at most %d squares are painted a second (rule 4)"):format(name, SQUARES), paints <= SQUARES, ("%.0f"):format(paints))
    check(("%s: no more memory a second than the drawn row (within 5 %%)"):format(name), kb <= three * 1.05,
      ("%.1f KB against %.1f KB"):format(kb, three))
    if squaresToo then
      check(("%s: no more squares a second than the drawn row (within 5 %%)"):format(name), paints <= threePaints * 1.05,
        ("%.0f against %.0f"):format(paints, threePaints))
    end
  end
  print(("format 3, ramp row at 6 bits: %.1f KB, %.2f ms, %.0f squares painted a second"):format(ramp, rampMs, rampPaints))
  bars("the ramp row at 6 bits", ramp, rampPaints, true)
  print(("format 3, 9-bit row: %.1f KB, %.2f ms, %.0f squares painted a second"):format(nine, nineMs, ninePaints))
  bars("the 9-bit row", nine, ninePaints)
  -- 9 bits: the same frames in two thirds of the squares (docs/specs/232.md, part C); the margin of
  -- 10 % is the 3 % above and more
  check("the 9-bit row paints at least 10 % fewer squares a second than the drawn row", ninePaints <= threePaints * 0.9,
    ("%.0f against %.0f"):format(ninePaints, threePaints))
  -- lanes: more room for a frame, not more squares painted
  print(("format 3, 4 lanes: %.1f KB, %.2f ms, %.0f squares painted a second"):format(lanes, lanesMs, lanesPaints))
  bars("4 lanes", lanes, lanesPaints, true)
  print(("format 3, a party of five out of combat: %.1f KB, %.2f ms, %.0f squares painted a second")
    :format(calm, calmMs, calmPaints))
  bars("a party of five out of combat", calm, calmPaints, true)
  -- #449 step (b) (docs/plans/449.md, section 3 (b)): object 30, HelloForever's fight records, a p95 record (1,788
  -- object bytes: 14 chunks of 128) stored every 40 s of play, in the drawn row's play with its party of five, from its
  -- own warm-up. The record is stored as `d1:` (deflated, then base64): its object bytes are high-entropy, as deflate
  -- gives, made here by Park-Miller from a fixed seed (as HelloForever/Fights.lua's test record). Squares are painted
  -- only where a colour changes (Strip.lua's `paint`), so a record of one repeated byte would paint too few (review
  -- of #754, round 1). The stub's base64 decode gives its input back: the blob after `d1:` is the deflated bytes.
  -- This bounds the strip's paint work only; "play not slowed" is the game's own frame rate, measured live in step
  -- (d) (GetFramerate).
  local box = loadfile("HelloLink/Outbox.lua")
  check("#449: HelloLink/Outbox.lua is there (object 30's cursor)", box ~= nil)
  if box then
    box("HelloLink", ns)
    local raw, x = {}, 449
    for i = 1, 1785 do   -- the content: the object is the format byte, these 1,785 bytes and 2 check bytes
      x = x * 16807 % 2147483647   -- Park-Miller: exact in a double, the same bytes in every Lua
      raw[i] = string.char(x % 256)
    end
    local p95 = "d1:" .. table.concat(raw)
    C_EncodingUtil.DecodeBase64 = function(s) return s end
    UnitExists = function(u) return party[u] or realExists(u) end
    UnitHealthPercent = function(u, a, curve) return realPercent(party[u] and "player" or u, a, curve) end
    HelloForeverOutbox = { counts = { left = 0, table = 0, tooLarge = 0, bad = 0, stored = {} } }
    local realNext, nextPut, puts, sent, shifts = ns.Strip2.nextSend, 0, 0, 0, 0
    ns.Strip2.nextSend = function(...)
      if now >= nextPut then   -- a record stored every 40 s (HelloForever's put, not its code)
        nextPut, puts = now + 40, puts + 1
        local b = HelloForeverOutbox
        b[#b + 1] = { key = "hf1-test-" .. puts, rev = 1, data = p95, storedAt = wall, sends = 0, nextAt = wall }
      end
      local s = realNext(...)
      if s and s.id == 30 then
        sent = sent + 1
        -- object 30 comes into the directory with a send's first chunk and leaves it after the last
        if s.index == 1 then shifts = shifts + 1 end
        if s.index == s.count then shifts = shifts + 1 end
      end
      return s
    end
    local realFrame3, longest = ns.Strip2.frame3, 0
    ns.Strip2.frame3 = function(...)
      local n = realFrame3(...)
      if n > longest then longest = n end
      return n
    end
    local kb, ms, paints = measure(620 * FPS, function() sent, shifts, longest = 0, 0, 0 end)
    ns.Strip2.nextSend, ns.Strip2.frame3 = realNext, realFrame3
    UnitExists, UnitHealthPercent, C_EncodingUtil.DecodeBase64 = realExists, realPercent, nil
    -- The bound, from the frame's layout. A row paints 3 bytes as 4 squares, in groups from the frame's first byte,
    -- and only a group whose bytes changed; B bytes in a row touch at most ceil(B / 3) + 1 groups.
    -- - Each chunk of object 30, twice (put up, then cleared or painted over by the next frame): its section, the
    --   chunk's head (6 bytes: id, version, index, count, size), its bytes (the chunk length) and its check (2):
    --   4 * (ceil((8 + len) / 3) + 1) squares. Once: the seq (bytes 5 and 6: one group) and the fixed check (2 bytes:
    --   two groups) of a frame that would else be the same: 12 squares.
    -- - Each send's start and end: object 30's 3 bytes come into or leave the directory, which moves every byte after
    --   it. The directory starts after the head (8) and the fast section (2 + 67): every group from byte 78 to the
    --   longest frame of the run, 4 * (ceil((longest - 77) / 3) + 1) squares. The directory's length byte is in it.
    -- Rule 4's bar holds the other objects' work.
    local len = ns.Fights.room
    local perChunk = 2 * 4 * (math.ceil((8 + len) / 3) + 1) + 12
    local perShift = 4 * (math.ceil((longest - 77) / 3) + 1)
    local bar = SQUARES + (sent * perChunk + shifts * perShift) / SECONDS
    print(("format 3 with a p95 fight record (d1:, high-entropy) every 40 s, party of five: %.1f KB, %.2f ms, %.0f squares painted a second, %d chunks of object 30 (chunks of %d), %d directory changes, longest frame %d bytes; bound %d + (%d x %d + %d x %d) / %d = %.0f")
      :format(kb, ms, paints, sent, len, shifts, longest, SQUARES, sent, perChunk, shifts, perShift, SECONDS, bar))
    check(("#449: object 30's chunks go in the measured time (%d)"):format(sent), sent >= 14)
    check(("#449: with a p95 fight record every 40 s a second asks for at most %.1f KB (rule 4)"):format(MEMORY_KB),
      kb <= MEMORY_KB, ("%.1f KB"):format(kb))
    check(("#449: with a p95 fight record every 40 s at most %.0f squares a second: %d, and object 30's own from the frame's layout")
      :format(bar, SQUARES), paints <= bar, ("%.0f"):format(paints))
  end
end
if arg[1] == "print" then print("PICTURE = " .. sum) end
check("the picture is PICTURE: format 3's strip of HelloLink 2.8.0", tostring(sum) == PICTURE, sum)
check(("a second of play asks for under %d KB"):format(BUDGET_KB), asked < BUDGET_KB, ("%.1f KB"):format(asked))
print(("== %d checks, %d failed"):format(n, fails))
os.exit(fails == 0 and 0 or 1)
