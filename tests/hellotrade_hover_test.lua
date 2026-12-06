-- HelloTrade 0.4.6: `hover`, what the mouse is over (414 section 15.3; 414-strip section 8, kind 14), on
-- tests/hellotrade_test.lua's test double (its set-up part, up to its first case). While trader mode is on, a look every
-- 0.1 s; a change of `what` or `text` posts a `hover` message, at most one each 0.2 s, the newest state then.
-- Run: lua5.1 tests/hellotrade_hover_test.lua
local f = assert(io.open("tests/hellotrade_test.lua"))
local src = f:read("*a")
f:close()
local cut = assert(src:find("\n-- 0. The test double refuses what the client does not do.", 1, true),
  "tests/hellotrade_test.lua: its first case is not where this test expects it")

local cases = [==[
local seen, seenN = {}, 0   -- every hover message posted, as "what:text", in order (HelloTrade keeps only the newest)
local function poll()
  for _, m in ipairs(HelloTrade.messages) do
    if m.kind == "hover" and m.n > seenN then seenN = m.n; seen[#seen + 1] = m.what .. ":" .. m.text end
  end
end
local function go(sec)   -- the clock in 10 ms steps, each hover message seen
  for _ = 1, math.floor(sec / 0.01 + 0.5) do advance(0.01); poll() end
end
local function last() return seen[#seen] end
local function hoverMessages()
  local c = 0
  for _, m in ipairs(HelloTrade.messages) do if m.kind == "hover" then c = c + 1 end end
  return c
end
local WORLD = { getterName = "GetWorldCursor" }   -- the primary info of a world object's tooltip
local function show(owner, text, info) tip.shown, tip.owner, tip.text, tip.info = true, owner, text, info end
local function world(text) show(UIParent, text, WORLD) end

reset()   -- mode on
go(0.1)
check("the first look in trader mode posts the state: nothing", last() == "0:" and #seen == 1)
go(0.5)
check("... no change, no new message", #seen == 1)
go(0.5)
check("... no change for 1 s: the same state again, a new message (a reader that missed it gets it back)",
  #seen == 2 and last() == "0:")
go(0.9)
check("... and not before the next 1 s", #seen == 2)
go(0.1)
check("... then again", #seen == 3)

world("Mailbox")
go(0.3)
check("a world object: what 2 with the tooltip's first line", last() == "2:Mailbox")
local m
for _, x in ipairs(HelloTrade.messages) do if x.kind == "hover" then m = x end end
check("... seq 0", m ~= nil and m.seq == 0)
check("... on the strip: kind 14, seq 0, what 2, the byte count, then each byte",
  m ~= nil and (HelloTrade.strip.message(m) or ""):sub(3) == string.char(14, 10, 0, 2, 7) .. "Mailbox")
check("... a byte of 128 or more as a varint of two bytes",
  (HelloTrade.strip.message({ n = 1, kind = "hover", seq = 0, what = 2, text = "\228\184\173b" }) or ""):sub(3)
    == string.char(14, 10, 0, 2, 4, 228, 1, 184, 1, 173, 1, 98))

show({}, "Bags")
go(0.3)
check("the interface (a frame owns the tooltip): what 3", last() == "3:Bags")
mouseUnit = true
show(UIParent, "Someone")
go(0.3)
check("a unit: what 1", last() == "1:Someone")
mouseUnit = false
tip.shown = false
go(0.3)
check("nothing: what 0, no text", last() == "0:")

-- The mouse leaves a world object: the client clears the tooltip's info and fades it out, still shown.
world("Mailbox")
go(0.3)
tip.info = nil
go(0.3)
check("a fading world tooltip: nothing, never the object the mouse left", last() == "0:")

-- At most one message each 0.2 s: a change within 0.2 s waits, and the newest state goes then.
local n = #seen
world("Chair")
go(0.1)
check("a change 0.2 s or more after the last message goes at once", #seen == n + 1 and last() == "2:Chair")
world("Herb")
go(0.1)
check("... a change 0.1 s after it waits", #seen == n + 1)
world("Mailbox")
go(0.1)
check("... then, 0.2 s after it, the newest state, never the one in between",
  #seen == n + 2 and last() == "2:Mailbox")

-- The edge, to the millisecond: mode off and on 99 ms after a message moves the looks to 199 ms and 299 ms after it;
-- 100 ms after, to 200 ms.
for _, c in ipairs({ { 0.099, false }, { 0.1, true } }) do
  world("Chair")
  go(0.2)
  check("(the set-up: Chair posted at a look)", last() == "2:Chair")
  n = #seen
  advance(c[1])
  ht("mode off")
  ht("mode on")
  world("Mailbox")
  advance(0.1)
  poll()
  if c[2] then
    check("mode on 100 ms after a message: its first look, 200 ms after it, sends the state",
      #seen == n + 1 and last() == "2:Mailbox")
  else
    check("mode on 99 ms after a message: its first look, 199 ms after it, waits", #seen == n)
    go(0.1)
    check("... the next look sends the state", #seen == n + 1 and last() == "2:Mailbox")
  end
  go(0.3)   -- the next case's Chair goes at its first look
end

-- No text in combat or when the client marks it secret; `what` stays.
combat = true
world("Banker")
go(0.3)
check("in combat: what, no text", last() == "2:")
combat = false
secret = true
world("Auctioneer")
go(0.3)
check("a secret text: what, no text", last() == "2:")
secret = false

-- The text: at most 48 bytes, whole UTF-8 characters only.
world(string.rep("a", 60))
go(0.3)
check("a long text: its first 48 bytes", last() == "2:" .. string.rep("a", 48))
world(string.rep("a", 46) .. "\228\184\173" .. "b")   -- a 3-byte character across byte 48
go(0.3)
check("... cut before a character that crosses byte 48", last() == "2:" .. string.rep("a", 46))

-- A getter that raises (or a secret in a test): nothing, one log line, no addon error; the look goes on.
local logs = #HelloTradeDB.log
tip.raise = true
go(0.5)
check("a getter raises: nothing", last() == "0:")
local said = 0
for i = logs + 1, #HelloTradeDB.log do
  if HelloTradeDB.log[i]:find("hover: the look failed", 1, true) then said = said + 1 end
end
check("... logged once, not each look", said == 1)
tip.raise = false
world("Mailbox3")
go(0.3)
check("... then the looks go on", last() == "2:Mailbox3")

-- Only the newest hover is kept: many changes push out no other message.
ht("mode on")   -- a repeated mode on: its answer is the newest message
local keep = HelloTrade.messages[#HelloTrade.messages]
for i = 1, 70 do world("Thing" .. i); go(0.2) end
check("70 hover changes: the last one posted", last() == "2:Thing70")
local kept = false
for _, x in ipairs(HelloTrade.messages) do kept = kept or x == keep end
check("... an earlier answer is still in HelloTrade.messages", keep.kind ~= "hover" and kept)
check("... one hover message there", hoverMessages() == 1)

-- Only in trader mode.
ht("mode off")
n = #seen
world("Mailbox2")
go(0.5)
check("mode off: no hover message", #seen == n)
ht("mode on")
go(0.3)
check("mode on again: the state now", last() == "2:Mailbox2")
-- 64 answers, then the first hover: the hover is not one of the 64 (a fresh load, before its first look).
reset()
for _ = 1, 64 do ht("mode on") end
local oldest = HelloTrade.messages[#HelloTrade.messages - 63]
advance(0.1)
local still = false
for _, x in ipairs(HelloTrade.messages) do still = still or x == oldest end
check("64 answers, then the first hover: the oldest answer is kept",
  oldest ~= nil and oldest.kind ~= "hover" and still and hoverMessages() == 1)
for _ = 1, 64 do ht("mode on") end   -- every answer before the hover gone: the hover at the queue's head
local q = HelloTrade.messages
check("... 64 answers later the hover is the oldest", q[1].kind == "hover" and #q == 65)
local second = q[2]
ht("mode on")
local gone = true
for _, x in ipairs(HelloTrade.messages) do gone = gone and x ~= second end
check("... the next answer pushes out the oldest answer, never the hover",
  HelloTrade.messages[1].kind == "hover" and gone and #HelloTrade.messages == 65 and hoverMessages() == 1)
check("no addon error (hover)", #errors == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_hover_test"))
chunk()
