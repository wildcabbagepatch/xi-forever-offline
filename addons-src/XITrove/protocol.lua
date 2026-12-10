--[[
XITrove protocol (version 2): the addon's half of the "!trove" chat protocol. Pure Lua: no game, no ImGui.
The server's half is modules/custom/lua/xitrove.lua in the server repository; that file's header is the reference.

  request  /say !trove 2 <tag> <op> [args]
  answer   XT1|<tag>|<n>|<kind>|<fields...>   (n = 1, 2, ...)   then   XT1|<tag>|end|<count>

Version 2: put, take, stat and void carry the scope of the last "info" answer as their first argument. The server
checks it against its own value and answers err|epoch when they differ; nothing is carried out then. ("XT1" frames an
answer line; it is not the version.)

An answer is used only when it is complete: the end line arrived and every line 1..count is there, each exactly once in
content (a repeated identical line is ignored, a different line under the same number spoils the answer). Lines that do
not start with "XT1|" are not protocol lines at all: other players' chat always begins with the speaker's name, so it
can never be taken for an answer.
]]

local P = {}

P.VERSION   = 2
P.PREFIX    = 'XT1'
P.SCOPED    = { put = true, take = true, stat = true, void = true, rows = true, merge = true, -- requests that must carry the scope
                brows = true, bput = true, btake = true, bmove = true }
-- Squad bags: the same four requests, asked about the bag of the squad mate in a slot (1-9) instead of the trove.
-- The client keeps asking "rows", "item", "put" and "take"; P.wire names the request that goes out.
P.BAG_OPS   = { rows = 'brows', item = 'bitem', put = 'bput', take = 'btake' }
P.BAG_BACK  = { bput = 'put', btake = 'take', bmove = 'move' } -- how the answers name them, in the client's words
P.MAX_BAG   = 9
P.MAX_BULK  = 200  -- stored stacks in one "rows" answer (the server gives at most that many)
P.COMMAND   = '!trove'
P.MAX_LINE  = 120  -- bytes of a request after "!trove " (the server refuses more)
P.MAX_LINES = 64   -- lines of one answer the addon accepts (the server sends at most 22)

