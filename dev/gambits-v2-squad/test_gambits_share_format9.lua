-- Share code format 9 (2026-12-14): conditions about Its pet and the role Healer as a filter can be shared. No game, no server.
--   luajit test_gambits_share_format9.lua <kit>/addons-src/Gambits [an older share_code.lua (format 8)]
-- With the older file: sets without the two keep their code byte for byte, and the older file asks for an update on a GS9 code.
local ADDON_DIR, OLD = assert(arg[1], 'usage: test_gambits_share_format9.lua addon-dir [older share_code.lua]'), arg[2]
package.path = ADDON_DIR .. '/?.lua;' .. package.path
local M, C = dofile(ADDON_DIR .. '/squad_editor.lua'), dofile(ADDON_DIR .. '/share_code.lua')
M.init({ now = function() return 0 end, queue_command = function() end, addon_data = dofile(ADDON_DIR .. '/gambits_data.lua'),
         get_pref = function() end, set_pref = function() end })
M._S.server = { version = 12, maxRules = 32, maxLine = 120, maxChunks = 64, caps = { subj = true, pet1 = true, noteco1 = true, rcond = true, logic1 = true } }
local passed, failed = 0, 0
local function check(c, l) if c then passed = passed + 1 else failed = failed + 1; io.write('FAIL: ', l, '\n') end end
local function same(a, b) -- the same fields with the same values
    for k, v in pairs(a) do if b[k] ~= v then return false, k end end
    for k, v in pairs(b) do if a[k] ~= v then return false, k end end
    return true
