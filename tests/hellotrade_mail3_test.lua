-- HelloTrade 0.4.5: `mail` when the client refuses the post-hook on the Accept button's C_SecureTransfer.TakeMailMoney
-- (414 section 6, `mail`). Live on 3 Dec 2026, 0.4.3's `mail` answered `unsupported` at once; which hook the client
-- refused is not yet known (plan/06 L19). The hypothesis: Blizzard_SecureTransferUI's .toc says
-- `UseSecureEnvironment: 1`. Without that hook HelloTrade cannot see when the Accept dialog ends, so it never opens
-- one: a player's mail with money is left for a person, and a dialog a person opens is not followed (no flag). The five
-- plain mail calls' hooks are still needed. On tests/hellotrade_test.lua's test double (its set-up part, up to its
-- first case).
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
check("... with what the hook was given (0.4.38, L19)", logged("(C_SecureTransfer: table; its TakeMailMoney: function)"))
do   -- no C_SecureTransfer at the moment of the hook: the log names it
  local kept = C_SecureTransfer
  rawset(_G, "C_SecureTransfer", nil)
  refuseHook.TakeMailMoney = nil
  reset()
  fire("MAIL_SHOW")
  inbox = { { money = 300, invoice = true } }
  ht("mail")
  rawset(_G, "C_SecureTransfer", kept)
  check("no C_SecureTransfer: the log names it (0.4.38, L19)", logged("(C_SecureTransfer: nil; its TakeMailMoney: -)"))
  advance(0.8)
end

-- A player's mail with money is left for a person: no take, no dialog; the mails around it are taken.
s = start({ { money = 100, invoice = true }, { money = 200, player = true }, { id = 7, count = 1, items = 1, player = true } })
advance(1.6)
check("a player's mail with money is not taken; a player's item mail and a sale are",
  calls[1] == "loot 3" and calls[2] == "loot 1" and #calls == 2)
check("... no dialog, no flag", S().mailMoney == false)
check("... the sale's money, then ok", mailMsgs(s) == "100/1" and res(s) == "ok")
check("... the player's mail keeps its money", #inbox == 1 and inbox[1].player and inbox[1].money == 200)
check("... the log says why it was left", logged("left for a person: its Accept dialog cannot be followed"))

-- A dialog a person opens is not followed: no flag; the running mail goes on.
s = start({ { money = 50, player = true }, { money = 200, invoice = true } })
advance(0.4)   -- the sale (mail 2)
AutoLootMailItem(1)   -- a person shift-clicks the player's mail: its dialog opens inside that call
check("a person's dialog with the Accept's hook refused: no flag, a log line",
  S().mailMoney == false and logged("an Accept dialog not followed"))
acceptGold()
advance(1.6)
check("... the mail goes on to ok", res(s) == "ok")

-- A plain mail call the client refuses still stops the mail.
refuseHook.TakeMailMoney = nil
refuseHook.TakeInboxItem = true
reset()
fire("MAIL_SHOW")
inbox = { { money = 300, invoice = true } }
s = ht("mail")
check("a plain mail call's hook refused: unsupported, nothing taken", res(s) == "unsupported" and #calls == 0)
refuseHook.TakeInboxItem = nil

-- With the Accept's hook set, a player's gold is taken as in 0.4.3.
reset()
fire("MAIL_SHOW")
inbox = { { money = 200, player = true } }
s = ht("mail")
advance(0.4)
check("the Accept's hook set: a player's gold opens its dialog with the take's seq",
  calls[1] == "loot 1" and S().mailMoney == true and S().mailSeq == s)
acceptGold()
advance(0.8)
check("... its Accept seen, its money posted, ok", mailMsgs(s) == "200/2" and res(s) == "ok")
check("no addon error (mail3)", #errors == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_mail3_test"))
chunk()
