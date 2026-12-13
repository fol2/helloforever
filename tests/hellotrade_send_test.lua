-- HelloTrade 0.4.26: `send NAME COPPER [ITEM LEVEL SUFFIX]...`, `vendor` and `sell ITEM LEVEL SUFFIX` (414 section
-- 15.19), on tests/hellotrade_test.lua's test double (its set-up part, up to its first case).
-- `send` attaches whole stacks found by item key and sends them with money, all in the slash command; the result is
-- proved by the purse and the pieces' slots, never by MAIL_SEND_SUCCESS (it names no mail). `vendor` picks the
-- gossip option with the vendor icon. `sell` by key queues only the pieces of that key.
-- The double's ClickSendMailItemButton takes the piece out of its bag slot at once (whether the client does is not
-- measured): no order between the attach and the send is claimed from it (LESSONS.md, the #555 lesson). Its SendMail
-- takes the money 0.1 s later, outside the call.
-- Run: lua5.1 tests/hellotrade_send_test.lua
local f = assert(io.open("tests/hellotrade_test.lua"))
local src = f:read("*a")
f:close()
local cut = assert(src:find("\n-- 0. The test double refuses what the client does not do.", 1, true),
  "tests/hellotrade_test.lua: its first case is not where this test expects it")

local cases = [==[
local function addTo(ns, t, name, fn) rawset(t, name, checked(ns .. "." .. name, fn)) end
local function inSlash(name) if not hw then violations[#violations + 1] = name .. " outside the slash command" end end

-- Item keys and binding by slot: levels["bag:slot"] = { level, suffix }; bound["bag:slot"] = true; keyRaise["bag:slot"]:
-- the key read of that slot raises.
local levels, bound, keyRaise = {}, {}, {}
addTo("C_AuctionHouse", C_AuctionHouse, "GetItemKeyFromItem", function(loc)
  if keyRaise[loc.bagID .. ":" .. loc.slotIndex] then error("the client raised") end
  local l = levels[loc.bagID .. ":" .. loc.slotIndex] or {}
  return { itemID = bags[loc.bagID][loc.slotIndex].itemID, itemLevel = l[1] or 0, itemSuffix = l[2] or 0,
    battlePetSpeciesID = 0 }
end)
addTo("C_Item", C_Item, "IsBound", function(loc) return bound[loc.bagID .. ":" .. loc.slotIndex] == true end)

-- The cursor (as tests/hellotrade_swap_test.lua): a pickup puts the slot's item on the cursor and leaves the slot;
-- GUIDs are the item tables' own names. d: the double's flags: attachFails (the attach keeps the piece on the
-- cursor), confirm (SendMail asks the secure confirmation and sends nothing), sendFails (the client says an error
-- and MAIL_FAILED 0.1 s after SendMail, nothing sent), noMoney (the mail goes, the purse does not fall), keepPiece (the
-- attach leaves the piece in its slot), wrongAttach (an attachment slot shows another item id), extraDrop (the purse
-- falls by that much more than the money and the postage), dearPostage (the postage GetSendMailPrice gives and the
-- send takes).
local cursor, d = nil, {}
local box, boxMoney, boxCOD = {}, 0, 0   -- the send form: its attachments { t, b, s }, its money, its COD
local function guidOf(t) return t and tostring(t) or "" end
addTo("C_Container", C_Container, "PickupContainerItem", function(b, s)
  inSlash("PickupContainerItem")
  rec("pickup " .. b .. " " .. s)
  local t = bags[b] and bags[b][s]
  if t then cursor = { guid = guidOf(t), t = t, b = b, s = s } end
end)
addTo("C_Item", C_Item, "GetItemGUID", function(loc)
  if loc.cursor then return loc.cursor.guid end
  return guidOf(bags[loc.bagID] and bags[loc.bagID][loc.slotIndex])
end)
C_Cursor = api("C_Cursor", { GetCursorItem = function() if cursor then return { cursor = cursor } end end })
CursorHasItem = checked("CursorHasItem", function() return cursor ~= nil end)
ClearCursor = checked("ClearCursor", function() rec("clear"); cursor = nil end)
ClickSendMailItemButton = checked("ClickSendMailItemButton", function(i)
  inSlash("ClickSendMailItemButton")
  rec("attach " .. i)
  if not cursor or d.attachFails then return end
  box[i] = cursor
  if not d.keepPiece then bags[cursor.b][cursor.s] = nil end
  cursor = nil
end)
SetSendMailMoney = checked("SetSendMailMoney", function(c) rec("money " .. c); boxMoney = c end)
local function postage()
  if d.dearPostage then return d.dearPostage end
  local n = 0 for _ in pairs(box) do n = n + 1 end return 30 * math.max(1, n)
end
GetSendMailItem = checked("GetSendMailItem", function(i)
  local p = box[i]
  if p then return p.t.itemName, d.wrongAttach and 1 or p.t.itemID, 1, p.t.stackCount, 1 end
end)
GetSendMailMoney = checked("GetSendMailMoney", function() return boxMoney end)
GetSendMailCOD = checked("GetSendMailCOD", function() return boxCOD end)
SetSendMailCOD = checked("SetSendMailCOD", function(c) rec("cod " .. c); boxCOD = c end)
GetSendMailPrice = checked("GetSendMailPrice", function() return postage() end)
ClearSendMail = checked("ClearSendMail", function()
  rec("clearsend")
  for _, p in pairs(box) do bags[p.b][p.s] = p.t end
  box, boxMoney, boxCOD = {}, 0, 0
end)
SendMail = checked("SendMail", function(name, subject, body)
  inSlash("SendMail")
  rec(("sendmail %s %s %q"):format(name, subject, body))
  if d.confirm then return fire("SECURE_TRANSFER_CONFIRM_SEND_MAIL") end
  timers[#timers + 1] = { at = now + 0.1, fn = function()
    if d.sendFails then
      fire("UI_ERROR_MESSAGE", 50, "Cannot send that")
      return fire("MAIL_FAILED")
    end
    if not d.noMoney then money = money - boxMoney - postage() - (d.extraDrop or 0) end
    box, boxMoney, boxCOD = {}, 0, 0
    fire("MAIL_SEND_SUCCESS")
    fire("PLAYER_MONEY")
    fire("BAG_UPDATE_DELAYED")
  end }
end)

-- Gossip: options as the client's GossipOptionUIInfo; gfail: GetOptions raises; opens: SelectOption opens the
-- merchant 0.2 s later; syncOpen: inside the call; selFails: SelectOption raises.
local options, g = {}, {}
local function option(id, icon, name, override)
  return { gossipOptionID = id, name = name or ("Option " .. id), icon = icon, overrideIconID = override, rewards = {},
    status = 0, flags = 0, selectOptionWhenOnlyOption = false, orderIndex = id - 11 }
end
C_GossipInfo = api("C_GossipInfo", {
  GetOptions = function() if g.gfail then error("the client raised") end return options end,
  SelectOption = function(id)
    rec("select " .. id)
    if g.selFails then error("the client raised") end
    if g.syncOpen then fire("MERCHANT_SHOW") end
    if g.opens then timers[#timers + 1] = { at = now + 0.2, fn = function() fire("MERCHANT_SHOW") end } end
  end,
})

local function fresh()
  reset()
  levels, bound, keyRaise, cursor, d, box, boxMoney, boxCOD, options, g = {}, {}, {}, nil, {}, {}, 0, 0, {}, {}
end
local function logHas(s) return table.concat(HelloTradeDB.log, "\n"):find(s, 1, true) ~= nil end
local function refusedWhy(s) local m = msg("refused", s) return m and m.why end
local function notDoneOf(s) local m = msg("not done", s) return m and (m.verb .. ":" .. m.why .. ":" .. m.error) end
local function mailOpen() fire("MAIL_SHOW") end
local s

-- 1. Argument forms: bad, nothing called.
fresh()
mailOpen()
local all = true
for _, line in ipairs({ "send", "send Bob", "send Bob x", "send Bob 0", "send Bob 10 9", "send Bob 10 9 1",
  "send Bob 10 0 1 0", "send Bob 1234567890123456", "send Bob 10 9 1 0 9 1" }) do
  local q = ht(line)
  if res(q) ~= "bad" then all = false; out("  not bad: " .. line .. " -> " .. tostring(res(q))) end
end
local thirteen = "send Bob 10" .. string.rep(" 9 1 0", 13)
local q13 = ht(thirteen)
check("send: no name, no copper, a bad number, nothing to send, a part of a piece, item 0: bad", all)
check("send: 13 pieces (more than 12): bad", res(q13) == "bad")
check("... nothing called", #calls == 0)

-- 2. Gates: the mailbox, a running command, combat (not done, verb 8, why 11), a full cursor (why 13).
fresh()
check("send with the mailbox closed: closed", res(ht("send Bob 10")) == "closed")
mailOpen()
combat = true
s = ht("send Bob 10")
combat = false
check("send in combat: refused, not done verb 8 why 11", res(s) == "refused" and notDoneOf(s) == "8:11:0")
bags[0] = { [1] = item(9) }
cursor = { guid = "held", t = item(7), b = 0, s = 2 }
s = ht("send Bob 10 9 1 0")
check("send with an item on the cursor: refused, not done verb 8 why 13; nothing called", res(s) == "refused"
  and notDoneOf(s) == "8:13:0" and #calls == 0)
cursor = nil

-- 3. Refusals before the act, as `refused` messages: 28 no unlocked piece of that key, 29 a bound piece, 30 the
-- purse below the money and the postage (30 copper a piece, at least 30).
fresh()
mailOpen()
bags[0] = { [1] = item(9), [2] = item(9), [3] = item(9) }
levels["0:1"], levels["0:2"], levels["0:3"] = { 610, 0 }, { 610, 5 }, { 610, 5 }
bags[0][3].isLocked = true
s = ht("send Bob 10 9 620 0")
check("send: no piece of that key: refused, refused why 28 with the item id; nothing called",
  res(s) == "refused" and refusedWhy(s) == 28 and msg("refused", s).item == 9 and #calls == 0)
s = ht("send Bob 10 9 610 5 9 610 5")
check("send: two pieces of one key take two slots; a locked one is no piece: refused, why 28",
  res(s) == "refused" and refusedWhy(s) == 28 and #calls == 0)
bound["0:2"] = true
s = ht("send Bob 10 9 610 5")
check("send: a bound piece: refused, why 29; nothing called", res(s) == "refused" and refusedWhy(s) == 29
  and #calls == 0)
bound = {}
money = 99
s = ht("send Bob 40 9 610 5 9 610 0")
check("send: money 40 + postage 60 over a purse of 99: refused, why 30", res(s) == "refused" and refusedWhy(s) == 30
  and #calls == 0)
money = 100
s = ht("send Bob 40 9 610 5 9 610 0")
check("... the same with a purse of 100: it runs", res(s) == "pending")

-- 4. A good send: the pieces by key, each picked and attached by its GUID, the money, then SendMail, all in the slash
-- command; `sent` once the purse fell by the money and more and each piece's slot holds it no more; then ok.
fresh()
mailOpen()
bags[0] = { [1] = item(9), [2] = item(9, 20), [3] = item(7) }
bags[1] = { [1] = item(9) }
levels["0:1"], levels["0:2"], levels["1:1"] = { 610, 0 }, { 610, 5 }, { 610, 5 }
s = ht("send Bob 500 9 610 5 9 610 5")
check("send: pending after its calls, in order: pick, attach, pick, attach, COD 0, money, send (subject HelloTrade, no body)",
  res(s) == "pending" and table.concat(calls, ",")
    == 'pickup 0 2,attach 1,pickup 1 1,attach 2,cod 0,money 500,sendmail Bob HelloTrade ""')
check("... the piece of the other suffix stays", bags[0][1] ~= nil and bags[0][1].itemID == 9)
advance(0.2)
local m = msg("sent", s) or {}
check("send: sent: copper 500, postage 60 (as the purse fell), each piece's item and count", m.copper == 500
  and m.postage == 60 and type(m.items) == "table" and table.concat(m.items, ",") == "9,20,9,1")
check("... then ok", res(s) == "ok" and money == 100000 - 560)
check("... MAIL_SEND_SUCCESS is only logged", logHas("MAIL_SEND_SUCCESS"))
check("... the log names the postage the client asked", logHas(("send %d: postage the client asks: 60"):format(s)))

-- Money only: no piece.
fresh()
mailOpen()
s = ht("send Bob 250")
advance(0.2)
m = msg("sent", s) or {}
check("send: money only: sent with postage 30 and no items, ok", res(s) == "ok" and m.copper == 250
  and m.postage == 30 and #m.items == 0)

-- 5. No proof within 5 s: SendMail ran, so the mail may have gone: noanswer (never failed), not done verb 8 why 25
-- with the last client error's type; the draft left as it is (no ClearSendMail: its state is not known), a log line.
fresh()
mailOpen()
bags[0] = { [1] = item(9) }
levels["0:1"] = { 610, 5 }
d.sendFails = true
s = ht("send Bob 500 9 610 5")
advance(4.9)
check("send, not proved: still pending at 4.9 s", res(s) == "pending")
advance(0.2)
check("send, not proved: noanswer at 5 s, not done 8:25 with the client's error type 50", res(s) == "noanswer"
  and notDoneOf(s) == "8:25:50" and msg("sent", s) == nil)
check("... no ClearSendMail; a log line says the draft is left", count("^clearsend$") == 0
  and logHas(("send %d: no proof: the draft is left as it is"):format(s)))
check("... MAIL_FAILED and the client's error text are logged", logHas("MAIL_FAILED") and logHas("Cannot send that"))

-- The mail goes but the purse does not fall (a proof never seen): noanswer, the same way.
fresh()
mailOpen()
bags[0] = { [1] = item(9) }
levels["0:1"] = { 610, 5 }
d.noMoney = true
s = ht("send Bob 0 9 610 5")
advance(5.1)
check("send: the slot emptied, the purse never fell: noanswer (a slot alone proves nothing)", res(s) == "noanswer"
  and notDoneOf(s) == "8:25:0")

-- The purse falls but a piece is still in its slot (its GUID): not proved; noanswer.
fresh()
mailOpen()
bags[0] = { [1] = item(9) }
levels["0:1"] = { 610, 5 }
d.keepPiece = true
s = ht("send Bob 0 9 610 5")
advance(5.1)
check("send: the purse fell, the piece still in its slot: noanswer (the purse alone proves nothing)",
  res(s) == "noanswer" and notDoneOf(s) == "8:25:0" and msg("sent", s) == nil)

-- The purse falls by more than the money and the postage the client asked: not this send's fall; noanswer.
fresh()
mailOpen()
d.extraDrop = 5
s = ht("send Bob 100")
advance(5.1)
check("send: the purse fell 5 more than money + GetSendMailPrice(): not proved, noanswer", res(s) == "noanswer"
  and msg("sent", s) == nil)

-- The purse read raises after SendMail (review round 2 of #575): the mail may have gone, so never `failed`
-- (a retry with a new seq would send twice). Its first read after SendMail raises once (the slash command's own read);
-- a later read proves the send.
fresh()
mailOpen()
local realMoney, raised = GetMoney, false
GetMoney = checked("GetMoney", function()
  if count("^sendmail ") > 0 and not raised then raised = true; error("purse read raised") end
  return money
end)
s = ht("send Bob 100")
check("send: the purse read raises after SendMail: pending, not failed", res(s) ~= "failed")
advance(5.1)
GetMoney = realMoney
check("... the next read proves it: ok with its sent message, SendMail called once", raised and res(s) == "ok"
  and msg("sent", s) ~= nil and count("^sendmail ") == 1)

-- 6. The cursor guard: an attach that leaves the piece on the cursor puts it back at once and fails; nothing sent.
fresh()
mailOpen()
bags[0] = { [1] = item(9), [2] = item(9) }
levels["0:1"], levels["0:2"] = { 610, 5 }, { 610, 5 }
d.attachFails = true
s = ht("send Bob 10 9 610 5 9 610 5")
check("send: the attach did not take: failed at once, not done 8:24; the piece put back; ClearSendMail; no SendMail",
  res(s) == "failed" and notDoneOf(s) == "8:24:0" and cursor == nil and count("^clear$") == 1
  and count("^clearsend$") == 1 and count("^sendmail") == 0 and count("^attach") == 1)

-- An attachment slot that does not show its piece's item id: failed before SendMail, why 34, ClearSendMail.
fresh()
mailOpen()
bags[0] = { [1] = item(9) }
levels["0:1"] = { 610, 5 }
d.wrongAttach = true
s = ht("send Bob 10 9 610 5")
check("send: attachment 1 shows another item: failed, not done 8:34, ClearSendMail, no SendMail", res(s) == "failed"
  and notDoneOf(s) == "8:34:0" and count("^clearsend$") == 1 and count("^sendmail") == 0)

-- A draft the player already made: refused why 33 before any call (an attachment, money, a COD).
for _, k in ipairs({ "item", "money", "cod" }) do
  fresh()
  mailOpen()
  if k == "item" then box[3] = { t = item(7), b = 0, s = 4 } elseif k == "money" then boxMoney = 5 else boxCOD = 5 end
  s = ht("send Bob 10")
  check("send: the send form already holds a draft (" .. k .. "): refused why 33, nothing called",
    res(s) == "refused" and refusedWhy(s) == 33 and #calls == 0)
end

-- The postage the client asks after the attaches, with the money, above the purse: refused why 30, ClearSendMail.
fresh()
mailOpen()
money, d.dearPostage = 1000, 995
s = ht("send Bob 10")
check("send: money 10 + the client's postage 995 above a purse of 1000: refused why 30, ClearSendMail, no SendMail",
  res(s) == "refused" and refusedWhy(s) == 30 and count("^clearsend$") == 1 and count("^sendmail") == 0)

-- 7. The client asks a person to confirm (SECURE_TRANSFER_CONFIRM_SEND_MAIL inside SendMail): nothing confirmed;
-- noanswer at 5 s with why 32; the draft left (a person may still Accept).
fresh()
mailOpen()
d.confirm = true
s = ht("send Bob 100")
check("send: the client asks to confirm: pending, a log line", res(s) == "pending"
  and logHas(("send %d: the client asks a person to confirm the send"):format(s)))
advance(5.1)
check("... noanswer at 5 s, not done 8:32; no ClearSendMail", res(s) == "noanswer" and notDoneOf(s) == "8:32:0"
  and count("^clearsend$") == 0)

-- 8. The mailbox closes before the proof: noanswer (the mail may have gone). A cancel: late, then its own result.
fresh()
mailOpen()
d.sendFails = true
s = ht("send Bob 100")
fire("MAIL_CLOSED")
check("send: the mailbox closed before the proof: noanswer, not done 8:25, no ClearSendMail", res(s) == "noanswer"
  and notDoneOf(s) == "8:25:0" and count("^clearsend$") == 0)
fresh()
mailOpen()
s = ht("send Bob 100")
local c = ht("cancel")
check("send: a cancel after the send: late", res(c) == "late" and res(s) == "pending")
advance(0.2)
check("... its own result follows: sent, ok", res(s) == "ok" and msg("sent", s) ~= nil)
fresh()
mailOpen()
s = ht("send Bob 100")
check("send: a second command while it waits: busy", res(ht("send Bob 100")) == "busy")

-- 9. The strip: kind 21, seq, copper, postage, the count of pieces, then item id and count each.
local E = HelloTrade.strip
check("the strip carries sent as kind 21",
  E.message({ n = 7, kind = "sent", seq = 5, copper = 500, postage = 60, items = { 9, 20, 9, 1 } })
    == string.char(0, 7, 21, 9, 5, 244, 3, 60, 2, 9, 20, 9, 1))
check("... 12 wide pieces fit the 128-byte message reserve", #(E.message({ n = 1, kind = "sent", seq = 65535,
  copper = 2 ^ 40, postage = 360, items = { 2 ^ 21, 1000, 2 ^ 21, 1000, 2 ^ 21, 1000, 2 ^ 21, 1000, 2 ^ 21, 1000,
  2 ^ 21, 1000, 2 ^ 21, 1000, 2 ^ 21, 1000, 2 ^ 21, 1000, 2 ^ 21, 1000, 2 ^ 21, 1000, 2 ^ 21, 1000 } }) or string.rep("x", 999)) <= 128)

-- 10. vendor: the gossip option with the vendor icon, then the merchant within 8 s (3 s before 0.4.44).
fresh()
check("vendor with no gossip open: closed", res(ht("vendor")) == "closed")
fire("GOSSIP_SHOW")
check("vendor with an argument: bad", res(ht("vendor x")) == "bad")
options = { option(11, 132053), option(12, 132060, "|cffff0000Trade|r"), option(13, 132060) }
g.opens = true
s = ht("vendor")
check("vendor: selects the first option with icon 132060, in the slash command; pending", res(s) == "pending"
  and table.concat(calls, ",") == "select 12")
check("... every option logged with each field the client gives; a name that is not plain text by its length only",
  logHas(("vendor %d: option 1: icon 132053, override nil, flags 0, status 0, order 0, id 11, name Option 11"):format(s))
  and logHas(("vendor %d: option 2: icon 132060, override nil, flags 0, status 0, order 1, id 12, name (17 bytes)"):format(s)))
advance(0.3)
check("vendor: ok once the merchant shows", res(s) == "ok")
-- 0.4.42: an override is logged, and only `icon` picks the option (the override is never matched)
fresh()
fire("GOSSIP_SHOW")
options = { option(11, 132053, nil, 132060) }
s = ht("vendor")
check("vendor: the override is logged; an option whose override alone is 132060 is not selected: refused, why 31",
  res(s) == "refused" and refusedWhy(s) == 31 and #calls == 0
  and logHas(("vendor %d: option 1: icon 132053, override 132060, flags 0, status 0, order 0, id 11, name Option 11"):format(s)))
fresh()
fire("GOSSIP_SHOW")
options = { option(11, 132053) }
s = ht("vendor")
check("vendor: no option with the vendor icon: refused, why 31; nothing selected", res(s) == "refused"
  and refusedWhy(s) == 31 and #calls == 0
  and logHas(("vendor %d: 1 options, none with the vendor icon: refused, why 31"):format(s)))
options = {}
s = ht("vendor")
local function lines(prefix)   -- the log lines that start with prefix (after the time stamp)
  local n = 0
  for _, l in ipairs(HelloTradeDB.log) do if l:sub(21, 20 + #prefix) == prefix then n = n + 1 end end
  return n
end
check("vendor: a gossip with no options yet: refused, why 31, and exactly one line, which says 0 options",
  res(s) == "refused" and refusedWhy(s) == 31 and #calls == 0
  and lines(("vendor %d: 0 options, none with the vendor icon: refused, why 31"):format(s)) == 1
  and lines(("vendor %d: "):format(s)) == 1)
options = { option(12, 132060) }
s = ht("vendor")
advance(5)
check("vendor: no merchant: pending at 5 s (0.4.44: the bound is 8 s, the companion's own)", res(s) == "pending")
fire("MERCHANT_SHOW")
check("vendor: a merchant at 5 s (between the old 3 s and 8 s): ok, and its line names the seq", res(s) == "ok"
  and logHas(("merchant show: vendor %d"):format(s)))
fire("MERCHANT_CLOSED")
s = ht("vendor")
advance(7.95)
check("vendor: no merchant: pending at 7.95 s", res(s) == "pending")
advance(0.1)
check("... failed by 8.05 s, not done verb 9 why 25", res(s) == "failed" and notDoneOf(s) == "9:25:0")
-- 0.4.44: a merchant that shows after the 8 s: one log line with no running vendor; the result stays failed
fire("MERCHANT_SHOW")
check("vendor: a merchant after the why 25: the line 'merchant show: no vendor running', the result still failed",
  logHas("merchant show: no vendor running") and res(s) == "failed")
fire("MERCHANT_CLOSED")
local selects = count("^select")   -- the vendor commands above selected too (0.4.44: two of them)
g.gfail = true
s = ht("vendor")
check("vendor: the options' read raises: failed, nothing selected", res(s) == "failed"
  and count("^select") == selects)
g.gfail, g.selFails = false, true
s = ht("vendor")
check("vendor: SelectOption raises: failed, not done 9:23", res(s) == "failed" and notDoneOf(s) == "9:23:0")
fire("GOSSIP_CLOSED", false)
check("vendor after the gossip closed: closed", res(ht("vendor")) == "closed")
fresh()
fire("GOSSIP_SHOW")
options = { option(12, 132060) }
s = ht("vendor")
c = ht("cancel")
check("vendor: a cancel: cancelled", res(c) == "cancelled" and res(s) == "cancelled")
fresh()
fire("GOSSIP_SHOW")
options = { option(12, 132060) }
g.syncOpen = true
s = ht("vendor")
check("vendor: the merchant shows inside SelectOption: the line names the running vendor's seq",
  logHas(("merchant show: vendor %d"):format(s)))
check("vendor: the merchant shows inside SelectOption: ok, and no later pending for it", res(s) == "ok"
  and #(function() local n = {} for _, x in ipairs(HelloTrade.messages) do
    if x.kind == "result" and x.seq == s then n[#n + 1] = x end end return n end)() == 1)

-- 11. sell ITEM LEVEL SUFFIX: only the unlocked pieces of that key; each re-read before its sale checks the key too.
fresh()
fire("MERCHANT_SHOW")
bags[0] = { [1] = item(9), [2] = item(9), [3] = item(9), [4] = item(7) }
levels["0:1"], levels["0:2"], levels["0:3"] = { 610, 5 }, { 610, 0 }, { 610, 5 }
bags[0][3].isLocked = true
s = ht("sell 9 610 5")
advance(2)
check("sell by key: only the unlocked piece of that suffix is sold", res(s) == "ok"
  and table.concat(calls, ",") == "use 0 1" and bags[0][2] ~= nil and bags[0][3] ~= nil)
fresh()
fire("MERCHANT_SHOW")
bags[0] = { [1] = item(9), [2] = item(9) }
levels["0:1"], levels["0:2"] = { 610, 5 }, { 610, 5 }
s = ht("sell 9 610 5")
levels["0:2"] = { 610, 0 }   -- the slot now holds a piece of another key
advance(2)
check("sell by key: a slot whose key changed before its sale: refused why 3, not sold", res(s) == "ok"
  and count("^use") == 1 and refusedWhy(s) == 3)
fresh()
fire("MERCHANT_SHOW")
bags[0] = { [1] = item(9), [2] = item(9) }
levels["0:1"], levels["0:2"] = { 610, 5 }, { 610, 5 }
keyRaise["0:1"] = true
s = ht("sell 9 610 5")
keyRaise = {}
advance(2)
check("sell by key: a key read that raises skips that slot, with a log line; the rest sold, ok", res(s) == "ok"
  and table.concat(calls, ",") == "use 0 2" and logHas(("sell %d: bag 0 slot 1: its key read raised"):format(s)))
fresh()
fire("MERCHANT_SHOW")
bags[0] = { [1] = item(9), [2] = item(9) }
levels["0:1"], levels["0:2"] = { 610, 5 }, { 610, 0 }
s = ht("sell 9")
advance(2)
check("sell ITEM as before: every piece of the id", res(s) == "ok" and count("^use") == 2)
check("sell with two numbers or four: bad", res(ht("sell 9 610")) == "bad" and res(ht("sell 9 610 5 1")) == "bad")

check("no addon error (send, vendor, sell by key)", #errors == 0 and #violations == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_send_test"))
chunk()
