-- The trade strip's bytes and squares (HelloTrade/Strip.lua, docs/specs/414-strip.md section 8) against
-- the hand-built vectors in tests/vectors/trade/, which the reader's owner checked with its own decoder.
-- Run: lua5.1 tests/hellotrade_strip_test.lua
local results, failed = 0, 0
local function check(name, cond)
  results = results + 1
  if not cond then failed = failed + 1 end
  io.write((cond and "PASS " or "FAIL ") .. name, "\n")
end

-- A small JSON reader: objects, arrays, strings (no escapes but \" and \\), numbers, true, false, null.
local function decode(s)
  local i = 1
  local function ws() i = s:find("[^%s]", i) or #s + 1 end
  local value
  local function str()
    local j, out = i + 1, {}
    while true do
      local c = s:sub(j, j)
      if c == '"' then i = j + 1; return table.concat(out) end
      if c == "\\" then j = j + 1; c = s:sub(j, j) end
      out[#out + 1], j = c, j + 1
    end
  end
  value = function()
    ws()
    local c = s:sub(i, i)
    if c == "{" then
      local t = {}
      i = i + 1; ws()
      if s:sub(i, i) == "}" then i = i + 1; return t end
      while true do
        ws(); local k = str(); ws(); i = i + 1   -- the colon
        t[k] = value(); ws()
        c = s:sub(i, i); i = i + 1
        if c == "}" then return t end
      end
    elseif c == "[" then
      local t = {}
      i = i + 1; ws()
      if s:sub(i, i) == "]" then i = i + 1; return t end
      while true do
        t[#t + 1] = value(); ws()
        c = s:sub(i, i); i = i + 1
        if c == "]" then return t end
      end
    elseif c == '"' then return str()
    elseif s:sub(i, i + 3) == "true" then i = i + 4; return true
    elseif s:sub(i, i + 4) == "false" then i = i + 5; return false
    elseif s:sub(i, i + 3) == "null" then i = i + 4; return nil
    end
    local n = s:match("^-?%d+", i)
    i = i + #n
    return tonumber(n)
  end
  return value()
end

-- Strip.lua as the client loads it, with no client around it: only its pure parts are used here.
HelloTrade = { messages = {}, state = {} }
CreateFrame = function() return { RegisterEvent = function() end, SetScript = function() end } end
dofile("HelloTrade/Strip.lua")
local E = HelloTrade.strip

local function hex(t) local p = {} for i, b in ipairs(t) do p[i] = string.format("%02X", b) end return table.concat(p) end
local function hexs(s) return (s:gsub(".", function(c) return string.format("%02X", c:byte()) end)) end
local function same(a, b)
  if #a ~= #b then return false end
  for i = 1, #a do if a[i] ~= b[i] then return false end end
  return true
end

local RESULTS = { "ok", "over", "money", "busy", "closed", "unsupported", "noanswer", "failed", "wedged", "bad", "off",
  "cancelled", "late", "none", "pending" }
local FIELD = { ["item id"] = "item", quantity = "qty", ["unit price"] = "unit", ["sender kind"] = "sender",
  ["auction id"] = "auction" }   -- section 8's body names -> HelloTrade.messages' fields

local function frameOf(v)
  local h = v.header
  local msgs = {}
  for _, m in ipairs(v.messages) do
    local t = { n = m.number, kind = m["kind name"] }
    for k, x in pairs(m.body) do t[FIELD[k] or k] = x end
    if t.result then t.result = RESULTS[t.result] end
    msgs[#msgs + 1] = E.message(t)
  end
  local chunk
  if v.chunk.index ~= 65535 then
    local items = {}
    for _, it in ipairs(v.chunk.items) do
      local text = it.units .. "," .. it["lowest price"] .. "," .. it["units at the lowest"]
      for _, l in ipairs(it["further levels"]) do text = text .. ";" .. l[1] .. ":" .. l[2] end
      items[#items + 1] = { it.id, E.item(text, it["vendor price"], it["commodity flag"]) }
    end
    local data = E.cut(items, 1e9)
    chunk = { index = v.chunk.index, data = data[1] }
  end
  return E.frame({ session = h.session, seq = h.seq, side = h.side, lines = h.lines, perLine = h["per line"],
    flags = h.flags, money = h.money, bagSlots = h["bag slots"], lastSeq = h["last seq"], lastResult = h["last result"],
    request = h.request, requestAge = h["request age"], mailSeq = h["mail seq"], scanId = h["scan id"], cut = h.cut,
    chunks = h.chunks, messages = msgs, chunk = chunk }), chunk
end

local FILES = { "empty", "empty_6bits", "result", "tail", "scan2", "empty_scan", "big_numbers", "over_reserve",
  "mail_taken", "bad_frame_check", "bad_chunk_check" }
for _, name in ipairs(FILES) do
  local fh = assert(io.open("tests/vectors/trade/" .. name .. ".json"))
  local v = decode(fh:read("*a"))
  fh:close()
  local bytes, chunk = frameOf(v)
  local got, want = hex(bytes), v.frame
  check(name .. ": lines is the area's, ceil(area squares / per line)",
    v.header.lines == math.ceil(v["area squares"] / v["per line"]))
  if chunk then check(name .. ": the chunk's bytes", hexs(chunk.data) == v.chunk.bytes) end
  if name == "bad_frame_check" then
    check(name .. ": the encoder's frame differs from the vector only in the frame check",
      got:sub(1, -5) == want:sub(1, -5) and got:sub(-4) ~= want:sub(-4))
  elseif name == "bad_chunk_check" then
    check(name .. ": the encoder's chunk check is right where the vector's is wrong",
      got:sub(1, -9) == want:sub(1, -9) and got:sub(-8, -5) ~= want:sub(-8, -5))
  else
    check(name .. ": the frame's bytes", got == want)
    if got ~= want then io.write("  got  ", got, "\n  want ", want, "\n") end
  end
  check(name .. ": the data squares' count", #E.squares(bytes, v.bits) == v["data squares"])
  local sq = v["square codes"]
  if sq then
    check(name .. ": the finder, the depth digit, the references and the first data square",
      same(E.FINDER, sq.finder) and sq.depth == (v.bits == 9 and 7 or 5) and same(E.REFERENCES[v.bits], sq.references)
        and E.START[v.bits] == sq["first data square"])
    check(name .. ": the data squares' codes", same(E.squares(bytes, v.bits), sq.data))
  end
end

-- The numbers of section 8.
check("4,000 squares at 9 bits hold 4,465 bytes; at 6 bits 2,945", E.room(4000, 9) == 4465 and E.room(4000, 6) == 2945)
check("the chunk size at 9 bits and 4,000 squares is 4,297 bytes", E.chunkSize(4000, 9) == 4297)

-- The cut: whole items, each chunk's first id from 0, a scan with no items one empty chunk.
do
  local items = {}
  for i = 1, 5 do items[i] = { 1000 + i * 200, E.item("1,10,1", 0, 2) } end   -- 2 + 6 bytes each
  local chunks = E.cut(items, 20)
  local first = { chunks[1]:byte(1, 2) }
  local second = { chunks[2]:byte(1, 2) }
  check("a cut of 5 items of 8 bytes at 20: 3 chunks of whole items", #chunks == 3 and #chunks[1] == 16 and #chunks[3] == 8)
  check("each chunk's first id is from 0", hex(first) == "B009" and hex(second) == "C00C")   -- 1200, 1600 as varints
  check("an item's id after the first is from the one before", chunks[1]:byte(9) == 0xC8 and chunks[1]:byte(10) == 0x01)
  local none = E.cut({}, 20)
  check("no items: one chunk of no bytes", #none == 1 and none[1] == "")
end
check("an entry that is not a depth string gives no item", E.item("x", 0, 2) == nil)
check("a raw event is not a strip message", E.message({ n = 1, kind = "event" }) == nil)
check("a message number wraps at 65536", hexs(E.message({ n = 65537, kind = "result", seq = 1, result = "ok" })):sub(1, 4) == "0001")

io.write(("== %d checks, %d failed\n"):format(results, failed))
os.exit(failed == 0 and 0 or 1)
