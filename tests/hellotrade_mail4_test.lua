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

-- The client's inventory-full error during a take: it stops; that take is not counted.
local m2 = gear(101)
m2.full = true
s = start({ gear(100), m2, gear(102) })
advance(0.4)
check("mail: the first take empties its mail", calls[1] == "loot 3")
advance(0.4)
check("mail: the client's inventory-full error at the next take", calls[2] == "loot 2")
advance(0.4)
r = msg("result", s) or {}
check("... it stops: ok, stop full, taken 1 (the refused take is not counted); mails 1 and 2 stay",
  res(s) == "ok" and r.stop == "full" and r.taken == 1 and ids() == "100 101" and #calls == 2)

-- #532: `mail item ID`: only the mails whose item is that id (its money too); the others stay.
s = start({ gear(200), gear(100), { money = 50, invoice = true }, gear(200), gear(100) }, "mail item 200")
advance(0.4 * 6)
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
