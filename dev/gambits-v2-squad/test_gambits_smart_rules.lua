-- (2026-12-26, Gambits 0.4.67) "Keep buffs up", "Weaken enemy", (0.4.68) "Regen to fit" and "Curaga to fit": the tick boxes, what a new rule starts with, the editor's check
-- against the server's, a save through the real server modules and back, and the share code. SIMULATION: the real add-on and
-- server modules on the stand-in game of test_gambitsv2_addon.lua.
--   luajit test_gambits_smart_rules.lua <server>/modules/custom/lua <server>/scripts/globals/gambits.lua
--                                       <server>/scripts/enum/job_ability.codegen.lua <kit>/addons-src/Gambits <work folder> <server>
local here = (arg and arg[0] and arg[0]:match('^(.*)[/\\][^/\\]*$')) or '.'
local f = assert(io.open(here .. '/test_gambitsv2_addon.lua', 'rb'))
local base = f:read('*a'):gsub('\r\n', '\n')
f:close()
local cut = assert(base:find('\nevents.load.gv2_load()\n', 1, true), 'test_gambitsv2_addon.lua: the load line was not found')
local body = [==[
do
passed, failed = 0, 0
gui.TextDisabled = gui.TextUnformatted -- (the stand-in game has none)
gui.BeginDisabled = function(off) gui.off = off end
gui.EndDisabled = function() gui.off = false end
for _, name in ipairs({ 'SquadSmartPickEngine', 'SquadSmartKeepEngine', 'SquadSmartFitEngine', 'SquadRefreshEarlyEngine', 'SquadAlsoOocEngine', 'SquadCondSubjectEngine' }) do
    rawset(_G, name, function() return 1 end)
end
local S = Ed._S
local Store = require('modules/custom/lua/squad_rulesets_store')
package.path = LUA_DIR:sub(1, -#'/modules/custom/lua' - 1) .. '/?.lua;' .. package.path
local Smart = require('modules/custom/lua/squad_smart')
local Rs = require('modules/custom/lua/squad_rulesets')
local function quiet() return not Ed.busy() and S.apply == nil and not S.pendingApply and not S.afterSaveRun and S.progress == nil end
local function settle() run_until(quiet, 60) end
cmd('/gv2')
settle()
Ed.refresh()
settle()
check(Ed.cap('smart3') and Ed.cap('smart4'), 'the server says smart3 and smart4')

section('the tables are the server\'s')
do
    local function same(mine, theirs)
        local n = 0
        for _, row in ipairs(mine) do
            for _, b in ipairs(theirs) do
                if b.bit == row[1] and b.name == row[2]:upper():gsub(' ', '_') and (b.own == true) == (row[4] == true) then n = n + 1 end
            end
        end
        return n == #mine and n == #theirs
    end
    check(same(Ed.KEEP_BUFFS, Smart.BUFFS), 'sixteen buffs: bit, name, on itself only')
    check(same(Ed.WEAKENS, Smart.WEAKEN), 'seven enfeebles: bit, name')
    -- the jobs, from the server's spell data: whoever learns the lowest tier by level 75
    local y = assert(io.open(LUA_DIR:gsub('modules[/\\]custom[/\\]lua$', '') .. 'data/spells.yaml', 'rb'))
    local text = y:read('*a'):gsub('\r\n', '\n')
    y:close()
    for _, list in ipairs({ Ed.KEEP_BUFFS, Ed.WEAKENS }) do
        for _, row in ipairs(list) do
            local block = text:match('\n  ' .. row[2]:lower():gsub(' ', '_') .. ':\n(.-)\n%s*\n') or ''
            local want, got = {}, {}
            for job, level in (block:match('jobs:%s*{(.-)}') or ''):gmatch('(%a+): (%d+)') do
                if tonumber(level) <= 75 then want[#want + 1] = job:upper() .. level end
            end
            for job in row[3]:gmatch('%w+') do got[#got + 1] = job end
            table.sort(want) table.sort(got)
            check(#want > 0 and table.concat(want, ' ') == table.concat(got, ' '), row[2] .. ': ' .. table.concat(got, ' ') .. ', the data says ' .. table.concat(want, ' '))
        end
    end
end

section('a new rule')
local function new(job, kind, target)
    Ed.new_set(job)
    local r = { on = true, target = target or 'PARTY', cond = 'ALWAYS', kind = 'family', name = 'CURE' }
    S.draft.rules, S.sel = { r }, 1
    Ed.set_action(r, kind)
    return r
end
local r = new('RDM', 'keepbuffs')
check(r.name == '12' and r.target == 'PARTY' and r.ooc == true, 'Keep buffs up starts with Protect and Shell on the party, also out of combat - ' .. tostring(r.name))
r = new('RDM', 'weaken')
check(r.name == '13' and r.target == 'TARGET' and not r.ooc, 'Weaken enemy with Dia, Slow and Paralyze on the enemy, pausing after resists - ' .. tostring(r.name))
Ed.set_action(r, 'keepbuffs')
check(r.target == 'PARTY', 'and back: the party again')
r = new('BLM', 'weaken')
check(r.name == '2', 'a Black Mage starts with what it has: Bio - ' .. tostring(r.name))
r = new('BLM', 'keepbuffs')
check(r.name == '4096' and r.target == 'SELF', '... and Ice Spikes on itself - ' .. tostring(r.name) .. ' ' .. tostring(r.target))
check(#Ed.smart_rows('weaken', 0, 'SCH') == 0 and #Ed.smart_rows('weaken', 0, 'SCH', 'RDM') == 7, 'a Scholar has no Weaken enemy of its own')
check(#Ed.smart_rows('keepbuffs', 0, 'WAR') == 0 and #Ed.smart_rows('keepbuffs', 1, 'WAR') == 1, 'a job without any: only what is ticked already')

section('the tick boxes')
local function click(label) gui.clicks[label] = true Ed.smart_picker(r, 100) gui.clicks[label] = nil end
r = new('RDM', 'keepbuffs')
S.server.caps = S.server.caps or {}
Ed.smart_picker(r, 100)
check(r.name == '12', 'drawing changes nothing')
click('Haste##gsq-smart-1')
check(r.name == '13', 'Haste ticked')
click('Phalanx##gsq-smart-256')
check(r.name == '13', 'Phalanx cannot be ticked for the party')
click('All##gsq-smart-all')
check(r.name == '31', 'All: the five for others - ' .. r.name)
r.target = 'SELF'
click('Phalanx##gsq-smart-256')
check(r.name == '287', '... it can for itself')
click('None##gsq-smart-none')
check(r.name == '0', 'None')
r = new('RDM', 'weaken')
click('Bio##gsq-smart-2')
check(r.name == '14', 'Bio takes the place of Dia - ' .. r.name)
click('Dia##gsq-smart-1')
check(r.name == '13', 'and Dia of Bio')
click('All##gsq-smart-all')
check(r.name == '125', 'All: without Bio - ' .. r.name)
r.name = '269'
Ed.smart_picker(r, 100)
check(r.name == '269', 'the resist choice is kept')
click('Slow##gsq-smart-4')
check(r.name == '265', '... when a tick changes')

section('only what can be cast (0.4.69, the owner: SMN75/WHM37 was offered Haste and Auspice)')
do
    local realMate, realBox, realText, drawn, said = Ed.mate, gui.Checkbox, gui.TextColored, {}, ''
    gui.Checkbox = function(label) drawn[#drawn + 1] = label:gsub('##.*', '') return false end
    gui.TextColored = function(c, text) said = said .. tostring(text) .. '|' return realText and realText(c, text) end
    local function look(job, level, sub, subLevel, kind, name, target)
        Ed.mate = function() return { slot = 1, job = job, level = level, sub = sub, subLevel = subLevel } end
        local rule = new(job, kind, target)
        rule.name, rule.target = name, target
        drawn, said = {}, ''
        Ed.smart_picker(rule, 100)
        return table.concat(drawn, ', ')
    end
    for _, c in ipairs({
        { 'SMN', 75, 'WHM', 37, 'keepbuffs', '12', 'TANK', 'Protect, Shell, Regen' },
        { 'SMN', 75, 'WHM', 37, 'keepbuffs', '12', 'SELF', 'Protect, Shell, Regen, Protectra, Shellra, Stoneskin, Blink, Aquaveil, Reraise' },
        { 'SMN', 75, 'WHM', 37, 'keepbuffs', '13', 'TANK', 'Haste (not usable), Protect, Shell, Regen' },
        { 'SMN', 75, 'WHM', 50, 'keepbuffs', '12', 'TANK', 'Haste, Protect, Shell, Regen' },
        { 'SMN', 40, 'WHM', 20, 'keepbuffs', '12', 'TANK', 'Protect, Shell, Regen (Lv 21)' },
        { 'WHM', 30, 'BLM', 15, 'keepbuffs', '12', 'TANK', 'Haste (Lv 40), Protect, Shell, Regen' },
        { 'WHM', 75, 'BLM', 37, 'keepbuffs', '268', 'TANK', 'Haste, Protect, Shell, Regen, Phalanx (not usable)' },
        { 'RDM', 75, 'WHM', 37, 'keepbuffs', '268', 'TANK', 'Haste, Refresh, Protect, Shell, Regen, Phalanx (Self only)' },
        { 'SMN', 75, 'WHM', 37, 'weaken', '13', 'TARGET', 'Dia, Slow, Paralyze' },
    }) do
        local got = look(c[1], c[2], c[3], c[4], c[5], c[6], c[7])
        check(got == c[8], c[1] .. c[2] .. '/' .. c[3] .. c[4] .. ' ' .. c[5] .. ' ' .. c[6] .. ' on ' .. c[7] .. ': ' .. got)
    end
    look('SMN', 75, 'WHM', 37, 'keepbuffs', '12', 'TANK')
    check(said:find('With the target Self also:', 1, true) and said:find('Protectra, Shellra, Stoneskin', 1, true) and not said:find('Auspice', 1, true), 'one line names what the target Self adds - ' .. said)
    look('SMN', 75, 'WHM', 37, 'keepbuffs', '12', 'SELF')
    check(not said:find('With the target Self', 1, true), '... and not when it is Self')
    check(Ed.fit_job_ok('regenfit', 'SMN', 'WHM', 37) and not Ed.fit_job_ok('regenfit', 'SMN', 'WHM', 15), 'Regen to fit by the support job\'s level')
    Ed.mate, gui.Checkbox, gui.TextColored = realMate, realBox, realText
end

section('check: the editor says what the server says')
for _, c in ipairs({
    { 'keepbuffs', '12', 'PARTY', true }, { 'keepbuffs', '0', 'PARTY', false }, { 'keepbuffs', '256', 'PARTY', false }, { 'keepbuffs', '256', 'SELF', true },
    { 'keepbuffs', '260', 'TANK', true }, { 'keepbuffs', '12', 'TARGET', false }, { 'keepbuffs', '65535', 'SELF', true }, { 'keepbuffs', '12', 'ENEMY_ADD', false },
    { 'keepbuffs', '12', 'PARTY_DEAD', false }, { 'keepbuffs', '12', 'PARTY_FALLEN', false },
    { 'weaken', '13', 'TARGET', true }, { 'weaken', '269', 'ENEMY_ADD', true }, { 'weaken', '3', 'TARGET', false }, { 'weaken', '128', 'TARGET', false },
    { 'weaken', '397', 'TARGET', false }, { 'weaken', '13', 'PARTY', false }, { 'weaken', '13', 'SELF', false },
}) do
    local rule = { kind = c[1], name = c[2], target = c[3] }
    local mine, theirs = Ed.smart_problem(rule), Rs.smartProblem(c[1], tonumber(c[2]), c[3])
    check((mine == nil) == c[4] and (theirs == nil) == c[4], table.concat({ c[1], c[2], c[3] }, ' ') .. ': ' .. tostring(mine) .. ' / ' .. tostring(theirs))
end
rawset(_G, 'SquadSmartKeepEngine', nil)
check(tostring(Rs.smartProblem('weaken', 13, 'TARGET')):find('updated map server', 1, true) ~= nil, 'an older map server refuses it')
rawset(_G, 'SquadSmartKeepEngine', function() return 1 end)

section('texts')
check(Ed.smart_text('keepbuffs', '269', 'SELF') == 'Haste, Protect, Shell, Phalanx', 'on itself: all - ' .. Ed.smart_text('keepbuffs', '269', 'SELF'))
check(Ed.smart_text('keepbuffs', '269', 'PARTY') == 'Haste, Protect, Shell', 'on the party: without Phalanx')
check(Ed.smart_text('weaken', '269') == 'Dia, Slow, Paralyze', 'the resist choice is no spell')
check(Ed.scope_allowed({ kind = 'keepbuffs', name = '1' }) == true and Ed.scope_allowed({ kind = 'keepbuffs', name = '18' }) == false, 'Haste reaches the alliance, Refresh and Regen do not')

section('Regen to fit and Curaga to fit')
r = new('WHM', 'regenfit')
check(r.target == 'PARTY' and r.cond == 'HPP_LT' and r.arg == '90' and r.name == nil and Ed.action_text(r) == 'Regen to fit', 'Regen to fit starts with HP below 90% - ' .. Ed.action_text(r))
r = { on = true, target = 'TANK', cond = 'HPP_LT', arg = '60', kind = 'family', name = 'REGEN' }
Ed.set_action(r, 'regenfit')
check(r.target == 'TANK' and r.arg == '60', 'a target and a condition chosen already are kept')
r = new('WHM', 'curagafit', 'TARGET')
check(r.target == 'PARTY' and r.cond == 'ALWAYS' and r.name == '3' and Ed.action_text(r) == 'Curaga to fit [at least 3 hurt]', 'Curaga to fit: three hurt members, no condition, the party - ' .. Ed.action_text(r))
check(Ed.fit_job_ok('regenfit', 'RDM') and Ed.fit_job_ok('regenfit', 'PLD', 'WHM') and not Ed.fit_job_ok('regenfit', 'BLM', 'RNG')
    and Ed.fit_job_ok('curagafit', 'BLM', 'WHM') and not Ed.fit_job_ok('curagafit', 'RDM', 'BLM'), 'offered to the jobs that have the spells')
for kind, spell in pairs({ regenfit = 'regen', curagafit = 'curaga' }) do
    local y = assert(io.open(LUA_DIR:gsub('modules[/\\]custom[/\\]lua$', '') .. 'data/spells.yaml', 'rb'))
    local block = y:read('*a'):gsub('\r\n', '\n'):match('\n  ' .. spell .. ':\n(.-)\n%s*\n') or ''
    y:close()
    local n = 0
    for job in (block:match('jobs:%s*{(.-)}') or ''):gmatch('(%a+): %d+') do
        n = n + (Ed.fit_job_ok(kind, job:upper()) and 1 or 100)
    end
    check(n == select(2, Ed.FIT_JOBS[kind]:gsub('%a+', '')), kind .. ': the jobs are the ones in the spell data - ' .. n)
end
for _, c in ipairs({
    { 'regenfit', nil, 'PARTY', true }, { 'regenfit', nil, 'SELF', true }, { 'regenfit', nil, 'PARTY_LOWEST_HPP', true }, { 'regenfit', nil, 'TARGET', false }, { 'regenfit', nil, 'PARTY_FALLEN', false },
    { 'curagafit', '3', 'PARTY', true }, { 'curagafit', '2', 'SELF', true }, { 'curagafit', '6', 'TANK', true }, { 'curagafit', '1', 'PARTY', false }, { 'curagafit', '7', 'PARTY', false },
    { 'curagafit', nil, 'PARTY', false }, { 'curagafit', '3', 'ENEMY_ADD', false },
}) do
    local mine, theirs = Ed.fit_problem({ kind = c[1], name = c[2], target = c[3] }), Rs.fitProblem(c[1], tonumber(c[2] or ''), c[3])
    check((mine == nil) == c[4] and (theirs == nil) == c[4], table.concat({ c[1], tostring(c[2]), c[3] }, ' ') .. ': ' .. tostring(mine) .. ' / ' .. tostring(theirs))
end
rawset(_G, 'SquadSmartFitEngine', nil)
check(tostring(Rs.fitProblem('regenfit', nil, 'PARTY')):find('updated map server', 1, true) ~= nil, 'an older map server refuses it')
rawset(_G, 'SquadSmartFitEngine', function() return 1 end)
check(Ed.scope_allowed({ kind = 'regenfit' }) ~= true and Ed.scope_allowed({ kind = 'curagafit', name = '3' }) ~= true
    and Rs.scopeWide({ 'regenfit' }) ~= true and Rs.scopeWide({ 'curagafit', 3 }) ~= true, 'both stay in the own party')
check(Ed.reach_note({ kind = 'regenfit' }):find('^Regen can') ~= nil and Ed.reach_note({ kind = 'curagafit', name = '3' }):find('^Curaga can') ~= nil, '... and the Reach field says why')

section('saved and loaded, and a share code')
Ed.new_set('RDM')
S.draft.name, S.draft.dirty = 'Two rules', true
S.draft.rules = {
    { on = true, target = 'PARTY', cond = 'ALWAYS', kind = 'keepbuffs', name = '12', ooc = true, early = true },
    { on = true, target = 'TARGET', cond = 'ALWAYS', kind = 'weaken', name = '269' },
    { on = true, target = 'PARTY', cond = 'HPP_LT', arg = '85', kind = 'regenfit' },
    { on = true, target = 'PARTY', cond = 'ALWAYS', kind = 'curagafit', name = '3' },
}
Ed.save()
settle()
local num = S.draft.num
local kept = num > 0 and Store.findByNum(Store.readRaw(Store.PATH), num) or nil
check(kept ~= nil and kept.rules[1].action[1] == 'keepbuffs' and kept.rules[1].action[2] == 12 and kept.rules[1].ooc == true and kept.rules[1].early == true,
    'the server keeps Keep buffs up, with both ticks - ' .. tostring(S.message))
check(kept ~= nil and kept.rules[2].action[1] == 'weaken' and kept.rules[2].action[2] == 269, '... and Weaken enemy, a number')
check(kept ~= nil and #kept.rules == 4 and kept.rules[3].action[1] == 'regenfit' and kept.rules[3].action[2] == nil and kept.rules[4].action[1] == 'curagafit'
    and kept.rules[4].action[2] == 3, '... and the two that fit')
Ed.new_set('RDM')
Ed.select_set(num)
Ed.confirm_open(true)
settle()
check(S.draft.num == num and S.draft.rules[1].kind == 'keepbuffs' and S.draft.rules[1].name == '12' and S.draft.rules[2].name == '269'
    and S.draft.rules[3].kind == 'regenfit' and S.draft.rules[3].name == nil and S.draft.rules[4].kind == 'curagafit' and S.draft.rules[4].name == '3',
    'and gives them back')
for sel = 3, 4 do
    S.sel = sel
    local drawn, problem = pcall(Ed.draw)
    check(drawn, 'the form of rule ' .. sel .. ' draws: ' .. tostring(problem))
end
local ok, err = pcall(Ed.draw)
check(ok, 'the window draws with them: ' .. tostring(err))
local SC = dofile(ADDON_DIR .. '/share_code.lua')
local code, why = SC.encode({ job = 'RDM', name = 'x', rules = S.draft.rules })
local back = code and SC.decode(code) or nil
check(code ~= nil and code:sub(1, 3) == 'GSF' and back ~= nil and Ed.encode_rule(back.rules[1]) == Ed.encode_rule(S.draft.rules[1])
    and Ed.encode_rule(back.rules[2]) == Ed.encode_rule(S.draft.rules[2]) and Ed.encode_rule(back.rules[3]) == Ed.encode_rule(S.draft.rules[3])
    and Ed.encode_rule(back.rules[4]) == Ed.encode_rule(S.draft.rules[4]), 'format 15 (GSF), there and back - ' .. tostring(code and code:sub(1, 3) or why))
local old = SC.encode({ job = 'RDM', name = 'x', rules = { { on = true, target = 'PARTY', cond = 'ALWAYS', kind = 'cleanse', name = '31' } } })
check(old ~= nil and old:sub(1, 3) == 'GS6', 'a set without them keeps its older format - ' .. tostring(old and old:sub(1, 3)))
-- every action the editor knows goes through a code, in the format that first had it; an older Gambits asks for an update
local NAME = { family = 'CURE', spell = 'CURE_II', ja = 'BERSERK', burstcap = '4', ws = 'RAGING_AXE', cleanse = '21', erase = '3', pact = 'PREDATOR_CLAWS',
    pet = 'FIGHT', item = 'FLASK_OF_ECHO_DROPS', shot = 'SLEEP_BOLT', sata = 'VIPER_BITE', keepbuffs = '65535', weaken = '383', curagafit = '3' }
local shared = {}
for i, kind in ipairs(SC.KINDS) do
    shared[kind] = true
    local rule = { on = true, target = 'TARGET', cond = 'HPP_LT', arg = '50', kind = kind, name = NAME[kind] }
    local c = SC.encode({ job = 'WAR', name = 'x', rules = { rule } })
    local b = c and SC.decode(c)
    local format = i > 18 and 'GSF' or i > 17 and 'GS7' or i > 7 and 'GS6' or kind == 'burstcap' and 'GS2' or 'GS1'
    check(b ~= nil and c:sub(1, 3) == format and Ed.encode_rule(b.rules[1]) == Ed.encode_rule(rule), kind .. ' in ' .. format .. ' - ' .. tostring(c and c:sub(1, 3)))
end
for _, kind in ipairs(Ed.NEW_KINDS) do check(shared[kind], kind .. ' can be shared') end
local none, newer = SC.decode((code or 'GSF'):gsub('^GSF', 'GSG'))
check(none == nil and tostring(type(newer) == 'table' and newer[1] or newer):find('newer', 1, true) ~= nil, 'the next format asks for an update - ' .. tostring(type(newer) == 'table' and newer[1] or newer))
io.write(string.format('\npassed %d, failed %d\n', passed, failed))
os.exit(failed == 0 and 0 or 1)
end
]==]
assert((loadstring or load)(base:sub(1, cut) .. 'events.load.gv2_load()\n' .. body, '@test_gambits_smart_rules.lua'))()
