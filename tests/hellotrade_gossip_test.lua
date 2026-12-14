-- HelloTrade 0.4.43: the trade strip's gossip byte (docs/specs/414-strip.md section 8, format 3), on
-- tests/hellotrade_test.lua's test double (its set-up part, up to its first case) and its strip read-back (the helpers
-- at the start of its section 14); and the format 3 vectors of tests/vectors/trade/format3/ against the encoder.
-- The byte: 0 with no gossip window; 1 + n with one open and C_GossipInfo.GetOptions() listing n options (n at most
-- 254), read again at each frame while the window is open and never while it is closed. A read that raises or gives no
-- table counts as n = 0.
-- Run: lua5.1 tests/hellotrade_gossip_test.lua
local f = assert(io.open("tests/hellotrade_test.lua"))
local src = f:read("*a")
f:close()
local cut = assert(src:find("\n-- 0. The test double refuses what the client does not do.", 1, true),
  "tests/hellotrade_test.lua: its first case is not where this test expects it")
local h1 = assert(src:find("\n-- 14. The trade strip as drawn", 1, true), "tests/hellotrade_test.lua: no section 14")
local h2 = assert(src:find("\nHelloLinkDB = { size2 = 2, y = 0 }", h1, true), "tests/hellotrade_test.lua: no read-back end")

