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

-- #531: room for one item; the second take would not fit: it stops before it, `ok` with stop "full".
s = start({ gear(100), gear(101), gear(102) })
free = 1
advance(0.4)
check("mail: room for one: the last mail taken", calls[#calls] == "loot 3" and ids() == "100 101")
free = 0
advance(0.4)
r = msg("result", s) or {}
check("mail: no room for the next mail's item: ok, stop full, before the take; taken 1; the rest stay",
  res(s) == "ok" and r.stop == "full" and r.taken == 1 and ids() == "100 101" and #calls == 1)
check("... a log line names it", logged(("mail %d: no room for mail 2's 1 item(s) (free 0): it stops"):format(s)))

-- A mail with money and no item needs no room: it is taken with the bags full.
s = start({ gear(100), { money = 300, invoice = true } })
free = 0
advance(0.4)
check("mail: the bags full, a mail with money only is taken", calls[1] == "loot 2")
advance(5.4)
check("... then it stops at the item mail: stop full, taken 1", res(s) == "ok" and (msg("result", s) or {}).stop == "full"
  and (msg("result", s) or {}).taken == 1 and ids() == "100")

-- The client's inventory-full error after a take returns: it stops; that take is not counted.
local m2 = gear(101)
m2.fullLate = true
s = start({ gear(100), m2, gear(102) })
advance(0.4)
check("mail: the first take empties its mail", calls[1] == "loot 3")
advance(0.4)
check("mail: the client's inventory-full error after the next take", calls[2] == "loot 2")
advance(0.4)
r = msg("result", s) or {}
check("... it stops: ok, stop full, taken 1 (the refused take is not counted); mails 1 and 2 stay",
  res(s) == "ok" and r.stop == "full" and r.taken == 1 and ids() == "100 101" and #calls == 2)

-- #532: `mail item ID`: only the mails whose item is that id (its money too); the others stay.
s = start({ gear(200), gear(100), { money = 50, invoice = true }, gear(200), gear(100) }, "mail item 200")
advance(0.4)
check("mail item 200: the first tick passes the last mail and takes mail 4 at once", calls[1] == "loot 4")
advance(0.4 * 5)
r = msg("result", s) or {}
check("mail item 200: only the mails of item 200 taken; the gear, the money mail stay",
  res(s) == "ok" and r.taken == 2 and ids() == "100 0 100" and table.concat(calls, ",") == "loot 4,loot 1")
check("... no stop reason", r.stop == nil)

-- `mail first N`: at most N takes, then ok.
s = start({ gear(100), gear(101), gear(102), gear(103) }, "mail first 2")
advance(0.4 * 5)
r = msg("result", s) or {}
check("mail first 2: two mails taken from the last down, then ok", res(s) == "ok" and r.taken == 2 and ids() == "100 101"
  and #calls == 2)
s = start({ gear(100) }, "mail first 3")
advance(0.4 * 3)
check("mail first 3 with one mail: ok, taken 1", res(s) == "ok" and (msg("result", s) or {}).taken == 1)

-- A COD mail of another item stays out of the way of `mail item ID`; one of that item stops it as before.
s = start({ gear(200), { items = 1, count = 1, id = 100, cod = 500 } }, "mail item 200")
advance(0.4 * 3)
check("mail item 200: a COD mail of another item is passed, not a stop", res(s) == "ok" and ids() == "100"
  and (msg("result", s) or {}).stop == nil)
s = start({ gear(100), { items = 1, count = 1, id = 200, cod = 500 } }, "mail item 200")
advance(0.4)
check("mail item 200: a COD mail of that item stops it (stop cod)", res(s) == "ok" and (msg("result", s) or {}).stop == "cod")

-- Two items with one free slot: it stops before the take.
s = start({ gear(100), { items = 2, count = 1, id = 101, invoice = true } })
free = 1
advance(0.4)
check("mail: two items, one free slot: stop full before the take", res(s) == "ok" and (msg("result", s) or {}).stop == "full"
  and #calls == 0)

-- `mail item ID`: a mail of that item with money: its money message comes.
s = start({ gear(100), { items = 1, count = 1, id = 200, money = 500, invoice = true } }, "mail item 200")
advance(0.4 * 3)
local mt = msg("mail taken", s) or {}
check("mail item 200: its money with it: a money message of 500", res(s) == "ok" and mt.money == 500 and ids() == "100")

-- An inventory-full error with no take of this command in flight is not this command's.
s = start({ gear(100), gear(101) })
fire("UI_ERROR_MESSAGE", 3, ERR_INV_FULL)
advance(0.4 * 4)
r = msg("result", s) or {}
check("mail: an inventory-full error before its first take: no stop, both taken", res(s) == "ok" and r.stop == nil
  and r.taken == 2)

-- A refused take of a mail with money: it stops at the next tick (no settle wait); a retry's money is reported.
local paid = { items = 1, count = 1, id = 100, money = 300, invoice = true, full = true }
s = start({ paid })
advance(0.4)
check("mail: a refused take of a mail with money: its call", calls[1] == "loot 1")
advance(0.4)
r = msg("result", s) or {}
check("... the next tick stops: stop full, taken 0, no money message", res(s) == "ok" and r.stop == "full" and r.taken == 0
  and msg("mail taken", s) == nil)
paid.full = nil
local s2 = ht("mail")
advance(0.4 * 3)
check("... a retry once there is room: its money message comes", res(s2) == "ok"
  and ((msg("mail taken", s2) or {}).money == 300))

-- A refused take with money ended by a cancel, mode off or a close before the next tick: not counted, and a retry of
-- the same mail reports its money (its key is not kept unsettled).
for _, ending in ipairs({ "cancel", "mode off", "close" }) do
  paid = { items = 1, count = 1, id = 100, money = 300, invoice = true, full = true }
  s = start({ paid })
  advance(0.4)
  if ending == "cancel" then ht("cancel")
  elseif ending == "mode off" then ht("mode off"); ht("mode on")
  else fire("MAIL_CLOSED"); fire("MAIL_SHOW") end
  advance(0.4)   -- a close ends the command at its next tick
  local first = (msg("result", s) or {}).taken
  paid.full = nil
  s2 = ht("mail")
  advance(0.4 * 3)
  check("mail: a refused take ended by " .. ending .. ": taken 0; a retry's money message comes",
    first == 0 and res(s2) == "ok" and ((msg("mail taken", s2) or {}).money == 300))
end

-- A refusal that comes after the call, then a cancel before the next tick: the refused take is not counted.
local late = gear(100)
late.fullLate = true
s = start({ late })
advance(0.4)
advance(0.15)
ht("cancel")
r = msg("result", s) or {}
check("mail: refused, then cancelled before the next tick: cancelled, taken 0", res(s) == "cancelled" and r.taken == 0)

-- The room check comes after the mail is found one to take: a player's mail left for a person does not stop it.
refuseHook.TakeMailMoney = true
s = start({ gear(100), { items = 2, count = 1, id = 101, money = 200, player = true } })
free = 1
advance(0.4 * 3)
refuseHook.TakeMailMoney = nil
r = msg("result", s) or {}
check("mail: the Accept's hook refused, a player's two-item mail is passed; the one-item mail is taken",
  res(s) == "ok" and r.stop == nil and calls[1] == "loot 1")

-- The arguments.
reset()
fire("MAIL_SHOW")
local all = true
for _, line in ipairs({ "mail 5", "mail item", "mail item 0", "mail item x", "mail first 0", "mail first",
  "mail item 1 2", "mail first 1234567890123456", "mail other 5" }) do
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
