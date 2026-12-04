-- HelloTrade 0.4.8: Auctionator's scan ends (414 section 15.8), on tests/hellotrade_test.lua's test double (its set-up
-- part, up to its first case). HelloTrade listens on Auctionator's own event bus for its two ScanComplete events and
-- posts an `auctionator` message (kind 16): seq 0, which scan (1 the summary scan, 2 the full scan), the rows the
-- event carries, and the client's time(). Without Auctionator, or with a bus of another shape: one log line, no error.
-- Run: lua5.1 tests/hellotrade_atr_test.lua
local f = assert(io.open("tests/hellotrade_test.lua"))
local src = f:read("*a")
f:close()
local cut = assert(src:find("\n-- 0. The test double refuses what the client does not do.", 1, true),
  "tests/hellotrade_test.lua: its first case is not where this test expects it")

local cases = [==[
local function mm(kind) return msg(kind) or {} end   -- a missing message fails its check, not the run
local SUMMARY, FULL = "full_incremental_scan_complete", "replicate_scan_complete"   -- Auctionator 358's names
local clock = 1796400000
time = function() return clock end   -- the client's time() (Lua's os.time)
-- Auctionator's event bus as its EventBusMixin: Register(listener, names) needs listener.ReceiveEvent; Fire calls
-- listener:ReceiveEvent(name, ...) for each listener of that name.
local bus = {}
local function auctionator()
  return {
    IncrementalScan = { Events = { ScanComplete = SUMMARY, PricesProcessed = "incremental_prices_processed" } },
    FullScan = { Events = { ScanComplete = FULL } },
    EventBus = { Register = function(self, listener, names)
      if listener.ReceiveEvent == nil then error("Attempted to register an invalid listener!") end
      for _, n in ipairs(names) do
        bus[n] = bus[n] or {}
        table.insert(bus[n], listener)
      end
      return self
    end },
  }
end
local function busFire(name, ...) for _, l in ipairs(bus[name] or {}) do l:ReceiveEvent(name, ...) end end
local function open()   -- a fresh install with Auctionator loaded first (OptionalDeps), mode on
  for k in pairs(bus) do bus[k] = nil end
  reset()
end
local function logged(p)
  for _, l in ipairs(HelloTradeDB.log or {}) do if tostring(l):find(p) then return true end end
  return false
end
local m

-- Auctionator's summary scan ends: one message, from its event's rows.
Auctionator = auctionator()
open()
local names = {}
for n in pairs(bus) do names[#names + 1] = n end
table.sort(names)
check("it listens to the two ScanComplete events only", #names == 2 and names[1] == SUMMARY and names[2] == FULL
  and #bus[SUMMARY] == 1 and #bus[FULL] == 1)
busFire(SUMMARY, { {}, {}, {} })
m = mm("auctionator")
check("summary scan complete: an auctionator message, seq 0, scan 1, its rows, the time",
  m.seq == 0 and m.scan == 1 and m.rows == 3 and m.at == clock)
check("... and a log line", logged("auctionator: scan 1 complete, 3 rows"))
clock = clock + 5
busFire(FULL, { {}, {} })
m = HelloTrade.messages[#HelloTrade.messages]
check("full scan complete: scan 2, its rows, the new time", m.kind == "auctionator" and m.scan == 2 and m.rows == 2
  and m.at == clock)
busFire(SUMMARY, nil)
m = HelloTrade.messages[#HelloTrade.messages]
check("an event with no rows table: rows 0", m.kind == "auctionator" and m.rows == 0)
ht("mode off")
busFire(SUMMARY, { {} })
m = HelloTrade.messages[#HelloTrade.messages]
check("with mode off it is still posted (the strip's tail and the next mode on carry it)",
  m.kind == "auctionator" and m.rows == 1)

-- No Auctionator: no listener, one log line, no error.
Auctionator = nil
open()
check("no Auctionator: no error, a log line", #errors == 0 and logged("auctionator: not loaded"))

-- A bus of another shape (a later Auctionator): no error, a log line, nothing registered.
Auctionator = auctionator()
Auctionator.FullScan = nil
open()
check("Auctionator of another shape: no error, a log line, nothing registered",
  #errors == 0 and logged("auctionator: its scan ends are not followed") and next(bus) == nil)
Auctionator = auctionator()
Auctionator.EventBus.Register = function() error("the bus raised") end
open()
check("a bus that raises: no error, a log line", #errors == 0 and logged("auctionator: its scan ends are not followed"))

-- The strip: kind 16, the body in this order (414-strip section 8).
local E = HelloTrade.strip
local b = E.message({ n = 9, kind = "auctionator", seq = 0, scan = 1, rows = 300, at = 1796400000 })
check("the strip carries auctionator as kind 16: seq, scan, rows, at",
  b == string.char(0, 9, 16, 9, 0, 1, 172, 2, 128, 199, 203, 216, 6))

Auctionator = nil
check("no addon error (auctionator)", #errors == 0 and #violations == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_atr_test"))
chunk()
