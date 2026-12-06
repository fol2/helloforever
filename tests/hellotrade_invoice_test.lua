-- HelloTrade 0.4.20: an `invoice` message for each auction-house mail the `mail` command takes (414 section 15.16), on
-- tests/hellotrade_test.lua's test double (its set-up part, up to its first case).
-- Run: lua5.1 tests/hellotrade_invoice_test.lua
local f = assert(io.open("tests/hellotrade_test.lua"))
local src = f:read("*a")
f:close()
local cut = assert(src:find("\n-- 0. The test double refuses what the client does not do.", 1, true),
  "tests/hellotrade_test.lua: its first case is not where this test expects it")

local cases = [==[
-- inbox[i].invoice: true (the double's default invoice) or the client's returns in order: invoiceType, itemName,
-- playerName, bid, buyout, deposit, consignment, moneyDelay, etaHour, etaMin, count, commerceAuction.
rawset(_G, "GetInboxInvoiceInfo", checked("GetInboxInvoiceInfo", function(i)
  local v = inbox[i].invoice
  if type(v) == "table" then return unpack(v, 1, 12) end
  if v then return "seller", "Item", "Someone", 0, 0, 0, 0, 0, 0, 0, 1, false end
end))
local LONG = ("é"):rep(25) .. "x"   -- 51 bytes: the cache knows it by its whole name
local NAMES = { ["Linen Cloth"] = 2589, ["Wool Cloth"] = 2592, ["Purchase"] = 4000, [LONG] = 2600 }   -- the names the client's item cache knows
rawset(C_Item, "GetItemInfoInstant", checked("C_Item.GetItemInfoInstant", function(v)
  local id = type(v) == "number" and v or NAMES[v]
  if id then return id, "Tradeskill", "Cloth", "", 1, 7, 5 end
end))
local function start(mails)   -- a fresh install, the mailbox open with these mails, and a `mail` line
  reset()
  fire("MAIL_SHOW")
  inbox = mails
  return ht("mail")
end
local function seen(kind, s)   -- the messages of a kind for a seq, with their places in HelloTrade.messages
  local o = {}
  for i, m in ipairs(HelloTrade.messages) do
    if m.kind == kind and m.seq == s then o[#o + 1] = { at = i, m = m } end
  end
  return o
end
local function inv(type_, name, bid, buyout, deposit, cut, count)
  return { type_, name, "Someone", bid, buyout, deposit, cut, 0, 0, 0, count, false }
end
local s, v, t

-- A sale: its invoice before the take, then the money by the header (sender kind 1).
s = start({ { money = 4750, invoice = inv("seller", "Linen Cloth", 5000, 6000, 100, 350, 2) } })
advance(0.4)
v = seen("invoice", s)
check("mail: a sale mail's invoice is posted at its take", calls[1] == "loot 1" and #v == 1)
v = (v[1] or {}).m or {}
check("... type 2 (seller), the item id by its name, count, bid, buyout, deposit, cut and the name",
  v.type == 2 and v.item == 2589 and v.count == 2 and v.bid == 5000 and v.buyout == 6000 and v.deposit == 100
  and v.cut == 350 and v.text == "Linen Cloth")
advance(5.4)
t = seen("mail taken", s)
check("... the mail's money comes after its invoice", #t == 1 and t[1].m.money == 4750 and t[1].m.sender == 1
  and t[1].at > ((seen("invoice", s)[1] or {}).at or math.huge))

-- A purchase: the item id by the header's link (the mail holds the item); type 1.
s = start({ { items = 1, count = 1, id = 2592, invoice = inv("buyer", "Purchase", 800, 800, 0, 0, 1) } })   -- the cache says 4000
advance(0.4)
v = ((seen("invoice", s)[1] or {}).m) or {}
check("mail: a purchase's invoice: type 1 (buyer), the header's item id, bid 800",
  v.type == 1 and v.item == 2592 and v.count == 1 and v.bid == 800 and v.cut == 0)
advance(0.4)   -- the item's mail taken comes at the next tick, by the bag change
t = seen("mail taken", s)
check("... before the item's mail taken", #t == 1 and t[1].m.item == 2592 and t[1].at > ((seen("invoice", s)[1] or {}).at or math.huge))

-- 0.4.21: a purchase whose header gives no item link (live, 5 Dec 2026, seq 1045: item 0): the id by the mail's
-- first attachment (GetInboxItem), before the name; a name the cache does not know does not matter then.
s = start({ { items = 1, count = 138, id = 15420, noLink = true, invoice = inv("buyer", "Ironfeather", 16406, 138, 0, 0, 138) } })
advance(0.4)
v = ((seen("invoice", s)[1] or {}).m) or {}
check("mail: a purchase with no header link, an uncached name: the id by the first attachment",
  v.type == 1 and v.item == 15420 and v.count == 138 and v.bid == 16406)
s = start({ { items = 1, count = 1, id = 2592, noLink = true, invoice = inv("buyer", "Purchase", 800, 800, 0, 0, 1) } })
advance(0.4)
v = ((seen("invoice", s)[1] or {}).m) or {}
check("... the attachment's id before the name's (the cache says 4000)", v.item == 2592)
s = start({ { items = 1, count = 1, id = 2592, attach = 2589, invoice = inv("buyer", "Purchase", 800, 800, 0, 0, 1) } })
advance(0.4)
v = ((seen("invoice", s)[1] or {}).m) or {}
check("... the header's link before the attachment's id (header 2592, attachment 2589)", v.item == 2592)
local reads, item = 0, GetInboxItem   -- the attachment reads of this case
rawset(_G, "GetInboxItem", function(...) reads = reads + 1; return item(...) end)
s = start({ { money = 4750, invoice = inv("seller", "Wool Cloth", 5000, 6000, 100, 350, 1) } })
advance(0.4)
check("... a mail whose header counts no item: no attachment is read", #seen("invoice", s) == 1 and reads == 0)
rawset(_G, "GetInboxItem", item)

-- A sale whose money waits (seller_temp_invoice): type 3; a name the cache does not know: item 0, the name kept.
s = start({ { items = 0, money = 1, invoice = inv("seller_temp_invoice", "Rare Thing", 900, 0, 50, 45, 1) } })
advance(0.4)
v = ((seen("invoice", s)[1] or {}).m) or {}
check("mail: a temporary sale invoice: type 3; an unknown name: item 0, text kept",
  v.type == 3 and v.item == 0 and v.text == "Rare Thing" and v.bid == 900 and v.deposit == 50 and v.cut == 45)

-- A cached name over 48 bytes: the id by the whole name; the text cut to 48 bytes.
s = start({ { money = 10, invoice = inv("seller", LONG, 1, 1, 0, 0, 1) } })
advance(0.4)
v = ((seen("invoice", s)[1] or {}).m) or {}
check("mail: a cached name over 48 bytes: the id by the whole name, the text cut",
  v.item == 2600 and v.text == ("é"):rep(24))

-- An invoice type this addon does not know: type 0, the rest as given.
s = start({ { money = 10, invoice = inv("other", "Linen Cloth", 1, 2, 3, 4, 5) } })
advance(0.4)
v = ((seen("invoice", s)[1] or {}).m) or {}
check("mail: an unknown invoice type: type 0", v.type == 0 and v.item == 2589 and v.count == 5)

-- Missing numbers count as 0; a name over 48 bytes is cut at a whole UTF-8 character.
local long = ("é"):rep(30)   -- 60 bytes
s = start({ { money = 10, invoice = { "seller", long, nil, nil, nil, nil, nil, 0, 0, 0, nil, false } } })
advance(0.4)
v = ((seen("invoice", s)[1] or {}).m) or {}
check("mail: missing numbers are 0; a long name cut to 48 bytes, whole characters",
  v.bid == 0 and v.buyout == 0 and v.deposit == 0 and v.cut == 0 and v.count == 0 and v.text == ("é"):rep(24))

-- No invoice: a player's mail and another mail give none.
s = start({ { items = 1, count = 1, id = 2589 }, { items = 1, count = 1, id = 2592, player = true } })
advance(0.4 * 3)
check("mail: a player's mail and another mail: no invoice message", count("^loot") == 2 and #seen("invoice", s) == 0)

-- The strip: kind 20, seq, type, item, count, bid, buyout, deposit, cut, the name's byte count, then each byte.
local E = HelloTrade.strip
local bytes = E.message({ n = 3, kind = "invoice", seq = 5, type = 2, item = 2589, count = 2, bid = 5000,
  buyout = 6000, deposit = 100, cut = 350, text = "Ab" })
local want = { 0, 3, 20, 0, 5, 2, 0x9d, 0x14, 2, 0x88, 0x27, 0xf0, 0x2e, 100, 0xde, 0x02, 2, 65, 98 }
want[4] = #want - 4
local got = {}
for i = 1, #(bytes or "") do got[i] = bytes:byte(i) end
check("the strip carries invoice as kind 20: seq, type, item, count, bid, buyout, deposit, cut, name",
  table.concat(got, ",") == table.concat(want, ","))
-- A byte of 128 or more takes two varint bytes: with wide numbers a long UTF-8 name is cut further, at a whole
-- character, so that the message fits the 128-byte message reserve.
local big = 2 ^ 47
s = start({ { money = 10, invoice = { "seller", ("é"):rep(24), nil, big, big, big, big, 0, 0, 0, 2 ^ 31, false } } })
advance(0.4)
v = ((seen("invoice", s)[1] or {}).m) or {}
local whole = v.text and v.text == ("é"):rep(#v.text / 2)
check("mail: wide numbers and a 48-byte UTF-8 name: the message fits 128 bytes, the name cut at a whole character",
  v.bid == big and whole and #v.text < 48 and #v.text > 0 and #E.message(v) <= 128
  and #E.message({ n = 1, kind = "invoice", seq = v.seq, type = 2, item = 0, count = 2 ^ 31, bid = big, buyout = big,
    deposit = big, cut = big, text = v.text .. "é" }) > 128)

-- 0.4.34 (review of #604): the take reads the attachments again (the invoice's item id, the items the bags must
-- show). A read that raises there is unreadable too: the mail is taken, the command ends ok, the next is not busy.
for _, case in ipairs({ { "mail", false }, { "mail", true }, { "mail item 3662", false } }) do
  reset()
  fire("MAIL_SHOW")
  inbox = { { items = 1, count = 2, id = 3662, noLink = case[2], attachRaises = true,
    invoice = inv("buyer", "Purchase", 800, 800, 0, 0, 2) } }
  s = ht(case[1])
  advance(0.4 * 16)
  check(("%s%s: attachment reads that raise at the take: taken, ok, the next command not busy"):format(case[1],
    case[2] and " (no header link)" or ""), calls[1] == "loot 1" and res(s) == "ok" and res(ht("mail")) ~= "busy")
end

check("no addon error (invoice 0.4.20)", #errors == 0 and #violations == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_invoice_test"))
chunk()
