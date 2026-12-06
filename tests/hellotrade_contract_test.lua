-- docs/specs/414-contract.tsv and 414-limits.tsv against the code (docs/specs/414-contract.md).
-- The table is the contract a reader maps; this test fails when the code and the table drift apart:
-- a why the code can send that the table lacks, a why in the table the code never sends, a result or message kind
-- the strip does not have, a limit whose value differs from the code's constant.
-- Run: lua5.1 tests/hellotrade_contract_test.lua (from the repository root).

local fails, checks = 0, 0
local function check(ok, msg)
    checks = checks + 1
    if not ok then fails = fails + 1; print("FAIL " .. msg) end
end

local function read(path)
    local f = assert(io.open(path, "rb"), "cannot open " .. path)
    local s = f:read("*a"); f:close()
    return s
end

local function tsv(path, width)
    local rows, header = {}, nil
    for line in read(path):gmatch("([^\n]*)\n") do
        local cells = {}
        for cell in (line .. "\t"):gmatch("([^\t]*)\t") do cells[#cells + 1] = cell end
        if not header then header = cells
        else
            check(#cells == width, ("%s: %d cells, not %d: %s"):format(path, #cells, width, line:sub(1, 60)))
            rows[#rows + 1] = cells
        end
    end
    return header, rows
end

local code = read("HelloTrade/HelloTrade.lua")
local strip = read("HelloTrade/Strip.lua")

-- The strip's result codes and message kinds (Strip.lua: RESULT, KINDS).
local RESULT = {}
for name, n in strip:match("local RESULT = (%b{})"):gmatch("(%w+) = (%d+)") do RESULT[name] = tonumber(n) end
local KIND = {}
for n in strip:gmatch('{ (%d+), "seq"') do KIND[tonumber(n)] = true end
check(RESULT.ok == 1 and RESULT.refused == 16, "Strip.lua's RESULT map read")
check(KIND[1] and KIND[11] and KIND[21], "Strip.lua's KINDS read")

-- 1. The contract table's form.
local COLS = "verb verb_code result result_code why message_kind purse bags inbox auctions owned maybe_done resend section meaning"
local header, rows = tsv("docs/specs/414-contract.tsv", 15)
check(table.concat(header, " ") == COLS, "414-contract.tsv: the header is " .. COLS)
local STATE = { none = true, may = true, ["may+"] = true, ["may-"] = true, yes = true, ["yes+"] = true, ["yes-"] = true }
local inTable = { [7] = {}, [11] = {} }   -- kind -> why -> true
local verbWhy = { [7] = {}, [11] = {} }   -- kind -> "verb why" -> true (kind 11 by verb code, kind 7 by verb name)
local keys = {}                           -- the reader's key: verb, result, why and the required kinds
for _, r in ipairs(rows) do
    local verb, vcode, result, rcode, why, kinds = r[1], r[2], r[3], r[4], r[5], r[6]
    local where = verb .. " " .. result .. " " .. why
    if result == "*" or result == "(recorded)" then
        check(rcode == "-" or rcode == "1-16", where .. ": a group row has no single result code")
    else
        check(RESULT[result] ~= nil and tostring(RESULT[result]) == rcode, where .. ": result code " .. rcode)
    end
    check(vcode == "-" or tonumber(vcode), where .. ": verb code " .. vcode)
    check(why == "-" or tonumber(why), where .. ": why " .. why)
    local has = {}
    local required = {}
    for k in kinds:gmatch("[^+]+") do
        local n = tonumber((k:gsub("%?$", "")))
        check(n and KIND[n], where .. ": message kind " .. k)
        if n then has[n] = true end
        if not k:find("?", 1, true) then required[#required + 1] = k end
    end
    -- rows a reader cannot tell apart (the same verb, result, why and required messages) are one row
    local key = table.concat({ verb, result, why, table.concat(required, "+") }, " ")
    check(not keys[key], "two rows with the reader's key " .. key)
    keys[key] = true
    for i = 7, 11 do check(STATE[r[i]], where .. ": state cell " .. r[i]) end
    check(r[12] == "y" or r[12] == "n", where .. ": maybe_done " .. r[12])
    check(r[13] == "y" or r[13] == "n", where .. ": resend " .. r[13])
    check(#r[15] > 0 and #r[15] <= 120, where .. ": meaning of 1 to 120 characters")
    -- a row whose state may have changed is not sent again before a state read (sections 6, 8, 14.5, 15.19)
    local moved = false
    for i = 7, 11 do if r[i] ~= "none" then moved = true end end
    if moved then check(r[13] == "n", where .. ": state may have changed, so resend is n") end
    local n = tonumber(why)
    if n then
        check(has[7] or has[11], where .. ": a why is carried by kind 7 or 11")
        if has[7] then inTable[7][n] = true; verbWhy[7][verb .. " " .. n] = true end
        if has[11] then inTable[11][n] = true; verbWhy[11][vcode .. " " .. n] = true end
    end
end

-- 2. The whys the code can send, by verb, both ways.
-- Kind 11 `not done`: a literal notDone(seq, VERB, id, WHY); failedWith(VERB, ...) is why 8; stopped(c, VERB, ...)
-- (bag 4, empty 7, send 8, vendor 9) sends c.stop: a STOP value, stopCode's 23, or a literal `c.stop = N`; the
-- STOPPED map below places each under its verbs.
-- Kind 7 `refused`: refuse(seq, id, count, WHY) inside a verb's function (that verb), and a `kind = "refused"`
-- message posted outside the verbs (sell's own: the sale's proof, the ticker's checks, the vendor's error).
local inCode = { [7] = {}, [11] = {} }
local exact = { [7] = {}, [11] = {} }    -- "verb why" pairs the code can send
local function add(kind, v, w)
    inCode[kind][tonumber(w)] = true
    exact[kind][v .. " " .. w] = true
end
for v, w in code:gmatch("notDone%([^,]+,%s*(%d+),%s*[^,]+,%s*(%d+)") do add(11, v, w) end
for v in code:gmatch("failedWith%((%d+),") do add(11, v, "8") end
check(code:find("notDone%(cmd%.seq, verb, id, 8, err%)"), "HelloTrade.lua: failedWith sends why 8")
local stops = { 23 }
check(code:find("and 23 or STOP%[why%]"), "HelloTrade.lua: stopCode sends 23 when the client raised")
for w in code:match("local STOP = (%b{})"):gmatch("= (%d+)") do stops[#stops + 1] = tonumber(w) end
for line in code:gmatch("[^\n]*c%.stop = [^\n]*") do
    for w in line:gmatch("(%d+)") do stops[#stops + 1] = tonumber(w) end
end
-- Which stop codes each stopped verb can send, as read from its code (bag 4, empty 7, send 8, vendor 9). The code's
-- stop codes must be this map's, so a new code fails until a person puts it under its verbs here and in the table.
local STOPPED = { ["4"] = { 22, 23, 24, 25, 26 }, ["7"] = { 14, 22, 23, 24, 25 },
    ["8"] = { 14, 23, 24, 25, 32, 34 }, ["9"] = { 23, 25 } }
check(code:find("stopped%(c, 4,") and code:find("stopped%(c, 7,") and
    code:find('stopped%(c, c%.verb == "send" and 8 or 9,'), "HelloTrade.lua: stopped() for bag, empty, send and vendor")
local mapped, coded = {}, {}
for v, ws in pairs(STOPPED) do for _, w in ipairs(ws) do mapped[w] = true; add(11, v, w) end end
for _, w in ipairs(stops) do coded[w] = true end
for w in pairs(coded) do check(mapped[w], "stop code " .. w .. ": the code sets it; STOPPED does not place it") end
for w in pairs(mapped) do check(coded[w], "stop code " .. w .. ": in STOPPED; the code never sets it") end
-- every way to send a why is one of the forms read above
local function count(pat) local n = 0; for _ in code:gmatch(pat) do n = n + 1 end; return n end
local literal = count("notDone%([^,]+,%s*%d+,%s*[^,]+,%s*%d+")
check(count("notDone%(") == literal + 2, "HelloTrade.lua: a notDone call that is not literal (only its definition and failedWith may be)")
check(count('kind = "not done"') == 2, "HelloTrade.lua: a not done message posted outside notDone and stopped")
check(count("refuse%(") == count("refuse%([^,]+,[^,]+,[^,]+,%s*%d+%)") + 1, "HelloTrade.lua: a refuse call with a why that is not literal")
check(count('kind = "refused"') == count('kind = "refused",[^}]-why = %d+') + 1,
    "HelloTrade.lua: a refused message whose why is not literal (only refuse's own may be)")
-- ACCEPTED limit (#616): STOPPED places each stop code under its verbs by hand; the test checks the set of codes, not
-- which verb sets which, so a code moved from one stopped verb to another is not caught.
-- kind 7: the verb whose function holds the call
local verbAt = {}
for pos, name in code:gmatch("()\n    (%l+) = function%(") do verbAt[#verbAt + 1] = { pos, name } end
local first, last = code:find("\nlocal VERBS = {", 1, true), code:find("\nSLASH_HELLOTRADE1", 1, true)
local function verbOf(pos)
    if pos < first or pos > last then return nil end
    local name
    for _, v in ipairs(verbAt) do if v[1] < pos then name = v[2] end end
    return name
end
for pos, w in code:gmatch("()refuse%([^,]+,[^,]+,[^,]+,%s*(%d+)%)") do
    local v = verbOf(pos)
    check(v, "HelloTrade.lua: refuse(..., " .. w .. ") outside a verb")
    if v then add(7, v, w) end
end
for pos, w in code:gmatch('()kind = "refused",[^}]-why = (%d+)') do
    check(not verbOf(pos), "HelloTrade.lua: a refused message inside a verb's function: give it a rule here")
    add(7, "sell", w)
end
for kind = 7, 11, 4 do
    for w in pairs(inCode[kind]) do
        check(inTable[kind][w], ("kind %d why %d: the code sends it; the table lacks it"):format(kind, w))
    end
    for w in pairs(inTable[kind]) do
        check(inCode[kind][w], ("kind %d why %d: in the table; the code never sends it"):format(kind, w))
    end
    for pair in pairs(exact[kind]) do
        check(verbWhy[kind][pair], ("kind %d (verb why) %s: the code sends it; the table lacks it"):format(kind, pair))
    end
    for pair in pairs(verbWhy[kind]) do
        check(exact[kind][pair], ("kind %d (verb why) %s: in the table; the code never sends it"):format(kind, pair))
    end
end

-- 3. The limits against the code's constants.
local consts = {}
local function constants(file)
    if consts[file] then return consts[file] end
    local t = {}
    for names, values in read(file):gmatch("\nlocal ([%w_, ]+) = ([^\n]*)") do
        values = values:gsub("%s*%-%-.*$", "")
        local vs = {}
        for v in (values .. ","):gmatch("%s*([^,]-)%s*,") do vs[#vs + 1] = v end
        local i = 0
        for name in names:gmatch("[%w_]+") do i = i + 1; t[name] = tonumber(vs[i]) end
    end
    consts[file] = t
    return t
end
local lh, limits = tsv("docs/specs/414-limits.tsv", 6)
check(table.concat(lh, " ") == "name file value unit bounds section", "414-limits.tsv: the header")
for _, r in ipairs(limits) do
    local v = constants(r[2])[r[1]]
    check(v ~= nil and v == tonumber(r[3]), ("%s in %s: the table says %s, the code %s"):format(r[1], r[2], r[3], tostring(v)))
end

print(("== %d checks, %d failed"):format(checks, fails))
os.exit(fails == 0 and 0 or 1)
