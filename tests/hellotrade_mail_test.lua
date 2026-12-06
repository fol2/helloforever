-- HelloTrade 0.4.3: each mail's money by its own header (414 section 6, `mail`), on tests/hellotrade_test.lua's test
-- double (its set-up part, up to its first case), which holds the client's post-hook (hooksecurefunc) and the
-- mail-money dialog's Accept call (C_SecureTransfer.TakeMailMoney). The cases of #501's reviews: a mail is known by what
-- its header says, never by its row or the inbox's count; a prompted payment needs its Accept seen; money arriving never
-- ends the dialog's wait; a take's key is kept in HelloTradeDB from before the client's call, so a /reload keeps it; a
-- hook that cannot be set leaves no command running.
-- Run: lua5.1 tests/hellotrade_mail_test.lua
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
local function logged(text)   -- the log holds this text
  return table.concat(HelloTradeDB.log or {}, "\n"):find(text, 1, true) ~= nil
end
local function start(mails)   -- a fresh install, the mailbox open with these mails, and a `mail`
  reset()
  fire("MAIL_SHOW")
  inbox = mails
  return ht("mail")
end
local s

-- A mail is known by what its header says (sender, subject, money), never by its row or the inbox's count.
s = start({ { money = 0 }, { money = 200, invoice = true, keeps = true } })   -- a letter, then a sale
advance(0.4)
table.remove(inbox, 1)   -- the letter goes: one mail fewer, the taken mail still holds its money
advance(0.4)
check("another mail going is not the taken mail's money", mailMsgs(s) == "" and res(s) == "pending")
advance(12)
check("... the mail kept its money: noanswer (0.4.37: a take with no effect), no money message",
  res(s) == "noanswer" and mailMsgs(s) == "")

s = start({ { money = 200, invoice = true } })
advance(0.4)
inbox[1] = { money = 300, invoice = true }   -- the client refills the row with a new mail
advance(0.4)
check("a refilled row does not hide the taken mail's money", mailMsgs(s) == "200/1" and res(s) == "ok")

s = start({ { money = 200, invoice = true, keeps = true } })
advance(0.4)
fire("MAIL_CLOSED")
fire("MAIL_SHOW")
inbox = {}   -- the mailbox opens again; its inbox is still loading
advance(0.4)
check("a close and an open between two ticks: closed, no money message", res(s) == "closed" and mailMsgs(s) == "")

for _, verb in ipairs({ "cancel", "mode off" }) do
  s = start({ { money = 200, invoice = true, keeps = true } })
  advance(0.4)
  fire("MAIL_CLOSED")
  fire("MAIL_SHOW")
  ht(verb)
  check("a close, an open, then " .. verb .. ": closed, no money message", res(s) == "closed" and mailMsgs(s) == "")
end

s = start({ { money = 200, invoice = true, keeps = true } })
advance(0.4)
pending = true
advance(5.6)
inbox[1].money, money, pending = 0, money + 200, false   -- the take ends: the mail stays, with no money
advance(0.4)
check("money that leaves the mail as the client's pending command ends: posted (5 s from when it is free)",
  mailMsgs(s) == "200/1")