end
local function trip(label, rules, want, job)
    local code, why = C.encode({ job = job or 'BST', name = 'Set', rules = rules })
    check(code ~= nil and code:sub(1, 3) == want, label .. ': ' .. want .. ' - ' .. tostring(code or why))
    local back, why2 = C.decode(code or '')
    check(back ~= nil and #back.rules == #rules, label .. ': read again - ' .. tostring(why2))
    for i, r in ipairs(back and back.rules or {}) do
        local ok, key = same(rules[i], r)
        check(ok, label .. ': rule ' .. i .. ' comes back as it was - ' .. tostring(key))
    end
    return code
end
local function row(t) if t.on == nil then t.on = true end return t end

-- Its pet, in each of the four places
for place = 1, 4 do
    local r = row({ target = 'SELF', kind = 'pet', name = 'REWARD' })
    for i = 1, place do r[i == 1 and 'cond' or 'cond' .. i], r[i == 1 and 'arg' or 'arg' .. i] = 'HPP_LT', tostring(40 + i) end
    r['of' .. place] = 'PET'
    trip('its pet, condition ' .. place, { r }, 'GS9')
end
-- Healer as a filter, with every target that has roles
for _, target in ipairs({ 'TANK', 'MELEE', 'CASTER', 'RANGED' }) do
    for _, key in ipairs({ 'rolesIn', 'rolesOut' }) do
        trip(target .. ' ' .. key .. ' Healer', { row({ target = target, [key] = 'HEALER', cond = 'HPP_LT', arg = '50', kind = 'family', name = 'CURE' }) }, 'GS9', 'WHM')
    end
end
trip('all roles', { row({ target = 'HEALER', rolesIn = 'TANK.MELEE', rolesOut = 'CASTER.RANGED', cond = 'ALWAYS', kind = 'spell', name = 'HASTE' }),
                    row({ target = 'TANK', rolesIn = 'MELEE.HEALER', rolesOut = 'CASTER.RANGED', cond = 'ALWAYS', kind = 'spell', name = 'HASTE' }) }, 'GS9', 'WHM')
-- beside everything the earlier formats added, and beside ordinary rules
local mixed = { row({ target = 'TARGET', cond = 'TP_GTE', arg = '1000', of1 = 'SELF', cond2 = 'HPP_LT', arg2 = '50', of2 = 'PET', cond3 = 'HATE_LT', arg3 = '80',
                      cond4 = 'STATUS', arg4 = 'HASTE', of3 = 'ENEMY', of4 = 'ENEMY_TARGET', or2 = true, or4 = true, wake = true, ooc = true, early = true,
                      kind = 'sata', name = 'BEST', retry = '30', level = '40', id = 'x-1' }),
                row({ on = false, target = 'PARTY', cond = 'HPP_LT', arg = '50', kind = 'family', name = 'CURE' }),
                row({ target = 'TANK', rolesOut = 'HEALER', cond = 'ALWAYS', kind = 'burstcap', name = '3' }) }
local code = trip('everything at once', mixed, 'GS9')
-- the editor's own Export and Import
local draft = { job = 'BST', name = 'Pet set', rules = { row({ target = 'SELF', cond = 'HPP_LT', arg = '50', of1 = 'PET', kind = 'pet', name = 'REWARD' }),
                                                       row({ target = 'TANK', rolesIn = 'HEALER', cond = 'HPP_LT', arg = '50', kind = 'family', name = 'CURE' }) } }
local out, why = M.export_code(draft)
check(out ~= nil and out:sub(1, 3) == 'GS9', 'Export: ' .. tostring(out or why))
local got, problems = M.parse_import(out or '')
check(got ~= nil, 'Import: ' .. tostring(type(problems) == 'table' and problems[1] or problems))
for i, r in ipairs(got and got.draft.rules or {}) do
    check(M.encode_rule(r) == M.encode_rule(draft.rules[i]), 'Import gives rule ' .. i .. ' back: ' .. M.rule_summary(r))
end
-- every subject and role of the editor has a place in a code
for of in pairs(M.SUBJECT_SUFFIX) do
    check(C.encode({ job = 'WAR', name = 'x', rules = { row({ target = 'SELF', cond = 'HPP_LT', arg = '5', of1 = of, kind = 'ranged' }) } }) ~= nil, 'subject ' .. of)
end
for _, role in ipairs(M.ROLE_ORDER) do
    check(C.encode({ job = 'WAR', name = 'x', rules = { row({ target = 'TANK', rolesOut = role, cond = 'ALWAYS', kind = 'ranged' }) } }) ~= nil, 'role ' .. role)
end
-- refused: cut, changed, a subject that does not exist, the next format
check(C.decode(code:sub(1, -4)) == nil, 'a cut code')
-- (v0.4.27: one letter past 9, A = 10 gear sets; v0.4.29: B = 11 the start set, C = 12 and D = 13 the alliance formats; E = 14, F = 15 Keep buffs up and Weaken enemy; GSG is the next format)
check(select(2, C.decode('GSG' .. code:sub(4))):find('newer Gambits', 1, true), 'GSG (the next format) asks for an update')
check(C.encode({ job = 'WAR', name = 'x', rules = { row({ target = 'SELF', cond = 'ALWAYS', of1 = 'NOBODY', kind = 'ranged' }) } }) == nil, 'an unknown subject')

if OLD then
    local O = dofile(OLD)
    check(O.VERSION == 8, 'the older file writes format 8')
    check(tostring(select(2, O.decode('GS01' .. code:sub(4)))):find('update Gambits', 1, true) ~= nil, 'the older Gambits asks for an update on a format 10 code (GS01)')
    local _, oldWhy = O.decode(code)
    check(tostring(oldWhy):find('update Gambits', 1, true) ~= nil, 'the older Gambits: ' .. tostring(oldWhy))
    math.randomseed(9)
    local conds, formats, different, unread = { 'HPP_LT', 'STATUS', 'MB_AVAILABLE', 'HATE_LT' }, {}, 0, 0
    for n = 1, 600 do
        local r = row({ target = n % 2 == 0 and 'TANK' or 'PARTY', kind = C.KINDS[math.random(n % 3 == 0 and 6 or #C.KINDS)], name = 'CURE' })
        for i = 1, math.random(1, n % 5 == 0 and 4 or 2) do
            local k = i == 1 and '' or i
            r['cond' .. k], r['arg' .. k] = conds[math.random(n % 4 == 0 and 4 or 3)], tostring(math.random(99))
            if n % 3 == 1 then r['of' .. i] = C.SUBJECTS[math.random(3)] end
            if i > 1 and n % 7 == 0 then r['or' .. i] = true end
        end
        if n % 2 == 0 then r.rolesIn, r.rolesOut = 'MELEE', 'CASTER.RANGED' end
        if n % 11 == 0 then r.ooc = true end
        if n % 13 == 0 then r.early = true end
        local set = { job = 'WHM', name = 'Old', rules = { r } }
        local a, b = C.encode(set), O.encode(set)
        if a == nil or a ~= b then different = different + 1 end
        if b == nil or C.decode(b) == nil or not same(C.decode(b).rules[1], O.decode(b).rules[1]) then unread = unread + 1 end
        formats[(b or '???'):sub(1, 3)] = true
    end
    local n = 0
    for _ in pairs(formats) do n = n + 1 end
    check(different == 0, 'sets without the two keep their code byte for byte: ' .. different .. ' differ')
    check(unread == 0 and n == 8, 'codes of all 8 older formats are read as before: ' .. unread .. ' are not, ' .. n .. ' formats')
end

print(string.format('%d checks passed, %d failed', passed, failed))
os.exit(failed == 0 and 0 or 1)
