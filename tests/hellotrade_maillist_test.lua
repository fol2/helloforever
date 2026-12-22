-- HelloTrade 0.4.46: `mail list` (each mail of the inbox, before any take) and `mail kind K` (only one sender kind's
-- mails) (414 section 15.22), on tests/hellotrade_test.lua's test double (its set-up part, up to its first case).
-- Run: lua5.1 tests/hellotrade_maillist_test.lua
local f = assert(io.open("tests/hellotrade_test.lua"))
local src = f:read("*a")
f:close()
local cut = assert(src:find("\n-- 0. The test double refuses what the client does not do.", 1, true),
  "tests/hellotrade_test.lua: its first case is not where this test expects it")

local cases = [==[
-- The double's header, with a mail's own subject, its days left (the 7th value; the double's own: 30) and its "was
-- returned" flag (the client's 10th value).
local header = GetInboxHeaderInfo
GetInboxHeaderInfo = checked("GetInboxHeaderInfo", function(i)
  local v = { header(i) }
  v[4], v[10] = inbox[i].subject or v[4], inbox[i].returned or false
  v[7] = inbox[i].days or v[7]
  return unpack(v, 1, 15)
end)
-- An attachment slot may hold { id, count, currency }; { secret = id } gives an id that issecretvalue calls secret.
local item, hidden = GetInboxItem, {}
GetInboxItem = checked("GetInboxItem", function(i, a)
  local x = inbox[i].slots
  if not x then return item(i, a) end
  x = x[a]
  if x == "raises" then error("the client raised") end
  if x then return nil, x.secret or x[1], nil, x[2] or 1, nil, true, x[3] or false end
end)
issecretvalue = checked("issecretvalue", function(v) return hidden[v] == true end)
AUCTION_EXPIRED_MAIL_SUBJECT, AUCTION_REMOVED_MAIL_SUBJECT = "Auction expired: %s", "Auction cancelled: %s"

local function start(mails, line)   -- a fresh install, the mailbox open with these mails, and a `mail` line
  reset()
  fire("MAIL_SHOW")
  inbox = mails
  return ht(line)
end
local function rows(seq)   -- the `mail row` messages of a seq as text: number kind cod money returned: id x count ...
  local o = {}
  for _, m in ipairs(HelloTrade.messages) do
    if m.kind == "mail row" and m.seq == seq then
      local p = {}
      for k = 1, #m.items, 2 do p[#p + 1] = m.items[k] .. "x" .. m.items[k + 1] end
      o[#o + 1] = ("%d %d %d %d %d:%s"):format(m.row, m.sender, m.cod, m.money, m.returned, table.concat(p, ","))
    end
  end
  return o
end
local function howMany(kind, seq)
  local n = 0
  for _, m in ipairs(HelloTrade.messages) do if m.kind == kind and m.seq == seq then n = n + 1 end end
  return n
end
local function ids()   -- the item ids of the mails still in the inbox, in order
  local o = {}
  for _, m in ipairs(inbox) do o[#o + 1] = tostring(m.id or 0) end
  return table.concat(o, " ")
end
local function last(seq) return msg("result", seq) or {} end
local function left(seq) return msg("mail left", seq) or {} end
local s, got

-- 1. `mail list`: what each mail holds, and no take.
s = start({
  { money = 300, invoice = true },                                              -- 1: a sale's money
  { items = 1, count = 20, id = 2589, invoice = true },                         -- 2: a purchase
  { items = 1, count = 1, id = 10051, player = true },                          -- 3: a player's piece
  { items = 1, count = 5, id = 2592, player = true, cod = 5000 },               -- 4: a COD mail
  { items = 1, count = 1, id = 9001, subject = "Auction expired: Item9001" },   -- 5: our own, expired
  { items = 1, count = 1, id = 9002, subject = "Auction cancelled: Item9002" }, -- 6: our own, cancelled
  { items = 1, count = 1, id = 9003, returned = true },                         -- 7: the client's own flag
  { items = 1, count = 1, id = 9004 },                                          -- 8: another
}, "mail list")
advance(0.4)
got = rows(s)
check("mail list: a row for each mail: its number, kind, COD, money, came back or not, its items",
  table.concat(got, "|") == "1 1 0 300 0:|2 1 0 0 0:2589x20|3 2 0 0 0:10051x1|4 2 5000 0 0:2592x5|5 3 0 0 2:9001x1"
  .. "|6 3 0 0 3:9002x1|7 3 0 0 1:9003x1|8 3 0 0 0:9004x1", table.concat(got, "|"))
check("... ok in the same tick, nothing taken, the COD mail too", res(s) == "ok" and last(s).taken == 0 and #calls == 0
  and #inbox == 8)
check("... no stop at the COD mail, no `mail taken`, no invoice", last(s).stop == nil and howMany("mail taken", s) == 0
  and howMany("invoice", s) == 0)
check("... then one `mail left`: 8 mails, why 3: the count of the rows", howMany("mail left", s) == 1
  and left(s).left == 8 and left(s).why == 3)
advance(3)
check("... and no more rows after the end", #rows(s) == 8)

-- 2. Only a mail no player can have sent is our own auction's: the subject of a player's mail is what the player wrote.
s = start({ { items = 1, count = 1, id = 100, player = true, subject = "Auction expired: Item100" },
  { items = 1, count = 1, id = 101, player = true, returned = true } }, "mail list")
advance(0.4)
check("mail list: a player's mail with the auction house's subject: not returned; one with the client's flag: 1",
  table.concat(rows(s), "|") == "1 2 0 0 0:100x1|2 2 0 0 1:101x1", table.concat(rows(s), "|"))
AUCTION_EXPIRED_MAIL_SUBJECT, AUCTION_REMOVED_MAIL_SUBJECT = nil, "%s"   -- a client without them, or with no words
s = start({ { items = 1, count = 1, id = 9001, subject = "Auction expired: Item9001" } }, "mail list")
advance(0.4)
check("mail list: a client with no such subject: 0, no error", rows(s)[1] == "1 3 0 0 0:9001x1" and #errors == 0)
AUCTION_EXPIRED_MAIL_SUBJECT, AUCTION_REMOVED_MAIL_SUBJECT = "Auction expired: %s", "Auction cancelled: %s"
hidden["Auction expired: secret"] = true
s = start({ { items = 1, count = 1, id = 9001, subject = "Auction expired: secret" } }, "mail list")
advance(0.4)
check("mail list: a secret subject is not read: 0", rows(s)[1] == "1 3 0 0 0:9001x1", rows(s)[1])

-- 3. Attachments: every slot, gaps too; one that cannot be read is id 0, never left out.
hidden[777] = true
s = start({
  { items = 3, slots = { { 100, 2 }, nil, { 101, 1 }, [16] = { 102, 200 } } },
  { items = 2, slots = { "raises", { 101, 4 } } },
  { items = 1, slots = { { secret = 777, 9 } } },
  { items = 1, slots = { { 1166, 50, true } } },
  { items = 2, slots = { { 100, 1 } } },
  { items = 1, id = 100, attachRaises = true },
}, "mail list")
advance(0.4)
got = rows(s)
check("mail list: the slots 1, 3 and 16", got[1] == "1 3 0 0 0:100x2,101x1,102x200", got[1])
check("... a read that raises: a 0x0 after the others", got[2] == "2 3 0 0 0:101x4,0x0", got[2])
check("... a secret id: 0 with its count", got[3] == "3 3 0 0 0:0x1", got[3])
check("... a currency is no item: 0 with its count", got[4] == "4 3 0 0 0:0x50", got[4])
check("... the header says 2, the client gives 1: a 0x0 for the other", got[5] == "5 3 0 0 0:100x1,0x0", got[5])
check("... every one of the 16 slots raises: one 0x0, the header's count", got[6] == "6 3 0 0 0:0x0", got[6])

-- 4. More mails than the strip and the reader keep (64): 16 rows a tick, none lost, all of one read of the inbox.
local many = {}
for i = 1, 73 do many[i] = { items = 1, count = 1, id = 1000 + i } end
s = start(many, "mail list")
local seen, most, before = {}, 0, 0
local function look()   -- the rows seen so far, as a reader that looks once a tick
  local n = 0
  for _, m in ipairs(HelloTrade.messages) do
    if m.kind == "mail row" and m.seq == s and not seen[m.row] then seen[m.row], n = m.items[1], n + 1 end
  end
  most = math.max(most, n)
  before = before + n
end
advance(0.4)
look()
check("mail list, 73 mails: 16 rows at the first tick, still pending", before == 16 and res(s) == "pending")
table.insert(inbox, 1, { items = 1, count = 1, id = 5 })   -- a new mail moves every index
for _ = 1, 3 do advance(0.4); look() end
check("... 64 rows after 4 ticks, no end yet (the `pending` result is past the 64 kept)", before == 64 and res(s) ~= "ok")
advance(0.4)
look()
check("... 73 rows, ok, at most 16 a tick", before == 73 and most == 16 and res(s) == "ok")
local right = true
for i = 1, 73 do right = right and seen[i] == 1000 + i end
check("... every row as the inbox was at the one read", right)

-- 5. Its ends: an empty inbox, a close, a cancel, a word too many.
s = start({}, "mail list")
advance(0.4)
check("mail list, an empty inbox: ok, no row, no `mail left`", res(s) == "ok" and #rows(s) == 0
  and howMany("mail left", s) == 0)
s = start(many, "mail list")
advance(0.4)
fire("MAIL_CLOSED")
advance(0.4)
check("mail list, the mailbox closed before the last row: closed, no more rows", res(s) == "closed" and #rows(s) == 16)
check("mail list, no mailbox: closed", (function() reset() return res(ht("mail list")) end)() == "closed")
local bad = {}
reset()
fire("MAIL_SHOW")
for _, l in ipairs({ "mail list 1", "mail kind", "mail kind 0", "mail kind 4", "mail kind x", "mail kind 1 2" }) do
  bad[#bad + 1] = tostring(res(ht(l)))
end
check("mail: `list 1`, `kind`, `kind 0`, `kind 4`, `kind x`, `kind 1 2`: bad",
  table.concat(bad, " ") == "bad bad bad bad bad bad", table.concat(bad, " "))

-- 6. A bag rise of an earlier take that shows during a list is not the list's.
s = start({ { items = 1, count = 1, id = 100 } }, "mail list")
bags = { [0] = { { itemID = 55, stackCount = 1 } } }
advance(0.4)
check("mail list: a rise in the bags gives no `mail taken`", res(s) == "ok" and howMany("mail taken", s) == 0)

-- 7. `mail kind K`: only that kind's mails, a COD mail never.
local function mixed()
  return {
    { items = 1, count = 1, id = 9001 },                              -- kind 3
    { money = 300, invoice = true },                                  -- kind 1
    { items = 1, count = 1, id = 10051, player = true },              -- kind 2
    { items = 1, count = 1, id = 2592, player = true, cod = 5000 },   -- kind 2, COD
    { items = 1, count = 1, id = 2589, invoice = true },              -- kind 1
  }
end
s = start(mixed(), "mail kind 1")
advance(0.4)
check("mail kind 1: the last mail of kind 1 first", calls[1] == "loot 5")
advance(0.4 * 20)
check("mail kind 1: the two mails of the auction house; the others stay", res(s) == "ok" and last(s).taken == 2
  and table.concat(calls, ",") == "loot 5,loot 2" and ids() == "9001 10051 2592", table.concat(calls, ",") .. " " .. ids())
check("... then `mail left`: 3, why 3; no stop", left(s).left == 3 and left(s).why == 3
  and last(s).stop == nil)
s = start(mixed(), "mail kind 2")
advance(0.4 * 20)
check("mail kind 2: the player's mail; the COD mail is passed, not taken, and stops nothing", res(s) == "ok"
  and last(s).taken == 1 and table.concat(calls, ",") == "loot 3" and last(s).stop == nil
  and ids() == "9001 0 2592 2589", ids())
s = start(mixed(), "mail kind 3")
advance(0.4 * 20)
check("mail kind 3: the other mail", res(s) == "ok" and table.concat(calls, ",") == "loot 1")
check("... its `mail taken` row says kind 3", (msg("mail taken", s) or {}).sender == 3)
s = start({ { items = 1, count = 1, id = 100, invoice = true }, { items = 9, count = 1, id = 101, invoice = true } },
  "mail kind 1")
free = 1
advance(0.4 * 20)
check("mail kind 1: a mail with no room is left, as by `mail`: stop full", res(s) == "ok" and last(s).stop == "full"
  and calls[1] == "loot 1" and left(s).why == 1)

-- 0.4.47: the hours left, from the client's days with their fraction, rounded down.
s = start({ { money = 1 }, { money = 1, days = 6.99 }, { money = 1, days = 1 }, { money = 1, days = 0.02 } }, "mail list")
advance(0.4)
got = {}
for _, m in ipairs(HelloTrade.messages) do
  if m.kind == "mail row" and m.seq == s then got[#got + 1] = tostring(m.hours) end
end
check("mail list: 30 days are 720 hours, 6.99 are 167, 1 is 24, under an hour 0",
  table.concat(got, " ") == "720 167 24 0" and res(s) == "ok", table.concat(got, " "))

-- 8. On the strip: number (2 bytes, big-endian), kind 23, the body's length, then seq, row, sender kind, COD, money,
-- returned, the count of items and each one's id and count, and (0.4.47, after the others) the hours left, as varints.
local bytes = HelloTrade.strip.message({ n = 7, kind = "mail row", seq = 300, row = 4, sender = 2, cod = 5000, money = 0,
  returned = 0, items = { 2592, 5, 0, 0 }, hours = 167 })
check("`mail row` on the strip",
  bytes == string.char(0, 7, 23, 16, 172, 2, 4, 2, 136, 39, 0, 0, 2, 160, 20, 5, 0, 0, 167, 1),
  bytes and table.concat({ bytes:byte(1, -1) }, " "))
local full = {}
for i = 1, 16 do full[2 * i - 1], full[2 * i] = 2 ^ 21 - 1, 200 end
bytes = HelloTrade.strip.message({ n = 7, kind = "mail row", seq = 65535, row = 100, sender = 2, cod = 2 ^ 34,
  money = 2 ^ 34, returned = 1, items = full, hours = 720 })
check("... the largest row (16 items) fits the strip's 128-byte message reserve", bytes and #bytes <= 128,
  bytes and #bytes)

check("no addon error (mail list 0.4.46)", #errors == 0 and #violations == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_maillist_test"))
chunk()
