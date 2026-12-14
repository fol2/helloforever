-- HelloTrade 0.4.15: `mail` stops cleanly when the bags fill (#531), and takes one item id's mails or the first N
-- (#532) (414 section 6, `mail`), on tests/hellotrade_test.lua's test double (its set-up part, up to its first case).
-- Run: lua5.1 tests/hellotrade_mail4_test.lua
local f = assert(io.open("tests/hellotrade_test.lua"))
local src = f:read("*a")
f:close()
local cut = assert(src:find("\n-- 0. The test double refuses what the client does not do.", 1, true),
  "tests/hellotrade_test.lua: its first case is not where this test expects it")

local cases = [==[
local function logged(text) return table.concat(HelloTradeDB.log or {}, "\n"):find(text, 1, true) ~= nil end
local function start(mails, line)   -- a fresh install, the mailbox open with these mails, and a `mail` line
  reset()
  fire("MAIL_SHOW")
  inbox = mails
  return ht(line or "mail")
end
local function ids()   -- the item ids of the mails still in the inbox, in order
  local o = {}
  for _, m in ipairs(inbox) do o[#o + 1] = tostring(m.id or 0) end
  return table.concat(o, " ")
end
local function gear(id) return { items = 1, count = 1, id = id, invoice = true } end
local s, r

local function pos(kind, seq)   -- the place of the last message of a kind and seq (a `pending` result comes first)
  local at
  for i, m in ipairs(HelloTrade.messages) do if m.kind == kind and m.seq == seq then at = i end end
  return at
end

-- #531: room for one item; the next takes would not fit. 0.4.44: each mail that does not fit stays and the command
-- goes on to the next mail (live, 14 Dec 2026: one purchase of 9 stacks stopped every later take), `ok` with stop
-- "full" at the end.
s = start({ gear(100), gear(101), gear(102) })
free = 1
advance(0.4)
check("mail: room for one: the last mail taken", calls[#calls] == "loot 3" and ids() == "100 101")
free = 0
advance(0.4 * 4)
r = msg("result", s) or {}
check("mail: no room for the next mails' items: ok, stop full, no take; taken 1; those mails stay",
  res(s) == "ok" and r.stop == "full" and r.taken == 1 and ids() == "100 101" and #calls == 1)
check("... a log line names each mail left",
  logged(("mail %d: no room for mail 2's 1 item(s) (free 0): left; goes on"):format(s))
  and logged(("mail %d: no room for mail 1's 1 item(s) (free 0): left; goes on"):format(s)))
local ml = msg("mail left", s) or {}
check("... a `mail left` message: 2 mails left, why 1 (no room), free 0 and 1 item at the first that did not fit",
  ml.left == 2 and ml.why == 1 and ml.free == 0 and ml.pieces == 1)
check("... before the result", pos("mail left", s) and pos("mail left", s) < pos("result", s))
local function howMany(kind, seq)
  local n = 0
  for _, m in ipairs(HelloTrade.messages) do if m.kind == kind and m.seq == seq then n = n + 1 end end
  return n
end
check("... exactly one `mail left` (review of #751)", howMany("mail left", s) == 1)
-- On the strip: kind 22, its five fields as varints in order (seq, left, why, free, pieces).
local bytes = HelloTrade.strip.message({ n = 7, kind = "mail left", seq = 300, left = 2, why = 1, free = 0, pieces = 9 })
check("... on the strip: number 7 (big-endian), kind 22, 6 body bytes: seq 300 (172 2), 2, 1, 0, 9",
  bytes == string.char(0, 7, 22, 6, 172, 2, 2, 1, 0, 9),
  bytes and table.concat({ bytes:byte(1, -1) }, " "))

-- A close ends the command `closed`: the inbox then shows nothing to tell, so no `mail left` (review of #751).
s = start({ gear(100), gear(101), gear(102) })
free = 0
advance(0.4)
fire("MAIL_CLOSED")
advance(0.4 * 2)
check("mail: a close with mails left for room: closed, no `mail left`", res(s) == "closed"
  and howMany("mail left", s) == 0)

-- 0.4.44: a mail that does not fit is left; the later mails are taken: one that fits, and money (no room needed).
s = start({ { money = 300, invoice = true }, gear(101), { items = 2, count = 1, id = 102, invoice = true } })
free = 1
advance(0.4 * 10)
r = msg("result", s) or {}
check("mail: the last mail's 2 items do not fit (free 1): left; the 1-item mail and the money mail taken",
  table.concat(calls, ",") == "loot 2,loot 1" and ids() == "102")
check("... ok, stop full, taken 2", res(s) == "ok" and r.stop == "full" and r.taken == 2)
ml = msg("mail left", s) or {}
check("... `mail left`: 1 mail left, why 1, free 1, 2 items", ml.left == 1 and ml.why == 1 and ml.free == 1
  and ml.pieces == 2)

-- A mail with money and no item needs no room: it is taken with the bags full.
s = start({ gear(100), { money = 300, invoice = true } })
free = 0
advance(0.4)
check("mail: the bags full, a mail with money only is taken", calls[1] == "loot 2")
advance(5.4)
check("... then it leaves the item mail: stop full, taken 1", res(s) == "ok" and (msg("result", s) or {}).stop == "full"
  and (msg("result", s) or {}).taken == 1 and ids() == "100")

-- The room is the general bags' (bags 0 to 4, family 0): a profession bag's or the reagent bag's free slots hold no
-- mail's item, so they do not count.
local freeIn = {}   -- bag -> { free slots, family } beside the backpack's `free`
rawset(C_Container, "GetContainerNumFreeSlots", checked("C_Container.GetContainerNumFreeSlots", function(bag)
  if bag == 0 then return free, 0 end
  local x = freeIn[bag] or { 0, 0 }
  return x[1], x[2]
end))
s = start({ gear(100), { items = 2, count = 1, id = 101, invoice = true } })
free, freeIn = 0, { [1] = { 6, 8 }, [5] = { 6, 0 } }
advance(0.4 * 4)
check("mail: free slots in a profession bag and the reagent bag only: stop full, no take",
  res(s) == "ok" and (msg("result", s) or {}).stop == "full" and #calls == 0)
s = start({ gear(100), { items = 2, count = 1, id = 101, invoice = true } })
free, freeIn = 1, { [2] = { 1, 0 } }
advance(0.4)
check("mail: one free slot in the backpack and one in a general bag: two items taken", calls[1] == "loot 2")
freeIn = {}

-- The client's own inventory-full error stops nothing: the room check keeps this command's takes within the room, so
-- the error is a person's take; it is logged, and the command goes on as before. 0.4.22: the take itself succeeds here
-- (otherFull); a take whose item never reaches the bags is tests/hellotrade_mail_rows_test.lua's case.
local m2 = gear(101)
m2.otherFull = true
s = start({ gear(100), m2, gear(102) })
advance(0.4 * 6)
r = msg("result", s) or {}
check("mail: the client's inventory-full error at a take: logged; no stop; the next mail taken",
  res(s) == "ok" and r.stop == nil and calls[3] == "loot 1" and logged("mail: " .. ERR_INV_FULL))

-- #532: `mail item ID`: only the mails whose item is that id (its money too); the others stay.
s = start({ gear(200), gear(100), { money = 50, invoice = true }, gear(200), gear(100) }, "mail item 200")
advance(0.4)
check("mail item 200: the first tick passes the last mail and takes mail 4 at once", calls[1] == "loot 4")
advance(0.4 * 5)
r = msg("result", s) or {}
check("mail item 200: only the mails of item 200 taken; the gear, the money mail stay",
  res(s) == "ok" and r.taken == 2 and ids() == "100 0 100" and table.concat(calls, ",") == "loot 4,loot 1")
check("... no stop reason", r.stop == nil)
ml = msg("mail left", s) or {}
check("... `mail left`: 3 mails left, why 3 (other: passed), free 0, items 0", ml.left == 3 and ml.why == 3
  and ml.free == 0 and ml.pieces == 0)

-- `mail first N`: at most N takes, then ok.
s = start({ gear(100), gear(101), gear(102), gear(103) }, "mail first 2")
advance(0.4 * 5)
r = msg("result", s) or {}
check("mail first 2: two mails taken from the last down, then ok", res(s) == "ok" and r.taken == 2 and ids() == "100 101"
  and #calls == 2)
ml = msg("mail left", s) or {}
check("... `mail left`: 2 mails left, why 2 (the cap)", ml.left == 2 and ml.why == 2 and ml.free == 0 and ml.pieces == 0)
s = start({ gear(100) }, "mail first 3")
advance(0.4 * 3)
check("mail first 3 with one mail: ok, taken 1", res(s) == "ok" and (msg("result", s) or {}).taken == 1)
check("... the inbox empty at the end: no `mail left`", msg("mail left", s) == nil)

-- A COD mail of another item stays out of the way of `mail item ID`; one of that item stops it as before.
s = start({ gear(200), { items = 1, count = 1, id = 100, cod = 500 } }, "mail item 200")
advance(0.4 * 3)
check("mail item 200: a COD mail of another item is passed, not a stop", res(s) == "ok" and ids() == "100"
  and (msg("result", s) or {}).stop == nil)
s = start({ gear(100), { items = 1, count = 1, id = 200, cod = 500 } }, "mail item 200")
advance(0.4)
check("mail item 200: a COD mail of that item stops it (stop cod)", res(s) == "ok" and (msg("result", s) or {}).stop == "cod")

-- Two items with one free slot: that mail stays; the 1-item mail below it is taken.
s = start({ gear(100), { items = 2, count = 1, id = 101, invoice = true } })
free = 1
advance(0.4 * 4)
check("mail: two items, one free slot: left; the next mail taken; stop full", res(s) == "ok"
  and (msg("result", s) or {}).stop == "full" and table.concat(calls, ",") == "loot 1" and ids() == "101")

-- `mail item ID`: a mail of that item with money: its money message comes.
s = start({ gear(100), { items = 1, count = 1, id = 200, money = 500, invoice = true } }, "mail item 200")
advance(0.4 * 3)
local mt = msg("mail taken", s) or {}
check("mail item 200: its money with it: a money message of 500", res(s) == "ok" and mt.money == 500 and ids() == "100")

-- The room check comes after the mail is found one to take: a player's mail left for a person does not stop it.
refuseHook.TakeMailMoney = true
s = start({ gear(100), { items = 2, count = 1, id = 101, money = 200, player = true } })
free = 1
advance(0.4 * 3)
refuseHook.TakeMailMoney = nil
r = msg("result", s) or {}
check("mail: the Accept's hook refused, a player's two-item mail is passed; the one-item mail is taken",
  res(s) == "ok" and r.stop == nil and calls[1] == "loot 1")

-- 0.4.28: `mail money`: only the mails with money and no item (a sale's money); every mail with an item stays (an
-- expired auction, a purchase, an item with money, a COD mail), and so does a mail with neither. The bags full stop
-- nothing: no take needs room.
s = start({ gear(100), { money = 300, invoice = true }, { items = 1, count = 1, id = 200, money = 500, invoice = true },
  { items = 1, count = 1, id = 101, cod = 500 }, {}, { money = 200, invoice = true } }, "mail money")
free = 0
advance(0.4 * 8)
r = msg("result", s) or {}
local got, money = 0, 0
for _, m in ipairs(HelloTrade.messages) do
  if m.kind == "mail taken" and m.seq == s then got, money = got + 1, money + (m.money or 0) end
end
check("mail money: the two money mails taken, last first; the item, COD and empty mails stay",
  calls[1] == "loot 6" and calls[2] == "loot 2" and #calls == 2 and ids() == "100 200 101 0")
check("... ok, taken 2, no stop; two money messages of 500 in all", res(s) == "ok" and r.taken == 2 and r.stop == nil
  and got == 2 and money == 500)
s = start({ gear(100) }, "mail money")
advance(0.4 * 3)
check("mail money: no money mail: ok, taken 0; the item mail stays", res(s) == "ok"
  and (msg("result", s) or {}).taken == 0 and #calls == 0 and ids() == "100")

-- The arguments.
reset()
fire("MAIL_SHOW")
local all = true
for _, line in ipairs({ "mail 5", "mail item", "mail item 0", "mail item x", "mail first 0", "mail first",
  "mail item 1 2", "mail first 1234567890123456", "mail other 5", "mail money 5", "mail money first 1" }) do
  local q = ht(line)
  if res(q) ~= "bad" then all = false; out("  not bad: " .. line .. " -> " .. tostring(res(q))) end
end
check("mail: a bare number, no or a zero id or count, more words, another word: bad", all and #calls == 0)

check("no addon error (mail 0.4.15)", #errors == 0 and #violations == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_mail4_test"))
chunk()
