-- HelloTrade 0.4.10: `bags` (414 section 15.8), on tests/hellotrade_test.lua's test double (its set-up part, up to its
-- first case). It reads the bag slots 1 to 5 (the four bag slots, then the reagent bag) and answers a `bags` message,
-- then `ok`: each slot's number, the item id of the bag in it (0: empty) and that bag's slots (0: empty). It calls
-- nothing that acts, and a running command does not stop it.
-- Run: lua5.1 tests/hellotrade_bags_test.lua
local f = assert(io.open("tests/hellotrade_test.lua"))
local src = f:read("*a")
f:close()
local cut = assert(src:find("\n-- 0. The test double refuses what the client does not do.", 1, true),
  "tests/hellotrade_test.lua: its first case is not where this test expects it")

local cases = [==[
local function addTo(ns, t, name, fn) rawset(t, name, checked(ns .. "." .. name, fn)) end
-- Bag slot b is inventory id 30 + b (the client's CONTAINER_BAG_OFFSET); equipped: inventory id -> item id;
-- sizes: bag -> its slots (the backpack's 16 when not set).
local equipped, sizes = {}, {}
addTo("C_Container", C_Container, "ContainerIDToInventoryID", function(b) return 30 + b end)
addTo("C_Container", C_Container, "GetContainerNumSlots", function(b)
  if b == 0 then return sizes[0] or 16 end
  return equipped[30 + b] and (sizes[b] or 0) or 0
end)
GetInventoryItemID = checked("GetInventoryItemID", function(_, inv) return equipped[inv] end)
local function fresh()
  reset()
  equipped, sizes = {}, {}
end
local function list(s)   -- a seq's `bags` message as "bag:item:slots ..."
  local m = msg("bags", s)
  if not m or type(m.list) ~= "table" then return nil end
  local out = {}
  for i = 1, #m.list, 3 do out[#out + 1] = m.list[i] .. ":" .. m.list[i + 1] .. ":" .. m.list[i + 2] end
  return table.concat(out, " ")
end
local function before(s, kind)   -- a seq's message of a kind comes before its result
  local k, r
  for i, m in ipairs(HelloTrade.messages) do
    if m.seq == s and m.kind == kind then k = i end
    if m.seq == s and m.kind == "result" then r = i end
  end
  return k ~= nil and r ~= nil and k < r
end

fresh()
local s = ht("bags")
check("bags with no bag equipped: ok, a bags message first, every slot 0",
  res(s) == "ok" and before(s, "bags") and list(s) == "1:0:0 2:0:0 3:0:0 4:0:0 5:0:0")
check("bags calls nothing that acts", #calls == 0)

fresh()
equipped[31], sizes[1] = 4500, 16
equipped[33], sizes[3] = 4501, 20
equipped[35], sizes[5] = 4599, 36
s = ht("bags")
check("bags: slots 1, 3 and the reagent bag (5) hold bags: their item ids and slots, in slot order",
  res(s) == "ok" and list(s) == "1:4500:16 2:0:0 3:4501:20 4:0:0 5:4599:36")
equipped[32], sizes[2] = 4502, 12
s = ht("bags")
check("bags again after a bag is equipped: the new bag shows", list(s) == "1:4500:16 2:4502:12 3:4501:20 4:0:0 5:4599:36")

fresh()
for _, line in ipairs({ "bags x", "bags 1", "bags 1 2" }) do
  local q = ht(line)
  check("'" .. line .. "' is bad, no bags message", res(q) == "bad" and msg("bags", q) == nil)
end

fresh()
ht("mode off")
s = ht("bags")
check("bags with mode off: off, no bags message", res(s) == "off" and msg("bags", s) == nil)

-- A read, not an action: a command that runs (here a `price`, its query in flight) is not stopped or answered by it.
fresh()
fire("AUCTION_HOUSE_SHOW")
equipped[31], sizes[1] = 4500, 16
local p = ht("price 2589")
s = ht("bags")
check("bags while a command runs: ok, with its message", res(s) == "ok" and list(s) == "1:4500:16 2:0:0 3:0:0 4:0:0 5:0:0")
check("... and the running command still runs, its one query sent", res(p) == "pending" and #calls == 1)
advance(0.2)
tiers[2589] = { { 50, 3 } }
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
advance(0.2)
check("... and it still ends by its own rule", res(p) == "ok" and msg("price", p) ~= nil)

-- A running buy (its request in flight): bags leaves the request and its age alone, the header shows bags' own seq
-- and ok, and the buy still ends by its own events.
fresh()
fire("AUCTION_HOUSE_SHOW")
local u = ht("buy 1 5 10")
advance(1)
s = ht("bags")
check("bags while a buy runs: the request in flight and its age stay",
  res(s) == "ok" and S().inflight == "start" and S().age >= 1 and #calls == 1)
check("... the header shows bags' own seq and ok", S().seq == s and S().result == "ok")
fire("COMMODITY_PRICE_UPDATED", 10, 50)
fire("COMMODITY_PURCHASE_SUCCEEDED")
check("... and the buy ends ok by its own events, the header then its seq",
  res(u) == "ok" and calls[2] == "confirm 1 5" and S().seq == u and S().result == "ok")

-- The strip: kind 16, seq, the count of slots, then for each slot its number, item id and slots (414-strip section 8).
local E = HelloTrade.strip
local b = E.message({ n = 7, kind = "bags", seq = 5, list = { 1, 4500, 16, 2, 0, 0, 3, 0, 0, 4, 0, 0, 5, 0, 0 } })
check("the strip carries bags as kind 16: seq, count 5, then slot, item, slots each",
  b == string.char(0, 7, 16, 18, 5, 5, 1, 148, 35, 16, 2, 0, 0, 3, 0, 0, 4, 0, 0, 5, 0, 0))

check("no addon error (bags)", #errors == 0 and #violations == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_bags_test"))
chunk()
