-- HelloTrade 0.4.45: the trade strip's panels byte (docs/specs/414-strip.md section 8, format 4), on
-- tests/hellotrade_test.lua's test double (its set-up part, up to its first case) and its strip read-back (the helpers
-- at the start of its section 14); and the format 4 vectors of tests/vectors/trade/format4/ against the encoder.
-- The byte: bit 1 (value 1) set while the client's game menu (GameMenuFrame) is shown; every other bit 0 (reserved).
-- Read at each frame through pcall: a missing frame, or an IsShown that raises, counts as 0.
-- Run: lua5.1 tests/hellotrade_panels_test.lua
local f = assert(io.open("tests/hellotrade_test.lua"))
local src = f:read("*a")
f:close()
local cut = assert(src:find("\n-- 0. The test double refuses what the client does not do.", 1, true),
  "tests/hellotrade_test.lua: its first case is not where this test expects it")
local h1 = assert(src:find("\n-- 14. The trade strip as drawn", 1, true), "tests/hellotrade_test.lua: no section 14")
local h2 = assert(src:find("\nHelloLinkDB = { size2 = 2, y = 0 }", h1, true), "tests/hellotrade_test.lua: no read-back end")

local cases = [==[
HelloLinkDB = { size2 = 2, y = 0 }

-- The game menu: a widget, a plain table as GameTooltip is in the double. menu.shown: what IsShown gives; menu.raise:
-- IsShown raises; asks: IsShown calls; selfOk: each call came with the frame as self (a method call).
local menu, asks, selfOk = { shown = false, raise = false }, 0, true
local frame = {}
function frame.IsShown(self)
  asks = asks + 1
  if self ~= frame then selfOk = false end
  if menu.raise then error("IsShown raised", 0) end
  return menu.shown
end
local options = {}
local function option(id)   -- as the client's GossipOptionUIInfo (tests/hellotrade_gossip_test.lua)
  return { gossipOptionID = id, name = "Option " .. id, icon = 132060, rewards = {}, status = 0, flags = 0,
    selectOptionWhenOnlyOption = false, orderIndex = id }
end
C_GossipInfo = api("C_GossipInfo", { GetOptions = function() return options end, SelectOption = function() end })

-- 1. The header as drawn.
GameMenuFrame = nil
reset()   -- mode on, nothing open
local r = frameNow()
check("format 4: the area draws format 4 with good checks", r and r.format == 4 and r.checkOk)
check("no GameMenuFrame at all: the panels byte is 0, no addon error", r.panels == 0 and #errors == 0)
check("the gossip byte is still there, before the panels byte", r.gossip == 0 and r.listId == 0)
GameMenuFrame = frame
r = frameNow()
check("the game menu hidden: 0", r.panels == 0 and asks >= 1)
menu.shown = true
r = frameNow()
check("the game menu shown: 1 at the next frame (0.1 s)", r.panels == 1 and r.checkOk)
check("IsShown is a method call on the frame", selfOk)
local before = asks
r = frameNow()
local r2 = frameNow()
check("read again at each frame while it shows: 1 and 1", r.panels == 1 and r2.panels == 1 and asks >= before + 2)
menu.shown = false
r = frameNow()
check("the game menu closed: 0 at the next frame (0.1 s)", r.panels == 0)
menu.shown, menu.raise = true, true
r = frameNow()
check("an IsShown that raises counts as 0, no addon error", r.panels == 0 and r.checkOk and #errors == 0)
menu.raise = false
r = frameNow()
check("a good read again: 1", r.panels == 1)
-- faults injected on purpose, outside the client's contract: a frame with no IsShown, a global that is no table
GameMenuFrame = {}
r = frameNow()
check("a GameMenuFrame with no IsShown: 0, no addon error", r.panels == 0 and #errors == 0)
GameMenuFrame = 7
r = frameNow()
check("a GameMenuFrame that is no frame: 0, no addon error", r.panels == 0 and #errors == 0)
GameMenuFrame = frame

-- 2. With a gossip window: both bytes, each its own.
options = { option(11), option(12), option(13) }
fire("GOSSIP_SHOW")
r = frameNow()
check("the game menu shown and a gossip window with 3 options: gossip 4, panels 1", r.gossip == 4 and r.panels == 1)
menu.shown = false
r = frameNow()
check("the game menu closed, the gossip window still open: gossip 4, panels 0", r.gossip == 4 and r.panels == 0)
fire("GOSSIP_CLOSED", false)
menu.shown = true

-- 3. The tail after mode off carries the byte too (414-strip section 8, "Mode off and the tail").
ht("mode off")
r = frameNow()
check("the tail (flag 128): format 4 with the panels byte", r and r.flags >= 128 and r.format == 4 and r.panels == 1)
menu.shown = false

-- 4. The chunk size: format 4 holds 9 bytes less a chunk than format 1 (format 3's 8 and the panels byte).
local E = HelloTrade.strip
check("format 4: the chunk size is 4,288 bytes at 9 bits and 4,000 squares, 518 at 6 bits and 1,000",
  E.chunkSize(4000, 9, 4) == 4288 and E.chunkSize(1000, 6, 4) == 518)
check("formats 1 to 3 keep their chunk sizes",
  E.chunkSize(4000, 9) == 4297 and E.chunkSize(4000, 9, 2) == 4290 and E.chunkSize(4000, 9, 3) == 4289)
check("format 3 frames are still encoded without the panels byte",
  #E.frame({ format = 3, session = 1, seq = 1, side = 2, lines = 5, perLine = 960, flags = 1, money = 0, bagSlots = 0,
    lastSeq = 0, lastResult = 0, request = 0, requestAge = 0, mailSeq = 0, scanId = 0, cut = 0, chunks = 0, listId = 0,
    listChunks = 0, gossip = 0, panels = 1, messages = {} }) == 46)

-- 5. The vectors of tests/vectors/trade/format4/: each frame as this encoder makes it from the vector's header.
local function hexOf(t) local p = {} for i, b in ipairs(t) do p[i] = string.format("%02X", b) end return table.concat(p) end
local function unhex(s) return (s:gsub("..", function(x) return string.char(tonumber(x, 16)) end)) end
local BASE = { format = 4, session = 4711, seq = 9, side = 2, lines = 5, perLine = 960, flags = 1, money = 123406,
  bagSlots = 12, lastSeq = 0, lastResult = 0, request = 0, requestAge = 0, mailSeq = 0, scanId = 0, cut = 0, chunks = 0,
  listId = 0, listChunks = 0, gossip = 0, messages = {} }
local VECTORS = {
  menu_hidden = { panels = 0 },
  menu_shown = { panels = 1 },
  menu_shown_gossip = { gossip = 4, panels = 1 },
  menu_reserved_bits = { panels = 254 },
  menu_shown_scan_chunk = { gossip = 2, panels = 1, scanId = 1796000000, cut = 1, chunks = 1,
    chunk = { stream = 0, index = 0, data = unhex("9D142819140105140D01030C6E0C002101") } },
}
for name, over in pairs(VECTORS) do
  local fh = io.open("tests/vectors/trade/format4/" .. name .. ".json")
  local text = fh and fh:read("*a") or ""
  if fh then fh:close() end
  local want, panels = text:match('"frame": "(%x+)"'), tonumber(text:match('"panels": (%d+)'))
  local fr = {}
  for k, v in pairs(BASE) do fr[k] = v end
  for k, v in pairs(over) do fr[k] = v end
  local got = hexOf(E.frame(fr))
  check("format 4 vector " .. name .. ": the encoder's frame", want ~= nil and got == want and panels == over.panels)
  if got ~= want then io.write("  got  ", got, "\n  want ", tostring(want), "\n") end
end

check("no addon error (the panels byte)", #errors == 0 and #violations == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. src:sub(h1, h2) .. cases, "=hellotrade_panels_test"))
chunk()
