-- HelloTrade 0.4.9: the scan's chunks with trader mode off (414-strip section 8, "The scan with mode off"), on
-- tests/hellotrade_test.lua's test double (its set-up part, up to its first case) and its strip read-back (the helpers
-- at the start of its section 14). With `strip scan on` (saved; off by default) and mode off, a new HelloForever scan
-- is noticed within 0.2 s and drawn: frames with flag 128 (not trader mode), the scan's chunks only, 2 rounds; then the
-- area hides again. After a load the saved scan goes again the same way.
-- Run: lua5.1 tests/hellotrade_scanoff_test.lua
local f = assert(io.open("tests/hellotrade_test.lua"))
local src = f:read("*a")
f:close()
local cut = assert(src:find("\n-- 0. The test double refuses what the client does not do.", 1, true),
  "tests/hellotrade_test.lua: its first case is not where this test expects it")
local h1 = assert(src:find("\n-- 14. The trade strip as drawn", 1, true), "tests/hellotrade_test.lua: no section 14")
local h2 = assert(src:find("\nHelloLinkDB = { size2 = 2, y = 0 }", h1, true), "tests/hellotrade_test.lua: no read-back end")

local cases = [==[
HelloLinkDB = { size2 = 2, y = 0 }
local function scanOf(at, n)   -- a complete HelloForever scan of n items, read only
  local items = {}
  for id = 1, n do items[id] = "3," .. (100 + id) .. ",1;" .. (200 + id) .. ":2" end
  return guard({ auction = guard({ v = 1, at = at, done = true, items = guard(items) }) })
end
local function watch(sec)   -- the frames drawn over sec seconds, 0.1 s apart: each one read back (nil: hidden)
  local out = {}
  for i = 1, floor(sec * 10 + 0.5) do out[i] = frameNow() or false end
  return out
end
local function chunksOf(frames, id)   -- the chunk indices of scan id, in order, and whether every frame was mode off
  local idx, off = {}, true
  for _, r in ipairs(frames) do
    if r and r.scanId == id and r.index ~= 65535 then
      idx[#idx + 1] = r.index
      off = off and r.flags >= 128 and r.flags % 2 == 0 and r.stream == 0 and r.chunkOk and r.checkOk
    end
  end
  return idx, off
end
local function quiet()   -- mode off, its tail over: nothing drawn
  ht("mode off")
  advance(3)
end
local real = HelloForeverDB

-- The setting is off by default: a new scan with mode off draws nothing.
reset()
quiet()
HelloForeverDB = scanOf(1796000000, 300)
slash("strip squares 1000")   -- 4 chunks of 300 items
local fs = watch(3)
check("the setting off (default): a new scan with mode off draws nothing", #chunksOf(fs, 1796000000) == 0 and not fs[#fs])

-- `strip scan on|off`: saved; other words are bad.
slash("strip scan maybe")
check("strip scan takes on or off only", S().result == "bad" and HelloTradeDB.settings.scan == nil)
slash("strip scan on")
check("strip scan on: ok, saved", S().result == "ok" and HelloTradeDB.settings.scan == true)

-- On: the waiting scan goes at once (it is new to the carousel), 2 rounds, then the area hides.
fs = watch(2)
local idx, off = chunksOf(fs, 1796000000)
check("with the setting on, the scan is drawn within 0.2 s of the check", fs[1] or fs[2] or fs[3])
check("... its chunks, 2 rounds, in order: 0,1,2,3,0,1,2,3", table.concat(idx, ",") == "0,1,2,3,0,1,2,3")
check("... every chunk frame with flag 128, not flag 1, stream 0, good checks", off)
check("... then hidden", not fs[#fs])
fs = watch(3)
check("the same scan does not go again", #chunksOf(fs, 1796000000) == 0 and not fs[#fs])

-- A new scan id: noticed within 0.2 s, its 2 rounds, hidden again.
HelloForeverDB = scanOf(1796000900, 300)
fs = watch(2)
idx = chunksOf(fs, 1796000900)
local first
for i, r in ipairs(fs) do if r and r.scanId == 1796000900 then first = first or i end end
check("a new scan: its header within 0.3 s", first ~= nil and first <= 3)
check("... its 2 rounds, then hidden", table.concat(idx, ",") == "0,1,2,3,0,1,2,3" and not fs[#fs])

-- An owned list does not slow it: the transfer carries the scan's chunks only.
ht("mode on")
fire("AUCTION_HOUSE_SHOW")
fire("OWNED_AUCTIONS_UPDATED")   -- a passive snapshot: the carousel gets an owned list
local hadList = false
for _ = 1, 10 do local x = frameNow(); hadList = hadList or (x and x.stream == 1 and x.index ~= 65535) end
check("mode on: the owned list goes in the carousel (the case below needs one)", hadList)
quiet()
HelloForeverDB = scanOf(1796001800, 300)
fs = watch(2)
local lists = 0
for _, r in ipairs(fs) do if r and r.stream == 1 and r.index ~= 65535 then lists = lists + 1 end end
check("with an owned list known: only scan chunks in the transfer",
  lists == 0 and table.concat(chunksOf(fs, 1796001800), ",") == "0,1,2,3,0,1,2,3")

-- After a load (a /reload) with mode off, the saved scan goes again.
load()
fs = watch(2)
check("after a load with mode off: the saved scan, 2 rounds, then hidden",
  table.concat(chunksOf(fs, 1796001800), ",") == "0,1,2,3,0,1,2,3" and not fs[#fs])

-- An incomplete or malformed scan wakes nothing.
HelloForeverDB = guard({ auction = guard({ v = 1, at = 1796002700, done = false, items = guard({}) }) })
fs = watch(1)
check("a scan not done: nothing drawn", not fs[#fs] and #chunksOf(fs, 1796002700) == 0)

-- Off again: a new scan with mode off draws nothing.
slash("strip scan off")
HelloForeverDB = scanOf(1796003600, 300)
fs = watch(2)
check("strip scan off: nothing drawn", S().result == "ok" and HelloTradeDB.settings.scan == false
  and #chunksOf(fs, 1796003600) == 0 and not fs[#fs])

-- Rounds drawn in trader mode count; a scan sent goes again one round each 300 s (a reader started after it).
slash("strip scan on")
fs = watch(2)
HelloForeverDB = scanOf(1796004500, 300)
ht("mode on")
local seen = {}
for _ = 1, 40 do
  local x = frameNow()
  if x and x.scanId == 1796004500 and x.stream == 0 and x.index ~= 65535 then seen[x.index] = table.concat(x.data, ",") end
end
check("mode on: the scan's 4 chunks drawn", seen[0] and seen[1] and seen[2] and seen[3] and seen[4] == nil)
ht("mode off")   -- watched from the mode off itself: the tail, then nothing
fs = watch(3)
check("rounds drawn in trader mode count: nothing after mode off", #chunksOf(fs, 1796004500) == 0 and not fs[#fs])
advance(290)
fs = watch(10)
idx, off = chunksOf(fs, 1796004500)
local same = true
for _, x in ipairs(fs) do
  if x and x.scanId == 1796004500 and x.stream == 0 and x.index ~= 65535 then
    same = same and seen[x.index] == table.concat(x.data, ",")
  end
end
check("300 s after: one round again (0,1,2,3), the bytes of trader mode, flag 128, then hidden",
  table.concat(idx, ",") == "0,1,2,3" and same and off and not fs[#fs])

-- A new scan being built: no chunk of the old, finished scan meanwhile (its rounds are over).
HelloForeverDB = scanOf(1796005400, 1500)   -- 3 frames to build
fs = watch(3)
check("a new scan built: no chunk of the finished scan during the build",
  #chunksOf(fs, 1796004500) == 0 and #chunksOf(fs, 1796005400) > 0)
fs = watch(10)
check("... the new scan's rounds end, then hidden", not fs[#fs])

-- A new geometry during a transfer: the new cut goes 2 whole rounds.
HelloForeverDB = scanOf(1796006300, 300)
fs = watch(0.5)
slash("strip squares 2000")
fs = watch(3)
local newCut, n, got = 0, nil, {}
for _, x in ipairs(fs) do if x and x.scanId == 1796006300 then newCut = math.max(newCut, x.cut) end end
for _, x in ipairs(fs) do
  if x and x.scanId == 1796006300 and x.cut == newCut and x.index ~= 65535 then n, got[#got + 1] = x.chunks, x.index end
end
local want = {}
for k = 0, 2 * (n or 0) - 1 do want[#want + 1] = k % n end
check("a new geometry during the transfer: the new cut, 2 whole rounds, then hidden",
  n and n > 0 and table.concat(got, ",") == table.concat(want, ",") and not fs[#fs])

-- Mode on is as before: whole frames (flag 1); the setting changes nothing there.
slash("strip scan on")
ht("mode on")
local r = frameNow()
check("mode on: flag 1, as before", r and r.flags % 2 == 1)

HelloForeverDB = real
check("no addon error (scan with mode off)", #errors == 0 and #violations == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. src:sub(h1, h2) .. cases, "=hellotrade_scanoff_test"))
chunk()
