-- A rule's Include / Exclude roles when its target is changed (Gambits 0.4.77). No game, no server.
--   luajit test_gambits_role_memory.lua <kit>/addons-src/Gambits
local ADDON_DIR = assert(arg[1], 'usage: test_gambits_role_memory.lua addon-dir')
package.path = ADDON_DIR .. '/?.lua;' .. package.path
local M = dofile(ADDON_DIR .. '/squad_editor.lua')
M.init({ now = function() return 0 end, queue_command = function() end, addon_data = dofile(ADDON_DIR .. '/gambits_data.lua'),
         get_pref = function() end, set_pref = function() end })
M._S.server = { version = 12, maxRules = 32, maxLine = 120, maxChunks = 64, caps = { subj = true, noteco1 = true, rcond = true, logic1 = true } }
local passed, failed = 0, 0
local function check(got, want, label)
    if got == want then
        passed = passed + 1
    else
        failed = failed + 1
        io.write('FAIL: ', label, ' - got ', tostring(got), ', want ', tostring(want), '\n')
    end
end

local function rule(target)
    return assert(M.decode_rule('1,' .. target .. ',NOT_STATUS,BALLAD,,,f,MAGES_BALLAD,'))
end

local function to(r, target)
    local old = r.target
    r.target = target
    M.fit_roles(r, old)
    return M.target_token(r)
end

-- there and back: through a target without roles, and through the excluded role itself
local r = rule('CASTER-MELEE')
check(to(r, 'PARTY'), 'PARTY', 'Party member takes no roles')
check(to(r, 'CASTER'), 'CASTER-MELEE', 'back to Mage: never Melee again')
check(to(r, 'MELEE'), 'MELEE', 'the target itself is never excluded')
check(to(r, 'CASTER'), 'CASTER-MELEE', 'back from Melee')
-- several steps, and an included role
r = rule('CASTER.HEALER-MELEE')
to(r, 'SELF'); to(r, 'PARTY'); to(r, 'TARGET')
check(to(r, 'CASTER'), 'CASTER.HEALER-MELEE', 'three targets away and back')
-- as before: a new role target keeps what fits it
r = rule('CASTER-MELEE')
check(to(r, 'RANGED'), 'RANGED-MELEE', 'another role target keeps the filter')
-- a choice by hand in between counts, and is not undone
M.set_role_state(r, 'MELEE', 'none'); M.set_role_state(r, 'TANK', 'out')
check(to(r, 'CASTER'), 'CASTER-TANK', 'a role chosen by hand is not replaced by the remembered ones')
r = rule('CASTER-MELEE')
M.set_role_state(r, 'MELEE', 'none')
to(r, 'PARTY')
check(to(r, 'CASTER'), 'CASTER', 'an Exclude taken away by hand stays away')
-- nothing out of nothing, and nothing from one rule to another
r = rule('CASTER')
to(r, 'PARTY')
check(to(r, 'CASTER'), 'CASTER', 'a rule without roles gets none')
local a, b = rule('CASTER-MELEE'), rule('CASTER')
to(a, 'PARTY'); to(b, 'PARTY')
check(to(b, 'CASTER'), 'CASTER', 'another rule\'s roles are not taken')
-- never saved, never copied
r = rule('CASTER-MELEE')
local clean = M.encode_rule(rule('PARTY'))
to(r, 'PARTY')
check(M.encode_rule(r), clean, 'what is remembered is not in the saved rule')
local d, e = { job = 'BRD', name = 'x', rules = { r } }, { job = 'BRD', name = 'y', rules = {} }
M.copy_rule(d, 1); M.paste_rule(e, nil)
check(to(e.rules[1], 'CASTER'), 'CASTER', 'nor in a copied one')
-- an action that moves the rule: the roles go with the target, and come back with it
r = rule('CASTER-MELEE')
M.set_action(r, 'item')
check(M.target_token(r), 'SELF', 'Use item: on itself, without roles left behind')
check(M.role_problem(r), nil, 'and nothing to complain about')
M.set_action(r, 'family', 'MAGES_BALLAD')
check(to(r, 'CASTER'), 'CASTER-MELEE', 'a song for the Mages again')
-- without the old target: as before
r = rule('CASTER-MELEE')
r.target = 'PARTY'
M.fit_roles(r)
check(M.target_token(r), 'PARTY', 'without the target before')

print(string.format('%d passed, %d failed', passed, failed))
os.exit(failed == 0 and 0 or 1)
