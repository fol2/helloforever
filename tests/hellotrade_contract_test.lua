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
local verbWhy = {}                        -- "verb_code why" -> true, for kind 11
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
    for k in kinds:gmatch("[^+]+") do
        local n = tonumber(k)
        check(n and KIND[n], where .. ": message kind " .. k)
        if n then has[n] = true end
    end
    for i = 7, 11 do check(STATE[r[i]], where .. ": state cell " .. r[i]) end
    check(r[12] == "y" or r[12] == "n", where .. ": maybe_done " .. r[12])
    check(r[13] == "y" or r[13] == "n", where .. ": resend " .. r[13])
    check(#r[15] > 0 and #r[15] <= 120, where .. ": meaning of 1 to 120 characters")
    -- a row whose state may have changed is never sent again (sections 6, 8, 14.5, 15.19)
    local moved = false
    for i = 7, 11 do if r[i] ~= "none" then moved = true end end
    if moved and ({ buy = 1, bid = 1, post = 1, unpost = 1, send = 1, destroy = 1 })[verb] then
        check(r[13] == "n", where .. ": state may have changed, so resend is n")
    end
    local n = tonumber(why)
    if n then
        check(has[7] or has[11], where .. ": a why is carried by kind 7 or 11")
        if has[7] then inTable[7][n] = true end
        if has[11] then
            inTable[11][n] = true
            verbWhy[vcode .. " " .. n] = true
        end
    end
end

-- 2. The whys the code can send.
local inCode = { [7] = {}, [11] = {} }
for v, w in code:gmatch("notDone%([^,]+,%s*(%d+),%s*[^,]+,%s*(%d+)") do
    inCode[11][tonumber(w)] = true
    check(verbWhy[v .. " " .. w], ("HelloTrade.lua: not done verb %s why %s is not in the table"):format(v, w))
end
for w in code:match("local STOP = (%b{})"):gmatch("= (%d+)") do inCode[11][tonumber(w)] = true end
for line in code:gmatch("[^\n]*c%.stop = [^\n]*") do
    for w in line:gmatch("(%d+)") do inCode[11][tonumber(w)] = true end
end
inCode[11][23] = code:find("and 23 or STOP%[why%]") and true or nil   -- stopCode: the client raised
inCode[11][8] = code:find("notDone%(cmd%.seq, verb, id, 8, err%)") and true or nil   -- failedWith: the server's error
for w in code:gmatch("refuse%([^,]+,[^,]+,[^,]+,%s*(%d+)%)") do inCode[7][tonumber(w)] = true end
for w in code:gmatch('kind = "refused",[^}]-why = (%d+)') do inCode[7][tonumber(w)] = true end
check(inCode[11][23] and inCode[11][8], "HelloTrade.lua: why 23 (stopCode) and 8 (failedWith) found")
for kind = 7, 11, 4 do
    for w in pairs(inCode[kind]) do
        check(inTable[kind][w], ("kind %d why %d: the code sends it; the table lacks it"):format(kind, w))
    end
    for w in pairs(inTable[kind]) do
        check(inCode[kind][w], ("kind %d why %d: in the table; the code never sends it"):format(kind, w))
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
