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

----------------------------------------------------------------------
-- Format 2 (414-strip section 8, "The owned list"; 414 section 14): the vectors in tests/vectors/trade/format2/,
-- generated by this encoder. `lua5.1 tests/hellotrade_strip_test.lua write` writes them again from CASES below.
-- They are in a folder of their own: the reader reads format 1 only until HelloForever adds format 2 to it.
----------------------------------------------------------------------
local F2 = "tests/vectors/trade/format2/"
local BODY = {   -- 414-strip section 8's body names -> HelloTrade.messages' fields
  ["item id"] = "item", quantity = "qty", ["unit price"] = "unit", ["bag count"] = "bags", ["auction id"] = "auction",
  ["bag count at the call"] = "bagsCall", ["bag count at the end"] = "bagsEnd", ["purse fall"] = "fall",
  ["own calls"] = "own", ["cancel cost"] = "cost" }
local KIND = { [1] = "result", [8] = "deposit", [9] = "posted", [10] = "unposted", [11] = "not done", [12] = "expired", [14] = "hover" }
local ORDER = {   -- each kind's body, in order (414-strip section 8)
  result = { "seq", "result", "units", "total" },
  deposit = { "seq", "item id", "quantity", "unit price", "duration", "deposit", "bag count" },
  posted = { "seq", "item id", "quantity", "unit price", "duration", "result", "auction id", "bag count at the call",
    "bag count at the end", "purse fall", "sends", "own calls" },
  unposted = { "seq", "auction id", "result", "cancel cost", "purse fall", "sends", "own calls" },
  ["not done"] = { "seq", "verb", "id", "why", "error" },
  expired = { "seq", "auction id" },
  hover = { "seq", "what", "text" },   -- the text: its byte count, then each byte as a varint
}
local HEAD = { { "format", 1 }, { "session", 2 }, { "seq", 2 }, { "side", 1 }, { "lines", 1 }, { "per line", 2 },
  { "flags", 1 }, { "money", 6 }, { "bag slots", 1 }, { "last seq", 2 }, { "last result", 1 }, { "request", 1 },
  { "request age", 1 }, { "mail seq", 2 }, { "scan id", 4 }, { "cut", 1 }, { "chunks", 2 }, { "list id", 4 },
  { "list chunks", 2 } }
local LISTHEAD = { "seq", "full", "count", "missing", "check of", "sends", "own calls", "item", "bag count" }
local AUCTION = { "auction id", "item id", "quantity", "price", "time left", "status" }

local function header(t)   -- the common header, with the case's own values over it
  local h = { format = 2, session = 4711, seq = 9, side = 2, lines = 5, ["per line"] = 960, flags = 3, money = 123406,
    ["bag slots"] = 12, ["last seq"] = 0, ["last result"] = 0, request = 0, ["request age"] = 0, ["mail seq"] = 0,
    ["scan id"] = 0, cut = 0, chunks = 0, ["list id"] = 0, ["list chunks"] = 0 }
  for k, v in pairs(t) do h[k] = v end
  return h
end
local function owned(t)   -- an owned list as the vector names it -> HelloTrade.state.owned
  local o = { seq = t.seq, full = t.full == 1, count = t.count, missing = t.missing, checkOf = t["check of"],
    sends = t.sends, own = t["own calls"], item = t.item, bags = t["bag count"], rows = {} }
  for _, a in ipairs(t.auctions) do
    o.rows[#o.rows + 1] = { auction = a["auction id"], item = a["item id"], qty = a.quantity, price = a.price,
      left = a["time left"], status = a.status }
  end
  return o
end
local SCANITEM = { { 2589, "40,25,20;30:20", 13, 1 }, { 2592, "12,110,12", 33, 1 } }
local LIST = { seq = 21, full = 1, count = 2, missing = 0, ["check of"] = 17, sends = 2, ["own calls"] = 2, item = 2589,
  ["bag count"] = 20, auctions = {
    { ["auction id"] = 1234567, ["item id"] = 2589, quantity = 20, price = 2000, ["time left"] = 3, status = 0 },
    { ["auction id"] = 1234570, ["item id"] = 2592, quantity = 5, price = 550, ["time left"] = 255, status = 1 } } }

