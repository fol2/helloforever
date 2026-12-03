-- HelloTrade 0.4.5: `mail` when the client refuses the Accept button's post-hook (414 section 6, `mail`). The mail-money
-- dialog lives in Blizzard_SecureTransferUI, whose .toc says `UseSecureEnvironment: 1`: addon code cannot hook its
-- C_SecureTransfer.TakeMailMoney. Live on 3 Dec 2026 0.4.3's `mail` answered `unsupported` at once. The five plain mail
-- calls are still needed; the Accept is not: a take whose dialog shows gets no money message, and its own money leaving
-- the inbox ends the dialog's wait. On tests/hellotrade_test.lua's test double (its set-up part, up to its first case).
-- Run: lua5.1 tests/hellotrade_mail3_test.lua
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
local function start(mails)   -- a fresh install, the Accept's hook refused, the mailbox open with these mails, a `mail`
  refuseHook.TakeMailMoney = true
  reset()
  fire("MAIL_SHOW")
  inbox = mails
  return ht("mail")
end
local s

-- A sale's money needs no dialog: the mail runs, and its money is reported by its header.
s = start({ { money = 300, invoice = true } })
check("the Accept's hook refused: mail runs (not unsupported)", res(s) == "pending")
advance(0.8)
check("... a sale's money is posted, then ok", calls[1] == "loot 1" and mailMsgs(s) == "300/1" and res(s) == "ok")
check("... the log says the Accept cannot be followed", logged("the Accept dialog's Accept cannot be followed"))

-- A player's gold: the dialog shows; its Accept is not seen; its money leaving ends the wait, with no money message.
s = start({ { money = 100, invoice = true }, { money = 200, player = true } })
advance(0.4)
check("a player's gold opens its dialog: the take's seq", S().mailMoney == true and S().mailSeq == s)
acceptGold()   -- the secure button's call: no post-hook sees it
advance(0.4)
check("... its money leaving ends the dialog's wait", S().mailMoney == false)
advance(0.8)
check("... no money message for it, the reason in the log; the sale's money next, then ok",
  mailMsgs(s) == "100/1" and res(s) == "ok" and logged("its Accept dialog's Accept cannot be followed in this client"))

-- A cancelled dialog still ends its wait, and the mail is not taken again.
s = start({ { money = 200, player = true } })
advance(0.4)
fire("SECURE_TRANSFER_CANCEL")
advance(6)
check("a cancelled dialog: no money message, ok, the mail taken once",
  mailMsgs(s) == "" and res(s) == "ok" and #calls == 1 and S().mailMoney == false)

-- A dialog nobody answers: failed after its 60 s, as before.
s = start({ { money = 200, player = true } })
advance(61)
check("a dialog nobody answers: failed after 60 s", res(s) == "failed" and mailMsgs(s) == "")

-- A plain mail call the client refuses still stops the mail.
refuseHook.TakeMailMoney = nil
refuseHook.TakeInboxItem = true
reset()
fire("MAIL_SHOW")
inbox = { { money = 300, invoice = true } }
s = ht("mail")
check("a plain mail call's hook refused: unsupported, nothing taken", res(s) == "unsupported" and #calls == 0)
refuseHook.TakeInboxItem = nil
check("no addon error (mail3)", #errors == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_mail3_test"))
chunk()