local cases = [==[
HelloLinkDB = { size2 = 2, y = 0 }

-- Gossip: options as the client's GossipOptionUIInfo; reads: GetOptions calls; raise: GetOptions raises.
local options, reads, raise = {}, 0, false
local function option(id)
  return { gossipOptionID = id, name = "Option " .. id, icon = 132060, rewards = {}, status = 0, flags = 0,
    selectOptionWhenOnlyOption = false, orderIndex = id }
end
local double = api("C_GossipInfo", {
  GetOptions = function()
    reads = reads + 1
    if raise then error("the client raised") end
    return options
  end,
  SelectOption = function() end,
})
C_GossipInfo = double

-- 1. The header as drawn.
reset()   -- mode on, nothing open
local r = frameNow()
check("the area draws format 4 (0.4.45: format 3 and the panels byte) with good checks", r and r.format == 4 and r.checkOk)
check("no gossip window: the gossip byte is 0", r.gossip == 0)
check("no gossip window: GetOptions is never read", reads == 0)
check("the owned list's fields are still there, before the gossip byte", r.listId == 0 and r.listChunks == 0)
fire("GOSSIP_SHOW")
r = frameNow()
check("GOSSIP_SHOW, no option listed yet: 1 (open, 0 options)", r.gossip == 1 and reads >= 1)
options = { option(11) }
r = frameNow()
check("read again at the next frame: the option that came gives 2", r.gossip == 2)
options = { option(11), option(12), option(13) }
r = frameNow()
check("3 options: 4", r.gossip == 4 and r.checkOk)
fire("GOSSIP_CLOSED", false)
local before = reads
r = frameNow()
local r2 = frameNow()
check("GOSSIP_CLOSED: 0 at once and after", r.gossip == 0 and r2.gossip == 0)
check("GOSSIP_CLOSED: GetOptions is not read while the window is closed", reads == before)
fire("GOSSIP_SHOW")
raise = true
r = frameNow()
check("a read that raises counts as no option: 1, no addon error", r.gossip == 1 and r.checkOk and #errors == 0)
raise = false
options = {}
for i = 1, 300 do options[i] = option(i) end
r = frameNow()
check("300 options: the count stops at 254: 255", r.gossip == 255 and r.checkOk)
-- faults injected on purpose, outside the client's documented contract: no table, and no C_GossipInfo at all
C_GossipInfo = { GetOptions = function() reads = reads + 1 end }
r = frameNow()
check("a read that gives no table counts as no option: 1", r.gossip == 1)
C_GossipInfo = nil
r = frameNow()
check("no C_GossipInfo at all: 1, no addon error", r.gossip == 1 and #errors == 0)
C_GossipInfo = double
options = { option(11) }
r = frameNow()
check("a good read again: 2", r.gossip == 2)
fire("GOSSIP_CLOSED", false)
check("closed again: 0", frameNow().gossip == 0)

-- 2. The tail after mode off carries the byte too (414-strip section 8, "Mode off and the tail").
fire("GOSSIP_SHOW")
ht("mode off")
r = frameNow()
check("the tail (flag 128): format 4 with the gossip byte", r and r.flags >= 128 and r.format == 4 and r.gossip == 2)
fire("GOSSIP_CLOSED", false)

-- 2b. A /reload with a gossip window open: no GOSSIP_SHOW comes again, and S.gossip starts false, so the byte is 0
-- until the next GOSSIP_SHOW. The double's reload (load()) stands for the client's; what the client sends after a
-- real /reload is plan/06's L52 live check.
reset()
options = { option(11), option(12) }
fire("GOSSIP_SHOW")
r = frameNow()
check("before the reload: the window open with 2 options: 3", r and r.gossip == 3)
load()   -- a /reload; the window stays open in the double, and no GOSSIP_SHOW is fired
before = reads
r, r2 = frameNow(), frameNow()
check("after the reload, the window still open: 0 (S.gossip starts false), trader mode kept",
  r and r2 and r.format == 4 and r.flags % 2 == 1 and r.gossip == 0 and r2.gossip == 0)
check("after the reload: GetOptions is not read before a GOSSIP_SHOW", reads == before)
fire("GOSSIP_SHOW")
r = frameNow()
check("the next GOSSIP_SHOW: 1 + n again (2 options: 3)", r and r.gossip == 3 and reads > before)
fire("GOSSIP_CLOSED", false)

-- 3. The chunk size: format 3 holds 8 bytes less a chunk than format 1 (format 2's 7 and the gossip byte).
local E = HelloTrade.strip
check("format 3: the chunk size is 4,289 bytes at 9 bits and 4,000 squares, 519 at 6 bits and 1,000",
  E.chunkSize(4000, 9, 3) == 4289 and E.chunkSize(1000, 6, 3) == 519)
check("formats 1 and 2 keep their chunk sizes", E.chunkSize(4000, 9) == 4297 and E.chunkSize(4000, 9, 2) == 4290)

-- 4. The vectors of tests/vectors/trade/format3/: each frame as this encoder makes it from the vector's header.
local function hexOf(t) local p = {} for i, b in ipairs(t) do p[i] = string.format("%02X", b) end return table.concat(p) end
local function unhex(s) return (s:gsub("..", function(x) return string.char(tonumber(x, 16)) end)) end
local BASE = { format = 3, session = 4711, seq = 9, side = 2, lines = 5, perLine = 960, flags = 1, money = 123406,
  bagSlots = 12, lastSeq = 0, lastResult = 0, request = 0, requestAge = 0, mailSeq = 0, scanId = 0, cut = 0, chunks = 0,
  listId = 0, listChunks = 0, messages = {} }
local VECTORS = {
  gossip_closed = { gossip = 0 },
  gossip_open_none = { gossip = 1 },
  gossip_open_three = { gossip = 4 },
  gossip_most = { gossip = 255 },
  gossip_scan_chunk = { gossip = 2, scanId = 1796000000, cut = 1, chunks = 1,
    chunk = { stream = 0, index = 0, data = unhex("9D142819140105140D01030C6E0C002101") } },
}
for name, over in pairs(VECTORS) do
  local fh = io.open("tests/vectors/trade/format3/" .. name .. ".json")
  local text = fh and fh:read("*a") or ""
  if fh then fh:close() end
  local want, gossip = text:match('"frame": "(%x+)"'), tonumber(text:match('"gossip": (%d+)'))
  local frame = {}
  for k, v in pairs(BASE) do frame[k] = v end
  for k, v in pairs(over) do frame[k] = v end
  local got = hexOf(E.frame(frame))
  check("format 3 vector " .. name .. ": the encoder's frame", want ~= nil and got == want and gossip == over.gossip)
  if got ~= want then io.write("  got  ", got, "\n  want ", tostring(want), "\n") end
end

check("no addon error (the gossip byte)", #errors == 0 and #violations == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. src:sub(h1, h2) .. cases, "=hellotrade_gossip_test"))
chunk()
