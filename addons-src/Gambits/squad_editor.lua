--[[
GambitsV2 Squad editor: an in-game editor for your squad mates' Rule Sets (Gambits v2, milestone 2).

Everything you change here stays in this window until you press Save: editing, ordering and switching rules never talks
to the server. The server (!gsq, gambits_squad.lua) is asked only to Load, Save, Check and Delete; choosing a Rule Set
for a mate and applying it use the squad commands you could type yourself (!squad ruleset <slot> <num>, !squad reapply).
The server checks every set (it decides what a mate may use) and writes squad_rulesets_data.lua; nothing is stored by the
game client except an unsaved draft (config/addons/GambitsV2/squad_draft.lua).

Nothing is reported as done because a line was queued:
  Save / Delete  only on the server's ok; when the outcome is unknown (no answer, zoning, a lost save), the editor reads
                 the set list back before it says anything, and never writes again on its own
  Assign         confirmed by reading the mate's chosen set back from the server
  Apply          confirmed by reading back that the mates left and came back; otherwise "not confirmed"
Transport: transport.lua (one line at a time, >= 1 s apart, refused lines detected and sent again).
Saves: up to 32 rules of any valid length (server version 2 streams a save in up to 48 chunks; version 1 servers take
what fits in 16 lines).
]]

local M = {}
M.VERSION      = '2.0.0'
M.MAX_LINE     = 120     -- bytes, the whole /say line
M.MAX_RULES    = 32      -- the server's limit (hello) - the only limit players see
M.MAX_PARTS    = 16      -- version 1 servers (w)
M.MAX_CHUNKS   = 64      -- version 3 servers (x): 32 of the most complex valid rules need about 49
M.MAX_STREAM   = 6144    -- bytes of one save (the server's limit)
M.ROWS_SHOWN   = 14
M.NAME_MAX     = 24
M.APPLY_RECALL = 4.0     -- squad.lua: RECALL_WAIT_MS 4000, then CALL_GAP_MS 1500 per further mate
M.APPLY_GAP    = 1.5
M.APPLY_STAY   = 2.5     -- (0.4.36) a member that stays builds its rules again at its next look (about once a second)

local api = {}          -- given by GambitsV2.lua: now, input_open, queue_command, log, root, writefile, imgui, s ...
local T                 -- transport.lua
local S = {
    nonce = 0, server = nil, pings = {}, mates = {}, sets = {}, cat = nil, catJob = nil,
    mateSlot = nil, draft = nil, message = nil, messageOk = true, messageWarn = false, progress = nil, checks = {},
    confirmDelete = nil, apply = nil,
    -- (0.3.4) needApply[slot]: this editor saved a change to the set that mate runs and has not seen it called again
    -- (only used when the server does not report the live state); setCache / catCache: see M.open_set, M.load_catalog_for
    needApply = {}, setCache = {}, catCache = {},
}
M._S = S

function M.init(a)
    api = a or {}
    T = api.transport or T
    if T == nil then
        local ok, mod = pcall(require, 'transport')
        T = ok and mod or nil
    end

    assert(T, 'transport.lua is missing')
    -- the Trust-summoning spells (trust_spells.lua, generated): never offered as a Specific Spell
    M.TRUSTS = api.trust_spells
    if type(M.TRUSTS) ~= 'table' then
        local okT, mod = pcall(require, 'trust_spells')
        M.TRUSTS = okT and type(mod) == 'table' and mod or {}
    end

    -- (0.3.1) spell families, status effects and what gives them (gambits_data.lua, generated from the server's data):
    -- only for what the pickers show; without it nothing is filtered
    local data = api.addon_data
    if type(data) ~= 'table' then
        local okD, mod = pcall(require, 'gambits_data')
        data = okD and type(mod) == 'table' and mod or nil
    end

    M.set_data(data)
    -- (0.3.1) remembered view choices (the addon's settings): Show all spells/families, the Weapon Skills section open
    S.showAll = api.get_pref ~= nil and api.get_pref('show_all') == true
    S.wsOpen = api.get_pref ~= nil and api.get_pref('ws_open') == true
    S.rolesOpen = api.get_pref ~= nil and api.get_pref('roles_open') == true -- (0.3.2) the Party roles section open
    S.hideRuleStatus = api.get_pref ~= nil and api.get_pref('hide_rule_status') == true or nil -- (0.4.40)
    S.moreConds = api.get_pref ~= nil and api.get_pref('more_conds') == true -- (0.4.9) Advanced conditions, remembered
    S.showAlly = api.get_pref ~= nil and api.get_pref('show_ally') == true -- (0.4.56) Show alliance fields, off by default
    -- (0.4.39, Discord Jaymz "expandable gambit window") the rule list's own height in rows, dragged by the bar under it
    -- (0 = automatic: M.rule_list_height)
    S.listRows = M.clamp_list_rows(api.get_pref ~= nil and api.get_pref('list_rows') or 0)

    T.init({ now = api.now, queue_command = api.queue_command, input_open = api.input_open, log = api.log,
             send_packet = api.send_packet, config = api.transport_config })
    M.T = T
    M.load_draft()
end

local function now()
    return api.now and api.now() or os.clock()
end

-- ok: true (green), false (red, also logged), 'warn' (gold: not confirmed / wait)
local function say(text, ok)
    S.message, S.messageOk, S.messageWarn = text, ok ~= false, ok == 'warn'
    if api.log then
        api.log(text, ok == false)
    end
end
M.say = say

-- ---------------------------------------------------------------- rule codec (the same as gambits_squad.lua)
-- (F10, server version 12) burstcap = a magic burst of at most tier <name> (1-6)
-- (0.4.3, 2026-11-30, server cap pact1) pact = a Blood Pact of a squad Summoner's avatar, the name = the pact
-- (0.4.14, 2026-12-03, server cap item1) item = "Use item" on the mate itself, the name = the item (ECHO_DROPS ...)
-- (0.4.14) CODE_KIND also reads e (enweak): a saved enweak rule came back from the server as "?" before
-- (0.4.21, Gambits-only plan) t = pet: a pet command (server cap pet1); w = ws: a weapon skill (server cap ws1)
-- (0.4.28, 2026-12-09, server cap smart1) h = curefit: "Cure to fit", no name; a = cleanse: "Remove ailment", the name =
-- the ticked ailments as a number (M.AILMENTS: the sum of their bits, 1-511)
local KIND_CODE = { family = 'f', ja = 'j', spell = 's', ranged = 'r', nuke = 'n', burst = 'b', burstcap = 'c', gaweak = 'g', pact = 'p', enweak = 'e', item = 'i', rune = 'y', -- (0.4.71, server cap rune1) y = Rune to fit
                    pet = 't', ws = 'w', curefit = 'h', cleanse = 'a', erase = 'z', shot = 'x', sata = 'k', keepbuffs = 'u', weaken = 'd', regenfit = 'l', curagafit = 'q' } -- (0.4.29, server cap smart2) z = erase: the name = the ticked erasable effects (M.ERASABLES, 1-32767)
local CODE_KIND = { f = 'family', j = 'ja', s = 'spell', r = 'ranged', n = 'nuke', b = 'burst', c = 'burstcap', g = 'gaweak', p = 'pact', e = 'enweak', i = 'item', y = 'rune',
                    t = 'pet', w = 'ws', h = 'curefit', a = 'cleanse', z = 'erase', u = 'keepbuffs', d = 'weaken', l = 'regenfit', q = 'curagafit',
                    k = 'sata', -- (0.4.37, server cap sata1) Sneak + Trick Attack, then the weapon skill NAME
                    x = 'shot' } -- (0.4.35, server cap shot1) a ranged attack with the ammunition NAME
-- (0.4.73, 2026-12-30, server cap thren1) v = threnweak: "Best Threnody for its weakness", no name
KIND_CODE.threnweak = 'v'
CODE_KIND.v = 'threnweak'
-- (0.4.74, 2026-12-31, server cap plansup1) m = plansongs, o = planrolls: the songs / rolls the plan names for the mate's party, no name
KIND_CODE.plansongs, KIND_CODE.planrolls = 'm', 'o'
CODE_KIND.m, CODE_KIND.o = 'plansongs', 'planrolls'
M.NAMED_KINDS   = { family = true, ja = true, spell = true, burstcap = true, pact = true, item = true, pet = true, ws = true, cleanse = true, erase = true, shot = true, sata = true,
                    keepbuffs = true, weaken = true, curagafit = true }
-- (0.4.28) "Remove ailment": the ailments in the order the server tries them (squad_smart.lua S.AILMENTS), with their bit
M.AILMENTS = { { 1, 'Petrification', 'Stona' }, { 2, 'Sleep', 'Cure' }, { 4, 'Silence', 'Silena' }, { 8, 'Paralysis', 'Paralyna' },
               { 16, 'Doom / Curse', 'Cursna' }, { 32, 'Blindness', 'Blindna' }, { 64, 'Poison', 'Poisona' },
               { 128, 'Disease', 'Viruna' }, { 256, 'Other (Erase)', 'Erase' } }
-- (0.4.29, the owner: "one for Silena and the like, one for Erase") the ticks offered are the eight with a spell of their
-- own (255); "Other (Erase)" (256) is only shown on a rule saved with it, and Erase has its own action below
M.AILMENTS_ALL, M.AILMENTS_DANGEROUS, M.AILMENTS_OWN = 511, 31, 255
-- (0.4.29) "Erase": the effects that can be ticked (squad_smart.lua S.ERASABLES), bit, label, what it covers
M.ERASABLES = { { 1, 'Slow', 'Slow' }, { 2, 'Bind', 'Bind' }, { 4, 'Weight', 'Weight (Gravity)' }, { 8, 'Elegy', 'Elegy' },
                { 16, 'Addle', 'Addle, Nocturne' }, { 32, 'Max HP / MP down', 'Max HP Down, Max MP Down, Max TP Down' },
                -- (the owner, r92: "Attack / Defense down" in the middle column ran into the third) shown three in a row,
                -- so the long labels stand last in their row; the bits are the server's, only the order here differs
                { 64, 'Bio', 'Bio' }, { 128, 'Dia', 'Dia' }, { 1024, 'Attack / Defense down', 'Attack Down, Defense Down' },
                { 512, 'Elemental', 'Burn, Frost, Choke, Rasp, Shock, Drown, Helix' }, { 256, 'Requiem', 'Requiem' },
                { 2048, 'Accuracy / Evasion down', 'Accuracy Down, Evasion Down' },
                { 4096, 'Magic down', 'Magic Attack, Magic Defense, Magic Accuracy and Magic Evasion Down' },
                { 8192, 'Stat down', 'STR, DEX, VIT, AGI, INT, MND and CHR Down' },
                { 16384, 'Anything else', 'Any other effect Erase can remove' } }
M.ERASE_ALL, M.ERASE_DANGEROUS = 32767, 63
-- (0.4.67, 2026-12-26, server cap smart3) u = keepbuffs: "Keep buffs up", the name = the ticked buffs (M.KEEP_BUFFS, 1-65535);
-- d = weaken: "Weaken enemy", the name = the ticked spells (M.WEAKENS, 1-127) + 128 x what to do about resists (M.RESISTS).
-- Each row: bit, label, the jobs that learn it up to level 75 and the level of its lowest tier, works on the mate itself only, what the tooltip adds. The bits
-- are the server's (squad_smart.lua S.BUFFS, S.WEAKEN)
M.KEEP_BUFFS = {
    { 1, 'Haste', 'WHM40 RDM48' }, { 2, 'Refresh', 'RDM41 RUN62', false, 'Members without MP are skipped.' },
    { 4, 'Protect', 'WHM7 RDM7 PLD10 SCH10 RUN20' }, { 8, 'Shell', 'WHM17 RDM17 PLD20 SCH20 RUN10' }, { 16, 'Regen', 'WHM21 RDM21 SCH18 RUN23' },
    { 32, 'Protectra', 'WHM7', true, 'One cast reaches the party around it. It goes before Protect.' },
    { 64, 'Shellra', 'WHM17', true, 'One cast reaches the party around it. It goes before Shell.' },
    { 128, 'Auspice', 'WHM55', true, 'One cast reaches the party around it.' },
    { 256, 'Phalanx', 'RDM33 RUN68', true }, { 512, 'Stoneskin', 'WHM28 RDM34 SCH44 RUN55', true },
    { 1024, 'Blink', 'WHM19 RDM23 SCH29 RUN35', true, 'Not while Utsusemi is up.' }, { 2048, 'Aquaveil', 'WHM10 RDM12 SCH13 RUN15', true },
    { 4096, 'Ice Spikes', 'BLM20 RDM40 SCH50 RUN65', true, 'Not while other spikes are up.' }, { 8192, 'Klimaform', 'SCH46', true },
    { 16384, 'Firestorm', 'SCH44', true, 'Not while another storm is up.' },
    { 32768, 'Reraise', 'WHM25 SCH35', true, 'A Scholar needs Addendum: White.' },
}
M.KEEP_BUFFS_ALL, M.KEEP_BUFFS_WIDE = 65535, { 1, 4, 8 }
M.WEAKENS = {
    { 1, 'Dia', 'WHM3 RDM1', false, 'Dia and Bio replace each other: only one of them can be ticked.' },
    { 2, 'Bio', 'BLM10 RDM10 DRK15', false, 'Dia and Bio replace each other: only one of them can be ticked.' },
    { 4, 'Slow', 'WHM13 RDM13' }, { 8, 'Paralyze', 'WHM4 RDM6' }, { 16, 'Blind', 'BLM4 RDM8' }, { 32, 'Gravity', 'RDM21' },
    { 64, 'Poison', 'BLM3 RDM5 DRK6' },
}
M.RESISTS = { '0', '1', '2' }
M.RESIST_LABELS = { ['0'] = 'Pause that spell 60 s after 2 resists', ['1'] = 'Keep trying', ['2'] = 'Leave that spell for this fight after 2 resists' }
M.RESIST_HELP = {
    ['0'] = 'After the pause it gets one more try, then pauses again if resisted. A spell that lands starts the count over.',
    ['1'] = 'Tried again as soon as it is ready. Rules further down seldom get their turn while something is missing.',
    ['2'] = 'Not cast on that monster again until the fight is over. A spell that lands starts the count over.',
}
M.SMART_ROWS = { keepbuffs = M.KEEP_BUFFS, weaken = M.WEAKENS }

-- (0.4.68, 2026-12-26, server cap smart4) l = regenfit: "Regen to fit", no name; q = curagafit: "Curaga to fit", the name = how many
-- members must be hurt (M.HURT, the server's S.CURAGA_LEAST to S.CURAGA_MOST). The jobs that learn the spells up to level 75.
M.FIT_JOBS = { regenfit = 'WHM21 RDM21 SCH18 RUN23', curagafit = 'WHM16' }
M.HURT = { '2', '3', '4', '5', '6' }
-- (0.4.69, the owner: "it does not seem to know which spells can be used") the level at which the job, and the support job, learn a
-- spell; nil for the support job when that is above what a support job reaches (cap: M.sub_cap, 37 on most servers)
function M.learn_levels(learned, job, sub, cap)
    local function at(who)
        return who and tonumber(string.match(' ' .. learned .. ' ', ' ' .. who .. '(%d+) ')) or nil
    end

    local fromSub = at(sub)
    return at(job), fromSub ~= nil and fromSub <= (cap or math.floor(M.PLAN_LEVEL / 2)) and fromSub or nil
end

function M.fit_job_ok(kind, job, sub, cap)
    local main, fromSub = M.learn_levels(M.FIT_JOBS[kind] or '', job, sub, cap)
    return job == nil or main ~= nil or fromSub ~= nil
end

-- why such a rule cannot be saved, or nil (the server's own check: squad_rulesets.lua R.fitProblem)
function M.fit_problem(r)
    if M.ENEMY_TARGETS[r.target] or r.target == 'PARTY_DEAD' or r.target == 'PARTY_FALLEN' then
        return M.KIND_LABELS[r.kind] .. ' is for the mate itself or the party: choose another target'
    end

    local n = tonumber(r.name or '')
    if r.kind == 'curagafit' and (n == nil or n < 2 or n > 6 or n ~= math.floor(n)) then
        return 'choose how many members must be hurt for Curaga to fit (2-6)'
    end

    return nil
end

-- the ticks and the resist choice of a rule's name
function M.smart_split(kind, name)
    local value = math.floor(tonumber(name) or 0)
    if kind == 'weaken' then
        return value % 128, math.floor(value / 128) % 4
    end

    return value, 0
end

-- the rows offered: what the Rule Set's job, or the mate's support job at the level it reaches, learns, and what is ticked already
function M.smart_rows(kind, mask, job, sub, cap)
    local rows = {}
    for _, row in ipairs(M.SMART_ROWS[kind] or {}) do
        local main, fromSub = M.learn_levels(row[3], job, sub, cap)
        if job == nil or main ~= nil or fromSub ~= nil or M.ailment_has(mask, row[1]) then
            rows[#rows + 1] = row
        end
    end

    return rows
end

-- what a tick box adds to its name, and why: nil = the mate can cast it now (or its level is not known here)
function M.smart_row_note(row, job, mate, self)
    local main, fromSub = M.learn_levels(row[3], job, mate and mate.sub, mate and M.sub_cap(mate))
    if job ~= nil and main == nil and fromSub == nil then
        return 'not usable', 'Neither the job nor the support job learns ' .. row[2] .. ' at a level it reaches: it is never cast.'
    elseif row[4] and not self then
        return 'Self only', row[2] .. ' works on the mate itself only: it is not cast on this target.'
    elseif mate == nil or mate.job ~= job then
        return nil
    end

    local level, subLevel = tonumber(mate.level), tonumber(mate.subLevel)
    if level == nil or (main ~= nil and level >= main) or (fromSub ~= nil and (subLevel == nil or subLevel >= fromSub)) then
        return nil
    end

    return 'Lv ' .. (main or fromSub), string.format('Learned at %slevel %d: it is cast from then on.', main and '' or 'support job ', main or fromSub)
end

-- the ticked names; on another target than the mate itself without those that would not be cast there
function M.smart_text(kind, name, target)
    local mask, names = M.smart_split(kind, name), {}
    for _, row in ipairs(M.SMART_ROWS[kind] or {}) do
        if M.ailment_has(mask, row[1]) and not (row[4] and target ~= nil and target ~= 'SELF') then
            names[#names + 1] = row[2]
        end
    end

    return #names > 0 and table.concat(names, ', ') or '?'
end

-- why such a rule cannot be saved, or nil (the server's own check: squad_rulesets.lua R.smartProblem)
function M.smart_problem(r)
    local mask, mode = M.smart_split(r.kind, r.name)
    if r.kind == 'weaken' then
        if mask < 1 or mode > 2 then
            return 'tick at least one spell for Weaken enemy'
        elseif M.ailment_has(mask, 1) and M.ailment_has(mask, 2) then
            return 'Dia and Bio replace each other: tick one of them'
        elseif not M.ENEMY_TARGETS[r.target] then
            return 'Weaken enemy goes on an enemy: choose the target Enemy'
        end

        return nil
    end

    if mask < 1 or mask > M.KEEP_BUFFS_ALL then
        return 'tick at least one buff for Keep buffs up'
    elseif M.ENEMY_TARGETS[r.target] or r.target == 'PARTY_DEAD' or r.target == 'PARTY_FALLEN' then
        return 'Keep buffs up is for the mate itself or the party: choose another target'
    elseif r.target ~= 'SELF' and r.target ~= 'TRIGGER_TARGET_ACTION_SELF' and M.smart_text(r.kind, r.name, r.target) == '?' then
        return 'the ticked buffs work on the mate itself only: choose the target Self, or tick one that works on others'
    end

    return nil
end
function M.erase_text(mask)
    mask = tonumber(mask) or 0
    if mask == M.ERASE_ALL then
        return 'anything it can remove'
    elseif mask == M.ERASE_DANGEROUS then
        return 'the dangerous effects'
    end

    local names = {}
    for _, a in ipairs(M.ERASABLES) do
        if math.floor(mask / a[1]) % 2 == 1 then
            names[#names + 1] = a[2]
        end
    end

    return #names > 0 and table.concat(names, ', ') or '?'
end
function M.ailment_has(mask, bit)
    return math.floor((tonumber(mask) or 0) / bit) % 2 == 1
end

-- "All ailments", "Dangerous ailments" or the ticked names
function M.ailment_text(mask)
    mask = tonumber(mask) or 0
    if mask == M.AILMENTS_OWN then
        return 'all ailments'
    elseif mask == M.AILMENTS_ALL then
        return 'all ailments, and Erase for the rest'
    elseif mask == M.AILMENTS_DANGEROUS then
        return 'dangerous ailments'
    end

    local names = {}
    for _, a in ipairs(M.AILMENTS) do
        if M.ailment_has(mask, a[1]) then
            names[#names + 1] = a[2]
        end
    end

    return #names > 0 and table.concat(names, ', ') or '?'
end -- kinds with a name (ranged, nuke, burst have none)
-- (0.4.21) the pet commands (squad_rulesets.lua R.PET_COMMANDS / R.PET_JOBS): name, label; and which a job has
M.PET_COMMANDS = {
    { 'CALL', 'Call it (Call Beast / Call Wyvern / Activate)' }, { 'FIGHT', 'Send it at the enemy (Fight / Deploy)' },
    { 'HEEL', 'Call it back (Heel / Retrieve)' }, { 'REWARD', 'Tend it (Reward)' }, { 'REPAIR', 'Repair it' },
    { 'RELEASE', 'Send it away (Leave / Dismiss / Deactivate)' }, { 'MANEUVER', 'Use the next maneuver of its setup' },
}
M.PET_JOBS = {
    BST = { CALL = true, FIGHT = true, HEEL = true, REWARD = true, RELEASE = true },
    DRG = { CALL = true, RELEASE = true },
    PUP = { CALL = true, FIGHT = true, HEEL = true, REPAIR = true, RELEASE = true, MANEUVER = true },
    SMN = { CALL = true, FIGHT = true, HEEL = true, RELEASE = true }, -- (the avatar of its Summoner settings)
}
M.PET_SHORT = { CALL = 'Call pet', FIGHT = 'Pet: fight', HEEL = 'Pet: heel', REWARD = 'Reward', REPAIR = 'Repair', RELEASE = 'Release pet',
                MANEUVER = 'Maneuver' }
-- (0.4.24, server capability petname1) a pet command may name what it is for: the jug pet a Beastmaster calls, the avatar a
-- Summoner calls, the maneuver a Puppetmaster uses. In the rule it is one name: "CALL__TIGER_FAMILIAR", "MANEUVER__LIGHT"
-- (squad_rulesets.lua R.petSplit). Without it: the jug of its level / the avatar of its Summoner settings / the next
-- missing maneuver of its puppet setup.
M.PET_WHICH = {
    CALL = {
        BST = { 'COURIER_CARRIE', 'HARE_FAMILIAR', 'SHEEP_FAMILIAR', 'CRAB_FAMILIAR', 'TIGER_FAMILIAR', 'FLOWERPOT_BILL', 'FLYTRAP_FAMILIAR',
                'LIZARD_FAMILIAR', 'MAYFLY_FAMILIAR', 'EFT_FAMILIAR', 'BEETLE_FAMILIAR', 'ANTLION_FAMILIAR', 'MITE_FAMILIAR', 'KEENEARED_STEFFI',
                'LULLABY_MELODIA', 'FLOWERPOT_BEN', 'SABER_SIRAVARDE', 'SHELLBUSTER_OROB', 'COLDBLOOD_COMO', 'VORACIOUS_AUDREY', 'AMBUSHER_ALLIE',
                'PANZER_GALAHAD', 'LIFEDRINKER_LARS', 'CHOPSUEY_CHUCKY', 'AMIGO_SABOTENDER' },
        SMN = { 'CARBUNCLE', 'IFRIT', 'TITAN', 'LEVIATHAN', 'GARUDA', 'SHIVA', 'RAMUH', 'FENRIR' },
    },
    MANEUVER = { PUP = { 'FIRE', 'ICE', 'WIND', 'EARTH', 'THUNDER', 'WATER', 'LIGHT', 'DARK' } },
}
M.PET_JUG_LEVEL = { COURIER_CARRIE = 1, HARE_FAMILIAR = 1, SHEEP_FAMILIAR = 1, CRAB_FAMILIAR = 1, TIGER_FAMILIAR = 28, FLOWERPOT_BILL = 28,
                    FLYTRAP_FAMILIAR = 28, LIZARD_FAMILIAR = 33, MAYFLY_FAMILIAR = 33, EFT_FAMILIAR = 33, BEETLE_FAMILIAR = 38, ANTLION_FAMILIAR = 38,
                    MITE_FAMILIAR = 43, KEENEARED_STEFFI = 43, LULLABY_MELODIA = 43, FLOWERPOT_BEN = 51, SABER_SIRAVARDE = 51, SHELLBUSTER_OROB = 53,
                    COLDBLOOD_COMO = 53, VORACIOUS_AUDREY = 53, AMBUSHER_ALLIE = 58, PANZER_GALAHAD = 63, LIFEDRINKER_LARS = 63, CHOPSUEY_CHUCKY = 63,
                    AMIGO_SABOTENDER = 75 }
M.PET_WHICH_DEFAULT = { CALL = { BST = 'The jug pet of its level', SMN = 'The avatar of its Summoner settings' },
                        MANEUVER = { PUP = 'The next missing one of its setup' } }

-- "CALL__GARUDA" -> 'CALL', 'GARUDA'; "CALL" -> 'CALL', nil
function M.pet_split(name)
    if type(name) ~= 'string' then
        return name, nil
    end

    local cmd, which = string.match(name, '^(%u+)__([%u%d_]+)$')
    if cmd ~= nil then
        return cmd, which
    end

    return name, nil
end

function M.pet_join(cmd, which)
    return (which ~= nil and which ~= '') and (cmd .. '__' .. which) or cmd
end

-- the names a pet command may take for a job (a list), or nil when it takes none
-- (0.4.65, server capability smn5) a Summoner's Call may name Diabolos too
function M.pet_choices(cmd, job)
    local list = (M.PET_WHICH[cmd or ''] or {})[job or '']
    if cmd == 'CALL' and job == 'SMN' and M.cap('smn5') then
        local more = {}
        for i, name in ipairs(list) do more[i] = name end
        more[#more + 1] = 'DIABOLOS'
        return more
    end

    return list
end
M.KIND_CODE, M.CODE_KIND = KIND_CODE, CODE_KIND
-- (0.4.14) the items "Use item" offers (the server's squad_item_rule.lua: the medicines and the juices), in menu order
M.ITEM_CHOICES = {
    { 'ECHO_DROPS', 'Echo Drops (Silence)' }, { 'ANTIDOTE', 'Antidote (Poison)' }, { 'EYE_DROPS', 'Eye Drops (Blindness)' },
    { 'HOLY_WATER', 'Holy Water (Doom, Curse)' }, { 'REMEDY', 'Remedy (Silence, Blind, Poison, Paralysis, Disease)' },
    -- (0.4.15, 2026-12-04, D25) HP / MP items: used only while the mate misses HP / MP (the rule's condition says how much)
    { 'POTION', 'Potion (HP)' }, { 'HI_POTION', 'Hi-Potion (HP)' }, { 'X_POTION', 'X-Potion (HP)' },
    { 'ETHER', 'Ether (MP)' }, { 'HI_ETHER', 'Hi-Ether (MP)' }, { 'SUPER_ETHER', 'Super Ether (MP)' },
    { 'ELIXIR', 'Elixir (HP and MP)' }, { 'HI_ELIXIR', 'Hi-Elixir (HP and MP)' },
    { 'ORANGE_JUICE', 'Orange Juice (Refresh)' }, { 'APPLE_JUICE', 'Apple Juice (Refresh)' }, { 'TOMATO_JUICE', 'Tomato Juice (Refresh)' },
    { 'PINEAPPLE_JUICE', 'Pineapple Juice (Refresh)' }, { 'GRAPE_JUICE', 'Grape Juice (Refresh 2)' },
    { 'MELON_JUICE', 'Melon Juice (Refresh 2)' }, { 'VAMPIRE_JUICE', 'Vampire Juice (Refresh 2, Regen)' },
    { 'STRANGE_JUICE', 'Strange Juice (Refresh 2)' }, { 'KITRON_JUICE', 'Kitron Juice (Refresh 3)' },
    { 'YAGUDO_DRINK', 'Yagudo Drink (Refresh 2)' },
}
M.MIN_SERVER    = 3                                             -- the wire format this editor writes (gambits_squad.lua)

-- (F22, server version 12) up to four conditions, all of them must hold; each about a subject: the rule's target (nil),
-- 'SELF' (the squad mate itself) or 'ENEMY' (the mate's combat target). The row keys of each slot:
-- (0.4.11) the 4th key: "or" with the condition above (true), else "and"; never on the first
-- (0.4.41, alliances; server cap ally1) up to eight conditions: the fifth to the eighth only with that server, each row shown
-- once the one before it is set
M.COND_SLOTS  = { { 'cond', 'arg', 'of1', 'or1' }, { 'cond2', 'arg2', 'of2', 'or2' }, { 'cond3', 'arg3', 'of3', 'or3' },
                  { 'cond4', 'arg4', 'of4', 'or4' }, { 'cond5', 'arg5', 'of5', 'or5' }, { 'cond6', 'arg6', 'of6', 'or6' },
                  { 'cond7', 'arg7', 'of7', 'or7' }, { 'cond8', 'arg8', 'of8', 'or8' } }
M.MAX_CONDS   = 8
M.LONG_CONDS  = 4 -- (what the 16-field form carries)
M.F22_SERVER  = 12
-- (0.4.6) T: the one the mate's enemy is attacking (server capability "rcond")
-- (0.4.21, Gambits-only plan) P: the mate's own pet (server capability "pet1")
M.SUBJECT_SUFFIX = { SELF = 'S', ENEMY = 'E', ENEMY_TARGET = 'T', PET = 'P' }
M.SUFFIX_SUBJECT = { S = 'SELF', E = 'ENEMY', T = 'ENEMY_TARGET', P = 'PET' }
-- (0.4.73, 2026-12-30, Discord Yurial; server cap rolesubj1) a party role as the one a condition is about: K Tank, H Healer,
-- M Melee, G Mage, R Ranged ("MPP_LT.H": a Healer's MP below). True when ANY living member of the party with that role meets
-- it, this mate included when it has the role; false when nobody has the role. The action still goes on the rule's target.
M.ROLE_SUBJECTS = { 'ROLE_TANK', 'ROLE_HEALER', 'ROLE_MELEE', 'ROLE_MAGE', 'ROLE_RANGED' }
M.ROLE_SUBJECT_SUFFIX = { ROLE_TANK = 'K', ROLE_HEALER = 'H', ROLE_MELEE = 'M', ROLE_MAGE = 'G', ROLE_RANGED = 'R' }
M.ROLE_SUBJECT_WORD = { ROLE_TANK = 'Tank', ROLE_HEALER = 'Healer', ROLE_MELEE = 'Melee', ROLE_MAGE = 'Mage', ROLE_RANGED = 'Ranged' }
for _, roleSubject in ipairs(M.ROLE_SUBJECTS) do
    M.SUBJECT_SUFFIX[roleSubject] = M.ROLE_SUBJECT_SUFFIX[roleSubject]
    M.SUFFIX_SUBJECT[M.ROLE_SUBJECT_SUFFIX[roleSubject]] = roleSubject
end

-- "Healer: " in the rule list, "a Healer: " in the full wording; '' for any other subject
function M.role_subject_prefix(of, long)
    local word = M.ROLE_SUBJECT_WORD[of or '']
    if word == nil then
        -- (0.4.73, 2026-12-31) a named member: "Kupipi: ", "You: " ("you: " in the full wording)
        local member = M.member_label(of)
        if member ~= nil then
            return ((long and of == M.MEMBER_YOU) and 'you' or member) .. ': '
        end

        return ''
    end

    return long and ((word == 'Tank' or word == 'Healer' or word == 'Mage') and ('a ' .. word .. ': ') or ('a ' .. word .. ' member: ')) or (word .. ': ')
end

-- (0.4.73, 2026-12-31, the owner: "Kupipi: MP below 35% -> Convert"; server cap namesubj1) one named member of your squad as
-- the one a condition is about. Kept as the subject 'NAME_' and the member's plain name (M.plain_name: 'NAME_KUPIPI'), or
-- 'NAME_YOU' for you; on the wire "MPP_LT.N-KUPIPI" (".NO-KUPIPI" joined by "or"). The server looks for that member each time
-- the rule is tried: nobody of that name in the party (dismissed, renamed, a Rule Set from someone else), or the member
-- dead or in another zone, and the condition is FALSE - it is never read on somebody else. The action still goes on the
-- rule's own target. A name never travels in a share code (M.strip_members); "you" does.
M.MEMBER_PREFIX = 'NAME_'
M.MEMBER_YOU = 'NAME_YOU'
-- 'NAME_KUPIPI' -> 'KUPIPI' ('NAME_YOU' -> 'YOU'); nil for any other subject
function M.member_subject(of)
    if type(of) ~= 'string' or string.sub(of, 1, #M.MEMBER_PREFIX) ~= M.MEMBER_PREFIX then
        return nil
    end

    local name = string.sub(of, #M.MEMBER_PREFIX + 1)
    return string.match(name, '^[A-Z0-9_]+$') ~= nil and string.match(name, '[A-Z]') ~= nil and name or nil
end

-- the members a condition can be about: { subject, label }, you first. Not the member the rules are for ("This mate" is
-- that one), and no "you" in your own character's rules.
function M.member_choices(mate)
    local out = {}
    if not (mate and mate.kind == 'me') then
        out[#out + 1] = { M.MEMBER_YOU, 'You' }
    end

    local seen = { YOU = true }
    for _, m in ipairs(S.mates or {}) do
        local plain = M.plain_name(m.name or '')
        if m ~= mate and m.kind ~= 'me' and plain ~= '' and string.match(plain, '[A-Z]') and #plain <= M.ENEMY_NAME_MAX and not seen[plain] then
            seen[plain] = true
            out[#out + 1] = { M.MEMBER_PREFIX .. plain, m.name }
        end
    end

    return out
end

-- is the member a subject names one of your members now (you always are; any other subject: true)?
function M.member_known(of)
    local name = M.member_subject(of)
    if name == nil or of == M.MEMBER_YOU then
        return true
    end

    for _, m in ipairs(S.mates or {}) do
        if m.kind ~= 'me' and M.plain_name(m.name or '') == name then
            return true
        end
    end

    return false
end

-- "You", "Kupipi" (the member's own spelling when it is one of yours, else the plain name made readable); nil for any
-- other subject
function M.member_label(of)
    local name = M.member_subject(of)
    if name == nil then
        return nil
    elseif of == M.MEMBER_YOU then
        return 'You'
    end

    for _, m in ipairs(S.mates or {}) do
        if m.kind ~= 'me' and M.plain_name(m.name or '') == name then
            return m.name
        end
    end

    return M.pretty(name)
end

-- the server capability a subject needs to be offered and saved, or nil
function M.subject_cap(of)
    return M.LATE_SUBJECTS[of or ''] or (M.member_subject(of) ~= nil and 'namesubj1' or nil)
end

-- (0.4.73) a share code never carries a member's name: it means nobody in another player's squad, and a rule about
-- Kupipi's MP must not turn into a rule about somebody else's. On such a row the name is taken off (the condition is then
-- about the rule's target, as a new condition is) and the row is switched off, for whoever takes the code to choose a member
-- and switch it on. "You" travels. Returns how many rows were changed.
function M.strip_members(rows)
    local changed = 0
    for _, r in ipairs(rows or {}) do
        local hit = false
        for _, keys in ipairs(M.COND_SLOTS) do
            if M.member_subject(r[keys[3]]) ~= nil and r[keys[3]] ~= M.MEMBER_YOU then
                r[keys[3]] = nil
                hit = true
            end
        end

        if hit then
            r.on = false
            changed = changed + 1
        end
    end

    return changed
end

-- (0.4.73) the named members of rules that came in a share code or an older text: "you" and a member of yours are kept with
-- a server that reads them (cap namesubj1). Any other one - a name that is none of your members, or any named member on a
-- server without the update - is taken off as on Export: the condition is about the rule's target and the rule is switched
-- off. Returns what to tell the player; the import is never refused for it.
function M.import_members(rows)
    local notes = {}
    for i, r in ipairs(rows or {}) do
        local hit = nil
        for _, keys in ipairs(M.COND_SLOTS) do
            local of = r[keys[3]]
            if M.member_subject(of) ~= nil then
                if not M.cap('namesubj1') then
                    hit = string.format('Rule %d has a condition about a named member (%s), which needs the server update', i, M.member_label(of))
                    r[keys[3]] = nil
                elseif not M.member_known(of) then
                    hit = string.format('Rule %d has a condition about %s, who is not one of your members', i, M.member_label(of))
                    r[keys[3]] = nil
                end
            end
        end

        if hit ~= nil then
            r.on = false
            notes[#notes + 1] = hit .. ': here it is about the rule\'s target and the rule is switched off. Choose who it is about, then switch it on.'
        end
    end

    return notes
end
-- conditions that do not read a subject (the same list as squad_rulesets.lua R.SUBJECTLESS)
M.SUBJECTLESS = { ALWAYS = true, RANDOM = true, TIMER = true, PARTY_COUNT = true, ENEMY_COUNT = true, ENEMY_FAMILY = true,
                  PT_HAS_TANK = true, NOT_PT_HAS_TANK = true, JA_ON_COOLDOWN = true, JA_READY = true, ENEMY_ECOSYSTEM = true, OUT_OF_COMBAT = true,
                  NOT_ENEMY_ECOSYSTEM = true, SC_PARTNER_READY = true, NOT_IN_MELEE_REACH = true, IN_MELEE_REACH = true,
                  HATE_LT = true, HATE_GTE = true, ENEMY_NAMED = true, NOT_ENEMY_NAMED = true, ENEMY_MOVE = true,
                  ENEMY_WATCH = true, ENEMY_EFFECTS = true, ENEMY_KILL_NEXT = true, -- (0.4.41, alliances)
                  HATE_LT_TANK = true, MAIN_TANK_NOT_ON = true } -- (0.4.45; 0.4.61)

-- (0.4.62) takes a condition out of a row; the ones after it move up
function M.drop_cond(r, name)
    for i = #M.COND_SLOTS, 1, -1 do
        if r[M.COND_SLOTS[i][1]] == name then
            for j = i, #M.COND_SLOTS do
                local to, from = M.COND_SLOTS[j], M.COND_SLOTS[j + 1]
                for k = 1, 4 do
                    r[to[k]] = from ~= nil and r[from[k]] or nil
                end
            end
        end
    end

    r.or1 = nil -- (never on the first)
end

-- the conditions of a row in order: { { cond, arg, of }, ... } (slots after an empty one are not read)
function M.cond_pairs(r)
    local out = {}
    for _, keys in ipairs(M.COND_SLOTS) do
        if r[keys[1]] == nil then
            break
        end

        out[#out + 1] = { r[keys[1]], r[keys[2]], r[keys[3]], r[keys[4]] == true } -- ([4]: "or" with the one before)
    end

    return out
end

-- (0.4.37, 2026-12-12) Sneak Attack and Trick Attack: the first slot of a row whose condition asks whether one of them is on
-- this mate, or nil. present = true: only "has it" that must hold (not joined by "or")
M.SATA_EFFECTS = { SNEAK_ATTACK = true, TRICK_ATTACK = true }
function M.sata_cond(r, present)
    local pairsOf = M.cond_pairs(r)
    for i, p in ipairs(pairsOf) do
        local mine = p[3] == 'SELF' or (p[3] == nil and r.target == 'SELF')
        local alone = not p[4] and not (pairsOf[i + 1] and pairsOf[i + 1][4])
        if mine and M.SATA_EFFECTS[p[2] or ''] and (p[1] == 'STATUS' or p[1] == 'NOT_STATUS') and (not present or (p[1] == 'STATUS' and alone)) then
            return i
        end
    end

    return nil
end

-- (0.4.38, server cap fallen1) the target "Fallen party member" is for a Raise only, and a Raise only works on it
M.RAISE_SPELLS = { RAISE = true, RAISE_II = true, RAISE_III = true, ARISE = true }
function M.is_raise(r)
    return (r.kind == 'family' and r.name == 'RAISE') or (r.kind == 'spell' and M.RAISE_SPELLS[r.name or ''] == true)
end

-- that target was chosen: the action becomes a Raise when it is something else
-- (0.4.41, 2026-12-14, Discord Jaymz) a skillchain or an enemy action is read on the enemy. A rule whose target goes from the
-- enemy to a member keeps such a condition about the enemy: without it "Target" would mean the member, and never hold.
M.READS_ENEMY = { TARGET = true, ENEMY_ADD = true } -- (the rule's "Target" is a monster)
function M.fit_enemy_conds(r)
    if M.READS_ENEMY[r.target or ''] or not M.f22_ready() then
        return
    end

    for _, slot in ipairs(M.COND_SLOTS) do
        local info = r[slot[1]] and M.SUBJECT_OF[r[slot[1]]]
        if info and info.subj.enemyOnly and r[slot[3]] == nil then
            r[slot[3]] = 'ENEMY'
        end
    end
end

function M.fit_fallen(r)
    if r.target == 'PARTY_FALLEN' and not M.is_raise(r) then
        r.kind, r.name = 'family', 'RAISE'
    end
end

-- the first rule that casts a Raise on someone standing, or nil
function M.raise_misplaced(d)
    for i, r in ipairs(d.rules or {}) do
        if r.on ~= false and not r.opaque and r.target ~= 'PARTY_FALLEN' and M.is_raise(r) then
            return i
        end
    end

    return nil
end

-- True when the rules wait for each other: a Sneak / Trick Attack rule with a TP condition is used only when a weapon skill
-- could go right now, and every weapon skill rule asks for Sneak / Trick Attack to be on first. Nothing ever happens then.
function M.sata_locked(d)
    local ability, ws = false, false
    for _, r in ipairs(type(d) == 'table' and d.rules or {}) do
        if r.on ~= false and r.kind == 'sata' then
            return false
        elseif r.on ~= false and r.kind == 'ws' then
            ws = true
            if not M.sata_cond(r, true) then
                return false
            end
        elseif r.on ~= false and r.kind == 'ja' and M.SATA_EFFECTS[r.name or ''] then
            for _, p in ipairs(M.cond_pairs(r)) do
                ability = ability or p[1] == 'TP_GTE'
            end
        end
    end

    return ability and ws
end

-- (F22) what the subject picker says: the rule's target (nil), the mate itself, the mate's enemy
M.SUBJECT_NAMES = { TARGET = 'Target', SELF = 'This mate', ENEMY = 'Its enemy', ENEMY_TARGET = 'Its enemy\'s target', PET = 'Its pet' } -- (0.4.9: 'This mate')
M.SUBJECT_ORDER = { 'TARGET', 'SELF', 'ENEMY', 'ENEMY_TARGET', 'PET' }
-- (0.4.6) subjects offered only with a server capability (a saved rule with one is still shown and checked)
M.LATE_SUBJECTS = { ENEMY_TARGET = 'rcond', PET = 'pet1' }
M.SUBJECT_PICK_HELP = {
    TARGET = 'The condition is about the rule\'s target (the member a Cure is for, the enemy of a nuke), as always.',
    SELF   = 'The condition is about this squad mate itself, whatever the rule\'s target is: "Self: MP at least 30%".',
    ENEMY  = 'The condition is about the enemy this squad mate is fighting, whatever the rule\'s target is: "Its enemy: HP below 50%".',
    ENEMY_TARGET = 'The condition is about the one the mate\'s enemy is attacking now (you, a mate, a pet), whatever the rule\'s '
        .. 'target is: "Its enemy\'s target: Party role is a Mage -> Provoke", or "Its enemy\'s target: Missing effect '
        .. 'COPY_IMAGE -> Provoke" (do not pull it off a Ninja with shadows). False when the enemy attacks nobody.',
    PET = 'The condition is about this squad mate\'s own pet (jug pet, wyvern, avatar, automaton), whatever the rule\'s target '
        .. 'is: "Its pet: HP below 50% -> Tend it (Reward)". False when no pet is out.',
}

-- (0.4.6) the subjects the picker offers: the late ones only with their capability, or when the rule already has one
function M.subject_order(current, cond)
    local out = {}
    local info = cond and M.SUBJECT_OF[cond]
    for _, v in ipairs(M.SUBJECT_ORDER) do
        local nestedPet = v == 'PET' and info and (info.subj.key == 'PET' or info.subj.key == 'LUOPAN')
        if v == current or (not nestedPet and (M.LATE_SUBJECTS[v] == nil or M.cap(M.LATE_SUBJECTS[v]))) then
            out[#out + 1] = v
        end
    end

    -- (0.4.73, 2026-12-31; server cap namesubj1) then you and the members of your squad, by name; one a saved rule names
    -- that is not there now stays in the list ("Kupipi (not here)")
    local listed = false
    if M.cap('namesubj1') then
        for _, choice in ipairs(M.member_choices(M.mate())) do
            out[#out + 1] = choice[1]
            listed = listed or choice[1] == current
        end
    end

    if M.member_subject(current) ~= nil and not listed then
        out[#out + 1] = current
    end

    return out
end
function M.subject_label(of)
    local member = M.member_label(of)
    if member ~= nil then
        return member .. (M.member_known(of) and '' or ' (not here)')
    end

    return M.SUBJECT_NAMES[of or 'TARGET'] or tostring(of)
end

-- the help of a choice in the "who" list
function M.subject_pick_help(of)
    if M.member_subject(of) ~= nil then
        return (of == M.MEMBER_YOU and 'The condition is about you' or ('The condition is about ' .. M.member_label(of)))
            .. ', whatever the rule\'s target is: "Kupipi: MP below 35% -> Convert". The action still goes on the rule\'s own '
            .. 'target. False while that member is not in the party, is dead or is in another zone (dismissed, renamed): the '
            .. 'rule never looks at somebody else instead. A share code keeps "You"; a member\'s name is left out of it and the '
            .. 'rule is switched off there.'
    end

    return M.SUBJECT_PICK_HELP[of or 'TARGET']
end

-- (0.4.73, server cap rolesubj1) the party roles in the "who" list, after the others
for _, roleSubject in ipairs(M.ROLE_SUBJECTS) do
    local word = M.ROLE_SUBJECT_WORD[roleSubject]
    M.SUBJECT_NAMES[roleSubject] = 'Any ' .. word
    M.SUBJECT_ORDER[#M.SUBJECT_ORDER + 1] = roleSubject
    M.LATE_SUBJECTS[roleSubject] = 'rolesubj1'
    M.SUBJECT_PICK_HELP[roleSubject] = 'The condition is about the party members with the role ' .. word .. ' (Party roles, else the main job), '
        .. 'whatever the rule\'s target is: true when any one of them who is alive meets it, this mate included when it has the '
        .. 'role; false when nobody has the role. The action still goes on the rule\'s own target: "Party member: HP below 50% '
        .. 'and Any Healer: MP below 35% -> Cure".'
end

-- (0.4.41, alliances; server cap ally1) what a rule may carry beside its conditions. In the row:
--   r.scope       'A' the alliance, '1' / '2' / '3' that party; nil = the member's own party. Only on a party target, and only
--                 for an action whose data reaches that far (M.scope_allowed: the server's list "awd"); the engine keeps
--                 any other rule in its own party whatever the row says.
--   r.tacticsIn   the tactics the rule is in, names joined by "." ("air.cleave"): in play only while one of them is on
--   r.tacticsNot  the tactics it is not in ("burn"): out of play while one of them is on
--   r.turn        in turn: one member takes each event, by the role's turn order
--   r.free2hr     fires on its own: a two-hour that "hold 2hr" does not stop
-- Such a row travels in 28 fields: the 16 of the long form, two that once named gear sets (empty since 0.4.76,
-- v0.4.27 / v0.4.29), COND5,ARG5 .. COND8,ARG8, SCOPE, TACTICS ("air.cleave-burn"). (27 fields, without the start set: read too.)
M.SCOPE_ORDER  = { 'OWN', 'A', '1', '2', '3' }
-- (0.4.52, the owner could not find it) shown as "Reach", right under the target: whom a party target may mean
M.SCOPE_LABELS = { OWN = 'Own party', A = 'Whole alliance', ['1'] = 'Party 1', ['2'] = 'Party 2', ['3'] = 'Party 3' }
M.SCOPE_TARGETS = { PARTY = true, PARTY_LOWEST_HPP = true, TANK = true, MELEE = true, RANGED = true, CASTER = true, HEALER = true,
                    TOP_ENMITY = true, PARTY_FALLEN = true, MAIN_TANK = true, OFF_TANK = true, ACTIVE_TANK = true }
M.ALLY_TARGETS = { MAIN_TANK = true, OFF_TANK = true, ACTIVE_TANK = true } -- (0.4.56) offered with Show alliance fields (M.ally_fields)
M.MAX_TACTICS = 32
function M.needs_wide(r)
    for slot = M.LONG_CONDS + 1, M.MAX_CONDS do
        if r[M.COND_SLOTS[slot][1]] ~= nil then
            return true
        end
    end

    return r.scope ~= nil or r.tacticsIn ~= nil or r.tacticsNot ~= nil or r.turn == true or r.free2hr == true
end

function M.is_tactic_name(text)
    return type(text) == 'string' and #text <= 16 and string.match(text, '^[a-z][a-z0-9]*$') ~= nil
end

-- (0.4.52, the owner: "being in alliance seems like a defined game state") the built-in gate is the game's state, not a
-- label the player calls. It stays stored as a tactic (tacticsIn / tacticsNot, field 28), but the editor shows and offers it
-- as a condition, in "Game state" under the conditions. It does not use one of a rule's eight condition places. The server
-- (alliance.lua A.builtinTactics) turns it on per member:
--   alliance   the member stands in a formed alliance (also a second player's members in his alliance)
-- (0.4.58i, design F17: "Sleep adds" is not a switch any more) the second gate, sleepadds, is gone: sleeping adds is plain
-- Gambits rules. The server keeps the word reserved (alliance.lua A.reserve: no tactic, mark or plan may be called it), and
-- so does this editor (M.RESERVED_TACTICS); a rule that still names it has it taken off when it is read (M.decode_rule).
M.STATE_GATES = { 'alliance' }
M.STATE_WORDS = {
    alliance  = { ['in'] = 'In an alliance', ['not'] = 'Not in an alliance' },
}
M.STATE_HELP = {
    alliance  = 'Whether this member stands in a formed alliance (!squad alliance form). In a party of six it is not.',
}
function M.is_state_gate(name)
    return M.STATE_WORDS[name or ''] ~= nil
end

-- (0.4.58i) names no tactic may have: the gates that are gone (the server reserves them too)
M.RESERVED_TACTICS = { sleepadds = 'it was the Sleep adds switch, which is gone' }
function M.is_reserved_tactic(name)
    return M.RESERVED_TACTICS[name or ''] ~= nil
end

-- (0.4.58i; 0.4.58k as the server's R.dropSleepAdds) the gone Sleep adds switch taken off a rule: "only while Sleep adds is
-- on" (in) -> the name goes and the rule runs by its own conditions; "only while Sleep adds is off" (not) -> the name goes
-- and the rule is switched OFF (it would otherwise fire where it never did). Marked on the rule (r.sleepGone) for the note.
local function drop_sleep(r, tin, tnot)
    local mark = nil
    local function without(list, kind)
        local out = {}
        for _, name in ipairs(list) do
            if M.is_reserved_tactic(name) then
                mark = mark or {}
                mark[kind] = true
            else
                out[#out + 1] = name
            end
        end

        return out
    end

    tin, tnot = without(tin, 'in'), without(tnot, 'not')
    if mark then
        r.sleepGone = mark
        if mark['not'] then
            r.on = false
        end
    end

    return tin, tnot
end
M._drop_sleep = drop_sleep

-- (0.4.58k) what was taken off the rules of ONE load (a set opened, a code applied, a draft restored), and the marks cleared:
-- { { i = rule number, off = true when it was switched off, still = 'air.burn' or nil }, ... }
function M.sleep_report(rules)
    local out = {}
    for i, r in ipairs(type(rules) == 'table' and rules or {}) do
        if type(r) == 'table' and r.sleepGone then
            local still = {}
            for _, key in ipairs({ 'tacticsIn', 'tacticsNot' }) do
                if r[key] then
                    still[#still + 1] = r[key]
                end
            end

            out[#out + 1] = { i = i, off = r.sleepGone['not'] == true, still = #still > 0 and table.concat(still, '.') or nil }
            r.sleepGone = nil
        end
    end

    return out
end

-- (0.4.58i) a loaded set's rows (tables): the reserved names taken off as above -> the report of this load
function M.strip_reserved(rules)
    for _, r in ipairs(type(rules) == 'table' and rules or {}) do
        if type(r) == 'table' then
            local lists = {}
            for _, key in ipairs({ 'tacticsIn', 'tacticsNot' }) do
                local list = {}
                for name in string.gmatch(type(r[key]) == 'string' and r[key] or '', '[^%.]+') do
                    list[#list + 1] = name
                end

                lists[key] = list
            end

            local tin, tnot = drop_sleep(r, lists.tacticsIn, lists.tacticsNot)
            if r.sleepGone then
                r.tacticsIn = #tin > 0 and table.concat(tin, '.') or nil
                r.tacticsNot = #tnot > 0 and table.concat(tnot, '.') or nil
            end
        end
    end

    return M.sleep_report(rules)
end

-- (0.4.58k) the note of one load, said only for the set or draft actually opened or applied
function M.sleep_note_text(report)
    if type(report) ~= 'table' or #report == 0 then
        return nil
    end

    local parts = {}
    for _, e in ipairs(report) do
        local text = e.off and string.format('rule %d ran only while Sleep adds was off: it is switched off now; switch it on again if '
            .. 'you want it', e.i) or string.format('rule %d waited for Sleep adds: it runs by its own conditions now', e.i)
        if e.still then
            text = text .. string.format(' (it still waits for its tactics: %s)', string.gsub(e.still, '%.', ', '))
        end

        parts[#parts + 1] = text
    end

    return '"Sleep adds" is no switch any more. ' .. string.upper(string.sub(table.concat(parts, '; '), 1, 1))
        .. string.sub(table.concat(parts, '; '), 2) .. '.'
end

function M.sleep_note(report)
    local text = M.sleep_note_text(report)
    if text then
        say(text, 'warn')
    end

    return text
end

-- the game-state conditions of a row, in words, in order: { 'In an alliance', ... } (the "in" ones, any of which is enough,
-- then the "not" ones)
function M.state_words(r)
    local ins, nots = {}, {}
    for _, name in ipairs(M.STATE_GATES) do
        local state = M.tactic_state(r, name)
        if state == 'in' then
            ins[#ins + 1] = M.STATE_WORDS[name]['in']
        elseif state == 'not' then
            nots[#nots + 1] = M.STATE_WORDS[name]['not']
        end
    end

    return ins, nots
end

-- "air.cleave" -> { air = true, cleave = true }
function M.tactic_set(text)
    local set = {}
    for name in string.gmatch(text or '', '[^%.]+') do
        set[name] = true
    end

    return set
end

-- the state of one tactic in a row: 'in', 'not' or nil; and the next one a click gives (in -> not -> off -> in)
function M.tactic_state(r, name)
    if M.tactic_set(r.tacticsIn)[name] then
        return 'in'
    end

    return M.tactic_set(r.tacticsNot)[name] and 'not' or nil
end

function M.set_tactic_state(r, name, state)
    for _, key in ipairs({ 'tacticsIn', 'tacticsNot' }) do
        local names, want = {}, (key == 'tacticsIn' and state == 'in') or (key == 'tacticsNot' and state == 'not')
        local had = false
        for old in string.gmatch(r[key] or '', '[^%.]+') do
            had = had or old == name
            if old ~= name or want then
                names[#names + 1] = old
            end
        end

        if want and not had then
            names[#names + 1] = name
        end

        r[key] = #names > 0 and table.concat(names, '.') or nil
    end
end

-- every tactic the rules of a draft name, in the order they first appear; the game-state gates only with withState (the
-- server counts them among a set's tactics)
function M.tactic_names(rules, withState)
    local out, seen = {}, {}
    for _, r in ipairs(rules or {}) do
        for _, key in ipairs({ 'tacticsIn', 'tacticsNot' }) do
            for name in string.gmatch(type(r) == 'table' and r[key] or '', '[^%.]+') do
                if not seen[name] and (withState or not M.is_state_gate(name)) then
                    seen[name] = true
                    out[#out + 1] = name
                end
            end
        end
    end

    return out
end

-- (fix pass, 2026-12-16) may a rule of this set name this tactic? A name the set already has (another rule names it) costs
-- no room; a new one only while the set names fewer than M.MAX_TACTICS
function M.tactic_fits(rules, name)
    local names = M.tactic_names(rules)
    for _, have in ipairs(names) do
        if have == name then
            return true
        end
    end

    return #names < M.MAX_TACTICS
end

-- "tactic air or cleave; not burn" (nil without one): the player's own tactics only (the game-state gates are conditions,
-- M.state_words). (0.4.52) A rule "in" both a tactic and a game state is in play while any of them holds: then the game
-- state is named in the same group ("tactic air or In an alliance").
function M.tactics_text(r)
    local ins, nots = {}, {}
    for name in string.gmatch(r.tacticsIn or '', '[^%.]+') do
        ins[#ins + 1] = not M.is_state_gate(name) and name or nil
    end

    for name in string.gmatch(r.tacticsNot or '', '[^%.]+') do
        nots[#nots + 1] = not M.is_state_gate(name) and name or nil
    end

    local parts = {}
    if #ins > 0 then
        local stateIns = M.state_words(r)
        parts[#parts + 1] = 'tactic ' .. table.concat(ins, ' or ') .. (#stateIns > 0 and (' or ' .. table.concat(stateIns, ' or ')) or '')
    end

    if #nots > 0 then
        parts[#parts + 1] = 'not tactic ' .. table.concat(nots, ', ')
    end

    return #parts > 0 and table.concat(parts, '; ') or nil
end

-- true when the rule is "in" a tactic of the player's own (then its "in" game states are named with it, M.tactics_text)
function M.has_own_in_tactic(r)
    for name in string.gmatch(r.tacticsIn or '', '[^%.]+') do
        if not M.is_state_gate(name) then
            return true
        end
    end

    return false
end

-- does the game data let this row's action reach past the member's own party? true / false, nil while the server's list
-- (S.wide, request awd) is not here
function M.scope_allowed(r)
    if r.kind == 'curefit' or r.kind == 'cleanse' then
        return true
    end

    -- (0.4.67) Haste, Protect and Shell reach the alliance; the other ticked buffs stay in the party
    if r.kind == 'keepbuffs' then
        for _, bit in ipairs(M.KEEP_BUFFS_WIDE) do
            if M.ailment_has(r.name, bit) then
                return true
            end
        end

        return false
    end

    local list = S.wide and S.wide.by and ({ family = S.wide.by.f, spell = S.wide.by.s, ja = S.wide.by.j })[r.kind or '']
    if S.wide == nil or S.wide.by == nil then
        return nil
    end

    return list ~= nil and list[r.name or ''] == true
end

-- (0.4.52, the owner: Refresh for everyone) why a party action stays in the caster's party, and what to do instead: one
-- sentence for the Reach field when the game's data keeps this action in its own party (M.scope_allowed false)
M.REACH_WHO = {
    { 'REFRESH', 'Refresh', 'a Red Mage' }, { 'REGEN', 'Regen', 'a White Mage' }, { 'CURAGA', 'Curaga', 'a healer' },
    { 'ERASE', 'Erase', 'a White Mage' }, { 'PROTECTRA', 'Protectra', 'a White Mage' }, { 'SHELLRA', 'Shellra', 'a White Mage' },
    { '_ROLL', 'A Phantom Roll', 'a Corsair' },
}
M.SONG_NAMES = { MINUET = true, MADRIGAL = true, MARCH = true, BALLAD = true, MINNE = true, PAEON = true, MAMBO = true, ETUDE = true,
                 CAROL = true, PRELUDE = true, MAZURKA = true, HYMNUS = true, MINNE_ = true }
function M.reach_note(r)
    local name = string.upper(M.FIT_JOBS[r.kind or ''] and r.kind or r.name or '')
    for _, entry in ipairs(M.REACH_WHO) do
        if string.find(name, entry[1], 1, true) then
            return string.format('%s can only be cast on the caster\'s own party (the game\'s rule). For the whole alliance, put %s in '
                .. 'each party.', entry[2], entry[3])
        end
    end

    for song in pairs(M.SONG_NAMES) do
        if string.find(name, song, 1, true) then
            return 'A song reaches only the Bard\'s own party (the game\'s rule). For the whole alliance, put a Bard in each party.'
        end
    end

    return 'This action can only reach the caster\'s own party (the game\'s rule). For the whole alliance, give a member of each '
        .. 'party a rule like this one.'
end

-- true when a row needs the long wire form (server version 12): a third or fourth condition, a subject, Wake to act,
-- (0.4.17) Also out of combat
function M.needs_long(r)
    if r.cond3 ~= nil or r.cond4 ~= nil or r.wake == true or r.ooc == true or r.early == true then -- (0.4.25: Refresh early)
        return true
    end

    if M.needs_wide(r) then -- (0.4.41: the 28 fields are the long form and more)
        return true
    end

    for _, keys in ipairs(M.COND_SLOTS) do
        if r[keys[3]] ~= nil or r[keys[4]] == true then -- (0.4.11: "or" too)
            return true
        end
    end

    return false
end

-- (0.4.11) the server joins conditions by "or" (capability logic1)
function M.or_ready()
    return M.f22_ready() and M.cap('logic1') == true
end

-- (0.4.11) the conditions in their groups: { { pair, pair }, { pair } } - "or" inside a group, "and" between groups
function M.cond_groups(r)
    local groups = {}
    for i, p in ipairs(M.cond_pairs(r)) do
        if i > 1 and p[4] and #groups > 0 then
            table.insert(groups[#groups], p)
        else
            groups[#groups + 1] = { p }
        end
    end

    return groups
end

local function split(text, sep)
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
M.split = split

-- an editor row { on, target, cond, arg, cond2, arg2, kind, name, retry, level, id } <->
-- "1,PARTY,HPP_LT,50,,,f,CURE,[,LEVEL[,ID]]" (the same as gambits_squad.lua version 3; LEVEL and ID only when set;
-- ID only for a rule whose id is not "r<position>")
-- (0.3.3, server version 9) a role target's included / excluded roles ride in the TARGET field: "MELEE-TANK" (melee, not
-- tanks), "TANK.CASTER" (tanks or mages). In the row: r.rolesIn / r.rolesOut, role names joined by "." in M.ROLE_ORDER.
-- (2026-12-06, r65; the owner) HEALER too: as a role to include / exclude and as a target with them, only with the server's
-- capability noteco1 (M.role_ready); without it the rows show the four roles as before
M.ROLE_ORDER  = { 'TANK', 'MELEE', 'CASTER', 'RANGED', 'HEALER' }
M.ROLE_TARGET = { TANK = true, MELEE = true, CASTER = true, RANGED = true, HEALER = true }
M.ROLE_SERVER = 9

-- true when this role (as a filter or as the target) can be used with the connected server
function M.role_ready(role)
    return role ~= 'HEALER' or (M.cap ~= nil and M.cap('noteco1'))
end

function M.target_token(r)
    local text = r.target == nil and '' or tostring(r.target)
    for role in string.gmatch(r.rolesIn or '', '[^%.]+') do
        text = text .. '.' .. role
    end

    for role in string.gmatch(r.rolesOut or '', '[^%.]+') do
        text = text .. '-' .. role
    end

    return text
end

-- "MELEE-TANK" -> 'MELEE', nil, 'TANK' (nil target for a malformed field)
function M.parse_target(token)
    local parts = split(token or '', '-')
    local head = split(parts[1], '.')
    if head[1] == '' and #head == 1 and #parts == 1 then
        return nil, nil, nil, true -- (an empty target: as before)
    end

    for i, name in ipairs(head) do
        if not string.match(name, '^[A-Z][A-Z_]*$') then
            return nil
        end
    end

    for i = 2, #parts do
        if not string.match(parts[i], '^[A-Z][A-Z_]*$') then
            return nil
        end
    end

    local inc, exc = {}, {}
    for i = 2, #head do inc[#inc + 1] = head[i] end
    for i = 2, #parts do exc[#exc + 1] = parts[i] end
    return head[1], #inc > 0 and table.concat(inc, '.') or nil, #exc > 0 and table.concat(exc, '.') or nil
end

function M.role_set(text)
    local t = {}
    for role in string.gmatch(text or '', '[^%.]+') do
        t[role] = true
    end

    return t
end

-- turns one role on or off in r.rolesIn ('in') or r.rolesOut ('out'); a role is in one list at most, never the target's
-- own role; the lists stay in M.ROLE_ORDER
function M.set_role(r, which, role, on)
    local inc, exc = M.role_set(r.rolesIn), M.role_set(r.rolesOut)
    local mine, other = which == 'in' and inc or exc, which == 'in' and exc or inc
    if role == r.target then
        on = false
    end

    mine[role] = on or nil
    if on then
        other[role] = nil
    end

    local function text(set)
        local out = {}
        for _, name in ipairs(M.ROLE_ORDER) do
            if set[name] then out[#out + 1] = name end
        end

        return #out > 0 and table.concat(out, '.') or nil
    end

    r.rolesIn, r.rolesOut = text(inc), text(exc)
end

-- (0.3.3) one role's state in a rule: 'target' (the target's own role), 'out', 'in' or 'none'. A role in BOTH lists
-- (hand-made data) is 'out': the engine gives exclusion the precedence. Reading never changes the rule.
function M.role_state(r, role)
    if role == r.target then
        return 'target'
    elseif M.role_set(r.rolesOut)[role] then
        return 'out'
    elseif M.role_set(r.rolesIn)[role] then
        return 'in'
    end

    return 'none'
end

-- sets one role to 'none', 'in' or 'out' (never both; the target's own role is never changed)
function M.set_role_state(r, role, state)
    if role == r.target then
        return
    end

    M.role_memory[r] = nil -- (a choice of the player's own: what the rule had before it no longer counts)
    M.set_role(r, 'in', role, state == 'in')
    M.set_role(r, 'out', role, state == 'out')
end

-- true when a role is in both lists, or the target's own role is in one of them (data the editor never makes itself)
function M.roles_conflict(r)
    local inc, exc = M.role_set(r.rolesIn), M.role_set(r.rolesOut)
    if r.target and (inc[r.target] or exc[r.target]) then
        return true
    end

    for role in pairs(exc) do
        if inc[role] then
            return true
        end
    end

    return false
end

-- the rule's roles as the engine reads them: a role in both lists only Excluded, the target's own role in neither list
-- (it always counts); the lists in M.ROLE_ORDER. Changes the rule; returns true when something changed.
function M.normalize_roles(r)
    if r.rolesIn == nil and r.rolesOut == nil then
        return false
    end

    local before = (r.rolesIn or '') .. '|' .. (r.rolesOut or '')
    local inc, exc = M.role_set(r.rolesIn), M.role_set(r.rolesOut)
    local function text(set, drop)
        local out = {}
        for _, name in ipairs(M.ROLE_ORDER) do
            if set[name] and not drop[name] and name ~= r.target then out[#out + 1] = name end
        end

        return #out > 0 and table.concat(out, '.') or nil
    end

    r.rolesIn, r.rolesOut = text(inc, exc), text(exc, {})
    return (r.rolesIn or '') .. '|' .. (r.rolesOut or '') ~= before
end

-- a normalised copy (for the editor's display and checks without touching the rule)
function M.normalized_copy(r)
    local c = {}
    for k, v in pairs(r) do c[k] = v end
    M.normalize_roles(c)
    return c
end
-- after the target changed: no role filter for a target without roles; the new target's own role leaves the lists
-- (0.4.77, 2027-01-02, Discord Jaymz: Ballad on the melee) oldTarget: the target before. What the rule had there is remembered
-- (beside the rule, never in it: nothing of this is saved or shared) and comes back with that target: "Mage, never Melee" changed
-- to Party member and back lost its "never Melee" without a word. Choosing a role by hand in between forgets it (M.set_role_state).
M.role_memory = setmetatable({}, { __mode = 'k' }) -- [rule] = { [target] = { rolesIn, rolesOut } }
function M.fit_roles(r, oldTarget)
    if oldTarget ~= nil and oldTarget ~= r.target then
        local memory = M.role_memory[r] or {}
        M.role_memory[r] = memory
        if M.ROLE_TARGET[oldTarget] then
            memory[oldTarget] = { rolesIn = r.rolesIn, rolesOut = r.rolesOut }
        end

        local before = memory[r.target or '']
        if before ~= nil then
            r.rolesIn, r.rolesOut = before.rolesIn, before.rolesOut
        end
    end

    if not M.ROLE_TARGET[r.target or ''] then
        r.rolesIn, r.rolesOut = nil, nil
    elseif r.rolesIn or r.rolesOut then
        M.set_role(r, 'in', r.target, false)
        M.set_role(r, 'out', r.target, false)
    end
end

-- why a rule's role filter is wrong, or nil
function M.role_problem(r)
    if r.rolesIn == nil and r.rolesOut == nil then
        return nil
    end

    if not M.ROLE_TARGET[r.target or ''] then
        return 'include / exclude roles only work with the targets Tank, Melee, Mage, Ranged or Healer'
    end

    if not M.role_ready(r.target) then
        return 'a Healer target with include / exclude roles needs the server update (2026-12-06)'
    end

    local seen = { [r.target] = true }
    for _, text in ipairs({ r.rolesIn or '', r.rolesOut or '' }) do
        for role in string.gmatch(text, '[^%.]+') do
            if not M.ROLE_TARGET[role] then
                return 'unknown role ' .. role
            end

            if not M.role_ready(role) then
                return 'the role Healer in include / exclude needs the server update (2026-12-06)'
            end

            if seen[role] then
                return 'a role is either included or excluded, and never the target\'s own role (' .. M.target_label(role) .. ')'
            end

            seen[role] = true
        end
    end

    if not (S.server and (S.server.version or 0) >= M.ROLE_SERVER) then
        return 'include / exclude roles need the server update (gambits_squad.lua version ' .. M.ROLE_SERVER .. ')'
    end

    return nil
end

function M.encode_rule(r)
    local function s(v)
        return v == nil and '' or tostring(v)
    end

    -- (F22) a condition name with its subject: "MPP_GTE.S" (the mate itself), "HPP_LT.E" (its combat target)
    -- (0.4.11) "or" with the condition before: ".O" after the subject letter ("HPP_LT.O", "STATUS.TO")
    local function c(key, ofKey, orKey)
        if r[key] == nil then
            return ''
        end

        -- (0.4.73, 2026-12-31) a named member: ".N", and after the "or" mark "-" and its plain name ("MPP_LT.N-KUPIPI")
        local member = M.member_subject(r[ofKey])
        local suffix = (member and 'N' or (r[ofKey] and M.SUBJECT_SUFFIX[r[ofKey]] or '')) .. ((orKey and r[orKey] == true) and 'O' or '')
        return tostring(r[key]) .. (suffix ~= '' and ('.' .. suffix) or '') .. (member and ('-' .. member) or '')
    end

    local fields = { r.on == false and '0' or '1', M.target_token(r), c('cond', 'of1'), s(r.arg), c('cond2', 'of2', 'or2'), s(r.arg2),
        KIND_CODE[r.kind] or s(r.kind), s(r.name), s(r.retry) }
    if M.needs_long(r) then
        -- (server version 12) the long form: always 16 fields (an older server refuses it, an older editor shows "?")
        fields[10], fields[11] = s(r.level), s(r.id)
        fields[12], fields[13] = c('cond3', 'of3', 'or3'), s(r.arg3)
        fields[14], fields[15] = c('cond4', 'of4', 'or4'), s(r.arg4)
        -- (0.4.17) FLAGS "w" Wake to act, "o" Also out of combat (server cap ooc1)
        fields[16] = (r.wake == true and 'w' or '') .. (r.ooc == true and 'o' or '') .. (r.early == true and 'e' or '') -- (0.4.25: e, cap early1)
        if M.needs_wide(r) then
            -- (0.4.46, server cap ally1) the 28 fields (17 and 18: a gear set's place, always empty since 0.4.76):
            -- FLAGS may also hold "t" in turn and "x" fires on its own
            fields[16] = fields[16] .. (r.turn == true and 't' or '') .. (r.free2hr == true and 'x' or '')
            fields[17], fields[18] = '', ''
            for slot = M.LONG_CONDS + 1, M.MAX_CONDS do
                local keys = M.COND_SLOTS[slot]
                fields[#fields + 1] = c(keys[1], keys[3], keys[4])
                fields[#fields + 1] = s(r[keys[2]])
            end

            fields[27] = s(r.scope)
            fields[28] = (r.tacticsIn or '') .. (r.tacticsNot and ('-' .. string.gsub(r.tacticsNot, '%.', '-')) or '')
        end

        return table.concat(fields, ',')
    end

    if r.level ~= nil or r.id ~= nil then
        fields[#fields + 1] = s(r.level)
    end

    if r.id ~= nil then
        fields[#fields + 1] = s(r.id)
    end

    return table.concat(fields, ',')
end

-- (0.4.76, 2027-01-02, the owner) gear is no longer chosen in Gambits: Squads > Gear > When to wear. A line from before (a share
-- code, a kept draft, a plan) may still name a gear set in field 17 and one for the start in 18: read, and left out.
M.GEAR_NAME_MAX = 16
M.GEAR_MOVED = 'This code names gear sets. They are left out: choose gear in Squads > Gear > When to wear.'

-- do these rules (share_code.lua's rows) or rule lines name a gear set?
function M.names_gear(rows, texts)
    for _, r in ipairs(rows or {}) do
        if r.gs ~= nil or r.gss ~= nil then
            return true
        end
    end

    for _, t in ipairs(texts or {}) do
        local f = split(t, ',')
        if (f[17] or '') ~= '' or (#f ~= 27 and (f[18] or '') ~= '') then
            return true
        end
    end

    return false
end

-- nil for "?" (a rule the server could not send exactly) or anything malformed
function M.decode_rule(text)
    local f = split(text or '', ',')
    if #f < 8 or (#f > 11 and #f ~= 16 and #f ~= 17 and #f ~= 18 and #f ~= 27 and #f ~= 28) then -- (0.4.42: 17 = with the rule's gear set; 0.4.46: 18 = its start set; 28, server cap ally1)
        return nil
    end

    if #f == 27 then
        table.insert(f, 18, '') -- (the alliance test builds before v0.4.29 sent 27 fields: no start set)
    end

    if #f == 28 and (#f[17] > M.GEAR_NAME_MAX or #f[18] > M.GEAR_NAME_MAX) then
        return nil
    end

    for _, field in ipairs(f) do
        if not string.match(field, '^[%w_%-%.]*$') then
            return nil
        end
    end

    if #f == 17 and (f[17] == '' or #f[17] > M.GEAR_NAME_MAX) then
        return nil
    end

    if #f == 18 and (f[18] == '' or #f[18] > M.GEAR_NAME_MAX or #f[17] > M.GEAR_NAME_MAX) then
        return nil
    end

    local function v(x)
        return x ~= nil and x ~= '' and x or nil
    end

    local kind = CODE_KIND[f[7]]
    if kind == nil or (f[1] ~= '1' and f[1] ~= '0') or f[3] == '' then
        return nil
    end

    if (M.NAMED_KINDS[kind] and f[8] == '') or (not M.NAMED_KINDS[kind] and f[8] ~= '') then
        return nil
    end

    local target, rolesIn, rolesOut, empty = M.parse_target(f[2])
    if target == nil and not empty then
        return nil
    end

    -- (F22) "MPP_GTE.S" -> cond MPP_GTE, of SELF
    local function c(x)
        -- (0.4.11) ".O": "or" with the condition before (alone or after the subject letter)
        local base, suffix, orMark = string.match(x or '', '^([A-Z][A-Z0-9_]*)%.([SETPKHMGR]?)(O?)$') -- (0.4.73: K H M G R, the party roles)
        if base and (suffix ~= '' or orMark ~= '') then
            return base, M.SUFFIX_SUBJECT[suffix], orMark == 'O' or nil
        end

        -- (0.4.73, 2026-12-31) ".N-KUPIPI" / ".NO-KUPIPI": about the named member
        local nBase, nOr, member = string.match(x or '', '^([A-Z][A-Z0-9_]*)%.N(O?)%-([A-Z0-9_]+)$')
        if nBase and M.member_subject(M.MEMBER_PREFIX .. member) ~= nil then
            return nBase, M.MEMBER_PREFIX .. member, nOr == 'O' or nil
        end

        return v(x), nil, nil
    end

    local r = { on = f[1] ~= '0', target = target, rolesIn = rolesIn, rolesOut = rolesOut, arg = v(f[4]), arg2 = v(f[6]),
                kind = kind, name = v(f[8]), retry = v(f[9]), level = v(f[10]), id = v(f[11]) }
    local firstOr
    r.cond, r.of1, firstOr = c(f[3])
    if firstOr then
        return nil -- (the first condition has nothing before it)
    end

    r.cond2, r.of2, r.or2 = c(f[5])
    if #f >= 16 then
        r.cond3, r.of3, r.or3 = c(f[12])
        r.arg3 = v(f[13])
        r.cond4, r.of4, r.or4 = c(f[14])
        r.arg4 = v(f[15])
        if string.match(f[16], #f == 28 and '^w?o?e?t?x?$' or '^w?o?e?$') == nil then
            return nil
        end

        if #f == 28 then
            -- (0.4.46, server cap ally1) conditions 5 to 8 (fields 19-26), the scope, the tactics gate, in turn, fires on its own
            for slot = M.LONG_CONDS + 1, M.MAX_CONDS do
                local keys, at = M.COND_SLOTS[slot], 19 + (slot - M.LONG_CONDS - 1) * 2
                r[keys[1]], r[keys[3]], r[keys[4]] = c(f[at])
                r[keys[2]] = v(f[at + 1])
                if r[keys[1]] ~= nil and r[M.COND_SLOTS[slot - 1][1]] == nil then
                    return nil -- (conditions in order)
                end
            end

            if string.match(f[27], '^[A123]?$') == nil then
                return nil
            end

            r.scope = v(f[27])
            local parts = split(f[28], '-')
            local tin, tnot = {}, {}
            for name in string.gmatch(parts[1] or '', '[^%.]+') do
                tin[#tin + 1] = name
            end

            for i = 2, #parts do
                tnot[#tnot + 1] = parts[i]
            end

            for _, name in ipairs(tin) do
                if not M.is_tactic_name(name) then
                    return nil
                end
            end

            for _, name in ipairs(tnot) do
                if not M.is_tactic_name(name) then
                    return nil
                end
            end

            -- (0.4.58i, F17; 0.4.58k as the server) the Sleep adds switch is gone: a rule that still names it (a code or a draft
            -- made before) has it taken off, and "only while off" switches the rule off; marked on the rule for the loader's note
            tin, tnot = drop_sleep(r, tin, tnot)

            r.tacticsIn = #tin > 0 and table.concat(tin, '.') or nil
            r.tacticsNot = #tnot > 0 and table.concat(tnot, '.') or nil
            r.turn = string.find(f[16], 't', 1, true) ~= nil or nil
            r.free2hr = string.find(f[16], 'x', 1, true) ~= nil or nil
        end

        r.wake = string.find(f[16], 'w', 1, true) ~= nil or nil
        r.ooc = string.find(f[16], 'o', 1, true) ~= nil or nil
        r.early = string.find(f[16], 'e', 1, true) ~= nil or nil -- (0.4.25) Refresh early
        if (r.cond3 == nil and r.cond4 ~= nil) or (r.cond2 == nil and r.cond3 ~= nil) then
            return nil -- (conditions in order)
        end
    end

    return r
end

function M.name_code(name)
    return (string.gsub(name or '', ' ', '_'))
end

-- conditions that describe what the ENEMY is doing: only meaningful with the target Enemy (the engine reads them on the
-- rule's target)
M.ENEMY_CONDS = { CASTING_MA = true, READYING_WS = true, READYING_MS = true, READYING_JA = true }

-- (job expansion) the modifiers MOD_LT can name (the same list as squad_rulesets.lua R.MODS): name -> low, high, label.
-- Each one counts down as it absorbs a hit: Utsusemi shadows, Blink images.
M.MODS = {
    UTSUSEMI  = { 1, 7, 'Utsusemi shadows' },
    BLINK     = { 1, 3, 'Blink images' },
}
M.MOD_ORDER = { 'UTSUSEMI', 'BLINK' }

-- "UTSUSEMI.2" -> 'UTSUSEMI', 2 (nil for anything else)
function M.mod_parse(arg)
    local name, n = string.match(tostring(arg or ''), '^([A-Z]+)%.(%d+)$')
    if name == nil or M.MODS[name] == nil then
        return nil
    end

    return name, tonumber(n)
end

-- (Bard song tiers, server version 8) Has / Missing effect may name ONE song of a song type: the argument "MARCH.2" is
-- the effect MARCH at tier 2 = Victory March; a plain "MARCH" is any March, as before. The songs of each type in tier
-- order (index = tier), the same as the server's enhancing_song.lua songPTable (the tests compare them). Etudes, Carols
-- and Mazurkas are left out: their songs share one tier, so a tier cannot tell them apart.
M.SONG_TIERS = {
    MARCH    = { 'ADVANCING_MARCH', 'VICTORY_MARCH', 'HONOR_MARCH' },
    MINUET   = { 'VALOR_MINUET', 'VALOR_MINUET_II', 'VALOR_MINUET_III', 'VALOR_MINUET_IV', 'VALOR_MINUET_V' },
    MADRIGAL = { 'SWORD_MADRIGAL', 'BLADE_MADRIGAL' },
    BALLAD   = { 'MAGES_BALLAD', 'MAGES_BALLAD_II', 'MAGES_BALLAD_III' },
    MINNE    = { 'KNIGHTS_MINNE', 'KNIGHTS_MINNE_II', 'KNIGHTS_MINNE_III', 'KNIGHTS_MINNE_IV', 'KNIGHTS_MINNE_V' },
    PAEON    = { 'ARMYS_PAEON', 'ARMYS_PAEON_II', 'ARMYS_PAEON_III', 'ARMYS_PAEON_IV', 'ARMYS_PAEON_V', 'ARMYS_PAEON_VI' },
    PRELUDE  = { 'HUNTERS_PRELUDE', 'ARCHERS_PRELUDE' },
    MAMBO    = { 'SHEEPFOE_MAMBO', 'DRAGONFOE_MAMBO' },
    OPERETTA = { 'SCOPS_OPERETTA', 'PUPPETS_OPERETTA' },
}
M.TIER_SERVER = 8

-- "MARCH.2" -> 'MARCH', 2;  "MARCH" -> 'MARCH', nil;  anything else -> arg, nil
function M.tier_parse(arg)
    local base, n = string.match(tostring(arg or ''), '^([A-Z][A-Z0-9_]*)%.(%d+)$')
    if base == nil then
        return arg, nil
    end

    return base, tonumber(n)
end

-- the song a tiered argument names ("MARCH.2" -> 'VICTORY_MARCH'), or nil
function M.tier_song(arg)
    local base, tier = M.tier_parse(arg)
    local songs = tier and M.SONG_TIERS[base or '']
    return songs and songs[tier] or nil
end

-- why a tiered effect argument is wrong, or nil (a plain effect name: nil)
function M.tier_problem(arg)
    local base, tier = M.tier_parse(arg)
    if tier == nil then
        return nil
    end

    local songs = M.SONG_TIERS[base or '']
    if songs == nil then
        return 'only song types (March, Minuet ...) can name one song'
    elseif songs[tier] == nil then
        return string.format('%s has songs 1-%d', M.pretty(base), #songs)
    elseif not (S.server and (S.server.version or 0) >= M.TIER_SERVER) then
        return 'one song of a type needs the server update (gambits_squad.lua version ' .. M.TIER_SERVER .. ')'
    end

    return nil
end

-- why a MOD_LT value is wrong, or nil
function M.mod_problem(arg)
    local name, n = M.mod_parse(arg)
    if name == nil then
        return 'needs Utsusemi shadows or Blink images and a number'
    end

    local m = M.MODS[name]
    if n < m[1] or n > m[2] then
        return string.format('needs a number %d-%d for %s', m[1], m[2], m[3])
    end

    return nil
end

-- (community feedback F1/F2, server version 11) the enemy family and count conditions. The values travel as text, exactly as
-- the server's gambits_squad.lua G.decodeCount reads them:
--   ENEMY_FAMILY  "GOBLIN"                                   the enemy is a Goblin (the rule may be for yourself or the party)
--   PARTY_COUNT   "AT_LEAST.2" or "AT_LEAST.2.ASLEEP"        party members (with that status) near the mate
--   ENEMY_COUNT   "AT_LEAST.3.30.10"                         monsters fighting the party within 10 yalms of the enemy,
--                                                             above 30% HP
M.COUNT_SERVER = 11
M.FAMILY_ORDER = {
    'GOBLIN', 'ORC', 'QUADAV', 'YAGUDO', 'SAHAGIN', 'TONBERRY', 'ANTICA', 'GIGAS', 'BUGBEAR', 'LAMIAE', 'MAMOOL_JA', 'TROLL',
    -- (2026-12-15, Discord Jaymz: "Hecteyes not in enemy family list") HECTEYES after AHRIMAN
    'DEMON', 'AHRIMAN', 'HECTEYES', 'IMP', 'SKELETON', 'GHOST', 'CORSE', 'HOUND', 'DOOMED', 'QUTRUB', 'SHADOW', 'BAT', 'FLOCK_BAT', 'BIRD',
    'COCKATRICE', 'BEE', 'BEETLE', 'CRAWLER', 'SPIDER', 'SCORPION', 'FLY', 'ANTLION', 'WORM', 'SLIME', 'FLAN', 'LEECH',
    'CRAB', 'PUGIL', 'FROG', 'SEA_MONK', 'URAGNITE', 'BOMB', 'CLUSTER', 'GOLEM', 'DOLL', 'EVIL_WEAPON', 'MAGIC_POT',
    'BEHEMOTH', 'BUFFALO', 'COEURL', 'DHALMEL', 'MANTICORE', 'RABBIT', 'RAM', 'SHEEP', 'TIGER', 'OPO_OPO', 'LIZARD', 'RAPTOR',
    'EFT', 'ADAMANTOISE', 'BUGARD', 'MANDRAGORA', 'FUNGUAR', 'SAPLING', 'TREANT', 'CACTAUR', 'MORBOL', 'DRAGON', 'WYVERN',
    'HYDRA', 'PUK', 'ELEMENTAL', 'HIPPOGRYPH',
    -- (2026-12-09, Discord Jaymz "Empty families not in mob family") the Empty of Promyvion (xi.mobFamily 110-116; the
    -- ecosystem list already had EMPTY). RECEPTACLE is the Memory Receptacle.
    'CRAVER', 'GORGER', 'RECEPTACLE', 'SEETHER', 'THINKER', 'WANDERER', 'WEEPER',
}
-- (2026-11-29, catm "jmfso") ENEMY_ECOSYSTEM "UNDEAD": the ecosystems (xi.ecosystem names) offered
M.ECOSYSTEM_ORDER = {
    'UNDEAD', 'ARCANA', 'DEMON', 'DRAGON', 'BEASTMEN', 'BEAST', 'BIRD', 'AQUAN', 'AMORPH', 'LIZARD', 'PLANTOID', 'VERMIN',
    'ELEMENTAL', 'EMPTY', 'LUMINIAN', 'LUMINION', 'HUMANOID', 'ARCHAIC_MACHINE', 'VORAGEAN',
} -- (data/ecosystems.yaml; the server refuses a name its xi.ecosystem does not have)
-- PARTY_COUNT "AT_LEAST.3.HPLT40": members below 40% HP (the server's "pchp" word)
M.PCOUNT_HP = 'HPLT'
M.COUNT_CMPS = { 'AT_LEAST', 'EXACTLY', 'AT_MOST', 'MORE_THAN', 'FEWER_THAN' }
M.COUNT_CMP_LABEL = { AT_LEAST = 'at least', EXACTLY = 'exactly', AT_MOST = 'at most', MORE_THAN = 'more than', FEWER_THAN = 'fewer than' }
M.COUNT_CMP_SHORT = { AT_LEAST = '>= ', EXACTLY = '= ', AT_MOST = '<= ', MORE_THAN = '> ', FEWER_THAN = '< ' }
M.PCOUNT_STATUS = { '', 'ASLEEP', 'PETRIFICATION', 'POISON', 'PARALYSIS', 'SILENCE', 'BLINDNESS', 'DISEASE', 'CURSE_I', 'DOOM' }
M.PARTY_COUNT_MAX, M.ENEMY_COUNT_MAX = 18, 30

-- "AT_LEAST.2.ASLEEP" -> 'AT_LEAST', 2, 'ASLEEP' (status nil = every member); nil for anything else
function M.pcount_parse(arg)
    local cmp, n, status = string.match(tostring(arg or ''), '^([A-Z_]+)%.(%d+)%.?([A-Z0-9_]*)$')
    if cmp == nil or M.COUNT_CMP_LABEL[cmp] == nil then
        return nil
    end

    return cmp, tonumber(n), status ~= '' and status or nil
end

-- "AT_LEAST.3.30.10" -> 'AT_LEAST', 3, 30, 10 (hp 0 and radius 10 when left out); nil for anything else
function M.ecount_parse(arg)
    local text = tostring(arg or '')
    local cmp, n, hp, radius = string.match(text, '^([A-Z_]+)%.(%d+)%.(%d+)%.(%d+)$')
    if cmp == nil then
        cmp, n, hp = string.match(text, '^([A-Z_]+)%.(%d+)%.(%d+)$')
    end

    if cmp == nil then
        cmp, n = string.match(text, '^([A-Z_]+)%.(%d+)$')
    end

    if cmp == nil or M.COUNT_CMP_LABEL[cmp] == nil then
        return nil
    end

    return cmp, tonumber(n), tonumber(hp or '0'), tonumber(radius or '10')
end

-- (0.4.40, 2026-12-13, server capability hatename1) a monster's or a move's name as the rules keep it: "Selh'teus" -> SELHTEUS,
-- "Goblin Thug" -> GOBLIN_THUG (the same as squad_rulesets.lua R.plainName)
M.ENEMY_NAME_MAX = 40 -- (not M.NAME_MAX: that is a Rule Set's own name, 24)
M.NAME_MATCHES = 40 -- how many the list shows
function M.plain_name(text)
    local plain = string.upper(tostring(text or '')):gsub("'", ''):gsub('[^A-Z0-9]+', '_'):gsub('^_', ''):gsub('_$', '')
    return plain
end

-- the names of enemy_names.lua: which = 'monsters' | 'moves' -> list, set (both empty when the file is missing)
function M.enemy_names(which)
    S.enemyNames = S.enemyNames or {}
    if S.enemyNames[which] == nil then
        if S.enemyNames.file == nil then
            local here = string.match(string.gsub(debug.getinfo(1, 'S').source, '^@', ''), '^(.*[/\\])') or ''
            local ok, file = pcall(dofile, here .. 'enemy_names.lua')
            S.enemyNames.file = ok and type(file) == 'table' and file or {}
        end

        local list, set = {}, {}
        for name in string.gmatch(S.enemyNames.file[which] or '', '%S+') do
            list[#list + 1] = name
            set[name] = true
        end

        S.enemyNames[which] = { list = list, set = set }
    end

    return S.enemyNames[which].list, S.enemyNames[which].set
end

-- the names that hold the typed text, those that begin with it first; at most M.NAME_MATCHES. -> list, how many there are
function M.name_matches(which, plain)
    S.nameSearch = S.nameSearch or {}
    local last = S.nameSearch[which]
    if last and last.plain == plain then
        return last.found, last.total
    end

    local first, later, total = {}, {}, 0
    if plain ~= '' then
        for _, name in ipairs((M.enemy_names(which))) do
            local at = string.find(name, plain, 1, true)
            if at ~= nil then
                total = total + 1
                local into = at == 1 and first or later
                if #into < M.NAME_MATCHES then into[#into + 1] = name end
            end
        end

        for _, name in ipairs(later) do
            if #first >= M.NAME_MATCHES then break end
            first[#first + 1] = name
        end
    end

    S.nameSearch[which] = { plain = plain, found = first, total = total }
    return first, total
end

-- (0.4.74, 2026-12-31, Discord blitz; server cap jobcond1) MAIN_JOB_IN / SUB_JOB_IN: the ticked jobs, on the wire "J" and a bit per
-- job (1 << its number, WAR 1 ... RUN 22) in capital hexadecimal: Ninja alone "J2000", Paladin and Ninja "J2080"
M.JOB_CONDS = { MAIN_JOB_IN = true, SUB_JOB_IN = true }
M.JOB_CONDS_SHOWN = 5 -- (jobs named in the short line of the rule list; more: "+3")

-- "J2080" -> 8320; nil when it is no such value (none ticked, a bit that is no job, another spelling)
function M.job_mask(arg)
    local hex = string.match(tostring(arg or ''), '^J([1-9A-F][0-9A-F]*)$')
    local mask = hex and #hex <= 6 and tonumber(hex, 16) or nil
    return mask and mask % 2 == 0 and mask < 2 ^ (#M.BROWSE_JOBS + 1) and mask or nil
end

-- 8320 -> "J2080"; nil with nothing ticked
function M.job_arg(mask)
    return mask and mask > 0 and string.format('J%X', mask) or nil
end

-- "J2080" -> { 'PLD', 'NIN' }
function M.job_names(arg)
    local mask, out = M.job_mask(arg) or 0, {}
    for id, job in ipairs(M.BROWSE_JOBS) do
        if M.ailment_has(mask, 2 ^ id) then
            out[#out + 1] = job
        end
    end

    return out
end

-- "NIN", "PLD or NIN", "PLD, NIN or DRK"; "?" with none
function M.job_list_text(arg)
    local names = M.job_names(arg)
    if #names < 2 then
        return names[1] or '?'
    end

    return table.concat(names, ', ', 1, #names - 1) .. ' or ' .. names[#names]
end

-- "PLD, NIN"; many: the first ones and how many more
function M.job_list_short(arg)
    local names = M.job_names(arg)
    if #names <= M.JOB_CONDS_SHOWN + 1 then
        return #names > 0 and table.concat(names, ', ') or '?'
    end

    return string.format('%s +%d', table.concat(names, ', ', 1, M.JOB_CONDS_SHOWN), #names - M.JOB_CONDS_SHOWN)
end

function M.count_problem(kind, arg, cond)
    if kind == 'b' then
        return M.job_mask(arg) == nil and 'needs at least one job' or nil -- (0.4.74)
    elseif kind == 'w' then
        local name = tostring(arg or '')
        if name == '' or M.plain_name(name) ~= name or string.match(name, '[A-Z]') == nil then
            return cond == 'ENEMY_WATCH' and 'needs the name of a watchlist' -- (0.4.41, alliances: the same kind, another name)
                or cond == 'ENEMY_MOVE' and 'needs the name of a move' or 'needs the name of a monster'
        end

        return #name > M.ENEMY_NAME_MAX and string.format('the name is longer than %d characters', M.ENEMY_NAME_MAX) or nil
    elseif kind == 'y' then
        return string.match(tostring(arg or ''), '^[A-Z][A-Z0-9_]*$') == nil and 'needs a monster family' or nil
    elseif kind == 'o' then
        return string.match(tostring(arg or ''), '^[A-Z][A-Z0-9_]*$') == nil and 'needs an ecosystem' or nil
    elseif kind == 'i' then
        return M.IMMUNITY_LABEL[tostring(arg or '')] == nil and 'needs an immunity' or nil -- (2026-12-03)
    elseif kind == 'k' then
        -- (0.4.30) a damage type, or for UNDER_TWO_HOUR one 2-hour (none = any)
        if cond == 'UNDER_TWO_HOUR' and (arg == nil or arg == '') then
            return nil
        end
        local ok = false
        for _, n in ipairs(M.k_names(cond)) do ok = ok or n == arg end
        return not ok and (cond == 'UNDER_TWO_HOUR' and 'needs a 2-hour (or Any)' or 'needs a damage type') or nil
    elseif kind == 'p' then
        local cmp, n, status = M.pcount_parse(arg)
        local hp = status and tonumber(string.match(status, '^' .. M.PCOUNT_HP .. '(%d+)$'))
        if cmp == nil then
            return 'needs a comparison and a number'
        elseif n > M.PARTY_COUNT_MAX then
            return string.format('needs a number 0-%d', M.PARTY_COUNT_MAX)
        elseif hp ~= nil and (hp < 1 or hp > 99) then
            return 'the HP must be 1-99%'
        elseif status ~= nil and status ~= 'ASLEEP' and not string.match(status, '^[A-Z][A-Z0-9_]*$') then
            return 'needs a status effect'
        end
    elseif kind == 'q' then
        local cmp, n, hp, radius = M.ecount_parse(arg)
        if cmp == nil then
            return 'needs a comparison and a number'
        elseif n > M.ENEMY_COUNT_MAX then
            return string.format('needs a number 0-%d', M.ENEMY_COUNT_MAX)
        elseif hp > 99 then
            return 'the HP must be 0-99%'
        elseif radius < 1 or radius > 30 then
            return 'the reach must be 1-30 yalms'
        end
    end

    return nil
end

-- "Party members asleep: at least 2", "Enemies above 30% HP within 10 yalms of the enemy: at least 3", "Enemy is a Goblin"
function M.count_text(id, arg)
    if id == 'NOT_ENEMY_ECOSYSTEM' then -- (2026-12-06)
        return 'Enemy is not ' .. (arg and arg ~= '' and M.pretty(arg) or '?')
    elseif id == 'ENEMY_FAMILY' or id == 'ENEMY_ECOSYSTEM' then
        return 'Enemy is ' .. (arg and arg ~= '' and M.pretty(arg) or '?')
    elseif id == 'PARTY_COUNT' then
        local cmp, n, status = M.pcount_parse(arg)
        if cmp == nil then
            return 'Party members: ?'
        end

        local hp = status and string.match(status, '^' .. M.PCOUNT_HP .. '(%d+)$')
        return string.format('Party members%s: %s %d', hp and string.format(' below %s%% HP', hp)
            or (status == 'ASLEEP' and ' asleep' or (status and (' with ' .. M.pretty(status)) or '')), M.COUNT_CMP_LABEL[cmp], n)
    elseif id == 'ENEMY_COUNT' then
        local cmp, n, hp, radius = M.ecount_parse(arg)
        if cmp == nil then
            return 'Enemies: ?'
        end

        return string.format('Enemies%s within %d yalms: %s %d', hp > 0 and string.format(' above %d%% HP', hp) or '', radius,
            M.COUNT_CMP_LABEL[cmp], n)
    end

    return nil
end

function M.count_short(id, arg)
    if id == 'NOT_ENEMY_ECOSYSTEM' then -- (2026-12-06)
        return 'Not ' .. (arg and arg ~= '' and M.pretty(arg) or '?')
    elseif id == 'ENEMY_FAMILY' or id == 'ENEMY_ECOSYSTEM' then
        return (arg and arg ~= '' and M.pretty(arg) or '?')
    elseif id == 'PARTY_COUNT' then
        local cmp, n, status = M.pcount_parse(arg)
        local hp = status and string.match(status, '^' .. M.PCOUNT_HP .. '(%d+)$')
        return string.format('%s %s%s', hp and ('HP<' .. hp .. '%') or (status == 'ASLEEP' and 'Asleep' or (status and M.pretty(status) or 'Members')),
            cmp and M.COUNT_CMP_SHORT[cmp] or '? ', tostring(n or '?'))
    elseif id == 'ENEMY_COUNT' then
        local cmp, n, hp = M.ecount_parse(arg)
        return string.format('Enemies%s %s%s', hp and hp > 0 and string.format(' >%d%%', hp) or '', cmp and M.COUNT_CMP_SHORT[cmp] or '? ',
            tostring(n or '?'))
    end

    return nil
end

-- a row the editor may not change: "?" from the server (kept exactly as it is), or a condition the server's catalog
-- does not describe (its value cannot be checked here). Returns why, or nil.
function M.protected(r, cat)
    if r.opaque then
        return 'it uses options this editor cannot show'
    end

    if cat and cat.conds then
        for _, p in ipairs(M.cond_pairs(r)) do -- (F22: every condition slot)
            if cat.conds[p[1]] == nil then
                return 'the server did not describe the condition ' .. p[1]
            end
        end
    end

    return nil
end

-- (F22) the server can read conditions 3-4, subjects and Wake to act (version 12 and its map server: capability "subj")
function M.f22_ready()
    return S.server ~= nil and (S.server.version or 0) >= M.F22_SERVER and M.cap('subj')
end

-- Local checks before a save (the server checks again and decides): nil, or why
function M.check_draft(d, cat)
    if d == nil then
        return 'nothing to save'
    end

    local name = d.name or ''
    if name == '' or #name > M.NAME_MAX or not string.match(name, '^[%w %-]+$') then
        return 'the name must be 1-' .. M.NAME_MAX .. ' letters, digits, spaces or -'
    end

    if #d.rules == 0 then
        return 'add at least one rule'
    end

    -- (0.4.55) the held rows stay in the set: they count toward the server's limit
    local heldCount = d.held and #d.held or 0
    if #d.rules + heldCount > M.MAX_RULES then
        return string.format('at most %d rules%s', M.MAX_RULES, heldCount > 0 and string.format(' (%d of them held)', heldCount) or '')
    end

    local on = 0
    for i, r in ipairs(d.rules) do
        if r.opaque then
            return 'rule ' .. i .. ' uses options this editor cannot show; saving here could lose them'
        end

        if r.on ~= false then
            on = on + 1
        end

        if not r.target or not r.cond or not r.kind then
            return 'rule ' .. i .. ' needs a target, a condition and an action'
        end

        if KIND_CODE[r.kind] == nil then
            return 'rule ' .. i .. ': unknown action ' .. tostring(r.kind)
        end

        local roleWhy = M.role_problem(r) -- (0.3.3) include / exclude roles
        if roleWhy then
            return 'rule ' .. i .. ': ' .. roleWhy
        end

        if M.NAMED_KINDS[r.kind] and (r.name == nil or r.name == '') then
            return 'rule ' .. i .. ': choose the ' .. (r.kind == 'spell' and 'spell' or r.kind == 'ja' and 'job ability'
                or r.kind == 'pact' and 'Blood Pact' or r.kind == 'item' and 'item' or r.kind == 'pet' and 'pet command'
                or (r.kind == 'ws' or r.kind == 'sata') and 'weapon skill' or r.kind == 'shot' and 'ammunition' or 'spell family')
        end

        -- (0.4.35) a ranged attack goes on an enemy (the server refuses any other target)
        if r.kind == 'shot' and not M.ENEMY_TARGETS[r.target] then
            return 'rule ' .. i .. ': a ranged attack goes on an enemy: choose the target Enemy'
        end

        -- (0.4.73) Best Threnody for its weakness is sung on an enemy (the server refuses any other target)
        if r.kind == 'threnweak' and not M.ENEMY_TARGETS[r.target] then
            return 'rule ' .. i .. ': a Threnody goes on an enemy: choose the target Enemy'
        end

        -- (0.4.74) songs and rolls from the plan are the mate's own (the server refuses any other target)
        if M.PLAN_KINDS[r.kind] and r.target ~= 'SELF' then
            return 'rule ' .. i .. ': songs and rolls from the plan reach the party: choose the target Self'
        end

        for slot = 1, M.MAX_CONDS do
            local keys = M.COND_SLOTS[slot]
            if M.PLAN_CONDS[r[keys[1]] or ''] and (r.target ~= 'ACTIVE_TANK' or r['of' .. slot] ~= nil) then
                return 'rule ' .. i .. ': the plan\'s values are about the active tank: choose the target Active tank'
            end
        end

        -- (0.4.73) what the server refuses for the Rule Set's job (a rule pasted from another job's set): said here, before the save
        local jobWhy = M.rule_job_refused(r, d.job)
        if jobWhy then
            return 'rule ' .. i .. ': ' .. jobWhy
        end

        -- (0.4.21) a pet command is the mate's own; a weapon skill goes on its enemy (the server refuses any other target)
        if r.kind == 'pet' and r.target ~= 'SELF' then
            return 'rule ' .. i .. ': a pet command is the mate\'s own: choose the target Self'
        end

        if r.kind == 'ws' and r.target ~= 'SELF' and r.target ~= 'TARGET' then
            return 'rule ' .. i .. ': a weapon skill goes on the mate\'s enemy: choose the target Self or Enemy'
        end

        -- (0.4.37) Sneak + Trick Attack with a weapon skill: the mate's own, and it looks for the two itself
        if r.kind == 'sata' and r.target ~= 'SELF' then
            return 'rule ' .. i .. ': Sneak + Trick Attack with a weapon skill is the mate\'s own: choose the target Self'
        elseif r.kind == 'sata' and M.sata_cond(r) then
            return 'rule ' .. i .. ': remove the condition about Sneak Attack or Trick Attack: the action looks for them itself'
        end

        -- (0.4.14) "Use item" works on the mate itself only (the server refuses any other target)
        -- (0.4.34, cap items2) an item unlocked for the squad: the targets the item itself allows (an Anima: the enemy)
        if r.target == 'PARTY_FALLEN' and not M.is_raise(r) then
            return 'rule ' .. i .. ': a fallen party member can only be raised: choose the action Best of Raise, or a Raise spell'
        end

        if r.kind == 'item' and not M.item_target_ok(r.name, r.target) then
            local e = M.item_targets(r.name)
            if e and not e.self then
                return 'rule ' .. i .. ': ' .. e.label .. ' is used on ' .. (e.enemy and 'an enemy: choose the target Enemy' or 'a party member: choose a party target')
            end

            return 'rule ' .. i .. ': Use item works on the mate itself: choose the target Self'
        end

        if not M.NAMED_KINDS[r.kind] and r.name ~= nil then
            return 'rule ' .. i .. ': ' .. r.kind .. ' takes no name'
        end

        -- (F22 / F10 / F18) what needs the server version 12 with its map server
        -- (0.4.41, alliances) the scope, tactics, in turn, fires on its own and conditions 5-8 need the server that reads them
        if M.needs_wide(r) and not M.cap('ally1') then
            return 'rule ' .. i .. ': a scope, tactics, "In turn", "Fires on its own" and more than four conditions need the server update (alliances)'
        end

        if r.scope ~= nil and not M.SCOPE_TARGETS[r.target or ''] then
            return 'rule ' .. i .. ': a scope only works with a party target (Party member, Tank, Main tank, Fallen party member ...)'
        end

        if #M.tactic_names(d.rules, true) > M.MAX_TACTICS then
            return string.format('a Rule Set can name at most %d tactics', M.MAX_TACTICS)
        end

        if (M.needs_long(r) or r.kind == 'burstcap') and not M.f22_ready() then
            return 'rule ' .. i .. ': more than two conditions, a condition about yourself or the enemy, a burst tier cap and '
                .. 'Wake to act need the server update (gambits_squad.lua version ' .. M.F22_SERVER .. ' and its map server)'
        end

        if r.kind == 'burstcap' then
            local n = tonumber(r.name or '')
            if n == nil or n < 1 or n > 6 or n ~= math.floor(n) then
                return 'rule ' .. i .. ': choose the highest tier for the burst (I-VI)'
            end
        end

        -- (0.4.28) Remove ailment: at least one ailment ticked
        if r.kind == 'cleanse' then
            local n = tonumber(r.name or '')
            if n == nil or n < 1 or n > M.AILMENTS_ALL or n ~= math.floor(n) then
                return 'rule ' .. i .. ': tick at least one ailment for Remove ailment'
            end
        end

        -- (0.4.29) Erase: at least one effect ticked
        if r.kind == 'erase' then
            local n = tonumber(r.name or '')
            if n == nil or n < 1 or n > M.ERASE_ALL or n ~= math.floor(n) then
                return 'rule ' .. i .. ': tick at least one effect for Erase'
            end
        end

        -- (0.4.67) Keep buffs up, Weaken enemy: something ticked that can be cast on the target
        if M.SMART_ROWS[r.kind] then
            local why = M.smart_problem(r)
            if why then
                return 'rule ' .. i .. ': ' .. why
            end
        end

        if M.FIT_JOBS[r.kind] then -- (0.4.68)
            local why = M.fit_problem(r)
            if why then
                return 'rule ' .. i .. ': ' .. why
            end
        end

        for slot, keys in ipairs(M.COND_SLOTS) do
            local of = r[keys[3]]
            if of ~= nil and ((M.SUFFIX_SUBJECT[M.SUBJECT_SUFFIX[of] or ''] == nil and M.member_subject(of) == nil) -- (0.4.73: or a named member)
                or (r[keys[1]] and M.SUBJECTLESS[r[keys[1]]])) then
                return string.format('rule %d: condition %d cannot be about %s', i, slot, M.subject_label(of))
            end

            if slot > 1 and r[keys[4]] == true and not M.or_ready() then
                return string.format('rule %d: conditions joined by "Or" need the server update (2026-12-01)', i)
            end

            if slot == 1 and r[keys[4]] ~= nil then
                return string.format('rule %d: the first condition cannot be joined by "Or"', i)
            end

            if slot > 1 and r[keys[4]] == true and (r[keys[1]] == 'OUT_OF_COMBAT' or r[M.COND_SLOTS[slot - 1][1]] == 'OUT_OF_COMBAT') then
                return string.format('rule %d: Out of combat cannot be joined by "Or" (it decides when the whole rule runs)', i)
            end

            if of ~= nil and M.LATE_SUBJECTS[of] and not M.cap(M.LATE_SUBJECTS[of]) then
                return string.format('rule %d: condition %d about %s needs the server update (%s)', i, slot, M.subject_label(of),
                    M.ROLE_SUBJECT_WORD[of] and '2026-12-30' or '2026-12-01')
            end

            -- (0.4.73, 2026-12-31) a named member only with a server that reads it (a member who is not there is no
            -- problem: the condition is false until it is)
            if M.member_subject(of) ~= nil and not M.cap('namesubj1') then
                return string.format('rule %d: condition %d about a named member (%s) needs the server update (2026-12-31)', i, slot, M.member_label(of))
            end

            if slot > 1 and r[keys[1]] ~= nil and r[M.COND_SLOTS[slot - 1][1]] == nil then
                return string.format('rule %d: condition %d comes after an empty one', i, slot)
            end
        end

        for _, pair in ipairs(M.cond_pairs(r)) do
            local c = pair[1] and cat and cat.conds[pair[1]]
            if M.JOB_CONDS[pair[1] or ''] then
                -- (0.4.74) judged also without the server's list (a share code of another job)
                local why = not M.cap('jobcond1') and 'needs the server update (2026-12-31)' or M.count_problem('b', pair[2], pair[1])
                if why then
                    return string.format('rule %d: %s %s', i, M.cond_label(pair[1]), why)
                end
            end

            if pair[1] and cat and c == nil then
                return 'rule ' .. i .. ': unknown condition ' .. pair[1]
            end

            if c and c.kind == 'r' then
                local n = tonumber(pair[2] or '')
                if n == nil or n ~= math.floor(n) or n < c.lo or n > c.hi then
                    return string.format('rule %d: %s needs a whole number %d-%d', i, M.cond_label(pair[1]), c.lo, c.hi)
                end
            elseif c and c.kind == 'e' then
                if not pair[2] or not string.match(pair[2], '^[A-Z][A-Z0-9_]*$') and not string.match(pair[2], '^[A-Z][A-Z0-9_]*%.%d+$') then
                    return string.format('rule %d: %s needs a status effect', i, M.cond_label(pair[1]))
                end

                local why = M.tier_problem(pair[2]) -- (Bard song tiers) "MARCH.2"
                if why then
                    return string.format('rule %d: %s: %s', i, M.cond_label(pair[1]), why)
                end
            elseif c and c.kind == 'j' then
                if not pair[2] or not string.match(pair[2], '^[A-Z][A-Z0-9_]*$') then
                    return string.format('rule %d: %s needs a job ability', i, M.cond_label(pair[1]))
                end
            elseif c and c.kind == 'm' then
                local why = M.mod_problem(pair[2])
                if why then
                    return string.format('rule %d: %s %s', i, M.cond_label(pair[1]), why)
                end
            elseif c and (c.kind == 'y' or c.kind == 'p' or c.kind == 'q' or c.kind == 'o' or c.kind == 'i' or c.kind == 'k' or c.kind == 'w') then
                local why = M.count_problem(c.kind, pair[2], pair[1]) -- (F1/F2, server version 11; 2026-12-03 i; 0.4.30 k)
                if why then
                    return string.format('rule %d: %s %s', i, M.cond_label(pair[1]), why)
                end
            elseif c and c.kind == 'n' and pair[1] == 'SC_PARTNER_READY' and pair[2] ~= nil and pair[2] ~= '' then
                -- (0.4.73, server cap scpartner1) the partner it names: you, or a squad mate by its plain name
                local why = M.partner_problem(pair[2])
                if why then
                    return string.format('rule %d: %s', i, why)
                end
            elseif c and c.kind == 'n' and pair[2] ~= nil and pair[2] ~= '' then
                return string.format('rule %d: %s takes no value', i, M.cond_label(pair[1]))
            elseif c and c.kind == 'x' then -- (0.4.41) one to three status effects joined by "."
                local count = 0
                for name in string.gmatch(pair[2] or '', '[^%.]+') do
                    count = string.match(name, '^[A-Z][A-Z0-9_]*$') and count + 1 or 99
                end

                if count < 1 or count > 3 or string.find(pair[2] or '', '..', 1, true) or string.match(pair[2] or '', '^%.') or string.match(pair[2] or '', '%.$') then
                    return string.format('rule %d: %s needs one to three status effects, like CHAINSPELL.MANAFONT', i, M.cond_label(pair[1]))
                end
            end

            -- (2026-12-14) about "Its enemy" it fits any target: the server reads it on the mate's enemy
            if pair[1] and M.ENEMY_CONDS[pair[1]] and r.target ~= 'TARGET' and pair[3] ~= 'ENEMY' then
                return string.format('rule %d: "%s" needs the target Enemy', i, M.cond_label(pair[1]))
            end
        end

        if r.retry ~= nil and r.retry ~= '' then
            local n = tonumber(r.retry)
            if n == nil or n < 0 or n > 3600 or n ~= math.floor(n) then
                return 'rule ' .. i .. ': the wait must be 0-3600 seconds'
            end
        end

        if r.level ~= nil then
            local n = tonumber(r.level)
            if n == nil or n < 0 or n > 75 or n ~= math.floor(n) then
                return 'rule ' .. i .. ': the level must be 0-75'
            end
        end
    end

    if on == 0 then
        return 'switch on at least one rule'
    end

    return nil
end
-- (0.4.23) 0.4.22 kept "Normal attacks" on the Rule Set (a 6th header field). It is the mate's own setting in the Squads
-- menu now (Auto-attack), so a Rule Set holds rules only again.
local function save_items(d)
    local items = { table.concat({ tostring(d.num or 0), d.rev or '-', d.job, tostring(#d.rules), M.name_code(d.name) }, ',') }
    for _, r in ipairs(d.rules) do
        items[#items + 1] = M.encode_rule(r)
    end

    return items
end

-- Version 1 servers: "/say !gsq w <token> <seq> <total> <items joined by ;>", each line ends on a rule boundary.
-- Item 1 is the header "num,rev,JOB,rules,name". Returns lines | nil, why
function M.pack_save(d, token)
    local items = save_items(d)
    for total = 1, M.MAX_PARTS do
        local lines, ok = {}, true
        local i = 1
        while i <= #items do
            local seq = #lines + 1
            local prefix = string.format('/say !gsq w %s %d %d ', token, seq, total)
            local data = items[i]
            if #prefix + #data > M.MAX_LINE then
                return nil, 'rule ' .. (i - 1) .. ' is too long for this server version (it needs the server update)'
            end

            i = i + 1
            while i <= #items and #prefix + #data + 1 + #items[i] <= M.MAX_LINE do
                data = data .. ';' .. items[i]
                i = i + 1
            end

            lines[#lines + 1] = prefix .. data
            if #lines > total then
                ok = false
                break
            end
        end

        if ok and #lines == total then
            return lines
        end
    end

    return nil, 'the Rule Set is too large for this server version (it needs the server update for up to ' .. M.MAX_RULES .. ' rules)'
end

-- Version 2 servers: the same text as one stream, cut into chunks at any byte:
-- "/say !gsq x <token> <seq> <total> <chunk>". 32 rules of the longest valid kind fit. Returns lines | nil, why
function M.pack_stream(d, token, maxChunks)
    maxChunks = maxChunks or M.MAX_CHUNKS
    local text = table.concat(save_items(d), ';')
    if not string.match(text, '^[%w_%-%.,;]+$') then
        return nil, 'a rule has a character that cannot be sent'
    end

    if #text > M.MAX_STREAM then
        return nil, 'the Rule Set is larger than ' .. M.MAX_STREAM .. ' bytes'
    end

    local widest = string.format('/say !gsq x %s %d %d ', token, maxChunks, maxChunks)
    local size = M.MAX_LINE - #widest
    local chunks = {}
    for at = 1, #text, size do
        chunks[#chunks + 1] = string.sub(text, at, at + size - 1)
    end

    if #chunks > maxChunks then
        return nil, 'the Rule Set is too large to send'
    end

    local lines = {}
    for seq, chunk in ipairs(chunks) do
        lines[seq] = string.format('/say !gsq x %s %d %d %s', token, seq, #chunks, chunk)
    end

    return lines
end

-- the packing the connected server understands. This editor writes the version 3 rule format (spells, ranged, nuke,
-- burst, rule levels and ids), so an older server is refused here instead of misreading a rule.
function M.pack(d, token)
    local v = S.server and S.server.version or 1
    if v < M.MIN_SERVER then
        return nil, 'the server needs the update (gambits_squad.lua version ' .. M.MIN_SERVER .. ') to save from this editor'
    end

    return M.pack_stream(d, token, S.server.maxChunks)
end

-- ---------------------------------------------------------------- transport (transport.lua)
local function next_id()
    S.nonce = S.nonce + 1
    return tostring((os.time() % 100000) * 1000 + (S.nonce % 1000))
end
M.next_id = next_id

-- (0.4.58e, the owner: "gambit loading and changes tends to feel sluggish") on the plans path (server cap savenow1) what
-- the player asks for goes ahead of the editor's own quiet questions waiting in the queue (transport.lua job.front)
function M.enqueue(job)
    if M.plan_path() and not job.quiet then
        job.front = true
    end

    return T.enqueue(job)
end

function M.busy()
    return T.working()
end

-- (0.4.58e) the questions that only read (a Save may go while one of them is under way: it is sent right after it)
M.READ_VERBS = { get = true, list = true, mates = true, cat = true, catm = true, pln = true, hello = true }

-- (0.4.58e) what holds a Save back on the plans path: a write of the player's in flight or waiting (a save, an assign, an
-- apply), not a read. The release's path keeps M.busy (any question of the player's).
function M.save_blocked()
    if not M.plan_path() then
        return M.busy() or S.apply ~= nil
    end

    return T.writing() or S.apply ~= nil
end

function M.owns_command(line)
    return T.owns(line)
end

function M.on_reply(fields)
    return T.on_reply(fields)
end

-- text_in: message = e.message_modified, original = e.message. true = hide this line
function M.text_in(message, original)
    M.panel_seen(original or message)
    M.channel_seen(original or message)
    return T.text_in(original, message)
end

local function busy_say()
    say('Wait a moment: the editor is still talking to the server.', 'warn')
    return false
end

-- ---------------------------------------------------------------- requests
-- a read request answered by item lines and an end line: GSQ|n|<kind>|...  GSQ|n|end|count
-- (0.4.40) quiet: the editor's own question, not the player's (transport.lua T.working)
local function read_request(words, on_items, on_fail, what, quiet)
    local id = next_id()
    local items = {}
    local caps = {} -- (0.4.75) the server's caps lines: kept over a resend (on_retry), see M.refresh
    local job
    job = {
        id = id,
        lines = { '/say !gsq ' .. words[1] .. ' ' .. id .. (words[2] and (' ' .. table.concat(words, ' ', 2)) or '') },
        on_retry = function() items = {} end,
        on_line = function(f)
            if f[3] == 'err' then
                job.error = (f[5] or f[4] or 'error')
                job.code = f[4] -- (the server's error code: callers can tell "not out" from a real problem)
                return 'fail'
            elseif f[3] == 'end' then
                -- the server counts the set / rule / mate / chk lines only (not hdr, nor prob notes; a rule sent in
                -- segments counts once). The catalog has its own, stricter check (M.parse_catalog).
                local counted = 0
                for _, it in ipairs(items) do
                    if it[3] ~= 'hdr' and it[3] ~= 'prob' and not (it[3] == 'rule' and string.match(it[5] or '', '^%d+/%d+$')
                        and not string.match(it[5], '^1/')) then
                        counted = counted + 1
                    end
                end

                if what ~= 'cat' and tonumber(f[4]) ~= counted then
                    job.error = 'the answer was incomplete'
                    return 'fail'
                end

                local okItems, why = on_items(items, f)
                if okItems == false then
                    job.error = why or 'the answer was not usable'
                    return 'fail'
                end

                return 'done'
            elseif f[3] == 'hello' or f[3] == 'pong' then
                on_items({ f }, nil, caps) -- (0.4.13) the lines before it, e.g. the server's caps line
                return 'done'
            end

            if f[3] == 'caps' then
                caps[#caps + 1] = f
            end

            items[#items + 1] = f
            return nil
        end,
        on_fail = on_fail,
        quiet = quiet == true,
        read = M.READ_VERBS[words[1]] == true, -- (0.4.58e: transport.lua T.writing)
    }
    return M.enqueue(job)
end
M.read_request = read_request

function M.ping(count, gap)
    if M.busy() then
        return busy_say()
    end

    count = math.max(1, math.min(100, math.floor(tonumber(count) or 10)))
    S.pings, S.pingBase, S.pingOldGap = {}, T.stats(), nil
    if gap then
        S.pingOldGap = T.get_interval()
        T.set_interval(gap)
    end

    local function one(i)
        local job
        job = {
            id = next_id(),
            on_line = function(f, cur)
                if f[3] == 'pong' then
                    local t = now()
                    S.pings[#S.pings + 1] = { rtt = t - cur.sentAt, wall = t - cur.firstSentAt }
                    return 'done'
                end
            end,
            on_done = function()
                if i < count then
                    one(i + 1)
                else
                    M.ping_summary(count)
                end
            end,
            on_fail = function(why)
                M.ping_summary(count, why)
            end,
        }
        job.lines = { '/say !gsq ping ' .. job.id .. ' ' .. i }
        M.enqueue(job)
    end

    say(string.format('Ping: measuring %d round trips at %.2f s between lines...', count, T.get_interval()), 'warn')
    one(1)
    return true
end

function M.ping_summary(count, why)
    local n, lo, hi, sum, wall = #S.pings, math.huge, 0, 0, 0
    for _, p in ipairs(S.pings) do
        lo, hi, sum, wall = math.min(lo, p.rtt), math.max(hi, p.rtt), sum + p.rtt, wall + p.wall
    end

    local st, base = T.stats(), S.pingBase or { rejected = 0, resent = 0 }
    local refusals, resends, interval = st.rejected - base.rejected, st.resent - base.resent, st.interval
    if S.pingOldGap then
        T.set_interval(S.pingOldGap)
        S.pingOldGap = nil
    end

    if n == 0 then
        say('Ping: no answers' .. (why and (' (' .. why .. ')') or ''), false)
        return nil
    end

    local text = string.format('Ping: %d/%d answered; round trip min %.0f, avg %.0f, max %.0f ms; per request avg %.0f ms '
        .. '(with resends); refused by the game %d, sent again %d; interval %.2f s', n, count or n, lo * 1000, sum / n * 1000,
        hi * 1000, wall / n * 1000, refusals, resends, interval)
    if why then
        text = text .. ' - stopped: ' .. why
    end

    say(text, (why == nil and refusals == 0) and true or 'warn')
    return text
end

-- (0.4.75, the owner on DEV r234: half the conditions and actions were gone, rules locked, "the server did not describe the
-- condition NOT_IMMUNE_TO") the caps lines were lost: the server stood still for more than the timeout between them and the
-- hello line (a world catching up its bots right after its start), the question was sent again and what had come so far was
-- thrown away; the rest of the first answer then ended the question. The caps lines are kept over a resend now, and a hello
-- line of a server that sends caps lines (version 12) without any is asked again, twice at most.
M.CAPS_SERVER = 12
M.CAPS_ASKS   = 2
function M.refresh(asks)
    asks = tonumber(asks) or 0
    read_request({ 'hello' }, function(items, _, before)
        local f = items[1]
        local version = tonumber(f[4]) or 1
        if version < M.MIN_SERVER then
            -- an older server sends the old catalog and cannot carry every rule form: nothing here would be safe
            S.server, S.serverWhy = false, string.format('the server has gambits_squad.lua version %d; this editor needs version %d',
                version, M.MIN_SERVER)
            say('The Squad editor needs the server update: ' .. S.serverWhy .. '.', false)
            return
        end

        if version >= M.CAPS_SERVER and #(before or {}) == 0 and asks < M.CAPS_ASKS then
            M.refresh(asks + 1)
            return
        end

        -- (0.3.4) what the server says it can do beyond the protocol number (version 10: the 8th field, words with
        -- commas): live = the mates answer carries what each mate really runs; reapply1 = "!squad reapply <slot>"
        -- re-calls one mate. Nothing from an older server: neither is used.
        local caps = {}
        for word in string.gmatch(tostring(f[8] or ''), '[%w_]+') do
            caps[word] = true
        end
        -- (0.4.13) the hello line is full: newer words come on caps lines sent before it (GSQ|id|caps|word,word)
        for _, b in ipairs(before or {}) do
            if b[3] == 'caps' then
                for word in string.gmatch(tostring(b[4] or ''), '[%w_]+') do
                    caps[word] = true
                end
            end
        end

        -- (0.4.75) asked again by Refresh: words that were not known before mean another list of choices
        local had = type(S.server) == 'table' and S.server.caps or caps
        for word in pairs(caps) do
            if not had[word] then
                S.catJob, S.catCache = nil, {}
                break
            end
        end

        S.server = { version = version, maxRules = tonumber(f[5]) or M.MAX_RULES, maxLine = tonumber(f[6]) or 120,
                     maxChunks = tonumber(f[7]) or M.MAX_CHUNKS, caps = caps }
        M.MAX_RULES = math.min(S.server.maxRules, 32)
        M.load_mates()
    end, function(why)
        if type(S.server) == 'table' then -- (0.4.75: Refresh without an answer keeps the window)
            say('Could not ask the server again: ' .. why, false)
            return
        end

        S.server = false
        say('The Squad editor needs the server update (!gsq): ' .. why, false)
    end)
end

local function parse_mates(items)
    local mates = {}
    for _, f in ipairs(items) do
        mates[#mates + 1] = { slot = tonumber(f[4]), id = tonumber(f[5]), name = f[6], job = f[7], level = tonumber(f[8]),
                              sub = f[9] ~= '-' and f[9] or nil, chosen = tonumber(f[10]) or 0, out = f[11] == '1',
                              subLevel = tonumber(f[12] or '') } -- (version 4: the sub job's level; nil = not known)
        -- (0.3.4, server capability "live") what this mate really runs, as the server reports it (fields 13-17:
        -- state | why | number of the set running | fallback reason | rules left out). nil = an older server: the
        -- editor then never says that a set runs.
        if M.LIVE_STATES[f[13] or ''] then
            mates[#mates].live = { state = f[13], why = f[14] or '-', num = tonumber(f[15]) or 0, fb = tonumber(f[16]) or 0,
                                   dropped = tonumber(f[17]) or 0 }
        end

        -- (0.4.19, server cap members1) fields 18-19: mate / me / bot, and out / off / away
        if f[18] == 'mate' or f[18] == 'me' or f[18] == 'bot' then
            mates[#mates].kind, mates[#mates].presence = f[18], f[19]
            mates[#mates].stays = f[20] == '1' -- (0.4.36) it builds its rules again where it stands, it is never called again
        end

        -- (alliances) field 21: the party of your alliance the member is in (1 to 3); an older server sends none: party 1
        mates[#mates].party = math.max(1, math.min(3, tonumber(f[21] or '') or 1))
        -- (0.4.43, server cap allyset1) fields 22-23: the built-in set it runs (s Stock, a Stock Alliance) and "p" when the plan in
        -- use chose its set; an older server sends neither
        mates[#mates].builtin = (f[22] == 'a' and 'alliance') or (f[22] == 's' and 'stock') or nil
        mates[#mates].fromPlan = f[23] == 'p'
    end

    return mates
end
M._parse_mates = parse_mates -- (for the tests)

-- (alliances) the members in the order of the list: as the server sent them, and by party once an alliance has members
-- in party 2 or 3 (then every label starts with its party). Returns the list and whether it is by party.
function M.members_by_party(mates)
    local list, byParty = {}, false
    for i, m in ipairs(mates or {}) do
        list[i] = m
        byParty = byParty or (m.party or 1) > 1
    end

    if byParty then
        local at = {}
        for i, m in ipairs(list) do
            at[m] = i
        end

        table.sort(list, function(a, b)
            if (a.party or 1) ~= (b.party or 1) then
                return (a.party or 1) < (b.party or 1)
            end

            return at[a] < at[b]
        end)
    end

    return list, byParty
end
M.LIVE_STATES = { off = true, unknown = true, addon = true, set = true, job = true, fallback = true, pending = true }
M.LIVE_WHY = {
    job    = 'the main job was changed since the call',
    choice = 'another Rule Set (or none) was chosen since the call',
    edited = 'the running Rule Set was saved with changes since the call',
    gone   = 'the running Rule Set is no longer saved',
    role   = 'the Role or Mode was changed since the call',
}
M.LIVE_FB = {
    [1] = 'the chosen Rule Set no longer exists or is not valid',
    [2] = 'the chosen Rule Set number now belongs to a different set',
    [3] = 'none of its rules can be used at this level and job',
    [4] = 'Squads has no job rules for this job: Rule Sets do not apply',
}

function M.cap(word)
    return S.server and S.server.caps ~= nil and S.server.caps[word] == true or false
end

-- (0.4.56, the owner after the review) an alliance is formed: a member of the list is in party 2 or 3 (mates field 21)
function M.in_alliance()
    for _, m in ipairs(S.mates or {}) do
        if (m.party or 1) > 1 then
            return true
        end
    end

    return false
end

-- (0.4.56) "Show alliance fields": Reach, Game state, Tactics, In turn, Fires on its own, the Main / Off tank targets,
-- conditions 5 to 8, the alliance conditions and the Stock Alliance sets. Off by default (remembered, S.showAlly); on by
-- itself while an alliance is formed, without touching the player's own choice. A field a rule uses is shown anyway, and
-- hiding changes no data.
function M.ally_fields()
    return M.cap('ally1') and (M.plan_path() or S.showAlly == true or M.in_alliance())
end

-- (0.4.58b, plans; server cap savenow1, sent only with "Alliances and plans" on and New squadmates) the window of the plans
-- design: one Save that every member running the set takes at once, Use for <member>, the plan in the top bar, the rule in
-- four groups, every condition listed, no Advanced / Show alliance ticks, no Party roles section (it is on Plan > Roles in
-- the Squads menu). Without the word: the release's window, untouched.
function M.plan_path()
    return M.cap('savenow1')
end

-- (0.4.58b) a jump to a part of the Squads menu's Plan tab (its own client command; nothing goes to the server)
function M.to_squads(part)
    if api.queue_command then
        api.queue_command('/menu plan ' .. part)
    end
end

-- (0.4.58b) the plan facts for the window, from "!gsq pln <n> <num>": the plan in use, the plans whose members run set num,
-- the plan's tactic names. S.planInfo = { key, num, name, general, uses = { plan names }, tactics = { names } | nil, error }
function M.parse_plan_info(items, num)
    local info = { num = num, uses = {}, tactics = nil }
    for _, f in ipairs(items) do
        if f[3] == 'pln' then
            info.name, info.general = f[4] ~= '' and f[4] or nil, f[5] == '1'
        elseif f[3] == 'plu' and (f[4] or '') ~= '' then
            info.uses[#info.uses + 1] = f[4]
        elseif f[3] == 'ptc' then
            info.tactics = info.tactics or {}
            for name in string.gmatch(f[4] or '', '[^%.]+') do
                info.tactics[#info.tactics + 1] = name
            end
        end
    end

    info.tactics = info.tactics or {}
    return info
end

-- asked when the member or the open set changes, after a Save or Use for (S.planInfo.key = nil), and again every
-- M.PLAN_INFO_EVERY seconds while the window is drawn (the plan can be changed in the Squads menu meanwhile); quiet. A
-- refusal (an older server) is not asked again until Refresh.
-- (0.4.58j, the owner: "make sure commands are not being sent excessively") the answer depends on the set's number only (the
-- plan in use, the plans using that set, the plan's tactics), not on the member: another member with the same set (or none)
-- asks nothing new. Every 120 s instead of 30: a plan changed in the Squads menu shows in its panel lines (squadpanel:rs, a
-- member's set changes: M.panel_seen asks again), and a plan or set word typed in chat is seen by M.command_seen.
M.PLAN_INFO_EVERY = 120
function M.plan_info_want(m, d)
    if not M.plan_path() or m == nil then
        return
    end

    -- (0.4.58e) not while the player's own questions are under way (a member's set still loading would be asked for as
    -- "no set" first and then again for its number): asked once they are answered
    if M.busy() then
        return
    end

    local num = (d ~= nil and not d.stockView and (d.num or 0) > 0) and d.num or 0
    local key = tostring(m.slot) .. ':' .. tostring(num)
    local p = S.planInfo
    local sameNum = p ~= nil and p.key ~= nil and (p.key == key or (M.plan_path() and string.match(p.key, ':(%-?%d+)$') == tostring(num)))
    if sameNum and (p.loading or p.error or now() - (p.at or 0) < M.PLAN_INFO_EVERY) then
        return
    end

    -- (what was known stays shown while it is asked again)
    local keep = S.planInfo
    local same = keep ~= nil and keep.num == num and keep.uses ~= nil and not keep.loading and not keep.error
    S.planInfo = { key = key, num = same and num or nil, name = keep and keep.name, general = keep and keep.general,
                   uses = same and keep.uses or {}, tactics = keep and keep.tactics, loading = true }
    read_request({ 'pln', tostring(num) }, function(items)
        local info = M.parse_plan_info(items, num)
        if S.planInfo ~= nil and S.planInfo.key == key then
            info.key, info.at = key, now()
            S.planInfo = info
        end
    end, function(why)
        if S.planInfo ~= nil and S.planInfo.key == key then
            S.planInfo.loading, S.planInfo.error = nil, why or 'no answer'
        end
    end, 'pln', true)
end

-- the plans note under the set list: '"My WHM" is used by the plans General and Kirin: a change to its rules shows in both.'
function M.plan_uses_text(d)
    if d == nil or d.stockView or (d.num or 0) <= 0 or S.planInfo == nil or S.planInfo.num ~= d.num then
        return nil
    end

    local name = '"' .. tostring(d.name) .. '"'
    local uses = S.planInfo.uses or {}
    if #uses == 0 then
        return name .. ' is used by no plan yet: "Use for" puts it in the plan in use.'
    elseif #uses == 1 then
        return name .. ' is used by the plan ' .. uses[1] .. '.'
    end

    return string.format('%s is used by the plans %s and %s: a change to its rules shows in %s.', name,
        table.concat(uses, ', ', 1, #uses - 1), uses[#uses], #uses == 2 and 'both' or 'all of them')
end

-- (0.4.58b) "Mira and Wabu use it now." from the server's now line (GSQ|n|now|<count>|<Names, comma, cut +k>)
function M.now_text(count, names)
    local list, more = {}, 0
    for name in string.gmatch(names or '', '[^,]+') do
        local plus = string.match(name, '^%+(%d+)$')
        local base, tail = string.match(name, '^(.-)%+(%d+)$')
        if plus then
            more = more + tonumber(plus)
        elseif base and base ~= '' then
            list[#list + 1] = base
            more = more + tonumber(tail)
        elseif name ~= '-' then
            list[#list + 1] = name
        end
    end

    count = tonumber(count) or (#list + more)
    if count <= 0 then
        return 'No member runs it now.'
    elseif #list == 0 then
        return count == 1 and 'One member uses it now.' or string.format('%d members use it now.', count)
    end

    more = math.max(more, count - #list)
    if more > 0 then
        list[#list + 1] = string.format('%d more', more)
    end

    local who = #list == 1 and list[1] or (table.concat(list, ', ', 1, #list - 1) .. ' and ' .. list[#list])
    return who .. ((#list == 1 and count == 1) and ' uses it now.' or ' use it now.')
end

-- reads the squad back (no follow-up loads): on_mates(mates)
function M.read_mates(on_mates, on_fail, quiet)
    -- (0.4.19) "m1": you and the bots of your party are listed too, with a kind and a presence (server cap members1)
    return read_request(M.cap('members1') and { 'mates', 'm1' } or { 'mates' }, function(items)
        local previous = M.mate()
        S.mates = parse_mates(items)
        local current = M.mate()
        -- A slot survives a recall, replacement or job change. Its list of
        -- usable weapon skills does not. Legacy settings may have unsaved edits.
        if previous and (not current or previous.id ~= current.id or previous.kind ~= current.kind
                or previous.out ~= current.out or previous.presence ~= current.presence
                or M.catalog_key(previous) ~= M.catalog_key(current)) then
            if M.cap('wsonly1') then S.ws = nil end
            S.wp = nil
        end
        S.liveUnsure, S.liveFailed, S.liveAt = nil, nil, now() -- (what each mate runs is the server's word of this moment)
        S.ammo = nil -- (0.4.35) so is the ammunition list
        S.items = nil -- (0.4.34) the unlocked items are asked for again (one may have been unlocked meanwhile)
        for _, m in ipairs(S.mates) do
            if not m.out then
                S.needApply[m.slot] = nil -- (0.3.4: away: its next call applies whatever was saved)
            end
        end

        if S.roles and S.roles.rows then
            S.roles.stale = true -- (0.3.2: who is out may have changed: the party roles are loaded again when shown)
        end

        on_mates(S.mates)
        -- (0.4.58g) the server's word on what each member runs: the set shown as the member's own follows it
        if M.plan_path() and S.mateSlot ~= nil then
            M.reconcile_choice(S.mateSlot, true)
        end
    end, on_fail, nil, quiet)
end

function M.load_mates()
    M.read_mates(function()
        -- (0.3.4) "/gambits show <slot>" (the Squads menu's Gambits button): that mate, once the squad is known
        if S.wantSlot ~= nil and S.mateSlot == nil then
            for _, m in ipairs(S.mates) do
                if m.slot == S.wantSlot then
                    S.mateSlot, S.wantSlot, S.wantName = m.slot, nil, nil -- (the first load: nothing is open yet)
                    break
                end
            end
        end

        if S.mateSlot == nil and S.mates[1] then
            S.mateSlot = S.mates[1].slot
        end

        -- (0.4.59) still wanted: another member was open (switched to it as a pick in the list does), or it is not in the list
        local open = S.mateSlot
        M.land_wanted()
        if S.mateSlot ~= open then
            return -- (M.switch_mate loads that member's sets and choices)
        end

        local m = M.mate()
        if m then
            M.load_sets(m.job)
            if S.catJob ~= M.catalog_key(m) then
                M.load_catalog_for(m)
            end
        end
    end, function(why) say('Could not load your squad: ' .. why, false) end)
end

local function mate_by_slot(mates, slot)
    for _, m in ipairs(mates) do
        if m.slot == slot then
            return m
        end
    end

    return nil
end

function M.mate()
    return mate_by_slot(S.mates, S.mateSlot)
end

-- (0.4.19, review #55 / #68 S6) what kind of member a row is: 'mate', 'me' (you, slot 99) or 'bot' (slot = its character id).
-- A server with cap members1 says it in the member line; an older one is read by slot ranges.
function M.kind_of(m)
    if m == nil then
        return nil
    end

    if m.kind ~= nil then
        return m.kind
    end

    local slot = tonumber(m.slot) or 0
    return (slot == 99 and 'me') or (slot > 99 and 'bot') or 'mate'
end

-- true for you and the bots: rows the Summoner section, WS gear sets and other squad-mate-only parts are left out for
function M.not_mate(m)
    local kind = M.kind_of(m)
    return kind ~= nil and kind ~= 'mate'
end

-- (0.4.39, Squadmates V2; server capability botsec1) the Summoner section and the WS gear set: a squad mate's (a trust or a
-- mate-body), and a bot of your party's too (the owner: invited bots have the same Gambits functions as a mate-body).
-- Never yours: your own character.
function M.squad_sections(m)
    local kind = M.kind_of(m)
    return kind == nil or kind == 'mate' or (kind == 'bot' and M.cap('botsec1'))
end

local function parse_sets(items)
    local sets = {}
    for _, f in ipairs(items) do
        if f[3] == 'set' then
            sets[#sets + 1] = { num = tonumber(f[4]), job = f[5], rules = tonumber(f[6]), flags = f[7], rev = f[8], id = f[9],
                                name = f[10] or '' }
        end
    end

    return sets
end

function M.load_sets(job, done, quiet)
    if not quiet then
        S.progress = 'Loading Rule Sets...'
    end

    read_request({ 'list', job }, function(items)
        S.sets = parse_sets(items)
        S.listCache = S.listCache or {}
        S.listCache[job] = S.sets -- (0.4.58e: shown at once when this job's member is picked again)
        S.listAt = S.listAt or {}
        S.listAt[job] = now() -- (0.4.58j)
        if not quiet then
            S.progress = nil
        end

        if done then
            done(S.sets)
        end
    end, function(why)
        if not quiet then
            S.progress = nil
        end

        say('Could not load the Rule Sets: ' .. why, false)
    end, nil, quiet)
end

-- The catalog check, the same as gambits_squad.lua G.check (Lua 5.1 and 5.4 give the same number)
function M.check(text, h)
    h = h or 7
    for i = 1, #text do
        h = (h * 31 + string.byte(text, i)) % 1000000007
    end

    return h
end

M.CAT_KINDS  = { 't', 'c', 'f', 'j', 's' }
M.CATM_KINDS = { 't', 'c', 'f', 'j', 's', 'u' } -- (version 4, one mate's catalog: u = allowed by job and level, not confirmed)
-- the kinds of a condition's value this editor reads: exactly those gambits_squad.lua baseLists can write (the test
-- dev/gambits-v2-squad/test_gambits_alliance.lua reads them from the server's file and compares)
M.CAT_COND_KINDS = 'nrejmypqoikwx'
local CAT_ENTRY = {
    t = '^[A-Z][A-Z_]*$',
    c = '^[A-Z][A-Z0-9_]*:[' .. M.CAT_COND_KINDS .. '][:%d]*$', -- (x: one to three status effects, ENEMY_EFFECTS, and w also a watchlist's name, ENEMY_WATCH: catm "jmfsohga" / "jmfsohgwa", cap ally1, 2026-12-14: every kind gambits_squad.lua baseLists can send; w: a plain name, catm "jmfsohgw", cap hatename1, 2026-12-13; k: a damage type, WEAK_TO / RESISTS_TO, cap sugg1, 2026-12-10; o: an ecosystem, catm "jmfso", 2026-11-29; i: an immunity, catm "jmfsoh", 2026-12-03;
                                           --  j: a job ability argument, server version 5 when asked for with catm "j";
                                           --  m: a modifier and a number, MOD_LT, server version 6 with catm "jm";
                                           --  y / p / q: an enemy family, a party count, an enemy count, server version 11
                                           --  with catm "jmf")
    f = '^[A-Z][A-Z0-9_]*$',
    j = '^[A-Z][A-Z0-9_]*:%d+s?$',
    s = '^[A-Z][A-Z0-9_]*:%d+s?$',
    u = '^[A-Z][A-Z0-9_]*:%d+s?$',
}
-- (0.4.41) a condition whose kind this editor does not know: a newer server's. It is whole (counted and in the check
-- number like every entry), but not offered: the rest of the list loads, a rule that has it is kept as it is (M.protected),
-- and the editor says once which ones were left out. Anything else that does not fit is still a cut or changed list.
local CAT_NEWER_COND = '^[A-Z][A-Z0-9_]*:%l[:%d]*$'

-- Builds the catalog from the answer lines "cat|seq|kind|entries" and the end line "end|lines|t.c.f.j.s|check".
-- Every line must be there exactly once, in order, kinds in order, every entry well formed and not repeated, the counts
-- and the check equal: else nil, why (the old catalog stays, nothing is guessed).
function M.parse_catalog(items, endFields)
    local total = tonumber(endFields and endFields[4] or '')
    local counts = split(endFields and endFields[5] or '', '.')
    local wantCheck = tonumber(endFields and endFields[6] or '')
    local kinds = #counts == #M.CATM_KINDS and M.CATM_KINDS or M.CAT_KINDS
    if total == nil or #counts ~= #kinds or wantCheck == nil then
        return nil, 'the end of the list was not readable'
    end

    local bySeq = {}
    for _, f in ipairs(items) do
        local seq = tonumber(f[4] or '')
        if f[3] ~= 'cat' or seq == nil or seq < 1 or seq > total or seq ~= math.floor(seq) or #f ~= 6 then
            return nil, 'a line of the list was not readable'
        end

        if bySeq[seq] then
            return nil, 'line ' .. seq .. ' of the list came twice'
        end

        bySeq[seq] = f
    end

    local order = {}
    for i, k in ipairs(kinds) do
        order[k] = i
    end

    local lists = { t = {}, c = {}, f = {}, j = {}, s = {}, u = {} }
    local seen = { t = {}, c = {}, f = {}, j = {}, s = {}, u = {} }
    local check, lastKind = 7, 0
    for seq = 1, total do
        local f = bySeq[seq]
        if f == nil then
            return nil, 'line ' .. seq .. ' of ' .. total .. ' of the list is missing'
        end

        local kind = f[5]
        if order[kind] == nil or order[kind] < lastKind then
            return nil, 'the list came in the wrong order'
        end

        lastKind = order[kind]
        for _, entry in ipairs(split(f[6], ',')) do
            if not string.match(entry, CAT_ENTRY[kind]) and not (kind == 'c' and string.match(entry, CAT_NEWER_COND)) then
                return nil, 'an entry of the list was cut or changed (' .. entry .. ')'
            end

            if seen[kind][entry] then
                return nil, 'an entry of the list came twice (' .. entry .. ')'
            end

            seen[kind][entry] = true
            lists[kind][#lists[kind] + 1] = entry
            check = M.check(kind .. ':' .. entry .. '\n', check)
        end
    end

    for i, k in ipairs(kinds) do
        if #lists[k] ~= tonumber(counts[i]) then
            return nil, string.format('the list has %d %s entries, the server sent %s', #lists[k], k, tostring(counts[i]))
        end
    end

    if check ~= wantCheck then
        return nil, 'the list does not match what the server sent'
    end

    -- (0.4.38, server cap fallen1) a knocked out member for a Raise: not in the server's list (an older editor would offer it)
    if M.cap('fallen1') then
        local at = #lists.t + 1
        for i, t in ipairs(lists.t) do
            at = t == 'PARTY_LOWEST_HPP' and i + 1 or at
        end

        table.insert(lists.t, at, 'PARTY_FALLEN')
    end

    -- (0.4.41, alliances; server cap ally1) the main tank and the off tanks of the tanks role, after Tank
    if M.cap('ally1') then
        local at = #lists.t + 1
        for i, t in ipairs(lists.t) do
            at = t == 'TANK' and i + 1 or at
        end

        table.insert(lists.t, at, 'OFF_TANK')
        table.insert(lists.t, at, 'MAIN_TANK')
        -- (0.4.74, server cap plansup1) the tank the monster is really on
        if M.cap('plansup1') then
            table.insert(lists.t, at, 'ACTIVE_TANK')
        end
    end

    -- perMate: the server's own list for one mate (catm): its abilities and spells are already exactly the mate's
    local cat = { targets = lists.t, conds = {}, condNames = {}, families = lists.f, jas = {}, spells = {}, unconfirmed = {},
                  perMate = kinds == M.CATM_KINDS, newer = {} }
    for _, v in ipairs(lists.c) do
        local p = split(v, ':')
        local spec = { kind = p[2], lo = tonumber(p[3]), hi = tonumber(p[4]) }
        if not string.match(v, CAT_ENTRY.c) then
            cat.newer[#cat.newer + 1] = p[1] -- (a kind of a newer server: left out, see CAT_NEWER_COND)
        elseif (spec.kind == 'r' and (spec.lo == nil or spec.hi == nil or #p ~= 4)) or (spec.kind ~= 'r' and #p ~= 2) then
            return nil, 'a condition of the list was not readable (' .. v .. ')'
        else
            cat.conds[p[1]] = spec
            cat.condNames[#cat.condNames + 1] = p[1]
        end
    end

    -- (0.4.74, server cap jobcond1) one of the ticked main / support jobs (kind b): not in the server's list (an older editor does
    -- not know that kind of value)
    if M.cap('jobcond1') then
        for _, name in ipairs({ 'MAIN_JOB_IN', 'SUB_JOB_IN' }) do
            cat.conds[name] = { kind = 'b' }
            cat.condNames[#cat.condNames + 1] = name
        end
    end

    -- (0.4.74, server cap plansup1) what the plan says about healing the active tank (Squads > Plan > Support)
    if M.cap('plansup1') then
        cat.conds.PLAN_HP_LT, cat.conds.PLAN_REGEN = { kind = 'r', lo = 1, hi = 100 }, { kind = 'n' }
        cat.condNames[#cat.condNames + 1] = 'PLAN_HP_LT'
        cat.condNames[#cat.condNames + 1] = 'PLAN_REGEN'
    end

    for _, pair in ipairs({ { lists.j, cat.jas }, { lists.s, cat.spells }, { lists.u, cat.unconfirmed } }) do
        for _, v in ipairs(pair[1]) do
            local name, lvl, sub = v:match('^([%w_]+):(%d+)(s?)$')
            pair[2][#pair[2] + 1] = { name = name, level = tonumber(lvl), sub = sub == 's' }
        end
    end

    return cat
end

-- (0.4.41) said once for each condition: the server offers it, this Gambits is too old to show it
function M.catalog_newer_note(cat)
    S.newerSaid = S.newerSaid or {}
    local names = {}
    for _, name in ipairs(cat and cat.newer or {}) do
        if not S.newerSaid[name] then
            S.newerSaid[name] = true
            names[#names + 1] = name
        end
    end

    if #names > 0 then
        say(string.format('This server has %s this Gambits does not know yet (%s): %s left out, everything else works. Update Gambits to use %s.',
            #names == 1 and 'a condition' or 'conditions', table.concat(names, ', '), #names == 1 and 'it is' or 'they are',
            #names == 1 and 'it' or 'them'), 'warn')
    end
end

-- what the loaded catalog was made for (a new key means it must be loaded again)
function M.catalog_key(m)
    if S.server and (S.server.version or 0) >= 4 then
        return string.format('m%d:%s%d/%s%s', m.slot or 0, m.job or '?', m.level or 0, m.sub or '-', tostring(m.subLevel or '-'))
    end

    return (m.job or '?') .. (m.sub or '')
end

-- (version 4) the catalog of ONE squad mate, made by the server with the same rules a call uses; older servers: the job's
function M.load_catalog_for(m)
    if not (S.server and (S.server.version or 0) >= 4) then
        return M.load_catalog(m.job, m.sub)
    end

    local key = M.catalog_key(m)
    -- (0.3.4) the choices of a mate that was looked at before are used again without asking (the key holds the mate,
    -- its jobs and their levels, so a job change or a level up asks again; Refresh forgets them all)
    S.catCache = S.catCache or {}
    S.catAt = S.catAt or {}
    local quiet = false
    if S.catCache[key] then
        S.cat, S.catJob, S.catError = S.catCache[key], key, nil
        -- (0.4.58g, plans path) the choices held are used at once; older than M.CAT_FRESH they are asked again quietly
        -- (a spell or ability learnt, a scroll used, a merit: none of them changes the key)
        if not M.plan_path() or now() - (S.catAt[key] or 0) < M.CAT_FRESH then
            return
        end

        quiet = true
    end

    -- (version 5) "j": this editor reads conditions with a job ability argument (JA_ON_COOLDOWN)
    -- (version 6, job expansion) "jm": modifier arguments too (MOD_LT)
    -- (version 11, community feedback) "jmf": enemy family and count arguments too (ENEMY_FAMILY, PARTY_COUNT, ENEMY_COUNT)
    -- (version 12, F20/F21) "jmfs": the long rule form too (ERASABLE, the target ENEMY_ADD)
    local words = { 'catm', tostring(m.slot) }
    -- (2026-11-29) "jmfso": the ecosystem argument too (ENEMY_ECOSYSTEM), with the server's "ecosys" word
    -- (2026-12-03) "jmfsoh": the Healer role, the target HEALER and the immunity argument (i) too, with the server's "healer1"
    -- (0.4.21, Gambits-only plan) "jmfsohg": pet rows and weapon skill rows too, with the server's "pet1" or "ws1"
    -- (0.4.40) "jmfsohgw": the hate conditions and the name argument (w) too, with the server's "hatename1"
    if (S.server.version or 0) >= M.F22_SERVER and M.cap('ecosys') and M.cap('healer1') and (M.cap('pet1') or M.cap('ws1')) then
        words[3] = M.cap('hatename1') and 'jmfsohgw' or 'jmfsohg'
    elseif (S.server.version or 0) >= M.F22_SERVER and M.cap('ecosys') and M.cap('healer1') then
        words[3] = 'jmfsoh'
    elseif (S.server.version or 0) >= M.F22_SERVER and M.cap('ecosys') then
        words[3] = 'jmfso'
    elseif (S.server.version or 0) >= M.F22_SERVER then
        words[3] = 'jmfs'
    elseif (S.server.version or 0) >= M.COUNT_SERVER then
        words[3] = 'jmf'
    elseif (S.server.version or 0) >= 6 then
        words[3] = 'jm'
    elseif (S.server.version or 0) >= 5 then
        words[3] = 'j'
    end

    -- (0.4.41, alliances) "jmfsohga" / "jmfsohgwa": the watchlist, enemy effects, kill order and enmity conditions too (server
    -- cap ally1): the letter "a" after whichever form is asked for above
    if (words[3] == 'jmfsohg' or words[3] == 'jmfsohgw') and M.cap('ally1') then
        words[3] = words[3] .. 'a'
        -- (0.4.42, alliances) "...ab": and the conditions of the Stock sets' alliance rows (server cap ally2)
        if M.cap('ally2') then
            words[3] = words[3] .. 'b'
            -- (0.4.45) "...abt": and "My hate below N% of the tank's" (server cap allyhate1)
            if M.cap('allyhate1') then
                words[3] = words[3] .. 't'
                -- (0.4.61) "...abtk": and "The main tank is not on this monster" (server cap maintank1)
                if M.cap('maintank1') then
                    words[3] = words[3] .. 'k'
                end
            end
        end
    end

    M.wide_load()
    read_request(words, function(items, endFields)
        local cat, why = M.parse_catalog(items, endFields)
        if cat == nil or not cat.perMate then
            why = why or 'the list was not made for this squad mate'
            S.catError = why
            say('The choices from the server were incomplete (' .. why .. '). Press Refresh.', false)
            return false, why
        end

        S.catCache[key], S.catAt[key] = cat, now()
        -- (0.4.58g) only for the member still shown (another may have been picked while it was on its way)
        local cur = M.mate()
        if cur == nil or M.catalog_key(cur) == key then
            S.cat, S.catJob, S.catError = cat, key, nil
            M.catalog_newer_note(cat)
        end

        return true
    end, function(why)
        if quiet then
            return -- (the choices held stay)
        end

        S.catError = why
        say('Could not load the choices for ' .. tostring(m.name) .. ': ' .. why, false)
    end, 'cat', quiet)
end
M.CAT_FRESH = 600 -- (0.4.58g) seconds; (0.4.58j) 600: asked at most once in 10 minutes per member (a spell learnt is rare)

function M.load_catalog(job, sub)
    read_request({ 'cat', job, sub }, function(items, endFields)
        local cat, why = M.parse_catalog(items, endFields)
        if cat == nil then
            S.catError = why
            say('The choices from the server were incomplete (' .. why .. '). Press Refresh.', false)
            return false, why
        end

        S.cat, S.catJob, S.catError = cat, job .. (sub or ''), nil
        M.catalog_newer_note(cat)
        return true
    end, function(why)
        S.catError = why
        say('Could not load the choices for ' .. tostring(job) .. ': ' .. why, false)
    end, 'cat')
end

-- one set as the server has it: on_set(hdr, rule texts, held) - rules reassembled from their segments; every rule 1..count
-- exactly once, every segment in order ("?" stays "?")
-- (0.4.55, alliances switched off on the server) "h" says this editor knows held rows: a row that needs alliances is sent
-- as GSQ|n|held|<i>|<text> (kept by the server, out of play while alliances are off). The rule texts are the other rows
-- in order; held = { { pos = i, text = text } ... } by position (empty without any). An older server ignores the "h".
local function fetch_set(num, on_set, on_fail)
    return read_request({ 'get', tostring(num), 'h' }, function(items, endFields)
        local hdr, parts, heldAt = nil, {}, {}
        for _, f in ipairs(items) do
            if f[3] == 'held' then
                local i = tonumber(f[4] or '')
                if i == nil or #f < 5 or heldAt[i] ~= nil then
                    return false, 'a held row was not readable'
                end

                -- (the text is the server's plain description: a "|" in it was split off, so it is joined back)
                heldAt[i] = table.concat(f, '|', 5)
            elseif f[3] == 'hdr' then
                hdr = { num = tonumber(f[4]), job = f[5], flags = f[6], rev = f[7], id = f[8], name = f[9] or '' }
            elseif f[3] == 'rule' then
                local i = tonumber(f[4] or '')
                local seg, segs = string.match(f[5] or '', '^(%d+)/(%d+)$')
                seg, segs = tonumber(seg), tonumber(segs)
                if i == nil or seg == nil or #f ~= 6 then
                    return false, 'a rule line was not readable'
                end

                local p = parts[i] or { segs = segs, have = {} }
                if p.segs ~= segs or p.have[seg] or seg < 1 or seg > segs then
                    return false, 'rule ' .. i .. ' came in broken pieces'
                end

                p.have[seg] = f[6]
                parts[i] = p
            end
        end

        local count, rules, held = tonumber(endFields and endFields[4] or ''), {}, {}
        for i in pairs(heldAt) do
            if parts[i] ~= nil or count == nil or i < 1 or i > count then
                return false, string.format('held row %d is out of place', i)
            end
        end

        for i = 1, count or 0 do
            local p = parts[i]
            if heldAt[i] ~= nil then
                held[#held + 1] = { pos = i, text = heldAt[i] }
            elseif p == nil then
                return false, 'rule ' .. i .. ' is missing'
            end

            local pieces = {}
            for seg = 1, (heldAt[i] == nil) and p.segs or 0 do
                if p.have[seg] == nil then
                    return false, 'a piece of rule ' .. i .. ' is missing'
                end

                pieces[seg] = p.have[seg]
            end

            if heldAt[i] == nil then
                rules[#rules + 1] = table.concat(pieces)
            end
        end

        if hdr == nil or count == nil then
            return false, 'the Rule Set header is missing'
        end

        on_set(hdr, rules, held)
        return true
    end, on_fail)
end
M.fetch_set = fetch_set

-- (0.4.55) held rows: what they are, and the one line for a player who tries to change one
M.HELD_WORDS = 'needs alliances, which are switched off on this server: kept, and back in play when they are on'
M.HELD_REFUSE = 'That row needs alliances, which are switched off on this server. It cannot be edited, moved or deleted here; '
    .. 'it is kept as it is.'

-- (0.4.55) the set's rows in the order the server keeps them: { held = h } for a held row, { i = i, r = r } for rule i of
-- the editor. On save the server puts each held row back at its old position (in position order), so this same
-- interleaving also shows where the edited rows will stand.
function M.rows_in_order(d)
    local out, rules, held = {}, d.rules or {}, d.held or {}
    local ri, hi = 1, 1
    while ri <= #rules or hi <= #held do
        local h = held[hi]
        if h ~= nil and (h.pos <= #out + 1 or ri > #rules) then
            out[#out + 1] = { held = h }
            hi = hi + 1
        else
            out[#out + 1] = { i = ri, r = rules[ri] }
            ri = ri + 1
        end
    end

    return out
end

-- (0.4.55) the position of the editor's rule i in the whole set (held rows counted), for the server's per-position answers
function M.set_position(d, i)
    if d.held == nil or #d.held == 0 then
        return i
    end

    for pos, row in ipairs(M.rows_in_order(d)) do
        if row.i == i then
            return pos
        end
    end

    return i
end

-- (0.4.6, Discord Jaymz: "after a job change I lose sight of the old job's set") another job's Rule Sets, read-only. Only
-- reads go to the server (!gsq list / get). S.browse = { job, sets, num, hdr, rules, loading, error } is all it changes:
-- the mate's own list, catalog, draft, selection and WS section stay exactly as they were, and Back shows them again.
-- (0.4.12) "1 rule", "3 rules"
function M.count_words(n, word)
    return string.format('%d %s%s', n, word, n == 1 and '' or 's')
end

M.BROWSE_JOBS = { 'WAR', 'MNK', 'WHM', 'BLM', 'RDM', 'THF', 'PLD', 'DRK', 'BST', 'BRD', 'RNG', 'SAM', 'NIN', 'DRG', 'SMN', 'BLU',
                  'COR', 'PUP', 'DNC', 'SCH', 'GEO', 'RUN' }

function M.browse_start(job, mateJob)
    if job == nil or job == mateJob then
        S.browse = nil
        return true
    end

    if M.busy() then
        return busy_say()
    end

    local b = { job = job, loading = 'sets' }
    S.browse = b
    read_request({ 'list', job }, function(items)
        if S.browse == b then
            b.sets, b.loading = parse_sets(items), nil
        end
    end, function(why)
        if S.browse == b then
            b.loading, b.error = nil, why
        end
    end)
    -- (0.4.12) that job's own choices, so its rules read with their real names in the editor panel (only read)
    read_request({ 'cat', job }, function(items, endFields)
        if S.browse == b then
            b.cat = M.parse_catalog(items, endFields)
        end
    end, function() end, 'cat')
    return true
end

function M.browse_open(num)
    local b = S.browse
    if b == nil or num == nil then
        return false
    end

    if M.busy() then
        return busy_say()
    end

    b.num, b.hdr, b.rules, b.loading, b.error = num, nil, nil, 'set', nil
    fetch_set(num, function(hdr, texts, held)
        if S.browse ~= b or b.num ~= num then
            return
        end

        b.held = held -- (0.4.55) shown in their places, read-only like the rest

        local rules = {}
        for i, text in ipairs(texts) do
            rules[i] = M.decode_rule(text) or { opaque = true, text = text, on = true }
        end

        b.hdr, b.rules, b.loading = hdr, rules, nil
    end, function(why)
        if S.browse == b then
            b.loading, b.error = nil, why
        end
    end)
    return true
end

-- Loads a set into the editor (as it is, or as a new copy). A rule the server could not send exactly ("?") is kept as
-- a visible, protected row: the set is then read-only, and a copy is refused (it would lose that rule).
function M.open_set(num, copy)
    local function install(hdr, texts, held)
        local d = { num = 0, rev = nil, job = nil, name = '', rules = {}, flags = '', dirty = copy and true or false }
        -- (0.4.55) the rows the server holds while alliances are off: shown, never sent (the server keeps them)
        d.held = (held ~= nil and #held > 0) and held or nil
        d.num, d.job, d.flags, d.rev, d.id, d.name = hdr.num, hdr.job, hdr.flags, hdr.rev, hdr.id, hdr.name
        local opaque = {}
        for i, text in ipairs(texts) do
            local r = M.decode_rule(text)
            if r == nil then
                r = { opaque = true, text = text, on = true }
                d.uneditable = true
                opaque[#opaque + 1] = i
            end

            d.rules[i] = r
        end

        S.progress = nil
        -- (0.4.55) a new set has no held rows on the server to put back: a copy would lose them
        if copy and d.held then
            say(string.format('Not copied: %s of this set %s alliances, which are switched off on this server, and a copy '
                .. 'would lose %s. Open shows the set with %s kept.', M.count_words(#d.held, 'row'), #d.held == 1 and 'needs' or 'need',
                #d.held == 1 and 'it' or 'them', #d.held == 1 and 'it' or 'them'), false)
            return
        end

        if copy and #opaque > 0 then
            say(string.format('Not copied: rule %s uses options this editor cannot show, and a copy would lose %s. '
                .. 'Open shows the set read-only.', table.concat(opaque, ', '), #opaque == 1 and 'it' or 'them'), false)
            return
        end

        if copy or not string.find(d.flags or '', 'o', 1, true) or string.find(d.flags or '', 'r', 1, true) or d.uneditable then
            d.readonly = not copy
        end

        local sleepGone = M.sleep_report(d.rules) -- (0.4.58k: what this set's load took off)
        -- (0.3.4) the rules as the server has them, to tell a later rename from a change of the rules
        d.savedRules = (not copy) and M.encodings(d.rules) or nil
        if copy then
            d.num, d.rev, d.id, d.flags, d.readonly = 0, nil, nil, 'o', false
            d.name = string.sub('Copy of ' .. d.name, 1, M.NAME_MAX)
            -- (0.4.73) and the Summoner settings it carries (M.smnset_draw puts them on the copy once it is saved)
            local carried = S.smnSet and S.smnSet.modes[num] or nil
            if carried ~= nil and M.smnset_any(carried) then
                d.smnWant = { avatar = carried.avatar, engage = carried.engage, between = carried.between }
            end
        end

        -- (0.4.58h, review) the set as read is newer than the list held: the list's entry takes its revision and id, so a
        -- list read before the change does not make M.reconcile_choice open it again at every members answer
        if M.plan_path() and not copy then
            for _, set in ipairs(S.sets) do
                if set.num == d.num then
                    set.rev, set.id = d.rev, d.id
                end
            end
        end

        local kept = S.draft ~= d and M.keep_unsaved() -- (beta polish: unsaved edits become the unsaved draft, never lost)
        S.draft, S.checks = d, {}
        say(copy and 'Copied into a new, unsaved Rule Set.' or ('Opened "' .. tostring(d.name) .. '" (Rule Set ' .. num .. ').'
            .. (kept and ' Your earlier unsaved changes are kept as the unsaved draft.' or '')
            .. (#opaque > 0 and (' Rule ' .. table.concat(opaque, ', ') .. ' uses options this editor cannot show: read-only.') or '')))
        M.sleep_note(sleepGone) -- (0.4.58i, 0.4.58k)
    end

    -- (0.3.4) a set that was opened before is shown at once, without asking the server again, while the server's list
    -- still names the same revision and id for it (the list is read again after every Save, Delete, Refresh and change
    -- of mate; a set changed elsewhere in between is still refused at Save by its revision, as before).
    S.setCache = S.setCache or {}
    local listed = nil
    for _, set in ipairs(S.sets) do
        if set.num == num then
            listed = set
        end
    end

    local hit = S.setCache[num]
    if hit and listed and listed.rev ~= nil and hit.hdr.rev == listed.rev and hit.hdr.id == listed.id then
        install(hit.hdr, hit.texts, hit.held)
        return
    end

    S.progress = 'Loading Rule Set ' .. num .. '...'
    fetch_set(num, function(hdr, texts, held)
        S.setCache[num] = { hdr = hdr, texts = texts, held = held }
        install(hdr, texts, held)
    end, function(why)
        S.progress = nil
        say('Could not load the Rule Set: ' .. why, false)
    end)
end
-- ---------------------------------------------------------------- (beta polish) opening and switching without losing edits
-- Unsaved edits are never thrown away: before another set or another mate replaces them, they become the "unsaved draft"
-- (also written to squad_draft.lua), which "Restore unsaved draft" brings back. Returns true when it kept something.
function M.keep_unsaved()
    local d = S.draft
    if d and d.dirty and not d.readonly and not d.uneditable then
        M.save_draft_file()
        S.restorable = d
        return true
    end

    return false
end

-- One click on a Rule Set: select AND open it. With unsaved edits of another set open, ask first (M.confirm_open).
function M.select_set(num)
    S.autoOpen, S.autoStock = nil, nil -- (0.4.58h: a set the player opens is never replaced by M.reconcile_choice)
    S.selectedSet = num
    local d = S.draft
    if d and d.num == num and not d.copy then
        return -- (already open)
    end

    if d and d.dirty and not d.readonly and not d.uneditable then
        S.confirmOpen = num
        return
    end

    S.confirmOpen = nil
    M.open_set(num, false)
    S.sel = 1
end

-- the answer to "unsaved changes": true = keep them as the unsaved draft and open the set, false = keep editing
function M.confirm_open(open)
    local num = S.confirmOpen
    S.confirmOpen = nil
    if num == nil or not open then
        return
    end

    M.keep_unsaved()
    M.open_set(num, false)
    S.sel = 1
end

-- Another squad mate: the editor shows that mate's assigned Rule Set (or nothing), never the previous mate's
function M.switch_mate(slot)
    if slot == S.mateSlot then
        return
    end

    local kept = M.keep_unsaved()
    S.mateSlot, S.selectedSet, S.draft, S.sel, S.checks, S.confirmOpen, S.confirmDelete, S.ws = slot, nil, nil, nil, {}, nil, nil, nil
    S.wp = nil -- The next mate may have a different job and different preferred skills.
    S.browse = nil -- (0.4.6) another mate: back to its own job's sets
    S.stockAuto = nil -- (0.4.23) the Stock set opens by itself once per mate picked
    local m = M.mate()
    if m and M.plan_path() then
        M.switch_mate_fast(m) -- (0.4.58e)
    elseif m then
        -- what this mate runs was read a while ago (it may have been changed in the Squads menu since): asked again,
        -- before its sets, and the bar says "Checking" until the answer is there
        if M.live_recheck(5) then
            M.live_read()
        end

        M.load_sets(m.job, function()
            m = M.mate() or m -- (the row of the answer above, when there was one)
            if m.chosen and m.chosen > 0 and S.draft == nil and S.mateSlot == m.slot then
                S.selectedSet = m.chosen
                M.open_set(m.chosen, false)
                S.sel = 1
            end
        end)
        M.load_catalog_for(m)
    end

    if kept then
        say('Your unsaved changes were kept as the unsaved draft ("Restore unsaved draft" brings them back).', 'warn')
    end
end

-- (0.4.58e, plans path; the owner: "gambit loading and changes tends to feel sluggish") another member: what the window
-- holds already is shown at once, and only what is missing or may have changed is asked, the player's part first.
--   at once: the job's set list as last read (S.listCache), the member's set as last read (S.setCache, while that list
--            names the same revision), its choices (S.catCache)
--   asked:   (0.4.58g) what the member runs FIRST, when the last read is older than 5 s (its choice can be changed in the
--            Squads menu, Plan > Members, or by "!squad ruleset" in chat); then a set or the choices not held; then the set
--            list again (quiet when one was shown).
-- (0.4.58g, review) The set shown at once is the member's choice as last read, marked "checking what <name> runs" until the
-- members answer is in. M.reconcile_choice then opens the set it really runs, unless the player has edits in the shown one
-- (the edits stay, and one line says which set runs and which is open) or opened another set on purpose.
function M.switch_mate_fast(m)
    local cached = S.listCache and S.listCache[m.job] or nil
    S.autoOpen = nil
    if M.live_recheck(5) then
        S.choiceCheck = m.slot
        M.live_read(false, function() M.reconcile_choice(m.slot, true) end)
    else
        S.choiceCheck = nil
    end

    if cached then
        S.sets = cached
        M.open_own(m.slot)
    end

    M.load_catalog_for(m)
    -- (0.4.58j) the set list of this job read less than M.LIST_FRESH s ago is not asked again (the window's own saves and
    -- deletes keep it up to date); older, it is read again as before (a set changed elsewhere is found then)
    S.listAt = S.listAt or {}
    if cached ~= nil and now() - (S.listAt[m.job] or -1000) < M.LIST_FRESH then
        M.reconcile_choice(m.slot)
        return
    end

    M.load_sets(m.job, function() M.reconcile_choice(m.slot) end, cached ~= nil)
end
M.LIST_FRESH = 30

-- (0.4.58g) the set a member runs, opened as "its set" (remembered as such: M.reconcile_choice may replace it, never a set
-- the player opened himself)
function M.open_own(slot)
    local cur = M.mate()
    if cur == nil or cur.slot ~= slot or S.mateSlot ~= slot or (cur.chosen or 0) <= 0 then
        return false
    end

    S.selectedSet = cur.chosen
    S.autoOpen = { slot = slot, num = cur.chosen }
    M.open_set(cur.chosen, false)
    S.sel = S.sel or 1
    return true
end

-- (0.4.58g) after the members answer (confirmed = true) or the set list: the set shown for the member is the one it runs
function M.reconcile_choice(slot, confirmed)
    if confirmed and S.choiceCheck == slot then
        S.choiceCheck = nil
    end

    local cur = M.mate()
    if cur == nil or cur.slot ~= slot or S.mateSlot ~= slot or S.choiceCheck == slot then
        return -- (another member now, or what it runs is still being read)
    end

    local want = cur.chosen or 0
    local d = S.draft
    if d == nil then
        if want > 0 then
            M.open_own(slot)
        end

        return
    end

    -- (0.4.58h, review) a Stock view counts as the member's own only when the window opened it by itself (S.autoStock), never
    -- when the player clicked its row
    local auto = (d.stockView and S.autoStock ~= nil and S.autoStock.slot == slot and S.autoStock.d == d)
        or (not d.stockView and S.autoOpen ~= nil and S.autoOpen.slot == slot and d.num == S.autoOpen.num and not d.copy)
    if not auto then
        return -- (the player opened this set himself)
    end

    local shown = d.stockView and 0 or (d.num or 0)
    local listed = nil
    for _, set in ipairs(S.sets) do
        if set.num == want then
            listed = set
        end
    end

    if want > 0 and shown == want then
        if not d.dirty and listed ~= nil and listed.rev ~= nil and listed.rev ~= d.rev then
            M.open_own(slot) -- (changed on the server since it was read: read again)
        end

        return
    end

    if (want <= 0 and d.stockView) or shown == want then
        return
    end

    if d.dirty then
        say(string.format('%s runs %s now. The set open here is "%s", with your unsaved changes: Save keeps them in it; '
            .. 'pick %s in the list to edit what %s runs.', cur.name, want > 0 and ('"' .. M.set_label(want) .. '"') or 'its automatic gambit',
            tostring(d.name), want > 0 and ('"' .. M.set_label(want) .. '"') or 'the Stock set', cur.name), 'warn')
        S.autoOpen = nil
        return
    end

    if want > 0 then
        M.open_own(slot)
    else
        S.draft, S.selectedSet, S.autoOpen, S.stockAuto, S.autoStock = nil, nil, nil, nil, nil -- (it runs no set of its own: the Stock set opens)
    end
end

-- (0.3.4) "/gambits show <slot>": the window on that squad mate. With the squad known it is the same as picking the
-- mate in the list (unsaved edits are kept as the unsaved draft); before the first answer it is remembered.
-- (0.4.59) name: who it is ("/gambits show <slot> <Name>", the Squads menu says it). A member the window does not know (a bot
-- that joined, a mate made since the list was read) is asked for: the window goes to it when the list comes, also when it is
-- open on somebody else, and says so when the list does not have it, instead of showing another member without a word.
function M.want_mate(slot, name)
    slot = tonumber(slot)
    if slot == nil then
        return false
    end

    S.wantSlot, S.wantName = slot, name
    for _, m in ipairs(S.mates) do
        if m.slot == slot then
            M.land_wanted()
            return true
        end
    end

    -- (with no list yet the first read of the window brings it: M.load_mates lands there)
    if S.server and S.liveAt ~= nil then
        M.read_mates(M.land_wanted, function(why)
            S.wantSlot, S.wantName = nil, nil
            say('Could not load your squad: ' .. why, false)
        end)
    end

    return true
end

-- (0.4.59) the member list is here: the window goes to the member asked for, or says that it is not in the list
function M.land_wanted()
    local want, name = S.wantSlot, S.wantName
    if want == nil then
        return
    end

    S.wantSlot, S.wantName = nil, nil
    for _, m in ipairs(S.mates) do
        if m.slot == want then
            M.switch_mate(want)
            return
        end
    end

    local cur = M.mate()
    say(string.format('%s\'s Gambits cannot be shown: %s.%s', name or 'That member', want > 99
        and 'a bot player is listed only while it is in your party or alliance' or 'it is not in your squad',
        cur and string.format(' This is %s.', M.kind_of(cur) == 'me' and 'you' or cur.name) or ''), 'warn')
end

function M.new_set(job)
    M.keep_unsaved() -- (beta polish: earlier unsaved edits become the unsaved draft, never lost)
    S.draft = { num = 0, rev = nil, job = job, name = 'New ' .. job .. ' set', flags = 'o', dirty = true,
                rules = { { on = true, target = 'PARTY', cond = 'HPP_LT', arg = '50', kind = 'family', name = 'CURE' } } }
    S.checks = {}
    say('New Rule Set (not saved yet).')
end

-- ---------------------------------------------------------------- starter templates (Gambits WAR/PLD/RDM batch)
-- Small examples to learn the editor with: mainly the main job's own low-level abilities and spells, a few rules each.
-- One agreed exception: Basic Paladin's Provoke needs /WAR (without it that one rule is left out when the PLD is called). A template only fills a NEW, unsaved Rule Set in the editor: nothing is saved, assigned or applied, no saved
-- set is changed and the built-in job rules stay as they are. Assigned to a mate, a Rule Set replaces that mate's usual
-- job-action rules while it is assigned ("Use job rules" goes back to them).
M.TEMPLATES = {
    WAR = { {
        name = 'Basic Warrior',
        about = 'Provoke when the enemy attacks someone else and there is no tank (level 5); Defender while the WAR has the '
            .. 'enemy\'s attention (level 25), Berserk while it does not (level 15). Defender and Berserk cancel each other, so '
            .. 'the WAR switches only when the enemy\'s attention moves, and their recasts (3 and 5 minutes) keep it slow.',
        rules = {
            { on = true, target = 'TARGET', cond = 'NOT_HAS_TOP_ENMITY', cond2 = 'NOT_PT_HAS_TANK', kind = 'ja', name = 'PROVOKE' },
            { on = true, target = 'SELF', cond = 'HAS_TOP_ENMITY', cond2 = 'NOT_STATUS', arg2 = 'DEFENDER', kind = 'ja', name = 'DEFENDER' },
            { on = true, target = 'SELF', cond = 'NOT_HAS_TOP_ENMITY', cond2 = 'NOT_STATUS', arg2 = 'BERSERK', kind = 'ja', name = 'BERSERK' },
        },
    } },
    PLD = { {
        name = 'Basic Paladin',
        about = 'Shield Bash an enemy that is casting (level 15, needs a shield); Sentinel when HP is low (30); Cure the party '
            .. 'member with the lowest HP below 60 % (5, the PLD included); Provoke (only with /WAR) and Flash (37) when the '
            .. 'enemy attacks someone else; Cure itself below 75 %. Rules the PLD cannot use yet (no /WAR, too low) are left '
            .. 'out when it is called; the others still work.',
        rules = {
            { on = true, target = 'TARGET', cond = 'CASTING_MA', kind = 'ja', name = 'SHIELD_BASH' },
            { on = true, target = 'SELF', cond = 'HPP_LT', arg = '40', cond2 = 'NOT_STATUS', arg2 = 'SENTINEL', kind = 'ja', name = 'SENTINEL' },
            { on = true, target = 'PARTY_LOWEST_HPP', cond = 'HPP_LT', arg = '60', kind = 'family', name = 'CURE' },
            { on = true, target = 'TARGET', cond = 'NOT_HAS_TOP_ENMITY', kind = 'ja', name = 'PROVOKE' },
            { on = true, target = 'TARGET', cond = 'NOT_HAS_TOP_ENMITY', kind = 'spell', name = 'FLASH' },
            { on = true, target = 'SELF', cond = 'HPP_LT', arg = '75', kind = 'family', name = 'CURE' },
        },
    } },
    WHM = { {
        name = 'Basic White Mage',
        about = 'Cure the party member with the lowest HP: the best Cure below 50 %, plain Cure (cheap) below 70 % (level 1); '
            .. 'Poisona a poisoned party member (6); Protect a party member without it (7, the best Protect it knows).',
        rules = {
            { on = true, target = 'PARTY_LOWEST_HPP', cond = 'HPP_LT', arg = '50', kind = 'family', name = 'CURE' },
            { on = true, target = 'PARTY_LOWEST_HPP', cond = 'HPP_LT', arg = '70', kind = 'spell', name = 'CURE' },
            { on = true, target = 'PARTY', cond = 'STATUS', arg = 'POISON', kind = 'spell', name = 'POISONA' },
            { on = true, target = 'PARTY', cond = 'NOT_STATUS', arg = 'PROTECT', kind = 'family', name = 'PROTECT' },
        },
    } },
    RDM = { {
        name = 'Basic Red Mage',
        about = 'Cure the party member with the lowest HP when below half (level 3), Dia on an enemy without it (level 1), '
            .. 'Paralyze on an enemy without it, then wait 30 s (level 6).',
        rules = {
            { on = true, target = 'PARTY_LOWEST_HPP', cond = 'HPP_LT', arg = '50', kind = 'family', name = 'CURE' },
            { on = true, target = 'TARGET', cond = 'NOT_STATUS', arg = 'DIA', kind = 'family', name = 'DIA' },
            { on = true, target = 'TARGET', cond = 'NOT_STATUS', arg = 'PARALYSIS', kind = 'family', name = 'PARALYZE', retry = '30' },
        },
    } },

    -- ------------------------------------------------------------ (job expansion 2026-11-21) the other jobs
    -- Levels from sql/abilities.sql and sql/spell_list.sql (v0.1.55); test_gambits_jobexp.lua checks every name and level
    -- against the server's tables. Rules a mate cannot use yet (level, sub job, expansion switched off) are left out by
    -- the server when it is called; the others still work.
    MNK = { {
        name = 'Basic Monk',
        about = 'Chakra when HP is below 40 % (level 35); Dodge while the MNK has the enemy\'s attention (15); Focus when it '
            .. 'is not on (25); Boost while it has not got the enemy\'s attention, at most every 30 s (5).',
        rules = {
            { on = true, target = 'SELF', cond = 'HPP_LT', arg = '40', kind = 'ja', name = 'CHAKRA' },
            { on = true, target = 'SELF', cond = 'HAS_TOP_ENMITY', cond2 = 'NOT_STATUS', arg2 = 'DODGE', kind = 'ja', name = 'DODGE' },
            { on = true, target = 'SELF', cond = 'NOT_STATUS', arg = 'FOCUS', kind = 'ja', name = 'FOCUS' },
            { on = true, target = 'SELF', cond = 'NOT_HAS_TOP_ENMITY', cond2 = 'NOT_STATUS', arg2 = 'BOOST', kind = 'ja', name = 'BOOST',
              retry = '30' },
        },
    } },
    BLM = { {
        name = 'Basic Black Mage',
        about = 'Magic burst: when a skillchain opens a burst window, the best spell that fits it (element, the enemy\'s '
            .. 'resistance, MP, recast, a cast that ends in time). Aspir the enemy when MP is below 30 % (level 25); Bio an '
            .. 'enemy without it (10, every 60 s at most); else nuke with the element the enemy is weakest to while MP is at '
            .. 'least 50 % and the BLM does not have the enemy\'s attention.',
        rules = {
            { on = true, target = 'TARGET', cond = 'MB_AVAILABLE', kind = 'burst' },
            { on = true, target = 'TARGET', cond = 'MPP_LT', arg = '30', of1 = 'SELF', kind = 'spell', name = 'ASPIR' },
            { on = true, target = 'TARGET', cond = 'NOT_STATUS', arg = 'BIO', kind = 'family', name = 'BIO', retry = '60' },
            { on = true, target = 'TARGET', cond = 'MPP_GTE', arg = '50', of1 = 'SELF', cond2 = 'NOT_HAS_TOP_ENMITY', of2 = 'SELF', kind = 'nuke' },
        },
    } },
    THF = { {
        name = 'Basic Thief',
        about = 'Sneak Attack (level 15) and Trick Attack (30) whenever they are ready: the squad moves the THF behind the '
            .. 'enemy (Sneak Attack) or behind the tank (Trick Attack) first, and gives up after 8 s (then waits 10 s). Steal '
            .. 'from the enemy (5). The weapon skill does not wait for them.',
        rules = {
            { on = true, target = 'SELF', cond = 'NOT_STATUS', arg = 'SNEAK_ATTACK', kind = 'ja', name = 'SNEAK_ATTACK' },
            { on = true, target = 'SELF', cond = 'NOT_STATUS', arg = 'TRICK_ATTACK', kind = 'ja', name = 'TRICK_ATTACK' },
            { on = true, target = 'TARGET', cond = 'ALWAYS', kind = 'ja', name = 'STEAL' },
        },
    }, {
        name = 'Thief SATA Weapon Skill',
        about = 'Sneak Attack (level 15) and Trick Attack (30) once the THF has 1000 TP, for the weapon skill: the weapon '
            .. 'skill waits up to 8 s for the THF to get into place (never at 3000 TP, never while it has the enemy\'s '
            .. 'attention, never when it could close a skillchain). Steal from the enemy (5).',
        rules = {
            { on = true, target = 'SELF', cond = 'TP_GTE', arg = '1000', cond2 = 'NOT_STATUS', arg2 = 'SNEAK_ATTACK', kind = 'ja',
              name = 'SNEAK_ATTACK' },
            { on = true, target = 'SELF', cond = 'TP_GTE', arg = '1000', cond2 = 'NOT_STATUS', arg2 = 'TRICK_ATTACK', kind = 'ja',
              name = 'TRICK_ATTACK' },
            { on = true, target = 'TARGET', cond = 'ALWAYS', kind = 'ja', name = 'STEAL' },
        },
    } },
    DRK = { {
        name = 'Basic Dark Knight',
        about = 'Stun an enemy that is casting (level 37, Rise of the Zilart); Drain the enemy when HP is below 50 % (10) '
            .. 'and Aspir it when MP is below 30 % (20) - checked on the DRK, cast on the enemy; Last Resort while the DRK '
            .. 'does not have the enemy\'s attention (15); Bio an enemy without it (15, every 60 s at most).',
        rules = {
            { on = true, target = 'TARGET', cond = 'CASTING_MA', kind = 'spell', name = 'STUN' },
            { on = true, target = 'TARGET', cond = 'HPP_LT', arg = '50', of1 = 'SELF', kind = 'spell', name = 'DRAIN' },
            { on = true, target = 'TARGET', cond = 'MPP_LT', arg = '30', of1 = 'SELF', kind = 'spell', name = 'ASPIR' },
            { on = true, target = 'SELF', cond = 'NOT_HAS_TOP_ENMITY', cond2 = 'NOT_STATUS', arg2 = 'LAST_RESORT', kind = 'ja',
              name = 'LAST_RESORT' },
            { on = true, target = 'TARGET', cond = 'NOT_STATUS', arg = 'BIO', kind = 'family', name = 'BIO', retry = '60' },
        },
    } },
    BST = { {
        name = 'Basic Beastmaster',
        about = 'The jug pet is the squad\'s: called by level, it fights what the BST fights and is tended below 50 % HP. '
            .. 'These rules are for the BST itself and depend on its sub job: Cure itself below 50 % (/WHM or /RDM), '
            .. 'Berserk while it does not have the enemy\'s attention (/WAR 15). Without such a sub job they are left out.',
        rules = {
            { on = true, target = 'SELF', cond = 'HPP_LT', arg = '50', kind = 'family', name = 'CURE' },
            { on = true, target = 'SELF', cond = 'NOT_HAS_TOP_ENMITY', cond2 = 'NOT_STATUS', arg2 = 'BERSERK', kind = 'ja', name = 'BERSERK' },
        },
    } },
    BRD = { {
        name = 'Basic Bard',
        about = 'Songs by party role (each song reaches only that role; Party roles, below, decides who is what): '
            .. 'Valor Minuet (level 3) and March (29) for the melee but not the tank, Mage\'s Ballad (25) for the mages who '
            .. 'are not melee, Knight\'s Minne (1) for the tank. Elegy (39) on an enemy without it, Foe Requiem (7) every '
            .. '60 s at most. A Bard gives at most two songs to one member, so no one is given more: a Paladin (Tank and '
            .. 'Melee on Auto) gets Minne, a Blue Mage (Melee and Mage) Minuet and March.',
        rules = {
            -- (0.3.3) Exclude Tank / Exclude Melee: no member is given more songs than its two slots (no recast loop)
            { on = true, target = 'MELEE', rolesOut = 'TANK', cond = 'NOT_STATUS', arg = 'MINUET', kind = 'family', name = 'VALOR_MINUET' },
            { on = true, target = 'MELEE', rolesOut = 'TANK', cond = 'NOT_STATUS', arg = 'MARCH', kind = 'family', name = 'MARCH' },
            { on = true, target = 'CASTER', rolesOut = 'MELEE', cond = 'NOT_STATUS', arg = 'BALLAD', kind = 'family', name = 'MAGES_BALLAD' },
            { on = true, target = 'TANK', cond = 'NOT_STATUS', arg = 'MINNE', kind = 'family', name = 'KNIGHTS_MINNE' },
            { on = true, target = 'TARGET', cond = 'NOT_STATUS', arg = 'ELEGY', kind = 'family', name = 'ELEGY' },
            { on = true, target = 'TARGET', cond = 'NOT_STATUS', arg = 'REQUIEM', kind = 'family', name = 'FOE_REQUIEM', retry = '60' },
        },
    } },
    RNG = { {
        name = 'Basic Ranger',
        about = 'Sharpshot (level 1) and Barrage (30) while the RNG does not have the enemy\'s attention, then ranged attacks. '
            .. 'A Rule Set replaces the squad\'s automatic ranged attacks, so the ranged attack rule must stay in it.',
        rules = {
            { on = true, target = 'SELF', cond = 'NOT_HAS_TOP_ENMITY', cond2 = 'NOT_STATUS', arg2 = 'SHARPSHOT', kind = 'ja', name = 'SHARPSHOT' },
            { on = true, target = 'SELF', cond = 'NOT_HAS_TOP_ENMITY', cond2 = 'NOT_STATUS', arg2 = 'BARRAGE', kind = 'ja', name = 'BARRAGE' },
            { on = true, target = 'TARGET', cond = 'ALWAYS', kind = 'ranged' },
        },
    } },
    SAM = { {
        name = 'Basic Samurai',
        about = 'Hasso while the SAM does not have the enemy\'s attention (level 25), Seigan and Third Eye while it has '
            .. '(35 and 15); Meditate below 1000 TP (30) for the next weapon skill (the squad\'s weapon skill settings decide '
            .. 'which one). Hasso and Seigan cancel each other.',
        rules = {
            { on = true, target = 'SELF', cond = 'NOT_HAS_TOP_ENMITY', cond2 = 'NOT_STATUS', arg2 = 'HASSO', kind = 'ja', name = 'HASSO' },
            { on = true, target = 'SELF', cond = 'HAS_TOP_ENMITY', cond2 = 'NOT_STATUS', arg2 = 'SEIGAN', kind = 'ja', name = 'SEIGAN' },
            { on = true, target = 'SELF', cond = 'HAS_TOP_ENMITY', cond2 = 'NOT_STATUS', arg2 = 'THIRD_EYE', kind = 'ja', name = 'THIRD_EYE' },
            { on = true, target = 'SELF', cond = 'TP_LT', arg = '1000', kind = 'ja', name = 'MEDITATE' },
        },
    } },
    NIN = { {
        name = 'Basic Ninja',
        about = 'Utsusemi: Ni (level 37) when fewer than 2 shadows are left, Ichi (12) when none are left. Kurayami (19) '
            .. 'and Hojo (23) on an enemy without Blind or Slow, every 60 s at most. Provoke (with /WAR) is switched off: '
            .. 'switch it on when this NIN tanks.',
        rules = {
            { on = true, target = 'SELF', cond = 'MOD_LT', arg = 'UTSUSEMI.2', kind = 'spell', name = 'UTSUSEMI_NI' },
            { on = true, target = 'SELF', cond = 'MOD_LT', arg = 'UTSUSEMI.1', kind = 'spell', name = 'UTSUSEMI_ICHI' },
            { on = false, target = 'TARGET', cond = 'NOT_HAS_TOP_ENMITY', kind = 'ja', name = 'PROVOKE' },
            { on = true, target = 'TARGET', cond = 'NOT_STATUS', arg = 'BLINDNESS', kind = 'spell', name = 'KURAYAMI_ICHI', retry = '60' },
            { on = true, target = 'TARGET', cond = 'NOT_STATUS', arg = 'SLOW', kind = 'spell', name = 'HOJO_ICHI', retry = '60' },
        },
    } },
    DRG = { {
        name = 'Basic Dragoon',
        about = 'High Jump while the DRG has the enemy\'s attention (level 35, it sheds some), Jump (10) and High Jump '
            .. 'below 1000 TP for TP - checked on the DRG, used on the enemy. The wyvern is the squad\'s: Spirit Link (25) '
            .. 'gives it HP when it is badly hurt, unless this Rule Set uses Spirit Link itself.',
        rules = {
            { on = true, target = 'TARGET', cond = 'HAS_TOP_ENMITY', of1 = 'SELF', kind = 'ja', name = 'HIGH_JUMP' },
            { on = true, target = 'TARGET', cond = 'TP_LT', arg = '1000', of1 = 'SELF', kind = 'ja', name = 'JUMP' },
            { on = true, target = 'TARGET', cond = 'TP_LT', arg = '1000', of1 = 'SELF', kind = 'ja', name = 'HIGH_JUMP' },
        },
    } },
    BLU = { {
        name = 'Basic Blue Mage',
        about = 'Healing Breeze below 40 % HP (level 16), Pollen below 60 % (1); Cocoon (8), Metallic Body (8) and '
            .. 'Refueling (48) when they are not on; Head Butt an enemy that is casting (12). The squad\'s blue magic rules '
            .. 'decide which spells a BLU has.',
        rules = {
            { on = true, target = 'SELF', cond = 'HPP_LT', arg = '40', kind = 'spell', name = 'HEALING_BREEZE' },
            { on = true, target = 'SELF', cond = 'HPP_LT', arg = '60', kind = 'spell', name = 'POLLEN' },
            { on = true, target = 'TARGET', cond = 'CASTING_MA', kind = 'spell', name = 'HEAD_BUTT' },
            { on = true, target = 'SELF', cond = 'NOT_STATUS', arg = 'DEFENSE_BOOST', kind = 'spell', name = 'COCOON' },
            { on = true, target = 'SELF', cond = 'NOT_STATUS', arg = 'STONESKIN', kind = 'spell', name = 'METALLIC_BODY' },
            { on = true, target = 'SELF', cond = 'NOT_STATUS', arg = 'HASTE', kind = 'spell', name = 'REFUELING' },
        },
    } },
    COR = { {
        -- (0.4.5) with the server's roll conditions and rolls for party roles (cap cor1)
        name = 'Basic Corsair',
        needsCap = 'cor1',
        about = 'Double-Up like a player: again on the roll\'s unlucky number, and again while the roll is below 7 (1-6: '
            .. 'at most a 1 in 6 bust), so it stops on 7 or more. Chaos Roll (level 14, attack) for the melee members only, '
            .. 'Hunter\'s Roll (11, accuracy) for everyone, then ranged attacks. Double-Up comes first: a new roll would end '
            .. 'the chance to Double-Up the last one. A Rule Set replaces the squad\'s automatic ranged attacks, so the ranged '
            .. 'attack rule must stay in it.',
        rules = {
            { on = true, target = 'SELF', cond = 'ROLL_UNLUCKY', kind = 'ja', name = 'DOUBLE_UP' },
            { on = true, target = 'SELF', cond = 'ROLL_BELOW', arg = '7', kind = 'ja', name = 'DOUBLE_UP' },
            { on = true, target = 'MELEE', cond = 'NOT_STATUS', arg = 'CHAOS_ROLL', kind = 'ja', name = 'CHAOS_ROLL' },
            { on = true, target = 'SELF', cond = 'NOT_STATUS', arg = 'HUNTERS_ROLL', kind = 'ja', name = 'HUNTERS_ROLL' },
            { on = true, target = 'TARGET', cond = 'ALWAYS', kind = 'ranged' },
        },
    }, {
        -- (an older server: no roll conditions)
        name = 'Basic Corsair',
        withoutCap = 'cor1',
        about = 'Two rolls for the party: Chaos Roll (level 14, attack) and Hunter\'s Roll (11, accuracy) when they are not '
            .. 'on, then ranged attacks. Double-Up is not used. A Rule Set replaces the squad\'s automatic ranged attacks, so '
            .. 'the ranged attack rule must stay in it.',
        rules = {
            { on = true, target = 'SELF', cond = 'NOT_STATUS', arg = 'CHAOS_ROLL', kind = 'ja', name = 'CHAOS_ROLL' },
            { on = true, target = 'SELF', cond = 'NOT_STATUS', arg = 'HUNTERS_ROLL', kind = 'ja', name = 'HUNTERS_ROLL' },
            { on = true, target = 'TARGET', cond = 'ALWAYS', kind = 'ranged' },
        },
    } },
    -- (0.4.3, 2026-11-30) Blood Pacts are Rule Set actions now (server cap pact1): the Summoner gets a template like every job
    SMN = { {
        name = 'Basic Summoner',
        needsCap = 'pact1',
        about = 'Garuda for support. Rule 1: Hastega on you when you lack Haste (level 48). Rule 2: Claw on the enemy while '
            .. 'the Summoner has at least 60 % MP, so MP is kept for support. The mate summons and switches to Garuda for these '
            .. 'pacts itself (summon, pact and upkeep paid with MP, the Blood Pact timer respected) and keeps acting while the '
            .. 'avatar works. With Blood Pact rules in its set, the Summoner section\'s pact rules and the automatic Rage / Ward '
            .. 'choice are not used; its avatar settings still are.',
        rules = {
            { on = true, target = 'MASTER', cond = 'NOT_STATUS', arg = 'HASTE', kind = 'pact', name = 'HASTEGA' },
            { on = true, target = 'TARGET', cond = 'MPP_GTE', arg = '60', of1 = 'SELF', kind = 'pact', name = 'CLAW' },
        },
    } },
}
-- (0.4.3) The Summoner template needs a server with Blood Pact rules (needsCap). PUP has no Basic template; its Stock one
-- is below.

-- ---------------------------------------------------------------- (2026-12-06, r65) the Stock starters
-- One "Stock <job>" starter per job: the squad's standard rules for the job as a Rule Set, as the owner reviewed them on DEV
-- (report squad-stock-rules-as-gambits-2026-12-06, section 9). They replace the Basic starters (owner: "only Stock"); since
-- 2026-12-08 every job a squad mate can have (1-18) has one, so the Basic list is no longer offered as a starter. Rows for a sub job come last ("/NIN: Utsusemi"): a Rule Set
-- replaces the sub job's built-in rules too, and a row the mate cannot use (another sub job, its level) is left out when
-- it is called. An MP check on a rule aimed at the enemy reads the mate's own MP (of = SELF).
local STOCK_NOTE = ' (Stock: the squad\'s standard rules for the job as a Rule Set. Rows for a sub job the mate does not have, '
    .. 'or a level it has not reached, are left out when it is called.)'
local function utsusemi() return { on = true, target = 'SELF', cond = 'NOT_STATUS', arg = 'COPY_IMAGE', kind = 'family', name = 'UTSUSEMI' } end
local function selfJa(name, effect) return { on = true, target = 'SELF', cond = 'NOT_STATUS', arg = effect or name, kind = 'ja', name = name } end
local function meditate() return { on = true, target = 'SELF', cond = 'TP_LT', arg = '1000', kind = 'ja', name = 'MEDITATE' } end
local function provokeRows()
    return { on = true, target = 'TARGET', cond = 'NOT_HAS_TOP_ENMITY', cond2 = 'NOT_PT_HAS_TANK', kind = 'ja', name = 'PROVOKE' },
        { on = true, target = 'TARGET', cond = 'NOT_HAS_TOP_ENMITY', cond2 = 'IN_ROLE_TANK', of2 = 'SELF', kind = 'ja', name = 'PROVOKE' }
end
local function blu(name, wait, on, off)
    local r = { on = true, target = 'TARGET', cond = 'MPP_GTE', arg = '30', of1 = 'SELF', kind = 'spell', name = name, retry = wait, level = on }
    if off then
        r.cond2, r.arg2, r.of2 = 'LVL_LT', off, 'SELF'
    end

    return r
end

M.STOCK_TEMPLATES = {
    WAR = { name = 'Stock Warrior',
        about = 'Provoke when the WAR does not have the enemy\'s attention and there is no tank, or it is the tank itself '
            .. '(level 5); Berserk (15), Warcry (35) and Aggressor (45) whenever they are not on. /NIN: Utsusemi.' .. STOCK_NOTE,
        rules = (function()
            local p1, p2 = provokeRows()
            return { p1, p2, selfJa('BERSERK'), selfJa('WARCRY'), selfJa('AGGRESSOR'), utsusemi() }
        end)() },
    MNK = { name = 'Stock Monk',
        about = 'Boost when it is not on (level 5), Dodge (15) and Focus (25) on every recast, Chakra below 50 % HP (35), '
            .. 'Counterstance while the MNK has the enemy\'s attention (45). /WAR: Berserk, Warcry. /NIN: Utsusemi.' .. STOCK_NOTE,
        rules = {
            selfJa('BOOST'),
            { on = true, target = 'SELF', cond = 'ALWAYS', kind = 'ja', name = 'DODGE' },
            { on = true, target = 'SELF', cond = 'ALWAYS', kind = 'ja', name = 'FOCUS' },
            { on = true, target = 'SELF', cond = 'HPP_LT', arg = '50', kind = 'ja', name = 'CHAKRA' },
            { on = true, target = 'SELF', cond = 'HAS_TOP_ENMITY', kind = 'ja', name = 'COUNTERSTANCE' },
            selfJa('BERSERK'), selfJa('WARCRY'), utsusemi(),
        } },
    WHM = { name = 'Stock White Mage',
        about = 'Best Cure below 25 % HP, Cure a member asleep (Sleep, Sleep II or Lullaby), best Cure below 75 %; Raise a '
            .. 'fallen party member after the fight (level 25); Protectra and Shellra out of combat; Poisona, Paralyna, Blindna, Silena, Stona, Cursna and Erase; Haste (40) for the melee and the tank while the WHM has 50 % MP; Dia while it has '
            .. '40 % MP (every 60 s).' .. STOCK_NOTE,
        rules = {
            { on = true, target = 'PARTY', cond = 'HPP_LT', arg = '25', kind = 'family', name = 'CURE' },
            { on = true, target = 'PARTY', cond = 'STATUS', arg = 'SLEEP_I', cond2 = 'STATUS', arg2 = 'SLEEP_II', or2 = true,
              cond3 = 'STATUS', arg3 = 'LULLABY', or3 = true, kind = 'spell', name = 'CURE' },
            { on = true, target = 'PARTY', cond = 'HPP_LT', arg = '75', kind = 'family', name = 'CURE' },
            { on = true, target = 'PARTY_FALLEN', cond = 'OUT_OF_COMBAT', kind = 'family', name = 'RAISE', wake = true }, -- (0.4.38, the owner)
            { on = true, target = 'PARTY', cond = 'NOT_STATUS', arg = 'PROTECT', cond2 = 'OUT_OF_COMBAT', kind = 'family', name = 'PROTECTRA' },
            { on = true, target = 'PARTY', cond = 'NOT_STATUS', arg = 'SHELL', cond2 = 'OUT_OF_COMBAT', kind = 'family', name = 'SHELLRA' },
            { on = true, target = 'PARTY', cond = 'STATUS', arg = 'POISON', kind = 'spell', name = 'POISONA' },
            { on = true, target = 'PARTY', cond = 'STATUS', arg = 'PARALYSIS', kind = 'spell', name = 'PARALYNA' },
            { on = true, target = 'PARTY', cond = 'STATUS', arg = 'BLINDNESS', kind = 'spell', name = 'BLINDNA' },
            { on = true, target = 'PARTY', cond = 'STATUS', arg = 'SILENCE', kind = 'spell', name = 'SILENA' },
            { on = true, target = 'PARTY', cond = 'STATUS', arg = 'PETRIFICATION', kind = 'spell', name = 'STONA' },
            { on = true, target = 'PARTY', cond = 'STATUS', arg = 'CURSE_I', kind = 'spell', name = 'CURSNA' },
            { on = true, target = 'SELF', cond = 'ERASABLE', kind = 'spell', name = 'ERASE' },
            { on = true, target = 'PARTY', cond = 'ERASABLE', kind = 'spell', name = 'ERASE' },
            -- (below every Cure, and with MP to spare for them)
            { on = true, target = 'MELEE', rolesIn = 'TANK', cond = 'NOT_STATUS', arg = 'HASTE', cond2 = 'MPP_GTE', arg2 = '50', of2 = 'SELF',
              kind = 'family', name = 'HASTE' },
            { on = true, target = 'TARGET', cond = 'MPP_GTE', arg = '40', of1 = 'SELF', cond2 = 'NOT_STATUS', arg2 = 'DIA', kind = 'family',
              name = 'DIA', retry = '60' },
        } },
    BLM = { name = 'Stock Black Mage',
        about = 'Elemental Seal when a burst window opens (level 15); magic burst; else the nuke the enemy is weakest to, '
            .. 'every 12 s at most. /WHM: Cure itself below 50 %.' .. STOCK_NOTE,
        rules = {
            { on = true, target = 'SELF', cond = 'MB_AVAILABLE', of1 = 'ENEMY', kind = 'ja', name = 'ELEMENTAL_SEAL' }, -- (0.4.29) of1: it read the mate's own skillchain, never there
            { on = true, target = 'TARGET', cond = 'MB_AVAILABLE', kind = 'burst' },
            { on = true, target = 'TARGET', cond = 'ALWAYS', kind = 'nuke', retry = '12' },
            { on = true, target = 'SELF', cond = 'HPP_LT', arg = '50', kind = 'family', name = 'CURE' },
        } },
    RDM = { name = 'Stock Red Mage',
        about = 'Convert below 25 % MP (level 40); Cure below 50 %; Raise a fallen party member after the fight (38); Silence (18) on an enemy that casts, Dispel (32) '
            .. 'when the enemy has a buff it can remove; Dia (every 15 s); Haste for the melee and the tank, Refresh '
            .. 'for the mages, the tank and the healers; Phalanx; the Enspell for the enemy\'s weakness; Slow and Paralyze (60 s); Protect '
            .. 'and Shell for the party; burst with 30 % MP, and the nuke the enemy is weakest to with 50 % MP (every 30 s).' .. STOCK_NOTE,
        rules = {
            { on = true, target = 'SELF', cond = 'MPP_LT', arg = '25', kind = 'ja', name = 'CONVERT' },
            { on = true, target = 'PARTY', cond = 'HPP_LT', arg = '50', kind = 'family', name = 'CURE' },
            { on = true, target = 'PARTY_FALLEN', cond = 'OUT_OF_COMBAT', kind = 'family', name = 'RAISE', wake = true }, -- (0.4.38, the owner)
            { on = true, target = 'TARGET', cond = 'CASTING_MA', cond2 = 'NOT_STATUS', arg2 = 'SILENCE', cond3 = 'NOT_IMMUNE_TO', arg3 = 'SILENCE',
              of3 = 'ENEMY', kind = 'spell', name = 'SILENCE', retry = '10' },
            { on = true, target = 'TARGET', cond = 'DISPELLABLE', cond2 = 'NOT_IMMUNE_TO', arg2 = 'DISPEL', of2 = 'ENEMY', kind = 'spell',
              name = 'DISPEL', retry = '10' },
            { on = true, target = 'TARGET', cond = 'NOT_STATUS', arg = 'DIA', kind = 'family', name = 'DIA', retry = '15' },
            { on = true, target = 'MELEE', rolesIn = 'TANK', cond = 'NOT_STATUS', arg = 'HASTE', kind = 'family', name = 'HASTE' },
            { on = true, target = 'CASTER', rolesIn = 'TANK.HEALER', cond = 'NOT_STATUS', arg = 'REFRESH', kind = 'spell', name = 'REFRESH' },
            { on = true, target = 'SELF', cond = 'NOT_STATUS', arg = 'PHALANX', kind = 'family', name = 'PHALANX' },
            { on = true, target = 'SELF', cond = 'ALWAYS', kind = 'enweak' },
            { on = true, target = 'TARGET', cond = 'NOT_STATUS', arg = 'SLOW', cond2 = 'NOT_IMMUNE_TO', arg2 = 'SLOW',
              kind = 'family', name = 'SLOW', retry = '60' },
            { on = true, target = 'TARGET', cond = 'NOT_STATUS', arg = 'PARALYSIS', cond2 = 'NOT_IMMUNE_TO', arg2 = 'PARALYZE',
              kind = 'family', name = 'PARALYZE', retry = '60' },
            { on = true, target = 'PARTY', cond = 'NOT_STATUS', arg = 'PROTECT', kind = 'family', name = 'PROTECT' },
            { on = true, target = 'PARTY', cond = 'NOT_STATUS', arg = 'SHELL', kind = 'family', name = 'SHELL' },
            { on = true, target = 'TARGET', cond = 'MPP_GTE', arg = '30', of1 = 'SELF', cond2 = 'MB_AVAILABLE', kind = 'burst' },
            { on = true, target = 'TARGET', cond = 'MPP_GTE', arg = '50', of1 = 'SELF', kind = 'nuke', retry = '30' },
        } },
    PLD = { name = 'Stock Paladin',
        about = 'Holy Circle against the undead (level 5); Sentinel below 40 % HP (30); /WAR: Provoke when it does not have the '
            .. 'enemy\'s attention; Shield Bash on an enemy that casts (15); Flash on an enemy without it; Cure a party member '
            .. 'below 75 %. /NIN: Utsusemi.' .. STOCK_NOTE,
        rules = {
            { on = true, target = 'SELF', cond = 'ENEMY_ECOSYSTEM', arg = 'UNDEAD', cond2 = 'NOT_STATUS', arg2 = 'HOLY_CIRCLE', kind = 'ja',
              name = 'HOLY_CIRCLE' },
            { on = true, target = 'SELF', cond = 'HPP_LT', arg = '40', cond2 = 'NOT_STATUS', arg2 = 'SENTINEL', kind = 'ja', name = 'SENTINEL' },
            { on = true, target = 'TARGET', cond = 'NOT_HAS_TOP_ENMITY', kind = 'ja', name = 'PROVOKE' },
            { on = true, target = 'TARGET', cond = 'CASTING_MA', kind = 'ja', name = 'SHIELD_BASH' },
            { on = true, target = 'TARGET', cond = 'NOT_STATUS', arg = 'FLASH', kind = 'spell', name = 'FLASH' },
            { on = true, target = 'PARTY', cond = 'HPP_LT', arg = '75', kind = 'family', name = 'CURE' },
            utsusemi(),
        } },
    DRK = { name = 'Stock Dark Knight',
        about = 'Stun (37) on an enemy that casts; Arcane Circle (level 5), Last Resort (15) and Souleater (30) whenever they are not on; Drain below 75 % HP '
            .. 'on an enemy that is not undead (every 30 s) and Aspir below 50 % MP on an enemy that has MP and is not immune '
            .. '(every 60 s) - checked on the DRK, cast on the enemy. /WAR: Berserk, Warcry. /SAM: Hasso, Meditate.' .. STOCK_NOTE,
        rules = {
            -- (first: a spell is soon cast. In a formed alliance the Stuns in turn do this, M.ALLIANCE_DELTA.DRK)
            { on = true, target = 'TARGET', cond = 'CASTING_MA', cond2 = 'NOT_IMMUNE_TO', arg2 = 'STUN', of2 = 'ENEMY', kind = 'spell', name = 'STUN' },
            selfJa('ARCANE_CIRCLE'), selfJa('LAST_RESORT'), selfJa('SOULEATER'),
            { on = true, target = 'TARGET', cond = 'HPP_LT', arg = '75', of1 = 'SELF', cond2 = 'NOT_ENEMY_ECOSYSTEM', arg2 = 'UNDEAD',
              kind = 'spell', name = 'DRAIN', retry = '30' },
            { on = true, target = 'TARGET', cond = 'MPP_LT', arg = '50', of1 = 'SELF', cond2 = 'NOT_IMMUNE_TO', arg2 = 'ASPIR', of2 = 'ENEMY',
              cond3 = 'MPP_GTE', arg3 = '1', of3 = 'ENEMY', kind = 'spell', name = 'ASPIR', retry = '60' },
            selfJa('BERSERK'), selfJa('WARCRY'), selfJa('HASSO'), meditate(),
        } },
    BRD = { name = 'Stock Bard',
        about = 'Songs by party role (Party roles, below, decides who is what): Valor Minuet (level 3) and Madrigal (11) for the '
            .. 'melee but not the tank, March (29) instead of Madrigal from BRD 29; Madrigal and Knight\'s Minne for the tank; '
            .. 'Mage\'s Ballad (25) for the mages and healers who are not melee. Elegy (39) and Foe Requiem (7) on an enemy without them '
            .. 'that is not immune, every 10 s at most. /WHM: Cure below 50 %. /NIN: Utsusemi.' .. STOCK_NOTE,
        rules = {
            { on = true, target = 'MELEE', rolesOut = 'TANK', cond = 'NOT_STATUS', arg = 'MINUET', kind = 'family', name = 'VALOR_MINUET' },
            { on = true, target = 'MELEE', rolesOut = 'TANK', cond = 'NOT_STATUS', arg = 'MADRIGAL', cond2 = 'LVL_LT', arg2 = '29', of2 = 'SELF',
              kind = 'family', name = 'MADRIGAL' },
            { on = true, target = 'MELEE', rolesOut = 'TANK', cond = 'NOT_STATUS', arg = 'MARCH', kind = 'family', name = 'MARCH' },
            { on = true, target = 'TANK', cond = 'NOT_STATUS', arg = 'MADRIGAL', kind = 'family', name = 'MADRIGAL' },
            { on = true, target = 'TANK', cond = 'NOT_STATUS', arg = 'MINNE', kind = 'family', name = 'KNIGHTS_MINNE' },
            { on = true, target = 'CASTER', rolesIn = 'HEALER', rolesOut = 'MELEE', cond = 'NOT_STATUS', arg = 'BALLAD', kind = 'family', name = 'MAGES_BALLAD' },
            { on = true, target = 'TARGET', cond = 'NOT_STATUS', arg = 'ELEGY', cond2 = 'NOT_IMMUNE_TO', arg2 = 'ELEGY', of2 = 'ENEMY',
              kind = 'family', name = 'ELEGY', retry = '10' },
            { on = true, target = 'TARGET', cond = 'NOT_STATUS', arg = 'REQUIEM', cond2 = 'NOT_IMMUNE_TO', arg2 = 'REQUIEM', of2 = 'ENEMY',
              kind = 'family', name = 'FOE_REQUIEM', retry = '10' },
            { on = true, target = 'PARTY', cond = 'HPP_LT', arg = '50', kind = 'family', name = 'CURE' },
            utsusemi(),
        } },
    RNG = { name = 'Stock Ranger',
        about = 'Sharpshot when it is not on (from level 20) and Barrage (30) on every recast, then a ranged attack every 3 s at most. /WAR: Berserk. /NIN: '
            .. 'Utsusemi. /SAM: Meditate.' .. STOCK_NOTE,
        rules = {
            { on = true, target = 'SELF', cond = 'NOT_STATUS', arg = 'SHARPSHOT', kind = 'ja', name = 'SHARPSHOT', level = '20' },
            selfJa('BARRAGE'),
            { on = true, target = 'TARGET', cond = 'ALWAYS', kind = 'ranged', retry = '3' },
            selfJa('BERSERK'), utsusemi(), meditate(),
        } },
    SAM = { name = 'Stock Samurai',
        about = 'Third Eye while the SAM has the enemy\'s attention (level 15), Hasso when it is not on (25), Meditate '
            .. 'below 1000 TP (30). /WAR: Berserk, Warcry. /NIN: Utsusemi.' .. STOCK_NOTE,
        rules = {
            { on = true, target = 'SELF', cond = 'HAS_TOP_ENMITY', kind = 'ja', name = 'THIRD_EYE' },
            selfJa('HASSO'), meditate(), selfJa('BERSERK'), selfJa('WARCRY'), utsusemi(),
        } },
    NIN = { name = 'Stock Ninja',
        about = 'Utsusemi when no shadows are left; Kurayami and Hojo on an enemy without Blind or Slow that is not immune, '
            .. 'every 10 s at most. /WAR: Provoke (as a Warrior: no tank, or it is the tank), Berserk, Warcry.' .. STOCK_NOTE,
        rules = (function()
            local p1, p2 = provokeRows()
            return {
                utsusemi(),
                { on = true, target = 'TARGET', cond = 'NOT_STATUS', arg = 'BLINDNESS', cond2 = 'NOT_IMMUNE_TO', arg2 = 'BLIND', of2 = 'ENEMY',
                  kind = 'family', name = 'KURAYAMI', retry = '10' },
                { on = true, target = 'TARGET', cond = 'NOT_STATUS', arg = 'SLOW', cond2 = 'NOT_IMMUNE_TO', arg2 = 'SLOW', of2 = 'ENEMY',
                  kind = 'family', name = 'HOJO', retry = '10' },
                p1, p2, selfJa('BERSERK'), selfJa('WARCRY'),
            }
        end)() },
    DRG = { name = 'Stock Dragoon',
        about = 'Ancient Circle against dragons (level 5); Jump and High Jump (35) on every recast; Super Jump while the DRG '
            .. 'has the enemy\'s attention (50). /WHM: Haste on itself, Erase, Cure below 50 %. /SAM: Hasso, Meditate. /WAR: '
            .. 'Berserk.' .. STOCK_NOTE,
        rules = {
            { on = true, target = 'SELF', cond = 'ENEMY_ECOSYSTEM', arg = 'DRAGON', kind = 'ja', name = 'ANCIENT_CIRCLE' },
            { on = true, target = 'TARGET', cond = 'ALWAYS', kind = 'ja', name = 'JUMP' },
            { on = true, target = 'TARGET', cond = 'ALWAYS', kind = 'ja', name = 'HIGH_JUMP' },
            { on = true, target = 'SELF', cond = 'HAS_TOP_ENMITY', kind = 'ja', name = 'SUPER_JUMP' },
            { on = true, target = 'SELF', cond = 'NOT_STATUS', arg = 'HASTE', kind = 'family', name = 'HASTE' },
            { on = true, target = 'SELF', cond = 'ERASABLE', kind = 'spell', name = 'ERASE' },
            { on = true, target = 'PARTY', cond = 'ERASABLE', kind = 'spell', name = 'ERASE' },
            { on = true, target = 'PARTY', cond = 'HPP_LT', arg = '50', kind = 'family', name = 'CURE' },
            selfJa('HASSO'), meditate(), selfJa('BERSERK'),
        } },
    BLU = { name = 'Stock Blue Mage',
        about = 'Magic Fruit and Wild Carrot for a member below 50 %, Healing Breeze and Pollen for itself below 50 %; '
            .. 'Cocoon and Metallic Body when they are not on; the two strongest attack spells of its level while it has 30 % '
            .. 'MP (Disseverment and Hysteric Barrage from 72, Hysteric Barrage and Frenetic Rip 69-71, Frenetic Rip and Jet '
            .. 'Stream 63-68, Jet Stream and Uppercut 38-62, Screwdriver and Bludgeon 26-37, Bludgeon and Head Butt 18-25, Head Butt '
            .. 'and Battle Dance 12-17, Power Attack and Sprout Smack 4-11). /WAR: Berserk, Warcry. /NIN: Utsusemi.' .. STOCK_NOTE,
        rules = {
            { on = true, target = 'PARTY', cond = 'HPP_LT', arg = '50', kind = 'spell', name = 'MAGIC_FRUIT' },
            { on = true, target = 'PARTY', cond = 'HPP_LT', arg = '50', kind = 'spell', name = 'WILD_CARROT' },
            { on = true, target = 'SELF', cond = 'HPP_LT', arg = '50', kind = 'spell', name = 'HEALING_BREEZE' },
            { on = true, target = 'SELF', cond = 'HPP_LT', arg = '50', kind = 'spell', name = 'POLLEN' },
            { on = true, target = 'SELF', cond = 'NOT_STATUS', arg = 'DEFENSE_BOOST', kind = 'spell', name = 'COCOON' },
            { on = true, target = 'SELF', cond = 'NOT_STATUS', arg = 'STONESKIN', kind = 'spell', name = 'METALLIC_BODY' },
            -- one row per attack spell: the level turns it on, Self level below turns it off once two stronger ones are there
            blu('DISSEVERMENT', '35', '72'), blu('HYSTERIC_BARRAGE', '30', '69'), blu('FRENETIC_RIP', '30', '63', '72'),
            blu('JET_STREAM', '20', '38', '69'), blu('UPPERCUT', '35', '38', '63'), blu('SCREWDRIVER', '20', '26', '38'),
            blu('BLUDGEON', '25', '18', '38'), blu('HEAD_BUTT', '25', '12', '26'), blu('BATTLE_DANCE', '35', '12', '18'),
            blu('POWER_ATTACK', '20', '4', '12'), blu('SPROUT_SMACK', '35', '4', '12'),
            selfJa('BERSERK'), selfJa('WARCRY'), utsusemi(),
        } },
    COR = { name = 'Stock Corsair',
        needsCap = 'cor1',
        about = 'Double-Up like a player: again on the roll\'s unlucky number, and again while the roll is below 7, but never on its lucky number. Rolls by '
            .. 'party role: Chaos Roll (level 14) for the melee and the tank, Corsair\'s Roll (5, experience) for everyone, '
            .. 'Hunter\'s Roll (11) for the ranged below level 14; never more than two at once. Then ranged attacks. /NIN: '
            .. 'Utsusemi.' .. STOCK_NOTE,
        rules = {
            { on = true, target = 'SELF', cond = 'ROLL_UNLUCKY', kind = 'ja', name = 'DOUBLE_UP' },
            { on = true, target = 'SELF', cond = 'ROLL_BELOW', arg = '7', cond2 = 'ROLL_NOT_LUCKY', kind = 'ja', name = 'DOUBLE_UP' },
            { on = true, target = 'MELEE', rolesIn = 'TANK', cond = 'NOT_STATUS', arg = 'CHAOS_ROLL', kind = 'ja', name = 'CHAOS_ROLL' },
            { on = true, target = 'PARTY', cond = 'NOT_STATUS', arg = 'CORSAIRS_ROLL', kind = 'ja', name = 'CORSAIRS_ROLL' },
            { on = true, target = 'RANGED', cond = 'NOT_STATUS', arg = 'HUNTERS_ROLL', cond2 = 'LVL_LT', arg2 = '14', of2 = 'SELF', kind = 'ja',
              name = 'HUNTERS_ROLL' },
            { on = true, target = 'TARGET', cond = 'ALWAYS', kind = 'ranged' },
            utsusemi(),
        } },
    SMN = { name = 'Stock Summoner',
        needsCap = 'pact3', -- (0.4.39) the Weakness pacts
        about = 'Blood Pacts as rules: the Burst pact when a burst window opens; Healing Ruby (Carbuncle) for a member below '
            .. '50 %; Earthen Ward (Titan, 46) out of combat without Stoneskin; Hastega (Garuda, 48) when a party member has no Haste; while the SMN has '
            .. '60 % MP the Weakness pact (physical) - a Rage of the damage type the enemy is weak to, such as Claw on birds - '
            .. 'else the Weakness pact (element) - the magic pact of its weakest element, from level 10 - and Poison Nails '
            .. '(Carbuncle, 5) below level 10. /WHM: Cure below 50 %. With '
            .. 'Blood Pact rules in its set the built-in Rage / Ward choice is not used. Its Summoner settings (default avatar '
            .. 'None, normal attacks On, release between pulls) can be put on the mate with one click.' .. STOCK_NOTE,
        -- (the owner) the Summoner settings that go with the set: per mate, put on only with the "Apply to" button
        smnSettings = { avatar = 10, engage = true, between = 1 },
        rules = {
            { on = true, target = 'TARGET', cond = 'MB_AVAILABLE', kind = 'pact', name = 'BURST' },
            { on = true, target = 'PARTY', cond = 'HPP_LT', arg = '50', kind = 'pact', name = 'HEALING_RUBY' },
            { on = true, target = 'SELF', cond = 'OUT_OF_COMBAT', cond2 = 'NOT_STATUS', arg2 = 'STONESKIN', kind = 'pact', name = 'EARTHEN_WARD' },
            { on = true, target = 'PARTY', cond = 'NOT_STATUS', arg = 'HASTE', kind = 'pact', name = 'HASTEGA' },
            -- (0.4.39, 2026-12-11, Discord thecursedcometh / Jaymz) the Weakness pacts instead of Claw: Claw borrowed Garuda
            -- for every Rage, whatever the enemy was weak to
            { on = true, target = 'TARGET', cond = 'MPP_GTE', arg = '60', of1 = 'SELF', kind = 'pact', name = 'WEAK_PHYSICAL' },
            { on = true, target = 'TARGET', cond = 'MPP_GTE', arg = '60', of1 = 'SELF', kind = 'pact', name = 'WEAK_ELEMENT' },
            { on = true, target = 'TARGET', cond = 'MPP_GTE', arg = '60', of1 = 'SELF', cond2 = 'LVL_LT', arg2 = '10', of2 = 'SELF',
              kind = 'pact', name = 'POISON_NAILS' },
            { on = true, target = 'PARTY', cond = 'HPP_LT', arg = '50', kind = 'family', name = 'CURE' },
        } },
    -- (2026-12-08, phase 1 of the Gambits-only plan) the last three jobs a squad mate can have. The Thief's Sneak / Trick
    -- Attack come from squadThiefTick in the built-in rules; as rows here the set decides when (SQUAD_SATA_MANAGED), and a
    -- squad mate needs no position for them (SQUAD_POSITION_FREE_ABILITIES). BST and PUP have no built-in rules of their
    -- own; (0.4.21) their pets are rows now (added below with the weapon skill rows).
    THF = { name = 'Stock Thief',
        -- (0.4.23, the owner: "use SATA with the weapon skill") Sneak / Trick Attack ask for 1000 TP, so the map server
        -- pairs them with the weapon skill: used only when a weapon skill rule would go now, and the weapon skill follows at
        -- once (gambits_container.cpp: the squad SA/TA pairing, now for weapon skill rules too). They stand before the weapon
        -- skill rows (moved there below).
        about = 'Sneak Attack (level 15) and Trick Attack (30, while the party has a tank: it gives the tank the enmity) '
            .. 'together with its weapon skill: from 1000 TP, when the weapon skill would go, one of them is used first and the '
            .. 'weapon skill follows at once, from any side; Steal (5) and Mug (35) on the enemy, the item and the gil go to '
            .. 'you. /WAR: Berserk, Warcry. /NIN: Utsusemi.' .. STOCK_NOTE,
        rules = {
            { on = true, target = 'SELF', cond = 'TP_GTE', arg = '1000', cond2 = 'NOT_STATUS', arg2 = 'SNEAK_ATTACK', kind = 'ja', name = 'SNEAK_ATTACK' },
            { on = true, target = 'SELF', cond = 'TP_GTE', arg = '1000', cond2 = 'NOT_STATUS', arg2 = 'TRICK_ATTACK', cond3 = 'PT_HAS_TANK',
              kind = 'ja', name = 'TRICK_ATTACK' },
            { on = true, target = 'TARGET', cond = 'ALWAYS', kind = 'ja', name = 'STEAL' },
            { on = true, target = 'TARGET', cond = 'ALWAYS', kind = 'ja', name = 'MUG' },
            selfJa('BERSERK'), selfJa('WARCRY'), utsusemi(),
        } },
    BST = { name = 'Stock Beastmaster',
        about = 'The jug pet: called when none is out (between fights too), sent at the enemy the BST fights, and tended (Reward) below 50 % HP, '
            .. 'every 90 s at most. Which pet is the jug of its level (from its bag when bags are on). /WHM or /RDM: Cure '
            .. 'itself below 50 %. /WAR: Berserk while it does not have the enemy\'s attention, Warcry. /NIN: Utsusemi.' .. STOCK_NOTE,
        rules = {
            { on = true, target = 'SELF', cond = 'HPP_LT', arg = '50', kind = 'family', name = 'CURE' },
            { on = true, target = 'SELF', cond = 'NOT_HAS_TOP_ENMITY', cond2 = 'NOT_STATUS', arg2 = 'BERSERK', kind = 'ja', name = 'BERSERK' },
            selfJa('WARCRY'), utsusemi(),
        } },
    PUP = { name = 'Stock Puppetmaster',
        about = 'The automaton: called when none is out (between fights too), sent at the enemy the PUP fights, repaired '
            .. 'below 40 % HP (level 15, every 90 s at most), and the next maneuver of its puppet setup whenever one is '
            .. 'missing. Frame, head, attachments and maneuvers are its puppet setup (!squad puppet). /WHM: Cure itself '
            .. 'below 50 %. /WAR: Berserk, Warcry. /NIN: Utsusemi.' .. STOCK_NOTE,
        rules = {
            { on = true, target = 'SELF', cond = 'HPP_LT', arg = '50', kind = 'family', name = 'CURE' },
            selfJa('BERSERK'), selfJa('WARCRY'), utsusemi(),
        } },
    -- (optional jobs, 2026-12-26) Dancer, Scholar, Geomancer and Rune Fencer: open on a server that has switched them on
    -- (launcher: "Scholar and Dancer", "Geomancer and Rune Fencer"). Their own conditions (no samba, runes) are not
    -- offered in the builder yet; a Stock row with one is shown and kept like any other.
    -- (2026-12-27, the review of the four jobs) its waltzes stand BEFORE the weapon skill rows (t.before, below): with them
    -- after, a Dancer at 1000 TP used its weapon skill while a member was at 30 % HP. Curing Waltz IV (70), Healing Waltz
    -- (35) and Reverse Flourish (40) are new rows.
    DNC = { name = 'Stock Dancer',
        about = 'Before its weapon skill: Curing Waltz for a party member, IV below 40 % HP (level 70), III below 50 % (50), II '
            .. 'below 65 % (30), the first below 75 % (15), each when the DNC has the TP for it; Healing Waltz for a member with '
            .. 'Paralysis, Silence or Blindness (35). Then Haste Samba when no samba is on (45), Drain Samba before that (5); Box '
            .. 'Step on the enemy every 30 s (30); Reverse Flourish at five finishing moves (40). /WAR: Berserk, Warcry. /NIN: '
            .. 'Utsusemi.' .. STOCK_NOTE,
        before = {
            { on = true, target = 'PARTY', cond = 'HPP_LT', arg = '40', cond2 = 'TP_GTE', arg2 = '650', of2 = 'SELF', kind = 'ja', name = 'CURING_WALTZ_IV' },
            { on = true, target = 'PARTY', cond = 'HPP_LT', arg = '50', cond2 = 'TP_GTE', arg2 = '500', of2 = 'SELF', kind = 'ja', name = 'CURING_WALTZ_III' },
            { on = true, target = 'PARTY', cond = 'HPP_LT', arg = '65', cond2 = 'TP_GTE', arg2 = '350', of2 = 'SELF', kind = 'ja', name = 'CURING_WALTZ_II' },
            { on = true, target = 'PARTY', cond = 'HPP_LT', arg = '75', cond2 = 'TP_GTE', arg2 = '200', of2 = 'SELF', kind = 'ja', name = 'CURING_WALTZ' },
            { on = true, target = 'PARTY', cond = 'STATUS', arg = 'PARALYSIS', cond2 = 'TP_GTE', arg2 = '200', of2 = 'SELF', kind = 'ja', name = 'HEALING_WALTZ' },
            { on = true, target = 'PARTY', cond = 'STATUS', arg = 'SILENCE', cond2 = 'TP_GTE', arg2 = '200', of2 = 'SELF', kind = 'ja', name = 'HEALING_WALTZ' },
            { on = true, target = 'PARTY', cond = 'STATUS', arg = 'BLINDNESS', cond2 = 'TP_GTE', arg2 = '200', of2 = 'SELF', kind = 'ja', name = 'HEALING_WALTZ' },
        },
        rules = {
            { on = true, target = 'SELF', cond = 'NO_SAMBA', cond2 = 'TP_GTE', arg2 = '350', kind = 'ja', name = 'HASTE_SAMBA' },
            { on = true, target = 'SELF', cond = 'NO_SAMBA', cond2 = 'TP_GTE', arg2 = '100', kind = 'ja', name = 'DRAIN_SAMBA' },
            { on = true, target = 'TARGET', cond = 'TP_GTE', arg = '300', of1 = 'SELF', kind = 'ja', name = 'BOX_STEP', retry = '30' },
            { on = true, target = 'SELF', cond = 'STATUS', arg = 'FINISHING_MOVE_5', kind = 'ja', name = 'REVERSE_FLOURISH' },
            selfJa('BERSERK'), selfJa('WARCRY'), utsusemi(),
        } },
    SCH = { name = 'Stock Scholar',
        -- (2026-12-27, the review) Light Arts and Addendum: White also between fights (without the Addendum it has no -na
        -- spell, Erase or Raise when the fight starts); Sublimation (35): charged whenever it is not, taken below 50 % MP
        about = 'A healer under Light Arts (level 10) and Addendum: White (10), kept up between fights too; Sublimation (35) '
            .. 'charged whenever it is not, and taken when it is full and the SCH is below 50 % MP: best Cure below 25 % HP, the '
            .. 'Cure that fits below 75 %; Raise a fallen party member after the fight (35); Regen for a member below 90 %; Poisona, '
            .. 'Paralyna, Blindna, Silena, Stona, Cursna and Erase; Protect and Shell for the party out of combat; burst with '
            .. '30 % MP, and the nuke the enemy is weakest to with 60 % MP (every 30 s).' .. STOCK_NOTE,
        rules = {
            { on = true, target = 'SELF', ooc = true, cond = 'NOT_STATUS', arg = 'LIGHT_ARTS', cond2 = 'NOT_STATUS', arg2 = 'ADDENDUM_WHITE', kind = 'ja',
              name = 'LIGHT_ARTS' },
            { on = true, target = 'SELF', ooc = true, cond = 'STATUS', arg = 'LIGHT_ARTS', kind = 'ja', name = 'ADDENDUM_WHITE' },
            { on = true, target = 'SELF', ooc = true, cond = 'STATUS', arg = 'SUBLIMATION_COMPLETE', cond2 = 'MPP_LT', arg2 = '50', kind = 'ja',
              name = 'SUBLIMATION' },
            { on = true, target = 'SELF', ooc = true, cond = 'NOT_STATUS', arg = 'SUBLIMATION_ACTIVATED', cond2 = 'NOT_STATUS',
              arg2 = 'SUBLIMATION_COMPLETE', kind = 'ja', name = 'SUBLIMATION' },
            { on = true, target = 'PARTY', cond = 'HPP_LT', arg = '25', kind = 'family', name = 'CURE' },
            { on = true, target = 'PARTY', cond = 'HPP_LT', arg = '75', kind = 'family', name = 'CURE' },
            { on = true, target = 'PARTY_FALLEN', cond = 'OUT_OF_COMBAT', kind = 'family', name = 'RAISE', wake = true },
            { on = true, target = 'PARTY', cond = 'HPP_LT', arg = '90', cond2 = 'NOT_STATUS', arg2 = 'REGEN', kind = 'family', name = 'REGEN' },
            { on = true, target = 'PARTY', cond = 'STATUS', arg = 'POISON', kind = 'spell', name = 'POISONA' },
            { on = true, target = 'PARTY', cond = 'STATUS', arg = 'PARALYSIS', kind = 'spell', name = 'PARALYNA' },
            { on = true, target = 'PARTY', cond = 'STATUS', arg = 'BLINDNESS', kind = 'spell', name = 'BLINDNA' },
            { on = true, target = 'PARTY', cond = 'STATUS', arg = 'SILENCE', kind = 'spell', name = 'SILENA' },
            { on = true, target = 'PARTY', cond = 'STATUS', arg = 'PETRIFICATION', kind = 'spell', name = 'STONA' },
            { on = true, target = 'PARTY', cond = 'STATUS', arg = 'CURSE_I', kind = 'spell', name = 'CURSNA' },
            { on = true, target = 'SELF', cond = 'ERASABLE', kind = 'spell', name = 'ERASE' },
            { on = true, target = 'PARTY', cond = 'ERASABLE', kind = 'spell', name = 'ERASE' },
            { on = true, target = 'PARTY', cond = 'NOT_STATUS', arg = 'PROTECT', cond2 = 'OUT_OF_COMBAT', kind = 'family', name = 'PROTECT' },
            { on = true, target = 'PARTY', cond = 'NOT_STATUS', arg = 'SHELL', cond2 = 'OUT_OF_COMBAT', kind = 'family', name = 'SHELL' },
            -- (the owner, 2026-12-26: nukes too) below every Cure, and with MP to spare for them: as the Stock Red Mage
            { on = true, target = 'TARGET', cond = 'MPP_GTE', arg = '30', of1 = 'SELF', cond2 = 'MB_AVAILABLE', kind = 'burst' },
            { on = true, target = 'TARGET', cond = 'MPP_GTE', arg = '60', of1 = 'SELF', kind = 'nuke', retry = '30' },
        } },
    GEO = { name = 'Stock Geomancer',
        -- (2026-12-27, the review) the Indi spell also between fights, so it is up at the pull; Lasting Emanation (25) and
        -- Life Cycle (50) keep the luopan standing
        about = 'Full Circle (level 5) on a luopan left more than 15 yalms from the enemy; a luopan when none is out: Geo-Frailty at the enemy (level 74), Geo-Precision at a melee fighter before that (14); around itself '
            .. 'Indi-Fury when no Indi spell is on (34), Indi-Regen before that, between fights too; Lasting Emanation while a '
            .. 'luopan is out (25); Life Cycle when the luopan is below 40 % HP and the GEO has 70 % (50); burst with 30 % MP, '
            .. 'and the nuke the enemy is weakest to with 60 % MP (every 30 s). Change the two spells for the party you have.' .. STOCK_NOTE,
        rules = {
            -- (0.4.71) a luopan left behind is taken away, so the rows below can set one at this enemy (left out on a
            -- server without the condition: there the old luopan stands until it has run down, as before)
            { on = true, target = 'SELF', cond = 'PET_FAR_FROM_ENEMY', arg = '15', kind = 'ja', name = 'FULL_CIRCLE' },
            { on = true, target = 'TARGET', cond = 'NOT_HAS_PET', of1 = 'SELF', kind = 'spell', name = 'GEO_FRAILTY' },
            -- (2027-01-02, Discord Hexblood) Geo-Precision helps the party, so its luopan is set at a party member: with the enemy
            -- as its target the row never cast, and a Stock Geomancer had no luopan before Geo-Frailty (level 74)
            { on = true, target = 'MELEE', cond = 'NOT_HAS_PET', of1 = 'SELF', kind = 'spell', name = 'GEO_PRECISION' },
            { on = true, target = 'SELF', ooc = true, cond = 'NOT_STATUS', arg = 'COLURE_ACTIVE', kind = 'spell', name = 'INDI_FURY' },
            { on = true, target = 'SELF', ooc = true, cond = 'NOT_STATUS', arg = 'COLURE_ACTIVE', kind = 'spell', name = 'INDI_REGEN' },
            -- (it leaves no effect on the Geomancer: its own recast, 5 min, and geomancer.lua's once-per-luopan mark hold it)
            { on = true, target = 'SELF', cond = 'HAS_PET', kind = 'ja', name = 'LASTING_EMANATION' },
            { on = true, target = 'SELF', cond = 'HPP_LT', arg = '40', of1 = 'PET', cond2 = 'HPP_GTE', arg2 = '70', kind = 'ja', name = 'LIFE_CYCLE',
              retry = '10' },
            { on = true, target = 'TARGET', cond = 'MPP_GTE', arg = '30', of1 = 'SELF', cond2 = 'MB_AVAILABLE', kind = 'burst' },
            { on = true, target = 'TARGET', cond = 'MPP_GTE', arg = '60', of1 = 'SELF', kind = 'nuke', retry = '30' },
        } },
    RUN = { name = 'Stock Rune Fencer',
        -- (2026-12-27, the review; the owner's fight log: three Unda in the first 17 s of the fight) the runes also between
        -- fights; Provoke and Flash before the runes; Valiance (50) for the party, Vallation when Valiance is not ready (the
        -- two replace each other: rune_fencer.lua); Pflug (40), Stoneskin (55), Phalanx (68)
        about = 'A tank: /WAR: Provoke when it does not have the enemy\'s attention; Flash on an enemy without it (level 45); '
            .. 'runes until it has all it can hold, between fights too: the rune against what the enemy last cast, else against the '
            .. 'element of the day (water runes, Unda, on a server without that pick); Foil (58); while it has runes Valiance for '
            .. 'the party (50), or Vallation (10) when Valiance is not ready, and Pflug (40); Swordplay (20); Stoneskin (55) and '
            .. 'Phalanx (68); Vivacious Pulse below 60 % HP (65). /NIN: Utsusemi.' .. STOCK_NOTE,
        rules = (function()
            local p1, p2 = provokeRows()
            return {
                p1, p2,
                { on = true, target = 'TARGET', cond = 'NOT_STATUS', arg = 'FLASH', kind = 'spell', name = 'FLASH' },
                -- (0.4.71) the rune is picked: against what the enemy last cast, else against the day's element. On a
                -- server without that action the two rows are left out and the Unda row below does it, as before
                { on = true, target = 'SELF', ooc = true, cond = 'NO_MAX_RUNE', kind = 'rune' },
                { on = true, target = 'SELF', cond = 'NO_RUNE_FOR_CAST', kind = 'rune', retry = '5' },
                { on = true, target = 'SELF', ooc = true, cond = 'NO_MAX_RUNE', kind = 'ja', name = 'UNDA' },
                { on = true, target = 'SELF', cond = 'NOT_STATUS', arg = 'FOIL', kind = 'spell', name = 'FOIL' },
                { on = true, target = 'SELF', cond = 'HAS_RUNES', cond2 = 'NOT_STATUS', arg2 = 'VALIANCE', cond3 = 'NOT_STATUS', arg3 = 'VALLATION',
                  kind = 'ja', name = 'VALIANCE' },
                { on = true, target = 'SELF', cond = 'HAS_RUNES', cond2 = 'NOT_STATUS', arg2 = 'VALLATION', cond3 = 'NOT_STATUS', arg3 = 'VALIANCE',
                  kind = 'ja', name = 'VALLATION' },
                { on = true, target = 'SELF', cond = 'HAS_RUNES', cond2 = 'NOT_STATUS', arg2 = 'PFLUG', kind = 'ja', name = 'PFLUG' },
                selfJa('SWORDPLAY'),
                { on = true, target = 'SELF', cond = 'NOT_STATUS', arg = 'STONESKIN', kind = 'spell', name = 'STONESKIN' },
                { on = true, target = 'SELF', cond = 'NOT_STATUS', arg = 'PHALANX', kind = 'spell', name = 'PHALANX' },
                { on = true, target = 'SELF', cond = 'HPP_LT', arg = '60', kind = 'ja', name = 'VIVACIOUS_PULSE' },
                utsusemi(),
            }
        end)() },
}
-- (0.4.21, Gambits-only plan, phases 2b and 2c) weapon skills and pets are rows of the Stock sets too: with them in its set
-- a mate's set decides every weapon skill and what its pet does, and the squad only carries that out.
--  * Weapon skills (first, as the engine tried them before any rule): the melee jobs chain - close an open skillchain from
--    1000 TP, open one when a partner is ready to close it, and go at 1500 TP anyway (the squad's opener / closer roles as
--    rows: whoever has the TP first opens). The other jobs use theirs at 1000 TP.
--  * Pets (before everything): Beastmaster, Dragoon and Puppetmaster; the Summoner's avatar follows its Blood Pact rules.
-- A server without ws1 / pet1 leaves these rows out of a starter (M.new_from_template), and its squad keeps doing it itself.
do
    local function ws(extra)
        local r = { on = true, target = 'SELF', cond = 'TP_GTE', arg = '1000', kind = 'ws', name = 'BEST' }
        for k, v in pairs(extra or {}) do r[k] = v end
        return r
    end
    local function pet(name, extra)
        local r = { on = true, target = 'SELF', kind = 'pet', name = name }
        for k, v in pairs(extra or {}) do r[k] = v end
        return r
    end
    local CHAIN = { WAR = true, MNK = true, RDM = true, THF = true, PLD = true, DRK = true, BST = true, SAM = true, NIN = true,
                    DRG = true, BLU = true, COR = true, PUP = true, DNC = true, RUN = true }
    local PETS = {
        -- (0.4.24, the owner) how soon a fallen pet comes back is the Call rule's own wait (120 s, as the squad's hidden
        -- wait was); Reward and Repair already had theirs (90 s)
        BST = function() return {
            pet('CALL', { cond = 'NOT_HAS_PET', ooc = true, retry = '120' }),
            pet('FIGHT', { cond = 'NOT_PET_FIGHTS_ENEMY' }),
            pet('REWARD', { cond = 'HPP_LT', arg = '50', of1 = 'PET', retry = '90' }),
        } end,
        DRG = function() return {
            pet('CALL', { cond = 'NOT_HAS_PET', ooc = true, retry = '120' }),
            { on = true, target = 'SELF', cond = 'HPP_LT', arg = '40', of1 = 'PET', cond2 = 'HPP_GTE', arg2 = '60', kind = 'ja',
              name = 'SPIRIT_LINK', retry = '5' },
        } end,
        PUP = function() return {
            pet('CALL', { cond = 'NOT_HAS_PET', ooc = true, retry = '120' }),
            pet('FIGHT', { cond = 'NOT_PET_FIGHTS_ENEMY' }),
            pet('REPAIR', { cond = 'HPP_LT', arg = '40', of1 = 'PET', retry = '90' }),
            pet('MANEUVER', { cond = 'HAS_PET' }),
        } end,
    }
    local WS_CHAIN_TEXT = 'Weapon skills: closes an open skillchain from 1000 TP, opens one when a partner is ready to close it, '
        .. 'and goes at 1500 TP anyway. '
    local WS_PLAIN_TEXT = 'Weapon skill at 1000 TP. '
    local PET_TEXT = { DRG = 'The wyvern is called when it is not out (between fights too); Spirit Link (25) when it is below 40 % HP and the DRG has 60 %. ' }
    -- (0.4.22, owner 2026-12-07: weapon skills only by rules) the usual weapon skill rules of a job, as the Stock set has
    -- them: what "Add weapon skill rules" puts into a set that has none
    function M.stock_ws_rows(job)
        if CHAIN[job or ''] then
            return { ws({ cond2 = 'SC_AVAILABLE', of2 = 'ENEMY' }),
                     ws({ cond2 = 'NOT_SC_AVAILABLE', of2 = 'ENEMY', cond3 = 'SC_PARTNER_READY' }),
                     ws({ arg = '1500' }) }
        end

        return { ws() }
    end

    -- (0.4.22, owner 2026-12-07) two more things the squad did by itself are the set's own now:
    --  (0.4.23, the owner: "unnecessary") 0.4.22 ended every Stock set but the Ranger's and the Corsair's with "Enemy: out
    --  of my reach -> Ranged attack". The row is gone: a mate at a range with a bow shoots when its own Rule Set says so
    --  (the Examples list has the rule: "Shoot when out of melee reach").
    --  (0.4.23: whether a mate uses its normal attacks is its own setting in the Squads menu, not part of a Stock set.)
    for job, t in pairs(M.STOCK_TEMPLATES) do
        local head = {}
        for _, r in ipairs(PETS[job] and PETS[job]() or {}) do head[#head + 1] = r end
        -- (0.4.26, audit A1) a melee job with /THF: Sneak Attack with the weapon skill, as the Stock Thief has it: after the
        -- pet rows, right before the weapon skill rows it is paired with. The squad used it by itself for a /THF until
        -- now; with a set only a rule does. Left out for a mate without that sub job (or under its level) when it is
        -- called, like every sub job row.
        -- (the owner, 2026-12-08: "a /THF should not use Trick Attack, it gives little unless you are a Thief") no Trick
        -- Attack row for a sub job: only the Stock Thief has it. Whoever wants it adds the rule.
        if CHAIN[job] and job ~= 'THF' then
            head[#head + 1] = { on = true, target = 'SELF', cond = 'TP_GTE', arg = '1000', cond2 = 'NOT_STATUS', arg2 = 'SNEAK_ATTACK',
                                kind = 'ja', name = 'SNEAK_ATTACK' }
        end

        for _, r in ipairs(M.stock_ws_rows(job)) do head[#head + 1] = r end
        if CHAIN[job] and job ~= 'THF' then
            local noteAt = t.about:find(STOCK_NOTE, 1, true)
            if noteAt then
                t.about = t.about:sub(1, noteAt - 1) .. ' /THF: Sneak Attack with the weapon skill.' .. STOCK_NOTE
            end
        end

        for i = #head, 1, -1 do table.insert(t.rules, 1, head[i]) end
        if job == 'THF' then
            -- (0.4.23) Sneak / Trick Attack come before the weapon skill rows they are paired with
            local first = {}
            for i = #t.rules, 1, -1 do
                if t.rules[i].name == 'SNEAK_ATTACK' or t.rules[i].name == 'TRICK_ATTACK' then
                    table.insert(first, 1, table.remove(t.rules, i))
                end
            end

            for i = #first, 1, -1 do table.insert(t.rules, 1, first[i]) end
        end

        -- (2026-12-27) rows a template wants before everything else, its weapon skill rows too (the Dancer's waltzes)
        if t.before then
            for i = #t.before, 1, -1 do table.insert(t.rules, 1, t.before[i]) end
            t.before = nil
        end

        t.about = (PET_TEXT[job] or '') .. (CHAIN[job] and WS_CHAIN_TEXT or WS_PLAIN_TEXT) .. t.about
    end
end

-- (0.4.22) puts the job's usual weapon skill rules first in a draft that has none; returns how many were added, or 0 + why
function M.has_ws_rule(d)
    for _, r in ipairs(type(d) == 'table' and d.rules or {}) do
        if (r.kind == 'ws' or r.kind == 'sata') and r.on ~= false then
            return true
        end
    end

    return false
end

-- (0.4.24, the owner) the old "at 3000 TP a weapon skill always goes" is gone with the Weapon Skills settings: a set whose
-- weapon skill rules ALL wait for a skillchain (one open, none open, a partner ready) never uses its TP when no chain
-- comes. True when the draft is such a set.
M.WS_CHAIN_CONDS = { SC_AVAILABLE = true, NOT_SC_AVAILABLE = true, SC_PARTNER_READY = true, MB_AVAILABLE = true }
function M.ws_only_chains(d)
    local any = false
    for _, r in ipairs(type(d) == 'table' and d.rules or {}) do
        if (r.kind == 'ws' or r.kind == 'sata') and r.on ~= false then
            any = true
            local waits = false
            for _, p in ipairs(M.cond_pairs(r)) do
                waits = waits or M.WS_CHAIN_CONDS[p[1]] == true
            end

            if not waits then
                return false
            end
        end
    end

    return any
end

function M.add_ws_rules(d)
    if type(d) ~= 'table' or d.readonly or d.uneditable then
        return 0, 'this Rule Set cannot be changed'
    end

    local rows = M.stock_ws_rows(d.job)
    if #d.rules + #rows > M.MAX_RULES then
        return 0, string.format('a Rule Set holds %d rules at most: remove %d first', M.MAX_RULES, #d.rules + #rows - M.MAX_RULES)
    end

    for i = #rows, 1, -1 do
        table.insert(d.rules, 1, rows[i])
    end

    d.dirty = true
    return #rows
end
for _, t in pairs(M.STOCK_TEMPLATES) do t.stock = true end

-- ---------------------------------------------------------------- (0.4.43, alliances) the Stock Alliance sets
-- (the owner, 2026-12-14: "a second built in gambit specifically for alliance gameplay ... without modifying default party
-- gambits") one more built-in, uneditable set per job: the job's Stock rows plus the alliance rows (sleep on adds, Stun in
-- turn, the main tank's Cure and Raise in turn across parties, the tank's hate rows). A member with no Rule Set of its own
-- runs it in a formed alliance (server cap allyset1) and the Stock set in a party; the Stock sets above stay as shipped.
-- The alliance rows are gated on the built-in tactic alliance (every member of a formed alliance), so in one party they are
-- out of play. (0.4.58i, design F17) The sleep rows on adds are plain rules: they run by their own conditions (an add
-- nobody fights, of a kind it is not immune to, in turn), in a party too; a player who wants a switch gates the rows of a set
-- of his own on a tactic of his own.
-- (0.4.46, the Gambits owner: "any upstream change to a Stock row will break it") a Stock Alliance set is not a copy of the
-- Stock rows: it is the job's Stock set above, as it is now (weapon skill and pet rows included), with the difference in
-- M.ALLIANCE_DELTA applied by M.stock_alliance, when this file is loaded and when the server's default sets are generated
-- (make_squad_default_sets.lua). An upstream change to a Stock row reaches the Stock Alliance set by itself; a step whose
-- Stock row is gone stops the generator and the tests with the job and the row named.
--   a sleep on an add nobody fights, of the kind it is not immune to, in turn (the sleepers' order), also while standing back
--   (0.4.58i, F17: no tactic gate; it was sleepadds)
local function sleepAdd(name, immunity, kind, more)
    local r = { on = true, target = 'ENEMY_ADD', ooc = true, turn = true, cond = 'NOT_FOUGHT',
                cond2 = 'NOT_IMMUNE_TO', arg2 = immunity, kind = kind or 'family', name = name }
    for k, v in pairs(more or {}) do
        r[k] = v
    end

    return r
end
--   an area sleep only where another add stands within 10 yalms of it (the engine also keeps its area off the fight)
local function sleepAdds(name, immunity)
    return sleepAdd(name, immunity, 'family', { cond3 = 'ENEMY_COUNT', arg3 = 'AT_LEAST.2.0.10' })
end
--   a stun, in turn (the stunners' order), when the enemy readies a TP move or casts a spell that hits an area
local function stunArea(kind, name, more)
    local r = { on = true, target = 'TARGET', turn = true, tacticsIn = 'alliance', cond = 'READYING_MS_AOE', cond2 = 'CASTING_MA_AOE',
                or2 = true, cond3 = 'NOT_IMMUNE_TO', arg3 = 'STUN', kind = kind, name = name }
    for k, v in pairs(more or {}) do
        r[k] = v
    end

    return r
end
--   the main tank (the tanks role) in any party, below hp %: after the member's own party, at a lower threshold than the one
--   its own party's healers use (they keep it up; the others step in when it is really low). The engine casts no Cure on a
--   member another member of the alliance is already curing, so the parties do not pile up on it.
local function cureMainTank(hp)
    return { on = true, target = 'MAIN_TANK', scope = 'A', tacticsIn = 'alliance', cond = 'HPP_LT', arg = hp, kind = 'family', name = 'CURE' }
end
--   Raise in a formed alliance: in turn (the raisers' order, healers first), in a fight too, for anyone of the alliance. The
--   Stock Raise row (after the fight) stays below them with scope alliance and out of play in an alliance (see the steps).
-- (2026-12-14, alliances fix 5) after the fight (a wipe) a raised healer raises a fallen healer first (each healer up raises
-- too: the alliance comes back much faster), and out of combat it raises whenever it has the MP for the spell (the fight row's
-- "MP at least 25 %" held back a healer with a large pool and 150-200 MP). In a fight as before.
local function raiseRows()
    return { on = true, target = 'PARTY_FALLEN', scope = 'A', turn = true, tacticsIn = 'alliance', cond = 'IN_ROLE_HEALER', cond2 = 'OUT_OF_COMBAT',
             kind = 'family', name = 'RAISE', wake = true },
        { on = true, target = 'PARTY_FALLEN', scope = 'A', turn = true, tacticsIn = 'alliance', cond = 'MPP_GTE', arg = '25', of1 = 'SELF',
          kind = 'family', name = 'RAISE', wake = true },
        { on = true, target = 'PARTY_FALLEN', scope = 'A', turn = true, tacticsIn = 'alliance', cond = 'OUT_OF_COMBAT',
          kind = 'family', name = 'RAISE', wake = true }
end
--   (2026-12-14, hate round) a tank's hate tool on every recast in an alliance, not only once it has lost the monster: there
--   the nukers and the heavy melee waited for the tank's enmity (careful, removed 2026-12-14), and a Provoke that waited until the monster had gone
--   left the tank no lead to build. Only a member in the party role Tank (a Paladin or a Ninja by its job, or one the player
--   made a tank): a Warrior with /NIN beside a Paladin provoked on every recast before the tank had engaged (soak S); and the
--   engine holds an off tank's hate rows while the main tank fights the same monster (HateLeftToTank).
-- (0.4.61, the owner: no hidden block) the main tank's monster is left to it by this condition, on every hate row of the Stock
-- Alliance sets, where the player sees it and can take it out
M.NOT_MAIN_TANKS = 'MAIN_TANK_NOT_ON'
local function hateOnRecast(name)
    return { on = true, target = 'TARGET', tacticsIn = 'alliance', cond = 'IN_ROLE_TANK', of1 = 'SELF', cond2 = M.NOT_MAIN_TANKS, kind = 'ja', name = name }
end
local ALLY_NOTE = ' In an alliance (each such row has the Game state condition "In an alliance", so in one party it is not used; the sleep rows on adds are used in a party too): '
-- (2026-12-14, alliances fix 5) a party buff out of combat: in an alliance not while the healer itself is weakened (raised after
-- a wipe its MP is a fifth, and Protectra V and Shellra V took it between Raises: one Raise every 1-2 minutes). One party: as before.
local NOT_WEAKENED = { tacticsIn = 'alliance', cond3 = 'NOT_STATUS', arg3 = 'WEAKNESS', of3 = 'SELF' }
-- (0.4.53, the owner after a wipe on Byakko with nobody on Reraise: "put it into the alliance gambits for classes that have
-- reraise") the best Reraise the member knows (Reraise III for a White Mage 75, Reraise for a /WHM from level 50: the sub job
-- learns it at 25), on itself when it has none: also out of combat, so it is on before the pull; like the party buffs not while
-- weakened, and with at least 25 % MP as the Raise row of a fight, so a mage nearly out of MP keeps it. Low in each set, below
-- every Cure. A member whose jobs do not know it keeps the row, and the engine passes it over ("not ready"), as the "/WHM: Cure"
-- row of a Black Mage without White Mage as its support job.
local function reraiseSelf()
    return { on = true, target = 'SELF', ooc = true, tacticsIn = 'alliance', cond = 'NOT_STATUS', arg = 'RERAISE', cond2 = 'MPP_GTE', arg2 = '25',
             cond3 = 'NOT_STATUS', arg3 = 'WEAKNESS', kind = 'family', name = 'RERAISE' }
end
local RERAISE_NOTE = ' Reraise on itself when it has none, also out of combat, not while weakened, with MP 25 %+'

-- The difference of each job's Stock Alliance set from its Stock set. A Stock row is named by what it is, its target and its
-- action: '<target> <kind>:<name>' ('PARTY family:CURE', 'TARGET ja:PROVOKE'), or '<target> <kind>' for an action without a
-- name ('TARGET nuke'); never by its place, so upstream adding or moving Stock rows changes nothing here. The steps, in order:
--   { before = key, add = { rows } }   the rows right above the first Stock row with that key
--   { after = key, add = { rows } }    the rows right below the last Stock row with that key
--   { change = key, set = { fields }, twin = { fields } }   the one Stock row with that key gets the fields of set; twin
--                                      (optional): a copy of that Stock row as shipped, with the fields of twin, right below it
--   { also = key, cond = name }        every Stock row with that key gets one more condition, in its first free place
-- set and twin may only add fields the Stock row does not have. A step whose Stock row is gone (upstream removed it, or
-- changed its target or action), a change whose key names two Stock rows, or a field the Stock row has now, stops
-- make_squad_default_sets.lua and fails test_gambits_alliance.lua with the job, the step and the row named. about: the
-- text for the set's description (after ALLY_NOTE). A job not listed runs its Stock rows in an alliance too.
M.ALLIANCE_DELTA = {
    WAR = { about = 'Provoke on every recast when it is in the party role Tank, and no Provoke on the main tank\'s monster.',
        { before = 'TARGET ja:PROVOKE', add = { hateOnRecast('PROVOKE') } },
        { also = 'TARGET ja:PROVOKE', cond = M.NOT_MAIN_TANKS },
    },
    MNK = { about = 'no Counterstance (the tank is to have the enemy).',
        -- (2026-12-14, hate round) not in an alliance: there the tank is to have the monster, and a Monk that stanced up
        -- when it took the monster countered its way into keeping it (soak S)
        { change = 'SELF ja:COUNTERSTANCE', set = { tacticsNot = 'alliance' } },
    },
    WHM = { about = 'best Cure on the main tank below 50 % in any party (after its own party); Raise in turn, healers '
            .. 'first, in a fight too, for anyone of the alliance, a fallen healer before the others, after the fight whenever it '
            .. 'has the MP; Protectra and Shellra not while the WHM is weakened; Repose on an add nobody fights (48), also when the member stands back from the fight; '
            .. 'the -na spells and Erase also for the other parties;' .. RERAISE_NOTE .. ' (25).',
        { after = 'PARTY family:CURE', add = { cureMainTank('50') } },
        -- (0.4.38, the owner; 0.4.42 the alliance row; fix 5 a healer first, after the fight)
        { before = 'PARTY_FALLEN family:RAISE', add = { raiseRows() } },
        { change = 'PARTY_FALLEN family:RAISE', set = { scope = 'A', tacticsNot = 'alliance' } },
        { after = 'PARTY_FALLEN family:RAISE', add = { sleepAdd('REPOSE', 'LIGHT_SLEEP', 'spell', { cond3 = 'MPP_GTE', arg3 = '30', of3 = 'SELF' }) } },
        { change = 'PARTY family:PROTECTRA', set = { tacticsNot = 'alliance' }, twin = NOT_WEAKENED },
        { change = 'PARTY family:SHELLRA', set = { tacticsNot = 'alliance' }, twin = NOT_WEAKENED },
        { before = 'PARTY spell:POISONA', add = { reraiseSelf() } },
        { change = 'PARTY spell:POISONA', set = { scope = 'A' } },
        { change = 'PARTY spell:PARALYNA', set = { scope = 'A' } },
        { change = 'PARTY spell:BLINDNA', set = { scope = 'A' } },
        { change = 'PARTY spell:SILENA', set = { scope = 'A' } },
        { change = 'PARTY spell:STONA', set = { scope = 'A' } },
        { change = 'PARTY spell:CURSNA', set = { scope = 'A' } },
        { change = 'PARTY spell:ERASE', set = { scope = 'A' } },
    },
    BLM = { about = 'Stun (45) in turn when the enemy readies an area move or casts an area spell; Sleepga (31) on an add nobody '
            .. 'fights with another add near it, else Sleep (20), also when the member stands back from the fight; /WHM:' .. RERAISE_NOTE .. ' (from level 50).',
        { before = 'SELF ja:ELEMENTAL_SEAL', add = { stunArea('spell', 'STUN'), sleepAdds('SLEEPGA', 'DARK_SLEEP'), sleepAdd('SLEEP', 'DARK_SLEEP') } },
        { before = 'SELF ja:ELEMENTAL_SEAL', add = { reraiseSelf() } },
    },
    RDM = { about = 'Cure on the main tank below 40 % in any party (after its own party); Raise in turn, healers first, in a fight too, for anyone of the '
            .. 'alliance, a fallen healer before the others, after the fight whenever it has the MP; Sleep (25) on an add nobody fights, also when the member stands back from the fight; '
            .. '/WHM:' .. RERAISE_NOTE .. ' (from level 50).',
        { after = 'PARTY family:CURE', add = { cureMainTank('40') } },
        { before = 'PARTY_FALLEN family:RAISE', add = { raiseRows() } },
        { change = 'PARTY_FALLEN family:RAISE', set = { scope = 'A', tacticsNot = 'alliance' } },
        { after = 'PARTY_FALLEN family:RAISE', add = { sleepAdd('SLEEP', 'DARK_SLEEP') } },
        { before = 'TARGET burst', add = { reraiseSelf() } },
    },
    PLD = { about = 'Shield Bash on every recast (its own hate tool without a /WAR Provoke); /WAR: Provoke on every recast; Cure on the '
            .. 'main tank below 40 % in any party (after its own party); none of its hate tools on the main tank\'s monster.',
        { before = 'TARGET ja:PROVOKE', add = { hateOnRecast('PROVOKE') } },
        { after = 'TARGET spell:FLASH', add = { hateOnRecast('SHIELD_BASH') } },
        { also = 'TARGET ja:PROVOKE', cond = M.NOT_MAIN_TANKS },
        { also = 'TARGET spell:FLASH', cond = M.NOT_MAIN_TANKS },
        { after = 'PARTY family:CURE', add = { cureMainTank('40') } },
    },
    DRK = { about = 'Stun (37), else Weapon Bash (20), in turn when the enemy readies an area move or casts an area spell; Sleep (30) '
            .. 'on an add nobody fights (the mages sleep first), also when the member stands back from the fight.',
        { after = 'SELF ja:SOULEATER', add = { stunArea('spell', 'STUN'), stunArea('ja', 'WEAPON_BASH'), sleepAdd('SLEEP', 'DARK_SLEEP') } },
        { change = 'TARGET spell:STUN', set = { tacticsNot = 'alliance' } },
    },
    BRD = { about = 'Horde Lullaby (27) on an add nobody fights with another add near it, else Foe Lullaby (16), also when the member stands back from the fight; '
            .. '/WHM: Cure on the main tank below 40 % in any party (after its own party);' .. RERAISE_NOTE .. ' (from level 50).',
        { before = 'MELEE family:VALOR_MINUET', add = { sleepAdds('HORDE_LULLABY', 'LIGHT_SLEEP'), sleepAdd('FOE_LULLABY', 'LIGHT_SLEEP') } },
        { after = 'PARTY family:CURE', add = { cureMainTank('40') } },
        { before = 'SELF family:UTSUSEMI', add = { reraiseSelf() } },
    },
    SMN = { about = '/WHM:' .. RERAISE_NOTE .. ' (from level 50).',
        { after = 'PARTY family:CURE', add = { reraiseSelf() } },
    },
    NIN = { about = '/WAR: Provoke on every recast (a member with the party role Tank), not on the main tank\'s monster.',
        { before = 'TARGET ja:PROVOKE', add = { hateOnRecast('PROVOKE') } },
        { also = 'TARGET ja:PROVOKE', cond = M.NOT_MAIN_TANKS },
    },
    BLU = { about = 'Head Butt (12) in turn when the enemy readies an area move or casts an area spell.',
        { after = 'SELF spell:METALLIC_BODY', add = { stunArea('spell', 'HEAD_BUTT', { level = '12' }) } },
    },
    RUN = { about = 'skip Provoke and Flash when the main tank is already on this monster.',
        { also = 'TARGET ja:PROVOKE', cond = M.NOT_MAIN_TANKS },
        { also = 'TARGET spell:FLASH', cond = M.NOT_MAIN_TANKS },
    },
}

-- what a Stock row is, for M.ALLIANCE_DELTA: '<target> <kind>:<name>', or '<target> <kind>' for an action without a name
function M.stock_row_key(r)
    if r.name == nil then
        return string.format('%s %s', tostring(r.target), tostring(r.kind))
    end

    return string.format('%s %s:%s', tostring(r.target), tostring(r.kind), tostring(r.name))
end

-- a copy of a template table with the fields of more added; nil + the name of a field it already has
local function copyWith(t, more)
    local copy = {}
    for k, v in pairs(t) do
        copy[k] = v
    end

    for k, v in pairs(more or {}) do
        if copy[k] ~= nil then
            return nil, k
        end

        copy[k] = v
    end

    return copy
end

-- (0.4.46) the job's Stock Alliance set: its Stock set as it is now, with M.ALLIANCE_DELTA[job] applied. Nothing of the
-- Stock set is changed (every row is a copy). Returns the template, or nil + why: one line per step that does not apply,
-- with the job, the step and the Stock row.
function M.stock_alliance(job)
    local stock = M.STOCK_TEMPLATES[job or '']
    local short = stock ~= nil and stock.name:match('^Stock (.+)$') or nil
    if short == nil then
        return nil, string.format('Stock Alliance %s: there is no Stock set "Stock <job>" for the job', tostring(job))
    end

    local delta = M.ALLIANCE_DELTA[job] or {}
    local list = {}
    for _, r in ipairs(stock.rules) do
        list[#list + 1] = { row = copyWith(r), stock = r }
    end

    -- every step that does not apply is named, not only the first one (a rebase sees them all at once)
    local problems = {}
    for n, step in ipairs(delta) do
        local key = step.before or step.after or step.change or step.also
        local found = {}
        for i, e in ipairs(list) do
            if e.stock ~= nil and M.stock_row_key(e.stock) == key then
                found[#found + 1] = i
            end
        end

        local changed, clash, twin, twinClash
        if step.change ~= nil and #found == 1 then
            changed, clash = copyWith(list[found[1]].row, step.set)
            twin, twinClash = copyWith(list[found[1]].stock, step.twin)
        end

        local why = nil
        if key == nil then
            why = 'the step names no Stock row (before, after, change or also)'
        elseif #found == 0 then
            why = string.format('the Stock %s set has no row "%s" any more (upstream removed it, or changed its target or action): '
                .. 'see what became of that row and change or drop the step', job, key)
        elseif step.change ~= nil and #found > 1 then
            why = string.format('the Stock %s set has %d rows "%s" now, and the step changes one: see which one it is meant for',
                job, #found, key)
        elseif step.change ~= nil and (changed == nil or twin == nil) then
            why = string.format('the Stock row "%s" has a field "%s" of its own now, which the step sets: see what upstream changed '
                .. 'in that row and change the step', key, tostring(clash or twinClash))
        end

        if why ~= nil then
            problems[#problems + 1] = string.format('Stock Alliance %s (M.ALLIANCE_DELTA.%s, step %d: %s "%s"): %s', job, job, n,
                step.before and 'before' or step.after and 'after' or step.also and 'also' or 'change', tostring(key), why)
        elseif step.also ~= nil then
            for _, i in ipairs(found) do
                for _, keys in ipairs(M.COND_SLOTS) do
                    if list[i].row[keys[1]] == nil then
                        list[i].row[keys[1]] = step.cond
                        break
                    end
                end
            end
        elseif step.change ~= nil then
            list[found[1]].row = changed
            if step.twin ~= nil then
                table.insert(list, found[1] + 1, { row = twin })
            end
        else
            local at = step.before ~= nil and found[1] or found[#found] + 1
            for i, r in ipairs(step.add or {}) do
                table.insert(list, at + i - 1, { row = copyWith(r) })
            end
        end
    end

    if #problems > 0 then
        return nil, table.concat(problems, '\n')
    end

    local t = copyWith(stock)
    t.rules = {}
    for _, e in ipairs(list) do
        t.rules[#t.rules + 1] = e.row
    end

    if stock.smnSettings ~= nil then
        t.smnSettings = copyWith(stock.smnSettings)
    end

    local about = stock.about
    if delta.about ~= nil then
        local noteAt = about:find(STOCK_NOTE, 1, true) or (#about + 1)
        about = string.format('%s%s%s%s', about:sub(1, noteAt - 1), ALLY_NOTE, delta.about, about:sub(noteAt))
    end

    t.name, t.stock, t.alliance = string.format('Stock Alliance %s', short), true, true
    t.about = string.format('The Stock set for an alliance: what a member with no Rule Set of its own runs in a formed alliance '
        .. '(in a party it runs the Stock set). %s', about)
    return t
end

-- every job's Stock Alliance set, built now from the Stock sets above. A step that no longer applies leaves that job without
-- one here (the editor then offers none for it) and is listed in M.ALLIANCE_PROBLEMS, which the generator and the tests
-- refuse.
-- (0.4.54) built in a pcall: this runs at every load, also with alliances off, and a Lua error here (an upstream Stock row
-- of a shape the delta code does not expect) would stop the whole add-on from loading. On an error no job has a Stock
-- Alliance set (the editor then offers none) and the error is printed once and kept in M.ALLIANCE_PROBLEMS.
M.ALLIANCE_TEMPLATES, M.ALLIANCE_PROBLEMS = {}, {}
local builtOk, buildErr = pcall(function()
    for job in pairs(M.STOCK_TEMPLATES) do
        local t, why = M.stock_alliance(job)
        M.ALLIANCE_TEMPLATES[job] = t
        for line in (why or ''):gmatch('[^\n]+') do
            M.ALLIANCE_PROBLEMS[#M.ALLIANCE_PROBLEMS + 1] = line
        end
    end

    for job in pairs(M.ALLIANCE_DELTA) do
        if M.STOCK_TEMPLATES[job] == nil then
            M.ALLIANCE_PROBLEMS[#M.ALLIANCE_PROBLEMS + 1] = string.format('Stock Alliance %s: M.ALLIANCE_DELTA has steps for a job with no Stock set', job)
        end
    end
end)
if not builtOk then
    M.ALLIANCE_TEMPLATES = {}
    M.ALLIANCE_PROBLEMS[#M.ALLIANCE_PROBLEMS + 1] = string.format('Stock Alliance sets: not built (%s)', tostring(buildErr))
    print(string.format('[Gambits] The Stock Alliance sets could not be built, so none is offered (the rest of Gambits works): %s', tostring(buildErr)))
end

table.sort(M.ALLIANCE_PROBLEMS)

function M.templates_for(job)
    local out = {}
    for _, t in ipairs(M.TEMPLATES[job or ''] or {}) do
        -- (0.4.5) withoutCap: the version of a template for a server without that cap (Basic Corsair before cor1)
        local hasCap = function(c) return M.cap ~= nil and M.cap(c) end
        if (t.needsCap == nil or hasCap(t.needsCap)) and (t.withoutCap == nil or not hasCap(t.withoutCap)) then
            out[#out + 1] = t
        end
    end

    return out
end

-- (2026-12-06, r65; owner: "only Stock") what the Starter list shows: the job's Stock starter; a job without one (THF, BST),
-- or a server without what the Stock starter needs (needsCap), gets its Basic starters as before
function M.starters_for(job)
    local stock = M.STOCK_TEMPLATES[job or '']
    if stock and (stock.needsCap == nil or (M.cap ~= nil and M.cap(stock.needsCap))) then
        return { stock }
    end

    return M.templates_for(job)
end

-- A new, unsaved Rule Set from a template (a copy: the template itself never changes). A target the server does not offer
-- (an older server without PARTY_LOWEST_HPP) becomes PARTY; a rule with another target or condition it does not offer
-- is left out. Returns the draft, or nil + why.
-- (0.4.23) asStock: the job's Stock set shown as it is (M.open_stock): the same copy, but not "unsaved" until a rule is changed
-- (0.4.43) index may be the template itself (the Stock Alliance set, which is no starter)
function M.new_from_template(job, index, cat, asStock)
    local t = type(index) == 'table' and index or M.starters_for(job)[index or 1]
    if t == nil then
        return nil, 'no template for ' .. tostring(job)
    end

    local offered = {}
    for _, target in ipairs(cat and cat.targets or {}) do
        offered[target] = true
    end

    -- (job expansion) a rule whose target or condition this server does not offer at all (an older server: no
    -- "Check Self -> Act on Enemy", no shadow count) is left out of the copy; Party member, lowest HP becomes Party member
    local function usable(copy)
        if cat and not offered[copy.target] then
            if copy.target ~= 'PARTY_LOWEST_HPP' then
                return false
            end

            copy.target = 'PARTY'
        end

        -- (0.4.62) a server without "The main tank is not on this monster" (cap maintank1) holds those rules back by itself: the
        -- rule stays, only that condition goes
        if cat and cat.conds and cat.conds[M.NOT_MAIN_TANKS] == nil then
            M.drop_cond(copy, M.NOT_MAIN_TANKS)
        end

        for _, p in ipairs(M.cond_pairs(copy)) do -- (F22: every condition)
            if cat and cat.conds and cat.conds[p[1]] == nil then
                return false
            end

            -- (0.4.21) a condition about a subject this server does not have (Its pet without pet1)
            if p[3] ~= nil and M.subject_cap(p[3]) ~= nil and not M.cap(M.subject_cap(p[3])) then -- (0.4.73: a named member too)
                return false
            end
        end

        -- (0.4.21) an action this server does not have (a pet command without pet1, a weapon skill without ws1)
        if M.CAP_KINDS[copy.kind] ~= nil and not M.cap(M.CAP_KINDS[copy.kind]) then
            return false
        end

        -- (0.4.42, alliances) the Stock alliance rows need a server that reads their fields (cap ally1) and turns on the built-in
        -- tactics they are gated on (cap ally2). On an older server a row in play only in such a tactic is left out, and the
        -- others lose their scope and their "not in" gate: there they run exactly as before alliances.
        if (copy.scope ~= nil or copy.tacticsIn ~= nil or copy.tacticsNot ~= nil or copy.turn) and not (M.cap('ally1') and M.cap('ally2')) then
            -- (0.4.58i, F17) the sleep rows on adds have no gate any more: still left out there (an older server has
            -- neither their turns nor "Fought by: nobody")
            if copy.tacticsIn ~= nil or (copy.turn and copy.target == 'ENEMY_ADD') then
                return false
            end

            copy.scope, copy.tacticsNot, copy.turn = nil, nil, nil
        end

        -- (0.3.3) role filters need server version 9: on an older server the rule is kept without them (as before)
        if (copy.rolesIn or copy.rolesOut) and not (S.server and (S.server.version or 0) >= M.ROLE_SERVER) then
            copy.rolesIn, copy.rolesOut = nil, nil
        end

        -- (r67) the role Healer in a filter needs the server's noteco1: without it the Healer part is left out (the rest stays)
        if not M.role_ready('HEALER') then
            for _, key in ipairs({ 'rolesIn', 'rolesOut' }) do
                if copy[key] then
                    local kept = {}
                    for role in string.gmatch(copy[key], '[^%.]+') do
                        if role ~= 'HEALER' then kept[#kept + 1] = role end
                    end
                    copy[key] = #kept > 0 and table.concat(kept, '.') or nil
                end
            end
        end

        return true
    end

    local rules, skipped = {}, 0
    for _, r in ipairs(t.rules) do
        local copy = {}
        for k, v in pairs(r) do
            copy[k] = v
        end

        if usable(copy) then
            rules[#rules + 1] = copy
        else
            skipped = skipped + 1
        end
    end

    if #rules == 0 then
        return nil, 'this server cannot use the template "' .. t.name .. '" (update the server)'
    end

    M.keep_unsaved() -- (beta polish: earlier unsaved edits become the unsaved draft, never lost)
    S.draft = { num = 0, rev = nil, job = job, name = t.name, flags = 'o', dirty = not asStock, rules = rules, template = t.name,
                stockView = asStock and true or nil, allianceView = (asStock and t.alliance) and true or nil }
    S.checks = {}
    if asStock then
        if skipped > 0 then
            say(string.format('%d rule(s) of "%s" are not shown: this server does not offer them yet.', skipped, t.name), 'warn')
        end

        return S.draft
    end

    say(string.format('"%s" loaded as a new Rule Set (not saved). Change it as you like, then Save; assigning it replaces '
        .. 'the mate\'s usual job rules while it is assigned.%s', t.name,
        skipped > 0 and string.format(' %d rule(s) left out: this server does not offer them yet.', skipped) or ''), skipped > 0 and 'warn' or nil)
    return S.draft
end

-- (0.4.23, the owner: "a new player should see rules it can change at once") the Stock set of a job, open in the editor as
-- it is: the rules a member runs with no Rule Set of its own. Nothing is unsaved while it is only looked at; the first
-- change makes it a new Rule Set of the player's own (M.stock_touched), saved and assigned with the usual buttons. The
-- Stock set itself can never be changed. Unsaved edits of another set are kept as the unsaved draft first.
-- (0.4.43) alliance: the job's Stock Alliance set (server cap allyset1), the same way
function M.open_stock(job, cat, alliance)
    local t = M.STOCK_TEMPLATES[job or '']
    if t == nil or not M.cap('stock1') or M.starters_for(job)[1] ~= t then
        return nil
    end

    if alliance then
        t = M.ALLIANCE_TEMPLATES[job or '']
        if t == nil or not M.cap('allyset1') then
            return nil
        end
    end

    local d = M.new_from_template(job, alliance and t or 1, cat, true)
    if d ~= nil then
        S.selectedSet, S.confirmOpen = nil, nil
    end

    return d
end

-- the Stock view was changed: it is a Rule Set of the player's own from here on (true when that just happened)
function M.stock_touched(d)
    if type(d) ~= 'table' or not d.stockView or not d.dirty then
        return false
    end

    local alliance = d.allianceView
    d.stockView, d.allianceView = nil, nil
    if d.name == d.template then
        d.name = string.sub('My ' .. tostring(d.job) .. (alliance and ' alliance rules' or ' rules'), 1, M.NAME_MAX)
    end

    say('This is now a new Rule Set of your own (not saved yet). The ' .. (alliance and 'Stock Alliance' or 'Stock') .. ' set itself is '
        .. 'unchanged: Save keeps yours, and "Back to the Stock set" goes back.')
    return true
end

-- ---------------------------------------------------------------- (0.3.3) Rule Set import / export
-- Sharing a Rule Set: Export gives a SHARE CODE (share_code.lua: "GS1" + letters and digits, e.g. GS1Bq3...), Copy puts
-- it on the clipboard, and the other player pastes it into Import. The code holds the whole set (job, name, every rule
-- with its order, on/off, conditions, song tiers, role filters, action, wait, level and id) and a check number; it is
-- data only (read bit by bit, never run). Import makes a NEW, unsaved Rule Set in the editor - it never replaces a set,
-- never saves, assigns or applies anything; Save then checks it on the server as any other set.
-- Older shared text (GRS1|job|name|count|rules|check, the first 0.3.3 test builds) is still read the same way.
-- Spaces, line breaks and ` (Discord code blocks) around or inside a code or text are ignored.
M.IO_TAG, M.IO_VERSION = 'GRS', 1
M.IO_MAX_TEXT = 16384
M.IO_JOBS = { WAR = true, MNK = true, WHM = true, BLM = true, RDM = true, THF = true, PLD = true, DRK = true, BST = true,
              BRD = true, RNG = true, SAM = true, NIN = true, DRG = true, SMN = true, BLU = true, COR = true, PUP = true,
              DNC = true, SCH = true, GEO = true, RUN = true } -- (optional jobs, 2026-12-26)

-- share_code.lua (given by the shell, else required next to this file); nil when it is missing
function M.share()
    if M.SC == nil then
        local SC = api.share_code
        if type(SC) ~= 'table' then
            local ok, mod = pcall(require, 'share_code')
            SC = ok and type(mod) == 'table' and mod or nil
        end

        M.SC = SC or false
    end

    return M.SC or nil
end

-- the rules of a draft as Save sends them, or nil + why (a rule the editor cannot show exactly is never shared)
local function shareable_texts(d)
    if d == nil or type(d.rules) ~= 'table' or #d.rules == 0 then
        return nil, 'open a Rule Set with at least one rule first'
    end

    if not M.IO_JOBS[d.job or ''] then
        return nil, 'the Rule Set has no known job'
    end

    local name = d.name or ''
    if name == '' or #name > M.NAME_MAX or not string.match(name, '^[%w %-]+$') then
        return nil, 'the name must be 1-' .. M.NAME_MAX .. ' letters, digits, spaces or -'
    end

    -- (0.4.56, review K1) the held rows stay on the server (the editor has only their description), so a code would lose
    -- them: refused, as Duplicate refuses
    if type(d.held) == 'table' and #d.held > 0 then
        return nil, string.format('%s of this set %s alliances, which are switched off on this server, and a share code would '
            .. 'lose %s', M.count_words(#d.held, 'row'), #d.held == 1 and 'needs' or 'need', #d.held == 1 and 'it' or 'them')
    end

    local texts = {}
    for i, r in ipairs(d.rules) do
        if r.opaque then
            return nil, 'rule ' .. i .. ' uses options this editor cannot show, so it cannot be shared exactly'
        end

        local text = M.encode_rule(r)
        if M.decode_rule(text) == nil then
            return nil, 'rule ' .. i .. ' is not complete'
        end

        texts[i] = text
    end

    return texts
end

-- a Rule Set (the editor's draft) -> its share code, or nil + why
function M.export_code(d)
    local texts, why = shareable_texts(d)
    if texts == nil then
        return nil, why
    end

    local SC = M.share()
    if SC == nil then
        return nil, 'share_code.lua is missing from the addon folder'
    end

    local rows = {}
    for i, t in ipairs(texts) do
        rows[i] = M.decode_rule(t) -- (exactly what the code will give back)
    end

    -- (0.4.73) a skillchain partner named by a squad mate's name stays here: the code says "anyone" for it
    S.io = S.io or {}
    S.io.partnersLeft = M.strip_partners(rows)
    -- (0.4.73, 2026-12-31) so does a condition about a member named by name: the name is taken off and that rule is
    -- switched off in the code
    S.io.membersLeft = M.strip_members(rows)
    if S.io.membersLeft > 0 then
        -- a code with no rule switched on is refused by Import ("switch on at least one rule"): say so here, not there
        local on = 0
        for _, row in ipairs(rows) do
            on = on + (row.on ~= false and 1 or 0)
        end

        if on == 0 then
            S.io.membersLeft = 0
            return nil, 'every rule that is switched on names a member of your squad, and a name does not travel: the code would have '
                .. 'no rule switched on. Share it with "You" or another "who" in those rules'
        end
    end

    -- (0.4.73, server cap smnset1) with the Summoner settings a Summoner's set carries (a saved set's, else the ones a code
    -- or a copy brought); not read yet: asked for now, and the code waits
    if M.smnset_waits(d) then
        M.smnset_get(d.num)
        return nil, 'the Summoner settings of this Rule Set are still being read, try again in a moment'
    end

    return SC.encode({ job = d.job, name = d.name, rules = rows, smn = M.smnset_of(d) })
end

-- the older text format (GRS1|...), kept so the editor can still write it for its own tests and comparisons
function M.export_text(d)
    local texts, why = shareable_texts(d)
    if texts == nil then
        return nil, why
    end

    local body = table.concat({ M.IO_TAG .. M.IO_VERSION, d.job, M.name_code(d.name), tostring(#texts), table.concat(texts, ';') }, '|')
    return body .. '|' .. tostring(M.check(body))
end

-- a name no Rule Set of that job in the loaded list has: "Name", else "Name 2", "Name 3" ... (true when renamed)
local function import_name(name, job)
    local taken = {}
    for _, set in ipairs(S.sets or {}) do
        if set.job == job or set.job == nil then
            taken[string.lower(set.name or '')] = true
        end
    end

    if not taken[string.lower(name)] then
        return name, false
    end

    for n = 2, 99 do
        local suffix = ' ' .. n
        local candidate = string.sub(name, 1, M.NAME_MAX - #suffix) .. suffix
        if not taken[string.lower(candidate)] then
            return candidate, true
        end
    end

    return name, false
end

-- the older GRS1 text -> job, name (with spaces), rule texts, or nil + why
local function read_grs1(clean)
    local at = string.find(clean, M.IO_TAG .. '%d+|')
    if at == nil then
        return nil, 'this is not a Gambits share code (it starts with GS1)'
    end

    clean = string.sub(clean, at)
    local version = tonumber(string.match(clean, '^' .. M.IO_TAG .. '(%d+)|'))
    if version ~= M.IO_VERSION then
        return nil, string.format('this Rule Set was shared in format %s; this Gambits reads format %d (update Gambits)',
            tostring(version), M.IO_VERSION)
    end

    if not string.match(clean, '^[%w_%-%.,;|]+$') then
        return nil, 'the text has characters a shared Rule Set never has (it was changed on the way)'
    end

    local f = M.split(clean, '|')
    if #f ~= 6 then
        return nil, 'the text is incomplete or has extra parts (' .. #f .. ' parts, 6 expected): copy all of it again'
    end

    local body = table.concat({ f[1], f[2], f[3], f[4], f[5] }, '|')
    if not string.match(f[6], '^%d+$') or tonumber(f[6]) ~= M.check(body) then
        return nil, 'the check number does not match: the text was cut or changed on the way (copy all of it again)'
    end

    local name = f[3]
    if #name > M.NAME_MAX or not string.match(name, '^[%w_%-]+$') then
        return nil, 'the name must be 1-' .. M.NAME_MAX .. ' letters, digits, spaces or -'
    end

    local texts = f[5] ~= '' and M.split(f[5], ';') or {}
    if tonumber(f[4]) == nil or tonumber(f[4]) ~= #texts then
        return nil, string.format('the text says %s rules but has %d', tostring(f[4]), #texts)
    end

    return f[2], (string.gsub(name, '_', ' ')), texts
end

-- a share code (or older GRS1 text) -> { draft = <a new unsaved set>, warnings = { ... } }, or nil + { problems }
-- cat (optional): the loaded catalog; its checks are used only when it is for the imported set's job
function M.parse_import(text, cat, catJob)
    local problems = {}
    local function fail(why)
        problems[#problems + 1] = why
        return nil, problems
    end

    if type(text) ~= 'string' or string.match(text, '^[%s`]*$') then
        return fail('nothing to import: paste a share code first')
    end

    if #text > M.IO_MAX_TEXT then
        return fail('the text is longer than ' .. M.IO_MAX_TEXT .. ' characters: that is not one Rule Set')
    end

    local clean = string.gsub(text, '[%s`]', '')
    local job, name, texts
    local namesGear = false -- (0.4.76)
    local SC = M.share()
    M.importSmn = nil -- (0.4.73: only a share code carries Summoner settings)
    if SC and SC.looks_like(clean) then
        local set, why = SC.decode(clean)
        if set == nil then
            return fail(why)
        end

        job, name, texts = set.job, set.name, {}
        namesGear = set.gear ~= nil or M.names_gear(set.rules)
        M.importSmn = set.smn   -- (0.4.73, format 18) the Summoner settings it carries
        for i, row in ipairs(set.rules) do
            texts[i] = M.encode_rule(row)
        end
    elseif string.find(clean, M.IO_TAG .. '%d+|') then
        local why
        job, name, texts = read_grs1(clean)
        if job == nil then
            return fail(name)
        end

        namesGear = M.names_gear(nil, texts)
    elseif string.match(clean, '^GS%d') and not SC then
        return fail('share_code.lua is missing from the addon folder: this Gambits cannot read share codes')
    else
        return fail('this is not a Gambits share code (it starts with GS1)')
    end

    if not M.IO_JOBS[job or ''] then
        return fail('unknown job ' .. tostring(job))
    end

    if name == '' or #name > M.NAME_MAX or not string.match(name, '^[%w %-]+$') then
        return fail('the name must be 1-' .. M.NAME_MAX .. ' letters, digits, spaces or -')
    end

    if #texts == 0 or #texts > M.MAX_RULES then
        return fail('a Rule Set has 1-' .. M.MAX_RULES .. ' rules (this one has ' .. #texts .. ')')
    end

    local rules, ids = {}, {}
    for i, t in ipairs(texts) do
        local r = M.decode_rule(t)
        if r ~= nil then
            M.normalize_roles(r) -- (0.3.3) Include + Exclude of one role -> Exclude (what the engine does with it)
        end

        if r == nil then
            problems[#problems + 1] = 'rule ' .. i .. ' is not readable'
        else
            if r.id ~= nil then
                if ids[r.id] then
                    problems[#problems + 1] = 'rule ' .. i .. ' has the same id as rule ' .. ids[r.id]
                end

                ids[r.id] = i
            end

            -- (Bard song tiers) "MARCH.2" is checked here too: without a catalog check_draft cannot tell its kind
            for _, pair in ipairs(M.cond_pairs(r)) do -- (F22: every condition)
                local tierWhy = (pair[1] == 'STATUS' or pair[1] == 'NOT_STATUS') and M.tier_problem(pair[2]) or nil
                if tierWhy then
                    problems[#problems + 1] = string.format('rule %d: %s: %s', i, M.cond_label(pair[1]), tierWhy)
                end
            end

            rules[i] = r
        end
    end

    if #problems > 0 then
        return nil, problems
    end

    -- (0.4.73) a skillchain partner the code names: kept when it is "you" or one of your own members; anything else is
    -- "anyone" here, said as a warning, never a reason to refuse the code
    local partnerNotes = M.import_partners(rules)
    -- (0.4.73, 2026-12-31) a named member the code or text brings: kept when it is "you" or one of your own members and
    -- the server reads it; else taken off and the rule switched off, said as a warning
    local memberNotes = M.import_members(rules)
    for _, text in ipairs(memberNotes) do
        partnerNotes[#partnerNotes + 1] = text
    end

    if namesGear then
        partnerNotes[#partnerNotes + 1] = M.GEAR_MOVED
    end

    local d = { num = 0, rev = nil, job = job, name = name, flags = 'o', dirty = true, rules = rules, imported = true }
    d.smnWant = (job == 'SMN') and M.importSmn or nil -- (0.4.73) its Summoner settings: put on the Rule Set once it is saved
    M.importSmn = nil
    local why = M.check_draft(d, (cat and catJob == job) and cat or nil)
    -- (0.4.73, 2026-12-31) no rule is left switched on because a named member was taken off: that is for the player to put
    -- right in the draft (Save says the same), not a reason to refuse the code. It is check_draft's last test.
    if why == 'switch on at least one rule' and #memberNotes > 0 then
        why = nil
    end

    if why then
        return fail(why)
    end

    local warnings = {}
    for _, text in ipairs(partnerNotes) do
        warnings[#warnings + 1] = text
    end

    local renamed
    d.name, renamed = import_name(d.name, job)
    if renamed then
        warnings[#warnings + 1] = string.format('A %s Rule Set called "%s" exists: the import is named "%s".', job, name, d.name)
    end

    if not (cat and catJob == job) then
        warnings[#warnings + 1] = 'Checked for its form only: the choices of a ' .. job .. ' squad mate are not loaded. Save checks it on '
            .. 'the server; Check shows what a mate would leave out.'
    end

    -- (0.4.73) a code that carries Summoner settings says so before it is imported: they change what every Summoner on the
    -- set does. A server that cannot keep them on a Rule Set: left out, and said
    if d.smnWant ~= nil and not M.smnset_any(d.smnWant) then
        d.smnWant = nil
    end

    if d.smnWant ~= nil and M.smnset_ready() then
        warnings[#warnings + 1] = 'It carries Summoner settings (' .. M.smnset_text(d.smnWant) .. '): set on the Rule Set when you save it, '
            .. 'for every Summoner that uses it.'
    elseif d.smnWant ~= nil then
        warnings[#warnings + 1] = 'It carries Summoner settings (' .. M.smnset_text(d.smnWant) .. '). This server cannot keep them in a '
            .. 'Rule Set, so they are left out.'
        d.smnWant = nil
    end

    return { draft = d, warnings = warnings }
end

-- puts a parsed import into the editor as a new, unsaved Rule Set (nothing saved, assigned or applied)
function M.import_apply(result)
    if type(result) ~= 'table' or type(result.draft) ~= 'table' then
        return false
    end

    local kept = M.keep_unsaved() -- (unsaved edits become the unsaved draft, never lost)
    local dropped = M.strip_reserved(result.draft.rules) -- (0.4.58i, 0.4.58k: this code's report)
    S.draft, S.checks, S.sel = result.draft, {}, 1
    say(string.format('Imported "%s" (%s, %d rules) as a new Rule Set - not saved. Look it over, then Save; it is not assigned '
        .. 'to anyone.%s', result.draft.name, result.draft.job, #result.draft.rules,
        kept and ' Your earlier unsaved changes are kept as the unsaved draft.' or ''))
    M.sleep_note(dropped)
    return true
end

-- Export: the share code of the Rule Set open in the editor (as shown), kept for the Export box; nil + why
function M.export_current()
    local code, why = M.export_code(S.draft)
    S.io = S.io or {}
    if code == nil then
        S.io.code = nil
        say('Not exported: ' .. why, false)
        return nil
    end

    S.io.code, S.io.codeFor = code, S.draft
    say(string.format('Share code for "%s" ready (%d characters)%s. Press Copy Share Code, then paste it into Discord or a '
        .. 'message.%s', tostring(S.draft.name), #code, S.draft.dirty and ', with your unsaved changes as shown' or '',
        -- (0.4.73) a skillchain partner named by a squad mate's name does not travel
        (S.io.partnersLeft or 0) > 0 and ' The skillchain partner\'s name is left out of the code: there it is "anyone".' or ''))
    if (S.io.membersLeft or 0) > 0 then -- (0.4.73, 2026-12-31) a rule was changed for the code: said in gold, in place of the line above
        say(string.format('Share code for "%s" ready (%d characters). %s', tostring(S.draft.name), #code, M.members_left_text(S.io.membersLeft)), 'warn')
    end

    return code
end

-- (0.4.73, 2026-12-31) what Export says when rules name a member of the squad
function M.members_left_text(count)
    return string.format('%s a member of your squad by name. A name does not travel: in the code that condition is about the '
        .. 'rule\'s target and the rule is switched off.', count == 1 and '1 rule names' or (count .. ' rules name'))
end

-- Copy Share Code: true when the clipboard took it
function M.copy_code(code)
    local g = api.imgui
    local ok = code ~= nil and g ~= nil and type(g.SetClipboardText) == 'function' and pcall(g.SetClipboardText, code)
    if ok then
        say('Share code copied to the clipboard.')
    else
        say('The clipboard could not be used: select the code in the box and copy it with Ctrl+C.', 'warn')
    end

    return ok == true
end

local function encodings(rules)
    local out = {}
    for i, r in ipairs(rules) do
        out[i] = M.encode_rule(r)
    end

    return out
end

M.encodings = encodings

local function same_list(a, b)
    if #a ~= #b then
        return false
    end

    for i = 1, #a do
        if a[i] ~= b[i] then
            return false
        end
    end

    return true
end

-- the server's rule texts in the editor's own encoding (so the comparison does not depend on spelling details)
local function normal(texts)
    local out = {}
    for i, text in ipairs(texts) do
        local r = M.decode_rule(text)
        out[i] = r and M.encode_rule(r) or ('?' .. tostring(text))
    end

    return out
end

-- the draft as it was when Save was pressed
local function snapshot(d)
    local known = {}
    for _, set in ipairs(S.sets) do
        known[set.num] = true
    end

    return { num = d.num or 0, job = d.job, name = d.name, rules = encodings(d.rules), known = known }
end

-- the server has (or wrote) the snapshot as set num: update the draft
local function saved(d, snap, num, rev, id)
    -- (0.3.4) did this Save change the RULES, or only the name? A mate that runs the set keeps running the same rules
    -- after a rename, so there is nothing to apply then (the server's own check is made from the rules only).
    d.rulesChanged = d.savedRules == nil or not same_list(d.savedRules, snap.rules)
    d.savedRules = snap.rules
    if S.setCache then
        S.setCache[num] = nil -- (its revision changed: read again when it is opened next)
    end

    d.num, d.rev, d.id, d.flags = num, rev, id, 'o'
    d.dirty = not same_list(encodings(d.rules), snap.rules) or d.name ~= snap.name
    if not d.dirty then
        -- (2026-12-26) a kept unsaved draft of ANOTHER set stays (and is written back: a failed Save may have put this one in its
        -- file); before, any Save threw it away
        local kept = S.restorable
        if kept ~= nil and kept ~= d and not ((kept.num or 0) > 0 and kept.num == num and (kept.id == nil or kept.id == id)) then
            M.save_draft_file(kept)
        else
            M.delete_draft_file()
        end
    end

    -- (0.3.4) every mate that is out and has this set chosen keeps running the rules of its last call: remembered here
    -- for a server that does not report it (one that does says "Apply needed" itself). And what was asked to follow
    -- this Save (Save & Apply, Save, Assign & Apply) runs from M.tick once the editor is free.
    if d.rulesChanged then
        for _, mate in ipairs(S.mates) do
            if mate.out and mate.chosen == num then
                S.needApply[mate.slot] = true
            end
        end
    end

    local follow = S.afterSave
    S.afterSave = nil
    if follow and not d.dirty then
        S.afterSaveRun = { kind = follow.kind, slot = follow.slot, num = num, rulesChanged = d.rulesChanged }
    end

    local m = M.mate()
    if m and M.plan_path() then
        -- (0.4.58e) the server's ok said the number, revision and id: the list is brought up to date here instead of being
        -- read again (one chat line less after every Save; Refresh, a change of member and Delete still read it)
        M.list_saved(d, m)
    elseif m then
        M.load_sets(m.job)
    end
end

-- (0.4.58e) the set just saved, written into the set list (and its kept copy) as the server's list would show it
function M.list_saved(d, m)
    if m == nil or d == nil or d.job ~= m.job or (d.num or 0) <= 0 then
        return
    end

    local entry = { num = d.num, job = d.job, rules = #d.rules + (d.held and #d.held or 0), flags = 'o', rev = d.rev, id = d.id,
                    name = d.name or '' }
    local found = false
    for i, set in ipairs(S.sets) do
        if set.num == d.num then
            S.sets[i], found = entry, true
        end
    end

    if not found then
        S.sets[#S.sets + 1] = entry
        table.sort(S.sets, function(a, b) return (a.num or 0) < (b.num or 0) end)
    end

    S.listCache = S.listCache or {}
    S.listCache[d.job] = S.sets
end

-- The outcome of a save is not known (no answer, a zone change, the server lost the unfinished save, or "stale"):
-- read the set list back and decide from what the server has. Never writes.
-- stale (2026-12-09, Discord mark devlin "Cannot save gambit"): the server refused the save because the set changed since it
-- was loaded. Before, the draft kept the old revision when the set on the server had other rows, so every Save after that was
-- refused the same way and only loading the set again (losing the rows) got out of it. Now the draft takes the server's
-- current revision, and a second Save replaces the set with these rows.
function M.verify_save(d, snap, why, stale)
    S.progress = 'Not sure the save went through (' .. why .. '): checking on the server...'
    local function unresolved(w)
        S.progress = nil
        M.save_draft_file()
        say('Save NOT confirmed: ' .. why .. '; the check failed too (' .. tostring(w) .. '). Your rows are kept. '
            .. 'Press Refresh and look at the list before you save again.', 'warn')
    end

    read_request({ 'list', snap.job }, function(items)
        local cands = {}
        for _, set in ipairs(parse_sets(items)) do
            if snap.num > 0 then
                if set.num == snap.num then
                    cands[#cands + 1] = set.num
                end
            elseif not snap.known[set.num] and set.name == snap.name and set.rules == #snap.rules
                and string.find(set.flags or '', 'o', 1, true) then
                cands[#cands + 1] = set.num
            end
        end

        table.sort(cands, function(a, b) return a > b end)
        local newer = nil -- (stale) the header of this set as the server has it now, with other rows
        local function try(i)
            if cands[i] == nil then
                S.progress = nil
                M.save_draft_file()
                if stale and newer ~= nil and newer.rev ~= nil and S.draft == d and d.num == snap.num then
                    d.rev = newer.rev
                    say(string.format('Not saved: Rule Set %d changed on the server since it was loaded (an earlier save may have '
                        .. 'gone through without an answer). Your rows are kept: press Save again to replace it with them, or '
                        .. 'Refresh to see the server\'s version.', snap.num), false)
                    return
                end

                say('Not saved (checked on the server: ' .. why .. '). Your rows are kept; press Save to try again.', false)
                return
            end

            fetch_set(cands[i], function(hdr, texts)
                if hdr and hdr.name == snap.name and same_list(normal(texts), snap.rules) then
                    S.progress = nil
                    saved(d, snap, hdr.num, hdr.rev, hdr.id)
                    say(string.format('Saved as Rule Set %d (confirmed by reading it back from the server).', hdr.num))
                else
                    if hdr and snap.num > 0 and hdr.num == snap.num then
                        newer = hdr
                    end
                    try(i + 1)
                end
            end, unresolved)
        end

        try(1)
    end, unresolved)
end

-- after (0.3.4): what follows once the server confirmed the Save: { kind = 'apply', slot } (Save & Apply: the mate
-- that runs this set is called again) or { kind = 'assign', slot } (Save, Assign & Apply). nil: Save only. A Save
-- that fails, or whose rows changed again meanwhile, is followed by nothing.
function M.save(after)
    if M.save_blocked() then
        return busy_say()
    end

    S.afterSave = after
    local d = S.draft
    -- (0.3.3) a role saved as both Include and Exclude is saved as Exclude, the way it is shown and the engine reads it
    for _, r in ipairs(d and not d.readonly and d.rules or {}) do
        if not r.opaque then
            M.normalize_roles(r)
        end
    end

    local why = M.check_draft(d, S.cat)
    if why then
        say('Not saved: ' .. why, false)
        return false
    end

    if d.readonly then
        say('This Rule Set cannot be changed here. Use Copy to make your own.', false)
        return false
    end

    local token = next_id()
    local lines, perr = M.pack(d, token)
    if not lines then
        say('Not saved: ' .. perr, false)
        return false
    end

    local snap = snapshot(d)
    local job
    job = {
        id = token, lines = lines,
        on_line = function(f, cur)
            if f[3] == 'ack' then
                if tonumber(f[4]) ~= cur.index then
                    return nil -- an answer to an earlier copy of another part: ignore it
                end

                if cur.index == #lines and #lines > 1 then
                    job.lost = true -- the last part, only acknowledged: the server lost the earlier parts
                    job.error = 'the server lost the unfinished save'
                    return 'fail'
                end

                S.progress = string.format('Saving... %s/%d', f[4], #lines)
                return 'next'
            elseif f[3] == 'ok' then
                job.result = { tonumber(f[4]), f[5], f[6] }
                -- (0.4.58b, server cap savenow1) the server gives the new rules to every member that runs the set and then
                -- says who (GSQ|n|now|<count>|<Names>): wait for that line; it is saved already, so never sent again
                if M.plan_path() then
                    job.idempotent = false
                    S.progress = 'Saved. Giving the new rules to the members that run it...'
                    return nil
                end

                return 'done'
            elseif f[3] == 'now' and job.result then
                job.now = M.now_text(f[4], f[5])
                return 'done'
            elseif f[3] == 'err' then
                job.code = f[4]
                job.error = f[5] or f[4] or 'error'
                return 'fail'
            end
        end,
        on_done = function()
            S.progress = nil
            saved(d, snap, job.result[1], job.result[2], job.result[3])
            if M.plan_path() then
                M.plan_saved(d, job.now)
            elseif S.afterSaveRun then
                say(string.format('Saved as Rule Set %d (server confirmed). %s', job.result[1],
                    S.afterSaveRun.kind == 'assign' and 'Assigning...' or 'Applying...'))
            else
                say(string.format('Saved as Rule Set %d (server confirmed). A mate that runs it keeps its earlier rules until it '
                    .. 'is called again (Apply).', job.result[1]))
            end
        end,
        on_fail = function(failWhy, kind)
            if job.result and job.code == nil then
                -- (0.4.58b) saved (the ok came), but the line saying who uses it now did not
                S.progress = nil
                saved(d, snap, job.result[1], job.result[2], job.result[3])
                M.plan_saved(d, nil)
                return
            end

            if kind == 'unknown' or job.lost or job.code == 'stale' then
                M.verify_save(d, snap, failWhy, job.code == 'stale') -- it may have been written: look before saying anything
                return
            end

            S.progress = nil
            M.save_draft_file()
            say('Not saved: ' .. failWhy .. '. Your rows are kept.', false)
        end,
    }
    S.progress = string.format('Saving... 0/%d', #lines)
    return M.enqueue(job)
end

-- (0.4.58b, plans; server cap savenow1) after a Save: one line that says what happened, the members read again (what each
-- runs now) and the plan facts asked again (the set may be a new number)
function M.plan_saved(d, nowText)
    say(string.format('Saved "%s". %s', tostring(d.name), nowText or 'Who uses it now was not reported: Refresh (under Options) shows it.'),
        nowText ~= nil and true or 'warn')
    -- (0.4.58e) the plan facts are asked again only for a set that got its number now (a new one); a set saved again keeps
    -- its plans. What each member runs is read again as a quiet question: the now line said who took the rules already.
    if S.planInfo ~= nil and S.planInfo.num ~= d.num then
        S.planInfo.key = nil
    end

    M.read_mates(function() end, function() end, true)
end

-- (fix pass, C4) the plans the server took a deleted set out of: GSQ|n|ok|<num>|-|-|<plans, comma separated, or ->. {} for
-- '-' (no plan used it), nil from an older server (no 7th field)
function M.deleted_plans(f)
    local v = f[7]
    if v == nil or v == '' then
        return nil
    end

    local out = {}
    for name in string.gmatch(v == '-' and '' or tostring(v), '[^,]+') do
        out[#out + 1] = name
    end

    return out
end

-- (fix pass, B2) a list of plan names in words: "General", "General and Kirin", "General, Kirin and Burn"
function M.names_text(list)
    if #list <= 1 then
        return tostring(list[1] or '')
    end

    return table.concat(list, ', ', 1, #list - 1) .. ' and ' .. list[#list]
end

-- (fix pass, B2 / C4) what a delete did. On the plan path the plans the server took the set out of (its answer names them;
-- an older server: what the window knew); on the old paths the release's sentence
function M.deleted_text(num, plans)
    if not M.plan_path() then
        return 'Rule Set ' .. num .. ' deleted (server confirmed). A mate that used it goes back to its job rules.'
    elseif plans == nil then
        return string.format('Rule Set %d deleted (server confirmed). A member that ran it in a plan uses its automatic gambit now.', num)
    elseif #plans == 0 then
        return string.format('Rule Set %d deleted (server confirmed).', num)
    end

    return string.format('Rule Set %d deleted (server confirmed). Taken out of the plan%s %s: those members use their automatic gambit now.',
        num, #plans == 1 and '' or 's', M.names_text(plans))
end

-- (fix pass, B2) the line beside "Really delete?" on the plan path: which plans use the set (known only for the set open
-- in the editor: its pln answer)
function M.delete_confirm_text(num)
    local info = S.planInfo
    if info == nil or info.num ~= num or info.uses == nil then
        return 'A plan that uses it goes back to the automatic choice for that member.'
    elseif #info.uses == 0 then
        return 'No plan uses it.'
    end

    return string.format('Used by the plan%s %s: %s back to the automatic choice for those members.', #info.uses == 1 and '' or 's',
        M.names_text(info.uses), #info.uses == 1 and 'it goes' or 'they go')
end

function M.delete_set(num, rev)
    if M.busy() then
        return busy_say()
    end

    local token = next_id()
    local job
    -- (fix pass) the plans known to use it before (the plan path's pln answer), for the message when the server names none
    local knownUses = (M.plan_path() and S.planInfo ~= nil and S.planInfo.num == num and S.planInfo.uses ~= nil) and S.planInfo.uses or nil
    local function deleted()
        S.setCache[num] = nil
        say(M.deleted_text(num, job.plans or knownUses))
        if S.draft and S.draft.num == num then
            S.draft = nil
        end

        local m = M.mate()
        if m then
            M.load_sets(m.job)
        end
    end

    job = {
        id = token, lines = { string.format('/say !gsq del %s %d %s', token, num, rev or '-') },
        on_line = function(f)
            if f[3] == 'ok' then
                job.plans = M.deleted_plans(f)
                return 'done'
            elseif f[3] == 'err' then
                job.error = f[5] or f[4]
                return 'fail'
            end
        end,
        on_done = deleted,
        on_fail = function(why, kind)
            if kind ~= 'unknown' then
                say('Not deleted: ' .. why, false)
                return
            end

            local job2 = S.sets[1] and S.sets[1].job or (M.mate() and M.mate().job)
            S.progress = 'Not sure the delete went through: checking on the server...'
            read_request({ 'list', job2 }, function(items)
                S.progress = nil
                for _, set in ipairs(parse_sets(items)) do
                    if set.num == num then
                        say('Not deleted (checked on the server: ' .. why .. ').', false)
                        return
                    end
                end

                deleted()
            end, function(w)
                S.progress = nil
                say('Delete NOT confirmed: ' .. why .. '; the check failed too (' .. tostring(w) .. '). Press Refresh.', 'warn')
            end)
        end,
    }
    return M.enqueue(job)
end

function M.check_set(slot, num)
    S.checks = {}
    read_request({ 'chk', tostring(slot), tostring(num) }, function(items, endFields)
        for _, f in ipairs(items) do
            if f[3] == 'chk' then
                S.checks[tonumber(f[4]) or 0] = f[5]
            end
        end

        local n = 0
        for _ in pairs(S.checks) do
            n = n + 1
        end

        -- (version 4) the levels it was checked at: the summoned mate's current ones, Level Sync included
        local m = M.mate()
        local at = ''
        local lvl, sub, subLvl = tonumber(endFields and endFields[5] or ''), endFields and endFields[6], tonumber(endFields and endFields[7] or '')
        if lvl then
            at = string.format(' (checked at %s\'s current level: %s %d%s%s)', m and m.name or 'the mate', m and m.job or '', lvl,
                (sub and sub ~= '-') and string.format(' / %s %d', sub, subLvl or 0) or '',
                (m and m.level and lvl < m.level) and ', Level Sync' or '')
        end

        say((n == 0 and 'Check: the mate can use every rule now.' or ('Check: ' .. n .. ' rule(s) left out for this mate now (see the rows).')) .. at)
    end, function(why, kind, job)
        if job and job.code == 'notout' then
            -- the server checks with the mate's current levels and sub job, so it must be summoned; the set was not judged
            local m = M.mate()
            local who = m and m.name or 'the squad mate'
            say(string.format('Summon %s before checking this Rule Set. (Check uses %s\'s current level and sub job; '
                .. 'this is not a problem in the set.)', who, who), 'warn')
            return
        end

        say('Check: ' .. why, false)
    end)
end

-- (beta polish) the name of a Rule Set by its number, from the server's list for the mate's job (S.sets, read with
-- "list"); "Rule Set #n" when it is not in that list (another job's set, not loaded yet)
-- (0.4.43, server cap allyset1) the chosen number of the built-in Stock Alliance set ("!squad ruleset <slot> alliance")
M.ALLY_NUM = -1
function M.set_label(num)
    -- (0.4.54) without allyset1 (alliances switched off, or an older server) the server runs -1 as 0: the plain Stock set
    if num == nil or num == 0 or (num == M.ALLY_NUM and not M.cap('allyset1')) then
        return M.defaults_word()
    elseif num == M.ALLY_NUM then
        return 'Stock Alliance set'
    end

    for _, set in ipairs(S.sets or {}) do
        if set.num == num and set.name and set.name ~= '' then
            return set.name
        end
    end

    return 'Rule Set #' .. tostring(num)
end

-- Assign: "!squad ruleset <slot> <num|off>" (no GSQ answer; setting a value twice is harmless), confirmed only by
-- reading the mate's chosen set back from the server. thenApply (beta polish, "Assign & Apply" / "Restore default job
-- rules"): once confirmed, and only when the mate is summoned, the existing Apply (!squad reapply) runs by itself.
-- (fix pass, B4) useFor: "Use for" on the plan path, where the server gives the member the set at once: the message says that
function M.assign(slot, num, thenApply, useFor)
    if M.busy() then
        return busy_say()
    end

    local want, rounds = num or 0, 0
    local what = num and M.set_label(num) or ('its ' .. M.defaults_word())
    local assign_round
    local function readback()
        S.progress = 'Assigning: reading it back from the server...'
        M.read_mates(function(mates)
            local m = mate_by_slot(mates, slot)
            if m and m.chosen == want then
                S.progress = nil
                if thenApply and m.out then
                    -- (M.tick starts Apply once the queue is free; 0.3.4: for this mate, with the squad as it was just
                    -- read, so it is not asked for a second time)
                    S.pendingApply = { slot = slot, mates = mates }
                    say(string.format('%s now uses %s (server confirmed). Applying...', m.name, what))
                elseif thenApply then
                    say(string.format('%s now uses %s (server confirmed). %s is not summoned: it applies when called.', m.name, what, m.name))
                elseif useFor then
                    say(string.format('%s now uses %s (server confirmed). %s', m.name, what,
                        m.out and (m.name .. ' uses it now.') or (m.name .. ' uses it when it is next out.')))
                else
                    say(string.format('%s now uses %s (server confirmed). %s', m.name, what,
                        M.stays(m) and 'It takes it at once.' or ('It applies when ' .. m.name .. ' is called again.')))
                end
            elseif rounds < 2 then
                assign_round()
            else
                S.progress = nil
                -- (unified gambits) a bot's slot is its character id: name it, not the number
                say(string.format('Not assigned: the server still shows %s for %s.', m and (m.chosen > 0 and ('Rule Set ' .. m.chosen)
                    or 'the job rules') or 'no mate', m and m.name or string.format('slot %d', slot)), false)
            end
        end, function(why)
            S.progress = nil
            say('Assign NOT confirmed: ' .. why .. '. Press Refresh to see what the mate uses.', 'warn')
        end)
    end

    assign_round = function()
        rounds = rounds + 1
        S.progress = 'Assigning ' .. what .. '...'
        M.enqueue({
            id = 'assign', noreply = true, idempotent = true,
            lines = { string.format('/say !squad ruleset %d %s', slot, (num == M.ALLY_NUM and 'alliance') or (num and tostring(num)) or 'off') },
            on_done = readback,
            on_fail = function(why, kind)
                if kind == 'unknown' then
                    readback() -- the server may have it anyway: look
                else
                    S.progress = nil
                    say('Not assigned: ' .. why, false)
                end
            end,
        })
    end

    assign_round()
    return true
end

-- (beta polish) Assign & Apply: the selected SAVED Rule Set. An unsaved edit of that same set is not what would be
-- assigned, so it is refused with a message instead of being saved or ignored silently.
function M.assign_apply(slot, num)
    local d = S.draft
    if num ~= nil and d and d.dirty and not d.readonly and d.num == num then
        say(string.format('%s has unsaved changes. Save first: Assign & Apply uses the saved Rule Set.', M.set_label(num)), 'warn')
        return false
    end

    return M.assign(slot, num, true)
end

-- (0.4.36, 2026-12-12, Discord Dragus) a member that stays for an Apply: a squad mate that is a character (the server says
-- so), a bot, you. It takes its new rules where it stands, so nobody waits for it to leave and come back.
function M.stays(m)
    return m ~= nil and (m.stays == true or m.kind == 'bot' or m.kind == 'me')
end

-- Apply: "!squad reapply" sends the mates that are out away and calls them again (it must not run twice, so it is sent
-- again only when the game client refused it). Confirmed by reading back that they left and came back.
-- (0.3.4) opts.slot: the mate the Apply is for. When the server said it can (capability reapply1) only that mate is
--   re-called with "!squad reapply <slot>" and the others stay out; an older server gets the squad-wide line, and the
--   messages then say that the whole squad was called again. opts.mates: the squad as it was read a moment ago (the
--   read-back of Assign), so it is not asked for a second time.
-- Nothing is reported as applied before the server's own answer shows it.
function M.apply(opts)
    opts = opts or {}
    if M.busy() or S.apply ~= nil then
        return busy_say()
    end

    local function start(mates)
        local out = {}
        for _, m in ipairs(mates) do
            if m.out then
                out[#out + 1] = m
            end
        end

        local one = opts.slot and mate_by_slot(mates, opts.slot) or nil
        if opts.slot ~= nil and (one == nil or not one.out) then
            S.progress = nil
            say(string.format('%s is not summoned: nothing to apply now. The Rule Set applies when it is called.',
                one and one.name or 'That squad mate'), 'warn')
            return
        end

        if #out == 0 then
            S.progress = nil
            say('No squad mate is out. Call one first; the assignment applies when it is called.', false)
            return
        end

        local single = one ~= nil and M.cap('reapply1')
        local gone, others = out, {}
        if single then
            gone = { one }
            for _, m in ipairs(out) do
                if m.slot ~= one.slot then
                    others[#others + 1] = m
                end
            end
        end

        -- (0.4.36) those that are called again, and those that take it where they stand. A squad-wide Apply reaches your squad
        -- mates only, never you or the bots
        local leave, stay = {}, {}
        for _, m in ipairs(gone) do
            if not M.stays(m) then
                leave[#leave + 1] = m
            elseif m.kind == nil or m.kind == 'mate' or m == one then
                stay[#stay + 1] = m
            end
        end

        S.progress = #leave == 0 and 'Applying: new rules, nobody has to leave...'
            or single and ('Applying: sending ' .. one.name .. ' off...') or 'Applying: sending the squad off...'
        M.enqueue({
            id = 'apply', noreply = true, idempotent = false,
            lines = { single and string.format('/say !squad reapply %d', one.slot) or '/say !squad reapply' },
            on_done = function()
                local t = now()
                S.apply = { phase = #leave > 0 and 1 or 2, at = t + (#leave > 0 and 1.0 or M.APPLY_STAY), out = leave, stay = stay,
                            others = others, single = single, target = one, sentAt = t, tries = 0,
                            back = t + M.APPLY_RECALL + M.APPLY_GAP * (#leave - 1) + 2.0 }
            end,
            on_fail = function(why, kind)
                S.progress = nil
                if kind == 'rejected' then
                    say('Not applied: ' .. why .. '.', false)
                else
                    say('Apply NOT confirmed: ' .. why .. '. Press Refresh to see where your mates are before you try again.', 'warn')
                end
            end,
        })
    end

    if opts.mates then
        start(opts.mates)
        return true
    end

    S.progress = 'Applying: checking which mates are out...'
    M.read_mates(start, function(why)
        S.progress = nil
        say('Not applied: could not read your squad (' .. why .. ').', false)
    end)
    return true
end

local function names(list)
    local out = {}
    for _, m in ipairs(list) do
        out[#out + 1] = m.name
    end

    return table.concat(out, ', ')
end

-- (0.3.4) what the server reports for a mate that came back: text, ok (true: runs as chosen; 'warn': look at it)
function M.live_result(cur)
    local live = cur and cur.live
    if live == nil then
        return nil
    end

    if live.state == 'set' then
        return string.format('%s now runs %s (server confirmed)%s.', cur.name, M.set_label(live.num),
            live.dropped > 0 and string.format('; %d of its rules cannot be used at this level or job and are left out', live.dropped) or ''), true
    elseif live.state == 'job' then
        return string.format('%s now runs its %s (server confirmed).', cur.name, M.defaults_word()), true
    elseif live.state == 'fallback' then
        return string.format('%s is back on its %s: %s.', cur.name, M.defaults_word(), M.LIVE_FB[live.fb] or 'the chosen Rule Set could not be used'), 'warn'
    elseif live.state == 'pending' then
        return string.format('%s is back, but the server still reports Apply needed (%s).', cur.name, M.LIVE_WHY[live.why] or 'the settings changed'), 'warn'
    elseif live.state == 'addon' then
        return string.format('An add-on runs %s: Squads and Rule Sets do not.', cur.name), 'warn'
    end

    return nil
end

-- (0.3.4) Is what the editor knows about the mates still true? The live state is the server's, read with the mates
-- answer; it gets old when the window was closed for a while, when another mate is looked at later, and when
-- something is changed outside the editor (the Squads menu, a line typed in chat). There is no polling: the state is
-- marked "not sure" on those occasions, the bar says "Checking" instead of a state it cannot stand for, and ONE mates
-- request is sent when the editor is shown and free.
--   M.live_recheck(olderThan): marks it; with a number only when the last answer is older than that many seconds.
--   Returns true when it was marked. A server without the "live" capability is never asked (the editor claims
--   nothing about it anyway).
function M.live_recheck(olderThan)
    if not S.server or not M.cap('live') then
        return false
    end

    if olderThan ~= nil and S.liveAt ~= nil and now() - S.liveAt < olderThan then
        return false
    end

    S.liveUnsure, S.liveFailed = true, nil
    return true
end

function M.live_read(quiet, after)
    if S.liveReading then
        if after then
            S.liveAfter = after -- (0.4.58g: the read under way answers it too)
        end

        return
    end

    S.liveReading = true
    S.liveAfter = after
    M.read_mates(function()
        S.liveReading = false
        local fn = S.liveAfter
        S.liveAfter = nil
        if fn then
            fn()
        end
    end, function()
        S.liveAfter = nil
        if S.choiceCheck ~= nil then
            S.choiceCheck = nil -- (0.4.58g: no answer: the set shown stays; the bar says "Not confirmed")
        end

        -- no answer: not asked again by itself (Refresh, or the next occasion, asks); the bar says "Not confirmed"
        S.liveReading, S.liveUnsure, S.liveFailed = false, nil, true
    end, quiet)
end

local function live_tick()
    if not S.liveUnsure or S.liveReading or S.apply ~= nil or S.pendingApply or S.afterSaveRun or T.busy() then
        return
    end

    if S.shownAt == nil or now() - S.shownAt > 1.0 then
        return -- (the editor is not on screen: asked when it is shown again)
    end

    M.live_read()
end

-- The Squads menu's own answer from the server passes by in the chat stream ("squadpanel:rs|<slot>|<state>|<why>|
-- <live set>|<name>|<chosen set>|..."): the server's word on what each mate runs, asked for by the menu after every
-- change made there. It is only used to NOTICE a change: when a mate's line is not what it was the last time (or, the
-- first time, not what the editor knows), the editor asks its own question again. Nothing is taken over from the line.
function M.panel_seen(text)
    if type(text) ~= 'string' or not S.server then
        return
    end

    -- ("d|" before it: a changed line of a short answer, servermenu 1.78)
    local line = string.match(text, 'squadpanel:d?|?rs|(.*)$')
    if line == nil then
        return
    end

    local slot, state, num, chosen = string.match(line, '^(%d+)|(%a+)|[^|]*|(%d+)|[^|]*|(%d+)|')
    slot = tonumber(slot)
    if slot == nil then
        return
    end

    S.panelRs = S.panelRs or {}
    local sig = state .. '|' .. num .. '|' .. chosen
    local before = S.panelRs[slot]
    S.panelRs[slot] = sig
    if before == sig then
        return
    end

    if before == nil then
        local m = mate_by_slot(S.mates, slot)
        if m ~= nil and m.live ~= nil and m.live.state == state and m.live.num == tonumber(num) and (m.chosen or 0) == tonumber(chosen) then
            return
        end
    end

    M.live_recheck()
    if M.plan_path() and S.planInfo ~= nil then
        -- (0.4.58j) a member's set changed in the Squads menu: the plan facts may have too. Asked again within 30 s, once for a
        -- burst of changes (a plan loaded changes every member's line at once)
        S.planInfo.at = math.min(S.planInfo.at or 0, now() - M.PLAN_INFO_EVERY + 30)
    end
end

-- (0.4.58k) the plan words that change a plan or what its members run (alliance_plans.lua commands): load, new, save, delete,
-- rename, import, preset, member, slot, tactic, default. Not: ui, check, show, list, inforce, code, export, macros, call,
-- camprow, role (they ask, or change nothing the window shows)
M.PLAN_CHANGE_VERBS = { load = true, new = true, save = true, delete = true, rename = true, import = true, preset = true, member = true,
                        slot = true, tactic = true, default = true }

-- (0.4.58j, plans path) the player's own words in chat that change what members run or the plan in use: what members run and
-- the plan facts are asked again (one read each), instead of waiting for the 120 s timers
function M.command_seen(line)
    if not M.plan_path() or type(line) ~= 'string' or T.owns(line) then
        return
    end

    -- (0.4.58k, review) only words that CHANGE what members run or the plan in use; never the asking forms (the Squads menu
    -- types "!squad plan ui ..." every few seconds when it cannot use the packet: those caused a read each time)
    local l = string.lower(line)
    local verb = string.match(l, '!squad%s+plan%s+(%a+)') or string.match(l, '^/p%s+plan%s+(%a+)') or string.match(l, '^/party%s+plan%s+(%a+)')
    if string.match(l, '!squad%s+ruleset%s') or string.match(l, '!bots%s+gambit%s') or (verb ~= nil and M.PLAN_CHANGE_VERBS[verb]) then
        M.live_recheck()
        if S.planInfo ~= nil then
            S.planInfo.at = 0
        end
    end
end

-- the two Apply read-backs (sent off, then back); run from M.tick
local function apply_tick()
    local a = S.apply
    if a == nil or a.reading or now() < a.at or T.busy() then
        return
    end

    a.reading = true
    M.read_mates(function(mates)
        a.reading = false
        local still, missing = {}, {}
        -- (0.4.36) who stayed and still reports the rules from before
        local waiting = {}
        for _, m in ipairs(a.stay or {}) do
            local cur = mate_by_slot(mates, m.slot)
            if cur and cur.out and cur.live and cur.live.state == 'pending' then
                waiting[#waiting + 1] = m
            end
        end

        for _, m in ipairs(a.out) do
            local cur = mate_by_slot(mates, m.slot)
            if cur and cur.out then
                still[#still + 1] = m
            else
                missing[#missing + 1] = m
            end
        end

        if a.phase == 1 then
            -- (0.3.4) one mate was asked for: did any of the others leave too? Then the server called the whole squad
            -- again (or they were sent off by hand), and the editor must not say that only one mate was re-called.
            for _, m in ipairs(a.others or {}) do
                local cur = mate_by_slot(mates, m.slot)
                if not (cur and cur.out) then
                    a.wide = true
                end
            end

            if #still == 0 then
                a.phase, a.at = 2, a.back
                S.progress = 'Applying: calling ' .. names(a.out) .. ' again...'
            else
                S.apply, S.progress = nil, nil
                local cur = a.target and mate_by_slot(mates, a.target.slot)
                if cur and cur.live and cur.live.state == 'addon' then
                    say(string.format('Not applied: an add-on owns %s, so Squads does not call it again.', cur.name), 'warn')
                else
                    say('Apply NOT confirmed: ' .. names(still) .. ' did not leave. Press Refresh before you try again.', 'warn')
                end
            end
        elseif #missing == 0 and #waiting > 0 then
            if a.tries < 3 then
                a.tries, a.at = a.tries + 1, now() + 3.0
                S.progress = 'Applying: waiting for ' .. names(waiting) .. ' to take the new rules...'
            else
                S.apply, S.progress = nil, nil
                say('Apply NOT confirmed: the server still reports the earlier rules for ' .. names(waiting) .. '. Press Refresh in a moment.', 'warn')
            end
        elseif #missing == 0 then
            S.apply, S.progress = nil, nil
            for _, list in ipairs({ a.out, a.stay or {} }) do
                for _, m in ipairs(list) do
                    S.needApply[m.slot] = nil
                end
            end

            local scope = ''
            if #a.out == 0 then
                scope = '' -- (nobody was called again)
            elseif a.single and not a.wide then
                scope = #a.others > 0 and ' The other mates stayed out.' or ''
            elseif a.single and a.wide then
                scope = ' The other mates left as well: the whole squad was called again.'
            elseif a.target and #a.out > 1 then
                -- an older server: there is only the squad-wide Apply, and the message says what it did
                scope = string.format(' This server cannot call one mate alone: every mate that was out was called again (%s).', names(a.out))
            end

            local text, ok = M.live_result(a.target and mate_by_slot(mates, a.target.slot) or nil)
            if text then
                say('Applied: ' .. text .. scope, ok == true and true or 'warn')
            else
                local done = {}
                if #a.out > 0 then
                    done[1] = names(a.out) .. ' called again with the chosen Rule Sets'
                end

                if #(a.stay or {}) > 0 then
                    done[#done + 1] = names(a.stay) .. (#a.stay == 1 and ' takes its' or ' take their') .. ' new rules'
                end

                say('Applied: ' .. table.concat(done, '; ') .. ' (server confirmed).' .. scope)
            end
        elseif a.tries < 2 then
            a.tries, a.at = a.tries + 1, now() + 3.0
        else
            S.apply, S.progress = nil, nil
            say('Apply NOT confirmed: ' .. names(missing) .. ' sent off but not back yet. Press Refresh in a moment.', 'warn')
        end
    end, function(why)
        S.apply, S.progress = nil, nil
        say('Apply NOT confirmed: ' .. why .. '. Press Refresh.', 'warn')
    end)
end

-- (0.3.4) what follows a Save that was started with "Save & Apply" or "Save, Assign & Apply": run from M.tick once
-- the Save is confirmed and the editor is free. p = { kind, slot, num, rulesChanged }
function M.run_after_save(p)
    local m = mate_by_slot(S.mates, p.slot)
    if m == nil then
        return
    end

    if p.kind == 'assign' then
        M.assign(p.slot, p.num, true)
    elseif p.kind == 'apply' then
        if not p.rulesChanged then
            -- only the name changed: the mate runs the same rules, the server reports nothing to apply
            S.needApply[p.slot] = nil
            say(string.format('Saved (only the name changed: %s runs the same rules, nothing to apply).', m.name))
            return
        end

        M.apply({ slot = p.slot })
    end
end

-- ---------------------------------------------------------------- what each rule is doing now (0.4.40, server cap rulestat1)
-- While the set a member runs is open here and the window is on screen, the server is asked every few seconds what its engine
-- noted for each rule: the line under the rule says when it was used last, or why it is not used now.
M.RULE_STATUS_EVERY = 5   -- seconds between two questions
M.RULE_STATUS_AGAIN = 30  -- after a "no" from the server, or two in a row without a whole answer (one lost line: asked again as usual)
M.RULE_STATUS_OLD   = 30  -- an older answer is not shown: long enough for one question that got no answer (about 12 s) and the next

-- the member and set whose status fits what is open in the editor: a key, or nil. Unsaved changes move the rows, so nothing
-- is shown then
function M.rule_status_key()
    local m, d = M.mate(), S.draft
    if not M.cap('rulestat1') or m == nil or d == nil or d.dirty or S.browse ~= nil or not m.out or S.liveUnsure or S.liveFailed then
        return nil
    end

    local live = m.live
    local runs = live ~= nil and (d.stockView and (live.state == 'job' or live.state == 'fallback') and d.job == m.job
        and (d.allianceView == true) == (m.builtin == 'alliance')
        or (not d.stockView and live.state == 'set' and (d.num or 0) > 0 and live.num == d.num))
    return runs and (tostring(m.slot) .. ':' .. (d.stockView and 0 or d.num)) or nil
end

-- "row:state:argument:used:target;..." of the rst lines -> { [row] = { state, arg, used, target } }, or nil + why
function M.parse_rule_status(items)
    local rows = {}
    for _, f in ipairs(items) do
        if f[3] ~= 'rst' then
            return nil, 'a line of the rule status was not readable'
        end

        for _, entry in ipairs(split(f[4] or '', ';')) do
            local p = split(entry, ':')
            local row, state = tonumber(p[1]), tonumber(p[2])
            if row == nil or state == nil or rows[row] ~= nil then
                return nil, 'the rule status was cut or changed'
            end

            rows[row] = { state = state, arg = tonumber(p[3]) or 0, used = tonumber(p[4]), target = p[5] ~= '' and p[5] or nil }
        end
    end

    return rows
end

function M.rule_status_read(key)
    local m = M.mate()
    S.rst = S.rst or {}
    S.rst.askedAt, S.rst.askedKey = now(), key
    read_request({ 'rst', tostring(m.slot) }, function(items, endFields)
        local rows, why = M.parse_rule_status(items)
        if rows == nil then
            return false, why
        end

        S.rst.key, S.rst.at, S.rst.rows = key, now(), rows
        S.rst.set, S.rst.total = tonumber(endFields[5]), tonumber(endFields[6])
        S.rst.looked, S.rst.failed, S.rst.lost = tonumber(endFields[7]), nil, nil
    end, function(_, _, job)
        -- (said nowhere: the last answer stays until it is too old, and it is asked again)
        S.rst.lost = (S.rst.lost or 0) + 1
        S.rst.failed = (type(job) == 'table' and job.code ~= nil) or S.rst.lost >= 2
    end, nil, true)
end

local function rule_status_tick()
    if S.hideRuleStatus or T.busy() or S.apply ~= nil or S.pendingApply or S.afterSaveRun or S.shownAt == nil or now() - S.shownAt > 1.0 then
        return
    end

    local key = M.rule_status_key()
    if key == nil then
        return
    end

    local rst = S.rst
    if rst == nil or rst.askedKey ~= key or now() - rst.askedAt >= (rst.failed and M.RULE_STATUS_AGAIN or M.RULE_STATUS_EVERY) then
        M.rule_status_read(key)
    end
end

-- the status of rule i of the open set, or nil when it is not known for exactly this set
function M.rule_status(i)
    local rst, d = S.rst, S.draft
    if rst == nil or rst.rows == nil or S.hideRuleStatus or d == nil or rst.key ~= M.rule_status_key() or now() - rst.at > M.RULE_STATUS_OLD
        or rst.set ~= (d.stockView and 0 or d.num) then
        return nil
    end

    -- (0.4.55) a server that counts the held rows answers by position in the whole set
    local heldCount = d.held and #d.held or 0
    if rst.total == #d.rules then
        return rst.rows[i]
    elseif heldCount > 0 and rst.total == #d.rules + heldCount then
        return rst.rows[M.set_position(d, i)]
    end

    return nil
end

-- how many of the open set's rules have a status line now (they take a row each in the list)
function M.rule_status_lines()
    local n = 0
    for i, r in ipairs(S.draft and S.draft.rules or {}) do
        if r.on ~= false and not r.opaque and M.rule_status(i) ~= nil then
            n = n + 1
        end
    end

    return n
end

local function ago(seconds)
    if seconds < 60 then
        return string.format('%d s ago', seconds)
    elseif seconds < 3600 then
        return string.format('%d min ago', math.floor(seconds / 60))
    end

    return 'over an hour ago'
end

-- one rule's status in words: a short line, its tone ('ok' | 'note' | 'gold'), and the longer wording for the tooltip.
-- The numbers are the server's (gambits_rule_note.h Reason and Detail, squad_rule_notes.lua).
M.RULE_STATES = {
    [0]  = { 'not looked at yet', 'The mate has not come to this rule since it was called or got its rules.' },
    [1]  = { 'used', 'The mate acted on this rule the last time it looked.' },
    [2]  = { 'waits for a fight', 'This rule works only in a fight.' },
    [3]  = { 'the mate is resting', 'The mate is resting and this rule does not wake it.' },
    [4]  = { 'the mate is moving', 'A spell or a shot needs the mate to stand still.' },
    [5]  = { 'the mate is out of its place', 'The mate is on its way back to its place and uses nothing until it is there.' },
    [6]  = { 'no such target', 'Nobody the rule may be used on is here now.' },
    [7]  = { 'condition not met', 'This condition does not hold now' },
    [8]  = { 'nothing to use', 'The target and the conditions fit, but the mate has nothing that fits the action now.' },
    [9]  = { 'not ready', 'The target and the conditions fit, but the action cannot be used yet.' },
    [10] = { 'could not be used', 'The mate tried, and the game refused it: out of range or sight, a status effect, or the target cannot take it.' },
    [11] = { 'waits its turn', 'The target and the conditions fit, but a rule higher up acted first.' },
    [12] = { 'walking to the target', 'The mate is walking up to the target to use this.' },
    -- (0.4.41, alliances; server cap ally1, gambits_rule_note.h Gated, Held, OthersTurn, Asleep; 0.4.44: no 17, careful is gone, an
    -- older server's 17 shows no status)
    [13] = { 'off by tactic or state', 'The rule\'s tactics or game state keep it out of play now: a tactic it is in is off, '
        .. 'one it is not in is on, or its Game state (In an alliance) does not hold.' },
    [14] = { 'held', 'A hold call stops this kind of rule now: hold, hold melee, hold magic, hold 2hr or kite.' },
    [15] = { 'another member\'s turn', 'Another member takes this one: the rule is "In turn".' },
    [16] = { 'target asleep', 'It would wake a sleeping monster that is not the kill target.' },
    [20] = { 'cannot be used now', 'Left out when the mate got its rules: its level, sub job or weapon does not allow it. Check says why.' },
    [21] = { 'waits', 'Used a short time ago: the rule waits the seconds its "Then wait" says.' },
}
M.RULE_DETAILS = {
    [1] = { 'not enough MP', 'The target and the conditions fit, but the mate does not have the MP.' },
    [2] = { 'still recharging', 'The target and the conditions fit, but the recast has not run out.' },
    [3] = { 'not enough TP', 'The target and the conditions fit, but the mate does not have the TP.' },
    [4] = { 'prepares another rule', 'The mate gets ready for a rule higher up first.' },
}
function M.rule_status_text(r, e, cat)
    local words = M.RULE_STATES[e.state]
    if words == nil then
        return nil -- (a newer server's number)
    end

    local short, long, tone = words[1], words[2], 'note'
    -- (0.4.60, the audit of 2026-12-17) the engine has one number for two cases each: a hate rule left to the main tank is not a
    -- rule "In turn" (gambits_container.cpp HateLeftToTank, MyTurn), and a cure whose target fits has "nothing to use" when
    -- another member is casting one on them already (HealComing; only the spells the server picks can have nothing to do)
    if e.state == 15 and not r.turn then
        short, long = 'main tank holds it', 'The main tank holds this monster: rules that take its attention are left to the main tank.'
    elseif e.state == 8 and (r.kind == 'spell' or r.kind == 'family') then
        short, long = 'someone is casting it', 'Another member is casting it on them already, so this one saves the MP.'
    elseif e.state == 8 and (r.kind == 'curefit' or r.kind == 'cleanse') then
        long = long .. ' Or another member is casting a cure on them already.'
    elseif e.state == 8 and r.kind == 'regenfit' then
        long = long .. ' They have Regen already, the wound is smaller than Regen, or another member is casting it on them.'
    elseif e.state == 8 and r.kind == 'curagafit' then
        long = long .. ' Too few members near each other are hurt, the wounds are smaller than Curaga, or another member is casting one.'
    end

    if (e.state == 9 or e.state == 10) and M.RULE_DETAILS[e.arg] then
        short, long = M.RULE_DETAILS[e.arg][1], M.RULE_DETAILS[e.arg][2]
    elseif e.state == 7 then
        -- the condition the engine stopped at, with the others of its "or" group
        local left, found = e.arg, false
        for _, group in ipairs(M.cond_groups(r)) do
            if left >= 1 and left <= #group then
                local function said(textOf)
                    local out = {}
                    for _, p in ipairs(group) do
                        out[#out + 1] = (p[3] == 'SELF' and 'this mate: ' or p[3] == 'ENEMY' and 'its enemy: ' or p[3] == 'ENEMY_TARGET' and 'its enemy\'s target: '
                            or p[3] == 'PET' and 'its pet: ' or M.role_subject_prefix(p[3], true)) .. textOf(p[1], p[2], cat)
                    end

                    return table.concat(out, ' or ')
                end

                short, long, found = 'waits for: ' .. said(M.cond_short), long .. ': ' .. said(M.cond_text), true
                break
            end

            left = left - #group
        end

        long = found and long or 'A condition of this rule does not hold now.'
    elseif e.state == 21 then
        short = string.format('waits %d s', e.arg)
    elseif e.state == 20 then
        tone = 'gold'
    end

    if e.used ~= nil then
        local when = 'used ' .. ago(e.used) .. (e.target and (' on ' .. e.target) or '')
        short = e.state == 1 and when or (when .. ' - ' .. short)
        long = long .. '\nLast used ' .. ago(e.used) .. (e.target and (' on ' .. e.target) or '') .. '.'
        tone = (e.state == 1 or e.used <= 10) and 'ok' or tone
    else
        long = long .. '\nNot used since the mate was called or got its rules.'
    end

    return short, tone, long
end

-- ---------------------------------------------------------------- (0.4.58f) the addon channel (packet 0x1F0)
-- The owner: "is there any reason any commands need to go through chat?" A server that handles packet 0x1F0 runs its text as a
-- "!" chat line (packets/c2s/0x1f0_addon_channel.cpp: the same CCommandHandler::call), with no chat input, no echo and no
-- interval. (0.4.58g) A server that has it says chan1 on its caps line; for one without that word it is learnt from what
-- the server does:
--   - the Squads menu's panel answer "squadpanel:chan|1" (squad.lua says it only when the map server has the packet), or
--   - one "!gsq ping" sent as the packet (and never typed): its pong proves the server ran it; no answer in 3 s: typed.
-- Used only on the plans path (savenow1); without it, or without the channel, every line is typed as before.
function M.channel_seen(text)
    local plain = T.plain and T.plain(text) or tostring(text or '')
    if string.match(plain, '^squadpanel:chan|1$') and S.chan == nil then
        S.chan = 'yes'
    end
end

function M.channel_tick()
    if not M.plan_path() or api.send_packet == nil then
        T.set_channel(false)
        return
    end

    -- (0.4.58g) the server says it: GSQ|n|caps|savenow1,chan1 (the map server takes the packet). No probe then; the probe is
    -- for a server that says savenow1 without chan1 (one build in between)
    if M.cap('chan1') and S.chan ~= 'yes' then
        S.chan = 'yes'
    end

    if S.chan == nil then
        S.chan = 'probe'
        local job
        job = {
            id = next_id(), packetOnly = true, idempotent = false, read = true,
            on_line = function(f)
                if f[3] == 'pong' then
                    return 'done'
                end
            end,
            on_done = function()
                S.chan = 'yes'
            end,
            on_fail = function()
                if S.chan == 'probe' then
                    S.chan = 'no'
                end
            end,
        }
        job.lines = { '/say !gsq ping ' .. job.id .. ' 0' }
        M.enqueue(job)
    end

    T.set_channel(S.chan == 'yes')
end

-- (0.4.58g, plans path) what each member runs can be changed without this window (the Squads menu's Plan > Members,
-- "!squad ruleset" typed in chat, a plan loaded): read again quietly every M.LIVE_EVERY seconds while the window is shown
-- (0.4.58j) 120 s instead of 30: the changes come from the Squads menu (its panel lines squadpanel:rs, sent at every panel
-- answer while the menu is shown, start a read: M.panel_seen) or from words typed in chat (M.command_seen); the timer is
-- the safety net
M.LIVE_EVERY = 120
local function live_poll()
    local last = math.max(S.liveAt or 0, S.livePollAt or 0)
    if not M.plan_path() or S.liveReading or T.busy() or S.apply ~= nil or S.liveAt == nil or now() - last < M.LIVE_EVERY
        or S.shownAt == nil or now() - S.shownAt > 1.0 then
        return
    end

    S.livePollAt = now() -- (a read without an answer is not asked again before the next turn)
    M.live_read(true)
end

function M.tick()
    M.channel_tick()
    live_poll()
    T.tick()
    apply_tick()
    live_tick()
    rule_status_tick()
    if S.pendingApply and not T.busy() and S.apply == nil then
        local p = S.pendingApply
        S.pendingApply = nil
        M.apply(type(p) == 'table' and p or nil)
    end

    if S.afterSaveRun and not T.busy() and S.apply == nil and not S.pendingApply then
        local p = S.afterSaveRun
        S.afterSaveRun = nil
        M.run_after_save(p)
    end
end

-- ---------------------------------------------------------------- weapon skill settings (server version 5, squad_ws.lua)
-- Per squad mate and main job, separate from Rule Sets. Save stores (server confirmed), Apply puts the stored setting on
-- the called mate now, Reset stores "Squad default" (the automatic skillchains; the stored choices are kept for later).
M.WS_MODES = { 'Open', 'Close', 'Open + Close', 'Independent' }
M.WS_MODE_HELP = {
    'Opens skillchains: uses its weapon skill at your TP threshold, but only when another party member (you included) has '
        .. '1000 TP to close it, and never over a skillchain that is already going. It does not close.',
    'Closes skillchains: waits for an open skillchain and closes it from 1000 TP with a weapon skill that chains. '
        .. 'No threshold.',
    'Both: closes an open skillchain from 1000 TP; otherwise opens like Open, at your TP threshold.',
    'On its own: uses its weapon skill at your TP threshold without waiting for anyone. When a skillchain is open it '
        .. 'closes it if it can.',
}
M.WS_TPS = { 1000, 1500, 2000, 3000 }
M.WS_BEST_HELP = 'Best available: when a skillchain is open, the weapon skill that forms the best chain; otherwise the last '
    .. 'one of its list: for a squadmate or a bot player the one that does the most damage now, for your own character the '
    .. 'one that needs the highest skill.'
M.WS_3000_HELP = 'At 3000 TP the mate always uses a weapon skill (in every mode), so TP is never held for ever.'

function M.ws_supported()
    return S.server and (S.server.version or 0) >= 5 or false
end

-- GSQ|n|ws|slot|JOB|src|ctl|mode|tp|ws|ltp|lws|out|usable|applied|eng
function M.parse_ws(f)
    if f == nil or f[3] ~= 'ws' or #f < 16 then
        return nil
    end

    local function tri(v) -- '1' true, '0' false, anything else nil (not known)
        if v == '1' then
            return true
        elseif v == '0' then
            return false
        end

        return nil
    end

    local d = { slot = tonumber(f[4]), job = f[5], source = f[6], control = tonumber(f[7]), mode = tonumber(f[8]),
                tp = tonumber(f[9]), ws = tonumber(f[10]), legacyTp = tonumber(f[11]) or 0, legacyWs = tonumber(f[12]) or 0,
                out = f[13] == '1', usable = tri(f[14]), applied = tri(f[15]), engine = f[16] == '1' }
    if d.slot == nil or d.mode == nil or d.tp == nil or d.ws == nil or (d.source ~= 'c' and d.source ~= 'd' and d.source ~= 'l') then
        return nil
    end

    return d
end

-- wsl lines "id:Name,..." -> { { id, name, label } ... } in the server's order, or nil + why
function M.parse_wsl(items)
    local list, seen = {}, {}
    for _, f in ipairs(items) do
        if f[3] ~= 'wsl' then
            return nil, 'a line of the weapon skill list was not readable'
        end

        for _, entry in ipairs(split(f[4] or '', ',')) do
            local id, name = string.match(entry, '^(%d+):([%w_]+)$')
            if id == nil or seen[id] then
                return nil, 'the weapon skill list was cut or changed (' .. entry .. ')'
            end

            seen[id] = true
            list[#list + 1] = { id = tonumber(id), name = name, label = (name:gsub('_', ' ')) }
        end
    end

    return list
end

-- (0.4.34, Squadmates V2, server cap items2) itl lines "id:NAME:targets,..." -> { { id, name, label, self, enemy, party } }
-- (targets: s = itself, e = an enemy, p = a party member), or nil + why
function M.parse_itl(items)
    local list, seen = {}, {}
    for _, f in ipairs(items) do
        if f[3] ~= 'itl' then
            return nil, 'a line of the item list was not readable'
        end

        for _, entry in ipairs(split(f[4] or '', ',')) do
            local id, name, tg = string.match(entry, '^(%d+):([%w_]+):([sep]*)$')
            if id == nil or seen[id] then
                return nil, 'the item list was cut or changed (' .. entry .. ')'
            end

            seen[id] = true
            list[#list + 1] = { id = tonumber(id), name = name, label = M.pretty(name),
                self = tg:find('s', 1, true) ~= nil, enemy = tg:find('e', 1, true) ~= nil, party = tg:find('p', 1, true) ~= nil }
        end
    end

    return list
end

-- (0.4.34, cap items2) the items unlocked for your squad (trade one to a squad mate): S.items = { list, by = { NAME = e } }
function M.items_load()
    if not M.cap('items2') or (S.items and S.items.loading) then
        return
    end

    S.items = { loading = true }
    read_request({ 'itl' }, function(items)
        local list, why = M.parse_itl(items)
        if list == nil then
            return false, why
        end

        local by = {}
        for _, e in ipairs(list) do
            by[e.name] = e
        end

        S.items = { list = list, by = by, at = now() }
        return true
    end, function(why)
        S.items = { error = why }
    end)
end

-- (0.4.35, Squadmates V2, server cap shot1) aml lines "id:NAME,..." -> { { id, name, label } }, or nil + why
-- (0.4.41, alliances; server cap ally1) the spell families, spells and job abilities whose data reaches past the caster's
-- own party (request awd, in the catalog's line form): S.wide = { by = { f = set, s = set, j = set } }. Asked for once.
function M.parse_awd(items)
    local by = { f = {}, s = {}, j = {} }
    for _, f in ipairs(items) do
        if f[3] ~= 'cat' or by[f[5] or ''] == nil then
            return nil, 'a line of the scope list was not readable'
        end

        for _, name in ipairs(split(f[6] or '', ',')) do
            if name ~= '' then
                by[f[5]][name] = true
            end
        end
    end

    return by
end

function M.wide_load()
    if not M.cap('ally1') or S.wide ~= nil then
        return
    end

    S.wide = { loading = true }
    read_request({ 'awd' }, function(items)
        local by, why = M.parse_awd(items)
        if by == nil then
            return false, why
        end

        S.wide = { by = by }
        return true
    end, function(why)
        S.wide = { error = why }
    end)
end

function M.parse_aml(items)
    local list, seen = {}, {}
    for _, f in ipairs(items) do
        if f[3] ~= 'aml' then
            return nil, 'a line of the ammunition list was not readable'
        end

        for _, entry in ipairs(split(f[4] or '', ',')) do
            local id, name = string.match(entry, '^(%d+):([%w_]+)$')
            if id == nil or seen[id] then
                return nil, 'the ammunition list was cut or changed (' .. entry .. ')'
            end

            seen[id] = true
            list[#list + 1] = { id = tonumber(id), name = name, label = M.pretty(name) }
        end
    end

    table.sort(list, function(a, b) return a.label < b.label end)
    return list
end

-- (0.4.35) the ammunition this mate can be told to shoot with: S.ammo = { slot, list } (asked for once per mate shown)
function M.ammo_load()
    local slot = S.mateSlot
    if not M.cap('shot1') or slot == nil or (S.ammo and S.ammo.slot == slot) then
        return
    end

    S.ammo = { slot = slot, loading = true }
    read_request({ 'aml', tostring(slot) }, function(items)
        local list, why = M.parse_aml(items)
        if list == nil then
            return false, why
        end

        if S.ammo and S.ammo.slot == slot then
            S.ammo = { slot = slot, list = list }
        end

        return true
    end, function(why)
        if S.ammo and S.ammo.slot == slot then
            S.ammo = { slot = slot, error = why }
        end
    end)
end

-- (0.4.34) the targets an item allows: the Classic list = itself only; an unlocked one = what the server said
M.ENEMY_TARGETS = { TARGET = true, TRIGGER_SELF_ACTION_TARGET = true, ENEMY_ADD = true }
-- The server sends a list of available supplies. When the last bottle is
-- spent a stored rule still needs its target. Never add stock to the picker.
M.ANIMA_NAMES = { BOTTLE_OF_PSYCHOANIMA = true, BOTTLE_OF_HYSTEROANIMA = true, BOTTLE_OF_TERROANIMA = true }
function M.item_targets(name)
    local e = S.items and S.items.by and S.items.by[name or ''] or nil
    if e == nil and M.cap('items2') and M.ANIMA_NAMES[name] then
        return { label = M.pretty(name), enemy = true, self = false, party = false }
    end

    return e
end

function M.item_target_ok(name, target)
    local e = M.item_targets(name)
    if e == nil then
        -- (0.4.45, 2026-12-15, Discord Jaymz) the list is asked for again at every refresh of the mates, and only when a Use
        -- item list is drawn: an Anima on the enemy was refused while it was away. Not known here: the server decides.
        if M.cap('items2') and not (S.items and S.items.by and not S.items.loading) then
            return true
        end

        return target == 'SELF'
    end

    if target == 'SELF' then
        return e.self
    end

    return M.ENEMY_TARGETS[target] and e.enemy or (not M.ENEMY_TARGETS[target] and e.party)
end

-- the editable copy of a stored setting (Custom only when the server says Custom is in use)
local function ws_edit_from(d)
    return { control = d.source == 'c' and 1 or 0, mode = d.mode, tp = d.tp, ws = d.ws }
end
M.ws_edit_from = ws_edit_from

function M.ws_dirty()
    local w = S.ws
    if not (w and w.data and w.edit) then
        return false
    end

    local saved = ws_edit_from(w.data)
    return w.data.source == 'l' or saved.control ~= w.edit.control or saved.mode ~= w.edit.mode or saved.tp ~= w.edit.tp
        or saved.ws ~= w.edit.ws
end

-- (0.3.1 polish) whether the player has really changed the weapon skill settings in the editor: the edit differs from
-- what the server has stored. Unlike ws_dirty (the panel's "Save *"), a mate with no Gambits setting yet (source 'l')
-- is NOT edited; a change put back to the stored values is not edited either.
function M.ws_edited()
    local w = S.ws
    if not (w and w.data and w.edit) then
        return false
    end

    local saved = ws_edit_from(w.data)
    return saved.control ~= w.edit.control or saved.mode ~= w.edit.mode or saved.tp ~= w.edit.tp or saved.ws ~= w.edit.ws
end

function M.ws_name(id)
    if id == nil or id == 0 then
        return 'Best available'
    end

    return (S.wsNames and S.wsNames[id]) or ('weapon skill ' .. id)
end

local function ws_got(slot, items, keepEdit)
    local d = M.parse_ws(items[1])
    if d == nil or d.slot ~= slot then
        return false, 'the answer was not readable'
    end

    S.ws = S.ws and S.ws.slot == slot and S.ws or { slot = slot }
    S.ws.data = d
    if not keepEdit or S.ws.edit == nil then
        S.ws.edit = ws_edit_from(d)
    end

    return true, d
end

function M.ws_load(slot)
    -- (0.4.24, server capability wsonly1) the Weapon Skills settings are gone on this server: only the list of the weapon
    -- skills the called member can use now is asked for (the "Weapon skill: <name>" rule)
    if M.cap('wsonly1') then
        S.ws = { slot = slot, loading = false }
        M.ws_list(slot)
        return
    end

    S.ws = { slot = slot, loading = true }
    read_request({ 'wsg', tostring(slot) }, function(items)
        local ok, d = ws_got(slot, items)
        if not ok then
            return false, d
        end

        S.ws.loading = false
        if d.out then
            M.ws_list(slot)
        end

        return true
    end, function(why)
        S.ws = { slot = slot, error = why }
        say('Could not load the weapon skill settings: ' .. why, false)
    end)
end

function M.ws_list(slot)
    local request = S.ws
    read_request({ 'wsl', tostring(slot) }, function(items)
        if S.ws ~= request then return true end
        local list, why = M.parse_wsl(items)
        if list == nil then
            return false, why
        end

        if S.ws and S.ws.slot == slot then
            S.ws.list = list
        end

        S.wsNames = S.wsNames or {}
        for _, e in ipairs(list) do
            S.wsNames[e.id] = e.label
        end

        return true
    end, function(why, kind, job)
        if S.ws and S.ws == request and S.ws.slot == slot then
            S.ws.list, S.ws.listWhy = nil, (job and job.code == 'notout') and 'notout' or why
        end
    end)
end

-- Save: the edit as the stored setting for the mate's job (server confirmed)
function M.ws_save(slot, edit)
    if M.busy() then
        return busy_say()
    end

    S.progress = 'Saving the weapon skill settings...'
    read_request({ 'wss', tostring(slot), tostring(edit.control), tostring(edit.mode), tostring(edit.tp), tostring(edit.ws) },
        function(items)
            S.progress = nil
            local ok, d = ws_got(slot, items)
            if not ok then
                return false, d
            end

            say(string.format('Weapon skill settings saved (server confirmed): %s. %s', d.source == 'c' and 'Custom' or 'Squad default',
                d.out and (d.applied and 'In use now.' or 'Press Apply WS settings now to use them.') or 'They apply when the mate is called.'))
            return true
        end, function(why)
            S.progress = nil
            say('Weapon skill settings NOT saved: ' .. why, false)
        end)
    return true
end

-- Reset to Squad default: stores control 0 and keeps the other choices for later
function M.ws_reset(slot)
    local w = S.ws
    if not (w and w.data) then
        return false
    end

    w.edit = ws_edit_from(w.data)
    w.edit.control = 0
    return M.ws_save(slot, w.edit)
end

-- Apply: the stored setting on the called mate now
function M.ws_apply(slot)
    if M.busy() then
        return busy_say()
    end

    S.progress = 'Applying the weapon skill settings...'
    read_request({ 'wsa', tostring(slot) }, function(items)
        S.progress = nil
        local ok, d = ws_got(slot, items, true)
        if not ok then
            return false, d
        end

        say(d.applied and 'Weapon skill settings in use now (server confirmed).' or 'Applied, but the server does not confirm it yet. Press Refresh.',
            d.applied and true or 'warn')
        return true
    end, function(why, kind, job)
        S.progress = nil
        if job and job.code == 'notout' then
            say('Not summoned: the saved weapon skill settings apply when the mate is called.', 'warn')
        else
            say('Weapon skill settings NOT applied: ' .. why, false)
        end
    end)
    return true
end

-- ---------------------------------------------------------------- unsaved draft
local function draft_path()
    local root = api.root and api.root()
    return root and (root .. 'squad_draft.lua') or nil
end

function M.save_draft_file(which)
    local path = draft_path()
    local draft = which or S.draft
    if path and api.writefile and draft then
        api.writefile(path, draft, 'GambitsV2: a Squad Rule Set that was not saved on the server yet.')
    end
end

function M.load_draft()
    local path = draft_path()
    if not path then
        return
    end

    local chunk = loadfile(path)
    if chunk then
        local ok, d = pcall(chunk)
        if ok and type(d) == 'table' and type(d.rules) == 'table' then
            d.sleepGone = M.strip_reserved(d.rules) -- (0.4.58i, 0.4.58k: said when it is restored)
            S.restorable = d
        end
    end
end

function M.delete_draft_file()
    local path = draft_path()
    if path then
        os.remove(path)
    end

    S.restorable = nil
end

-- unloading: keep unsaved edits for the next session
function M.on_unload()
    if S.draft and S.draft.dirty and not S.draft.readonly then
        M.save_draft_file()
    end
end

-- ---------------------------------------------------------------- readable names (what players see; the data keeps the ids)
-- Wording follows the Gambits v2 WHM prototype (dev/gambits-v2-prototype/rule_model.py) and the launcher's rule editor
-- (launcher_rules.py). Anything without an entry is shown as a tidied name ("SOME_NAME" -> "Some Name").
-- (0.4.9) the rule list's summary line keeps the short word ("Party member: HP below 50% -> ...")
M.TARGET_SUMMARY = { PARTY = 'Party member' }
-- (0.4.9, second review: clearer words; the ids, the wire and share codes are unchanged)
M.TARGET_LABELS = { SELF = 'Self', PARTY = 'Party member (first match)', PARTY_LOWEST_HPP = 'Party member (lowest HP)', TANK = 'Tank',
                    CASTER = 'Mage', MELEE = 'Melee', RANGED = 'Ranged', TOP_ENMITY = 'Member with aggro',
                    TARGET = 'Enemy (current target)', MASTER = 'Master (you)',
                    TRIGGER_SELF_ACTION_TARGET = 'Enemy, checked on this mate (old)', ENEMY_ADD = 'Add (another enemy, awake)',
                    PARTY_FALLEN = 'Fallen party member', -- (0.4.38, server cap fallen1)
                    MAIN_TANK = 'Main tank', OFF_TANK = 'Off tank', -- (0.4.41, server cap ally1)
                    ACTIVE_TANK = 'Active tank', -- (0.4.74, server cap plansup1)
                    HEALER = 'Healer' } -- (0.4.13, 2026-12-03: the party role Healer; only offered with the server's healer1)
-- what each target really means in the engine (gambits_container.cpp), shown as a tooltip
M.TARGET_HELP = {
    MAIN_TANK = 'The main tank: the first of the tanks role (!squad role tanks ...) that is alive; "/p tank swap" moves it. With no '
        .. 'tanks role: the members with the party role Tank. Set Reach to Whole alliance so healers of every party look after it: Cure IV '
        .. 'on Main tank, Reach: Whole alliance.',
    OFF_TANK = 'The off tanks: the others of the tanks role, in their order. Nobody without a tanks role.',
    ACTIVE_TANK = 'The tank the monster is really on, whichever tank that is. It changes when another tank has held the monster for a few '
        .. 'seconds, and at once when the tank dies. While the monster is on someone who is no tank, it stays the last tank; before a fight it '
        .. 'is the main tank. With the condition "Plan" it goes by the rows of Squads > Plan > Support. Set Reach to Whole alliance so healers '
        .. 'of every party look after it.',
    HEALER = 'A party member whose main job is WHM, or one given the role healer (Party roles below). '
        .. 'E.g. "Healer: MP below 30% -> Refresh".',
    PARTY_FALLEN = 'A party member who is knocked out (you, a squad mate, another player), for a Raise: "Fallen party member: Always -> '
        .. 'Best of Raise". It works in a fight and between fights; while the mate rests, with "Wake to act". Nobody gets two: a member who has a Raise '
        .. 'waiting, or is being raised by someone else, is left out. Squad mates and bots move within casting range '
        .. '(up to 40 yalms away). Your own character can only cast Raise within the spell\'s reach.'
        .. '\n\nRules run from the top: keep it below your cures, as a Raise takes about 15 s to cast. Add "Out of combat" to raise '
        .. 'only after the fight (the Stock White Mage and Red Mage do), or "This mate: MP at least 30%" to save MP.',
    SELF = 'The squad mate itself.',
    PARTY = 'The first party member, in party order, that matches the conditions.',
    PARTY_LOWEST_HPP = 'The party member with the lowest HP % that matches the conditions (alive, within reach of the rule\'s spell; '
        .. 'equal HP % keeps party order). Good for healing.',
    TANK = 'A party member whose main job is PLD or RUN, or one given the role tank in Party roles (below).',
    CASTER = 'A party member whose main job is WHM, BLM, RDM, BRD, SMN, BLU, SCH or GEO, or one given the role mage '
        .. 'in Party roles (below).',
    MELEE = 'A party member whose main job is a melee job (WAR MNK THF DRK BST SAM NIN DRG PUP DNC; not PLD or RUN, they are Tanks), or one '
        .. 'given the role melee in Party roles (below).',
    RANGED = 'A party member whose main job is RNG or COR, or one given the role ranged in Party roles (below).',
    TOP_ENMITY = 'The party member the enemy is attacking (highest enmity).',
    TARGET = 'The enemy the squad mate is fighting.',
    MASTER = 'You, the player.',
    TRIGGER_SELF_ACTION_TARGET = 'The conditions are checked on the squad mate itself, the action goes to the enemy. '
        .. 'E.g. "MP below 50 %" -> Aspir the enemy, or "HP below 50 %" -> Drain the enemy.',
    ENEMY_ADD = 'The nearest add: a monster fighting the party that is not the party\'s current target, awake (no Sleep, Sleep II '
        .. 'or Lullaby), within the spell\'s reach. One mate at a time takes an add; after 3 resists in a minute it is left '
        .. 'alone for 30 s. For Sleep, Sleep II, Foe Lullaby and Foe Lullaby II.'
        .. '\n\nJob abilities (Provoke, Flash ...) go to the add too, within the ability\'s reach; Provoke and Animated Flourish '
        .. 'also take an add that is asleep. In conditions, "Target" means the add and "Enemy" the mate\'s main target '
        .. '(e.g. Aggro "does not have it" on the Target: the add is not on the mate).',
}
-- (role clarity) the four role targets are Gambits Party Roles, never the Squad menu's Role. Text only: who a target
-- means is unchanged (the server's party roles decide).
-- (0.4.21, Gambits-only plan) the Squad menu's Role is gone: Party roles are the only roles there are
M.PARTY_ROLE_NOTE = '\n\nGambits Party Role: decides who this target is. Set it in Party roles (below); with none set, the '
    .. 'main job decides.'
for _, key in ipairs({ 'TANK', 'CASTER', 'MELEE', 'RANGED', 'HEALER' }) do
    M.TARGET_HELP[key] = M.TARGET_HELP[key] .. M.PARTY_ROLE_NOTE
end
-- (role clarity) the set panel's "uses: default job rules": the editor does not know a mate's Squad Role, so this
-- only says how the two relate
M.DEFAULT_RULES_HELP = 'Default job rules: the job\'s built-in rules, filtered by the Squad Role and Mode (Squad menu; '
    .. 'e.g. Damage cures only below 30% HP). An assigned Rule Set replaces them and is not filtered.'
-- (0.4.21, Gambits-only plan phase 2; server capability stock1) a mate with no Rule Set of its own runs the Stock set of
-- its job (the same rules as its Starter), and the Squad Role, Mode and action switches are gone
M.STOCK_RULES_HELP = 'The Stock set: the squad\'s standard rules for the job, the same rules its Starter loads. A mate with no '
    .. 'Rule Set of its own runs it; assign a Rule Set to replace it. Role, Mode and the action switches are gone: the Rule '
    .. 'Set decides what a mate does, and Party roles who counts as Tank, Healer, Melee, Mage or Ranged.'
function M.defaults_word()
    return M.cap('stock1') and 'Stock set' or 'default job rules'
end

function M.default_rules_help()
    return M.cap('stock1') and M.STOCK_RULES_HELP or M.DEFAULT_RULES_HELP
end
M.KIND_LABELS   = { family = 'Best spell of a family', spell = 'Specific spell', ja = 'Job ability', ranged = 'Ranged attack',
                    nuke = 'Best nuke for its weakness', burst = 'Magic burst', burstcap = 'Magic burst (max tier)',
                    gaweak = 'Best -ga nuke for its weakness', pact = 'Blood Pact', enweak = 'Best Enspell for its weakness',
                    item = 'Use item', pet = 'Pet command', ws = 'Weapon skill',
                    curefit = 'Cure to fit', cleanse = 'Remove ailment', -- (0.4.28, server cap smart1)
                    shot = 'Ranged attack with ...', -- (0.4.35, server cap shot1)
                    sata = 'Sneak + Trick Attack, then WS', -- (0.4.37, server cap sata1)
                    keepbuffs = 'Keep buffs up', weaken = 'Weaken enemy', -- (0.4.67, server cap smart3)
                    regenfit = 'Regen to fit', curagafit = 'Curaga to fit', -- (0.4.68, server cap smart4)
                    rune = 'Rune to fit', -- (0.4.71, server cap rune1)
                    erase = 'Erase (chosen effects)' } -- (0.4.29, server cap smart2)
-- (job expansion) offered for new rules: ranged (RNG/COR), nuke (the best nuke for the enemy's weakness) and burst (the
-- best spell for the open magic burst window) too. (F10) burstcap only with the server update (M.f22_ready).
-- (2026-11-29) gaweak only when the server says "gaweak" (M.cap)
-- (0.4.3) pact only for a Summoner mate, and only when the server says "pact1"
-- (0.4.13, 2026-12-03) enweak only when the server says "healer1"
-- (0.4.14, 2026-12-03) item only when the server says "item1"
-- (0.4.21, Gambits-only plan) ws only when the server says "ws1"; pet only when it says "pet1", for a Beastmaster,
-- Dragoon or Puppetmaster mate
M.NEW_KINDS     = { 'family', 'spell', 'curefit', 'curagafit', 'regenfit', 'cleanse', 'erase', 'keepbuffs', 'weaken', 'ja', 'ws', 'sata', 'ranged', 'shot', 'nuke', 'gaweak', 'enweak', 'burst', 'burstcap', 'pact', 'pet', 'item',
                    'rune' } -- (0.4.71: last, as the share code's kinds are: test_gambits_smart_rules.lua goes by this order)
-- (0.4.73, 2026-12-30, server cap thren1) Best Threnody for its weakness: last, as the share code's kinds are
M.NEW_KINDS[#M.NEW_KINDS + 1] = 'threnweak'
M.KIND_LABELS.threnweak = 'Best Threnody for its weakness'
M.LATE_KINDS    = { burstcap = true } -- offered only when M.f22_ready()
M.CAP_KINDS     = { gaweak = 'gaweak', pact = 'pact1', enweak = 'healer1', item = 'item1', pet = 'pet1', ws = 'ws1',
                    curefit = 'smart1', cleanse = 'smart1', erase = 'smart2', shot = 'shot1', sata = 'sata1', keepbuffs = 'smart3', weaken = 'smart3', regenfit = 'smart4', curagafit = 'smart4', rune = 'rune1' } -- offered only when the server has this capability word
M.JOB_KINDS     = { pact = 'SMN', pet = { BST = true, DRG = true, PUP = true, SMN = true }, sata = { THF = true }, rune = 'RUN' } -- offered only for a mate of this main job (one, or a set)
M.SUB_JOB_KINDS = { sata = true } -- (0.4.37) the support job counts too
M.CAP_KINDS.threnweak = 'thren1'       -- (0.4.73)
M.JOB_KINDS.threnweak = { BRD = true } -- (a Bard, main or support job)
M.SUB_JOB_KINDS.threnweak = true
-- (0.4.74, 2026-12-31, Discord blitz; server cap plansup1) the songs and rolls the plan names for the mate's party (Squads > Plan > Support)
M.PLAN_KINDS = { plansongs = true, planrolls = true }
M.PLAN_CONDS = { PLAN_HP_LT = true, PLAN_REGEN = true }
M.NEW_KINDS[#M.NEW_KINDS + 1] = 'plansongs'
M.NEW_KINDS[#M.NEW_KINDS + 1] = 'planrolls'
M.KIND_LABELS.plansongs, M.KIND_LABELS.planrolls = 'Songs from the plan', 'Rolls from the plan'
M.CAP_KINDS.plansongs, M.CAP_KINDS.planrolls = 'plansup1', 'plansup1'
M.JOB_KINDS.plansongs, M.JOB_KINDS.planrolls = { BRD = true }, { COR = true }
M.SUB_JOB_KINDS.plansongs, M.SUB_JOB_KINDS.planrolls = true, true
function M.kind_job_ok(kind, job, sub)
    local want = M.JOB_KINDS[kind]
    if want == nil then
        return true
    end

    if M.SUB_JOB_KINDS[kind] and type(want) == 'table' and want[sub or ''] == true then
        return true
    end

    return type(want) == 'table' and want[job or ''] == true or want == job
end
M.TIER_NAMES    = { 'I', 'II', 'III', 'IV', 'V', 'VI' }
M.KIND_HELP     = {
    curefit = 'The Cure that fits the wound: the highest Cure the mate knows that does not heal (much) more than the target is '
        .. 'missing, worked out from the mate\'s own healing power when the rule runs - so its gear, buffs and Level Sync are '
        .. 'followed by themselves. A wound smaller than Cure I: no cast. Your conditions still say who is healed and from '
        .. 'what HP ("Party: HP < 75% -> Cure to fit"); "Best spell of a family: Cure" stays the choice for the biggest Cure '
        .. 'at once.',
    regenfit = 'The Regen that fits the wound: the highest Regen the mate knows that does not give (much) more HP in its whole time '
        .. 'than the target is missing. When that one is on recast or costs too much MP, the next lower one. A target that has '
        .. 'Regen already is passed over and the next one is looked at, so "Lowest HP: HP < 85% -> Regen to fit" gives everybody '
        .. 'below 85% one, the lowest first. A wound smaller than Regen: no cast. HP the target loses meanwhile is not counted.',
    curagafit = 'The Curaga that fits the wounds: the highest Curaga that so many members need in full. With "at least 3 hurt" it '
        .. 'looks at the third most hurt member, so one badly hurt member does not bring a big Curaga for the others. Only members '
        .. 'the spell reaches (10 yalms around the one it is cast on) are counted. Too few are hurt: the next rule is tried, so it '
        .. 'needs no condition ("Party: Always -> Curaga to fit"). One mate at a time casts it. Waking sleepers stays a rule of its '
        .. 'own: "Party members: at least 2 asleep -> Curaga".',
    keepbuffs = 'Casts the first ticked buff the target is missing, in a fixed order, at the highest tier the mate knows. Nothing is '
        .. 'missing: the next member is looked at, then the next rule, so it needs no condition ("Party: Always -> Keep buffs '
        .. 'up"). A buff on recast or without the MP for it is passed over and the next ticked one is cast. Some buffs work on '
        .. 'the mate itself only: those need a rule with the target Self.',
    weaken = 'Casts the first ticked spell that is not on the enemy yet, in a fixed order, at the highest tier the mate knows. What '
        .. 'the enemy is immune to is skipped, and so is a spell on recast or without the MP for it. "If resisted" says what '
        .. 'happens to a spell the enemy resists. Silence, Dispel and Sleep are rules of their own.',
    erase = 'Erase, when the target has one of the effects you tick and Erase can remove it now. Nothing ticked is on the '
        .. 'target: the rule does not act and the next rule is tried, so it needs no condition ("Party: Always -> Erase"). '
        .. 'The ticks decide WHEN, not WHAT: Erase itself removes one erasable effect at random, so with Slow ticked and a Dia '
        .. 'also on the target it may take the Dia, and is cast again until the Slow is gone.',
    cleanse = 'Removes one ailment the target has, from the ones you tick, with the spell that fits (Stona, Cure for sleep, '
        .. 'Silena, Paralyna, Cursna, Blindna, Poisona, Viruna), always in that order, but Doom goes before everything '
        .. 'else, whoever has it. Erase has its own action. Nothing ticked is '
        .. 'on the target: the rule does not act and the next rule is tried, so it needs no condition ("Party: Always -> '
        .. 'Remove ailment"). Who gets it is the rule\'s target: "Mage: Remove ailment [Silence]" and "Party: Remove ailment '
        .. '[the dangerous ones]" are two rules that replace a row per ailment. A rule for one spell placed above still '
        .. 'goes first.',
    pet = 'A command for the mate\'s own pet: call it, send it at the enemy, call it back, tend or repair it, send it away, or '
        .. '(Puppetmaster) use the next maneuver of its puppet setup. Target Self; the conditions say when ("Self: Pet has none '
        .. 'out -> Call it", "Its pet: HP below 50% -> Tend it"). The squad carries it out by the game\'s rules: a jug or pet '
        .. 'food from the mate\'s bag when bags are on, the automaton of its setup, the usual waits. Only these rules move the '
        .. 'pet: a Beastmaster, Dragoon or Puppetmaster whose set has no pet command calls no pet at all (the Stock set shows '
        .. 'the usual ones). A Summoner: Call brings the avatar of its Summoner settings; with a pet command in its set the '
        .. 'settings no longer call, send or release the avatar by themselves (a Blood Pact still calls the avatar it needs).',
    ws = 'A weapon skill on the mate\'s enemy: "Best" closes the best skillchain it can when one is open and otherwise uses '
        .. 'the one that does the most damage (your own character: the one that needs the highest skill); or pick one by name '
        .. '(the mate must be out to list them). The conditions say when: "TP at '
        .. 'least 1000" with "Its enemy: a skillchain is open" closes, with "a partner is ready to close" opens. A partner is another '
        .. 'member with 1000 TP whose own rules close (a weapon skill rule with "a skillchain is open"); a member that only uses its '
        .. 'weapon skill at a TP value is not one (you and bot players without rules count by their TP). Only these '
        .. 'rules use a weapon skill: a Rule Set without one uses none ("Add weapon skill rules" puts the usual ones in), and '
        .. 'the automatic skillchain roles and the Weapon Skills section\'s timing no longer apply.',
    sata = 'For a Thief, main or support job: Sneak Attack, then Trick Attack, then the weapon skill you choose, as one rule. It '
        .. 'uses what is ready: both, one of them, or only the weapon skill while both are recasting. Normal attacks wait '
        .. 'meanwhile, so a swing does not use them up. Trick Attack (Thief level 30) gives the hate to the tank, else to the one '
        .. 'the enemy attacks; before a weapon skill that closes a skillchain, the second of the two goes only when the close still lands in time. "Self: TP >= 1000" is all '
        .. 'it needs; conditions about skillchains work here too, to open or close one on purpose. Keep it above your other weapon skill rules, and leave out separate rules for Sneak and Trick Attack.',
    burstcap = 'A magic burst like "Magic burst", but never above the tier you choose: with III it casts Fire III, or Fire II '
        .. 'when Fire III is missing, short of MP, recasting or too slow for the window. Use two rules with "Self: MP" to burst '
        .. 'harder while MP is high.',
    family = 'The best spell of a family the mate knows (e.g. Cure -> Cure IV).',
    spell  = 'One exact spell.',
    ja     = 'One job ability.',
    ranged = 'A ranged attack (needs a ranged weapon and ammunition).',
    shot   = 'A ranged attack with the ammunition you choose (Sleep Bolt, Acid Bolt ...): it is put on, the mate shoots, and its '
        .. 'usual ammunition goes back on a few seconds later, or at once for a plain ranged attack or a weapon skill. World '
        .. 'levels 1-2 with the Supplies perk: any your squad has, nothing is used up. World level 3: what its own bag holds. It must fit '
        .. 'the ranged weapon the mate wears, or the rule does not act.',
    nuke   = 'The strongest elemental nuke of the element the enemy is weakest to.',
    pact = 'A Blood Pact of the Summoner\'s avatar (Claw, Hastega, Earthen Ward ...). The mate summons or switches to the avatar '
        .. 'the pact needs (paid with MP), waits for the Blood Pact timer and has the avatar use it, while the mate itself keeps '
        .. 'acting. Pacts on the enemy need the target Enemy, Self->Enemy or Add; party buffs a party target. With Blood Pact '
        .. 'rules in its set, the Summoner section\'s pact rules and the automatic Rage / Ward choice are not used (its avatar '
        .. 'settings still are). "Out of combat" works for buffs between fights.',
    -- (0.4.71, the optional jobs)
    rune = 'A Rune Fencer\'s rune, picked for you: the rune against the element its enemy last cast (seen by a rule with '
        .. '"Runes: none fits what the enemy last cast"), and against the element of the day until then. Fire -> Unda, Ice -> '
        .. 'Ignis, Wind -> Gelus, Earth -> Flabra, Thunder -> Tellus, Water -> Sulpor, Light -> Tenebrae, Dark -> Lux. A new '
        .. 'rune replaces the oldest once the mate holds all it can. "Self: Runes are not at their maximum -> Rune to fit".',
    -- (0.4.73, 2026-12-30)
    threnweak = 'The Threnody of the element the enemy resists least (a Threnody lowers its resistance to that element further), '
        .. 'sung on the enemy. If the Bard cannot sing that one yet, the next weakest element, and so on. It is sung only '
        .. 'when that Threnody is not on the enemy yet (a Threnody of another element is replaced), so it needs no condition: '
        .. '"Enemy: Always -> Best Threnody for its weakness". Add "Then wait" when a resisted song should not be tried again at once.',
    -- (0.4.74, 2026-12-31)
    plansongs = 'The two songs the plan names for this mate in its party (Squads > Plan > Support; a second Bard has two of its own), each one while a party member lacks it. '
        .. 'Choose them there, not here: they stay when the Bard is replaced. "Self: Always -> Songs from the plan". Nothing named: it does nothing.',
    planrolls = 'The two rolls the plan names for this mate in its party (Squads > Plan > Support; a second Corsair has two of its own), each one while a party member lacks it. '
        .. 'Choose them there, not here: they stay when the Corsair is replaced. "Self: Always -> Rolls from the plan". Nothing named: it does nothing.',
    enweak = 'The Enspell (Enfire, Enblizzard ...) of the element the mate\'s enemy is weakest to, cast on the mate itself. '
        .. 'It is cast only in a fight and only when that Enspell is not on yet (another element\'s Enspell is replaced), so '
        .. 'it needs no condition: "Self: Always -> Best Enspell for its weakness". (2026-12-06: needs the updated map '
        .. 'server; before it, the rule cast every time it was allowed.)',
    item = 'The mate uses an item on itself: a medicine (Echo Drops, Remedy ...), a Potion / Ether / Elixir, or a juice '
        .. '(Refresh). Target Self, e.g. "Self: Silence -> Use item Echo Drops" or "Self: HP < 50% -> Use item Hi-Potion". '
        .. 'The item comes out of what the mate carries (what you gave it); nothing is free. A medicine is only used while '
        .. 'the mate has a status it removes, a Potion only while it misses HP, an Ether only while it misses MP, a juice '
        .. 'only without Refresh. (Squadmates V2) A squad mate\'s body can also use any usable item, with the targets the item '
        .. 'allows (an Anima: target Enemy). World levels 1-2: unlock it for your squad (trade one to a squad mate, or '
        .. '!squad unlock <item>; it is used up); with the Supplies perk the body gets one free when the rule fires (a Rare '
        .. 'one: once, then again after a town). World level 3: nothing is unlocked; the body uses what its own bag holds '
        .. '(trade it, or move it with the Bag window or Trove). Gear, spell scrolls, food and warp / teleport items do not count. '
        .. 'A squadmate needs a rule like this to use medicine, potions or juice.',
    gaweak = 'The strongest -ga nuke (Firaga, Blizzaga ...) of the element the enemy is weakest to; if the mate has no -ga of '
        .. 'that element, its strongest -ga of any element. Nothing when it knows no -ga, so a single nuke rule below can act. '
        .. 'Hits every monster near the target: pair it with "Enemies: count".',
    burst  = 'The best spell for the open magic burst: an element of the skillchain, the enemy\'s weakest resistance, '
        .. 'enough MP, not on recast, and a cast that ends before the window closes. Use it with "A magic burst is possible". '
        .. 'Elemental magic and elemental Ninjutsu (Katon ... Suiton) both burst; a mate with both uses its magic. A Summoner '
        .. 'bursts with the Blood Pact "Burst pact" instead.',
}

-- The condition builder (Target -> Conditions -> Action): a subject, a comparison and a value. Each pair is one engine
-- condition; nothing here is emulated. Conditions outside it (level, random, timer, ...) stay as they are in existing
-- rules and are shown with their own names.
M.SUBJECTS = {
    { key = 'ALWAYS',  label = 'Always',      ops = { { 'always', 'ALWAYS' } } },
    { key = 'HP',      label = 'HP',          ops = { { 'below', 'HPP_LT' }, { 'at least', 'HPP_GTE' } }, unit = '%', default = 50 },
    -- All five MP conditions keep their original IDs. HAS_MP checks maximum MP, even on a non-caster.
    { key = 'MP',      label = 'MP',          ops = { { 'below', 'MPP_LT' }, { 'at least', 'MPP_GTE' },
                                                      { 'below (only if it has MP)', 'HAS_MP_MPP_LT', late = true },
                                                      { 'at least (only if it has MP)', 'HAS_MP_MPP_GTE', late = true },
                                                      { 'maximum MP above 0', 'HAS_MP', late = true } }, unit = '%', default = 50 },
    { key = 'TP',      label = 'TP',          ops = { { 'below', 'TP_LT' }, { 'at least', 'TP_GTE' } }, unit = 'TP', default = 1000 },
    { key = 'MISSING', label = 'Missing HP',  ops = { { 'at least', 'HP_MISSING' } }, unit = 'HP', default = 500, advanced = true },
    { key = 'AGGRO',   label = 'Aggro',       ops = { { 'this mate has it', 'HAS_TOP_ENMITY' },
                                                      { 'this mate does not have it', 'NOT_HAS_TOP_ENMITY' } } },
    -- (0.4.40, 2026-12-13, server capability hatename1) how close this mate is to taking the monster, in percent of the most hated
    -- (0.4.45, alliances; server cap allyhate1) "below N% of the tank's": offered when the server's catalog has it (late)
    { key = 'HATE',    label = 'My hate',     ops = { { 'below', 'HATE_LT' }, { 'at least', 'HATE_GTE' },
                                                      { 'below (of the tank\'s)', 'HATE_LT_TANK', late = true, ally = true } }, unit = '%', default = 80 },
    -- (hotfix 2026-11-21) the engine's party tank test (a party member whose main job is NIN, PLD or RUN; the rule's
    -- target does not matter). The Basic Warrior starter uses NOT_PT_HAS_TANK, which the builder could not offer.
    { key = 'PTTANK',  label = 'Party has a tank', ops = { { 'yes (a NIN, PLD or RUN)', 'PT_HAS_TANK' },
                                                      { 'no', 'NOT_PT_HAS_TANK' } } },
    { key = 'STATUS',  label = 'Status',      ops = { { 'has', 'STATUS' }, { 'is missing', 'NOT_STATUS' } } },
    { key = 'ENEMY',   label = 'Enemy action', ops = { { 'is casting a spell', 'CASTING_MA' }, { 'is readying a weapon skill', 'READYING_WS' },
                                                      { 'is readying a special move', 'READYING_MS' },
                                                      { 'is readying a job ability', 'READYING_JA' },
                                                      -- (0.4.42, alliances; server cap ally2) what a Stun in turn waits for
                                                      { 'is readying an area special move', 'READYING_MS_AOE', late = true, ally = true },
                                                      { 'is casting an area spell', 'CASTING_MA_AOE', late = true, ally = true } }, enemyOnly = true },
    -- (server version 5) the mate's own recast of a job ability is running (whatever the rule's target is)
    -- (0.4.58, 2026-12-16, Discord mark devlin: "a condition to delay the weapon skill until SATA is ready") and its recast is
    -- over: "Sneak Attack is ready -> SA + TA, then Viper Bite". Offered when the server's catalog has JA_READY
    { key = 'COOLDOWN', label = 'Ability (the mate\'s)', ops = { { 'is on cooldown', 'JA_ON_COOLDOWN' },
                                                              { 'is ready (no cooldown)', 'JA_READY', late = true } } },
    -- (job expansion, server version 6) Utsusemi shadows / Blink images left below a number (MOD_LT): Utsusemi again
    -- before the last shadow goes
    { key = 'SHADOWS', label = 'Shadows / images', ops = { { 'below', 'MOD_LT' } }, default = 'UTSUSEMI.2' },
    -- (community feedback F1/F2, server version 11) the enemy's family, and counts: offered only when the server's catalog
    -- describes them (catm "jmf")
    { key = 'FAMILY',  label = 'Enemy family',  ops = { { 'is', 'ENEMY_FAMILY' } }, default = 'GOBLIN', advanced = true },
    -- (0.4.40, server capability hatename1) one monster by its name, and one of its moves
    { key = 'ENAME',   label = 'Enemy name',    ops = { { 'is', 'ENEMY_NAMED' }, { 'is not', 'NOT_ENEMY_NAMED' } } },
    { key = 'EMOVE',   label = 'Enemy move',    ops = { { 'is readying or using', 'ENEMY_MOVE' } } },
    { key = 'PCOUNT',  label = 'Party members (count)', ops = { { 'count', 'PARTY_COUNT' } }, default = 'AT_LEAST.2.ASLEEP', advanced = true },
    { key = 'ECOUNT',  label = 'Enemies (count)', ops = { { 'count', 'ENEMY_COUNT' } }, default = 'AT_LEAST.3.0.10', advanced = true },
    -- (2026-11-29) the enemy's ecosystem (Undead, Aquan ...; catm "jmfso") and "not in a fight" (the rule then also runs
    -- out of combat, when the squad gathers): offered only when the server's catalog describes them
    { key = 'ECOSYS',  label = 'Enemy ecosystem', ops = { { 'is', 'ENEMY_ECOSYSTEM' },
                                                          -- (2026-12-06, r65) with the server's capability noteco1
                                                          { 'is not', 'NOT_ENEMY_ECOSYSTEM', late = true } },
      default = 'UNDEAD', advanced = true },
    { key = 'OOC',     label = 'Out of combat', ops = { { 'yes (nobody is fighting)', 'OUT_OF_COMBAT' } } },
    -- (F20, server version 12) an effect Erase can remove now (Erase's own check: the Erasable flag and a duration, so a
    -- permanent effect never makes the rule repeat). Offered only when the catalog describes it (catm "jmfs").
    { key = 'ERASE',   label = 'Erasable debuff', ops = { { 'has one (Erase can remove it)', 'ERASABLE' } } },
    -- (0.4.11, the owner) the counterpart for buffs: an effect Dispel / Finale can remove now (capability logic1)
    { key = 'DISPEL',  label = 'Dispellable buff', ops = { { 'has one (Dispel can remove it)', 'DISPELLABLE' } } },
    -- (0.4.5, Corsair) the roll a Double-Up is for: below a number you choose, below its lucky number, or on its unlucky
    -- number. Offered for Corsair Rule Sets (and a mate with Corsair as its support job) when the catalog describes them.
    { key = 'ROLL',    label = 'Phantom Roll', ops = { { 'below', 'ROLL_BELOW' }, { 'below its lucky number', 'ROLL_BELOW_LUCKY' },
                                                       { 'is its unlucky number', 'ROLL_UNLUCKY' },
                                                       -- (0.4.6, Discord Syfin) with the server's capability "rcond"
                                                       { 'is its lucky number', 'ROLL_LUCKY', late = true },
                                                       { 'is not its lucky number', 'ROLL_NOT_LUCKY', late = true } },
      default = 9, jobs = { COR = true } },
    -- (0.4.6, Discord Neet) a party role (a !squad partyrole setting, else the main job), mostly about "Its enemy's target":
    -- "Its enemy's target: Party role is a Mage -> Provoke". Offered when the catalog describes it (capability "rcond").
    { key = 'ROLE',    label = 'Party role', ops = { { 'is a Tank', 'IN_ROLE_TANK' }, { 'is Melee', 'IN_ROLE_MELEE' },
                                                     { 'is a Mage', 'IN_ROLE_MAGE' }, { 'is Ranged', 'IN_ROLE_RANGED' },
                                                     -- (0.4.9, the owner) with the server's capability prmulti
                                                     { 'is not a Tank', 'NOT_IN_ROLE_TANK', late = true },
                                                     { 'is not Melee', 'NOT_IN_ROLE_MELEE', late = true },
                                                     { 'is not a Mage', 'NOT_IN_ROLE_MAGE', late = true },
                                                     { 'is not Ranged', 'NOT_IN_ROLE_RANGED', late = true },
                                                     -- (0.4.13, 2026-12-03) with the server's capability healer1
                                                     { 'is a Healer', 'IN_ROLE_HEALER', late = true },
                                                     { 'is not a Healer', 'NOT_IN_ROLE_HEALER', late = true } } },
    -- (0.4.74, 2026-12-31, Discord blitz; server cap jobcond1) the main / support job is one of the ticked jobs
    { key = 'JOB',     label = 'Job', ops = { { 'Main job is', 'MAIN_JOB_IN' }, { 'Support job is', 'SUB_JOB_IN' } } },
    -- (0.4.13, 2026-12-03, Discord Jaymz / Tetsu) a monster's immunity to an effect (Slow, Blind, Sleep ...), and whether it
    -- takes physical / magic damage at all. Mostly "Its enemy: is not immune to Slow -> Slow". Capability healer1.
    { key = 'IMMUNE',  label = 'Immunity', ops = { { 'is immune to', 'IMMUNE_TO' }, { 'is not immune to', 'NOT_IMMUNE_TO' } },
      default = 'SLOW' },
    -- (0.4.14, 2026-12-05, Discord Jaymz: "I expected takes magic dmg / is magic immune") the opposites, when the server's
    -- catalog describes them (late): "takes physical damage" is any monster not fully immune to it. Not each other's
    -- opposite: most monsters take both kinds.
    { key = 'DMGIMMUNE', label = 'Damage', ops = { { 'takes no physical damage (immune)', 'PHYSICAL_IMMUNE' },
                                                     { 'takes no magic damage (immune)', 'MAGIC_IMMUNE' },
                                                     { 'takes physical damage', 'PHYSICAL_TAKES', late = true },
                                                     { 'takes magic damage', 'MAGIC_TAKES', late = true } } },
    -- (0.4.30, 2026-12-10, Discord arioch / Phenomffxi; server capability sugg1) a monster's weakness to a damage type (its
    -- family's data), and the effect of a 2-hour ability: "Its enemy: is under a 2-hour -> Stun"
    { key = 'WEAKNESS', label = 'Weakness', ops = { { 'is weak to', 'WEAK_TO' }, { 'resists', 'RESISTS_TO' } }, default = 'SLASHING' },
    { key = 'TWOHOUR', label = '2-hour ability', ops = { { 'is under', 'UNDER_TWO_HOUR' } }, default = 'ANY' }, -- (0.4.30: then Any or one 2-hour)
    -- (job expansion) the advanced conditions: offered only with "More conditions" ticked (a saved rule with one is
    -- always shown)
    -- (0.4.21, Gambits-only plan, server capability pet1) the mate's own pet: out or not, on the mate's enemy or not. Its HP
    -- and effects are read with the subject "Its pet" on the usual conditions.
    { key = 'PET',     label = 'Pet', ops = { { 'has one out', 'HAS_PET' }, { 'has none out', 'NOT_HAS_PET' },
                                              { 'is fighting its enemy', 'PET_FIGHTS_ENEMY' },
                                              { 'is out but not on its enemy', 'NOT_PET_FIGHTS_ENEMY' } },
      jobs = { BST = true, DRG = true, PUP = true, SMN = true, GEO = true } },
    -- (0.4.71, the optional jobs; server capability optjobs1) a Geomancer's luopan never moves: left behind, it blocks the
    -- next one until it is gone. "Self: Luopan is farther from my enemy than 15 yalms -> Full Circle"
    { key = 'LUOPAN', label = 'Luopan', ops = { { 'is farther from my enemy than', 'PET_FAR_FROM_ENEMY' } }, unit = ' yalms', default = 15,
      jobs = { GEO = true } },
    -- (0.4.71) the Dancer's and the Rune Fencer's own conditions, hidden until now (the Stock sets used them)
    { key = 'SAMBA', label = 'Samba', ops = { { 'none is on', 'NO_SAMBA' } }, jobs = { DNC = true } },
    { key = 'RUNES', label = 'Runes', ops = { { 'are not at their maximum', 'NO_MAX_RUNE' }, { 'has at least one', 'HAS_RUNES' },
                                              { 'none fits what the enemy last cast', 'NO_RUNE_FOR_CAST' } }, jobs = { RUN = true } },
    -- (0.4.21, server capability ws1) another party member is ready to close a skillchain this mate opens now
    { key = 'SCPARTNER', label = 'Skillchain partner', ops = { { 'is ready to close', 'SC_PARTNER_READY' } } },
    -- (0.4.22, server capability wsonly1) this mate is farther from its enemy than its melee reach, or within it
    { key = 'REACH', label = 'Melee reach', ops = { { 'the enemy is out of my reach', 'NOT_IN_MELEE_REACH' },
                                                   { 'the enemy is within my reach', 'IN_MELEE_REACH' } } },
    -- (0.4.41, alliances; server cap ally1) what hard content needs: the enemy starts something on a watchlist of the plan (a
    -- TP move, a spell, an ability, by name), it has one of some effects, it is the kill target
    -- (0.4.56: ally = only with Show alliance fields, M.ally_fields)
    { key = 'WATCH', label = 'Watchlist', ops = { { 'the enemy starts something on', 'ENEMY_WATCH' } }, default = 'STUN', ally = true },
    { key = 'EFFECTS', label = 'Enemy effects', ops = { { 'the enemy has one of', 'ENEMY_EFFECTS' } }, default = 'CHAINSPELL.MANAFONT', ally = true },
    -- (0.4.61, 2026-12-17; server cap maintank1) the hate rows of the Stock Alliance sets use it
    { key = 'MAINTANK', label = 'Main tank', ops = { { 'is not on this monster', 'MAIN_TANK_NOT_ON' } }, ally = true },
    -- (0.4.74, 2026-12-31; server cap plansup1) what the plan says about healing the active tank
    { key = 'PLAN', label = 'Plan', ops = { { 'HP is below its value, else', 'PLAN_HP_LT' }, { 'says Regen', 'PLAN_REGEN' } }, unit = '%', default = 50, ally = true },
    { key = 'KILLORDER', label = 'Kill order', ops = { { 'the enemy is the kill target', 'ENEMY_KILL_NEXT' } }, ally = true },
    -- (0.4.42, alliances; server cap ally2) what a sleep on an add waits for: nobody fights that monster
    { key = 'FOUGHT', label = 'Fought by', ops = { { 'nobody of your party or alliance (and not the kill target)', 'NOT_FOUGHT' } }, ally = true },
    { key = 'SKILLCHAIN', label = 'Skillchain', ops = { { 'a magic burst is possible', 'MB_AVAILABLE' },
                                                        { 'a skillchain is open', 'SC_AVAILABLE' },
                                                        { 'no skillchain is open', 'NOT_SC_AVAILABLE' } },
      enemyOnly = true, advanced = true },
    { key = 'LEVEL',   label = 'Level',       ops = { { 'below', 'LVL_LT' }, { 'at least', 'LVL_GTE' } }, unit = '', default = 30,
      advanced = true },
    { key = 'TIMER',   label = 'Timer',       ops = { { 'every', 'TIMER' } }, unit = 's', default = 60, advanced = true },
    { key = 'RANDOM',  label = 'Random',      ops = { { 'chance', 'RANDOM' } }, unit = '%', default = 50, advanced = true },
}

-- (job expansion) how the conditions are offered: common (always in the builder), advanced (with "More conditions"),
-- hidden (never offered: other jobs' conditions or engine internals; a saved rule with one is still shown and kept)
M.CONDITION_CLASS = {}
for _, subj in ipairs(M.SUBJECTS) do
    for _, op in ipairs(subj.ops) do
        M.CONDITION_CLASS[op[2]] = subj.advanced and 'advanced' or 'common'
    end
end
for _, id in ipairs({ 'CASTING_DEBUFF', 'CASTING_ELEMENT_MA', 'CAST_ELE_MA_SELF', 'CASTING_ELE_MA_AOE', 'NEED_ELE_BAREFFECT',
                      'NO_STORM', 'LUNGE_MB_AVAILABLE', 'STATUS_FLAG', 'IS_ECOSYSTEM' }) do -- (0.4.71: NO_SAMBA, NO_MAX_RUNE and HAS_RUNES are offered)
    M.CONDITION_CLASS[id] = 'hidden'
end
M.SUBJECT_OF = {}   -- condition id -> subject, op index
for _, subj in ipairs(M.SUBJECTS) do
    for i, op in ipairs(subj.ops) do
        M.SUBJECT_OF[op[2]] = { subj = subj, op = i }
    end
end

-- (0.3.1) what each subject checks (the engine's conditions in gambits_container.cpp), as a tooltip per dropdown entry
M.SUBJECT_HELP = {
    -- (0.4.41, alliances)
    WATCH      = 'The enemy starts something that is on a watchlist of your plan: a TP move it readies, a spell it starts or an '
        .. 'ability it uses, matched by name. Type the watchlist\'s name (stun). The lists themselves belong to the plan '
        .. '(!squad watchlist stun add Absolute Terror), so one Rule Set serves every fight.',
    EFFECTS    = 'The enemy has one of up to three status effects, e.g. Chainspell or Manafont: stun the instant casts that follow.',
    MAINTANK   = 'True while no main tank fights your enemy, or when this member is the main tank. On a hate rule (Provoke, Flash) it leaves '
        .. 'the main tank\'s monster to the main tank.',
    MAINTANK_YOU = ' You count when your role is Tank.', -- (0.4.64; server cap tankyou1)
    PLAN       = 'What Plan > Support in the Squads menu says about the active tank. HP: below the plan\'s number for this healer, or below '
        .. 'the number here when the plan has none. Regen: true when the plan\'s row for that tank says Regen.',
    KILLORDER  = 'The enemy is the first of the kill order (/p kill <t>). False while there is no kill order.',
    FOUGHT     = 'Nobody of your party or alliance fights this monster now (nobody is engaged on it, no damage spell or weapon '
        .. 'skill is on its way to it) and it is not the kill target. The Stock sleep rows use it on "Enemy add": an add that '
        .. 'somebody attacks is never put to sleep.',
    LUOPAN     = 'A Geomancer\'s luopan stays where it was set. This is true while one is out and stands farther than so many '
        .. 'yalms from the enemy the Geomancer fights; false with no luopan or no enemy. With Full Circle it takes the old '
        .. 'luopan away (and gives some of its MP back), so a rule "Luopan: has none out -> Geo-..." can set a new one.',
    SAMBA      = 'True while neither Drain Samba nor Haste Samba is on the Dancer.',
    RUNES      = 'A Rune Fencer\'s runes: one at level 5, two at 35, three at 65. "None fits what the enemy last cast" is true '
        .. 'when the enemy has cast a spell of an element and the mate holds no rune against it; pair it with the action '
        .. '"Rune to fit".',
    PET        = 'This mate\'s own pet (jug pet, wyvern, avatar, automaton, luopan): whether one is out, and whether it is fighting the '
        .. 'enemy the mate fights ("out but not on its enemy" needs both a pet and an enemy). For the pet\'s HP or effects, '
        .. 'choose "Its pet" as who the condition is about.',
    REACH      = 'Whether this mate stands within its melee reach of the enemy it fights (about where its normal attacks hit) or '
        .. 'farther away. Always about the mate itself and its enemy; false with no enemy. "Enemy: the enemy is out of my '
        .. 'reach -> Ranged attack" makes a mate that stands at a range shoot, and one that fights up close not.',
    SCPARTNER  = 'Another party member (a mate, a bot, you) is alive, near the enemy, has 1000 TP and a weapon skill, so a '
        .. 'skillchain this mate opens now can be closed. Use it with "TP at least 1000" and "no skillchain is open".',
    ALWAYS     = 'No condition: the rule is used whenever it is reached and its action is possible.',
    HP         = 'The target\'s HP in percent of its maximum HP.',
    MP         = 'A target with no MP pool counts as 0% for "below". "Below (only if it has MP)" skips that target. '
        .. '"Maximum MP above 0" includes MP from gear or merits, even on a non-caster with 0 current MP. '
        .. 'To restrict Refresh to specific roles, use Party role instead.',
    MPUSER     = 'MP in percent, only for targets that have MP: a target without MP (a Warrior) never matches.',
    HASMP      = 'True when the target has MP at all (maximum MP above 0).',
    -- (0.4.9) the merged MP type: see MP above (the old MPUSER / HASMP entries stay for old help lookups)
    TP         = 'The target\'s TP (0-3000).',
    MISSING    = 'How many HP the target is missing: maximum HP minus current HP.',
    AGGRO      = 'Whether THIS squad mate has the monster\'s attention (it is the one being hit), whoever the rule is for. The row\'s '
        .. 'choice only decides which monster: the rule\'s enemy, an Add, or its own. For who else is being hit use Its enemy\'s target.',
    HATE       = 'This mate\'s hate on the enemy it fights, in percent of the one the enemy hates most (100% = this mate). '
        .. '"My hate below 80% -> Thunder III" stops nuking before the enemy turns, until the tank has pulled ahead. It is read '
        .. 'before the action: one big nuke at 79% can still go past the tank. "Below (of the tank\'s)" measures against the tank '
        .. 'instead: the main tank (the alliance\'s tanks list, else the party role Tank; a dead or weakened one is passed over), '
        .. 'so two nukers cannot climb past it together. True for the tank itself; with no tank standing it is plain "below"; '
        .. 'while the tank has no hate on that enemy yet it is false, and the rule waits.',
    ENAME      = 'The enemy has this name, as you see it in the game. Type a part of it and pick it in the list. For a rule that is '
        .. 'only for one notorious monster, or for everything but that one ("is not"). Works with any target: Self, Party, Enemy ...',
    EMOVE      = 'The enemy is readying this special move or weapon skill, or is in the middle of it: "Enemy move Hundred Fists -> '
        .. 'Dodge" or a Stun kept for one move. Type a part of the name and pick it in the list. An instant move can be answered, '
        .. 'not stopped. Works with any target: Self, Party, Enemy ...',
    PTTANK     = 'Whether the party has a tank (a member whose main job is NIN, PLD or RUN). The rule\'s target does not matter.',
    STATUS     = 'Whether the target has a status effect (a buff or a debuff), e.g. Protect missing -> Protect.',
    ENEMY      = 'What the enemy is doing now (target Enemy only): casting a spell, or readying a weapon skill, special move '
        .. 'or job ability. (Alliances) "an area special move" is one that hits an area or a cone, "an area spell" one that '
        .. 'hits an area: what the Stock Stun waits for.',
    COOLDOWN   = 'Looks at the recast of a job ability of the squad mate, whatever the rule\'s target is. It is also "ready" for an '
        .. 'ability the mate does not have.',
    SHADOWS    = 'How many Utsusemi shadows or Blink images the target has left.',
    FAMILY     = 'The kind of monster the squad mate is fighting (Goblin, Orc, Bat ...). It looks at the enemy whatever the rule\'s '
        .. 'target is, so "Self" or "Party" rules can use it: Enemy family is Goblin -> Barfira.',
    PCOUNT     = 'How many party members (you, the party and the mates, within 20 yalms of this mate) match: all of them, the ones '
        .. 'asleep, or the ones with a status. E.g. at least 2 asleep -> Curaga, otherwise -> Cure.',
    ECOUNT     = 'How many monsters fighting the party are within reach of the mate\'s enemy, above an HP %. Monsters only '
        .. 'standing nearby do not count. E.g. at least 3 above 30% -> Stonega, otherwise -> Stone.',
    ECOSYS     = 'The enemy the mate fights is of this ecosystem (Undead, Arcana, Aquan ...), whatever the rule\'s target. '
        .. 'E.g. Undead -> Banish, or for the party: Aquan -> Barthundra.',
    OOC        = 'Nobody of the party is fighting, you are not in a town, and you have stood still for 3 seconds. The rule also runs between fights, when the squad gathers, '
        .. 'and never in a fight. E.g. Protect missing -> Protectra, so everyone is in reach when it lands.',
    SKILLCHAIN = 'The enemy\'s skillchain state: an open skillchain, or a magic burst window now. It is always about the enemy: '
        .. 'with another target (Self: a magic burst is possible -> Elemental Seal) the condition is set to Enemy for you.',
    LEVEL      = 'The target\'s level.',
    TIMER      = 'True the first time, then once every so many seconds.',
    RANDOM     = 'True with this chance (in percent) each time the rule is checked.',
    ERASE      = 'True while the target has an effect Erase can remove now: an erasable debuff that wears off by itself. A '
        .. 'permanent effect does not count, so an Erase rule never repeats on something it cannot remove.',
    ROLL       = 'The Corsair\'s last roll, while it may still Double-Up (target Self). Choose the number to stop on: Roll below 9 '
        .. '-> Double-Up goes again until the roll is 9 or more (a roll over 11 is a bust). "Below its lucky number" stops on the '
        .. 'lucky number (or past it); "is its unlucky number" goes again on the unlucky one. "Is not its lucky number" '
        .. 'with "below 6": Double-Up on 1-3 and 5, stop on a lucky 4.',
    DISPEL     = 'True while the one the condition is about has an effect Dispel (or Finale) can remove now: a buff with the '
        .. 'Dispelable flag that wears off by itself. Mostly about the enemy: Its enemy: Dispellable buff -> Dispel (RDM) or '
        .. 'Magic Finale (BRD). A permanent effect does not count, so the rule never repeats on something it cannot remove.',
    ROLE       = 'The party role of the one the condition is about: the role set in Party roles (below), else the main job '
        .. '(Tank: PLD, RUN; Ranged: RNG, COR; Mage and Melee by job; a WHM is Mage and Healer). Use it with the subject "Its enemy\'s target": '
        .. 'Its enemy\'s target is a Mage -> Provoke. A monster has no role.',
    JOB        = 'The main job, or the support job, of the one the condition is about is one of the jobs you tick. With a party target the '
        .. 'rule goes on to the next member when it does not hold: "Party member: Party role is a Tank, Main job is PLD or NIN, '
        .. 'Support job is DRK, HP below 70% -> Cure to fit". You count too. A member without a support job never '
        .. 'has the right one; a monster or a pet has no job here.',
    IMMUNE     = 'Whether a monster can be given this effect at all (its immunities in the game data). Use it with the subject '
        .. 'Its enemy: "Its enemy: is not immune to Slow -> Slow", so a mate does not keep casting what never lands. A party member '
        .. 'is never immune here.',
    DMGIMMUNE  = 'Whether a monster takes no physical (or no magic) damage at all, e.g. a Ghost against weapons. Pair it with '
        .. '"Its enemy" to switch to magic, or to stop nuking a monster that shrugs off spells.',
    WEAKNESS   = 'Whether a monster takes more (weak to) or less (resists) of a damage type than normal: slashing, piercing, '
        .. 'blunt, hand-to-hand, magic, or an element. From its family\'s data in the game: many plain families have none, '
        .. 'then both are false. Use it with "Its enemy": "Its enemy: is weak to Blunt -> Brainshaker".',
    TWOHOUR    = 'Whether the one the condition is about has the effect of a 2-hour ability on: Chainspell, Mighty Strikes, '
        .. 'Hundred Fists, Manafont, Perfect Dodge, Invincible, Blood Weapon, Soul Voice, Eagle Eye Shot, Meikyo Shisui, '
        .. 'Astral Flow, Spirit Surge, Azure Lore, Overdrive or Trance. Choose Any, or one of them in the next box: '
        .. '"Its enemy: is under Chainspell -> Stun" stuns a chainspelling monster each time Stun is ready.',
}

-- (0.4.30) the damage types of Weakness (server R.WEAKNESS_TYPES), as the picker shows them
M.DMG_TYPES = { 'SLASHING', 'PIERCING', 'BLUNT', 'HAND_TO_HAND', 'MAGIC', 'FIRE', 'ICE', 'WIND', 'EARTH', 'THUNDER', 'WATER',
                'LIGHT', 'DARK' }
M.DMG_TYPE_LABEL = { HAND_TO_HAND = 'Hand-to-hand' }

-- (0.4.30, the owner 2026-12-10) the 2-hours of UNDER_TWO_HOUR (server R.TWO_HOUR_TYPES); ANY = any of them
M.TWO_HOURS = { 'ANY', 'CHAINSPELL', 'MIGHTY_STRIKES', 'HUNDRED_FISTS', 'MANAFONT', 'PERFECT_DODGE', 'INVINCIBLE',
                'BLOOD_WEAPON', 'SOUL_VOICE', 'EAGLE_EYE_SHOT', 'MEIKYO_SHISUI', 'ASTRAL_FLOW', 'SPIRIT_SURGE', 'AZURE_LORE',
                'OVERDRIVE', 'TRANCE' }
M.TWO_HOUR_LABEL = { ANY = 'Any 2-hour', EAGLE_EYE_SHOT = 'Eagle Eye Shot' }

-- the names a kind-k condition takes: the 2-hours for UNDER_TWO_HOUR, else the damage types
function M.k_names(cond)
    return cond == 'UNDER_TWO_HOUR' and M.TWO_HOURS or M.DMG_TYPES
end

function M.two_hour_label(v)
    v = (v == nil or v == '') and 'ANY' or v
    return M.TWO_HOUR_LABEL[v] or M.pretty(v)
end

-- (0.4.13) the immunities a monster can have (xi.immunity), as the picker shows them
M.IMMUNITIES = { 'SLOW', 'PARALYZE', 'BLIND', 'SILENCE', 'POISON', 'GRAVITY', 'BIND', 'STUN', 'LIGHT_SLEEP', 'DARK_SLEEP',
                 'PETRIFY', 'ELEGY', 'REQUIEM', 'ADDLE', 'ASPIR', 'TERROR', 'DISPEL', 'PLAGUE', 'CURSE' }
M.IMMUNITY_LABEL = { SLOW = 'Slow', PARALYZE = 'Paralyze', BLIND = 'Blind', SILENCE = 'Silence', POISON = 'Poison',
                     GRAVITY = 'Gravity', BIND = 'Bind', STUN = 'Stun', LIGHT_SLEEP = 'Sleep (light: Lullaby, Repose)',
                     DARK_SLEEP = 'Sleep (dark: Sleep, Sleep II)', PETRIFY = 'Petrify', ELEGY = 'Elegy', REQUIEM = 'Requiem',
                     ADDLE = 'Addle', ASPIR = 'Aspir', TERROR = 'Terror', DISPEL = 'Dispel', PLAGUE = 'Plague', CURSE = 'Curse' }

-- Status effects offered first in the picker (any other effect can be typed; the server checks the name)
M.COMMON_EFFECTS = { 'PROTECT', 'SHELL', 'REGEN', 'HASTE', 'STONESKIN', 'BLINK', 'COPY_IMAGE', 'AQUAVEIL', 'REFRESH', 'RERAISE',
                     'POISON', 'PARALYSIS', 'BLINDNESS', 'SILENCE', 'PETRIFICATION', 'DISEASE', 'PLAGUE', 'CURSE_I',
                     'SLEEP_I', 'SLOW', 'WEIGHT', 'BIND', 'BIO', 'DIA', 'DOOM' }

-- condition id -> { label, unit } ; unit: '%', 'HP', 's' (seconds), '' (a plain number), 'effect', nil (no value)
M.COND_LABELS = {
    ALWAYS             = { 'Always' },
    HPP_LT             = { 'HP below', '%' },
    HPP_GTE            = { 'HP at least', '%' },
    MPP_LT             = { 'MP below', '%' },
    MPP_GTE            = { 'MP at least', '%' },
    TP_LT              = { 'TP below', '' },
    CASTING_DEBUFF     = { 'Casting a debuff' },
    CASTING_ELEMENT_MA = { 'Casting elemental magic' },
    CAST_ELE_MA_SELF   = { 'Casting elemental magic on itself' },
    CASTING_ELE_MA_AOE = { 'Casting area elemental magic' },
    CASTING_MA_AOE     = { 'Casting an area spell' },             -- (0.4.42, alliances)
    READYING_MS_AOE    = { 'Readying an area special move' },
    NOT_FOUGHT         = { 'Nobody of the alliance fights it' },
    NEED_ELE_BAREFFECT = { 'Needs an element bar-spell' },
    NO_SAMBA           = { 'No samba active' },
    NO_STORM           = { 'No storm active' },
    NO_MAX_RUNE        = { 'Runes not at maximum' },
    HAS_RUNES          = { 'Has runes' },
    TP_GTE             = { 'TP at least', '' },
    LVL_LT             = { 'Level below', '' },
    LVL_GTE            = { 'Level at least', '' },
    HP_MISSING         = { 'HP missing at least', 'HP' },
    RANDOM             = { 'Random chance', '%' },
    TIMER              = { 'Every', 's' },
    STATUS             = { 'Has effect', 'effect' },
    NOT_STATUS         = { 'Missing effect', 'effect' },
    HAS_TOP_ENMITY     = { 'Has the enemy\'s attention' },
    NOT_HAS_TOP_ENMITY = { 'Does not have the enemy\'s attention' },
    PT_HAS_TANK        = { 'Party has a tank' },
    NOT_PT_HAS_TANK    = { 'Party has no tank' },
    SC_AVAILABLE       = { 'A skillchain is open' },
    NOT_SC_AVAILABLE   = { 'No skillchain is open' },
    MB_AVAILABLE       = { 'A magic burst is possible' },
    LUNGE_MB_AVAILABLE = { 'A Lunge burst is possible' },
    READYING_WS        = { 'Readying a weapon skill' },
    READYING_MS        = { 'Readying a special move' },
    READYING_JA        = { 'Readying a job ability' },
    CASTING_MA         = { 'Casting a spell' },
    HAS_MP             = { 'Maximum MP above 0' },
    HAS_MP_MPP_LT      = { 'MP below (max MP > 0)', '%' },
    HAS_MP_MPP_GTE     = { 'MP at least (max MP > 0)', '%' },
    JA_ON_COOLDOWN     = { 'On cooldown:', 'ja' },
    JA_READY           = { 'Ready:', 'ja' },         -- (0.4.58)
    MOD_LT             = { 'Below:', 'mod' },
    ENEMY_FAMILY       = { 'Enemy is', 'family' },   -- (F1/F2, server version 11)
    ENEMY_ECOSYSTEM    = { 'Enemy is', 'ecosys' },   -- (2026-11-29, catm "jmfso")
    NOT_ENEMY_ECOSYSTEM = { 'Enemy is not', 'ecosys' }, -- (2026-12-06, r65, cap noteco1)
    OUT_OF_COMBAT      = { 'Out of combat' },
    PARTY_COUNT        = { 'Party members', 'pcount' },
    ENEMY_COUNT        = { 'Enemies', 'ecount' },
    ERASABLE           = { 'Has an erasable debuff' },   -- (F20, server version 12)
    ROLL_BELOW         = { 'Roll below', '' },           -- (0.4.5, Corsair)
    ROLL_BELOW_LUCKY   = { 'Roll below its lucky number' },
    ROLL_UNLUCKY       = { 'Roll is its unlucky number' },
    ROLL_LUCKY         = { 'Roll is its lucky number' },      -- (0.4.6)
    ROLL_NOT_LUCKY     = { 'Roll is not its lucky number' },
    IN_ROLE_TANK       = { 'Party role is Tank' },
    IN_ROLE_MELEE      = { 'Party role is Melee' },
    IN_ROLE_MAGE       = { 'Party role is Mage' },
    IN_ROLE_RANGED     = { 'Party role is Ranged' },
    NOT_IN_ROLE_TANK   = { 'Party role is not Tank' },      -- (0.4.9)
    NOT_IN_ROLE_MELEE  = { 'Party role is not Melee' },
    NOT_IN_ROLE_MAGE   = { 'Party role is not Mage' },
    NOT_IN_ROLE_RANGED = { 'Party role is not Ranged' },
    DISPELLABLE        = { 'Has a dispellable buff' },    -- (0.4.11)
    IN_ROLE_HEALER     = { 'Party role is Healer' },      -- (0.4.13)
    NOT_IN_ROLE_HEALER = { 'Party role is not Healer' },
    IMMUNE_TO          = { 'Immune to', 'immunity' },
    NOT_IMMUNE_TO      = { 'Not immune to', 'immunity' },
    PHYSICAL_IMMUNE    = { 'Takes no physical damage (immune)' },
    MAGIC_IMMUNE       = { 'Takes no magic damage (immune)' },
    PHYSICAL_TAKES     = { 'Takes physical damage' },     -- (0.4.14)
    PET_FAR_FROM_ENEMY = { 'Luopan farther from my enemy than', ' yalms' }, -- (0.4.71)
    NO_RUNE_FOR_CAST   = { 'No rune fits what the enemy last cast' },      -- (0.4.71)
    HAS_PET            = { 'Has a pet out' },              -- (0.4.21)
    NOT_HAS_PET        = { 'Has no pet out' },
    PET_FIGHTS_ENEMY   = { 'Its pet is fighting its enemy' },
    NOT_PET_FIGHTS_ENEMY = { 'Its pet is out but not on its enemy' },
    SC_PARTNER_READY   = { 'A partner is ready to close a skillchain' },
    NOT_IN_MELEE_REACH = { 'The enemy is out of my melee reach' },  -- (0.4.22)
    ENEMY_WATCH        = { 'Enemy starts something on the watchlist', 'watchlist' }, -- (0.4.41, alliances)
    ENEMY_EFFECTS      = { 'Enemy has one of', 'effects' },
    ENEMY_KILL_NEXT    = { 'Enemy is the kill target' },
    MAIN_TANK_NOT_ON   = { 'The main tank is not on this monster' }, -- (0.4.61)
    IN_MELEE_REACH     = { 'The enemy is within my melee reach' },
    MAGIC_TAKES        = { 'Takes magic damage' },
    WEAK_TO            = { 'Weak to', 'dmgtype' },             -- (0.4.30)
    RESISTS_TO         = { 'Resists', 'dmgtype' },
    HATE_LT            = { 'My hate below', '%' },             -- (0.4.40)
    HATE_GTE           = { 'My hate at least', '%' },
    HATE_LT_TANK       = { 'My hate below', '% of the tank\'s' }, -- (0.4.45)
    ENEMY_NAMED        = { 'Enemy is', 'name' },
    NOT_ENEMY_NAMED    = { 'Enemy is not', 'name' },
    ENEMY_MOVE         = { 'Enemy move:', 'name' },
    UNDER_TWO_HOUR     = { 'Under', 'twohour' },               -- (0.4.30) "Under Chainspell", "Under Any 2-hour"
    MAIN_JOB_IN        = { 'Main job is', 'jobs' },            -- (0.4.74) "Main job is PLD or NIN"
    SUB_JOB_IN         = { 'Support job is', 'jobs' },
    PLAN_HP_LT         = { 'HP below the plan\'s value, else', '%' }, -- (0.4.74) "HP below the plan's value, else 50%"
    PLAN_REGEN         = { 'The plan says Regen' },
}

function M.dmg_type_label(v)
    return v and v ~= '' and (M.DMG_TYPE_LABEL[v] or M.pretty(v)) or '?'
end

local ROMAN = { I = true, II = true, III = true, IV = true, V = true, VI = true }

-- "CURE_II" -> "Cure II", "DIVINE_SEAL" -> "Divine Seal"
function M.pretty(name)
    if name == nil or name == '' then
        return ''
    end

    local words = {}
    for word in tostring(name):gmatch('[^_]+') do
        local upper = word:upper()
        words[#words + 1] = ROMAN[upper] and upper or (upper:sub(1, 1) .. upper:sub(2):lower())
    end

    return table.concat(words, ' ')
end

function M.target_label(id)
    return M.TARGET_LABELS[id or ''] or M.pretty(id)
end

function M.kind_label(id)
    return M.KIND_LABELS[id or ''] or M.pretty(id)
end

function M.cond_label(id)
    local l = M.COND_LABELS[id or '']
    return l and l[1] or M.pretty(id)
end

function M.cond_unit(id, cat)
    local l = M.COND_LABELS[id or '']
    if l then
        return l[2]
    end

    local c = cat and cat.conds and cat.conds[id or '']
    return c and (c.kind == 'e' and 'effect' or c.kind == 'j' and 'ja' or c.kind == 'm' and 'mod' or c.kind == 'r' and ''
        or c.kind == 'y' and 'family' or c.kind == 'p' and 'pcount' or c.kind == 'q' and 'ecount' or c.kind == 'o' and 'ecosys'
        or c.kind == 'i' and 'immunity' or c.kind == 'k' and (id == 'UNDER_TWO_HOUR' and 'twohour' or 'dmgtype')
        or c.kind == 'w' and 'name' or nil) or nil
end

-- "UTSUSEMI.2" -> "Utsusemi shadows below 2"
function M.mod_text(arg)
    local name, n = M.mod_parse(arg)
    if name == nil then
        return '? below ?'
    end

    return M.MODS[name][3] .. ' below ' .. tostring(n)
end

-- "HP below 50%", "Missing effect Protect", "Always"
function M.cond_text(id, arg, cat)
    if id == nil then
        return ''
    end

    local unit = M.cond_unit(id, cat)
    local label = M.cond_label(id)
    if id == 'SC_PARTNER_READY' and arg ~= nil and arg ~= '' then
        -- (0.4.73) "You are ready to close a skillchain", "Volker is ready to close a skillchain"
        return M.partner_label(arg, true) .. (arg == M.PARTNER_YOU and ' are' or ' is') .. ' ready to close a skillchain'
    elseif id == 'JA_ON_COOLDOWN' then
        return (arg and arg ~= '' and M.pretty(arg) or '?') .. ' is on cooldown' -- "Provoke is on cooldown"
    elseif id == 'JA_READY' then
        return (arg and arg ~= '' and M.pretty(arg) or '?') .. ' is ready' -- (0.4.58) "Sneak Attack is ready"
    elseif unit == 'mod' then
        return M.mod_text(arg)
    elseif unit == 'family' or unit == 'pcount' or unit == 'ecount' or unit == 'ecosys' then
        return M.count_text(id, arg) -- (F1/F2; 2026-11-29 ecosystem)
    elseif unit == 'immunity' then
        return label .. ' ' .. (M.IMMUNITY_LABEL[tostring(arg or '')] or (arg and M.pretty(arg)) or '?') -- (0.4.13)
    elseif unit == 'dmgtype' then
        return label .. ' ' .. M.dmg_type_label(arg) -- (0.4.30) "Weak to Blunt"
    elseif unit == 'name' then
        return label .. ' ' .. (arg and arg ~= '' and M.pretty(arg) or '?') -- (0.4.40) "Enemy is Goblin Thug"
    elseif unit == 'twohour' then
        return label .. ' ' .. M.two_hour_label(arg) -- (0.4.30) "Under Chainspell"
    elseif unit == 'jobs' then
        return label .. ' ' .. M.job_list_text(arg) -- (0.4.74) "Main job is PLD or NIN"
    elseif unit == 'watchlist' then
        -- (0.4.41, alliances) "Enemy starts something on the watchlist stun" (a list is named in lower case: !squad watchlist stun ...)
        return label .. ' ' .. (arg and arg ~= '' and string.lower(tostring(arg)) or '?')
    elseif unit == 'effects' then
        -- (0.4.41, alliances) "Enemy has one of Chainspell, Manafont"
        local names = {}
        for name in string.gmatch(tostring(arg or ''), '[^%.]+') do
            names[#names + 1] = M.pretty(name)
        end

        return label .. ' ' .. (#names > 0 and table.concat(names, ', ') or '?')
    elseif unit == nil then
        return label
    elseif unit == 'effect' and M.tier_song(arg) then
        return label .. ' ' .. M.pretty(M.tier_song(arg)) -- (Bard song tiers) "Missing effect Victory March"
    elseif unit == 'effect' or unit == 'ja' then
        return label .. ' ' .. (arg and arg ~= '' and M.pretty(arg) or '?')
    elseif unit == 's' then
        return label .. ' ' .. tostring(arg or '?') .. ' s'
    elseif unit == 'HP' then
        return label .. ' ' .. tostring(arg or '?') .. ' HP'
    end

    return label .. ' ' .. tostring(arg or '?') .. unit
end

function M.action_text(r)
    if r == nil or r.kind == nil then
        return '(no action)'
    end

    if not M.NAMED_KINDS[r.kind] then
        return M.kind_label(r.kind)
    end

    if r.name == nil or r.name == '' then
        return M.kind_label(r.kind) .. ': ?'
    end

    if r.kind == 'pact' and r.name == 'BURST' then
        return 'Burst pact' -- (0.4.4: the magic pact of the open window's element)
    end

    if r.kind == 'pact' and M.WEAK_PACT_SHORT[r.name or ''] then
        return M.WEAK_PACT_SHORT[r.name] -- (0.4.39)
    end

    if r.kind == 'burstcap' then
        -- (F10) "Magic burst, at most III"
        return 'Magic burst, at most ' .. (M.TIER_NAMES[tonumber(r.name) or 0] or tostring(r.name))
    end

    if r.kind == 'cleanse' then
        return 'Remove ailment: ' .. M.ailment_text(r.name) -- (0.4.28)
    end

    if r.kind == 'erase' then
        return 'Erase: ' .. M.erase_text(r.name) -- (0.4.29)
    end

    if r.kind == 'curagafit' then
        return 'Curaga to fit [at least ' .. tostring(r.name or '?') .. ' hurt]' -- (0.4.68)
    end

    if M.SMART_ROWS[r.kind] then
        return M.KIND_LABELS[r.kind] .. ': ' .. M.smart_text(r.kind, r.name, r.target == 'TRIGGER_TARGET_ACTION_SELF' and 'SELF' or r.target) -- (0.4.67)
    end

    if r.kind == 'item' then
        return 'Use ' .. M.pretty(r.name) -- (0.4.14) "Use Echo Drops"
    end

    if r.kind == 'shot' then
        return 'Shoot ' .. M.pretty(r.name) -- (0.4.35) "Shoot Sleep Bolt"
    end

    if r.kind == 'pet' then
        -- (0.4.24) a named one: "Call pet: Tiger Familiar", "Maneuver: Light"
        local cmd, which = M.pet_split(r.name)
        local text = M.PET_SHORT[cmd] or ('Pet: ' .. M.pretty(cmd)) -- (0.4.21)
        return which and (text .. ': ' .. M.pretty(which)) or text
    end

    if r.kind == 'sata' then
        return 'SA + TA, then ' .. (r.name == 'BEST' and 'weapon skill (best)' or M.pretty(r.name)) -- (0.4.37)
    end

    if r.kind == 'ws' then
        return r.name == 'BEST' and 'Weapon skill (best)' or ('Weapon skill: ' .. M.pretty(r.name))
    end

    return r.kind == 'family' and ('Best of ' .. M.pretty(r.name)) or M.pretty(r.name)
end

-- (beta polish) the compact rule line of the rule list: "Enemy: Not top enmity + No tank -> Provoke". The full wording
-- (M.rule_summary) stays in the tooltip and under the selected rule.
M.TARGET_SHORT = { SELF = 'Self', PARTY = 'Party', PARTY_LOWEST_HPP = 'Lowest HP', TANK = 'Tank', CASTER = 'Mage', MELEE = 'Melee',
                   RANGED = 'Ranged', TOP_ENMITY = 'Aggro ally', TARGET = 'Enemy', MASTER = 'You',
                   TRIGGER_SELF_ACTION_TARGET = 'Self->Enemy', ENEMY_ADD = 'Add', PARTY_FALLEN = 'Fallen',
                   MAIN_TANK = 'Main tank', OFF_TANK = 'Off tank', ACTIVE_TANK = 'Active tank' }
M.COND_SHORT = {
    PLAN_REGEN = 'Plan says Regen', -- (0.4.74)
    ERASABLE = 'Erasable debuff', -- (F20)
    HAS_PET = 'Pet out', NOT_HAS_PET = 'No pet', PET_FIGHTS_ENEMY = 'Pet on enemy', NOT_PET_FIGHTS_ENEMY = 'Pet not on enemy',
    NO_RUNE_FOR_CAST = 'No fitting rune', -- (0.4.71)
    SC_PARTNER_READY = 'Partner can close', -- (0.4.21)
    NOT_IN_MELEE_REACH = 'Out of my reach', IN_MELEE_REACH = 'Within my reach', -- (0.4.22)
    MAIN_TANK_NOT_ON = 'Main tank not on it', -- (0.4.61)
    ENEMY_KILL_NEXT = 'Kill target', -- (0.4.41, alliances)
    NOT_FOUGHT = 'Not fought', READYING_MS_AOE = 'Readying area move', CASTING_MA_AOE = 'Casting area spell', -- (0.4.42, alliances)
    ALWAYS = 'Always', HAS_TOP_ENMITY = 'Top enmity', NOT_HAS_TOP_ENMITY = 'Not top enmity', PT_HAS_TANK = 'Tank in party',
    NOT_PT_HAS_TANK = 'No tank', SC_AVAILABLE = 'Skillchain open', NOT_SC_AVAILABLE = 'No skillchain', MB_AVAILABLE = 'Burst window',
    CASTING_MA = 'Casting', CASTING_DEBUFF = 'Casting a debuff', READYING_WS = 'Readying WS', READYING_MS = 'Readying move',
    READYING_JA = 'Readying JA', HAS_MP = 'Max MP > 0',
}
M.COND_SHORT_VALUE = { -- id -> prefix, suffix
    HPP_LT = { 'HP < ', '%' }, HPP_GTE = { 'HP >= ', '%' }, MPP_LT = { 'MP < ', '%' }, MPP_GTE = { 'MP >= ', '%' },
    HAS_MP_MPP_LT = { 'Max MP > 0, MP < ', '%' }, HAS_MP_MPP_GTE = { 'Max MP > 0, MP >= ', '%' }, TP_LT = { 'TP < ', '' }, TP_GTE = { 'TP >= ', '' },
    HP_MISSING = { 'Missing ', ' HP' }, LVL_LT = { 'Lv < ', '' }, LVL_GTE = { 'Lv >= ', '' }, RANDOM = { '', '% chance' },
    TIMER = { 'Every ', ' s' }, HATE_LT = { 'My hate < ', '%' }, HATE_GTE = { 'My hate >= ', '%' }, -- (0.4.40)
    HATE_LT_TANK = { 'My hate < ', '% of tank' }, -- (0.4.45)
    PET_FAR_FROM_ENEMY = { 'Luopan > ', ' yalms' }, -- (0.4.71; a value, so it belongs here: in M.COND_SHORT it broke the rule list)
}

-- (0.3.3) a role target with filters, as players read it: "Melee, not Tank", "Tank or Mage"; nil without filters
M.ROLE_LABEL = { TANK = 'Tank', MELEE = 'Melee', CASTER = 'Mage', RANGED = 'Ranged', HEALER = 'Healer' } -- (r66: Healer was missing; its Roles column broke the rule panel)
function M.roles_text(r)
    if r == nil or (r.rolesIn == nil and r.rolesOut == nil) or not M.ROLE_TARGET[r.target or ''] then
        return nil
    end

    local inc, exc = { M.ROLE_LABEL[r.target] }, {}
    for role in string.gmatch(r.rolesIn or '', '[^%.]+') do inc[#inc + 1] = M.ROLE_LABEL[role] or M.pretty(role) end
    for role in string.gmatch(r.rolesOut or '', '[^%.]+') do exc[#exc + 1] = M.ROLE_LABEL[role] or M.pretty(role) end
    local text = table.concat(inc, ' or ')
    if #exc > 0 then
        text = text .. ', not ' .. table.concat(exc, ' or ')
    end

    return text
end

function M.cond_short(id, arg, cat)
    if id == nil then
        return ''
    elseif id == 'SC_PARTNER_READY' and arg ~= nil and arg ~= '' then
        return M.partner_label(arg, true) .. ' can close' -- (0.4.73) "You can close", "Volker can close"
    elseif M.COND_SHORT[id] then
        return M.COND_SHORT[id]
    elseif M.COND_SHORT_VALUE[id] then
        return M.COND_SHORT_VALUE[id][1] .. tostring(arg or '?') .. M.COND_SHORT_VALUE[id][2]
    elseif id == 'STATUS' then
        return 'Has ' .. (arg and M.pretty(M.tier_song(arg) or arg) or '?')
    elseif id == 'NOT_STATUS' then
        return 'No ' .. (arg and M.pretty(M.tier_song(arg) or arg) or '?')
    elseif id == 'JA_ON_COOLDOWN' then
        return (arg and M.pretty(arg) or '?') .. ' on cooldown'
    elseif id == 'JA_READY' then
        return (arg and M.pretty(arg) or '?') .. ' ready'
    elseif id == 'ENEMY_NAMED' or id == 'NOT_ENEMY_NAMED' or id == 'ENEMY_MOVE' then -- (0.4.40)
        return (id == 'NOT_ENEMY_NAMED' and 'Not ' or id == 'ENEMY_MOVE' and 'Uses ' or '') .. (arg and arg ~= '' and M.pretty(arg) or '?')
    elseif id == 'MOD_LT' then
        local name, n = M.mod_parse(arg)
        local short = { UTSUSEMI = 'Shadows', BLINK = 'Images' }
        return (name and short[name] or '?') .. ' < ' .. tostring(n or '?')
    elseif id == 'ENEMY_FAMILY' or id == 'PARTY_COUNT' or id == 'ENEMY_COUNT' or id == 'ENEMY_ECOSYSTEM' or id == 'NOT_ENEMY_ECOSYSTEM' then
        return M.count_short(id, arg) -- (F1/F2; 2026-11-29 ecosystem)
    elseif M.JOB_CONDS[id] then -- (0.4.74) "Main job PLD, NIN"
        return (id == 'SUB_JOB_IN' and 'Support job ' or 'Main job ') .. M.job_list_short(arg)
    elseif id == 'ENEMY_WATCH' then -- (0.4.41, alliances)
        return 'Starts ' .. (arg and string.lower(tostring(arg)) or '?') .. ' list'
    elseif id == 'ENEMY_EFFECTS' then
        return 'Has ' .. (arg and string.gsub(M.pretty(string.gsub(tostring(arg), '%.', ' / ')), '_', ' ') or '?')
    end

    return M.cond_text(id, arg, cat)
end

-- (0.4.11) the conditions as text: groups joined by andWord, the ones in an "or" group by orWord, in brackets when there
-- is more than one group ("HP below 50% and (missing Regen or missing Refresh)")
function M.groups_text(r, textOf, andWord, orWord)
    local groups, out = M.cond_groups(r), {}
    for _, group in ipairs(groups) do
        local words = {}
        for _, p in ipairs(group) do
            words[#words + 1] = textOf(p)
        end

        local text = table.concat(words, orWord)
        out[#out + 1] = (#group > 1 and #groups > 1) and ('(' .. text .. ')') or text
    end

    return table.concat(out, andWord)
end

function M.rule_short(r, cat)
    if r == nil then
        return ''
    elseif r.opaque then
        return '(kept unchanged, read-only)'
    end

    -- (F22) every condition, each with its subject when that is not the target ("Self MP >= 30")
    local when = M.groups_text(r, function(p)
        local prefix = p[3] == 'SELF' and 'Self ' or (p[3] == 'ENEMY' and 'Enemy ' or (p[3] == 'ENEMY_TARGET' and 'Enemy\'s target '
            or (p[3] == 'PET' and 'Pet ' or M.role_subject_prefix(p[3], false))))
        return prefix .. M.cond_short(p[1], p[2], cat)
    end, ' + ', ' or ')
    -- (0.4.52) the game-state conditions (stored as built-in tactics) are conditions of the rule, so they stand among them
    local stateIns, stateNots = M.state_words(r)
    local states = {}
    if #stateIns > 0 and not M.has_own_in_tactic(r) then
        states[#states + 1] = table.concat(stateIns, ' or ')
    end

    for _, word in ipairs(stateNots) do
        states[#states + 1] = word
    end

    if #states > 0 then
        local plain = when == '' or r.cond == 'ALWAYS' and r.cond2 == nil
        when = (plain and '' or (when .. ' + ')) .. table.concat(states, ' + ')
    end

    local text = string.format('%s: %s -> %s%s', M.roles_text(r) or M.TARGET_SHORT[r.target or ''] or M.target_label(r.target), when ~= '' and when or '?',
        M.action_text(r), (r.wake and ' (wakes)' or '') .. (r.ooc and ' (also out of combat)' or '') .. (r.early and ' (refreshes early)' or ''))
    -- (0.4.46, alliances) the scope, the tactics gate first (which rules belong to which tactic), in turn
    if r.scope then
        text = text .. ' (reach: ' .. string.lower(M.SCOPE_LABELS[r.scope] or r.scope) .. ')'
    end

    if r.turn then
        text = text .. ' (in turn)'
    end

    if r.free2hr then
        text = text .. ' (fires on its own)'
    end

    if M.tactics_text(r) then
        text = '[' .. M.tactics_text(r) .. '] ' .. text
    end

    if r.retry and tonumber(r.retry) and tonumber(r.retry) > 0 then
        text = text .. string.format(' (wait %s s)', r.retry)
    end

    if r.level ~= nil then
        text = text .. string.format(' (Lv %s+)', r.level)
    end

    return text
end

-- One line for the rule list: "Party member: HP below 50% -> Best of Cure"
function M.rule_summary(r, cat)
    if r == nil then
        return ''
    end

    if r.opaque then
        return '(uses options this editor cannot show - kept unchanged, read-only)'
    end

    -- (F22) every condition, each said about its subject ("this mate: MP at least 30%")
    local when = M.groups_text(r, function(p)
        local prefix = p[3] == 'SELF' and 'this mate: ' or (p[3] == 'ENEMY' and 'its enemy: '
            or (p[3] == 'ENEMY_TARGET' and 'its enemy\'s target: ' or (p[3] == 'PET' and 'its pet: ' or M.role_subject_prefix(p[3], true))))
        return prefix .. M.cond_text(p[1], p[2], cat)
    end, ' and ', ' or ')
    local text = string.format('%s: %s -> %s%s', M.roles_text(r) or M.TARGET_SUMMARY[r.target or ''] or M.target_label(r.target), when ~= '' and when or '(no condition)', M.action_text(r),
        (r.wake and ' (wakes the mate from resting)' or '') .. (r.ooc and ' (also between fights)' or '') .. (r.early and ' (recast just before the effect runs out)' or ''))
    if r.retry and r.retry ~= '' and tonumber(r.retry) and tonumber(r.retry) > 0 then
        text = text .. string.format(' (then waits %s s)', r.retry)
    end

    if r.level ~= nil then
        text = text .. string.format(' (from level %s)', r.level)
    end

    return text
end

-- A server reason with ids in it ("MARTYR needs level 75") as players read it ("Martyr needs level 75")
function M.readable(text)
    return (tostring(text or ''):gsub('%f[%w_]([A-Z][A-Z0-9_]+)%f[^%w_]', function(word)
        if #word >= 4 or word:find('_', 1, true) then
            return M.pretty(word)
        end
    end))
end

-- "Protect" / "protect" / "PROTECT" -> "PROTECT" (the id the server checks)
function M.effect_id(text)
    return (tostring(text or ''):upper():gsub('[^A-Z0-9]+', '_'):gsub('^_+', ''):gsub('_+$', ''))
end

-- ---------------------------------------------------------------- rule list operations (local, no server)
function M.new_rule()
    return { on = true, target = 'PARTY', cond = 'HPP_LT', arg = '50', kind = 'family', name = 'CURE' }
end

-- (2026-11-27, F17 / F20 / F10 / F21 / F18) ready-made rules for the editor's Examples list: each is inserted after the
-- selected rule like Add rule, and can be edited like any other. needs: 'subj' = the server update (M.f22_ready); a
-- condition or target name = the catalog must describe it.
M.RULE_EXAMPLES = {
    { key = 'reach', label = 'Shoot when out of melee reach', needs = 'NOT_IN_MELEE_REACH',
      tip = 'A ranged attack, every 3 s at most, while the enemy is farther away than this mate\'s melee reach: a mate you set to a '
          .. 'Range (Squads menu) with a bow, gun or throwing weapon shoots from there, and one fighting up close does not. Needs a '
          .. 'ranged weapon and ammunition.',
      rules = { { on = true, target = 'TARGET', cond = 'NOT_IN_MELEE_REACH', kind = 'ranged', retry = '3' } } },
    { key = 'acid', label = 'Shoot until Defense Down (Acid Bolts)',
      tip = 'Ranged attacks while the enemy lacks Defense Down: Acid Bolts add it. The rule stops once it is on (a shot already '
          .. 'being aimed still goes) and starts again when it wears off. Needs a crossbow and Acid Bolts. Other ranged rules work as before.',
      rules = { { on = true, target = 'TARGET', cond = 'NOT_STATUS', arg = 'DEFENSE_DOWN', kind = 'ranged', retry = '3' } } },
    { key = 'erase', label = 'Erase an erasable debuff', needs = 'ERASABLE',
      tip = 'Erase on a party member with an effect Erase can remove now. Permanent effects are skipped, so it never repeats on '
          .. 'something it cannot remove.',
      rules = { { on = true, target = 'PARTY', cond = 'ERASABLE', kind = 'spell', name = 'ERASE' } } },
    { key = 'burst', label = 'Magic burst: strong at high MP, light at low MP', needs = 'subj',
      tip = 'Two rules: while this mate has at least 50% MP it bursts with up to tier V, else with up to tier II. The element '
          .. 'still comes from the skillchain; a lower tier is used when the higher one cannot be cast in time.',
      rules = { { on = true, target = 'TARGET', cond = 'MB_AVAILABLE', cond2 = 'MPP_GTE', arg2 = '50', of2 = 'SELF', kind = 'burstcap', name = '5' },
                { on = true, target = 'TARGET', cond = 'MB_AVAILABLE', kind = 'burstcap', name = '2' } } },
    { key = 'sleep', label = 'Sleep an add', needs = 'ENEMY_ADD',
      tip = 'Sleep (the best the mate has) on the nearest awake monster that joined the fight, not the one the party fights. '
          .. 'One mate takes each add; after 3 resists in a minute the add is left for 30 s.',
      rules = { { on = true, target = 'ENEMY_ADD', cond = 'ALWAYS', kind = 'family', name = 'SLEEP' } } },
    { key = 'lullaby', label = 'Foe Lullaby an add (Bard)', needs = 'ENEMY_ADD',
      tip = 'Foe Lullaby (the best the Bard has) on the nearest awake add, as "Sleep an add".',
      rules = { { on = true, target = 'ENEMY_ADD', cond = 'ALWAYS', kind = 'family', name = 'FOE_LULLABY' } } },
    { key = 'wake', label = 'Cure below 40% (wakes a resting mate)', needs = 'subj',
      tip = 'This Cure may run while the mate rests, in a fight or between fights; it stands up for the cast and then rests again.',
      rules = { { on = true, target = 'PARTY_LOWEST_HPP', cond = 'HPP_LT', arg = '40', kind = 'family', name = 'CURE', wake = true } } },
    -- (0.4.9, second review X1) the everyday patterns, and the two Provoke rules from the Discord reports (Neet, Jaymz)
    { key = 'dispel', label = 'Dispel a buff on the enemy', needs = 'DISPELLABLE',
      tip = 'Dispel on the enemy while it has a buff Dispel can remove (Red Mage). A Bard uses Magic Finale the same way.',
      rules = { { on = true, target = 'TARGET', cond = 'DISPELLABLE', kind = 'spell', name = 'DISPEL' } } },
    { key = 'cure', label = 'Cure the member with the lowest HP (below 50%)',
      tip = 'The best Cure the mate has on the party member with the lowest HP %, once below 50%.',
      rules = { { on = true, target = 'PARTY_LOWEST_HPP', cond = 'HPP_LT', arg = '50', kind = 'family', name = 'CURE' } } },
    { key = 'refresh', label = 'Refresh a mage below 50% MP', needs = 'HAS_MP_MPP_LT',
      tip = 'Refresh on a Mage member (party role Mage) whose MP is below 50%. Refresh already on it is not cast again.',
      rules = { { on = true, target = 'CASTER', cond = 'HAS_MP_MPP_LT', arg = '50', cond2 = 'NOT_STATUS', arg2 = 'REFRESH', kind = 'spell', name = 'REFRESH' } } },
    { key = 'notank', label = 'Provoke when the party has no tank',
      tip = 'Provoke on the enemy when no NIN, PLD or RUN is in the party and this mate does not have the monster\'s attention.',
      rules = { { on = true, target = 'TARGET', cond = 'NOT_PT_HAS_TANK', cond2 = 'NOT_HAS_TOP_ENMITY', kind = 'ja', name = 'PROVOKE' } } },
    { key = 'utsusemi', label = 'Utsusemi before the last shadow', needs = 'MOD_LT',
      tip = 'Utsusemi (the best the mate has) while fewer than 2 shadows are left.',
      rules = { { on = true, target = 'SELF', cond = 'MOD_LT', arg = 'UTSUSEMI.2', kind = 'family', name = 'UTSUSEMI' } } },
    { key = 'provmage', label = 'Provoke when a mage is being hit', needs = 'rcond',
      tip = 'Provoke on the enemy while it attacks a member with the party role Mage and this mate does not have its attention.',
      rules = { { on = true, target = 'TARGET', cond = 'NOT_HAS_TOP_ENMITY', cond2 = 'IN_ROLE_MAGE', of2 = 'ENEMY_TARGET', kind = 'ja', name = 'PROVOKE' } } },
    { key = 'provshadow', label = 'Provoke, but not off someone with shadows', needs = 'rcond',
      tip = 'Provoke on the enemy, unless this mate already has its attention or the one it attacks still has Utsusemi shadows '
          .. '(a NIN or WAR tanking with shadows).',
      rules = { { on = true, target = 'TARGET', cond = 'NOT_HAS_TOP_ENMITY', cond2 = 'NOT_STATUS', arg2 = 'COPY_IMAGE', of2 = 'ENEMY_TARGET', kind = 'ja', name = 'PROVOKE' } } },
}

-- the examples this server can take (cat = the open catalog)
function M.examples_for(cat)
    local out = {}
    local targets = {}
    for _, t in ipairs(cat and cat.targets or {}) do
        targets[t] = true
    end

    for _, ex in ipairs(M.RULE_EXAMPLES) do
        local ok = ex.needs == nil or (ex.needs == 'subj' and M.f22_ready()) or (ex.needs == 'rcond' and M.f22_ready() and M.cap('rcond'))
            or (cat and cat.conds and cat.conds[ex.needs] ~= nil) or targets[ex.needs] == true
        if ok then
            out[#out + 1] = ex
        end
    end

    return out
end

-- inserts an example's rules after the selected one; returns the new selected index (the first inserted)
function M.add_example(d, sel, key)
    local ex
    for _, e in ipairs(M.RULE_EXAMPLES) do
        if e.key == key then
            ex = e
        end
    end

    if ex == nil or #d.rules + #ex.rules > M.MAX_RULES then
        return sel
    end

    local at = math.min((sel or #d.rules) + 1, #d.rules + 1)
    for i, r in ipairs(ex.rules) do
        local copy = {}
        for k, v in pairs(r) do
            copy[k] = v
        end

        table.insert(d.rules, at + i - 1, copy)
    end

    d.dirty = true
    return at
end

-- Each returns the new selected index
function M.add_rule(d, sel)
    if #d.rules >= M.MAX_RULES then
        return sel
    end

    local at = math.min((sel or #d.rules) + 1, #d.rules + 1)
    table.insert(d.rules, at, M.new_rule())
    d.dirty = true
    return at
end

-- (0.4.32, 2026-12-11, Discord) a copy of the selected rule right after it, selected, to change only its action or a
-- condition (one DoT rule copied for Rasp, Choke, ...). A deep copy without the rule's id: the copy gets its own place
-- and never trips the save check "id ... is used twice". Returns the new selected index.
local function copy_value(v)
    if type(v) ~= 'table' then
        return v
    end

    local t = {}
    for k, x in pairs(v) do
        t[k] = copy_value(x)
    end

    return t
end

function M.duplicate_rule(d, sel)
    local r = sel and d.rules[sel]
    if r == nil or d.readonly or d.uneditable or #d.rules >= M.MAX_RULES then
        return sel
    end

    local copy = copy_value(r)
    copy.id = nil
    table.insert(d.rules, sel + 1, copy)
    d.dirty = true
    return sel + 1
end

function M.remove_rule(d, sel)
    if sel == nil or d.rules[sel] == nil then
        return sel
    end

    table.remove(d.rules, sel)
    d.dirty = true
    if #d.rules == 0 then
        return nil
    end

    return math.min(sel, #d.rules)
end

-- (0.3.4) the selected rule to the first or the last place; returns its new place
function M.move_rule_end(d, sel, toTop)
    local r = sel and d.rules[sel]
    if r == nil or d.readonly or d.uneditable then
        return sel
    end

    local at = toTop and 1 or #d.rules
    if at ~= sel then
        table.remove(d.rules, sel)
        table.insert(d.rules, at, r)
        d.dirty = true
    end

    return at
end

function M.move_rule(d, sel, delta)
    local to = (sel or 0) + delta
    if sel == nil or d.rules[sel] == nil or d.rules[to] == nil then
        return sel
    end

    d.rules[sel], d.rules[to] = d.rules[to], d.rules[sel]
    d.dirty = true
    return to
end

function M.toggle_rule(d, sel)
    local r = sel and d.rules[sel]
    if r then
        r.on = r.on == false
        d.dirty = true
    end

    return sel
end

-- (0.4.73, 2026-12-30, Discord Kupo Nut / Valoredge: "copy one rule, also to another job") one rule, copied to paste after the
-- selected rule of any Rule Set. S.ruleClip = { rule, job, set } is kept while the add-on runs: another member, another job
-- or another set does not empty it. A deep copy without the rule's id, as Duplicate makes it.
-- Copy: true, or false and why. A rule the editor cannot show is never copied (a copy would lose what it does not show).
function M.copy_rule(d, sel)
    local r = d and sel and d.rules and d.rules[sel] or nil
    if r == nil then
        return false, 'select a rule first'
    elseif r.opaque then
        return false, 'this rule uses options this editor cannot show, and a copy would lose them'
    end

    local copy = copy_value(r)
    copy.id, copy.pastedFrom = nil, nil
    S.ruleClip = { rule = copy, job = d.job, set = d.name }
    return true
end

function M.rule_clip()
    return S.ruleClip
end

-- Paste: the new selected index, or the old one and why not. Not saved until Save, as every change of a rule.
function M.paste_rule(d, sel)
    local clip = S.ruleClip
    if clip == nil or type(clip.rule) ~= 'table' then
        return sel, 'copy a rule first (More > Copy rule, also in another job\'s Rule Set)'
    elseif d == nil or type(d.rules) ~= 'table' then
        return sel, 'open a Rule Set first'
    elseif d.readonly or d.uneditable then
        return sel, 'this Rule Set is read-only here'
    end

    -- (the held rows stay in the set: they count toward the server's limit, as in M.check_draft)
    local heldCount = d.held and #d.held or 0
    if #d.rules + heldCount >= M.MAX_RULES then
        return sel, string.format('a Rule Set holds at most %d rules', M.MAX_RULES)
    end

    local copy = copy_value(clip.rule)
    copy.id = nil
    -- the job it came from, when that is another: such a rule is marked in the rule list while the job cannot use its action
    -- (M.rule_job_mark). Kept on the row only, never sent or saved (M.encode_rule writes the fields it knows).
    copy.pastedFrom = (clip.job ~= nil and clip.job ~= d.job) and clip.job or nil
    local at = math.min((sel or #d.rules) + 1, #d.rules + 1)
    table.insert(d.rules, at, copy)
    d.dirty = true
    return at
end

-- (0.4.73) what the server refuses for a Rule Set of this job (squad_rulesets.lua R.setProblems), so a rule pasted from
-- another job's set is named before the save instead of failing in it: a Blood Pact outside a Summoner's set, a pet command
-- the job does not have, a pet command's choice that is another job's. nil = nothing of that.
M.JOB_CANNOT = 'change the action or remove the rule'
function M.rule_job_refused(r, job)
    if r == nil or r.opaque or job == nil then
        return nil
    end

    if r.kind == 'pact' and job ~= 'SMN' then
        return string.format('%s cannot use this (a Blood Pact needs a Summoner Rule Set): %s', job, M.JOB_CANNOT)
    elseif r.kind == 'pet' and r.name ~= nil then
        local cmd, which = M.pet_split(r.name)
        local mine = M.PET_JOBS[job]
        if mine == nil or not mine[cmd or ''] then
            return string.format('%s cannot use this (%s): %s', job, mine == nil and 'its job has no pet commands' or 'its job has no such pet command', M.JOB_CANNOT)
        end

        -- a named choice (a jug pet, an avatar, a maneuver) that belongs to another job
        local own, others = false, false
        for otherJob, list in pairs(which ~= nil and M.PET_WHICH[cmd] or {}) do
            for _, name in ipairs(otherJob == job and (M.pet_choices(cmd, job) or list) or list) do
                if name == which then
                    own, others = own or otherJob == job, others or otherJob ~= job
                end
            end
        end

        if others and not own then
            return string.format('%s cannot use this (%s is not a choice for its job): %s', job, M.pretty(which), M.JOB_CANNOT)
        end
    end

    return nil
end

-- (0.4.73, 2026-12-30, Discord Yurial; server cap scpartner1) the partner a "Skillchain partner is ready" condition names, as
-- its value: nothing = anyone (as before), YOU = you, else a squad mate (or bot) by its plain name (M.plain_name: VOLKER).
-- The server looks for that member each time; a name nobody in the party has means anyone again.
M.PARTNER_YOU = 'YOU'
-- the members a partner can be: { value, label }, anyone first. Not the member the rules are for.
function M.partner_choices(mate)
    local out = { { '', 'anyone' } }
    if not (mate and mate.kind == 'me') then
        out[#out + 1] = { M.PARTNER_YOU, 'you' }
    end

    local seen = { [M.PARTNER_YOU] = true }
    for _, m in ipairs(S.mates or {}) do
        local plain = M.plain_name(m.name or '')
        if m ~= mate and m.kind ~= 'me' and plain ~= '' and string.match(plain, '[A-Z]') and not seen[plain] then
            seen[plain] = true
            out[#out + 1] = { plain, m.name }
        end
    end

    return out
end

-- is this partner one of the members now (you always are)?
function M.partner_known(arg)
    if arg == nil or arg == '' or arg == M.PARTNER_YOU then
        return true
    end

    for _, m in ipairs(S.mates or {}) do
        if m.kind ~= 'me' and M.plain_name(m.name or '') == arg then
            return true
        end
    end

    return false
end

-- "anyone", "you", "Volker" (the member's own spelling when it is one of yours)
function M.partner_label(arg, capital)
    local text = M.pretty(arg)
    if arg == nil or arg == '' then
        text = 'anyone'
    elseif arg == M.PARTNER_YOU then
        text = 'you'
    else
        for _, m in ipairs(S.mates or {}) do
            if m.kind ~= 'me' and M.plain_name(m.name or '') == arg then
                text = m.name
            end
        end
    end

    return capital and (string.upper(string.sub(text, 1, 1)) .. string.sub(text, 2)) or text
end

-- why a partner cannot be saved, or nil (a member that is not there is no problem: anyone counts then)
function M.partner_problem(arg)
    if arg == nil or arg == '' then
        return nil
    elseif not M.cap('scpartner1') then
        return 'a skillchain partner chosen in the rule needs the server update (2026-12-30)'
    elseif arg ~= M.PARTNER_YOU and (M.plain_name(arg) ~= arg or string.match(arg, '[A-Z]') == nil or #arg > M.ENEMY_NAME_MAX) then
        return 'the skillchain partner must be you or a squad mate'
    end

    return nil
end

-- (0.4.73) the partners of rules that came in a share code: one this server cannot take (no scpartner1), or a name that is
-- none of your members, is taken off (the rule then means anyone, as before). Returns what to tell the player.
function M.import_partners(rows)
    local notes = {}
    for i, r in ipairs(rows or {}) do
        for _, keys in ipairs(M.COND_SLOTS) do
            local partner = r[keys[1]] == 'SC_PARTNER_READY' and r[keys[2]] or nil
            if partner ~= nil and partner ~= '' then
                if not M.cap('scpartner1') then
                    r[keys[2]] = nil
                    notes[#notes + 1] = string.format('Rule %d names its skillchain partner (%s), which needs the server update: here any partner counts.',
                        i, M.partner_label(partner))
                elseif partner ~= M.PARTNER_YOU and not M.partner_known(partner) then
                    r[keys[2]] = nil
                    notes[#notes + 1] = string.format('Rule %d names the skillchain partner %s, who is not one of your members: here any partner counts.',
                        i, M.partner_label(partner, true))
                end
            end
        end
    end

    return notes
end

-- (0.4.73) a share code carries a partner only when it is "you": a squad mate's name means nobody in another player's
-- squad. Takes such names off the rows (the code then says anyone); returns how many were taken off.
function M.strip_partners(rows)
    local dropped = 0
    for _, r in ipairs(rows or {}) do
        for _, keys in ipairs(M.COND_SLOTS) do
            if r[keys[1]] == 'SC_PARTNER_READY' and r[keys[2]] ~= nil and r[keys[2]] ~= M.PARTNER_YOU then
                r[keys[2]] = nil
                dropped = dropped + 1
            end
        end
    end

    return dropped
end

-- ---------------------------------------------------------------- theme
-- The colours of FFXIPort 1.2.0 (ffxiport/ui/theme.lua, Copyright (C) 2026 wildthing, GPL-3.0-only; the same author's
-- palettes, reused here, value for value, with its rounding and frame border). GambitsV2 owns its whole window, so the
-- theme applies to all of it (GambitsV2.lua pushes the window colours from M.theme). Classic is the default.
-- (0.3.4) The palettes are in xifo_ui.lua now, value for value, so the Squads menu draws with the same ones (its copy
-- of that file is identical). Crimson is the default of a NEW installation; an existing one keeps what it saved
-- (Gambits.lua sets M.DEFAULT_THEME from the installation's own settings before anything is drawn).
local U
do
    local ok, mod = pcall(require, 'xifo_ui')
    if not (ok and type(mod) == 'table') then
        local here = (debug and debug.getinfo and (debug.getinfo(1, 'S').source or '') or ''):match('^@(.*[/\\])') or ''
        ok, mod = pcall(dofile, here .. 'xifo_ui.lua')
    end

    if not (ok and type(mod) == 'table') then
        error('Gambits: xifo_ui.lua could not be loaded: ' .. tostring(mod))
    end

    U = mod
end
M.UI = U

local times = U.times

M.THEMES = U.THEMES
M.THEME_ORDER = U.THEME_ORDER
M.THEME_NAMES = U.THEME_NAMES
M.DEFAULT_THEME = U.DEFAULT
M.theme, M.themeName = M.THEMES[M.DEFAULT_THEME], M.DEFAULT_THEME
M.times = times

-- selects a theme by name (anything unknown: this installation's default); returns the name used
function M.set_theme(name)
    name = M.THEMES[name or ''] and name or (M.THEMES[M.DEFAULT_THEME or ''] and M.DEFAULT_THEME or U.DEFAULT)
    M.theme, M.themeName = M.THEMES[name], name
    return name
end

-- ---------------------------------------------------------------- UI (ImGui, drawn inside the GambitsV2 window)
local function imgui()
    return api.imgui
end

local function s(px)
    return api.s and api.s(px) or px
end

-- Pushes colours, runs fn, pops exactly what was pushed (also when fn fails), then re-raises the error
local function with_colors(list, fn, ...)
    local g = imgui()
    local pushed = 0
    for _, item in ipairs(list) do
        local id = rawget(_G, item[1])
        if id ~= nil and item[2] ~= nil and g.PushStyleColor then
            g.PushStyleColor(id, item[2])
            pushed = pushed + 1
        end
    end

    local ok, err = pcall(fn, ...)
    if pushed > 0 and g.PopStyleColor then
        g.PopStyleColor(pushed)
    end

    if not ok then
        error(err, 0)
    end
end
M.with_colors = with_colors

-- Runs fn between open() and close(); close() always runs (an error must not leave ImGui's stacks unbalanced)
local function scoped(open, close, fn, ...)
    local ok, err = pcall(fn, ...)
    close()
    if not ok then
        error(err, 0)
    end
end

local function child(id, size, fn)
    local g = imgui()
    local shown = g.BeginChild(id, size, rawget(_G, 'ImGuiChildFlags_Borders') or 1)
    scoped(nil, function() g.EndChild() end, function()
        if shown then
            fn()
        end
    end)
end

local function colored(color, text)
    local g = imgui()
    if g.TextColored then
        g.TextColored(color, text)
    else
        g.Text(text)
    end
end

local function heading(text)
    colored(M.theme.gold, text)
end

local function note(text)
    colored(M.theme.secondary, text)
end

local function button(label, w)
    return imgui().Button(label, { w or 0, 0 })
end

local function same(spacing)
    imgui().SameLine(0, spacing or s(6))
end

local function width(w)
    local g = imgui()
    if g.SetNextItemWidth then
        g.SetNextItemWidth(w)
    end
end

local function available()
    local g = imgui()
    if api.available then
        local w = api.available()
        if type(w) == 'number' and w > 0 then
            return w
        end
    end

    if g.GetContentRegionAvail then
        local a, b = g.GetContentRegionAvail()
        if type(a) == 'table' then
            return tonumber(a[1] or a.x) or s(600)
        elseif type(a) == 'number' then
            return a
        end
    end

    return s(600)
end

-- (0.3.9) the width of a text in the current font, in pixels. Ashita's CalcTextSize hands back two numbers (x, y); a
-- table is read too. Without the call: 7 px a character at this Size.
local function text_w(text)
    local g = imgui()
    if g.CalcTextSize then
        local ok, a = pcall(g.CalcTextSize, tostring(text or ''))
        if ok and type(a) == 'table' then
            return tonumber(a[1] or a.x) or 0
        elseif ok and type(a) == 'number' then
            return a
        end
    end

    return #tostring(text or '') * s(7)
end
M.text_w = text_w

-- (0.3.5) the width for the control that holds a rule's value: at least `min`, and what is left of the row up to `max`
-- (default 340), so a long choice can be read while its list is closed. `keep`: room to leave for what follows it.
local function fill_w(min, keep, max)
    return math.floor(math.max(min, math.min(available() - (keep or s(4)), max or s(340))))
end

-- (0.3.5) the states every XI: Forever Offline window draws the same way (xifo_ui U.states): a selected row has a
-- light tint and a thin line around it, so a row can be selected AND say something else with its text colour
local function row_colors(selected)
    if not selected then
        return {}
    end

    local st = M.UI.states(M.theme)
    return { { 'ImGuiCol_Header', st.rowFill }, { 'ImGuiCol_HeaderHovered', st.rowFill }, { 'ImGuiCol_HeaderActive', st.rowFill } }
end

-- the line around the row that was just drawn (when this ImGui can say where it is)
local function row_outline(selected)
    if selected then
        M.UI.outline_item(imgui(), M.UI.states(M.theme).rowLine)
    end
end

-- controls of the smaller kind (xifo_ui U.SIZE.tabCompact): secondary actions next to a list
local function compact(fn)
    local g = imgui()
    local id = rawget(_G, 'ImGuiStyleVar_FramePadding')
    local pushed = false
    if id ~= nil and g.PushStyleVar and g.PopStyleVar then
        pushed = pcall(g.PushStyleVar, id, { s(M.UI.SIZE.tabPadCompact), s(2) })
    end

    local ok, err = pcall(fn)
    if pushed then
        g.PopStyleVar(1)
    end

    if not ok then
        error(err, 0)
    end
end

-- (hotfix 2026-11-21) Ashita's Lua bindings hand the text of imgui.SetTooltip and imgui.TextWrapped to ImGui as a
-- printf FORMAT (addons.dll passes the Lua string as the only argument of IGuiManager::SetTooltip(fmt, ...) and
-- TextWrapped(fmt, ...)). A '%' in such a text is read as a conversion: "40% and" printed garbage (% a), and the Lowest
-- HP help ("HP % that") is an invalid format, on which the C runtime ends the game (0xC0000409). TextUnformatted never
-- formats, so tooltips and wrapped lines are drawn with it; the text the player sees is unchanged.
local function format_safe(text)
    return (tostring(text or ''):gsub('%%', '%%%%')) -- (only for a binding without TextUnformatted: '%%' shows one '%')
end

-- (0.3.1 polish) the wrap width of tooltips: 27 times the current font size (the font Gambits pushes for its Size
-- setting), or 380 px (scaled) where the binding cannot tell the font size
M.TOOLTIP_WRAP_EM = 27
function M.tooltip_wrap_width()
    local g = imgui()
    if g.GetFontSize then
        local ok, size = pcall(g.GetFontSize)
        if ok and type(size) == 'number' and size > 0 then
            return size * M.TOOLTIP_WRAP_EM
        end
    end

    return s(380)
end

-- (0.4.58b, plans; server cap savenow1) help texts written for the release window name its controls; in the plans window
-- those are elsewhere or called otherwise: the words are swapped when the tooltip is shown (the texts themselves stay)
M.PLAN_WORDS = {
    { 'Party roles (below)', 'Party roles (Squads menu, Plan > Roles)' },
    { '"Use always"', '"Use for"' },
    { 'Saving, assigning and applying stay your choice. Once assigned', 'Saving and "Use for" stay your choice. Once used' },
}
function M.plan_words(text)
    if not M.plan_path() or type(text) ~= 'string' then
        return text
    end

    for _, pair in ipairs(M.PLAN_WORDS) do
        local at = string.find(text, pair[1], 1, true)
        while at do
            text = string.sub(text, 1, at - 1) .. pair[2] .. string.sub(text, at + #pair[1])
            at = string.find(text, pair[1], at + #pair[2], true)
        end
    end

    return text
end

local function tooltip(text)
    local g = imgui()
    if not (g.IsItemHovered and g.IsItemHovered()) then
        return
    end

    text = M.plan_words(text)

    if g.BeginTooltip and g.EndTooltip and g.TextUnformatted then
        if g.BeginTooltip() ~= false then -- (true when shown; nil from a binding that returns nothing)
            -- (0.3.1 polish) long texts wrap at about 27 characters' width of the tooltip's own font (~380 px at 100 %;
            -- it follows the window's Size setting), as Ashita's own imgui.ShowHelp does. Still TextUnformatted only.
            local wrap = g.PushTextWrapPos and g.PopTextWrapPos and M.tooltip_wrap_width() or nil
            if wrap then
                g.PushTextWrapPos(wrap)
            end

            scoped(nil, function()
                if wrap then
                    g.PopTextWrapPos()
                end

                g.EndTooltip()
            end, function() g.TextUnformatted(tostring(text or '')) end)
        end
    elseif g.SetTooltip then
        g.SetTooltip(format_safe(text))
    end
end

-- the height left in the current window or panel
local function available_h()
    local g = imgui()
    if g.GetContentRegionAvail then
        local a, b = g.GetContentRegionAvail()
        if type(a) == 'table' then
            return tonumber(a[2] or a.y) or s(400)
        elseif type(b) == 'number' then
            return b
        end
    end

    return s(400)
end
M.available_h = available_h

-- coloured text that wraps at the panel's edge (status lines, warnings: never cut off)
-- (hotfix 2026-11-21) drawn unformatted: see tooltip() above. PushTextWrapPos(0) + TextUnformatted is what TextWrapped
-- does inside ImGui, without reading the text as a format.
local function wrapped(color, text)
    local g = imgui()
    if g.PushTextWrapPos and g.PopTextWrapPos and g.TextUnformatted then
        with_colors({ { 'ImGuiCol_Text', color } }, function()
            g.PushTextWrapPos(0)
            scoped(nil, function() g.PopTextWrapPos() end, function() g.TextUnformatted(tostring(text or '')) end)
        end)
    elseif g.TextWrapped then
        with_colors({ { 'ImGuiCol_Text', color } }, function() g.TextWrapped(format_safe(text)) end)
    else
        colored(color, text)
    end
end

-- continue the line when `w` pixels still fit, else start a new one (narrow windows, large scales; FFXIPort's pattern)
local function same_if_fits(w, indent)
    local g = imgui()
    g.SameLine(0, s(6))
    if g.NewLine and available() < w then
        g.NewLine()
        if indent and g.SetCursorPosX then
            g.SetCursorPosX(indent)
        end
    end
end
M.same_if_fits = same_if_fits

-- a label for a control on the same line, vertically centred on it
local function label_text(text)
    local g = imgui()
    if g.AlignTextToFramePadding then
        g.AlignTextToFramePadding()
    end

    g.Text(text)
end

-- a drop-down of ids shown by their readable names: returns the chosen id (tipOf: an optional tooltip per entry;
-- (0.3.1) colorOf: an optional text colour per entry, e.g. dimmed for a spell learned later)
-- (0.3.5) previewOf: what the closed list shows for the current value, when that is shorter than its entry
local function combo(id, current, values, labelOf, tipOf, colorOf, previewOf)
    local g = imgui()
    local function label(v)
        if v == nil then
            return '(none)'
        end

        return labelOf and labelOf(v) or tostring(v)
    end

    if not g.BeginCombo then
        -- older ImGui bindings: a button that steps through the choices
        if g.Button(label(current) .. id, { 0, 0 }) and #values > 0 then
            local at = 0
            for i, v in ipairs(values) do
                if v == current then
                    at = i
                end
            end

            current = values[at % #values + 1]
        end

        return current
    end

    if g.BeginCombo(id, previewOf and previewOf(current) or label(current)) then
        if M.UI.esc then
            M.UI.esc.popup(g) -- (0.4.72) Escape closes the list first
        end

        -- A hotbar can intercept clicks on the bottom of a long popup.
        -- Keep filtering inside the popup and allow Enter only for one match.
        local query, submit, matches, last = '', false, 0, nil
        if g.InputText and (id == '##gsq-ws' or id == '##gsq-name' or id == '##gsq-ws-ws' or id == '##gsq-wp-add') then
            if not S.choiceSearch or S.choiceSearch.id ~= id or S.choiceSearch.slot ~= S.mateSlot
                or (g.IsWindowAppearing and g.IsWindowAppearing()) then
                S.choiceSearch = { id = id, slot = S.mateSlot, buf = { '' } }
            end
            local buf = S.choiceSearch.buf
            submit = g.InputText('Find##gsq-search', buf, 64, rawget(_G, 'ImGuiInputTextFlags_EnterReturnsTrue') or 32)
            query = buf[1]:lower():match('^%s*(.-)%s*$')
            tooltip('Type part of a name. Press Enter when one result remains, or click a row.')
        end
        for i, v in ipairs(values) do
            local text = label(v)
            if query == '' or text:lower():find(query, 1, true) then
                matches, last = matches + 1, v
                local color = colorOf and colorOf(v)
                local picked = false
                with_colors(color and { { 'ImGuiCol_Text', color } } or {}, function()
                    picked = g.Selectable(text .. '##' .. tostring(i), v == current)
                end)
                if picked then
                    current = v
                end

                local tip = tipOf and tipOf(v)
                if tip then
                    tooltip(tip)
                end
            end
        end

        if query ~= '' and matches == 0 then
            g.TextUnformatted('No matches')
        elseif submit and query ~= '' and matches == 1 then
            current = last
            if g.CloseCurrentPopup then g.CloseCurrentPopup() end
        end
        g.EndCombo()
    elseif S.choiceSearch and S.choiceSearch.id == id then
        S.choiceSearch = nil
    end

    return current
end

local function text_field(id, value, size)
    local buf = { value or '' }
    imgui().InputText(id, buf, size or 32)
    return buf[1]
end

-- a whole number field that keeps exactly what the player typed: nothing is clamped or replaced; the value changes
-- only when the player changes it (a value out of range is shown in red and blocks Save, M.check_draft)
local function int_input(id, value)
    local g = imgui()
    if g.InputInt then
        local buf = { tonumber(value) or 0 }
        if g.InputInt(id, buf) then
            local n = tonumber(buf[1])
            if n ~= nil then
                return string.format('%d', math.floor(n))
            end
        end

        return value
    end

    local typed = text_field(id, value or '', 8)
    if typed ~= (value or '') and string.match(typed, '^%-?%d*$') then
        return typed
    end

    return value
end

-- (0.3.9) the width a whole-number field needs to show `digits` digits WITH its - / + buttons, at this Size and font:
-- the digits, the frame's padding on both sides, and the two square step buttons (each a frame high) with their gaps.
-- (0.3.8 gave the Enemies condition's fields a fixed 60 px: at 120 % the buttons took all of it and the value was gone.)
function M.int_field_w(digits)
    local g = imgui()
    local frameH = nil
    if g.GetFrameHeight then
        local ok, h = pcall(g.GetFrameHeight)
        frameH = ok and type(h) == 'number' and h or nil
    end

    frameH = frameH or s(19)
    return math.floor(text_w(string.rep('0', math.max(1, digits or 2))) + s(8) + 2 * (frameH + s(4)) + s(6) + 0.5)
end

-- (0.3.9) a whole-number field with the words around it ("above HP %" [ 30 - + ], "within" [ 10 - + ] "yalms") as ONE
-- group: it moves to the next line together, at `indent`, when it does not fit the rest of this one, so a label is never
-- parted from its field or its unit, and the field is always wide enough for its value. Returns what int_input returns.
local function num_group(id, before, value, digits, after, indent, tip)
    local fieldW = M.int_field_w(digits)
    local total = (before and (text_w(before) + s(4)) or 0) + fieldW + (after and (s(4) + text_w(after)) or 0)
    same_if_fits(total, indent)
    if before then
        label_text(before)
        same(s(4))
    end

    width(fieldW)
    local v = int_input(id, value)
    if tip then
        tooltip(tip)
    end

    if after then
        same(s(4))
        label_text(after)
    end

    return v
end
M.num_group_width = function(before, digits, after)
    return (before and (text_w(before) + s(4)) or 0) + M.int_field_w(digits) + (after and (s(4) + text_w(after)) or 0)
end

-- ---------------------------------------------------------------- edits without ImGui (the window calls these; tests too)
local function cond_keys(slot)
    local keys = M.COND_SLOTS[slot] or M.COND_SLOTS[1]
    return keys[1], keys[2], keys[3]
end
M.cond_keys = cond_keys

-- Sets condition slot 1-4 (cond nil clears a slot from 2 up; the ones after it move up, so there is never a gap).
-- Changing only the comparison (HP below -> HP at least) keeps the value exactly; another subject starts from its default
-- value (a status effect is left to choose).
function M.set_condition(r, slot, cond, cat)
    local ck, ak = cond_keys(slot)
    if cond == nil then
        -- (0.4.9) the first row too, when another follows: the ones after move up
        if slot >= 2 or r[M.COND_SLOTS[2][1]] ~= nil then
            for i = slot, M.MAX_CONDS do
                local here, next = M.COND_SLOTS[i], M.COND_SLOTS[i + 1]
                r[here[1]], r[here[2]], r[here[3]], r[here[4]] = next and r[next[1]], next and r[next[2]], next and r[next[3]], next and r[next[4]]
            end

            r[M.COND_SLOTS[1][4]] = nil -- (0.4.11: the first row has nothing to be "or" with)
        end

        return
    end

    local old = r[ck]
    if old == cond then
        return
    end

    r[ck] = cond
    local so, sn = old and M.SUBJECT_OF[old], M.SUBJECT_OF[cond]
    local spec = cat and cat.conds and cat.conds[cond]
    local oldSpec = cat and cat.conds and cat.conds[old]
    -- (0.4.5) another comparison of the same subject keeps the value, unless it takes another kind of value (Phantom Roll:
    -- "below 9" has a number, "below its lucky number" none)
    if so and sn and so.subj == sn.subj and (oldSpec and oldSpec.kind) == (spec and spec.kind) then
        return
    end

    if spec and spec.kind == 'r' then
        local v = sn and sn.subj.default or spec.lo
        r[ak] = string.format('%d', math.max(spec.lo, math.min(spec.hi, v)))
    elseif spec and spec.kind == 'm' then
        r[ak] = (sn and sn.subj.default) or 'UTSUSEMI.2' -- (job expansion) MOD_LT: "MODIFIER.number"
    elseif spec and (spec.kind == 'y' or spec.kind == 'p' or spec.kind == 'q' or spec.kind == 'o' or spec.kind == 'i' or spec.kind == 'k') then
        -- (F1/F2) "GOBLIN", "AT_LEAST.2.ASLEEP", "AT_LEAST.3.0.10"; (0.4.13) "SLOW"; (0.4.30) "SLASHING"
        r[ak] = (sn and sn.subj.default) or (spec.kind == 'k' and cond == 'UNDER_TWO_HOUR' and 'ANY')
            or ({ y = 'GOBLIN', p = 'AT_LEAST.2', q = 'AT_LEAST.3.0.10', o = 'UNDEAD', i = 'SLOW', k = 'SLASHING' })[spec.kind]
    else
        r[ak] = nil
    end
end

-- Sets the action kind (and name); another kind clears the name, a kind without a name has none
function M.set_action(r, kind, name)
    if kind ~= r.kind then
        local oldTarget = r.target
        r.kind, r.name = kind, nil
        -- (0.4.28) Remove ailment starts with the dangerous ones ticked
        if kind == 'cleanse' and name == nil then
            name = tostring(M.AILMENTS_DANGEROUS)
        elseif kind == 'erase' and name == nil then
            name = tostring(M.ERASE_DANGEROUS) -- (0.4.29)
        elseif M.SMART_ROWS[kind] then
            -- (0.4.67) starts with Protect and Shell on the party, or Dia, Slow and Paralyze on the enemy: what the job has of them
            local weaken, mate = kind == 'weaken', M.mate()
            if weaken ~= (M.ENEMY_TARGETS[r.target] == true) or r.target == 'PARTY_DEAD' or r.target == 'PARTY_FALLEN' then
                r.target = weaken and 'TARGET' or 'PARTY'
            end

            if name == nil then
                local rows = M.smart_rows(kind, 0, (S.draft and S.draft.job) or (mate and mate.job), mate and mate.sub, mate and M.sub_cap(mate))
                local mask = 0
                for _, row in ipairs(rows) do
                    mask = mask + (M.ailment_has(weaken and 13 or 12, row[1]) and row[1] or 0)
                end

                if mask == 0 and rows[1] ~= nil then
                    mask = rows[1][1]
                    r.target = rows[1][4] and 'SELF' or r.target
                end

                name = tostring(mask)
            end

            r.ooc = not weaken and M.cap('ooc1') and true or nil
        elseif M.FIT_JOBS[kind] then
            -- (0.4.68) on the party; Regen from 90% HP down when the rule has no condition yet, Curaga for three hurt members
            if M.ENEMY_TARGETS[r.target] or r.target == 'PARTY_DEAD' or r.target == 'PARTY_FALLEN' then
                r.target = 'PARTY'
            end

            if kind == 'curagafit' then
                name = name or '3'
            elseif (r.cond == nil or r.cond == 'ALWAYS') and r.cond2 == nil then
                r.cond, r.arg, r.of1, r.or1 = 'HPP_LT', '90', nil, nil
            end
        end

        -- (0.4.14) "Use item" only works on the mate itself
        if kind == 'item' or kind == 'pet' then
            r.target = 'SELF'
        end

        -- (0.4.35) a ranged attack goes on an enemy; (0.4.73) and so does a Threnody
        if (kind == 'shot' or kind == 'threnweak') and not M.ENEMY_TARGETS[r.target] then
            r.target = 'TARGET'
        end

        -- (0.4.74) songs and rolls from the plan: the mate's own, they reach the party
        if M.PLAN_KINDS[kind] then
            r.target = 'SELF'
        end

        -- (0.4.37) Sneak + Trick Attack with a weapon skill: the mate's own, the best weapon skill until another is chosen, and
        -- no condition about the two abilities (a Sneak Attack rule changed to this action has one)
        if kind == 'sata' then
            r.target, name = 'SELF', name or 'BEST'
            local slot = M.sata_cond(r)
            while slot do
                if slot == 1 and r.cond2 == nil then
                    r.cond, r.arg, r.of1, r.or1, slot = 'TP_GTE', '1000', nil, nil, nil
                else
                    M.set_condition(r, slot, nil)
                    slot = M.sata_cond(r)
                end
            end
        end

        -- (0.4.21) a weapon skill goes on the mate's enemy: target Self or Enemy
        if kind == 'ws' and r.target ~= 'SELF' and r.target ~= 'TARGET' then
            r.target = 'SELF'
        end

        if r.target ~= oldTarget then
            M.fit_roles(r, oldTarget) -- (0.4.77: a role filter stayed on a target without roles, where no control removes it)
        end

        M.fit_enemy_conds(r) -- (0.4.41: the action may have moved the rule from the enemy to the mate)
    end

    if M.NAMED_KINDS[kind] then
        r.name = name or r.name
    else
        r.name = nil
    end
end

-- the subjects the builder offers for a slot: only those whose engine conditions the server's catalog reports
-- (job expansion) advanced = true also offers the advanced subjects (skillchain, level, timer, random)
-- (F22) of: the slot's subject ('SELF', 'ENEMY' or nil = the rule's target). An enemy-only subject fits the target Enemy or
-- the subject Its enemy; a subject that does not read anyone (Always, counts, the party tank ...) only fits the target.
-- (0.4.5) a subject for some jobs only (jobs = { COR = true }): the Rule Set's job, or the mate's main or support job
function M.subject_job_ok(subj)
    if subj.jobs == nil then
        return true
    end

    local m = M.mate()
    return (S.draft ~= nil and subj.jobs[S.draft.job or ''] == true)
        or (m ~= nil and (subj.jobs[m.job or ''] == true or subj.jobs[m.sub or ''] == true))
end

-- (0.4.9, second review N1 / N5 / N4) where a condition type can be true at all. Party role: only about a party member
-- (a monster has none). Phantom Roll: only about the Corsair itself (only it has the Double-Up chance). Aggro: always "does
-- THIS mate have the monster's attention", the row's choice only picks the monster, so not about a party member or Its
-- enemy's target, where it reads as something else. nil when it fits, else why (a saved rule keeps it and shows why).
M.MEMBER_TARGETS = { SELF = true, PARTY = true, PARTY_LOWEST_HPP = true, TANK = true, CASTER = true, MELEE = true, RANGED = true,
                     TOP_ENMITY = true, MASTER = true, TRIGGER_SELF_ACTION_TARGET = true, PARTY_FALLEN = true,
                     MAIN_TANK = true, OFF_TANK = true, ACTIVE_TANK = true }
M.SELF_TARGETS = { SELF = true, TRIGGER_SELF_ACTION_TARGET = true } -- (the rule's "Target" is the mate itself)
function M.subject_misfit(subj, target, of)
    if subj == nil then
        return nil
    end

    local key = subj.key
    if key == 'PLAN' then -- (0.4.74)
        return (target ~= 'ACTIVE_TANK' or of ~= nil) and 'the plan\'s values are about the active tank: choose the target Active tank' or nil
    end

    if (key == 'PET' or key == 'LUOPAN') and of == 'PET' then
        return 'checks whether the pet has its own pet. Choose This mate to check the owner'
    elseif key == 'ROLE' or key == 'JOB' then -- (0.4.74: Job, about the same ones)
        if of == 'SELF' or of == 'ENEMY_TARGET' or M.ROLE_SUBJECT_WORD[of or ''] or M.member_subject(of) ~= nil or (of == nil and M.MEMBER_TARGETS[target or '']) then -- (review: a role is a member, and so is a named one)
            return nil
        end

        return key == 'JOB' and 'a monster or a pet has no job to look at: this is always false here'
            or 'a monster has no party role: this is always false here'
    elseif key == 'ROLL' then
        if of == 'SELF' or (of == nil and M.SELF_TARGETS[target or '']) then
            return nil
        end

        return 'only the Corsair itself has a roll to Double-Up: this is always false here'
    elseif key == 'AGGRO' then
        if of == 'SELF' or of == 'ENEMY' or (of == nil and not M.MEMBER_TARGETS[target or '']) or (of == nil and M.SELF_TARGETS[target or '']) then
            return nil
        end

        return 'Aggro always asks whether THIS mate has the monster\'s attention, not this member'
    end

    return nil
end

-- (0.4.41) a saved skillchain condition about a member: there is never one there (a newer server reads it on the enemy in a
-- rule on the mate itself). Apart from subject_misfit, which also decides what the list offers.
function M.chain_misfit(subj, target, of)
    if subj and subj.key == 'SKILLCHAIN' and (of == 'SELF' or M.ROLE_SUBJECT_WORD[of or ''] or M.member_subject(of) ~= nil -- (review: a role is a member too; 2026-12-31: and a named one)
        or of == nil and not M.READS_ENEMY[target or '']) then
        return 'is about a skillchain, which is always on the enemy: choose "Its enemy" before it'
    end

    return nil
end

-- (0.4.9, second review) the groups of the condition list, in order; a type not named here goes to Other
M.SUBJECT_GROUPS = {
    { 'Basics', { 'ALWAYS', 'HP', 'MP', 'TP', 'STATUS' } },
    { 'Fight', { 'ENEMY', 'AGGRO', 'PTTANK', 'ROLE', 'JOB', 'ERASE', 'DISPEL', 'OOC' } },
    { 'Job', { 'ROLL', 'SHADOWS', 'COOLDOWN', 'SAMBA', 'RUNES', 'LUOPAN' } },
    { 'Counts and enemy', { 'FAMILY', 'ECOSYS', 'PCOUNT', 'ECOUNT' } },
    { 'Other', { 'MISSING', 'SKILLCHAIN', 'LEVEL', 'TIMER', 'RANDOM' } },
}

function M.is_group_header(v)
    return type(v) == 'string' and string.sub(v, 1, 4) == 'HDR:'
end

-- the offered types as combo entries: "HDR:<group>" before each group that has one (types of no group go to Other)
-- (0.4.58b) groups: another list of groups (M.PLAN_SUBJECT_GROUPS); types of no group go to its group named Other
function M.grouped_keys(subjects, groups)
    groups = groups or M.SUBJECT_GROUPS
    local offered, placed, out = {}, {}, {}
    for _, subj in ipairs(subjects) do
        offered[subj.key] = true
    end

    local restAt, named = #groups, {}
    for gi, group in ipairs(groups) do
        if group[1] == 'Other' then
            restAt = gi
        end

        for _, key in ipairs(group[2]) do
            named[key] = true
        end
    end

    for gi, group in ipairs(groups) do
        local here = {}
        for _, key in ipairs(group[2]) do
            if offered[key] then
                here[#here + 1] = key
                placed[key] = true
            end
        end

        if gi == restAt then
            for _, subj in ipairs(subjects) do
                if not placed[subj.key] and not named[subj.key] then
                    here[#here + 1] = subj.key
                    placed[subj.key] = true
                end
            end
        end

        if #here > 0 then
            out[#out + 1] = 'HDR:' .. group[1]
            for _, key in ipairs(here) do
                out[#out + 1] = key
            end
        end
    end

    return out
end

-- (0.4.58b) keepMisfits: also a subject that can never be true for this job or target (the plan window lists it greyed)
function M.subjects_for(slot, target, cat, advanced, of, keepMisfits)
    local out = {}
    for _, subj in ipairs(M.SUBJECTS) do
        local reported, subjectless = true, false
        for _, op in ipairs(subj.ops) do
            if not op.late then -- (0.4.6) a late comparison does not decide whether the subject is offered
                reported = reported and cat and cat.conds and cat.conds[op[2]] ~= nil
            end
            subjectless = subjectless or M.SUBJECTLESS[op[2]] == true
        end

        -- (0.4.29, Discord TinyRhino "Skillchain missing from Gambit Advanced conditions") an enemy-only subject is offered
        -- with any target when the server reads subjects and the condition has no subject of its own yet: picking it makes
        -- the condition about the enemy (subject_picker)
        local enemyOk = not subj.enemyOnly or of == 'ENEMY' or (of == nil and (target == 'TARGET' or M.f22_ready()))
        if reported and not (subj.key == 'ALWAYS' and slot >= 2) and enemyOk and not (of ~= nil and subjectless)
            and (advanced or not subj.advanced) and (not subj.ally or M.ally_fields())
            and (keepMisfits or (M.subject_job_ok(subj) and M.subject_misfit(subj, target, of) == nil)) then
            out[#out + 1] = subj
        end
    end

    return out
end

-- the help of a condition type; (0.4.64) what only a newer server does is said only with it
function M.subject_help(key)
    local help = M.SUBJECT_HELP[key or '']
    return help ~= nil and key == 'MAINTANK' and M.cap('tankyou1') and (help .. M.SUBJECT_HELP.MAINTANK_YOU) or help
end

-- (0.4.58b, plans; server cap savenow1) the condition list of the plans window: every condition, always (no Advanced tick),
-- in these groups; one that can never be true for the member's job or the rule's target is listed greyed, with why.
M.PLAN_SUBJECT_GROUPS = {
    { 'Basics', { 'ALWAYS', 'HP', 'MP', 'TP', 'MISSING', 'STATUS' } },
    { 'Fight', { 'ENEMY', 'EMOVE', 'AGGRO', 'HATE', 'PTTANK', 'OOC', 'ERASE', 'DISPEL', 'SKILLCHAIN', 'SCPARTNER', 'REACH' } },
    { 'Job', { 'COOLDOWN', 'SHADOWS', 'ROLL', 'PET', 'TWOHOUR', 'ROLE', 'JOB', 'SAMBA', 'RUNES', 'LUOPAN' } }, -- (0.4.71: the last three, the optional jobs)
    { 'Counts and enemy', { 'PCOUNT', 'ECOUNT', 'FAMILY', 'ECOSYS', 'ENAME', 'IMMUNE', 'DMGIMMUNE', 'WEAKNESS' } },
    { 'Other', { 'LEVEL', 'TIMER', 'RANDOM' } },
    { 'With others', { 'WATCH', 'EFFECTS', 'MAINTANK', 'PLAN', 'KILLORDER', 'FOUGHT' } },
}

-- why a subject can never be true here (nil: it can): not the member's job, or not about this target
function M.subject_greyed(subj, target, of)
    if not M.subject_job_ok(subj) then
        local jobs = {}
        for job in pairs(subj.jobs or {}) do
            -- (0.4.71) an optional job is named only on a server that has it switched on (M.OPTIONAL_JOB_CAP): an era
            -- world's editor names the era's jobs, as before
            local word = M.OPTIONAL_JOB_CAP[job]
            if word == nil or M.cap(word) then
                jobs[#jobs + 1] = job
            end
        end

        table.sort(jobs)
        local m = M.mate()
        local is = m and string.format(': %s is %s', m.name, M.jobs_text(m)) or ''
        return string.format('only for %s (main or support job)%s. Always false here.', table.concat(jobs, ', '), is)
    end

    local misfit = M.subject_misfit(subj, target, of)
    return misfit and (misfit .. '.') or nil
end

-- (0.4.71) the server's capability word that says an optional job is switched on there (gambits_squad.lua G.capsMore2):
-- optjobs1 with Geomancer and Rune Fencer, and rune1 the same
M.OPTIONAL_JOB_CAP = { GEO = 'optjobs1', RUN = 'rune1' }

-- -> subjects (as M.subjects_for), greyed = { [key] = why }
function M.plan_subjects(slot, target, cat, of)
    local subjects = M.subjects_for(slot, target, cat, true, of, true)
    local greyed = {}
    for _, subj in ipairs(subjects) do
        greyed[subj.key] = M.subject_greyed(subj, target, of)
    end

    return subjects, greyed
end

-- (0.4.58b) jobs as main / sub with levels: "WHM75 / BLM37" (the plans design: everywhere a job is shown)
function M.jobs_text(m)
    if m == nil then
        return ''
    end

    return string.format('%s%s%s', tostring(m.job), m.level and tostring(m.level) or '',
        m.sub and (' / ' .. m.sub .. (m.subLevel and tostring(m.subLevel) or '')) or '')
end

-- (0.3.1) the value of Has effect / Missing effect: ONE dropdown - the effects the mate's jobs give, the common ones,
-- and "Custom..." last. Only Custom shows a text field. The rule keeps exactly the effect id it had (r.arg / r.arg2);
-- the field has its own text (spaces and half-typed names stay as typed) and writes the id only when it is a name the
-- server knows, or - for any other name - when the player presses Enter or leaves the field. An empty or unreadable
-- text never changes the saved value. A saved name outside the lists opens in Custom, unchanged.
function M.effect_selector(r, slot, cat, labelW)
    local g = imgui()
    local _, ak = cond_keys(slot)
    local mate = M.mate()
    M.ensure_plan(mate)
    local jobList, common = M.effect_choices(cat, mate)
    local values, jobOf, commonSet = {}, {}, {}
    for _, e in ipairs(jobList) do
        values[#values + 1] = e.name
        jobOf[e.name] = e
    end

    for _, n in ipairs(common) do
        values[#values + 1] = n
        commonSet[n] = true
    end

    -- (0.4.6, Discord Jaymz: "expose all status") All effects: every status effect the server has, filtered by the search
    -- field below (names and everyday names: "utsusemi" finds Copy Image). The mate's own and the common ones come first.
    S.effAll, S.effSearch = S.effAll or {}, S.effSearch or {}
    local allOn = S.effAll[slot] == true
    -- (0.4.8) the other effects only for a search of 2 letters or more: the whole list was far too long to read
    -- (0.4.10, the owner: "it does not filter") while searching the list holds ONLY the matches: the mate's and the common
    -- effects that match first, then every other effect that matches
    if allOn and M.search_ready(S.effSearch[slot]) then
        local q = S.effSearch[slot]
        local kept = {}
        for _, v in ipairs(values) do
            if M.effect_matches(v, q) then
                kept[#kept + 1] = v
            end
        end

        values = kept
        for _, n in ipairs(M.all_effects(q)) do
            if jobOf[n] == nil and not commonSet[n] then
                values[#values + 1] = n
                commonSet[n] = true
            end
        end
    end

    values[#values + 1] = M.CUSTOM_EFFECT
    S.effCustom = S.effCustom or {}
    local st = S.effCustom[slot]
    -- (Bard song tiers) "MARCH.2": the dropdown shows the effect MARCH, the song picker after it the tier
    local full = r[ak]
    local cur, curTier = M.tier_parse(full)
    if allOn and cur ~= nil and jobOf[cur] == nil and not commonSet[cur] and M.effect_known(cur) == true then
        table.insert(values, 1, cur) -- (the rule's own effect stays in the list whatever the search)
        commonSet[cur] = true
    end
    if st == nil or st.rule ~= r then
        st = { rule = r, custom = false, value = full }
        S.effCustom[slot] = st
    end

    if st.value ~= full then
        st.value, st.text, st.pending, st.custom = full, nil, nil, false -- (changed elsewhere: another subject, a reload)
    end

    if cur ~= nil and jobOf[cur] == nil and not commonSet[cur] then
        st.custom = true -- (a saved name outside the lists: shown in Custom, kept exactly)
    end

    local jobName = mate and mate.job or 'job'
    same_if_fits(s(200), labelW)
    width(fill_w(s(200)))
    local shown = st.custom and M.CUSTOM_EFFECT or cur
    local picked = combo('##gsq-eff' .. slot, shown, values, function(v)
        if v == M.CUSTOM_EFFECT then
            return (st.custom and cur) and ('Custom: ' .. M.effect_label(cur)) or 'Custom...'
        elseif jobOf[v] then
            return M.effect_label(v) .. '  (' .. jobName .. ')'
        end

        return M.effect_label(v)
    end, function(v) return M.effect_tip(v, jobOf[v], mate) end)
    tooltip(st.custom and M.effect_tip(M.CUSTOM_EFFECT) or M.effect_tip(cur, jobOf[cur or ''], mate) or 'Choose a status effect.')
    if picked ~= shown then
        if picked == M.CUSTOM_EFFECT then
            st.custom, st.text, st.pending = true, cur and M.pretty(cur) or '', nil
        else
            r[ak], st.custom, st.text, st.pending, st.value = picked, false, nil, nil, picked
            cur, curTier = picked, nil
        end
    end

    -- (0.4.6) All effects and its search field
    if M.DATA and M.DATA.effects then
        same_if_fits(s(60), labelW)
        local box = { allOn }
        if g.Checkbox('All##gsq-effall' .. slot, box) then
            S.effAll[slot] = box[1] == true
            allOn = S.effAll[slot]
        end

        tooltip('List every status effect the server has, not only the ones this mate\'s jobs give and the common ones. '
            .. 'Search by name or everyday name: "utsusemi" finds Copy Image (the shadows), "gravity" finds Weight.')
        if allOn then
            same_if_fits(s(120), labelW)
            width(s(120))
            local q = text_field('##gsq-effsearch' .. slot, S.effSearch[slot] or '', 30)
            if q ~= (S.effSearch[slot] or '') then
                S.effSearch[slot] = q
            end

            tooltip('Type 2 letters or more: the list then holds only the effects whose name or everyday name matches ("utsu" finds Copy Image)')
            if not M.search_ready(S.effSearch[slot]) then
                same()
                note('(type to search)')
            end
        end
    end

    M.song_tier_picker(r, ak, st, cur, curTier, slot, labelW)
    if not st.custom then
        return
    end

    same_if_fits(s(170), labelW)
    width(s(170))
    if st.text == nil then
        st.text = cur and M.pretty(cur) or ''
    end

    local typed = text_field('##gsq-efftype' .. slot, st.text, 40)
    local committed = false
    if typed ~= st.text then
        st.text = typed
        local id = M.effect_from_text(typed) -- (0.4.6) an everyday name too: "Utsusemi" is COPY_IMAGE
        st.pending = nil
        if string.match(id, '^[A-Z][A-Z0-9_]*$') then
            if M.effect_known(id) == true or not g.IsItemDeactivatedAfterEdit then
                -- (a known name at once; a binding that cannot tell when editing ends: at once too, as before)
                r[ak], st.value, committed = id, id, true
                cur = id
            elseif id ~= cur then
                st.pending = id
            end
        end
    end

    if not committed and st.pending and g.IsItemDeactivatedAfterEdit and g.IsItemDeactivatedAfterEdit() then
        r[ak], st.value, cur, st.pending = st.pending, st.pending, st.pending, nil
    end

    tooltip(M.effect_tip(M.CUSTOM_EFFECT))
    local id = M.effect_id(st.text)
    if st.pending then
        same()
        colored(M.theme.gold, '(Enter to use)')
        tooltip(string.format('%s is not a status effect name the editor knows. Press Enter (or leave the field) to use it anyway; '
            .. 'the rule keeps %s until then.', M.pretty(st.pending), cur and M.pretty(cur) or 'no effect'))
    elseif cur and M.effect_known(cur) == false then
        same()
        colored(M.theme.bad, '(unknown effect)')
        tooltip(string.format('The server has no status effect called %s. The rule keeps it exactly as saved, but the server '
            .. 'refuses to save a Rule Set with it: choose or type another one.', cur))
    elseif cur and (id == '' or not string.match(id, '^[A-Z][A-Z0-9_]*$')) then
        same()
        note('(keeps ' .. M.pretty(cur) .. ')')
        tooltip('The field is empty or not a name: the rule keeps ' .. M.pretty(cur) .. '.')
    end
end

-- (0.3.3) false for a song no squad mate can ever have on this server (gambits_data.lua q = 'x': Trust / Summoning /
-- Geomancy groups, no scroll, or not in the spell list at all - Honor March); without the data: offered, as before
function M.song_offered(name)
    local row = M.DATA and M.DATA.spells and M.DATA.spells[name]
    return not (row and row.q == 'x')
end

-- (0.3.3) the song picker's entries for a song type: 0 (Any) and the tiers of the songs this server has (a song the data
-- marks as never a squad mate's spell, e.g. Honor March, is left out); a saved tier stays listed, unchanged
function M.tier_choices(base, tier)
    local values = { 0 }
    for i, name in ipairs(M.SONG_TIERS[base or ''] or {}) do
        if M.song_offered(name) or i == tier then
            values[#values + 1] = i
        end
    end

    return values
end

-- (Bard song tiers) after a song type (March, Minuet ...): "Any March" (as before) or one song of it. Only with a
-- server that carries tiers (version 8); a saved tier on an older server stays as it is and is flagged.
function M.song_tier_picker(r, ak, st, base, tier, slot, labelW)
    local songs = M.SONG_TIERS[base or '']
    if songs == nil then
        return
    end

    if not (S.server and (S.server.version or 0) >= M.TIER_SERVER) then
        if tier then
            same()
            colored(M.theme.bad, '(' .. M.tier_problem(r[ak]) .. ')')
        end

        return
    end

    local values = M.tier_choices(base, tier)
    same_if_fits(s(190), labelW)
    width(s(190))
    local shown = (tier and songs[tier]) and tier or 0
    local picked = combo('##gsq-tier' .. slot, shown, values, function(v)
        return v == 0 and ('Any ' .. M.pretty(base)) or M.pretty(songs[v])
    end, function(v)
        if v == 0 then
            return 'Any song of this type counts, whoever sang it (as before).'
        end

        return M.pretty(songs[v]) .. ' only. Other ' .. M.pretty(base) .. ' songs do not count, so two rules can keep two '
            .. M.pretty(base) .. ' songs up (e.g. Victory March and Advancing March).'
    end)
    tooltip('Which song counts: Any, or one song of this type.')
    if picked ~= shown then
        local value = picked == 0 and base or string.format('%s.%d', base, picked)
        r[ak], st.value = value, value
    end

    local why = M.tier_problem(r[ak])
    if why then
        same()
        colored(M.theme.bad, '(' .. why .. ')')
    end
end

-- (0.4.74, server cap jobcond1) the jobs of a main / support job condition as tick boxes, in columns under the row (as Remove
-- ailment's). An optional job only a newer world has (M.OPTIONAL_JOB_CAP) is shown with its server word, or when it is ticked
function M.job_ticks(r, slot, ak, labelW)
    local g = imgui()
    local mask = M.job_mask(r[ak]) or 0
    if mask == 0 then
        same()
        colored(M.theme.bad, '(tick at least one job)')
    end

    local left, colW, index = labelW or 0, s(64), 0
    local perRow = math.max(3, math.min(8, math.floor((available() - left) / colW)))
    for id, job in ipairs(M.BROWSE_JOBS) do
        local word, bit = M.OPTIONAL_JOB_CAP[job], 2 ^ id
        if word == nil or M.cap(word) or M.ailment_has(mask, bit) then
            local col = index % perRow
            index = index + 1
            if col > 0 then
                g.SameLine(left + col * colW)
            elseif g.SetCursorPosX and left > 0 then
                g.SetCursorPosX(left)
            end

            local on = { M.ailment_has(mask, bit) }
            if g.Checkbox(string.format('%s##gsq-job%d-%s', job, slot, job), on) then
                mask = on[1] and (mask + bit) or (mask - bit)
            end

            tooltip('One of the ticked jobs is enough. Untick it to leave it out.')
        end
    end

    r[ak] = M.job_arg(mask)
end

-- one condition slot: subject, comparison, value
local function condition_editor(r, slot, cat, labelW)
    local g = imgui()
    local ck, ak, ok = cond_keys(slot)
    local cond = r[ck]
    local info = cond and M.SUBJECT_OF[cond]

    -- (F22, server version 12) whom this condition is about: the rule's target, this mate, or its enemy
    if M.f22_ready() and cond ~= nil then
        width(s(160)) -- (0.4.9: room for "Its enemy's target")
        local who = combo('##gsq-who' .. slot, r[ok] or 'TARGET', M.subject_order(r[ok], cond), M.subject_label,
            function(v) return M.subject_pick_help(v) end) -- (0.4.73, 2026-12-31: the members by name have their own help)
        tooltip(M.subject_pick_help(r[ok]))
        local of = who ~= 'TARGET' and who or nil
        if of ~= r[ok] then
            r[ok] = of
            if of ~= nil and M.SUBJECTLESS[cond] then
                r[ok] = nil -- (this condition does not read anyone: it stays about the target)
            end
        end
        same(s(4))
    end -- (an older server: a subject loaded with the rule is kept as it is; check_draft says it needs the update)

    local subjects = M.subjects_for(slot, r.target, cat, S.moreConds == true, r[ok])
    -- (0.4.58b, plans; server cap savenow1) every condition, in the plans window's groups; greyed[key] = why it is never true here
    local greyed, groups = {}, nil
    if M.plan_path() then
        subjects, greyed = M.plan_subjects(slot, r.target, cat, r[ok])
        groups = M.PLAN_SUBJECT_GROUPS
    end

    local keys, byKey = {}, {}
    -- (0.4.9) the first row can go too when another follows (the others move up)
    if slot >= 2 or (cond ~= nil and r[M.COND_SLOTS[2][1]] ~= nil) then
        keys[1] = 'NONE'
    end

    -- (0.4.9, second review) in groups, each under a header that cannot be picked
    for _, entry in ipairs(M.grouped_keys(subjects, groups)) do
        keys[#keys + 1] = entry
    end

    for _, subj in ipairs(subjects) do
        byKey[subj.key] = subj
    end

    local current = cond == nil and 'NONE' or (info and info.subj.key) or 'OTHER'
    if info and byKey[current] == nil then
        byKey[current] = info.subj -- (an Enemy condition with another target: shown, flagged by the check)
    end

    width(s(170)) -- (0.3.5: was 130; "Target's status effect" and the like are read whole)
    -- (fix pass, B5) a rule that already uses a condition that is never true here: the closed list says so (warning colour,
    -- the reason in its tooltip), not only the open one
    local curWhy = greyed[current or '']
    local picked
    local function subjectCombo()
        picked = combo('##gsq-subj' .. slot, current, keys, function(v)
            if v == 'NONE' then
                return slot == 1 and '(remove)' or '(nothing else)'
            elseif M.is_group_header(v) then
                return '-- ' .. string.sub(v, 5) .. ' --'
            elseif v == 'OTHER' then
                return M.cond_label(cond)
            end

            return byKey[v] and byKey[v].label or v
        end, function(v)
            if v == 'NONE' then
                return slot == 1 and 'Remove this condition: the ones below move up.' or (slot == 2 and 'No second condition: the first one alone decides.' or 'No more conditions here (the ones after move up).')
            end

            if greyed[v or ''] then
                return 'Never true here: ' .. greyed[v] .. '\n\n' .. (M.SUBJECT_HELP[v] or '')
            end

            return M.subject_help(v)
        end, function(v) return (M.is_group_header(v) and M.theme.secondary) or (greyed[v or ''] and v ~= current and M.theme.muted) or nil end)
    end
    if curWhy then
        with_colors({ { 'ImGuiCol_Text', M.theme.warn or M.theme.gold } }, subjectCombo)
        tooltip('Never true here: ' .. curWhy .. ' It is kept as saved; choose another condition, or another target / who.')
    else
        subjectCombo()
        tooltip(M.subject_help(current) or 'What the rule checks.')
    end
    if M.is_group_header(picked) or (greyed[picked or ''] and picked ~= current) then
        picked = current -- (a header is not a choice; 0.4.58b: nor a condition that is never true here)
    end

    if picked ~= current then
        if picked == 'NONE' then
            M.set_condition(r, slot, nil, cat)
        elseif byKey[picked] then
            M.set_condition(r, slot, byKey[picked].ops[1][2], cat)
            -- (0.4.29) "Skillchain" / "Enemy action" read the enemy: with another target the condition is pointed at it
            if byKey[picked].enemyOnly and not (r[ok] == 'ENEMY' or (r[ok] == nil and r.target == 'TARGET')) and M.f22_ready() then
                r[ok] = 'ENEMY'
            end
        end

        cond = r[ck]
        info = cond and M.SUBJECT_OF[cond]
    end

    if cond == nil then
        return
    end

    -- (0.4.9) a saved condition that can never be true here (or reads differently): kept as it is, said in one line
    local misfit = info and (M.subject_misfit(info.subj, r.target, r[ok]) or M.chain_misfit(info.subj, r.target, r[ok]))
    -- (0.4.73, 2026-12-31) about a named member who is not there now: said the same way (the condition is false until it is)
    if not misfit and M.member_subject(r[ok]) ~= nil and not M.member_known(r[ok]) then
        misfit = 'is about ' .. M.member_label(r[ok]) .. ', who is not in your squad or party now (dismissed, renamed, or a Rule Set '
            .. 'from someone else): it is false until that member is there, and never read on somebody else'
    end

    if misfit then
        same(s(4))
        colored(M.theme.gold, '(!)')
        tooltip('This condition ' .. misfit .. '. It is kept as saved; choose another one, or another target / who.')
    end

    if info and #info.subj.ops > 1 then
        same_if_fits(s(190), labelW)
        width(s(190))
        local idx = {}
        for i = 1, #info.subj.ops do
            -- (0.4.6) a late comparison (late = true) only when the server's catalog describes it, or it is the rule's own
            -- (0.4.56) an alliance comparison only with Show alliance fields, or the rule's own
            if (not info.subj.ops[i].late or (cat and cat.conds and cat.conds[info.subj.ops[i][2]] ~= nil)) and (not info.subj.ops[i].ally or M.ally_fields())
                or i == info.op then
                idx[#idx + 1] = i
            end
        end

        local op = combo('##gsq-op' .. slot, info.op, idx, function(i) return info.subj.ops[i][1] end)
        if op ~= info.op then
            M.set_condition(r, slot, info.subj.ops[op][2], cat)
            cond = r[ck]
        end
    end

    local spec = cat.conds[cond]
    if cond == 'SC_PARTNER_READY' and (M.cap('scpartner1') or (r[ak] ~= nil and r[ak] ~= '')) then
        -- (0.4.73, server cap scpartner1) who the partner is: anyone (as before), you, or one squad mate
        local choices, values, labels = M.partner_choices(M.mate()), {}, {}
        for _, c in ipairs(choices) do
            values[#values + 1] = c[1]
            labels[c[1]] = c[2]
        end

        local current = r[ak] or ''
        if labels[current] == nil then
            values[#values + 1] = current -- (a member that is not there now: kept as saved, said below)
            labels[current] = M.partner_label(current) .. ' (not here)'
        end

        same_if_fits(s(150), labelW)
        width(s(150))
        local partner = combo('##gsq-partner' .. slot, current, values, function(v) return labels[v or ''] or tostring(v) end, function(v)
            return (v == nil or v == '') and 'Any party member with 1000 TP whose rules close a skillchain (you and bot players count by their TP).'
                or v == M.PARTNER_YOU and 'Only you: the mate opens when you have 1000 TP and are near the enemy, whoever else is ready.'
                or 'Only this member: the mate opens when it is ready to close, whoever else is.'
        end)
        if partner ~= current then
            r[ak] = partner ~= '' and partner or nil
        end

        tooltip('Who the partner is. Anyone: as before. You, or one squad mate: only that one is looked at. A partner that is not '
            .. 'in the party (dismissed, renamed) counts as anyone. A share code keeps "you"; a squad mate\'s name is left out of it.')
        local why = M.partner_problem(r[ak])
        if why then
            same()
            colored(M.theme.bad, '(' .. why .. ')')
        elseif not M.partner_known(r[ak]) then
            same()
            colored(M.theme.gold, '(no such member now: anyone counts)')
            tooltip('Nobody in your squad or party has this name now (dismissed, renamed, or a Rule Set from someone else). '
                .. 'Until that member is there, any partner counts, as with "anyone". Choose another partner, or leave it.')
        end
    elseif spec and spec.kind == 'r' then
        -- (0.3.9) the field as wide as its largest value needs, with its unit, as one group
        local unit = M.cond_unit(cond, cat)
        r[ak] = num_group('##gsq-val' .. slot, nil, r[ak], #tostring(spec.hi), (unit and unit ~= '' and unit ~= 'effect') and unit or nil, labelW,
            string.format('A whole number, %d to %d. Kept exactly as you type it.', spec.lo, spec.hi))

        local n = tonumber(r[ak] or '')
        if n == nil or n < spec.lo or n > spec.hi or n ~= math.floor(n) then
            same()
            colored(M.theme.bad, string.format('(%d-%d)', spec.lo, spec.hi))
        end
    elseif spec and (spec.kind == 'x' or (spec.kind == 'w' and cond == 'ENEMY_WATCH')) then
        -- (0.4.41, alliances) w with ENEMY_WATCH: a watchlist's name (any other w is a monster's or a move's name, below);
        -- x: one to three status effects joined by "." (CHAINSPELL.MANAFONT). Typed plainly: kept in capitals, spaces as "_".
        same_if_fits(s(240), labelW)
        width(s(240))
        local typed = string.upper(text_field('##gsq-name' .. slot, r[ak] or '', 64))
        typed = string.gsub(string.gsub(typed, spec.kind == 'x' and '[^A-Z0-9%.]+' or '[^A-Z0-9]+', '_'), '^_+', '')
        r[ak] = typed ~= '' and typed or nil
        tooltip(spec.kind == 'w' and 'The name of a watchlist of your plan (!squad watchlist stun add Absolute Terror): the rule fires '
            .. 'when the enemy readies a TP move, starts a spell or uses an ability that is on it. One Rule Set serves every fight: '
            .. 'each plan brings its own list.'
            or 'One to three status effects with a dot between them, e.g. CHAINSPELL.MANAFONT: the enemy has one of them.')
    elseif spec and spec.kind == 'e' then
        M.effect_selector(r, slot, cat, labelW)
    elseif spec and spec.kind == 'j' then
        -- (server version 5) JA_ON_COOLDOWN: one of the mate's own job abilities
        same_if_fits(s(220), labelW)
        width(fill_w(s(220)))
        -- (0.3.1) the same job-aware list as the Job Ability action (and its Show all); a saved name stays, marked
        local mate = M.mate()
        M.ensure_plan(mate)
        local names, info = {}, {}
        for _, e in ipairs(M.ja_view(cat, mate, S.showAll == true)) do
            names[#names + 1] = e.name
            info[e.name] = e
        end

        if r[ak] and info[r[ak]] == nil then
            local e = M.ja_saved_entry(r[ak], cat, mate)
            names[#names + 1] = e.name
            info[e.name] = e
        end

        local dim = M.state_colors()
        local chosen = combo('##gsq-ja' .. slot, r[ak], names, function(v)
            return v and (info[v] and info[v].label or M.pretty(v)) or '(choose)'
        end, function(v) return M.entry_tip('ja', info[v or ''], mate) end,
        function(v) local it = info[v or '']; return it and dim[it.state] or nil end)
        if chosen ~= r[ak] then
            r[ak] = chosen
        end

        tooltip('True while the squad mate\'s own recast of this job ability is running (e.g. Flash while Provoke is not ready).')
    elseif spec and spec.kind == 'm' then
        -- (job expansion, server version 6) MOD_LT: which count, and the number it must be below ("UTSUSEMI.2")
        local name, n = M.mod_parse(r[ak])
        same_if_fits(s(170), labelW)
        width(s(170))
        local chosen = combo('##gsq-mod' .. slot, name, M.MOD_ORDER, function(v) return v and M.MODS[v][3] or '(choose)' end,
            function(v) return M.MODS[v or ''] and string.format('%s left on the target (%d-%d).', M.MODS[v][3], M.MODS[v][1], M.MODS[v][2]) end)
        local typed = num_group('##gsq-modn' .. slot, nil, tostring(n or 2), 2, nil, labelW,
            'True while the target has fewer than this many left (Utsusemi shadows or Blink images). '
            .. 'E.g. Utsusemi shadows below 2: cast Utsusemi again before the last shadow is gone.')
        r[ak] = string.format('%s.%s', chosen or 'UTSUSEMI', typed ~= nil and typed ~= '' and typed or '2')
        local why = M.mod_problem(r[ak])
        if why then
            same()
            colored(M.theme.bad, '(' .. why .. ')')
        end
    elseif spec and spec.kind == 'b' then
        M.job_ticks(r, slot, ak, labelW) -- (0.4.74) MAIN_JOB_IN / SUB_JOB_IN
    elseif spec and spec.kind == 'y' then
        -- (F1, server version 11) ENEMY_FAMILY: one monster family; a saved name outside the list stays
        local names = {}
        for _, n in ipairs(M.FAMILY_ORDER) do names[#names + 1] = n end
        local inList = false
        for _, n in ipairs(names) do inList = inList or n == r[ak] end
        if r[ak] and not inList then names[#names + 1] = r[ak] end
        local famW = math.max(s(150), text_w('Adamantoise') + s(34))   -- (0.3.9) the longest name in the list, and the arrow
        same_if_fits(famW, labelW)
        width(famW)
        r[ak] = combo('##gsq-fam' .. slot, r[ak], names, function(v) return v and M.pretty(v) or '(choose)' end) or r[ak]
        tooltip('The enemy the squad mate fights is this kind of monster. Works with any target: Self, Party, Enemy ...')
    elseif spec and spec.kind == 'o' then
        -- (2026-11-29, catm "jmfso") ENEMY_ECOSYSTEM: one ecosystem; a saved name outside the list stays
        local names = {}
        for _, n in ipairs(M.ECOSYSTEM_ORDER) do names[#names + 1] = n end
        local inList = false
        for _, n in ipairs(names) do inList = inList or n == r[ak] end
        if r[ak] and not inList then names[#names + 1] = r[ak] end
        local ecoW = math.max(s(150), text_w('Archaic Machine') + s(34))
        same_if_fits(ecoW, labelW)
        width(ecoW)
        r[ak] = combo('##gsq-eco' .. slot, r[ak], names, function(v) return v and M.pretty(v) or '(choose)' end) or r[ak]
        tooltip('The enemy the squad mate fights is of this ecosystem (Undead, Arcana, Aquan ...): e.g. Undead -> Banish, '
            .. 'Aquan -> Barthundra. Works with any target: Self, Party, Enemy ...')
    elseif spec and spec.kind == 'i' then
        -- (0.4.13, 2026-12-03, catm "jmfsoh") IMMUNE_TO / NOT_IMMUNE_TO: one immunity
        local names = {}
        for _, n in ipairs(M.IMMUNITIES) do names[#names + 1] = n end
        local immW = math.max(s(150), text_w(M.IMMUNITY_LABEL.LIGHT_SLEEP) + s(34))
        same_if_fits(immW, labelW)
        width(immW)
        r[ak] = combo('##gsq-imm' .. slot, r[ak], names, function(v) return v and (M.IMMUNITY_LABEL[v] or M.pretty(v)) or '(choose)' end) or r[ak]
        tooltip('The effect the monster is (or is not) immune to. Use the subject Its enemy: "Its enemy: is not immune to '
            .. 'Slow -> Slow".')
    elseif spec and spec.kind == 'w' then
        -- (0.4.40, server capability hatename1) a monster's name or a move's: type a part of it, pick it in the list beside
        local which = cond == 'ENEMY_MOVE' and 'moves' or 'monsters'
        S.nameTyped = S.nameTyped or {}
        local typed = S.nameTyped[slot]
        -- what was typed stays as typed ("goblin " while on the way to "goblin thug") as long as it is this rule's name
        local shown = typed and typed.plain == (r[ak] or '') and typed.text or (r[ak] and M.pretty(r[ak]) or '')
        same_if_fits(s(190), labelW)
        width(s(190))
        local text = text_field('##gsq-name' .. slot, shown, M.ENEMY_NAME_MAX + 8)
        tooltip(which == 'moves' and 'The move, as the game writes it ("readies ..."). Type a part of it, then pick it in the list.'
            or 'The monster\'s name, as you see it. Type a part of it, then pick it in the list.')
        if text ~= shown then
            local plain = M.plain_name(text)
            S.nameTyped[slot] = { text = text, plain = plain }
            r[ak] = plain ~= '' and plain or nil
        end

        local found, total = M.name_matches(which, r[ak] or '')
        local _, set = M.enemy_names(which)
        local known = r[ak] ~= nil and set[r[ak]] == true
        if total > 0 and not (known and total == 1) then
            same_if_fits(s(170), labelW)
            width(s(170))
            local picked = combo('##gsq-names' .. slot, nil, found, function(v)
                return v and M.pretty(v) or (total == 1 and '1 name' or string.format('%d names', total))
            end)
            tooltip(total > #found and string.format('The first %d of %d names. Type more of the name to see fewer.', #found, total)
                or 'The names with that text. Pick one.')
            if picked ~= nil then
                S.nameTyped[slot] = nil
                r[ak] = picked
            end
        end

        local why = M.count_problem('w', r[ak], cond)
        if why then
            same()
            colored(M.theme.bad, '(' .. why .. ')')
        elseif not known and next(set) ~= nil then
            same()
            colored(M.theme.gold, '(not a known name)')
            tooltip('No ' .. (which == 'moves' and 'move' or 'monster') .. ' in the game\'s data has exactly this name. The rule can be saved, but is '
                .. 'probably never true: pick a name in the list.')
        end
    elseif spec and spec.kind == 'k' and cond == 'UNDER_TWO_HOUR' then
        -- (0.4.30, the owner 2026-12-10) UNDER_TWO_HOUR: Any, or one 2-hour
        local names = {}
        for _, n in ipairs(M.TWO_HOURS) do names[#names + 1] = n end
        local twoW = math.max(s(150), text_w('Eagle Eye Shot') + s(34))
        same_if_fits(twoW, labelW)
        width(twoW)
        if r[ak] == nil or r[ak] == '' then r[ak] = 'ANY' end
        r[ak] = combo('##gsq-2hr' .. slot, r[ak], names, function(v) return M.two_hour_label(v) end) or r[ak]
        tooltip('Which 2-hour: Any (each of them), or one, like Chainspell. "Its enemy: is under Chainspell -> Stun".')
    elseif spec and spec.kind == 'k' then
        -- (0.4.30, 2026-12-10, Discord arioch) WEAK_TO / RESISTS_TO: one damage type
        local names = {}
        for _, n in ipairs(M.DMG_TYPES) do names[#names + 1] = n end
        local dmgW = math.max(s(130), text_w('Hand-to-hand') + s(34))
        same_if_fits(dmgW, labelW)
        width(dmgW)
        r[ak] = combo('##gsq-dmg' .. slot, r[ak], names, function(v) return v and M.dmg_type_label(v) or '(choose)' end) or r[ak]
        tooltip('The damage type: slashing (swords, axes ...), piercing (daggers, polearms, arrows), blunt (clubs, staves), '
            .. 'hand-to-hand, magic, or an element. From the monster family\'s data; with none, both "weak to" and "resists" '
            .. 'are false.')
    elseif spec and (spec.kind == 'p' or spec.kind == 'q') then
        -- (F2, server version 11) PARTY_COUNT / ENEMY_COUNT: comparison, number, and the filter
        local cmp, n, a, b
        if spec.kind == 'p' then
            cmp, n, a = M.pcount_parse(r[ak])
        else
            cmp, n, a, b = M.ecount_parse(r[ak])
        end

        -- (0.3.9) each part a group that wraps whole, to the value column: the comparison with its count, then (Party
        -- members) the filter, or (Enemies) "above HP %" with its field and "within" with its field and "yalms". Every field
        -- is as wide as its largest value needs (count 2 digits, HP 2, reach 2) with its - / + buttons.
        local cmpW = math.max(s(96), text_w('fewer than') + s(34))
        same_if_fits(cmpW + s(6) + M.int_field_w(2), labelW)
        width(cmpW)
        cmp = combo('##gsq-cmp' .. slot, cmp or 'AT_LEAST', M.COUNT_CMPS, function(v) return M.COUNT_CMP_LABEL[v or ''] or '?' end) or 'AT_LEAST'
        same(s(6))
        width(M.int_field_w(2))
        local typed = tonumber(int_input('##gsq-cnt' .. slot, tostring(n or 2))) or n or 2
        tooltip(spec.kind == 'p' and string.format('How many members (0-%d).', M.PARTY_COUNT_MAX) or string.format('How many monsters (0-%d).', M.ENEMY_COUNT_MAX))
        if spec.kind == 'p' then
            local statusW = math.max(s(130), text_w('with Petrification') + s(34))
            same_if_fits(statusW, labelW)
            width(statusW)
            -- (2026-11-29, server word "pchp") "below HP %": members under an HP % (a Curaga for 3 hurt members)
            local hpNow = a and tonumber(string.match(a, '^' .. M.PCOUNT_HP .. '(%d+)$')) or nil
            local statuses = {}
            for _, v in ipairs(M.PCOUNT_STATUS) do statuses[#statuses + 1] = v end
            if M.cap('pchp') or hpNow ~= nil then
                table.insert(statuses, 2, M.PCOUNT_HP)
            end

            local status = combo('##gsq-pst' .. slot, hpNow ~= nil and M.PCOUNT_HP or (a or ''), statuses, function(v)
                return (v == nil or v == '') and 'any member' or (v == M.PCOUNT_HP and 'below HP %')
                    or (v == 'ASLEEP' and 'asleep' or ('with ' .. M.pretty(v)))
            end)
            tooltip('Counted: living party members within 20 yalms of this mate, the mate included. "asleep" = Sleep, Sleep II or '
                .. 'Lullaby. "below HP %" = members under the HP % you set (e.g. at least 3 below 75% -> Curaga).')
            if status == M.PCOUNT_HP then
                local hp = tonumber(num_group('##gsq-php' .. slot, 'below', tostring(hpNow or 75), 2, '% HP', labelW,
                    'Only members below this HP % count (1-99).')) or hpNow or 75
                status = M.PCOUNT_HP .. tostring(math.floor(hp))
            end

            r[ak] = string.format('%s.%d%s', cmp, typed, (status and status ~= '') and ('.' .. status) or '')
        else
            local hp = tonumber(num_group('##gsq-ehp' .. slot, 'above HP %', tostring(a or 0), 2, nil, labelW,
                'Only monsters above this HP % count (0: any HP).')) or a or 0
            local radius = tonumber(num_group('##gsq-erad' .. slot, 'within', tostring(b or 10), 2, 'yalms', labelW,
                'Counted: monsters fighting the party (their target is one of you, or they have enmity on one of you) within '
                .. 'this many yalms of the mate\'s enemy, the enemy included (1-30). Monsters only standing nearby are not counted.')) or b or 10
            r[ak] = string.format('%s.%d.%d.%d', cmp, typed, hp, radius)
        end

        local why = M.count_problem(spec.kind, r[ak])
        if why then
            same()
            colored(M.theme.bad, '(' .. why .. ')')
        end
    end

    if M.ENEMY_CONDS[cond] and r.target ~= 'TARGET' and r[ok] ~= 'ENEMY' then
        same_if_fits(s(180), labelW)
        colored(M.theme.bad, '(needs the target Enemy)')
    end
end

-- A readable tooltip for a spell or job ability choice: its level, and whether it comes from the sub job
local function choice_tip(e, mate)
    if e == nil then
        return nil
    end

    local who = mate and mate.name or 'The mate'
    if e.sub then
        return string.format('%s: from the sub job%s, level %d.', M.pretty(e.name), mate and mate.sub and (' (' .. mate.sub .. ')') or '',
            e.level or 0)
    end

    return string.format('%s: %s level %d.%s', M.pretty(e.name), mate and mate.job or 'main job', e.level or 0,
        e.confirmed == false and (' Not confirmed for ' .. who .. ' (not learned yet, or blue magic).') or '')
end
M.choice_tip = choice_tip

-- The Specific Spell choices for a mate, one alphabetical list without duplicates, names only (levels in the tooltip).
-- Version 4 server (catm): exactly the spells the server says the mate has (its main and sub job at their levels, the
-- same rules a call uses), Trust spells left out once more. Older server (cat): the job's spells without Trust spells,
-- main-job ones up to the mate's level; the sub job's level is not known then, so its spells are kept up to the main
-- level and the server decides. Returns { { name, level, sub, label } ... }.
function M.spell_choices(cat, mate)
    local out, seen = {}, {}
    local exact = cat and cat.perMate == true
    local maxLevel = (not exact) and mate and tonumber(mate.level) or nil
    for _, sp in ipairs(cat and cat.spells or {}) do
        local name = sp.name
        if name and not (M.TRUSTS and M.TRUSTS[name]) and (maxLevel == nil or (sp.level or 0) <= maxLevel) then
            local prev = seen[name]
            if prev == nil or (prev.sub and not sp.sub) then
                local entry = { name = name, level = sp.level or 0, sub = sp.sub == true, label = M.pretty(name) }
                if prev then
                    for i, e in ipairs(out) do
                        if e == prev then
                            out[i] = entry
                        end
                    end
                else
                    out[#out + 1] = entry
                end

                seen[name] = entry
            end
        end
    end

    table.sort(out, function(a, b)
        if a.label ~= b.label then
            return a.label < b.label
        end

        return a.name < b.name
    end)
    return out
end

-- The Job Ability choices: version 4 (catm) = exactly the abilities the server's U13 rules allow the mate; older
-- servers = the job's list as it comes. Names only, one alphabetical list.
function M.ja_choices(cat, mate)
    local out, seen = {}, {}
    for _, ja in ipairs(cat and cat.jas or {}) do
        if ja.name and not seen[ja.name] then
            seen[ja.name] = true
            out[#out + 1] = { name = ja.name, level = ja.level or 0, sub = ja.sub == true, label = M.pretty(ja.name) }
        end
    end

    table.sort(out, function(a, b) return a.label < b.label end)
    return out
end

local function in_list(list, name)
    for _, e in ipairs(list) do
        if e.name == name then
            return e
        end
    end

    return nil
end

-- ---------------------------------------------------------------- (0.3.1) job-aware choices: presentation only
-- What the Action and Status pickers offer. Nothing here changes a rule, what is sent, or what the server accepts: the
-- server checks every name on Save and the game decides what a mate casts. A saved name a list leaves out stays
-- selected and unchanged, with a note. Each entry has a state:
--   now          the mate has it now (the server's per-mate catalog, catm)
--   unconfirmed  its jobs and levels allow it, the server cannot confirm it (a scroll not learned, blue magic)
--   later        its main job learns it by level 75, or its sub job by the sub job's cap: prepared now, works then
--   beyond       only its sub job learns it, above what the sub job reaches (shown with Show all)
--   other        no spell of the mate's jobs (families; shown with Show all, marked "(not RDM)")
--   unknown      the job data is not here (an old server, or the list is loading or failed): shown as before
M.PLAN_LEVEL = 75
M.CUSTOM_EFFECT = '__custom__'

-- (performance) the lists below are kept until what they are made from changes: see cached_view further down
local VIEW_CACHE = {}

function M.clear_view_cache()
    VIEW_CACHE = {}
end

-- gambits_data.lua: spells[NAME] = { FAMILY or false, e = effect, q = 'x'/'b' }, effects[NAME] = id, jaEffects[NAME]
function M.set_data(d)
    M.clear_view_cache()
    M.DATA = type(d) == 'table' and type(d.spells) == 'table' and type(d.effects) == 'table' and d or nil
    M.FAMILY_SPELLS = {}
    for name, row in pairs(M.DATA and M.DATA.spells or {}) do
        local fam = type(row) == 'table' and row[1] or nil
        if fam then
            M.FAMILY_SPELLS[fam] = M.FAMILY_SPELLS[fam] or {}
            table.insert(M.FAMILY_SPELLS[fam], name)
        end
    end

    for _, list in pairs(M.FAMILY_SPELLS) do
        table.sort(list)
    end
end

-- The sub job level a mate's sub job reaches at main level 75: half (37), unless the mate's current levels show this
-- server gives more (map.SUBJOB_RATIO: two thirds = 50, the main level = 75). No sub job: 0.
function M.sub_cap(m)
    if m == nil or m.sub == nil then
        return 0
    end

    local main, sl = tonumber(m.level) or 0, tonumber(m.subLevel)
    if sl and main > 1 then
        if sl >= main then
            return M.PLAN_LEVEL
        elseif sl > math.floor(main / 2) then
            return math.floor(M.PLAN_LEVEL * 2 / 3)
        end
    end

    return math.floor(M.PLAN_LEVEL / 2)
end

function M.plan_key(m)
    return m and ((m.job or '?') .. '/' .. (m.sub or '-')) or nil
end

-- The planning list for a mate's jobs: the server's own job catalog (cat <job> <sub>: that job's spells and abilities
-- up to level 75, by the server's content settings). With an older server the editor's catalog already is that list.
function M.plan_for(cat, m)
    if cat and cat.perMate == false then
        return cat
    end

    local p = S.plan
    if m and p and p.key == M.plan_key(m) then
        return p.cat
    end

    return nil
end

-- 'ready', 'loading', 'failed' or nil (not asked yet / not possible)
function M.plan_state(cat, m)
    if M.plan_for(cat, m) then
        return 'ready'
    end

    local p = S.plan
    if m and p and p.key == M.plan_key(m) then
        return p.loading and 'loading' or (p.error and 'failed') or nil
    end

    return nil
end

-- asks the server for the planning list once per job / sub job (only when nothing else is waiting)
function M.ensure_plan(m)
    if m == nil or not (S.server and (S.server.version or 0) >= 4) or M.busy() then
        return
    end

    local key = M.plan_key(m)
    if S.plan and S.plan.key == key then
        return
    end

    -- (0.4.58j, plans path) the planning list of a job / sub job read before is used again (it was asked again at every change
    -- of member: one long answer each time); Refresh forgets them
    S.planCache = S.planCache or {}
    if M.plan_path() and S.planCache[key] then
        S.plan = S.planCache[key]
        return
    end

    S.plan = { key = key, loading = true }
    read_request({ 'cat', m.job, m.sub }, function(items, endFields)
        local cat, why = M.parse_catalog(items, endFields)
        if cat then
            S.planCache = S.planCache or {}
            S.planCache[key] = { key = key, cat = cat }
        end

        if S.plan and S.plan.key == key then
            S.plan = cat and { key = key, cat = cat } or { key = key, error = why }
        end

        return true -- (a planning list that cannot be read only means: nothing is filtered)
    end, function(why)
        if S.plan and S.plan.key == key then
            S.plan = { key = key, error = why }
        end
    end, 'cat')
end

-- false for a spell never in a squad mate's spell list (gambits_data q = 'x': Trust, Summoning, Geomancy, a monster's
-- version), and for blue magic unless the mate is a Blue Mage (the same rules as gambits_squad.lua G.mateSpells)
local function squad_spell(name, mate)
    local row = M.DATA and M.DATA.spells[name]
    if row == nil then
        return true
    elseif row.q == 'x' then
        return false
    elseif row.q == 'b' then
        return mate ~= nil and (mate.job == 'BLU' or mate.sub == 'BLU')
    end

    return true
end

-- (job abilities also: merit = its job and level allow it, the owner's merit is needed; mainonly = from the sub job, a
-- two-hour or main-job-only ability, never usable there)
local STATE_RANK = { now = 1, unconfirmed = 2, unknown = 2, later = 3, merit = 3, beyond = 4, mainonly = 4, other = 5, missing = 5 }

function M.view_label(e, mate)
    local name = M.pretty(e.name)
    if e.state == 'unconfirmed' then
        return name .. '  (not confirmed)'
    elseif e.state == 'later' then
        return string.format('%s  (%sLv %d)', name, e.sub and 'sub ' or '', e.level or 0)
    elseif e.state == 'merit' then
        return string.format('%s  (%sLv %d, merit)', name, e.sub and 'sub ' or '', e.level or 0)
    elseif e.state == 'mainonly' then
        return string.format('%s  (sub, %s)', name, e.twoHour and 'two-hour: main job only' or 'main job only')
    elseif e.state == 'beyond' and not e.sub then
        return string.format('%s  (Lv %d, above %d)', name, e.level or 0, M.PLAN_LEVEL)
    elseif e.state == 'beyond' then
        return string.format('%s  (sub Lv %d, above the sub job cap)', name, e.level or 0)
    elseif e.state == 'other' then
        return string.format('%s  (%snot %s)', name, e.job and (e.job .. ', ') or '', mate and mate.job or 'this job')
    elseif e.state == 'missing' then
        return name .. '  (not on this server)'
    end

    return name
end

local function view_sort(list)
    table.sort(list, function(a, b)
        local ra, rb = STATE_RANK[a.state] or 9, STATE_RANK[b.state] or 9
        if ra ~= rb then
            return ra < rb
        end

        if ra >= 3 and (a.level or 0) ~= (b.level or 0) then
            return (a.level or 0) < (b.level or 0)
        end

        if a.order and b.order then
            return a.order < b.order
        end

        return a.label < b.label
    end)
    return list
end

-- The Specific Spell choices with planning: what the mate has now, then what its jobs learn later (to level 75; the
-- sub job to its cap), marked by level. showAll adds the sub job's spells above its cap. Returns entries
-- { name, label, level, sub, state }.
function M.spell_view(cat, mate, showAll, plan)
    plan = plan or M.plan_for(cat, mate)
    local out, seen = {}, {}
    local exact = cat and cat.perMate == true
    for _, e in ipairs(M.spell_choices(cat, mate)) do
        seen[e.name] = true
        out[#out + 1] = { name = e.name, level = e.level, sub = e.sub, state = 'now' }
    end

    for _, u in ipairs(exact and cat.unconfirmed or {}) do
        if u.name and not seen[u.name] and not (M.TRUSTS and M.TRUSTS[u.name]) then
            seen[u.name] = true
            out[#out + 1] = { name = u.name, level = u.level, sub = u.sub, state = 'unconfirmed' }
        end
    end

    local cap = M.sub_cap(mate)
    for _, sp in ipairs(plan and plan.spells or {}) do
        local n = sp.name
        if n and not seen[n] and not (M.TRUSTS and M.TRUSTS[n]) and squad_spell(n, mate) and not (sp.sub and mate and mate.sub == nil) then
            seen[n] = true
            out[#out + 1] = { name = n, level = sp.level or 0, sub = sp.sub == true,
                              state = (sp.sub and (sp.level or 0) > cap) and 'beyond' or 'later' }
        end
    end

    local shown = {}
    for _, e in ipairs(out) do
        if showAll or e.state ~= 'beyond' then
            e.label = M.view_label(e, mate)
            shown[#shown + 1] = e
        end
    end

    return view_sort(shown)
end

-- The Best of Family choices: the server's family list (complete with showAll), each with the state of its best spell
-- for this mate. Without the job data (or while it loads) the list is the server's, unmarked (state 'unknown').
-- Entries { name, label, state, level, sub, members = { spell entries }, order }.
function M.family_view(cat, mate, showAll, plan)
    plan = plan or M.plan_for(cat, mate)
    local filter = M.DATA ~= nil and plan ~= nil
    local byName = {}
    if filter then
        for _, e in ipairs(M.spell_view(cat, mate, true, plan)) do
            byName[e.name] = e
        end
    end

    local out = {}
    for i, fam in ipairs(cat and cat.families or {}) do
        local e = { name = fam, order = i, members = {}, state = 'unknown' }
        if filter then
            local best
            for _, sp in ipairs(M.FAMILY_SPELLS[fam] or {}) do
                local s = byName[sp]
                if s then
                    e.members[#e.members + 1] = s
                    if best == nil or STATE_RANK[s.state] < STATE_RANK[best.state]
                        or (STATE_RANK[s.state] == STATE_RANK[best.state] and (s.level or 0) < (best.level or 0)) then
                        best = s
                    end
                end
            end

            table.sort(e.members, function(a, b)
                if (a.level or 0) ~= (b.level or 0) then
                    return (a.level or 0) < (b.level or 0)
                end

                return a.name < b.name
            end)
            e.state = best and best.state or 'other'
            e.level, e.sub = best and best.level, best and best.sub
        end

        if showAll or (e.state ~= 'beyond' and e.state ~= 'other') then
            e.label = M.view_label(e, mate)
            out[#out + 1] = e
        end
    end

    return view_sort(out)
end

-- (0.3.1) one job ability's job, level and sub job / merit restrictions: gambits_data jas (made from the server's
-- squad_ja_jobs_data.lua, the table the U13 rules use). {} when the data is not here (then only level 0 = two-hour is
-- known, as the server's own rule says).
function M.ja_info(name)
    local row = M.DATA and type(M.DATA.jas) == 'table' and M.DATA.jas[name or ''] or nil
    if type(row) ~= 'table' then
        return {}
    end

    return { job = row[1], level = row[2], twoHour = row.sp == true or row[2] == 0, mainOnly = row.main == true,
             merit = row.merit == true }
end

-- The Job Ability choices with planning, by the same rules as the spells: what the mate may use now (the server's
-- per-mate catalog, catm: the U13 rules), then what its jobs learn later (the server's job catalog, cat <job> <sub>), the
-- sub job to its cap. Merit abilities the owner has not unlocked are marked "merit". showAll adds the sub job's two-hour
-- and main-job-only abilities, the sub job's abilities above its cap and abilities above level 75. Runtime limits
-- (recast, status, pets, ...) are never part of this list: the server checks them in combat.
-- Older servers (no per-mate catalog): the job catalog with the mate's main level, the sub job up to the main level (its
-- own level is not known then; the server decides). No mate, or no catalog: the server's list as it is (state 'now').
-- Returns entries { name, label, level, sub, state, twoHour, merit, job }.
function M.ja_view(cat, mate, showAll, plan)
    plan = plan or M.plan_for(cat, mate)
    local out, seen = {}, {}
    local exact = cat and cat.perMate == true
    if exact or mate == nil or plan == nil then
        for _, e in ipairs(M.ja_choices(cat, mate)) do
            seen[e.name] = true
            local info = M.ja_info(e.name)
            out[#out + 1] = { name = e.name, level = e.level, sub = e.sub, state = 'now', merit = info.merit, job = info.job }
        end
    end

    local cap, level = M.sub_cap(mate), mate and tonumber(mate.level) or 0
    for _, ja in ipairs((mate and plan and plan.jas) or {}) do
        local n = ja.name
        if n and not seen[n] and not (ja.sub and mate.sub == nil) then
            seen[n] = true
            local info = M.ja_info(n)
            local lv = ja.level or 0
            local twoHour = info.twoHour == true or lv == 0
            local state
            if ja.sub then
                if twoHour or info.mainOnly then
                    state = 'mainonly'
                elseif lv > cap then
                    state = 'beyond'
                elseif info.merit then
                    state = 'merit'
                elseif lv <= (exact and (tonumber(mate.subLevel) or 0) or level) then
                    state = exact and 'unconfirmed' or 'now'
                else
                    state = 'later'
                end
            elseif lv > M.PLAN_LEVEL then
                state = 'beyond'
            elseif info.merit then
                state = 'merit'
            elseif lv <= level then
                state = exact and 'unconfirmed' or 'now'
            else
                state = 'later'
            end

            out[#out + 1] = { name = n, level = lv, sub = ja.sub == true, state = state, twoHour = twoHour, merit = info.merit,
                              job = info.job }
        end
    end

    local shown = {}
    for _, e in ipairs(out) do
        if showAll or (e.state ~= 'beyond' and e.state ~= 'mainonly') then
            e.label = M.view_label(e, mate)
            shown[#shown + 1] = e
        end
    end

    return view_sort(shown)
end

-- A saved job ability the view leaves out, so it stays selected and marked: its own entry from the complete view (a
-- hidden sub job / above-cap one), else "other" (not an ability of the mate's jobs, with its job when the data has it).
function M.ja_saved_entry(name, cat, mate, plan)
    if name == nil then
        return nil
    end

    plan = plan or M.plan_for(cat, mate)
    for _, e in ipairs(M.ja_view(cat, mate, true, plan)) do
        if e.name == name then
            return e
        end
    end

    local info = M.ja_info(name)
    local e = { name = name, level = info.level, state = 'other', job = info.job, merit = info.merit }
    if mate == nil or plan == nil then
        e.state = 'unknown' -- (nothing can be said without the job list)
    elseif info.job and (info.job == mate.job or info.job == mate.sub) then
        e.state = 'missing' -- (one of its jobs, but not in the server's list: its expansion switched off, or not loaded)
    end

    e.label = (e.state == 'other' or e.state == 'missing') and M.view_label(e, mate) or M.pretty(name)
    return e
end

-- the tooltip of a job ability entry: its job and level, and why it is (not yet) usable - job, level and merit only;
-- recast and status are decided in combat (plain text: drawn with tooltip(), never as a format)
function M.ja_tip(e, mate)
    if e == nil then
        return nil
    end

    local who = mate and mate.name or 'The mate'
    local job = mate and mate.job or 'its job'
    local sub = mate and mate.sub or 'sub job'
    local name = M.pretty(e.name)
    local lines = {}
    if e.state == 'other' then
        lines[1] = e.job and string.format('%s: a %s job ability (level %d), not one of %s\'s jobs (%s%s).', name, e.job,
            e.level or 0, who, job, mate and mate.sub and ('/' .. sub) or '')
            or string.format('%s: not a job ability of %s\'s jobs on this server.', name, who)
        lines[2] = 'A rule with it never fires for ' .. who .. '. It is kept as saved.'
        return table.concat(lines, '\n')
    elseif e.state == 'missing' then
        return string.format('%s: a %s job ability, but not in this server\'s ability list (its expansion switched off?). A '
            .. 'rule with it does not fire now. It is kept as saved.', name, e.job or job)
    elseif e.state == 'unknown' then
        return M.choice_tip(e, mate)
    end

    lines[1] = name .. (e.sub and string.format(': from the sub job (%s), level %d.', sub, e.level or 0)
        or string.format(': %s level %d.', job, e.level or 0))
    if e.state == 'now' then
        lines[2] = string.format('%s can use it by job and level now.', who)
    elseif e.state == 'unconfirmed' then
        lines[2] = string.format('%s\'s job and level allow it, but the server does not offer it now (its ability rules). The '
            .. 'server decides when %s is called.', who, who)
    elseif e.state == 'later' then
        lines[2] = string.format('Learned later (%s level %d). You can prepare it now: the rule starts working then.',
            e.sub and ('sub job ' .. sub) or job, e.level or 0)
    elseif e.state == 'merit' then
        lines[2] = 'A merit ability: it works only once the squad\'s owner (you) has unlocked its merit'
            .. ((e.level or 0) > (mate and tonumber(e.sub and mate.subLevel or mate.level) or 0)
                and string.format(', and from %slevel %d.', e.sub and 'sub job ' or '', e.level or 0) or '.')
    elseif e.state == 'mainonly' then
        lines[2] = string.format('%s only works as the main job, never from the sub job (%s): a rule with it never fires for %s.',
            e.twoHour and 'A two-hour ability' or 'It', sub, who)
    elseif e.state == 'beyond' and e.sub then
        lines[2] = string.format('Above what a sub job reaches (%s up to level %d), so it may never be usable.', sub, M.sub_cap(mate))
    elseif e.state == 'beyond' then
        lines[2] = string.format('Learned above level %d, so it may never be usable.', M.PLAN_LEVEL)
    end

    if e.merit and e.state == 'now' then
        lines[#lines + 1] = 'A merit ability (its merit is unlocked).'
    end

    lines[#lines + 1] = 'Recast, status and other conditions are checked in combat, not in this list.'
    return table.concat(lines, '\n')
end

-- the state of one saved name in the views (nil: not in the server's list at all)
local function view_entry(list, name)
    for _, e in ipairs(list) do
        if e.name == name then
            return e
        end
    end

    return nil
end

-- true / false: whether the server's status effect table has this name; nil: the data is not here (nothing is checked)
function M.effect_known(name)
    if not (M.DATA and M.DATA.effects) or name == nil then
        return nil
    end

    return M.DATA.effects[name] ~= nil
end

-- (0.4.6, Discord Jaymz) everyday names for effects whose server name players do not say. Shown after the name ("Copy
-- Image (Utsusemi shadows)"), searched by the All effects field, and a typed everyday name is that effect.
M.EFFECT_ALIASES = {
    COPY_IMAGE = 'Utsusemi shadows', BLINK = 'Blink images', SLEEP_I = 'Sleep, Lullaby', SLEEP_II = 'Sleep II, Repose',
    CURSE_I = 'Curse', CURSE_II = 'Zombie', PETRIFICATION = 'Petrify', BLINDNESS = 'Blind', PARALYSIS = 'Paralyze',
    WEIGHT = 'Gravity', CHARM_I = 'Charm', ENCUMBRANCE_I = 'Encumbrance', KO = 'Dead', ELEGY = 'Slow (Elegy)',
    REQUIEM = 'Damage over time (Requiem)', FLASH = 'Accuracy down (Flash)', DOUBLE_UP_CHANCE = 'Double-Up possible',
}
M.EFFECT_ALIAS_ID = { UTSUSEMI = 'COPY_IMAGE', SHADOWS = 'COPY_IMAGE', UTSUSEMI_SHADOWS = 'COPY_IMAGE', SLEEP = 'SLEEP_I',
                      LULLABY = 'SLEEP_I', CURSE = 'CURSE_I', PETRIFY = 'PETRIFICATION', BLIND = 'BLINDNESS',
                      PARALYZE = 'PARALYSIS', GRAVITY = 'WEIGHT', CHARM = 'CHARM_I', ENCUMBRANCE = 'ENCUMBRANCE_I' }

function M.effect_label(name)
    local alias = name and M.EFFECT_ALIASES[name]
    return M.pretty(name) .. (alias and ('  (' .. alias .. ')') or '')
end

-- a typed name -> the effect id: an everyday name first (when the server has that effect), else the name itself
function M.effect_from_text(text)
    local id = M.effect_id(text)
    local alias = M.EFFECT_ALIAS_ID[id]
    if alias ~= nil and M.effect_known(id) ~= true and M.effect_known(alias) ~= false then
        return alias
    end

    return id
end

-- (0.4.8) a search the All effects list uses: 2 letters or more
function M.search_ready(search)
    return #(tostring(search or ''):gsub('[%s_]+', '')) >= 2
end

-- (0.4.8) effects of content after the game's era (Abyssea, Atma, Voidwatch ...): never on a squad mate here, left out
M.LATE_EFFECT_PATTERNS = { '^ABYSSEA', '^ATMA', 'VORSEAL', 'VOIDWATCH', 'VISITANT', '^GEO_', '^COLURE', '^INDI_', 'ELVORSEAL',
                           '^IONIS', '^RAPTURE', 'BATTLEFIELD_DEBUFF' }
-- (0.4.71) the Geomancer's and the Scholar's own effects are listed on a server that knows the optional jobs' rules
M.OPTIONAL_JOB_EFFECT_PATTERNS = { '^GEO_', '^COLURE', '^INDI_', '^RAPTURE' }
function M.late_effect(name)
    if M.cap ~= nil and M.cap('rune1') then
        for _, p in ipairs(M.OPTIONAL_JOB_EFFECT_PATTERNS) do
            if string.find(name, p) then
                return false
            end
        end
    end

    for _, p in ipairs(M.LATE_EFFECT_PATTERNS) do
        if string.find(name, p) then
            return true
        end
    end

    return false
end

-- every effect the server has (gambits_data effects) except the late ones, by shown name; with a search: those whose name or
-- everyday name holds it (case and _ / spaces do not matter). The sorted list is made once.
function M.all_effects(search)
    if not (M.DATA and M.DATA.effects) then
        return {}
    end

    if M.allEffectsFor ~= M.DATA.effects then
        local list = {}
        for name in pairs(M.DATA.effects) do
            if type(name) == 'string' and not M.late_effect(name) then
                list[#list + 1] = name
            end
        end

        table.sort(list, function(a, b) return M.pretty(a) < M.pretty(b) end)
        M.allEffects, M.allEffectsFor = list, M.DATA.effects
    end

    local q = string.lower(tostring(search or '')):gsub('[_%s]+', ' '):gsub('^ +', ''):gsub(' +$', '')
    if q == '' then
        return M.allEffects
    end

    local out = {}
    for _, name in ipairs(M.allEffects) do
        if M.effect_matches(name, q) then
            out[#out + 1] = name
        end
    end

    return out
end

-- (0.4.10) does an effect's name or everyday name hold the search (case and _ / spaces do not matter)?
function M.effect_matches(name, search)
    local q = string.lower(tostring(search or '')):gsub('[_%s]+', ' '):gsub('^ +', ''):gsub(' +$', '')
    if q == '' then
        return true
    end

    local hay = string.lower(M.pretty(name) .. ' ' .. (M.EFFECT_ALIASES[name] or '')):gsub('[_%s]+', ' ')
    return string.find(hay, q, 1, true) ~= nil
end

-- The status effects for "Has effect / Missing effect": the effects the mate's jobs give (the server's ability
-- scripts and spell data: gambits_data jaEffects / spells.e) for its abilities and spells now and later, then the
-- common ones. Returns job entries { name, sources = { { from, kind, level, sub, state } } } and common names.
function M.effect_choices(cat, mate, plan)
    plan = plan or M.plan_for(cat, mate)
    local job, byName = {}, {}
    local function add(effect, from, kind, level, sub, state)
        if effect == nil or M.effect_known(effect) ~= true then
            return
        end

        local e = byName[effect]
        if e == nil then
            e = { name = effect, sources = {} }
            byName[effect] = e
            job[#job + 1] = e
        end

        e.sources[#e.sources + 1] = { from = from, kind = kind, level = level or 0, sub = sub == true, state = state }
    end

    if M.DATA then
        local cap, seenJa = M.sub_cap(mate), {}
        for _, pass in ipairs({ { cat and cat.jas or {}, 'now' }, { plan and plan.jas or {}, 'later' } }) do
            for _, ja in ipairs(pass[1]) do
                if ja.name and not seenJa[ja.name] and not (ja.sub and (mate == nil or mate.sub == nil or (ja.level or 0) > cap)) then
                    seenJa[ja.name] = true
                    for _, eff in ipairs(M.DATA.jaEffects and M.DATA.jaEffects[ja.name] or {}) do
                        add(eff, ja.name, 'ja', ja.level, ja.sub, pass[2])
                    end
                end
            end
        end

        -- (0.3.3) the server's spell data gives songs no effect: a song the mate sings gives its song type (M.SONG_TIERS),
        -- so a Bard finds March, Minuet ... in this list (and then chooses one song of it)
        local songType = {}
        for effect, songs in pairs(M.SONG_TIERS) do
            for _, name in ipairs(songs) do
                songType[name] = effect
            end
        end

        for _, sp in ipairs(M.spell_view(cat, mate, false, plan)) do
            local row = M.DATA.spells[sp.name]
            if row and row.e then
                add(row.e, sp.name, 'spell', sp.level, sp.sub, sp.state)
            elseif songType[sp.name] then
                add(songType[sp.name], sp.name, 'spell', sp.level, sp.sub, sp.state)
            end
        end
    end

    table.sort(job, function(a, b) return M.pretty(a.name) < M.pretty(b.name) end)
    local common = {}
    for _, name in ipairs(M.COMMON_EFFECTS) do
        if byName[name] == nil then
            common[#common + 1] = name
        end
    end

    return job, common
end

-- (performance) The editor draws every frame, and the lists above were made again each time: for a rule with a spell
-- and two status conditions that was about 2 ms and 700 KB of garbage per frame. They are now made once and kept until
-- something they are made from changes. A list is the same as long as these are the same:
--   the catalog and the planning list (new tables whenever the server sends them again; their lengths are compared too,
--   in case one is changed in place), the mate's job, sub job and both levels, Show all, the addon data (M.DATA), the
--   Trust spell list (M.TRUSTS) and M.PLAN_LEVEL.
-- One result is kept per list and Show all setting, so another mate, Rule Set job or catalog simply replaces it. The
-- lists are shared between frames: callers read them and never change them. Nothing a rule holds is cached here.
local function list_len(t)
    return type(t) == 'table' and #t or -1
end

local VIEW_FIELDS = 15

local function view_key(k, cat, mate, plan)
    k[1], k[2], k[3], k[4], k[5] = cat or false, plan or false, M.DATA or false, M.TRUSTS or false, M.PLAN_LEVEL or false
    k[6], k[7] = mate and mate.job or false, mate and mate.sub or false
    k[8], k[9] = mate and mate.level or false, mate and mate.subLevel or false
    k[10], k[11], k[12] = list_len(cat and cat.spells), list_len(cat and cat.jas), list_len(cat and cat.families)
    k[13], k[14], k[15] = list_len(cat and cat.unconfirmed), list_len(plan and plan.spells), list_len(plan and plan.jas)
    return k
end

local VIEW_PROBE = {}

-- build(cat, mate, showAll, plan) -> up to two results; kind: a name of its own for each list
local function cached_view(kind, build)
    local slotAll, slotFit = kind .. '+', kind .. '-'
    return function(cat, mate, showAll, plan)
        plan = plan or M.plan_for(cat, mate)
        showAll = showAll and true or false
        local slot = showAll and slotAll or slotFit
        local probe = view_key(VIEW_PROBE, cat, mate, plan)
        local c = VIEW_CACHE[slot]
        if c then
            local same = true
            for i = 1, VIEW_FIELDS do
                if c.key[i] ~= probe[i] then
                    same = false
                    break
                end
            end

            if same then
                return c.a, c.b
            end
        end

        local a, b = build(cat, mate, showAll, plan)
        VIEW_CACHE[slot] = { key = view_key({}, cat, mate, plan), a = a, b = b }
        return a, b
    end
end

M.spell_choices = (function(build)
    local view = cached_view('spell_choices', function(cat, mate) return build(cat, mate) end)
    return function(cat, mate) return view(cat, mate) end
end)(M.spell_choices)
M.ja_choices = (function(build)
    local view = cached_view('ja_choices', function(cat, mate) return build(cat, mate) end)
    return function(cat, mate) return view(cat, mate) end
end)(M.ja_choices)
M.spell_view = cached_view('spell_view', M.spell_view)
M.family_view = cached_view('family_view', M.family_view)
M.ja_view = cached_view('ja_view', M.ja_view)
M.effect_choices = (function(build)
    local view = cached_view('effect_choices', function(cat, mate, _, plan) return build(cat, mate, plan) end)
    return function(cat, mate, plan) return view(cat, mate, false, plan) end
end)(M.effect_choices)

-- tooltips for the entries above (plain text: drawn with tooltip(), never as a format)
function M.entry_tip(kind, e, mate)
    if e == nil then
        return nil
    end

    local who = mate and mate.name or 'The mate'
    local job = mate and mate.job or 'its job'
    local sub = mate and mate.sub or 'sub job'
    if kind == 'ja' then
        return e.state and M.ja_tip(e, mate) or M.choice_tip(e, mate)
    end

    local lines = {}
    if kind == 'family' then
        lines[1] = string.format('Best of %s: the strongest spell of this family %s knows, with enough MP and not on recast.',
            M.pretty(e.name), who)
        if #(e.members or {}) > 0 then
            local parts = {}
            for i, m in ipairs(e.members) do
                if i > 10 then
                    parts[#parts + 1] = '...'
                    break
                end

                parts[#parts + 1] = string.format('%s %s%d', M.pretty(m.name), m.sub and ('(' .. sub .. ') ') or '', m.level or 0)
            end

            lines[#lines + 1] = job .. (mate and mate.sub and ('/' .. sub) or '') .. ': ' .. table.concat(parts, ', ')
        end
    else
        lines[1] = M.pretty(e.name) .. (e.sub and string.format(': from the sub job (%s), level %d.', sub, e.level or 0)
            or string.format(': %s level %d.', job, e.level or 0))
    end

    if e.state == 'now' then
        lines[#lines + 1] = kind == 'family' and ('Usable now.') or nil
    elseif e.state == 'unconfirmed' then
        lines[#lines + 1] = string.format('%s\'s jobs and levels allow it, but it is not confirmed (not learned yet, or blue magic set when called).', who)
    elseif e.state == 'later' then
        lines[#lines + 1] = string.format('Learned later (%s level %d). You can prepare it now: the rule starts working then.',
            e.sub and ('sub job ' .. sub) or job, e.level or 0)
    elseif e.state == 'beyond' then
        lines[#lines + 1] = string.format('Only the sub job (%s) learns it, at sub level %d: above what a sub job reaches, so it may never be usable.',
            sub, e.level or 0)
    elseif e.state == 'other' then
        lines[#lines + 1] = string.format('No %s spell in this family (main or sub job): this rule would never fire for %s.', job, who)
    end

    return table.concat(lines, '\n')
end

function M.effect_tip(name, jobEntry, mate)
    if name == M.CUSTOM_EFFECT then
        return 'Type any status effect name (spaces are fine). A name the server knows is used at once; another one when you '
            .. 'press Enter or leave the field, and it is marked if the server has no such effect.'
    elseif name == nil then
        return nil
    end

    if jobEntry then
        local parts = {}
        for i, src in ipairs(jobEntry.sources) do
            if i > 3 then
                break
            end

            parts[#parts + 1] = string.format('%s %s (%s%s%d)', src.kind == 'ja' and 'ability' or 'spell', M.pretty(src.from),
                src.sub and ((mate and mate.sub or 'sub') .. ' ') or ((mate and mate.job or '') .. ' '), src.state == 'later' and 'from level ' or 'level ', src.level or 0)
        end

        return M.pretty(name) .. ': given by ' .. table.concat(parts, ', ') .. '.'
    end

    return M.pretty(name) .. ': a common status effect.'
end

-- Player pet commands use the equipped Ammo slot. Only squadmates use their own supplies.
function M.pet_supply_note(job, cmd, mate)
    if M.kind_of(mate) ~= 'me' then return nil end
    if job == 'BST' and cmd == 'REWARD' then
        return 'Equip Pet Food in Ammo for Reward. This rule leaves your gear unchanged.'
    elseif job == 'BST' and cmd == 'CALL' then
        return 'Equip a jug in Ammo for Call Beast. This rule leaves your gear unchanged.'
    elseif job == 'PUP' and cmd == 'REPAIR' then
        return 'Equip Automaton Oil in Ammo for Repair. This rule leaves your gear unchanged.'
    end
end

-- Why a saved spell or job ability is not among the mate's choices now (nil when it is): it is kept as it is, never
-- changed; the server decides when the mate is called. (0.3.1) Also for spell families, and with the planning list a
-- spell or family learned later says when it starts working.
function M.action_note(r, cat, mate, plan)
    if r.kind == 'family' and r.name then
        return M.family_note(r, cat, mate, plan)
    end

    if r.name == nil or (r.kind ~= 'spell' and r.kind ~= 'ja') then
        return nil
    end

    local who = mate and mate.name or 'the mate'
    if r.kind == 'ja' then
        local note = M.ja_note(r, cat, mate, plan)
        if note ~= false then
            return note
        end
    end

    local list = r.kind == 'spell' and M.spell_choices(cat, mate) or M.ja_choices(cat, mate)
    local e = in_list(list, r.name)
    if e then
        if e.sub and not (cat and cat.perMate) then
            return string.format('%s uses this with its sub job: the server checks the sub job\'s level.', who:gsub('^%l', string.upper))
        end

        return nil
    end

    if r.kind == 'spell' and M.TRUSTS and M.TRUSTS[r.name] then
        return M.pretty(r.name) .. ' is a Trust spell, not a squad action. It is kept as saved; the server decides.'
    end

    plan = plan or M.plan_for(cat, mate)
    local planned = r.kind == 'spell' and plan and view_entry(M.spell_view(cat, mate, true, plan), r.name)
    if planned and planned.state == 'later' then
        return string.format('%s learns %s at %slevel %d: this rule starts working then. It is kept as saved.', who,
            M.pretty(r.name), planned.sub and 'sub job ' or '', planned.level or 0)
    elseif planned and planned.state == 'beyond' then
        return string.format('Only %s\'s sub job learns %s, at sub level %d, above what a sub job reaches: this rule may never '
            .. 'fire. It is kept as saved.', who, M.pretty(r.name), planned.level or 0)
    end

    for _, u in ipairs(cat and cat.unconfirmed or {}) do
        if r.kind == 'spell' and u.name == r.name then
            return string.format('%s\'s jobs and levels allow %s, but it is not confirmed (not learned yet, or blue magic). '
                .. 'It is kept as saved; the server decides when %s is called.', who, M.pretty(r.name), who)
        end
    end

    return string.format('%s is not in %s\'s %s now (job, level%s). It is kept as saved; the server decides when %s is called.',
        M.pretty(r.name), who, r.kind == 'spell' and 'spell list' or 'job abilities',
        r.kind == 'ja' and ', main job only or merit' or '', who)
end

-- (0.3.1) a saved job ability this mate cannot use (yet), by the job-aware view: when it starts working, or why it never
-- does. nil when it is usable now; false when the view knows nothing about it (no mate or job list: the note of before).
function M.ja_note(r, cat, mate, plan)
    plan = plan or M.plan_for(cat, mate)
    if mate == nil or plan == nil then
        return false
    end

    local e = M.ja_saved_entry(r.name, cat, mate, plan)
    local who, name = mate.name or 'the mate', M.pretty(r.name)
    if e == nil or e.state == 'unknown' then
        return false
    elseif e.state == 'now' then
        if e.sub and not (cat and cat.perMate) then
            return string.format('%s uses this with its sub job: the server checks the sub job\'s level.', (who:gsub('^%l', string.upper)))
        end

        return nil
    elseif e.state == 'later' then
        return string.format('%s learns %s at %slevel %d: this rule starts working then. It is kept as saved.', who, name,
            e.sub and 'sub job ' or '', e.level or 0)
    elseif e.state == 'merit' then
        return string.format('%s is a merit ability: it works once the squad\'s owner has unlocked its merit%s. It is kept as saved.',
            name, (e.level or 0) > (tonumber(e.sub and mate.subLevel or mate.level) or 0)
                and string.format(' and %s reaches %slevel %d', who, e.sub and 'sub job ' or '', e.level or 0) or '')
    elseif e.state == 'mainonly' then
        return string.format('%s %s only as the main job, never from %s\'s sub job: this rule never fires. It is kept as saved.',
            name, e.twoHour and 'is a two-hour ability and works' or 'works', who)
    elseif e.state == 'beyond' and e.sub then
        return string.format('Only %s\'s sub job learns %s, at sub level %d, above what a sub job reaches: this rule may never '
            .. 'fire. It is kept as saved.', who, name, e.level or 0)
    elseif e.state == 'beyond' then
        return string.format('%s learns %s at level %d, above level %d: this rule may never fire. It is kept as saved.', who,
            name, e.level or 0, M.PLAN_LEVEL)
    elseif e.state == 'unconfirmed' then
        return string.format('%s\'s job and level allow %s, but the server does not offer it now. It is kept as saved; the '
            .. 'server decides when %s is called.', who, name, who)
    end

    if e.state == 'missing' then
        return string.format('%s is not in this server\'s ability list for %s now (its expansion switched off?). It is kept as '
            .. 'saved; the server decides when %s is called.', name, e.job or mate.job or 'its job', who)
    elseif e.job then
        return string.format('%s is a %s job ability, not one of %s\'s jobs: this rule never fires for %s. It is kept as saved.',
            name, e.job, who, who)
    end

    return string.format('%s is not a job ability of %s\'s jobs on this server: this rule never fires for %s. It is kept as '
        .. 'saved; the server decides when %s is called.', name, who, who, who)
end

-- (0.3.1) a saved spell family this mate cannot use (yet): when it starts working, or that it never does. nil when it
-- is usable now, or when the job data is not here (nothing is guessed then).
function M.family_note(r, cat, mate, plan)
    local who = mate and mate.name or 'the mate'
    local listed = false
    for _, f in ipairs(cat and cat.families or {}) do
        listed = listed or f == r.name
    end

    if cat and cat.families and #cat.families > 0 and not listed then
        return string.format('Best of %s is not in the server\'s family list now (content switched off?). It is kept as saved; '
            .. 'the server decides when %s is called.', M.pretty(r.name), who)
    end

    plan = plan or M.plan_for(cat, mate)
    if M.DATA == nil or plan == nil then
        return nil
    end

    local e = view_entry(M.family_view(cat, mate, true, plan), r.name)
    if e == nil or e.state == 'now' or e.state == 'unknown' then
        return nil
    elseif e.state == 'unconfirmed' then
        return string.format('%s\'s jobs allow %s spells, but none is confirmed yet (not learned, or blue magic). It is kept as saved.',
            who, M.pretty(r.name))
    elseif e.state == 'later' then
        return string.format('%s learns the first %s spell at %slevel %d: this rule starts working then. It is kept as saved.',
            who, M.pretty(r.name), e.sub and 'sub job ' or '', e.level or 0)
    elseif e.state == 'beyond' then
        return string.format('Only %s\'s sub job has %s spells, from sub level %d, above what a sub job reaches: this rule may '
            .. 'never fire. It is kept as saved.', who, M.pretty(r.name), e.level or 0)
    end

    return string.format('Not a%s %s family: no %s spell for %s or its sub job, so this rule never fires for %s. It is kept as saved.',
        -- ("an RDM", "a WHM": job names are said as letters)
        (mate and mate.job and mate.job:match('^[AEFHILMNORSX]')) and 'n' or '', mate and mate.job or 'job', M.pretty(r.name),
        mate and mate.job or 'its job', who)
end

-- (kept for the earlier callers and tests)
function M.spell_note(r, cat, mate)
    if r.kind ~= 'spell' then
        return nil
    end

    return M.action_note(r, cat, mate)
end

-- (0.4.73, with Copy rule / Paste rule) why the Rule Set's job cannot use a rule's action, as one short line for the rule
-- list and the selected rule, or nil. -> text, refused (true: the server refuses the save, M.check_draft says so first).
-- By the same lists as the action's own note (M.action_note): a job ability or a spell of neither of the mate's jobs, a
-- spell family with no spell for them, an action only another job has (a Blood Pact, a pet command, Sneak + Trick Attack,
-- Rune to fit, Best Threnody). What the job only learns later, or needs a merit for, is not marked: the action's note says
-- that. The mate's lists are for the mate's own job, so a set of another job is only checked for the actions of one job.
function M.rule_job_problem(r, d, cat, mate)
    if r == nil or r.opaque or r.kind == nil then
        return nil
    end

    local job = (d and d.job) or (mate and mate.job)
    if job == nil then
        return nil
    end

    local refused = M.rule_job_refused(r, job)
    if refused then
        return refused, true
    end

    local own = mate ~= nil and mate.job == job
    local line = string.format('%s cannot use this: %s', job, M.JOB_CANNOT)
    -- (a kind the support job can bring is only judged for the mate's own job: another set's support job is not known)
    if M.JOB_KINDS[r.kind] and not M.kind_job_ok(r.kind, job, own and mate.sub or nil) and (own or not M.SUB_JOB_KINDS[r.kind]) then
        return line, false
    end

    local plan = own and cat ~= nil and M.plan_for(cat, mate) or nil
    if plan == nil or r.name == nil then
        return nil
    end

    -- (the lists are built once for a catalog, a planning list and a member: the rule list asks at every frame)
    local memo = S.jobCannot
    if memo == nil or memo.cat ~= cat or memo.plan ~= plan or memo.mate ~= mate or memo.level ~= mate.level or memo.sub ~= mate.sub then
        memo = { cat = cat, plan = plan, mate = mate, level = mate.level, sub = mate.sub, known = {} }
        S.jobCannot = memo
    end

    local key = r.kind .. ':' .. tostring(r.name)
    if memo.known[key] == nil then
        local cannot = false
        if r.kind == 'ja' then
            local e = M.ja_saved_entry(r.name, cat, mate, plan)
            cannot = e ~= nil and e.state == 'other'
        elseif r.kind == 'spell' then
            cannot = not (M.TRUSTS and M.TRUSTS[r.name]) and view_entry(M.spell_view(cat, mate, true, plan), r.name) == nil
        elseif r.kind == 'family' then
            local e = view_entry(M.family_view(cat, mate, true, plan), r.name)
            cannot = e ~= nil and e.state == 'other'
        end

        memo.known[key] = cannot
    end

    if memo.known[key] then
        return line, false
    end

    return nil
end

-- what the rule list and the selected rule show of it: always what the server refuses; anything else only on a rule pasted
-- from another job's set (r.pastedFrom). A set's own rows for a support job the mate does not have now (the Stock sets'
-- Sneak Attack, Utsusemi, Cure rows) are left as they were: the action's own note says it, and Check.
function M.rule_job_mark(r, d, cat, mate)
    local line, refused = M.rule_job_problem(r, d, cat, mate)
    if line ~= nil and (refused or (r ~= nil and r.pastedFrom ~= nil)) then
        return line, refused
    end

    return nil
end

-- (0.4.67) Keep buffs up and Weaken enemy: tick boxes for what the job has, All / None, and what to do about resists. The order
-- is fixed; who gets it is the rule's target.
function M.smart_picker(r, labelW)
    local g = imgui()
    local weaken = r.kind == 'weaken'
    local mask, mode = M.smart_split(r.kind, r.name)
    local mate = M.mate()
    local job = (S.draft and S.draft.job) or (mate and mate.job)
    local self = r.target == 'SELF' or r.target == 'TRIGGER_TARGET_ACTION_SELF'
    -- (0.4.69) only what can be cast on this target is offered; what is ticked already stays, so it can be taken off
    local rows, notes, onSelf, colW = {}, {}, {}, s(150)
    for _, row in ipairs(M.smart_rows(r.kind, mask, job, mate and mate.sub, mate and M.sub_cap(mate))) do
        if row[4] and not self and not M.ailment_has(mask, row[1]) then
            onSelf[#onSelf + 1] = row[2]
        else
            local note, why = M.smart_row_note(row, job, mate, self)
            rows[#rows + 1] = row
            notes[row[1]] = note and { note, why } or nil
            colW = note and s(240) or colW
        end
    end

    same(s(6))
    if button('All##gsq-smart-all') then
        mask = 0
        for _, row in ipairs(rows) do
            local note = notes[row[1]] and notes[row[1]][1]
            if note ~= 'Self only' and note ~= 'not usable' and not (weaken and row[1] == 2 and M.ailment_has(mask, 1)) then
                mask = mask + row[1]
            end
        end
    end
    tooltip(weaken and 'Every spell below (Dia rather than Bio).' or 'Every buff below that works on this target.')
    same(s(4))
    if button('None##gsq-smart-none') then
        mask = 0
    end
    tooltip('Start over with nothing ticked.')

    local left = labelW or 0
    for index, row in ipairs(rows) do
        local col = (index - 1) % 3
        if col > 0 then
            g.SameLine(left + col * colW)
        elseif g.SetCursorPosX and left > 0 then
            g.SetCursorPosX(left)
        end

        local note = notes[row[1]]
        local on = { M.ailment_has(mask, row[1]) }
        if g.Checkbox(row[2] .. (note and (' (' .. note[1] .. ')') or '') .. '##gsq-smart-' .. row[1], on) then
            mask = on[1] and (mask + row[1]) or (mask - row[1])
            local other = weaken and ({ [1] = 2, [2] = 1 })[row[1]] or nil
            if on[1] and other ~= nil and M.ailment_has(mask, other) then
                mask = mask - other
            end
        end

        tooltip('The highest ' .. row[2] .. ' the mate knows.' .. (row[5] and (' ' .. row[5]) or '') .. (note and (' ' .. note[2]) or ''))
    end

    if #onSelf > 0 then
        if g.SetCursorPosX and left > 0 then
            g.SetCursorPosX(left)
        end

        colored(M.theme.secondary, 'With the target Self also:')
        tooltip('These are cast by a rule with the target Self only (Protectra, Shellra and Auspice then reach the party around it).')
        for index = 1, #onSelf, 5 do
            if g.SetCursorPosX and left > 0 then
                g.SetCursorPosX(left)
            end

            colored(M.theme.secondary, table.concat(onSelf, ', ', index, math.min(index + 4, #onSelf)))
        end
    end

    if weaken then
        if g.SetCursorPosX and left > 0 then
            g.SetCursorPosX(left)
        end

        g.Text('If resisted')
        same(s(6))
        width(s(300))
        local pick = combo('##gsq-smart-resist', tostring(mode), M.RESISTS, function(v) return M.RESIST_LABELS[v] or '?' end,
            function(v) return M.RESIST_HELP[v] end)
        mode = tonumber(pick) or mode
        tooltip((M.RESIST_HELP[tostring(mode)] or '') .. ' Counted for each mate and each monster.')
    end

    r.name = string.format('%d', mask + (weaken and 128 * mode or 0))
end

-- the action's name: spell family, specific spell or job ability, from the server's catalog (names only; details in
-- the tooltip)
local function name_picker(r, cat, labelW)
    if not M.NAMED_KINDS[r.kind] then
        return
    end

    local g = imgui()
    if r.kind == 'burstcap' and M.f22_ready() then
        return -- (0.4.9: the Highest tier choice next to the action)
    end

    if M.SMART_ROWS[r.kind] then
        return M.smart_picker(r, labelW)
    end

    -- (0.4.28, the owner: "be able to leave things out") Remove ailment: which ailments, as tick boxes, with two quick
    -- choices. The order is fixed (as listed); who gets it is the rule's target.
    -- (0.4.29, the owner) Erase has the same kind of ticks, for the effects Erase removes. "Other (Erase)" in Remove ailment
    -- is only shown on a rule saved with it.
    if r.kind == 'cleanse' or r.kind == 'erase' then
        local erase = r.kind == 'erase'
        local list = erase and M.ERASABLES or M.AILMENTS
        local all = erase and M.ERASE_ALL or M.AILMENTS_OWN
        local danger = erase and M.ERASE_DANGEROUS or M.AILMENTS_DANGEROUS
        local mask = tonumber(r.name or '') or danger
        local legacy = not erase and M.ailment_has(mask, 256)
        same(s(6))
        if button('All##gsq-ail-all') then mask = all end
        tooltip(erase and 'Every effect Erase can remove.' or 'Every ailment below.')
        same(s(4))
        if button('Dangerous##gsq-ail-danger') then mask = danger end
        tooltip(erase and 'Slow, Bind, Weight, Elegy, Addle and Max HP / MP down.' or 'Petrification, Sleep, Silence, Paralysis and Doom / Curse.')
        -- three in a row under the fields, in columns (the first build put g.NewLine() before each row: an empty line
        -- between the rows, and the boxes started at the window's edge with ragged columns)
        local left, colW = labelW or 0, s(erase and 190 or 150)
        local index = 0
        for _, a in ipairs(list) do
            if erase or a[1] ~= 256 or legacy then
                index = index + 1
                local col = (index - 1) % 3
                if col > 0 then
                    g.SameLine(left + col * colW)
                elseif g.SetCursorPosX and left > 0 then
                    g.SetCursorPosX(left)
                end

                local on = { M.ailment_has(mask, a[1]) }
                if g.Checkbox(a[2] .. '##gsq-ail-' .. a[1], on) then
                    mask = on[1] and (mask + a[1]) or (mask - a[1])
                end
                tooltip(erase and (a[3] .. '. Erase removes one erasable effect at random: the ticks decide when it is cast.')
                    or (a[3] .. '. Tried in the order shown: an ailment further up comes first.'))
            end
        end

        r.name = string.format('%d', math.max(0, math.min(erase and M.ERASE_ALL or M.AILMENTS_ALL, mask)))
        return
    end

    if r.kind == 'curagafit' then
        -- (0.4.68) how many members must be hurt
        same(s(6))
        width(s(130))
        r.name = combo('##gsq-hurt', r.name or '3', M.HURT, function(v) return 'at least ' .. v .. ' hurt' end,
            function(v) return string.format('The Curaga that member number %s of the most hurt ones needs in full.', v) end) or r.name
        tooltip('How many members near each other must be hurt. The spell is chosen by the least hurt of them.')
        return
    end

    if r.kind == 'burstcap' then
        -- (F10) the highest tier: I-VI (the element is still picked from the skillchain)
        same(s(6))
        width(s(80))
        local tiers = { '1', '2', '3', '4', '5', '6' }
        r.name = combo('##gsq-tier', r.name or '3', tiers, function(v) return 'max ' .. (M.TIER_NAMES[tonumber(v) or 0] or '?') end,
            function(v) return string.format('Never above tier %s; a lower tier when that one cannot be cast in time.', M.TIER_NAMES[tonumber(v) or 0] or '?') end)
            or r.name
        return
    end

    if r.kind == 'item' then
        -- (0.4.14) the items the server's "Use item" knows (M.ITEM_CHOICES); a saved one not in the list stays selected
        local names, labels = {}, {}
        for _, c in ipairs(M.ITEM_CHOICES) do
            names[#names + 1], labels[c[1]] = c[1], c[2]
        end

        -- (0.4.34, cap items2) and the items unlocked for your squad (a squad mate's body uses them; loaded once per open)
        if M.cap('items2') then
            if S.items == nil then
                M.items_load()
            end

            for _, e in ipairs(S.items and S.items.list or {}) do
                if labels[e.name] == nil then
                    names[#names + 1] = e.name
                    labels[e.name] = e.label .. ' (squad item' .. (e.enemy and ', on an enemy' or e.party and not e.self and ', on a party member' or '') .. ')'
                end
            end
        end

        same_if_fits(s(260), s(100))
        width(fill_w(s(260), s(110)))
        local before = r.name
        r.name = combo('##gsq-item', r.name, names, function(v) return labels[v or ''] or (v and M.pretty(v) or '(choose)') end)
        if r.name ~= before and not M.item_target_ok(r.name, r.target) then
            local e = M.item_targets(r.name)
            r.target = (e and not e.self and e.enemy) and 'TARGET' or 'SELF'
        end

        tooltip(M.cap('items2') and 'The medicines and juices, and the items for your squad: those unlocked (world levels 1-2; with the Supplies perk a squad mate\'s body gets one free when needed), or at world level 3 those you and your squad mates carry (it uses what its own bag holds).'
            or 'Out of what the mate carries (what you gave it); nothing is free.')
        return
    end

    if r.kind == 'shot' then
        -- (0.4.35, server cap shot1) the ammunition the server lists for this mate; a saved one not in the list stays selected
        M.ammo_load()
        local names, labels = {}, {}
        for _, e in ipairs(S.ammo and S.ammo.list or {}) do
            names[#names + 1], labels[e.name] = e.name, e.label
        end

        same_if_fits(s(260), s(100))
        width(fill_w(s(260), s(110)))
        r.name = combo('##gsq-ammo', r.name, names, function(v) return labels[v or ''] or (v and M.pretty(v) or '(choose)') end)
        tooltip((S.ammo and S.ammo.error) and ('The list could not be read: ' .. S.ammo.error)
            or (S.ammo and S.ammo.list and #names == 0) and 'Nothing to choose: your squad has no ammunition that fits this mate\'s ranged weapon (give it one: !squad give).'
            or 'For a mate that is out: what fits the ranged weapon it wears. Else everything your squad has.')
        return
    end

    local mate = M.mate()
    if r.kind == 'pet' then
        -- (0.4.21) the pet commands of the mate's main job (a saved one of another job stays selected)
        local names, labels = {}, {}
        local petJob = (S.draft and S.draft.job) or (mate and mate.job) or ''
        local mine = M.PET_JOBS[petJob] or {}
        local cmd, which = M.pet_split(r.name)
        for _, c in ipairs(M.PET_COMMANDS) do
            labels[c[1]] = c[2]
            if mine[c[1]] or cmd == c[1] then
                names[#names + 1] = c[1]
            end
        end

        same_if_fits(s(260), s(100))
        width(fill_w(s(260), s(110)))
        local pickedCmd = combo('##gsq-pet', cmd, names, function(v) return labels[v or ''] or (v and M.pretty(v) or '(choose)') end)
        tooltip(M.pet_supply_note(petJob, cmd, mate) or 'A squadmate uses its own supplies. Set the time between attempts below.')
        if pickedCmd ~= cmd then
            cmd, which = pickedCmd, nil -- (another command: its name, if any, is chosen anew)
        end

        -- (0.4.24, server capability petname1) which jug pet / avatar / maneuver, when the command takes one for this job
        local choices = M.cap('petname1') and M.pet_choices(cmd, petJob) or nil
        if choices ~= nil or which ~= nil then
            local list, seen = { '' }, { [''] = true }
            for _, c in ipairs(choices or {}) do
                list[#list + 1], seen[c] = c, true
            end

            if which ~= nil and not seen[which] then
                list[#list + 1] = which -- (a saved one stays selected)
            end

            local default = (M.PET_WHICH_DEFAULT[cmd or ''] or {})[petJob] or 'As usual'
            same_if_fits(s(230), s(100))
            width(fill_w(s(230), s(110)))
            local pickedWhich = combo('##gsq-pet-which', which or '', list, function(v)
                if v == nil or v == '' then
                    return default
                end

                local lvl = cmd == 'CALL' and M.PET_JUG_LEVEL[v] or nil
                return M.pretty(v) .. (lvl and lvl > 1 and (' (level ' .. lvl .. ')') or '')
            end)
            tooltip(cmd == 'CALL' and (petJob == 'BST' and 'Which jug pet it calls. A named one needs that level; with squad bags on, its own jug must be in the mate\'s bag (else no pet is called).'
                    or 'Which avatar it calls: one the squad has at this level (else none is called).')
                or 'Which maneuver it uses. Without a name: the next one missing from its puppet setup.')
            which = pickedWhich ~= '' and pickedWhich or nil
        end

        r.name = cmd and M.pet_join(cmd, which) or r.name
        local supply = M.pet_supply_note(petJob, cmd, mate)
        if supply then wrapped(M.theme.gold, supply) end
        return
    end

    if r.kind == 'ws' or r.kind == 'sata' then
        -- (0.4.21) Best, or one of the weapon skills the called mate can use now (the Weapon Skills section's list); a saved
        -- one stays selected
        local names, labels, seen = { 'BEST' }, { BEST = 'Best (opens or closes a skillchain)' }, { BEST = true }
        if mate and S.ws and S.ws.slot == mate.slot and type(S.ws.list) == 'table' then
            for _, e in ipairs(S.ws.list) do
                local id = string.upper(M.name_code(tostring(e.name or '')))
                if id ~= '' and not seen[id] then
                    names[#names + 1], labels[id], seen[id] = id, M.pretty(id), true
                end
            end
        elseif mate and S.ws == nil and M.ws_load then
            M.ws_load(mate.slot)
        end

        if r.name and not seen[r.name] then
            names[#names + 1] = r.name
        end

        same_if_fits(s(260), s(100))
        width(fill_w(s(260), s(110)))
        r.name = combo('##gsq-ws', r.name or 'BEST', names, function(v) return labels[v or ''] or (v and M.pretty(v) or '(choose)') end)
        tooltip('Best: closes with the weapon skill that makes the best skillchain when one is open, else uses the one that does the most damage, which can open a skillchain. Your own character uses the one that needs the highest skill. '
            .. (M.kind_of(mate) == 'me'
                and 'Your Gambits use weapon skills on the server. LuAshitacast cannot see a client command for those swaps. Use the skill manually if you need a gear swap.'
                or 'Named weapon skills are listed while the mate is out (they depend on its weapon).'))
        return
    end

    if r.kind == 'pact' then
        -- (0.4.3) the Blood Pacts: the server's list of the Summoner section (smp), loaded once for this mate
        if mate and (S.smn == nil or S.smn.slot ~= mate.slot) and M.smn_load then
            M.smn_load(mate.slot)
        end

        local names, labels = M.pact_choices(S.smn and S.smn.slot == (mate and mate.slot) and S.smn.pacts or nil, r.name)
        same_if_fits(s(260), s(100))
        width(fill_w(s(260), s(110)))
        r.name = combo('##gsq-pact', r.name, names, function(v) return labels[v or ''] or (v and M.pretty(v) or '(choose)') end)
        tooltip('The avatar and its level are in brackets; "not yet" = above the mate\'s level or no pact with that avatar yet.')
        return
    end
    same_if_fits(s(260), s(100))
    width(fill_w(s(260), s(110))) -- (0.3.5: as wide as the row allows, with room for Show all)
    -- (0.3.1) families and spells by the mate's jobs: usable now first, then what it learns later (to level 75, marked
    -- with its level); Show all adds the rest of the server's list. Presentation only: the server checks on Save.
    -- (0.3.1) job abilities the same way: now, later (marked with the level), merit; Show all adds the sub job's two-hour /
    -- main-job-only ones and those above the caps
    M.ensure_plan(mate)
    local entries
    if r.kind == 'ja' then
        entries = M.ja_view(cat, mate, S.showAll == true)
    else
        entries = r.kind == 'family' and M.family_view(cat, mate, S.showAll == true) or M.spell_view(cat, mate, S.showAll == true)
    end

    local names, info = {}, {}
    for _, e in ipairs(entries) do
        names[#names + 1] = e.name
        info[e.name] = e
    end

    local listed = #names
    if r.kind == 'ja' and r.name and info[r.name] == nil then
        -- (a saved ability the list leaves out: shown at the end, marked, still selected)
        local e = M.ja_saved_entry(r.name, cat, mate)
        names[#names + 1] = e.name
        info[e.name] = e
    end

    local dim = M.state_colors()
    -- (a saved name that is not in the list stays selected and unchanged until the player picks another one)
    r.name = combo('##gsq-name', r.name, names, function(v)
        local it = info[v or '']
        return it and it.label or (v and M.pretty(v) or '(choose)')
    end, function(v) return M.entry_tip(r.kind, info[v or ''], mate) end,
    function(v) local it = info[v or '']; return it and dim[it.state] or nil end)
    tooltip(M.entry_tip(r.kind, info[r.name or ''], mate) or (r.name and M.pretty(r.name)) or 'Choose one.')
    same_if_fits(s(100), s(100))
    local all = { S.showAll == true }
    if g.Checkbox('Show all##gsq-showall', all) then
        S.showAll = all[1] == true
        if api.set_pref then
            api.set_pref('show_all', S.showAll)
        end
    end

    local state = M.plan_state(cat, mate)
    tooltip('Off: what ' .. (mate and mate.name or 'the mate') .. '\'s jobs can use, now or later (up to level 75; the sub job up to '
        .. 'its level cap). On: the whole list the server offers, with what does not fit marked. Only the list changes: '
        .. 'saved rules stay exactly as they are, and the server checks every rule when you save.'
        .. (r.kind == 'ja' and ('\nJob abilities: On adds the sub job\'s two-hour and main-job-only abilities and those above '
            .. 'the level caps, marked. Recast and status are checked in combat, not here.') or '')
        .. (state == 'failed' and '\nThe job levels could not be loaded: the list is not filtered.' or ''))
    if state == 'loading' or (state == nil and S.server and (S.server.version or 0) >= 4) then
        same()
        note('(loading job levels...)')
    elseif listed == 0 then
        -- (0.4.12, the owner: a Corsair's Specific spell list looked broken with Show all ticked) said whether or not Show all is on
        local jobText = (mate and mate.job or 'this job') .. (mate and mate.sub and ('/' .. mate.sub) or '')
        local what = r.kind == 'family' and 'spell family' or r.kind == 'ja' and 'job ability' or 'spell'
        same()
        note(S.showAll and ('(' .. jobText .. ' has no ' .. what .. ')') or ('(none for ' .. (mate and mate.job or 'this job') .. ')'))
        tooltip(S.showAll and string.format('%s learns no %s at all, not even later or from its sub job.%s', jobText, what,
                r.kind ~= 'ja' and ' Use Job ability for its own abilities (a Corsair\'s rolls, Quick Draw ...).' or '')
            or ('No ' .. what .. ' of ' .. jobText .. ' up to level 75. Show all lists the rest.'))
    end
end

-- the list colours by state: dimmed for later / not confirmed / merit, muted for what may never work
function M.state_colors()
    return { later = M.theme.secondary, unconfirmed = M.theme.secondary, merit = M.theme.secondary, beyond = M.theme.muted,
             mainonly = M.theme.muted, other = M.theme.muted, missing = M.theme.muted }
end
-- The selected rule: Target -> Conditions -> Action (edits go straight into the draft; nothing is sent)
-- (0.4.58b, plans) the fields of the selected rule, one function each, so the window can draw them in its two layouts:
-- the release order (rule_editor below, unchanged) and, with the server's savenow1, the four groups (plan_rule_fields).
-- Each is the code that stood in rule_editor, moved as it was.
-- Target
local function rf_target(r, cat, labelW, label)
    local g = imgui()
    label('Target')
    width(s(210))
    local targets = {}
    for _, t in ipairs(cat.targets) do
        -- (0.4.9) the old "Check Self -> Act on Enemy" only for a rule that has it: target Enemy with This mate conditions
        -- does the same (on a server with conditions about This mate). (0.4.56) Main / Off tank with Show alliance fields
        if (t ~= 'TRIGGER_SELF_ACTION_TARGET' or r.target == t or not M.f22_ready()) and (not M.ALLY_TARGETS[t] or r.target == t or M.ally_fields()) then
            targets[#targets + 1] = t
        end
    end

    local oldTarget = r.target
    -- (0.4.52) a party target means the member's own party unless Reach (right below) says otherwise
    local reachNote = M.ally_fields() and '\n\nIn an alliance this means the member\'s own party, unless Reach (below) says the whole '
        .. 'alliance or another party.' or ''
    r.target = combo('##gsq-target', r.target, targets, M.target_label, function(v)
        return M.TARGET_HELP[v or ''] and (M.TARGET_HELP[v] .. (M.SCOPE_TARGETS[v] and reachNote or '')) or nil
    end)
    tooltip((M.TARGET_HELP[r.target or ''] or 'Who the rule is about.') .. (M.SCOPE_TARGETS[r.target or ''] and reachNote or ''))
    if r.target ~= oldTarget then
        M.fit_roles(r, oldTarget)
        M.fit_fallen(r)
        M.fit_enemy_conds(r)
    end
end

-- Roles (a role target)
local function rf_roles(r, cat, labelW, label)
    local g = imgui()
    -- (0.3.3) a role target: for each other role ONE choice - ignored, Include (also counts) or Exclude (never counts);
    -- the target's own role always counts. A role saved as both (hand-made data) shows as Exclude, the way the engine
    -- reads it, and is saved as Exclude (M.normalize_roles).
    if M.ROLE_TARGET[r.target or ''] and M.role_ready(r.target) and S.server and (S.server.version or 0) >= M.ROLE_SERVER then
        if g.SetCursorPosX then
            g.SetCursorPosX(labelW)
        end

        colored(M.theme.secondary, 'Roles')
        tooltip('For each other role: ignore it, Include it (its members also count) or Exclude it (its members never count, '
            .. 'even with an included role). E.g. Melee, Tank: Exclude = melee members, but nobody who is also a Tank (you can tick both).')
        local states = { 'none', 'in', 'out' }
        local stateLabel = { none = '-', ['in'] = 'Include', out = 'Exclude' }
        for _, role in ipairs(M.ROLE_ORDER) do
            -- (2026-12-06) Healer only with the server's noteco1; a saved Healer filter is still shown
            local shown = M.role_ready(role) or M.role_state(r, role) ~= 'none'
            if shown then
                same_if_fits(s(118), labelW)
            end
            if not shown then
                -- (left out)
            elseif role == r.target then
                colored(M.theme.ok, M.ROLE_LABEL[role] .. ': target')
                tooltip('The target itself: ' .. M.ROLE_LABEL[role] .. ' always counts and cannot be excluded.')
            else
                width(s(118))
                local cur = M.role_state(r, role)
                local picked = combo('##gsq-role-' .. role, cur, states, function(v) return M.ROLE_LABEL[role] .. ': ' .. stateLabel[v] end,
                    function(v)
                        return v == 'in' and ('Also ' .. M.ROLE_LABEL[role] .. ' members.') or v == 'out' and ('Never '
                            .. M.ROLE_LABEL[role] .. ' members.') or (M.ROLE_LABEL[role] .. ' does not matter.')
                    end)
                if picked ~= cur then
                    M.set_role_state(r, role, picked)
                end
            end
        end

        if M.roles_conflict(r) then
            wrapped(M.theme.gold, 'A role was saved as both Include and Exclude: it counts as Exclude, and is saved that way.')
        end

        local why = M.role_problem(M.normalized_copy(r))
        if why then
            wrapped(M.theme.bad, why)
        elseif M.roles_text(r) then
            wrapped(M.theme.secondary, 'Counts: ' .. M.roles_text(M.normalized_copy(r)) .. '.')
        end
    elseif r.rolesIn or r.rolesOut then
        wrapped(M.theme.bad, M.role_problem(r) or 'This rule has role filters this server cannot use.')
    end
end

-- Reach
local function rf_reach(r, cat, labelW, label)
    local g = imgui()
    -- (0.4.41, alliances; server cap ally1) Reach (stored as the rule's scope): whom a party target may mean. Greyed out for an
    -- action whose data stays in the caster's own party (Curaga, Regen, Refresh, Erase, songs, rolls): the engine would ignore it.
    -- (0.4.52, the owner did not find it as "Scope") named Reach, and the greyed field says why and what to do instead
    if (M.ally_fields() and M.SCOPE_TARGETS[r.target or '']) or r.scope then
        local allowed = M.scope_allowed(r)
        label('Reach')
        width(s(140))
        local off = allowed == false and r.scope == nil and g.BeginDisabled ~= nil
        if off then
            g.BeginDisabled(true)
        end

        local cur = r.scope or 'OWN'
        local pick = combo('##gsq-scope', cur, M.SCOPE_ORDER, function(v) return M.SCOPE_LABELS[v] or tostring(v) end, function(v)
            return v == 'OWN' and 'The member\'s own party, as every rule before alliances.'
                or v == 'A' and 'Any member of the alliance (its own party first).'
                or 'The members of that party of the alliance (party 1 is yours).'
        end)
        if off then
            g.EndDisabled()
        end

        if pick ~= cur then
            r.scope = pick ~= 'OWN' and pick or nil
        end

        tooltip('Who the party target may be: the member\'s own party, the whole alliance, or one party of it. The game decides what '
            .. 'can reach that far: the Cure family, Haste, Protect, Shell, the -na spells and Raise can; Curaga, Regen, Refresh, '
            .. 'Erase, songs and rolls stay in the caster\'s own party.')
        if not M.SCOPE_TARGETS[r.target or ''] then
            wrapped(M.theme.bad, 'Reach only works with a party target. It is ignored here.')
        elseif allowed == false then
            wrapped(r.scope and M.theme.gold or M.theme.secondary, M.reach_note(r) .. (r.scope and ' The reach set here is ignored.' or ''))
        end
    end
end

-- Condition and the And / Or rows
local function rf_conditions(r, cat, labelW, label)
    local g = imgui()
    -- (0.4.11, the owner) each row after the first is joined to the one above by And or Or: Or joins it to that row's
    -- group (one of them is enough), And starts a new one. A row without a condition, or an older server: the word And.
    local function join(slot)
        local orKey = M.COND_SLOTS[slot][4]
        r[M.COND_SLOTS[1][4]] = nil -- (never on the first)
        if r[M.COND_SLOTS[slot][1]] == nil or not (M.or_ready() or r[orKey]) then
            label(r[orKey] and 'Or' or 'And')
            return
        end

        width(s(70))
        local cur = r[orKey] and 'OR' or 'AND'
        local pick = combo('##gsq-join' .. slot, cur, { 'AND', 'OR' }, function(v) return v == 'OR' and 'Or' or 'And' end, function(v)
            return v == 'OR' and 'Or: this condition OR the one above is enough (they form one group).'
                or 'And: this condition must hold too (all groups must hold).'
        end)
        if pick ~= cur then
            r[orKey] = pick == 'OR' or nil
        end

        g.SameLine(labelW)
    end

    label('Condition')
    condition_editor(r, 1, cat, labelW)
    join(2)
    condition_editor(r, 2, cat, labelW)
    -- (F22, server version 12) a third and a fourth condition, each shown once the one before it is set (or when loaded)
    for slot = 3, M.MAX_CONDS do
        local prev = M.COND_SLOTS[slot - 1][1]
        -- (0.4.41) the fifth to the eighth only on a server that reads them (cap ally1); a loaded one is always shown
        if r[M.COND_SLOTS[slot][1]] ~= nil or (r[prev] ~= nil and M.f22_ready() and (slot <= M.LONG_CONDS or M.ally_fields())) then
            join(slot)
            condition_editor(r, slot, cat, labelW)
        end
    end
end

-- Game state
local function rf_state(r, cat, labelW, label)
    local g = imgui()
    -- (0.4.52, the owner: "being in alliance seems like a defined game state") Game state: In an alliance. Stored as the
    -- built-in tactic (M.STATE_GATES), not in a condition place; shown here, among the conditions, as what it is
    -- (0.4.58i, F17: Sleep adds is gone)
    if (M.cap('ally2') and M.ally_fields()) or M.tactic_state(r, 'alliance') then
        label('Game state')
        for i, name in ipairs(M.STATE_GATES) do
            if i > 1 then
                same(s(6))
            end

            width(s(150))
            local cur = M.tactic_state(r, name) or 'any'
            local words = M.STATE_WORDS[name]
            local pick = combo('##gsq-state-' .. name, cur, { 'any', 'in', 'not' }, function(v)
                return v == 'any' and 'Alliance: any' or words[v]
            end, function(v)
                return v == 'any' and 'The rule does not look at it.' or M.STATE_HELP[name]
            end)
            if pick ~= cur then
                M.set_tactic_state(r, name, pick ~= 'any' and pick or nil)
            end

            tooltip(M.STATE_HELP[name] .. '\n\nA condition on the game\'s state: the server sets it, you do not call it. It does not use '
                .. 'one of the rule\'s eight condition places.')
        end

        if M.has_own_in_tactic(r) and #M.state_words(r) > 0 then
            if g.SetCursorPosX then
                g.SetCursorPosX(labelW)
            end

            wrapped(M.theme.gold, 'This rule is also in a tactic of yours: it is in play while that tactic is on OR the game state above holds.')
        end
    end
end

-- Wake to act, Also out of combat, Refresh early (tick boxes on one line)
local function rf_ticks(r, cat, labelW, label)
    local g = imgui()
    local planSupport = M.plan_path() and M.kind_of(M.mate()) ~= 'me'
    if g.SetCursorPosX then
        g.SetCursorPosX(labelW)
    end

    -- (F18, server version 12) Wake to act: the rule may run while the mate rests (and stands it up)
    if M.f22_ready() or r.wake then
        local wake = { r.wake == true }
        if g.Checkbox('Wake to act##gsq-wake', wake) then
            r.wake = wake[1] or nil
        end

        tooltip('While this mate rests, in a fight or between fights, only rules with Wake to act are used. '
            .. 'When one of them acts (e.g. a Cure for a member below 40% HP), the mate stands up for that action and then rests again; '
            .. 'its other rules wait until the rest is over. Between fights, once its MP is full, its cures, Raises and buffs run without this too. '
            .. '(Classic mates: in a fight only. Between fights their cures and buffs always run.)')
        same(s(12))
    end

    -- (0.4.17, 2026-12-05, Discord Tetsu / Akiraheaven; server cap ooc1) Also out of combat: one rule for fights AND between
    -- fights. Not with the condition "Out of combat" (that rule runs between fights only).
    if M.cap('ooc1') or r.ooc then
        local hasOoc = false
        for _, keys in ipairs(M.COND_SLOTS) do
            hasOoc = hasOoc or r[keys[1]] == 'OUT_OF_COMBAT'
        end
        if hasOoc or r.kind == 'weaken' then
            r.ooc = nil
        else
            local ooc = { r.ooc == true }
            if g.Checkbox('Also out of combat##gsq-ooc', ooc) then
                r.ooc = ooc[1] or nil
            end

            tooltip('Allow this rule between fights too. Eligible support spells can already run between fights, even with the box off.'
                .. (planSupport and ' In a plan that includes cures triggered by low HP.' or ''))
            same(s(12))
        end
    end

    -- (0.4.25, 2026-12-08, owner S5; server cap early1) Refresh early: a rule that casts a spell when a status is missing
    -- also casts it just before that status runs out. Only for a spell or a spell family.
    if M.cap('early1') or r.early then
        if r.kind ~= 'spell' and r.kind ~= 'family' and r.kind ~= 'keepbuffs' then
            r.early = nil
        else
            local early = { r.early == true }
            if g.Checkbox('Refresh early##gsq-early', early) then
                r.early = early[1] or nil
            end

            tooltip(r.kind == 'keepbuffs' and 'A ticked buff is cast again just before it runs out (its cast time + 2 seconds before), so it '
                .. 'never drops. Without the tick the rule waits until the buff is gone.'
                or 'For a rule with the condition "Status: is missing" (e.g. Party: No Protect -> Protectra): the spell is '
                .. 'cast again just before the effect runs out (its cast time + 2 seconds before), so the effect never drops. '
                .. 'Without the tick the rule waits until the effect is gone.')
            same(s(12))
        end
    end
end

-- In turn, Fires on its own (tick boxes on one line)
local function rf_turns(r, cat, labelW, label)
    local g = imgui()
    -- (0.4.46, alliances; server cap ally1) In turn: one member takes each event (a stun for what the enemy starts, a Raise
    -- for each fallen member, a two-hour, a Provoke), by the turn order of its role; the next one goes when it cannot.
    if M.ally_fields() or r.turn then
        local turn = { r.turn == true }
        if g.Checkbox('In turn##gsq-turn', turn) then
            r.turn = turn[1] or nil
        end

        tooltip('Several members have this rule, and one of them should act at a time: stuns, Raise, tank two-hours, Provoke. The '
            .. 'role\'s list decides who goes first (!squad role stunners ..., raisers, tanks, 2hr); if that member cannot act '
            .. '(recast, silenced, fallen), the next one does.')
        same(s(12))
    end

    -- Fires on its own: a two-hour rule that "/p hold 2hr" does not stop (Benediction on a wipe)
    if (M.ally_fields() and r.kind == 'ja') or r.free2hr then
        local free = { r.free2hr == true }
        if g.Checkbox('Fires on its own##gsq-free2hr', free) then
            r.free2hr = free[1] or nil
        end

        tooltip('For a two-hour ability: this rule still fires while you hold everyone\'s two-hours back (/p hold 2hr). '
            .. 'Any other rule ignores the tick.')
        same(s(12))
    end
end

-- Tactics (chips and a field for a new name)
local function rf_tactics(r, cat, labelW, label)
    local g = imgui()
    -- Tactics: the gate that says whether the rule is in play at all. A chip per tactic this Rule Set names; a click turns
    -- it from off to "in", to "not", and off again. In: in play only while one of its tactics is on (/p tactic air). Not: out
    -- of play while one of them is on.
    if M.ally_fields() or r.tacticsIn or r.tacticsNot then
        if g.NewLine then
            g.NewLine()
        end

        label('Tactics')
        tooltip('A tactic is a label you invent for a phase of a fight (air, cleave, burn) and switch on with a call: /p tactic air, '
            .. '/p tactic air off. A rule "in" a tactic is in play only while it is on; "not" keeps it out while it is on. Whether '
            .. 'the member is in an alliance is the game\'s state: see Game state above.')
        local names = M.tactic_names(S.draft and S.draft.rules or { r })
        for _, name in ipairs(M.tactic_names({ r })) do
            local known = false
            for _, have in ipairs(names) do
                known = known or have == name
            end

            if not known then
                names[#names + 1] = name
            end
        end

        for i, name in ipairs(names) do
            local state = M.tactic_state(r, name)
            local text = state == 'in' and ('in: ' .. name) or state == 'not' and ('not: ' .. name) or name
            if g.Button(text .. '##gsq-tac' .. i, { 0, 0 }) then
                M.set_tactic_state(r, name, state == nil and 'in' or (state == 'in' and 'not' or nil))
            end

            tooltip(state == 'in' and ('In play only while "' .. name .. '" (or another of its "in" tactics) is on. Click: not.')
                or state == 'not' and ('Out of play while "' .. name .. '" is on. Click: off.')
                or ('This rule does not look at "' .. name .. '". Click: in.'))
            same(s(6))
        end

        width(s(110))
        S.newTactic = string.gsub(string.lower(text_field('##gsq-tac-new', S.newTactic or '', 17)), '[^a-z0-9]', '')
        same(s(4))
        if g.Button('Add##gsq-tac-add', { 0, 0 }) and M.is_tactic_name(S.newTactic) then
            if M.is_reserved_tactic(S.newTactic) then
                say(string.format('"%s" cannot be a tactic\'s name: %s.', S.newTactic, M.RESERVED_TACTICS[S.newTactic]), false)
                S.newTactic = ''
            elseif M.is_state_gate(S.newTactic) then
                say(string.format('"%s" is the game\'s state, not a tactic you call: use Game state above (%s / %s).', S.newTactic,
                    M.STATE_WORDS[S.newTactic]['in'], M.STATE_WORDS[S.newTactic]['not']), false)
                S.newTactic = ''
            elseif M.tactic_state(r, S.newTactic) == nil and not M.tactic_fits(S.draft and S.draft.rules or { r }, S.newTactic) then
                say(string.format('A Rule Set can name at most %d tactics.', M.MAX_TACTICS), false)
            else
                M.set_tactic_state(r, S.newTactic, 'in')
                S.newTactic = ''
            end
        end

        tooltip('A new tactic name for this rule: a lower-case word (air, cleave, burn). You call it in a fight with /p tactic <name>, '
            .. 'and /p tactic <name> off. A rule without tactics is always in play.')
    end
end

-- Advanced conditions, Show alliance fields
local function rf_more(r, cat, labelW, label)
    local g = imgui()
    -- (job expansion) the advanced conditions (skillchain, level, timer, random) only when asked for
    local more = { S.moreConds == true }
    if g.Checkbox('Advanced conditions##gsq-more', more) then
        S.moreConds = more[1]
        if api.set_pref then
            api.set_pref('more_conds', S.moreConds == true) -- (0.4.9: remembered)
        end
    end

    tooltip('Also offer the advanced conditions: skillchain and magic burst windows (target Enemy), missing HP, enemy family and '
        .. 'ecosystem, the counts of party members and enemies, level, timer and random. A rule that already has one shows it.')
    -- (0.4.56, the owner after the review) Show alliance fields: off by default; ticked and fixed while an alliance is formed,
    -- and the player's own choice is back when it ends
    if M.cap('ally1') then
        same(s(12))
        local formed = M.in_alliance()
        local show = { formed or S.showAlly == true }
        if formed and g.BeginDisabled ~= nil then
            g.BeginDisabled(true)
        end

        if g.Checkbox('Show alliance fields##gsq-ally', show) and not formed then
            S.showAlly = show[1]
            if api.set_pref then
                api.set_pref('show_ally', S.showAlly == true)
            end
        end

        if formed and g.BeginDisabled ~= nil then
            g.EndDisabled()
        end

        tooltip('Also show what alliances use: Reach, Game state, Tactics, In turn, Fires on its own, the Main tank / Off tank '
            .. 'targets, conditions 5 to 8, the alliance conditions and the Stock Alliance sets. A rule that already has one shows it.'
            .. (formed and '\nOn while you are in an alliance.' or ''))
        if formed then
            same(s(6))
            colored(M.theme.secondary, '(on while you are in an alliance)')
        end
    end
end

-- Action
local function rf_action(r, cat, labelW, label)
    local g = imgui()
    label('Action')
    width(s(160))
    local kinds = {}
    local kindMate = M.mate()
    local kindJob = (S.draft and S.draft.job) or (kindMate and kindMate.job)
    for _, k in ipairs(M.NEW_KINDS) do
        if (not M.LATE_KINDS[k] or M.f22_ready() or r.kind == k) and (not M.CAP_KINDS[k] or M.cap(M.CAP_KINDS[k]) or r.kind == k)
            and (not M.JOB_KINDS[k] or (kindMate and M.kind_job_ok(k, kindMate.job, kindMate.sub)) or r.kind == k)
            and (not M.SMART_ROWS[k] or r.kind == k or #M.smart_rows(k, 0, kindJob, kindMate and kindMate.sub, kindMate and M.sub_cap(kindMate)) > 0)
            and (not M.FIT_JOBS[k] or r.kind == k or M.fit_job_ok(k, kindJob, kindMate and kindMate.sub, kindMate and M.sub_cap(kindMate))) then
            kinds[#kinds + 1] = k
        end
    end

    -- (0.4.9, second review M2) "Magic burst" and "Magic burst (max tier)" are one action with a Highest tier choice next to
    -- it (Any = burst, I-VI = burstcap: the same data as before). On a server without tier caps only Any exists.
    local merged = M.f22_ready()
    if merged then
        for i = #kinds, 1, -1 do
            if kinds[i] == 'burstcap' then
                table.remove(kinds, i)
            end
        end
    end

    local shownKind = (merged and r.kind == 'burstcap') and 'burst' or r.kind
    local kind = combo('##gsq-kind', shownKind, kinds, M.kind_label, function(v) return M.KIND_HELP[v or ''] end)
    if kind ~= shownKind then
        M.set_action(r, kind)
    end

    tooltip(M.KIND_HELP[r.kind or ''] or 'What the squad mate does.')
    if merged and (r.kind == 'burst' or r.kind == 'burstcap') then
        same(s(6))
        width(s(110))
        local tiers = { '0', '1', '2', '3', '4', '5', '6' }
        local cur = r.kind == 'burstcap' and (r.name or '3') or '0'
        local pick = combo('##gsq-burst-tier', cur, tiers, function(v)
            return v == '0' and 'Any tier' or ('Highest ' .. (M.TIER_NAMES[tonumber(v) or 0] or '?'))
        end, function(v)
            return v == '0' and 'The best spell for the burst, any tier.'
                or string.format('Never above tier %s; a lower tier when that one cannot be cast in time.', M.TIER_NAMES[tonumber(v) or 0] or '?')
        end)
        if pick ~= cur then
            if pick == '0' then
                M.set_action(r, 'burst')
            else
                M.set_action(r, 'burstcap', pick)
            end
        end
    end

    name_picker(r, cat, labelW)
    local spellNote = M.action_note(r, cat, M.mate())
    if spellNote then
        if g.SetCursorPosX then
            g.SetCursorPosX(labelW)
        end

        wrapped(M.theme.gold, spellNote)
    end
end

-- Then wait (and From level)
local function rf_wait(r, cat, labelW, label)
    local g = imgui()
    label('Then wait')
    local hasRetry = { r.retry ~= nil and r.retry ~= '' }
    if g.Checkbox('##gsq-retry-on', hasRetry) then
        r.retry = hasRetry[1] and '30' or nil
    end

    tooltip('After the action, this rule is skipped for this many seconds, for every target: not for each monster or party member.')
    if r.retry ~= nil and r.retry ~= '' then
        same()
        width(s(110))
        r.retry = int_input('##gsq-retry', r.retry)
        same(s(3))
        g.Text('seconds before repeating')
    else
        same()
        note('no wait')
    end

    if r.level ~= nil then
        label('From level')
        note(tostring(r.level) .. ' (kept from the saved rule)')
    end
end

-- (0.4.58b, plans; server cap savenow1) a group heading of the selected rule: Who, When, Do, With others
-- (0.4.58d, the owner: "separator lines aren't there between the sections") each group starts with a line across the
-- form and its title under it, as the mockup's .grp (border-top: 1px solid var(--line); margin-top 6px; padding-top 4px;
-- the title in var(--gold), bold). Mapping: --line = theme.border (ImGuiCol_Separator), --gold = theme.gold (heading),
-- margin-top = Spacing before the line, padding-top = ImGui's item spacing after it.
local function plan_group(name, about)
    local g = imgui()
    if g.Spacing then
        g.Spacing()
    end

    with_colors({ { 'ImGuiCol_Separator', M.theme.border } }, function() g.Separator() end)
    heading(name)
    if about then
        same(s(8))
        note(about)
    end
end

-- (0.4.58b, plans) Tactics as chips: the tactics of the plan in use (the server's pln answer), then the names this Rule Set
-- uses that the plan does not have, marked "not in this plan". A click turns a chip from off to "only while", to "not
-- while", and off again (stored as before: tacticsIn / tacticsNot). A tactic is made only in the Squads menu, Plan >
-- Tactics: "New tactic..." opens it there (one place for tactics).
function M.plan_tactic_chips(r, rules)
    local inPlan, out = {}, {}
    for _, name in ipairs(S.planInfo and S.planInfo.tactics or {}) do
        if M.is_tactic_name(name) and not M.is_state_gate(name) and not M.is_reserved_tactic(name) and not inPlan[name] then
            inPlan[name] = true
            out[#out + 1] = { name = name, inPlan = true }
        end
    end

    local used = M.tactic_names(rules or { r })
    for _, name in ipairs(M.tactic_names({ r })) do
        local known = false
        for _, have in ipairs(used) do
            known = known or have == name
        end

        if not known then
            used[#used + 1] = name
        end
    end

    for _, name in ipairs(used) do
        if not inPlan[name] then
            out[#out + 1] = { name = name, inPlan = false }
        end
    end

    return out
end

-- the words of a chip (0.4.58d, the owner's wording): "Only while on: air", "Only while off: burn", "cleave" (not
-- considered); and " (not in this plan)" for a name the plan lacks
function M.plan_chip_text(chip, state)
    return (state == 'in' and 'Only while on: ' or state == 'not' and 'Only while off: ' or '') .. chip.name
        .. (chip.inPlan and '' or ' (not in this plan)')
end

-- (0.4.58d) a chip's tooltip: the three states in words, which one it is in, and what a click makes of it
function M.plan_chip_tip(name, state)
    local now = state == 'in' and ('Now: Only while on: ' .. name .. '. Click: Only while off.')
        or state == 'not' and ('Now: Only while off: ' .. name .. '. Click: not considered.')
        or ('Now: not considered. Click: Only while on.')
    return string.format('Tactic "%s". A click moves the rule to the next of three states:\n'
        .. '- %s (plain chip): not considered; the rule plays whether the tactic is on or off.\n'
        .. '- Only while on: %s (green): in play only while the tactic is on.\n'
        .. '- Only while off: %s (the selected colour): in play only while the tactic is off.\n%s', name, name, name, name, now)
end

-- (0.4.58d) a chip's colours by state, as the mockup's tactic buttons: in = button.lit (--on, white text), not =
-- button.selb (--sel, white text), neutral = the plain button (--btn). --on = theme.on, --sel = theme.tabSel.
function M.plan_chip_colors(state)
    local white = { 1.0, 1.0, 1.0, 1.0 }
    if state == 'in' then
        return { { 'ImGuiCol_Button', M.theme.on }, { 'ImGuiCol_ButtonHovered', M.theme.onHi or times(M.theme.on, 1.2) },
                 { 'ImGuiCol_ButtonActive', M.theme.onHi or times(M.theme.on, 1.2) }, { 'ImGuiCol_Text', white } }
    elseif state == 'not' then
        return { { 'ImGuiCol_Button', M.theme.tabSel }, { 'ImGuiCol_ButtonHovered', times(M.theme.tabSel, 1.25) },
                 { 'ImGuiCol_ButtonActive', times(M.theme.tabSel, 1.25) }, { 'ImGuiCol_Text', white } }
    end

    return {}
end

local function plan_tactics(r, labelW, label)
    local g = imgui()
    label('Tactics')
    tooltip('A tactic is a phase of a fight you turn on with a call (/p tactic air) or a pinned chip on the orders bar. A rule '
        .. '"Only while on" a tactic is in play only while it is on; "Only while off" keeps it out while it is on. A rule with no '
        .. 'tactic is always in play. Click a chip to move it through its three states. The tactics are the plan\'s: make and '
        .. 'name them in the Squads menu, Plan > Tactics.')
    local planName = S.planInfo and S.planInfo.name or nil
    local rules = S.draft and S.draft.rules or { r }
    for i, chip in ipairs(M.plan_tactic_chips(r, rules)) do
        local state = M.tactic_state(r, chip.name)
        local list = M.plan_chip_colors(state)
        if not chip.inPlan and state == nil then
            list[#list + 1] = { 'ImGuiCol_Text', M.theme.warn or M.theme.gold }
        end

        local clicked = false
        with_colors(list, function()
            clicked = g.Button(M.plan_chip_text(chip, state) .. '##gsq-ptac' .. i, { 0, 0 })
        end)
        if clicked then
            if state == nil and not M.tactic_fits(rules, chip.name) then
                say(string.format('A Rule Set can name at most %d tactics.', M.MAX_TACTICS), false)
            else
                M.set_tactic_state(r, chip.name, state == nil and 'in' or (state == 'in' and 'not' or nil))
            end
        end

        local where = chip.inPlan and '' or string.format('\n\nNot in this plan: %s has no tactic "%s", so it is never on while '
            .. 'this plan is in use. Another plan may have it (a Rule Set serves every plan).', planName and ('the plan ' .. planName)
            or 'the plan in use', chip.name)
        tooltip(M.plan_chip_tip(chip.name, state) .. where)
        same(s(6))
    end

    if S.planInfo == nil or S.planInfo.tactics == nil then
        note(S.planInfo and S.planInfo.error and '(the plan\'s tactics are not known)' or '(reading the plan\'s tactics...)')
        same(s(6))
    end

    if g.Button('New tactic...##gsq-ptac-new', { 0, 0 }) then
        M.to_squads('tactics')
    end

    tooltip('Make a tactic in the Squads menu, Plan > Tactics: it opens there. Its name then appears here as a chip.')
end

-- (0.4.58b, plans; server cap savenow1) the selected rule in four labelled groups. The fields are the release's (the rf_
-- functions above); what changes is their order, and that nothing is behind a tick: Reach, the tank targets, conditions 5 to
-- 8, the alliance conditions, Game state and Turns are always there (M.ally_fields), and every condition is listed
-- (condition_editor greys the ones that can never be true here).
local function plan_rule_fields(r, cat, labelW, label)
    local g = imgui()
    plan_group('Who')
    rf_target(r, cat, labelW, label)
    rf_roles(r, cat, labelW, label)
    rf_reach(r, cat, labelW, label)
    plan_group('When')
    rf_conditions(r, cat, labelW, label)
    rf_state(r, cat, labelW, label)
    plan_group('Do')
    rf_action(r, cat, labelW, label)
    rf_wait(r, cat, labelW, label)
    label('Options')
    rf_ticks(r, cat, labelW, label)
    if g.NewLine then
        g.NewLine()
    end

    plan_group('With others', 'tactics and turns')
    plan_tactics(r, labelW, label)
    if g.NewLine then
        g.NewLine()
    end

    if M.ally_fields() or r.turn or r.free2hr then
        label('Turns')
        rf_turns(r, cat, labelW, label)
        if g.NewLine then
            g.NewLine()
        end
    end
end

local function rule_editor(d, r, cat, readonly)
    local g = imgui()
    local labelW = s(100)
    local function label(text)
        -- the label, vertically centred on its control, then the control at a fixed x position (one aligned column)
        label_text(text)
        g.SameLine(labelW)
    end

    local why = M.protected(r, cat)
    if why then
        wrapped(M.theme.bad, 'This rule cannot be changed here: ' .. why .. '. It is kept exactly as it is.')
        wrapped(M.theme.secondary, 'You can still switch it on or off and move it.')
        return
    end

    local disabled = readonly and g.BeginDisabled ~= nil
    if disabled then
        g.BeginDisabled(true)
    end

    -- (0.4.73) an action the Rule Set's job does not have: said over the rule's fields
    if not readonly then
        local cannot, refused = M.rule_job_mark(r, d, cat, M.mate())
        if cannot then
            wrapped(refused and M.theme.bad or M.theme.gold, cannot .. (refused and '. The server does not save the Rule Set with it.' or '. It can be saved, but it is never used.'))
        end
    end

    local before = M.encode_rule(r)
    scoped(nil, function() if disabled then g.EndDisabled() end end, function()

    if M.plan_path() then
        plan_rule_fields(r, cat, labelW, label) -- (0.4.58b: Who, When, Do, With others)
    else
        rf_target(r, cat, labelW, label)
        rf_roles(r, cat, labelW, label)
        rf_reach(r, cat, labelW, label)
        rf_conditions(r, cat, labelW, label)
        rf_state(r, cat, labelW, label)
        rf_ticks(r, cat, labelW, label)
        rf_turns(r, cat, labelW, label)
        rf_tactics(r, cat, labelW, label)
        rf_more(r, cat, labelW, label)
        rf_action(r, cat, labelW, label)
        rf_wait(r, cat, labelW, label)
    end
    end)

    if readonly then
        -- (without BeginDisabled the controls still move; nothing may change)
        local back = M.decode_rule(before)
        for k in pairs(r) do
            r[k] = nil
        end

        for k, v in pairs(back) do
            r[k] = v
        end
    elseif M.encode_rule(r) ~= before then
        d.dirty, S.checks = true, {}
    end
end
-- The rule list: order, on/off, a readable line per rule, the selected one highlighted
local function rule_list(d, cat, readonly, height)
    local g = imgui()
    child('##gsq-rules', { 0, height }, function()
        if #d.rules == 0 then
            note('No rules yet. Press Add rule.')
        end

        -- (0.4.55) held rows stand at their places among the rules, greyed and without a number: they are no rule of
        -- this editor (it cannot select, change, move or delete them), the server keeps them
        for _, row in ipairs(M.rows_in_order(d)) do
            if row.held then
                g.PushID(string.format('gsq-held-%d', row.held.pos))
                scoped(nil, function() g.PopID() end, function()
                    colored(M.theme.muted, '[held]')
                    tooltip(string.format('This row %s.', M.HELD_WORDS))
                    same()
                    with_colors({ { 'ImGuiCol_Text', M.theme.muted } }, function()
                        if g.Selectable(string.format('%s##held', row.held.text), false) then
                            say(M.HELD_REFUSE, false)
                        end
                    end)
                    tooltip(string.format('%s: %s.', row.held.text, M.HELD_WORDS))
                    wrapped(M.theme.muted, string.format('      %s', M.HELD_WORDS))
                end)
            else
            local i, r = row.i, row.r
            g.PushID('gsq-rule-' .. i)
            scoped(nil, function() g.PopID() end, function()
            if r.opaque then
                colored(M.theme.bad, '[kept]')
                tooltip('This rule uses options this editor cannot show. It is kept exactly as it is.')
            else
                local on = { r.on ~= false }
                if g.Checkbox('##on', on) and not readonly then
                    r.on = on[1]
                    d.dirty = true
                end

                tooltip(r.on ~= false and 'On: the mate uses this rule.' or 'Off: skipped.')
            end

            same()
            local text = string.format('%d. %s', i, M.rule_short(r, cat)) -- (compact; the full wording is the tooltip)
            local full = string.format('%d. %s', i, M.rule_summary(r, cat))
            local selected = S.sel == i
            local list = row_colors(selected)
            list[#list + 1] = { 'ImGuiCol_Text', r.on == false and M.theme.muted or nil }
            with_colors(list, function()
                if g.Selectable(text .. '##sel', selected) then
                    S.sel = i
                end
            end)
            row_outline(selected)

            tooltip(full) -- (the full wording, also when the panel is too narrow for the line)
            if S.checks[i] then
                wrapped(M.theme.bad, 'Rule ' .. i .. ' is left out for this mate now: ' .. M.readable(S.checks[i]))
            end

            -- (0.4.73) an action the Rule Set's job does not have (a rule pasted from another job's set, mostly)
            local cannot, refused = nil, nil
            if not readonly and r.on ~= false then
                cannot, refused = M.rule_job_mark(r, d, cat, M.mate())
            end

            if cannot then
                colored(refused and M.theme.bad or M.theme.gold, '      ' .. cannot)
                tooltip(refused and 'The server does not save a Rule Set with this rule: change its action, or remove the rule.'
                    or 'The rule can be saved, but it is never used: the job has no such action. Change its action, or remove the rule.')
            end

            -- (0.4.40) what the rule is doing now, under it (only the set the member runs, without unsaved changes)
            local status = r.on ~= false and not r.opaque and M.rule_status(i) or nil
            local short, tone, long
            if status then
                short, tone, long = M.rule_status_text(r, status, cat)
            end

            if short then
                colored(tone == 'ok' and M.UI.states(M.theme).active or tone == 'gold' and M.theme.gold or M.theme.muted, '      ' .. short)
                tooltip(long)
            end
            end)
            end
        end
    end)
end

-- (0.3.1) layout helpers: one row's height, the cursor (to measure what a block took last frame), a child without border
local function row_h()
    local g = imgui()
    if g.GetFrameHeightWithSpacing then
        local h = g.GetFrameHeightWithSpacing()
        if type(h) == 'number' and h > 0 then
            return h
        end
    end

    return s(24)
end

local function cursor_y()
    local g = imgui()
    if g.GetCursorPosY then
        local y = g.GetCursorPosY()
        if type(y) == 'number' then
            return y
        end
    end

    return nil
end

local function plain_child(id, size, fn)
    local g = imgui()
    local shown = g.BeginChild(id, size, rawget(_G, 'ImGuiChildFlags_None') or 0)
    scoped(nil, function() g.EndChild() end, function()
        if shown then
            fn()
        end
    end)
end

S.layout = S.layout or {}

-- (0.4.39, Discord Jaymz "expandable gambit window") the rule list's height can be dragged: 2 to 32 rows, 0 = automatic
M.LIST_ROWS_MIN, M.LIST_ROWS_MAX = 2, 32

function M.clamp_list_rows(v)
    local n = math.floor((tonumber(v) or 0) + 0.5)
    if n <= 0 then
        return 0
    end

    return math.max(M.LIST_ROWS_MIN, math.min(M.LIST_ROWS_MAX, n))
end

-- the rows a dragged height stands for (the nearest whole row, at least 2)
function M.list_rows_for_height(h, rowH)
    local rows = math.floor(((tonumber(h) or 0) - s(10)) / math.max(1, rowH or 1) + 0.5)
    return math.max(M.LIST_ROWS_MIN, math.min(M.LIST_ROWS_MAX, rows))
end

-- a list's height from its rows: just its rows for a short list (at least minRows), at most `maxH` (then it scrolls
-- in its own child)
function M.list_height(rows, rowH, maxH, minRows)
    local want = math.max(rows, minRows or 1, 1) * rowH + s(10)
    return math.floor(math.min(want, maxH))
end

-- (0.3.1 polish) the rule list's height, in whole rows: its rules plus a little room to add more (2 rows, up to 8 in all;
-- at least 4), so a short set gets a usable list without many empty rows and a longer one grows with its rules - as far
-- as the free space goes (the right side minus what the editor below needs, `rest`). With more rules than that it
-- scrolls in its own child (32 rules), never below 4 rows (or its rules, when fewer); the outer side scrolls then.
-- (0.4.39) userRows: the height the player dragged the list to (rows; 0 or nil = the automatic height above). It is kept
-- as it is, also taller than the free space: then the right side scrolls and the rule editor is below the list.
function M.rule_list_height(nRules, rowH, bodyH, rest, userRows)
    local pad = s(10)
    local own = M.clamp_list_rows(userRows)
    if own > 0 then
        return math.floor(own * rowH + pad), own
    end

    local spareRows = math.floor((bodyH - rest - s(8) - pad) / rowH)
    local rows = math.max(nRules, math.min(8, math.max(4, nRules + 2)))
    rows = math.min(rows, math.max(spareRows, math.min(math.max(nRules, 1), 4)))
    return math.floor(math.max(rows, 1) * rowH + pad), rows
end

-- (0.4.39, Discord Jaymz "expandable gambit window") the bar under the rule list: drag it down for a taller list (all the
-- rules at once), up for a shorter one; double-click: back to the automatic height. The height is kept in the add-on's
-- settings (list_rows) when the drag ends. Only ImGui's own calls, as the Rule Set column's divider (U.splitter); without
-- them it is a plain bar and nothing changes.
-- (0.4.58d, the owner: "sometimes it drags the whole window and sometimes it drags the rule list") plan: the plans path.
-- The cause: the release's bar is 6 px high, and ImGui moves the whole window when a drag starts on an empty part of it
-- (a child's background counts: the window is movable from anywhere). A press a pixel or two off that thin bar, or in the
-- item spacing around it, started a window move instead. On the plans path the bar is a real control of 14 px with a
-- visible grip (two short lines in its middle, theme.secondary), the mouse is captured by it while it is
-- held (a Button: IsItemActive), and while it is hovered or held the window is not movable at all (M.hold_window, read
-- by Gambits.lua for the window's ImGuiWindowFlags_NoMove on the next frame).
local function list_grip(height, plan)
    local g = imgui()
    local st = U.states(M.theme)
    local barH = plan and s(14) or s(6)
    local ok = false
    local colors = plan and { { 'ImGuiCol_Button', M.theme.border }, { 'ImGuiCol_ButtonHovered', times(M.theme.border, 1.6) },
                              { 'ImGuiCol_ButtonActive', M.theme.gold } }
        or { { 'ImGuiCol_Button', M.theme.border }, { 'ImGuiCol_ButtonHovered', st.hover }, { 'ImGuiCol_ButtonActive', st.rowFill } }
    with_colors(colors, function()
        ok = pcall(g.Button, '##gsq-list-grip', { available(), barH })
    end)
    if not ok then
        return
    end

    local hot = false
    if g.IsItemHovered then
        local okH, h = pcall(g.IsItemHovered)
        hot = okH and h == true
    end

    local active = false
    if g.IsItemActive then
        local okA, a = pcall(g.IsItemActive)
        active = okA and a == true
    end

    if plan then
        S.gripHot = S.gripHot or hot or active
        M.grip_marks()
    end

    if (hot or active) and g.SetMouseCursor and rawget(_G, 'ImGuiMouseCursor_ResizeNS') ~= nil then
        pcall(g.SetMouseCursor, rawget(_G, 'ImGuiMouseCursor_ResizeNS'))
    end

    tooltip('Drag to make the rule list taller or shorter. Double-click: back to the automatic height.')

    if hot and g.IsMouseDoubleClicked then
        local okD, dbl = pcall(g.IsMouseDoubleClicked, 0)
        if okD and dbl == true then
            S.grip, S.listRows = nil, 0
            if api.set_pref then
                api.set_pref('list_rows', 0)
            end
            return
        end
    end

    if active and g.GetMouseDragDelta and g.ResetMouseDragDelta then
        S.grip = S.grip or { h = height }
        local okM, a, b = pcall(g.GetMouseDragDelta, 0, 0)
        local dy = okM and (type(a) == 'table' and tonumber(a[2] or a.y) or tonumber(b)) or nil
        if dy ~= nil and dy ~= 0 then
            S.grip.h = S.grip.h + dy
            pcall(g.ResetMouseDragDelta, 0)
            S.listRows = M.list_rows_for_height(S.grip.h, row_h())
        end
    elseif not active and S.grip ~= nil then
        -- the drag is over: the height is kept
        S.grip = nil
        if api.set_pref then
            api.set_pref('list_rows', S.listRows or 0)
        end
    end
end
M._list_grip = list_grip

-- (0.4.58d) the grip's look: two short lines across the middle of the bar just drawn (the item's rectangle), so it reads
-- as something to take hold of. Only calls this file already uses (GetItemRectMin / Max, the window's draw list through
-- U.frame); without them the bar is plain.
function M.grip_marks()
    local g = imgui()
    if not (g.GetItemRectMin and g.GetItemRectMax) then
        return false
    end

    local function point(fn)
        local ok, a, b = pcall(fn)
        if not ok or a == nil then
            return nil
        end

        if type(a) == 'table' then
            return tonumber(a[1] or a.x), tonumber(a[2] or a.y)
        end

        return tonumber(a), tonumber(b)
    end

    local x1, y1 = point(g.GetItemRectMin)
    local x2, y2 = point(g.GetItemRectMax)
    if not (x1 and y1 and x2 and y2) then
        return false
    end

    local w = s(28)
    local cx, cy = math.floor((x1 + x2 - w) / 2), math.floor((y1 + y2) / 2)
    local c = M.theme.secondary
    local one = U.frame(g, cx, cy - s(2), w, 1, c, nil, 0)
    local two = U.frame(g, cx, cy + s(1), w, 1, c, nil, 0)
    return one and two
end

-- (0.4.58d) true while the rule list's resize bar was hovered or held in the last frame drawn: Gambits.lua then opens the
-- window with ImGuiWindowFlags_NoMove, so a drag that starts on or at the bar can only resize the list
function M.hold_window()
    return S.gripHot == true -- (set while the last frame was drawn; M.draw clears it at the start of the next)
end

-- (0.3.3) Export: the open Rule Set's share code, read-only, with one Copy button. Import: paste a code, Preview, Import
-- as New Rule Set. No files: a code is pasted and copied like any text.
function M.code_for_draft(d)
    S.io = S.io or {}
    local key = d and table.concat({ tostring(d.job), tostring(d.name), table.concat(encodings(d.rules or {}), ';') }, '|') or ''
    key = key .. '|' .. table.concat({ M.smnset_words(d and M.smnset_of(d) or nil) }, '|') -- (0.4.73)
    if S.io.codeKey ~= key or M.smnset_waits(d) then
        S.io.codeKey = key
        S.io.code, S.io.codeWhy = M.export_code(d)
    end

    return S.io.code, S.io.codeWhy
end

local function io_panel(mate)
    local g = imgui()
    S.io = S.io or {}
    local io_ = S.io
    local w = math.max(s(200), available() - s(4))
    local readOnly = rawget(_G, 'ImGuiInputTextFlags_ReadOnly') or 0
    g.Separator()
    if S.ioOpen == 'export' then
        heading('Export')
        local d = S.draft
        if d == nil then
            wrapped(M.theme.secondary, 'Open a Rule Set first (click one above, or make a new one).')
        else
            wrapped(nil, string.format('"%s"  -  %s, %d rules%s', tostring(d.name), tostring(d.job), #d.rules,
                d.dirty and '  (with your unsaved changes, as shown)' or ''))
            local code, why = M.code_for_draft(d)
            if code == nil then
                wrapped(M.theme.bad, 'No share code: ' .. tostring(why))
            else
                local buf = { code }
                if g.InputTextMultiline then
                    g.InputTextMultiline('##gsq-io-code', buf, #code + 1, { w, s(48) }, readOnly)
                else
                    width(w)
                    g.InputText('##gsq-io-code', buf, #code + 1, readOnly)
                end

                tooltip('The whole Rule Set as one code (' .. #code .. ' characters). Anyone with Gambits can import it.')
                local clicked = false
                with_colors({ { 'ImGuiCol_Button', M.theme.goGold }, { 'ImGuiCol_ButtonHovered', times(M.theme.goGold, 1.15) },
                              { 'ImGuiCol_Text', M.theme.goText } }, function()
                    clicked = button('Copy Share Code##gsq-io-copy', s(150))
                end)
                if clicked then
                    M.copy_code(code)
                end

                tooltip('Copies the code. Paste it into Discord or a message; the other player pastes it into Import.')
                if (S.io.partnersLeft or 0) > 0 then -- (0.4.73)
                    wrapped(M.theme.secondary, 'The skillchain partner\'s name is left out of the code: there it is "anyone".')
                end

                if (S.io.membersLeft or 0) > 0 then -- (0.4.73, 2026-12-31)
                    wrapped(M.theme.warn or M.theme.gold, M.members_left_text(S.io.membersLeft))
                end
            end
        end
    else
        heading('Import')
        wrapped(M.theme.secondary, 'Paste a share code (Ctrl+V), then Preview Import.')
        local buf = { io_.text or '' }
        if g.InputTextMultiline then
            g.InputTextMultiline('##gsq-io-text', buf, M.IO_MAX_TEXT + 1, { w, s(60) })
        else
            width(w)
            g.InputText('##gsq-io-text', buf, M.IO_MAX_TEXT + 1)
        end

        if buf[1] ~= io_.text then
            io_.text, io_.preview, io_.problems = buf[1], nil, nil
        end

        if button('Preview Import##gsq-io-preview') then
            local catJob = mate and S.cat and mate.job or nil
            io_.preview, io_.problems = M.parse_import(io_.text, S.cat, catJob)
            if io_.preview then io_.problems = nil end
        end

        tooltip('Reads the code (data only) and shows the Rule Set. Nothing changes yet.')
        if io_.preview then
            same_if_fits(s(190))
            if button('Import as New Rule Set##gsq-io-import') then
                M.import_apply(io_.preview)
                io_.preview, io_.text = nil, ''
            end

            tooltip('Opens it in the editor as a NEW Rule Set, not saved and not assigned. Your saved sets are not changed.')
        end

        if io_.problems then
            for _, why in ipairs(io_.problems) do
                wrapped(M.theme.bad, 'Not imported: ' .. tostring(why))
            end
        elseif io_.preview then
            local d = io_.preview.draft
            wrapped(M.theme.ok, string.format('"%s"  -  %s, %d rules', d.name, d.job, #d.rules))
            if mate and d.job ~= mate.job then
                wrapped(M.theme.gold, string.format('This is a %s Rule Set: after Save it is listed for %s squad mates, not for %s (%s).',
                    d.job, d.job, mate.name, mate.job))
            end

            for i, r in ipairs(d.rules) do
                wrapped(r.on == false and M.theme.secondary or nil, string.format('%d. %s%s', i, M.rule_summary(r, S.cat),
                    r.on == false and '  (off)' or ''))
            end

            for _, w2 in ipairs(io_.preview.warnings or {}) do
                wrapped(M.theme.gold, w2)
            end
        end
    end

    if button('Close##gsq-io-close') then
        S.ioOpen = nil
        S.io = { text = '' }
    end
end
-- (0.3.5) What a Rule Set is to the selected mate, for its row in the list: a word, a text colour, a tooltip line.
--   active       the SERVER reports that the mate runs it now (green). Never said from the choice alone.
--   Apply needed chosen for the mate, the mate is out and does not run it (the theme's warning colour)
--   next call    chosen for the mate, which is not called
--   chosen       chosen, on a server that does not report what a mate runs, or while that is being checked
function M.set_mark(num, mate)
    local st = M.UI.states(M.theme)
    local live = M.cap('live') and mate.live or nil
    local sure = live ~= nil and not S.liveUnsure and not S.liveFailed
    if sure and live.state == 'set' and live.num == num then
        return 'active', st.active, string.format('Active: the server reports that %s runs this set now.', mate.name)
    end

    if num ~= mate.chosen then
        if sure and live.state == 'pending' and live.num == num then
            return 'still running', st.warn, string.format('%s still runs this set from its last call; another one is chosen. Apply calls %s again.', mate.name, mate.name)
        end

        return nil
    end

    if not sure then
        return 'chosen', nil, string.format('Chosen for %s.%s', mate.name, live == nil and ' This server does not report what a mate runs.' or ' What it runs is being checked.')
    elseif not mate.out or live.state == 'off' then
        return 'next call', st.secondary, string.format('Chosen for %s: used when %s is called.', mate.name, mate.name)
    elseif live.state == 'addon' then
        return 'chosen', nil, string.format('Chosen for %s, but an add-on runs %s.', mate.name, mate.name)
    end

    return 'Apply needed', st.warn, string.format('Chosen for %s, which does not run it now. Apply calls %s again.', mate.name, mate.name)
end

-- (0.3.5) The second line of the status area: what the selected mate RUNS, in the server's words. text, tone.
function M.running_line(m, d)
    local live = M.cap('live') and m.live or nil
    local function name(num)
        return num ~= 0 and M.set_label(num) or M.defaults_word()
    end

    -- (0.4.43) the built-in set it runs (the Stock Alliance set in a formed alliance), and whether the plan in use chose it
    local builtin = m.builtin == 'alliance' and M.cap('allyset1') and 'Stock Alliance set' or M.defaults_word()
    local planNote = m.fromPlan and '  (chosen by the plan in use)' or ''
    if live == nil then
        return 'not reported by this server' .. (m.chosen > 0 and ('  (chosen: ' .. name(m.chosen) .. ')') or ''), 'note'
    elseif S.liveUnsure then
        return 'checking...', 'note'
    elseif S.liveFailed then
        return 'not confirmed: the server did not answer', 'gold'
    elseif live.state == 'off' or not m.out then
        return 'nothing: not called.  Next call: ' .. name(m.chosen), 'note'
    elseif live.state == 'set' then
        local other = d ~= nil and d.num ~= live.num
        return name(live.num) .. (live.dropped > 0 and string.format('  (%d rule%s skipped)', live.dropped, live.dropped == 1 and '' or 's') or '')
            .. planNote .. (other and '   - not the set open here' or ''), 'ok'
    elseif live.state == 'job' then
        return builtin .. planNote, 'text'
    elseif live.state == 'fallback' then
        return builtin .. '  (the chosen Rule Set is not used)', 'bad'
    elseif live.state == 'pending' then
        return name(live.num) .. '   - Apply needed for: ' .. name(m.chosen), 'gold'
    elseif live.state == 'addon' then
        return 'rules of an add-on (not Squads, not Rule Sets)', 'note'
    end

    return 'not reported for this call', 'note'
end

-- (0.4.6) "Show": this mate's job (the normal panel) or another job's Rule Sets, read-only
local function browse_picker(mate)
    local current = S.browse and S.browse.job or mate.job
    width(s(170))
    local pick = combo('##gsq-browse', current, M.BROWSE_JOBS, function(j)
        return j == mate.job and ('Show: ' .. j .. ' (this mate)') or ('Show: ' .. j .. ' (read-only)')
    end, function(j)
        return j == mate.job and ('The ' .. j .. ' Rule Sets ' .. mate.name .. ' can use now.')
            or ('Look at the ' .. j .. ' Rule Sets. Nothing can be changed there; a ' .. j .. ' set applies when ' .. mate.name .. ' is ' .. j .. '.')
    end)
    if pick ~= current then
        M.browse_start(pick, mate.job)
    end
end

local function browse_panel(mate, panelH)
    local g = imgui()
    local b = S.browse
    heading(b.job .. ' Rule Sets (read-only)')
    wrapped(M.theme.gold, string.format('Shown for %s. %s is %s now: a %s set applies when %s is %s.', b.job, mate.name,
        mate.job, b.job, mate.name, b.job))
    if b.error then
        wrapped(M.theme.bad, 'Could not load: ' .. tostring(b.error))
    elseif b.loading == 'sets' then
        note('Loading...')
    end

    local sets = b.sets or {}
    local listH = M.list_height(#sets, row_h(), math.max(s(80), (panelH or s(400)) * 0.35), 3)
    child('##gsq-browse-sets', { 0, listH }, function()
        if b.sets ~= nil and #sets == 0 then
            wrapped(M.theme.secondary, 'No ' .. b.job .. ' Rule Sets.')
        end

        for _, set in ipairs(sets) do
            local selected = b.num == set.num
            with_colors(row_colors(selected), function()
                if g.Selectable(string.format('%d  %s##gsq-bset-%d', set.num, set.name, set.num), selected) and not selected then
                    M.browse_open(set.num)
                end
            end)
            row_outline(selected)
            tooltip(string.format('Rule Set %d: %s\n%d rules. Click to read its rules.', set.num, set.name, set.rules or 0))
        end
    end)

    if b.loading == 'set' then
        note('Loading the rules...')
    elseif b.rules then
        -- (0.4.12, the owner) the rules open in the editor panel on the right, every detail shown, nothing can be changed
        wrapped(M.theme.secondary, string.format('%s: %s, shown on the right (read-only).', b.hdr and b.hdr.name or '?',
            M.count_words(#b.rules, 'rule')))
    end

    if button('Back to ' .. mate.job .. '##gsq-browse-back') then
        S.browse = nil
    end
end
M.browse_panel = browse_panel

-- the Starter button or list, and a Summoner starter's settings offered for the mate (moved here from sets_panel in
-- 0.4.58b, as it was: both windows draw it)
local function starter_controls(mate, stockT)
    local starterNote = '\n\nOptional: it only fills a new, unsaved Rule Set to look at and change. Saving, assigning and '
        .. 'applying stay your choice. Once assigned, a Rule Set replaces ' .. mate.name .. '\'s usual job rules; the built-in '
        .. 'rules are never changed and "Restore default job rules" goes back to them.'
    local function use_template(i)
        local made, why = M.new_from_template(mate.job, i, S.cat)
        if made == nil then
            say(why, false)
        end

        -- (2026-12-06, r65) Stock Summoner: its Summoner settings are offered for this mate (put on only with the button)
        local t = M.starters_for(mate.job)[i]
        S.smnPreset = (made ~= nil and t and t.smnSettings and mate.job == 'SMN' and M.cap('smn') and M.squad_sections(mate))
            and { slot = mate.slot, name = t.name, preset = t.smnSettings } or nil
        S.sel = 1
    end

    local tpls = M.starters_for(mate.job)
    if #tpls == 1 and tpls[1] == stockT then
        -- (0.4.23) the Stock set is the first row of the list: no Starter button for it
        S.smnPreset = S.smnPreset
    elseif #tpls == 1 then
        same_if_fits(s(150))
        if button('Starter: ' .. tpls[1].name .. '##gsq-tpl1') then
            use_template(1)
        end

        tooltip(tpls[1].about .. starterNote)
    elseif #tpls > 1 then
        -- (0.3.1) several starters for a job (THF): one dropdown, each entry's description as its tooltip
        same_if_fits(s(190))
        width(s(190))
        local idx = {}
        for i = 1, #tpls do
            idx[i] = i
        end

        local pick = combo('##gsq-tpl', 0, idx, function(i) return tpls[i] and ('Starter: ' .. tpls[i].name) or 'Starter...' end,
            function(i) return tpls[i] and tpls[i].about end)
        if pick ~= 0 and tpls[pick] then
            use_template(pick)
        end

        tooltip('A starting point for a new ' .. mate.job .. ' Rule Set (' .. #tpls .. ' to choose from).' .. starterNote)
    elseif mate.job == 'SMN' and M.cap('smn') and M.SMN_STARTERS[1] and M.squad_sections(mate) then
        -- (F13) a Summoner's starter: avatar settings and pact rules (a Rule Set has no pet actions), shown in the Summoner
        -- section below as an unsaved starter. Saving it is your choice; Rule Sets and assignments are never touched.
        same_if_fits(s(170))
        if button('Starter: ' .. M.SMN_STARTERS[1].name .. '##gsq-tpl-smn') then
            M.smn_use_starter(mate, 1)
        end

        tooltip(M.SMN_STARTERS[1].about .. '\n\nOptional: it opens in the Summoner section below as an unsaved starter to look '
            .. 'at and change. Saving puts its settings and pact rules on ' .. mate.name .. ' (replacing ' .. mate.name
            .. '\'s pact rules); Rule Sets and their assignments are not changed.')
    end

    if S.smnPreset and S.smnPreset.slot == mate.slot then
        wrapped(M.theme.secondary, M.smn_preset_text(S.smnPreset))
        if button('Apply to ' .. mate.name .. '##gsq-smn-preset') then
            M.smn_apply_preset(mate.slot, S.smnPreset.preset)
            S.smnPreset = nil
        end

        tooltip('Puts these Summoner settings on ' .. mate.name .. ' now (its other Summoner settings and pact rules stay). '
            .. 'The Rule Set itself is saved and assigned as usual.')
        same_if_fits(s(90))
        if button('Not now##gsq-smn-preset-no') then
            S.smnPreset = nil
        end
    end
end

-- (0.4.58b, plans; server cap savenow1) what "Use for <member>" would choose: the set open in the editor. -> the number to
-- send (0 = the Stock set, M.ALLY_NUM = the Stock Alliance set, else the player's set), or nil and why it cannot now
function M.use_for_target(d, m)
    if d == nil or m == nil then
        return nil, 'Open a Rule Set first.'
    elseif d.job ~= m.job then
        return nil, string.format('This is a %s Rule Set; %s is %s.', tostring(d.job), m.name, M.jobs_text(m))
    end

    local num
    if d.stockView and not d.dirty then
        num = d.allianceView and M.ALLY_NUM or 0
    elseif (d.num or 0) <= 0 then
        return nil, 'Save it first: a Rule Set is used once it is saved.'
    elseif d.dirty then
        return nil, 'It has changes that are not saved: Save first (a member runs the saved rules).'
    else
        num = d.num
    end

    if (m.chosen or 0) == num then
        return nil, string.format('%s runs it already.', m.name)
    end

    return num, nil
end

-- (0.4.58b) Use for <member>: "!squad ruleset <slot> <num|alliance|off>", the word the release's Assign sends; on this
-- server it also writes the plan in use (for that member and its main job), and the member takes it at once (no Apply)
function M.use_for(m, num)
    if S.planInfo ~= nil then
        S.planInfo.key = nil -- (the plans that use the set are asked again)
    end

    return M.assign(m.slot, (num ~= nil and num ~= 0) and num or nil, false, true)
end

local function plan_set_buttons(mate, sel, stockT)
    local g = imgui()
    local d = S.draft
    local want, whyNot = M.use_for_target(d, mate)
    local planName = S.planInfo and S.planInfo.name or nil
    local off = (want == nil or M.busy()) and g.BeginDisabled ~= nil
    local clicked = false
    if off then
        g.BeginDisabled(true)
    end

    scoped(nil, function() if off then g.EndDisabled() end end, function()
        local function draw()
            clicked = button('Use for ' .. mate.name .. '##gsq-usefor')
        end

        if want ~= nil then
            with_colors({ { 'ImGuiCol_Button', M.theme.goGold }, { 'ImGuiCol_ButtonHovered', times(M.theme.goGold, 1.15) },
                          { 'ImGuiCol_Text', M.theme.goText } }, draw)
        else
            draw()
        end
    end)
    tooltip(string.format('%s runs the set open on the right, from now on, kept in the plan %s for %s. It takes the rules '
        .. 'where it stands.', mate.name, planName or 'in use', M.jobs_text(mate)) .. (whyNot and ('\n\n' .. whyNot) or ''))
    if clicked and want ~= nil then
        M.use_for(mate, want)
    end

    same_if_fits(s(50))
    if button('New##gsq-new') then
        M.new_set(mate.job)
        S.sel = 1
    end

    tooltip('A new ' .. mate.job .. ' Rule Set (kept only when you press Save).')
    starter_controls(mate, stockT)
    if sel and S.ioOpen == nil then
        same_if_fits(s(90))
        if button('Duplicate##gsq-copy') then
            M.open_set(sel.num, true)
            S.sel = 1
        end

        tooltip('A new set of your own with the same rules (kept only when you press Save). To share this set, use Export.')
    end

    if button('Export##gsq-io-export') then
        S.ioOpen = S.ioOpen ~= 'export' and 'export' or nil
    end

    tooltip('A share code for the Rule Set open in the editor, to copy into Discord or a message.')
    same_if_fits(s(70))
    if button('Import##gsq-io-import-open') then
        S.ioOpen = S.ioOpen ~= 'import' and 'import' or nil
    end

    tooltip('Paste a share code someone gave you: it becomes a new Rule Set (not saved, not used by anyone).')
    if sel and string.find(sel.flags, 'o', 1, true) and not string.find(sel.flags, 'r', 1, true) then
        same_if_fits(s(110))
        if S.confirmDelete == sel.num then
            with_colors({ { 'ImGuiCol_Button', M.theme.bad }, { 'ImGuiCol_ButtonHovered', times(M.theme.bad, 1.15) } }, function()
                if button('Really delete?##gsq-del2') then
                    S.confirmDelete = nil
                    M.delete_set(sel.num, sel.rev)
                end
            end)
            wrapped(M.theme.warn or M.theme.gold, M.delete_confirm_text(sel.num))
        elseif button('Delete##gsq-del') then
            S.confirmDelete = sel.num
        end
    end

    if S.ioOpen then
        io_panel(mate)
    end

    if S.confirmOpen then
        wrapped(M.theme.gold, string.format('"%s" has unsaved changes. Open %s anyway? Your changes are kept as the unsaved draft.',
            S.draft and S.draft.name or '?', M.set_label(S.confirmOpen)))
        if button('Open it##gsq-confirm-open') then M.confirm_open(true) end
        same_if_fits(s(110))
        if button('Keep editing##gsq-confirm-keep') then M.confirm_open(false) end
    end

    -- the plans that use the set being edited: a change to its rules shows in each of them
    local uses = M.plan_uses_text(d)
    if uses then
        wrapped(M.theme.secondary, uses)
    end

    g.Separator()
    heading('Check and reset')
    if sel then
        local checkLabel = mate.out and 'Check' or ('Check (' .. mate.name .. ' not out)')
        if button(checkLabel .. '##gsq-check') then M.check_set(mate.slot, sel.num) end
        tooltip('Which rules ' .. mate.name .. ' would leave out now, and why. The server checks with ' .. mate.name
            .. '\'s current level and sub job, so ' .. mate.name .. ' must be out. Check never calls anyone.')
        same_if_fits(s(150))
    end

    if (mate.chosen or 0) ~= 0 then
        if button('Back to the Stock set##gsq-off') then
            M.use_for(mate, 0)
        end

        tooltip(mate.name .. ' runs the Stock set of its job again (kept in the plan, at once). Your saved Rule Sets are kept.')
    end

    local r = S.restorable
    if r and r.job == mate.job and not (S.draft and S.draft.dirty) then
        if button('Restore unsaved draft##gsq-restore') then
            S.draft, S.restorable, S.sel = r, nil, 1
            M.sleep_note(r.sleepGone) -- (0.4.58i, 0.4.58k)
            r.sleepGone = nil
        end

        tooltip('Your unsaved changes to "' .. tostring(r.name) .. '".')
    end
end

local function sets_panel(mate, panelH)
    local g = imgui()
    browse_picker(mate)
    if S.browse ~= nil then
        browse_panel(mate, panelH)
        return
    end

    -- (0.4.23) a member with no Rule Set chosen: its job's Stock set is opened in the editor by itself (once per mate
    -- picked), so there are rules to look at and change at once
    local stockT = M.cap('stock1') and M.STOCK_TEMPLATES[mate.job] or nil
    if stockT ~= nil and M.starters_for(mate.job)[1] ~= stockT then
        stockT = nil
    end

    -- (0.4.43, server cap allyset1) the job's Stock Alliance set, the second built-in row: what it runs in a formed alliance
    local allyT = stockT ~= nil and M.cap('allyset1') and M.ALLIANCE_TEMPLATES[mate.job] or nil
    local onAlly = allyT ~= nil and (mate.chosen == M.ALLY_NUM or mate.builtin == 'alliance')
    -- (0.4.56) listed with Show alliance fields, or while this member has it chosen or runs it
    if allyT ~= nil and not onAlly and not M.ally_fields() then
        allyT = nil
    end
    local autoKey = tostring(mate.slot) .. ':' .. tostring(mate.job)
    if stockT ~= nil and S.draft == nil and S.cat ~= nil and S.catJob == M.catalog_key(mate) and (mate.chosen or 0) <= 0
        and S.stockAuto ~= autoKey and not M.busy() then
        S.stockAuto = autoKey
        if M.open_stock(mate.job, S.cat, onAlly) then
            S.sel = 1
            S.autoStock = { slot = mate.slot, d = S.draft } -- (0.4.58h: opened by the window as the member's own)
        end
    end

    heading(mate.job .. ' Rule Sets')
    -- (0.3.1) as high as its rows (at least 3), at most half the panel; "in use" (green) and "editing" (highlight) differ
    -- (0.3.5) with room, the list shows more sets: up to what the panel has left above the buttons below it
    local listH = M.list_height(#S.sets + (stockT ~= nil and 1 or 0) + (allyT ~= nil and 1 or 0), row_h(), math.max(s(80), (panelH or s(400)) * 0.5, (panelH or s(400)) - s(250)), 3)
    child('##gsq-sets', { 0, listH }, function()
        if stockT ~= nil then
            -- (0.4.23) the Stock set is always the first row: what the member runs with no Rule Set of its own
            local live = M.cap('live') and mate.live or nil
            local runsBuiltin = live ~= nil and not S.liveUnsure and not S.liveFailed and mate.out and (live.state == 'job' or live.state == 'fallback')
            local runsStock = runsBuiltin and mate.builtin ~= 'alliance'
            local open = S.draft ~= nil and S.draft.stockView == true and not S.draft.allianceView
            local list = row_colors(open)
            if runsStock then
                list[#list + 1] = { 'ImGuiCol_Text', M.UI.states(M.theme).active }
            end

            with_colors(list, function()
                if g.Selectable(stockT.name .. (runsStock and '   (active)' or '') .. '##gsq-set-stock', open) and not open then
                    S.autoOpen, S.autoStock = nil, nil -- (0.4.58h: the player's own open: never replaced)
                    local kept = M.keep_unsaved()
                    if M.open_stock(mate.job, S.cat) then
                        S.sel = 1
                        if kept then
                            say('Your unsaved changes were kept as the unsaved draft ("Restore unsaved draft" brings them back).', 'warn')
                        end
                    end
                end
            end)
            row_outline(open)
            tooltip(stockT.name .. ': the rules ' .. mate.name .. ' runs with no Rule Set of its own.\n' .. stockT.about
                .. '\n\nIt cannot be changed itself: change a rule and it becomes a new Rule Set of your own, which you then save.'
                .. ((mate.chosen or 0) == 0 and ('\nNo Rule Set is chosen for ' .. mate.name .. ', so this is used when it is called.') or ''))
            if allyT ~= nil then
                local runsAlly = runsBuiltin and mate.builtin == 'alliance'
                local openAlly = S.draft ~= nil and S.draft.allianceView == true
                local allyList = row_colors(openAlly)
                if runsAlly then
                    allyList[#allyList + 1] = { 'ImGuiCol_Text', M.UI.states(M.theme).active }
                end

                local mark = (runsAlly and '   (active)') or (mate.chosen == M.ALLY_NUM and '   (chosen)') or ''
                with_colors(allyList, function()
                    if g.Selectable(allyT.name .. mark .. '##gsq-set-ally', openAlly) and not openAlly then
                        S.autoOpen, S.autoStock = nil, nil -- (0.4.58h: the player's own open: never replaced)
                        local kept = M.keep_unsaved()
                        if M.open_stock(mate.job, S.cat, true) then
                            S.sel = 1
                            if kept then
                                say('Your unsaved changes were kept as the unsaved draft ("Restore unsaved draft" brings them back).', 'warn')
                            end
                        end
                    end
                end)
                row_outline(openAlly)
                tooltip(allyT.name .. ': the rules ' .. mate.name .. ' runs in a formed alliance with no Rule Set of its own.\n' .. allyT.about
                    .. '\n\nIt cannot be changed itself: change a rule and it becomes a new Rule Set of your own, or copy its alliance rows '
                    .. 'into a set of yours. "Use always" chooses it for ' .. mate.name .. ' in a party too.'
                    .. (mate.chosen == M.ALLY_NUM and ('\nChosen for ' .. mate.name .. ', also outside an alliance.') or ''))
            end

            if #S.sets == 0 then
                wrapped(M.theme.secondary, 'No Rule Sets of your own yet. Change a rule of the Stock set, or press New for an empty one.')
            end
        elseif #S.sets == 0 then
            wrapped(M.theme.secondary, 'No ' .. mate.job .. ' Rule Sets yet. Press New or choose a Starter.')
        end

        for _, set in ipairs(S.sets) do
            local mine = string.find(set.flags, 'o', 1, true) ~= nil
            local ro = string.find(set.flags, 'r', 1, true) ~= nil
            local editing = S.draft ~= nil and S.draft.num == set.num
            -- (0.3.5) three things a row can say at once: SELECTED (the frame), what the MATE does with it (the text
            -- colour and a word), and that it is open in the editor. "active" is the server's word (M.set_mark).
            local mark, tone, markTip = M.set_mark(set.num, mate)
            -- (0.3.6) the row is the set's name. Only "active" is said on it (green: the server reports that the mate runs
            -- it); what is chosen for the next call, Apply needed and unsaved changes are in the status area below the
            -- rules and in this row's tooltip, not squeezed in after the name
            local active = mark == 'active'
            local label = string.format('%d  %s%s', set.num, set.name, active and '   (active)' or '')
            local selected = S.selectedSet == set.num
            local list = row_colors(selected)
            if active and tone then
                list[#list + 1] = { 'ImGuiCol_Text', tone }
            end

            with_colors(list, function()
                if g.Selectable(label .. '##gsq-set-' .. set.num, selected) then
                    M.select_set(set.num) -- (one click selects and opens it)
                end
            end)
            row_outline(selected)

            tooltip(string.format('Rule Set %d: %s\n%d rules, %s%s%s%s', set.num, set.name, set.rules,
                mine and 'yours' or 'written by hand (copy it to change it)', ro and ', read-only' or '',
                markTip and ('\n' .. markTip) or '', editing and ('\nOpen in the editor' .. (S.draft.dirty and ', with unsaved changes.' or '.')) or ''))
        end
    end)

    local sel
    for _, set in ipairs(S.sets) do
        if set.num == S.selectedSet then
            sel = set
        end
    end

    if M.plan_path() then
        plan_set_buttons(mate, sel, stockT) -- (0.4.58b: Use for <member>, the plans note, Check and reset)
        return
    end

    if button('New##gsq-new') then
        M.new_set(mate.job)
        S.sel = 1
    end

    tooltip('A new ' .. mate.job .. ' Rule Set (saved only when you press Save).')
    starter_controls(mate, stockT)

    same_if_fits(s(70))
    if button('Export##gsq-io-export') then
        S.ioOpen = S.ioOpen ~= 'export' and 'export' or nil
    end

    tooltip('A share code for the Rule Set open in the editor, to copy into Discord or a message.')
    same_if_fits(s(70))
    if button('Import##gsq-io-import-open') then
        S.ioOpen = S.ioOpen ~= 'import' and 'import' or nil
    end

    tooltip('Paste a share code someone gave you: it becomes a new Rule Set (not saved, not assigned).')
    if S.ioOpen then
        io_panel(mate)
    end

    if S.confirmOpen then
        wrapped(M.theme.gold, string.format('"%s" has unsaved changes. Open %s anyway? Your changes are kept as the unsaved draft.',
            S.draft and S.draft.name or '?', M.set_label(S.confirmOpen)))
        if button('Open it##gsq-confirm-open') then M.confirm_open(true) end
        same_if_fits(s(110))
        if button('Keep editing##gsq-confirm-keep') then M.confirm_open(false) end
    end

    -- (0.4.36, 2026-12-12, Discord) it was called "Copy" and stood right under the Export box: it was taken for "copy the share
    -- code" and made one Rule Set after another. Not shown while Export or Import is open
    if sel then
        if S.ioOpen == nil then
            same_if_fits(s(110))
            if button('Duplicate set##gsq-copy') then
                M.open_set(sel.num, true)
                S.sel = 1
            end

            tooltip('A new set of your own with the same rules (not saved until you press Save). To share this set, use Export.')
        end

        if string.find(sel.flags, 'o', 1, true) and not string.find(sel.flags, 'r', 1, true) then
            same_if_fits(s(110))
            if S.confirmDelete == sel.num then
                with_colors({ { 'ImGuiCol_Button', M.theme.bad }, { 'ImGuiCol_ButtonHovered', times(M.theme.bad, 1.15) } }, function()
                    if button('Really delete?##gsq-del2') then
                        S.confirmDelete = nil
                        M.delete_set(sel.num, sel.rev)
                    end
                end)
            elseif button('Delete##gsq-del') then
                S.confirmDelete = sel.num
            end
        end
    end

    g.Separator()
    -- (0.3.4) Save, Assign and Apply are in one place now: the bar below the rules, which shows the ones that fit the
    -- open set and this mate. Here: what the mate would leave out, and the way back to its default job rules.
    heading('Check and reset')
    if sel then
        local checkLabel = mate.out and 'Check' or ('Check (' .. mate.name .. ' not summoned)')
        if button(checkLabel .. '##gsq-check') then M.check_set(mate.slot, sel.num) end
        tooltip('Which rules ' .. mate.name .. ' would leave out now, and why. The server checks with ' .. mate.name
            .. '\'s current level and sub job, so ' .. mate.name .. ' must be called (out).'
            .. (mate.out and '' or ('\nThe last Refresh showed ' .. mate.name .. ' not summoned: summon ' .. mate.name .. ', press Refresh, then Check.'))
            .. ' Check never summons anyone.')
    end

    if button((M.cap('stock1') and 'Back to the Stock set' or 'Restore default job rules') .. '##gsq-off') then M.assign(mate.slot, nil, true) end
    tooltip(mate.name .. ' stops using its Rule Set and goes back to the usual ' .. mate.job .. ' job rules (applied at once '
        .. 'when summoned). Your saved Rule Sets are kept. ' .. (M.cap('stock1') and 'With no Rule Set of its own it runs the Stock set of its job (the Starter).' or 'The Squad Role and Mode (Squad menu) filter those job rules again.')
        .. (M.cap('allyset1') and ' In a formed alliance it runs the Stock Alliance set by itself.' or ''))
    -- (the separate "Apply now" button is gone; 0.3.4: Assign, Apply and their Save forms are in the bar below the rules)
    local r = S.restorable
    if r and r.job == mate.job and not (S.draft and S.draft.dirty) then
        if button('Restore unsaved draft##gsq-restore') then
            S.draft, S.restorable, S.sel = r, nil, 1
            M.sleep_note(r.sleepGone) -- (0.4.58i, 0.4.58k)
            r.sleepGone = nil
        end

        tooltip('Your unsaved changes to "' .. tostring(r.name) .. '".')
    end
end

-- (0.4.73, 2026-12-30) Copy rule and Paste rule, said in the chat line; and the one button a read-only view has for it
M.COPY_RULE_TIP = 'Copies the selected rule. Open any Rule Set, also another job\'s, select a rule there and choose More > Paste rule. '
    .. 'The copy is kept until you copy another rule or unload Gambits.'
function M.paste_rule_tip()
    local clip = M.rule_clip()
    if clip == nil then
        return 'Nothing is copied yet: choose Copy rule first, here or in another job\'s Rule Set.'
    end

    return string.format('Puts the copied rule after the selected one, selected: "%s" (from %s"%s"). Saved only when you press Save.',
        M.rule_short(clip.rule, S.cat), clip.job and (tostring(clip.job) .. ' ') or '', tostring(clip.set or '?'))
end

function M.copy_rule_said(d, sel)
    local ok, why = M.copy_rule(d, sel)
    if ok then
        say('Rule copied. Open the Rule Set it should go into, also another job\'s, select a rule and choose More > Paste rule.')
    else
        say('Not copied: ' .. tostring(why) .. '.', false)
    end

    return ok
end

function M.paste_rule_said(d, sel)
    local at, why = M.paste_rule(d, sel)
    if why then
        say('Not pasted: ' .. tostring(why) .. '.', false)
        return at
    end

    local cannot = M.rule_job_problem(d.rules[at], d, S.cat, M.mate())
    say('Pasted after the selected rule. Saved only when you press Save.' .. (cannot and (' ' .. cannot .. '.') or ''), cannot == nil or 'warn')
    return at
end

function M.draw_copy_rule(d, sel, id)
    if button('Copy rule##gsq-copyrule-' .. tostring(id)) then
        M.copy_rule_said(d, sel)
    end

    tooltip(M.COPY_RULE_TIP)
end

-- (0.4.12, the owner: "to see every detail") another job's Rule Set in the editor panel: its rule list and the selected
-- rule with all its fields, read-only (nothing can be changed or saved), with that job's own choices for the names. The
-- mate's own draft, selection and Save bar are left as they were; Back shows them again.
local function browse_view()
    local g = imgui()
    local b = S.browse
    local bd = { num = b.hdr and b.hdr.num or 0, job = b.job, name = b.hdr and b.hdr.name or '?', rules = b.rules, readonly = true,
                 held = (b.held ~= nil and #b.held > 0) and b.held or nil }
    local cat = b.cat or S.cat
    heading(string.format('Viewing "%s" (%s, #%d) - read-only', bd.name, bd.job, bd.num))
    local m = M.mate()
    if m and bd.job ~= m.job then
        wrapped(M.theme.gold, string.format('This is a %s Rule Set; %s is %s now. Nothing here can be changed or saved.', bd.job, m.name, m.job))
    end

    if b.sel == nil or bd.rules[b.sel] == nil then
        b.sel = #bd.rules > 0 and 1 or nil
    end

    -- (the rule list and the rule editor read S.sel: the browsed selection is lent to them and the mate's is put back)
    local mateSel = S.sel
    S.sel = b.sel
    scoped(nil, function()
        b.sel = S.sel
        S.sel = mateSel
    end, function()
        local bodyH = S.layout.bodyH or s(420)
        local listH = M.rule_list_height(#bd.rules + 2 * (bd.held and #bd.held or 0), row_h(), bodyH, S.layout.restH or s(240), S.listRows)
        rule_list(bd, cat, true, listH)
        list_grip(listH)
        local r = S.sel and bd.rules[S.sel]
        if r then
            heading(string.format('Rule %d: Target -> Conditions -> Action', S.sel))
            rule_editor(bd, r, cat, true)
            wrapped(M.theme.secondary, M.rule_summary(r, cat))
        end
    end)

    if button('Back to ' .. (m and m.job or 'this mate') .. '##gsq-browse-back2') then
        S.browse = nil
    end

    tooltip('Show this mate\'s own Rule Set again.')
    -- (0.4.73) the selected rule of this set, to paste into the mate's own (or any other) Rule Set
    same()
    M.draw_copy_rule(bd, b.sel, 'browse')
    return nil
end
M.browse_view = browse_view

-- (0.4.40) Rule status: the tick box (moved here from editor_panel in 0.4.58b, as it was: both windows draw it)
local function rule_status_box()
    if M.cap('rulestat1') then
        same_if_fits(s(110))
        local shown = { not S.hideRuleStatus }
        if imgui().Checkbox('Rule status##gsq-rulestat', shown) then
            S.hideRuleStatus = not shown[1] or nil
            if api.set_pref then
                api.set_pref('hide_rule_status', S.hideRuleStatus == true)
            end
        end

        tooltip('Under each rule: when the mate used it last, or why it is not used now. Read from the server every '
            .. M.RULE_STATUS_EVERY .. ' s while this window is open. Shown for the rules the mate runs: not with unsaved changes, and not while the mate is not called.')
    end
end

-- (0.4.58b) the editor's heading lines in the release window: what is edited, the rule count, Rule status, the name
-- (moved here from editor_panel as they were)
local function editor_title(d, readonly)
    if d.stockView and d.allianceView then
        heading(tostring(d.name) .. ' (' .. tostring(d.job) .. ')')
        wrapped(M.theme.secondary, 'The Stock Alliance set: the rules a ' .. tostring(d.job) .. ' runs in a formed alliance with no Rule Set '
            .. 'of its own (the Stock rows and the alliance rows: sleep on adds, Stun in turn, Cure and Raise across parties). Change, '
            .. 'add or remove a rule and it becomes a new Rule Set of your own to save; this set itself stays as it is. To use alliance '
            .. 'rows in a set of your own, copy them from here.')
    elseif d.stockView then
        heading(tostring(d.name) .. ' (' .. tostring(d.job) .. ')')
        wrapped(M.theme.secondary, 'The Stock set: the rules a ' .. tostring(d.job) .. ' runs with no Rule Set of its own. Change, add or '
            .. 'remove a rule and it becomes a new Rule Set of your own to save; the Stock set itself stays as it is.')
    end

    -- (beta polish) always say what is being edited, by name, and for which job
    local title = (d.name and d.name ~= '' and ('"' .. d.name .. '"') or 'New Rule Set') .. ' (' .. tostring(d.job) .. (d.num > 0 and (', #' .. d.num) or ', new') .. ')'
    -- (0.3.5) what is edited, here; whether it is saved, used or running is said once, in the status area above the
    -- Save buttons (it stood here too, as "- not saved" and "in use by", from the selection alone)
    if not d.stockView then
        heading(readonly and ('Viewing ' .. title .. ' - read-only: Copy it to change it') or ('Editing ' .. title))
    end

    local m = M.mate()
    if m and d.job ~= m.job then
        wrapped(M.theme.gold, string.format('This is a %s Rule Set; %s is %s now.', tostring(d.job), m.name, m.job))
    end
    same_if_fits(s(100))
    -- (0.4.55) held rows count toward the server's limit
    local heldCount = d.held and #d.held or 0
    colored(#d.rules + heldCount >= M.MAX_RULES and M.theme.gold or M.theme.secondary, string.format('%d of %d rules%s', #d.rules + heldCount,
        M.MAX_RULES, heldCount > 0 and string.format(' (%d held)', heldCount) or ''))
    rule_status_box()

    if not readonly then
        same_if_fits(s(180))
        width(math.max(s(180), math.min(s(320), available() - s(4))))
        local name = text_field('##gsq-setname', d.name, M.NAME_MAX + 1)
        if name ~= d.name then
            d.name, d.dirty = name, true
        end

        tooltip('The name of this Rule Set (letters, digits, spaces, -).')
    end
end

-- (0.4.58b, plans; server cap savenow1) the state word of the set open in the editor, beside the one Save:
-- -> text, tone ('warn' | 'ok' | 'note'), whether Save can be pressed
function M.plan_set_state(d, m)
    if d == nil then
        return '', 'note', false
    end

    local editable = not d.readonly and not d.uneditable
    if d.dirty and editable then
        return (d.num or 0) > 0 and 'changed since saved' or 'not saved yet', 'warn', true
    elseif d.stockView then
        return 'built in: change a rule and it becomes a set of your own', 'note', false
    elseif not editable then
        return 'read-only', 'note', false
    elseif (d.num or 0) <= 0 then
        return 'not saved yet', 'warn', false
    end

    local live = m and M.cap('live') and m.live or nil
    if m and m.out and live and live.state == 'set' and live.num == d.num and not S.liveUnsure then
        return 'saved, active on ' .. m.name, 'ok', false
    end

    return 'saved', 'note', false
end

-- (0.4.58b) what is said about the open set above its rules: a built-in set, a set of another job (in the scrolling side)
local function plan_editor_notes(d)
    local m = M.mate()
    if d.stockView then
        heading(tostring(d.name) .. ' (' .. tostring(d.job) .. ')')
        wrapped(M.theme.secondary, (d.allianceView and 'The Stock Alliance set: what a ' .. tostring(d.job) .. ' runs in a formed alliance '
            .. 'with no Rule Set of its own.' or 'The Stock set: what a ' .. tostring(d.job) .. ' runs with no Rule Set of its own.')
            .. ' Change, add or remove a rule and it becomes a Rule Set of your own to save; the built-in set stays as it is.')
    end

    if m and d.job ~= m.job then
        wrapped(M.theme.gold, string.format('This is a %s Rule Set; %s is %s now.', tostring(d.job), m.name, M.jobs_text(m)))
    end
end

-- (0.4.58e) the words of a save under way (the editor's progress line while it saves), or nil
function M.saving_text()
    local p = S.progress
    if type(p) ~= 'string' then
        return nil
    end

    if string.find(p, '^Saving%.%.%.') or string.find(p, '^Saved%. Giving') or string.find(p, '^Not sure the save') then
        return p
    end

    return nil
end

-- whether the band with the one Save is drawn: a set is open with the server's choices (what editor_panel needs to draw
-- it), and it is not another job's set shown read-only
function M.plan_band_shown()
    local browsing = S.browse ~= nil and S.browse.rules ~= nil
    return M.plan_path() and not browsing and S.draft ~= nil and S.cat ~= nil
end

-- (0.4.58b) the bar over the rules: the set's name, number, rule count, its state, Rule status and the ONE Save. With
-- savenow1 the server gives the new rules to every member that runs the set at once (a cast in progress finishes), and
-- answers who that is (the now line, shown in the message line): there is nothing to assign or apply after it.
-- (0.4.58d, the owner: "If you edit and you are scrolled down, you don't even see the save button") the bar is a band of
-- its own ABOVE the scrolling side (right_panel draws it before the child ##gsq-right-body), so it is in view on every
-- frame however far the rules are scrolled. Save comes first on the left, then the state word in the warning colour while
-- there are unsaved changes ("* Unsaved changes: ..."), then the name, the count and Rule status. A line (--line) under it.
local function plan_save_band(d, readonly)
    local g = imgui()
    local m = M.mate()
    local state, tone, canSave = M.plan_set_state(d, m)
    -- (0.4.58e) only a write under way holds Save back; a read (a list, a member's set) is answered first and the Save goes
    -- right after it. While the save goes out the band says so ("Saving... 2/3"), then the result
    local busy = M.save_blocked()
    local saving = M.saving_text()
    if saving then
        state, tone = saving, 'warn'
    elseif m ~= nil and S.choiceCheck == m.slot and not (d.dirty and canSave) then
        -- (0.4.58g) shown from what was read before: what the member runs is being read again
        state, tone = string.format('checking what %s runs now...', m.name), 'note'
    end

    local clicked = false
    local off = (busy or not canSave) and g.BeginDisabled ~= nil
    if off then
        g.BeginDisabled(true)
    end

    scoped(nil, function() if off then g.EndDisabled() end end, function()
        local function draw()
            clicked = button((busy and 'Wait...' or 'Save') .. '##gsq-plan-save', s(80))
        end

        if canSave and not busy then
            with_colors({ { 'ImGuiCol_Button', M.theme.goGold }, { 'ImGuiCol_ButtonHovered', times(M.theme.goGold, 1.15) },
                          { 'ImGuiCol_Text', M.theme.goText } }, draw)
        else
            draw()
        end
    end)
    tooltip(busy and 'The editor is talking to the server; this is possible again in a moment.'
        or 'Saves this Rule Set. Every member that runs it uses the new rules at once, where it stands: a cast in progress '
        .. 'finishes first, and the rules\' own waits start again. The line at the bottom says who uses it now.')
    if clicked and canSave and not busy then
        M.save()
    end

    same(s(8))
    if g.AlignTextToFramePadding then
        g.AlignTextToFramePadding() -- (the state word centred on the button's line)
    end

    if saving then
        colored(M.theme.warn or M.theme.gold, state)
        tooltip('The Rule Set is going to the server, one chat line per part, each part answered before the next. A part '
            .. 'without an answer is sent again; if the server lost the save, the line at the bottom says so and your rows are kept.')
    elseif tone == 'warn' and canSave then
        colored(M.theme.warn or M.theme.gold, '* Unsaved changes: ' .. state)
        tooltip('This Rule Set has changes that are not saved yet. Save (on the left) stores them; members use them at once.')
    else
        colored(tone == 'warn' and (M.theme.warn or M.theme.gold) or (tone == 'ok' and M.theme.ok or M.theme.secondary), state)
    end

    same_if_fits(s(260))
    label_text('Rule Set')
    same()
    if readonly or d.stockView then
        colored(M.theme.text, d.name and d.name ~= '' and d.name or 'New Rule Set')
    else
        width(math.max(s(170), math.min(s(260), available() - s(4))))
        local name = text_field('##gsq-setname', d.name, M.NAME_MAX + 1)
        if name ~= d.name then
            d.name, d.dirty = name, true
        end

        tooltip('The name of this Rule Set (letters, digits, spaces, -).')
    end

    same_if_fits(s(120))
    local heldCount = d.held and #d.held or 0
    colored(#d.rules + heldCount >= M.MAX_RULES and M.theme.gold or M.theme.secondary, string.format('%s%d of %d rules%s',
        (d.num or 0) > 0 and ('#' .. d.num .. ' - ') or '', #d.rules + heldCount, M.MAX_RULES,
        heldCount > 0 and string.format(' (%d held)', heldCount) or ''))
    rule_status_box()
    with_colors({ { 'ImGuiCol_Separator', M.theme.border } }, function() g.Separator() end)
end
M._plan_save_band = plan_save_band

-- (0.4.58d) move up / down: on the plans path ImGui's arrow buttons (ArrowButton, ImGuiDir_Up / _Down, as the mockup's
-- triangles); the release's words otherwise, and where this ImGui has no ArrowButton
local function move_button(label, arrowId, dirName, plan)
    local g = imgui()
    local dir = rawget(_G, dirName)
    if plan and g.ArrowButton and dir ~= nil then
        return g.ArrowButton(arrowId, dir) == true
    end

    return button(label)
end

-- The buttons that act on the rule list: Add rule, move up / down, Remove, More (duplicate, to the top / bottom), Examples.
-- (0.3.5) next to the list, in the smaller size: what is used all the time. A rule is switched on and off with the tick
-- box of its row (the On / off button did the same and is gone). Top and Bottom are in More.
-- plan: the plans path (0.4.58d: the row sits right under the list it acts on, the resize bar below it; arrows)
local function list_buttons(d, plan)
    compact(function()
        if button('Add rule##gsq-add') then S.sel = M.add_rule(d, S.sel) end
        tooltip('A new rule after the selected one.')
        same_if_fits(s(40))
        if move_button('Up##gsq-up', '##gsq-up', 'ImGuiDir_Up', plan) then S.sel = M.move_rule(d, S.sel, -1) end
        tooltip(plan and 'Move the selected rule up: it is tried earlier.' or 'The selected rule one place up: it is tried earlier.')
        same_if_fits(s(50))
        if move_button('Down##gsq-down', '##gsq-down', 'ImGuiDir_Down', plan) then S.sel = M.move_rule(d, S.sel, 1) end
        tooltip(plan and 'Move the selected rule down: it is tried later.' or 'The selected rule one place down: it is tried later.')
        same_if_fits(s(70))
        if button('Remove##gsq-remove') then
            S.sel, S.checks = M.remove_rule(d, S.sel), {}
        end
        tooltip('Takes the selected rule out of this Rule Set (saved only when you press Save).')
        -- (0.3.4) a rule's place is its priority: the two ends in one step instead of up to 31
        same_if_fits(s(80))
        width(s(80))
        -- (0.4.32) Duplicate: a copy of the selected rule right after it
        -- (0.4.73) Copy rule / Paste rule: one rule into any Rule Set, also another job's (M.copy_rule, M.paste_rule)
        local more = combo('##gsq-rulemore', 0, { 3, 4, 5, 1, 2 }, function(v)
            return v == 1 and 'Move to top' or v == 2 and 'Move to bottom' or v == 3 and 'Duplicate' or v == 4 and 'Copy rule' or v == 5 and 'Paste rule' or 'More'
        end, function(v)
            return v == 1 and 'The selected rule becomes the first: it is tried first.' or v == 2 and 'The selected rule becomes the last: it is tried last.'
                or v == 3 and 'A copy of the selected rule right after it, selected: change its action or a condition (one damage-over-time rule copied for Rasp, Choke, ...). Saved only when you press Save.'
                or v == 4 and M.COPY_RULE_TIP or v == 5 and M.paste_rule_tip() or nil
        end)
        tooltip('More for the selected rule: duplicate it, copy it to paste it into another Rule Set, or move it to the top or to the bottom.')
        if more == 1 or more == 2 then
            S.sel, S.checks = M.move_rule_end(d, S.sel, more == 1), {}
        elseif more == 3 then
            S.sel, S.checks = M.duplicate_rule(d, S.sel), {}
        elseif more == 4 then
            M.copy_rule_said(d, S.sel)
        elseif more == 5 then
            S.sel, S.checks = M.paste_rule_said(d, S.sel), {}
        end

        -- (2026-11-27) ready-made rules, after the selected one
        local examples = M.examples_for(S.cat)
        if #examples > 0 then
            same_if_fits(s(100))
            width(s(100))
            local keys, byKey = { '' }, {}
            for _, ex in ipairs(examples) do
                keys[#keys + 1] = ex.key
                byKey[ex.key] = ex
            end

            local pick = combo('##gsq-examples', '', keys, function(v) return byKey[v] and byKey[v].label or 'Examples' end,
                function(v) return byKey[v] and byKey[v].tip or nil end)
            tooltip('Ready-made rules: picked ones are added after the selected rule and can be edited.')
            if pick ~= '' and byKey[pick] then
                S.sel, S.checks = M.add_example(d, S.sel, pick), {}
            end
        end
    end)
end

local function editor_panel()
    local g = imgui()
    if S.browse ~= nil and S.browse.rules ~= nil then
        return browse_view() -- (0.4.12)
    end

    local d = S.draft
    if d == nil then
        heading('Rules')
        wrapped(M.theme.secondary, 'Click a Rule Set to open it, or press New or a Starter. Edits stay here until you press Save.')
        return
    end

    if S.cat == nil then
        if S.catError then
            colored(M.theme.bad, 'The choices from the server were incomplete (' .. S.catError .. '). Press Refresh.')
        else
            note('Loading the choices from the server...')
        end

        return
    end

    local readonly = d.readonly == true
    if S.sel == nil or d.rules[S.sel] == nil then
        S.sel = #d.rules > 0 and 1 or nil
    end

    M.stock_touched(d) -- (0.4.23) the Stock view was changed: a Rule Set of the player's own from here on
    if M.plan_path() then
        plan_editor_notes(d) -- (0.4.58d: the set's band with the one Save is over the scrolling side: right_panel)
    else
        editor_title(d, readonly)
    end

    M.smnset_draw(d) -- (0.4.73) the Summoner settings a Summoner's Rule Set carries

    -- (0.4.24) every weapon skill rule waits for a skillchain: without one the TP is never used
    if M.cap('wsonly1') and M.ws_only_chains(d) then
        wrapped(M.theme.gold, 'Every weapon skill rule here waits for a skillchain. When none comes, the TP is never used: add a rule '
            .. 'without a skillchain condition, e.g. "Self: TP >= 1500 -> Weapon skill" (the Stock sets have it).')
    end

    -- (0.4.37) Sneak / Trick Attack and the weapon skill wait for each other: nothing ever goes
    if M.sata_locked(d) then
        wrapped(M.theme.gold, 'These rules wait for each other: Sneak / Trick Attack is used only when a weapon skill can follow at once, and '
            .. 'every weapon skill rule here asks for Sneak / Trick Attack first. '
            .. (M.cap('sata1') and 'Use one rule with the action "' .. M.KIND_LABELS.sata .. '" instead.'
                or 'Remove that condition from the weapon skill rule: it waits for them by itself.'))
    end

    -- (0.4.38) a Raise for any other target: those only pick someone standing, so the rule never acts
    local raise = M.cap('fallen1') and M.raise_misplaced(d) or nil
    if raise then
        wrapped(M.theme.gold, 'Rule ' .. raise .. ' casts Raise on someone standing, so it never acts: choose the target "' .. M.TARGET_LABELS.PARTY_FALLEN .. '".')
    end

    -- (0.4.22, server capability wsonly1) weapon skills only by rules: a set without a weapon skill rule uses none
    if M.cap('wsonly1') and not M.has_ws_rule(d) then
        wrapped(M.theme.gold, 'This Rule Set has no weapon skill rule: a member running it uses no weapon skills.')
        if not readonly then
            if button('Add weapon skill rules##gsq-addws') then
                local added, why = M.add_ws_rules(d)
                if added > 0 then
                    S.sel, S.checks = 1, {}
                    say(string.format('%d weapon skill rule%s added at the top (the Stock set\'s): not saved yet.', added, added == 1 and '' or 's'))
                else
                    say('Not added: ' .. tostring(why), false)
                end
            end
            tooltip('Puts the job\'s usual weapon skill rules first in this Rule Set: close an open skillchain from 1000 TP, open '
                .. 'one when a partner is ready to close it, and use it at 1500 TP anyway (a job that does not chain: at 1000 TP). '
                .. 'Change or move them like any other rule.')
        end
    end

    -- (0.4.55) why some rows are grey: said once above the list
    if d.held then
        wrapped(M.theme.muted, string.format('Each row marked [held] %s. Save keeps them where they are.', M.HELD_WORDS))
    end

    if d.uneditable then
        wrapped(M.theme.bad, 'Rules marked [kept] use options this editor cannot show. They are kept exactly as they are, '
            .. 'so this set is read-only here.')
    end

    -- (0.3.1) the list follows its rules and the free space (M.rule_list_height); the rest of the editor is the
    -- largest height measured for this set, Weapon Skills state and panel size, so the list does not jump when another
    -- rule is selected
    local bodyH = S.layout.bodyH or s(420)
    local rest = S.layout.restH or s(240)
    local rulesH = M.rule_list_height(#d.rules + M.rule_status_lines() + 2 * (d.held and #d.held or 0), row_h(), bodyH, rest, S.listRows)
    rule_list(d, S.cat, readonly, rulesH)
    local afterList
    if M.plan_path() then
        -- (0.4.58d, the owner: the bar "serves to separate the 'add rule' 'up' 'down' etc buttons and makes it less obvious
        -- those modify the rules above") the buttons right under the list they act on, the resize bar under them
        afterList = cursor_y()
        if not readonly then
            list_buttons(d, true)
        else
            M.draw_copy_rule(d, S.sel, 'ro') -- (0.4.73) a read-only set: its rules can still be copied
        end

        list_grip(rulesH, true)
    else
        list_grip(rulesH)
        afterList = cursor_y()
        if not readonly then
            list_buttons(d, false)
        else
            M.draw_copy_rule(d, S.sel, 'ro') -- (0.4.73)
        end
    end

    g.Separator()
    local r = S.sel and d.rules[S.sel]
    if r then
        if M.plan_path() then
            heading(string.format('Rule %d', S.sel)) -- (0.4.58b: its groups say what each part is)
        else
            heading(string.format('Selected rule %d: Target -> Conditions -> Action', S.sel))
        end
        rule_editor(d, r, S.cat, readonly)
        wrapped(M.theme.secondary, M.rule_summary(r, S.cat))
    end

    return afterList
end

-- (0.3.1) the Save bar: always visible below the right side's scrolling content (also with 32 rules or the Weapon
-- Skills section open)
-- (0.3.4) It is the one place for everything that stores or uses the Rule Set open in the editor. M.bar_state says,
-- for that set and the selected mate, which state line to show and which actions fit: never two ways to do the same
-- thing, and at most one that calls a mate again. What a mate RUNS comes from the server (the mates answer, server
-- capability "live"); a server that does not report it never makes the editor say "Active".
--   returns { state = text, tone = 'ok' | 'gold' | 'bad' | 'note', note = text or nil,
--             actions = { { id = 'save' | 'save_apply' | 'save_assign' | 'assign' | 'apply', label, tip, primary } ... } }
function M.bar_state(d, m)
    local out = { actions = {} }
    local function act(id, label, tip, primary)
        out.actions[#out.actions + 1] = { id = id, label = label, tip = tip, primary = primary == true }
    end

    if d == nil or m == nil then
        return out
    end

    -- (0.4.23) the Stock set as it is: nothing to save or assign (it is what a member without a Rule Set runs)
    if d.stockView and not d.dirty and d.allianceView then
        -- (0.4.43) the Stock Alliance set: run by itself in a formed alliance; chosen by hand it is used in a party too
        if m.chosen == M.ALLY_NUM then
            out.state, out.tone = 'Chosen for ' .. m.name .. ', also outside an alliance', 'note'
        else
            out.state, out.tone = (m.chosen or 0) == 0 and ('Used by ' .. m.name .. ' in a formed alliance (no Rule Set of its own)') or 'Not changed', 'note'
            act('assign', m.out and 'Use always & Apply' or 'Use always', string.format('Chooses this set for %s, also in a party. '
                .. '"Back to the Stock set" undoes it.', m.name), false)
        end

        return out
    elseif d.stockView and not d.dirty then
        out.state, out.tone = (m.chosen or 0) == 0 and ('Used by ' .. m.name .. ' (no Rule Set of its own)') or 'Not changed', 'note'
        return out
    end

    local editable = not d.readonly and not d.uneditable
    local isSaved = (d.num or 0) > 0
    local inUse = isSaved and m.chosen == d.num
    local jobOk = d.job == m.job
    local live = m.live
    -- what an Apply does on this server: one mate when the server said it can, else every mate that is out
    local reach = M.stays(m) and string.format('gives %s its new rules where it stands (nobody leaves the party)', m.name)
        or M.cap('reapply1') and string.format('calls %s out again (about 4 seconds); the other mates stay out', m.name)
        or 'calls every mate that is out again (this server cannot call one mate alone)'

    if d.dirty and editable then
        out.state, out.tone = isSaved and 'Unsaved changes' or 'Not saved yet', 'gold'
        act('save', 'Save', 'Send this Rule Set to the server, which checks and stores it. No mate is touched.', false)
        if not jobOk then
            out.note = string.format('This is a %s Rule Set: it cannot be used by %s (%s).', tostring(d.job), m.name, m.job)
        elseif inUse and m.out then
            act('save_apply', 'Save & Apply', string.format('Saves, then %s, so that %s runs the saved rules. '
                .. 'If only the name changed there is nothing to apply.', reach, m.name), true)
        elseif inUse then
            out.note = string.format('%s uses this Rule Set and is not summoned: the saved rules apply when it is called.', m.name)
        elseif m.out then
            act('save_assign', 'Save, Assign & Apply', string.format('Saves, assigns this Rule Set to %s, then %s.', m.name, reach), true)
        else
            act('save_assign', 'Save & Assign', string.format('Saves and assigns this Rule Set to %s. %s is not summoned: '
                .. 'it applies when called.', m.name, m.name), true)
        end

        return out
    end

    if not isSaved then
        out.state, out.tone = 'Not saved yet', 'gold'
        return out
    end

    if not jobOk then
        out.state, out.tone = 'Saved', 'note'
        out.note = string.format('This is a %s Rule Set: it cannot be used by %s (%s).', tostring(d.job), m.name, m.job)
        return out
    end

    -- what the mate runs (and whether it is out, and which set is chosen) is not known for sure right now: no state
    -- is claimed and nothing that calls a mate is offered until the server has answered
    if S.liveUnsure and M.cap('live') then
        out.state, out.tone = string.format('Checking what %s runs...', m.name), 'note'
        return out
    end

    if S.liveFailed and M.cap('live') then
        out.state, out.tone = 'Not confirmed', 'gold'
        out.note = string.format('The server did not answer when asked what %s runs. Refresh asks again.', m.name)
        return out
    end

    if not inUse then
        out.state, out.tone = 'Saved, not used by ' .. m.name, 'note'
        if m.out then
            act('assign', 'Assign & Apply', string.format('Assigns this Rule Set to %s, then %s.', m.name, reach), true)
        else
            act('assign', 'Assign', string.format('Assigns this Rule Set to %s. %s is not summoned: it applies when called.',
                m.name, m.name), true)
        end

        return out
    end

    -- saved, and the set chosen for this mate
    if not m.out then
        out.state, out.tone = string.format('Selected for %s (applies when called)', m.name), 'note'
        return out
    end

    local applyTip = 'Apply: ' .. reach .. '.'
    if live == nil then
        -- an older server does not say what the mate runs: "Apply needed" only after a Save this editor made itself
        if S.needApply[m.slot] then
            out.state, out.tone = 'Apply needed', 'gold'
            out.note = string.format('%s runs the rules of its last call until it is called again.', m.name)
            act('apply', 'Apply', applyTip, true)
        else
            out.state, out.tone = 'Selected for ' .. m.name, 'note'
            out.note = 'This server does not report what a mate runs. After a change, Apply calls it again.'
            act('apply', 'Apply', applyTip, false)
        end
    elseif live.state == 'set' and live.num == d.num then
        out.state, out.tone = 'Active on ' .. m.name, 'ok'
        if live.dropped > 0 then
            out.note = string.format('%d rule%s cannot be used at %s\'s level or job and %s left out (Check shows which).',
                live.dropped, live.dropped == 1 and '' or 's', m.name, live.dropped == 1 and 'is' or 'are')
        end
    elseif live.state == 'addon' then
        out.state, out.tone = 'Run by an add-on', 'note'
        out.note = string.format('An add-on runs %s: Squads and Rule Sets do not.', m.name)
    elseif live.state == 'fallback' then
        out.state, out.tone = 'Selected, but not used', 'bad'
        out.note = string.format('%s runs its %s: %s.', m.name, M.defaults_word(), M.LIVE_FB[live.fb] or 'the Rule Set could not be used')
        act('apply', 'Apply', applyTip, false)
    else
        out.state, out.tone = 'Apply needed', 'gold'
        out.note = string.format('%s runs the rules of its last call: %s.', m.name,
            live.state == 'pending' and (M.LIVE_WHY[live.why] or 'the settings changed since') or 'it was called before this Rule Set was chosen')
        act('apply', 'Apply', applyTip, true)
    end

    return out
end

-- one action of the bar. Returns what the editor function returned (false: refused, e.g. while it talks to the server).
function M.bar_do(id, d, m)
    if d == nil or m == nil then
        return false
    end

    if id == 'save' then
        return M.save()
    elseif id == 'save_apply' then
        return M.save({ kind = 'apply', slot = m.slot })
    elseif id == 'save_assign' then
        return M.save({ kind = 'assign', slot = m.slot })
    elseif id == 'assign' then
        return M.assign_apply(m.slot, d.allianceView and M.ALLY_NUM or d.num)
    elseif id == 'apply' then
        return M.apply({ slot = m.slot })
    end

    return false
end

M.BAR_IDS = { save = 'gsq-save', save_apply = 'gsq-save-apply', save_assign = 'gsq-save-assign', assign = 'gsq-assign', apply = 'gsq-apply' }

-- (0.3.5) The status area, always in view under the rules, above the buttons it belongs to:
--   Editing    which Rule Set is open, and its state for this mate (M.bar_state: unsaved, saved, Apply needed, Active...)
--   <Mate> runs  what the mate runs now, as the SERVER reports it (M.running_line); it can be another set than the open one
-- M.status_lines returns the two lines as { label, text, tone, extra, extraTone } for the window and for the tests.
function M.status_lines(d, m, st)
    st = st or M.bar_state(d, m)
    local what = (d.name and d.name ~= '' and ('"' .. d.name .. '"') or 'New Rule Set') .. (d.num > 0 and ('  (#' .. d.num .. ')') or (d.allianceView and '  (Stock Alliance)' or d.stockView and '  (Stock)' or '  (new)'))
    local runs, tone = M.running_line(m, d)
    local lines = {
        { 'Editing', what, 'text', st.state, st.tone },
        { m.name .. ' runs', runs, tone },
    }
    -- (unified gambits, 2026-12-06, the user: "so they don't get confused why their character is acting without them") you
    -- (member slot 99): whether your own gambits act for you now (!gambits on: the server lists you as out)
    if M.kind_of(m) == 'me' then
        lines[#lines + 1] = m.out and { 'Your gambits', 'ON: they act for you in fights (!gambits off to stop)', 'gold' } or
            { 'Your gambits', 'OFF (!gambits on to let them act for you)', 'note' }
    end

    return lines
end

-- (0.3.9) where the values of the status lines start: after the widest label and a gap, at least 96 px at this Size
function M.status_label_w(lines)
    local w = s(96)
    for _, line in ipairs(lines) do
        w = math.max(w, math.floor(text_w(line[1]) + s(10) + 0.5))
    end

    return w
end

local function save_bar(d)
    local g = imgui()
    g.Separator()
    local m = M.mate()
    local busy = M.busy() or S.apply ~= nil
    local st = M.bar_state(d, m)
    local tones = { ok = M.theme.ok, gold = M.theme.warn or M.theme.gold, bad = M.theme.bad, note = M.theme.secondary, text = M.theme.text }
    -- (0.3.9) the label column is as wide as its longest label ("Sturgeon runs" at 120 % did not fit 96 px and the
    -- value was drawn over it); a value that does not fit the rest of the line wraps there, under itself
    local lines = M.status_lines(d, m, st)
    local labelW = M.status_label_w(lines)
    for i, line in ipairs(lines) do
        colored(M.theme.muted, line[1])
        g.SameLine(labelW)
        if text_w(line[2]) > available() then
            wrapped(tones[line[3]] or M.theme.text, line[2])
        else
            colored(tones[line[3]] or M.theme.text, line[2])
        end
        if i == 2 then
            tooltip(M.default_rules_help()) -- (what "default job rules" are, and that the Squad Role filters only those)
        end

        if line[4] then
            same_if_fits(s(150))
            colored(tones[line[5]] or M.theme.secondary, line[4])
        end
    end

    for i, a in ipairs(st.actions) do
        if i > 1 then
            same_if_fits(s(170))
        end

        local label = busy and 'Wait...' or ((a.id == 'save' and d.dirty) and 'Save *' or a.label)
        local clicked = false
        local function draw()
            clicked = button(label .. '##' .. M.BAR_IDS[a.id], a.id == 'save' and s(110) or nil)
        end

        if a.primary or a.id == 'save' then
            with_colors({ { 'ImGuiCol_Button', M.theme.goGold }, { 'ImGuiCol_ButtonHovered', times(M.theme.goGold, 1.15) },
                          { 'ImGuiCol_Text', M.theme.goText } }, draw)
        else
            draw()
        end

        tooltip(busy and 'The editor is talking to the server; this is possible again in a moment.' or a.tip)
        if clicked and not busy then
            M.bar_do(a.id, d, m)
        end
    end

    -- (the state itself is on the Editing line above; 0.3.4 had it after the buttons)
    if st.note then
        wrapped(M.theme.secondary, st.note)
    end
end

-- (0.3.9) for the tests only, as M._S: the two parts whose layout they check (a condition's row, the status lines)
M._draw = { condition_editor = condition_editor, save_bar = save_bar }

-- the bar is there for every set that is open with the server's choices loaded (0.3.4: also a read-only one, which can
-- still be assigned and applied)
local function editor_footer_shown(d)
    return d ~= nil and S.cat ~= nil and M.mate() ~= nil
end

-- the height the bar needs: its row, and one more line when it has a note
function M.footer_height(d)
    if not editor_footer_shown(d) then
        return 0
    end

    local st = M.bar_state(d, M.mate())
    local g = imgui()
    local row = g.GetFrameHeightWithSpacing and g.GetFrameHeightWithSpacing() or s(24)
    row = type(row) == 'number' and row or s(24)
    local line = g.GetTextLineHeightWithSpacing and g.GetTextLineHeightWithSpacing() or s(18)
    line = type(line) == 'number' and line or s(18)
    -- (0.3.5) the status lines (two; three on your own row: unified gambits), then the buttons' row when there are buttons,
    -- and one more line for a note
    local m = M.mate()
    local lines = (M.kind_of(m) == 'me') and 3 or 2
    return math.floor(lines * line + (#st.actions > 0 and row or 0) + (st.note and line or 0) + s(14))
end

function M.ws_stored_text(d)
    if d.source == 'c' then
        return string.format('Custom: %s%s, %s.', M.WS_MODES[d.mode] or '?', d.mode == 2 and '' or (' at ' .. d.tp .. ' TP'), M.ws_name(d.ws))
    elseif d.source == 'd' then
        return 'Squad default (automatic skillchains, every weapon skill).'
    end

    local stored = 'No Gambits setting yet: the squad\'s own behaviour'
    if (d.legacyTp or 0) > 0 or (d.legacyWs or 0) > 0 then
        return stored .. string.format(' with your !squad ws choice (%s, %s).', d.legacyTp > 0 and (d.legacyTp .. ' TP') or 'skillchains',
            M.ws_name(d.legacyWs))
    end

    return stored .. ' (automatic skillchains).'
end

-- (0.3.1) the collapsed Weapon Skills section's one line. It asks the server for nothing: the settings are loaded when
-- the section is opened (as the tab was), so the editor sends exactly what it sent before; once loaded for this mate
-- the line says what is saved.
function M.ws_summary(mate)
    local w = S.ws
    if w == nil or w.slot ~= mate.slot then
        return 'Open to see and change ' .. mate.name .. '\'s weapon skill settings.'
    elseif w.loading and w.data == nil then
        return 'Loading...'
    elseif w.error then
        return 'Could not load them: open this section to try again.'
    elseif w.data == nil then
        return 'Loading...'
    end

    local text = M.ws_stored_text(w.data)
    if M.ws_edited() then
        text = text .. ' Unsaved weapon skill changes.'
    elseif w.data.out and w.data.applied == false then
        text = text .. ' Saved, not in use yet.'
    end

    return text
end

-- The Weapon Skills section (server version 5): one squad mate, its current main job. (0.3.1) inSection: drawn inside
-- the main editor's collapsible section (its header names it)
local function ws_panel(mate, inSection)
    local g = imgui()
    if not inSection then
        heading('Weapon Skills: ' .. mate.name .. ' (' .. mate.job .. ')')
    end

    wrapped(M.theme.secondary, 'Separate from Rule Sets: a Rule Set never changes these, and these never change a Rule Set.')
    if not M.ws_supported() then
        wrapped(M.theme.gold, 'This needs the server update (gambits_squad.lua version 5).')
        return
    end

    local w = S.ws
    if w == nil or w.slot ~= mate.slot then
        if not M.busy() then
            M.ws_load(mate.slot)
        end

        note('Loading...')
        return
    end

    if w.error then
        colored(M.theme.bad, 'Could not load them: ' .. M.readable(w.error))
        if button('Try again##gsq-ws-retry') then S.ws = nil end
        return
    end

    local d, e = w.data, w.edit
    if d == nil or e == nil then
        note('Loading...')
        return
    end

    -- what is stored now
    wrapped(M.theme.secondary, 'Saved: ' .. M.ws_stored_text(d))
    if not d.engine then
        wrapped(M.theme.gold, 'Custom needs the updated map server (xi_map); only Squad default can be used here.')
    end

    if d.usable == false then
        wrapped(M.theme.bad, string.format('%s cannot use %s now (weapon, skill level or quest): it uses Best available until it '
            .. 'can. Your choice is kept.', mate.name, M.ws_name(d.ws)))
    end

    if not d.out then
        wrapped(M.theme.secondary, mate.name .. ' is not summoned: saved settings apply when called. Summon ' .. mate.name
            .. ' and press Refresh to choose a specific weapon skill.')
    elseif d.applied == false then
        wrapped(M.theme.gold, 'Saved but not in use yet: press Apply WS settings now.')
    end

    g.Separator()
    local labelW = s(110)
    local function label(text)
        label_text(text)
        g.SameLine(labelW)
    end

    label('Control')
    width(s(200))
    local control = combo('##gsq-ws-ctl', e.control, { 0, 1 }, function(v) return v == 1 and 'Custom' or 'Squad default' end,
        function(v) return v == 1 and 'Your own mode, TP and weapon skill.' or 'The automatic party skillchains (as without Gambits).' end)
    if control ~= e.control and (control == 0 or d.engine) then
        e.control = control
    end

    if e.control == 1 then
        label('Mode')
        width(s(200))
        e.mode = combo('##gsq-ws-mode', e.mode, { 1, 2, 3, 4 }, function(v) return M.WS_MODES[v] or '?' end,
            function(v) return M.WS_MODE_HELP[v] end)
        tooltip(M.WS_MODE_HELP[e.mode] or '')
        if g.SetCursorPosX then
            g.SetCursorPosX(labelW)
        end

        wrapped(M.theme.secondary, M.WS_MODE_HELP[e.mode] or '')
        if e.mode ~= 2 then
            label(e.mode == 4 and 'TP' or 'TP to open')
            width(s(120))
            e.tp = combo('##gsq-ws-tp', e.tp, M.WS_TPS, function(v) return tostring(v) end)
            if e.mode == 3 then
                same_if_fits(s(300), labelW)
                wrapped(M.theme.secondary, '(opening only: closing is allowed from 1000 TP)')
            end
        end

        label('Weapon skill')
        width(s(240))
        local ids = { 0 }
        local inList = e.ws == 0
        for _, it in ipairs(w.list or {}) do
            ids[#ids + 1] = it.id
            inList = inList or it.id == e.ws
        end

        if not inList then
            ids[#ids + 1] = e.ws -- (the saved choice stays selectable, even when not in the list now)
        end

        e.ws = combo('##gsq-ws-ws', e.ws, ids, M.ws_name, function(v) return v == 0 and M.WS_BEST_HELP or nil end)
        tooltip(e.ws == 0 and M.WS_BEST_HELP or ('Only ' .. M.ws_name(e.ws) .. ' (when the mate can use it; otherwise Best available).'))
        if w.list == nil then
            same_if_fits(s(170), labelW)
            note(d.out and '(loading the list...)' or '(summon to see the list)')
        elseif not inList then
            same_if_fits(s(120), labelW)
            colored(M.theme.bad, '(not usable now)')
        end

        if g.SetCursorPosX then
            g.SetCursorPosX(labelW)
        end

        wrapped(M.theme.secondary, M.WS_3000_HELP)
    end

    g.Separator()
    local dirty = M.ws_dirty()
    with_colors({ { 'ImGuiCol_Button', M.theme.goGold }, { 'ImGuiCol_ButtonHovered', times(M.theme.goGold, 1.15) },
                  { 'ImGuiCol_Text', M.theme.goText } }, function()
        if button((dirty and 'Save *' or 'Save') .. '##gsq-ws-save', s(90)) then
            M.ws_save(mate.slot, e)
        end
    end)
    tooltip('Store these settings for ' .. mate.name .. ' as ' .. mate.job .. ' (the server checks them).')
    same_if_fits(s(100))
    if button('Apply WS settings now##gsq-ws-apply') then M.ws_apply(mate.slot) end
    tooltip('Use the saved settings on ' .. mate.name .. ' now, without calling again (' .. mate.name .. ' must be summoned).')
    same_if_fits(s(170))
    if button('Reset to Squad default##gsq-ws-reset') then M.ws_reset(mate.slot) end
    tooltip('Back to the automatic skillchains for ' .. mate.job .. '. Your Custom choices are kept for later. Then Apply WS settings now.')
    same_if_fits(s(70))
    if button('Refresh##gsq-ws-refresh') then S.ws = nil end
end
M.ws_panel = ws_panel

-- (0.3.1) Weapon Skills as a collapsible section below the rule editor (was a second tab): the same panel, settings,
-- requests and buttons; collapsed it shows one summary line. Its open state is remembered (addon settings).
local function ws_section(mate)
    if not M.ws_supported() then
        return
    end

    -- (0.4.23, the owner) weapon skills only by rules (server capability wsonly1): Control, Mode and the chosen weapon skill
    -- are gone - a weapon skill rule says when and which. What is left of this section is the WS gear set.
    if M.cap('wsonly1') then
        -- (0.4.28, server capability wspref1) the section also holds the mate's preferred weapon skills
        local hasPref = M.cap('wspref1')
        -- (0.4.30, Discord blitz: "Preferred List is not available for player gambits"; server capability wspref2) you and
        -- the bots have the preferred list too; the gear set stays a squad mate's (they wear their own gear)
        -- (0.4.39, botsec1) a bot of your party has the gear set too (worn from what it carries); you never
        local notMate = not M.squad_sections(mate)
        if notMate then
            hasPref = hasPref and M.cap('wspref2')
            if not hasPref then
                return
            end
        elseif not (M.cap('wsset') or hasPref) then
            return
        end

        local gg = imgui()
        gg.Separator()
        local openSet = S.wsOpen == true
        local title = (notMate and 'Weapon skills (preferred list): ' or (hasPref and 'Weapon skills (preferred list, gear set): ' or 'Weapon skill gear set: '))
            .. mate.name .. ' (' .. mate.job .. ')##gsq-ws-section'
        if gg.CollapsingHeader then
            if gg.SetNextItemOpen then
                gg.SetNextItemOpen(openSet)
            end

            openSet = gg.CollapsingHeader(title) == true
        elseif button((openSet and '[-] ' or '[+] ') .. title) then
            openSet = not openSet
        end

        tooltip((notMate and ('The weapon skills ' .. mate.name .. ' prefers as ' .. mate.job .. '. ')
            or ('The gear ' .. mate.name .. ' puts on right before a weapon skill, as ' .. mate.job .. '. ')) .. 'When and which weapon skill '
            .. 'are rules of its Rule Set ("Weapon skill"). Click to ' .. (openSet and 'close' or 'open') .. ' this section.')
        if openSet ~= (S.wsOpen == true) then
            S.wsOpen = openSet
            if api.set_pref then
                api.set_pref('ws_open', openSet)
            end
        end

        if openSet then
            M.wp_block(mate)
            M.wx_block(mate)
        elseif notMate then
            wrapped(M.theme.secondary, 'Open to choose which weapon skills ' .. mate.name .. ' prefers.')
        elseif hasPref then
            wrapped(M.theme.secondary, 'Open to choose which weapon skills ' .. mate.name .. ' prefers, and the gear it wears for a weapon skill.')
        else
            wrapped(M.theme.secondary, 'Open to see and change the gear ' .. mate.name .. ' wears for a weapon skill.')
        end

        return
    end

    local g = imgui()
    g.Separator()
    local open = S.wsOpen == true
    if g.CollapsingHeader then
        if g.SetNextItemOpen then
            g.SetNextItemOpen(open)
        end

        local shown = g.CollapsingHeader('Weapon Skills: ' .. mate.name .. ' (' .. mate.job .. ')##gsq-ws-section')
        open = shown == true
    elseif button((open and '[-] ' or '[+] ') .. 'Weapon Skills: ' .. mate.name .. '##gsq-ws-section') then
        open = not open -- (a binding without CollapsingHeader)
    end

    tooltip('The weapon skill settings of ' .. mate.name .. ' as ' .. mate.job .. ': separate from Rule Sets, with their own '
        .. 'Save. Click to ' .. (open and 'close' or 'open') .. ' this section.')
    if open ~= (S.wsOpen == true) then
        S.wsOpen = open
        if api.set_pref then
            api.set_pref('ws_open', open)
        end
    end

    if open then
        ws_panel(mate, true)
        M.wx_block(mate)
    else
        wrapped(M.theme.secondary, M.ws_summary(mate))
    end
end
M.ws_section = ws_section

-- ---------------------------------------------------------------- (0.4.28, server capability "wspref1") preferred weapon skills
-- One ordered list per mate and main job (at most 6). With a list, the mate's weapon skill rules ("Best") choose only among
-- the listed ones: the one that makes the best skillchain when one is open (ties: the higher in the list), else the first
-- it can use. When it can use none of them now, the list is not applied. Picked from what the called mate can use now
-- (the wsl answer); every change is stored at once (the server answers with the list).
M.WP_MAX = 6

-- GSQ|n|wp|slot|JOB|id:NAME,id:NAME or -|out|eng|used -> d, or nil + why
function M.parse_wp(items)
    local f = items[1]
    if f == nil or f[3] ~= 'wp' or #f < 9 or tonumber(f[4]) == nil then
        return nil, 'the answer was not readable'
    end

    local d = { slot = tonumber(f[4]), job = f[5], ids = {}, names = {}, out = f[7] == '1', engine = f[8] == '1', used = tonumber(f[9]) }
    if f[6] ~= '-' then
        for _, entry in ipairs(split(f[6] or '', ',')) do
            local id, name = string.match(entry, '^(%d+):([%w_]+)$')
            if id == nil then
                return nil, 'the list was cut or changed (' .. entry .. ')'
            end

            d.ids[#d.ids + 1] = tonumber(id)
            d.names[tonumber(id)] = name
        end
    end

    return d
end

local function wp_request(words, slot, done, failWhat)
    local request = S.wp
    read_request(words, function(items)
        local d, why = M.parse_wp(items)
        if d == nil or d.slot ~= slot then
            return false, why or 'the answer was for another mate'
        end

        if S.wp == request then S.wp = { slot = slot, data = d } end
        if done then
            done(d)
        end

        return true
    end, function(why)
        if S.wp and S.wp == request and S.wp.slot == slot then
            S.wp.loading = false
            if failWhat == nil then
                S.wp.error = why
            end
        end

        say((failWhat or 'Could not load the preferred weapon skills') .. ': ' .. why, false)
    end)
end

function M.wp_load(slot)
    S.wp = { slot = slot, loading = true }
    wp_request({ 'wpg', tostring(slot) }, slot)
end

-- a copy of the list to change (the stored one is only replaced by the server's answer)
function M.wp_copy(ids)
    local out = {}
    for i, id in ipairs(ids) do
        out[i] = id
    end

    return out
end

-- stores the whole list (ids in order; none = the list is cleared)
function M.wp_save(slot, ids)
    if M.busy() then
        return busy_say()
    end

    local parts = {}
    for i, id in ipairs(ids) do
        parts[i] = string.format('%d', id)
    end

    wp_request({ 'wps', tostring(slot), #parts > 0 and table.concat(parts, '.') or '-' }, slot, function(d)
        say(#d.ids == 0 and 'Preferred weapon skills cleared: it chooses among all its weapon skills.'
            or string.format('Preferred weapon skills saved: %d.%s', #d.ids, d.out and ' In use now.' or ' They apply when the mate is called.'))
    end, 'Preferred weapon skills NOT saved')
    return true
end

-- the name to show for a listed weapon skill: as the called mate's list has it, else the server's name
function M.wp_name(d, id)
    return (S.wsNames and S.wsNames[id]) or M.pretty(d.names[id] or ('weapon skill ' .. id))
end

-- what the closed section and the block's status line say
function M.wp_summary(d)
    if d == nil then
        return 'Loading...'
    elseif #d.ids == 0 then
        return 'No preferred weapon skills: "Best" chooses among all of them.'
    end

    local names = {}
    for i, id in ipairs(d.ids) do
        names[i] = M.wp_name(d, id)
    end

    local text = 'Preferred: ' .. table.concat(names, ' > ') .. '.'
    if not d.engine then
        return text .. ' This map server does not use the list.'
    elseif d.out and d.used == 0 then
        return text .. ' It can use none of them now, so it chooses among all its weapon skills.'
    elseif d.out and d.used ~= nil and d.used < #d.ids then
        return text .. string.format(' It can use %d of them now.', d.used)
    end

    return text
end

function M.wp_block(mate)
    -- (0.4.30) you and the bots too, when the server narrows a character's list (capability wspref2)
    if not M.cap('wspref1') or (M.not_mate(mate) and not M.cap('wspref2')) then
        return
    end

    local g = imgui()
    g.Separator()
    heading('Preferred weapon skills: ' .. mate.name .. ' (' .. mate.job .. ')')
    wrapped(M.theme.secondary, 'With a list, "Weapon skill: Best" chooses only among these: the one that makes the best skillchain '
        .. 'when one is open, else the first one it can use. If it can use none of them (another weapon, a lower level), it '
        .. 'chooses among all its weapon skills as without a list.')
    local p = S.wp
    if p == nil or p.slot ~= mate.slot then
        if not M.busy() then
            M.wp_load(mate.slot)
        end

        note('Loading...')
        return
    end

    if p.error then
        colored(M.theme.bad, 'Could not load it: ' .. M.readable(p.error))
        if button('Try again##gsq-wp-retry') then S.wp = nil end
        return
    end

    local d = p.data
    if d == nil then
        note('Loading...')
        return
    end

    -- what the called mate can use now (the wsl answer), for the Add list and the "cannot use now" marks
    if (S.ws == nil or S.ws.slot ~= mate.slot) and not M.busy() then
        M.ws_load(mate.slot)
    end

    local usable, usableIds = (S.ws and S.ws.slot == mate.slot and S.ws.list) or nil, {}
    for _, e in ipairs(usable or {}) do
        usableIds[e.id] = true
    end

    local change = nil
    for i, id in ipairs(d.ids) do
        label_text(string.format('%d.', i))
        same(s(6))
        local canUse = usable == nil or usableIds[id] == true
        colored(canUse and M.theme.text or M.theme.muted, M.wp_name(d, id) .. (canUse and '' or '  (cannot use it now)'))
        same(s(10))
        if i > 1 and button('Up##gsq-wp-up' .. i) then
            change = M.wp_copy(d.ids)
            change[i - 1], change[i] = change[i], change[i - 1]
        end

        if i > 1 then same(s(4)) end
        if i < #d.ids and button('Down##gsq-wp-down' .. i) then
            change = M.wp_copy(d.ids)
            change[i + 1], change[i] = change[i], change[i + 1]
        end

        if i < #d.ids then same(s(4)) end
        if button('Remove##gsq-wp-del' .. i) then
            change = M.wp_copy(d.ids)
            table.remove(change, i)
        end
    end

    if #d.ids < M.WP_MAX then
        if usable == nil then
            -- (0.4.30) you: your gambits must be on (!gambits on); a bot: its engine must run here
            local how = (M.kind_of(mate) == 'me' and 'Turn your own gambits on (!gambits on) to add weapon skills')
                or (M.kind_of(mate) == 'bot' and (mate.name .. ' must be here with its gambits on to add weapon skills'))
                or ('Call ' .. mate.name .. ' to add weapon skills')
            note(d.out and 'Loading what it can use now...' or (how .. ': the list shows what it can use with the weapon it holds.'))
            -- (0.4.30, the owner: "I don't even know how to get this going") what the window knows is from when it last
            -- asked: after !gambits on (or calling the mate) it has to ask again. A button right here, instead of the
            -- Refresh at the top that nobody connects with this line.
            if not d.out and not M.busy() then
                if button('Check again##gsq-wp-check') then
                    S.ws, S.wp = nil, nil
                    M.load_mates()
                end
                tooltip('Asks the server again: use it after ' .. (M.kind_of(mate) == 'me' and 'turning your gambits on' or ('calling ' .. mate.name)) .. '.')
            end
        else
            local listed, choices, labels = {}, { 0 }, { [0] = 'Add a weapon skill...' }
            for _, id in ipairs(d.ids) do listed[id] = true end
            for _, e in ipairs(usable) do
                if not listed[e.id] then
                    choices[#choices + 1] = e.id
                    labels[e.id] = e.label
                end
            end

            if #choices > 1 then
                width(s(220))
                local pick = combo('##gsq-wp-add', 0, choices, function(v) return labels[v] or tostring(v) end)
                if pick ~= nil and pick ~= 0 then
                    change = M.wp_copy(d.ids)
                    change[#change + 1] = pick
                end
                tooltip('Only what ' .. mate.name .. ' can use now, with the weapon it holds and at its level.')
            elseif #d.ids == 0 then
                note(mate.name .. ' has no weapon skill it can use now.')
            end
        end
    end

    if #d.ids > 0 then
        same(s(10))
        if button('Clear list##gsq-wp-clear') then
            change = {}
        end
    end

    wrapped(M.theme.secondary, M.wp_summary(d))
    if change ~= nil then
        M.wp_save(mate.slot, change)
    end
end

-- ---------------------------------------------------------------- (F12, server capability "wsset") the WS gear set
-- One optional set per mate and main job, armor and accessories only: the server puts it on right before a weapon
-- skill and takes it off when the damage is done. The server checks every piece (given to the squad, job, level, slot,
-- a Rare item once) and says why a piece is left out. Requests: wxg (load), wxs (one piece), wxc (clear), wxl (choices).
M.WX_SLOTS = { 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15 }
M.WX_SLOT_NAMES = { [4] = 'Head', [5] = 'Body', [6] = 'Hands', [7] = 'Legs', [8] = 'Feet', [9] = 'Neck', [10] = 'Waist',
                    [11] = 'Ear 1', [12] = 'Ear 2', [13] = 'Ring 1', [14] = 'Ring 2', [15] = 'Back' }

-- GSQ|n|wx|slot|JOB|pieces|out|eng|active, then GSQ|n|wxp|eqslot|itemId|ok|Name|why ... -> d, or nil + why
function M.parse_wx(items)
    local f = items[1]
    if f == nil or f[3] ~= 'wx' or #f < 9 then
        return nil, 'the answer was not readable'
    end

    local d = { slot = tonumber(f[4]), job = f[5], count = tonumber(f[6]) or 0, out = f[7] == '1', engine = f[8] == '1',
                active = f[9] == '1', pieces = {} }
    for i = 2, #items do
        local p = items[i]
        local eq = tonumber(p[4] or '')
        if p[3] ~= 'wxp' or eq == nil or M.WX_SLOT_NAMES[eq] == nil then
            return nil, 'a line of the WS set was not readable'
        end

        d.pieces[eq] = { id = tonumber(p[5]) or 0, ok = p[6] == '1', name = (string.gsub(p[7] or '?', '_', ' ')),
                         why = (p[8] ~= nil and p[8] ~= '-') and p[8] or nil }
    end

    if d.slot == nil then
        return nil, 'the answer was not readable'
    end

    return d
end

-- GSQ|n|wxl|id:level:Name,... lines -> { { id, level, name } ... }, or nil + why
function M.parse_wxl(items)
    local list = {}
    for _, f in ipairs(items) do
        if f[3] ~= 'wxl' then
            return nil, 'a line of the item list was not readable'
        end

        for _, entry in ipairs(split(f[4] or '', ',')) do
            local id, level, name = string.match(entry, '^(%d+):(%d+):([%w_]+)$')
            if id == nil then
                return nil, 'the item list was cut or changed (' .. entry .. ')'
            end

            list[#list + 1] = { id = tonumber(id), level = tonumber(level), name = (string.gsub(name, '_', ' ')) }
        end
    end

    return list
end

local function wx_request(words, slot, done, failWhat)
    read_request(words, function(items)
        local d, why = M.parse_wx(items)
        if d == nil or d.slot ~= slot then
            return false, why or 'the answer was for another mate'
        end

        S.wx = S.wx and S.wx.slot == slot and S.wx or { slot = slot }
        S.wx.data, S.wx.loading, S.wx.error = d, false, nil
        if done then
            done(d)
        end

        return true
    end, function(why)
        if S.wx and S.wx.slot == slot then
            S.wx.loading = false
            if failWhat == nil then
                S.wx.error = why
            end
        end

        say((failWhat or 'Could not load the WS gear set') .. ': ' .. why, false)
    end)
end

function M.wx_load(slot)
    S.wx = { slot = slot, loading = true, eq = S.wx and S.wx.slot == slot and S.wx.eq or 4 }
    wx_request({ 'wxg', tostring(slot) }, slot)
end

function M.wx_list(slot, eq)
    read_request({ 'wxl', tostring(slot), tostring(eq) }, function(items)
        local list, why = M.parse_wxl(items)
        if list == nil then
            return false, why
        end

        if S.wx and S.wx.slot == slot then
            S.wx.choices, S.wx.choicesFor = list, eq
        end

        return true
    end, function(why)
        say('Could not load the item list: ' .. why, false)
    end)
end

-- store one piece (itemId 0 = none): the server checks it and answers with the whole set
function M.wx_set(slot, eq, itemId)
    if M.busy() then
        return busy_say()
    end

    S.progress = 'Saving the WS gear set...'
    wx_request({ 'wxs', tostring(slot), tostring(eq), tostring(itemId) }, slot, function(d)
        S.progress = nil
        say(string.format('WS gear set saved (server checked): %d piece%s.%s', d.count, d.count == 1 and '' or 's',
            d.out and ' In use from the next weapon skill.' or ' It applies when the mate is called.'))
    end, 'WS gear set NOT saved')
    return true
end

function M.wx_clear(slot)
    if M.busy() then
        return busy_say()
    end

    wx_request({ 'wxc', tostring(slot) }, slot, function()
        say('WS gear set cleared: the normal outfit for weapon skills too.')
    end, 'WS gear set NOT cleared')
    return true
end

function M.wx_summary(d)
    if d == nil then
        return 'Loading...'
    elseif d.count == 0 then
        return 'No WS gear set: weapon skills use the normal outfit.'
    end

    local bad = 0
    for _, p in pairs(d.pieces) do
        bad = bad + (p.ok and 0 or 1)
    end

    return string.format('%d piece%s for weapon skills%s.', d.count, d.count == 1 and '' or 's',
        bad > 0 and string.format(' (%d left out now)', bad) or '')
end

-- the WS gear set block inside the Weapon Skills section
function M.wx_block(mate)
    -- (unified gambits, 2026-12-07 manual test) you (slot 99) and bots (slot = the character id) wear their own gear: the
    -- squad mates' gear collection this set is picked from is not theirs, so the block is left out for them
    -- (0.4.39, botsec1) a bot of your party has it too: worn from what it carries (the server names a piece it does not)
    if not M.cap('wsset') or not M.squad_sections(mate) then
        return
    end

    local g = imgui()
    g.Separator()
    heading('WS gear set: ' .. mate.name .. ' (' .. mate.job .. ')')
    wrapped(M.theme.secondary, 'Armor and accessories worn only for the weapon skill itself: on right before it, off again when '
        .. 'its damage is done. Weapons and the look never change. Pieces follow the same rules as !squad equip.')
    local x = S.wx
    if x == nil or x.slot ~= mate.slot then
        if not M.busy() then
            M.wx_load(mate.slot)
        end

        note('Loading...')
        return
    end

    if x.error then
        colored(M.theme.bad, 'Could not load it: ' .. M.readable(x.error))
        if button('Try again##gsq-wx-retry') then S.wx = nil end
        return
    end

    local d = x.data
    if d == nil then
        note('Loading...')
        return
    end

    wrapped(M.theme.secondary, M.wx_summary(d))
    if not d.engine then
        wrapped(M.theme.gold, 'This needs the updated map server (xi_map) to be used in a fight.')
    end

    for _, eq in ipairs(M.WX_SLOTS) do
        local p = d.pieces[eq]
        if p then
            colored(p.ok and M.theme.text or M.theme.bad, string.format('%-7s %s', M.WX_SLOT_NAMES[eq], p.name))
            if not p.ok and p.why then
                tooltip('Left out now: ' .. p.why .. '. That slot keeps the normal gear.')
            end

            same_if_fits(s(80))
            if button('Remove##gsq-wx-del-' .. eq) then M.wx_set(mate.slot, eq, 0) end
        end
    end

    label_text('Slot')
    g.SameLine(s(60))
    width(s(110))
    local eq = combo('##gsq-wx-eq', x.eq or 4, M.WX_SLOTS, function(v) return M.WX_SLOT_NAMES[v] end)
    if eq ~= x.eq then
        x.eq, x.choices, x.pick = eq, nil, nil
    end

    same_if_fits(s(260))
    if x.choices == nil or x.choicesFor ~= x.eq then
        if button('Show items##gsq-wx-list') then M.wx_list(mate.slot, x.eq) end
        tooltip('The items ' .. mate.name .. ' may wear there (given to your squad, or all gear with Squad gear set to All gear).')
    else
        local ids = {}
        local names = {}
        for _, it in ipairs(x.choices) do
            ids[#ids + 1] = it.id
            names[it.id] = string.format('%s (Lv%d)', it.name, it.level or 0)
        end

        width(s(240))
        x.pick = combo('##gsq-wx-item', x.pick or ids[1], ids, function(v) return names[v] or tostring(v) end)
        same_if_fits(s(80))
        if x.pick and button('Put in set##gsq-wx-put') then M.wx_set(mate.slot, x.eq, x.pick) end
        if #ids == 0 then
            note('(nothing ' .. mate.name .. ' can wear there)')
        end
    end

    if d.count > 0 then
        if button('Clear the WS gear set##gsq-wx-clear') then M.wx_clear(mate.slot) end
        tooltip('Weapon skills use the normal outfit again.')
        same_if_fits(s(80))
    end

    if button('Refresh##gsq-wx-refresh') then S.wx = nil end
end

-- ---------------------------------------------------------------- (F13, server capability "smn") the Summoner section
-- Per SMN mate: the avatar setting, how it behaves (normal attacks, Rage, Ward, between pulls, support out of combat,
-- whether rules may switch the avatar) and ordered pact rules ("use PACT on TARGET when COND"). The server owns what the
-- mate may do and what it pays (summon MP, perpetuation, the player's Blood Pact check). Requests: smg (load), sms
-- (settings), smr (one rule), smd (delete), smm (move), smp (the pact list).
M.SMN_AVATARS = { [0] = 'Auto (weakness)', 'Carbuncle', 'Ifrit', 'Titan', 'Leviathan', 'Garuda', 'Shiva', 'Ramuh', 'Fenrir', 'Keep current',
                  'None: only for pacts', 'Diabolos' } -- (0.4.3, server cap smn4: 10 = no avatar of its own; 0.4.65, cap smn5: 11 = Diabolos)
-- the avatar choices this server takes (None only with cap smn4)
function M.smn_avatar_values(noNone)
    local v = { 0, 1, 2, 3, 4, 5, 6, 7, 8 }
    if M.cap('smn5') then
        v[#v + 1] = 11 -- (Diabolos, shown after Fenrir)
    end
    v[#v + 1] = 9
    if M.cap('smn4') and not noNone then
        v[#v + 1] = 10
    end
    return v
end
M.SMN_MODES = { [0] = 'Auto (job default)', 'Off', 'Rules only' }
-- (0.4.22, server capability stock2) the built-in Rage / Ward choice is gone: Auto means Rules only
function M.smn_mode_label(v)
    if M.cap('stock2') then
        return v == 1 and 'Off' or 'By rules'
    end

    return M.SMN_MODES[v]
end

-- (0.4.24) with stock2 the list is Rules / Off (the stored 0, once Auto, is shown as Rules and kept until changed)
function M.smn_mode_shown(v)
    return (M.cap('stock2') and v == 0) and 2 or v
end

function M.smn_mode_values()
    return M.cap('stock2') and { 2, 1 } or { 0, 1, 2 }
end

function M.smn_mode_help(kind)
    if M.cap('stock2') then
        return 'A ' .. (kind == 'rage' and 'Rage' or 'Ward') .. ' pact is used only by a rule: a Blood Pact rule of the Rule Set, or a pact '
            .. 'rule of this section. There is no automatic choice any more. Off: this section\'s ' .. (kind == 'rage' and 'Rage' or 'Ward')
            .. ' rules are not used.'
    end

    return M.SMN_HELP[kind]
end
M.SMN_BETWEEN = { [0] = 'Keep it out', 'Release it', 'Release when MP < 50%' }
M.SMN_TARGETS = { 'SELF', 'MASTER', 'PARTY', 'ENEMY' }
M.SMN_TARGET_NAMES = { SELF = 'Itself', MASTER = 'You', PARTY = 'A party member', ENEMY = 'The enemy' }
M.SMN_CONDS = { 'ALWAYS', 'NOT_STATUS', 'STATUS', 'HPP_LT', 'HPP_GTE', 'MY_MPP_GTE', 'MY_MPP_LT' }
M.SMN_COND_NAMES = { ALWAYS = 'Always', NOT_STATUS = 'Lacks status', STATUS = 'Has status', HPP_LT = 'HP % below',
                     HPP_GTE = 'HP % at least', MY_MPP_GTE = 'My MP % at least', MY_MPP_LT = 'My MP % below' }
M.SMN_WHENS = { 'COMBAT', 'IDLE', 'ANY' }
M.SMN_WHEN_NAMES = { COMBAT = 'In combat', IDLE = 'Out of combat', ANY = 'Both' }
M.SMN_HELP = {
    avatar = 'Auto: the avatar the enemy is weakest to (switches when a new fight starts). Keep current: never switches by itself. '
        .. 'A pact rule may still switch to the avatar it needs, unless you turn that off below.',
    -- (0.4.3) default avatar None
    none = 'None: only for pacts. No avatar comes out when a fight starts; a pact rule calls the avatar it needs, and it is '
        .. 'released when the pact is done (a moment later, in case the next rule wants the same avatar). Saves the upkeep '
        .. 'between pacts, but the avatar does not fight with normal attacks in between.',
    -- (0.4.3) with Blood Pact rules in the chosen Rule Set
    defaultAvatar = 'The avatar called at the start of a fight, and the one the mate goes back to after a Rule Set rule borrowed '
        .. 'another for a pact (a moment after that pact, unless the next rule wants the same avatar). Auto: the avatar the '
        .. 'enemy is weakest to. A switch waits for the switch hold and your own orders ("Lina Garuda", "release"); a pact that '
        .. 'has not gone off in 30 s is dropped.',
    engage = 'Whether the avatar fights the mate\'s target with normal attacks. Rage, its timer and MP never stop them. Not used '
        .. 'when the Rule Set has a pet command (Call, Fight, Heel, Release): then those rules decide.',
    rage = 'Auto: the strongest Rage for the level whenever it is ready (with the MP left over after protected rules). '
        .. 'Rules only: only your Rage rules. A kind of pact you have rules for never uses the job default.',
    ward = 'Auto: the job default wards (heals first, then debuffs, then buffs you lack). Rules only: only your Ward rules.',
    between = 'What happens to the avatar a few seconds after a fight. It is always released before the mate rests. Not used when '
        .. 'the Rule Set has a pet command (Call, Fight, Heel, Release): then a Release rule decides.',
    idle = 'Out-of-combat support: rules set to Out of combat or Both may call an avatar and use its pact between fights.',
    switch = 'Whether a pact rule may switch to the avatar it needs (only when the summon, the pact and the upkeep while it '
        .. 'waits are affordable).',
    -- (2026-11-28, Ruri; server cap smn3) the three steps of "Rules may switch"
    switch3 = 'Off: pact rules never switch the avatar.\n'
        .. 'Buffs only: with a chosen avatar, only buff (Ward) rules may call another avatar; it goes back to the chosen one as '
        .. 'soon as the buff is done. Rage rules use the chosen avatar\'s own pacts.\n'
        .. 'All pacts: any pact rule may call the avatar it needs (Claw calls Garuda), and the chosen avatar comes back as soon '
        .. 'as that pact is done.\n'
        .. 'With Auto or Keep current, Buffs only and All pacts are the same. A switch is made only when the summon, the pact '
        .. 'and the upkeep while it waits are affordable.',
    protect = 'Protected: the mate keeps this pact\'s MP for it; the default Rage is not used when it would dip below.',
}

function M.parse_smn(items)
    local f = items[1]
    if f == nil or f[3] ~= 'smn' or #f < 18 then
        return nil, 'the answer was not readable'
    end

    local d = { slot = tonumber(f[4]), job = f[5], avatar = tonumber(f[6]) or 0, engage = f[7] == '1', rage = tonumber(f[8]) or 0,
                ward = tonumber(f[9]) or 0, between = tonumber(f[10]) or 0, idle = f[11] == '1', ruleSwitch = f[12] == '1',
                out = f[13] == '1', current = f[14] ~= '-' and f[14] or nil, intent = f[15] ~= '-' and f[15] or nil,
                mp = tonumber(f[16]), maxmp = tonumber(f[17]), engine = f[18] == '1', rules = {} }
    d.switchAll = d.ruleSwitch and f[19] == '1' -- (server cap smn3: "Rules may switch: All pacts"; older servers send no 19th field)
    d.setPacts = tonumber(f[20] or '') or 0       -- (0.4.3, cap pact1: the chosen Rule Set's Blood Pact rules; 0 from an older server)
    for i = 2, #items do
        local r = items[i]
        if r[3] ~= 'smr' or #r < 11 then
            return nil, 'a rule line was not readable'
        end

        d.rules[#d.rules + 1] = { on = r[5] == '1', pact = r[6], target = r[7], cond = r[8], arg = r[9], when = r[10], protect = r[11] == '1' }
    end

    if d.slot == nil then
        return nil, 'the answer was not readable'
    end

    return d
end

function M.parse_smp(items)
    local list = {}
    for _, f in ipairs(items) do
        if f[3] ~= 'smp' then
            return nil, 'a line of the pact list was not readable'
        end

        for _, entry in ipairs(split(f[4] or '', ',')) do
            local name, avatar, level, kind, aim, effect, usable = string.match(entry, '^([%w_]+):([%w_]+):(%d+):(%a+):(%a+):([%w_%-]+):([01])$')
            if name == nil then
                return nil, 'the pact list was cut or changed (' .. entry .. ')'
            end

            list[#list + 1] = { name = name, avatar = avatar, level = tonumber(level), kind = kind, aim = aim,
                                effect = effect ~= '-' and effect or nil, usable = usable == '1' }
        end
    end

    return list
end

-- the rule as one readable line
function M.smn_rule_text(r)
    local cond = M.SMN_COND_NAMES[r.cond] or r.cond
    if r.cond ~= 'ALWAYS' then
        cond = cond .. ' ' .. tostring(r.arg)
    end

    return string.format('%s on %s when %s (%s)%s', M.pretty(r.pact or '?'), M.SMN_TARGET_NAMES[r.target] or r.target, cond,
        M.SMN_WHEN_NAMES[r.when] or r.when, r.protect and ', protected' or '')
end

local function smn_request(words, slot, done, failWhat)
    read_request(words, function(items)
        local d, why = M.parse_smn(items)
        if d == nil or d.slot ~= slot then
            return false, why or 'the answer was for another mate'
        end

        S.smn = S.smn and S.smn.slot == slot and S.smn or { slot = slot }
        S.smn.data, S.smn.loading, S.smn.error = d, false, nil
        S.smn.edit = { avatar = d.avatar, engage = d.engage, rage = d.rage, ward = d.ward, between = d.between, idle = d.idle,
                       ruleSwitch = d.ruleSwitch, switchAll = d.switchAll }
        if done then
            done(d)
        end

        return true
    end, function(why, kind, job)
        if S.smn and S.smn.slot == slot then
            S.smn.loading = false
            if failWhat == nil then
                S.smn.error = (job and job.code == 'notsmn') and 'notsmn' or why
            end
        end

        if not (job and job.code == 'notsmn') then
            say((failWhat or 'Could not load the Summoner settings') .. ': ' .. why, false)
        end
    end)
end

-- (0.4.3, 2026-11-30) the Summoner section's pact rules as Rule Set rules (the "Copy to a new Rule Set" button). Target
-- Enemy -> the target Enemy; "the Summoner's MP" -> MP with the subject Self (0.4.31: also with the target Enemy); "out of combat" -> the condition Out of combat; "both" -> two rules (in a fight,
-- and out of combat). "Protected MP" has no Rule Set form and is left out (counted). Returns rules, protectedCount.
M.SMN_TO_RS_TARGET = { SELF = 'SELF', MASTER = 'MASTER', PARTY = 'PARTY', ENEMY = 'TARGET' }
M.SMN_TO_RS_COND   = { MY_MPP_GTE = 'MPP_GTE', MY_MPP_LT = 'MPP_LT' }
function M.smn_rules_to_ruleset(rules)
    local out, protected = {}, 0
    for _, r in ipairs(rules or {}) do
        local target = M.SMN_TO_RS_TARGET[r.target or '']
        if target ~= nil and r.pact ~= nil then
            protected = protected + (r.protect and 1 or 0)
            local own = M.SMN_TO_RS_COND[r.cond or '']
            local base = { on = r.on ~= false, target = target, kind = 'pact', name = r.pact }
            -- (0.4.31, 2026-12-11, Discord Jaymz) Enemy with "the Summoner's MP": the target Enemy with the condition on This
            -- mate, as every other target (was the old "Enemy, checked on this mate" target)
            if own and target ~= 'SELF' then
                base.cond, base.arg, base.of1 = own, tostring(r.arg), 'SELF'
            elseif own then
                base.cond, base.arg = own, tostring(r.arg)
            else
                base.cond = r.cond or 'ALWAYS'
                base.arg = (base.cond ~= 'ALWAYS' and r.arg ~= nil) and tostring(r.arg) or nil
            end

            local function copy(extraOoc)
                local c = {}
                for k, v in pairs(base) do c[k] = v end
                if extraOoc then
                    if c.cond == 'ALWAYS' then
                        c.cond, c.arg, c.of1 = 'OUT_OF_COMBAT', nil, nil
                    else
                        c.cond2 = 'OUT_OF_COMBAT'
                    end
                end
                return c
            end

            if r.when == 'IDLE' then
                out[#out + 1] = copy(true)
            elseif r.when == 'ANY' then
                out[#out + 1] = copy(false)
                out[#out + 1] = copy(true)
            else
                out[#out + 1] = copy(false)
            end
        end
    end

    return out, protected
end

-- the copy as a new, unsaved Rule Set draft for the mate (as a template is): nil + why when there is nothing to copy
function M.smn_copy_to_ruleset(mate, rules)
    local list, protected = M.smn_rules_to_ruleset(rules)
    if #list == 0 then
        return nil, 'no pact rules to copy'
    end

    M.keep_unsaved()
    S.draft = { num = 0, rev = nil, job = 'SMN', name = (mate and mate.name or 'Summoner') .. ' pacts', flags = 'o', dirty = true,
                rules = list }
    S.checks = {}
    S.sel = 1
    say(string.format('%d pact rule(s) copied into a new Rule Set (not saved). Save it and choose it for %s: then its pacts '
        .. 'come from the Rule Set.%s', #list, mate and mate.name or 'the mate',
        protected > 0 and string.format(' "Protected MP" (%d rule(s)) has no Rule Set form and was left out.', protected) or ''),
        protected > 0 and 'warn' or nil)
    return S.draft
end

-- (0.4.3) the Blood Pact choices of a Rule Set rule: names in the server's order and their labels "Claw (Garuda rage, Lv1)".
-- pacts = the smp list (nil while it loads); a saved pact that is not in it stays selectable.
M.BURST_PACT_LABEL = 'Burst pact (the window\'s element)'
-- (0.4.39, 2026-12-11, server cap pact3) the Weakness pacts: chosen when the rule fires, by what the enemy is weak to
M.WEAK_PACTS = { 'WEAK_PHYSICAL', 'WEAK_ELEMENT' }
M.WEAK_PACT_LABEL = {
    WEAK_PHYSICAL = 'Weakness pact (physical): a Rage of the damage type it is weak to',
    WEAK_ELEMENT = 'Weakness pact (element): the magic pact of its weakest element',
}
M.WEAK_PACT_SHORT = { WEAK_PHYSICAL = 'Weakness pact (physical)', WEAK_ELEMENT = 'Weakness pact (element)' }
function M.pact_choices(pacts, current)
    local names, labels = {}, {}
    -- (0.4.4, server cap pact2) BURST: the avatar's magic pact for the element the open skillchain window takes
    if M.cap('pact2') or current == 'BURST' then
        names[1], labels.BURST = 'BURST', M.BURST_PACT_LABEL
    end

    -- (0.4.39) WEAK_PHYSICAL: the Rage (slashing, piercing, blunt) the enemy takes the most extra damage from, nothing when
    -- it has no physical weakness; WEAK_ELEMENT: the magic pact (from level 10) of its weakest element
    for _, w in ipairs(M.WEAK_PACTS) do
        if M.cap('pact3') or current == w then
            names[#names + 1], labels[w] = w, M.WEAK_PACT_LABEL[w]
        end
    end

    for _, p in ipairs(pacts or {}) do
        names[#names + 1] = p.name
        labels[p.name] = string.format('%s (%s %s, Lv%d)%s', M.pretty(p.name), M.pretty(p.avatar), p.kind, p.level,
            p.usable and '' or ' - not yet')
    end

    if current ~= nil and current ~= '' and labels[current] == nil then
        names[#names + 1] = current
        labels[current] = M.pretty(current)
    end

    return names, labels
end

function M.smn_load(slot)
    S.smn = { slot = slot, loading = true }
    smn_request({ 'smg', tostring(slot) }, slot)
    read_request({ 'smp', tostring(slot) }, function(items)
        local list, why = M.parse_smp(items)
        if list == nil then
            return false, why
        end

        if S.smn and S.smn.slot == slot then
            S.smn.pacts = list
        end

        return true
    end, function() end)
end

-- "Rules may switch" on the wire: 0 off, 1 buffs only, 2 all pacts (2 only to a server with cap smn3)
function M.smn_switch_word(e)
    if not e.ruleSwitch then
        return '0'
    end

    return (e.switchAll and M.cap('smn3')) and '2' or '1'
end

-- the three steps as one value for the menu (0 off, 1 buffs only, 2 all pacts), and back
M.SMN_SWITCH_NAMES = { [0] = 'Off', 'Buffs only', 'All pacts' }
function M.smn_switch_value(e)
    return not e.ruleSwitch and 0 or (e.switchAll and 2 or 1)
end

function M.smn_set_switch(e, v)
    e.ruleSwitch, e.switchAll = v ~= 0, v == 2
end

function M.smn_save_settings(slot, e)
    if M.busy() then
        return busy_say()
    end

    S.progress = 'Saving the Summoner settings...'
    smn_request({ 'sms', tostring(slot), tostring(e.avatar), e.engage and '1' or '0', tostring(e.rage), tostring(e.ward),
        tostring(e.between), e.idle and '1' or '0', M.smn_switch_word(e) }, slot, function(d)
        S.progress = nil
        say('Summoner settings saved (server confirmed).' .. (d.out and ' In use now.' or ' They apply when the mate is called.'))
    end, 'Summoner settings NOT saved')
    return true
end

-- (2026-12-06, r65) the Summoner settings a Stock starter brings ({ avatar, engage, between }: only those are changed)
function M.smn_preset_text(p)
    local e = p.preset or {}
    local parts = {}
    if e.avatar ~= nil then parts[#parts + 1] = 'default avatar ' .. (M.SMN_AVATARS[e.avatar] or tostring(e.avatar)) end
    if e.engage ~= nil then parts[#parts + 1] = 'normal attacks ' .. (e.engage and 'On' or 'Off') end
    if e.between ~= nil then parts[#parts + 1] = 'between pulls ' .. (M.SMN_BETWEEN[e.between] or tostring(e.between)) end
    return string.format('%s goes with these Summoner settings: %s.', p.name or 'This set', table.concat(parts, ', '))
end

-- the mate's own settings are read first (smg), then saved with the preset's values over them (sms); nothing else changes
function M.smn_apply_preset(slot, preset)
    if M.busy() then
        return busy_say()
    end

    if preset.avatar == 10 and not M.cap('smn4') then
        say('The default avatar "None" needs the updated server; nothing was changed.', false)
        return false
    end

    smn_request({ 'smg', tostring(slot) }, slot, function(d)
        local e = { avatar = d.avatar, engage = d.engage, rage = d.rage, ward = d.ward, between = d.between, idle = d.idle,
                    ruleSwitch = d.ruleSwitch, switchAll = d.switchAll }
        for k, v in pairs(preset) do e[k] = v end
        smn_request({ 'sms', tostring(slot), tostring(e.avatar), e.engage and '1' or '0', tostring(e.rage), tostring(e.ward),
            tostring(e.between), e.idle and '1' or '0', M.smn_switch_word(e) }, slot, function(d2)
            say('Summoner settings applied (server confirmed).' .. (d2.out and ' In use now.' or ' They apply when the mate is called.'))
        end, 'Summoner settings NOT applied')
    end, 'Could not read the Summoner settings; nothing was changed')
    return true
end

-- rule n = the position (count + 1 adds one)
function M.smn_save_rule(slot, n, r)
    if M.busy() then
        return busy_say()
    end

    local arg = (r.cond == 'ALWAYS') and '0' or tostring(r.arg or '')
    if arg == '' then
        say('The condition needs a value (a status such as HASTE, or a percentage).', false)
        return false
    end

    smn_request({ 'smr', tostring(slot), tostring(n), r.on == false and '0' or '1', r.pact, r.target, r.cond, arg, r.when,
        r.protect and '1' or '0' }, slot, function()
        say(string.format('Pact rule %d saved (server checked).', n))
    end, 'Pact rule NOT saved')
    return true
end

function M.smn_delete_rule(slot, n)
    if M.busy() then
        return busy_say()
    end

    smn_request({ 'smd', tostring(slot), tostring(n) }, slot, function() say('Pact rule removed.') end, 'Pact rule NOT removed')
    return true
end

function M.smn_move_rule(slot, n, dir)
    if M.busy() then
        return busy_say()
    end

    smn_request({ 'smm', tostring(slot), tostring(n), tostring(dir) }, slot, nil, 'Pact rule NOT moved')
    return true
end

-- the example: "use Hastega when you lack Haste" (in a fight and out of it; its MP is protected)
function M.smn_hastega_example()
    return { on = true, pact = 'HASTEGA', target = 'MASTER', cond = 'NOT_STATUS', arg = 'HASTE', when = 'ANY', protect = true }
end

-- (F13) the Summoner starter: the job's template, the same idea as the Rule Set starters (M.TEMPLATES), but made of the
-- Summoner section's settings and pact rules, because a Rule Set has no pet actions. Using it only fills an unsaved
-- starter in the Summoner section; "Save starter" puts it on the mate. Nothing else is changed.
M.SMN_STARTERS = { {
    name = 'Basic Summoner',
    about = 'Garuda for support. Normal avatar attacks on (the avatar keeps fighting when Rage is skipped). '
        .. 'Rule 1 (Ward): Hastega on you when you lack Haste, its MP protected - needs level 48 for Hastega, and Garuda '
        .. '(level 10; with spells from scrolls, Garuda\'s pact). Below level 48 the rule waits and the mate uses rule 2. '
        .. 'Rule 2 (Rage): Claw on the enemy only while the mate has at least 60% MP, so MP is kept for support. '
        .. 'Garuda is called and switched to by the pact rules, which check the summon cost, the pact cost and the Blood '
        .. 'Pact timer. The avatar is released before the mate rests (always). Avatar: the mate\'s own choice stays as it '
        .. 'is unless you pick another here. Rage and Ward: Rules only.',
    -- (B8, 2026-11-27) avatar nil = the mate's own avatar choice is kept (it used to be 9, Keep current, which replaced a
    -- saved Shiva and then brought the rules' Garuda)
    settings = { avatar = nil, engage = true, rage = 2, ward = 2, between = 0, idle = false, ruleSwitch = true },
    rules = {
        { on = true, pact = 'HASTEGA', target = 'MASTER', cond = 'NOT_STATUS', arg = 'HASTE', when = 'COMBAT', protect = true },
        { on = true, pact = 'CLAW', target = 'ENEMY', cond = 'MY_MPP_GTE', arg = '60', when = 'COMBAT', protect = false },
    },
} }

local function copyStarter(t)
    local out = { name = t.name, about = t.about, settings = {}, rules = {} }
    for k, v in pairs(t.settings) do out.settings[k] = v end
    for i, r in ipairs(t.rules) do
        local c = {}
        for k, v in pairs(r) do c[k] = v end
        out.rules[i] = c
    end

    return out
end

-- open the starter (a copy) in the mate's Summoner section, not saved
function M.smn_use_starter(mate, index)
    local t = M.SMN_STARTERS[index or 1]
    if t == nil then
        return nil, 'no Summoner starter'
    end

    if S.smn == nil or S.smn.slot ~= mate.slot then
        S.smn = nil -- (the section loads the mate's own settings first, then shows the starter beside them)
        S.smnStarterFor = { slot = mate.slot, starter = copyStarter(t) }
    else
        S.smn.starter = copyStarter(t)
    end

    S.smnOpen = true
    say(t.name .. ' starter opened in the Summoner section (not saved yet).')
    return true
end

-- the !gsq requests that put a starter on a mate as ONE change (server capability "smn1"): begin, the settings, every
-- rule (each checked when it arrives, nothing written), then the commit, which checks it all and only then replaces the
-- mate's settings and pact rules. A refused part changes nothing.
function M.smn_starter_requests(slot, starter, mateAvatar)
    local e = starter.settings
    -- (B8) an avatar you did not pick in the draft is not sent as a change: "-" (server cap smn2) keeps the mate's choice; an
    -- older server gets the mate's own value as loaded (mateAvatar)
    local avatar = e.avatar
    if not starter.avatarPicked then
        avatar = M.cap('smn2') and '-' or (mateAvatar or e.avatar or 0)
    end
    local out = { { 'smb', tostring(slot) },
                  { 'smbs', tostring(slot), tostring(avatar), e.engage and '1' or '0', tostring(e.rage), tostring(e.ward),
                    tostring(e.between), e.idle and '1' or '0', M.smn_switch_word(e) } }
    for i, r in ipairs(starter.rules) do
        out[#out + 1] = { 'smbr', tostring(slot), tostring(i), r.on == false and '0' or '1', r.pact, r.target, r.cond,
                          r.cond == 'ALWAYS' and '0' or tostring(r.arg or ''), r.when, r.protect and '1' or '0' }
    end

    out[#out + 1] = { 'smbc', tostring(slot), tostring(#starter.rules) }
    return out
end

-- Save starter: the parts one after the other; the commit's answer is the mate's new state. On any refusal the open
-- save is dropped (smba) and the mate keeps what it had.
function M.smn_apply_starter(slot, starter)
    if M.busy() then
        return busy_say()
    end

    if not M.cap('smn1') then
        say('Saving a starter needs the updated server (it is saved as one change there).', false)
        return false
    end

    local list = M.smn_starter_requests(slot, starter, S.smn and S.smn.slot == slot and S.smn.data and S.smn.data.avatar or nil)
    local function fail(i, why)
        read_request({ 'smba', tostring(slot) }, function() return true end, function() end)
        say(string.format('%s NOT saved: %s. Nothing was changed.', starter.name, M.readable(why or '?')), false)
    end

    local function step(i)
        local words = list[i]
        if i == #list then
            smn_request(words, slot, function()
                if S.smn then
                    S.smn.starter = nil
                end

                say(starter.name .. ' saved for this mate (server confirmed): its settings and ' .. #starter.rules .. ' pact rules.')
            end, starter.name .. ' NOT saved (nothing was changed)')
            return
        end

        read_request(words, function(items)
            local f = items[1]
            if f == nil or f[3] ~= 'smb' then
                return false, 'the answer was not readable'
            end

            step(i + 1)
            return true
        end, function(why) fail(i, why) end)
    end

    step(1)
    return true
end

-- ---------------------------------------------------------------- (0.4.73, server cap smnset1) Summoner settings in a Rule Set
-- (2026-12-30, Discord squad-suggestions; the owner: optional in the set) Default avatar, Normal attacks and Between pulls
-- are each either the mate's own (saved with Save settings, as before) or kept in a Rule Set: then they apply to every
-- Summoner that uses that set, and travel in its share code. The server keeps them on the set by itself, as it keeps the
-- gear sets for the modes: requests smnmode <num> and smnmodeset <num> <avatar|-> <1|0|-> <between|-> ("-" = not in the
-- set). S.smnSet.modes[num] = { avatar, engage, between, at }: what a saved set carries (each may be nil).
M.SMNSET_FROM = { [0] = 'Mate\'s own', 'This Rule Set' }
M.SMNSET_HELP = 'Mate\'s own: this mate\'s own setting, stored with Save settings.\nThis Rule Set: kept in the Rule Set open in '
    .. 'the editor, for every Summoner that uses it, and it goes into its share code. Saved at once.'

function M.smnset_ready()
    return M.cap('smnset1')
end

function M.smnset_any(v)
    return type(v) == 'table' and (v.avatar ~= nil or v.engage ~= nil or v.between ~= nil)
end

-- "default avatar Garuda, normal attacks Off, between pulls Release it" (only what is there)
function M.smnset_text(v)
    local parts = {}
    v = v or {}
    if v.avatar ~= nil then parts[#parts + 1] = 'default avatar ' .. (M.SMN_AVATARS[v.avatar] or tostring(v.avatar)) end
    if v.engage ~= nil then parts[#parts + 1] = 'normal attacks ' .. (v.engage and 'On' or 'Off') end
    if v.between ~= nil then parts[#parts + 1] = 'between pulls ' .. (M.SMN_BETWEEN[v.between] or tostring(v.between)) end
    return table.concat(parts, ', ')
end

-- the three words of the wire ("-" = not in the set)
function M.smnset_words(v)
    v = v or {}
    return v.avatar ~= nil and tostring(v.avatar) or '-', v.engage ~= nil and (v.engage and '1' or '0') or '-',
        v.between ~= nil and tostring(v.between) or '-'
end

function M.smnset_take(num, items)
    local f = items[1]
    if f == nil or f[3] ~= 'smnmode' then
        return false, 'the Summoner settings of the Rule Set were not readable'
    end

    local function number(word)
        if word == nil or word == '' or word == '-' then
            return nil
        end

        return tonumber(word)
    end

    local engage = nil
    if f[5] == '1' or f[5] == '0' then
        engage = f[5] == '1'
    end

    S.smnSet = S.smnSet or { modes = {} }
    S.smnSet.modes[num] = { avatar = number(f[4]), engage = engage, between = number(f[6]), at = now() }
end

-- what a saved Rule Set carries, or nil while it is not known yet (asked for quietly, one question at a time)
function M.smnset_get(num)
    if num == nil or num <= 0 or not M.smnset_ready() then
        return nil
    end

    S.smnSet = S.smnSet or { modes = {} }
    local known = S.smnSet.modes[num]
    local asked = S.smnSet.asked
    if known == nil and not (S.smnSet.failed or {})[num] and (asked == nil or asked.num ~= num or now() - asked.at > 6) and not T.busy() then
        S.smnSet.asked = { num = num, at = now() }
        read_request({ 'smnmode', tostring(num) }, function(items)
            return M.smnset_take(num, items)
        end, function()
            S.smnSet.failed = S.smnSet.failed or {}
            S.smnSet.failed[num] = true
        end, nil, true)
    end

    return known
end

-- the Rule Set open in the editor when it can carry them: a saved Summoner set (not the Stock view), or nil
function M.smnset_draft()
    local d = S.draft
    if d == nil or not M.smnset_ready() or d.job ~= 'SMN' or (d.num or 0) <= 0 or d.stockView then
        return nil
    end

    return d
end

-- what a draft carries for a share code: a saved set's, else what a code or a copy brought; nil for none
function M.smnset_of(d)
    if d == nil or d.job ~= 'SMN' then
        return nil
    end

    local v = d.smnWant
    if (d.num or 0) > 0 and not d.stockView and S.smnSet and S.smnSet.modes[d.num] then
        v = S.smnSet.modes[d.num]
    end

    return M.smnset_any(v) and { avatar = v.avatar, engage = v.engage, between = v.between } or nil
end

-- a saved Summoner set whose settings are not known yet (false once the server could not say)
function M.smnset_waits(d)
    if d == nil or d.job ~= 'SMN' or (d.num or 0) <= 0 or d.stockView or not M.smnset_ready() then
        return false
    end

    return not (S.smnSet and (S.smnSet.modes[d.num] or (S.smnSet.failed or {})[d.num]))
end

-- one setting chosen for the set (value nil: taken out of the set): saved on the Rule Set at once, its rules are not touched
function M.smnset_put(num, key, value)
    local known = S.smnSet and S.smnSet.modes[num] or {}
    local want = { avatar = known.avatar, engage = known.engage, between = known.between }
    want[key] = value
    if T.busy() then
        return busy_say()
    end

    local a, e, b = M.smnset_words(want)
    read_request({ 'smnmodeset', tostring(num), a, e, b }, function(items)
        return M.smnset_take(num, items)
    end, function(_, _, job)
        say('The Summoner setting was not saved on the Rule Set' .. ((type(job) == 'table' and job.error) and (': ' .. tostring(job.error)) or '.'), 'warn')
    end)
    return true
end

-- under the Rule Set's title (editor_panel): what a code or a copy brought is put on the set once it is saved, and one line
-- says what the set carries
function M.smnset_draw(d)
    if d == nil or d.job ~= 'SMN' or not M.smnset_ready() then
        return
    end

    local g = imgui()
    if (d.num or 0) <= 0 or d.stockView then
        if d.smnWant ~= nil and not d.stockView then
            g.TextDisabled((d.imported and 'Summoner settings from the code (' or 'Summoner settings from the copied set (')
                .. M.smnset_text(d.smnWant) .. '): set when you save the Rule Set.')
        end

        return
    end

    if d.smnWant ~= nil and not d.dirty and not T.busy() then
        local want = d.smnWant
        d.smnWant = nil
        local a, e, b = M.smnset_words(want)
        S.smnSet = S.smnSet or { modes = {} }
        read_request({ 'smnmodeset', tostring(d.num), a, e, b }, function(items)
            return M.smnset_take(d.num, items)
        end, function(_, _, job)
            say('The Summoner settings were not put on the Rule Set' .. ((type(job) == 'table' and job.error) and (': ' .. tostring(job.error)) or '.'), 'warn')
        end)
    end

    local carried = M.smnset_get(d.num)
    if M.smnset_any(carried) then
        wrapped(M.theme.secondary, 'For every Summoner that uses this Rule Set: ' .. M.smnset_text(carried) .. ' (Summoner section below).')
    end
end

-- the choice beside one of the three settings in the Summoner section: Mate's own / This Rule Set. setD: M.smnset_draft();
-- carried: what that set carries; own: the mate's own value, which the set takes when it is chosen
function M.smnset_from(key, setD, carried, own)
    if setD == nil or carried == nil then
        return
    end

    local g = imgui()
    local cur = carried[key] ~= nil and 1 or 0
    same(s(8))
    if setD.readonly then
        g.TextDisabled(M.SMNSET_FROM[cur])
        return
    end

    width(s(130))
    local picked = combo('##gsq-smn-from-' .. key, cur, { 0, 1 }, function(v) return M.SMNSET_FROM[v] end)
    tooltip(M.SMNSET_HELP)
    if picked ~= cur then
        if picked == 1 then
            M.smnset_put(setD.num, key, own)
        else
            M.smnset_put(setD.num, key, nil)
        end
    end
end

function M.smn_dirty()
    local m = S.smn
    if not (m and m.data and m.edit) then
        return false
    end

    local d, e = m.data, m.edit
    return d.avatar ~= e.avatar or d.engage ~= e.engage or d.rage ~= e.rage or d.ward ~= e.ward or d.between ~= e.between
        or d.idle ~= e.idle or d.ruleSwitch ~= e.ruleSwitch or (d.switchAll == true) ~= (e.switchAll == true)
end

-- (2026-11-28) the Summoner section's label column: as wide as its longest label at the current text size ("Support out of
-- combat" was cut at 150), never narrower than before
local function smn_label_w(g)
    local ok, w = pcall(g.CalcTextSize, 'Support out of combat')
    if ok and type(w) == 'number' and w > 0 then
        return math.max(s(150), w + s(14))
    end

    return s(185)
end
-- "Rules may switch": Off / Buffs only / All pacts on a server with cap smn3, else On / Off as before
local function smn_switch_field(id, e, onoffFn)
    if M.cap('smn3') then
        width(s(140))
        M.smn_set_switch(e, combo(id, M.smn_switch_value(e), { 0, 1, 2 }, function(v) return M.SMN_SWITCH_NAMES[v] end))
        tooltip(M.SMN_HELP.switch3)
    else
        width(s(90))
        e.ruleSwitch = onoffFn(id, e.ruleSwitch, M.SMN_HELP.switch)
    end
end

local function onoff(id, value, help)
    local v = combo(id, value and 1 or 0, { 1, 0 }, function(x) return x == 1 and 'On' or 'Off' end)
    tooltip(help or '')
    return v == 1
end

-- the fields of one pact rule (r is changed in place); pacts = the server's pact list
local function smn_rule_fields(r, pacts, idPrefix)
    local g = imgui()
    local labelW = s(150)
    local function label(text)
        label_text(text)
        g.SameLine(labelW)
    end

    local names, labels = {}, {}
    for _, p in ipairs(pacts or {}) do
        names[#names + 1] = p.name
        labels[p.name] = string.format('%s (%s %s, Lv%d)%s', M.pretty(p.name), M.pretty(p.avatar), p.kind, p.level, p.usable and '' or ' - not yet')
    end
    if #names == 0 then
        names = { r.pact }
    end

    label('Pact')
    width(s(260))
    r.pact = combo('##' .. idPrefix .. '-pact', r.pact, names, function(v) return labels[v] or M.pretty(v) end)
    label('Target')
    width(s(180))
    r.target = combo('##' .. idPrefix .. '-tgt', r.target, M.SMN_TARGETS, function(v) return M.SMN_TARGET_NAMES[v] end)
    label('When the target')
    width(s(180))
    r.cond = combo('##' .. idPrefix .. '-cond', r.cond, M.SMN_CONDS, function(v) return M.SMN_COND_NAMES[v] end)
    if r.cond ~= 'ALWAYS' then
        same_if_fits(s(140))
        width(s(130))
        r.arg = text_field('##' .. idPrefix .. '-arg', tostring(r.arg or ''), 24)
        tooltip((r.cond == 'NOT_STATUS' or r.cond == 'STATUS') and 'A status effect name, such as HASTE or PROTECT.' or 'A percentage, 0-100.')
    end
    label('Use it')
    width(s(180))
    r.when = combo('##' .. idPrefix .. '-when', r.when, M.SMN_WHENS, function(v) return M.SMN_WHEN_NAMES[v] end)
    label('Protect its MP')
    width(s(90))
    local p = combo('##' .. idPrefix .. '-prot', r.protect and 1 or 0, { 1, 0 }, function(x) return x == 1 and 'On' or 'Off' end)
    tooltip(M.SMN_HELP.protect)
    r.protect = p == 1
    label('Rule')
    width(s(90))
    local on = combo('##' .. idPrefix .. '-on', r.on ~= false and 1 or 0, { 1, 0 }, function(x) return x == 1 and 'On' or 'Off' end)
    tooltip('A rule that is off is kept but not used.')
    r.on = on == 1
end

-- (F13) the Summoner starter, open and not saved: its settings and rules can be changed here, then saved on the mate
function M.smn_starter_panel(mate, m)
    local g = imgui()
    local st = m.starter
    heading('Starter: ' .. st.name .. ' (not saved yet)')
    wrapped(M.theme.secondary, st.about)
    local e = st.settings
    local labelW = smn_label_w(g)
    local function label(text)
        label_text(text)
        g.SameLine(labelW)
    end

    local function onoffS(id, value, help)
        local v = combo(id, value and 1 or 0, { 1, 0 }, function(x) return x == 1 and 'On' or 'Off' end)
        tooltip(help or '')
        return v == 1
    end

    label('Avatar')
    width(s(180))
    -- (B8) shown as the mate's own choice until you pick another one (then that one is saved)
    if e.avatar == nil then
        e.avatar = m.data and m.data.avatar or 0
    end
    local picked = combo('##gsq-smst-av', e.avatar, M.smn_avatar_values(true), function(v) return M.SMN_AVATARS[v] end)
    if picked ~= e.avatar then
        e.avatar, st.avatarPicked = picked, true
    end
    tooltip(M.SMN_HELP.avatar .. (st.avatarPicked and '' or '\n\nThis is the mate\'s own choice: saving the starter keeps it.'))
    label('Normal attacks')
    width(s(90))
    e.engage = onoffS('##gsq-smst-eng', e.engage, M.SMN_HELP.engage)
    label('Rage')
    width(s(180))
    do local shown = M.smn_mode_shown(e.rage); local picked = combo('##gsq-smst-rage', shown, M.smn_mode_values(), function(v) return M.smn_mode_label(v) end); if picked ~= shown then e.rage = picked end end
    tooltip(M.smn_mode_help('rage'))
    label('Ward')
    width(s(180))
    do local shown = M.smn_mode_shown(e.ward); local picked = combo('##gsq-smst-ward', shown, M.smn_mode_values(), function(v) return M.smn_mode_label(v) end); if picked ~= shown then e.ward = picked end end
    tooltip(M.smn_mode_help('ward'))
    label('Between pulls')
    width(s(180))
    e.between = combo('##gsq-smst-btw', e.between, { 0, 1, 2 }, function(v) return M.SMN_BETWEEN[v] end)
    tooltip(M.SMN_HELP.between)
    label('Support out of combat')
    width(s(90))
    e.idle = onoffS('##gsq-smst-idle', e.idle, M.SMN_HELP.idle)
    label('Rules may switch')
    smn_switch_field('##gsq-smst-sw', e, onoffS)

    g.Separator()
    heading('Starter pact rules (in order)')
    for i, r in ipairs(st.rules) do
        colored(r.on and M.theme.text or M.theme.secondary, string.format('%d. %s%s', i, r.on and '' or '(off) ', M.smn_rule_text(r)))
        same_if_fits(s(80))
        if button('Edit##gsq-smst-ed' .. i) then
            st.editing = i
        end
    end

    if st.editing and st.rules[st.editing] then
        g.Separator()
        heading('Starter rule ' .. st.editing)
        smn_rule_fields(st.rules[st.editing], m.pacts, 'gsq-smst-r')
        if button('Done##gsq-smst-done') then st.editing = nil end
    end

    g.Separator()
    with_colors({ { 'ImGuiCol_Button', M.theme.goGold }, { 'ImGuiCol_ButtonHovered', times(M.theme.goGold, 1.15) },
                  { 'ImGuiCol_Text', M.theme.goText } }, function()
        if button('Save starter for ' .. mate.name .. '##gsq-smst-save') then
            M.smn_apply_starter(mate.slot, st)
        end
    end)
    local old = m.data and #m.data.rules or 0
    tooltip(string.format('Puts these settings and %d pact rules on %s%s. Rule Sets and their assignments are not changed.',
        #st.rules, mate.name, old > 0 and string.format(' (replacing its %d pact rule%s)', old, old == 1 and '' or 's') or ''))
    same_if_fits(s(80))
    if button('Discard starter##gsq-smst-drop') then m.starter = nil end
    tooltip('Close the starter without saving: ' .. mate.name .. ' keeps its own settings and rules.')
end

local function smn_panel(mate)
    local g = imgui()
    local m = S.smn
    if m == nil or m.slot ~= mate.slot then
        if not M.busy() then
            M.smn_load(mate.slot)
        end

        note('Loading...')
        return
    end

    if m.error == 'notsmn' then
        note(mate.name .. ' is not a Summoner now.')
        return
    elseif m.error then
        colored(M.theme.bad, 'Could not load them: ' .. M.readable(m.error))
        if button('Try again##gsq-smn-retry') then S.smn = nil end
        return
    end

    local d, e = m.data, m.edit
    if d == nil or e == nil then
        note('Loading...')
        return
    end

    if S.smnStarterFor and S.smnStarterFor.slot == mate.slot then
        m.starter, S.smnStarterFor = S.smnStarterFor.starter, nil
    end

    if not d.engine then
        wrapped(M.theme.gold, 'The map server here does not charge avatar upkeep yet (xi_map update needed); the rest works.')
    end

    if m.starter then
        return M.smn_starter_panel(mate, m)
    end

    if d.out then
        wrapped(M.theme.secondary, string.format('Now: %s%s. MP %s/%s.', d.current and M.pretty(d.current) or 'no avatar',
            d.intent and (', on its way to ' .. M.pretty(d.intent)) or '', tostring(d.mp or '?'), tostring(d.maxmp or '?')))
    else
        wrapped(M.theme.secondary, mate.name .. ' is not summoned: the settings and rules apply when called.')
    end

    local labelW = smn_label_w(g)
    local function label(text)
        label_text(text)
        g.SameLine(labelW)
    end

    -- (0.4.3, 2026-11-30, the owner: "a default avatar is reasonable, the rest should be controlled by Gambits") the chosen Rule
    -- Set has Blood Pact rules: they decide every pact, avatar switches included, so only the avatar's own settings stay here
    local fromSet = (d.setPacts or 0) > 0
    -- (0.4.73, server cap smnset1) Default avatar, Normal attacks and Between pulls: each the mate's own, or kept in the Rule
    -- Set open in the editor (a choice beside it, M.smnset_from). A setting the set carries shows and changes the set's
    -- value (saved at once); the mate's own stays as it is underneath.
    local setD = M.smnset_draft()
    local carried = setD ~= nil and M.smnset_get(setD.num) or nil
    local setLocked = setD ~= nil and setD.readonly == true
    label(fromSet and 'Default avatar' or 'Avatar')
    width(s(180))
    if carried ~= nil and carried.avatar ~= nil then
        local picked = combo('##gsq-smn-av-set', carried.avatar, M.smn_avatar_values(), function(v) return M.SMN_AVATARS[v] end,
            function(v) return v == 10 and M.SMN_HELP.none or nil end)
        if picked ~= carried.avatar and not setLocked then
            M.smnset_put(setD.num, 'avatar', picked)
        end
    else
        e.avatar = combo('##gsq-smn-av', e.avatar, M.smn_avatar_values(), function(v) return M.SMN_AVATARS[v] end,
            function(v) return v == 10 and M.SMN_HELP.none or nil end)
    end
    tooltip((fromSet and M.SMN_HELP.defaultAvatar or M.SMN_HELP.avatar) .. (M.cap('smn4') and ('\n\n' .. M.SMN_HELP.none) or ''))
    M.smnset_from('avatar', setD, carried, e.avatar)
    label('Normal attacks')
    width(s(90))
    if carried ~= nil and carried.engage ~= nil then
        local picked = onoff('##gsq-smn-eng-set', carried.engage, M.SMN_HELP.engage)
        if picked ~= carried.engage and not setLocked then
            M.smnset_put(setD.num, 'engage', picked)
        end
    else
        e.engage = onoff('##gsq-smn-eng', e.engage, M.SMN_HELP.engage)
    end
    M.smnset_from('engage', setD, carried, e.engage)
    if not fromSet then
        label('Rage')
        width(s(180))
        do local shown = M.smn_mode_shown(e.rage); local picked = combo('##gsq-smn-rage', shown, M.smn_mode_values(), function(v) return M.smn_mode_label(v) end); if picked ~= shown then e.rage = picked end end
        tooltip(M.smn_mode_help('rage'))
        label('Ward')
        width(s(180))
        do local shown = M.smn_mode_shown(e.ward); local picked = combo('##gsq-smn-ward', shown, M.smn_mode_values(), function(v) return M.smn_mode_label(v) end); if picked ~= shown then e.ward = picked end end
        tooltip(M.smn_mode_help('ward'))
    end
    label('Between pulls')
    width(s(180))
    if carried ~= nil and carried.between ~= nil then
        local picked = combo('##gsq-smn-btw-set', carried.between, { 0, 1, 2 }, function(v) return M.SMN_BETWEEN[v] end)
        if picked ~= carried.between and not setLocked then
            M.smnset_put(setD.num, 'between', picked)
        end
    else
        e.between = combo('##gsq-smn-btw', e.between, { 0, 1, 2 }, function(v) return M.SMN_BETWEEN[v] end)
    end
    tooltip(M.SMN_HELP.between)
    M.smnset_from('between', setD, carried, e.between)
    if not fromSet then
        label('Support out of combat')
        width(s(90))
        e.idle = onoff('##gsq-smn-idle', e.idle, M.SMN_HELP.idle)
        label('Rules may switch')
        smn_switch_field('##gsq-smn-sw', e, onoff)
    end

    local dirty = M.smn_dirty()
    with_colors({ { 'ImGuiCol_Button', M.theme.goGold }, { 'ImGuiCol_ButtonHovered', times(M.theme.goGold, 1.15) },
                  { 'ImGuiCol_Text', M.theme.goText } }, function()
        if button((dirty and 'Save settings *' or 'Save settings') .. '##gsq-smn-save') then
            M.smn_save_settings(mate.slot, e)
        end
    end)
    tooltip('Store ' .. mate.name .. '\'s own settings (the server checks them). An out mate uses them at once.')
    -- (0.4.73) which is which: Save settings is for the mate's own; what a Rule Set carries is saved with that set
    if M.smnset_ready() then
        local chosenSet = (mate.chosen or 0) > 0 and mate.chosen or nil
        if setD ~= nil and M.smnset_any(carried) then
            wrapped(M.theme.secondary, string.format('From this Rule Set ("%s"): %s. Saved in the Rule Set at once, for every Summoner that '
                .. 'uses it. Save settings stores only %s\'s own.', tostring(setD.name), M.smnset_text(carried), mate.name))
        elseif setD ~= nil and carried ~= nil then
            wrapped(M.theme.secondary, string.format('Save settings stores these for %s. Choose "This Rule Set" beside a setting to keep it in '
                .. '"%s" instead.', mate.name, tostring(setD.name)))
        else
            wrapped(M.theme.secondary, 'Save settings stores these for ' .. mate.name .. '. Default avatar, Normal attacks and Between pulls '
                .. 'can also be kept in a saved Summoner Rule Set of yours: open it in the editor.')
        end

        if setD ~= nil and M.smnset_any(carried) and chosenSet ~= setD.num then
            wrapped(M.theme.gold, mate.name .. ' does not use this Rule Set now: its own settings apply to it.')
        elseif chosenSet ~= nil and (setD == nil or chosenSet ~= setD.num) then
            local runs = M.smnset_get(chosenSet)
            if M.smnset_any(runs) then
                wrapped(M.theme.gold, string.format('%s\'s own Rule Set (%d) sets: %s. That wins over the settings here.', mate.name,
                    chosenSet, M.smnset_text(runs)))
            end
        end
    end

    g.Separator()
    if fromSet then
        -- (0.4.3) the pacts come from the Rule Set: this list and the settings above that are hidden are not used
        heading('Pacts: from the Rule Set')
        wrapped(M.theme.secondary, string.format('%s\'s chosen Rule Set has %d Blood Pact rule(s): they decide every pact, in '
            .. 'their order, and may borrow another avatar for one; %s then goes back to the default avatar. The pact rules '
            .. 'below (%d) are not used while that set is chosen.', mate.name, d.setPacts, mate.name, #d.rules))
        return
    end

    heading('Pact rules (in order: the first one that fits is used)')
    if #d.rules == 0 then
        note('No pact rules: the job default (the settings above) decides.')
    elseif M.cap('pact1') then
        -- (0.4.3) move them into a Rule Set: there they get every condition, target and the rule order of the set
        same_if_fits(s(220))
        if button('Copy to a new Rule Set##gsq-smn-copy') then
            M.smn_copy_to_ruleset(mate, d.rules)
        end
        tooltip('Puts these pact rules into a new, unsaved Summoner Rule Set (nothing here is changed or deleted). Save it and '
            .. 'choose it for ' .. mate.name .. ': then the pacts come from the Rule Set, with every condition and target, and '
            .. 'this section keeps only the avatar settings.')
    end

    for i, r in ipairs(d.rules) do
        colored(r.on and M.theme.text or M.theme.secondary, string.format('%d. %s%s', i, r.on and '' or '(off) ', M.smn_rule_text(r)))
        same_if_fits(s(220))
        if button('Edit##gsq-smn-ed' .. i) then
            m.draft = { n = i, on = r.on, pact = r.pact, target = r.target, cond = r.cond, arg = r.arg, when = r.when, protect = r.protect }
        end
        g.SameLine(0, s(4))
        if i > 1 and button('Up##gsq-smn-up' .. i) then M.smn_move_rule(mate.slot, i, -1) end
        g.SameLine(0, s(4))
        if i < #d.rules and button('Down##gsq-smn-dn' .. i) then M.smn_move_rule(mate.slot, i, 1) end
        g.SameLine(0, s(4))
        if button('Delete##gsq-smn-del' .. i) then M.smn_delete_rule(mate.slot, i) end
    end

    local r = m.draft
    if r == nil then
        if #d.rules < 8 and button('New pact rule##gsq-smn-new') then
            m.draft = { n = #d.rules + 1, on = true, pact = 'HASTEGA', target = 'MASTER', cond = 'NOT_STATUS', arg = 'HASTE', when = 'COMBAT', protect = false }
        end
        same_if_fits(s(260))
        if #d.rules < 8 and button('Add example: Hastega when you lack Haste##gsq-smn-ex') then
            M.smn_save_rule(mate.slot, #d.rules + 1, M.smn_hastega_example())
        end
        tooltip('Garuda is called only if needed and affordable (summon + Hastega + upkeep while it waits); it is not used if you '
            .. 'get Haste from someone else first; only one Summoner goes for it; in a fight Garuda keeps attacking afterwards.')
        return
    end

    g.Separator()
    heading(r.n > #d.rules and 'New pact rule' or ('Rule ' .. r.n))
    local names, labels = {}, {}
    for _, p in ipairs(m.pacts or {}) do
        names[#names + 1] = p.name
        labels[p.name] = string.format('%s (%s %s, Lv%d)%s', M.pretty(p.name), M.pretty(p.avatar), p.kind, p.level, p.usable and '' or ' - not yet')
    end
    if #names == 0 then
        names = { r.pact }
    end

    label('Pact')
    width(s(260))
    r.pact = combo('##gsq-smn-pact', r.pact, names, function(v) return labels[v] or M.pretty(v) end)
    label('Target')
    width(s(180))
    r.target = combo('##gsq-smn-tgt', r.target, M.SMN_TARGETS, function(v) return M.SMN_TARGET_NAMES[v] end)
    label('When the target')
    width(s(180))
    r.cond = combo('##gsq-smn-cond', r.cond, M.SMN_CONDS, function(v) return M.SMN_COND_NAMES[v] end)
    if r.cond ~= 'ALWAYS' then
        same_if_fits(s(140))
        width(s(130))
        r.arg = text_field('##gsq-smn-arg', tostring(r.arg or ''), 24)
        tooltip((r.cond == 'NOT_STATUS' or r.cond == 'STATUS') and 'A status effect name, such as HASTE or PROTECT.' or 'A percentage, 0-100.')
    end
    label('Use it')
    width(s(180))
    r.when = combo('##gsq-smn-when', r.when, M.SMN_WHENS, function(v) return M.SMN_WHEN_NAMES[v] end)
    label('Protect its MP')
    width(s(90))
    r.protect = onoff('##gsq-smn-prot', r.protect, M.SMN_HELP.protect)
    label('Rule')
    width(s(90))
    r.on = onoff('##gsq-smn-on', r.on ~= false, 'A rule that is off is kept but not used.')

    if button('Save rule##gsq-smn-rsave') then
        if M.smn_save_rule(mate.slot, r.n, r) then
            m.draft = nil
        end
    end
    same_if_fits(s(80))
    if button('Cancel##gsq-smn-rcancel') then m.draft = nil end
end
M.smn_panel = smn_panel

local function smn_section(mate)
    -- (0.4.19, review #55 K1) never for you or a bot: the section's avatar switch would dismiss a real character's avatar
    -- (0.4.39, botsec1) a bot of your party has it too (its avatar is changed by the bot code, never the trust switch)
    if not M.cap('smn') or mate.job ~= 'SMN' or not M.squad_sections(mate) then
        return
    end

    local g = imgui()
    g.Separator()
    local open = S.smnOpen == true
    if g.CollapsingHeader then
        if g.SetNextItemOpen then
            g.SetNextItemOpen(open)
        end

        open = g.CollapsingHeader('Summoner: ' .. mate.name .. '##gsq-smn-section') == true
    elseif button((open and '[-] ' or '[+] ') .. 'Summoner: ' .. mate.name .. '##gsq-smn-section') then
        open = not open
    end

    tooltip(M.smnset_ready() and ('How ' .. mate.name .. ' uses avatars and Blood Pacts. Its own settings and pact rules are stored here; '
        .. 'Default avatar, Normal attacks and Between pulls can be kept in a Rule Set instead.')
        or ('How ' .. mate.name .. ' uses avatars and Blood Pacts: settings and pact rules, separate from Rule Sets.'))
    S.smnOpen = open -- (for this session; not a saved setting, so the settings file stays as it was)

    if open then
        smn_panel(mate)
    else
        local m = S.smn
        if m and m.slot == mate.slot and m.data then
            wrapped(M.theme.secondary, string.format('Avatar: %s. %d pact rule%s.', M.SMN_AVATARS[m.data.avatar] or '?', #m.data.rules,
                #m.data.rules == 1 and '' or 's'))
        else
            wrapped(M.theme.secondary, 'Open to see and change ' .. mate.name .. '\'s avatar settings and pact rules.')
        end
    end
end
M.smn_section = smn_section

-- ---------------------------------------------------------------- (0.3.2) party roles (!gsq version 7: prl, prs)
-- Who the Rule Sets' Tank / Melee / Mage / Ranged targets (and a Bard's role songs) mean: the server's party roles
-- (!squad partyrole), NOT the Squad menu's Role. The server is the authority: a row shows only what an answer said, a
-- change is shown only once the server confirms it, and an older answer never overwrites a newer one (S.rolesGen).
M.ROLES_SERVER = 7
M.ROLE_NAMES   = { [0] = 'Auto', 'Tank', 'Melee', 'Mage', 'Ranged' }
M.ROLE_LETTER  = { 'T', 'M', 'C', 'R' }
M.LETTER_NAME  = { T = 'Tank', M = 'Melee', C = 'Mage', R = 'Ranged' }
M.ROLE_VALUES  = { 0, 1, 2, 3, 4 }
M.ROLES_HELP   = 'Gambits Party Roles: who the Tank, Melee, Mage (CASTER), Ranged and Healer targets, and a Bard\'s role songs, '
    .. 'reach, who the camp counts as a healer, and who keeps a shield instead of a second weapon (a Tank). This is the '
    .. 'only place a role is set, for you, your squad mates and the bots of your party.'
M.ROLES_AUTO_HELP = 'Auto = by main job. Some jobs count for more than one target: a PLD is Tank and Melee, a RUN is Tank, '
    .. 'Melee and Mage. Tank = PLD or RUN; Melee = WAR MNK THF PLD DRK BST SAM NIN DRG BLU PUP DNC RUN; Mage = WHM BLM RDM '
    .. 'BRD SMN BLU SCH GEO RUN; Ranged = RNG or COR.'
-- (0.4.9) with the server's capability prmulti: one role per job, and any number of roles ticked per member
M.ROLES_AUTO_HELP1 = 'Nothing ticked = by main job, one role each: Tank = PLD, RUN; Mage = WHM BLM RDM BRD SMN BLU SCH GEO; '
    .. 'Ranged = RNG, COR; Melee = every other job. Tick one or more to choose yourself (a RUN as Tank and Mage).'
M.ROLE_BIT = { 1, 2, 4, 8, 16 } -- (T M C R H) the server's SQUAD_ROLE: 1-5 one role, 16 + these bits several
-- (0.4.13, 2026-12-03, Discord Zariyah) Healer, the fifth role: with the server's capability healer1 (WHM by job)
M.ROLE_NAMES[5], M.ROLE_LETTER[5], M.LETTER_NAME.H = 'Healer', 'H', 'Healer'

function M.roles_multi()
    return M.cap('prmulti') == true
end

-- the role bits the server knows: T M C R, and H with healer1
function M.role_bits()
    return M.cap('healer1') == true and M.ROLE_BIT or { 1, 2, 4, 8 }
end

-- a stored role the editor understands: 0 auto, 1-5 one role, 17-47 several (16 + bits)
function M.role_valid(v)
    v = tonumber(v)
    return v ~= nil and v == math.floor(v) and ((v >= 0 and v <= 5) or (v > 16 and v <= 47))
end

-- the role bits of a stored role (0 for auto)
function M.role_mask(v)
    v = tonumber(v) or 0
    if v > 16 and v <= 47 then
        return v - 16
    end

    return M.ROLE_BIT[v] or 0
end

-- the stored value for some bits: one role as 1-5 (what older servers read), several as 16 + bits, none = 0 (auto)
function M.role_value(mask)
    for role, bit in ipairs(M.ROLE_BIT) do
        if mask == bit then
            return role
        end
    end

    return mask > 0 and (16 + mask) or 0
end

local function has_bit(mask, bit)
    return math.floor(mask / bit) % 2 == 1
end
M.has_bit = has_bit

-- "TC" from a stored role
function M.role_letters(v)
    local mask, out = M.role_mask(v), {}
    for i, bit in ipairs(M.ROLE_BIT) do
        if has_bit(mask, bit) then
            out[#out + 1] = M.ROLE_LETTER[i]
        end
    end

    return table.concat(out)
end

-- "Tank + Mage" / "Auto" for a stored role
function M.role_name(v)
    if M.role_mask(v) == 0 then
        return M.ROLE_NAMES[0]
    end

    local words = {}
    for c in string.gmatch(M.role_letters(v), '[TMCRH]') do
        words[#words + 1] = M.LETTER_NAME[c]
    end

    return table.concat(words, ' + ')
end
M.ROLES_UNSUPPORTED = 'Party roles need the server update (gambits_squad.lua version 7).'

function M.roles_supported()
    return S.server ~= nil and S.server ~= false and (S.server.version or 0) >= M.ROLES_SERVER
end

-- "Tank, Melee" from "TM" ("none" for no letter)
function M.role_words(letters)
    local words = {}
    for c in string.gmatch(letters or '', '[TMCRH]') do
        words[#words + 1] = M.LETTER_NAME[c]
    end

    return #words > 0 and table.concat(words, ', ') or 'none'
end

-- what a row counts as: an explicit role is exactly that target, auto is what its job gives
function M.role_effective(role, auto)
    local letters = M.role_letters(role)
    return letters ~= '' and letters or (auto or '')
end

-- the answer lines of prl / prs, checked strictly: nil and why for anything malformed (nothing half shown)
function M.parse_roles(items)
    local rows, byWho, party = {}, {}, {}
    for _, f in ipairs(items or {}) do
        if f[3] == 'pr' then
            local who, level, set = tonumber(f[4] or ''), tonumber(f[7] or ''), tonumber(f[8] or '')
            local live = f[11] == '-' and nil or tonumber(f[11] or '')
            if #f ~= 11 or who == nil or who < 0 or who ~= math.floor(who) or (f[5] or '') == '' or not string.match(f[6] or '', '^[%u%-]+$')
                or level == nil or set == nil or not M.role_valid(set) or not string.match(f[9] or '', '^[TMCRH]*$')
                or (f[10] ~= '0' and f[10] ~= '1') or (f[11] ~= '-' and (live == nil or not M.role_valid(live))) then
                return nil, 'a party role line was not readable'
            end

            if byWho[who] then
                return nil, 'a party role line came twice'
            end

            local row = { who = who, name = f[5], job = f[6], level = level, set = set, auto = f[9], out = f[10] == '1', live = live }
            byWho[who] = row
            rows[#rows + 1] = row
        elseif f[3] == 'pm' then
            if #f ~= 7 or (f[4] or '') == '' or not string.match(f[5] or '', '^[%u%-]+$') or (f[6] ~= 'p' and f[6] ~= 't')
                or not string.match(f[7] or '', '^[TMCRH]*$') then
                return nil, 'a party member line was not readable'
            end

            party[#party + 1] = { name = f[4], job = f[5], kind = f[6], targets = f[7] }
        else
            return nil, 'the answer had an unexpected line'
        end
    end

    table.sort(rows, function(a, b) return a.who < b.who end)
    return { rows = rows, byWho = byWho, party = party }
end

-- loads the list (only when the section is open; one request at a time)
function M.roles_load()
    if not M.roles_supported() or M.busy() then
        return false
    end

    S.rolesGen = (S.rolesGen or 0) + 1
    local gen = S.rolesGen
    S.roles = S.roles or {}
    S.roles.loading, S.roles.error = gen, nil
    read_request({ 'prl' }, function(items)
        local data, why = M.parse_roles(items)
        if data == nil or data.byWho[0] == nil then
            return false, why or 'the answer had no line for you'
        end

        if gen ~= S.rolesGen then
            -- an older answer: a newer list request or a confirmed change came since; it must not overwrite them
            if S.roles and S.roles.loading == gen then
                S.roles.loading = nil
            end

            return true
        end

        S.roles = data
        return true
    end, function(why)
        if S.roles and S.roles.loading == gen then
            -- (no automatic retry every frame: "Update" or Refresh asks again; the summary says the update failed)
            S.roles.loading, S.roles.stale = nil, nil
            S.roles.error = why
        end
    end)
    return true
end

-- changes one role on the server: who 0 = you, else a squad slot. The row shows the change only when the server's answer
-- (read back) says so; on any failure it keeps what the server had.
function M.roles_set(who, role)
    if not M.roles_supported() then
        return false
    end

    if M.busy() then
        return busy_say()
    end

    role = tonumber(role)
    local r = S.roles
    local row = r and r.byWho and r.byWho[who]
    if row == nil or row.pending or role == nil or not M.role_valid(role) or (role > 4 and not M.roles_multi()) then
        return false
    end

    S.rolesGen = (S.rolesGen or 0) + 1 -- (a list answer asked for before this change is older: it is not used)
    local token = {}
    row.pending = { role = role, token = token }
    local label = row.who == 0 and 'You' or row.name
    read_request({ 'prs', tostring(who), tostring(role) }, function(items)
        local data, why = M.parse_roles(items)
        if data == nil or #data.rows ~= 1 or data.rows[1].who ~= who or #data.party ~= 0 then
            return false, why or 'the answer was not for this change'
        end

        local cur = S.roles and S.roles.byWho and S.roles.byWho[who]
        if cur == nil or cur.pending == nil or cur.pending.token ~= token then
            return true -- (the list was loaded again meanwhile: that newer state stays)
        end

        local new = data.rows[1]
        for i, it in ipairs(S.roles.rows) do
            if it == cur then
                S.roles.rows[i] = new
            end
        end

        S.roles.byWho[who] = new
        if new.set ~= role then
            say(string.format('Party role NOT changed: the server still has %s as %s.', label, M.role_name(new.set)), false)
        else
            local what = role == 0 and ('Auto (' .. M.role_words(new.auto) .. ')') or M.role_name(role)
            say(string.format('%s: %s (server confirmed)%s', label, what, (new.out and new.live == new.set) and ', in effect now.'
                or ', from the next call.'))
        end

        return true
    end, function(why)
        local cur = S.roles and S.roles.byWho and S.roles.byWho[who]
        if cur and cur.pending and cur.pending.token == token then
            cur.pending = nil
        end

        say('Party role NOT changed: ' .. tostring(why) .. '. The list shows what the server has.', false)
    end)
    return true
end

-- the one-line summary: from EVERYONE the server reported in your party (your mates that are out, and the other members:
-- dualbox characters, other players, their trusts), never from your own list alone
-- (0.4.23) short: without the "Not summoned" list (the open section's table shows every member)
function M.roles_summary(r, short)
    if not M.roles_supported() then
        return M.ROLES_UNSUPPORTED
    elseif r and r.error then
        -- (never counts from an older list once an update failed)
        return 'Party roles could not be loaded (' .. r.error .. '). Open this section and press Update to try again.'
    elseif r == nil or r.rows == nil then
        return 'Open this section to see who counts as Tank, Melee, Mage and Ranged in your party.'
    elseif r.stale then
        return 'Party roles: your squad changed since the last update. Open this section to update the list.'
    end

    local names = { T = {}, M = {}, C = {}, R = {}, H = {} }
    local notOut = {}
    for _, row in ipairs(r.rows) do
        local label = row.who == 0 and 'You' or row.name
        if row.out then
            local letters = M.role_effective(row.live ~= nil and row.live or row.set, row.auto)
            for c in string.gmatch(letters, '[TMCRH]') do
                table.insert(names[c], label .. ((row.live or row.set) ~= 0 and ' (set)' or ''))
            end
        else
            notOut[#notOut + 1] = string.format('%s (%s)', label, M.role_words(M.role_effective(row.set, row.auto)))
        end
    end

    for _, pm in ipairs(r.party or {}) do
        for c in string.gmatch(pm.targets, '[TMCRH]') do
            table.insert(names[c], pm.name)
        end
    end

    local parts = {}
    for i, c in ipairs(M.ROLE_LETTER) do
        -- (0.4.13) Healer only with the server's healer1 (else the server sends no H)
        if c ~= 'H' or M.cap('healer1') == true or #names[c] > 0 then
            parts[#parts + 1] = M.LETTER_NAME[c] .. ': ' .. (#names[c] > 0 and table.concat(names[c], ', ') or 'nobody')
        end
    end

    local text = 'In your party at the last update - ' .. table.concat(parts, '; ') .. '.'
    if #(r.party or {}) > 0 then
        text = text .. string.format(' (Includes %d member%s of other characters, read-only.)', #r.party, #r.party == 1 and '' or 's')
    end

    if #notOut > 0 and not short then
        text = text .. ' Not summoned: ' .. table.concat(notOut, ', ') .. '.'
    end

    return text
end

local function role_status(row)
    if row.pending then
        note('saving...')
        tooltip('Waiting for the server to confirm the change.')
    elseif row.out and row.live == row.set then
        colored(M.theme.ok, 'in effect')
        tooltip('The server confirmed it; ' .. (row.who == 0 and 'your' or (row.name .. '\'s')) .. ' role is used from the next rule check.')
    elseif not row.out then
        note('applies when called')
        tooltip('Saved on the server; ' .. row.name .. ' gets it when called.')
    else
        colored(M.theme.gold, 'applies when called again')
        tooltip('Saved on the server, but ' .. row.name .. ' is out with another role: call it again (or use Assign & Apply).')
    end
end

-- (0.4.23, the owner: "tidy this up") the Party roles table: one column per role with its name once in the heading, the
-- role the job gives as a column of its own, and a status only where there is something to say. Returns the x of each
-- column at this Size: name, job, the role boxes, by job, status.
function M.role_columns()
    local n = #M.role_bits()
    local cols = { name = 0, job = s(170), boxes = {}, step = s(64) }
    for i = 1, n do
        cols.boxes[i] = s(250) + (i - 1) * cols.step
    end

    cols.auto = s(250) + n * cols.step + s(8)
    cols.status = cols.auto + s(130)
    return cols
end

local function role_table_head()
    local g = imgui()
    local cols = M.role_columns()
    colored(M.theme.muted, 'Member')
    g.SameLine(cols.job)
    colored(M.theme.muted, 'Job')
    for i = 1, #cols.boxes do
        g.SameLine(cols.boxes[i])
        colored(M.theme.muted, M.LETTER_NAME[M.ROLE_LETTER[i]])
    end

    g.SameLine(cols.auto)
    colored(M.theme.muted, 'By job')
    tooltip('The role a member has from its main job. It is used while no box is ticked, and follows a job change.')
end

-- one member's row of the table (several roles per member: M.roles_multi)
local function role_table_row(row)
    local g = imgui()
    local cols = M.role_columns()
    local who = row.who == 0 and ('You (' .. row.name .. ')') or row.name
    colored(row.out and M.theme.text or M.theme.secondary, who)
    tooltip(row.who == 0 and 'Your own role for your mates\' rules (e.g. Tank if you tank yourself).'
        or (row.out and (row.name .. ' is out.') or (row.name .. ' is not summoned: its role applies when it is called.')))
    g.SameLine(cols.job)
    note(string.format('%s %d', row.job, row.level))
    local disable = (row.pending ~= nil or M.busy()) and g.BeginDisabled ~= nil
    if disable then
        g.BeginDisabled(true)
    end

    local picked
    local mask = M.role_mask(row.set)
    scoped(nil, function() if disable then g.EndDisabled() end end, function()
        for i, bit in ipairs(M.role_bits()) do
            g.SameLine(cols.boxes[i])
            local box = { has_bit(mask, bit) }
            local name = M.LETTER_NAME[M.ROLE_LETTER[i]]
            if g.Checkbox('##gsq-role-' .. row.who .. '-' .. i, box) then
                picked = M.role_value(box[1] and (mask + bit) or (mask - bit))
            end

            tooltip(string.format('%s counts as %s for Rule Set targets, role songs and rolls while this is ticked.%s',
                row.who == 0 and 'You' or row.name, name, mask == 0 and ' Nothing is ticked now: by main job.' or ''))
        end
    end)
    if picked ~= nil and picked ~= row.set and not row.pending and not disable then
        M.roles_set(row.who, picked)
    end

    g.SameLine(cols.auto)
    colored(mask == 0 and M.theme.text or M.theme.muted, M.role_words(row.auto))
    tooltip(mask == 0 and 'No box is ticked: this role, from its main job, is used.' or 'Not used now: the ticked boxes decide. Untick them all to follow the job again.')
    -- a status only when there is something to say
    if row.pending then
        g.SameLine(cols.status)
        note('saving...')
        tooltip('Waiting for the server to confirm the change.')
    elseif row.out and row.live ~= row.set then
        g.SameLine(cols.status)
        colored(M.theme.gold, 'call again to apply')
        tooltip('Saved on the server, but ' .. row.name .. ' is out with another role: call it again (or use Assign & Apply).')
    end
end
M.role_table_row = role_table_row

local function role_row(row)
    local g = imgui()
    if M.roles_multi() then
        return role_table_row(row) -- (0.4.23) the table
    end

    local who = row.who == 0 and ('You (' .. row.name .. ')') or row.name
    label_text(who)
    if row.who == 0 then
        tooltip('Your own role for your mates\' rules (e.g. Tank if you tank yourself).')
    end

    same_if_fits(s(120))
    note(string.format('%s %d%s', row.job, row.level, row.out and '' or '  (not summoned)'))
    same_if_fits(s(180))
    width(s(170))
    local disable = (row.pending ~= nil or M.busy()) and g.BeginDisabled ~= nil
    if disable then
        g.BeginDisabled(true)
    end

    local picked
    if M.roles_multi() then
        -- (0.4.9, the owner) a box per role: any number ticked; none = by main job (one role per job)
        local mask = M.role_mask(row.set)
        scoped(nil, function() if disable then g.EndDisabled() end end, function()
            for i, bit in ipairs(M.role_bits()) do
                if i > 1 then
                    same(s(6))
                end

                local box = { has_bit(mask, bit) }
                local name = M.LETTER_NAME[M.ROLE_LETTER[i]]
                if g.Checkbox(name .. '##gsq-role-' .. row.who .. '-' .. i, box) then
                    picked = M.role_value(box[1] and (mask + bit) or (mask - bit))
                end

                tooltip(string.format('%s counts as %s for Rule Set targets, role songs and rolls while this is ticked.%s',
                    row.who == 0 and 'You' or row.name, name, mask == 0 and ' Nothing is ticked now: by main job.' or ''))
            end
        end)
        tooltip(M.ROLES_AUTO_HELP1)
        if picked ~= nil and picked ~= row.set and not row.pending and not disable then
            M.roles_set(row.who, picked)
        end

        same_if_fits(s(130))
        role_status(row)
        same_if_fits(s(140))
        note(mask == 0 and ('(by job: ' .. M.role_words(row.auto) .. ')') or ('(by job it would be ' .. M.role_words(row.auto) .. ')'))
        return
    end

    scoped(nil, function() if disable then g.EndDisabled() end end, function()
        picked = combo('##gsq-role-' .. row.who, row.set, M.ROLE_VALUES, function(v)
            if v == 0 then
                return 'Auto (' .. M.role_words(row.auto) .. ')'
            end

            return M.ROLE_NAMES[v] or '?'
        end, function(v)
            if v == 0 then
                return M.ROLES_AUTO_HELP
            end

            local others = string.gsub(row.auto or '', M.ROLE_LETTER[v] or '', '')
            return string.format('%s counts as %s only, whatever its job%s, for Rule Set targets and role songs. Kept until you '
                .. 'choose Auto, also when its job changes.', row.who == 0 and 'You' or row.name, M.ROLE_NAMES[v],
                others ~= '' and (': no longer ' .. M.role_words(others)) or '')
        end, function(v) return v == 0 and M.theme.secondary or nil end)
    end)
    tooltip(row.set == 0 and M.ROLES_AUTO_HELP or (M.role_name(row.set) .. ' was chosen for ' .. (row.who == 0 and 'you' or row.name)
        .. '. Choose Auto to follow the main job again.'))
    if picked ~= nil and picked ~= row.set and not row.pending and not disable then
        M.roles_set(row.who, picked)
    end

    same_if_fits(s(130))
    role_status(row)
    if row.set ~= 0 then
        same_if_fits(s(140))
        note('(by job: ' .. M.role_words(row.auto) .. ')')
    end
end

local function roles_section()
    local g = imgui()
    g.Separator()
    local open = S.rolesOpen == true
    local label = 'Party roles (who Tank / Melee / Mage / Ranged / Healer mean)##gsq-roles-section'
    if g.CollapsingHeader then
        if g.SetNextItemOpen then
            g.SetNextItemOpen(open)
        end

        open = g.CollapsingHeader(label) == true
    elseif button((open and '[-] ' or '[+] ') .. label) then
        open = not open
    end

    tooltip(M.ROLES_HELP .. ' Click to ' .. (open and 'close' or 'open') .. ' this section.')
    if open ~= (S.rolesOpen == true) then
        S.rolesOpen = open
        if api.set_pref then
            api.set_pref('roles_open', open)
        end
    end

    if not open then
        wrapped(M.theme.secondary, M.roles_summary(S.roles))
        return
    end

    if not M.roles_supported() then
        wrapped(M.theme.secondary, M.ROLES_UNSUPPORTED)
        return
    end

    local r = S.roles
    if r == nil or (r.stale and not r.loading) then
        M.roles_load()
        r = S.roles
    end

    if r == nil or r.rows == nil then
        if r and r.error then
            wrapped(M.theme.bad, 'Could not load the party roles: ' .. r.error)
            if button('Try again##gsq-roles-retry') then
                S.roles = nil
            end
        else
            note('(loading party roles...)')
        end

        return
    end

    wrapped(M.theme.secondary, M.roles_summary(r, M.roles_multi()))
    tooltip('Counted as the engine sees it now: the role, else the main job. A Rule Set target also needs the member alive, '
        .. 'in the zone and in range.')
    if M.roles_multi() then
        role_table_head()
    end

    for _, row in ipairs(r.rows) do
        g.PushID('gsq-role-row-' .. row.who)
        scoped(nil, function() g.PopID() end, function() role_row(row) end)
    end

    if #r.party > 0 then
        heading('Other party members (set on their own character)')
        tooltip('A dualbox character sets its own role in its own Gambits window (SQUAD tab, Party roles).')
        for _, pm in ipairs(r.party) do
            note(string.format('%s  %s  %s', pm.name, pm.job, M.role_words(pm.targets)))
        end
    end

    if r.error then
        wrapped(M.theme.bad, 'The last update failed: ' .. r.error)
    end

    if M.roles_multi() then
        note('No box ticked = the role of its main job. A change is saved at once; a member that is out takes it when it is called again.')
    end

    if button('Update##gsq-roles-update') then
        S.roles.stale, S.roles.error = true, nil
    end

    tooltip('Ask the server again who counts as what (after calling or dismissing mates, or a role set in chat).')
end
M.roles_section = roles_section

-- (0.3.1) the right side: the editor and the Weapon Skills section scroll together; the Save bar stays below them
local function right_panel(mate)
    local d = S.draft
    local browsing = S.browse ~= nil and S.browse.rules ~= nil -- (0.4.12: another job's set is shown read-only)
    -- (0.4.58b) with savenow1 there is no bar under the rules: the one Save is over them (0.4.58d: plan_save_band, drawn
    -- before the scrolling child, so it never scrolls away)
    local footerH = (browsing or M.plan_path()) and 0 or M.footer_height(d) -- (0.3.4: the bar's row, and its note line when it has one)
    if M.plan_band_shown() then
        M.stock_touched(d) -- (as editor_panel does first: the band names what will be saved)
        plan_save_band(d, d.readonly == true) -- (0.4.58d: above the scrolling child, always in view)
    end

    local bodyH = math.max(s(140), available_h() - footerH)
    S.layout.bodyH = bodyH
    plain_child('##gsq-right-body', { 0, bodyH }, function()
        local afterList = editor_panel()
        if browsing then
            return -- (0.4.12: this mate's sections belong to its own sets, not to the one being viewed)
        end

        ws_section(mate)
        smn_section(mate) -- (F13) a Summoner's avatar settings and pact rules
        -- (0.4.26, the owner) Party roles are drawn above the two panels now (M.draw): they are the whole party's, not this mate's
        local bottom = cursor_y()
        if afterList and bottom then
            -- what the editor needs below its rule list (next frame's limit): the largest seen while the same set, the
            -- same Weapon Skills state and the same panel height are shown; anything else starts measuring again
            local key = tostring(d) .. '|' .. tostring(S.wsOpen == true) .. '|' .. tostring(S.rolesOpen == true) .. '|'
                .. tostring(S.smnOpen == true) .. '|' .. tostring(math.floor(bodyH / row_h()))
            local measured = math.max(0, bottom - afterList)
            if S.layout.restKey ~= key then
                S.layout.restKey, S.layout.restH = key, measured
            else
                S.layout.restH = math.max(S.layout.restH or 0, measured)
            end
        end
    end)
    if footerH > 0 then
        save_bar(d)
    end
end

-- (0.3.5) the width of the Rule Set column in a body `total` pixels wide: where the player dragged the divider to
-- (S.leftW, at 100 %), else about 27 % of the window (220 to 300 px at 100 %). Never less than 200 px, and never so
-- much that the editor has less than 420 px. Returns the width, its limits and the divider's own width.
function M.split_width(total)
    local splitW = s(6)
    local minL = s(200)
    local maxL = math.max(minL, total - s(420) - splitW)
    local want = S.leftW and (S.leftW * s(1000) / 1000) or math.max(s(220), math.min(total * 0.27, s(300)))
    return math.floor(math.max(minL, math.min(maxL, want))), minL, maxL, splitW
end

-- (0.3.6) The height of the two panels. Usually what the window has left. When the window reaches below the bottom of
-- the game's screen (it was dragged down, or it is taller than the screen at a large Size), the panels end at the
-- screen's bottom instead: the status area and the Save buttons, which are the last thing in the right panel, stay
-- where they can be seen and clicked, and the rules above them scroll. Never less than 240 px (at 100 %): with a
-- window that is almost off the screen the buttons cannot be kept on it.
-- api.display_h: the height of the game's screen in pixels (Gambits.lua); nil when this ImGui cannot tell.
function M.panel_height(windowRoom, statusH)
    local h = windowRoom
    local screen = api.display_h and api.display_h() or nil
    local pos = U.cursor(imgui())
    if type(screen) == 'number' and screen > 0 and pos ~= nil then
        h = math.min(h, screen - pos[2] - (statusH or 0) - s(10))
    end

    return math.floor(math.max(s(240), h))
end

-- the member list at the top left (moved here from M.draw in 0.4.58b, as it was: both windows draw it)
local function member_combo()
    local g = imgui()
    -- the header: squad mate, Refresh, Ping, theme and size (controls move to a new line when the window is narrow)
    -- (0.3.5) the first row, right below the title bar, as in the Profile window: the mate as a list to pick another
    -- one from (its name; the open list says slot, jobs and whether it is summoned), then its jobs and levels
    width(s(150))
    local labels, names, jobsOf, slots = {}, {}, {}, {}
    local listed, byParty = M.members_by_party(S.mates) -- (alliances: party 1, then 2, then 3)
    for _, m in ipairs(listed) do
        jobsOf[m.slot] = string.format('%s %d%s', m.job, m.level, m.sub and (' / ' .. m.sub .. (m.subLevel and (' ' .. m.subLevel) or '')) or '')
        if M.plan_path() then
            jobsOf[m.slot] = M.jobs_text(m) -- (0.4.58b: "WHM75 / BLM37", as everywhere in the plans menus)
        end
        -- (unified gambits) you (slot 99) and bots (slot = the character id) are listed by name only, after the mates
        local slotText = M.kind_of(m) == 'mate' and string.format('%d  ', m.slot) or ''
        -- (2026-12-07) a bot that is away (another zone) is "not here": bots are never summoned
        local absent = '  (not summoned)'
        if M.kind_of(m) == 'me' then
            absent = '  (gambits off)'
        elseif M.kind_of(m) == 'bot' then
            absent = (m.presence == 'off' and '  (engine off)') or '  (not here)'
        end

        labels[m.slot] = string.format('%s%s%s  %s%s', byParty and string.format('PT%d  ', m.party or 1) or '', slotText, m.name,
            jobsOf[m.slot], m.out and '' or absent)
        names[m.slot] = m.name
        slots[#slots + 1] = m.slot
    end

    local picked = combo('##gsq-mate', S.mateSlot, slots, function(v) return labels[v] or tostring(v) end, nil, nil,
        function(v) return names[v] or (v and tostring(v)) or '(none)' end)
    tooltip(byParty and 'The member whose Rule Sets these are: your squad mates and the bots of your alliance, by party. Pick another one here.'
        or 'The squad mate whose Rule Sets these are. Pick another one here.')
    if picked ~= S.mateSlot then
        M.switch_mate(picked) -- (beta polish: the new mate's own Rule Set, never the previous mate's; unsaved edits kept)
    end

    return jobsOf
end

-- Refresh: everything read from the server is asked again (moved here from M.draw in 0.4.58b) -> true when pressed
local function refresh_button()
    local pressed = false
    same_if_fits(s(70))
    if button('Refresh##gsq-refresh') then
        pressed = true
        S.ws = nil -- (the Weapon Skills section loads again too)
        S.wp = nil -- (0.4.28: and the preferred weapon skills)
        S.roles = nil -- (0.3.2: and the party roles, when their section is open)
        S.setCache, S.catCache = {}, {} -- (0.3.4: and everything kept from earlier answers)
        S.planCache, S.listAt = {}, {} -- (0.4.58j: the planning lists and when each set list was read)
        M.refresh() -- (0.4.75: and what the server can do; then the members, as before)
    end
    tooltip('Ask the server again for your squad and its Rule Sets.')
    return pressed
end

-- Ping, Theme, This window only, Size: shown after Options (moved here from M.draw in 0.4.58b, as they were)
local function options_controls()
    local g = imgui()
    if S.showOptions then
    same_if_fits(s(50))
    if button('Ping##gsq-ping') then M.ping(10) end
    tooltip('Measure 10 round trips to the server (and whether the game refused any line).')
    same_if_fits(s(170))
    label_text('Theme')
    same()
    width(s(110))
    local theme = combo('##gsq-theme', M.themeName, M.THEME_ORDER, function(v) return M.THEME_NAMES[v] or v end)
    if theme ~= M.themeName then
        M.set_theme(theme)
        if api.on_theme then
            api.on_theme(theme)
        end
    end
    tooltip('The colours of this window and of the Squads menu, the Profile and the Spells window, for this character. '
        .. 'With "This window only" ticked: the colours of this window alone.')
    -- (0.4.25, owner S3) own colours for this window
    if api.get_pref and api.set_pref then
        same_if_fits(s(140))
        local own = { api.get_pref('own_theme') == true }
        if g.Checkbox('This window only##gsq-own-theme', own) then
            api.set_pref('own_theme', own[1])
        end
        tooltip('Ticked: the theme you pick here colours only the Gambits window, and a theme picked in the Squads menu does not change it. '
            .. 'Cleared: this window follows the theme chosen for the character again.')
    end
    end

    if S.showOptions and api.get_scale and api.set_scale then
        local scale = api.get_scale()
        same_if_fits(s(150))
        label_text('Size')
        same()
        if button('-##gsq-scale-down') and scale > 70 then api.set_scale(scale - 10) end
        tooltip('Smaller text and controls (70-200 %).')
        same(s(4))
        if button(string.format('%d%%##gsq-scale-reset', scale)) then api.set_scale(100) end
        tooltip('Back to 100 %.')
        same(s(4))
        if button('+##gsq-scale-up') and scale < 200 then api.set_scale(scale + 10) end
        tooltip('Larger text and controls (70-200 %).')
    end
end

-- (0.4.58b, plans) what the member runs, for the top bar: -> the gambit's name, tone ('ok' | 'bad' | 'note')
-- Out and reported by the server: what it really runs. Not out, or an older server: what it is set to run.
function M.plan_runs(m)
    local live = M.cap('live') and m.live or nil
    local builtin = m.builtin == 'alliance' and M.cap('allyset1') and 'Stock Alliance set' or M.defaults_word()
    if m.out and live ~= nil and not S.liveUnsure and not S.liveFailed then
        if live.state == 'set' or live.state == 'pending' then
            return M.set_label(live.num), 'ok'
        elseif live.state == 'job' then
            return builtin, 'ok'
        elseif live.state == 'fallback' then
            return builtin .. ' (its Rule Set cannot be used)', 'bad'
        elseif live.state == 'addon' then
            return 'the rules of an add-on', 'note'
        end
    end

    return M.set_label(m.chosen or 0), 'note'
end

-- (0.4.58b, plans; server cap savenow1) the top bar: Member, its main / sub, "runs <gambit> in the plan <plan>", the jumps to
-- the Squads menu's Plan > Roles and Plan > Tactics, Options (and Refresh behind it)
local function plan_header()
    local g = imgui()
    member_combo()
    local cur = M.mate()
    M.plan_info_want(cur, S.draft)
    if cur then
        same(s(10))
        label_text(M.jobs_text(cur))
        if not cur.out then
            same(s(8))
            note(M.kind_of(cur) == 'me' and '(your gambits are off)' or '(not out)')
        end

        local runs, tone = M.plan_runs(cur)
        same_if_fits(s(260))
        note('runs')
        same(s(4))
        colored(tone == 'ok' and M.theme.ok or (tone == 'bad' and M.theme.bad or M.theme.text), runs)
        tooltip(M.default_rules_help())
        same(s(4))
        note('in the plan')
        same(s(4))
        colored(M.theme.gold, S.planInfo and S.planInfo.name or (S.planInfo and S.planInfo.error and '?' or '...'))
        tooltip(S.planInfo and S.planInfo.error and ('The plan in use is not known: ' .. tostring(S.planInfo.error) .. '. Refresh (under Options) asks again.')
            or 'The plan in use: how your party fights. Change it in the Squads menu, Plan tab.')
    end

    same_if_fits(s(320))
    note('Set in Squads > Plan:')
    same(s(4))
    if button('Party roles##gsq-to-roles') then
        M.to_squads('roles')
    end

    tooltip('Who counts as Tank, Melee, Mage, Ranged or Healer for the role targets: set in the Squads menu, Plan > Roles. Opens it there.')
    same(s(4))
    if button('Tactics##gsq-to-tactics') then
        M.to_squads('tactics')
    end

    tooltip('The plan\'s tactics, which a rule can be limited to: made in the Squads menu, Plan > Tactics. Opens it there.')
    same_if_fits(s(70))
    -- (0.4.58d, F1: no button with a text arrow) a toggle: lit (--on, as the mockup's button.lit) while its row is shown
    local optClicked = false
    with_colors(S.showOptions and { { 'ImGuiCol_Button', M.theme.on }, { 'ImGuiCol_ButtonHovered', M.theme.onHi or M.theme.on },
                                    { 'ImGuiCol_Text', { 1.0, 1.0, 1.0, 1.0 } } } or {}, function()
        optClicked = button('Options##gsq-options')
    end)
    if optClicked then S.showOptions = not S.showOptions end
    tooltip(S.showOptions and 'Hide the options row (Refresh, theme, size and the connection test).'
        or 'Show the options row after these buttons: Refresh, theme, size and the connection test.')
    if S.showOptions then
        if refresh_button() then
            S.planInfo = nil -- (0.4.58b: the plan facts too)
        end
    end

    options_controls()
end

function M.draw()
    local g = imgui()
    if g == nil then
        return
    end

    -- (0.4.58d) Gambits.lua has read the last frame's resize bar state (M.hold_window) before this frame: start afresh
    S.gripHot = false

    if S.server == nil and not S.refreshing then
        S.refreshing = true
        M.refresh()
    end

    -- shown again after it was closed (or hidden behind another tab): what the mates run may have changed meanwhile
    local shownNow = now()
    if S.shownAt ~= nil and shownNow - S.shownAt > 1.5 then
        M.live_recheck()
    end

    S.shownAt = shownNow

    if S.server == false then
        heading('Squad Rule Sets')
        wrapped(nil, 'The Squad editor needs the server update with !gsq (gambits_squad.lua version ' .. M.MIN_SERVER .. ')'
            .. (S.serverWhy and (': ' .. S.serverWhy) or '') .. '.')
        if button('Try again##gsq-retry') then
            S.server = nil
            S.refreshing = false
        end

        return
    end

    if M.plan_path() then
        plan_header() -- (0.4.58b: the member, its jobs, what it runs in which plan, the jumps to the Squads menu)
    else
        local jobsOf = member_combo()

        do
            local cur = M.mate()
            if cur then
                same(s(10))
                label_text(jobsOf[cur.slot] or '')
                if not cur.out then
                    same(s(8))
                    note('not summoned')
                end
            end
        end

        refresh_button()
        -- (0.3.4) the rarely used controls (Ping, Theme, Size) are behind Options, as in the Squads menu
        same_if_fits(s(70))
        if button((S.showOptions and 'Options <' or 'Options >') .. '##gsq-options') then S.showOptions = not S.showOptions end
        tooltip('Theme, size and the connection test.')
        options_controls()
    end

    -- the two panels take the room that is left; (0.3.1) a status area (about three lines, wrapped, never cut) only while
    -- there is something to say
    -- (0.4.26, the owner: "a more general setting, it should be at the top") Party roles: for the whole party, so above the
    -- two panels (it was the last section under one mate's rules). Closed it is its header and one summary line.
    -- (0.4.58b) not with savenow1: party roles are set in the Squads menu, Plan > Roles
    if M.mate() ~= nil and not M.plan_path() then
        roles_section()
    end

    local mate = M.mate()
    local statusH = (S.progress or S.message) and s(58) or s(6)
    if mate == nil then
        wrapped(M.theme.secondary, #S.mates == 0 and 'No squad mates yet. Make one with !squad new <name> <job>.' or 'Loading your squad...')
    else
        local total = available()
        local panelH = M.panel_height(available_h() - statusH, statusH)
        -- (0.3.5) the Rule Set column is narrower (about a quarter of the window; 0.3.4: 36 %), so the rule editor has
        -- the room, and the line between the two can be dragged. Its place is kept while the add-on is loaded.
        local leftW, minL, maxL, splitW = M.split_width(total)
        local st = U.states(M.theme)
        with_colors({ { 'ImGuiCol_Border', M.theme.border } }, function()
            child('##gsq-left', { leftW, panelH }, function() sets_panel(mate, panelH) end)
            g.SameLine(0, 0)
            local newW = U.splitter(g, '##gsq-split', splitW, panelH, leftW, minL, maxL,
                { { 'ImGuiCol_Button', { 0, 0, 0, 0 } }, { 'ImGuiCol_ButtonHovered', st.hover }, { 'ImGuiCol_ButtonActive', st.rowFill } })
            tooltip('Drag to make the Rule Set list wider or narrower.')
            if newW ~= leftW then
                S.leftW = newW / (s(1000) / 1000) -- (kept at 100 %: it follows the Size setting)
            end

            g.SameLine(0, 0)
            -- (0.3.1) one editor: the Rule Set, then Weapon Skills as a collapsible section (no tabs), Save always visible
            child('##gsq-right', { 0, panelH }, function() right_panel(mate) end)
        end)
    end

    if S.progress then
        wrapped(M.theme.secondary, S.progress)
    elseif S.message then
        if button('x##gsq-dismiss') then
            S.message = nil
        else
            tooltip('Hide this message.')
            same()
            wrapped(S.messageWarn and M.theme.gold or (S.messageOk and M.theme.ok or M.theme.bad), M.readable(S.message))
        end
    end
end
return M