-- The cases: what each frame holds (the generator's input, and the test's).
local CASES = {
  { file = "scan_chunk", name = "format 2: a scan chunk (stream 0), no owned list yet",
    about = "Scan id 1796000000, cut 1, one chunk (index 0) of two items; list id 0 and list chunks 0: no snapshot yet. The chunk's stream byte (0) is inside its check.",
    header = header({ ["scan id"] = 1796000000, cut = 1, chunks = 1 }), messages = {},
    chunk = { stream = 0, index = 0, ["scan items"] = SCANITEM },
    expect = "accepted: the header and the scan chunk; no owned list" },
  { file = "owned_full", name = "format 2: the owned list's chunk 0, a full list of two auctions",
    about = "List id 3 in one chunk: the head (seq 21, the `owned 2589` that made it; full; count 2; missing 0; check of 17, the last post's seq; sends 2; own calls 2; item 2589 and its bag count 20), then two auctions; the second's time left is nil (255) and it is sold (status 1).",
    header = header({ ["list id"] = 3, ["list chunks"] = 1 }), messages = {},
    chunk = { stream = 1, index = 0, ["chunk size"] = 4290, ["owned list"] = LIST },
    expect = "accepted: the header and the owned list's chunk 0; list id 3 complete" },
  { file = "owned_later_chunk", name = "format 2: the owned list's chunk 1 (no head)",
    about = "List id 4 of three auctions cut at 30 bytes a chunk (a small size, to make two chunks): chunk 0 holds the head and the first auction, chunk 1 (this frame) the other two, whole. Only chunk 0 has the head.",
    header = header({ ["list id"] = 4, ["list chunks"] = 2 }), messages = {},
    chunk = { stream = 1, index = 1, ["chunk size"] = 30, ["owned list"] = { seq = 0, full = 1, count = 3, missing = 0,
      ["check of"] = 0, sends = 0, ["own calls"] = 0, item = 0, ["bag count"] = 0, auctions = {
        { ["auction id"] = 1234567, ["item id"] = 2589, quantity = 20, price = 2000, ["time left"] = 3, status = 0 },
        { ["auction id"] = 1234570, ["item id"] = 2592, quantity = 5, price = 550, ["time left"] = 2, status = 0 },
        { ["auction id"] = 1234571, ["item id"] = 2592, quantity = 1, price = 600, ["time left"] = 1, status = 0 } } } },
    expect = "accepted: the header and the owned list's chunk 1 of 2; the list is complete once chunk 0 is read too" },
  { file = "owned_empty", name = "format 2: an empty owned list (a passive update)",
    about = "List id 1: the head alone (seq 0, a passive update; full; count 0): a complete empty list.",
    header = header({ ["list id"] = 1, ["list chunks"] = 1 }), messages = {},
    chunk = { stream = 1, index = 0, ["chunk size"] = 4290, ["owned list"] = { seq = 0, full = 1, count = 0, missing = 0,
      ["check of"] = 0, sends = 0, ["own calls"] = 0, item = 0, ["bag count"] = 0, auctions = {} } },
    expect = "accepted: list id 1, complete and empty" },
  { file = "owned_missing", name = "format 2: an owned list with rows left out",
    about = "List id 2: one auction in the list and 3 rows left out (a nil row, an id above 2^32 - 1, a price above 2^48 - 1), so full is 0. The auction's price is 2^48 - 1, the largest kept.",
    header = header({ ["list id"] = 2, ["list chunks"] = 1 }), messages = {},
    chunk = { stream = 1, index = 0, ["chunk size"] = 4290, ["owned list"] = { seq = 0, full = 0, count = 1, missing = 3,
      ["check of"] = 0, sends = 0, ["own calls"] = 0, item = 0, ["bag count"] = 0, auctions = {
        { ["auction id"] = 4294967295, ["item id"] = 2589, quantity = 1, price = 281474976710655, ["time left"] = 0,
          status = 0 } } } },
    expect = "accepted: list id 2 complete with full 0 and missing 3" },
  { file = "hover_message", name = "format 2: a hover message (414 section 15.3), text with a 3-byte character",
    about = "No request in flight. One hover message: seq 0, what 2 (a world object), the text \"\228\184\173b\" (U+4E2D then b): its byte count 4, then each byte as a varint, so 228, 184 and 173 take two bytes each. A reader passes kind 14's values on as they are: seq, what, the byte count, then the bytes.",
    header = header({}),
    messages = { { number = 50, kind = 14, body = { seq = 0, what = 2, text = "\228\184\173b" } } },
    expect = "accepted: the header and the message; no chunk" },
  { file = "no_chunk_tail", name = "format 2: no chunk (the tail), a post refused for a confirmation",
    about = "The header-only tail (flags 128 + 2) with list id 3 known but no chunk (stream 0, index 65535, length 0, no check). Messages of a post whose call returned true (414 section 14.3: the client asks for a confirmation): not done (verb 1, item 2589, why 4), posted (result 16 refused, auction 0, bags 20 at the call and at the end, sends 1, own calls 1) and the result 16 refused.",
    header = header({ flags = 130, ["last seq"] = 22, ["last result"] = 16, ["list id"] = 3, ["list chunks"] = 1 }),
    messages = {
      { number = 40, kind = 11, body = { seq = 22, verb = 1, id = 2589, why = 4, error = 0 } },
      { number = 41, kind = 9, body = { seq = 22, ["item id"] = 2589, quantity = 2, ["unit price"] = 1500, duration = 3,
        result = 16, ["auction id"] = 0, ["bag count at the call"] = 20, ["bag count at the end"] = 20,
        ["purse fall"] = 0, sends = 1, ["own calls"] = 1 } },
      { number = 42, kind = 1, body = { seq = 22, result = 16, units = 0, total = 0 } } },
    expect = "accepted: the header and every message; no chunk" },
  { file = "post_messages", name = "format 2: a post's messages (deposit, posted ok)",
    about = "Post seq 21: 2 units of item 2589 at 1,500 copper a unit, duration 3; its deposit 60 copper with 20 in the bags; posted ok as auction 1234567, 18 in the bags at the end, the purse 60 lower, sends 1, own calls 1; then the result ok (units and total 0: not a buy).",
    header = header({ ["last seq"] = 21, ["last result"] = 1 }),
    messages = {
      { number = 30, kind = 8, body = { seq = 21, ["item id"] = 2589, quantity = 2, ["unit price"] = 1500, duration = 3,
        deposit = 60, ["bag count"] = 20 } },
      { number = 31, kind = 9, body = { seq = 21, ["item id"] = 2589, quantity = 2, ["unit price"] = 1500, duration = 3,
        result = 1, ["auction id"] = 1234567, ["bag count at the call"] = 20, ["bag count at the end"] = 18,
        ["purse fall"] = 60, sends = 1, ["own calls"] = 1 } },
      { number = 32, kind = 1, body = { seq = 21, result = 1, units = 0, total = 0 } } },
    expect = "accepted: the header and every message; no chunk" },
  { file = "unpost_messages", name = "format 2: an unpost failed; an expiry",
    about = "No request in flight (the unpost ended on its error). The server's error to unpost seq 23 of auction 1234570: not done (verb 2, why 8, error 1: AuctionHouseError 0 NotEnoughMoney, + 1), unposted (result 8 failed, cancel cost 0, purse fall 0, sends 2, own calls 1), the result failed; and an expiry of auction 1234567 (seq 0).",
    header = header({ ["last seq"] = 23, ["last result"] = 8 }),
    messages = {
      { number = 50, kind = 11, body = { seq = 23, verb = 2, id = 1234570, why = 8, error = 1 } },
      { number = 51, kind = 10, body = { seq = 23, ["auction id"] = 1234570, result = 8, ["cancel cost"] = 0,
        ["purse fall"] = 0, sends = 2, ["own calls"] = 1 } },
      { number = 52, kind = 1, body = { seq = 23, result = 8, units = 0, total = 0 } },
      { number = 53, kind = 12, body = { seq = 0, ["auction id"] = 1234567 } } },
    expect = "accepted: the header and every message; no chunk" },
  { file = "stream_2", name = "format 2: a chunk of stream 2 (not known)",
    about = "A chunk with stream byte 2 (index 0, 5 bytes, its check right) and one message. A reader drops the chunk of a stream it does not know and keeps the header and the message.",
    header = header({ ["last seq"] = 7, ["last result"] = 1 }),
    messages = { { number = 1, kind = 1, body = { seq = 7, result = 1, units = 0, total = 0 } } },
    chunk = { stream = 2, index = 0, bytes = "0102030405" },
    expect = "accepted: the header and the message; the chunk dropped (stream 2 is not known)" },
  { file = "bad_chunk_check", name = "format 2: the owned list's chunk with a wrong check",
    about = "owned_full's frame with one message, the chunk check's first byte one more than right; the frame check is right over these bytes.",
    header = header({ ["list id"] = 3, ["list chunks"] = 1, ["last seq"] = 7, ["last result"] = 1 }),
    messages = { { number = 1, kind = 1, body = { seq = 7, result = 1, units = 0, total = 0 } } },
    chunk = { stream = 1, index = 0, ["chunk size"] = 4290, ["owned list"] = LIST }, wrong = true,
    expect = "accepted: the header and the message; the chunk dropped (its check is wrong) and comes round again" },
  { file = "bad_frame_check", name = "format 2: a wrong frame check",
    about = "post_messages's frame with the frame check's first byte one more than right.",
    header = header({ ["last seq"] = 21, ["last result"] = 1, ["list id"] = 3, ["list chunks"] = 1 }),
    messages = { { number = 32, kind = 1, body = { seq = 21, result = 1, units = 0, total = 0 } } },
    chunk = { stream = 1, index = 0, ["chunk size"] = 4290, ["owned list"] = LIST }, wrongFrame = true,
    expect = "refused whole: the frame check is wrong (nothing of it is read)" },
}
local FIVE = { seq = 0, full = 1, count = 5, missing = 0, ["check of"] = 0, sends = 0, ["own calls"] = 0, item = 0,
  ["bag count"] = 0, auctions = {} }
