-- HelloTrade 0.4.3, the review of #507 (round 1), on tests/hellotrade_test.lua's test double (its set-up part, up to its
-- first case): a person's Accept before the first `mail` is followed; MAIL_SETTLE counts from the first tick that sees
-- the client free after its Accept; a mail alike that can have expired gives no money message.
-- Run: luajit tests/hellotrade_mail2_test.lua
local f = assert(io.open("tests/hellotrade_test.lua"))
local src = f:read("*a")
f:close()
local cut = assert(src:find("\n-- 0. The test double refuses what the client does not do.", 1, true),
  "tests/hellotrade_test.lua: its first case is not where this test expects it")

local cases = [==[
local function mailMsgs(s)   -- a seq's money messages as "money/sender", in order
  local got = {}
  for _, m in ipairs(HelloTrade.messages) do
    if m.seq == s and m.kind == "mail taken" and m.money > 0 then got[#got + 1] = m.money .. "/" .. m.sender end
  end
  return table.concat(got, " ")
end
local function logged(text) return table.concat(HelloTradeDB.log or {}, "\n"):find(text, 1, true) ~= nil end
local gih = GetInboxHeaderInfo   -- inbox[i].days: the client's days left for that mail (the double says 30)
GetInboxHeaderInfo = function(i)
  local r = pack(gih(i))
  if inbox[i] and inbox[i].days then r[7] = inbox[i].days end
  return unpack(r, 1, r.n)
end
local s

-- A person's shift-click and Accept before any `mail`: the dialog is followed (its hook set as it shows), so the flag
-- ends and the first `mail` runs.
reset()
fire("MAIL_SHOW")
inbox = { { money = 50, player = true }, { money = 200, invoice = true } }
AutoLootMailItem(1)
check("a person's dialog before any mail: seq 0", S().mailMoney and S().mailSeq == 0)
acceptGold()
check("... its Accept ends the flag", S().mailMoney == false)
s = ht("mail")
advance(0.8)
check("... the first mail then takes the sale", res(s) == "ok" and mailMsgs(s) == "200/1")

-- MAIL_SETTLE counts from the first tick that sees the client free after its Accept, both sides of the cutoff.
s = (function() reset(); fire("MAIL_SHOW"); inbox = { { money = 100, invoice = true }, { money = 200, player = true } }
  return ht("mail") end)()
advance(2.4)   -- the take opens the dialog
local m = inbox[2]
acceptGold()
table.insert(inbox, 2, m)   -- its header still shows the money: the server's answer is late
advance(4.8)
table.remove(inbox, 2)
advance(0.4)
check("money that leaves 4.8 s after the Accept: posted", mailMsgs(s) == "200/2")
advance(12)

s = (function() reset(); fire("MAIL_SHOW"); inbox = { { money = 100, invoice = true }, { money = 200, player = true } }
  return ht("mail") end)()
advance(2.4)
m = inbox[2]
acceptGold()
table.insert(inbox, 2, m)
advance(5.6)
table.remove(inbox, 2)
advance(0.4)
check("money first seen leaving more than 5 s after the first free tick: no money message",
  not mailMsgs(s):find("200/2", 1, true))
advance(12)

-- A mail alike whose days left ran out since the take can have expired: no money message.
reset()
fire("MAIL_SHOW")
inbox = { { money = 200, invoice = true, days = 2 / 86400 }, { money = 200, invoice = true, keeps = true } }
s = ht("mail")
advance(2.8)   -- the take of mail 2: it keeps its money
table.remove(inbox, 1)   -- the other sale alike expires
advance(0.4)
check("a mail alike that can have expired: no money message, the reason in the log",
  mailMsgs(s) == "" and logged("a mail alike can have expired meanwhile"))
advance(12)

reset()
fire("MAIL_SHOW")
inbox = { { money = 200, invoice = true }, { money = 200, invoice = true, keeps = true } }
s = ht("mail")
advance(0.8)
table.remove(inbox, 1)   -- 30 days left: it did not expire
advance(0.4)
check("... with 30 days left the drop is the take's: posted", mailMsgs(s) == "200/1")
advance(12)
-- Review of #507, round 2: a full inbox (the client loads only its newest mails) and a call still pending as it returns.
local gin, extra = GetInboxNumItems, 0   -- extra: mails beyond the ones the client loaded
GetInboxNumItems = function() local n = gin(); return n, n + extra end
reset()
fire("MAIL_SHOW")
extra = 50
inbox = { { money = 200, invoice = true }, { money = 200, invoice = true, keeps = true } }
s = ht("mail")
advance(0.4)   -- the take of mail 2: it keeps its money
table.remove(inbox, 1)   -- a refresh moves the other sale alike out of view, with its money; the total stays
extra = 51
advance(0.4)
check("a full inbox: no money message, the reason in the log",
  mailMsgs(s) == "" and logged("a mail alike can have moved out of view"))
advance(12)

reset()
fire("MAIL_SHOW")
extra = 50
inbox = { { money = 100, invoice = true }, { money = 200, invoice = true } }
s = ht("mail")
advance(0.8)
check("... a full inbox even when its total fell: no money message (mails arrive and expire meanwhile)",
  not mailMsgs(s):find("200/1", 1, true) and logged("a mail alike can have moved out of view"))
advance(12)
extra = 0

reset()   -- a load puts the client's own functions back: the change comes after it
fire("MAIL_SHOW")
local alm = AutoLootMailItem   -- the client's mail command stays pending 0.3 s after the call returns
AutoLootMailItem = function(i)
  alm(i)
  pending = true
  timers[#timers + 1] = { at = now + 0.3, fn = function() pending = false end }
end
inbox = { { money = 100, invoice = true }, { money = 200, invoice = true, keeps = true } }
s = ht("mail")
advance(0.4)   -- the take; pending until 0.3 s after it, the next tick sees it free
advance(4.8)
inbox[2].money = 0   -- the money leaves 4.8 s after that first free tick
advance(0.4)
check("a call pending as it returns: 5 s count from the first tick that sees it end", mailMsgs(s) == "200/1")
advance(12)
reset()   -- a load puts back what the hooks wrapped (the change above): put the client's own call back after it
AutoLootMailItem = alm
-- Review of #507 (round 2 after the redesign): a take's own dialog that opens and is accepted between two ticks.
s = (function() reset(); fire("MAIL_SHOW"); inbox = { { money = 100, invoice = true }, { money = 200, player = true } }
  return ht("mail") end)()
advance(0.4)   -- the take: its dialog opens inside the call
advance(0.1)
m = inbox[2]
acceptGold()   -- accepted before the next tick sees the dialog
table.insert(inbox, 2, m)   -- its header still shows the money: the server's answer is late
advance(4.8)
table.remove(inbox, 2)
advance(0.4)
check("a take's own dialog accepted between ticks: 5 s count from the first free tick", mailMsgs(s) == "200/2")
advance(12)
check("no addon error (mail, review of #507)", #errors == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_mail2_test"))
chunk()
