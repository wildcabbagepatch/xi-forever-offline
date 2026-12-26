--[[
Gambits share codes (0.3.3): a whole Rule Set as one short code of letters and digits, to paste into Discord or a message.

    GS1 + Base58( payload )

Base58 is Bitcoin's alphabet: digits and letters without 0, O, I and l, so a code survives chat, copying and reading
aloud; there are no characters chat programs turn into formatting. The payload is a small bit stream:

    job (5 bits), name (text), rule count (6 bits), the name pool, the rules, a check number (32 bits)

Each rule: on (1 bit), target, role filter (1 bit + 4 + 4 bits: included / excluded roles), condition and its value,
second condition and its value, action kind (3 bits; 5 in format 6), action name, wait, level, id. A field is a token: 0 = empty,
1 = a whole number (then its value), 2.. = a word of the fixed VOCABULARY below (targets and conditions), then the name
pool - every other text (spell, ability, family and effect names, "MARCH.2", rule ids) written once in the pool, so a
name used by several rules costs its letters once. Texts use 6 bits a character (A-Z 0-9 _ . - space a-w), anything
else is escaped. The check number (the editor's M.check over the payload bytes) refuses a code that was cut or changed.

Decoding never runs anything: it reads bits and builds the editor's plain rule rows, which the editor then checks like
any typed rule. Unknown versions, bad characters, a wrong check number, a payload that ends early or has data left over,
and codes longer than MAX_CODE are refused with a reason.

VOCABULARY (format 1) must never be reordered or shortened: new words go to a new format version.
]]

local C = {}
C.PREFIX = 'GS'
C.VERSION = 15      -- the newest format this file writes and reads (it reads 1-14 too); the format is ONE character after GS: 1-9 a digit, 10 "A", 11 "B", 12 "C", 13 "D", 14 "E", 15 "F" (C.wire); 15 (2026-12-26, Gambits 0.4.67): as 12, written only for a set with Keep buffs up, Weaken enemy, Regen to fit or Curaga to fit; 14 (2026-12-17, Gambits 0.4.61): as 12, written only for a set with The main tank is not on this monster; 13 (2026-12-14, alliances, Gambits 0.4.50): as 12, written only for a set with My hate below N% of the tank's, so an older Gambits says "update"; 12 (2026-12-14, alliances): the wide fields, after the start set (upstream's v0.4.29 took 11 for the start set: the alliance branch's 11 and 12 before it are 12 and 13 now; 10 and 11 of the alliance branch before v0.4.27, then written GS01 / GS02, became 11 and 12 there, as upstream's gear sets took 10); 11 (2026-12-15, written "B": a rule's gear set for the start of a cast, r.gss; only a set that has one is written so); 10 (2026-12-14, written "A" in the code: the format is one character): gear sets by name, on rules and for Fighting / Idle / Resting, never their pieces; 9 (2026-12-14): conditions about Its pet, the role Healer as a filter; 8 (2026-12-13): the conditions My hate, Enemy name and Enemy move; 7 (2026-12-12): Sneak + Trick Attack with a weapon skill; 6 (2026-12-12): the newer action kinds; 4 (2026-12-05): Also out of combat; 5 (2026-12-08): Refresh early
C.MAX_CODE = 6000   -- characters of one code (32 of the longest rules are far below this)
C.MAX_RULES = 32
C.MAX_TEXT  = 160  -- characters of one name in the code (2026-12-26: 48 was too short for three long effect names)

-- (format 2, 2026-11-27: F22 / F10 / F18) each rule also carries one bit "more": when set, conditions 3 and 4 with their
-- values (tokens), the subject of each of the four conditions (2 bits: 0 the rule's target, 1 self, 2 its enemy) and Wake to
-- act (1 bit). The action kind may be burstcap (index 7). A Rule Set that uses none of these is written as format 1, exactly
-- as before, so an older Gambits still reads it; a format 2 code is refused by an older Gambits with "update Gambits".
C.SUBJECTS = { 'SELF', 'ENEMY', 'ENEMY_TARGET', 'PET' } -- 1-4 (0 = the rule's target; 3 = its enemy's target: format 3; 4 = its pet: format 9)
-- (format 3, 2026-12-01) after Wake to act: one bit per condition 2-4, "or" with the condition before it (Gambits 0.4.11),
-- and the subject 3 (its enemy's target). A code that uses neither stays format 1 or 2, exactly as before.
C.OR_KEYS = { 'or2', 'or3', 'or4' }

C.JOBS = { 'WAR', 'MNK', 'WHM', 'BLM', 'RDM', 'THF', 'PLD', 'DRK', 'BST', 'BRD', 'RNG', 'SAM', 'NIN', 'DRG', 'SMN', 'BLU',
           'COR', 'PUP', 'DNC', 'SCH', 'GEO', 'RUN' }
C.KINDS = { 'family', 'spell', 'ja', 'ranged', 'nuke', 'burst', 'burstcap' } -- (burstcap: format 2 only)
-- (format 6, 2026-12-12, Discord) the action kinds added since: the kind takes 5 bits instead of 3. Only a set with one of
-- these is written as format 6; the others keep their older code, byte for byte. Never reorder; new kinds go last, and a new
-- kind needs a new format version (an older Gambits must say "update", not "unknown action").
C.KINDS_OLD = #C.KINDS -- (how many a format 1-5 code can name)
for _, kind in ipairs({ 'ws', 'curefit', 'cleanse', 'erase', 'pact', 'pet', 'item', 'gaweak', 'enweak', 'shot' }) do
    C.KINDS[#C.KINDS + 1] = kind
end
-- (format 7, 2026-12-12) one more kind; only a set with it is written as format 7
C.KINDS_6 = #C.KINDS
C.KINDS[#C.KINDS + 1] = 'sata'
-- (format 15, 2026-12-26) two more; only a set with one of them is written as format 15
C.KINDS_7 = #C.KINDS
C.KINDS[#C.KINDS + 1] = 'keepbuffs'
C.KINDS[#C.KINDS + 1] = 'weaken'
-- (0.4.68, 2026-12-26, before format 15 was out) and Regen to fit and Curaga to fit
C.KINDS[#C.KINDS + 1] = 'regenfit'
C.KINDS[#C.KINDS + 1] = 'curagafit'
-- (format 8, 2026-12-13) written as format 7, but only for a set with one of these conditions: an older Gambits does not know them
-- and must say "update"
C.CONDITIONS_8 = { HATE_LT = true, HATE_GTE = true, ENEMY_NAMED = true, NOT_ENEMY_NAMED = true, ENEMY_MOVE = true }
-- (format 13, 2026-12-14, alliances) the conditions an editor of format 12 does not know
C.CONDITIONS_13 = { HATE_LT_TANK = true }
-- (format 14, 2026-12-17) and one that an editor of format 13 does not know
C.CONDITIONS_14 = { MAIN_TANK_NOT_ON = true }
C.ROLES = { 'TANK', 'MELEE', 'CASTER', 'RANGED', 'HEALER' }
-- (format 9, 2026-12-14) a condition's subject takes 3 bits instead of 2 and each role list 5 bits instead of 4; only a set with a
-- condition about Its pet or the role Healer as a filter is written so. The format is ONE digit: the next one can be called GS0,
-- which every Gambits so far answers with "update Gambits"
C.ROLES_OLD = 4 -- (how many roles a format 1-8 code can name)
C.VOCABULARY = {
    -- targets
    'SELF', 'PARTY', 'PARTY_LOWEST_HPP', 'TANK', 'CASTER', 'MELEE', 'RANGED', 'TOP_ENMITY', 'TARGET', 'MASTER',
    'TRIGGER_SELF_ACTION_TARGET', 'TRIGGER_TARGET_ACTION_SELF', 'PARTY_DEAD', 'PARTY_MULTI',
    -- conditions (gambits_container.h G_CONDITION)
    'ALWAYS', 'HPP_LT', 'HPP_GTE', 'MPP_LT', 'MPP_GTE', 'TP_LT', 'TP_GTE', 'LVL_LT', 'LVL_GTE', 'STATUS', 'NOT_STATUS',
    'STATUS_FLAG', 'HAS_TOP_ENMITY', 'NOT_HAS_TOP_ENMITY', 'SC_AVAILABLE', 'NOT_SC_AVAILABLE', 'MB_AVAILABLE',
    'READYING_WS', 'READYING_MS', 'READYING_JA', 'CASTING_MA', 'CASTING_DEBUFF', 'RANDOM', 'NO_SAMBA', 'NO_STORM',
    'PT_HAS_TANK', 'NOT_PT_HAS_TANK', 'IS_ECOSYSTEM', 'HP_MISSING', 'CASTING_ELEMENT_MA', 'CAST_ELE_MA_SELF',
    'CASTING_ELE_MA_AOE', 'NEED_ELE_BAREFFECT', 'NO_MAX_RUNE', 'HAS_RUNES', 'LUNGE_MB_AVAILABLE', 'SUB_ANIMATION',
    'JA_ON_COOLDOWN', 'VAL_URIEL_CHECK', 'TIMER', 'HAS_MP', 'HAS_MP_MPP_LT', 'HAS_MP_MPP_GTE', 'MOD_LT',
}
C.TEXT = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_.- abcdefghijklmnopqrstuvw' -- 63 characters; code 63 = escape + 8 bits
C.B58 = '123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz'

local function indexOf(list)
    local t = {}
    for i, v in ipairs(list) do
        t[v] = i
    end

    return t
end

local JOB_IX, KIND_IX, ROLE_IX, VOCAB_IX = indexOf(C.JOBS), indexOf(C.KINDS), indexOf(C.ROLES), indexOf(C.VOCABULARY)
local TEXT_IX = {}
for i = 1, #C.TEXT do
    TEXT_IX[C.TEXT:sub(i, i)] = i - 1
end

local B58_IX = {}
for i = 1, #C.B58 do
    B58_IX[C.B58:sub(i, i)] = i - 1
end

-- the editor's check number (squad_editor.lua M.check / gambits_squad.lua G.check), over bytes
local function check(bytes)
    local h = 7
    for i = 1, #bytes do
        h = (h * 31 + bytes[i]) % 1000000007
    end

    return h
end
C.check = check

-- ---------------------------------------------------------------- bits (plain arithmetic: LuaJIT and Lua 5.4 alike)
local function writer()
    local w = { bytes = {}, acc = 0, n = 0 }
    function w.bits(count, value)
        assert(value >= 0 and value < 2 ^ count and value == math.floor(value), 'value does not fit')
        for i = count - 1, 0, -1 do
            local bit = math.floor(value / 2 ^ i) % 2
            w.acc, w.n = w.acc * 2 + bit, w.n + 1
            if w.n == 8 then
                w.bytes[#w.bytes + 1], w.acc, w.n = w.acc, 0, 0
            end
        end
    end

    function w.varint(value) -- 4 bits a group, with a continuation bit: small numbers stay small
        repeat
            local part = value % 16
            value = math.floor(value / 16)
            w.bits(1, value > 0 and 1 or 0)
            w.bits(4, part)
        until value == 0
    end

    function w.text(s)
        local symbols = {}
        for i = 1, #s do
            local c = s:sub(i, i)
            if TEXT_IX[c] then
                symbols[#symbols + 1] = { 6, TEXT_IX[c] }
            else
                symbols[#symbols + 1] = { 6, 63 }
                symbols[#symbols + 1] = { 8, s:byte(i) }
            end
        end

        w.varint(#s)
        for _, sym in ipairs(symbols) do
            w.bits(sym[1], sym[2])
        end
    end

    function w.finish()
        if w.n > 0 then
            w.bits(8 - w.n, 0)
        end

        return w.bytes
    end

    return w
end

local function reader(bytes, limitBits)
    local r = { pos = 0 }
    function r.bits(count)
        local v = 0
        for _ = 1, count do
            if r.pos >= limitBits then
                error('the code ends too early (it was cut)', 0)
            end

            local byte = bytes[math.floor(r.pos / 8) + 1]
            local bit = math.floor(byte / 2 ^ (7 - r.pos % 8)) % 2
            v, r.pos = v * 2 + bit, r.pos + 1
        end

        return v
    end

    function r.varint()
        local v, scale = 0, 1
        for _ = 1, 8 do
            local more = r.bits(1)
            v, scale = v + r.bits(4) * scale, scale * 16
            if more == 0 then
                return v
            end
        end

        error('a number in the code is too long', 0)
    end

    function r.text(max)
        local n = r.varint()
        if n > max then
            error('a text in the code is too long', 0)
        end

        local out = {}
        for i = 1, n do
            local sym = r.bits(6)
            out[i] = sym == 63 and string.char(r.bits(8)) or C.TEXT:sub(sym + 1, sym + 1)
        end

        return table.concat(out)
    end

    return r
end

-- ---------------------------------------------------------------- Base58 (big-number conversion; leading zero bytes = '1')
function C.base58(bytes)
    local digits, zeros = {}, 0 -- (digits little-endian)
    while zeros < #bytes and bytes[zeros + 1] == 0 do
        zeros = zeros + 1
    end

    for i = 1, #bytes do
        local carry = bytes[i]
        for j = 1, #digits do
            carry = carry + digits[j] * 256
            digits[j] = carry % 58
            carry = math.floor(carry / 58)
        end

        while carry > 0 do
            digits[#digits + 1] = carry % 58
            carry = math.floor(carry / 58)
        end
    end

    local out = {}
    for _ = 1, zeros do
        out[#out + 1] = '1'
    end

    for i = #digits, 1, -1 do
        out[#out + 1] = C.B58:sub(digits[i] + 1, digits[i] + 1)
    end

    return table.concat(out)
end

function C.unbase58(text)
    local bytes, zeros = {}, 0 -- (bytes little-endian)
    while zeros < #text and text:sub(zeros + 1, zeros + 1) == '1' do
        zeros = zeros + 1
    end

    for i = 1, #text do
        local carry = B58_IX[text:sub(i, i)]
        if carry == nil then
            return nil, 'the code has a character a share code never has (' .. text:sub(i, i) .. ')'
        end

        for j = 1, #bytes do
            carry = carry + bytes[j] * 58
            bytes[j] = carry % 256
            carry = math.floor(carry / 256)
        end

        while carry > 0 do
            bytes[#bytes + 1] = carry % 256
            carry = math.floor(carry / 256)
        end
    end

    local out = {}
    for _ = 1, zeros do
        out[#out + 1] = 0
    end

    for i = #bytes, 1, -1 do
        out[#out + 1] = bytes[i]
    end

    return out
end

-- ---------------------------------------------------------------- the Rule Set
local FIELDS = { 'cond', 'arg', 'cond2', 'arg2' }
local MORE_FIELDS = { 'cond3', 'arg3', 'cond4', 'arg4' } -- (format 2)
local SUBJECT_KEYS = { 'of1', 'of2', 'of3', 'of4' }
local SUBJECT_IX = indexOf(C.SUBJECTS)

-- (format 12, 2026-12-14, alliances; Gambits 0.4.46) each rule also carries one bit "wide", after its gear sets (formats 10, 11):
-- when set, conditions 5 to 8 with their values, subjects (3 bits each, as in format 9) and "or" bits, the scope (3 bits: 0
-- own party, 1 the alliance, 2-4 party 1-3), in turn, fires on its own, and the tactics it is in / not in (a count of 6 bits
-- and the names, each list). A set also becomes format 12 for the targets Main tank / Off tank and the conditions an older
-- Gambits does not know, so it says "update" instead of showing something it cannot edit. A set that uses none of these
-- keeps its older code, byte for byte. (Before v0.4.27 these were format 10 and 11 of the alliance branch, written GS01 and
-- GS02; upstream's gear sets took format 10, written "A", so the format is one letter past 9. Upstream's start set took
-- format 11 ("B") in v0.4.29, so the alliance formats are 12 = "C" and 13 = "D" since then.)
local WIDE_FIELDS = { 'cond5', 'arg5', 'cond6', 'arg6', 'cond7', 'arg7', 'cond8', 'arg8' }
local WIDE_SUBJECTS = { 'of5', 'of6', 'of7', 'of8' }
local WIDE_ORS = { 'or5', 'or6', 'or7', 'or8' }
local SCOPE_IX = { A = 1, ['1'] = 2, ['2'] = 3, ['3'] = 4 }
local SCOPE_OF = { 'A', '1', '2', '3' }
local V12_WORDS = { MAIN_TANK = true, OFF_TANK = true, ENEMY_WATCH = true, ENEMY_EFFECTS = true, ENEMY_KILL_NEXT = true,
                    -- (2026-12-14, Gambits 0.4.42) the Stock sets' alliance conditions: a Gambits before format 12 says "update"
                    NOT_FOUGHT = true, READYING_MS_AOE = true, CASTING_MA_AOE = true }
local function tacticList(text)
    local out = {}
    for name in string.gmatch(text or '', '[^%.]+') do
        out[#out + 1] = name
    end

    return out
end

local function needsWide(r)
    for _, key in ipairs(WIDE_FIELDS) do
        if r[key] ~= nil then
            return true
        end
    end

    return r.scope ~= nil or r.tacticsIn ~= nil or r.tacticsNot ~= nil or r.turn == true or r.free2hr == true
end
C.needsWide = needsWide

local function needsV12(r)
    if needsWide(r) or V12_WORDS[r.target or ''] then
        return true
    end

    for _, key in ipairs({ 'cond', 'cond2', 'cond3', 'cond4' }) do
        if V12_WORDS[r[key] or ''] then
            return true
        end
    end

    return false
end

-- (format 3) does this row use anything format 2 cannot carry?
local function needsV3(r)
    for _, key in ipairs(C.OR_KEYS) do
        if r[key] == true then
            return true
        end
    end

    for _, key in ipairs(SUBJECT_KEYS) do
        if r[key] == 'ENEMY_TARGET' then
            return true
        end
    end

    return false
end
C.needsV3 = needsV3

-- (format 2) does this row use anything format 1 cannot carry?
local function needsMore(r)
    if r.cond3 ~= nil or r.cond4 ~= nil or r.wake == true or r.ooc == true or r.early == true then
        return true
    end

    for _, key in ipairs(SUBJECT_KEYS) do
        if r[key] ~= nil then
            return true
        end
    end

    for _, key in ipairs(C.OR_KEYS) do
        if r[key] == true then
            return true
        end
    end

    return false
end
C.needsMore = needsMore

-- (format 10) the modes a Rule Set names a gear set for, in the order they are written; and what a gear set's name may
-- be (the server's squad_gearsets.lua G.cleanName: letters, digits, spaces, - and ., at most 16)
C.GEAR_MODES = { 'fight', 'idle', 'rest' }
function C.gearName(name)
    return type(name) == 'string' and name ~= '' and #name <= 16 and string.find(name, '[^%w %-%.]') == nil
end

local function isNumberText(s)
    return type(s) == 'string' and string.match(s, '^[1-9]%d*$') ~= nil and #s <= 9 or s == '0'
end

-- d = { job, name, rules = editor rows } -> the code, or nil + why
function C.encode(d)
    if type(d) ~= 'table' or type(d.rules) ~= 'table' or #d.rules == 0 or #d.rules > C.MAX_RULES then
        return nil, 'a Rule Set has 1-' .. C.MAX_RULES .. ' rules'
    end

    if JOB_IX[d.job or ''] == nil then
        return nil, 'unknown job ' .. tostring(d.job)
    end

    local pool, poolIx = {}, {}
    local function poolAdd(s)
        if s ~= nil and s ~= '' and not VOCAB_IX[s] and not isNumberText(s) and not poolIx[s] then
            pool[#pool + 1] = s
            poolIx[s] = #pool
        end
    end

    -- (format 2) only when a rule needs it: otherwise the code is format 1, byte for byte as before
    local version = 1
    for _, r in ipairs(d.rules) do
        if needsMore(r) or r.kind == 'burstcap' then
            version = math.max(version, 2)
        end

        if needsV3(r) then
            version = math.max(version, 3)
        end

        -- (format 4, 2026-12-05) Also out of combat: one more bit after the "or" bits
        if r.ooc == true then
            version = math.max(version, 4)
        end

        -- (format 5, 2026-12-08) Refresh early: one more bit after the Also out of combat bit
        if r.early == true then
            version = math.max(version, 5)
        end

        -- (format 6) an action kind the 3 kind bits cannot name
        if (KIND_IX[r.kind or ''] or 0) > C.KINDS_OLD then
            version = math.max(version, 6)
        end

        -- (format 7) ... or the target Fallen party member, or a Weakness pact: an older Gambits says "update" instead of showing a target it does not know
        if (KIND_IX[r.kind or ''] or 0) > C.KINDS_6 or r.target == 'PARTY_FALLEN' or (r.kind == 'pact' and tostring(r.name):sub(1, 5) == 'WEAK_') then
            version = math.max(version, 7)
        end

        -- (format 15) ... or Keep buffs up, Weaken enemy, Regen to fit or Curaga to fit: the same layout as 12
        if (KIND_IX[r.kind or ''] or 0) > C.KINDS_7 then
            version = math.max(version, 15)
        end

        -- (format 8) ... or one of the conditions C.CONDITIONS_8
        for _, key in ipairs({ 'cond', 'cond2', 'cond3', 'cond4' }) do
            if C.CONDITIONS_8[r[key] or ''] then
                version = math.max(version, 8)
            end
        end

        -- (format 9) ... or a condition about Its pet, or the role Healer as a filter
        if ((r.rolesIn or '') .. '.' .. (r.rolesOut or '')):find('HEALER', 1, true) then
            version = math.max(version, 9)
        end

        for _, key in ipairs(SUBJECT_KEYS) do
            if r[key] == 'PET' then
                version = math.max(version, 9)
            end
        end

        -- (format 12, alliances) the wide fields, the tank targets, the alliance conditions
        if needsV12(r) then
            version = math.max(version, 12)
        end

        -- (format 13) the same layout as 12, for a set with My hate below N% of the tank's
        for _, key in ipairs({ 'cond', 'cond2', 'cond3', 'cond4', 'cond5', 'cond6', 'cond7', 'cond8' }) do
            if C.CONDITIONS_13[r[key] or ''] then
                version = math.max(version, 13)
            elseif C.CONDITIONS_14[r[key] or ''] then
                version = math.max(version, 14)
            end
        end
    end

    -- (format 10, gear swaps for squads) ... or a gear set: on a rule (r.gs) or for a mode (d.gear = { fight, idle, rest }).
    -- Only the NAMES travel: whoever takes the code makes sets of those names from their own gear. A set without any
    -- is format 9 or less, byte for byte as before.
    local gear = {}
    for _, mode in ipairs(C.GEAR_MODES) do
        local name = type(d.gear) == 'table' and d.gear[mode] or nil
        if name ~= nil then
            if not C.gearName(name) then
                return nil, 'the gear set for ' .. mode .. ' has a name a code cannot carry'
            end

            gear[mode] = name
            version = math.max(version, 10) -- (an alliance set stays 12 or 13: the same layout and more)
        end
    end

    for i, r in ipairs(d.rules) do
        if r.gs ~= nil then
            if not C.gearName(r.gs) then
                return nil, 'rule ' .. i .. ': its gear set has a name a code cannot carry'
            end

            version = math.max(version, 10)
        end
    end

    -- (format 11) ... or a gear set for the start of a cast on a rule (r.gss): one more name a rule, after its own set's
    for i, r in ipairs(d.rules) do
        if r.gss ~= nil then
            if not C.gearName(r.gss) then
                return nil, 'rule ' .. i .. ': its gear set for the start has a name a code cannot carry'
            end

            version = math.max(version, 11) -- (an alliance set stays 12 or 13: the same layout and more)
        end
    end

    for i, r in ipairs(d.rules) do
        if r.opaque or KIND_IX[r.kind or ''] == nil then
            return nil, 'rule ' .. i .. ' cannot be shared exactly'
        end

        for _, key in ipairs(SUBJECT_KEYS) do
            if r[key] ~= nil and SUBJECT_IX[r[key]] == nil then
                return nil, 'rule ' .. i .. ': unknown condition subject ' .. tostring(r[key])
            end
        end

        for _, key in ipairs({ 'target', 'cond', 'arg', 'cond2', 'arg2', 'cond3', 'arg3', 'cond4', 'arg4', 'name', 'retry', 'level', 'id',
                               'cond5', 'arg5', 'cond6', 'arg6', 'cond7', 'arg7', 'cond8', 'arg8' }) do
            local v = r[key]
            if v ~= nil and type(v) ~= 'string' then
                return nil, 'rule ' .. i .. ': ' .. key .. ' is not text'
            end

            poolAdd(v)
        end

        -- (format 12) the scope, the subjects of conditions 5-8 and the tactic names
        if r.scope ~= nil and SCOPE_IX[r.scope] == nil then
            return nil, 'rule ' .. i .. ': unknown scope ' .. tostring(r.scope)
        end

        for _, key in ipairs(WIDE_SUBJECTS) do
            if r[key] ~= nil and SUBJECT_IX[r[key]] == nil then
                return nil, 'rule ' .. i .. ': unknown condition subject ' .. tostring(r[key])
            end
        end

        for _, key in ipairs({ 'tacticsIn', 'tacticsNot' }) do
            local names = tacticList(r[key])
            if #names > 32 then
                return nil, 'rule ' .. i .. ' names too many tactics'
            end

            for _, name in ipairs(names) do
                poolAdd(name)
            end
        end
        poolAdd(r.gs)
        poolAdd(r.gss)
    end

    for _, mode in ipairs(C.GEAR_MODES) do
        poolAdd(gear[mode])
    end

    for _, s in ipairs(pool) do
        if #s > C.MAX_TEXT then
            return nil, 'a name in the Rule Set is too long for a code'
        end
    end

    local w = writer()
    w.bits(5, JOB_IX[d.job] - 1)
    w.text(d.name or '')
    w.bits(6, #d.rules - 1)
    w.varint(#pool)
    for _, s in ipairs(pool) do
        w.text(s)
    end

    local function token(v)
        if v == nil or v == '' then
            w.varint(0)
        elseif isNumberText(v) then
            w.varint(1)
            w.varint(tonumber(v))
        elseif VOCAB_IX[v] then
            w.varint(1 + VOCAB_IX[v])
        else
            w.varint(1 + #C.VOCABULARY + poolIx[v])
        end
    end

    local function roleBits(list)
        local bits = 0
        for role in string.gmatch(list or '', '[^%.]+') do
            local ix = ROLE_IX[role]
            if ix == nil then
                return nil
            end

            bits = bits + 2 ^ (ix - 1)
        end

        return bits
    end

    if version >= 10 then
        for _, mode in ipairs(C.GEAR_MODES) do
            token(gear[mode])
        end
    end

    for i, r in ipairs(d.rules) do
        w.bits(1, r.on == false and 0 or 1)
        token(r.target)
        local inc, exc = roleBits(r.rolesIn), roleBits(r.rolesOut)
        if inc == nil or exc == nil then
            return nil, 'rule ' .. i .. ' has an unknown role'
        end

        if inc + exc > 0 then
            w.bits(1, 1)
            w.bits(version >= 9 and 5 or 4, inc)
            w.bits(version >= 9 and 5 or 4, exc)
        else
            w.bits(1, 0)
        end

        for _, key in ipairs(FIELDS) do
            token(r[key])
        end

        w.bits(version >= 6 and 5 or 3, KIND_IX[r.kind] - 1)
        token(r.name)
        token(r.retry)
        token(r.level)
        token(r.id)
        if version >= 2 then
            local more = needsMore(r)
            w.bits(1, more and 1 or 0)
            if more then
                for _, key in ipairs(MORE_FIELDS) do
                    token(r[key])
                end

                for _, key in ipairs(SUBJECT_KEYS) do
                    w.bits(version >= 9 and 3 or 2, r[key] and SUBJECT_IX[r[key]] or 0)
                end

                w.bits(1, r.wake == true and 1 or 0)
                if version >= 3 then
                    for _, key in ipairs(C.OR_KEYS) do
                        w.bits(1, r[key] == true and 1 or 0)
                    end
                end

                if version >= 4 then
                    w.bits(1, r.ooc == true and 1 or 0)
                end

                if version >= 5 then
                    w.bits(1, r.early == true and 1 or 0)
                end
            end
        end

        if version >= 10 then
            token(r.gs)
        end

        if version >= 11 then
            token(r.gss)
        end

        -- (format 12, alliances) after the gear sets: one bit, then the wide fields
        do
            local wide = version >= 12 and needsWide(r)
            if version >= 12 then
                w.bits(1, wide and 1 or 0)
            end

            if wide then
                for _, key in ipairs(WIDE_FIELDS) do
                    token(r[key])
                end

                for _, key in ipairs(WIDE_SUBJECTS) do
                    w.bits(3, r[key] and SUBJECT_IX[r[key]] or 0)
                end

                for _, key in ipairs(WIDE_ORS) do
                    w.bits(1, r[key] == true and 1 or 0)
                end

                w.bits(3, r.scope and SCOPE_IX[r.scope] or 0)
                w.bits(1, r.turn == true and 1 or 0)
                w.bits(1, r.free2hr == true and 1 or 0)
                for _, key in ipairs({ 'tacticsIn', 'tacticsNot' }) do
                    local names = tacticList(r[key])
                    w.bits(6, #names)
                    for _, name in ipairs(names) do
                        token(name)
                    end
                end
            end
        end
    end

    local bytes = w.finish()
    local h = check(bytes)
    for i = 3, 0, -1 do
        bytes[#bytes + 1] = math.floor(h / 256 ^ i) % 256
    end

    local code = C.PREFIX .. C.wire(version) .. C.base58(bytes) -- (the format is ONE character: 10 is "A")
    if #code > C.MAX_CODE then
        return nil, 'the Rule Set is too large for one code'
    end

    return code
end

-- how a format is written after GS: ONE character, its digit, and from format 10 on a letter (10 = "A", 11 = "B", 12 = "C", 13 = "D")
function C.wire(format)
    if format < 10 then
        return tostring(format)
    end

    return string.char(string.byte('A') + format - 10)
end

-- true when the (cleaned) text looks like a share code (GS<digits>...), so the editor knows which reader to use
function C.looks_like(text)
    return type(text) == 'string' and string.match(text, '^' .. C.PREFIX .. '[%dA-Z]') ~= nil and not string.find(text, '|', 1, true)
end

-- the code (spaces, line breaks and ` around or inside are ignored) -> { job, name, rules = editor rows }, or nil + why
function C.decode(text)
    if type(text) ~= 'string' then
        return nil, 'nothing to read'
    end

    local clean = string.gsub(text, '[%s`]', '')
    if #clean > C.MAX_CODE then
        return nil, 'the code is longer than any Rule Set code (' .. #clean .. ' characters)'
    end

    local version, body = string.match(clean, '^' .. C.PREFIX .. '([%dA-Z])(.*)$')
    if version == nil then
        return nil, string.format('this is not a Gambits share code (it starts with %s and a digit or a letter A-%s)', C.PREFIX,
            C.wire(C.VERSION))
    end

    local format = tonumber(version)
    if format == nil then -- (format 10 and later: one letter, 10 = "A")
        format = 10 + string.byte(version) - string.byte('A')
    end

    if format == 0 then -- (GS0 and one more character: the alliance test build before v0.4.27 wrote its formats so)
        return nil, 'this code was made by an alliance test build of Gambits before v0.4.27: make the code again with this one'
    end

    if format < 1 or format > C.VERSION then
        return nil, string.format('this code was made by a newer Gambits (format %d); this one reads formats 1-%d: update Gambits',
            format, C.VERSION)
    end

    if #body < 6 then
        return nil, 'the code is too short (it was cut)'
    end

    local bytes, why = C.unbase58(body)
    if bytes == nil then
        return nil, why
    end

    if #bytes < 5 then
        return nil, 'the code is too short (it was cut)'
    end

    local payload = {}
    for i = 1, #bytes - 4 do
        payload[i] = bytes[i]
    end

    local want = 0
    for i = #bytes - 3, #bytes do
        want = want * 256 + bytes[i]
    end

    if check(payload) ~= want then
        return nil, 'the check number does not match: the code was cut or changed on the way (copy all of it again)'
    end

    local ok, result = pcall(function()
        local r = reader(payload, #payload * 8)
        local job = C.JOBS[r.bits(5) + 1]
        if job == nil then
            error('unknown job in the code', 0)
        end

        local name = r.text(24)
        local count = r.bits(6) + 1
        local poolSize = r.varint()
        if poolSize > 4 * 11 * C.MAX_RULES then
            error('the code has too many names', 0)
        end

        local pool = {}
        for i = 1, poolSize do
            pool[i] = r.text(C.MAX_TEXT)
        end

        local function token()
            local t = r.varint()
            if t == 0 then
                return nil
            elseif t == 1 then
                return string.format('%d', r.varint())
            elseif t <= 1 + #C.VOCABULARY then
                return C.VOCABULARY[t - 1]
            end

            local s = pool[t - 1 - #C.VOCABULARY]
            if s == nil then
                error('the code names something that is not in it', 0)
            end

            return s
        end

        local function roleText(bits)
            local out = {}
            for i, role in ipairs(C.ROLES) do
                if math.floor(bits / 2 ^ (i - 1)) % 2 == 1 then
                    out[#out + 1] = role
                end
            end

            return #out > 0 and table.concat(out, '.') or nil
        end

        -- (format 10) the names of the gear sets for Fighting, Idle and Resting
        local gear = nil
        local function gearToken(what)
            local name = token()
            if name ~= nil and not C.gearName(name) then
                error('the code has a gear set name that is not one (' .. what .. ')', 0)
            end

            return name
        end

        if format >= 10 then
            gear = {}
            for _, mode in ipairs(C.GEAR_MODES) do
                gear[mode] = gearToken(mode)
            end

            if next(gear) == nil then
                gear = nil
            end
        end

        local rules = {}
        for i = 1, count do
            local row = { on = r.bits(1) == 1 }
            row.target = token()
            if r.bits(1) == 1 then
                local width = format >= 9 and #C.ROLES or C.ROLES_OLD
                row.rolesIn, row.rolesOut = roleText(r.bits(width)), roleText(r.bits(width))
            end

            for _, key in ipairs(FIELDS) do
                row[key] = token()
            end

            local kindIx = r.bits(format >= 6 and 5 or 3) + 1
            row.kind = kindIx <= (format >= 15 and #C.KINDS or format >= 7 and C.KINDS_7 or format >= 6 and C.KINDS_6 or C.KINDS_OLD) and C.KINDS[kindIx] or nil
            if row.kind == nil or (row.kind == 'burstcap' and format < 2) then
                error('unknown action kind in rule ' .. i, 0)
            end

            row.name, row.retry, row.level, row.id = token(), token(), token(), token()
            if format >= 2 and r.bits(1) == 1 then
                for _, key in ipairs(MORE_FIELDS) do
                    row[key] = token()
                end

                for _, key in ipairs(SUBJECT_KEYS) do
                    local ix = r.bits(format >= 9 and 3 or 2)
                    if ix > (format >= 9 and #C.SUBJECTS or format >= 3 and 3 or 2) then
                        error('unknown condition subject in rule ' .. i, 0)
                    end

                    row[key] = ix > 0 and C.SUBJECTS[ix] or nil
                end

                row.wake = r.bits(1) == 1 or nil
                if format >= 3 then
                    for _, key in ipairs(C.OR_KEYS) do
                        row[key] = r.bits(1) == 1 or nil
                    end
                end

                if format >= 4 then
                    row.ooc = r.bits(1) == 1 or nil
                end

                if format >= 5 then
                    row.early = r.bits(1) == 1 or nil
                end
            end

            if format >= 10 then
                row.gs = gearToken('rule ' .. i)
            end

            if format >= 11 then
                row.gss = gearToken('rule ' .. i .. ', the start')
            end

            if format >= 12 and r.bits(1) == 1 then -- (format 12, alliances) the wide fields, after the gear sets
                for _, key in ipairs(WIDE_FIELDS) do
                    row[key] = token()
                end

                for _, key in ipairs(WIDE_SUBJECTS) do
                    local ix = r.bits(3)
                    if ix > #C.SUBJECTS then
                        error('unknown condition subject in rule ' .. i, 0)
                    end

                    row[key] = ix > 0 and C.SUBJECTS[ix] or nil
                end

                for _, key in ipairs(WIDE_ORS) do
                    row[key] = r.bits(1) == 1 or nil
                end

                local scope = r.bits(3)
                if scope > #SCOPE_OF then
                    error('unknown scope in rule ' .. i, 0)
                end

                row.scope = scope > 0 and SCOPE_OF[scope] or nil
                row.turn = r.bits(1) == 1 or nil
                row.free2hr = r.bits(1) == 1 or nil
                for _, key in ipairs({ 'tacticsIn', 'tacticsNot' }) do
                    local names = {}
                    for n = 1, r.bits(6) do
                        names[n] = token()
                        if type(names[n]) ~= 'string' or not string.match(names[n], '^[a-z][a-z0-9]*$') then
                            error('a tactic name in rule ' .. i .. ' is not a lower-case word', 0)
                        end
                    end

                    row[key] = #names > 0 and table.concat(names, '.') or nil
                end
            end

            rules[i] = row
        end

        if #payload * 8 - r.pos >= 8 then
            error('the code has data left over (it was changed)', 0)
        end

        return { job = job, name = name, rules = rules, gear = gear }
    end)

    if not ok then
        return nil, tostring(result)
    end

    return result
end

return C
