-- HelloLink's object 30 (#449 step (b); docs/plans/449.md sections 2.1, 2.2 and 2.4): the fight records of
-- HelloForever's outbox (`HelloForeverOutbox`) sent on the strip by HelloLink/Outbox.lua, the share of the decisions
-- with the carousel (S2.nextSend's cursor), and object 30 in the directory.
-- Usage: lua tests/hellolink_fights_test.lua
--
-- S1 to S8 and S10: the scheduler; D1 to D3: the directory; L1: the latency budget. S9 is tests/strip1_addon_test.lua,
-- which stays green unchanged. D3's frame (chunk 40 of 64) is kept here, not in tests/vectors/strip3.json, until the
-- reader takes 64 chunks of object 30 (step (c)): the reader's tests read every frame of that file with a limit of 12.
-- The stub client is the least that HelloLink.lua and Strip.lua need to load and draw (no squares are read here).
local fails, n = 0, 0
local function check(name, cond, detail)
  n = n + 1; if not cond then fails = fails + 1 end
  print((cond and "PASS " or "FAIL ") .. name .. (not cond and detail and ("\n  got: " .. tostring(detail)) or ""))
end
-- each part runs on its own: a part that raises fails, and the next part still runs
local function part(name, fn)
  local ok, err = pcall(fn)
  if not ok then check(name .. " (raised: " .. tostring(err) .. ")", false) end
end

-- ---------------- the stub client ----------------
local now, T = 1000.0, 1797260000   -- GetTime and time()
GetTime = function() return now end
time = function() return T end
SlashCmdList = {}
C_Timer = { After = function() end }
GetPhysicalScreenSize = function() return 2560, 1440 end
local frames = {}
local function widget()
  local w = { shown = true }
  for _, m in ipairs({ "SetFrameStrata", "SetFrameLevel", "ClearAllPoints", "SetSize", "SetPoint", "SetColorTexture",
    "Show", "Hide", "UnregisterEvent", "RegisterEvent" }) do w[m] = function() end end
  function w:SetScript(kind, fn) self[kind] = fn end
  function w:GetEffectiveScale() return 0.7 end
  function w:CreateTexture() return widget() end
  return w
end
CreateFrame = function() local f = widget(); frames[#frames + 1] = f; return f end
UIParent = widget()
-- the client's DecodeBase64: a plain decoder; it raises on a character that is not base64
local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local function b64encode(s)
  local out = {}
  for i = 1, #s, 3 do
    local a, b, c = s:byte(i, i + 2)
    local v = a * 65536 + (b or 0) * 256 + (c or 0)
    local q = { math.floor(v / 262144) % 64, math.floor(v / 4096) % 64, math.floor(v / 64) % 64, v % 64 }
    out[#out + 1] = B64:sub(q[1] + 1, q[1] + 1) .. B64:sub(q[2] + 1, q[2] + 1)
      .. (b and B64:sub(q[3] + 1, q[3] + 1) or "=") .. (c and B64:sub(q[4] + 1, q[4] + 1) or "=")
  end
  return table.concat(out)
end
C_EncodingUtil = { DecodeBase64 = function(s)
  local out, bits, acc = {}, 0, 0
  for i = 1, #s do
    local ch = s:sub(i, i)
    if ch == "=" then break end
    local v = B64:find(ch, 1, true)
    if not v then error("not base64") end
    acc, bits = acc * 64 + v - 1, bits + 6
    if bits >= 8 then
      bits = bits - 8
      out[#out + 1] = string.char(math.floor(acc / 2 ^ bits) % 256)
      acc = acc % 2 ^ bits
    end
  end
  return table.concat(out)
end }

-- ---------------- the addon ----------------
local ns = {}
assert(loadfile("HelloLink/HelloLink.lua"))("HelloLink", ns)
local outboxFile = loadfile("HelloLink/Outbox.lua")   -- before Strip.lua, as in the TOC
check("HelloLink/Outbox.lua is there and listed in the TOC before Strip.lua", outboxFile ~= nil
  and (io.open("HelloLink/HelloLink.toc"):read("*a"):find("Outbox.lua\nStrip.lua", 1, true)) ~= nil)
local function fresh()   -- a new cursor, as at a load: no send, no version yet
  if outboxFile then outboxFile("HelloLink", ns) end
  return ns.Fights
end
fresh()
assert(loadfile("HelloLink/Strip.lua"))("HelloLink", ns)
local S2 = ns.Strip2
local events, row
for _, f in ipairs(frames) do if f.OnEvent then events = f end end
HelloLinkDB = { session = 4710 }   -- the session goes one up at the load: 4711
events.OnEvent(events, "ADDON_LOADED", "HelloLink")
for _, f in ipairs(frames) do if f.OnUpdate then row = f end end
local function tick(dt) now = now + dt; row.OnUpdate(row, dt) end

-- ---------------- helpers ----------------
local DWELL = 0.125   -- exact in binary: the decisions' times never drift
local function counts() return { left = 0, table = 0, tooLarge = 0, bad = 0, stored = {} } end
local function newBox() HelloForeverOutbox = { counts = counts() } return HelloForeverOutbox end
-- HelloForever's put (HelloForever/Outbox.lua, not its code): an entry due now
local function put(key, data, rev)
  local b = HelloForeverOutbox
  local e = { key = key, rev = rev, data = data, storedAt = T, sends = 0, nextAt = T }
  b[#b + 1] = e
  return e
end
-- a `j1:` blob whose object (format byte, the text, 2 check bytes) is `size` bytes
local function blob(size, fill)
  return "j1:" .. '{"v":4,"pad":"' .. (fill or "x"):rep(size - 3 - 16) .. '"}'
end
local function sums(s, first, last)
  local s1, s2 = 0, 0
  for i = first or 1, last or #s do s1 = (s1 + s:byte(i)) % 255; s2 = (s2 + s1) % 255 end
  return s1, s2
end
local function objectBytes(fmt, content)
  local s = string.char(fmt) .. content
  return s .. string.char(sums(s))
end
local function S() return S2.carousel end
local function id(c) return c and ("%d:%d.%d%s"):format(c.id, c.version, c.index, c.new and "n" or "r") or "-" end

-- One decision at `now` + DWELL: S2.nextSend with object 30's cursor (or none); the chunk is put on the row at once.
-- Returns the chunk and whether the carousel decided (false: object 30's forced turn).
local sending
local function decide(objs, ids, refresh, chunks, cursor)
  now = now + DWELL
  sending = S2.nextSend(sending, ids, objs, refresh, chunks, now, DWELL, cursor)
  if sending then sending.till = now end
  return sending, not cursor or S().since > 0
end
-- A run starts afresh: the carousel's state, chunks of 128, a new cursor (when the run has one), the start phase.
local function start(cursor, since, idle)
  sending = nil
  if cursor then cursor = fresh() end
  S2.resetSending()
  S2.laidOut(128)
  S().since, S().idle = since or 0, idle or 0
  return cursor
end

-- The wire bytes of the frame for a chunk (S2.frame3, no state, no other object): id, version, index, count and the
-- chunk's bytes as a string, and the directory as "id:version" in order.
local frameBuf = {}
local function wire(chunk, objs)
  local len = S2.frame3(frameBuf, 4711, 10, 1, {}, chunk, objs or {}, S2.IDS, nil, nil, nil)
  local dir, at = {}, 8 + 2 + 67   -- the head, the fast section
  local dlen = frameBuf[at + 2]
  for k = at + 3, at + 2 + dlen, 3 do dir[#dir + 1] = frameBuf[k] .. ":" .. (frameBuf[k + 1] * 256 + frameBuf[k + 2]) end
  local c = S2.fx + 3
  if not chunk then return nil, table.concat(dir, " ") end
  local size, b = frameBuf[c + 5], {}
  for k = 1, size do b[k] = string.char(frameBuf[c + 5 + k]) end
  return { id = frameBuf[c], version = frameBuf[c + 1] * 256 + frameBuf[c + 2], index = frameBuf[c + 3],
    count = frameBuf[c + 4], bytes = table.concat(b), len = len }, table.concat(dir, " ")
end

-- the objects of a test: id -> chunk count; `chunks(o)` gives each one's list
local function objects(spec)
  local objs, lists = {}, {}
  for oid, count in pairs(spec) do
    objs[oid] = { obj = { oid }, version = 1, changedAt = 0 }
    lists[oid] = {}
    for k = 1, count do lists[oid][k] = { oid, k } end
  end
  local function chunks(o) for oid, x in pairs(objs) do if x == o then return lists[oid] end end end
  return objs, chunks
end

-- ---------------- S1: the tick-driven order keeps with object 30 ----------------
-- A busy carousel driven by its own tick: object 3 (12 chunks) gets a new version every 3rd tick, 24 (2 chunks) and 7
-- at their own builds, 5 is in the refresh round. Sends once again are time-driven (1 s), not tick-driven: they are
-- cleared after each decision, in both runs. An entry is always due.
local function busyRun(cursor, since, decisions)
  local objs, chunks = objects({ [3] = 12, [24] = 2, [7] = 1, [5] = 1 })
  objs[5].sent = 1
  local lastTick
  local builds = {}   -- decision -> the id built at it (24 or 7)
  local k = 0
  local function refresh(oid)
    local o, t = objs[oid], S().tick
    if t ~= lastTick then
      lastTick = t
      if t % 3 == 0 then objs[3].version, objs[3].changedAt = objs[3].version + 1, t end
    end
    if oid == 24 or oid == 7 then
      o.version, o.changedAt = o.version + 1, t
      builds[k] = oid
    end
  end
  cursor = start(cursor, since)
  local log = {}   -- each decision: { carousel = bool, chunk = text, tick, idle }
  for d = 1, decisions do
    k = d
    local c, byCarousel = decide(objs, 28, refresh, chunks, cursor)
    for _, o in pairs(objs) do o.againAt = nil end
    log[d] = { carousel = byCarousel, chunk = (c and c.id ~= 30) and id(c) or "empty", is30 = c and c.id == 30,
      tick = S().tick, idle = S().idle, three = c and c.id == 3 and c.new and c.index or nil }
  end
  return log, builds
end
part("S1", function()
  for since = 0, 2 do
    local F = fresh()
    newBox()
    for i = 1, 60 do put("hf1-s1-" .. i, blob(600)) end   -- 5 chunks each: an entry always due
    local with, builds = busyRun(F, since, 600)
    local without = busyRun(nil, 0, 600)
    local list, c, forced, gaps, lastForced, worstGap = {}, 0, 0, true, nil, nil
    local same, counters = true, true
    for d = 1, #with do
      local w = with[d]
      if w.carousel then
        c = c + 1
        local o = without[c]
        if w.chunk ~= o.chunk then same = false; list[#list + 1] = d .. ": " .. w.chunk .. " / " .. o.chunk end
        if w.tick ~= o.tick or w.idle ~= o.idle then counters = false end
      else
        forced = forced + 1
        if lastForced then
          local between = 0
          for e = lastForced + 1, d - 1 do if with[e].carousel then between = between + 1 end end
          if between < 2 then gaps, worstGap = false, between end
        end
        lastForced = d
      end
    end
    check(("S1 (since %d): the carousel's chunks (id, version, index, new) in %d decisions equal the run without object 30")
      :format(since, c), same and c > 300, table.concat(list, "; "):sub(1, 300))
    check(("S1 (since %d): S.tick and S.idle at each carousel decision equal the run without object 30"):format(since), counters)
    check(("S1 (since %d): %d forced turns, each two carousel decisions after the last one"):format(since, forced),
      gaps and forced > 100, worstGap)
    -- spans: two builds of 24 (or 7), and a 12-chunk send of object 3 from chunk 1 to chunk 12
    local function span(a, b)
      local cc = 0
      for e = a, b do if with[e].carousel then cc = cc + 1 end end
      return b - a + 1, cc
    end
    local worst, spans = nil, 0
    for _, which in ipairs({ 24, 7 }) do
      local last
      for d = 1, #with do
        if builds[d] == which then
          if last then
            local D, cc = span(last, d)
            spans = spans + 1
            if D > cc + math.floor(cc / 2) + 1 then worst = ("%d builds %d to %d: %d decisions for %d"):format(which, last, d, D, cc) end
          end
          last = d
        end
      end
    end
    local sends, first = 0, nil
    for d = 1, #with do
      local three = with[d].three
      if three == 1 then first = d end
      if three == 12 and first then
        local D, cc = span(first, d)
        sends = sends + 1
        if D > cc + math.floor(cc / 2) + 1 then worst = ("object 3 from %d to %d: %d decisions for %d"):format(first, d, D, cc) end
        first = nil
      end
    end
    check(("S1 (since %d): %d spans of 24's and 7's builds and %d 12-chunk sends each take at most c + floor(c/2) + 1 decisions")
      :format(since, spans, sends), not worst and spans > 20 and sends > 3, worst)
  end
end)

-- ---------------- S2: a quiet carousel: every empty decision is object 30's ----------------
part("S2", function()
  local F = fresh()
  newBox()
  for i = 1, 3 do put("hf1-s2-" .. i, blob(1788)) end
  local objs, chunks = objects({ [5] = 1 })
  objs[5].sent = 1
  F = start(F, 0)
  local ok, refreshes, thirty, bad = true, 0, 0, nil
  for d = 1, 40 do
    local c = decide(objs, 28, function() end, chunks, F)
    for _, o in pairs(objs) do o.againAt = nil end
    if not c then ok, bad = false, d .. ": empty"
    elseif c.id == 30 then thirty = thirty + 1
    elseif c.id == 5 and not c.new then refreshes = refreshes + 1
    else ok, bad = false, d .. ": " .. id(c) end
  end
  check(("S2: a quiet carousel: each decision is object 30's or the refresh round's (%d and %d of 40)"):format(thirty, refreshes),
    ok and refreshes >= 3 and thirty + refreshes == 40, bad)
end)

-- ---------------- S3: an object's own new send keeps its version through forced turns ----------------
part("S3", function()
  local F = fresh()
  for _, oid in ipairs({ 29, 31, 32, 33, 34, 2 }) do
    newBox()
    put("hf1-s3", blob(4013))   -- 32 chunks: object 30 has work the whole time
    local objs, chunks = objects({ [oid] = 5 })
    local function refresh(rid)
      local o = objs[rid]
      if o and o.dirty then o.dirty, o.version, o.changedAt = false, o.version + 1, now end
    end
    F = start(F, 0)
    local versions, forcedIn, built, chunk1, done = {}, 0, nil, nil, false
    for _ = 1, 40 do
      if oid >= 33 then objs[oid].dirty = true end           -- marked at every decision
      if oid == 2 then objs[2].dirty, objs[2].soon = true, true end   -- the target lost at every decision
      local c, byCarousel = decide(objs, 34, refresh, chunks, F)
      if c and c.id == oid and c.new and not done then
        if c.index == 1 then chunk1 = true end
        if chunk1 then
          versions[#versions + 1] = c.version
          if c.index == 5 then done, built = true, objs[oid].version end
        end
      elseif chunk1 and not done and not byCarousel then
        forcedIn = forcedIn + 1
      end
    end
    local one = #versions == 5
    for i = 2, #versions do one = one and versions[i] == versions[1] end
    check(("S3: object %d marked new at every look: its 5-chunk send with %d forced turns between keeps its version to the end (%s; built %s)")
      :format(oid, forcedIn, table.concat(versions, " "), tostring(built)), one and forcedIn >= 1 and built == versions[1])
  end
end)

-- object 30's chunks of a run with no other object: every decision is object 30's
local function quiet(F, decisions, each)
  local got = {}
  for d = 1, decisions do
    local c = decide({}, 34, function() end, function() end, F)
    if c and c.id == 30 then got[#got + 1] = { version = c.version, index = c.index, count = c.count, d = d } end
    if each then each(d, c) end
  end
  return got
end

-- ---------------- S4: a new chunk length mid-send ----------------
part("S4", function()
  local F = fresh()
  newBox()
  local e = put("hf1-s4", blob(1788))
  F = start(F, 0)
  local got = quiet(F, 5)
  S2.laidOut(100)   -- the row laid out again: chunks of 100
  local after = quiet(F, 1)[1]
  check(("S4: a new chunk length mid-send gives chunk 1 of a new version (%s.%s of %s after %d.%d)"):format(
    tostring(after and after.version), tostring(after and after.index), tostring(after and after.count),
    got[5] and got[5].version or -1, got[5] and got[5].index or -1),
    #got == 5 and after and after.index == 1 and after.version == (got[5].version + 1) % 65536 and after.count == 18)
  check("S4: the cut send does not count (sends 0)", e.sends == 0)
  quiet(F, 18)
  check("S4: the send at the new length counts once it ends (sends 1)", e.sends == 1, e.sends)
end)

-- ---------------- S4 (room 0): a cut send leaves the directory until a new send starts ----------------
-- (review of #754, round 1) A row laid out with no room for a chunk cuts the send: object 30's version leaves the
-- directory at once, and comes back as the next version with the new send's first chunk.
part("S4 room 0", function()
  local F = fresh()
  newBox()
  local e = put("hf1-s4-room0", blob(1788))
  F = start(F, 0)
  local got = quiet(F, 5)
  local v = got[5] and got[5].version
  local _, before = wire(nil)
  S2.laidOut(0)   -- the row laid out again with no byte for a chunk
  local _, cut = wire(nil)
  local cutVersion = F.version()
  local none = quiet(F, 3)
  local _, still = wire(nil)
  S2.laidOut(128)
  local after = quiet(F, 1)[1]
  local _, again = wire(nil)
  check(("S4 room 0: the send's version is in the directory while it runs (%s)"):format(before),
    v ~= nil and before:find("30:" .. v, 1, true) ~= nil)
  check(("S4 room 0: at the cut the directory names no object 30, nor while the row has no room (%s; %s; %d chunks)")
    :format(cut, still, #none), not cut:find("30:", 1, true) and not still:find("30:", 1, true) and #none == 0
    and cutVersion == nil)
  check(("S4 room 0: room again: chunk 1 of the next version, in the directory (%s.%s; %s)"):format(
    tostring(after and after.version), tostring(after and after.index), again),
    after and after.index == 1 and after.version == (v + 1) % 65536
    and again:find("30:" .. after.version, 1, true) ~= nil and e.sends == 0)
end)

-- ---------------- S11: the row started afresh mid-send ----------------
-- (review of #754, round 1) S2.resetSending (a new size, place, depth or scale): the send starts again at chunk 1 as
-- a new version; `sends` stays; the old version leaves the directory at once.
part("S11", function()
  local F = fresh()
  newBox()
  local e = put("hf1-s11", blob(1788))
  F = start(F, 0)
  local got = quiet(F, 5)
  local v = got[5] and got[5].version
  S2.resetSending()
  local _, cut = wire(nil)
  local after = quiet(F, 1)[1]
  check(("S11: after resetSending mid-send: chunk 1 of a new version, of the same count (%s.%s of %s after %s.5)")
    :format(tostring(after and after.version), tostring(after and after.index), tostring(after and after.count),
    tostring(v)), after and after.index == 1 and after.version == (v + 1) % 65536 and after.count == 14)
  check(("S11: the old version leaves the directory at the reset (%s)"):format(cut), not cut:find("30:", 1, true))
  check("S11: the cut send does not count (sends 0)", e.sends == 0, e.sends)
  quiet(F, 14)
  check("S11: the new send counts once it ends (sends 1)", e.sends == 1, e.sends)
end)

-- ---------------- S12: the version wraps from 65535 to 0 ----------------
part("S12", function()
  newBox()
  put("hf1-s12-a", blob(500))   -- 4 chunks each
  put("hf1-s12-b", blob(500))
  local F = start(true, 0)
  local realRandom = math.random
  math.random = function() return 65534 end   -- luacheck: ignore 122 (the load's random start: 65534, so 65535)
  local got = quiet(F, 8)
  math.random = realRandom                    -- luacheck: ignore 122
  check(("S12: the version after 65535 is 0 (%s, %s)"):format(tostring(got[1] and got[1].version),
    tostring(got[5] and got[5].version)), #got == 8 and got[1].version == 65535 and got[4].version == 65535
    and got[5].version == 0 and got[5].index == 1)
end)

-- ---------------- S5: a higher rev cuts the send; a newer due entry waits ----------------
part("S5", function()
  local F = fresh()
  newBox()
  local a = put("hf1-s5", blob(1788), 1)
  F = start(F, 0)
  local first = quiet(F, 5)
  -- HelloForever stores the record again, rev 2, in place; another record comes too
  a.rev, a.data, a.storedAt, a.sends, a.nextAt = 2, blob(1000, "y"), T, 0, T
  put("hf1-s5-other", blob(500))
  local rest = quiet(F, 20)
  local v2 = rest[1] and rest[1].version
  local ok = rest[1] and rest[1].index == 1 and rest[1].count == 8 and v2 == (first[5].version + 1) % 65536
  for k = 2, 8 do ok = ok and rest[k].version == v2 and rest[k].index == k end
  check("S5: a higher rev cuts the send: chunk 1 of a new version of the new rev, to its end", ok)
  check(("S5: the newer due entry waits for the send under way, then goes (%s)"):format(
    rest[9] and (rest[9].version .. "." .. rest[9].index .. " of " .. rest[9].count) or "none"),
    rest[9] and rest[9].index == 1 and rest[9].count == 4 and rest[9].version == (v2 + 1) % 65536)
  check("S5: the rev 2 send counted (sends 1)", a.sends == 1, a.sends)
end)

-- ---------------- S6: a never-sent entry before a due retry ----------------
part("S6", function()
  local F = fresh()
  newBox()
  local retry = put("hf1-s6-retry", blob(600))   -- 5 chunks
  retry.sends, retry.storedAt, retry.nextAt = 1, T - 500, T - 100
  put("hf1-s6-new", blob(300))                  -- 3 chunks
  F = start(F, 0)
  local got = quiet(F, 9)
  check(("S6: a never-sent entry goes before a due retry (counts %s, %s)"):format(got[1] and got[1].count or "-",
    got[4] and got[4].count or "-"), got[1] and got[1].count == 3 and got[4] and got[4].count == 5 and got[4].index == 1)
end)

-- ---------------- S7: three sends: at storedAt, then 30 s and 5 min after each send ends ----------------
part("S7", function()
  local F = fresh()
  local b = newBox()
  local t0 = T
  local e = put("hf1-s7", blob(600))
  F = start(F, 0)
  local starts, ends, lastSends = {}, {}, 0
  local base = now
  for _ = 1, 8 * 400 do
    T = t0 + math.floor(now + DWELL - base)   -- time() at the decision
    local c = decide({}, 34, function() end, function() end, F)
    if c and c.id == 30 and c.index == 1 then starts[#starts + 1] = T end
    if (e.sends or 0) > lastSends then lastSends = e.sends; ends[#ends + 1] = T end
  end
  local inBox = false
  for i = 1, #b do inBox = inBox or b[i] == e end
  -- a send ends at the decision after its last chunk (T counts whole seconds of this run)
  check(("S7: the first send at storedAt (%s), the second 30 s after the first ends (%s, %s), the third 5 min after the second (%s, %s)")
    :format(tostring(starts[1] and starts[1] - t0), tostring(ends[1] and ends[1] - t0), tostring(starts[2] and starts[2] - t0),
      tostring(ends[2] and ends[2] - t0), tostring(starts[3] and starts[3] - t0)),
    #starts == 3 and starts[1] == t0 and starts[2] == ends[1] + 30 and starts[3] == ends[2] + 300)
  check(("S7: the entry leaves the outbox after its third send (sends %d, %d left)"):format(e.sends, #b), e.sends == 3 and not inBox)
  T = t0 + 1000
end)

-- ---------------- S8: the forms ----------------
-- the object bytes of the next send, joined from its frames' chunks
local function sendBytes(F, rows)
  local parts, count, version = {}, nil, nil
  for _ = 1, rows or 200 do
    local c = decide({}, 34, function() end, function() end, F)
    if c and c.id == 30 then
      local w = wire(c)
      if w.index == 0 then parts, version, count = {}, w.version, w.count end
      if w.version == version then parts[w.index + 1] = w.bytes end
      if count and #parts == count then return table.concat(parts) end
    end
  end
end
part("S8", function()
  local F = fresh()
  local raw = ""
  for i = 0, 1199 do raw = raw .. string.char((i * 37 + 11) % 256) end   -- deflated bytes, as HelloForever stores them
  local cases = {
    { "d1: as format 1, the base64 decoded", "d1:" .. b64encode(raw), objectBytes(1, raw) },
    { "j1: as format 0, the JSON text", 'j1:{"v":4,"key":"hf1-x"}', objectBytes(0, '{"v":4,"key":"hf1-x"}') },
    { "a d1: blob that fails to decode as format 255, counted bad", "d1:not base64!", objectBytes(255, ""), "bad" },
    { "a blob of no known form as format 255, counted bad", "x9:what", objectBytes(255, ""), "bad" },
  }
  for _, case in ipairs(cases) do
    local b = newBox()
    put("hf1-s8", case[2])
    F = start(F, 0)
    local got = sendBytes(F)
    sendBytes(F, 2)   -- the decision after the last chunk: the send ends and counts
    local counted = not case[4] or b.counts[case[4]] == 1
    check("S8: " .. case[1], got == case[3] and counted,
      ("%d bytes, first %s; counts bad %d, tooLarge %d"):format(got and #got or -1, got and got:byte(1) or -1, b.counts.bad, b.counts.tooLarge))
  end
  -- over 64 chunks at the row's chunk length (32 here: 2,048 bytes) as format 254, counted once over its three sends
  local b = newBox()
  local e = put("hf1-s8-big", blob(2050))
  F = start(F, 0)
  S2.laidOut(32)
  local got = sendBytes(F)
  sendBytes(F, 2)
  T = T + 31
  sendBytes(F)
  sendBytes(F, 2)
  check(("S8: over 64 chunks as format 254, counted tooLarge once (sends %d, tooLarge %d)"):format(e.sends, b.counts.tooLarge),
    got == objectBytes(254, "") and e.sends == 2 and b.counts.tooLarge == 1)
  T = T + 1000
end)

-- ---------------- S10: a target lost at a forced turn ----------------
-- Object 3 has one chunk due; the target is lost (object 2, `soon`) at a forced turn. Object 3 is sent; its delay with
-- and without object 30 is printed for each start phase (step (d)'s report). No bound is held (plan section 2.1).
part("S10", function()
  local F = fresh()
  local orders, sentAll, delays = {}, true, {}
  local function run(cursor, since, idle, lostAt)
    local objs, chunks = objects({ [2] = 1, [3] = 1 })
    objs[2].sent, objs[2].version = 1, 1
    objs[3].version, objs[3].changedAt = 4, 1
    local function refresh(rid)
      local o = objs[rid]
      if rid == 2 and o.dirty then o.dirty, o.version, o.changedAt = false, o.version + 1, now end
    end
    cursor = start(cursor, since, idle)
    local order, lost, at3 = {}, lostAt, nil
    for d = 1, 20 do
      -- with object 30: the loss comes at the first forced turn; without: at the same decision
      if not lost and cursor and S().since >= 2 then lost = d end
      if d == lost then objs[2].dirty, objs[2].soon = true, true end
      local c = decide(objs, 28, refresh, chunks, cursor)
      for _, o in pairs(objs) do o.againAt = nil end
      order[d] = not c and "-" or c.id == 30 and "30" or c.new and tostring(c.id) or "refresh"
      if c and c.id == 3 and c.new and not at3 then at3 = d end
    end
    return at3, lost, table.concat(order, " ", 1, 5)
  end
  for since = 0, 2 do
    for idle = 0, 5 do
      newBox()
      put("hf1-s10", blob(4013))
      local with, lost, order = run(F, since, idle)
      local without = run(nil, 0, idle, lost)
      sentAll = sentAll and with ~= nil and without ~= nil
      orders[order] = true
      delays[#delays + 1] = ("since %d idle %d: %s/%s"):format(since, idle, tostring(with), tostring(without))
    end
  end
  print("S10: object 3's decision with/without object 30 by phase: " .. table.concat(delays, "; "))
  check("S10: object 3 is sent at every phase, with and without object 30", sentAll)
  check("S10: the order 30, 2, refresh, 30, 3 is among the phases", orders["30 2 refresh 30 3"] == true)
end)

-- ---------------- L1: the latency budget ----------------
-- From the first decision after the store to the decision of the record's last chunk. Busy: the carousel never
-- decides empty (a new version of object 9 at every decision); at most 3Q, and 3Q when the entry comes right after a
-- forced turn (since 0). Quiet: only the refresh round; about 6Q/5 + 1.
part("L1", function()
  local F = fresh()
  -- the decision of the last chunk of the last entry stored (entries go oldest first)
  local function last(busy, since, sizes)
    local objs, chunks = objects(busy and { [9] = 1, [5] = 1 } or { [5] = 1 })
    objs[5].sent = 1
    newBox()
    for i, size in ipairs(sizes) do put("hf1-l1-" .. i, blob(size)) end
    F = start(F, since)
    local ends = 0
    for d = 1, 400 do
      if busy then objs[9].version = objs[9].version + 1 end
      local c = decide(objs, 28, function() end, chunks, F)
      for _, o in pairs(objs) do o.againAt = nil end
      if c and c.id == 30 and c.index == c.count then
        ends = ends + 1
        if ends == #sizes then return d end
      end
    end
  end
  local SIZES = { [14] = { 1788 }, [32] = { 4013 }, [44] = { 2750, 2750 } }
  for _, Q in ipairs({ 14, 32, 44 }) do
    local busyWorst, busyOk, quietOk, got = 0, true, true, {}
    for since = 0, 2 do
      local b = last(true, since, SIZES[Q])
      local q = last(false, since, SIZES[Q])
      got[#got + 1] = ("%s/%s"):format(tostring(b), tostring(q))
      busyOk = busyOk and b ~= nil and b <= 3 * Q
      busyWorst = math.max(busyWorst, b or 0)
      quietOk = quietOk and q ~= nil and q <= math.floor(6 * Q / 5) + 1
    end
    check(("L1: Q %d busy: the last chunk by decision 3Q = %d, and at it from a forced turn just before (busy/quiet by phase %s)")
      :format(Q, 3 * Q, table.concat(got, " ")), busyOk and busyWorst == 3 * Q)
    check(("L1: Q %d quiet: the last chunk by decision 6Q/5 + 1 = %d"):format(Q, math.floor(6 * Q / 5) + 1), quietOk)
  end
end)
part("L1 retries", function()
  local F = fresh()
  local objs, chunks = objects({ [9] = 1, [5] = 1 })
  objs[5].sent = 1
  local function busy()
    objs[9].version = objs[9].version + 1
    local c = decide(objs, 28, function() end, chunks, F)
    for _, o in pairs(objs) do o.againAt = nil end
    return c
  end
  -- a retry under way counts in Q: its 10 chunks left go before the new record's 14
  newBox()
  local retry = put("hf1-l1-retry", blob(1788))
  retry.sends, retry.storedAt = 1, T - 60   -- its second send, due now
  F = start(F, 0)
  for _ = 1, 100 do
    local c = busy()
    if c and c.id == 30 and c.index == 4 then break end
  end
  put("hf1-l1-new", blob(1788))
  local ends, lastNew, retryEnd = 0, nil, nil
  for k = 1, 200 do   -- counted from the first decision after the store
    local c = busy()
    if c and c.id == 30 and c.index == c.count then
      ends = ends + 1
      if ends == 1 then retryEnd = c.index end
      if ends == 2 then lastNew = k break end
    end
  end
  check(("L1: a retry under way counts in Q (its 10 chunks left go first): the new record's last chunk at %s, by 3 x 24 = 72")
    :format(tostring(lastNew)), lastNew and lastNew <= 72 and retryEnd == 14 and retry.sends == 2)
  -- a due retry does not: the new record goes first, its last chunk by 3 x 14 = 42
  newBox()
  local due = put("hf1-l1-due", blob(1788))
  due.sends, due.storedAt, due.nextAt = 1, T - 60, T - 1
  put("hf1-l1-new2", blob(600))
  F = start(F, 0)
  local firstCount, at = nil, nil
  for k = 1, 100 do
    local c = busy()
    if c and c.id == 30 then
      firstCount = firstCount or c.count
      if c.count == 5 and c.index == 5 then at = k break end
    end
  end
  check(("L1: a due retry does not count in Q: the new record goes first, its last chunk at %s, by 3 x 5 = 15"):format(tostring(at)),
    firstCount == 5 and at and at <= 15)
end)

-- ---------------- D1, D2: the directory ----------------
part("D1", function()
  HelloForeverOutbox = nil   -- the row's own frames from here: no outbox yet, nothing of the parts above
  S2.resetSending()
  local base = S2.HEAD3
  for _ = 1, 30 do tick(1 / 60) end
  check(("D1: without HelloForever's outbox HEAD3 stays %d"):format(base), S2.HEAD3 == base and base == S2.HEAD3_BASE)
  local realLaid, layouts = S2.laidOut, 0
  S2.laidOut = function(len) layouts = layouts + 1 return realLaid(len) end
  newBox()
  for _ = 1, 30 do tick(1 / 60) end
  HelloForeverOutbox = { counts = counts() }   -- a new table: still one outbox in this load
  for _ = 1, 30 do tick(1 / 60) end
  S2.laidOut = realLaid
  check(("D1: once the outbox is a table HEAD3 grows by 3, once (%d, %d layouts)"):format(S2.HEAD3, layouts),
    S2.HEAD3 == base + 3 and layouts == 1)
end)
part("D2", function()
  -- the row's own frames: a record of 14 chunks, and every frame's directory and chunk
  newBox()
  local realFrame3, seen = S2.frame3, {}
  S2.frame3 = function(bytes, session, dwell, seq, state, chunk, objs, ...)
    local len = realFrame3(bytes, session, dwell, seq, state, chunk, objs, ...)
    local at, dir = 8 + 2 + 67, {}
    for k = at + 3, at + 2 + bytes[at + 2], 3 do dir[#dir + 1] = { bytes[k], bytes[k + 1] * 256 + bytes[k + 2] } end
    seen[#seen + 1] = { dir = dir, id = chunk and chunk.id, version = chunk and chunk.version, index = chunk and chunk.index,
      count = chunk and chunk.count }
    return len
  end
  put("hf1-d2", blob(1788))
  for _ = 1, 60 * 6 do tick(1 / 60) end
  S2.frame3 = realFrame3
  local first, lastAt, version
  for i, f in ipairs(seen) do
    if f.id == 30 then
      first, version = first or i, version or f.version
      if f.index == f.count then lastAt = i end
    end
  end
  local listed, between, order, carouselFrames = true, true, true, 0
  for i = first or 1, lastAt or 0 do
    local f, has = seen[i], false
    if f.id ~= 30 then carouselFrames = carouselFrames + 1 end
    for k, r in ipairs(f.dir) do
      if r[1] == 30 then
        has = r[2] == version
        between = between and (k == 1 or f.dir[k - 1][1] < 30) and (k == #f.dir or f.dir[k + 1][1] > 30)
      end
      order = order and (k == 1 or f.dir[k - 1][1] < r[1])
    end
    listed = listed and has
  end
  check(("D2: each frame of the send, %d of the carousel's among them, lists object 30 at the send's version, in id order")
    :format(carouselFrames), first and lastAt and listed and between and order and carouselFrames > 0)
  local after = seen[(lastAt or #seen) + 1]
  local none = after ~= nil
  for _, r in ipairs(after and after.dir or {}) do none = none and r[1] ~= 30 end
  check("D2: the frame after the send's last chunk has no object 30", none)
end)

-- ---------------- D3: object 30 in the directory, its chunk 40 of 64 ----------------
-- Byte for byte from the addon: a 64-chunk record at chunks of 63 bytes (the shortest that holds the largest record),
-- object 30's first send of the load at version 4660 (0x1234), seq 4662, no fast group known, no other object.
-- Each field as written by hand; the two checks are docs/STRIP.md section 3's.
part("D3", function()
  newBox()
  put("hf1-d3", blob(4013))                  -- 4,013 object bytes: 64 chunks of 63
  local F = start(true, 2)
  S2.laidOut(63)
  local realRandom = math.random
  math.random = function() return 4659 end   -- luacheck: ignore 122 (the load's random start: 4659, so 4660)
  local c
  for _ = 1, 41 do c = decide({}, 34, function() end, function() end, F) end
  math.random = realRandom                   -- luacheck: ignore 122
  local len = S2.frame3(frameBuf, 4711, 10, 4662, {}, c, {}, S2.IDS, nil, nil, nil)
  local got = {}
  for i = 1, len do got[i] = ("%02X"):format(frameBuf[i]) end
  local fields = {
    "03", "1267", "0A", "1236",          -- version 3, session 4711, dwell 10, seq 4662
    "004A",                              -- fixedLen 74
    "0143", "000000", ("00"):rep(64),    -- section 1 (fast), 67 bytes: no group known
    "0203", "1E1234",                    -- section 2 (directory), 3 bytes: object 30, version 4660
    "0000",                              -- the fixed check: Strip.lua's show writes it once the seq is set
    "1E1234", "28", "40", "3F",          -- object 30, version 4660, chunk 40 of 64, 63 bytes
    ("78"):rep(63),                      -- object bytes 2,521 to 2,583: the record's "x" padding
  }
  local want = table.concat(fields)
  local head = {}
  for i = 1, #want, 2 do head[#head + 1] = tonumber(want:sub(i, i + 1), 16) end
  local s1, s2 = 0, 0
  for i = 82 + 2 + 1, #head do s1 = (s1 + head[i]) % 255; s2 = (s2 + s1) % 255 end
  want = want .. ("%02X%02X"):format(s1, s2)   -- the chunk's check
  check("D3: object 30 in the directory, its chunk 40 of 64, byte for byte", table.concat(got) == want,
    table.concat(got) .. "\n  want: " .. want)
end)

print(("== %d checks, %d failed"):format(n, fails))
os.exit(fails == 0 and 0 or 1)