for i = 1, 5 do
  FIVE.auctions[i] = { ["auction id"] = 1234566 + i, ["item id"] = 2589, quantity = i, price = 1000 + i,
    ["time left"] = 2, status = 0 }
end
CASES[#CASES + 1] = { file = "sequence_new_list", name = "format 2: a later chunk first, then chunk 0, then a new list id",
  about = "List id 5 of five auctions cut at 30 bytes a chunk: 3 chunks (the head and one auction; three auctions; one). Frame 1 carries its chunk 2, frame 2 its chunk 0; frame 3's header names list id 6 (one chunk, an empty list) before list 5 is whole (chunk 1 never came).",
  sequence = {
    { name = "frame 1: list 5, chunk 2 first", about = "Any index may be the first one seen.",
      header = header({ ["list id"] = 5, ["list chunks"] = 3 }), messages = {},
      chunk = { stream = 1, index = 2, ["chunk size"] = 30, ["owned list"] = FIVE },
      expect = "accepted: chunk 2 of list 5 held; the list is not whole" },
    { name = "frame 2: list 5, chunk 0", about = "The head and the first auction; chunk 1 is still missing.",
      header = header({ seq = 10, ["list id"] = 5, ["list chunks"] = 3 }), messages = {},
      chunk = { stream = 1, index = 0, ["chunk size"] = 30, ["owned list"] = FIVE },
      expect = "accepted: chunks 0 and 2 of list 5 held; the list is not whole" },
    { name = "frame 3: a new list id", about = "List id 6, one chunk: an empty list.",
      header = header({ seq = 11, ["list id"] = 6, ["list chunks"] = 1 }), messages = {},
      chunk = { stream = 1, index = 0, ["chunk size"] = 4290, ["owned list"] = { seq = 0, full = 1, count = 0,
        missing = 0, ["check of"] = 0, sends = 0, ["own calls"] = 0, item = 0, ["bag count"] = 0, auctions = {} } },
      expect = "accepted: list 5 dropped before this chunk is taken (never published); list 6 whole and empty" } },
  expect = "list 5 is never published; list 6 is" }

