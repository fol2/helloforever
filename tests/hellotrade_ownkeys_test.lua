-- HelloTrade 0.4.17: `ownkeys ITEM` (414 section 15.12), on tests/hellotrade_test.lua's test double (its set-up part,
-- up to its first case). A read only: the character's own auctions of that id in the client's owned list, each with its
-- auction id, level and suffix (its item key), as a kind 19 message, then `ok`. The app re-posts and undercuts by key.
-- Run: lua5.1 tests/hellotrade_ownkeys_test.lua
local f = assert(io.open("tests/hellotrade_test.lua"))
local src = f:read("*a")
f:close()
local cut = assert(src:find("\n-- 0. The test double refuses what the client does not do.", 1, true),
  "tests/hellotrade_test.lua: its first case is not where this test expects it")

local cases = [==[
local function own(id, item, level, suffix, pet)   -- an OwnedAuctionInfo with its item key
  local k = key(item, level, suffix)
  k.battlePetSpeciesID = pet or 0
  return { auctionID = id, itemKey = k, quantity = 1, buyoutAmount = 5000, timeLeftSeconds = 7000, status = 0 }
end
local function rows(s)   -- a seq's `ownkeys` message as "item total: auction:level:suffix ..."
  local m = msg("ownkeys", s)
  if not m or type(m.list) ~= "table" then return nil end
  local out = {}
  for i = 1, #m.list, 3 do out[#out + 1] = m.list[i] .. ":" .. m.list[i + 1] .. ":" .. m.list[i + 2] end
  return m.item .. " " .. m.total .. ": " .. table.concat(out, " ")
end
local s

-- No house needed; none of the id: an empty list, ok, nothing called that acts.
reset()
s = ht("ownkeys 9")
check("ownkeys, no own auction, the house closed: ok, an empty list", res(s) == "ok" and rows(s) == "9 0: " and #calls == 0)

-- Each own auction of the id once, by auction id; another id and a caged pet are not listed.
reset()
ah.owned = { own(905, 9, 620, 5), own(901, 9, 610, 0), own(903, 7, 610, 0), own(902, 9, 610, 4), own(904, 9, 0, 0, 77) }
s = ht("ownkeys 9")
check("ownkeys: the id's auctions by auction id, each with its level and suffix; no other id, no pet",
  res(s) == "ok" and rows(s) == "9 3: 901:610:0 902:610:4 905:620:5")

-- Wide numbers: the longest prefix that fits the 128-byte message reserve, at most 12; the total says how many.
reset()
ah.owned = {}
for i = 1, 14 do ah.owned[i] = own(4000000000 + i, 9, 600 + i, 4294967295) end
s = ht("ownkeys 9")
local m = msg("ownkeys", s) or {}
check("ownkeys: 14 wide auctions: total 14, the first 10 listed (an 11th would pass 128 bytes)",
  res(s) == "ok" and m.total == 14 and #m.list == 30 and m.list[1] == 4000000001
  and #HelloTrade.strip.message(m) <= 128)
reset()
ah.owned = {}
for i = 1, 14 do ah.owned[i] = own(i, 9, 1, 0) end
s = ht("ownkeys 9")
m = msg("ownkeys", s) or {}
check("ownkeys: 14 narrow auctions: total 14, 12 listed", m.total == 14 and #m.list == 36)

-- The owned list not loaded in full, or a row missing in its range: noanswer, no message (an `owned` loads it).
reset()
ah.owned, ah.full = {}, false
s = ht("ownkeys 9")
check("ownkeys: the list not loaded: noanswer, no message", res(s) == "noanswer" and msg("ownkeys", s) == nil)
reset()
ah.owned, ah.full = { own(901, 9, 610, 0) }, false
s = ht("ownkeys 9")
check("ownkeys: the list loaded in part: noanswer, no message", res(s) == "noanswer" and msg("ownkeys", s) == nil)
reset()
ah.owned, ah.num = { own(901, 9, 610, 0), own(902, 9, 610, 4) }, 3
s = ht("ownkeys 9")
ah.num = nil
check("ownkeys: a row missing in the count's range: noanswer, no message", res(s) == "noanswer" and msg("ownkeys", s) == nil)
reset()
ah.owned, ah.full = {}, true
check("ownkeys: a full list with none: ok, an empty list", rows(ht("ownkeys 9")) == "9 0: ")

-- #533: two pieces of one id with two suffixes taken from mail: `keys` gives both keys after the `mail`.
local lv = {}
rawset(C_AuctionHouse, "GetItemKeyFromItem", checked("C_AuctionHouse.GetItemKeyFromItem", function(loc)
  local l = lv[loc.bagID .. ":" .. loc.slotIndex] or {}
  return { itemID = bags[loc.bagID][loc.slotIndex].itemID, itemLevel = l[1] or 0, itemSuffix = l[2] or 0,
    battlePetSpeciesID = 0 }
end))
reset()
fire("MAIL_SHOW")
inbox = { { items = 1, count = 1, id = 9, invoice = true }, { items = 1, count = 1, id = 9, invoice = true } }
s = ht("mail")
advance(0.4 * 4)
lv["4:1"], lv["4:2"] = { 610, 5 }, { 610, 3 }
local k = ht("keys 9")
local km = msg("keys", k) or {}
check("#533: two pieces of id 9 with suffixes 5 and 3 from mail: keys lists both, one each",
  res(s) == "ok" and res(k) == "ok" and km.total == 2 and table.concat(km.rows or {}, ",") == "610,3,1,0,610,5,1,0")

-- A read that raises: failed, no message, a log line.
reset()
ah.owned = { own(901, 9, 610, 0) }
ah.owned[1].itemKey = nil
s = ht("ownkeys 9")
check("ownkeys: a read raises: failed, no message, a log line", res(s) == "failed" and msg("ownkeys", s) == nil
  and table.concat(HelloTradeDB.log, "\n"):find(("ownkeys %d: a read raised"):format(s), 1, true) ~= nil)

-- Arguments and mode.
reset()
local all = true
for _, line in ipairs({ "ownkeys", "ownkeys 0", "ownkeys x", "ownkeys 9 1", "ownkeys 1234567890123456" }) do
  local q = ht(line)
  if res(q) ~= "bad" or msg("ownkeys", q) then all = false; out("  not bad: " .. line .. " -> " .. tostring(res(q))) end
end
check("ownkeys: no id, 0, not a number, more words, 16 digits: bad, no message", all)
ht("mode off")
check("ownkeys with mode off: off", res(ht("ownkeys 9")) == "off")

-- `cached ITEM` (15.13): whether the client holds the item's data now: `ok` yes, `none` no; a read only.
local cachedNow = {}
rawset(C_Item, "IsItemDataCachedByID", checked("C_Item.IsItemDataCachedByID", function(id) return cachedNow[id] == true end))
reset()
cachedNow[9] = true
check("cached 9, the data held: ok, nothing called that acts", res(ht("cached 9")) == "ok" and #calls == 0)
check("cached 8, the data not held: none", res(ht("cached 8")) == "none")
rawset(C_Item, "IsItemDataCachedByID", checked("C_Item.IsItemDataCachedByID", function() error("raised") end))
s = ht("cached 9")
check("cached: a read raises: failed, a log line", res(s) == "failed"
  and table.concat(HelloTradeDB.log, "\n"):find(("cached %d: a read raised"):format(s), 1, true) ~= nil)
all = true
for _, line in ipairs({ "cached", "cached 0", "cached x", "cached 9 1", "cached 1234567890123456" }) do
  if res(ht(line)) ~= "bad" then all = false; out("  not bad: " .. line) end
end
check("cached: no id, 0, not a number, more words, 16 digits: bad", all)
ht("mode off")
check("cached with mode off: off", res(ht("cached 9")) == "off")

-- The strip: kind 19, seq, item, total, the count listed, then auction id, level, suffix each.
local E = HelloTrade.strip
check("the strip carries ownkeys as kind 19",
  E.message({ n = 7, kind = "ownkeys", seq = 5, item = 9, total = 1, list = { 901, 610, 4 } })
    == string.char(0, 7, 19, 9, 5, 9, 1, 1, 133, 7, 226, 4, 4))

check("no addon error (ownkeys)", #errors == 0 and #violations == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_ownkeys_test"))
chunk()
