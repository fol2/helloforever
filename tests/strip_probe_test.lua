-- HelloStripProbe (docs/plans/414-S.md): every planned setting draws a frame that decodes back to its id and
-- payload; the paint writes only the squares that change; `off` stops and keeps the run; a bad argument is
-- refused. Run: lua5.1 tests/strip_probe_test.lua
local results, failed = 0, 0
local function out(s) io.write(s, "\n") end
local function check(name, cond)
  results = results + 1
  if not cond then failed = failed + 1 end
  out((cond and "PASS " or "FAIL ") .. name)
end

local said = {}
print = function(s) said[#said + 1] = s end
local now, clock = 1795900000, 0
time = function() return now end
debugprofilestop = function() clock = clock + 0.001; return clock end
GetFramerate = function() return 60 end
GetPhysicalScreenSize = function() return 1920, 1080 end
UIParent = { GetEffectiveScale = function() return 1 end }
SlashCmdList = {}
local function texture()
  local t = { shown = true, writes = 0 }
  function t:SetSize() end
  function t:ClearAllPoints() end
  function t:SetPoint(_, _, _, x, y) self.at = { x, y } end
  function t:Show() self.shown = true end
  function t:Hide() self.shown = false end
  function t:SetColorTexture(r, g, b) self.rgb = { r, g, b }; self.writes = self.writes + 1 end
  return t
end
local frames = {}
CreateFrame = function()
  local f = texture()
  function f:SetFrameStrata() end
  function f:SetFrameLevel() end
  function f:SetScript(k, fn) self.scripts = self.scripts or {}; self.scripts[k] = fn end
  function f:GetScript(k) return self.scripts and self.scripts[k] end
  function f:RegisterEvent(e) self.events = self.events or {}; self.events[e] = true end
  function f:CreateTexture() return texture() end
  frames[#frames + 1] = f
  return f
end

local ns = {}
assert(loadfile("./tools/probes/HelloStripProbe/HelloStripProbe.lua"))("HelloStripProbe", ns)

-- The test's decoder: colours back to values by the tables, values to bytes by "Bytes from squares".
local function valueOf(bits, c)
  for s, t in pairs(ns.COLOURS[bits]) do if t == c then return s end end
end
local function bytesFrom(values, bits, n)
  local bytes, acc, have = {}, 0, 0
  for _, v in ipairs(values) do
    acc, have = acc * 2 ^ bits + v, have + bits
    while have >= 8 and #bytes < n do
      local unit = 2 ^ (have - 8)
      local b = math.floor(acc / unit)
      bytes[#bytes + 1] = b
      acc, have = acc - b * unit, have - 8
    end
  end
  return bytes
end
local function decode(frame, bits, squares)
  local i = 0
  local function take(n, b)
    local v = {}
    for j = 1, n do v[j] = valueOf(b, frame[i + j]) end
    i = i + n
    return v
  end
  local finder = take(#ns.FINDER, 3)
  for j = 1, #ns.REFERENCES[bits] do if frame[i + j] ~= ns.REFERENCES[bits][j] then return nil end end
  i = i + #ns.REFERENCES[bits]
  local h1, h2 = bytesFrom(take(ns.HEADER, 3), 3, 4), bytesFrom(take(ns.HEADER, 3), 3, 4)
  local n = ns.payloadLength(squares, bits)
  local payload = bytesFrom(take(math.ceil((n + 2) * 8 / bits), bits), bits, n + 2)
  return { finder = finder, h1 = h1, h2 = h2, payload = payload, rest = i }
end

-- 1. Every planned setting: the frame decodes to its finder, header (id and check, twice) and payload.
local allGood = true
for _, bits in ipairs({ 3, 6, 9 }) do
  for _, squares in ipairs({ 1000, 2000, 4000 }) do
    local n = ns.payloadLength(squares, bits)
    local pool = {}
    for k = 0, ns.POOL - 1 do pool[k] = ns.payload(k, n) end
    for _, id in ipairs({ 0, 1, 255, 256, 4097, 65535 }) do
      local frame = {}
      ns.frame(frame, id, squares, bits, pool)
      local d = decode(frame, bits, squares)
      local s1, s2 = ns.check({ math.floor(id / 256), id % 256 }, 1, 2)
      local want = pool[id % ns.POOL]
      local p1, p2 = ns.check(want, 1, n)
      local ok = d ~= nil and #frame == squares and table.concat(d.finder, ",") == "4,2,1,7,0,6,3,5"
        and d.h1[1] == math.floor(id / 256) and d.h1[2] == id % 256 and d.h1[3] == s1 and d.h1[4] == s2
        and table.concat(d.h2, ",") == table.concat(d.h1, ",")
        and #d.payload == n + 2 and table.concat(d.payload, ",") == table.concat(want, ",")
        and want[n + 1] == p1 and want[n + 2] == p2
      for j = d and d.rest + 1 or 1, squares do ok = ok and frame[j] == ns.COLOURS[3][0] end
      if not ok then
        allGood = false
        out(("  %d bits, %d squares, id %d: wrong"):format(bits, squares, id))
      end
    end
  end
end
check("every planned setting decodes to its finder, header and payload; black after", allGood)
check("a payload fills the squares to the last whole byte, less its check",
  ns.payloadLength(2000, 6) == math.floor((2000 - 8 - 64 - 22) * 6 / 8) - 2)
check("no payload fits too few squares", ns.payloadLength(40, 9) == nil)
check("a stream byte is the Park-Miller state modulo 256",
  ns.payload(0, 1)[1] == (7919 * 16807 % 2147483647) % 256)

-- 2. on, the paint, off.
local cmd = SlashCmdList.HELLOSTRIPPROBE
local events = frames[1]
check("the probe listens for the logout", events.events and events.events.PLAYER_LOGOUT)
cmd("on 0 8 2 2000 6")
local area = frames[2]
check("on says what it draws", said[#said]:find("2000 squares of 2 px at %(0, 8%), 6 bits, 960 a line") ~= nil)
check("on shows the area with 2000 textures", area.shown and #area.tex == 2000)
local tick = area.scripts.OnUpdate
tick(area, 0.1)
local pool = {}
for k = 0, ns.POOL - 1 do pool[k] = ns.payload(k, ns.payloadLength(2000, 6)) end
local want = {}
ns.frame(want, 1, 2000, 6, pool)
local same, writes = true, 0
for j = 1, 2000 do
  local c, t = want[j], area.tex[j]
  same = same and t.rgb and t.rgb[1] == c[1] and t.rgb[2] == c[2] and t.rgb[3] == c[3]
  writes = writes + t.writes
end
check("the first frame paints frame 1 on every square", same and writes == 2000)
tick(area, 0.1)
local second = 0
for j = 1, 2000 do second = second + area.tex[j].writes end
second = second - writes
check("the next frame writes only the squares that change (not the finder or references)",
  second > 0 and second < 2000 - 8 - 64)
local unit = 768 / 1080 -- UI units a pixel at the mock's 1080 lines and scale 1
local function near(a, b) return math.abs(a - b) < 1e-9 end
check("square 961 starts the second line, 2 px down",
  near(area.tex[960].at[1], 959 * 2 * unit) and near(area.tex[960].at[2], 0) and near(area.tex[961].at[1], 0)
  and near(area.tex[961].at[2], -2 * unit))
tick(area, 0.8) -- the second ends (one sample of 2 frames), then frame 3
cmd("off")
local run = HelloStripProbeDB.runs[1]
check("off stops the run and keeps its numbers",
  not area.shown and area.scripts.OnUpdate == nil and run and run.frames == 3 and run.squares == 2000
  and run.bits == 6 and run.writes > 0)
check("the run keeps one sample a second", #run.samples == 1 and run.samples[1].frames == 2
  and run.samples[1].fps == 60 and run.samples[1].writes > 0 and run.samplesDropped == 0)
check("the run keeps each frame drawn, with its time", run.sent == "1 " .. now .. "\n2 " .. now .. "\n3 " .. now .. "\n"
  and run.sentDropped == 0)
check("off with nothing running says so", (cmd("off") or true) and said[#said]:find("nothing is running") ~= nil)

-- 3. A bad argument is refused and starts nothing.
for _, bad in ipairs({ "on 0 8 2 2000 7", "on 0 8 0 2000 6", "on 0 8 2 0 6", "on -1 8 2 2000 6", "on 0 8 2 2000",
  "on 0 8 2 4001 6" }) do
  cmd(bad)
  check("refused: " .. bad, said[#said]:find("usage") ~= nil and not area.shown)
end
cmd("on 0 8 2 40 9")
check("refused: too few squares for a payload", said[#said]:find("no room") ~= nil and not area.shown)
cmd("on 1919 0 2 100 6")
check("refused: no square fits right of x", said[#said]:find("does not fit") ~= nil and not area.shown)
cmd("on 0 1072 2 4000 6")
check("refused: lines below the window", said[#said]:find("5 lines run below") ~= nil and not area.shown)
cmd("on 0 8 1 4000 9")
check("1-pixel squares: 1920 a line, square 1921 on the second line",
  area.shown and near(area.tex[1921].at[1], 0) and near(area.tex[1921].at[2], -unit))
cmd("off")

-- 4. base: frames with no area, for the frame rate alone.
cmd("base")
area.scripts.OnUpdate(area, 1.0)
cmd("off")
local base = HelloStripProbeDB.runs[#HelloStripProbeDB.runs]
check("base runs with no squares and no sent frames", base.squares == 0 and base.frames == 1
  and base.sent == "" and base.fpsMean == 60)

-- 5. The payload of a scan: varints of the depth, the vendor price and the flag.
C_Item = { GetItemInfo = function(id) if id == 2589 then return "x", nil, nil, nil, nil, nil, nil, nil, nil, nil, 13 end end }
C_AuctionHouse = { MakeItemKey = function(id) return id end,
  GetItemKeyInfo = function(id) if id == 2589 then return { isCommodity = true } end end }
local bytes, items, unknown = ns.scanPayload({ [2589] = "45,100,25;120:10;150:1", [4306] = "1,99,1" })
check("a scan payload: items by id, depth varints, vendor price, flag",
  table.concat(bytes, ",") == "157,20,45,100,25,2,20,10,30,1,13,1,181,13,1,99,1,0,0,2" and items == 2 and unknown == 1)

-- 6. /hsp payload prepares the scan over frames (400 items a frame), then compresses it once, timed.
local scanItems = {}
for id = 1, 1000 do scanItems[id] = "1,10,1" end
HelloForeverDB = { auction = { items = scanItems } }
local deflated
LibStub = setmetatable({}, { __call = function(_, name) if name == "LibDeflate" then return { CompressDeflate =
  function(_, s) deflated = s; return s:sub(1, 10) end } end end })
cmd("payload")
local prep = frames[#frames]
local updates = 0
while prep.scripts.OnUpdate do
  prep.scripts.OnUpdate(prep, 0.016)
  updates = updates + 1
end
local all = ns.scanPayload(scanItems)
local p = HelloStripProbeDB.payload
check("payload: prepared over 3 frames, the whole scan compressed once, sizes kept",
  updates == 3 and p.items == 1000 and p.raw == #all and #deflated == #all and p.compressed == 10
  and p.compressMs > 0)

-- 7. A run still on at a reload or logout is kept.
local before = #HelloStripProbeDB.runs
cmd("on 0 8 2 200 3")
area.scripts.OnUpdate(area, 0.1)
events.scripts.OnEvent(events, "PLAYER_LOGOUT")
local kept = HelloStripProbeDB.runs[#HelloStripProbeDB.runs]
check("logout keeps the running run, its sent record whole", #HelloStripProbeDB.runs == before + 1
  and kept.squares == 200 and kept.sent == "1 " .. now .. "\n" and not area.shown)

-- 8. off stops the payload's preparation too.
cmd("payload")
check("off stops the payload before its compression",
  (cmd("off") or true) and said[#said]:find("stopped before its compression") ~= nil
  and prep.scripts.OnUpdate == nil)

-- 9. A sent record cut at its cap ends with "dropped N".
cmd("on 0 8 2 200 3")
for _ = 1, 6003 do area.scripts.OnUpdate(area, 0.1) end
cmd("off")
local full = HelloStripProbeDB.runs[#HelloStripProbeDB.runs]
check("a record over 6000 frames is cut and says how many were dropped",
  full.sentDropped == 3 and full.sent:sub(-10) == "dropped 3\n")

out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