-- "\30\81[22:41:16]\30\1 text" (colour codes, a timestamp addon's "[hh:mm:ss]") -> the bare text
function P.plain(message)
    local t = tostring(message or ''):gsub('%z', ''):gsub('[\30\31].', ''):gsub('\127.', '')
    t = t:gsub('^%s+', ''):gsub('^%[%d%d?:%d%d:%d%d%]%s*', '')
    return (t:gsub('%s+$', ''))
end

function P.split(text, sep)
    local out, start = {}, 1
    while true do
        local at = string.find(text, sep, start, true)
        if not at then
            out[#out + 1] = string.sub(text, start)
            return out
        end

        out[#out + 1] = string.sub(text, start, at - 1)
        start = at + #sep
    end
end

function P.valid_tag(tag)
    return type(tag) == 'string' and #tag >= 4 and #tag <= 10 and string.match(tag, '^[a-z0-9]+$') ~= nil
end

function P.valid_reqid(id)
    return type(id) == 'string' and #id >= 1 and #id <= 32 and string.match(id, '^[%w_%-]+$') ~= nil
end

function P.valid_scope(scope)
    return type(scope) == 'string' and #scope == 16 and string.match(scope, '^[0-9a-f]+$') ~= nil
end

-- the words after "!trove": "2 <tag> <op> [scope] args". nil + why when a word could break the line, or when a
-- request that must carry the scope has none (it is then not sent at all).
function P.body(tag, op, args, scope)
    if not P.valid_tag(tag) or type(op) ~= 'string' or not string.match(op, '^[a-z]+$') then
        return nil, 'bad request'
    end

    local words = { tostring(P.VERSION), tag, op }
    if P.SCOPED[op] then
        if not P.valid_scope(scope) then
            return nil, 'no scope'
        end

        words[#words + 1] = scope
    end

    for _, a in ipairs(args or {}) do
        local word = tostring(a)
        if type(a) == 'number' then
            if a ~= math.floor(a) or a < 0 or a > 4294967295 then
                return nil, 'bad number'
            end

            word = string.format('%.0f', a)
        end

        if not string.match(word, '^[%w_%-]+$') then
            return nil, 'bad argument'
        end

        words[#words + 1] = word
    end

    local body = table.concat(words, ' ')
    if #body > P.MAX_LINE then
        return nil, 'request too long'
    end

    return body
end

-- The request that goes out for the client's request `op` about the place `bag` (0 or nil = the trove; 1-9 = the bag
-- of the squad mate in that slot): the bag's own request, with the slot after the request id (put, take) or first
-- (rows, item). "move" (between the trove and a bag, or two bags) names both places itself and is always "bmove".
function P.wire(op, args, bag)
    bag = tonumber(bag) or 0
    if op == 'move' then
        return 'bmove', args
    end

    if bag == 0 or P.BAG_OPS[op] == nil then
        return op, args
    end

    local at = (op == 'put' or op == 'take') and 2 or 1
    local out = {}
    for i, a in ipairs(args or {}) do
        if i == at then
            out[#out + 1] = bag
        end

        out[#out + 1] = a
    end

    if #out == #(args or {}) then
        out[#out + 1] = bag
    end

    return P.BAG_OPS[op], out
end

-- the chat line the game sends
function P.line(body)
    return '/say ' .. P.COMMAND .. ' ' .. body
end

-- a whole number written with digits only, in [lo, hi]
local function num(text, lo, hi)
    if type(text) ~= 'string' or #text > 16 or not string.match(text, '^%d+$') then
        return nil
    end

    local n = tonumber(text)
    if n == nil or n < (lo or 0) or n > (hi or 9007199254740991) then
        return nil
    end

    return n
end
P.num = num

local function bit(text)
    if text == '0' then
        return false
    elseif text == '1' then
        return true
    end

    return nil
end

local function dash(text)
    if text == '-' then
        return ''
    end

    return text
end

local function hexOrNil(text, bytes)
    if text == '-' then
        return nil
    end

    if type(text) ~= 'string' or not string.match(text, '^[0-9a-f]+$') or #text % 2 ~= 0 or (bytes and #text ~= bytes * 2) then
        return false
    end

    return text
end

function P.unhex(text)
    if type(text) ~= 'string' then
        return ''
    end

    return (string.gsub(text, '%x%x', function(h) return string.char(tonumber(h, 16)) end))
end

function P.hex(bytes)
    return (string.gsub(bytes or '', '.', function(c) return string.format('%02x', string.byte(c)) end))
end

-- ---------------------------------------------------------------- the fingerprint of a stack
-- The server names a stack by a fingerprint: 64-bit FNV-1a over the item id (2 bytes, low first), the quantity
-- (4 bytes, low first), the signature's bytes, one zero byte and the 24 bytes of the item's own data, written as 16
-- hex characters, high byte first (xitrove.cpp, fingerprint). A deposit carries it, and the server compares it with
-- the fingerprint of the item it holds in that slot: a deposit goes through only for exactly that stack.
-- This is the same calculation, for a stack as the game client shows it (dev/xitrove-tests/fingerprint_vectors.lua
-- holds values made by the server's own function; the two are compared in the tests). It is done on four 16-bit parts
-- with ordinary numbers, so it gives the same result under LuaJIT (the game) and every other Lua: no 64-bit integers,
-- no bit library. nil when an argument is not what the server could have: nothing is ever guessed.
local function xor8(a, b)
    local out, place = 0, 1
    for _ = 1, 8 do
        local x, y = a % 2, b % 2
        if x ~= y then
            out = out + place
        end

        a, b, place = (a - x) / 2, (b - y) / 2, place * 2
    end

    return out
end

function P.fingerprint(itemId, qty, signature, extraHex)
    if type(itemId) ~= 'number' or itemId ~= math.floor(itemId) or itemId < 0 or itemId > 65535
        or type(qty) ~= 'number' or qty ~= math.floor(qty) or qty < 0 or qty > 4294967295
        or type(signature) ~= 'string' or #signature > 20
        or type(extraHex) ~= 'string' or #extraHex ~= 48 or not string.match(extraHex, '^[0-9a-f]+$') then
        return nil
    end

    -- the server's starting value, 1469598103934665603 = 0x14650FB0739D0383, lowest 16 bits first. (It is not the
    -- usual FNV starting value, which has one digit more; what counts here is being the same as the server.)
    local h = { 0x0383, 0x739D, 0x0FB0, 0x1465 }
    local function mix(byte)
        local low = h[1] % 256
        h[1] = h[1] - low + xor8(low, byte)
        -- h = h * 0x100000001B3 (2^40 + 435), keeping the lowest 64 bits
        local m3 = h[3] * 435 + (h[1] % 256) * 256
        local m4 = h[4] * 435 + (h[1] - h[1] % 256) / 256 + (h[2] % 256) * 256
        local v = h[1] * 435
        h[1] = v % 65536
        v = h[2] * 435 + (v - h[1]) / 65536
        h[2] = v % 65536
        v = m3 + (v - h[2]) / 65536
        h[3] = v % 65536
        v = m4 + (v - h[3]) / 65536
        h[4] = v % 65536
    end

    mix(itemId % 256)
    mix((itemId - itemId % 256) / 256)
    local q = qty
    for _ = 1, 4 do
        mix(q % 256)
        q = (q - q % 256) / 256
    end

    for i = 1, #signature do
        mix(string.byte(signature, i))
    end

    mix(0)
    for i = 1, 48, 2 do
        mix(tonumber(string.sub(extraHex, i, i + 1), 16))
    end

    return string.format('%04x%04x%04x%04x', h[4], h[3], h[2], h[1])
end

-- One chat line -> nil (not a protocol line) | false (a protocol line that is malformed) |
-- { tag, last = true, count } | { tag, n, kind, fields = { ... }, raw }
function P.parse(text)
    if type(text) ~= 'string' or string.sub(text, 1, #P.PREFIX + 1) ~= P.PREFIX .. '|' then
        return nil
    end

    if #text > 160 or string.find(text, '%c') then
        return false
    end

    local f = P.split(text, '|')
    local tag = f[2]
    if not P.valid_tag(tag) then
        return false
    end

    if f[3] == 'end' then
        local count = num(f[4], 0, P.MAX_LINES)
        if count == nil or #f ~= 4 then
            return false, tag
        end

        return { tag = tag, last = true, count = count }
    end

    local n = num(f[3], 1, P.MAX_LINES)
    local kind = f[4]
    if n == nil or type(kind) ~= 'string' or not string.match(kind, '^[a-z]+$') or #kind > 8 then
        return false, tag
    end

    local fields = {}
    for i = 5, #f do
        fields[#fields + 1] = f[i]
    end

    return { tag = tag, n = n, kind = kind, fields = fields, raw = text }
end

-- Collects the lines of one answer. add() -> 'more' | 'done' | 'bad'
function P.assembler(tag)
    local A = { tag = tag, lines = {}, got = 0, count = nil, bad = false }

    function A.add(p)
        if A.bad or p == nil or p == false or p.tag ~= tag then
            return A.bad and 'bad' or 'more'
        end

        if p.last then
            if A.count ~= nil and A.count ~= p.count then
                A.bad = true
                return 'bad'
            end

            A.count = p.count
        else
            local old = A.lines[p.n]
            if old == nil then
                A.lines[p.n] = p
                A.got = A.got + 1
            elseif old.raw ~= p.raw then
                A.bad = true -- two different lines under one number
                return 'bad'
            end
        end

        if A.count == nil then
            return 'more'
        end

        -- the end line is the last line the server sends: anything missing now is lost, not late
        if A.got ~= A.count then
            A.bad = true
            return 'bad'
        end

        for i = 1, A.count do
            if A.lines[i] == nil then
                A.bad = true
                return 'bad'
            end
        end

        return 'done'
    end

    function A.result()
        local out = {}
        for i = 1, A.count or 0 do
            out[i] = A.lines[i]
        end

        return out
    end

    return A
end

-- ---------------------------------------------------------------- decoding complete answers
local function err_of(lines)
    if #lines == 1 and lines[1].kind == 'err' and #lines[1].fields == 2 then
        local code, detail = lines[1].fields[1], lines[1].fields[2]
        if string.match(code, '^[a-z]+$') and #code <= 16 then
            return { ok = false, code = code, detail = (detail ~= '-' and string.match(detail, '^[%w]+$')) and detail or nil }
        end
    end

    return nil
end

local decode = {}

decode.info = function(lines)
    local f = lines[1] and lines[1].fields
    -- (2026-12-03 evening) a ninth field: 1/0 = this world has squad bags (level 3 of the launcher's choice). A server
    -- from before it sends eight: bags = nil (unknown), and the addon offers them as before (asked on the button).
    if #lines ~= 1 or lines[1].kind ~= 'info' or (#f ~= 8 and #f ~= 9) then
        return nil
    end

    local r = { ok = true, used = num(f[1]), capacity = num(f[2]), rev = num(f[3]), canTransfer = bit(f[4]),
                block = dash(f[5]), locked = dash(f[6]), maxPage = num(f[7], 1, 50), scope = f[8] }
    if #f == 9 then
        r.bags = bit(f[9])
        if r.bags == nil then
            return nil
        end
    end

    if r.used == nil or r.capacity == nil or r.rev == nil or r.canTransfer == nil or r.maxPage == nil
        or not string.match(r.block, '^[a-z]*$') or not string.match(r.locked, '^[a-z]*$')
        or #r.scope ~= 16 or not string.match(r.scope, '^[0-9a-f]+$') then -- (which world and character answered: required)
        return nil
    end

    return r
end

decode.page = function(lines)
    local last = lines[#lines]
    if last == nil or last.kind ~= 'pg' or #last.fields ~= 4 then
        return nil
    end

    local r = { ok = true, rows = {}, count = num(last.fields[1], 0, 50), more = bit(last.fields[2]), rev = num(last.fields[3]),
                after = num(last.fields[4]) }
    if r.count == nil or r.more == nil or r.rev == nil or r.after == nil or r.count ~= #lines - 1 then
        return nil
    end

    local previous = r.after
    for i = 1, #lines - 1 do
        local f = lines[i].fields
        if lines[i].kind ~= 'row' or #f ~= 4 then
            return nil
        end

        local row = { id = num(f[1], 1), itemId = num(f[2], 1, 65535), qty = num(f[3], 0), flags = dash(f[4]) }
        if row.id == nil or row.itemId == nil or row.qty == nil or not string.match(row.flags, '^[sxuc]*$') or row.id <= previous then
            return nil -- (rows come in rising id order after `after`: anything else is not this page)
        end

        previous = row.id
        row.signed, row.extra = string.find(row.flags, 's', 1, true) ~= nil, string.find(row.flags, 'x', 1, true) ~= nil
        row.unknown, row.corrupt = string.find(row.flags, 'u', 1, true) ~= nil, string.find(row.flags, 'c', 1, true) ~= nil
        r.rows[i] = row
    end

    return r
end

-- a whole number >= 0 written in base 36 (digits and a-z, at most 8 characters), else nil
local function num36(text, lo, hi)
    if type(text) ~= 'string' or #text < 1 or #text > 8 or not string.match(text, '^[0-9a-z]+$') then
        return nil
    end

    -- (worked out digit by digit: LuaJIT's tonumber(text, 36) stops at 32 bits and would turn a larger number into
    -- 4294967295 instead of refusing it)
    local n = 0
    for i = 1, #text do
        local c = string.byte(text, i)
        n = n * 36 + (c <= 57 and c - 48 or c - 87)
    end

    if n < (lo or 0) or n > (hi or 9007199254740991) then
        return nil
    end

    return n
end
P.num36 = num36

-- "rows" (performance 1.2): the stacks "page" gives, many to a request and several to a line. The server's half is
-- ops.rows in modules/custom/lua/xitrove.lua.
--   rs|<row>|<row>|...   row = <id - id of the row before (or afterId)>,<itemId>,<qty>[,<flags>]   numbers in base 36
--   rp|rows|more 0/1|rev|afterId|id of the last row (afterId when there is none)      numbers in base 10
-- The result has the shape of a "page" result. It is one only when every line is an rs line or the closing rp line,
-- every row is well formed, the ids rise, the number of rows is the one the server names, the last id is the one it
-- names and no more rows came than were asked for: anything else is not an answer (the request is asked again).
decode.rows = function(lines)
    local last = lines[#lines]
    if last == nil or last.kind ~= 'rp' or #last.fields ~= 5 then
        return nil
    end

    local r = { ok = true, rows = {}, count = num(last.fields[1], 0, P.MAX_BULK), more = bit(last.fields[2]), rev = num(last.fields[3]),
                after = num(last.fields[4]), last = num(last.fields[5]) }
    if r.count == nil or r.more == nil or r.rev == nil or r.after == nil or r.last == nil then
        return nil
    end

    local previous = r.after
    for i = 1, #lines - 1 do
        if lines[i].kind ~= 'rs' or #lines[i].fields == 0 then
            return nil
        end

        for _, text in ipairs(lines[i].fields) do
            local f = P.split(text, ',')
            if #f < 3 or #f > 4 then
                return nil
            end

            local step, itemId, qty, flags = num36(f[1], 1), num36(f[2], 1, 65535), num36(f[3], 0, 4294967295), f[4] or ''
            if step == nil or itemId == nil or qty == nil or (f[4] ~= nil and not string.match(flags, '^s?x?u?c?$')) or f[4] == ''
                or #r.rows >= r.count then
                return nil
            end

            previous = previous + step
            r.rows[#r.rows + 1] = { id = previous, itemId = itemId, qty = qty, flags = flags,
                                    signed = string.find(flags, 's', 1, true) ~= nil, extra = string.find(flags, 'x', 1, true) ~= nil,
                                    unknown = string.find(flags, 'u', 1, true) ~= nil, corrupt = string.find(flags, 'c', 1, true) ~= nil }
        end
    end

    if #r.rows ~= r.count or previous ~= r.last or (r.more and r.count == 0) then
        return nil
    end

    return r
end

decode.item = function(lines)
    if #lines ~= 2 or lines[1].kind ~= 'item' or lines[2].kind ~= 'itemx' or #lines[1].fields ~= 7 or #lines[2].fields ~= 2 then
        return nil
    end

    local f, x = lines[1].fields, lines[2].fields
    local r = { ok = true, id = num(f[1], 1), itemId = num(f[2], 1, 65535), qty = num(f[3], 0), stack = f[4] ~= '-' and num(f[4], 1) or nil,
                policy = dash(f[5]), flags = dash(f[6]), fp = f[7] ~= '-' and f[7] or nil,
                signature = hexOrNil(x[1]), extra = hexOrNil(x[2], 24) }
    if r.id == nil or r.itemId == nil or r.qty == nil or (f[4] ~= '-' and r.stack == nil) or not string.match(r.policy, '^[a-z]*$')
        or not string.match(r.flags, '^[reuc]*$') or (r.fp ~= nil and not string.match(r.fp, '^[0-9a-f]+$'))
        or r.signature == false or r.extra == false then
        return nil
    end

    r.rare, r.ex = string.find(r.flags, 'r', 1, true) ~= nil, string.find(r.flags, 'e', 1, true) ~= nil
    r.unknown, r.corrupt = string.find(r.flags, 'u', 1, true) ~= nil, string.find(r.flags, 'c', 1, true) ~= nil
    r.signature = r.signature and P.unhex(r.signature) or ''
    return r
end

decode.inv = function(lines)
    if #lines ~= 2 or lines[1].kind ~= 'inv' or lines[2].kind ~= 'invx' or #lines[1].fields ~= 7 or #lines[2].fields ~= 2 then
        return nil
    end

    local f, x = lines[1].fields, lines[2].fields
    local r = { ok = true, slot = num(f[1], 1, 80), itemId = num(f[2], 1, 65535), qty = num(f[3], 1), stack = num(f[4], 1),
                policy = dash(f[5]), canSplit = bit(f[6]), fp = f[7], signature = hexOrNil(x[1]), extra = hexOrNil(x[2], 24) }
    if r.slot == nil or r.itemId == nil or r.qty == nil or r.stack == nil or r.canSplit == nil or not string.match(r.policy, '^[a-z]*$')
        or not string.match(r.fp, '^[0-9a-f]+$') or #r.fp ~= 16 or r.signature == false or r.extra == false then
        return nil
    end

    r.signature = r.signature and P.unhex(r.signature) or ''
    return r
end

local function transfer(lines)
    local f = lines[1] and lines[1].fields
    if #lines ~= 1 or lines[1].kind ~= 'ok' or #f ~= 8 then
        return nil
    end

    -- (a transfer with a squad bag is answered as bput / btake / bmove: in the client's words put / take / move)
    local r = { ok = true, op = P.BAG_BACK[f[1]] or f[1], reqid = f[2], row = num(f[3]), slot = num(f[4], 0, 80), qty = num(f[5]), left = num(f[6]),
                rev = num(f[7]), replay = bit(f[8]) }
    if (r.op ~= 'put' and r.op ~= 'take' and r.op ~= 'move') or not P.valid_reqid(r.reqid) or r.row == nil or r.slot == nil or r.qty == nil
        or r.left == nil or r.rev == nil or r.replay == nil then
        return nil
    end

    return r
end

decode.put, decode.take, decode.move = transfer, transfer, transfer

-- Squad bags: the list of the character's mates and how full their bags are.
--   bag|slot|name|used|capacity   (one per mate, slots rising), then   bags|count|bag mode 0/1
decode.bags = function(lines)
    local last = lines[#lines]
    if last == nil or last.kind ~= 'bags' or #last.fields ~= 2 then
        return nil
    end

    local r = { ok = true, bags = {}, mode = bit(last.fields[2]) }
    local count = num(last.fields[1], 0, P.MAX_BAG)
    if count == nil or r.mode == nil or count ~= #lines - 1 then
        return nil
    end

    local before = 0
    for i = 1, #lines - 1 do
        local f = lines[i].fields
        if lines[i].kind ~= 'bag' or #f ~= 4 then
            return nil
        end

        local one = { slot = num(f[1], 1, P.MAX_BAG), name = f[2], used = num(f[3]), capacity = num(f[4]) }
        if one.slot == nil or one.slot <= before or one.used == nil or one.capacity == nil or type(one.name) ~= 'string' or #one.name > 24 then
            return nil
        end

        before = one.slot
        r.bags[#r.bags + 1] = one
    end

    return r
end

--   binfo|slot|name|used|capacity|rev|bag mode 0/1
decode.binfo = function(lines)
    local f = lines[1] and lines[1].fields
    if #lines ~= 1 or lines[1].kind ~= 'binfo' or #f ~= 6 then
        return nil
    end

    local r = { ok = true, slot = num(f[1], 1, P.MAX_BAG), name = f[2], used = num(f[3]), capacity = num(f[4]), rev = num(f[5]), mode = bit(f[6]) }
    if r.slot == nil or r.used == nil or r.capacity == nil or r.rev == nil or r.mode == nil or #r.name > 24 then
        return nil
    end

    return r
end

-- Merge Stacks: merge|reqid|slots freed|kinds of item joined|stacks before|stacks after|rev|replay 0/1
-- It is an answer only when the numbers agree with each other: at least one slot freed, at least one kind of item, and
-- stacks after = stacks before - slots freed.
decode.merge = function(lines)
    local f = lines[1] and lines[1].fields
    if #lines ~= 1 or lines[1].kind ~= 'merge' or #f ~= 7 then
        return nil
    end

    local r = { ok = true, op = 'merge', reqid = f[1], freed = num(f[2], 1), items = num(f[3], 1), before = num(f[4], 2), after = num(f[5], 1),
                rev = num(f[6]), replay = bit(f[7]) }
    if not P.valid_reqid(r.reqid) or r.freed == nil or r.items == nil or r.before == nil or r.after == nil or r.rev == nil or r.replay == nil
        or r.after ~= r.before - r.freed or r.items > r.after then
        return nil
    end

    return r
end

decode.stat = function(lines)
    local f = lines[1] and lines[1].fields
    if #lines ~= 1 or lines[1].kind ~= 'stat' or #f ~= 8 then
        return nil
    end

    local r = { ok = true, reqid = f[1], found = bit(f[2]), op = dash(f[3]), row = num(f[4]), slot = num(f[5], 0, 80), qty = num(f[6]),
                left = num(f[7]), rev = num(f[8]) }
    r.op = P.BAG_BACK[r.op] or r.op -- (a transfer with a squad bag, in the client's words)
    if not P.valid_reqid(r.reqid) or r.found == nil or r.row == nil or r.slot == nil or r.qty == nil or r.left == nil or r.rev == nil
        or (r.found and r.op ~= 'put' and r.op ~= 'take' and r.op ~= 'merge' and r.op ~= 'move') then
        return nil
    end

    -- (a merge is reported with row 0, slot 0, qty = the slots freed, left = the stacks that remain)
    if r.found and r.op == 'merge' and (r.row ~= 0 or r.slot ~= 0 or r.qty < 1 or r.left < 1) then
        return nil
    end

    return r
end

-- (2026-12-10, Minx: "allow trove to see other bags") the places a deposit may come from besides the inventory:
--   srcs|<container>|<container>|...   (5 Mog Satchel, 6 Mog Sack, 7 Mog Case; only open ones; none at all is allowed)
-- inv, put and put to a bag then carry the container as their LAST word (nothing for the inventory, as before).
-- A server from before this answers "srcs" with err|badreq: the addon then offers the inventory only.
P.SOURCES = { [0] = 'Inventory', [5] = 'Mog Satchel', [6] = 'Mog Sack', [7] = 'Mog Case' }
P.SOURCE_ORDER = { 0, 5, 6, 7 }

decode.srcs = function(lines)
    local f = lines[1] and lines[1].fields
    if #lines ~= 1 or lines[1].kind ~= 'srcs' then
        return nil
    end

    local r = { ok = true, sources = {} }
    for _, word in ipairs(f) do
        if word ~= '' then -- ("srcs" with no bag at all arrives as one empty field)
            local c = num(word, 1, 255)
            if c == nil or P.SOURCES[c] == nil then
                return nil
            end

            r.sources[#r.sources + 1] = c
        end
    end

    return r
end

-- the answer to "void <reqid>": voided = the server never carried that request out and now refuses it for good
decode.void = function(lines)
    local f = lines[1] and lines[1].fields
    if #lines ~= 1 or lines[1].kind ~= 'void' or #f ~= 2 then
        return nil
    end

    local r = { ok = true, reqid = f[1], voided = bit(f[2]) }
    if not P.valid_reqid(r.reqid) or r.voided == nil then
        return nil
    end

    return r
end

-- A complete answer for a request `op` -> { ok = true, ... } | { ok = false, code, detail } | nil (not an answer to that)
function P.decode(op, lines)
    if type(lines) ~= 'table' or #lines == 0 or decode[op] == nil then
        return nil
    end

    return err_of(lines) or decode[op](lines)
end

-- ---------------------------------------------------------------- what the player reads
P.MESSAGES = {
    combat     = 'You cannot transfer items while in combat.',
    state      = 'You cannot transfer items right now (finish what your character is doing first).',
    busy       = 'That item, or your character, is busy. Try again in a moment.',
    visitor    = 'Your trove stays in your home world while you are visiting.',
    disabled   = 'XITrove is not switched on in this world.',
    halted     = 'XITrove has stopped itself on the server to keep your items safe. Log in again later.',
    account    = 'This character\'s account cannot use XITrove.',
    owner      = 'This trove belongs to an earlier account with the same number, so it is closed.',
    restored   = 'Your trove is closed: a character of this account does not match the trove\'s records (was it restored from a backup?).',
    foreign    = 'Your trove is closed: a character of this account carries trove records from another world.',
    full       = 'Your XITrove storage is full.',
    invfull    = 'Your inventory is full.',
    rare       = 'You already carry that Rare item.',
    ex         = 'Exclusive items cannot be stored.',
    nodelivery = 'That item cannot be stored (it cannot be sent to other characters).',
    script     = 'That item cannot be stored (letting go of it has an effect in the game).',
    trial      = 'An item with an active Magian trial cannot be stored.',
    split      = 'That item can only be moved as a whole.',
    linkshell  = 'Linkshell items cannot be stored.',
    furnishing = 'Mannequins cannot be stored.', -- (other furnishings can since 2026-12-10)
    slip       = 'Storage slips cannot be stored.',
    exdata     = 'That item cannot be stored (it carries data that belongs to this world or character).',
    gil        = 'Gil cannot be stored.',
    unknown    = 'This stored item is not known to this server version; it stays in your trove.',
    corrupt    = 'This stored item cannot be withdrawn because its data is invalid.',
    stale      = 'The selected item has changed. Please select it again.',
    epoch      = 'The server no longer knows this session (the world was restored, or it is another world). Nothing was moved.',
    gone       = 'That stored item is no longer there.',
    empty      = 'That inventory slot is empty.',
    qty        = 'That is more than the stack holds.',
    stack      = 'That is more than one stack can hold now. Take a smaller amount.',
    sync       = 'Your inventory and the server disagree. Change area or log in again, then retry.',
    cancelled  = 'That transfer was cancelled earlier. Nothing was moved.',
    reqid      = 'The server already knows that request with other details. Nothing was moved.',
    db         = 'The server could not complete the transfer. Nothing was moved.',
    generation = 'This character has made too many transfers; ask the server owner.',
    badreq     = 'The server did not understand the request. Nothing was moved.',
    nothing    = 'There is nothing to merge: no stored stacks can be joined into fewer.',
    nomerge    = 'This world cannot merge stacks yet (its database has to be updated first). Nothing was changed.',
    nobags     = 'Squad bags are not used in this world. Nothing was moved.',
    closed     = 'That bag is not open for this character. Nothing was moved.',
    nomate     = 'There is no squad mate in that slot. Nothing was moved.',
    worn       = 'That squad mate wears this piece. Take it off first (Squads menu -> Gear). Nothing was moved.',
    version    = 'This XITrove addon and the server speak different versions. Update both.',
    toolong    = 'The server\'s answer did not fit. Nothing was moved.',
    internal   = 'The server had a problem with that request.',
    server     = 'The server had a problem with that request.',
}

function P.message(code)
    return P.MESSAGES[code or ''] or ('The server refused (' .. tostring(code) .. ').')
end

-- codes after which the outcome of a deposit or withdrawal is NOT known to be "nothing happened"
P.UNCERTAIN = { halted = true, internal = true, server = true, toolong = true }

-- codes that mean the trove cannot be used at all by this character (no retry helps)
P.UNAVAILABLE = { visitor = true, disabled = true, account = true, halted = true, version = true }

-- lock states of the trove (a data-consistency issue; reading stays possible)
P.LOCKS = { owner = true, restored = true, foreign = true }

return P
