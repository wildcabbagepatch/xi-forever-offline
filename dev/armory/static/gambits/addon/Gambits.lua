--[[
Gambits - rule-based automation for XI: Forever Offline (Gambits v2; this addon was called GambitsV2 until 2026-11-19).
The addon the name Gambits used to belong to (your own character's rules) is now called autobox.
Commands: /gambits (and /gv2, as before). Settings stay in config/addons/GambitsV2/.
Milestone 2: the Squad Rule Set editor (Target -> Conditions -> Action) for your squad mates.

  /gv2                      show or hide the window
  /gv2 show [slot] [name]   show the window, on that squad mate (the Squads menu's Gambits button)
  /gv2 ping [n] [gap]       measure n round trips (default 10), optionally with another interval between lines
  /gv2 theme <classic|squad|crimson>
  /gv2 interval <seconds>   time between two chat lines (default 1.0; 0.6 - 5.0)
  /gv2 scale <70-200>       window size in percent
  /gv2 help

Independent of the old Gambits addon: its own window, settings (config/addons/GambitsV2/), draft file and command.
Run only one Squad Rule Set editor at a time: the old Gambits' SQUAD tab (if a development build has it) would also take
the server's GSQ answers.
Files: Gambits.lua (this shell), transport.lua (chat transport), squad_editor.lua (the editor), share_code.lua (Rule Set
share codes).
]]

addon.name    = 'Gambits'
addon.author  = 'XI: Forever Offline'
addon.version = '0.4.77' -- (0.4.77, 2027-01-02) a rule's Include / Exclude roles come back when its target is changed and changed back; (0.4.76, 2027-01-02) gear is no longer chosen here: Squads > Gear > When to wear; codes that name gear sets are read without them; (0.4.75, 2026-12-31) what the server can do is not lost when its first answer comes in two halves (conditions and actions were missing, rules locked); (0.4.74, 2026-12-31, Discord blitz) the conditions "Job: Main job is" and "Support job is", one or more jobs ticked (server cap jobcond1; share codes with them are format 19); what asks the plan's Support part: the target Active tank, the condition Plan, the actions Songs from the plan and Rolls from the plan (server cap plansup1, format 19 too); (0.4.73, 2026-12-30, Discord squad-suggestions) a Blood Pact rule may name a gear set (server cap pactgear1); Default avatar, Normal attacks and Between pulls can be kept in a Summoner's Rule Set and travel in its share code, format 18 (server cap smnset1); (0.4.73, 2026-12-30) Copy rule / Paste rule (one rule into any Rule Set, also another job's), Best Threnody for its weakness, a party role as the one a condition is about (Any Healer: MP below 35%), the skillchain partner chosen in the rule (you or one squad mate); (2026-12-31) one named member of your squad as the one a condition is about (Kupipi: MP below 35%; server cap namesubj1); (0.4.72, 2026-12-28) Escape closes the window (xifo_escape.lua; the choice is in the Squads menu's Options); (0.4.71, 2026-12-27) the four optional jobs: Rune to fit, the luopan and rune conditions, their Stock sets; (0.4.70, 2026-12-26) Keep buffs up is not offered for a fallen party member; (0.4.69, 2026-12-26) Keep buffs up, Weaken enemy, Regen to fit and Curaga to fit offer only what the job, or the support job at the level it reaches, can cast on the rule's target; a spell learned later says its level; (0.4.68, 2026-12-26) two more actions that pick the tier by the wound, on a server that has them: Regen to fit and Curaga to fit; (0.4.67, 2026-12-26) two actions that replace a row for each spell, on a server that has them: Keep buffs up and Weaken enemy; share codes with them are a new format; (0.4.66, 2026-12-26) Save keeps the unsaved draft of another Rule Set; Duplicate and Export take the gear for in a fight, out of a fight and resting along; long names fit in a share code; (0.4.65, 2026-12-21) Diabolos as an avatar and in the Call rule, on a server that has him for squad mates; (0.4.64, 2026-12-17) "Main tank: is not on this monster" says that you count too when your role is Tank, on a server where you do; (0.4.62, 2026-12-17) on a server without that condition the Stock Alliance sets keep their Provoke, Flash and Shield Bash rules; (0.4.61, 2026-12-17) the condition "The main tank is not on this monster", on the Provoke and Flash rules of the Stock Alliance sets; share codes with it are a new format; (0.4.60, 2026-12-17) texts that say what really happens: a hate rule says that the main tank holds the monster, a cure that another member is casting one; who counts as Melee and Mage; Out of combat also needs no town and 3 seconds of standing still; lowest HP reaches as far as the spell; (0.4.59, 2026-12-17) "/gambits show <id> <Name>" goes to that member also when its list has to be read first or the window is open on somebody else, and says so when the member is not in the list; (0.4.58k, 2026-12-16, plans: the final review) a rule that ran only while Sleep adds was off is switched off when the gone switch is taken off it, as the server does, and the note names each rule and the tactics it still waits for; the note is said only for the set or draft opened or applied; only plan words that change something typed in chat start a read (not the Squads menu's typed asks); (0.4.58j, 2026-12-16, plans: the owner asked that commands are not sent excessively) what members run and the plan facts are read every 120 s instead of 30 (the Squads menu's panel lines and a set or plan word typed in chat start a read at once); the plan facts are asked per set, not per member; a job's planning list and a set list read moments ago are not asked again on a change of member; a member's choices are asked again after 10 minutes, not 2; idle, the window sends 4 lines in 5 minutes instead of 19; (0.4.58i, 2026-12-16, plans: design F17, Sleep adds is not a switch any more) a rule's Game state offers In an alliance only; the Stock Alliance sets' sleep rows on adds have no gate and run by their own conditions (an older server still gets none of them); a rule that still names the gone switch (a set, a code or a draft from before) has it taken off when it is loaded, with one line saying so; sleepadds stays a reserved word, no tactic may be called it; (0.4.58h, 2026-12-16, plans: the review) a Stock view the player opens is never replaced by the member's choice (only one the window opened by itself follows it); a set read again for a newer revision brings the list's entry up to date, so it is read again once and not at every quiet members read; (0.4.58g, 2026-12-16, plans: the review) picking a member shows the set held at once marked 'checking what <name> runs now...', asks what it runs first, and opens the set it runs now when that changed (edits in the shown set are kept, with one line saying which set runs); what each member runs is read again quietly every 30 s and the set shown follows it; a member's choices held longer than 2 minutes are asked again quietly; the server's chan1 caps word turns the addon channel on without the probe; (0.4.58f, 2026-12-16, plans: the owner asked why commands go through chat) on the plans path, with a server that runs the addon channel packet 0x1F0 (learnt from one !gsq ping sent as that packet, or from the Squads menu's chan|1), every line leaves as the packet instead of a typed chat line: no 1.0 s gap, the next line goes as soon as the answer to the one before is in (a 35-part save: about 7 s instead of 35 s); one line at a time, the same resends and lost-part check; a packet the client does not take is typed; (0.4.58e, 2026-12-16, plans: the owner found loading and changes sluggish) a member seen before shows its set, its list and its choices at once and they are checked after; the player's questions go ahead of the window's own quiet ones; Save waits only for another save, not for a list or the members being read; after a Save the set list is updated from the server's answer instead of read again and the plan facts are asked again only for a new set (a Save of 2 parts: 3 chat lines instead of 6); the Save band says Saving... k/n while the parts go out; (0.4.58d, 2026-12-16, plans: the owner's first client session) a line and a title over each of Who, When, Do and With others; the rule list's buttons sit right under it with arrow buttons for up and down, and its resize bar under them is a 14 px grip that only ever resizes the list (the window cannot move while it is hovered or held); a tactic chip says its state and changes colour: the tactic's name (not considered), 'Only while on: <tactic>' (green), 'Only while off: <tactic>', with the three states in its tooltip; Save, the unsaved mark, the name and the rule count are a band above the scrolling rules, always in view; Options is a toggle without a text arrow; (0.4.58c, 2026-12-16, plans: the review's fixes) a tactic the set already names may go on another rule at the most tactics; Use for says what is true (it uses it now, or when it is next out); Really delete? names the plans that use the set and the answer the plans it was taken out of; a rule's condition that is never true here is marked on the closed list; (0.4.58b, 2026-12-16, plans; server cap savenow1, sent only with "Alliances and plans" on) the window of the plans design: one Save over the rules that every member running the set takes at once (the server's now line says who), Use for <member> kept in the plan in use, the plan and what the member runs in the top bar with jumps to the Squads menu's Plan > Roles and Plan > Tactics, a note naming the plans that use the set, the rule in four groups (Who, When, Do, With others), every condition listed with the ones that can never be true here greyed, tactic chips from the plan ("New tactic..." opens Plan > Tactics), no Advanced conditions / Show alliance fields ticks and no Party roles section; without savenow1 the window is 0.4.58a's; (0.4.58a, 2026-12-16, alliances over v0.4.29) the alliance build's work (0.4.46-0.4.56 marked "alliances" below, numbered on the branch before this release) over the release's 0.4.58: a rule's wide form is 28 fields, the release's 18 (with the start set) and then the alliance fields, and the alliance share code formats are 12 and 13 (written C and D: the release's start set took 11); (0.4.58, 2026-12-16, Discord mark devlin) the condition "Ability (the mate's): is ready" (JA_READY); (0.4.57, 2026-12-15, Discord Jaymz) Hecteyes in "Enemy is family" (0.4.48-0.4.56 are on DEV, in other work); (0.4.47, 2026-12-15, the owner) a rule's gear set and its start set are a row of their own ("Gear"), in line with Target and Condition, with their notes under them; (0.4.46, 2026-12-15, the owner: "Fast Cast > switch > Cure Potency") a spell or ranged attack rule can name a second gear set, worn only as the cast or the shot begins (server cap gearset2; share code format 11, written GSB, only for a Rule Set that has one). (0.4.56, 2026-12-16, the review of the alliances PR) "Show alliance fields" beside Advanced conditions, off by default and remembered: Reach, Game state, Tactics, In turn, Fires on its own, the Main tank / Off tank targets, conditions 5 to 8, the alliance conditions and the Stock Alliance sets are offered only with it, or by themselves while an alliance is formed (a member in party 2 or 3; the choice is fixed on then and the player's own one is back after); a field a rule uses and a Stock Alliance set a member runs are always shown; Export of a set with held rows is refused, as Duplicate is (the code would lose them); (0.4.55, 2026-12-15, alliances switched off on the server) the editor asks "get <n> <num> h" and shows a Rule Set's held rows (rows that need alliances, kept by the server while they are off: GSQ|n|held|<i>|<text>) at their places, greyed, read-only, with what they are; Save sends the other rows only and the server puts the held rows back; a copy of such a set is refused (it would lose them); (0.4.54, 2026-12-15, alliances switched off on the server) without the server's allyset1 a chosen Stock Alliance set (-1) is named as the server runs it, the Stock set; a Lua error while the Stock Alliance sets are built at load no longer stops Gambits from loading (none is offered, and one line says why); (0.4.53, 2026-12-15, the owner after a wipe with nobody on Reraise) the Stock Alliance White Mage, and the Red Mage, Black Mage, Bard and Summoner with White Mage as support job (from level 50), cast the best Reraise they know on themselves when it is missing: also out of combat, not while weakened, with 25 % MP or more, below every Cure; (0.4.52, 2026-12-14, the owner: being in an alliance is the game's state, not a tactic) "In an alliance" / "Not in an alliance" and "Sleep adds is on / off" are Game state conditions under a rule's conditions and in its line (stored as before, they use no condition place); the Tactics field holds only your own labels and refuses those two names; Scope is called Reach, sits right under the target, and for an action the game keeps in the caster's party (Refresh, Regen, Curaga, Erase, songs, rolls) says so and what to do instead; (0.4.51, 2026-12-14, alliances) the Stock Alliance sets are a difference over the Stock sets (squad_editor.lua M.ALLIANCE_DELTA: the rows an alliance adds and the gates it puts on Stock rows, each Stock row named by its target and action), applied to the Stock sets as they are when Gambits loads and when the server's default sets are generated: an upstream change to a Stock row reaches the Stock Alliance set by itself, and a step that no longer applies is named at generation and in the tests; the same rules as 0.4.45; (0.4.50, 2026-12-14, alliances; server cap allyhate1) My hate has a third choice, "below N% of the tank's": the mate's hate against the main tank's (the alliance's tanks list, else the party role Tank; a dead or weakened one is passed over), offered when the server has it; true for the tank itself, plain "below" with no tank standing, and it waits while the tank has no hate on that enemy; a share code with it is format 11, so an older Gambits says update; (0.4.49, 2026-12-14, alliances) the careful setting is gone: no rule status "careful: hate too high" (an older server's shows none) and the My enmity help no longer names !squad careful; (0.4.48, 2026-12-14, alliances; server cap allyset1) the Stock sets are the party sets as shipped again, and a second built-in set per job, the Stock Alliance set (the Stock rows and the alliance rows: sleep on adds, Stun in turn, Cure and Raise across parties), is listed under the Stock set: a member with no Rule Set of its own runs it in a formed alliance by itself, "Use always" chooses it in a party too, and its rows can be copied into a set of your own; the status line says which built-in set runs and when the plan in use chose the set; (0.4.47, 2026-12-14, alliances; server cap ally2) the Stock sets carry their alliance behaviour as rows you can see and change: sleep on an add nobody fights (RDM, BLM, BRD, WHM Repose, DRK; gated on the built-in tactic sleepadds), Stun in turn on an area move or area spell (BLM, DRK, BLU; tactic alliance), Cure on the main tank in any party, Raise in turn healers first and the -na spells across parties; the conditions "Fought by: nobody", "Enemy action: an area special move / an area spell"; an older server gets the Stock rows it had before; (0.4.46, 2026-12-13, alliances; server cap ally1) a rule's Scope on party targets (own party, alliance, party 1-3; greyed out when the action's data stays in the party), a Tactics gate with in / not chips, "In turn", "Fires on its own" for two-hours, up to eight conditions, the targets Main tank / Off tank, the conditions Watchlist, Enemy effects, Kill order and My enmity (share code format 10; a set that uses none of them keeps its older code), and words for the rule status of such rules (not in play (tactic), held, another member's turn, target asleep, careful: hate too high); a condition of a kind this Gambits does not know yet (a newer server's) is left out with one note and the other choices load; (0.4.45, 2026-12-15, Discord Jaymz) a Use item rule on an enemy (an Anima) is no longer refused while the item list is away (it is asked for again at every refresh of the mates): the server decides. (0.4.42-0.4.44, 2026-12-14/15, gear swaps for squads, the owner) a rule and a Rule Set's modes ("In a fight", "Out of a fight", "Resting (/heal)", with a line under them that says what they mean) can name one of your gear sets (server cap gearset1), share code format 10 carries their names, the 0 TP warning only when a mate that runs the Rule Set really holds other weapons in a fight than out of one, the WS gear set section is gone with the server's word wsset; (0.4.41, 2026-12-14, Discord Jaymz) a Skillchain condition stays about the enemy when a rule's target becomes the mate (choosing "SA + TA, then weapon skill" did that and the rule never ran), a saved one that is about a member is marked, and the rule status says "waits for: ..." instead of "not now: ..."; (0.4.40, 2026-12-13, the owner) "Rule status": under each rule, when the mate used it last or why it is not used now (server cap rulestat1), and the conditions My hate, Enemy name and Enemy move (server cap hatename1, names in enemy_names.lua); (0.4.39, 2026-12-11/13, Discord thecursedcometh / Jaymz) two Blood Pact choices "Weakness pact (physical)" and "Weakness pact (element)" (server cap pact3): the pact is chosen when the rule fires by what the enemy is weak to, Stock Summoner uses them instead of Claw; the rule list can be dragged taller or shorter by the bar under it; (0.4.38, 2026-12-13, Discord) a new target, "Fallen party member": a Raise for someone knocked out (server cap fallen1; share code format 7), also in the Stock White Mage and Red Mage; (0.4.37, 2026-12-12, the owner) a new action for a Thief (main or support job), "Sneak + Trick Attack, then WS": both abilities and the weapon skill as one rule (server cap sata1; share code format 7); a warning when a set's Sneak / Trick Attack and weapon skill rules wait for each other; (0.4.36, 2026-12-12, Discord) Apply for a squad mate that is a character: it takes its new rules where it stands, so nobody waits for it to leave ("Apply NOT confirmed: ... did not leave"); share codes for every action (weapon skill, Cure to fit, Remove ailment, Erase, Blood Pact, pet command, item, weakness nukes, chosen ammunition: format 6); "Copy" is "Duplicate set" and is away while Export is open; (0.4.35, 2026-12-12, Squadmates V2, the owner) a new action "Ranged attack with ...": the ammunition is chosen in the rule (server cap shot1); (0.4.34, 2026-12-12, Squadmates V2, the owner) Use item: every item unlocked for the squad, on the target the item allows. (0.4.33, 2026-12-11, Squadmates V2, the owner) the Summoner section and the WS gear set for the bots of your party too, as for a squad mate's body (server cap botsec1; a bot wears its set from what it carries); (0.4.32, 2026-12-11, Discord) "Duplicate" in a rule's More list: a copy of the selected rule right after it, without its id; (0.4.31, 2026-12-11, Discord Jaymz) the Stock and Basic starters (and Summoner pacts copied to a Rule Set) use the target Enemy with conditions on This mate instead of the old "Enemy, checked on this mate" target (same behaviour, no "(old)" label); (0.4.30, 2026-12-10, Discord #suggestions) the conditions "Weakness: is weak to / resists <damage type>" and "2-hour ability: is under one" (server cap sugg1); (0.4.30, 2026-12-10, Discord blitz) the preferred weapon skills list also for your own character (!gambits) and for bots (server cap wspref2); (0.4.29, 2026-12-10, the owner / Discord TinyRhino) a new action "Erase (chosen effects)" with its own ticks (server cap smart2), Remove ailment keeps the eight with a spell of their own; "Skillchain" and "Enemy action" are offered with any target and point the condition at the enemy; the Stock BLM Elemental Seal row reads the enemy's skillchain; the Remove ailment ticks in columns; (0.4.28, 2026-12-09, Discord blitz) two new actions: "Cure to fit" (the Cure tier that fits the wound) and "Remove ailment" (tick the ailments; server cap smart1), and a mate's "Preferred weapon skills" list in its weapon skill section (server cap wspref1); (0.4.27, 2026-12-09, Discord) a Save refused as "changed since it was loaded" takes the server's revision, so a second Save goes through (was refused for good); the Empty families (Craver ... Weeper) in "Enemy is family"; (0.4.26, 2026-12-08) Party roles moved to the top of the window (above the two panels: it is the whole party's setting), the Refresh early tooltip names the condition as the editor does ("Status: is missing"); (0.4.25, 2026-12-08) "Refresh early" checkbox on a spell rule (server cap early1; share code format 5), Options: "This window only" beside Theme (this window keeps its own colours); (0.4.24, 2026-12-07, the sweep) a pet command may name its jug pet, avatar or maneuver (server cap petname1); Call rows wait 120 s (the squad's hidden wait is gone); a warning when every weapon skill rule waits for a skillchain; Summoner Rage / Ward: By rules or Off; Stock Thief pairs Sneak / Trick Attack with the weapon skill; (0.4.23, 2026-12-07) "Normal attacks" is no longer a setting of a Rule Set: it is the mate's Auto-attack in the Squads menu; (0.4.22, 2026-12-07, owner: combat choices in Gambits) weapon skills only by rules with "Add weapon skill rules" and the Melee reach conditions (cap wsonly1); the ranged attack of a mate at a range is a Stock row and a Summoner's automatic Rage / Ward choice is gone (cap stock2); (0.4.21, 2026-12-07, Gambits-only plan phase 2) the Stock sets are the default behaviour (server cap stock1): weapon skill rows (cap ws1), pet command rows, the subject Its pet and the pet conditions (cap pet1); Role, Mode and the switches are gone; (0.4.20, 2026-12-08) Stock starters for THF, BST and PUP: every squad job has one; (0.4.19, 2026-12-07) you and your party's bots as members: their kind and presence from the server (cap members1), no Summoner section or WS gear sets for them, labels (gambits off) / (engine off) / (not here); (0.4.18, 2026-12-06/07) Stock starters per job, the role Healer in role targets / filters, the condition "enemy is not of ecosystem" (server cap noteco1), SMN Apply preset, Best Enspell help; (0.4.17, 2026-12-05) "Also out of combat" checkbox on a rule (server cap ooc1); (0.4.16, 2026-12-05) "takes physical / magic damage" conditions (squad_editor.lua); 0.4.14-0.4.15 are the bags work
addon.desc    = 'Gambits: Rule Sets for your squad mates (Target -> Conditions -> Action).'
addon.link    = ''

pcall(require, 'common')

local G = { open = { false }, errors = {} }   -- this shell's state
_G.GambitsV2 = G

local function base_path()
    local p = (type(addon) == 'table' and type(addon.path) == 'string') and addon.path or ''
    if p ~= '' and not p:match('[/\\]$') then
        p = p .. '/'
    end

    return p
end

-- a file next to this one (require first, so Ashita's package path is used when it has the addon folder)
local function load_local(name)
    local ok, mod = pcall(require, name)
    if ok and type(mod) == 'table' then
        return mod
    end

    local ok2, mod2 = pcall(dofile, base_path() .. name .. '.lua')
    if ok2 and type(mod2) == 'table' then
        return mod2
    end

    error('GambitsV2: ' .. name .. '.lua could not be loaded: ' .. tostring(ok2 and 'not a module' or mod2))
end

local T  = load_local('transport')
local Ed = load_local('squad_editor')
local U  = Ed.UI   -- (0.3.4) xifo_ui.lua: the palettes, the window's colours and metrics, the character's shared theme
G.T, G.Ed, G.U = T, Ed, U
do
    -- (0.4.72) Escape closes the window. The page in the app does not have the file: there it does nothing
    local okE, esc = pcall(load_local, 'xifo_escape')
    U.esc = okE and esc or setmetatable({}, { __index = function() return function() end end })
end
do
    -- the Trust-summoning spells (generated list): left out of the editor's Specific Spell choices
    local okTr, trusts = pcall(load_local, 'trust_spells')
    G.trusts = okTr and trusts or {}
    -- (0.3.1) spell families and status effects from the server's data (generated): only for the editor's lists; without
    -- it the lists are simply not filtered
    local okData, data = pcall(load_local, 'gambits_data')
    G.data = okData and data or nil
end

local imgui
do
    local ok, mod = pcall(require, 'imgui')
    if ok then
        imgui = mod
    end
end

local function now()
    if ashita and ashita.time and type(ashita.time.get_tick64) == 'function' then
        local ok, n = pcall(ashita.time.get_tick64)
        if ok and type(n) == 'number' then
            return n / 1000
        end
    end

    return os.clock()
end

local function log(text, err)
    if err then
        print('[Gambits] ' .. tostring(text))
    end
end

local function chat()
    local ok, c = pcall(function() return AshitaCore:GetChatManager() end)
    return ok and c or nil
end

-- ---------------------------------------------------------------- settings
-- (0.3.1) show_all: the editor's Show all (every spell family / spell the server offers); ws_open: the Weapon Skills
-- section is open; (0.3.2) roles_open: the Party roles section is open
local DEFAULTS = { theme = 'classic', scale = 100, interval = 1.0, hide_echo = true, win_w = 0, win_h = 0, show_all = false,
                   ws_open = false, roles_open = false }
-- (0.4.25) own_theme = true ("This window only"): this window keeps its own colours. Not a default: the key is in a settings
-- file only once the player ticked it, so a file saved before 0.4.25 stays as it is
local PREFS = { show_all = true, ws_open = true, roles_open = true, own_theme = true, list_rows = true, hide_rule_status = true, show_ally = true } -- (the editor may read and set only these; 0.4.56: show_ally)
local settingsLib
do
    local ok, mod = pcall(require, 'settings')
    if ok and type(mod) == 'table' and type(mod.load) == 'function' then
        settingsLib = mod
    end
end

local function install_path()
    local ok, base = pcall(function() return AshitaCore:GetInstallPath() end)
    if not ok or type(base) ~= 'string' or base == '' then
        return nil
    end

    if not base:match('[/\\]$') then
        base = base .. '/'
    end

    return base
end

-- (0.3.4) The theme a NEW settings file starts with. Crimson for a new installation. An installation that already
-- has Gambits settings keeps its own look: the settings library wrote the theme into every settings file it made
-- (Classic unless the player chose another), it never replaces a value that is in a file, and a file it makes later
-- (a character new to this installation) is made from the default given here. So that default is the theme found in
-- the installation's own defaults file. The file is only read, as text; nothing is written and nothing is changed.
local function saved_theme(path)
    local f = io.open(path, 'r')
    if not f then
        return nil, false
    end

    local text = f:read('*a') or ''
    f:close()
    local name = text:match('settings%["theme"%]%s*=%s*"(%w+)"')
    return (name ~= nil and Ed.THEMES[name] ~= nil) and name or nil, true
end

function G.seed_theme()
    local base = install_path()
    if base == nil then
        return U.DEFAULT
    end

    local dir = base .. 'config/addons/' .. tostring(addon.name) .. '/'
    local theme, existed = saved_theme(dir .. 'defaults/settings.lua')
    if existed then
        return theme or 'classic' -- (an existing installation; a file without a readable theme was written under Classic)
    end

    -- no defaults file: the add-on was only ever loaded while logged in. This character's file tells whether the
    -- installation is an existing one (its files were all made under Classic).
    local id = U.current_identity()
    if id ~= nil then
        local _, existedHere = saved_theme(dir .. id .. '/settings.lua')
        if existedHere then
            return 'classic'
        end
    end

    return U.DEFAULT
end

local function clean_settings(s)
    s.theme = Ed.THEMES[s.theme or ''] and s.theme or (Ed.THEMES[G.seedTheme or ''] and G.seedTheme or U.DEFAULT)
    s.scale = math.max(70, math.min(200, math.floor(((tonumber(s.scale) or 100) + 5) / 10) * 10))
    s.interval = math.max(0.6, math.min(5.0, tonumber(s.interval) or 1.0))
    s.hide_echo = s.hide_echo ~= false
    s.win_w = math.max(0, math.floor(tonumber(s.win_w) or 0)) -- the window size the player left (pixels; 0 = not set yet)
    s.win_h = math.max(0, math.floor(tonumber(s.win_h) or 0))
    s.show_all = s.show_all == true
    s.ws_open = s.ws_open == true
    s.roles_open = s.roles_open == true
    -- (0.4.39, Discord Jaymz) the rule list's dragged height in rows (2..32). Not a default, as own_theme: the key is in a
    -- settings file only once the player dragged the list, so a file saved before stays as it is; automatic = no key
    local rows = math.floor(tonumber(s.list_rows) or 0)
    s.list_rows = rows > 0 and math.max(2, math.min(32, rows)) or nil
    if s.own_theme ~= true then s.own_theme = nil end
    if s.hide_rule_status ~= true then s.hide_rule_status = nil end -- (0.4.40; not a default, as own_theme)
    if s.show_ally ~= true then s.show_ally = nil end -- (0.4.56, Show alliance fields; not a default, as own_theme)
    return s
end

local function load_settings()
    local s
    G.seedTheme = G.seed_theme()
    DEFAULTS.theme = G.seedTheme
    Ed.DEFAULT_THEME = G.seedTheme
    if settingsLib then
        local d = {}
        for k, v in pairs(DEFAULTS) do
            d[k] = v
        end

        local makeT = rawget(_G, 'T') -- Ashita's common.lua table helper (this file's own T is the transport)
        if type(makeT) == 'function' then
            d = makeT(d)
        end

        local ok, loaded = pcall(settingsLib.load, d)
        s = ok and loaded or nil
    end

    if type(s) ~= 'table' then
        s = {}
        for k, v in pairs(DEFAULTS) do
            s[k] = v
        end
    end

    G.settings = clean_settings(s)

    -- (0.3.4) The settings library reads another file when a character logs in or out and then holds a NEW table: the
    -- one it saves. Until 0.3.3 this add-on went on using the table from before the login (the "defaults" file when it
    -- was loaded at the title screen, as the launcher's start script does), so a character's own theme, size and
    -- window size were never used, and what the player changed was never written. Now the table the library holds is
    -- the one in use. A character whose own saved theme differs from the installation's default therefore shows its
    -- own theme from this version on.
    if settingsLib and type(settingsLib.register) == 'function' and not G.registered then
        G.registered = true
        pcall(settingsLib.register, 'settings', 'gv2_settings', function(new)
            if type(new) == 'table' then
                G.adopt_settings(new)
            end
        end)
    end
end

local function save_settings()
    if settingsLib and type(settingsLib.save) == 'function' then
        pcall(settingsLib.save)
    end
end

local function scale()
    return (G.settings and G.settings.scale or 100) / 100
end

local function s(px)
    return math.max(1, math.floor((px or 0) * scale() + 0.5))
end

-- ---------------------------------------------------------------- files (config/addons/GambitsV2/)
local function root()
    local ok, base = pcall(function() return AshitaCore:GetInstallPath() end)
    if not ok or type(base) ~= 'string' or base == '' then
        return nil
    end

    if not base:match('[/\\]$') then
        base = base .. '/'
    end

    local dir = base .. 'config/addons/GambitsV2/'
    if not G.rootMade then
        G.rootMade = true
        if ashita and ashita.fs and type(ashita.fs.create_directory) == 'function' then
            pcall(ashita.fs.create_directory, dir)
        end
    end

    return dir
end

local function serialize(v, indent)
    indent = indent or ''
    local t = type(v)
    if t == 'string' then
        return string.format('%q', v)
    elseif t == 'number' or t == 'boolean' then
        return tostring(v)
    elseif t ~= 'table' then
        return 'nil'
    end

    local keys = {}
    for k in pairs(v) do
        if type(k) == 'string' or type(k) == 'number' then
            keys[#keys + 1] = k
        end
    end

    table.sort(keys, function(a, b)
        if type(a) == type(b) then return a < b end
        return type(a) == 'number'
    end)

    local inner, parts = indent .. '    ', {}
    for _, k in ipairs(keys) do
        local key = type(k) == 'number' and ('[' .. k .. ']') or (k:match('^[%a_][%w_]*$') and k or ('[' .. string.format('%q', k) .. ']'))
        parts[#parts + 1] = inner .. key .. ' = ' .. serialize(v[k], inner)
    end

    return '{\n' .. table.concat(parts, ',\n') .. '\n' .. indent .. '}'
end
G.serialize = serialize

-- writes "return <value>" safely: .tmp, then replace (the old file is kept as .bak)
local function writefile(path, value, comment)
    local ok, text = pcall(serialize, value)
    if not ok then
        return false, text
    end

    local data = '-- ' .. (comment or 'GambitsV2') .. '\nreturn ' .. text .. '\n'
    local tmp, bak = path .. '.tmp', path .. '.bak'
    local f, err = io.open(tmp, 'wb')
    if not f then
        return false, err
    end

    f:write(data)
    f:close()
    os.remove(bak)
    os.rename(path, bak)
    local moved, why = os.rename(tmp, path)
    if not moved then
        os.rename(bak, path)
        return false, why
    end

    return true
end
G.writefile = writefile

-- ---------------------------------------------------------------- errors: one line per problem, at most every 10 s
local function report(name, err)
    local t = now()
    local last = G.errors[name]
    if last == nil or t - last > 10 then
        G.errors[name] = t
        print('[Gambits] ' .. name .. ' error: ' .. tostring(err))
    end
end

local function guarded(name, fn)
    return function(...)
        local ok, err = pcall(fn, ...)
        if not ok then
            report(name, err)
        end
    end
end
G.guarded = guarded

-- ---------------------------------------------------------------- the window (whole-window theme, FFXIPort 1.2.0 pattern)
-- (0.3.4) the lists themselves are in xifo_ui.lua now (the same values), shared with the Squads menu
local function color_list(c)
    return U.window_colors(c)
end

local function style_list(c)
    return U.window_vars(c, s)
end

-- ---------------------------------------------------------------- (0.3.4) the settings in use, the shared theme
-- the settings table the library holds now (after a login or logout): this character's theme, size and window size
function G.adopt_settings(new)
    G.settings = clean_settings(new)
    G.sizeApplied, G.pendingSize = false, nil
    if T and type(T.set_interval) == 'function' then
        pcall(T.set_interval, G.settings.interval)
    end

    -- the settings library swapped its table: a login or a logout. With no character now it is a logout for sure
    -- (the follower would otherwise keep the character for a while, as it does through a zone change)
    if G.follow and U.current_identity() == nil then
        G.follow:reset()
    end

    G.sync_theme(now(), true)
end

local function make_dir(dir)
    if ashita and ashita.fs and type(ashita.fs.create_directory) == 'function' then
        pcall(ashita.fs.create_directory, dir)
    end
end

-- A small file while Gambits is loaded for this character (config/addons/xiforever/<Name>_<ServerId>/gambits.loaded):
-- the Squads menu shows its Gambits button only then, so it never sends a command nobody answers. It is not a
-- setting and holds nothing; it is removed when the add-on is unloaded or another character logs in.
function G.presence(id)
    if id == G.presenceId then
        return
    end

    local base = install_path()
    if G.presenceId and base then
        local old = U.pref_dir(base, G.presenceId)
        if old then
            os.remove(old .. 'gambits.loaded')
            os.remove(old .. 'gambits.open') -- (0.3.9)
        end
    end
    G.openSaid = nil -- (0.3.9) the new character's folder is told the window's state at the next frame

    G.presenceId = id
    local dir = base and U.pref_dir(base, id) or nil
    if dir then
        make_dir((dir:gsub('[^/\\]+[/\\]$', '')))
        make_dir(dir)
        local f = io.open(dir .. 'gambits.loaded', 'w')
        if f then
            f:write(U.presence_text(addon.version)) -- (with the game process's id: a mark left by a crash is not this one)
            f:close()
        end
    end
end

-- (0.3.9) The window's real state for the Squads menu's launcher: a small file gambits.open beside gambits.loaded while
-- the window is shown (made the same way: with the game process's id), and the line "/xifogambits" whenever it changes,
-- however it changed (the window's X, /gambits, a mate's Gambits button, the launcher). Looked at once a frame, after
-- the window was drawn; it only writes when the state changed. The line carries nothing: the file stays the one source.
G.OPEN_SIGNAL = '/xifogambits'
function G.announce_open()
    local shown = G.open[1] == true
    if shown == G.openSaid or G.presenceId == nil then
        return
    end

    G.openSaid = shown
    local base = install_path()
    local dir = base and U.pref_dir(base, G.presenceId) or nil
    if dir then
        if shown then
            local f = io.open(dir .. 'gambits.open', 'w')
            if f then
                f:write(U.presence_text(addon.version))
                f:close()
            end
        else
            os.remove(dir .. 'gambits.open')
        end
    end

    pcall(function()
        AshitaCore:GetChatManager():QueueCommand(1, G.OPEN_SIGNAL)
    end)
end

-- The theme in use: the character's shared choice when one was made (here or in the Squads menu), else this add-on's
-- own saved theme. Looked at once a second while the window is shown, every five seconds otherwise, and at once when
-- the settings change. It only reads: the shared choice is written only by G.pick_theme.
function G.sync_theme(t, force)
    if G.follow == nil or G.settings == nil then
        return
    end

    if not force and t - (G.themeAt or -1000) < (G.open[1] and 1 or 5) then
        return
    end

    G.themeAt = t
    local shared, id = G.follow:poll(t, true)
    -- (0.4.25, owner S3) "This window only": this window keeps its own saved theme whatever the character's shared choice is
    local want = (not G.settings.own_theme and shared) or G.settings.theme
    if want ~= Ed.themeName then
        Ed.set_theme(want)
    end

    G.presence(id)
end

-- the player picked a theme (the list in the window, /gv2 theme): saved as this add-on's own setting and as the
-- character's shared choice, which the Squads menu follows
function G.pick_theme(name)
    if not U.valid(name) then
        return nil
    end

    name = Ed.set_theme(name)
    G.settings.theme = name
    if settingsLib and type(settingsLib.save) == 'function' then
        pcall(settingsLib.save)
    end

    -- (0.4.25) with "This window only" the choice stays here: the shared choice and the other windows are left alone
    if not G.settings.own_theme and G.follow and G.follow:pick(name, make_dir) then
        G.theme_signal() -- (0.3.7) the Squads menu reads the choice at its next frame, not at its next look
    end

    return name
end

-- (0.3.7) "/xifotheme": the character's theme was just chosen, look at it now. A line between the two add-ons, never
-- typed and never sent to the game: each of them answers it and stops it, so it is harmless when the other is not
-- loaded. It carries no theme: the saved choice stays the one source.
G.THEME_SIGNAL = '/xifotheme'
function G.theme_signal()
    pcall(function()
        AshitaCore:GetChatManager():QueueCommand(1, G.THEME_SIGNAL)
    end)
end

-- pushes the theme; returns a token that pop() closes exactly (also after a failed push)
local function push_theme()
    local token = { colors = 0, vars = 0, font = false }
    local c = Ed.theme
    pcall(function()
        for _, item in ipairs(color_list(c)) do
            local id = rawget(_G, item[1])
            if id ~= nil and item[2] ~= nil then
                imgui.PushStyleColor(id, item[2])
                token.colors = token.colors + 1
            end
        end

        if imgui.PushStyleVar then
            for _, item in ipairs(style_list(c)) do
                local id = rawget(_G, item[1])
                if id ~= nil then
                    imgui.PushStyleVar(id, item[2])
                    token.vars = token.vars + 1
                end
            end
        end
    end)

    if imgui.PushFont and imgui.GetFont and imgui.GetFontSize and scale() ~= 1 then
        local ok = pcall(function() imgui.PushFont(imgui.GetFont(), imgui.GetFontSize() * scale()) end)
        token.font = ok
    end

    return token
end

local function pop_theme(token)
    if token.font then
        pcall(imgui.PopFont)
    end

    if token.vars > 0 and imgui.PopStyleVar then
        pcall(imgui.PopStyleVar, token.vars)
    end

    if token.colors > 0 then
        pcall(imgui.PopStyleColor, token.colors)
    end
end

G.MIN_W, G.MIN_H = 720, 420  -- unscaled minimum window size

-- (0.3.6) the size of the game's screen in pixels (ImGui's display size), or nil when this binding does not say
function G.display()
    if not imgui.GetIO then
        return nil, nil
    end

    local ok, w, h = pcall(function()
        local size = imgui.GetIO().DisplaySize
        return tonumber(size.x or size[1]), tonumber(size.y or size[2])
    end)
    if ok and w and h and w > 0 and h > 0 then
        return w, h
    end

    return nil, nil
end

-- Saves the window size once it has stopped changing for a second (not every frame while the player drags it)
function G.remember_size()
    if not imgui.GetWindowSize then
        return
    end

    local a, b = imgui.GetWindowSize()
    local w = type(a) == 'table' and (a[1] or a.x) or a
    local h = type(a) == 'table' and (a[2] or a.y) or b
    w, h = math.floor(tonumber(w) or 0), math.floor(tonumber(h) or 0)
    if w <= 0 or h <= 0 then
        return
    end

    local t = now()
    if math.abs(w - G.settings.win_w) <= 1 and math.abs(h - G.settings.win_h) <= 1 then
        G.pendingSize = nil
        return
    end

    if G.pendingSize == nil or G.pendingSize.w ~= w or G.pendingSize.h ~= h then
        G.pendingSize = { w = w, h = h, at = t }
    elseif t - G.pendingSize.at >= 1.0 then
        G.settings.win_w, G.settings.win_h = w, h
        G.pendingSize = nil
        save_settings()
    end
end

local function render()
    if not G.open[1] or imgui == nil then
        return
    end

    local token = push_theme()
    local began, shown = false, false
    local ok, err = pcall(function()
        -- resizable (FFXIPort 1.2.0's pattern): the minimum grows with the scale; the size the player left is used again
        -- (0.3.6) never taller or wider than the game's screen (a window taller than the screen has its Save buttons
        -- below the edge); at a large Size on a small screen the smallest size gives way to the screen's size
        if imgui.SetNextWindowSizeConstraints then
            local big = rawget(_G, 'FLT_MAX') or 3.0e38
            local sw, sh = G.display()
            local maxW, maxH = sw or big, sh or big
            imgui.SetNextWindowSizeConstraints({ math.min(s(G.MIN_W), maxW), math.min(s(G.MIN_H), maxH) }, { maxW, maxH })
        end

        if not G.sizeApplied and imgui.SetNextWindowSize then
            local w, h = G.settings.win_w, G.settings.win_h
            imgui.SetNextWindowSize({ w > 0 and w or s(1080), h > 0 and h or s(600) }, rawget(_G, 'ImGuiCond_Always') or 1)
            G.sizeApplied = true
        end

        local flags = rawget(_G, 'ImGuiWindowFlags_NoCollapse') or 0
        -- (0.4.58d) while the rule list's resize bar is hovered or held, the window cannot be moved: a drag there only
        -- resizes the list (it sometimes moved the whole window)
        local noMove = rawget(_G, 'ImGuiWindowFlags_NoMove')
        if noMove ~= nil and Ed.hold_window and Ed.hold_window() then
            flags = (rawget(_G, 'bit') and bit.bor(flags, noMove)) or (flags + noMove)
        end

        shown = imgui.Begin('Gambits v2 - Squad Rule Sets##GambitsV2', G.open, flags)
        began = true
        U.esc.window(imgui, 'gambits', G.open) -- (0.4.72) the same as its X
        if shown then
            if not token.font and scale() ~= 1 and imgui.SetWindowFontScale then
                imgui.SetWindowFontScale(scale())
            end

            G.remember_size()
            Ed.draw()
        end
    end)

    if began then
        pcall(imgui.End)
    end

    pop_theme(token)
    if not ok then
        report('window', err)
    end
end
G.render = render

-- ---------------------------------------------------------------- commands
local function help()
    for _, line in ipairs({
        '/gambits (or /gv2)  - show or hide the Squad Rule Set window',
        '/gv2 ping [n] [gap]  - n round trips to the server (and refusals by the game)',
        '/gv2 theme classic|squad|crimson',
        '/gv2 interval <seconds>  - time between two chat lines (now ' .. string.format('%.2f', T.get_interval()) .. ' s)',
        '/gv2 scale <70-200>  - window size in percent',
    }) do
        print('[Gambits] ' .. line)
    end
end

function G.command(words)
    local sub = string.lower(words[1] or '')
    if sub == '' or sub == 'show' or sub == 'toggle' then
        G.open[1] = (sub == 'show') or not G.open[1]
        if G.open[1] then
            G.sync_theme(now(), true) -- (0.3.7) a window that opens has the character's theme in its first frame
        end
        -- (0.3.4) /gambits show <slot>: on that squad mate (the Squads menu's Gambits button sends this)
        if sub == 'show' and tonumber(words[2]) then
            Ed.want_mate(tonumber(words[2]), words[3])
        end
    elseif sub == 'hide' then
        G.open[1] = false
    elseif sub == 'ping' then
        G.open[1] = true
        Ed.ping(tonumber(words[2]) or 10, tonumber(words[3]))
    elseif sub == 'theme' then
        -- (0.3.4) an unknown name changes nothing (it used to set Classic); a known one is this character's choice,
        -- here and in the Squads menu
        local picked = G.pick_theme(string.lower(words[2] or ''))
        if picked then
            print('[GambitsV2] Theme: ' .. Ed.THEME_NAMES[picked])
        else
            print('[GambitsV2] /gv2 theme classic|squad|crimson   Now: ' .. tostring(Ed.THEME_NAMES[Ed.themeName]))
        end
    elseif sub == 'interval' then
        local v = tonumber(words[2])
        if v then
            G.settings.interval = math.max(0.6, math.min(5.0, v))
            T.set_interval(G.settings.interval)
            save_settings()
        end

        print(string.format('[GambitsV2] Interval between chat lines: %.2f s', T.get_interval()))
    elseif sub == 'scale' then
        local v = tonumber(words[2])
        if v then
            G.settings.scale = v
            clean_settings(G.settings)
            save_settings()
        end

        print('[GambitsV2] Window size: ' .. G.settings.scale .. ' %')
    else
        help()
    end
end

-- ---------------------------------------------------------------- start
-- (0.4.58f) the addon channel packet (id 0x1F0), built as the Squads menu builds it (servermenu.lua channelBytes):
-- [id][size][sync 2][version 1][reserved 3][text ... NUL][pad to 4]. The size byte is the dword count times two plus the
-- ninth bit of the id; the client fills the sync bytes. The server (packets/c2s/0x1f0_addon_channel.h) reads at most 124
-- bytes of text, NUL included: a line is at most 120 characters (transport.lua T.MAX_LINE). -> true when the client took it.
G.CHANNEL_ID, G.CHANNEL_MAX = 0x1F0, 120
function G.channel_bytes(text)
    text = tostring(text or ''):gsub('%c', ' ')
    if #text == 0 or #text > G.CHANNEL_MAX then
        return nil -- (never cut: a line that does not fit is typed, where the transport refuses it as too long)
    end

    local size = math.ceil((8 + #text + 1) / 4) * 4
    local b = {}
    for i = 1, size do
        b[i] = 0
    end

    b[1], b[2] = G.CHANNEL_ID % 256, (math.floor(G.CHANNEL_ID / 256) % 2) + (size / 4) * 2
    b[5] = 1
    for i = 1, #text do
        b[8 + i] = text:byte(i)
    end

    return b
end

function G.send_packet(text)
    local bytes = G.channel_bytes(text)
    if bytes == nil then
        return false
    end

    local okM, pm = pcall(function() return AshitaCore:GetPacketManager() end)
    if not okM or pm == nil then
        return false
    end

    if pcall(pm.AddOutgoingPacket, pm, G.CHANNEL_ID, bytes) then
        return true
    end

    return pcall(pm.AddOutgoingPacket, pm, G.CHANNEL_ID, #bytes, bytes) == true
end

function G.start()
    load_settings()
    Ed.set_theme(G.settings.theme)
    G.follow = U.follow.new(install_path())
    G.sync_theme(now(), true)
    Ed.init({
        transport = T,
        transport_config = { interval = G.settings.interval, hideEcho = G.settings.hide_echo },
        now = now, imgui = imgui, log = log, s = s, root = root, writefile = writefile,
        available = function()
            if imgui and imgui.GetContentRegionAvail then
                local a = imgui.GetContentRegionAvail()
                if type(a) == 'table' then
                    return tonumber(a[1] or a.x)
                end

                return tonumber(a)
            end
        end,
        input_open = function()
            local c = chat()
            if not c then
                return false
            end

            local ok, open = pcall(function() return c:IsInputOpen() end)
            return ok and (open == true or (type(open) == 'number' and open ~= 0))
        end,
        queue_command = function(line)
            local c = chat()
            if c then
                pcall(function() c:QueueCommand(1, line) end)
            end
        end,
        send_packet = G.send_packet,
        display_h = function()
            local _, h = G.display()
            return h
        end,
        on_theme = function(name)
            G.pick_theme(name)
        end,
        trust_spells = G.trusts,
        addon_data = G.data,
        get_pref = function(key)
            return PREFS[key] and G.settings[key] or nil
        end,
        set_pref = function(key, value)
            if PREFS[key] then
                G.settings[key] = value == true
                if key == 'list_rows' then
                    G.settings.list_rows = tonumber(value) or 0
                    clean_settings(G.settings)
                end
                if key == 'own_theme' then
                    G.settings[key] = value == true or nil
                    -- (0.4.25) ticked: the colours shown now become this window's own; cleared: back to the shared choice
                    if value == true then
                        G.settings.theme = Ed.themeName or G.settings.theme
                    end

                    G.themeAt = nil
                end

                save_settings()
            end
        end,
        get_scale = function()
            return G.settings.scale
        end,
        set_scale = function(percent)
            G.settings.scale = percent
            clean_settings(G.settings)
            save_settings()
        end,
    })
end

ashita.events.register('load', 'gv2_load', guarded('load', G.start))

ashita.events.register('unload', 'gv2_unload', guarded('unload', function()
    Ed.on_unload()
    save_settings()
    G.presence(nil) -- (removes gambits.loaded and, 0.3.9, gambits.open)
end))

ashita.events.register('command', 'gv2_command', guarded('command', function(e)
    if type(e.command) ~= 'string' then
        return
    end

    -- (0.3.7) the theme was chosen a moment ago, here or in the Squads menu: read it once, now (also when the menu
    -- stopped the line first)
    if string.lower(e.command:match('^%s*(%S+)') or '') == G.THEME_SIGNAL then
        e.blocked = true
        G.sync_theme(now(), true)
        return
    end

    -- (0.3.9) this add-on's own line to the Squads menu: never sent to the game
    if string.lower(e.command:match('^%s*(%S+)') or '') == G.OPEN_SIGNAL then
        e.blocked = true
        return
    end

    if e.blocked then
        return
    end

    local words = {}
    for word in e.command:gmatch('%S+') do
        words[#words + 1] = word
    end

    local first = string.lower(words[1] or '')
    if first == '/gambits' or first == '/gv2' or first == '/gambitsv2' then
        e.blocked = true
        table.remove(words, 1)
        G.command(words)
        return
    end

    T.command_seen(e.command) -- any chat line counts for the interval between lines
    Ed.command_seen(e.command) -- (0.4.58j) a set or plan word typed in chat: what members run is read again
end))

ashita.events.register('text_in', 'gv2_text_in', guarded('text_in', function(e)
    -- classified even when another addon already hid the line (it stays hidden; this never un-hides)
    if Ed.text_in(e.message_modified, e.message) then
        e.blocked = true
    end
end))

ashita.events.register('packet_in', 'gv2_packet_in', guarded('packet_in', function(e)
    if e.id == 0x00B then
        T.zone(true)
    elseif e.id == 0x00A then
        T.zone(false)
    end
end))

U.esc.register('gv2') -- (0.4.72) the key events

ashita.events.register('d3d_present', 'gv2_present', guarded('present', function()
    U.esc.frame()
    Ed.tick()
    G.sync_theme(now())
    render()
    G.announce_open() -- (0.3.9) after the window was drawn: its X may have closed it in this frame
end))

return G
