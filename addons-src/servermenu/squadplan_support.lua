--[[
squadplan_support.lua (servermenu 1.96, 2026-12-31, Discord blitz): Plan > Support, drawn only with the server's words plans1 and
allysupport1 (alliance_support.lua). Without allysupport1 the part is not in the row of parts.

  tank healing     when healers cure the active tank (the tank the monster is on), by that tank's jobs. The first row that fits
                   counts. "Gambit": the healer's own rule decides. Read from the plan answer's alhl lines, the active tank from
                   alhn; changed with !squad plan heal ...
  songs and rolls  two songs for each Bard and two rolls for each Corsair, by party: a second row for the second one. Read from almu
                   and almx, who they are from almp; changed with !squad plan music pt<n> <field> <NAME | off>, or pt<n> swap songs

The Gambits decide: the plan only answers a rule that asks it (target Active tank, "Songs from the plan", "Rolls from the plan").
What does not work yet comes from the server (alsw) and stands under its table.
]]

local M = {
    CAP = 'allysupport1',
    -- the server's names (alliance_support.lua V.SONGS / V.ROLLS; test_squad_plan_support_ui.lua compares the lists)
    SONGS = { 'ADVANCING_MARCH', 'VICTORY_MARCH', 'VALOR_MINUET', 'VALOR_MINUET_II', 'VALOR_MINUET_III', 'VALOR_MINUET_IV', 'SWORD_MADRIGAL',
              'BLADE_MADRIGAL', 'HUNTERS_PRELUDE', 'ARCHERS_PRELUDE', 'MAGES_BALLAD', 'MAGES_BALLAD_II', 'ARMYS_PAEON', 'ARMYS_PAEON_II',
              'ARMYS_PAEON_III', 'ARMYS_PAEON_IV', 'ARMYS_PAEON_V', 'KNIGHTS_MINNE', 'KNIGHTS_MINNE_II', 'KNIGHTS_MINNE_III',
              'KNIGHTS_MINNE_IV', 'SHEEPFOE_MAMBO', 'DRAGONFOE_MAMBO', 'FIRE_CAROL', 'ICE_CAROL', 'WIND_CAROL', 'EARTH_CAROL',
              'LIGHTNING_CAROL', 'WATER_CAROL', 'LIGHT_CAROL', 'DARK_CAROL', 'HERCULEAN_ETUDE', 'UNCANNY_ETUDE', 'VITAL_ETUDE',
              'SWIFT_ETUDE', 'SAGE_ETUDE', 'LOGICAL_ETUDE', 'BEWITCHING_ETUDE', 'SINEWY_ETUDE', 'DEXTROUS_ETUDE', 'VIVACIOUS_ETUDE',
              'QUICK_ETUDE', 'LEARNED_ETUDE', 'SPIRITED_ETUDE', 'ENCHANTING_ETUDE', 'GODDESSS_HYMNUS' },
    ROLLS = { 'CHAOS_ROLL', 'FIGHTERS_ROLL', 'SAMURAI_ROLL', 'HUNTERS_ROLL', 'ROGUES_ROLL', 'MONKS_ROLL', 'NINJA_ROLL', 'GALLANTS_ROLL',
              'EVOKERS_ROLL', 'WARLOCKS_ROLL', 'WIZARDS_ROLL', 'HEALERS_ROLL', 'MAGUSS_ROLL', 'CHORAL_ROLL', 'BEAST_ROLL', 'DRACHEN_ROLL',
              'PUPPET_ROLL', 'DANCERS_ROLL', 'SCHOLARS_ROLL', 'CORSAIRS_ROLL' },
    -- the fields of a tank healing row, in the order of its command
    HEAL = { 'job', 'sub', 'whm', 'rdm', 'other', 'regen' },
    MAX_ROWS = 12,
};

local plan, K = nil, nil;

-- MAGES_BALLAD_II -> Mage's Ballad II
local OWNED = { HUNTERS = "Hunter's", ARCHERS = "Archer's", MAGES = "Mage's", ARMYS = "Army's", KNIGHTS = "Knight's", GODDESSS = "Goddess's",
                FIGHTERS = "Fighter's", ROGUES = "Rogue's", MONKS = "Monk's", GALLANTS = "Gallant's", EVOKERS = "Evoker's", WARLOCKS = "Warlock's",
                WIZARDS = "Wizard's", HEALERS = "Healer's", MAGUSS = "Magus's", DANCERS = "Dancer's", SCHOLARS = "Scholar's", CORSAIRS = "Corsair's" };
