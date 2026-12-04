-- HelloTrade 0.4.13: `post` lists a piece that is not a commodity (414 section 15.10), on tests/hellotrade_test.lua's
-- test double (its set-up part, up to its first case). GetItemCommodityStatus 1 (an item) posts one piece with
-- C_AuctionHouse.PostItem at the buyout named, never below the vendor's price (why 20); a commodity posts as before.
-- Run: lua5.1 tests/hellotrade_post_test.lua
local f = assert(io.open("tests/hellotrade_test.lua"))
local src = f:read("*a")
f:close()
local cut = assert(src:find("\n-- 0. The test double refuses what the client does not do.", 1, true),
  "tests/hellotrade_test.lua: its first case is not where this test expects it")

local cases = [==[
local function count(p) local n = 0; for _, c in ipairs(calls) do if c:find(p) then n = n + 1 end end; return n end
local function why(s) local m = msg("not done", s); return m and m.why end
local function posting(status)   -- mode on, the house open, two pieces of item 9 in bag 0 (slots 1 and 2)
  reset()
  fire("AUCTION_HOUSE_SHOW")
  bags[0] = { [1] = item(9), [2] = item(9) }
  ah.status, ah.itemDeposit = status or 1, 40
  calls, restrictedCalls = {}, 0
end
-- The two item calls the main double does not have (AuctionHouseDocumentation at the mirror commit).
rawset(C_AuctionHouse, "PostItem", checked("C_AuctionHouse.PostItem", function(loc, duration, qty, bid, buyout)
  rec(("post item %d:%d %d %d %s %.0f"):format(loc.bagID, loc.slotIndex, duration, qty, tostring(bid), buyout))
  for _, e in ipairs(ah.during) do fire(unpack(e)) end
  if ah.raise then error("the client raised in PostItem") end
  money = money - (ah.spend or 0)
  return ah.needs
end))
local levels = {}   -- "bag:slot" -> the item level of the piece there (GetItemKeyFromItem); none: 0
rawset(C_AuctionHouse, "GetItemKeyFromItem", checked("C_AuctionHouse.GetItemKeyFromItem", function(loc)
  return key(bags[loc.bagID][loc.slotIndex].itemID, levels[loc.bagID .. ":" .. loc.slotIndex])
end))
rawset(C_AuctionHouse, "CalculateItemDeposit", checked("C_AuctionHouse.CalculateItemDeposit", function(loc, duration, qty)
  rec(("item deposit %d:%d %d %d"):format(loc.bagID, loc.slotIndex, duration, qty))
  return ah.itemDeposit
end))
local s, m

-- An item: one piece, PostItem with no bid and the buyout named, from the first unlocked slot.
posting()
bags[0][1].isLocked = true
s = ht("post 9 1 5000 2")
check("an item: PostItem from the first unlocked slot, no bid, the buyout named; pending",
  res(s) == "pending" and calls[#calls] == "post item 0:2 2 1 nil 5000" and restrictedCalls == 1)
check("... its deposit from CalculateItemDeposit for that slot, one piece", count("^item deposit 0:2 2 1$") == 1
  and count("^deposit") == 0)
m = msg("deposit", s) or {}
check("... the deposit message: item, qty 1, unit the buyout, duration, deposit, the bags' count",
  m.item == 9 and m.qty == 1 and m.unit == 5000 and m.duration == 2 and m.deposit == 40 and m.bags == 2)
check("... another command while it runs: busy", res(ht("owned")) == "busy")
money = money - 40
bags[0][2] = nil
fire("AUCTION_HOUSE_AUCTION_CREATED", 901)
m = msg("posted", s) or {}
check("... AUCTION_HOUSE_AUCTION_CREATED: ok; posted with the auction, the buyout as its unit",
  res(s) == "ok" and m.item == 9 and m.qty == 1 and m.unit == 5000 and m.auction == 901 and m.result == "ok"
  and m.bagsCall == 2 and m.bagsEnd == 1 and m.fall == 40)

-- An item takes one piece a command: a larger quantity is bad, with nothing posted.
posting()
s = ht("post 9 2 5000 2")
check("an item, qty 2: bad; no deposit read, nothing posted", res(s) == "bad" and count("deposit") == 0
  and count("^post") == 0 and restrictedCalls == 0)

-- Pieces of one id that differ (level or suffix: their item keys): the app cannot name which, so none is posted.
posting()
levels["0:2"] = 610
bags[0][1].isLocked = true   -- a locked piece counts too: it is in the bags
s = ht("post 9 1 5000 2")
check("two pieces of the id with different item keys: refused, why 21; nothing posted",
  res(s) == "refused" and why(s) == 21 and count("^post") == 0 and msg("deposit", s) == nil)
levels["0:1"] = 610
bags[0][1].isLocked = false
s = ht("post 9 1 5000 2")
check("the same item key in every slot: posts", res(s) == "pending" and calls[#calls] == "post item 0:1 2 1 nil 5000")
fire("AUCTION_HOUSE_AUCTION_CREATED", 904)
check("... its log line names the piece's level and suffix",
  table.concat(HelloTradeDB.log, "\n"):find("post item 9 level 610 suffix 0", 1, true) ~= nil)
levels = {}

-- The floor: the vendor's price (GetItemInfo's sellPrice, 7 in the double).
posting()
s = ht("post 9 1 6 2")
check("an item below the vendor's price: refused, why 20; nothing posted",
  res(s) == "refused" and why(s) == 20 and msg("not done", s).verb == 1 and msg("not done", s).id == 9
  and count("^post") == 0 and msg("deposit", s) == nil)
s = ht("post 9 1 7 2")
check("an item at the vendor's price: posts", res(s) == "pending" and calls[#calls] == "post item 0:1 2 1 nil 7")
fire("AUCTION_HOUSE_AUCTION_CREATED", 902)
local info0 = C_Item.GetItemInfo
rawset(C_Item, "GetItemInfo", checked("C_Item.GetItemInfo", function() end))   -- not cached yet: no values
s = ht("post 9 1 5000 2")
check("the vendor's price not known: refused, why 20; nothing posted", res(s) == "refused" and why(s) == 20
  and count("^post") == 1)
rawset(C_Item, "GetItemInfo", info0)

-- The rest of section 14.3 holds for an item: no deposit figure, money, a confirmation asked, an error.
posting()
ah.itemDeposit = nil
s = ht("post 9 1 5000 2")
check("an item with no deposit figure: refused, why 5; no deposit message", res(s) == "refused" and why(s) == 5
  and msg("deposit", s) == nil and count("^post") == 0)
ah.itemDeposit = money + 1
s = ht("post 9 1 5000 2")
check("an item's deposit above the purse: money; nothing posted", res(s) == "money" and count("^post") == 0)
ah.itemDeposit, ah.needs = 40, true
s = ht("post 9 1 5000 2")
check("PostItem asks a confirmation: refused, why 4; never confirmed; posted refused",
  res(s) == "refused" and why(s) == 4 and (msg("posted", s) or {}).result == "refused")
ah.needs = false
s = ht("post 9 1 5000 2")
fire("AUCTION_HOUSE_POST_ERROR")
check("AUCTION_HOUSE_POST_ERROR after PostItem: failed, why 8", res(s) == "failed" and why(s) == 8)
ah.copper = false
s = ht("post 9 1 5050 2")
check("no copper values: an item's buyout that is not whole silver is bad", res(s) == "bad")

-- Why 3 now means only neither: the client does not know what the piece is (status 0).
posting(0)
s = ht("post 9 1 5000 2")
check("status 0 (neither): refused, why 3; nothing posted", res(s) == "refused" and why(s) == 3 and count("^post") == 0)

-- A commodity posts as before, with no floor.
posting(2)
bags[0] = { [2] = item(2589, 20) }
s = ht("post 2589 2 3 3")
check("a commodity: PostCommodity as before, below the vendor's price too (no floor)",
  res(s) == "pending" and calls[#calls] == "post 0:2 3 2 3" and count("item deposit") == 0)
fire("AUCTION_HOUSE_AUCTION_CREATED", 903)

check("no addon error (post item)", #errors == 0 and #violations == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_post_test"))
chunk()
