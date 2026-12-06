-- HelloTrade 0.4.14: `keys ITEM` (414 section 15.11), on tests/hellotrade_test.lua's test double (its set-up part, up
-- to its first case). A read only: the distinct item keys (level, suffix) of the pieces of that id in the bags, each
-- with its count and its locked count, as a kind 18 message, then `ok`. The app names a key in `post` (15.10).
-- Run: lua5.1 tests/hellotrade_keys_test.lua
local f = assert(io.open("tests/hellotrade_test.lua"))
local src = f:read("*a")
f:close()
local cut = assert(src:find("\n-- 0. The test double refuses what the client does not do.", 1, true),
  "tests/hellotrade_test.lua: its first case is not where this test expects it")

local cases = [==[
local levels = {}   -- "bag:slot" -> { level, suffix, pet species } of the piece there (GetItemKeyFromItem); none: 0s
local keyFails = false
rawset(C_AuctionHouse, "GetItemKeyFromItem", checked("C_AuctionHouse.GetItemKeyFromItem", function(loc)
  if keyFails then error("the client raised") end
  local l = levels[loc.bagID .. ":" .. loc.slotIndex] or {}
  return { itemID = bags[loc.bagID][loc.slotIndex].itemID, itemLevel = l[1] or 0, itemSuffix = l[2] or 0,
    battlePetSpeciesID = l[3] or 0 }
end))
local function rows(s)   -- a seq's `keys` message as "total: level:suffix:count:locked ..."
  local m = msg("keys", s)
  if not m or type(m.rows) ~= "table" then return nil end
  local out = {}
  for i = 1, #m.rows, 4 do
    out[#out + 1] = m.rows[i] .. ":" .. m.rows[i + 1] .. ":" .. m.rows[i + 2] .. ":" .. m.rows[i + 3]
  end
  return m.item .. " " .. m.total .. ": " .. table.concat(out, " ")
end
local function before(s, kind)
  local k, r
  for i, m in ipairs(HelloTrade.messages) do
    if m.seq == s and m.kind == kind then k = i end
    if m.seq == s and m.kind == "result" then r = i end
  end
  return k ~= nil and r ~= nil and k < r
end
local s

-- No house needed; no piece of the id: an empty list, ok.
reset()
levels = {}
s = ht("keys 9")
check("keys, none in the bags, the house closed: ok, an empty list first", res(s) == "ok" and before(s, "keys")
  and rows(s) == "9 0: ")
check("... it calls nothing that acts", #calls == 0)

-- Each distinct key once, by level then suffix, with its count and its locked count; another id never counts.
reset()
bags[0] = { [1] = item(9), [2] = item(9), [3] = item(9), [4] = item(7) }
bags[1] = { [1] = item(9), [2] = item(9, 3) }
levels["0:1"], levels["0:2"], levels["0:3"] = { 620, 5 }, { 610, 0 }, { 610, 0 }
levels["1:1"], levels["1:2"] = { 610, 4 }, { 610, 0 }
bags[0][3].isLocked = true
s = ht("keys 9")
check("keys: each key once, by level then suffix; counts in pieces (a stack counts its size), locked apart",
  res(s) == "ok" and rows(s) == "9 3: 610:0:5:1 610:4:1:0 620:5:1:0")

-- A caged pet (a key with a species) is not a key `post` can name: not listed.
reset()
bags[0] = { [1] = item(9), [2] = item(9) }
levels["0:1"], levels["0:2"] = { 0, 0, 77 }, { 25, 0 }
s = ht("keys 9")
check("keys: a piece whose key has a pet species is not listed", rows(s) == "9 1: 25:0:1:0")

-- At most 12 keys go in the message (its body stays small); the total says how many there are.
reset()
bags[0], bags[1], bags[2], bags[3] = {}, {}, {}, {}
for i = 1, 13 do
  local b, sl = math.floor((i - 1) / 4), (i - 1) % 4 + 1
  bags[b][sl] = item(9)
  levels[b .. ":" .. sl] = { 600 + i, 0 }
end
s = ht("keys 9")
local m = msg("keys", s) or {}
check("keys: 13 keys: total 13, the first 12 listed (lowest levels)", res(s) == "ok" and m.total == 13
  and #m.rows == 48 and m.rows[1] == 601 and m.rows[45] == 612)
check("... its strip message fits the message reserve (128 bytes)", #HelloTrade.strip.message(m) <= 128)

-- Wide numbers (a 5-byte suffix, stacks of 200): 12 keys do not fit 128 bytes; the longest prefix that fits goes.
reset()
bags[0], bags[1], bags[2] = {}, {}, {}
for i = 1, 12 do
  local b, sl = math.floor((i - 1) / 4), (i - 1) % 4 + 1
  bags[b][sl] = item(9, 200)
  bags[b][sl].isLocked = true
  levels[b .. ":" .. sl] = { 600 + i, 4294967295 }
end
s = ht("keys 9")
m = msg("keys", s) or {}
check("keys: 12 wide keys: total 12, the first 10 listed (11 would pass 128 bytes), lowest levels first",
  res(s) == "ok" and m.total == 12 and #m.rows == 40 and m.rows[1] == 601 and m.rows[37] == 610
  and #HelloTrade.strip.message(m) <= 128)

-- The reagent bag (bag 5) counts, and a locked stack counts its size in both counts.
reset()
bags[0], bags[5] = { [1] = item(9) }, { [1] = item(9, 20) }
bags[5][1].isLocked = true
levels["0:1"], levels["5:1"] = { 610, 0 }, { 610, 0 }
s = ht("keys 9")
check("keys: a locked stack of 20 in the reagent bag: count 21, locked 20", rows(s) == "9 1: 610:0:21:20")

-- The item's info not yet cached (GetItemInfo gives nothing): the key comes from the bag piece all the same.
reset()
bags[0] = { [1] = item(9) }
levels["0:1"] = { 610, 3 }
local info0 = C_Item.GetItemInfo
rawset(C_Item, "GetItemInfo", checked("C_Item.GetItemInfo", function() end))
s = ht("keys 9")
rawset(C_Item, "GetItemInfo", info0)
check("keys: the item's info not cached: its key listed all the same", res(s) == "ok" and rows(s) == "9 1: 610:3:1:0")

-- A read that raises: failed, no message, a log line.
reset()
bags[0] = { [1] = item(9) }
keyFails = true
s = ht("keys 9")
keyFails = false
check("keys: a read raises: failed, no keys message, a log line", res(s) == "failed" and msg("keys", s) == nil
  and table.concat(HelloTradeDB.log, "\n"):find(("keys %d: a read raised"):format(s), 1, true) ~= nil)

-- Arguments and mode.
reset()
local all = true
for _, line in ipairs({ "keys", "keys 0", "keys x", "keys 9 1", "keys 1234567890123456" }) do
  local q = ht(line)
  if res(q) ~= "bad" or msg("keys", q) then all = false; out("  not bad: " .. line .. " -> " .. tostring(res(q))) end
end
check("keys: no id, 0, not a number, more words, 16 digits: bad, no message", all)
ht("mode off")
check("keys with mode off: off", res(ht("keys 9")) == "off")

-- The strip: kind 18, seq, item, total, the count of rows listed, then level, suffix, count, locked each.
local E = HelloTrade.strip
check("the strip carries keys as kind 18",
  E.message({ n = 7, kind = "keys", seq = 5, item = 9, total = 2, rows = { 610, 0, 4, 1, 620, 5, 1, 0 } })
    == string.char(0, 7, 18, 14, 5, 9, 2, 2, 226, 4, 0, 4, 1, 236, 4, 5, 1, 0))

check("no addon error (keys)", #errors == 0 and #violations == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_keys_test"))
chunk()