function M.label(name)
    if name == nil or name == '-' then return '-'; end
    local out = {};
    for word in tostring(name):gmatch('[^_]+') do
        out[#out + 1] = OWNED[word] or (word:match('^[IV]+$') and word) or (word:sub(1, 1) .. word:sub(2):lower());
    end
    return table.concat(out, ' ');
end

-- ---------------------------------------------------------------- the choices
local LABELS, PERCENTS = { ['any'] = 'Any', ['0'] = 'Gambit' }, { '0' };
for n = 90, 10, -5 do
    PERCENTS[#PERCENTS + 1] = tostring(n);
    LABELS[tostring(n)] = n .. '%';
end
local MUSIC = { ['-'] = '-' };
for _, list in ipairs({ M.SONGS, M.ROLLS }) do for _, name in ipairs(list) do MUSIC[name] = M.label(name); end end

local function jobs()
    local items = { 'any' };
    for _, job in ipairs(plan.jobsNow()) do items[#items + 1] = job; end
    return items;
end

-- a value that is not in the list (typed in chat: 57 %; a job this server has switched off) is shown and kept as it is
local function with(items, value)
    for _, item in ipairs(items) do if item == value then return items; end end
    local out = { value };
    for _, item in ipairs(items) do out[#out + 1] = item; end
    return out;
end

local function shownPercent(v) return LABELS[v] or (tostring(v) .. '%'); end

-- ---------------------------------------------------------------- tank healing
-- a row as it is shown: the server's values, a change on its way shown at once
function M.row(r)
    local out = {};
    for _, field in ipairs(M.HEAL) do out[field] = plan.value('support', 'heal' .. r.n, field, r[field]); end
    return out;
end

local function note(ok, why) if not ok then M.notice = { text = 'Not sent: ' .. tostring(why), at = K.now() }; end end

function M.setHeal(r, field, value)
    local now = M.row(r);
    now[field] = value;
    local words = {};
    for i, name in ipairs(M.HEAL) do words[i] = (now[name] == '0') and 'gambit' or now[name]; end
    -- (every changed field of the row travels with the line: a second change of a waiting row replaces it whole)
    note(plan.edit('support', 'heal' .. r.n, 'support:heal' .. r.n, string.format('/say !squad plan heal %d %s', r.n, table.concat(words, ' ')), { [field] = value }));
end

-- add, up, down, remove: the rows get other numbers, so nothing else is changed until the server has answered
function M.moving() return plan.sending('support', 'rows'); end
function M.changeRows(words)
    if M.moving() then return; end
    note(plan.edit('support', 'rows', 'support:rows', '/say !squad plan heal ' .. words, { rows = true }));
end

-- which row counts for a tank with these jobs, by what is shown
function M.rowFor(job, sub)
    for _, r in ipairs(plan.data.heal) do
        local now = M.row(r);
        if (now.job == 'any' or now.job == job) and (now.sub == 'any' or now.sub == sub) then return r, now; end
    end
    return nil;
end

local function notes(party)
    for _, n in ipairs(plan.data.supportNotes) do
        if (party == 0) == (n.party == 0) then
            K.wrapped((n.party > 0 and string.format('Party %d: ', n.party) or '') .. (n.text:gsub('^%l', string.upper)) .. '.', K.C.warn or K.C.gold);
        end
    end
end

local function refused(who)
    local r = plan.refusal('support', who);
    if r then K.colorText(K.C.warn or K.C.gold, tostring(r.why)); end
end

local function activeTank()
    local a = plan.data.healTank;
    if a == nil then
        K.dimText('Active tank: nobody yet.');
        return nil;
    end
    local r, now = M.rowFor(a.job, a.sub);
    local who = string.format('Active tank now: %s, %s.', a.name, plan.jobText(a.job, nil, a.sub));
    if r == nil then
        K.wrapped(who .. ' No row fits, so every healer uses its own Gambit.', K.C.text);
        return nil;
    end
    local function value(v) return v == '0' and "the Gambit's own value" or 'below ' .. shownPercent(v); end
    K.wrapped(string.format('%s Row %d. White Mage: %s. Red Mage: %s. Others: %s. Regen: %s.', who, r.n, value(now.whm), value(now.rdm),
        value(now.other), now.regen == 'on' and 'On' or 'Off'), K.C.text);
    return r.n;
end

M.TIPS = {
    job = 'The main job of the active tank: the tank the monster is on. Any fits every tank.',
    sub = 'The support job of the active tank. Any fits every tank.',
    whm = 'A White Mage cures the active tank below this HP. Gambit: its own rule\'s value counts.',
    rdm = 'A Red Mage cures the active tank below this HP. Gambit: its own rule\'s value counts.',
    other = 'Any other healer (Scholar, Summoner ...) cures the active tank below this HP. Gambit: its own rule\'s value counts.',
    regen = 'On: healers with the rule "the plan says Regen" keep Regen on the active tank.',
};

local function tankHealing()
    local C, style = K.C, plan.style;
    K.colorText(C.gold, 'Tank healing');
    K.wrapped('How low the active tank\'s HP may get before healers cure it. The active tank is the one the monster is on. The first row that fits its jobs counts. "Gambit" leaves it to the healer\'s own rule.', C.dim);
    local rows = plan.data.heal;
    local jobItems, busy = jobs(), M.moving();
    local jobW, pctW, onW = style.comboNeed(jobItems, LABELS), style.comboNeed(PERCENTS, LABELS), style.comboNeed({ 'on', 'off' }, { on = 'On', off = 'Off' });
    local cols = { { '', 18 }, { 'Tank job', jobW }, { 'Support job', math.max(jobW, 70) }, { 'White Mage', math.max(pctW, 66) }, { 'Red Mage', pctW }, { 'Others', pctW },
                   { 'Regen', onW }, { '', 110, fit = { 'Up', 'Remove' } } };
    if #rows > 0 then
        local active = plan.data.healTank and M.rowFor(plan.data.healTank.job, plan.data.healTank.sub) or nil;
        plan.table('k5heal', cols, { height = math.min(#rows + 1, 8) * K.px(24) + K.px(10), freeze = 1 }, function(T)
            for _, r in ipairs(rows) do
                local now, id = M.row(r), 'k5heal' .. r.n;
                T.row(); T.col();
                K.colorText(active == r and C.gold or C.dim, (active == r and '>' or '') .. r.n);
                if active == r then K.tooltip('This row counts for the active tank now.'); end
                for i, field in ipairs(M.HEAL) do
                    T.col();
                    local items, labels, width = jobItems, LABELS, jobW;
                    if i >= 3 and i <= 5 then
                        items, width = PERCENTS, pctW;
                    elseif field == 'regen' then
                        items, labels, width = { 'on', 'off' }, { on = 'On', off = 'Off' }, onW;
                    end
                    if i <= 5 and LABELS[now[field]] == nil and i >= 3 then labels = setmetatable({ [now[field]] = shownPercent(now[field]) }, { __index = LABELS }); end
                    local picked = plan.combo(id .. field, now[field], with(items, now[field]), width, { labels = labels });
                    K.tooltip(M.TIPS[field]);
                    if picked and not busy then M.setHeal(r, field, picked); end
                end
                T.col();
                if K.button('Up', id .. 'up', 0, 0, (busy or r.n == 1) and 'busy' or nil) and r.n > 1 then M.changeRows('up ' .. r.n); end
                K.tooltip('Moves the row up: a row higher up counts first.');
                K.imgui.SameLine(0, 4);
                if K.button('Remove', id .. 'rm', 0, 0, busy and 'busy' or nil) then M.changeRows('remove ' .. r.n); end
            end
        end);
    end
    local full = #rows >= M.MAX_ROWS;
    if K.button('+ Add a row', 'k5healadd', 0, 0, (busy or full) and 'busy' or nil) and not full then M.changeRows('add'); end
    K.tooltip(full and string.format('The plan has %d rows: that is the most it can have.', M.MAX_ROWS) or 'Adds a row for any tank, last.\nChat: !squad plan heal add PLD NIN 55 60 50 on');
    refused('rows');
    for _, r in ipairs(rows) do refused('heal' .. r.n); end
    if #rows == 0 then
        K.dimText('No rows: every healer uses its own Gambit.');
    else
        activeTank();
    end
    notes(0);
end

-- ---------------------------------------------------------------- songs and rolls
function M.setMusic(party, field, name)
    local who = 'pt' .. party;
    note(plan.edit('support', who, 'support:' .. who .. field, string.format('/say !squad plan music %s %s %s', who, field, name == '-' and 'off' or name), { [field] = name }));
end

-- the first and the second Bard (Corsair) change songs (rolls): two rows get other values, so the server's answer is waited for
function M.swapping(party, kind) return plan.sending('support', 'swap' .. party .. kind); end
function M.swap(party, kind)
    if M.swapping(party, kind) then return; end
    note(plan.edit('support', 'swap' .. party .. kind, 'support:swap' .. party .. kind, string.format('/say !squad plan music pt%d swap %ss', party, kind), { swap = true }));
end

-- one table: the songs of the Bards, or the rolls of the Corsairs. A party has a second row with a second one, or with something in it
local function performers(kind, title, list)
    local C, style = K.C, plan.style;
    local rows, used = {}, { title };
    for party = 1, 3 do
        local music, who = plan.data.music[party] or {}, (plan.data.performers[party] or {})[kind] or {};
        for n = 1, 2 do
            local fields = { kind .. (n * 2 - 1), kind .. (n * 2) };
            if n == 1 or who[2] ~= nil or music[fields[1]] ~= nil or music[fields[2]] ~= nil then
                local name = who[n];
                rows[#rows + 1] = { party = party, n = n, fields = fields, name = name and name:gsub('%*$', '') or nil, out = name ~= nil and name:sub(-1) ~= '*', two = who[2] ~= nil };
                used[#used + 1] = name;
            end
        end
    end
    local items = { '-' };
    for _, name in ipairs(list) do items[#items + 1] = name; end
    local width, nameW, label = style.comboNeed(list, MUSIC), style.comboNeed(used, {}), kind == 'song' and 'Song ' or 'Roll ';
    plan.table('k5music' .. kind, { { '', 50 }, { title, nameW }, { label .. '1', width }, { label .. '2', width }, { '', 50, fit = { 'Swap' } } },
        { height = (#rows + 1) * K.px(24) + K.px(22), freeze = 1 }, function(T)
        for _, r in ipairs(rows) do
            T.row(); T.col();
            if r.n == 1 then K.colorText(C.text or C.gold, 'Party ' .. r.party); end
            T.col();
            K.colorText(r.out and (C.text or C.gold) or C.dim, r.name or '-');
            K.tooltip(r.name == nil and string.format('No %s%s in this party.', r.n == 2 and 'second ' or '', title)
                or (r.out and '' or 'Not out now.\n') .. string.format('The %s %s of this party, by its place on Plan > Members.%s', r.n == 1 and 'first' or 'second', title,
                    r.n == 2 and ' With nothing chosen here it helps with the row above.' or ''));
            for _, field in ipairs(r.fields) do
                T.col();
                local now = plan.value('support', 'pt' .. r.party, field, (plan.data.music[r.party] or {})[field] or '-');
                local picked = plan.combo('k5music' .. r.party .. field, now, with(items, now), width, { labels = MUSIC });
                if picked then M.setMusic(r.party, field, picked); end
            end
            T.col();
            if r.n == 2 then
                if K.button('Swap', 'k5swap' .. r.party .. kind, 0, 0, M.swapping(r.party, kind) and 'busy' or nil) then M.swap(r.party, kind); end
                K.tooltip(string.format('The two %ss change %ss with each other.\nChat: !squad plan music pt%d swap %ss', title, kind, r.party, kind));
            end
        end
    end);
end

local function songsAndRolls()
    K.colorText(K.C.gold, 'Songs and rolls');
    K.wrapped('Two songs for each Bard and two rolls for each Corsair. The one placed first in the party gets the first row. They stay in the plan when a mate is replaced.', K.C.dim);
    performers('song', 'Bard', M.SONGS);
    performers('roll', 'Corsair', M.ROLLS);
    for party = 1, 3 do refused('pt' .. party); refused('swap' .. party .. 'song'); refused('swap' .. party .. 'roll'); end
    notes(1);
end

function M.draw()
    if not plan.on() then return; end
    if plan.data.plan == nil then plan.placeholder('Loading the plan...'); return; end
    tankHealing();
    K.gap(K.X.sv(6));
    songsAndRolls();
    K.gap(K.X.sv(4));
    K.wrapped('Gambits decide: a healer needs a rule with the target "Active tank" and "HP below the plan\'s value" or "The plan says Regen", a Bard the action "Songs from the plan", a Corsair "Rolls from the plan".', K.C.dim);
    if M.notice and K.now() - M.notice.at < plan.REFUSED_SHOWN then K.colorText(K.C.warn or K.C.gold, M.notice.text); end
end

function M.init(p)
    plan, K = p, p.K;
    p.registerPart('Support', M.draw);
    p.support = M;   -- (tests)
end

return M;