check("... a mail that stays with no money is not taken again", #calls == 1)
advance(0.4)
check("... ok", res(s) == "ok")

s = start({ { money = 100, invoice = true }, { money = 200, invoice = true, keeps = true } })
advance(0.4)
pending = true
advance(5.6)
pending = false
advance(0.4)
check("the mail still funded at the first free tick: no next take", #calls == 1)
advance(4.4)
check("... still none before 5 s from when the client was free", #calls == 1)
advance(0.8)
check("... then noanswer (0.4.37: a take with no effect), no next take", res(s) == "noanswer" and #calls == 1)

-- The Accept dialog: only its Accept (the button's TakeMailMoney call) or SECURE_TRANSFER_CANCEL ends its wait.
s = start({ { money = 100, invoice = true }, { money = 200, player = true } })
advance(0.4)
money = money + 300   -- a late sale's money while the player's gold waits for Accept
fire("PLAYER_MONEY")
advance(2)
check("other money never ends the dialog's wait", S().mailMoney == true and #calls == 1 and mailMsgs(s) == "")
acceptGold()
check("... the Accept ends it at once", S().mailMoney == false)
advance(1)
check("... then that mail's money, then the next mail", mailMsgs(s) == "200/2 100/1" and res(s) == "ok")

s = start({ { money = 100, player = true }, { money = 200, player = true } })
advance(0.4)
acceptGold()
advance(0.4)
acceptGold()
advance(0.8)
check("two players' gold, each by its own Accept", mailMsgs(s) == "200/2 100/2" and res(s) == "ok")

s = start({ { money = 100, invoice = true }, { money = 200, player = true } })
advance(0.4)
inbox[3] = { money = 200, player = true }   -- a new mail alike arrives while Accept is open
acceptGold()
advance(0.4)
check("an Accept with a mail alike arriving: the flag ends", S().mailMoney == false)
advance(10)
check("... the ticker goes on to ok, never failed; the hidden drop gives no message",
  res(s) == "ok" and mailMsgs(s) == "100/1")

s = start({ { money = 100, invoice = true }, { money = 200, player = true } })
advance(0.4)   -- the take opens the dialog
advance(5.6)
fire("SECURE_TRANSFER_CANCEL")
advance(0.4)
check("the mail still funded once the dialog went: no next take", #calls == 1)
advance(5.2)
check("... then the next mail", calls[2] == "loot 1")

-- A drop another cause can explain gives no money message, with a log line that says why.
s = start({ { money = 200, player = true }, { money = 200, player = true } })
advance(0.4)
fire("SECURE_TRANSFER_CANCEL")
table.remove(inbox, 1)   -- the player sends back another mail alike
advance(0.4)
check("a cancelled dialog, then another mail alike goes: no money message", mailMsgs(s) == "")

s = start({ { money = 200, player = true }, { money = 300, invoice = true } })
advance(0.8)   -- the sale, then the player's mail
table.remove(inbox, 1)   -- its row goes with no Accept (the client refreshed the inbox)
ht("mode off")
check("a dialog's mail gone with no Accept seen, then mode off: no money message, the reason in the log",
  mailMsgs(s) == "300/1" and logged("its Accept dialog's Accept was not seen"))

s = start({ { money = 200, player = true }, { money = 300, invoice = true } })
advance(0.8)
table.remove(inbox, 1)
advance(61)
check("... and after the dialog's 60 s: failed, still no money message",
  res(s) == "failed" and mailMsgs(s) == "300/1" and logged("its Accept dialog's Accept was not seen"))

s = start({ { money = 200, player = true }, { money = 200, player = true } })
advance(0.4)
acceptGold()   -- the Accept: one of the two mails alike pays
advance(0.8)
check("two players' mails alike: an Accept seen, no money message (a person can have sent the other back)",
  mailMsgs(s) == "" and logged("another player's mail alike can have gone instead"))

s = start({ { money = 200, invoice = true }, { money = 200, invoice = true, keeps = true } })
advance(0.4)
DeleteInboxItem(1)   -- a person deletes the other sale alike while this take has not paid
advance(0.4)
check("a mail call this addon did not make: no money message",
  mailMsgs(s) == "" and logged("a mail call this addon did not make ran meanwhile"))
advance(12)

local s1 = start({ { money = 200, invoice = true, keeps = true } })
advance(6.4)
check("a sale that still shows its money is left unsettled (0.4.37: noanswer)", res(s1) == "noanswer" and mailMsgs(s1) == "")
inbox[2] = { money = 200, invoice = true, keeps = true }   -- a new sale alike; the old one still holds its money
local s2 = ht("mail")
advance(0.4)
check("... the next command takes the new one", calls[#calls] == "loot 2")
table.remove(inbox, 1)   -- the old one pays late
advance(0.4)
check("... the old one's late money is not the new take's", mailMsgs(s2) == "" and mailMsgs(s1) == "")

-- A /reload before a take settles: its key was saved in HelloTradeDB before the client's call (review of #501, round 2).
s1 = start({ { money = 200, invoice = true, keeps = true } })
advance(0.4)
check("a take's key is in HelloTradeDB before it settles", next(HelloTradeDB.unsettled or {}) ~= nil)
load()   -- a /reload: the command ends with no result; HelloTradeDB stays
fire("MAIL_SHOW")
ht("mode on")
inbox[2] = { money = 200, invoice = true, keeps = true }   -- a new sale alike
s2 = ht("mail")
advance(0.4)
table.remove(inbox, 1)   -- the first sale pays now
advance(0.4)
check("after a /reload, the old take's late money is not the new take's",
  mailMsgs(s2) == "" and logged("a mail alike that an earlier take left unsettled can have paid instead"))
advance(12)

s = start({ { money = 300, invoice = true } })
advance(0.8)
check("this addon's own take posts, and a posted take's key leaves HelloTradeDB",
  mailMsgs(s) == "300/1" and res(s) == "ok" and next(HelloTradeDB.unsettled or {}) == nil)

-- Review of #505: the dialog is the take's only when it opens inside HelloTrade's own call (the client fires it
-- synchronously); a person's dialog (a shift-click runs the client's AutoLootMailItem) has seq 0, and its Accept or
-- cancel changes nothing for the running take.
s1 = start({ { money = 50, player = true }, { money = 200, invoice = true, keeps = true } })
advance(0.4)   -- HelloTrade takes the sale (mail 2); it keeps its money for now
AutoLootMailItem(1)   -- a person shift-clicks the player's mail: its dialog opens inside that call
check("a dialog a person's take opens: seq 0, not the running mail's", S().mailMoney and S().mailSeq == 0)
fire("SECURE_TRANSFER_CANCEL")
ht("cancel")
check("... cancelled, no money message", res(s1) == "cancelled" and mailMsgs(s1) == "")
inbox[3] = { money = 200, invoice = true, keeps = true }   -- a new sale alike
s2 = ht("mail")
advance(0.4)   -- it takes the new sale (mail 3)
table.remove(inbox, 2)   -- the first sale pays now
advance(0.4)
check("... the person's cancel kept the first sale's key: its late money is not the next command's",
  mailMsgs(s2) == "" and logged("a mail alike that an earlier take left unsettled can have paid instead"))
advance(12)

-- Review of #505: a drop first seen after MAIL_SETTLE s cannot be timed to the take: no money message.
s = start({ { money = 200, invoice = true, keeps = true } })
advance(0.4)   -- the take
advance(5.05)   -- still funded at every tick up to 4.8 s after it; the client free throughout
inbox[1].money = 0   -- the money leaves 5.05 s after the take, before the next tick
advance(0.4)
check("a drop first seen more than 5 s after the take: no money message", mailMsgs(s) == "")
advance(1)

-- A hook the client refuses: no command runs, and the next `mail` sets the missing hook.
reset()
fire("MAIL_SHOW")
inbox = { { money = 300, invoice = true } }
hookFails = 1
s = ht("mail")
check("a hook that cannot be set: mail is unsupported, nothing taken",
  res(s) == "unsupported" and #calls == 0 and logged("mail: the client's mail calls cannot be followed"))
s = ht("mail")
advance(0.8)
check("... the next mail sets it and runs", mailMsgs(s) == "300/1" and res(s) == "ok")
check("no addon error (mail)", #errors == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_mail_test"))
chunk()
