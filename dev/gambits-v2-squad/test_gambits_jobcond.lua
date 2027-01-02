-- Gambits 0.4.74 (2026-12-31, Discord blitz): the conditions "Main job is ..." and "Support job is ..." with one or more ticked
-- jobs (server cap jobcond1), and share code format 19 ("J"). No game, no Ashita.
--   luajit test_gambits_jobcond.lua <server>/modules/custom/lua <server>/scripts/globals/gambits.lua
--                                <server>/scripts/enum/job_ability.codegen.lua <kit>/addons-src/Gambits <work folder> <server root>
-- The stand-ins (server, editor, window) are the first section of test_gambits_rule_status.lua beside this file.
local here = (arg[0] or ''):match('^(.*)[/\\][^/\\]*$') or '.'
local f = assert(io.open(here .. '/test_gambits_rule_status.lua', 'rb'))
local base = f:read('*a'):gsub('\r\n', '\n')
f:close()
local cut = assert(base:find('\n%-%- =+ the member out'), 'test_gambits_rule_status.lua: the first section was not found')
local body = [==[
local SC = dofile(ADDON_DIR .. '/share_code.lua')
for _, name in ipairs({ 'SquadCondSubjectEngine', 'SquadWsRuleEngine', 'SquadPetRuleEngine', 'SquadLogicEngine', 'SquadRoleCondEngine', 'SquadHealerEngine',
                        'SquadEcosystemEngine', 'SquadPactEngine', 'SquadHateNameEngine', 'SquadGambitsBatchEngine', 'SquadFeedbackEngine', 'SquadRoleSubjectEngine' }) do
    rawset(_G, name, function() return 1 end)
end

local function engine(on) rawset(_G, 'SquadJobCondEngine', on and function() return 1 end or nil) end
local ALL_CAPS = { live = true, subj = true, logic1 = true, rcond = true, pet1 = true, ws1 = true, healer1 = true, pact1 = true, rolesubj1 = true, jobcond1 = true }
local function server(without, more)
    local out = {}
    for k, v in pairs(ALL_CAPS) do out[k] = v end
    for _, k in ipairs(without or {}) do out[k] = nil end
    for _, k in ipairs(more or {}) do out[k] = true end
    S.server = { version = 12, maxRules = 32, maxLine = 120, maxChunks = 64, caps = out }
end
local function catalog(flags) n = n + 1; return parsed(run('catm ' .. n .. ' 1 ' .. flags)) end
local function draftOf(job, rules) return { num = 3, rev = '1', job = job, name = 'X', flags = 'o', rules = rules } end
local function onServer(row, job)
    local rule_, e = G.decodeRule(M.encode_rule(row), 1)
    local problems = rule_ and R.setProblems({ format = R.SET_FORMAT, version = R.VERSION, id = 'x', name = 'X', job = job, num = 1, rules = { rule_ } }) or { tostring(e) }
    return rule_, problems
end
local function same(a, b) return M.encode_rule(a) == M.encode_rule(b) end
local function jobRule(cond, arg, more)
    local r = { on = true, target = 'PARTY', cond = cond, arg = arg, kind = 'family', name = 'CURE' }
    for k, v in pairs(more or {}) do r[k] = v end
    return r
end
local EVERY = 'J7FFFFE'

section('the server says the word, and lists nothing')
engine(false)
check(not table.concat(run('hello 1'), ' '):find('jobcond1', 1, true), 'an older map server: no jobcond1')
engine(true)
check(table.concat(run('hello 1'), ' '):find('jobcond1', 1, true) ~= nil, 'with the map server: jobcond1')
for _, line in ipairs(run('hello 3')) do check(#line <= 140 and not line:find('|err|', 1, true), #line .. ' bytes: ' .. line) end
for _, flags in ipairs({ 'jm', 'jmfsoh', 'jmfsohgw', 'jmfsohgwab' }) do
    n = n + 1
    check(not table.concat(run('catm ' .. n .. ' 1 ' .. flags), ' '):find('JOB_IN', 1, true), 'catm ' .. flags .. ' does not list them: an older Gambits gets no line it cannot read')
end
check(not M.CAT_COND_KINDS:find('b', 1, true), 'the kind is not one of the server\'s list')

server({ 'jobcond1' })
local OLD = assert(catalog('jmfsohgw'))
check(OLD.conds.MAIN_JOB_IN == nil and OLD.conds.SUB_JOB_IN == nil, 'an older server: the editor offers neither')
server()
local cat = assert(catalog('jmfsohgw'))
check(cat.conds.MAIN_JOB_IN and cat.conds.MAIN_JOB_IN.kind == 'b' and cat.conds.SUB_JOB_IN and cat.conds.SUB_JOB_IN.kind == 'b', 'with the word: both')

section('the value')
check(#M.BROWSE_JOBS == #R.JOB_ORDER and table.concat(M.BROWSE_JOBS, ' ') == table.concat(R.JOB_ORDER, ' '), 'the editor\'s jobs are the server\'s, in the same order')
for id, job in ipairs(M.BROWSE_JOBS) do
    local value = M.job_arg(2 ^ id)
    check(table.concat(M.job_names(value), ' ') == job and M.job_mask(value) == 2 ^ id, job .. ' alone is ' .. value)
end
check(M.job_arg(2 ^ 13) == 'J2000' and M.job_arg(2 ^ 13 + 2 ^ 7) == 'J2080' and M.job_arg(0) == nil, 'NIN J2000, PLD and NIN J2080, none: no value')
check(#M.job_names(EVERY) == 22, 'all 22: ' .. EVERY)
for _, bad in ipairs({ '', 'J', 'J0', 'J1', 'J02000', 'j2000', 'J800000', 'J2001', '8192', 'NIN' }) do
    check(M.job_mask(bad) == nil and M.count_problem('b', bad) ~= nil, 'no such value: "' .. bad .. '"')
end

section('the texts')
check(M.cond_text('MAIN_JOB_IN', 'J2000', cat) == 'Main job is NIN' and M.cond_short('MAIN_JOB_IN', 'J2000', cat) == 'Main job NIN', 'one job')
check(M.cond_text('MAIN_JOB_IN', 'J2080', cat) == 'Main job is PLD or NIN' and M.cond_short('MAIN_JOB_IN', 'J2080', cat) == 'Main job PLD, NIN', 'two')
check(M.cond_text('SUB_JOB_IN', 'J2180', cat) == 'Support job is PLD, DRK or NIN' and M.cond_short('SUB_JOB_IN', 'J100', cat) == 'Support job DRK', 'the support job')
check(M.cond_short('MAIN_JOB_IN', EVERY, cat) == 'Main job WAR, MNK, WHM, BLM, RDM +17', 'many: the first ones and how many more - ' .. M.cond_short('MAIN_JOB_IN', EVERY, cat))
check(M.cond_text('MAIN_JOB_IN', nil, cat) == 'Main job is ?' and M.cond_short('MAIN_JOB_IN', nil, cat) == 'Main job ?', 'none yet')
local wish = jobRule('MAIN_JOB_IN', 'J2080', { cond2 = 'SUB_JOB_IN', arg2 = 'J100', cond3 = 'HPP_LT', arg3 = '70', cond4 = 'IN_ROLE_TANK', kind = 'curefit', name = nil })
wish.name = nil
check(M.rule_short(wish, cat):find('Main job PLD, NIN + Support job DRK + HP < 70%', 1, true) ~= nil, 'the rule list\'s line - ' .. M.rule_short(wish, cat))
check(M.rule_summary(wish, cat):find('Main job is PLD or NIN', 1, true) ~= nil, 'the full wording - ' .. M.rule_summary(wish, cat))

section('the editor and the server agree')
local ROWS = {
    { 'one job', jobRule('MAIN_JOB_IN', 'J2000') },
    { 'the second condition', jobRule('HPP_LT', '70', { cond2 = 'SUB_JOB_IN', arg2 = 'J2080' }) },
    { 'all 22 in both', jobRule('MAIN_JOB_IN', EVERY, { cond2 = 'SUB_JOB_IN', arg2 = EVERY, of2 = 'ENEMY_TARGET', or2 = true }) },
    { 'about this mate', jobRule('SUB_JOB_IN', 'J20', { of1 = 'SELF' }) },
    { 'about Any Healer', jobRule('MAIN_JOB_IN', 'J8', { of1 = 'ROLE_HEALER' }) },
}
for _, e in ipairs(ROWS) do
    local label, row = e[1], e[2]
    local line = M.encode_rule(row)
    check(#line <= 120, label .. ': the rule line fits - ' .. line)
    check(M.check_draft(draftOf('RDM', { row }), cat) == nil, label .. ': the editor\'s check - ' .. tostring(M.check_draft(draftOf('RDM', { row }), cat)))
    check(same(M.decode_rule(line), row), label .. ': read back')
    local rule_, problems = onServer(row, 'RDM')
    check(rule_ ~= nil and #problems == 0, label .. ': the server takes it - ' .. tostring(problems[1]))
    check(rule_ ~= nil and G.encodeRule(rule_, 1) ~= nil and same(M.decode_rule(G.encodeRule(rule_, 1)), row), label .. ': and it comes back as it was')
end
for _, bad in ipairs({ 'J1', 'J800000', 'NIN' }) do
    local row = jobRule('MAIN_JOB_IN', bad)
    check(tostring(M.check_draft(draftOf('RDM', { row }), cat)):find('Main job is needs at least one job', 1, true) ~= nil, bad .. ': the editor refuses it')
    local _, problems = onServer(row, 'RDM')
    check(#problems > 0, bad .. ': and the server - ' .. tostring(problems[1]))
end
check(tostring(M.check_draft(draftOf('RDM', { jobRule('MAIN_JOB_IN', nil) }), cat)):find('needs at least one job', 1, true) ~= nil, 'no job ticked: said before the save')
engine(false)
do
    local _, problems = onServer(ROWS[1][2], 'RDM')
    check(tostring(problems[1]):find('needs the updated map server (xi_map, 2026-12-31)', 1, true) ~= nil, 'an older map server refuses the rule with the reason - ' .. tostring(problems[1]))
end
engine(true)
server({ 'jobcond1' })
check(tostring(M.check_draft(draftOf('RDM', { ROWS[1][2] }), OLD)):find('needs the server update (2026-12-31)', 1, true) ~= nil, 'on an older server the editor says what it needs')
server()

section('where it is offered')
local function offers(target, of, c)
    for _, subj in ipairs(M.subjects_for(1, target, c or cat, true, of)) do if subj.key == 'JOB' then return true end end
    return false
end
for _, target in ipairs({ 'SELF', 'PARTY', 'PARTY_LOWEST_HPP', 'TANK', 'MASTER', 'TOP_ENMITY' }) do check(offers(target), 'about the target ' .. target) end
for _, target in ipairs({ 'TARGET', 'ENEMY_ADD' }) do check(not offers(target), 'never about ' .. target .. ': a monster') end
for _, of in ipairs({ 'SELF', 'ENEMY_TARGET', 'ROLE_TANK', 'ROLE_HEALER' }) do check(offers('TARGET', of), 'about ' .. of) end
for _, of in ipairs({ 'ENEMY', 'PET' }) do check(not offers('PARTY', of), 'never about ' .. of) end
check(not offers('PARTY', nil, OLD), 'nor on an older server')
do
    local subjects, greyed = M.plan_subjects(1, 'TARGET', cat, nil)
    local keys = table.concat(M.grouped_keys(subjects, M.PLAN_SUBJECT_GROUPS), ',')
    check(keys:find('ROLE,JOB,', 1, true) ~= nil, 'the plans window: beside Party role - ' .. keys)
    check(tostring(greyed.JOB):find('has no job', 1, true) ~= nil, 'greyed about a monster, with why - ' .. tostring(greyed.JOB))
    keys = table.concat(M.grouped_keys(M.subjects_for(1, 'PARTY', cat, false, nil)), ',')
    check(keys:find('ROLE,JOB,', 1, true) ~= nil, 'the plain list: beside Party role - ' .. keys)
end
check(M.SUBJECT_HELP.JOB ~= nil and M.SUBJECT_OF.MAIN_JOB_IN.subj == M.SUBJECT_OF.SUB_JOB_IN.subj, 'one entry with two choices, and its help')

section('the tick boxes')
do
    local r = jobRule('ALWAYS', nil)
    local function draw(clicks, picks, more)
        local g = fakeGui({ combos = { ['##gsq-subj1'] = picks and picks.subj ~= nil, ['##gsq-op1'] = picks and picks.op ~= nil }, hover = true })
        for _, c in ipairs(clicks or {}) do g.clicks[c .. '##gsq-job1-' .. c] = true end
        g.picks['##gsq-subj1'], g.picks['##gsq-op1'] = picks and picks.subj, picks and picks.op
        setup(g, 1, draftOf('RDM', { r }))
        server(nil, more)
        S.cat = cat
        M._draw.condition_editor(r, 1, cat, 100)
        check(balanced(g) and #g.errors == 0 and g.formats == 0, 'the window stays balanced')
        return g
    end

    local g = draw(nil, { subj = 'Job' })
    check(r.cond == 'MAIN_JOB_IN' and r.arg == nil, 'picked: Main job is, nothing ticked - ' .. tostring(r.cond) .. ' ' .. tostring(r.arg))
    check(hasText(g, 'tick at least one job'), 'and it says so')
    check(hasLabel(g, 'NIN##gsq-job1-NIN') and hasLabel(g, 'DNC##gsq-job1-DNC') and not hasLabel(g, 'GEO##') and not hasLabel(g, 'RUN##'), 'a box per job; Geomancer and Rune Fencer only on a server that has them')
    draw({ 'NIN' })
    check(r.arg == 'J2000', 'ticked: Ninja - ' .. tostring(r.arg))
    g = draw({ 'PLD' })
    check(r.arg == 'J2080', 'and Paladin - ' .. tostring(r.arg))
    check(not hasText(g, 'tick at least one job'), 'nothing to say any more')
    draw(nil, { op = 'Support job is' })
    check(r.cond == 'SUB_JOB_IN' and r.arg == 'J2080', 'Support job is: the ticks stay - ' .. tostring(r.cond) .. ' ' .. tostring(r.arg))
    draw({ 'NIN' })
    draw({ 'PLD' })
    check(r.arg == nil, 'the last one unticked: no value')
    g = draw({ 'RUN' }, nil, { 'optjobs1', 'rune1' })
    check(r.arg == 'J400000' and hasLabel(g, 'GEO##gsq-job1-GEO'), 'with those jobs on: ticked - ' .. tostring(r.arg))
    g = draw()
    check(r.arg == 'J400000' and hasLabel(g, 'RUN##gsq-job1-RUN') and not hasLabel(g, 'GEO##gsq-job1-GEO'), 'a saved one is kept and shown where they are off')
    r.arg = EVERY
    draw()
    check(r.arg == EVERY, 'all 22 stay as they are')
end

section('the whole window')
do
    local g = fakeGui()
    setup(g, 1, draftOf('RDM', { ROWS[1][2], wish, ROWS[3][2] }))
    server()
    S.cat = cat
    local ok, err = pcall(M.draw)
    check(ok and balanced(g) and g.formats == 0, 'the editor draws such a set: ' .. tostring(err))
    check(hasText(g, 'Main job NIN') or hasLabel(g, 'Main job NIN'), 'with the short line in the rule list')
end

section('share codes: format 19')
do
    check(SC.VERSION == 19 and SC.wire(19) == 'J', 'the newest format is 19, written J')
    for _, e in ipairs(ROWS) do
        local code = SC.encode({ job = 'RDM', name = 'X', rules = { e[2] } })
        local back = code and SC.decode(code)
        check(code and code:sub(1, 3) == 'GSJ' and back and same(back.rules[1], e[2]), e[1] .. ': GSJ, and back - ' .. tostring(code))
    end
    local fifth = jobRule('ALWAYS', nil, { cond2 = 'HPP_LT', arg2 = '70', cond3 = 'MPP_LT', arg3 = '50', cond4 = 'TP_LT', arg4 = '10', cond5 = 'SUB_JOB_IN', arg5 = 'J100', of5 = 'ROLE_TANK' })
    local code = SC.encode({ job = 'RDM', name = 'X', rules = { fifth } })
    check(code and code:sub(1, 3) == 'GSJ' and same(SC.decode(code).rules[1], fifth), 'as the fifth condition too')
    code = SC.encode({ job = 'SMN', name = 'X', rules = { ROWS[1][2] }, gear = { fight = 'Melee' }, smn = { autoMelee = 1 } })
    local back = code and SC.decode(code)
    check(code and back and same(back.rules[1], ROWS[1][2]) and back.gear and back.gear.fight == 'Melee', 'with gear sets and Summoner settings beside it - ' .. tostring(back and back.gear and back.gear.fight))

    -- sets without them keep the format and the bytes they had
    local text = readAll(ADDON_DIR .. '/share_code.lua')
    local before = assert(loadChunk((text:gsub('C%.VERSION = 19', 'C.VERSION = 18', 1):gsub('C%.CONDITIONS_19 = {.-}', 'C.CONDITIONS_19 = {}', 1))))()
    for want, row in pairs({ GS1 = jobRule('HPP_LT', '50'), GS2 = jobRule('HPP_LT', '50', { cond2 = 'MPP_GTE', arg2 = '30', of2 = 'SELF' }),
                             GSH = jobRule('MPP_LT', '35', { of1 = 'ROLE_HEALER' }), GS8 = jobRule('HATE_LT', '50') }) do
        local now, was = SC.encode({ job = 'RDM', name = 'X', rules = { row } }), before.encode({ job = 'RDM', name = 'X', rules = { row } })
        check(now == was and now:sub(1, 3) == want, want .. ' stays, letter for letter - ' .. tostring(now and now:sub(1, 3)))
    end
    local none, whyOld = before.decode(SC.encode({ job = 'RDM', name = 'X', rules = { ROWS[1][2] } }))
    check(none == nil and tostring(whyOld):find('update Gambits', 1, true) ~= nil, 'an older Gambits says update - ' .. tostring(whyOld))

    -- through the editor's Export and Import
    setup(fakeGui(), 1, draftOf('RDM', { wish }))
    server()
    S.cat = cat
    code = M.export_code(S.draft)
    local got, problems = M.parse_import(code, nil, nil)
    check(got ~= nil and same(got.draft.rules[1], wish), 'exported and imported - ' .. tostring(problems and problems[1]))
    server({ 'jobcond1' })
    got, problems = M.parse_import(code, nil, nil)
    check(got == nil and tostring(problems[1]):find('needs the server update', 1, true) ~= nil, 'into an older server: refused, with the reason - ' .. tostring(problems and problems[1]))
    server()
end

section('an older Gambits with a newer server')
do -- (the editor as it is, without what 0.4.74 added to its list)
    server({ 'jobcond1' })
    local line = G.encodeRule((onServer(ROWS[1][2], 'RDM')), 1)
    local r = M.decode_rule(line)
    check(r ~= nil and r.cond == 'MAIN_JOB_IN' and r.arg == 'J2000' and M.encode_rule(r) == line, 'the rule line is one it can read and give back unchanged - ' .. tostring(line))
    check(OLD.conds[r.cond] == nil, 'a condition its catalog does not describe')
    server()
end

for _, name in ipairs({ 'Gambits.lua', 'share_code.lua', 'squad_editor.lua' }) do
    local web = readAll(ADDON_DIR .. '/../../dev/armory/static/gambits/addon/' .. name)
    check(web == nil or web == readAll(ADDON_DIR .. '/' .. name), 'the web page\'s copy of ' .. name .. ' is the same')
end
check(readAll(ADDON_DIR .. '/Gambits.lua'):find("addon.version = '0.4.77'", 1, true) ~= nil, 'Gambits 0.4.77')

print(string.format('\n%d checks passed, %d failed', passed, failed))
os.exit(failed == 0 and 0 or 1)
]==]
local chunk = assert((loadstring or load)(base:sub(1, cut) .. '\n' .. body, '@test_gambits_jobcond.lua'))
chunk(...)