local RES = { "ok", "over", "money", "busy", "closed", "unsupported", "noanswer", "failed", "wedged", "bad", "off",
  "cancelled", "late", "none", "pending", "refused" }
local function unhex(s) return (s:gsub("..", function(h) return string.char(tonumber(h, 16)) end)) end

-- A case (or a vector read back) -> the frame's bytes, the chunk's data and the messages' bytes, by the encoder.
local function build2(v)
  local h, msgs, mb = v.header, {}, {}
  for _, m in ipairs(v.messages) do
    local t = { n = m.number, kind = KIND[m.kind] }
    for k, x in pairs(m.body) do t[BODY[k] or k] = x end
    if t.result then t.result = RES[t.result] end
    mb[#mb + 1] = E.message(t)
    msgs[#msgs + 1] = mb[#mb]
  end
  local chunk, c = nil, v.chunk
  if c and c.index ~= 65535 then
    local data
    if c["scan items"] then
      local items = {}
      for _, it in ipairs(c["scan items"]) do items[#items + 1] = { it[1], E.item(it[2], it[3], it[4]) } end
      data = E.cut(items, 1e9)[1]
    elseif c["owned list"] then
      data = E.ownedChunks(owned(c["owned list"]), c["chunk size"])[c.index + 1]
    else
      data = unhex(c.bytes)
    end
    chunk = { stream = c.stream, index = c.index, data = data }
  end
  local bytes = E.frame({ format = 2, session = h.session, seq = h.seq, side = h.side, lines = h.lines,
    perLine = h["per line"], flags = h.flags, money = h.money, bagSlots = h["bag slots"], lastSeq = h["last seq"],
    lastResult = h["last result"], request = h.request, requestAge = h["request age"], mailSeq = h["mail seq"],
    scanId = h["scan id"], cut = h.cut, chunks = h.chunks, listId = h["list id"], listChunks = h["list chunks"],
    messages = msgs, chunk = chunk })
  return bytes, chunk, mb
end

-- A format 2 frame walked field by field (an independent reading of the bytes): { name, hex } pairs, and whether the
-- walk ended exactly at the frame's end.
local function walk(b)
  local out, p = {}, 1
  local function take(name, n)
    local hx, v = {}, 0
    for i = p, p + n - 1 do hx[#hx + 1] = string.format("%02X", b[i]); v = v * 256 + b[i] end
    out[#out + 1] = { name, table.concat(hx) }
    p = p + n
    return v
  end
  for _, f in ipairs(HEAD) do take(f[1], f[2]) end
  for i = 1, take("messages", 1) do
    local m = "message " .. i .. ": "
    take(m .. "number", 2); take(m .. "kind", 1); take(m .. "body", take(m .. "length", 1))
  end
  take("chunk: stream", 1)
  local index, length = take("chunk: index", 2), take("chunk: length", 2)
  if index ~= 65535 then take("chunk: bytes", length); take("chunk: check", 2) end
  take("check", 2)
  return out, p - 1 == #b
end

-- The owned list's bytes read back (an independent reader): the head (chunk 0 only), then the auctions.
local function readList(s, head)
  local b, p = { s:byte(1, -1) }, 1
  local function u(n) local v = 0 for _ = 1, n do v = v * 256 + b[p]; p = p + 1 end return v end
  local function var() local v, m = 0, 1 repeat local x = b[p]; p = p + 1; v = v + x % 128 * m; m = m * 128 until x < 128 return v end
  local r = { auctions = {} }
  if head then
    r.seq, r.full, r.count, r.missing, r["check of"], r.sends, r["own calls"] = u(2), u(1), u(2), u(2), u(2), u(1), u(1)
    r.item, r["bag count"] = var(), var()
  end
  while p <= #b do
    local a = {}
    for _, k in ipairs(AUCTION) do a[k] = var() end
    r.auctions[#r.auctions + 1] = a
  end
  return r
end

-- JSON out, keys in the order given.
local function jstr(s) return '"' .. tostring(s):gsub('[\\"]', "\\%0") .. '"' end
local function J(v, ind)
  ind = ind or ""
  local i2 = ind .. "  "
  if type(v) == "number" then return string.format("%.0f", v) end   -- whole numbers, never 2.8e+14
  if type(v) ~= "table" then return type(v) == "string" and jstr(v) or tostring(v) end
  if v.__keys then
    local p = {}
    for _, k in ipairs(v.__keys) do if v[k] ~= nil then p[#p + 1] = i2 .. jstr(k) .. ": " .. J(v[k], i2) end end
    return #p == 0 and "{}" or "{\n" .. table.concat(p, ",\n") .. "\n" .. ind .. "}"
  end
  local flat = true
  for _, x in ipairs(v) do if type(x) == "table" then flat = false end end
  if flat then
    local p = {}
    for i, x in ipairs(v) do p[i] = J(x) end
    return "[" .. table.concat(p, ", ") .. "]"
  end
  local p = {}
  for i, x in ipairs(v) do p[i] = i2 .. J(x, i2) end
  return #p == 0 and "[]" or "[\n" .. table.concat(p, ",\n") .. "\n" .. ind .. "]"
end
local function obj(keys, t) t.__keys = keys; return t end

local function frameVector(c)   -- a case -> the vector's object
  local bytes, chunk, mb = build2(c)
  if c.wrong then   -- the chunk check's first byte one more, the frame check right over the bytes
    local at = #bytes - 3
    bytes[at] = (bytes[at] + 1) % 256
    local s1, s2 = E.check(bytes, 1, #bytes - 2)
    bytes[#bytes - 1], bytes[#bytes] = s1, s2
  elseif c.wrongFrame then   -- the frame check's first byte one more
    bytes[#bytes - 1] = (bytes[#bytes - 1] + 1) % 256
  end
  local fields = walk(bytes)
  local h = c.header
  local hk = {}
  for i, f in ipairs(HEAD) do hk[i] = f[1] end
  hk[#hk + 1] = "messages"
  local head = obj(hk, {})
  for _, k in ipairs(hk) do head[k] = h[k] end
  head.messages = #c.messages
  local msgs = {}
  for i, m in ipairs(c.messages) do
    local kind = KIND[m.kind]
    local body = obj(ORDER[kind], {})
    for k, x in pairs(m.body) do body[k] = x end
    msgs[i] = obj({ "number", "kind", "kind name", "length", "body", "body bytes" }, { number = m.number, kind = m.kind,
      ["kind name"] = kind, length = mb[i]:byte(4), body = body, ["body bytes"] = hexs(mb[i]:sub(5)) })
  end
  local ch
  if chunk then
    local check
    for _, f in ipairs(fields) do if f[1] == "chunk: check" then check = f[2] end end
    ch = obj({ "stream", "index", "length", "chunk size", "scan items", "owned list", "bytes", "check" },
      { stream = chunk.stream, index = chunk.index, length = #chunk.data, ["chunk size"] = c.chunk["chunk size"],
        bytes = hexs(chunk.data), check = check })
    if c.chunk["scan items"] then
      ch["scan items"] = {}
      for i, it in ipairs(c.chunk["scan items"]) do
        ch["scan items"][i] = { it[1], it[2], it[3], it[4] }
      end
    end
    local l = c.chunk["owned list"]
    if l then
      local auctions = {}
      for i, a in ipairs(l.auctions) do auctions[i] = obj(AUCTION, a) end
      local lk = {}
      for i, k in ipairs(LISTHEAD) do lk[i] = k end
      lk[#lk + 1] = "auctions"
      local ol = obj(lk, {})
      for _, k in ipairs(lk) do ol[k] = l[k] end
      ol.auctions = auctions
      ch["owned list"] = ol
    end
  else
    ch = obj({ "stream", "index", "length", "check" }, { stream = 0, index = 65535, length = 0, check = "none" })
  end
  local fl = {}
  for i, f in ipairs(fields) do fl[i] = { f[1], f[2] } end
  return obj({ "name", "about", "bits", "side", "per line", "area squares", "header", "messages", "chunk", "fields",
    "frame", "frame length", "squares in the area", "data squares", "expect" },
    { name = c.name, about = c.about, bits = 9, side = 2, ["per line"] = 960, ["area squares"] = 4000, header = head,
      messages = msgs, chunk = ch, fields = fl, frame = hex(bytes), ["frame length"] = #bytes,
      ["squares in the area"] = 4000, ["data squares"] = #E.squares(bytes, 9), expect = c.expect })
end
local function vector(c)   -- a case -> the vector's JSON text; a sequence: its frames in order
  if not c.sequence then return J(frameVector(c)) .. "\n" end
  local frames = {}
  for i, x in ipairs(c.sequence) do frames[i] = frameVector(x) end
  return J(obj({ "name", "about", "frames", "expect" }, { name = c.name, about = c.about, frames = frames,
    expect = c.expect })) .. "\n"
end

if arg and arg[1] == "write" then
  for _, c in ipairs(CASES) do
    local fh = assert(io.open(F2 .. c.file .. ".json", "w"))
    fh:write(vector(c))
    fh:close()
  end
  io.write("wrote ", #CASES, " vectors to ", F2, "\n")
  os.exit(0)
end

local function checkFrame(name, c, v)   -- one frame's vector (v) against its case (c)
  do
    local bytes, chunk = build2(v)   -- from the vector's own inputs
    local got, want = hex(bytes), v.frame
    if c.wrongFrame then
      check("format 2 " .. name .. ": the encoder differs only in the frame check",
        got:sub(1, -5) == want:sub(1, -5) and got:sub(-4, -3) ~= want:sub(-4, -3))
    elseif c.wrong then
      check("format 2 " .. name .. ": the encoder differs only in the chunk check (and so the frame check)",
        got:sub(1, -9) == want:sub(1, -9) and got:sub(-8, -7) ~= want:sub(-8, -7) and got:sub(-6, -5) == want:sub(-6, -5))
    else
      check("format 2 " .. name .. ": the frame from the vector's inputs", got == want)
    end
    local wb = {}
    for i = 1, #want, 2 do wb[#wb + 1] = tonumber(want:sub(i, i + 1), 16) end
    local fields, whole = walk(wb)
    local same2 = whole and #fields == #v.fields
    for i, f in ipairs(fields) do same2 = same2 and v.fields[i][1] == f[1] and v.fields[i][2] == f[2] end
    check("format 2 " .. name .. ": the frame walks field by field to its end, as the vector lists", same2)
    local s1, s2 = E.check(wb, 1, #wb - 2)
    check("format 2 " .. name .. ": the frame check is " .. (c.wrongFrame and "wrong" or "right"),
      (s1 == wb[#wb - 1] and s2 == wb[#wb]) == not c.wrongFrame)
    local fixed = 0
    for i = 1, 20 do fixed = fixed + #fields[i][2] / 2 end
    check("format 2 " .. name .. ": the fixed header is 38 bytes (37, then the message count)",
      fixed == 38 and fields[20][1] == "messages" and fields[19][1] == "list chunks")
    if chunk then
      local at = #wb - 2 - 2 - #chunk.data - 4   -- the stream byte
      local c1, c2 = E.check(wb, at, #wb - 4)
      check("format 2 " .. name .. ": the chunk check over its stream, index, length and bytes is " ..
        (c.wrong and "wrong" or "right"), (c1 == wb[#wb - 3] and c2 == wb[#wb - 2]) == not c.wrong)
      local l = v.chunk["owned list"]
      if l then
        local r = readList(chunk.data, v.chunk.index == 0)
        local all = E.ownedChunks(owned(l), v.chunk["chunk size"])
        local ok = #all == v.header["list chunks"]
        if v.chunk.index == 0 then
          for _, k in ipairs(LISTHEAD) do ok = ok and r[k] == l[k] end
        end
        local first = 0   -- the auctions in the chunks before this one
        for i = 1, v.chunk.index do first = first + #readList(all[i], i == 1).auctions end
        for i, a in ipairs(r.auctions) do
          for _, k in ipairs(AUCTION) do ok = ok and a[k] == l.auctions[first + i][k] end
        end
        check("format 2 " .. name .. ": the owned list's chunk reads back (head on chunk 0, whole auctions)", ok)
      end
    end
  end
end
for _, c in ipairs(CASES) do
  local fh = io.open(F2 .. c.file .. ".json")
  local text = fh and fh:read("*a")
  if fh then fh:close() end
  check("format 2 " .. c.file .. ": the vector is as this encoder writes it", text == vector(c))
  local v = text and decode(text)
  if v and c.sequence then
    for i, x in ipairs(c.sequence) do checkFrame(c.file .. " frame " .. i, x, v.frames[i]) end
  elseif v then
    checkFrame(c.file, c, v)
  end
end
check("format 2: the chunk size is 4,290 bytes at 9 bits and 4,000 squares, 520 at 6 bits and 1,000",
  E.chunkSize(4000, 9, 2) == 4290 and E.chunkSize(1000, 6, 2) == 520)
do   -- the cut: whole auctions, the head on chunk 0 only; an empty list is the head alone
  local o = owned(LIST)
  local one = E.ownedChunks(o, 4290)
  local rows = o.rows
  o.rows = {}
  local head = E.ownedChunks(o, 4290)
  o.rows = rows
  check("format 2: the head is 14 bytes here (11 fixed, item 2589 in 2, bag count in 1); one chunk for two auctions",
    #head == 1 and #head[1] == 14 and #one == 1 and #readList(one[1], true).auctions == 2)
  local cut = E.ownedChunks(o, 15)
  check("format 2: a list cut at 15 bytes: chunk 0 the head alone, then one auction a chunk",
    #cut == 3 and #readList(cut[1], true).auctions == 0 and #readList(cut[2], false).auctions == 1)
  o.count, o.missing, o.sends, o.own = 70000, 70000, 300, 256
  local r = readList(E.ownedChunks(o, 4290)[1], true)
  check("format 2: count and missing stop at 65535, sends and own calls at 255",
    r.count == 65535 and r.missing == 65535 and r.sends == 255 and r["own calls"] == 255)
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
