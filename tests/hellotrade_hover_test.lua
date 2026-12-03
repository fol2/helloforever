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
local function hovers()   -- the hover messages so far, as "what:text"
  local got = {}
  for _, m in ipairs(HelloTrade.messages) do
    if m.kind == "hover" then got[#got + 1] = m.what .. ":" .. m.text end
  end
  return got
end
local function last() local h = hovers(); return h[#h] end
local function show(owner, text) tip.shown, tip.owner, tip.text = true, owner, text end

reset()   -- mode on
advance(0.1)
check("the first look in trader mode posts the state: nothing", last() == "0:" and #hovers() == 1)
advance(0.5)
check("... no change, no new message", #hovers() == 1)

show(UIParent, "Mailbox")
advance(0.3)
check("a world object: what 2 with the tooltip's first line", last() == "2:Mailbox")
local m
for _, x in ipairs(HelloTrade.messages) do if x.kind == "hover" then m = x end end
check("... seq 0", m ~= nil and m.seq == 0)
check("... on the strip: kind 14, seq 0, what 2, the byte count, then each byte",
  m ~= nil and HelloTrade.strip.message(m):sub(3) == string.char(14, 10, 0, 2, 7) .. "Mailbox")

show({}, "Bags")
advance(0.3)
check("the interface (a frame owns the tooltip): what 3", last() == "3:Bags")
mouseUnit = true
show(UIParent, "Someone")
advance(0.3)
check("a unit: what 1", last() == "1:Someone")
mouseUnit = false
tip.shown = false
advance(0.3)
check("nothing: what 0, no text", last() == "0:")

-- At most one message each 0.2 s: a change within 0.2 s waits, and the newest state goes then.
local n = #hovers()
show(UIParent, "Chair")
advance(0.1)
check("a change 0.2 s or more after the last message goes at once", #hovers() == n + 1 and last() == "2:Chair")
show(UIParent, "Herb")
advance(0.1)
check("... a change 0.1 s after it waits", #hovers() == n + 1)
show(UIParent, "Mailbox")
advance(0.1)
check("... then, 0.2 s after it, the newest state, never the one in between",
  #hovers() == n + 2 and last() == "2:Mailbox")

-- No text in combat or when the client marks it secret; `what` stays.
combat = true
show(UIParent, "Banker")
advance(0.3)
check("in combat: what, no text", last() == "2:")
combat = false
secret = true
show(UIParent, "Auctioneer")
advance(0.3)
check("a secret text: what, no text", last() == "2:")
secret = false

-- The text: at most 48 bytes, whole UTF-8 characters only.
show(UIParent, string.rep("a", 60))
advance(0.3)
check("a long text: its first 48 bytes", last() == "2:" .. string.rep("a", 48))
show(UIParent, string.rep("a", 46) .. "\228\184\173" .. "b")   -- a 3-byte character across byte 48
advance(0.3)
check("... cut before a character that crosses byte 48", last() == "2:" .. string.rep("a", 46))

-- Only in trader mode.
ht("mode off")
n = #hovers()
show(UIParent, "Mailbox2")
advance(0.5)
check("mode off: no hover message", #hovers() == n)
ht("mode on")
advance(0.3)
check("mode on again: the state now", last() == "2:Mailbox2")
check("no addon error (hover)", #errors == 0)
out(("== %d checks, %d failed"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
]==]

local chunk = assert(loadstring(src:sub(1, cut) .. cases, "=hellotrade_hover_test"))
chunk()
