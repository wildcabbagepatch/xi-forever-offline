--[[
servermenu 1.41
One menu for XI: Forever Offline, opened from a small Squads button on the screen. It replaces the Squad panel (/sq still works).

  Squad        your squad mates: call, dismiss, role, mode, main and support job, and a Profile button per mate with
               their current stats, HP/MP/TP, haste, jobs and equipped items (the Titan-style profile screen);
               the Camp row (1.6): set camp, camp off, who pulls (you or a mate), pause/resume pulls
               (1.7) setting a camp tells the second window to stop following (followme 1.2), camp off to follow again
               (1.8) Pull: pick which kind of monster around the camp a mate puller goes for (or anything)
               (1.36) the Ventures button: loads the venture add-on when it is not loaded (it is not started with the
               game) and shows its window, the XIFO app's Ventures screen; lit while that window is shown
  Dualbox      your second character: AUTO on/off, job profile, HP/MP, what he is doing, and his Gambits section
               (the gambit rows, on/off, order and reset are his, not your squad's)
  Diagnostics  hidden from the tab row; /menu diagnostics still opens it when support asks for it

  The Squads button     click: open or close the menu. Drag it to move it. Right-click: lock it in place, or hide it.
  /menu              open or close the menu (also /smenu)
  /menu button       show the button again after hiding it      /menu resetbutton   put it back in its first place
  /menu scale <n>    size of our windows (0.75-3, 1 = normal; for 4K screens)
  /menu opacity <10-100>        how see-through the Squads button is (also on its right-click menu; solid under the mouse)
  /menu opacity menu <10-100>   how see-through the menu's background is
  /sq                open the menu on the Squad tab              /sq refresh         ask the server again
  /sq sheet [slot]   open a mate's profile window (also the Profile button on their row)
  /menu gambits      open the menu on Dualbox with its Gambits section showing

It is loaded in BOTH game windows. In the second window the Squad tab shows that character's own squad, and the
Dualbox tab shows the dualbox character himself (the same files, read from the same folder).

How it talks to the rest:
  - the squad: only the commands you could type yourself (!squad panel, role, mode, job, sub, call, dismiss); the server's
    "squadpanel:" answer lines and the echo of the menu's own commands are kept out of your chat log
  - the second window: two small files in config/addons/duo (status.cfg in, command.cfg out), read and written by the followme
    addon (0.9 or newer for the Gambits tab). Changes are sent one batch at a time and only after the last batch was carried out,
    so quick clicks are not lost.
  - his gambit sheet: read straight from the gambit engine's own file (both windows share the Ashita folder); it is never written
    here, every change goes through the engine's own commands in the second window.
Settings (button place, last tab): config/addons/servermenu/settings.cfg
]]

addon.name    = 'servermenu';
addon.author  = 'XI: Forever Offline';
addon.version = '1.93';   -- (1.93, 2026-12-26, wildthing) Port's button in the row with Squads, Gambits and Trove.   -- (1.92, 2026-12-21, Yurial) a squadmate away on a venture says On a Venture in place of Away;   -- (1.91) Give AF from a mate's Equipment slot.   -- (1.90, 2026-12-19, Discord tealeah) Range auto says where a New mate really stands: a Bard, Red Mage, Corsair or Summoner stays back (it said melee); (1.89, 2026-12-17) with 1.85a; (1.88, 2026-12-17, plans) your own button for a member works from the log in, not only after Plan > Members was opened; (1.87, 2026-12-17, plans) orders in force and your own buttons in plain words; old Side, Front, Spread and Attack buttons do what they did; (1.86, 2026-12-17, plans) rows for the Tank, Melee and Ranged position and the Ranged spacing; Attack is By job, Melee, Ranged or Off; the Position column is gone from Members; (1.85a, 2026-12-17, plans) the Puller list takes the bot players of every party of an alliance; a long line of Check is one entry; Wait for Raise says when they stay down; (1.85, 2026-12-17, plans) the bar's buttons for Join fights, Engage distance, Weakness and Wait for Raise send the order again; orders typed in the old words light their button; + Add an order says when the rows are full; (1.84, 2026-12-17, plans) one row Join fights (With me, or if attacked; With me only; On my order) in place of two, and rows for the Engage distance, Weakness and Wait for Raise; Hold here is called Position here; (1.83t, 2026-12-17, plans) an attack order lifts holds: In force shows it, and Attack my target, Hold and Set primary target say it; (1.83s, 2026-12-17, plans) the Camp row keeps its name and Camp here, and Pulls says when the puller waits; In force shows who is stopped; (1.83r, 2026-12-17, plans) tooltips say what really happens: who Melee, Tanks, Mages, Healers and Sleepers are, what wins over what, when members leave a mark, when Attack: On cannot swing; one text for Stop; (1.83q, 2026-12-17, plans) Rest between fights and Rest in fights are both Off or below a % you type (10 to 100); (1.83p, 2026-12-17, plans, the owner's feedback on v0.4.30) one small minimum width (640) for every tab, size limits that are never the wrong way round (the window that grew past the screen and flickered), tables that fit the window and the font; Attack On / Off and Range as it is in effect; a Gambits button on every member, squadmate and friend; a shorter Camp row; what the puller waits for, Delete for a party preset and how to make a squadmate are back; (1.83o, 2026-12-17) the orders bar's tactic buttons keep their places when the menu hears about a tactic again; (1.83n, 2026-12-17) when the launcher sets Squadmates, the Squad tab says so and where, in place of the Bodies row; (1.83m, 2026-12-17) with plans, Squad options has Squadmates: New | Classic (the Bodies row is not drawn there), or says that the launcher sets it; (1.83l, 2026-12-17) no Bodies toggle when the launcher's Squadmates setting decides for everyone (server word bodies1); (1.83k, 2026-12-17) wildthing's 1.82b Trove half merged with the plans menu (#92 + #102); (1.83j, 2026-12-17, plans: review of the start row) the orders bar file always holds the character's row, so saving a tactic or a button never resets a row; the shared orders_row is only read, never written; no Camp row before the plan is known; (1.83i, 2026-12-17) "Set primary target" (it was "Kill my target"), and Attack my target says that for everyone it also sets the primary target; (1.83h, 2026-12-17, plans: the owner's wording) the Orders bar tab and every text of the new menu in a player's words (no internal terms), a button says what it does (Toggle / Press: sends /p ...); the dead Forward to Gambits switch removed; (1.83g, 2026-12-17, plans: wildthing's layout review) Plan > Camp in one label column with Fight radius on its own line and nothing clipped; the Orders bar tab's orders not on the bar in a closed header, in columns; Members with air above each party and more cell padding; every dropdown as wide as its widest choice; (1.83f, 2026-12-16) MY AUTO sends the release's own lines with plans too (1.83a had made Off unload autobox and skip AutoBot where it is not installed: taken back, the release's behaviour stands); (1.83e, 2026-12-16, plans: fewer asks) the plan is asked less often while its answers come back the same (9, 18, 27 s on the Plan tab; 30, 60 s for the orders bar with the menu closed; at the usual pace within a minute of a click, on a zone change and when the Plan tab opens); the Squad tab asks every 30 s once two short answers in a row said nothing changed; the open Profile asks again only while its squadmate is out; the first open draws at once: the Squad tab keeps the rows it holds with Updating... while a newer answer comes, one squad ask waits in the queue at a time and the open's ask goes first, and the last session's server words (kept per character and server) are used only for one probe ask, the whole list as the addon packet; every other line waits for its answer, and without one in 4 s the release's first ask is typed and what waited follows typed; the tab bar's line ends before Orders bar and Options; (1.83d, 2026-12-16, plans: F16) Plan > Camp's pulling settings in two plain groups (Pull the next enemy early; Before each pull, wait until) with a number box each and one Reset to defaults; your own buttons are checked by the server before they are saved; a toggle lights by its chip's who in any spelling; (1.83c, 2026-12-16, plans: F14, F14b, F15) Plan > Orders bar: everything the bar can show, pinned or not, in the player's order, the bar's options, Restore the default bar, your own buttons (an order with who and value, a toggle lit by its In force chip, a press, or an Advanced line), kept per character; the top row's Orders bar button opens it; Go to mark on the bar is a dropdown of this area's marks; Marks: Send here and the orders by hand to a mark with End; (1.83b, 2026-12-16, plans: the owner's first client session) Defaults and a tactic's list read from the top with the rows for everyone last (base row 7: Rest in fights), arrows, Remove, a tooltip on every kind and value, a new row at the top; Members' Range and Attack name the job default, For my Trick Attack, Remove, no Rest column, party headers with Add a member / Dismiss party / Remove from plan / Orders; a tactic switch, a mark edit, a row change and a camp word show in the click's frame; Stop holding on Marks (Hold here only on the bar); camp words on Camp; turn order arrows; Kick for a friend in your party; orders leave as the direct command !p with their chat words in the log; (1.83a, 2026-12-16, plans: the look of the mockup) real tabs and dropdowns, pop-outs as a layer with a title and Close that never flicker, the Plan header as one band, party header lines; the Squad tab one table of every squadmate; Profile shows what is known at once and its ask goes first; the player's clicks go before the menu's own asks, and a line sent as the addon packet does not wait for the chat gap; a half squad answer is never taken in (the release's view no longer shows for a moment); the Gambits shortcut always shows; MY AUTO off unloads autobox; (1.82j, 2026-12-16, plans: the third check) a full members answer is the one the server opens with almbs (or the menu's own ask on a server without it), so a single pushed row never keeps a member taken out; an answer naming a member with nothing in flight ends no other member's edit; a waiting second line of a member edit is kept; a text-only cell shows one tooltip; the orders bar's Orders pop-up asks for a missing catalogue; (1.82i, 2026-12-16, plans: the second review) a members answer, asked or pushed, replaces the set; a tactic leaves the menu only on its own delete's answer; each line of a split member edit owns its fields; a member's answer with no row of its own ends the oldest; a change of character stops an import and drops the plans path's queued commands; a lost edit redraws what it touched and asks the plan; the catalogue asks back off; the menu opens 860 wide and keeps the whole Members row on Plan > Members, Call and take out before Rest in fights; a bot player not out shows its row's settings without controls; (1.82h, 2026-12-16, plans: the review fixes) a two-click button is armed for its own subject only; a list of Defaults or tactic rows waits for the answer of a change of its rows; a refusal and an answer are matched to the row and member they name; an edit is never lost in the frame its line leaves; the orders bar alone asks the plan every 30 s with the menu closed and once after an order; the orders catalogue is asked again while missing; another character's login forgets the plan; whole answers start afresh; renames keyed per plan; an import goes part by part behind other clicks, with progress and Cancel; every child and card ended when its body fails; the bar's entries and chips built once per change; a tactic's text fits its line or says why not; /menu diagnostics on this path; where each member is (coming, at home, could not come ...) with Call; the catalogue's off and row fields; the load question's words; (1.82g, 2026-12-16, plans: the parts put together) the builders' files merged and joined: one reader of the plan's camp row tick (al field 14) for Plan > Camp and the orders bar, a member's edits sent as field=value tokens (at most 7 a command), a party heading's click makes that party the orders bar's For, one job button and pop-up for Plan > Members, the Squad card and the selected friend (a squadmate through the plan's setter, a bot player through !botjob with its own jobs from almj), your own row in the party roles table (!squad plan role me), the camp's In list order / Page first, You (campprio's third field) and Pull my target, no camp bar toggle on this path, the Squad options' and the Friends tab's switches as the server says them (town, mount, chat, frset), turn-order answers, a tactic's text sent when the player leaves it, the members asked again after a line-up edit; the self-check draws the plans menu's screens from the real server's lines; the old Plan view, Raid bar and tactic editor of squadally.lua are gone; (1.82f, 2026-12-16, plans menu: Squad and Friends tabs; squadplan_squad.lua, squadplan_friends.lua) with plans1 the Squad tab is what the player owns: Call all, Dismiss all, Refresh, N squadmates, Ventures, Auto-equip and Idle emotes, Arrange and the pages, one card per squadmate with its job button (Main job / Sub job), Out / Away, Call / Dismiss, Gear, Bag, Food, Profile, Merits, and Release on a recruited one (two clicks); the Friends tab lists friends 20 a page (Friend, Job, Where, Doing, Friendship) with Party members, not friends and Know you well, and for the friend chosen its job button (!botjob), Invite, Add to plan..., Tell, Recruit (two clicks), and the count of friend requests waiting; (1.82e, 2026-12-16, plans menu parts) with plans1, Plan > Defaults, Tactics, Marks and Camp: one rows editor (Who / What / value from the server's catalogue, the chat line beside, a choice another row sets greyed with the reason), the six always-rows, a tactic's orders, on / off, On the orders bar, the chat words, the marks of the area, the camp row tick and the release's pulling settings (squadplan_rows.lua, squadplan_parts.lua); (1.82d, 2026-12-16, plans menu: Members and Roles) with plans1 the Plan tab's Members part (top bar by state, one table with a heading per party, a row per member: Job pop-up, Gambit + Edit, Range, Attack, Position, Rest in fights, take out; the name's and the heading's click menus; + Add a member) and Roles part (party roles table, turn orders), squadplan_members.lua and squadplan_roles.lua; the member menu has no Rest in fights entry any more; (1.82c, 2026-12-16, plans: plan bar and orders bar) the Plan tab's plan bar (the plan list with the load question, presets and import, Check with jumps to its parts, New, Save as, Rename, Share) and the orders bar (Orders with a row of your choice, For with a second party, pinned tactics, the camp row, In force chips and Reset all; comes up by itself when a member is out), squadplan_bar.lua and squadplan_orders.lua, plans1 only; (1.82b, 2026-12-16, plans menu core) with the server's plans1 word the new Squads menu: tabs Squad | Friends | Plan | Dualbox | Auto, an Orders bar button, the Plan tab's parts, a wider window, queued edits of one member merged into one command (squadplan.lua and the files that register with it); without plans1 the release menu, and the alliance branch's Alliance tab, Fight / Camp party selectors, Raid row and Bots tab party headings are gone; (1.82a, 2026-12-16, alliances over v0.4.29) the alliance build's work (1.82-1.99a marked alliances below, numbered on the branch before this release) over the release's 1.82; (1.82b, 2026-12-16, owner: a Trove button like Squads/Gambits) the launcher gets a third half, Trove, while XITrove 0.6.0 or later is loaded for this character: it shows and hides the XITrove window and is lit while that window is shown (trove.loaded / trove.open, the line /xifotrove); Options and the launcher's right-click menu: Show Trove shortcut; (1.82, 2026-12-16, Discord blitz / Jaymz / Dragus) Next pull at, Healer MP, Others MP, Ready HP and Rest in fights are - [value] + with steps of 5, a box to type any value in the server's range, and a small list for Off / Default / No wait (no fixed list any more); the command goes once the value settles (Enter, leaving the box, or 0.8 s after the last click), and Rest in fights says "rests < N%, up at N+20%" beside it. (1.99a, 2026-12-15, the owner: turning a tactic off returns what it changed to the plan's Defaults; server cap4 alliance7) on a server with alliance7 the tactic editor shows only what a tactic calls when it turns on, says that turning it off returns what it changed to the plan's Defaults, and has no When turned off and no Fill with the opposites (an alliance6 server: as 1.99); the server's new aldf and altw lines are not read yet; kiting is left out of this release (squadally.lua M.KITING false): no Routes part in Advanced, no kiters in the picker's Who, no routes or kiters in the tooltips; (1.99, 2026-12-15, the owner: "It should just be a plan (or a setup) and then a mechanism to save/load different ones") the Alliance tab has two views, Alliance and Plan: the Alliance view names the plan in use ("Plan: tiamat (changed)") with Open plan; the Plan view has a plan bar (the plan's name, changed since saved or not saved yet; Save, Save as, Load with the saved plans and their Load, Share and Delete, New, Import), then the plan's parts as folds: Line-up (open at first), Roles, Marks, Tactics (each with its state and Edit, and New tactic: the tactic editor, its own screen with Back to the plan), Check (the plan check), Advanced; Getting up is under Squad settings (the same for every plan). The Setup, Plans and Tactics views and the Alliance view's Check are gone into it; Load in a formed alliance says that members already out are not re-seated; (1.98, 2026-12-15, code review) a tactic's call or description goes to the server as one word, _ for its blanks: the !squad command drops what follows its ninth word, and a call kept cut is another call; the five-word limit of 1.97 is gone; the Rest in fights tooltip says who rests under a magic hold; (1.97, 2026-12-15, the owner and the developers: a tactic is a button the player designs; server cap4 alliance6) the Alliance tab has a Tactics view beside Setup and Plans: every tactic of the plan with its state (on for everyone, for some parties or members, off) and New; for the one picked its description, a new name, what it calls when it turns on and when it turns off (each call with Up, Down and x; Add a call: Who (everyone, a party, a role, a job, a member) and What (the calls of the Raid bar's More and pins), showing the exact line it keeps, or a call typed by hand, which the server checks), Fill with the opposites (proposes the undo of the on-list for the off-list; nothing is saved until Accept), how many Gambits rows use it and on how many members (labelled in the Gambits editor), Turn on / Turn off (for everyone or the party picked on the Raid bar), Pin to the raid bar (lit while on; asks first when a list calls a two-hour) and Delete (click twice); the Tactics block of the Alliance tab has Edit; the Setup view's Advanced fold sends you to the view. An older server shows the tactics as before; (1.96, 2026-12-15, the owner's first alliance play test and the review of the alliance PRs) the Alliance tab's party boxes show all six members without scrolling: one line per member (job, name, small HP / MP / TP bars; sub job, level, roles, calls and what its place asks for are in the name's tooltip; Kick is in the click menu), a box as high as six lines, the three boxes one under the other in a narrow window; a member's MP bar is hidden until it is seen with MP (the server says a percent only); the Setup view has the line-up, Form and the ready check's answer on top and Roles, Marks, Plan and Getting up as folds (closed at first, kept; Plan opens by itself for a plan check); the Squad tab's Raid row has Calls: shown in party chat (the default, as before) / not shown (!p): the same call as "!p <call>" with no party chat line (a two-hour stays a /p line); a member's click menu has its place in the tanks' order (1st: main tank, 2nd: off tank, Not a tank), Healer, and Rest in fights (cap restfight); Getting up has Default when the server says the player has not chosen (algu's second field, !squad getup default); a share code's import says how many parts follow (!squad plan code begin <parts>); an error inside a pop-up, a party box or a bar no longer leaves it open (each is ended, then the menu closes as before), and the self-check always puts the menu's ImGui functions back; (1.95, 2026-12-15, alliances switched off on the server) /menu alliance and /menu selfcheck work only when the server sends the alliance word alliance1; without it they are words the menu does not know and open or close the menu, as the release did, and selfcheck writes no file; (1.94, 2026-12-15, alliances switched off on the server) with no alliance word from the server the Alliance tab says "Alliances are not available: switched off on this server, or the server is older.", the Raid bar's settings (raidbar*, ally_advanced) are not written to settings.cfg, and /menu help is the release's line; (1.93, 2026-12-15, the owner after a wipe) Getting up: When safe, On my call or At once, for the squad in the Alliance tab's Setup view and for one member in its menu (cap alliance5, !squad getup); (1.92, 2026-12-15, the owner: "I'm not sure how to delete marks") the Alliance tab has a Marks block: every mark of this area as the game shows it (mark A, pillar), how far and which way, who holds it (held by PT2+PT3, PT1's mark while it follows you, nobody holds it), Rename (asks the new name) and Delete (click twice); six shown, then "n more"; the Setup view shows the same list above its Mark where I stand / at my target; (1.91,1.91, 2026-12-15, the owner: "could it be possible to remove default pins?") the Raid bar is the player's pins: every control is in More with Pin / Unpin, the default bar is Attack my target, Hold here, Follow, To marks, Hold melee, Hold magic, Sleep adds, Swap tank, Ready check (2hr only in More, and a two-hour anywhere asks first: click twice), up to 15 in rows of five in the order pinned, then More, Clear and ?; More has Back to the default bar; an older menu's four pins are kept after the default bar (raidbar_bar in the settings); (1.90,1.90, 2026-12-14, alliances, the owner: "one concept, marks"; server cap4 alliance4) a party's name menu has Hold here (a mark where you stand, named mark A, B, C ...; the party goes there and holds it), To mark with every mark of the area, Follow, Auto-assist: on / off, Hold, Stand back; the Raid bar has Follow and To marks (each party back to its mark; with none it says what to do) where Stay here was; Clear has no Positions (Follow is on the bar); More has Hold here, the marks and Auto-assist, no layouts; the Setup view has no layout editor; fight-only calls (Stand back, Spread) say so; each party's heading says "at mark A, waits for orders"; (1.89, 2026-12-14, alliances, the owner: "I walk around and tell them to stay"; server cap4 alliance4) a party's name menu has Assist: on / off ("/p pt2 assist off": they wait for your order and only defend themselves; on: they join fights by themselves, the default), More has Assist off / Assist on for the selection, each party's heading says where it is and whether it joins fights (follows you, holds its spot, at a mark; joins fights, waits for orders), and Stay here says what it does: the party holds the spot where each member stands, fights from there and comes back to it. An older server shows none of it(1.88, 2026-12-14, the owner: the menus were tested only against stand-ins that never fail) /menu selfcheck: draws every alliance screen in every state off the screen, one per frame, through imstrict.lua (the strict ImGui watcher: two controls with one id, a Begin without End, a nil text, a % read as a format ...) and writes selfcheck.txt in this folder, sending and changing nothing (squadcheck.lua, squadcheck_states.lua); a command longer than one chat line (120 bytes, e.g. a role list of seven long names) is no longer sent cut: its control is grey and says why; (1.87, 2026-12-14, alliances, the owner: "I would have expected to manually select my alliance members"; server cap4 alliance3) Form calls exactly the line-up: with nobody lined up for party 2 or 3 it opens the Setup view instead of forming; the Setup view has Fill by job (a proposal put into the line-up, nobody called; asks first, click twice, when the line-up has changes of your own), Clear (click twice), and everyone who can come and is not lined up (name, job, level, at home or out): click one, then Add here on a party; a picked member of the line-up has Take out; a member lined up at home reads "at home: comes at Form". An older server keeps 1.86's buttons; (1.86, 2026-12-14, alliances, v0.4.27) the server's alliance words alliance1 and alliance2 are read on a cap4 line as well (the cap3 line is full with upstream's gearsave1 and gearsets1); (1.85, 2026-12-14, alliances) no Careful in a member's click menu: the setting is gone (a hate condition on the rule in Gambits does it); an older server's alcf line is read as nothing; (1.84, 2026-12-14, alliances) no +rules marker or Add alliance rules: a member with no Rule Set of its own runs the Stock Alliance set (Gambits) by itself in a formed alliance; (1.83, 2026-12-14, alliances: the panel; server cap3 alliance2 for its state, alliance1 for the rest) a Raid bar: its own small window, shown by itself while an alliance is formed (with your party alone only when you turn it on: the Squad tab's Raid bar button, kept; where you leave it is kept too): the party selector, then Attack my target, Hold melee, Hold magic, Sleep adds, Swap tank, 2hr, Stay here, Ready check, More and Clear in fixed places; each sends its line as a /p line you see (its tooltip shows it, a right click copies it for a macro), a toggle is lit while it is on, a control that cannot work now is grey and says why; More holds the rarer calls (to a mark, stand back, spread, the kill order, a named tank, 2hr by job, burst element, support a party, the plan's tactics and layouts), up to four of them can be pinned to the bar; Clear ends the actions, the positions or everything; a line per party (tank, lowest HP, healer MP, down, ready) and what is in force as chips that end the call when clicked. It replaces the Plan row of the Squad tab (a Raid bar button there shows or hides it). The Alliance tab: click a member or a party's name for what you can tell them (main tank, sleeper, stunner, careful with its state, 2hr, move, send home, kick; hold, stay, follow, stand back, to a mark), roles read from jobs say "(by job)", and a Setup view (suggest by job, move, roles in order, marks here, the plan check, an Advanced fold). (1.82, 2026-12-13, alliances; server cap3 alliance1, squadally.lua beside this file) an Alliance tab: the line-up in three columns of six places, Form and Break up, each member's HP, MP and TP, its roles, tactics on and standing calls, and a Plans view (save, load, new, delete, a plan as a share code, Import); once an alliance is formed, the Fight and Camp rows have a party selector (All, PT1, PT2, PT3: Attack, Stop and the camp buttons act on the selection) and a Plan row (Hold, Hold off, the plan's tactics and layouts); the Bots tab lists the bots of every party of the alliance, by party. Nothing of it shows on a server without alliance1, and nothing changes for a player who forms no alliance; (1.81, 2026-12-14, gear swaps for squads) the Gear view's third tab, Gear sets: your named gear sets for a mate's job (new, new from outfit, rename, copy, delete, pieces through the same draft and Save, Lock weapons, Try on; server cap3 gearsets1). (1.80, 2026-12-14, the owner) the Gear view sends nothing until you press Save: a click only changes a draft that the slots show at once, Save sends a whole outfit in one line (gear_draft.lua; server cap3 gearsave1, else one line per piece as before), a refused piece stays marked with its reason, Undo all, and closing with unsaved changes asks first. (1.80, 2026-12-14) the Profile has a Skills view: the mate's combat, defense and magic skills with the caps for its jobs and levels, read from the mate while it is out (gear included) (server cap3 skills1: !squad sheet <slot> skills, squadskills: lines kept out of the chat log). (1.79, 2026-12-13) the squad list asks for what changed only (panel_feed.lua; server cap3 paneldiff). (1.77, 2026-12-13, Discord tealeah) Merits only where a mate's own merits count, no Merits or Release on a Classic mate's card. (1.76, 2026-12-13, Discord blitz) the Puller and Profile lists follow your call order. (1.75, 2026-12-13, Discord #suggestions, 18 squad slots) the mates stand in your call order and a card is moved by drag & drop, or with Arrange (Top / Up / Down), pages of 5 or 6 (Options; the server is asked about the page that is shown only), and party presets (!squad preset); (1.74, 2026-12-12, Discord "Allow Squadmates to be defensive") the Fight row's "Sheathe: squad fights on / stops" is called "Defend the party: on / off"; (1.73, 2026-12-11, Nix) the mate list is read also when another add-on (the squad EXP box) has hidden its lines first: the menu showed no squad mates; (1.72, 2026-12-11, Squadmates V2 step 5: the world's perks under Recruits) (1.71, 2026-12-11, Squadmates V2: 18 squad slots) the Call order row wraps under its first name when the mates do not fit on one line, and reads the server's order with commas ("3,12,") once a slot is 10-18; a mate's Bag button opens slot 10-18 too (XITrove 0.5.4); (1.70, 2026-12-10, recruits: merits; server cap3 recmerits) a recruit in the Bots tab has a Merits button: its own merit points, limit points and merits by group, with + and - (!recruit merits / merit, squad_recruit_merits.lua; server lines recm, recmi, recmend); (1.69, 2026-12-10, recruits stage 1; server cap3 recruits) the Bots tab lists your recruits (bot players that belong to you, there while they are away too: Call, Dismiss, Release) and a bot player in your party has a Recruit button (!recruit, squad_recruits.lua; server lines rec, recend); (1.68, 2026-12-10, Discord #suggestions) Position "Behind tank" (cap3 behindtank), Food tab: forget a food you gave (cap3 foodforget); (1.67, 2026-12-09) Gear view: an item is listed once, also when an equip asks for the list again while its first answer still comes in (the owner: "the list doubles when I equip something"); the kept list is a copy. (1.66, 2026-12-08) Camp: Fight radius (how far from the camp spot the mates fight, 5-20 yalms; the server's campfight line), Options: "This window only" beside Theme (the Squads menu keeps its own colours); (1.65, 2026-12-07) the Auto-attack row's label is "Attack" (it was cut off) and Range is as wide as the rows below it; (1.64, 2026-12-07, the owner) a mate's Settings has Auto-attack (auto by its job / On / Off: !squad autoattack, cap autoattack, the server's atk line): only the swings, it never moves the mate; Range "auto" says what it means for the mate's job; the WS at row is gone when weapon skills go only by rules (cap wsrules). (1.63, 2026-12-07) 1.62 did not load (X used before it was declared): fixed. (1.62, 2026-12-07, Gambits-only plan phase 2; server cap stock1) a mate with no Rule Set of its own runs the Stock set of its job: the Rules line names it; Role, Mode, the action switches and Actions ON/OFF are gone from the card, Settings and the profile (the Rule Set decides what a mate does, the Gambits Party roles who is Tank or Healer); no role buttons for a bot and no "By role" automaton setup either. On a server without stock1 everything is as in 1.61. (1.61, 2026-12-06, Discord tealeah_) the Camp row has Others MP: the MP the mates that are not healers need before a pull (!squad camp othersmp; cap othersmp, campothersmp line). (1.60, 2026-12-05, VirtualReality's squad gear lab, squadkeep.lua) gear lists are built from the squad's owned set kept on your side (the server sends it once, with a stamp, !squadown) and the game's own item data: instant, and no cut at 150 pieces; the Profile keeps the part of a mate's sheet that does not move and asks for one live line instead of the whole sheet; the server still checks every piece put on, and an older server is used as before. (1.59, 2026-12-05, Discord notsensible) Pull levels has a "from" choice: the lowest level in the party (as before) or You (!squad camp levels from; cap pullfrom: the server's plvlfrom line names whose level it is). (1.58, 2026-12-05, Discord Jaymz) the Camp row has Ready HP (the HP everyone needs before a pull, !squad camp readyhp; cap readyhp: the server's campreadyhp line) and, with Opener Spell, a Spell list of what the puller can open with (!squad camp opener spell; cap pullspell: the server's pullspell and pullspells lines, the list in parts). (1.57, 2026-12-05, the owner: "the gear should have its icon, and sort by part") the Rewards view shows each item's icon, and has Part (Weapons, Head, Feet ... with counts) and Sort (Its job first / By part / Level / Name) lists; the server's r| line carries the slot bits as a fifth number (an older server's four still read). (1.56, squad bags; upstream's 1.55 is the Camp row fix below) the profile window has a Food view (cap food1: the server's squad_meals.lua, !squad food ui; its squadfood: lines stay out of the chat log), opened by the card's Food button: what the mate eats, what it ate last and how long that lasts; in a world without squad bags as it comes, the unlocked foods and the locked ones with their price and Unlock (asked first); at squad bags level the foods in the mate's own bag with counts and the choice This one, else whatever is there / Only this one / Eat nothing. A Bag button on every mate card opens that mate's own bag in the XITrove window, only in a world at squad bags level (cap bags3). At squad bags level the profile window also has a Rewards view (cap reward1: the server's squad_rewards.lua, !squad reward ui; its squadreward: lines stay out of the chat log): copies of one-time quest rewards (artifact gear and other Rare/Ex gear a quest gives) for the quests the player has completed, bought for item level x 500 gil into the mate's bag (asked first). (1.54, 2026-12-03) the Gear view's Look has a Cipher choice (cap cipher: the server's squad_ciphers.lua, !squad cipher): the mate drawn as a story character of its own race and gender whose look the squad has unlocked (a Cipher traded to a mate, or the story), None for its own look, and how many are still to find with how to find each; the server's answer stays out of the chat log. (1.53, 2026-12-03) the Profile window has an Automaton view for a Puppetmaster mate (cap puppet: the server's squad_puppet.lua, from Levi Masterson's squad automatons; its squadpup: lines stay out of the chat log): the setup (the preset of her Role, a preset you choose, or her own), frame and head, the capacity per element, the twelve attachment slots, the maneuvers she keeps up, and a list to add an attachment from (what fits, what needs room, what the squad does not have yet). (1.52, 2026-12-03 Discord batch) the Camp row says what the puller waits for (campwait: "Waiting for pops: ...", a mate's HP/MP, a knocked out mate, you), an Avoid links choice (cap avoidlinks), a Rest button beside Idle (cap idlerest), the Position With you (cap withyou); the server's cap2 line adds to the cap words. (1.51, Discord performance thread) lighter to draw: the Gear table keeps its rows and draws only the ones that can be seen, a cut text is kept and cut by halves, a tooltip's text is made only under the mouse; and the menu does not ask for the squad list or the sheet by itself again while the last answer is still on its way. (1.50, Hasuko) the Spells and abilities window has a "Needs a scroll" section: the spells the mate could cast at its levels now but still needs the scroll for, by job and level, and how many more come later (server lines lockedspell, lockedlater; only with spells from scrolls on). (1.49) the Gear view's Sort Level is highest level first (a given low-level piece came first). (1.48) the Gear view's stat search finds a stat where a word starts ("agi" no longer finds "Magic"), and the game's element symbols show as names (Fire+4, not ?4). (1.47) the Gear view's stats column uses the window's width (it was cut after a few letters) and shows the searched stat first. (1.46) the Gear view's list is a table (Lv, name, stats on one line) in a scrolling box with a Search bar for names and stats and a Sort choice (level, name, the searched stat); the server lists up to 150 pieces per slot (was 40). (1.45) the Camp row has Opener for a mate puller (Auto, Ranged, Spell, Provoke: !squad camp opener, cap pullopener, kept per mate; the server's pullopen line). (1.44) Range has more steps when the server offers them (cap range7): close 6, near 10 and long 18 yalms between melee, mid 15 and far 20 (!squad range). (1.43) a resting squad mate sits down (the /heal pose, set in the client: the game never shows a pose on a squad mate) and stands up when it stops resting or moves; the server says which mates rest and with which pose (cap restpose, !squad restpose, rest|<index>|<pose> lines: 33 /heal, 47 /sit); an "Idle" button in the Setup row (!squad idle, cap idlefun: emotes and /sit while you stand still). (1.42) a mate card names the action switches that are off, and says when its Rule Set makes the server ignore them (at the end of its info line); a "Sheathe: squad fights on / stops" toggle (!squad fighton) in the Fight row. (1.41, UnNamedKiller) Weapon type: a second weapon chosen for Sub that the server will not put on (no Dual Wield, a two-handed Main, Auto-equip off) is marked beside the choice with the reason; the server's answer to a weapon type choice is shown in the Gear view instead of only hidden; (1.40) a Bots tab: the bot players in your party, and for each one while it stays in your party a Gambits Rule Set of its job, a party role (tank, melee, mage, ranged) and a range (melee, mid, far), as a squad mate has them (!bots party panel, !bots gambit, !bots set; server lines botopt, botp, bots, botend); (1.39, UnNamedKiller) the Gear view's Weapon type: Main and Sub combos beside Weapons (!squad weapon, cap weapontype), choosing a kind unlocks that slot; the server's lines about a piece put on, taken off or a look changed from the Gear view are kept out of the chat log, and a line that says something went wrong is shown in the Gear view instead; (1.38) a Randomized world's random squad: a mate's Job and Sub lists hold only the jobs fate gave it, and the Jobs row names them (server line fj); (UnNamedKiller) gear locks: a padlock on each Equipment slot (!squad gearlock, cap gearlock, squadsheet:lock), a locked slot is left alone by Auto-equip, and the server's lock lines are kept out of the chat log after a click; (1.37) a card's Settings has Rest in fights (below an MP %, the mate may sit out a fight and rest: !squad restfight, cap restfight), the Camp row has Pull range (!squad camp range, the server's value: camprange), the compact Camp bar keeps one width at the menu's Size so its buttons stay put, Healer MP's tip names you as a White Mage healer; (1.36) the Squad tab has a Ventures button: it loads the venture add-on (the XIFO app's Ventures screen as a window; the launcher copies it but does not start it with the game), shows its window and shuts it again; (1.35) a card's Settings has Position (Normal, Behind enemy, TA partner: where the mate stands in a fight, !squad position), when the server offers it (cap matepos); it takes effect at once; (1.34) every window's text drawn at its Size (the font pushed at the scaled size, as the Gambits window does: sharper at 120 %), themed scrollbars, the launcher's Gambits half opens AND closes the editor and is lit while it is shown, Options > Show Gambits shortcut, the Camp row's groups wrap whole and the monster kinds wrap under Anything; (1.33) the Camp row shows what the camp is doing (Ready, Pulling, Fighting, Paused), "Next pull at" an enemy HP % and "Healer MP" (squad.lua campst), Move camp here keeps the puller and Start / Pause (cap campmove), and an optional compact Camp bar (state, Start / Pause, Move here, Camp off) that follows the server's changes; (1.32) the menu's opacity reaches the cards and panels too, and no layer is laid over another; a theme picked here or in Gambits is in both windows at their next frame; (1.31) the launcher is as high as the menu's buttons, with one outline around both halves, and has the character's theme from its first frame; Sub stands in the second column, where Mode and WS at stand; (1.30) a card's Settings in two columns under a thin line, "Save size"; the Profile's Stats in groups (Role / Mode / Race, Actions, Attributes, Combat; numbers end in line; "Live stats" only when they are read from the mate that is out); the launcher is one control with a Squads half and a Gambits half, and is there only while the character is in the world; (1.29) Jobs is a button of its own on the card again (Job and Sub; the unlocked-job help is their tooltip), Settings keeps its name with a mark for open / closed, one call status at a time (Away, Calling..., Out) with Call and Dismiss in one place, the Rules line says what is expected while a mate is called, Engage is a plain button, the Gear rows are really drawn as one strip in the game (Ashita's cursor position is two numbers); (1.28) one look with the Gambits window: ImGui's own title bar and close button, the same tabs (a smaller kind for choices inside a view), row states and spacing; the commands in groups (Squad, Fight, Camp, Setup) and a clearer Engage button; compact mate cards with the same first row on every card and the rarely changed settings behind Settings; "rules skipped"; the Profile begins with the mate row, its Gear view has clickable slot rows in three groups; (1.27) themes (Classic, Squad, Crimson; Crimson for a new installation, an existing one keeps its look) shared with Gambits per character, Options row (Theme, Size, Opacity), a top row and cards that fit their content, Apply for one mate, the Profile's Stats and Gear views, tooltips that never read a % as a format; (1.26n) the Rules line: the rules a called mate really runs (Gambits Rule Set or default job rules), the selected set and Apply needed; (1.26m) each job's level in the Job and Sub lists (Dugahst); (1.26l) Spells and abilities window on the profile (Frost); (1.26k) the Auto-equip tip names "Squad gets all gear"; (1.26j) Attack my target / Stop; (1.26i) the menu opens again (opacity helper stood below the menu); (1.26h) a click right after a refresh is no longer dropped by the game; (1.26g) opacity, one gear button
addon.desc    = 'The XI: Forever Offline menu: squad mates, and the dualbox character with his gambits.';
addon.link    = '';

require('common');

local imgui;
do
    local ok, mod = pcall(require, 'imgui');
    if ok then imgui = mod; end
end

-- (1.27) xifo_ui.lua, next to this file: the palettes, the text helpers that never format, and the character's shared
-- theme choice (the same file is in the Gambits folder). Tried as a module first, then by this add-on's own folder,
-- then by the folder this file was loaded from.
local U;
do
    local ok, mod = pcall(require, 'xifo_ui');
    local tried = {};
    if not (ok and type(mod) == 'table') then
        local base = (type(addon) == 'table' and type(addon.path) == 'string') and addon.path or '';
        if base ~= '' and not base:match('[/\\]$') then base = base .. '/'; end
        local here = (debug and debug.getinfo and (debug.getinfo(1, 'S').source or '') or ''):match('^@(.*[/\\])') or '';
        for _, dir in ipairs({ base, here }) do
            if not (ok and type(mod) == 'table') and not tried[dir] then
                tried[dir] = true;
                ok, mod = pcall(dofile, dir .. 'xifo_ui.lua');
            end
        end
    end
    if not (ok and type(mod) == 'table') then error('servermenu: xifo_ui.lua could not be loaded: ' .. tostring(mod)); end
    U = mod;
end

-- The item icons come from the game's own item bitmaps, the same source the equipment monitor uses.
-- Both modules are optional so the sheet still works as text if a future Ashita build moves them.
local ffi, d3d8;
do
    local ok, mod = pcall(require, 'ffi');
    if ok then ffi = mod; end
    local ok2, mod2 = pcall(require, 'd3d8');
    if ok2 then d3d8 = mod2; end
end

-- ---------------------------------------------------------------- constants
local ROLES = { 'auto', 'tank', 'damage', 'healer', 'support' };
local MODES = { 'balanced', 'aggressive', 'conserve' };
local JOBS  = { 'WAR', 'MNK', 'WHM', 'BLM', 'RDM', 'THF', 'PLD', 'DRK', 'BST', 'BRD', 'RNG', 'SAM', 'NIN', 'DRG', 'SMN', 'BLU', 'COR', 'PUP' };

-- the stat sheet: the server sends the switches as a mask (1 melee, 2 ranged, 4 ja, 8 magic), 15 = all on
local SWITCHES = { 'melee', 'ranged', 'ja', 'magic' };
local SW_BIT   = { melee = 1, ranged = 2, ja = 4, magic = 8 };
local SLOT_LABEL = { 'Main', 'Sub', 'Ranged', 'Ammo', 'Head', 'Body', 'Hands', 'Legs', 'Feet', 'Neck', 'Waist', 'Ear 1', 'Ear 2', 'Ring 1', 'Ring 2', 'Back' };
local SHEET_LEFT  = { 0, 2, 4, 6, 8, 9, 11, 13 };
local SHEET_RIGHT = { 1, 3, 5, 7, 10, 12, 14, 15 };
local ICON = 26;

-- The role colour behind the name, the same idea as Titan's recruit list and the squad panel.
local ROLE_COLORS =
{
    tank    = { 0.18, 0.38, 0.58, 1.00 },
    healer  = { 0.18, 0.44, 0.25, 1.00 },
    support = { 0.55, 0.42, 0.12, 1.00 },
    damage  = { 0.48, 0.19, 0.19, 1.00 },
    auto    = { 0.24, 0.24, 0.24, 1.00 },
};
local ROLE_NAME = { tank = 'TANK', healer = 'HEALER', support = 'SUPPORT', damage = 'DPS', auto = 'AUTO' };
local VITAL_COLORS =
{
    HP = { 0.22, 0.55, 0.28, 0.82 },
    MP = { 0.22, 0.38, 0.68, 0.82 },
    TP = { 0.68, 0.56, 0.16, 0.82 },
    EXP = { 0.62, 0.36, 0.70, 0.82 },
};

local function hasBit(mask, bit)
    return math.floor((tonumber(mask) or 0) / bit) % 2 == 1;
end
local TABS  = { 'Squad', 'Bots', 'Dualbox', 'Auto' };

-- (role clarity) what a squad mate's Role really does, from the server's squad.lua behaviorFilter / ROLE_KEEPS /
-- EMERGENCY_HP (tank 40, damage 30) and MODE_HEAL_SHIFT (+15 / -15, kept between 15 and 90). Text only: the server
-- decides. One table (ROLE_INFO) to keep this file's count of locals down.
local ROLE_HELP = {
    auto    = 'Auto: the job\'s default rules, nothing filtered.',
    tank    = 'Tank: keeps Provoke, Sentinel, Flash and other debuffs, its own buffs and other job abilities.\n'
        .. 'Cures only targets below 40% HP (Aggressive 55%, Conserve 25%). No status removal (-na, Erase), '
        .. 'no buffs on others, no nukes or ranged attacks.',
    damage  = 'Damage: keeps attacks, nukes, ranged attacks, debuffs, its own buffs and job abilities other than '
        .. 'tank ones.\nCures only targets below 30% HP (Aggressive 45%, Conserve 15%). No status removal (-na, Erase), '
        .. 'no buffs on others, no Provoke or Sentinel.',
    healer  = 'Healer: keeps cures, status removal and buffs for the party.\n'
        .. 'No debuffs (Flash, Dia, Paralyze...), nukes, ranged attacks or job abilities (Convert and Chakra stay).',
    support = 'Support: keeps buffs for the party, debuffs, status removal, normal cures and ranged attacks.\n'
        .. 'No nukes and no job abilities (Convert and Chakra stay).',
};
local MODE_HELP = {
    balanced   = 'Balanced: the normal pace, nothing changed.',
    aggressive = 'Aggressive: cures at 15% more HP (at most 90%), also on top of a Tank or Damage limit; '
        .. 'holds no MP back.',
    conserve   = 'Conserve: cures at 15% less HP (at least 15%) and keeps 40% MP before buffs, debuffs, nukes and '
        .. 'status removal.',
};
local ROLE_INFO = {
    FOOTER = 'The Squad Role changes only the mate\'s default job rules, from its next call (Apply now). '
        .. 'A Gambits Rule Set replaces those rules and is not filtered by the Role. '
        .. 'Not the same as the Gambits party roles (Tank / Melee / Mage / Ranged).',
    TIPS = {},
    -- the Dualbox tab's profile buttons are the second character's gambit profiles (followme), not a squad Role
    DUO = {
        auto    = 'the job\'s normal behaviour',
        tank    = 'Provoke, Flash, own buffs; heals only the badly hurt',
        damage  = 'attacks and nukes; heals only the badly hurt',
        healer  = 'cures, status removal, party buffs',
        support = 'buffs, weakening spells, cures',
    },
    -- jobs whose default rules heal or support others, and what a Tank / Damage Role takes from them: WHM cures, status
    -- removal and party buffs; RDM cures and buffs on you and the party; PLD its Cure
    CARE = { WHM = { cleanse = true, buffs = true }, RDM = { buffs = true }, PLD = {} },
    CAP = { tank = 40, damage = 30 },
    SHIFT = { aggressive = 15, conserve = -15 },
};
for role, text in pairs(ROLE_HELP) do ROLE_INFO.TIPS[role] = text .. '\n\n' .. ROLE_INFO.FOOTER; end

-- (role clarity) the small gold note on a mate's row: only when a Tank or Damage Role takes healing or support away
-- from a job (main or sub) whose default rules have it. A PLD tank without a WHM/RDM sub job is the usual set-up: no
-- note. It speaks only of the default job rules; (1.26n) it is left out while the Rules line shows a Rule Set running.
-- Returns the tooltip, the Role's name and the job it is about, or nil.
function ROLE_INFO.note(mate)
    local role = mate and mate.role;
    local cap = ROLE_INFO.CAP[role or ''];
    if cap == nil then return nil; end
    local main, sub = ROLE_INFO.CARE[mate.main or ''], ROLE_INFO.CARE[mate.sub or ''];
    if main == nil and sub == nil then return nil; end
    if role == 'tank' and mate.main == 'PLD' and sub == nil then return nil; end
    local limit = math.max(15, math.min(90, cap + (ROLE_INFO.SHIFT[mate.mode or ''] or 0)));
    local parts = { string.format('cures only below %d%% HP', limit) };
    if (main and main.cleanse) or (sub and sub.cleanse) then parts[#parts + 1] = 'no status removal'; end
    if (main and main.buffs) or (sub and sub.buffs) then parts[#parts + 1] = 'no buffs on party members'; end
    local job = main and mate.main or mate.sub;
    local roleName = role:sub(1, 1):upper() .. role:sub(2);
    return string.format('Default healing is heavily restricted: Role %s %s.\n'
        .. 'This is a valid choice for an offensive %s; Auto gives the job\'s normal healing.\n'
        .. 'It applies only to the default job rules: a Gambits Rule Set replaces them and is not restricted.',
        roleName, table.concat(parts, ', '), job), roleName, job;
end

-- (1.26n) the Rules line of a mate card: what the called mate really runs (the server's rs| line), what is chosen for
-- its next call, and whether Apply now is needed. Returns parts { { colour name, text }, ... } and the tooltip.
-- The server decides every state; nothing here guesses that a set runs.
ROLE_INFO.RS_STATES = { off = true, unknown = true, addon = true, set = true, job = true, fallback = true, pending = true };
ROLE_INFO.RS_WHY = {
    job    = 'The main job was changed since the call.',
    choice = 'Another Rule Set (or none) was chosen since the call.',
    edited = 'The running Rule Set was saved with changes since the call.',
    gone   = 'The running Rule Set is no longer saved: the next call uses the default job rules.',
    role   = 'The Role or Mode was changed since the call.',
};
ROLE_INFO.RS_FB = {
    [1] = 'the chosen Rule Set no longer exists or is not valid',
    [2] = 'the chosen Rule Set number now belongs to a different set',
    [3] = 'none of its rules can be used at this level and job',
    [4] = 'Squads has no job rules for this job: the trust\'s own rules run, and Rule Sets do not apply',
};
local X = { names = {}, gearCache = {} };   -- (1.63: moved up from below; 1.62 used X here before it existed)
-- (1.62) the server says stock1: a mate with no Rule Set of its own runs the Stock set of its job, and Role, Mode and the
-- action switches are gone (Gambits-only plan, phase 2)
function X.stockSets()
    return X.caps ~= nil and X.caps.stock1 == true;
end

function ROLE_INFO.rules(mate, rs, stale, calling)
    local stock = X.stockSets();
    local roleName = mate.role and (mate.role:sub(1, 1):upper() .. mate.role:sub(2)) or 'Auto';
    local function default(job)
        if stock then return 'Stock ' .. job .. ' set'; end
        return 'Default ' .. job .. ' job rules' .. ((mate.role and mate.role ~= 'auto') and (' (' .. roleName .. ')') or '');
    end
    local liveJob = (rs.job ~= nil and rs.job ~= '-' and rs.job ~= '') and rs.job or mate.main;
    local using;
    if rs.live > 0 then
        using = 'Gambits: ' .. ((rs.liveName ~= '?' and rs.liveName ~= '-') and rs.liveName or ('Rule Set ' .. rs.live .. ' (no longer saved)'));
    elseif rs.fb == 4 then
        using = liveJob .. ' trust\'s own rules';
    elseif stock and rs.liveName ~= nil and rs.liveName ~= '?' and rs.liveName ~= '-' then
        using = 'Gambits: ' .. rs.liveName; -- (the server names the Stock set it put in: "Stock Warrior")
    else
        using = default(liveJob);
    end
    local chosen, nextCall;
    if rs.sel > 0 and rs.selName ~= '?' and rs.selName ~= '-' then
        chosen = rs.selName; nextCall = 'Gambits: ' .. rs.selName;
    elseif rs.sel > 0 then
        chosen = 'Rule Set ' .. rs.sel .. ' (cannot be used)'; nextCall = default(mate.main);
    else
        chosen = 'None'; nextCall = default(mate.main);
    end
    local roleLine = 'Squad Role: ' .. roleName .. ((rs.state == 'set') and ' (not used while a Rule Set runs)'
        or ' (filters only the default job rules)');
    if stock then
        roleLine = 'No Rule Set of its own: the Stock set of its job runs (Gambits, SQUAD tab: Starter shows it).';
    end
    local function tip(status)
        return table.concat({ 'Currently using: ' .. using, 'Selected Rule Set: ' .. chosen, roleLine, status }, '\n');
    end
    if stale then
        return { { 'dim', 'Checking...' } }, 'A change was sent. Waiting for the server\'s answer before showing what this mate runs.';
    elseif rs.state == 'off' and calling then
        -- (1.29) being called: what it is expected to run, said as that. What it runs is shown once the server reports it.
        return { { 'dim', 'Next call: ' .. nextCall } },
            'Being called. Expected at this call: ' .. nextCall .. '\nSelected Rule Set: ' .. chosen .. '\n' .. roleLine
            .. '\nWhat it really runs is shown here once the server reports it.';
    elseif rs.state == 'off' then
        return { { 'dim', 'Not called.  Next call: ' .. nextCall } },
            'Selected Rule Set: ' .. chosen .. '\n' .. roleLine .. '\nNothing runs until the mate is called.';
    elseif rs.state == 'unknown' then
        return { { 'dim', 'Not reported' } }, 'This mate was called before the server could report its rules (or by an older call path). Apply now to see them.';
    elseif rs.state == 'addon' then
        return { { 'dim', 'Run by an add-on' } }, 'An installed add-on builds this mate\'s rules; Squads and Rule Sets do not.';
    elseif rs.state == 'set' then
        local parts = { { 'good', using } };
        if rs.dropped > 0 then
            -- (1.28) "skipped": the server's count of the set's rules that this mate cannot use at its level and job;
            -- they are not part of what runs (squad_rulesets.lua: dropped). Which ones: Check, in the Gambits editor.
            parts[#parts + 1] = { 'warn', string.format('  (%d rule%s skipped)', rs.dropped, rs.dropped == 1 and '' or 's') };
        end
        return parts, tip(rs.dropped > 0 and string.format('Active. %d rule%s of the set cannot be used at this level or job and %s skipped. Check, in the Gambits editor, shows which.',
            rs.dropped, rs.dropped == 1 and '' or 's', rs.dropped == 1 and 'is' or 'are') or 'Active: the selected Rule Set is running.');
    elseif rs.state == 'fallback' and rs.fb == 4 and rs.sel == 0 then
        return { { 'text', using } }, tip(ROLE_INFO.RS_FB[4] .. '.');
    elseif rs.state == 'fallback' then
        return { { 'warn', using }, { 'warn', '  Rule Set not used' } },
            tip('Fallback: ' .. (ROLE_INFO.RS_FB[rs.fb] or 'the chosen Rule Set could not be used') .. '.');
    elseif rs.state == 'pending' then
        return { { 'text', using }, { 'warn', '  Apply needed' } },
            tip((ROLE_INFO.RS_WHY[rs.why] or 'The settings changed since the call.') .. '\nNext call: ' .. nextCall .. '. Press Apply now.');
    end
    return { { 'text', using } }, tip(stock and 'The Stock set: no Rule Set of its own is selected for this job.'
        or 'Default job rules: no Rule Set is selected for this job.');
end

local LAYERS = {
    emergency_survival     = { 'Survival',    { 0.90, 0.45, 0.40, 1 } },
    raise                  = { 'Raise',       { 0.95, 0.85, 0.55, 1 } },
    emergency_healing      = { 'Healing',     { 0.45, 0.85, 0.55, 1 } },
    status_removal         = { 'Status',      { 0.55, 0.80, 0.80, 1 } },
    critical_job_mechanics = { 'Job tools',   { 0.85, 0.65, 0.40, 1 } },
    job_specific_actions   = { 'Job attacks', { 0.85, 0.65, 0.40, 1 } },
    weapon_skill           = { 'Weapon skill',{ 0.90, 0.75, 0.45, 1 } },
    buff_maintenance       = { 'Buffs',       { 0.55, 0.70, 0.95, 1 } },
    debuffs                = { 'Debuffs',     { 0.75, 0.60, 0.95, 1 } },
    offensive_magic        = { 'Nukes',       { 0.95, 0.55, 0.75, 1 } },
};
local TARGETS = { self = 'self', enemy = 'enemy', lowest = 'lowest HP ally', ally = 'party', dead = 'KO\'d ally', status = 'afflicted ally', mp = 'low-MP ally' };

-- the look (1.27): the colours of the theme in use, filled by X.applyTheme from xifo_ui (U.menu). The Squad theme is
-- this menu's look as it always was, value for value; Classic and Crimson fill the same roles from their palettes.
-- Names: gold text dim good bad warn hp mp on onHi sel selHi panel line faint busy go goHi goText.
local C = {};
-- (1.27) one table for what 1.27 adds, to keep this file's count of locals down
-- (1.63) X is declared above ROLE_INFO.rules now (1.62 used it before this line, so the add-on did not load)
function X.applyTheme(name)
    local m = U.menu(name);
    for k, v in pairs(m.c) do C[k] = v; end
    X.menu, X.themeName = m, m.name;
    return m.name;
end
X.applyTheme('squad');   -- (until the settings are read at load)

-- ---------------------------------------------------------------- state
local S = {
    open = { false }, tab = 'Squad',
    -- squad
    mates = {}, incoming = nil, waitUntil = 0, hideUntil = 0, lastAsk = -1000, lastSend = -1000, queue = {}, pendingApply = false, more = {},
    actionsOpen = { false }, actionsFresh = false,
    sheetOpen = { false }, sheetFresh = false, profile = nil, profileIncoming = nil, sheetSlot = nil, sheetWaitUntil = 0, lastSheetAsk = -1000,
    -- dualbox
    duoHold = false, duo = nil, duoRead = -1000, duoSeq = 0, duoPending = nil, duoSentSeq = nil, duoSentAt = -1000, duoGambits = false,
    -- gambits
    sheet = nil, sheetText = nil, sheetPath = nil, sheetRead = -1000, sheetHoldUntil = 0, rowOverride = {}, sheetError = nil,
    -- diagnostics
    spell = { 'Dia' },
    -- the button
    cfg = { button_x = '18', button_y = '240', button_locked = 'false', button_hidden = 'false', button_wide = 'false', tab = 'Squad', spell = 'Dia', scale = '1',
            button_opacity = '100', menu_opacity = '100',     -- (1.26g, K-Andy) percent; /menu opacity
            -- (1.34) the launcher's Gambits half (Options > Show Gambits shortcut), and the compact Camp bar of 1.33 (which
            -- had no default here, so it was saved but not read back after a reload: only keys listed here are read)
            launcher_gambits = 'true', camp_compact = 'false',
            launcher_trove = 'true',   -- (1.82b) the launcher's Trove half (Options > Show Trove shortcut), shown while XITrove is loaded
            -- (2026-12-18, Discord Quaiton: "i disabled the new pictures and after restart, they appeared again") the bar's
            -- right-click choice Names only / Pictures over the names had no default here, so it was saved but never read back
            launcher_icons = 'true',
            mates_page = '6',       -- (1.75) mates on a page of the Squad tab: 5, 6 or all
            own_colors = 'false',   -- (1.66) "This window only": the menu keeps its own theme (not "..._theme": a test reads the file for "theme=")
            theme = '' },   -- (1.27) classic | squad | crimson; '' = not decided yet (see the load event)
    cfgDirty = false, cfgSavedAt = -1000, buttonPos = nil, dragging = false, dragFrom = nil, dragMoved = false,
    -- (1.94) keys an add-on part adds to cfg (squadally: raidbar*, ally_advanced), each with the cap word it belongs to.
    -- Such a key is written only once the server has sent that word, or when the file had it already (a player who
    -- used alliances and then switched them off keeps the Raid bar's place). A player who never sees alliances keeps
    -- the release's settings file.
    cfgCapKeys = {}, cfgHad = {},
};

local function now()
    if ashita and ashita.time and type(ashita.time.get_tick64) == 'function' then
        local ok, n = pcall(ashita.time.get_tick64);
        if ok and type(n) == 'number' then return n / 1000; end
    end
    return os.clock();
end

local function say(text) print('[servermenu] ' .. tostring(text)); end

local function strip(message)
    local text = tostring(message or ''):gsub('%z', ''):gsub('[\30\31].', ''):gsub('^%s+', ''):gsub('%s+$', '');
    return text;
end

local function installPath()
    local ok, base = pcall(function() return AshitaCore:GetInstallPath(); end);
    if ok and type(base) == 'string' then
        if not base:match('[/\\]$') then base = base .. '/'; end
        return base;
    end
    return nil;
end

local function mkdir(dir)
    if ashita and ashita.fs and ashita.fs.create_directory then pcall(ashita.fs.create_directory, dir); end
end

-- ---------------------------------------------------------------- settings
local function cfgPath()
    local base = installPath();
    return base and (base .. 'config/addons/servermenu/'), base and (base .. 'config/addons/servermenu/settings.cfg');
end

local function loadCfg()
    local _, path = cfgPath();
    local f = path and io.open(path, 'r');
    if not f then return false, false; end
    local hadWide = false;
    for line in f:lines() do
        local k, v = line:match('^%s*([%w_]+)%s*=%s*(.-)%s*$');
        if k then
            if k == 'button_wide' then hadWide = true; end
            if S.cfg[k] ~= nil then S.cfg[k] = v; S.cfgHad[k] = true; end
        end
    end
    f:close();
    return hadWide, true;
end

local function saveCfg()
    local dir, path = cfgPath();
    if not path then return; end
    mkdir(dir);
    local f = io.open(path, 'w');
    if not f then return; end
    local keys = {};
    for k in pairs(S.cfg) do
        local cap = S.cfgCapKeys[k];
        if cap == nil or S.cfgHad[k] or (X.caps ~= nil and X.caps[cap] == true) then keys[#keys + 1] = k; end
    end
    table.sort(keys);
    for _, k in ipairs(keys) do f:write(k .. '=' .. tostring(S.cfg[k]) .. '\n'); end
    f:close();
    S.cfgDirty, S.cfgSavedAt = false, now();
end

local function setCfg(key, value)
    value = tostring(value);
    if S.cfg[key] ~= value then S.cfg[key] = value; S.cfgDirty = true; end
end

-- ---------------------------------------------------------------- the squad: chat commands, one at a time
local function chatManager()
    local ok, chat = pcall(function() return AshitaCore:GetChatManager(); end);
    if ok then return chat; end
    return nil;
end

local function typing(chat)
    local ok, open = pcall(function() return chat:IsInputOpen(); end);
    return ok and (open == true or (type(open) == 'number' and open ~= 0));
end

-- who: (1.26c) the character a command is meant for; it is dropped if someone else is logged in when it is due
-- key: (1.82b, plans1) a plan edit that may still wait in the queue (squadplan.lua: "member:<Name>", "default:<n>" ...). A new
-- edit with the same key takes the waiting one's place in the queue (squadplan merged the fields into it). Only the new
-- menu passes a key, and only with the server's plans1 word: every other command queues as before.
-- (1.83a, plans1) a command queued for now in the frame of a click (a button, a tab, a pick in a list: X.clicked) is the player's
-- and goes before everything the menu asks by itself (pump); S.clickSeq keeps the clicks in the order they were made. Without
-- plans1 nothing is marked and the queue is the release's.
function X.clicked() S.clickFrame = S.frameNo; end
local function enqueue(command, delay, who, key)
    local click = nil;
    -- (an ask the click queues after its command stays an ask: it goes after the clicks, as before; the Profile's sheet is what
    -- its click is for, so it is a click)
    if X.caps ~= nil and X.caps.plans1 == true and (delay or 0) <= 0 and S.clickFrame ~= nil and S.clickFrame == S.frameNo
        and not (X.isRefresh and X.isRefresh(command) and command:find('^/say !squad sheet') == nil) then
        S.clickSeq = (S.clickSeq or 0) + 1;
        click = S.clickSeq;
    end
    if key ~= nil and X.caps ~= nil and X.caps.plans1 == true then
        for _, item in ipairs(S.queue) do
            if item.key == key then item.command = command; item.click = item.click or click; return; end
        end
    end
    S.queue[#S.queue + 1] = { at = now() + (delay or 0), command = command, who = who, key = key, click = click };
    ROLE_INFO.rsCommand(command, now() + (delay or 0));
end

-- (1.51, Discord performance thread) while an answer is still on its way, the menu does not ask by itself again: with a
-- slow line the asks piled up and the answers with them. An answer that never ends counts as lost after ANSWER_WAIT
-- seconds. A click (Refresh, a change) still asks at once.
X.ANSWER_WAIT = 20;
function X.answerIn(askedAt, t)
    return askedAt == nil or t - askedAt > X.ANSWER_WAIT;
end

-- (1.78) the server's short answers (panel_feed.lua, next to this file): only the lines that changed, read here as the
-- whole answer they stand for. Without that file the menu asks for everything, as before.
do
    local ok, feed = pcall(require, 'panel_feed');
    if not (ok and type(feed) == 'table') then
        local here = (debug and debug.getinfo and (debug.getinfo(1, 'S').source or '') or ''):match('^@(.*[/\\])') or '';
        ok, feed = pcall(dofile, here .. 'panel_feed.lua');
    end
    if ok and type(feed) == 'table' then X.feed = feed.new(); end
end

-- (1.80) the Gear view's draft (gear_draft.lua, next to this file): a click on a piece is kept there and shown at once,
-- Save sends everything together. Without that file a click sends its own command, as before.
do
    local ok, lib = pcall(require, 'gear_draft');
    if not (ok and type(lib) == 'table') then
        local here = (debug and debug.getinfo and (debug.getinfo(1, 'S').source or '') or ''):match('^@(.*[/\\])') or '';
        ok, lib = pcall(dofile, here .. 'gear_draft.lua');
    end
    if ok and type(lib) == 'table' then X.gd, X.draft = lib, lib.new(); end
end

-- (1.83a) the collection of an answer, emptied for the next one
function X.panelReset()
    S.incoming = nil;
    S.incomingRs = nil;
    S.incomingCaps = nil;   -- (1.52) cap and cap2 lines add up within one answer
    S.incomingPage, S.incomingPresets = nil, nil;   -- (1.75)
end
-- (1.83a, plans1, F2: "the window briefly reverted to a simpler view that showed no squad mates") With the server's short answers
-- (paneldiff) every answer starts with full| or ends with dend|, so the collection is emptied there (X.panelLine), not when an ask
-- is queued: an ask queued while an answer was coming in (a click's ask, or another add-on's answer, which every add-on reads)
-- emptied that answer halfway, and its end then took in no squadmates and no cap words: without plans1 the release's Squad tab
-- was drawn, empty, until the next answer.
function X.panelCollects()
    if X.trusts('paneldiff') and X.feed ~= nil then return true; end
    return X.caps ~= nil and X.caps.plans1 == true and X.caps.paneldiff == true and X.feed ~= nil;
end
-- (first open, plans1) What this character's server said in the last session (plans1, paneldiff, panelpage, chan), kept in a small
-- file per character and server (config/addons/servermenu/serverwords_<Name>_<server id>.txt; written only with plans1, removed
-- when an answer lacks it; the release's settings file is not touched). It is a hint, not a fact: until this session's server
-- has answered, only ONE line uses it, the probe: the squad ask, sent as the addon packet with the short-answer words
-- (!squad panel all k0 p1). Every other "!" line waits in the queue meanwhile (nothing goes as a packet the server may not
-- take). The probe's answer (chan, then the whole list) turns the packet on for the queue; an answer without plans1 is the
-- release's whole list and the words are forgotten. No answer in X.TRUST_WAIT seconds: the hint is dropped for this session,
-- the release's first ask is typed, and what waited goes typed after it.
X.TRUST_WAIT = 4;
X.PROBE_STALL = 15;   -- s without a further line of a probe's answer that has started: lost
function X.wordsFile()
    local base = installPath();
    if not base then return nil; end
    local ok, name, id = pcall(function()
        local party = AshitaCore:GetMemoryManager():GetParty();
        return party:GetMemberName(0), party:GetMemberServerId(0);
    end);
    name = ok and tostring(name or ''):gsub('[^%w_]', '_') or '';
    if name == '' or not ok or tonumber(id) == nil or tonumber(id) == 0 then return nil; end
    return base .. 'config/addons/servermenu/', string.format('serverwords_%s_%d.txt', name, tonumber(id));
end
function X.serverWords()
    local dir, file = X.wordsFile();
    if not file then return ''; end
    if S.wordsFor ~= file then
        S.wordsFor, S.words = file, '';
        local f = io.open(dir .. file, 'r');
        if f then S.words = tostring(f:read('*l') or ''); f:close(); end
    end
    return S.words;
end
function X.trusts(word)
    if X.caps ~= nil or S.trustOff then return false; end
    -- (the hint is only ever used by the probe, which needs the channel: without chan in it nothing is trusted, the first ask is
    -- the release's)
    local words = ',' .. X.serverWords() .. ',';
    return words:find(',chan,', 1, true) ~= nil and words:find(',' .. word .. ',', 1, true) ~= nil;
end
-- the probe went out and no answer has come yet: no other "!" line leaves meanwhile
function X.probing()
    return S.probeAt ~= nil and X.caps == nil and not S.trustOff;
end
-- the words for the next session, from the answer just taken in (with plans1; without it the file goes)
function X.keepServerWords()
    local dir, file = X.wordsFile();
    if not file then return; end
    local words = '';
    if X.caps and X.caps.plans1 then
        local list = { 'plans1' };
        for _, w in ipairs({ 'paneldiff', 'panelpage' }) do if X.caps[w] then list[#list + 1] = w; end end
        if S.channel then list[#list + 1] = 'chan'; end
        words = table.concat(list, ',');
    end
    if S.wordsFor == file and S.words == words then return; end
    S.wordsFor, S.words = file, words;
    if words == '' then os.remove(dir .. file); return; end
    mkdir(dir);
    local f = io.open(dir .. file, 'w');
    if f then f:write(words, '\n'); f:close(); end
end
-- (first open, plans1) one squad ask in the queue at a time: a new one moves the one waiting forward instead of adding a second
-- answer of about a hundred and fifty lines (the login ask, the open, a click's follow-up)
function X.panelQueued(delay)
    if not ((X.caps and X.caps.plans1) or X.trusts('plans1')) then return false; end
    for _, item in ipairs(S.queue) do
        if item.command == '/say !squad panel' then
            item.at = math.min(item.at, now() + (delay or 0));
            return true;
        end
    end
    return false;
end
local function ask(delay)
    local queued = X.panelQueued(delay);
    if not queued then enqueue('/say !squad panel', delay or 0); end
    S.waitUntil = now() + (delay or 0) + 5;
    S.lastAsk = now();
    S.panelAskedAt = now() + (delay or 0);
    if not X.panelCollects() then X.panelReset(); end
end

-- (1.26n) the Rules line: what a called mate really runs, from the server's rs| line (squad_rulesets.lua R.panelLine).
-- A change this menu (or Gambits, through chat) sends makes that mate's line "Checking..." until an answer to a
-- !squad panel sent AFTER the change has come in, so an old answer never shows a set as running. slot nil = all mates.
-- (1.26n, responsiveness) After a change the menu asks again at +2, +7 and +11 s (RS_BURST: the server calls a mate
-- back 4 s after Apply, 1.5 s more per further mate), at most those three, and stops early once the answer shows the
-- change settled. A newer change replaces the plan. The normal 15 s refresh is unchanged.
ROLE_INFO.RS_BURST = { 2, 7, 11 };
ROLE_INFO.RS_TIMEOUT = 3;    -- s: an ask without an answer by then no longer holds back the next one (M2)
ROLE_INFO.RS_LOST = 10;      -- s: an ask without an answer by then is lost for good (the server answers in well under 1 s)
ROLE_INFO.RS_CHAT = { ['/say'] = true, ['/s'] = true, ['/party'] = true, ['/p'] = true, ['/linkshell'] = true, ['/l'] = true,
    ['/linkshell2'] = true, ['/l2'] = true, ['/tell'] = true, ['/t'] = true, ['/shout'] = true, ['/sh'] = true, ['/yell'] = true };
function ROLE_INFO.rsTouch(slot, at, verb)
    at = at or now();
    S.rsChangedAt = S.rsChangedAt or {};
    local key = slot or 'all';
    S.rsChangedAt[key] = math.max(S.rsChangedAt[key] or -1, at);
    -- the refresh plan for this change (an older plan is dropped), and which mates were out when it was made
    local out = {};
    for _, m in ipairs(S.mates or {}) do if m.out then out[m.slot] = true; end end
    local due = {};
    for _, d in ipairs(ROLE_INFO.RS_BURST) do due[#due + 1] = at + d; end
    S.rsBurst = { due = due, slot = slot, verb = verb, from = at, out = out };
    -- (1.27) when a mate (or the squad: 'all') was last sent for: a mate that is away right after that is being called
    -- again, not "not called", and what was waiting for its next call has been applied once it is back
    if verb == 'call' or verb == 'reapply' then
        X.recallAt = X.recallAt or {};
        X.recallVerb = X.recallVerb or {};   -- (1.29) a call the server refuses leaves a call timer; an Apply does not
        if slot then
            X.recallAt[slot], X.recallVerb[slot] = at, verb;
        else
            -- "call all" sends for everyone; Apply now (reapply) only for the mates that are out
            -- (1.75) with more mates than a party holds, "call all" brings only the first ones in your order
            local come = X.comeWithAll();
            for _, m in ipairs(S.mates or {}) do
                if (verb == 'call' and (m.out or come[m.slot])) or (verb ~= 'call' and m.out) then X.recallAt[m.slot], X.recallVerb[m.slot] = at, verb; end
            end
        end
    end
end

-- (1.27) the theme in use: the character's shared choice when one was made (in this menu or in Gambits), else this
-- menu's own setting. Looked at once a second while one of the menu's windows is shown, every five seconds otherwise
-- (the Squads button is always there), and at once when another character logs in. It only reads.
function X.syncTheme(t, force)
    if X.follow == nil then return; end
    local visible = S.open[1] or S.sheetOpen[1] or S.actionsOpen[1];
    if not force and t - (X.themeAt or -1000) < (visible and 1 or 5) then return; end
    X.themeAt = t;
    local shared = X.follow:poll(t, true);
    -- (1.66, owner S3) "This window only": the menu keeps its own saved theme whatever the character's shared choice is
    local own = U.valid(S.cfg.theme) and S.cfg.theme or U.DEFAULT;
    local want = (not X.ownTheme() and shared) or own;
    if want ~= X.themeName then X.applyTheme(want); end
end

-- (1.27) changes that wait for a mate's next call and that the server does not report itself (gear, sub job, range,
-- weapon skill, wait, blue magic; with an older server also Role, Mode and main job): [slot] = { at, gear }
function X.pendMate(slot, gear)
    X.pend = X.pend or {};
    local was = X.pend[slot];
    X.pend[slot] = { at = now(), gear = gear == true or (was ~= nil and was.gear == true) };
end
function X.recalledAt(slot)
    return (X.recallAt or {})[slot] or -1000;
end
-- a mate that is away within 12 s of being sent for (the server calls back 4 s after Apply, 1.5 s more per further mate)
function X.recalling(mate)
    return mate ~= nil and not mate.out and now() - X.recalledAt(mate.slot) < 12;
end
-- once per fresh mate list: a change waits only while its mate is out and has not been called again since
function X.settlePending()
    for slot, p in pairs(X.pend or {}) do
        local mate = nil;
        for _, m in ipairs(S.mates or {}) do if m.slot == slot then mate = m; end end
        local recalled = X.recalledAt(slot);
        if mate == nil or (not mate.out and not X.recalling(mate))
            or (mate.out and recalled > p.at and (S.rsAnswerFor or -1) > recalled + 4) then
            X.pend[slot] = nil;
        end
    end
end
-- does this mate have something that only its next call applies? (it must be out: an away mate gets it when called)
function X.pending(mate)
    if mate == nil or not mate.out then return false; end
    if X.pend and X.pend[mate.slot] then return true; end
    local rs = S.rs and S.rs[mate.slot];
    return rs ~= nil and rs.state == 'pending' and not ROLE_INFO.rsStale(mate.slot);
end
-- the squad commands that change what a mate runs or will run: from this menu (enqueue) or typed / sent by Gambits
ROLE_INFO.RS_VERBS = { call = true, dismiss = true, reapply = true, ruleset = true, job = true, sub = true, role = true, mode = true };
-- (1.75) !squad preset call changes who is out and their jobs; its other forms change nothing a mate runs
function ROLE_INFO.rsCommand(command, at)
    local verb, rest = tostring(command or ''):lower():match('^/say%s+!squad%s+(%a+)%s*(%S*)');
    if verb and (ROLE_INFO.RS_VERBS[verb] or (verb == 'preset' and rest == 'call')) then
        ROLE_INFO.rsTouch(tonumber(rest), at, verb);
        return true;
    end
    return false;
end
function ROLE_INFO.rsStale(slot)
    local at = S.rsChangedAt or {};
    local changed = math.max(at.all or -1, (slot and at[slot]) or -1);
    return changed >= 0 and changed >= (S.rsAnswerFor or -2);
end
-- every !squad panel sent (by this menu, or typed / sent by another add-on), oldest first (M2). An answer is credited
-- to the OLDEST ask that could still be answered, lost ones included until RS_LOST: the server answers in order, so
-- this never credits an answer to an ask newer than the one it answers. A lost ask can only make the Rules line wait
-- one more answer, never show a change as confirmed too early.
function ROLE_INFO.rsSent(t)
    S.rsAsks = S.rsAsks or {};
    while #S.rsAsks > 0 and t - S.rsAsks[1] > ROLE_INFO.RS_LOST do table.remove(S.rsAsks, 1); end
    S.rsAsks[#S.rsAsks + 1] = t;
end
function ROLE_INFO.rsAnswered()
    local asks, t = S.rsAsks or {}, now();
    while #asks > 0 and t - asks[1] > ROLE_INFO.RS_LOST do table.remove(asks, 1); end
    if #asks > 0 then S.rsAnswerFor = table.remove(asks, 1); end   -- (no ask on record: an answer nobody here asked for proves nothing new)
end
-- an ask still waiting for its answer (sent less than RS_TIMEOUT ago), or one in the queue
function ROLE_INFO.rsAskWaiting(t)
    for _, item in ipairs(S.queue) do if item.command:find('^/say !squad panel') then return true; end end
    local asks = S.rsAsks or {};
    return #asks > 0 and t - asks[#asks] < ROLE_INFO.RS_TIMEOUT;
end
-- the change the plan is for has settled in a fresh answer: a call or reapply once the mates are back, a dismiss once
-- the mate is away, anything else at the first fresh answer
function ROLE_INFO.rsSettled(b)
    if S.rs == nil then return true; end   -- (an older server: nothing to wait for)
    if b.verb == 'preset' then return false; end   -- (1.75: mates go, change and come over several seconds: all three asks)
    local function state(slot) return S.rs[slot] and S.rs[slot].state; end
    if b.verb == 'call' or b.verb == 'reapply' then
        local slots = b.slot and { [b.slot] = true } or b.out;
        -- (nobody known to be out when it was sent, e.g. from an answer taken during an earlier re-call: all three asks)
        if next(slots) == nil then return false; end
        for slot in pairs(slots) do
            local st = state(slot);
            if st == nil or st == 'off' or st == 'unknown' then return false; end
        end
    elseif b.verb == 'dismiss' then
        for _, m in ipairs(S.mates or {}) do if (b.slot == nil or m.slot == b.slot) and m.out then return false; end end
    end
    return true;
end
-- once per frame: the next planned ask when it is due, the Squad tab is shown, no ask is waiting and no answer is
-- coming in (an ask resets the half-read answer)
function ROLE_INFO.rsBurstTick(t)
    local b = S.rsBurst;
    if b == nil then return; end
    if not (S.open[1] and S.tab == 'Squad') then S.rsBurst = nil; return; end
    if S.rsAnswerFor and S.rsAnswerFor > b.from and ROLE_INFO.rsSettled(b) then S.rsBurst = nil; return; end
    if b.due[1] == nil then S.rsBurst = nil; return; end
    if t < b.due[1] or S.incoming ~= nil or S.incomingRs ~= nil then return; end
    table.remove(b.due, 1);
    if not ROLE_INFO.rsAskWaiting(t) then ask(); end
end
-- (M1) a chat line another add-on (or you) sent: the menu waits SAY_GAP after it before typing its own next line, or
-- the game may drop one of the two. Lines this menu sent itself are recognised and not counted.
function ROLE_INFO.rsOwnSay(command, t)
    S.ownSays = S.ownSays or {};
    S.ownSays[#S.ownSays + 1] = { text = command, at = t };
end
function ROLE_INFO.rsSeenSay(command, t)
    local own = S.ownSays or {};
    for i = #own, 1, -1 do
        if t - own[i].at > 5 then table.remove(own, i);
        elseif own[i].text == command then table.remove(own, i); return false; end
    end
    S.otherSayAt = t;
    return true;
end

-- Actions buttons: what you asked for (S.want[slot] = 'on' or 'off') is checked against what the server reports in every new mate list.
-- A command the game dropped is simply sent again (up to 4 tries per mate); a mate that matches is forgotten.
local function reconcileActions()
    if not S.want then return; end
    S.tries = S.tries or {};
    for _, mate in ipairs(S.mates or {}) do
        local w = S.want[mate.slot];
        if w and mate.switches ~= nil then
            local isOff = mate.switches == 0;
            if (w == 'off') == isOff then
                S.want[mate.slot] = nil; S.tries[mate.slot] = nil;
            elseif (S.tries[mate.slot] or 0) < 4 then
                S.tries[mate.slot] = (S.tries[mate.slot] or 0) + 1;
                enqueue(string.format('/say !squad sw %d all %s', mate.slot, w), 0);
                if w == 'on' and mate.out then
                    enqueue('/say !squad dismiss ' .. mate.slot, 2.5);
                    enqueue('/say !squad call ' .. mate.slot, 9);
                end
                S.actKick = now() + 2.5;
                ask(4);
            else
                S.want[mate.slot] = nil; S.tries[mate.slot] = nil;   -- gave up: the card shows the real state
            end
        end
    end
end

local function actionsWatchdog(t)
    if S.want and next(S.want) ~= nil and S.wantAt and t - S.wantAt > 40 then S.want = {}; S.tries = {}; end
end

-- (1.26h) the menu's own refreshes (the mate list, a mate's sheet, the Actions check): nobody waits for these
local function isRefresh(command)
    return command:find('^/say !squad panel') ~= nil or command:find('^/say !squad sheet') ~= nil or command == '/say !actions'
        or command:find('^/say !squad plan ui') ~= nil   -- (1.82) the plan's own asks (1.82b: ui, ui members, ui orders, ui plans)
        or command:find('^/say !bots friends panel') ~= nil   -- (1.82b, friends1) the Friends tab's own ask
        or command == '/say !recruit panel'   -- (1.69) the Recruits list's own ask
        or command:find('^/say !recruit merits ') ~= nil;   -- (1.70) a recruit's merits page
end
X.isRefresh = isRefresh;   -- (1.83a: enqueue, above, asks it)

-- The addon channel packet (id 0x1F0): [id][size][sync 2][version 1][reserved 3][text ... NUL][pad to 4]. The size byte is the dword count times two
-- plus the ninth bit of the id; the client fills the sync bytes. Only used when the server said chan|1.
local CHANNEL_ID, CHANNEL_MAX = 0x1F0, 120;
local function channelBytes(text)
    text = tostring(text or ''):gsub('%c', ' ');
    if #text > CHANNEL_MAX then text = text:sub(1, CHANNEL_MAX); end
    local size = math.ceil((8 + #text + 1) / 4) * 4;
    local b = {};
    for i = 1, size do b[i] = 0; end
    b[1], b[2] = CHANNEL_ID % 256, (math.floor(CHANNEL_ID / 256) % 2) + (size / 4) * 2;
    b[5] = 1;
    for i = 1, #text do b[8 + i] = text:byte(i); end
    return b;
end
local function channelSend(text)
    local bytes = channelBytes(text);
    if bytes[9] == 0 then return false; end   -- (nothing to say)
    local okM, pm = pcall(function() return AshitaCore:GetPacketManager(); end);
    if not okM or pm == nil then return false; end
    if pcall(pm.AddOutgoingPacket, pm, CHANNEL_ID, bytes) then return true; end
    return pcall(pm.AddOutgoingPacket, pm, CHANNEL_ID, #bytes, bytes) == true;
end

local SAY_GAP = 2.2;   -- seconds the game needs between two chat lines, or it drops the second and shows it as ">> /say ..."

local function pump(t)
    actionsWatchdog(t);
    X.pctFlush(t);   -- (1.82) a percentage that has settled goes into the queue (also with the menu closed)
    if t - S.lastSend < 0.6 then return; end
    -- Actions clicks: one `!actions` check after the last click settles (the server also checks every 2 s on its own)
    if S.actKick and t >= S.actKick then
        local pending = false;
        for _, item in ipairs(S.queue) do if item.command:find('^/say !squad sw') then pending = true; break; end end
        if not pending then
            S.actKick = nil;
            S.queue[#S.queue + 1] = { at = t, command = '/say !actions' };
        end
    end
    -- the first command that is due; a click goes before any of the menu's own refreshes
    -- (1.83a, plans1) a command the player clicked (X.clicked) goes first of all, the oldest click first
    -- (first open) the probe without an answer: the hint is dropped, the release's first ask is typed, the rest follows. "No
    -- answer" is no line of it in X.TRUST_WAIT seconds; an answer that has started is waited for until it ends, unless no
    -- further line comes for X.PROBE_STALL seconds (a slow line brings a long answer over several seconds)
    if X.probing() and ((S.probeLineAt == nil and t - S.probeAt > X.TRUST_WAIT)
                        or (S.probeLineAt ~= nil and t - S.probeLineAt > X.PROBE_STALL)) then
        S.probeAt, S.probeLineAt, S.trustOff, S.channel = nil, nil, true, false;
        if X.feed then X.feed:drop(); end
        X.panelReset();
        -- (click 0: before every click that waited; the squad is what the probe was for)
        table.insert(S.queue, 1, { at = t, command = '/say !squad panel', click = 0 });
        S.panelAskedAt, S.waitUntil = t, t + 5;
    end
    local holding = X.probing();
    local pick, refresh, clicked = nil, nil, nil;
    for i, item in ipairs(S.queue) do
        if item.at <= t and not (holding and item.command:find('^/say !') ~= nil) then
            if item.click and (clicked == nil or item.click < S.queue[clicked].click) then clicked = i; end
            if not pick and not isRefresh(item.command) then pick = i; end
            if not pick then refresh = refresh or i; end
        end
    end
    pick = clicked or pick or refresh;
    if not pick then return; end
    -- Call all uses the saved order. Send an earlier edit first, even during its 0.8 s delay
    -- or when a click takes priority. Both commands still go through the normal send limits.
    if S.queue[pick].command == '/say !squad call all' then
        for i = 1, pick - 1 do
            if S.queue[i].command:find('^/say !squad order ') then
                pick = i;
                break;
            end
        end
    end
    -- (1.26h, Dugahst: "all the buttons randomly do it": the click showed up as ">> /say !squad camp start" and nothing
    -- happened) The game drops a chat line that follows another too closely, whatever the first one was. A click used
    -- to wait only after another click, so one that came right after a refresh of the menu was lost. Now every line
    -- the menu says waits its turn after the last one it said, refreshes included.
    -- (1.83) a /p line of the Raid bar is a chat line too: it waits as a /say line does
    local chatLine = S.queue[pick].command:find('^/say ') ~= nil or S.queue[pick].command:find('^/p ') ~= nil;
    -- (1.83a, plans1) a "!" line that goes as the addon channel packet is not a chat line: the game's own wait between two chat
    -- lines is not for it (the server takes the packet as it comes, packets/c2s/0x1f0_addon_channel.cpp), so it waits only the
    -- 0.6 s between any two sends above, and it does not make the next typed line wait
    local packet = X.caps ~= nil and X.caps.plans1 == true and S.channel and S.queue[pick].command:find('^/say !') ~= nil;
    -- (first open) the probe: the squad ask, as the packet, once, on the last session's words
    local probe = not packet and not S.channel and S.probeAt == nil and X.trusts('chan') and S.queue[pick].command == '/say !squad panel';
    packet = packet or probe;
    if chatLine and not packet and t - (S.lastSay or -1000) < SAY_GAP then return; end
    -- (1.26n, M1) the same wait after a chat line another add-on or you sent (Gambits' !gsq / !squad lines), but only for
    -- a line this menu will TYPE: one that goes as the addon channel packet is not a chat line and need not wait
    local typed = chatLine and not (S.channel and S.queue[pick].command:find('^/say !'));
    if typed and t - (S.otherSayAt or -1000) < SAY_GAP then return; end
    local chat = chatManager();
    if chat == nil or typing(chat) then return; end
    local first = table.remove(S.queue, pick);
    -- (1.83c, plans1) a line that is made as it leaves (a row of a plan's list named by its number then, an order's echo):
    -- onLeave(item) -> the line to send, nil to send it as it is, false to drop it
    if first.onLeave then
        local fn = first.onLeave;
        first.onLeave = nil;
        local okL, made = pcall(fn, first);
        if okL and made == false then return; end
        if okL and type(made) == 'string' then first.command = made; end
    end
    first.command = X.panelCommand(first.command);   -- (1.75) the page that is shown now, not when it was queued
    if first.command:find('^/say !squad panel') then ROLE_INFO.rsSent(t); end
    if first.who then   -- (1.26c) meant for one character: not for whoever is logged in now, if that is someone else
        local ok, name = pcall(function() return AshitaCore:GetMemoryManager():GetParty():GetMemberName(0); end);
        name = (ok and tostring(name or '') or ''):match('^%s*(.-)%s*$') or '';
        if (name:gsub('[^%w_]', '_')) ~= first.who then return; end
    end
    S.lastSend = t;
    if (first.command:find('^/say ') or first.command:find('^/p ')) and not packet then S.lastSay = t; end
    -- the game drops chat lines sent close together: every Squads action (call, dismiss, switches, options) goes out 2.2 seconds after the one before, however fast you click
    -- (1.26h: that wait is SAY_GAP above, and it counts from any line the menu said)
    S.hideUntil = t + 6;   -- (1.25: was 2.5 s; a busy server answers later than that)
    -- (1.26c) every /autobox line this menu sends is counted, so the command event can tell ours from the player's
    -- even when the game runs a queued command later than the next one is sent
    if first.command:find('^/autobox ') then
        S.ownAutobox = S.ownAutobox or {};
        S.ownAutobox[#S.ownAutobox + 1] = { text = first.command, at = t };
    end
    -- the server handles the addon channel packet: a "!" line goes out as that packet, so it is not typed, not echoed, not a chat line
    if (S.channel or probe) and first.command:find('^/say !') and channelSend(first.command:sub(6)) then
        if probe then S.probeAt = t; end
        return;
    end
    -- (first open) the probe could not go as a packet: no hint for this session, the release's ask, typed
    if probe then
        S.trustOff = true;
        if X.feed then X.feed:drop(); end
        table.insert(S.queue, 1, { at = t, command = '/say !squad panel' });
        return;
    end
    -- (1.83a, plans1) a line that was to go as the packet and could not: it waits its turn as a typed chat line (put back at the
    -- front; the menu types from now on until the server says chan again)
    if packet then
        S.channel = false;
        table.insert(S.queue, 1, first);
        return;
    end
    if first.command:find('^/say ') then ROLE_INFO.rsOwnSay(first.command, t); end   -- (M1: not counted as another add-on's line)
    pcall(function() chat:QueueCommand(1, first.command); end);
end

-- squad.lua 1.13 added a tenth field, the melee/ranged/ja/magic mask (14 = all four on).
-- Older servers stop at the ninth, so the mask is optional here; without this every line was
-- rejected and the tab said "No squad mates yet" while the mates were standing right there.
local function parseMate(payload)
    local slot, name, mainJob, mainLevel, subJob, subLevel, role, mode, called, mask =
        payload:match('^(%d+)|([^|]+)|([^|]+)|(%d+)|([^|]+)|(%d+)|(%a+)|(%a+)|([01])|?(%d*)$');
    if not slot then return nil; end
    return { slot = tonumber(slot), name = name, main = mainJob, mainLevel = tonumber(mainLevel), sub = subJob, subLevel = tonumber(subLevel),
             role = role, mode = mode, out = called == '1', switches = tonumber(mask) };
end

-- squad.lua (camp and pull) adds: camp|<1 on, 0 off>|<puller slot, 0 = you>|<1 paused>|<pulls so far>
local function parseCamp(payload)
    local on, puller, paused, pulls = payload:match('^camp|([01])|(%d+)|([01])|(%d+)$');
    if not on then return nil; end
    return { on = on == '1', puller = tonumber(puller), paused = paused == '1', pulls = tonumber(pulls) };
end

local queueDuo -- (the second window's command batch, defined further down)

local function onLine(payload)
    -- (1.82b) the plan's lines (squadplan.lua keeps them by key; 1.82g: the only reader of them)
    if X.plan ~= nil and X.plan.line(payload) then return; end
    if X.botLine and X.botLine(payload) then return; end   -- (1.40) the Bots tab's lines
    if X.recruitLine and X.recruitLine(payload) then return; end   -- (1.69) the Bots tab's Recruits list
    if X.restLine and X.restLine(payload) then return; end -- (1.43) which squad mates sit and rest
    -- the server handles the addon channel packet (packets/c2s/0x1f0_addon_channel.h): chan|<version>. An older server never says it.
    local chanVersion = payload:match('^chan|(%d+)$');
    if chanVersion then
        -- (only as the answer to a line this menu sent a moment ago: a player who types the words in chat changes nothing)
        if now() < S.hideUntil then
            S.incomingChannel = chanVersion == '1';
            -- (1.83c, plans1) taken in when it arrives (the server says it first, after full|), not at the answer's end
            if (X.caps and X.caps.plans1) or X.trusts('plans1') then S.channel = chanVersion == '1'; end
        end
        return;
    end
    -- (1.19) a Blue Mage mate's set blue magic: blu|slot|slots|points|used|auto, blus|slot|id|name|level|points|set, blue|slot
    local bs, bsl, bpt, bused, bauto = payload:match('^blu|(%d+)|(%d+)|(%d+)|(%d+)|(%d+)$');
    if bs then
        S.blu = { slot = tonumber(bs), slots = tonumber(bsl), points = tonumber(bpt), used = tonumber(bused), auto = bauto == '1', list = {}, done = false };
        return;
    end
    local ks, kid, kname, klv, kpt, kset = payload:match('^blus|(%d+)|(%d+)|([^|]+)|(%d+)|(%d+)|(%d+)$');
    if ks then
        local b = S.blu;
        if b and b.slot == tonumber(ks) then
            b.list[#b.list + 1] = { id = tonumber(kid), name = kname:gsub('_', ' '), level = tonumber(klv), points = tonumber(kpt), set = kset == '1' };
        end
        return;
    end
    local es2 = payload:match('^blue|(%d+)$');
    if es2 then
        if S.blu and S.blu.slot == tonumber(es2) then S.blu.done = true; end
        S.waitUntil = 0;
        return;
    end
    if X.afLine and payload:find('^af') and X.afLine(payload) then return; end
    -- (1.14) gear picker answers: gl|<mate slot>|<equip slot>|<item id>|<level>|<name> ... gle|<mate slot>|<equip slot>|<count>
    local gs, ge, gid, glv, gname = payload:match('^gl|(%d+)|(%d+)|(%d+)|(%d+)|(.+)$');
    if gs then
        local g = S.gear;
        -- (1.67, 2026-12-09, the owner: "the list doubles when I equip something") two answers for the same mate and
        -- slot can arrive into one list (an equip asks again while the first answer still comes in): an item is listed once
        if g and g.slot == tonumber(gs) and g.eq == tonumber(ge) and not g.lab then   -- (a kept list was not asked for)
            local id = tonumber(gid);
            g.seen = g.seen or {};
            if not g.seen[id] then
                g.seen[id] = true;
                g.items[#g.items + 1] = { id = id, level = tonumber(glv), name = gname };
            end
        end
        return;
    end
    local es, ee, ecount = payload:match('^gle|(%d+)|(%-?%d+)|(%d+)$');
    if es then
        local g = S.gear;
        if g and g.slot == tonumber(es) and g.eq == tonumber(ee) and not g.lab then
            g.done, g.total = true, tonumber(ecount);
            -- (1.27) kept two minutes; (1.67) a copy, so lines that still come in for the shown list do not change it
            local kept = {};
            for i, item in ipairs(g.items) do kept[i] = item; end
            X.gearCache[g.slot .. ':' .. g.eq] = { items = kept, total = g.total, at = now() };
        end
        S.waitUntil = 0;
        return;
    end
    -- (1.80) the answer to the Gear view's Save (!squad gearsave, the server's squad_gearsave.lua)
    if payload:find('^gs[rovx]|') and X.gearSaveLine and X.gearSaveLine(payload) then return; end
    -- (1.81) the player's gear sets of a mate's job (!squad gearset, the server's squad_gearset_ui.lua)
    if payload:find('^gst?[tfe]|') and X.gearSetLine and X.gearSetLine(payload) then return; end
    if payload == 'end' then
        -- (1.83a, plans1) an answer without its first cap line was not read from its start: it is dropped and asked again, so
        -- the menu never takes in a half answer (no squadmates, no plans1: the release's view)
        if X.caps ~= nil and X.caps.plans1 == true and not (S.incomingCaps and S.incomingCaps.campmove) then
            X.panelReset();
            S.panelAskedAt = nil;
            S.halfAnswers = (S.halfAnswers or 0) + 1;
            ask(0.4);
            return;
        end
        S.panelAskedAt = nil;                    -- (1.51) the answer is in: the menu may ask again
        -- (an older server never says chan|1, so the menu keeps typing; 1.83c, plans1: an answer without chan keeps what was said)
        if not (S.incomingChannel == nil and ((X.caps and X.caps.plans1) or X.trusts('plans1'))) then S.channel = S.incomingChannel == true; end
        S.incomingChannel = nil;
        S.probeAt, S.probeLineAt = nil, nil;     -- (first open: the probe's answer came)
        -- (1.26n) the Rules lines of this answer (nil from an older server: no Rules line is drawn), and which ask it answers
        if S.incomingPage then X.mergePage(S.incomingPage); end   -- (1.75) the answer about one page: the others keep what was known
        S.incomingPage = nil;
        S.presets = S.incomingPresets or {};
        S.incomingPresets = nil;
        S.rs = S.incomingRs;
        S.incomingRs = nil;
        ROLE_INFO.rsAnswered();
        S.mates = S.incoming or {};
        X.caps = S.incomingCaps or {};          -- (1.27; nothing from an older server: one-mate Apply is not offered)
        S.incomingCaps = nil;
        X.settlePending();
        reconcileActions();
        S.incoming = nil;
        S.camp = S.incomingCamp;                -- (nil from a server without camps: the Camp row stays hidden)
        S.incomingCamp = nil;
        S.engage = S.incomingEngage;            -- (nil from an older server: the engage button and the Style row stay hidden)
        S.incomingEngage = nil;
        S.autoEquip = S.incomingAuto;           -- (1.15; nil from an older server: the Auto-equip button stays hidden)
        S.incomingAuto = nil;
        S.fightOn = S.incomingFightOn;          -- (1.42; nil from an older server: the Fight on button stays hidden)
        S.incomingFightOn = nil;
        S.idle = S.incomingIdle;                -- (1.43; nil from an older server: the Idle button stays hidden)
        S.incomingIdle = nil;
        S.opts = S.incomingOpts or {};
        S.incomingOpts = nil;
        S.adv = S.incomingAdv;                  -- (nil from an older server: the Advanced button stays hidden)
        S.incomingAdv = nil;
        X.keepOrder();                          -- (1.75) an order just sent is not undone by an answer from before it
        S.readyAt = S.incomingReady or {};      -- (1.12) [slot] = os.time() when that mate can be called again
        S.incomingReady = nil;
        -- (first open, plans1) the words for the next session's first ask; after the first answer (one squadmate's details) the
        -- whole list is asked for behind it
        X.keepServerWords();
        -- the second window holds the camp too: no following while a camp is set
        local hold = S.camp ~= nil and S.camp.on == true;
        if hold ~= S.duoHold then
            S.duoHold = hold;
            queueDuo({ follow = hold and 'off' or 'on' });
        end
        S.waitUntil = 0;
        return;
    end
    -- (1.27) cap|<words>: what this server can do beyond the first menus (squad.lua says reapply1 when "!squad reapply
    -- <slot>" re-calls one mate). The menu uses such a form only after it has read the word in the answer in use.
    -- (1.52) cap2|<words>: more words, on a line of their own (the cap line reached the game's 150-byte chat line);
    -- both add to the words of this answer (S.incomingCaps is emptied when the answer is taken in)
    -- (1.68) cap3|<words>: a third such line (the cap2 line is full too)
    -- (1.86, alliances) cap4|<words>: a fourth (cap3 is full with gearsave1 and gearsets1; alliance1, alliance2, alliance3 come here)
    local caps = payload:match('^cap[234]?|([%w_,]+)$');
    if caps then
        S.incomingCaps = S.incomingCaps or {};
        for word in caps:gmatch('[%w_]+') do S.incomingCaps[word] = true; end
        return;
    end
    -- (1.75) page|<slots>: the first line of an answer to "!squad panel <slots>": what is not said about another mate has not
    -- changed. preset|<n>|<name>|<slot>:<JOB/SUB>,... or -: one of your party presets (cap3 presets1)
    local pageSlots = payload:match('^page|([%d,]+)$');
    if pageSlots then
        S.incomingPage = {};
        for s in pageSlots:gmatch('%d+') do S.incomingPage[tonumber(s)] = true; end
        return;
    end
    local pn, pname, pwho = payload:match('^preset|(%d+)|([^|]*)|(.*)$');
    if pn then
        local preset = { n = tonumber(pn), name = pname, members = {} };
        for s, jobs in pwho:gmatch('(%d+):([%u%?/]+)') do preset.members[#preset.members + 1] = { slot = tonumber(s), jobs = jobs }; end
        S.incomingPresets = S.incomingPresets or {};
        table.insert(S.incomingPresets, preset);
        return;
    end
    local camp = parseCamp(payload);
    if camp then S.incomingCamp = camp; return; end
    -- (1.33, community feedback F5-F7) campst|<camp 1/0>|<paused 1/0>|<state>|<pulls>|<next pull at enemy HP %>|<healer MP %>:
    -- in a panel answer, or by itself when the camp changed (squad.lua SQUAD_CAMPX.push); then it is applied at once
    local stOn, stPaused, stState, stPulls, stAt, stMp = payload:match('^campst|([01])|([01])|(%a+)|(%d+)|(%d+)|(%d+)$');
    if stOn then
        X.campSt({ on = stOn == '1', paused = stPaused == '1', state = stState, pulls = tonumber(stPulls), pullAt = tonumber(stAt),
                   healerMp = tonumber(stMp) });
        return;
    end
    -- (squad.lua for servermenu 1.17) campbots|<bot players in your party, comma list or ->|<the bot pulling or ->
    local cbNames, cbPuller = payload:match('^campbots|([^|]*)|([^|]*)$');
    if cbNames then
        if S.incomingCamp then
            S.incomingCamp.bots = {};
            if cbNames ~= '-' then for n in cbNames:gmatch('[^,]+') do S.incomingCamp.bots[#S.incomingCamp.bots + 1] = n; end end
            S.incomingCamp.botPuller = cbPuller ~= '-' and cbPuller or nil;
        end
        return;
    end
    -- (1.85a) campbotsmore|<names>: the names that did not fit the line above (an alliance: the bot players of every party); as many
    -- lines as it takes, the puller may be one of them
    local cbMore = payload:match('^campbotsmore|([^|]*)$');
    if cbMore then
        local camp = S.incomingCamp;
        if camp and camp.bots and cbMore ~= '-' then for n in cbMore:gmatch('[^,]+') do camp.bots[#camp.bots + 1] = n; end end
        return;
    end
    -- (squad.lua for servermenu 1.10) engage|<1 first> and opt|<slot>|<size 0-3>|<ws TP, 0 chain>|<WS or ->|<range 0-3>|<usable WS or ->
    local engage = payload:match('^engage|([01])$');
    if engage then S.incomingEngage = engage == '1' and 'first' or 'normal'; return; end
    -- (squad.lua for servermenu 1.15) auto|<1 on> : auto-equip
    local auto = payload:match('^auto|([01])$');
    if auto then S.incomingAuto = auto == '1'; return; end
    -- (1.42) fighton|<1 on>: the squad keeps fighting without your weapon drawn (!squad fighton)
    local fighton = payload:match('^fighton|([01])$');
    if fighton then S.incomingFightOn = fighton == '1'; return; end
    -- Read the existing body signal for job ranges and older server responses. The menu cannot change it.
    local bodyMode, bodyChosen = payload:match('^body|(%a+)|([01])$');
    if bodyMode then X.body = { mode = bodyMode, chosen = bodyChosen == '1' }; return; end
    -- (1.43) idle|<1 on>: emotes and /sit while you stand still (!squad idle). In a panel answer, or alone after the command.
    local idleOn = payload:match('^idle|([01])$');
    if idleOn then
        if S.incoming then S.incomingIdle = idleOn == '1'; else S.idle = idleOn == '1'; end
        return;
    end
    -- (1.52, 2026-12-03, Discord Frost / TheGreatCacnea) idlerest|<1 on>: mates rest (/heal) out of a fight when you stand
    -- still (!squad idlerest), its own button beside Idle (emotes and /sit); cap idlerest
    local idleRest = payload:match('^idlerest|([01])$');
    if idleRest then X.idleRest = idleRest == '1'; return; end
    -- (1.52, 2026-12-03, Discord silenthill27) campwait|<what the puller waits for, or ->: shown in the Camp row instead of
    -- "Ready"; camplinks|<yalms, 0 off>: Avoid links (!squad camp avoidlinks)
    local cwait = payload:match('^campwait|(.*)$');
    if cwait then X.campWait = (cwait ~= '-' and cwait ~= '') and cwait or nil; return; end
    local clinks = payload:match('^camplinks|(%d+)$');
    if clinks then X.campLinks = tonumber(clinks); return; end
    -- (1.58, 2026-12-05, Discord Jaymz) campreadyhp|<HP % everyone needs before a pull, 0 no wait>|<1 set, 0 default> (!squad
    -- camp readyhp); pullspell|<the puller's chosen spell id, 0 the usual list>; pullspells|<part>/<parts>|<id>=<name>;... the
    -- spells the puller can open with, in parts (a chat line holds 150 bytes): the list is taken when the last part came
    local rhp, rown = payload:match('^campreadyhp|(%d+)|([01])$');
    if rhp then X.campReadyHp, X.campReadyOwn = tonumber(rhp), rown == '1'; return; end
    -- (1.60, 2026-12-06, Discord tealeah_) campothersmp|<MP % the mates that are not healers need, 0 no wait>|<1 set, 0 default>
    local omp, oown = payload:match('^campothersmp|(%d+)|([01])$');
    if omp then X.campOthersMp, X.campOthersOwn = tonumber(omp), oown == '1'; return; end
    local pspell = payload:match('^pullspell|(%d+)$');
    if pspell then X.pullSpell = tonumber(pspell); return; end
    local spart, sparts, slist = payload:match('^pullspells|(%d+)/(%d+)|(.*)$');
    if spart then
        X.parsePullSpells(tonumber(spart), tonumber(sparts), slist);
        return;
    end
    -- (squad.lua for servermenu 1.11) adv|<follow 0-2>|<camp rest 1/0>|<order digits or -> and delay|<slot>|<seconds>
    -- (1.71, 18 squad slots) the order may be "3,12," (a comma after each slot) once a slot is 10-18
    local afollow, arest, aorder = payload:match('^adv|(%d)|([01])|([%d,%-]+)$');
    if afollow then
        S.incomingAdv = { follow = tonumber(afollow), rest = arest == '1', order = aorder ~= '-' and aorder or nil, delay = {} };
        return;
    end
    -- (squad.lua for servermenu 1.12) cd|<slot>|<seconds before the mate can be called again>
    local cslot, csecs = payload:match('^cd|(%d+)|(%d+)$');
    if cslot then
        S.incomingReady = S.incomingReady or {};
        S.incomingReady[tonumber(cslot)] = os.time() + tonumber(csecs);
        return;
    end
    -- (squad.lua for servermenu 1.14) plvl|<low>|<high>|<1 = your own window>: camp pull levels against yours
    local plo, phi, pown = payload:match('^plvl|(%-?%d+)|(%-?%d+)|([01])$');
    if plo then
        if S.incomingAdv then S.incomingAdv.pull = { low = tonumber(plo), high = tonumber(phi), own = pown == '1' }; end
        return;
    end
    -- (1.59) plvlfrom|<1 = counted from you, 0 = from the lowest in the party>|<that level>|<whose>
    local pfrom, pflvl, pfwho = payload:match('^plvlfrom|([01])|(%d+)|(.*)$');
    if pfrom then
        X.pullFrom = { you = pfrom == '1', level = tonumber(pflvl), who = pfwho };
        return;
    end
    local dslot, dsecs = payload:match('^delay|(%d+)|(%d+)$');
    if dslot then
        if S.incomingAdv then S.incomingAdv.delay[tonumber(dslot)] = tonumber(dsecs); end
        return;
    end
    local oslot, osize, otp, ows, orange, olist = payload:match('^opt|(%d+)|(%d+)|(%d+)|([^|]+)|(%d+)|(.*)$');
    if oslot then
        local list = {};
        for name in tostring(olist):gmatch('[^,]+') do
            if name ~= '-' then list[#list + 1] = (name:gsub('_', ' ')); end
        end
        S.incomingOpts = S.incomingOpts or {};
        S.incomingOpts[tonumber(oslot)] = { size = tonumber(osize), tp = tonumber(otp), ws = ows ~= '-' and (ows:gsub('_', ' ')) or nil,
                                            range = tonumber(orange), list = list, pos = (S.incomingOpts[tonumber(oslot)] or {}).pos };
        return;
    end
    -- (1.35) pos|<slot>|<0 normal, 1 behind, 2 ta>: where the mate stands in a fight (!squad position); the server says it
    -- right after the mate's opt line, and offers the setting with cap|...,matepos
    local pslot, pmode = payload:match('^pos|(%d+)|(%d+)$');
    if pslot then
        S.incomingOpts = S.incomingOpts or {};
        local o = S.incomingOpts[tonumber(pslot)] or {};
        o.pos = tonumber(pmode);
        S.incomingOpts[tonumber(pslot)] = o;
        return;
    end
    -- (1.64) atk|<slot>|<0 by its job, 1 on, 2 off>: the mate's auto-attack (!squad autoattack); offered with cap autoattack
    local aslot, amode = payload:match('^atk|(%d+)|(%d+)$');
    if aslot then
        S.incomingOpts = S.incomingOpts or {};
        local o = S.incomingOpts[tonumber(aslot)] or {};
        o.atk = tonumber(amode);
        S.incomingOpts[tonumber(aslot)] = o;
        return;
    end
    -- (1.37, F18) rf|<slot>|<0 off, else MP %>[|<Wake to act rules of the mate that is out, -1 not out>]: Rest in fights
    -- (!squad restfight); offered with cap|...,restfight. The third field drives the "no Wake to act rule" warning.
    local rslot, rval, rwake = payload:match('^rf|(%d+)|(%d+)|?(%-?%d*)$');
    if rslot then
        S.incomingOpts = S.incomingOpts or {};
        local o = S.incomingOpts[tonumber(rslot)] or {};
        o.rf = tonumber(rval);
        o.rfWake = tonumber(rwake);
        S.incomingOpts[tonumber(rslot)] = o;
        return;
    end
    -- (1.37, F23) camprange|<yalms>|<1 set, 0 default>: the camp's pull search range (!squad camp range); in a panel answer or
    -- by itself after a change (squad.lua SQUAD_CAMPX.push)
    -- (1.45) pullopen|<0-3>: the current puller's opener (squad.lua SQUAD_CAMPX.openerLine)
    local popen = payload:match('^pullopen|(%d)$');
    if popen then
        local target = S.incomingCamp or S.camp;
        if target then target.opener = tonumber(popen); end
        return;
    end
    -- (1.66, 2026-12-08) campfight|<yalms>: the camp's Fight radius (!squad camp fight). Only a server that has the setting
    -- says the line, so the row shows once it has come
    local cfight = payload:match('^campfight|(%d+)$');
    if cfight then
        X.campFight = tonumber(cfight);
        return;
    end
    local crange, cown = payload:match('^camprange|(%d+)|([01])$');
    if crange then
        local target = S.incomingCamp or S.camp;
        if target then target.range, target.rangeOwn = tonumber(crange), cown == '1'; end
        X.lastRange = { range = tonumber(crange), own = cown == '1' };
        return;
    end
    -- (squad.lua with pull choices) campwant|<Monster_Name or -> and campmob|<Monster_Name>|<lowest lv>|<highest lv>|<how many>|<1 pullable>
    local want = payload:match('^campwant|(.+)$');
    if want and S.incomingCamp then
        S.incomingCamp.want = want ~= '-' and want or nil;
        S.incomingCamp.wants = {};
        S.incomingCamp.wantList = {};   -- (2026-12-16, pull priority) the same picks in the server's order
        for name in tostring(want):gmatch('[^,]+') do
            name = name:match('^%s*(.-)%s*$');
            if name ~= '' and name ~= '-' then
                S.incomingCamp.wants[name:lower():gsub('_', ' ')] = true;
                table.insert(S.incomingCamp.wantList, name);
            end
        end
        S.incomingCamp.kinds = S.incomingCamp.kinds or {};
        return;
    end
    -- (2026-12-16, Discord blitz, Takabe) campprio|<pull priority 1/0>|<Valor page bonus 1/0>: a server that has both
    -- switches (squad_camp_prio.lua). An older server sends none: the switches and the ordered list stay hidden.
    -- (1.82g) with plans the server adds |<wait 1/0> (!squad camp wait): kept as prio.wait for the plans menu's Camp part
    local cpPrio, cpPage, cpWait = payload:match('^campprio|([01])|([01])|?([01]?)$');
    if cpPrio then
        if S.incomingCamp then
            S.incomingCamp.prio = { on = cpPrio == '1', page = cpPage == '1' };
            if cpWait ~= '' then S.incomingCamp.prio.wait = cpWait == '1'; end
        end
        return;
    end
    local mname, mlo, mhi, mcount, mfits = payload:match('^campmob|([^|]+)|(%d+)|(%d+)|(%d+)|([01])$');
    if mname and S.incomingCamp then
        S.incomingCamp.kinds = S.incomingCamp.kinds or {};
        table.insert(S.incomingCamp.kinds, { name = mname, lo = tonumber(mlo), hi = tonumber(mhi), count = tonumber(mcount), fits = mfits == '1' });
        return;
    end
    -- (1.83h) the "Forward to Gambits" switch went: no server sends its beh| lines or takes !squad behave (it could never show)
    -- (1.26n) rs|<slot>|<state>|<why>|<live num>|<live name>|<chosen num>|<chosen name>|<fallback>|<left out>|<job at the call>
    local rsSlot, rsState, rsWhy, rsLive, rsLiveName, rsSel, rsSelName, rsFb, rsDrop, rsJob =
        payload:match('^rs|(%d+)|(%a+)|([%a-]+)|(%d+)|([^|]*)|(%d+)|([^|]*)|(%d+)|(%d+)|([^|]*)$');
    if rsSlot then
        if ROLE_INFO.RS_STATES[rsState] then
            S.incomingRs = S.incomingRs or {};
            S.incomingRs[tonumber(rsSlot)] = { state = rsState, why = rsWhy, live = tonumber(rsLive), liveName = rsLiveName,
                sel = tonumber(rsSel), selName = rsSelName, fb = tonumber(rsFb), dropped = tonumber(rsDrop), job = rsJob };
        end
        return;
    end
    -- (1.38, Billy, Hasuko) fj|<slot>|<JOB>,<JOB>...: a Randomized world's random squad: the jobs fate gave this mate.
    -- Only these are offered in the Job and Sub lists, and the Jobs row names them. fj|<slot>|- : no fated jobs (off).
    local fjSlot, fjList = payload:match('^fj|(%d+)|(.+)$');
    if fjSlot then
        S.fatedJobs = S.fatedJobs or {};
        local jobs = {};
        for job in fjList:gmatch('(%u%u%u)') do jobs[#jobs + 1] = job; end
        S.fatedJobs[tonumber(fjSlot)] = (#jobs > 0) and jobs or nil;
        return;
    end
    -- (1.92, 2026-12-21, Yurial) vn|<slot>,<slot>... or vn|-: the squadmates away on a venture (shown as On a Venture)
    local vnList = payload:match('^vn|(.+)$');
    if vnList then
        local slots = {};
        for slot in vnList:gmatch('(%d+)') do slots[tonumber(slot)] = true; end
        S.ventureSlots = slots;
        return;
    end
    -- (1.26m, Dugahst) jl|<slot>|<JOB>:<level>,...: each job's own level, shown in the Job and Sub lists
    local jlSlot, jlList = payload:match('^jl|(%d+)|(.+)$');
    if jlSlot then
        S.jobLevels = S.jobLevels or {};
        local levels = {};
        for job, lv in jlList:gmatch('(%u+):(%d+)') do levels[job] = tonumber(lv); end
        S.jobLevels[tonumber(jlSlot)] = levels;
        return;
    end
    local mate = parseMate(payload);
    if mate then
        S.incoming = S.incoming or {};
        S.incoming[#S.incoming + 1] = mate;
    end
end

-- ---------------------------------------------------------------- the stat sheet (one short line per value)
local function askSheet(delay)
    if S.sheetSlot == nil then return; end
    -- SQUADKEEP begin (1.59, VirtualReality's squad gear lab: the kept sheet and one live line instead of the whole sheet)
    if X.lab and X.lab.sheet(S.sheetSlot, delay or 0) then S.lastSheetAsk = now(); return; end
    -- SQUADKEEP end
    enqueue(string.format('/say !squad sheet %d', S.sheetSlot), delay or 0);
    S.sheetWaitUntil = now() + (delay or 0) + 5;
    S.lastSheetAsk = now();
    S.sheetAskedAt = now() + (delay or 0);   -- (1.51) see X.answerIn
    S.profileIncoming = {};
end

-- tab (1.27): 'stats' or 'gear'; nil keeps the view that was shown
local function openSheet(slot, tab)
    slot = tonumber(slot);
    if slot == nil then return; end
    if tab == 'stats' or tab == 'gear' or tab == 'pup' or tab == 'food' or tab == 'reward' then S.sheetTab = tab; end   -- ('pup', 1.53: a Puppetmaster's Automaton view; 'food', 'reward', 1.55)
    if X.reward then X.reward.askedSlot = nil; end   -- (1.55) the Rewards view asks again when it is next shown
    S.sheetSlot = slot;
    S.sheetOpen[1] = true;
    S.sheetFresh = true;        -- next frame: put the window in the middle of the screen, in front
    S.profile = nil;
    S.profileHeld = nil;
    askSheet(0);
end

-- (1.27) whose sheet an answer is. The window can go to another mate while the answer for the one before is still on
-- its way, and that answer must never be shown under the new mate (its gear cells would send commands for the new one).
-- A server that says the slot (squadsheet:slot|<n>, before hdr) is taken at its word. An older one names only the
-- mate, and a squad has no two mates of one name: the answer is this mate's when the name is the selected mate's.
-- true / false, or nil while the squad list has not said that slot's name yet.
function X.sheetIsFor(data, slot)
    if data.slot ~= nil then return data.slot == slot; end
    for _, m in ipairs(S.mates or {}) do
        if m.slot == slot then return data.hdr ~= nil and m.name == data.hdr.name; end
    end
    return nil;
end
-- the sheet the window may show: only one that is known to be the selected mate's (S.profile.forSlot says whose)
function X.sheetShown()
    local held = S.profileHeld;
    if held ~= nil then
        local mine = X.sheetIsFor(held, S.sheetSlot);
        if mine ~= nil then
            S.profileHeld = nil;
            if mine then held.forSlot = S.sheetSlot; S.profile = held; end
        end
    end
    local d = S.profile;
    if d ~= nil and d.forSlot ~= S.sheetSlot then return nil; end
    return d;
end

local function onSheetLine(text)
    if text == 'end' then
        S.sheetAskedAt = nil;   -- (1.51) the answer is in: the menu may ask again
        local data = S.profileIncoming;
        S.profileIncoming = nil;
        if data and data.hdr then
            local mine = X.sheetIsFor(data, S.sheetSlot);
            if mine then
                data.forSlot, data.at = S.sheetSlot, now();
                S.profile, S.profileHeld = data, nil;
            elseif mine == nil then
                data.at = now();
                S.profileHeld = data;       -- (shown once the squad list says who is in that slot)
            end
        end
        return;
    end
    local key, rest = text:match('^(%a+)|(.*)$');
    if not key then return; end
    -- an answer starts at its slot line (or at hdr, from an older server): one that follows another without a
    -- request in between (the late answer for the mate before, then this mate's) is read too
    if key == 'slot' then
        S.profileIncoming = { slot = tonumber(rest) };
        return;
    end
    local data = S.profileIncoming;
    if key == 'hdr' and (data == nil or data.hdr ~= nil) then
        data = {};
        S.profileIncoming = data;
    end
    if not data then return; end
    if key == 'hdr' then
        local name, job, main, sub, subLevel, role, mode, race, mask =
            rest:match('^(.-)|([^|]*)|(%d+)|([^|]*)|(%d+)|([^|]*)|([^|]*)|([^|]*)|(%d+)$');
        if name then
            data.hdr = { name = name, job = job, main = tonumber(main), sub = sub, subLevel = tonumber(subLevel),
                         role = role, mode = mode, race = race, mask = tonumber(mask) or 15 };
        end
    elseif key == 'job' then
        local job, level = rest:match('^([^|]+)|(%d+)$');
        if job then data.jobs = data.jobs or {}; data.jobs[#data.jobs + 1] = { job, tonumber(level) }; end
    elseif key == 'exp' then
        local job, level, cur, needed = rest:match('^([^|]*)|(%d+)|(%d+)|(%d+)$');
        if job then data.exp = { job = job, level = tonumber(level), cur = tonumber(cur), needed = tonumber(needed) }; end
    elseif key == 'vital' then
        local label, cur, max = rest:match('^([^|]+)|(%d+)|(%d+)$');
        if label then data.vitals = data.vitals or {}; data.vitals[#data.vitals + 1] = { label, tonumber(cur), tonumber(max) }; end
    elseif key == 'stat' or key == 'combat' or key == 'haste' then
        local label, value = rest:match('^([^|]+)|(-?%d+)$');
        if label then
            local field = (key == 'stat') and 'stats' or key;
            data[field] = data[field] or {};
            data[field][#data[field] + 1] = { label, tonumber(value) };
        end
    elseif key == 'eq' then
        -- The current server sends slot | label | name | id. Older answers had only slot | label | name,
        -- and some had the id stuck on the end of the name instead of in its own field.
        local slot, name, id = rest:match('^(%d+)|[^|]*|([^|]*)|(%d+)$');
        if not slot then
            slot, name = rest:match('^(%d+)|[^|]*|(.*)$');
            if slot then
                local embedded = name and name:match('|(%d+)$');
                if embedded ~= nil then
                    id = embedded;
                    name = name:gsub('|%d+$', '');
                end
            end
        end
        if slot then
            data.eq = data.eq or {};
            data.eq[tonumber(slot)] = name;
            if id ~= nil then
                data.eqId = data.eqId or {};
                data.eqId[tonumber(slot)] = tonumber(id);
            end
        end
    elseif key == 'ls' then
        -- (1.21) lockstyle: slot | label | name | id
        local slot, name, id = rest:match('^(%d+)|[^|]*|([^|]*)|(%d+)$');
        if slot then
            data.ls = data.ls or {};
            data.ls[tonumber(slot)] = { name = name, id = tonumber(id) };
        end
    elseif key == 'cipher' then
        -- (1.54) cipher|<model, 0 = its own look>|<name>|<1 = this server draws it>: the Cipher look the mate wears
        local model, name, engine = rest:match('^(%d+)|([^|]*)|(%d)$');
        if model then data.cipher = { model = tonumber(model), name = name, engine = engine == '1' }; end
    elseif key == 'cipheropt' then
        -- (1.54) cipheropt|<model>|<name>: a look the mate can wear now
        local model, name = rest:match('^(%d+)|(.+)$');
        if model then data.cipherOpts = data.cipherOpts or {}; data.cipherOpts[#data.cipherOpts + 1] = { model = tonumber(model), name = name }; end
    elseif key == 'cipherlock' then
        -- (1.54) cipherlock|<name>|<how>: a look of its race that is still to find
        local name, how = rest:match('^([^|]+)|(.+)$');
        if name then data.cipherLocks = data.cipherLocks or {}; data.cipherLocks[#data.cipherLocks + 1] = { name = name, how = how }; end
    elseif key == 'wtype' then
        -- (1.39) wtype|<Main's weapon skill, 0 any>|<Sub: 0 any, 1 shield, 2 grip, 3 empty, 10 + skill>: the kind of weapon
        -- Auto-equip uses for the main job
        local wm, ws = rest:match('^(%d+)|(%d+)$');
        if wm then data.wtype = { main = tonumber(wm), sub = tonumber(ws) }; end
    elseif key == 'lock' then
        -- (1.38) lock|<mask>: the equipment slots Auto-equip must leave alone (bit 2^n = slot n, 0 main ... 15 back)
        data.lock = tonumber(rest:match('^(%d+)')) or 0;
    elseif key == 'note' then
        data.note = rest;
    elseif key == 'spell' or key == 'ability' then
        -- (1.26l, Frost) a called mate's spells (name | MP) and job abilities (name | level)
        local name, value = rest:match('^([^|]+)|(%d+)$');
        if name then
            local field = (key == 'spell') and 'spells' or 'abilities';
            data[field] = data[field] or {};
            data[field][#data[field] + 1] = { name, tonumber(value) or 0 };
        end
    elseif key == 'lockedroll' then
        local name, level, die = rest:match('^([^|]+)|(%d+)|([^|]+)$');
        if name then
            data.lockedRolls = data.lockedRolls or {};
            data.lockedRolls[#data.lockedRolls + 1] = { name, tonumber(level), die };
        end
    elseif key == 'lockedspell' then
        -- (1.50, Hasuko) lockedspell|<spell>|<level>|<job>: a spell the mate could cast now but still needs a scroll for
        local name, level, job = rest:match('^([^|]+)|(%d+)|([^|]*)$');
        if name then
            data.locked = data.locked or {};
            data.locked[#data.locked + 1] = { name, tonumber(level) or 0, job };
        end
    elseif key == 'lockedlater' then
        data.lockedLater = tonumber(rest:match('^(%d+)')) or 0;
    end
end

-- "cure_ii" / "Cure II" / "provoke" -> "Cure II", "Provoke"
local ROMAN = { i = 'I', ii = 'II', iii = 'III', iv = 'IV', v = 'V', vi = 'VI' };
local function prettyName(text)
    local words = {};
    for word in tostring(text or ''):gsub('_', ' '):gmatch('%S+') do
        local lower = word:lower();
        words[#words + 1] = ROMAN[lower] or (lower:sub(1, 1):upper() .. lower:sub(2));
    end
    return table.concat(words, ' ');
end

-- role, mode, job and sub apply when a mate is called, so they leave a "press Apply now" banner
local function changeMate(mate, kind, value)
    enqueue(string.format('/say !squad %s %d %s', kind, mate.slot, value));
    if kind == 'role' or kind == 'mode' then mate[kind] = value; end
    if kind == 'job' then mate.main = value; end
    if kind == 'sub' then mate.sub = (value == 'none') and '-' or value; end
    -- (1.27) a server with the Rules line says itself what a Role, Mode or main job change leaves to apply (and that a
    -- Role changes nothing while a Rule Set runs); every other change is remembered here until that mate is called again
    if not (S.rs ~= nil and (kind == 'role' or kind == 'mode' or kind == 'job')) then X.pendMate(mate.slot); end
    if kind == 'job' or kind == 'sub' then X.dropGear(mate.slot); end
    if kind == 'job' and X.draft then X.draft:undo(mate.slot, 'e'); end   -- (1.80) unsaved gear was for the job before
    ask(1.5);
end

-- the Camp row: !squad camp / camp off / camp pause|resume / pull me|<slot>
local function campCommand(command)
    enqueue('/say !squad ' .. command);
    ask(1.5);
end

local function applyNow()
    enqueue('/say !squad reapply');
    ask(5);
    X.pend = {};
    X.gearCache = {};
end

-- (1.27) Apply for ONE mate: "!squad reapply <slot>" when the server said it can (cap|reapply1), so the others stay
-- out and keep fighting. An older server would re-call everyone on that line, so there the squad-wide Apply is sent
-- and the button says so. Returns true when only this mate is re-called.
function X.applyMate(mate)
    if X.caps and X.caps.reapply1 then
        enqueue(string.format('/say !squad reapply %d', mate.slot));
        ask(5);
        if X.pend then X.pend[mate.slot] = nil; end
        X.dropGear(mate.slot);
        return true;
    end
    applyNow();
    return false;
end
function X.applyTip(mate)
    if X.caps and X.caps.reapply1 then
        return 'Sends only ' .. mate.name .. ' off and calls them again with the new settings (about 4 seconds). The others stay out.';
    end
    return 'This server can only call the whole squad again: every mate that is out leaves and comes back.';
end
-- the gear lists kept for one mate (or all): asked again after a job change, an Apply, or two minutes
function X.dropGear(slot)
    for key in pairs(X.gearCache) do
        if slot == nil or key:match('^(%d+):') == tostring(slot) then X.gearCache[key] = nil; end
    end
end

-- ---------------------------------------------------------------- the second window, through two small files
local function duoDir()
    local base = installPath();
    return base and (base .. 'config/addons/duo/');
end

local function readDuo()
    S.duoRead = now();
    local dir = duoDir();
    local f = dir and io.open(dir .. 'status.cfg', 'r');
    if not f then S.duo = nil; return; end
    local values = {};
    for line in f:lines() do
        local k, v = line:match('^%s*([%w_]+)%s*=%s*(.-)%s*$');
        if k then values[k] = v; end
    end
    f:close();
    local stamp = tonumber(values.time);
    if stamp and math.abs(os.time() - stamp) <= 6 then S.duo = values; else S.duo = nil; end   -- an old file means that window is closed
end

-- "0.9" -> 0.009, "0.10" -> 0.010, "1.0" -> 1.0: compared part by part, so 0.10 counts as newer than 0.9
local function duoVersion()
    local major, minor = tostring(S.duo and S.duo.version or ''):match('^(%d+)%.(%d+)');
    if not major then return 0; end
    return tonumber(major) + tonumber(minor) / 1000;
end

-- Changes wait in one batch; the batch is written when the last one was carried out (status.cfg's ack), or after 4 seconds
queueDuo = function(fields)
    local p = S.duoPending or { ops = {} };
    for k, v in pairs(fields) do
        if k == 'ops' then
            for _, op in ipairs(v) do p.ops[#p.ops + 1] = op; end
        else
            p[k] = v;
        end
    end
    S.duoPending = p;
end

local function flushDuo(t)
    local p = S.duoPending;
    if not p then return; end
    if S.duoSentSeq then
        local acked = S.duo and tonumber(S.duo.ack) == S.duoSentSeq;
        if not acked and t - S.duoSentAt < 4 then return; end
    end
    local dir = duoDir();
    if not dir then return; end
    mkdir(dir);
    local f = io.open(dir .. 'command.cfg', 'wb');      -- binary: no \r\n, so the other window reads clean values
    if not f then return; end
    -- both game windows may run this menu: a random tail keeps their numbers from ever being the same
    S.duoSeq = math.max(S.duoSeq + 1, os.time() * 100 + math.random(0, 99));
    f:write('seq=' .. S.duoSeq .. '\n');
    for _, key in ipairs({ 'auto', 'profile', 'unclaimed', 'probe', 'follow' }) do
        if p[key] then f:write(key .. '=' .. p[key] .. '\n'); end
    end
    if p.reset then f:write('reset=1\n'); end
    if #p.ops > 0 then f:write('ops=' .. table.concat(p.ops, ',') .. '\n'); end
    f:close();
    S.duoSentSeq, S.duoSentAt, S.duoPending = S.duoSeq, t, nil;
end

-- ---------------------------------------------------------------- his gambit sheet (read only)
local function loadTable(text)
    local env = {};
    local chunk;
    local setfenv, loadstring = rawget(_G, 'setfenv'), rawget(_G, 'loadstring');
    if setfenv and loadstring then
        chunk = loadstring(text);
        if chunk then setfenv(chunk, env); end
    else
        chunk = load(text, 'sheet', 't', env);
    end
    if not chunk then return nil; end
    local ok, result = pcall(chunk);
    if ok and type(result) == 'table' then return result; end
    return nil;
end

-- The Gambits sheets folder: config/addons/Gambits, or the addon's earlier
-- config/addons/TitanGambits until Gambits has moved it on its next load.
local function gambitsFolder(base)
    for _, name in ipairs({ 'Gambits', 'TitanGambits' }) do
        local f = io.open(base .. 'config/addons/' .. name .. '/settings.lua', 'rb');
        if f then f:close(); return base .. 'config/addons/' .. name .. '/'; end
    end
    return base .. 'config/addons/Gambits/';
end

local function sheetPathFor(duo)
    if not duo then return nil; end
    if duo.sheetpath and duo.sheetpath ~= '' then return duo.sheetpath; end
    local base = installPath();
    if base and duo.job and duo.job:match('^%u%u%u$') then return gambitsFolder(base) .. 'jobs/' .. duo.job .. '.lua'; end
    return nil;
end

local function readSheet(t)
    S.sheetRead = t;
    if t < S.sheetHoldUntil then return; end
    local path = sheetPathFor(S.duo);
    if not path then S.sheet, S.sheetText, S.sheetError = nil, nil, 'no job yet'; return; end
    local f = io.open(path, 'rb');
    if not f then S.sheet, S.sheetText, S.sheetPath, S.sheetError = nil, nil, path, 'not found'; return; end
    local text = f:read('*a');
    f:close();
    if text == S.sheetText and path == S.sheetPath then return; end
    local data = loadTable(text);
    if not data or type(data.Rules) ~= 'table' then
        if not S.sheet then S.sheetError = 'could not be read'; end
        return;                                        -- half-written by the engine this instant: keep what was there
    end
    local rows = {};
    for i, r in ipairs(data.Rules) do
        if type(r) == 'table' then
            rows[#rows + 1] = { index = i, id = tostring(r.Id or ''), label = r.Label, action = r.Action, actions = r.Actions, layer = r.Layer,
                                target = r.Target, enabled = r.Enabled ~= false, empty = r.Empty == true };
        end
    end
    S.sheet = { job = data.Job, enabled = data.Enabled ~= false, rows = rows };
    S.sheetText, S.sheetPath, S.sheetError = text, path, nil;
    for id, o in pairs(S.rowOverride) do                -- the file now says what was asked: no need to pretend any more
        for _, row in ipairs(rows) do if row.id == id and row.enabled == o.enabled then S.rowOverride[id] = nil; end end
    end
end

local function rowEnabled(row)
    local o = S.rowOverride[row.id];
    if o and now() < o.untilAt then return o.enabled; end
    return row.enabled;
end

local function titleCase(text)
    return (text:gsub('[-_]', ' '):gsub('(%a)(%w*)', function(a, b) return a:upper() .. b; end));
end

local function rowName(row)
    local label = type(row.label) == 'string' and row.label or '';
    if label == '' or label == row.id or label:match('^[%l%d%-_]+$') then
        if type(row.action) == 'string' and row.action ~= '' then return row.action; end
        return titleCase(row.id ~= '' and row.id or label);
    end
    if #label > 38 then label = label:sub(1, 36) .. '..'; end
    return label;
end

local function setRow(row, on)
    if not row.id:match('^[%w%-_]+$') then return; end
    queueDuo({ ops = { (on and 'enable:' or 'disable:') .. row.id } });
    S.rowOverride[row.id] = { enabled = on, untilAt = now() + 8 };
end

local function moveRow(position, delta)
    local rows = S.sheet and S.sheet.rows;
    if not rows then return; end
    local other = position + delta;
    if other < 1 or other > #rows then return; end
    local a, b = rows[position], rows[other];
    queueDuo({ ops = { string.format('move:%d:%d', a.index, b.index) } });
    a.index, b.index = b.index, a.index;               -- show the new order at once
    rows[position], rows[other] = b, a;
    S.sheetHoldUntil = now() + 3;
end

-- ---------------------------------------------------------------- small ImGui helpers (every optional call is checked first)
local function has(name) return imgui ~= nil and type(imgui[name]) == 'function'; end

-- Sizes are laid out for the usual 13 px font. With a bigger game font (Ashita font scale, high-DPI setups) every fixed width
-- and height grows with it, so labels and card rows are not cut off (1.12).
-- (1.16) /menu scale <0.75-3>: our windows (the Squads button, the menu, the mate sheets) drawn bigger or smaller,
-- for 4K screens where the window and menu resolutions must match (Senna). Only our windows; XIUI has its own.
local function userScale()
    local v = tonumber(S.cfg.scale or '1') or 1;
    return math.max(0.75, math.min(3, v));
end

local function px(n)
    if type(n) ~= 'number' or n <= 0 then return n; end
    local us = userScale();
    local size = has('GetFontSize') and imgui.GetFontSize() or 13;
    -- (inside our window, or while our window's font is pushed, the font is scaled already)
    if (S.scaledNow or S.fontPushed) and type(size) == 'number' then size = size / us; end
    local scale = (type(size) == 'number' and size > 0) and math.max(1, math.min(3, size / 13)) or 1;
    return math.floor(n * scale * us + 0.5);
end

-- (1.34) The text of every window of this menu at its Size, the way the Gambits window does it: the game's font pushed
-- AT the scaled size (ImGui 1.92: PushFont(font, size) lays the letters out for that size), before the window begins and
-- popped after it ends. Until 1.33 the font was drawn at its own size and stretched by SetWindowFontScale, so at 120 %
-- the Squads menu's letters were softer than the Gambits window's at the same Size. SetWindowFontScale stays the fallback
-- for a binding without PushFont. Returns whether a font was pushed; X.popFont(pushed) closes it exactly.
function X.pushFont()
    local us = userScale();
    if us == 1 or S.fontPushed or not (has('PushFont') and has('GetFont') and has('GetFontSize')) then return false; end
    local ok = pcall(function () imgui.PushFont(imgui.GetFont(), imgui.GetFontSize() * us); end);
    S.fontPushed = ok;
    return ok;
end
function X.popFont(pushed)
    if pushed then pcall(imgui.PopFont); S.fontPushed = false; end
end

local function scaleWindow()
    if S.fontPushed then S.scaledNow = true; return; end   -- (1.34: the font is the scaled one already)
    if has('SetWindowFontScale') then imgui.SetWindowFontScale(userScale()); S.scaledNow = true; end
end
local function G(name) return rawget(_G, name); end

local function colorText(color, text)
    if has('TextColored') then imgui.TextColored(color, text); else imgui.Text(text); end
end

local function dimText(text) colorText(C.dim, text); end

-- (1.27) every wrapped line and every tooltip goes through xifo_ui: drawn with TextUnformatted, wrapped at about 27
-- characters' width of the current font. Ashita hands the text of SetTooltip and TextWrapped to ImGui as a printf
-- FORMAT, and these texts can hold a '%' ("below 30% HP", an item's "Haste+4%"), which then prints garbage or ends the
-- game. (1.26n drew only the Role and Mode tooltips this way; an item's description went to SetTooltip as it was.)
local function wrapped(text, color) U.wrapped(imgui, color, text); end

local function tooltip(text) if text ~= nil then U.tooltip(imgui, text, px(350)); end end

ROLE_INFO.WRAP_EM = U.TOOLTIP_WRAP_EM;
function ROLE_INFO.tip(text) if text ~= nil then U.tooltip(imgui, text, px(350)); end end

local function pushColors(list)
    local n = 0;
    for _, pair in ipairs(list) do
        local id = G(pair[1]);
        if id ~= nil then imgui.PushStyleColor(id, pair[2]); n = n + 1; end
    end
    return n;
end

-- a button that can look selected, switched on, be the main action of its view ('go') or wait for the server ('busy':
-- drawn, never clicked). (1.27) the colours are the theme's; what was pushed is popped also when the button fails.
local function button(label, id, w, h, look)
    local n = 0;
    if look == 'selected' then n = pushColors({ { 'ImGuiCol_Button', C.sel }, { 'ImGuiCol_ButtonHovered', C.selHi }, { 'ImGuiCol_ButtonActive', C.selHi } });
    elseif look == 'on' then n = pushColors({ { 'ImGuiCol_Button', C.on }, { 'ImGuiCol_ButtonHovered', C.onHi }, { 'ImGuiCol_ButtonActive', C.onHi } });
    elseif look == 'go' then n = pushColors({ { 'ImGuiCol_Button', C.go }, { 'ImGuiCol_ButtonHovered', C.goHi }, { 'ImGuiCol_ButtonActive', C.goHi }, { 'ImGuiCol_Text', C.goText } });
    elseif look == 'busy' then n = pushColors({ { 'ImGuiCol_Button', C.busy }, { 'ImGuiCol_ButtonHovered', C.busy }, { 'ImGuiCol_ButtonActive', C.busy } }); end
    local ok, clicked = pcall(imgui.Button, label .. '##' .. id, { px(w or 0), px(h or 0) });
    if n > 0 then imgui.PopStyleColor(n); end
    if not ok then error(clicked, 0); end
    if clicked == true and look ~= 'busy' then X.clicked(); end   -- (1.83a: what it queues now is the player's)
    return clicked == true and look ~= 'busy';
end

-- (1.27) the next control stays on this line when `w` pixels (as laid out for the usual font) still fit, else it
-- starts a new line: nothing is cut off at the window's edge any more (the top row needed 850 px in a 592 px window)
function X.fit(w, spacing)
    return U.same_if_fits(imgui, px(w), spacing or 6);
end
-- (1.34) the cursor's x in the window (Ashita hands back a number), or nil
function X.cursorX()
    if not has('GetCursorPosX') then return nil; end
    local ok, x = pcall(imgui.GetCursorPosX);
    return (ok and type(x) == 'number') and x or nil;
end
-- (1.34) the next control on this line when `w` PIXELS (measured: text widths, px() sizes) still fit, else on a new line
-- starting at `indentX` (the column the group belongs to), so a wrapped group lines up under its row, not at the edge
function X.fitAt(w, indentX, spacing)
    local stayed = U.same_if_fits(imgui, w, spacing or 6);
    if not stayed and indentX and has('SetCursorPosX') then pcall(imgui.SetCursorPosX, indentX); end
    return stayed;
end
-- (1.34) start a new line at `x` (after the previous line's last control)
function X.lineAt(x)
    if x and has('SetCursorPosX') then pcall(imgui.SetCursorPosX, x); end
end
-- (1.28) a tab: the same in every window of the menu. The main ones (Squad / Dualbox / Auto, Stats / Gear) are
-- U.SIZE.tab high; `compact` is the smaller kind for a choice inside a view (Equipment / Look). The selected one has
-- the theme's tab colour. As wide as its text plus the tab padding.
function X.tab(label, id, selected, compact)
    local h = px(compact and U.SIZE.tabCompact or U.SIZE.tab);
    local colors = selected and { { 'ImGuiCol_Button', C.sel }, { 'ImGuiCol_ButtonHovered', C.selHi }, { 'ImGuiCol_ButtonActive', C.selHi } } or nil;
    local token = U.push(imgui, colors, { { 'ImGuiStyleVar_FramePadding', { px(compact and U.SIZE.tabPadCompact or U.SIZE.tabPad), X.sv(3) } } });
    local ok, clicked = pcall(imgui.Button, label .. '##' .. id, { 0, h });
    U.pop(imgui, token);
    if not ok then error(clicked, 0); end
    return clicked == true;
end
-- (1.30) a second column in a card's Settings: the next group starts at X.COL.second when w pixels (at the usual size)
-- fit there, else on a new line. Returns true when it stayed on the row.
function X.column2(w)
    imgui.SameLine(px(X.COL.second), 0);
    local left = U.avail(imgui);
    if has('NewLine') and left ~= nil and left < px(w) then imgui.NewLine(); return false; end
    return true;
end
-- a gold caption in front of a row of controls, the controls starting at the same place in every row
function X.rowLabel(text)
    colorText(C.gold, text);
    imgui.SameLine(px(U.SIZE.labelCol), 0);
end
-- a little more room than between two rows: the next group of rows starts
function X.group()
    if has('Dummy') then imgui.Dummy({ 0, X.sv(U.SIZE.group - 4) }); end
end
-- the next control at the right edge of the row when `w` pixels (at the usual size) fit there, else on a new line
function X.right(w)
    local stayed = U.same_if_fits(imgui, px(w), 6);
    if stayed and has('GetCursorPosX') and has('SetCursorPosX') then
        local left = U.avail(imgui);
        local ok, x = pcall(imgui.GetCursorPosX);
        if left ~= nil and ok and type(x) == 'number' and left > px(w) then pcall(imgui.SetCursorPosX, x + left - px(w)); end
    end
    return stayed;
end
function X.textW(text)
    if has('CalcTextSize') then
        local ok, a = pcall(imgui.CalcTextSize, tostring(text or ''));
        if ok and type(a) == 'table' then return tonumber(a[1] or a.x) or 0; end
        if ok and type(a) == 'number' then return a; end
    end
    return #tostring(text or '') * 7;
end
-- style values grow with the menu's Size, like the Gambits window's
function X.sv(n)
    return math.max(1, math.floor(n * userScale() + 0.5));
end
-- the shared metrics for the theme and Size in use: the list is made once, not in every frame for every window
function X.vars()
    local key = tostring(X.themeName) .. ':' .. tostring(userScale());
    if X.varsKey ~= key then X.varsKey, X.varsList = key, U.window_vars(X.menu.palette, X.sv); end
    return X.varsList;
end
-- a window's colours: the theme's, then the ones given (kept per theme and name; extra is used when it is first made)
function X.windowColors(name, extra)
    local key = tostring(X.themeName) .. ':' .. name;
    X.colorLists = X.colorLists or {};
    if X.colorLists[key] == nil then
        local list = {};
        for _, pair in ipairs(X.menu.window) do list[#list + 1] = pair; end
        for _, pair in ipairs(extra()) do list[#list + 1] = pair; end
        X.colorLists[key] = list;
    end
    return X.colorLists[key];
end
-- a card whose height is what its content needed in the last frame (`guess`, in pixels, for the first one): rows can
-- wrap, a long Rule Set name fits, and nothing is clipped. No scroll bar of its own.
-- noMove (1.75): the empty parts of the card do not move the menu window, so the card itself can be dragged
function X.card(id, guess, noMove)
    X.cardH = X.cardH or {};   -- (1.28: before the line below; an ImGui without BeginChild made X.cardEnd fail and the menu close)
    if not has('BeginChild') then return true, false; end
    local flags = G('ImGuiChildFlags_Borders') or G('ImGuiChildFlags_Border') or true;
    local wflags = (G('ImGuiWindowFlags_NoScrollbar') or 0) + (G('ImGuiWindowFlags_NoScrollWithMouse') or 0)
        + (noMove and G('ImGuiWindowFlags_NoMove') or 0);
    return imgui.BeginChild(id, { 0, X.cardH[id] or guess }, flags, wflags), true;
end
-- `open` is what BeginChild said: false for a card that is scrolled out of view. Nothing was drawn in it then, so its
-- height is not measured: it keeps the one it had (a card of 16 pixels would make the list jump).
function X.cardEnd(id, began, open)
    if open and has('GetCursorPosY') then
        local ok, y = pcall(imgui.GetCursorPosY);
        if ok and type(y) == 'number' and y > 0 then X.cardH[id] = math.floor(y + X.sv(8) + 0.5); end
    end
    if began and has('EndChild') then imgui.EndChild(); end
end

-- a drop-down list; falls back to a row of buttons when this ImGui has no combo boxes
-- (1.26m) labels: what to show for an item ("WHM (34)"), the item itself is still what is returned
-- (1.82b, plans1) greyed: { [item] = true or the reason }: such an item is listed greyed, its reason as its tooltip, and a
-- click on it chooses nothing (X.greyedItem). Every caller without it lists as before.
local function combo(id, current, items, width, help, tip, labels, greyed)
    local chosen = nil;
    tip = tip or tooltip;   -- (role clarity) the Role and Mode lists pass ROLE_INFO.tip (wrapped)
    labels = labels or {};
    if has('BeginCombo') and has('Selectable') and has('EndCombo') then
        if has('PushItemWidth') then imgui.PushItemWidth(px(width)); end
        if imgui.BeginCombo('##' .. id, labels[current] or current or '?') then
            for _, item in ipairs(items) do
                local why = greyed and greyed[item];
                if why then
                    X.greyedItem((labels[item] or item) .. '##' .. id .. item, item == current, why, tip);
                else
                    if imgui.Selectable((labels[item] or item) .. '##' .. id .. item, item == current) then chosen = item; end
                    if help and help[item] then tip(help[item]); end
                end
            end
            imgui.EndCombo();
        end
        if has('PopItemWidth') then imgui.PopItemWidth(); end
        if help and help[current] then tip(help[current]); end
    else
        for i, item in ipairs(items) do
            if i > 1 then imgui.SameLine(0, 3); end
            local why = greyed and greyed[item];
            if button(labels[item] or item, id .. item, 0, 0, (why and 'busy') or (item == current and 'selected') or nil) then chosen = item; end
            if why and type(why) == 'string' then tip(why); end
        end
    end
    if chosen == current then chosen = nil; end
    if chosen ~= nil then X.clicked(); end   -- (1.83a)
    return chosen;
end

-- (1.82b, plans1) an item of a list that cannot be chosen now: drawn in the muted colour, the reason (why: a text, or true for
-- none) as its tooltip, and a click on it does nothing. (Not ImGui's own disabled look: a disabled item shows no tooltip
-- unless the binding passes a hover flag, and the reason is the point.) -> false (never chosen)
function X.greyedItem(label, selected, why, tip)
    local n = pushColors({ { 'ImGuiCol_Text', C.dim } });
    local ok, err = pcall(imgui.Selectable, label, selected);
    if n > 0 then imgui.PopStyleColor(n); end
    if not ok then error(err, 0); end
    if type(why) == 'string' then (tip or tooltip)(why); end
    return false;
end

-- ---------------------------------------------------------------- (1.82) a percentage: - [value] + and its special values
-- (1.82, 2026-12-16, Discord blitz / Jaymz / Dragus) Next pull at, Healer MP, Others MP, Ready HP and Rest in fights take
-- any value in the server's range, not only the ones a list had: "-" and "+" step by PCT_STEP, the box takes a typed
-- value, and a small list holds the special values (Off, Default, No wait). The command goes once the value settles:
-- Enter or leaving the box, a pick in the list, or PCT_SETTLE seconds after the last - / + click, so a row of clicks is
-- one chat line through the usual queue. Without a number box in this ImGui the old lists are drawn (X.pctCan).
-- spec: lo, hi = the server's range; min = the lowest value above 0 (Rest in fights 10: below that it is Off);
-- word(v) = the command's word for v; after(v) = the words shown after the control for v (nil: none);
-- specials = { { label, v, word, help } } (word: a value with a word of its own, e.g. 'default').
-- X.pct[id]: buf (the box), pending (the choice waiting to be sent), due, commit, editing, seenAt.
X.PCT_STEP, X.PCT_SETTLE, X.PCT_W = 5, 0.8, 96;
X.pct = {};
function X.pctCan() return has('InputInt') or has('InputText'); end
function X.pctClamp(spec, v)
    v = math.floor(tonumber(v) or 0);
    if v < spec.lo then v = spec.lo; end
    if v > spec.hi then v = spec.hi; end
    if spec.min and v > 0 and v < spec.min then v = spec.min; end
    return v;
end
-- one step up or down, on the grid of PCT_STEP (43 + = 45, 43 - = 40); below min is 0 (Off), from 0 up is min
function X.pctStepValue(spec, v, dir)
    local s = X.PCT_STEP;
    local n = dir > 0 and (math.floor(v / s) * s + s) or (math.ceil(v / s) * s - s);
    if spec.min and n > 0 and n < spec.min then n = dir > 0 and spec.min or 0; end
    return X.pctClamp(spec, n);
end
-- a choice waits to be sent: `delay` seconds from now (nil: at once). The same word as the server's value sends nothing.
function X.pctPick(id, spec, choice, delay, baseWord, commit)
    local st = X.pct[id];
    choice.word = choice.word or spec.word(choice.v);
    st.pending, st.due, st.commit, st.baseWord = choice, now() + (delay or 0), commit, baseWord;
    st.buf[1] = choice.v;
    if st.text then st.text[1] = tostring(choice.v); end
end
-- from pump(): a choice whose time has come is sent (not while its box is being typed in, if the box is still drawn)
function X.pctFlush(t)
    for _, st in pairs(X.pct) do
        if st.pending and t >= st.due and not (st.editing and t - (st.seenAt or 0) < 2) then
            local choice = st.pending;
            st.pending, st.due, st.editing = nil, nil, false;
            if choice.word ~= st.baseWord and st.commit then st.commit(choice); end
        end
    end
end
-- text with a '%' that is never read as a printf format (TextUnformatted, in a colour)
function X.plainText(color, text)
    if has('TextUnformatted') then
        local token = U.push(imgui, color and { { 'ImGuiCol_Text', color } } or nil);
        pcall(imgui.TextUnformatted, tostring(text));
        U.pop(imgui, token);
    else
        colorText(color, U.format_safe(text));
    end
end
-- the width the control needs (at the usual size, scaled), with the words after it
function X.pctWidth(after) return px(X.PCT_W) + (after and (X.textW(after) + X.sv(6)) or 0); end
-- draws - [value] + [v] and the words after it (`after`: the special value in force, or Rest in fights' band).
-- cur: the server's value; curWord: its command word (what sends nothing); commit(choice) sends and keeps the choice.
function X.pctControl(id, spec, cur, curWord, after, tip, commit)
    local st = X.pct[id];
    if st == nil then st = { buf = { cur } }; X.pct[id] = st; end
    st.seenAt = now();
    local shown = st.pending and st.pending.v or cur;
    if st.pending then after = st.pending.after or spec.after(st.pending.v); end
    if not st.editing then st.buf[1] = shown; if st.text then st.text[1] = tostring(shown); end end
    if button('-', id .. 'dn', 18, 0) then X.pctPick(id, spec, { v = X.pctStepValue(spec, shown, -1) }, X.PCT_SETTLE, curWord, commit); end
    tooltip(tip);
    imgui.SameLine(0, 2);
    if has('PushItemWidth') then imgui.PushItemWidth(px(34)); end
    local changed;
    if has('InputInt') then
        changed = imgui.InputInt('##' .. id .. 'v', st.buf, 0, 0);
    else
        st.text = st.text or { tostring(st.buf[1]) };
        changed = imgui.InputText('##' .. id .. 'v', st.text, 8);
        if changed then st.buf[1] = tonumber(tostring(st.text[1]):match('%-?%d+')) or st.buf[1]; end
    end
    if has('PopItemWidth') then imgui.PopItemWidth(); end
    local active = has('IsItemActive') and imgui.IsItemActive() == true;
    local done = has('IsItemDeactivatedAfterEdit') and imgui.IsItemDeactivatedAfterEdit() == true;
    tooltip(tip);
    if changed == true or done then
        -- (kept to the range when it is sent, not while it is typed: "5" on the way to "50" is not made 10)
        local raw, rawText = st.buf[1], st.text and st.text[1];
        local v = X.pctClamp(spec, raw);
        st.editing = active and not done;
        X.pctPick(id, spec, { v = v }, done and 0 or X.PCT_SETTLE, curWord, commit);
        if st.editing then st.buf[1] = raw; if st.text then st.text[1] = rawText; end end
    else
        st.editing = active;
    end
    imgui.SameLine(0, 2);
    if button('+', id .. 'up', 18, 0) then X.pctPick(id, spec, { v = X.pctStepValue(spec, shown, 1) }, X.PCT_SETTLE, curWord, commit); end
    tooltip(tip);
    -- the special values: a list with only its arrow (its preview is the value, for a binding that shows it)
    imgui.SameLine(0, 2);
    local picked;
    if has('BeginCombo') and has('Selectable') and has('EndCombo') then
        local flag = G('ImGuiComboFlags_NoPreview');
        if has('PushItemWidth') then imgui.PushItemWidth(px(flag and 20 or 60)); end
        if imgui.BeginCombo('##' .. id, after or (tostring(shown) .. '%'), flag or 0) then
            for _, s in ipairs(spec.specials) do
                if imgui.Selectable(s.label .. '##' .. id .. s.label, s.label == after) then picked = s; end
                if s.help then tooltip(s.help); end
            end
            imgui.EndCombo();
        end
        if has('PopItemWidth') then imgui.PopItemWidth(); end
    else
        for i, s in ipairs(spec.specials) do
            if i > 1 then imgui.SameLine(0, 2); end
            if button(s.label, id .. s.label, 0, 0, s.label == after and 'selected' or nil) then picked = s; end
        end
    end
    tooltip('Special values');
    if picked then X.pctPick(id, spec, { v = picked.v, word = picked.word, after = picked.label }, nil, curWord, commit); end
    if after then imgui.SameLine(0, 6); X.plainText(C.dim, after); tooltip(tip); end
end

local function bar(fraction, color, overlay, width)
    fraction = math.max(0, math.min(1, fraction or 0));
    if has('ProgressBar') then
        local n = pushColors({ { 'ImGuiCol_PlotHistogram', color } });
        imgui.ProgressBar(fraction, { px(width), px(20) }, overlay);
        if n > 0 then imgui.PopStyleColor(n); end
    else
        imgui.Text(overlay);
    end
end

local function beginChild(id, w, h, border, noScroll)
    if not has('BeginChild') then return true, false; end
    local flags = border and (G('ImGuiChildFlags_Borders') or G('ImGuiChildFlags_Border') or true) or 0;
    -- (1.32) A child without a border only holds things (the list the cards scroll in): it has no background of its
    -- own. It had the panel colour like a card, so the cards stood on a second see-through layer: the list was darker
    -- than the rows above it, most of all at a low menu opacity. ImGui paints a child's background when it begins.
    local clear = (not border) and U.push(imgui, { { 'ImGuiCol_ChildBg', { 0, 0, 0, 0 } } }) or nil;
    local open;
    if noScroll then
        local wflags = (G('ImGuiWindowFlags_NoScrollbar') or 0) + (G('ImGuiWindowFlags_NoScrollWithMouse') or 0);
        open = imgui.BeginChild(id, { px(w), px(h) }, flags, wflags);
    else
        open = imgui.BeginChild(id, { px(w), px(h) }, flags);
    end
    if clear then U.pop(imgui, clear); end
    return open, true;
end

local function endChild(began) if began and has('EndChild') then imgui.EndChild(); end end

local function heading(text)
    colorText(C.gold, text);
end

local function gap(px)
    if has('Dummy') then imgui.Dummy({ 0, px or 4 }); end
end

-- ---------------------------------------------------------------- Squad tab
local function campRow()
    local camp = S.camp;
    if camp == nil then return; end
    X.rowLabel('Camp');
    if button(camp.on and 'Move camp here' or 'Set camp here', 'campset', 124, 0, camp.on and 'on' or nil) then
        X.campSetOrMove(camp);
    end
    tooltip(camp.on and X.caps and X.caps.campmove and 'The camp moves to where you stand; the puller, the picks and Start / Pause stay'
        or 'Your squad holds this spot and fights whatever comes within 20 yalms of it');
    if camp.on then
        imgui.SameLine(0, 6);
        if button('Camp off', 'campoff', 84, 0) then campCommand('camp off'); camp.on = false; end
        tooltip('They follow you again');
    end
    local contentX = px(U.SIZE.labelCol);   -- (1.34) where this row's controls start: a wrapped group goes back to here
    X.fitAt(X.textW('Puller') + X.sv(8) + px(110), contentX, 14);
    dimText('Puller'); imgui.SameLine(0, 8);
    local names, current = { 'You' }, 'You';
    local tips = { You = 'You pull: bring monsters back to camp and the squad joins in' };
    for _, mate in ipairs(X.orderedMates()) do   -- (1.76, 2026-12-13, Discord blitz) in your call order, as the list
        if mate.out then
            names[#names + 1] = mate.name;
            if mate.slot == camp.puller then current = mate.name; end
        end
    end
    -- (1.17) the bot players in your party hold the camp too, and one of them can pull
    local botSet = {};
    for _, b in ipairs(camp.bots or {}) do
        names[#names + 1] = b; botSet[b] = true;
        tips[b] = b .. ' (bot player) pulls';
        if camp.botPuller == b then current = b; end
    end
    local pick = combo('camppuller', current, names, 110, tips);
    if pick then
        if pick == 'You' then
            campCommand('pull me'); camp.puller = 0; camp.botPuller = nil;
        elseif botSet[pick] then
            campCommand('pull ' .. pick); camp.puller = 0; camp.botPuller = pick;
        else
            for _, mate in ipairs(S.mates) do
                if mate.name == pick then campCommand('pull ' .. mate.slot); camp.puller = mate.slot; camp.botPuller = nil; end
            end
        end
        camp.on = true;
    end
    local someonePulls = camp.puller ~= 0 or camp.botPuller ~= nil;
    if camp.on and someonePulls then
        X.fitAt(px(72), contentX);
        -- (1.22) a new camp waits for Start before the first pull (squad.lua, from Jon Tanta's Squad Update)
        local fresh = camp.paused and (camp.pulls or 0) == 0;
        if button(camp.paused and (fresh and 'Start' or 'Resume') or 'Pause', 'camppause', 72, 0, camp.paused and 'selected' or nil) then
            campCommand(camp.paused and (fresh and 'camp start' or 'camp resume') or 'camp pause'); camp.paused = not camp.paused;
        end
        tooltip(camp.paused and (fresh and 'The puller starts pulling' or 'The puller goes back to pulling') or 'No new pulls (the squad still holds camp)');
    end
    if camp.on then
        -- (1.33) what the camp is doing now (campst), before the pull count; (1.34) measured, so it is never cut at the
        -- window's edge ("Paused, 0" was the end of "Paused, 0 pulls")
        local stateText = camp.state and X.CAMP_STATE[camp.state] or nil;
        local line = (stateText and (stateText .. ', ') or '') .. (camp.pulls == 1 and '1 pull' or (tostring(camp.pulls or 0) .. ' pulls'));
        X.fitAt(X.textW(line), contentX, 12);
        dimText(line);
        -- (1.52) what the puller waits for (campwait), on its own line under the row: "waiting for pops: no Exoray ..."
        if X.campWait and not camp.paused and camp.state ~= 'pulling' and camp.state ~= 'fighting' then
            X.lineAt(contentX);
            local waitText = (X.campWait:gsub('^w', 'W'));
            -- (1.55, 2026-12-03, Jolty, Marron Glace: "Message From Dear IMGUI ... Code uses SetCursorPos() ... to extend
            -- window/parent boundaries") fit and contentWidth are defined far below this function, so up here both names
            -- were nil: the line failed in every frame the puller waited, right after X.lineAt moved the cursor, and
            -- the window closed with nothing drawn at the new place. X.clip is fit; U.avail gives the width left.
            colorText(C.warn or C.gold, X.clip(waitText, math.max(px(200), (U.avail(imgui) or 0) - px(8))));
            tooltip(X.campWait .. '\n\nThe puller starts again by itself when this changes.');
        end
    end
    X.campSettings(camp, someonePulls, contentX);
    if camp.on and someonePulls then X.campPullKinds(camp, contentX, 'Pull'); end
end

-- what the mate pulls: any number of kinds of monster around the camp, each one toggles (1.82g: a callable of its own, for
-- the plans menu's Camp part too; word: the row's word)
-- (1.83g, plans) labelW: the plans path's label column (its control starts that far from the label's start); nil: as before
function X.campPullKinds(camp, contentX, word, labelW)
    if camp.kinds then
        X.lineAt(contentX);
        local x0 = X.cursorX();
        dimText(word);
        if labelW and x0 then imgui.SameLine(x0 + labelW, 0); else imgui.SameLine(0, 8); end
        local wants = camp.wants or {};
        local any = true;
        for _ in pairs(wants) do any = false; end
        local anyX = X.cursorX() or contentX;   -- (1.34) the kinds that do not fit this line start again under Anything
        if button('Anything', 'campany', 82, 0, any and 'selected' or nil) then
            campCommand('camp want any');
            camp.wants, camp.want, camp.wantList = {}, nil, {};
        end
        tooltip('Whatever is a good level for you, nearest first');
        for _, k in ipairs(camp.kinds) do
            if k.fits then
                local key = k.name:lower():gsub('_', ' ');
                -- (1.24) the count is how many are up right now; none up = all defeated and waiting to come back
                local label = string.format('%s lv%d%s %s', (k.name:gsub('_', ' ')), k.lo, k.hi ~= k.lo and ('-' .. k.hi) or '', k.count > 0 and ('x' .. k.count) or '(none up)');
                X.fitAt(X.textW(label) + X.sv(12), anyX);
                if button(label, 'campkind' .. k.name, 0, 0, wants[key] and 'selected' or nil) then
                    campCommand('camp want ' .. k.name);
                    wants[key] = (not wants[key]) and true or nil;
                    camp.wants = wants;
                    camp.want = next(wants) and 'picked' or nil;
                    X.campListToggle(camp, k.name, wants[key]);   -- (2026-12-16) the ordered list follows at once
                end
                tooltip(k.fits and 'Pick any number of kinds: click again to drop one' or 'Too strong for you');
            end
        end
        X.campPrio(camp, anyX);
    end
end

-- ---------------------------------------------------------------- (2026-12-16) camp pull priority and the Valor page
-- Discord blitz ("Camp pull priority") and Takabe (GoV/FoV). A server with squad_camp_prio.lua sends campprio; then the Pull
-- row gets two switches, Priority and Page bonus, and with Priority on the picked kinds in their order with up / down
-- (!squad camp want order <name> <place>). Both are a bonus in yalms on the puller's choice, not a strict order.
function X.campListToggle(camp, name, on)
    local list = camp.wantList or {};
    for i = #list, 1, -1 do
        if list[i]:lower():gsub('_', ' ') == name:lower():gsub('_', ' ') then table.remove(list, i); end
    end
    if on then table.insert(list, name); end
    camp.wantList = list;
end

function X.campMove(camp, from, to)
    local list = camp.wantList or {};
    local name = list[from];
    if name == nil or to < 1 or to > #list then return; end
    campCommand(string.format('camp want order %s %d', name, to));
    table.remove(list, from);
    table.insert(list, to, name);
end

function X.campPrio(camp, anyX)
    local pr = camp.prio;
    if pr == nil then return; end   -- (an older server: no campprio line, nothing to show)
    X.lineAt(anyX);
    -- (1.82g, the owner's picks from the command audit) on the plans path the two switches read "In list order" and "Page
    -- first"; the release's words otherwise
    local plans = X.plan ~= nil and X.plan.on();
    if button(plans and 'In list order' or 'Priority', 'campprio', 0, 0, pr.on and 'on' or nil) then
        campCommand('camp priority ' .. (pr.on and 'off' or 'on')); pr.on = not pr.on;
    end
    tooltip(plans and 'On: the puller prefers the kinds in the order of your list (a kind higher up counts as a few yalms closer, 8 per place, at most 24; a much closer monster still wins).\nOff: the nearest picked kind.\nChat: !squad camp priority on | off'
        or 'On: a picked kind higher on the list counts as a few yalms closer (8 per place, at most 24). A much closer monster still wins.\n\nOff: the nearest picked kind, as always.');
    local pageLabel = plans and 'Page first' or 'Page bonus';
    X.fitAt(X.textW(pageLabel) + X.sv(12), anyX);
    if button(pageLabel, 'camppage', 0, 0, pr.page and 'on' or nil) then
        campCommand('camp page ' .. (pr.page and 'off' or 'on')); pr.page = not pr.page;
    end
    tooltip(plans and 'On: with a Grounds or Fields of Valor page taken, a monster the page still needs is pulled first (it counts as 10 yalms closer).\nChat: !squad camp page on | off'
        or 'On: with a Grounds or Fields of Valor page taken, a monster the page still needs counts as 10 yalms closer.');
    local list = camp.wantList or {};
    if not pr.on or #list < 2 then return; end
    X.lineAt(anyX);
    dimText('Order'); imgui.SameLine(0, 6);
    local from, to;   -- (moved after the list is drawn: else the moved kind is drawn twice in this frame)
    for i, name in ipairs(list) do
        local label = string.format('%d. %s', i, (name:gsub('_', ' ')));
        if i > 1 then X.fitAt(X.textW(label) + X.sv(70), anyX); end
        dimText(label);
        if i > 1 then
            imgui.SameLine(0, 4);
            if button('^', 'campup' .. name, 22, 0) then from, to = i, i - 1; end
            tooltip('Higher on the list');
        end
        if i < #list then
            imgui.SameLine(0, 4);
            if button('v', 'campdown' .. name, 22, 0) then from, to = i, i + 1; end
            tooltip('Lower on the list');
        end
    end
    if from then X.campMove(camp, from, to); end
end

-- ---------------------------------------------------------------- (1.33) camp state, pull settings, the compact camp bar
-- Community feedback F5-F7 (2026-11-25). The server's campst line (squad.lua SQUAD_CAMPX) carries the camp's state and the two
-- pull settings, in each panel answer and by itself whenever the camp changes (a command, a click, the server's own pulls),
-- so the Camp row and the compact bar show what is true without a refresh. An older server sends no campst: no state word,
-- no pull settings, and the compact bar's toggle is not offered.
X.CAMP_STATE = { idle = 'Ready', pulling = 'Pulling', fighting = 'Fighting', paused = 'Paused', off = 'No camp' };
X.PULL_AT = { '0', '25', '40', '50', '60', '75' };
X.PULL_AT_LABEL = { ['0'] = 'Off', ['25'] = '25%', ['40'] = '40%', ['50'] = '50%', ['60'] = '60%', ['75'] = '75%' };
X.PULL_AT_HELP = {
    ['0'] = 'One monster at a time: the next pull starts after the fight (the default)',
    ['25'] = 'The puller fetches the next monster once this one is at 25% HP, if no link or pet is on the party and the puller is not the one it hits',
};
for _, k in ipairs({ '40', '50', '60', '75' }) do X.PULL_AT_HELP[k] = 'The same at ' .. k .. '% HP: earlier means more overlap'; end
X.HEALER_MP = { '0', '20', '30', '40', '50', '60', '80' };
X.HEALER_MP_LABEL = { ['0'] = 'Default', ['20'] = '20%', ['30'] = '30%', ['40'] = '40%', ['50'] = '50%', ['60'] = '60%', ['80'] = '80%' };
X.HEALER_MP_HELP = {
    ['0'] = 'Every mate with MP needs 30% MP before a pull (the default)',
};
for _, k in ipairs({ '20', '30', '40', '50', '60', '80' }) do
    X.HEALER_MP_HELP[k] = 'The healers need ' .. k .. '% MP, resting or not: you (or your second character) when your main job is '
        .. 'White Mage, and the mates with the Role Healer, else the White Mage mates. The other mates 30%. No healer: no change';
end

-- (1.52) Avoid links (squad.lua SQUAD_CAMPX.LINK_AVOID): 0 off, else yalms
X.LINKS = { '0', '8', '12', '16', '20', '25' };
X.LINKS_LABEL = { ['0'] = 'Off', ['8'] = '8 yalms', ['12'] = '12 yalms', ['16'] = '16 yalms', ['20'] = '20 yalms', ['25'] = '25 yalms' };
X.LINKS_HELP = {
    ['0'] = 'Prefer a monster standing alone; take one with others near it when nothing else is close (the default)',
    ['8'] = 'Never pull a monster with another one within 8 yalms of it',
    ['12'] = 'Never pull a monster with another one within 12 yalms of it',
    ['16'] = 'Never pull a monster with another one within 16 yalms of it',
    ['20'] = 'Never pull a monster with another one within 20 yalms of it (pulls can come much slower)',
    ['25'] = 'Never pull a monster with another one within 25 yalms of it (pulls can come much slower)',
};

-- (1.45) the puller's opener choices (squad.lua SQUAD_CAMPX.OPENERS)
X.OPENERS = { '0', '1', '2', '3' };
X.OPENER_WORD = { ['0'] = 'auto', ['1'] = 'ranged', ['2'] = 'spell', ['3'] = 'provoke' };
X.OPENER_LABEL = { ['0'] = 'Auto', ['1'] = 'Ranged', ['2'] = 'Spell', ['3'] = 'Provoke' };
X.OPENER_HELP = {
    ['0'] = 'A pull spell if the mate has one (Dia, a Bard song, a tier one nuke ...), else a shot with its ranged weapon (the default)',
    ['1'] = 'A shot with its bow, gun or throwing weapon; without one, as on Auto',
    ['2'] = 'Its pull spell; without one, as on Auto',
    ['3'] = 'Provoke (Warrior main or support job); without it, as on Auto',
};
-- (1.58, 2026-12-05) Ready HP: the HP everyone needs before a pull (!squad camp readyhp; 60 = the server's default)
X.READY_HP = { '0', '30', '40', '50', '60', '70', '80', '90' };
X.READY_HP_LABEL = { ['0'] = 'No wait' };
X.READY_HP_HELP = { ['0'] = 'The puller does not wait for anyone\'s HP before a pull' };
for _, k in ipairs({ '30', '40', '50', '60', '70', '80', '90' }) do
    X.READY_HP_LABEL[k] = k .. '%';
    X.READY_HP_HELP[k] = 'Before a pull everyone needs ' .. k .. '% HP (a player who rests is not waited for); while the camp waits, '
        .. 'a healer mate cures who is short' .. (k == '60' and ' (the default)' or '');
end
-- (1.60, 2026-12-06) Others MP: the MP the mates that are not healers need before a pull (!squad camp othersmp; 30 = the
-- server's default). The healers keep Healer MP.
X.OTHERS_MP = { '0', '10', '20', '30', '40', '50', '60', '70', '80' };
X.OTHERS_MP_LABEL = { ['0'] = 'No wait' };
X.OTHERS_MP_HELP = { ['0'] = 'The puller does not wait for the MP of mates that are not healers (a Bard, a Red Mage ...)' };
for _, k in ipairs({ '10', '20', '30', '40', '50', '60', '70', '80' }) do
    X.OTHERS_MP_LABEL[k] = k .. '%';
    X.OTHERS_MP_HELP[k] = 'Before a pull every mate with MP that is not a healer needs ' .. k .. '% MP' .. (k == '30' and ' (the default)' or '');
end
-- (1.82, 2026-12-16) the same settings as - [value] + (X.pctControl), in the server's ranges (squad.lua !squad camp pullat
-- 0-90, healermp / othersmp / readyhp 0-100), with the words the lists above send. Others MP and Ready HP also offer
-- Default (the server's own value: SQUAD_CAMPX.READY_MP 30 / READY_HP 60).
X.OTHERS_MP_DEFAULT, X.READY_HP_DEFAULT = 30, 60;
X.PCT_SPEC = {
    pullat = { lo = 0, hi = 90, word = function(v) return v == 0 and 'off' or tostring(v); end,
               after = function(v) return v == 0 and 'Off' or nil; end,
               specials = { { label = 'Off', v = 0, help = X.PULL_AT_HELP['0'] } } },
    healermp = { lo = 0, hi = 100, word = function(v) return v == 0 and 'default' or tostring(v); end,
                 after = function(v) return v == 0 and 'Default' or nil; end,
                 specials = { { label = 'Default', v = 0, help = X.HEALER_MP_HELP['0'] } } },
    othersmp = { lo = 0, hi = 100, word = function(v) return tostring(v); end,
                 after = function(v) return v == 0 and 'No wait' or nil; end,
                 specials = { { label = 'No wait', v = 0, help = X.OTHERS_MP_HELP['0'] },
                              { label = 'Default', v = X.OTHERS_MP_DEFAULT, word = 'default', help = 'The server\'s own value: '
                                .. X.OTHERS_MP_DEFAULT .. '% MP' } } },
    readyhp = { lo = 0, hi = 100, word = function(v) return tostring(v); end,
                after = function(v) return v == 0 and 'No wait' or nil; end,
                specials = { { label = 'No wait', v = 0, help = X.READY_HP_HELP['0'] },
                             { label = 'Default', v = X.READY_HP_DEFAULT, word = 'default', help = 'The server\'s own value: '
                               .. X.READY_HP_DEFAULT .. '% HP' } } },
};

-- (1.58) the puller's Opener spell: '0' = the usual list, else a spell id from the pullspells lines
X.pullSpellParts = nil;
function X.parsePullSpells(part, parts, list)
    if parts == 0 then X.pullSpells = {}; X.pullSpellParts = nil; return; end
    if part == 1 then X.pullSpellParts = {}; end
    if X.pullSpellParts == nil then return; end   -- (a part came without its first one: wait for the next full list)
    for id, name in tostring(list):gmatch('(%d+)=([^;]+)') do
        X.pullSpellParts[#X.pullSpellParts + 1] = { id = tonumber(id), name = name };
    end
    if part >= parts then X.pullSpells = X.pullSpellParts; X.pullSpellParts = nil; end
end

-- the keys, labels and help of the Opener spell list (the chosen spell stays listed when the mate no longer knows it)
function X.pullSpellChoices(cur)
    local keys, labels, help = { '0' }, { ['0'] = 'Auto' }, {
        ['0'] = 'The usual list: a Bard\'s Elegy or Requiem, then Dia, Bio, Poison, a tier one nuke' };
    X.pullSpellWord = {};
    for _, s in ipairs(X.pullSpells or {}) do
        local k = tostring(s.id);
        if labels[k] == nil then
            -- (the server's names are the database's: foe_requiem_ii -> Foe Requiem II)
            local pretty = s.name:gsub('_', ' '):gsub('(%a)(%w*)', function(a, b)
                return (b:match('^[ivx]+$') and (a .. b):upper() or (a:upper() .. b)) end);
            keys[#keys + 1] = k; labels[k] = pretty; X.pullSpellWord[k] = s.name:gsub('%s+', '_');
            help[k] = pretty .. ' when it is ready; else the usual list';
        end
    end
    if labels[cur] == nil then
        keys[#keys + 1] = cur; labels[cur] = 'Spell #' .. cur;
        help[cur] = 'Chosen with the command; this mate does not know it now, so it opens from the usual list';
    end
    return keys, labels, help;
end

-- (1.37, F23) pull search range choices (!squad camp range 10-500; 60 = the server's default)
X.PULL_RANGES = { '30', '45', '60', '90', '120', '200' };
-- (1.66) the camp's Fight radius
X.FIGHT_RADII = { '5', '10', '15', '20' };
X.FIGHT_RADIUS_LABEL = { ['5'] = '5 yalms', ['10'] = '10 yalms', ['15'] = '15 yalms', ['20'] = '20 yalms (default)' };
X.FIGHT_RADIUS_HELP = { ['5'] = 'The fight stays on the camp spot', ['10'] = 'A short way out', ['15'] = 'A little tighter than usual', ['20'] = 'As it always was' };
X.PULL_RANGE_LABEL = { ['30'] = '30 yalms', ['45'] = '45 yalms', ['60'] = '60 yalms', ['90'] = '90 yalms', ['120'] = '120 yalms',
                       ['200'] = '200 yalms' };
X.PULL_RANGE_HELP = { ['60'] = 'The default: your own area, not the far side of the zone' };

function X.campSt(st)
    local function apply(camp)
        camp.on, camp.paused, camp.pulls, camp.state = st.on, st.paused, st.pulls, st.state;
        camp.pullAt, camp.healerMp = st.pullAt, st.healerMp;
    end
    if S.incomingCamp then apply(S.incomingCamp); return; end
    if S.camp then
        apply(S.camp);
    elseif st.on then
        S.camp = { on = true, puller = 0 };
        apply(S.camp);
        ask(1);   -- (the puller and the kinds come with a full answer)
    end
end

-- Set camp here / Move camp here. A server that can move a camp (cap|campmove) keeps the puller, the picks and Start / Pause;
-- an older one sets a new camp, as before.
function X.campSetOrMove(camp)
    if camp.on and X.caps and X.caps.campmove then campCommand('camp move'); else campCommand('camp'); end
    camp.on = true;
end

function X.campSettings(camp, someonePulls, contentX)
    if not camp.on or camp.pullAt == nil then return; end   -- (an older server: no campst, nothing to show)
    contentX = contentX or px(U.SIZE.labelCol);
    X.lineAt(contentX);   -- (1.34) under the Camp row's controls, not at the window's edge
    local first = true;
    if someonePulls then
        -- (1.34) each label with its list is one group: it moves to the next line whole, back under the first one
        -- (1.82) with a number box: - [value] + and the special values (X.pctControl), else the lists as before
        local pct = X.pctCan();
        if pct then
            local sp, v = X.PCT_SPEC.pullat, camp.pullAt or 0;
            dimText('Next pull at'); imgui.SameLine(0, 6);
            X.pctControl('camppullat', sp, v, sp.word(v), sp.after(v),
                'Enemy HP at which the puller fetches the next monster while the squad finishes this one (0-90, Off: one at a time)',
                function(c) campCommand('camp pullat ' .. c.word); camp.pullAt = c.v; end);
            sp, v = X.PCT_SPEC.healermp, camp.healerMp or 0;
            X.fitAt(X.textW('Healer MP') + X.sv(6) + X.pctWidth(sp.after(v)), contentX, 12);
            dimText('Healer MP'); imgui.SameLine(0, 6);
            X.pctControl('camphealermp', sp, v, sp.word(v), sp.after(v),
                'MP the healers need before the next pull (0-100, Default: as the other mates)',
                function(c) campCommand('camp healermp ' .. c.word); camp.healerMp = c.v; end);
        else
            local at = tostring(camp.pullAt or 0);
            if X.PULL_AT_LABEL[at] == nil then X.PULL_AT_LABEL[at] = at .. '%'; end
            dimText('Next pull at'); imgui.SameLine(0, 6);
            local pick = combo('camppullat', at, X.PULL_AT, 70, X.PULL_AT_HELP, nil, X.PULL_AT_LABEL);
            if pick then campCommand('camp pullat ' .. (pick == '0' and 'off' or pick)); camp.pullAt = tonumber(pick); end
            tooltip('Enemy HP at which the puller fetches the next monster while the squad finishes this one');
            local mp = tostring(camp.healerMp or 0);
            if X.HEALER_MP_LABEL[mp] == nil then X.HEALER_MP_LABEL[mp] = mp .. '%'; end
            X.fitAt(X.textW('Healer MP') + X.sv(6) + px(80), contentX, 12);
            dimText('Healer MP'); imgui.SameLine(0, 6);
            local pickMp = combo('camphealermp', mp, X.HEALER_MP, 80, X.HEALER_MP_HELP, nil, X.HEALER_MP_LABEL);
            if pickMp then campCommand('camp healermp ' .. (pickMp == '0' and 'default' or pickMp)); camp.healerMp = tonumber(pickMp); end
            tooltip('MP the healers need before the next pull');
        end
        -- (1.60, 2026-12-06, Discord tealeah_) Others MP (!squad camp othersmp; cap othersmp)
        if pct and X.caps and X.caps.othersmp and X.campOthersMp ~= nil then
            local sp, v = X.PCT_SPEC.othersmp, X.campOthersMp;
            local after = sp.after(v) or (not X.campOthersOwn and 'Default' or nil);
            X.fitAt(X.textW('Others MP') + X.sv(6) + X.pctWidth(after), contentX, 12);
            dimText('Others MP'); imgui.SameLine(0, 6);
            X.pctControl('campothersmp', sp, v, X.campOthersOwn and sp.word(v) or 'default', after,
                'MP the other mates (not the healers) need before the next pull (0-100, No wait: 0)',
                function(c) campCommand('camp othersmp ' .. c.word); X.campOthersMp = c.v; X.campOthersOwn = c.word ~= 'default'; end);
        elseif X.caps and X.caps.othersmp and X.campOthersMp ~= nil then
            local omp = tostring(X.campOthersMp);
            local list = {};
            for _, v in ipairs(X.OTHERS_MP) do list[#list + 1] = v; end
            local listed = false;
            for _, v in ipairs(list) do listed = listed or v == omp; end
            if not listed then list[#list + 1] = omp; X.OTHERS_MP_LABEL[omp] = omp .. '%'; end   -- (a value from the command stays selectable)
            X.fitAt(X.textW('Others MP') + X.sv(6) + px(80), contentX, 12);
            dimText('Others MP'); imgui.SameLine(0, 6);
            local pickO = combo('campothersmp', omp, list, 80, X.OTHERS_MP_HELP, nil, X.OTHERS_MP_LABEL);
            if pickO and pickO ~= omp then campCommand('camp othersmp ' .. pickO); X.campOthersMp = tonumber(pickO); X.campOthersOwn = true; end
            tooltip('MP the other mates (not the healers) need before the next pull');
        end
        -- (1.58, 2026-12-05, Discord Jaymz) Ready HP (!squad camp readyhp; cap readyhp)
        if pct and X.caps and X.caps.readyhp and X.campReadyHp ~= nil then
            local sp, v = X.PCT_SPEC.readyhp, X.campReadyHp;
            local after = sp.after(v) or (not X.campReadyOwn and 'Default' or nil);
            X.fitAt(X.textW('Ready HP') + X.sv(6) + X.pctWidth(after), contentX, 12);
            dimText('Ready HP'); imgui.SameLine(0, 6);
            X.pctControl('campreadyhp', sp, v, X.campReadyOwn and sp.word(v) or 'default', after,
                'HP everyone needs before the next pull; a healer mate cures who is short (0-100, No wait: 0)',
                function(c) campCommand('camp readyhp ' .. c.word); X.campReadyHp = c.v; X.campReadyOwn = c.word ~= 'default'; end);
        elseif X.caps and X.caps.readyhp and X.campReadyHp ~= nil then
            local hp = tostring(X.campReadyHp);
            if X.READY_HP_LABEL[hp] == nil then X.READY_HP_LABEL[hp] = hp .. '%'; end
            local list = {};
            for _, v in ipairs(X.READY_HP) do list[#list + 1] = v; end
            local listed = false;
            for _, v in ipairs(list) do listed = listed or v == hp; end
            if not listed then list[#list + 1] = hp; end   -- (a value from the command stays selectable)
            X.fitAt(X.textW('Ready HP') + X.sv(6) + px(80), contentX, 12);
            dimText('Ready HP'); imgui.SameLine(0, 6);
            local pickHp = combo('campreadyhp', hp, list, 80, X.READY_HP_HELP, nil, X.READY_HP_LABEL);
            if pickHp and pickHp ~= hp then campCommand('camp readyhp ' .. pickHp); X.campReadyHp = tonumber(pickHp); X.campReadyOwn = true; end
            tooltip('HP everyone needs before the next pull; a healer mate cures who is short');
        end
        first = false;
    end
    -- (1.45, Discord Josh / FalconX51) how a mate puller opens on its monster (!squad camp opener, kept per mate; cap pullopener).
    -- Not for you or a bot player as the puller. What the mate cannot do (no ranged weapon, no pull spell, no Provoke) the
    -- server opens as on Auto.
    if someonePulls and (camp.puller or 0) ~= 0 and X.caps and X.caps.pullopener then
        local cur = tostring(camp.opener or 0);
        X.fitAt(X.textW('Opener') + X.sv(6) + px(84), contentX, 12);
        dimText('Opener'); imgui.SameLine(0, 6);
        local pickO = combo('campopener', cur, X.OPENERS, 84, X.OPENER_HELP, nil, X.OPENER_LABEL);
        if pickO and pickO ~= cur then campCommand('camp opener ' .. X.OPENER_WORD[pickO]); camp.opener = tonumber(pickO); end
        tooltip('How the puller opens on the monster it goes for. Kept for this mate.');
        -- (1.58, 2026-12-05, Discord Jaymz) with Opener Spell: which spell (!squad camp opener spell <name>; cap pullspell)
        if (camp.opener or 0) == 2 and X.caps.pullspell then
            local curS = tostring(X.pullSpell or 0);
            local keys, labels, help = X.pullSpellChoices(curS);
            X.fitAt(X.textW('Spell') + X.sv(6) + px(130), contentX, 12);
            dimText('Spell'); imgui.SameLine(0, 6);
            local pickS = combo('camppullspell', curS, keys, 130, help, nil, labels);
            if pickS and pickS ~= curS then
                campCommand('camp opener spell ' .. (pickS == '0' and 'auto' or X.pullSpellWord[pickS] or ('#' .. pickS)));
                X.pullSpell = tonumber(pickS);
            end
            tooltip('The spell the puller opens with, when it is ready. Kept for this mate.');
        end
        first = false;
    end    -- (1.37, F23) the pull search range: how far from the camp the puller looks for a monster (!squad camp range). The value
    -- shown is the server's (camprange line); a value set with the command shows as it is. Not the camp's fight reach.
    local range = camp.range or (X.lastRange and X.lastRange.range);
    if someonePulls and range ~= nil then
        local cur = tostring(range);
        if X.PULL_RANGE_LABEL[cur] == nil then X.PULL_RANGE_LABEL[cur] = cur .. ' yalms'; end
        local list = {};
        for _, v in ipairs(X.PULL_RANGES) do list[#list + 1] = v; end
        local listed = false;
        for _, v in ipairs(list) do listed = listed or v == cur; end
        if not listed then list[#list + 1] = cur; end   -- (a custom value from the command stays selectable)
        X.fitAt(X.textW('Pull range') + X.sv(6) + px(96), contentX, 12);
        dimText('Pull range'); imgui.SameLine(0, 6);
        local pickR = combo('camprange', cur, list, 96, X.PULL_RANGE_HELP, nil, X.PULL_RANGE_LABEL);
        if pickR and pickR ~= cur then campCommand('camp range ' .. pickR); camp.range = tonumber(pickR); end
        tooltip('How far from the camp the puller looks for a monster to pull (measured flat from the camp, not counting monsters '
            .. 'far above or below). The squad still fights only what comes within 20 yalms of the camp. 60 is the default.');
        first = false;
    end
    -- (1.66, 2026-12-08, owner S1) Fight radius: how far from the camp spot the mates fight a monster (!squad camp fight)
    if X.campFight ~= nil then
        local cur = tostring(X.campFight);
        if X.FIGHT_RADIUS_LABEL[cur] == nil then X.FIGHT_RADIUS_LABEL[cur] = cur .. ' yalms'; end
        local list = {};
        for _, v in ipairs(X.FIGHT_RADII) do list[#list + 1] = v; end
        local listed = false;
        for _, v in ipairs(list) do listed = listed or v == cur; end
        if not listed then list[#list + 1] = cur; end   -- (a value from the command stays selectable)
        X.fitAt(X.textW('Fight radius') + X.sv(6) + px(96), contentX, 12);
        dimText('Fight radius'); imgui.SameLine(0, 6);
        local pickF = combo('campfight', cur, list, 96, X.FIGHT_RADIUS_HELP, nil, X.FIGHT_RADIUS_LABEL);
        if pickF and pickF ~= cur then campCommand('camp fight ' .. pickF); X.campFight = tonumber(pickF); end
        tooltip('How far from the camp spot your mates fight a monster. A small radius keeps the fight on the spot: the puller '
            .. 'brings the monster all the way in before the others start on it. 20 is the default (as it always was).\n'
            .. 'Mind: a monster that stops farther out than this (one that casts or shoots from a distance) is not fought until it comes closer.');
        first = false;
    end
    -- (1.52, 2026-12-03, Discord Fishsticks; the owner: a choice, it can slow pulls) Avoid links: never pull a monster with another
    -- one that close to it (!squad camp avoidlinks; cap avoidlinks)
    if someonePulls and X.caps and X.caps.avoidlinks and X.campLinks ~= nil then
        local cur = tostring(X.campLinks);
        if X.LINKS_LABEL[cur] == nil then X.LINKS_LABEL[cur] = cur .. ' yalms'; end
        X.fitAt(X.textW('Avoid links') + X.sv(6) + px(96), contentX, 12);
        dimText('Avoid links'); imgui.SameLine(0, 6);
        local pickL = combo('camplinks', cur, X.LINKS, 96, X.LINKS_HELP, nil, X.LINKS_LABEL);
        if pickL and pickL ~= cur then campCommand('camp avoidlinks ' .. (pickL == '0' and 'off' or pickL)); X.campLinks = tonumber(pickL); end
        tooltip('Off: the puller prefers a monster standing alone, but takes one with others near it when nothing else is close.\n'
            .. 'A distance: it never pulls a monster with another one that close (they could link). Fewer monsters qualify, so pulls can come slower.');
        first = false;
    end
    -- (1.82g) on the plans path the camp's buttons are the orders bar's Camp row: no camp bar toggle here
    if X.plan ~= nil and X.plan.on() then return; end
    local compact = S.cfg.camp_compact == 'true';
    local barLabel = compact and 'Hide camp bar' or 'Camp bar';
    if not first then X.fitAt(X.textW(barLabel) + X.sv(12), contentX, 12); end
    if button(barLabel, 'campbar', 0, 0, compact and 'selected' or nil) then
        setCfg('camp_compact', compact and 'false' or 'true');
    end
    tooltip('A small window with the camp\'s state and its Start / Pause, Camp on / off and Move buttons, open while you play');
end

-- (1.37, F24) the compact camp bar keeps one width at the menu's Size: room for the widest state word and the widest row of
-- buttons any camp state shows, so the buttons stay where they are (and inside the screen) as the camp goes from Ready to
-- Pulling to Paused or No camp. textW / px / sv: the measures of the window's font and Size (testable without ImGui).
-- Returns the state column's width, the window's width, and where the buttons start (from the window's left edge).
X.CAMP_BAR_ROWS = {
    { { 'Start', 66 }, { 'Move here', 76 }, { 'Camp off', 70 } },   -- (Resume / Pause have the same width as Start)
    { { 'Move here', 76 }, { 'Camp off', 70 } },
    { { 'Set camp here', 104 } },
};
function X.campBarLayout(textW, pxF, svF)
    local stateW = 0;
    for _, label in pairs(X.CAMP_STATE) do stateW = math.max(stateW, textW(label)); end
    local rowW = 0;
    for _, row in ipairs(X.CAMP_BAR_ROWS) do
        local w = 0;
        for i, b in ipairs(row) do
            -- a button is as wide as asked, or its text and padding when that is wider (ImGui grows it)
            w = w + math.max(pxF(b[2]), textW(b[1]) + 2 * svF(4)) + (i > 1 and svF(4) or 0);
        end
        rowW = math.max(rowW, w);
    end
    local pad, gap = svF(8), svF(10);
    local buttonsX = pad + stateW + gap;
    return stateW, buttonsX + rowW + pad, buttonsX;
end

-- the compact camp bar: its own small window, shown while it is switched on and the server said what the camp is doing
function X.campBar()
    if S.cfg.camp_compact ~= 'true' or not X.inWorld() then return; end
    local camp = S.camp;
    if camp == nil or camp.pullAt == nil then return; end
    -- (the server tells the menu about changes for 30 minutes after the last panel answer: ask once in a while so the bar
    --  keeps following while the menu itself stays closed)
    if not S.open[1] and now() - (S.lastAsk or 0) > 600 then ask(0); end
    local flags = 0;
    for _, name in ipairs({ 'ImGuiWindowFlags_NoResize', 'ImGuiWindowFlags_NoScrollbar', 'ImGuiWindowFlags_NoCollapse',
                            'ImGuiWindowFlags_AlwaysAutoResize', 'ImGuiWindowFlags_NoFocusOnAppearing' }) do
        flags = flags + (G(name) or 0);
    end
    if has('SetNextWindowPos') then imgui.SetNextWindowPos({ 240, 240 }, G('ImGuiCond_FirstUseEver') or 4); end
    -- (1.37, F24) the width measured last frame at this Size (the first frame sizes itself, then it stays)
    local barKey = tostring(userScale());
    local barW = X.campBarW and X.campBarW[barKey];
    if barW then pcall(X.sizeLimits, barW, 0, barW, 4096); end
    local token = U.push(imgui, X.menu.window, X.vars());   -- (the menu's theme and metrics; popped again below)
    local open = { true };
    local fontPushed = X.pushFont();   -- (1.34) the text at this Size, laid out for it (see X.pushFont)
    local shown = imgui.Begin('Camp###sm_campbar', open, flags);
    local ok, err = pcall(function ()
        if not shown then return; end
        scaleWindow();
        local _, totalW, buttonsX = X.campBarLayout(X.textW, px, X.sv);
        X.campBarW = X.campBarW or {};
        X.campBarW[barKey] = totalW;
        local state = camp.on and (camp.paused and 'paused' or camp.state or 'idle') or 'off';
        colorText(state == 'fighting' and C.warn or (state == 'pulling' and C.good or C.dim), X.CAMP_STATE[state] or state);
        imgui.SameLine(buttonsX, 0);   -- (1.37, F24) the buttons always start here, whatever the state word
        if camp.on then
            local someonePulls = camp.puller ~= 0 or camp.botPuller ~= nil;
            if someonePulls then
                local fresh = camp.paused and (camp.pulls or 0) == 0;
                if button(camp.paused and (fresh and 'Start' or 'Resume') or 'Pause', 'barpause', 66, 0, camp.paused and 'selected' or nil) then
                    campCommand(camp.paused and (fresh and 'camp start' or 'camp resume') or 'camp pause'); camp.paused = not camp.paused;
                end
                tooltip(camp.paused and 'The puller starts pulling' or 'No new pulls (the squad still holds camp)');
                imgui.SameLine(0, 4);
            end
            if button('Move here', 'barmove', 76, 0) then X.campSetOrMove(camp); end
            tooltip('The camp moves to where you stand');
            imgui.SameLine(0, 4);
            if button('Camp off', 'baroff', 70, 0) then campCommand('camp off'); camp.on = false; end
            tooltip('They follow you again');
        else
            if button('Set camp here', 'barset', 104, 0) then campCommand('camp'); camp.on = true; end
            tooltip('Your squad holds this spot and fights whatever comes within 20 yalms of it');
        end
    end);
    S.scaledNow = false;
    imgui.End();
    X.popFont(fontPushed);
    U.pop(imgui, token);
    if not open[1] then setCfg('camp_compact', 'false'); end
    if not ok then error(err, 0); end
end

-- ---------------------------------------------------------------- the Style row (range, weapon skills) and body size
local RANGES = { 'auto', 'melee', 'mid', 'far' };   -- (an older server: these four only)
-- (1.44) more steps when the server has them (cap range7): close 6, near 10, long 18 yalms. The server stores a number per
-- mate (1 melee, 2 mid, 3 far kept their meaning; 4 close, 5 near, 6 long) and the list shows them by distance.
X.RANGES7     = { 'auto', 'melee', 'close', 'near', 'mid', 'long', 'far' };
X.RANGE_VALUE = { auto = 0, melee = 1, mid = 2, far = 3, close = 4, near = 5, long = 6 };
X.RANGE_NAME  = { [0] = 'auto', 'melee', 'mid', 'far', 'close', 'near', 'long' };
function X.rangeList() return (X.caps and X.caps.range7) and X.RANGES7 or RANGES; end
local RANGE_HELP = {
    auto  = 'The usual distance for the job it has now: a White Mage and a Black Mage stand still at casting distance, a Ranger at long range, every other job in melee. It follows a job change',
    melee = 'Stands next to the monster',
    close = 'Stands about 6 yalms from the monster, just behind the melee (healers, Bards, Corsairs near the party)',
    near  = 'Stands about 10 yalms from the monster, out of most melee area attacks',
    mid   = 'Stands about 15 yalms from the monster',
    long  = 'Stands about 18 yalms from the monster',
    far   = 'Stands about 20 yalms from the monster (songs and rolls reach 20 yalms from the mate: the party may be at the edge)',
};
-- (1.90) where a New mate stands with Range auto: yalms from the monster (as squadplan_rows.lua R.JOB_DEFAULTS; the server:
-- bots_party.lua P.stayBack, bots.lua xi.bots.CASTER). A job that is not here goes into melee. A Classic mate: RANGE_HELP.auto
X.NEW_AUTO_RANGE = { WHM = 15, BLM = 15, SMN = 15, BRD = 14, SCH = 14, RNG = 12, COR = 10, RDM = 9 };
X.RANGE_HELP_NEW = setmetatable({
    auto = 'The usual distance for the job it has now. White Mage, Black Mage and Summoner: 15 yalms from the monster, Bard 14, Ranger 12, '
        .. 'Corsair 10, Red Mage 9. Most other jobs go into melee. Choose melee for a Bard or a Corsair that should fight up close. It follows a job change',
}, { __index = RANGE_HELP });
function X.newMates() return X.body ~= nil and X.body.mode == 'new'; end
local WS_WHEN = { 'chain', '1000', '1500', '2000', '2500', '3000' };
local WS_WHEN_HELP = {
    chain  = 'Times its weapon skills to skillchain with the party (the default)',
    ['1000'] = 'Weapon skills as soon as it has 1000 TP',
    ['1500'] = 'Waits for 1500 TP',
    ['2000'] = 'Waits for 2000 TP',
    ['2500'] = 'Waits for 2500 TP',
    ['3000'] = 'Waits for 3000 TP (strongest hits, fewest of them)',
};
local SIZES = { 'small', 'medium', 'large' };

local function wsKey(name) return tostring(name or ''):lower():gsub('[^%w]', ''); end

-- !squad ws <slot> <when> <which>: the server wants both, so the part not being changed is sent as it is now
local function setWs(mate, opt, when, which)
    when = when or ((opt.tp or 0) > 0 and tostring(opt.tp) or 'chain');
    which = which or opt.ws or 'best';
    changeMate(mate, 'ws', when .. ' ' .. (which == 'best' and 'best' or which:gsub(' ', '_')));
    opt.tp = when == 'chain' and 0 or tonumber(when);
    opt.ws = which ~= 'best' and which or nil;
end

-- (1.30) Range in the first column, the two weapon skill controls together in the second (under Role and Mode)
local function styleRow(mate, opt)
    dimText('Range'); imgui.SameLine(px(X.COL.setLabel), 0);
    -- (1.64) "auto" says what it means for the job the mate has now; Range alone decides where a mate stands
    local range = combo('range' .. mate.slot, X.RANGE_NAME[opt.range or 0] or 'auto', X.rangeList(), 120, X.newMates() and X.RANGE_HELP_NEW or RANGE_HELP, nil,   -- (1.65: as wide as the rows below)
        { auto = 'auto (' .. X.autoRangeText(mate.main, X.newMates()) .. ')' });
    if range then
        changeMate(mate, 'range', range);
        opt.range = X.RANGE_VALUE[range] or 0;
    end
    -- (1.64) weapon skills only by rules (cap wsrules): when and which weapon skill are rules of the mate's Rule Set
    if X.caps and X.caps.wsrules then return; end
    local stayed = X.column2(290);
    dimText('WS at'); imgui.SameLine(px(stayed and X.COL.secondCtl or X.COL.setLabel), 0);
    local when = combo('wswhen' .. mate.slot, (opt.tp or 0) > 0 and tostring(opt.tp) or 'chain', WS_WHEN, 80, WS_WHEN_HELP);
    if when then setWs(mate, opt, when, nil); end
    imgui.SameLine(0, 6);
    local items, current = { 'best' }, 'best';
    for _, name in ipairs(opt.list or {}) do
        items[#items + 1] = name;
        if opt.ws and wsKey(name) == wsKey(opt.ws) then current = name; end
    end
    if opt.ws and current == 'best' then items[#items + 1] = opt.ws; current = opt.ws; end
    local which = combo('wswhich' .. mate.slot, current, items, 150);
    if which then setWs(mate, opt, nil, which); end
    tooltip(#(opt.list or {}) > 0 and 'Which weapon skill it uses: "best" picks its strongest one'
        or 'Which weapon skill it uses. Call this mate to see the ones it can use now.');
end

-- (1.35) Position: where the mate stands in a fight (!squad position <slot> normal | behind | ta). It takes effect at once,
-- also for a mate that is out, so it leaves no "Apply" behind. Offered when the server says cap|...,matepos.
X.POSITIONS = { 'normal', 'behind', 'ta' };
-- (1.52, 2026-12-03, Discord Phenomffxi) With you: next to you in a fight (cap withyou); its stored number is 3
X.POSITIONS4 = { 'normal', 'behind', 'ta', 'withyou', 'tank' };
-- (1.68, 2026-12-10, Discord Frost) Behind tank: its stored number is 4 (cap behindtank)
function X.positionList()
    local list = {};
    for _, p in ipairs(X.POSITIONS4) do
        if (p ~= 'withyou' or (X.caps and X.caps.withyou)) and (p ~= 'tank' or (X.caps and X.caps.behindtank)) then list[#list + 1] = p; end
    end
    return list;
end
X.POSITION_LABEL = { normal = 'Normal', behind = 'Behind enemy', ta = 'TA partner', withyou = 'With you', tank = 'Behind tank' };
X.POSITION_HELP = {
    tank = 'Stands behind the tank, on the line from the monster through the one it attacks. If this mate pulls the hate '
        .. '(a magic burst), the monster turns only a little, so the tank and anyone at its flanks stay in place. Best with '
        .. 'Range close: from far away the monster still walks past the tank. A melee mate stands at the tank\'s side.',
    withyou = 'Stays next to you in a fight instead of by the monster: out of a breath attack or a spiked area you keep '
        .. 'away from. A melee mate only swings when the monster is within its reach from there.',
    normal = 'Stands where its job usually stands',
    behind = 'Stands on the monster\'s back side: melee next to it, casters and ranged at their distance. Several mates '
        .. 'with this share the space behind it, each on its own spot. Out of breath and cone attacks, but some monsters '
        .. 'hit what is behind them (tails).',
    ta = 'Stands right behind the monster, turned towards you (up to 60 degrees to either side): when you are a Thief '
        .. 'anywhere behind the monster, this mate is in line for your Trick Attack (and takes the hate it moves). '
        .. 'One mate takes this spot; others set to it stand behind.',
};
-- (1.37, F18) Rest in fights: below this MP % the mate may sit out a fight (nothing attacking it) and rest; Off = as before.
-- It takes effect at once (!squad restfight <slot> off | <n>). Offered when the server says cap|...,restfight.
X.REST_FIGHT = { '0', '20', '30', '40', '50', '60' };
X.REST_FIGHT_LABEL = { ['0'] = 'Off', ['20'] = 'MP < 20%', ['30'] = 'MP < 30%', ['40'] = 'MP < 40%', ['50'] = 'MP < 50%', ['60'] = 'MP < 60%' };
X.REST_FIGHT_HELP = { ['0'] = 'Fights through, as before (the default)' };
-- (1.82, 2026-12-16) the server's band (squad.lua SQUAD_F18.BAND): a resting mate is up again at the setting + this much MP
X.REST_FIGHT_BAND = 20;
X.REST_FIGHT_SPEC = { lo = 0, hi = 90, min = 10, word = function(v) return v == 0 and 'off' or tostring(v); end,
    after = function(v)
        if v == 0 then return 'Off'; end
        return string.format('rests < %d%%, up at %d%%', v, math.min(100, v + X.REST_FIGHT_BAND));
    end,
    specials = { { label = 'Off', v = 0, help = X.REST_FIGHT_HELP['0'] } } };
for _, k in ipairs({ '20', '30', '40', '50', '60' }) do
    X.REST_FIGHT_HELP[k] = 'Below ' .. k .. '% MP, with nothing attacking it, it stays out of the fight and rests (first recovery '
        .. 'after 20 s, then every 10 s). Up again at ' .. math.min(100, tonumber(k) + X.REST_FIGHT_BAND) .. '% MP, when hit or moved, when you go '
        .. 'away, or when the fight ends. Only Gambits rules marked "Wake to act" run meanwhile (it stands up for one, then rests '
        .. 'again); with the default job rules, or none marked, it does nothing while it rests.';
end
function X.restFightRow(mate, opt)
    -- (the short label fits the Settings column, as wide as "Position"; the tooltip names it in full)
    dimText('Rest'); tooltip('Rest in fights: below this MP, with nothing attacking it, the mate sits out the fight and rests. '
        .. 'While it rests it only uses Gambits rules marked "Wake to act" (a Rule Set in Gambits): without one it does '
        .. 'nothing until it is up again, so a healer should have its Cure rules marked.');
    imgui.SameLine(px(X.COL.setLabel), 0);
    if X.pctCan() then
        -- (1.82, 2026-12-16) - [value] + : off or 10-90 (squad.lua !squad restfight), the band it is up again at beside it
        local sp, v = X.REST_FIGHT_SPEC, opt.rf or 0;
        X.pctControl('restfight' .. mate.slot, sp, v, sp.word(v), sp.after(v),
            'Below this MP % (10-90, or Off), with nothing attacking it, the mate rests; it is up again at '
                .. X.REST_FIGHT_BAND .. '% MP more (or full)',
            function(c)
                enqueue(string.format('/say !squad restfight %d %s', mate.slot, c.word));
                opt.rf = c.v;
                ask(1.5);
            end);
    else
        local current = tostring(opt.rf or 0);
        if X.REST_FIGHT_LABEL[current] == nil then X.REST_FIGHT_LABEL[current] = 'MP < ' .. current .. '%'; end
        local pick = combo('restfight' .. mate.slot, current, X.REST_FIGHT, 120, X.REST_FIGHT_HELP, nil, X.REST_FIGHT_LABEL);
        if pick then
            enqueue(string.format('/say !squad restfight %d %s', mate.slot, pick == '0' and 'off' or pick));
            opt.rf = tonumber(pick);
            ask(1.5);
        end
    end
    -- (1.37) the mate that is out has no rule that may run while it rests: say so beside the setting (the server's count;
    -- nothing when the mate is not out or the server does not report it)
    if opt.rfWake == 0 then
        local rs = S.rs and S.rs[mate.slot];
        local onSet = rs ~= nil and rs.state == 'set';
        imgui.SameLine(0, 8);
        colorText((opt.rf or 0) > 0 and C.warn or C.dim, onSet and 'No Wake to act rule' or 'Default job rules: no Wake');
        tooltip((onSet and 'Its Gambits Rule Set has no rule marked "Wake to act".'
                or 'This mate runs its default job rules, which have no "Wake to act" rules.')
            .. ' While it rests in a fight it then only rests: no Cure, no buffs, nothing, until it is up again. To let it act, '
            .. 'give it a Rule Set in Gambits and mark the rules it may use while resting (e.g. its Cure rules) "Wake to act".');
    end
end

-- (1.64) what Range "auto" means for a main job (squad.lua's job stances): a White Mage and a Black Mage stand still at
-- casting distance, a Ranger stands at long range, every other job goes into melee
-- (1.90) new: a New mate, which has distances of its own: the yalms, as "By job (15)" in the Plan tab
function X.autoRangeText(job, new)
    if new then return X.NEW_AUTO_RANGE[job] and tostring(X.NEW_AUTO_RANGE[job]) or 'melee'; end
    if job == 'WHM' or job == 'BLM' then return 'casting'; end   -- (1.65: short words, the tooltip explains)
    if job == 'RNG' then return 'long'; end
    return 'melee';
end

-- (1.64) Auto-attack: whether the mate fights with its normal attacks (!squad autoattack <slot> auto | on | off). Only the
-- swings: it never moves the mate (that is Range). It takes effect at once. Offered when the server says cap2|...,autoattack.
X.ATTACKS = { 'auto', 'on', 'off' };
X.ATTACK_HELP = {
    auto = 'As its job does: a Black Mage and a Ranger do not use normal attacks, every other job does, once the enemy is within its reach (one whose Range keeps it back does not walk in to attack)',
    on   = 'Fights with its normal attacks when the enemy is within its reach',
    off  = 'Never uses its normal attacks. It still joins the fight and acts by its rules; where it stands is its Range',
};
function X.attackLabels(job)
    return { auto = 'auto (' .. ((job == 'BLM' or job == 'RNG') and 'off' or 'on') .. ')', on = 'On', off = 'Off' };
end

function X.attackRow(mate, opt)
    dimText('Attack'); imgui.SameLine(px(X.COL.setLabel), 0);   -- (1.65: "Auto-attack" did not fit the label column)
    tooltip('Auto-attack: whether this mate fights with its normal attacks');
    local current = X.ATTACKS[(opt.atk or 0) + 1] or 'auto';
    local pick = combo('autoattack' .. mate.slot, current, X.ATTACKS, 120, X.ATTACK_HELP, nil, X.attackLabels(mate.main));
    if pick then
        enqueue(string.format('/say !squad autoattack %d %s', mate.slot, pick));
        for i, p in ipairs(X.ATTACKS) do if p == pick then opt.atk = i - 1; end end
        ask(1.5);
    end
end

function X.positionRow(mate, opt)
    dimText('Position'); imgui.SameLine(px(X.COL.setLabel), 0);
    local current = X.POSITIONS4[(opt.pos or 0) + 1] or 'normal';
    local pick = combo('position' .. mate.slot, current, X.positionList(), 120, X.POSITION_HELP, nil, X.POSITION_LABEL);
    if pick then
        enqueue(string.format('/say !squad position %d %s', mate.slot, pick));
        for i, p in ipairs(X.POSITIONS4) do if p == pick then opt.pos = i - 1; end end
        ask(1.5);
    end
end

-- body size: picked once, like at character creation
local function sizeRow(mate, opt)
    dimText('Size'); imgui.SameLine(px(X.COL.setLabel), 0);
    S.sizePick = S.sizePick or {};
    local pick = combo('size' .. mate.slot, S.sizePick[mate.slot] or 'medium', SIZES, 120);
    if pick then S.sizePick[mate.slot] = pick; end
    imgui.SameLine(0, 8);
    -- (1.30) "Save size": !squad size stores it on the server (SQUAD_SIZE), and every later call uses it. Once: the
    -- server refuses a second change, and this row is only there while no size is stored.
    if button('Save size', 'setsize' .. mate.slot, 84, 0) then
        changeMate(mate, 'size', S.sizePick[mate.slot] or 'medium');
        opt.size = ({ small = 1, medium = 2, large = 3 })[S.sizePick[mate.slot] or 'medium'];
    end
    tooltip('Saves this body size for this mate: it has it at every call from now on. It can be saved only ONCE (the server keeps it for good), so pick carefully.');
end

-- ---------------------------------------------------------------- Advanced (follow distance, camp rest, call order, engage delay)
local FOLLOWS = { 'close', 'normal', 'far' };
local FOLLOW_HELP = {
    close  = 'Mates stay right behind you',
    normal = 'The usual distance',
    far    = 'Mates follow from further back (handy in narrow tunnels and when you pull)',
};
local FOLLOW_OF = { [0] = 'normal', [1] = 'close', [2] = 'far' };
local DELAYS = { '0', '1', '2', '3', '4', '5', '6', '8', '10' };

-- the mates in "call all" order (slots the server doesn't list come after, in slot order). (1.71, 2026-12-11, 18 squad
-- slots) the server's order is digits while every listed slot is 1-9 (as before) and the slots each with a comma after
-- ("3,12,") once one is 10-18; the menu keeps the comma form itself.
local function orderedMates()
    local rank = {};
    local i = 0;
    local order = tostring((S.adv and S.adv.order) or '');
    local each = order:find(',', 1, true) and '(%d+),' or '%d';
    for d in (order:find(',', 1, true) and (order .. ',') or order):gmatch(each) do
        i = i + 1;
        rank[tonumber(d)] = rank[tonumber(d)] or i;
    end
    local list = {};
    for k, mate in ipairs(S.mates) do list[k] = mate; end
    table.sort(list, function(a, b) return (rank[a.slot] or (1000 + a.slot)) < (rank[b.slot] or (1000 + b.slot)); end);
    return list;
end
-- (1.75) the same list, kept until the mates or the order change (it is drawn every frame: not for changing)
function X.orderedMates()
    local order = S.adv and S.adv.order or '';
    local kept = X.orderKept;
    if kept == nil or kept.mates ~= S.mates or kept.order ~= order then
        kept = { mates = S.mates, order = order, list = orderedMates() };
        X.orderKept = kept;
    end
    return kept.list;
end

-- (1.75, 2026-12-13, the owner's suggestion: "move squad mates around in the menu") one order for the list, the pages and
-- "Call all": !squad order. Several moves in a row go out as one line, a moment after the last click (a chat line costs the
-- game 2.2 s). list: the mates in the new order; nil = slot order again
function X.sendOrder(list)
    if not S.adv then return; end
    for i = #S.queue, 1, -1 do
        if S.queue[i].command:find('^/say !squad order') then table.remove(S.queue, i); end
    end
    local code = {};
    for _, m in ipairs(list or {}) do code[#code + 1] = tostring(m.slot); end
    S.adv.order = list and (table.concat(code, ',') .. ',') or nil;   -- (1.71) the comma form: slots 10-18 too
    enqueue('/say !squad order ' .. (list and table.concat(code, ',') or 'reset'), list and 0.8 or 0);
    X.orderSent = { order = S.adv.order, at = now() };
    X.orderMute = now() + 120;
    for i = #S.queue, 1, -1 do   -- (one ask after the last move, not one for each)
        if S.queue[i].command == '/say !squad panel' then table.remove(S.queue, i); end
    end
    ask(2.5);
end
-- (1.75, the owner: a chat line after every move) the server's "done" to an order the menu sent is kept out of the chat log.
-- One typed by hand is answered as before, and so is an order that could not be saved
function X.muteOrder(text)
    if now() > (X.orderMute or 0) then return false; end
    if not (text:find('"Call all" order: ', 1, true) or text:find('"Call all" brings your mates out in slot order again', 1, true)) then return false; end
    local waiting = false;
    for _, item in ipairs(S.queue) do waiting = waiting or item.command:find('^/say !squad order') ~= nil; end
    if not waiting then X.orderMute = math.min(X.orderMute, now() + 5); end   -- (a second one may be on its way)
    return true;
end
-- an answer that was on its way when the order was sent still has the old one: the new one stands for a few seconds
function X.keepOrder()
    local sent = X.orderSent;
    if not sent then return; end
    for _, item in ipairs(S.queue) do   -- (it has not gone out yet: other chat lines are before it)
        if item.command:find('^/say !squad order') then sent.at = now(); break; end
    end
    if S.adv == nil or now() - sent.at > 8 then X.orderSent = nil; return; end
    S.adv.order = sent.order;
end
-- the mates that "call all" brings out now ({ [slot] = true }), as the server does it: in your order, as many as a party
-- holds with the ones that are out (other people in your party are not known here)
X.PARTY_MATES = 5;
function X.comeWithAll()
    local room, come = X.PARTY_MATES, {};
    for _, m in ipairs(S.mates or {}) do if m.out then room = room - 1; end end
    for _, m in ipairs(X.orderedMates()) do
        if not m.out and room > 0 then room = room - 1; come[m.slot] = true; end
    end
    return come;
end
-- one step in the order: where = 'top' | 'up' | 'down'
function X.moveMate(slot, where)
    local list = orderedMates();
    for i, m in ipairs(list) do
        if m.slot == slot then
            local to = (where == 'top' and 1) or (where == 'up' and math.max(1, i - 1)) or math.min(#list, i + 1);
            if to ~= i then
                table.insert(list, to, table.remove(list, i));
                X.sendOrder(list);
            end
            return;
        end
    end
end

-- (1.71) a name's width in pixels for the Call order row (nil: cannot be measured)
local function orderTextWidth(text)
    if not (imgui and imgui.CalcTextSize) then return nil; end
    local ok, value = pcall(imgui.CalcTextSize, tostring(text or ''));
    if not ok then return nil; end
    if type(value) == 'table' then return tonumber(value[1] or value.x); end
    return type(value) == 'number' and value or nil;
end

-- (1.82b) Rest at camp, as a callable: the Advanced panel draws it, and the new menu's Plan > Camp (squadplan.lua) does too
function X.restAtCamp(adv)
    if button(adv.rest and 'Rest at camp: on' or 'Rest at camp: off', 'advrest', 140, 0, adv.rest and 'on' or nil) then
        enqueue('/say !squad camp rest ' .. (adv.rest and 'off' or 'on'));
        adv.rest = not adv.rest;
        ask(1.5);
    end
    tooltip('With a camp set, mates sit and rest between fights while the pull is out');
end

-- (1.82b) Pull levels (from, to, Default, counted from), as a callable: the Advanced panel draws it, and Plan > Camp too
function X.pullLevels(adv, labelW)
    local x0 = X.cursorX();
    dimText('Pull levels');
    -- (1.83g, plans: the label column of Plan > Camp; nil: as before)
    if labelW and x0 then imgui.SameLine(x0 + labelW, 0); else imgui.SameLine(0, 8); end
    local lowItems, highItems = {}, {};
    for v = -30, 0 do lowItems[#lowItems + 1] = string.format('%+d', v); end
    for v = -10, 10 do highItems[#highItems + 1] = string.format('%+d', v); end
    local low = combo('advplow', string.format('%+d', adv.pull.low), lowItems, 60);
    imgui.SameLine(0, 6); dimText('to'); imgui.SameLine(0, 6);
    local high = combo('advphigh', string.format('%+d', adv.pull.high), highItems, 60);
    if low or high then
        local l, h = tonumber(low or adv.pull.low), tonumber(high or adv.pull.high);
        if l > h then if low then h = l; else l = h; end end
        enqueue(string.format('/say !squad camp levels %d %d', l, h));
        adv.pull.low, adv.pull.high, adv.pull.own = l, h, true;
        ask(1.5);
    end
    local pf = X.pullFrom;
    local fromTip = (X.caps and X.caps.pullfrom and pf and not pf.you)
        and string.format(' (counted from the lowest level in your party: %s, level %d)', tostring(pf.who or '?'), pf.level or 0)
        or (pf and pf.you and ' (counted from your level)' or ' (counted from the lowest level in your party)');
    tooltip('Levels below / above the base level the camp puller brings back (default -6 to +2)' .. fromTip);
    imgui.SameLine(0, 10);
    if adv.pull.own and button('Default', 'advplreset', 64, 0) then
        enqueue('/say !squad camp levels reset');
        adv.pull.low, adv.pull.high, adv.pull.own = -6, 2, false;
        ask(1.5);
    end
    -- (1.59, 2026-12-05, Discord notsensible) whose level the window is counted from (cap pullfrom)
    if X.caps and X.caps.pullfrom and pf then
        imgui.SameLine(0, 10); dimText('from'); imgui.SameLine(0, 6);
        local cur = pf.you and 'you' or 'lowest';
        local lowLabel = (pf.you or not pf.who or pf.who == '') and 'Lowest in party' or string.format('Lowest (%s %d)', pf.who, pf.level or 0);
        local pick = combo('advplfrom', cur, { 'lowest', 'you' }, 150,
            { lowest = 'Counted from the lowest level in your party: a pull fits everyone who has to fight it (the default)',
              you = 'Counted from your own level: a lower mate may meet monsters too strong for it' },
            nil, { lowest = lowLabel, you = 'You' });
        if pick and pick ~= cur then
            enqueue('/say !squad camp levels from ' .. pick);
            pf.you = pick == 'you';
            ask(1.5);
        end
    end
end

local function advancedPanel()
    local adv = S.adv;
    -- (1.71) the Call order row wraps with up to 18 mates: the lines it took at the last frame make the panel taller
    local open, began = beginChild('##sm_advanced', 0, (adv.pull and 118 or 92) + 24 * (adv.orderWraps or 0), true, true);
    if open then
        dimText('Follow'); imgui.SameLine(0, 8);
        local follow = combo('advfollow', FOLLOW_OF[adv.follow] or 'normal', FOLLOWS, 100, FOLLOW_HELP);
        if follow then
            enqueue('/say !squad follow ' .. follow);
            for k, v in pairs(FOLLOW_OF) do if v == follow then adv.follow = k; end end
            ask(1.5);
        end
        imgui.SameLine(0, 18);
        X.restAtCamp(adv);

        if adv.pull then                         -- (1.14) the monster levels the camp puller goes for, against yours
            gap(2);
            X.pullLevels(adv);
        end

        gap(2);
        dimText('Call order'); imgui.SameLine(0, 8);
        local indentX = X.cursorX();
        local wraps = 0;
        local list = orderedMates();
        for i, mate in ipairs(list) do
            if i > 1 then
                -- (1.71) "<" and the name stay together; the pair goes to a new line under the first name when it does not fit
                local width = px(22) + 4 + (orderTextWidth(mate.name) or (#tostring(mate.name) * 7));
                if not X.fitAt(width, indentX, 4) then wraps = wraps + 1; end
                if button('<', 'advup' .. mate.slot, 22, 0) then
                    list[i - 1], list[i] = list[i], list[i - 1];
                    X.sendOrder(list);
                end
                tooltip('Move ' .. mate.name .. ' earlier');
                imgui.SameLine(0, 4);
            end
            colorText(C.text, mate.name);
        end
        if not X.fitAt(px(56), indentX, 12) then wraps = wraps + 1; end
        adv.orderWraps = wraps;
        if button('Reset', 'advorderreset', 56, 0) then
            X.sendOrder(nil);
        end
        tooltip('"Call all" brings them out in slot order again');
        dimText('Each mate\'s "Wait" (on its card) is how many seconds it holds back when a fight starts, so the tank gets hate first.');
    end
    endChild(began);
    gap(2);
end

-- (1.27) is the Gambits editor loaded for this character? It leaves a small file while it is (Gambits.lua); looked at
-- every two seconds. Without it the Gambits button is not drawn, so no unknown command is ever sent to the game.
function X.gambitsLoaded()
    local t = now();
    if X.gsqAt == nil or t - X.gsqAt > 2 then
        X.gsqAt = t;
        -- the character the theme follower holds (it keeps the character through a moment without one, as while a
        -- zone loads); a mark that another game process left behind (a crash) does not count
        local dir = U.pref_dir(installPath(), (X.follow and X.follow.id) or U.current_identity());
        X.gsqOn = dir ~= nil and U.presence_valid(dir .. 'gambits.loaded');
    end
    return X.gsqOn == true;
end
-- (1.83p) name: who it is, so the Gambits window can say it when it cannot show that member (an older one ignores it)
function X.openGambits(slot, name)
    local chat = chatManager();
    -- (1.30) without a slot (the launcher's Gambits half): the editor opens on the mate it had last
    if chat then pcall(function() chat:QueueCommand(1, slot and (string.format('/gambits show %d', slot) .. (name and (' ' .. name) or '')) or '/gambits show'); end); end
    X.gsqShownGuess = { value = true, at = now() };   -- (lit at once; the editor's own word follows in a frame or two)
end
function X.closeGambits()
    local chat = chatManager();
    if chat then pcall(function() chat:QueueCommand(1, '/gambits hide'); end); end
    X.gsqShownGuess = { value = false, at = now() };
end

-- (1.34) Is the Gambits window shown right now? Gambits 0.3.9 keeps a small file (gambits.open, beside gambits.loaded) while
-- its window is shown and says "/xifogambits" whenever that changes, however it changed (its X, /gambits, a card's
-- button, this launcher). The file is read again at once on that line, and once a second otherwise. For a second after a
-- click the click's own result is shown (the command is still on its way). An older Gambits has no such file: the half
-- then never shows lit and works as an open button, as before.
X.GAMBITS_SIGNAL = '/xifogambits';
function X.gambitsShown(force)
    local t = now();
    if force or X.gsqOpenAt == nil or t - X.gsqOpenAt > 1 then
        X.gsqOpenAt = t;
        local dir = U.pref_dir(installPath(), (X.follow and X.follow.id) or U.current_identity());
        X.gsqOpen = dir ~= nil and U.presence_valid(dir .. 'gambits.open');   -- (false without the file)
    end
    local guess = X.gsqShownGuess;
    if guess and t - guess.at < 1 then return guess.value; end
    return X.gsqOpen == true;
end

-- (1.34) Options > "Show Gambits shortcut" (setting launcher_gambits; on unless it was turned off)
function X.gambitsShortcut()
    if X.caps and X.caps.plans1 then return true; end   -- (1.83a, F8: with the plan menu, always)
    return S.cfg.launcher_gambits ~= 'false';
end

-- (1.82b, owner 2026-12-16: "a button like Squads/Gambits, maybe joined to them, as an option") The launcher's Trove
-- half. XITrove 0.6.0 keeps two small files in this character's folder, as Gambits does: trove.loaded while it is
-- loaded and trove.open while its window is shown, each with the game process's id, and says "/xifotrove" whenever the
-- window was shown or shut (it stops that line itself; it is read here all the same). The half is drawn only while
-- XITrove is loaded (XITrove is off unless the player turned it on: nobody else sees an extra half), and only with
-- Options > "Show Trove shortcut" (on unless turned off). Its click is "/trove show" or "/trove hide".
X.TROVE_SIGNAL = '/xifotrove';
function X.troveMark(name)
    local dir = U.pref_dir(installPath(), (X.follow and X.follow.id) or U.current_identity());
    return dir ~= nil and U.presence_valid(dir .. name);
end
function X.troveLoaded(force)
    local t = now();
    if force or X.trvAt == nil or t - X.trvAt > 2 then X.trvAt, X.trvOn = t, X.troveMark('trove.loaded'); end
    return X.trvOn == true;
end
function X.troveShown(force)
    local t = now();
    if force or X.trvOpenAt == nil or t - X.trvOpenAt > 1 then X.trvOpenAt, X.trvOpen = t, X.troveMark('trove.open'); end
    local guess = X.trvShownGuess;
    if guess and t - guess.at < 1 then return guess.value; end
    return X.trvOpen == true;
end
function X.toggleTrove()
    local chat = chatManager();
    local show = not X.troveShown();
    if chat then pcall(function() chat:QueueCommand(1, show and '/trove show' or '/trove hide'); end); end
    X.trvShownGuess = { value = show, at = now() };   -- (lit at once; XITrove's own word follows in a frame or two)
end
function X.troveShortcut()
    return S.cfg.launcher_trove ~= 'false';
end

-- (1.93, owner 2026-12-26: "it should sit together with the squad and trove buttons, optionally separate or hidden") The
-- launcher's Port half. Port 1.4.0 keeps port.loaded, port.row (its button belongs in this row) and port.open in the
-- character's folder, as XITrove keeps its two, and says "/xifoport" when one of them changed. Where the button is
-- (this row, separate, hidden) is Port's own setting, so there is one place that knows it. Port not loaded: no half, and
-- nothing else here changes. While this menu is loaded it keeps menu.port there: Port then leaves the button to the row.
X.PORT_SIGNAL = '/xifoport';
function X.portLook(force)
    local t = now();
    if force or X.prtAt == nil or t - X.prtAt > 1 then
        X.prtAt = t;
        X.prtRow = X.troveMark('port.row');
        X.prtOpen = X.prtRow and X.troveMark('port.open');
    end
end
function X.portInRow()
    X.portLook();
    return X.prtRow == true;
end
function X.portShown()
    X.portLook();
    local guess = X.prtGuess;
    if guess and now() - guess.at < 1 then return guess.value; end
    return X.prtOpen == true;
end
function X.portSay(line)
    local chat = chatManager();
    if chat then pcall(function () chat:QueueCommand(1, line); end); end
end
function X.togglePort()
    local show = not X.portShown();
    X.portSay(show and '/port open' or '/port close');
    X.prtGuess = { value = show, at = now() };   -- (lit at once; Port's own word follows in a frame or two)
end
-- the menu's own mark, in the folder of the character logged in now (dir nil: taken away)
function X.portHello(dir)
    if dir == X.prtDir then return; end
    if X.prtDir then os.remove(X.prtDir .. 'menu.port'); end
    X.prtDir = dir;
    if dir == nil then return; end
    mkdir((dir:gsub('[^/\\]+[/\\]$', '')));
    mkdir(dir);
    local f = io.open(dir .. 'menu.port', 'w');
    if f then f:write(U.presence_text(addon.version)); f:close(); end
end
function X.portTick(t)
    if X.prtHelloAt and t - X.prtHelloAt < 1 then return; end
    X.prtHelloAt = t;
    X.portHello(U.pref_dir(installPath(), U.current_identity()));
end

-- The server confirms plans1 after login. A partial installation can lack the Orders module.
function X.ordersAvailable()
    return X.plan ~= nil and X.plan.on() and X.plan.orders ~= nil;
end
function X.ordersShortcut()
    return X.ordersAvailable() and S.cfg.launcher_orders ~= 'false';
end

-- (1.36) Ventures: the window of the add-on "venture" (the XIFO app's Ventures screen: send squad mates off to level at
-- an exp camp while you play). The launcher copies that add-on into Ashita but does not start it with the game, so it
-- costs nothing until someone wants it. The Squad tab's Ventures button is how it is asked for:
--   not loaded       "/addon load venture", and once the add-on says it is there, "/venture show"
--   loaded           "/venture show"
--   window shown     "/venture hide" (the button is lit while the window is shown)
-- Like Gambits, the add-on keeps two small files in this character's folder: venture.loaded while it is loaded and
-- venture.open while its window is shown, each with the game process's id, and it says "/xifoventure" whenever one of
-- them changes. The files are read again on that line, and every second or two otherwise. No "/venture" line is sent
-- before venture.loaded is there, so the game is never handed a command nobody answers.
-- A file can be left behind by a game that was closed without unloading its add-ons, and Windows can give a later
-- game the same process id. Then a line goes unanswered: after two seconds AND thirty frames without an answer (both
-- add-ons draw in every frame, so a paused game does not count) the files are taken for what they are, removed, and
-- the add-on is loaded for real. The add-on puts its files back within a second should they ever be removed while it
-- is loaded, so this cannot leave the button without its add-on.
-- The button is only drawn when the add-on is in Ashita's addons folder.
X.VENTURE_SIGNAL = '/xifoventure';
X.VENTURE_WAIT = 10;        -- s: how long a click waits for the add-on to be loaded
X.VENTURE_ANSWER = 2;       -- s (and X.VENTURE_FRAMES frames): a "/venture" line without an answer by then has no add-on behind it
X.VENTURE_FRAMES = 30;
function X.ventureDir()
    return U.pref_dir(installPath(), (X.follow and X.follow.id) or U.current_identity());
end
-- is the add-on in Ashita's addons folder? (looked at every ten seconds while the Squad tab is shown)
function X.ventureThere()
    local t = now();
    if X.vtThereAt == nil or t - X.vtThereAt > 10 then
        X.vtThereAt = t;
        local base = installPath();
        local f = base and io.open(base .. 'addons/venture/venture.lua', 'r') or nil;
        if f then f:close(); end
        X.vtThere = f ~= nil;
    end
    return X.vtThere == true;
end
-- one of the add-on's two files, as it is right now (a file another game process left does not count)
function X.ventureMark(name)
    local dir = X.ventureDir();
    return dir ~= nil and U.presence_valid(dir .. name);
end
function X.ventureLoaded(force)
    local t = now();
    if force or X.vtAt == nil or t - X.vtAt > 2 then
        X.vtAt, X.vtOn = t, X.ventureMark('venture.loaded');
    end
    return X.vtOn == true;
end
-- is its window shown? (once a second; at once on the add-on's line and while a click waits for its answer)
function X.ventureShown(force)
    local t = now();
    if force or X.vtOpenAt == nil or t - X.vtOpenAt > 1 then
        X.vtOpenAt, X.vtOpen = t, X.ventureMark('venture.open');
    end
    return X.vtOpen == true;
end
function X.ventureSend(command)
    local chat = chatManager();
    if chat then pcall(function() chat:QueueCommand(1, command); end); end
end
function X.ventureShow(w, t)
    X.ventureSend('/venture show');
    w.shows, w.showAt, w.showFrame = w.shows + 1, t, w.frames;
end
function X.ventureLoad(w, t)
    X.ventureSend('/addon load venture');
    w.loads, w.shows, w.from, w.fromFrame = w.loads + 1, 0, t, w.frames;
end
-- the two files were left by an earlier game: gone, so what is there from now on is the add-on's own word
function X.ventureForget()
    local dir = X.ventureDir();
    if dir then
        os.remove(dir .. 'venture.loaded');
        os.remove(dir .. 'venture.open');
    end
    X.vtOn, X.vtOpen = false, false;
end
-- The Ventures button was clicked. Until the add-on has answered (a frame or two; a second when it has to be loaded
-- first) the button is drawn as busy and takes no further click: X.vtWant is what the click is waiting for.
function X.ventureClick()
    local t = now();
    if X.ventureDir() == nil then
        say('Ventures: log in with a character first.');
        return;
    end
    local w = { from = t, fromFrame = 0, frames = 0, shows = 0, loads = 0 };
    X.vtWant = w;
    if X.ventureShown(true) then
        w.hide = true;
        X.ventureSend('/venture hide');
    elseif X.ventureLoaded(true) then
        X.ventureShow(w, t);
    else
        X.ventureLoad(w, t);
    end
end
-- every frame while a click is waiting for its answer (the files: four times a second, and at once on the add-on's line)
function X.ventureTick(t)
    local w = X.vtWant;
    if w == nil then return; end
    w.frames = w.frames + 1;
    if not w.heard and t - (w.lookAt or -1000) < 0.25 then return; end
    w.lookAt, w.heard = t, nil;
    if X.ventureDir() == nil then X.vtWant = nil; return; end   -- (logged out in the meantime)
    local open, loaded = X.ventureMark('venture.open'), X.ventureMark('venture.loaded');
    X.vtOpen, X.vtOpenAt, X.vtOn, X.vtAt = open, t, loaded, t;
    local unanswered = function (at, frame) return t - at > X.VENTURE_ANSWER and w.frames - frame > X.VENTURE_FRAMES; end
    if w.hide then
        if not open then
            X.vtWant = nil;                                   -- its window is shut
        elseif unanswered(w.from, w.fromFrame) then
            X.ventureForget();                                -- nobody answered "/venture hide": no add-on, no window
            X.vtWant = nil;
        end
        return;
    end
    if open then
        X.vtWant = nil;                                       -- its window is shown
    elseif loaded and w.shows == 0 then
        X.ventureShow(w, t);                                  -- it has just been loaded: now its window
    elseif loaded and unanswered(w.showAt, w.showFrame) then
        if w.loads == 0 then
            X.ventureForget();                                -- nobody answered "/venture show": load it for real
            X.ventureLoad(w, t);
        else
            X.vtWant = nil;
            say('the Ventures window did not open. In chat:  /addon reload venture');
        end
    elseif not loaded and t - w.from > X.VENTURE_WAIT and w.frames - w.fromFrame > X.VENTURE_FRAMES then
        X.vtWant = nil;
        say('the Ventures add-on did not load. In chat:  /addon load venture  (it says why)');
    end
end

-- (1.32) "/xifotheme": the character's theme was just chosen, look at it now. A line between the two add-ons, never
-- typed and never sent to the game: each of them answers it and stops it, so it is harmless when the other is not
-- loaded. It carries no theme: the saved choice stays the one source.
X.THEME_SIGNAL = '/xifotheme';
function X.themeSignal()
    local chat = chatManager();
    if chat then pcall(function() chat:QueueCommand(1, X.THEME_SIGNAL); end); end
end

-- (1.27) Theme, Size and Opacity, behind the Options button of the header (they were chat commands only)
-- (1.66, owner S3) the menu's own colours: cfg own_colors = true
function X.ownTheme()
    return S.cfg.own_colors == 'true';
end
function X.pickTheme(name)
    if not U.valid(name) then return false; end
    -- (1.66) with "This window only" the choice stays here: the shared choice and the Gambits window are left alone
    if X.ownTheme() then
        setCfg('theme', name);
        X.applyTheme(name);
        return true;
    end
    -- the character's shared choice (Gambits follows it); at the title screen there is no character: this menu's own setting
    local shared = X.follow and X.follow:pick(name, mkdir);
    if not shared then setCfg('theme', name); end
    X.applyTheme(name);
    -- (1.32) tell the other add-on now: it reads the character's choice once, at its next frame, instead of at its
    -- next look (up to a second later, five when its window is closed)
    if shared then X.themeSignal(); end
    return true;
end
-- (the value as the lists show it; opacityOf itself stands further down, with the windows)
function X.opacityText(key)
    return tostring(math.floor(math.max(10, math.min(100, tonumber(S.cfg[key] or '100') or 100)) + 0.5));
end
function X.optionsRow()
    dimText('Theme'); imgui.SameLine(0, 8);
    local theme = combo('smtheme', X.themeName, U.THEME_ORDER, 110, nil, nil, U.THEME_NAMES);
    if theme then X.pickTheme(theme); end
    tooltip('The colours of the Squads menu, the Profile and Spells windows and the Gambits editor, for this character. '
        .. 'With "This window only" ticked: the colours of the Squads menu and its own windows alone.');
    -- (1.66, owner S3) own colours for the menu: ticked, the colours shown now become its own; cleared, it follows the
    -- character's choice again (at the next look)
    imgui.SameLine(0, 8);
    local ownT = X.ownTheme();
    local function setOwn(on)
        if on then setCfg('theme', X.themeName); end
        setCfg('own_colors', on and 'true' or 'false');
        X.themeAt = nil;
    end
    if has('Checkbox') then
        local box = { ownT };
        if imgui.Checkbox('This window only##smowntheme', box) and box[1] ~= ownT then setOwn(box[1]); end
    elseif button((ownT and '[x] ' or '[ ] ') .. 'This window only', 'smowntheme', 0, 0, ownT and 'selected' or nil) then
        setOwn(not ownT);
    end
    tooltip('Ticked: the theme you pick here colours only the Squads menu (with its Profile and Spells windows), and a theme picked in '
        .. 'Gambits does not change it. Cleared: the menu follows the theme chosen for the character again.');
    X.fit(170, 16);
    dimText('Size'); imgui.SameLine(0, 8);
    local pct = math.floor(userScale() * 100 + 0.5);
    if button('-', 'smsizedown', 24, 0) and pct > 75 then setCfg('scale', math.max(0.75, (pct - 10) / 100)); end
    tooltip('Smaller (75-300 %)');
    imgui.SameLine(0, 4);
    if button(pct .. '%', 'smsizereset', 56, 0) then setCfg('scale', 1); end
    tooltip('Back to 100 %');
    imgui.SameLine(0, 4);
    if button('+', 'smsizeup', 24, 0) and pct < 300 then setCfg('scale', math.min(3, (pct + 10) / 100)); end
    tooltip('Larger (75-300 %)');
    X.fit(330, 16);
    dimText('Opacity'); imgui.SameLine(0, 8);
    local steps = { '100', '90', '75', '50', '25', '10' };
    dimText('button'); imgui.SameLine(0, 6);
    local ob = combo('smopbutton', X.opacityText('button_opacity'), steps, 64);
    if ob then setCfg('button_opacity', ob); end
    tooltip('How see-through the Squads button is (solid under the mouse)');
    imgui.SameLine(0, 10);
    dimText('menu'); imgui.SameLine(0, 6);
    local om = combo('smopmenu', X.opacityText('menu_opacity'), steps, 64);
    if om then setCfg('menu_opacity', om); end
    tooltip('How see-through the menu\'s background is');
    -- (1.82b) the launcher's Trove half (XITrove 0.6.0 or later loaded): on by default
    if X.troveLoaded() then
        X.fit(190, 16);
        local trove = X.troveShortcut();
        if has('Checkbox') then
            local box = { trove };
            if imgui.Checkbox('Show Trove shortcut##smtroveshortcut', box) and box[1] ~= trove then setCfg('launcher_trove', box[1] and 'true' or 'false'); end
        elseif button((trove and '[x] ' or '[ ] ') .. 'Show Trove shortcut', 'smtroveshortcut', 0, 0, trove and 'selected' or nil) then
            setCfg('launcher_trove', trove and 'false' or 'true');
        end
        tooltip('The Trove half of the Squads | Gambits | Trove launcher: shows and hides the XITrove window. /trove stays, and XITrove can have a button of its own (its window: Own button).');
    end
    -- (1.34) the launcher's Gambits half: on by default; off leaves a Squads-only button at the same place
    -- (1.83a, plans1, F8) with the plan menu the shortcut always shows: no tick to hide it, and no pages to choose (the Squad tab
    -- lists every squadmate)
    if X.caps and X.caps.plans1 then
        -- (1.83p) the plans menu's own options on the same line where they fit
        if X.plan and X.plan.on() then X.fit(X.plan.OPTIONS_W or 150, 16); X.plan.options(); end
        if has('Separator') then imgui.Separator(); end
        return;
    end
    X.fit(190, 16);
    local shortcut = X.gambitsShortcut();
    if has('Checkbox') then
        local box = { shortcut };
        if imgui.Checkbox('Show Gambits shortcut##smgsqshortcut', box) and box[1] ~= shortcut then setCfg('launcher_gambits', box[1] and 'true' or 'false'); end
    elseif button((shortcut and '[x] ' or '[ ] ') .. 'Show Gambits shortcut', 'smgsqshortcut', 0, 0, shortcut and 'selected' or nil) then
        setCfg('launcher_gambits', shortcut and 'false' or 'true');
    end
    tooltip('The Gambits half of the Squads | Gambits launcher. Off: a Squads button only, at the same place. /gambits and the Gambits buttons on the mates stay.');
    -- (1.75, Discord Jaymz "Squad menu pagination")
    X.fit(190, 16);
    dimText('Mates on a page'); imgui.SameLine(0, 8);
    local per = combo('smpage', X.pageSize() and tostring(X.pageSize()) or 'all', { '5', '6', 'all' }, 56);
    if per then setCfg('mates_page', per); S.page = 1; X.askPage(); end
    tooltip('With more mates than this the Squad tab has pages. The menu then asks the server about the mates on the page you see only, which is lighter with a big squad.');
    if has('Separator') then imgui.Separator(); end
end

-- (1.28) One mate's card. What is needed every day is always there, in the same place on every card:
--   row 1  name | jobs and levels | out / away | Call or Dismiss, the call timer next to it (muted), Apply when needed
--   row 2  Rules: what the mate runs, as the server reports it (only from a server that does)
--   row 3  Actions | Gambits | Gear | Profile | Food | Settings, then what the settings are, in a few muted words
-- Role, Mode, Range, the weapon skill choices and the jobs are behind Settings: they are changed rarely. Nothing
-- about them changed but the place. The card is as high as its content was in the last frame (X.card / X.cardEnd).
X.COL = { jobs = 110, status = 236, action = 322, label = 52, setLabel = 64, second = 200, secondCtl = 250 };   -- (1.35) setLabel: the Settings and Jobs rows' first column, wide enough for "Position"
-- (1.29) Calling. A mate is "being called" from the click on Call (or Call all, or an Apply that sends it off and
-- calls it again) until the server's squad list says it is out. The server has no state in between (its list says
-- out or not), so there is no "on its way" to show: exactly one word stands on the card, Away, Calling... or Out.
-- It ends without the mate when 12 seconds pass, or at once when the list comes back with a call timer for that mate
-- (the server refused the call: it says why in chat).
function X.markCalling(slot, delay)
    X.callAt = X.callAt or {};
    X.callAt[slot] = now() + (delay or 0);
end
function X.calling(mate, wait)
    if mate == nil or mate.out then return false; end
    local slot = mate.slot;
    -- sent for by this menu's button (X.callAt) or by any "!squad call" / "!squad reapply" line that passed (rsTouch)
    local at = math.max(X.recalledAt(slot), (X.callAt and X.callAt[slot]) or -1000);
    if now() - at >= 12 then return false; end
    local verb = X.recallVerb and X.recallVerb[slot];
    if verb ~= 'reapply' and (wait or 0) > 0 and now() - at > 1 then return false; end   -- (the server answered with a call timer: refused)
    return true;
end
-- where Call / Dismiss stand on every card: after the longest status word, whatever the font
function X.actionX()
    return math.max(px(X.COL.action), px(X.COL.status) + X.textW('Calling...') + X.sv(14));
end

function X.mateCard(mate)
    local slot = mate.slot;
    local opt = S.opts and S.opts[slot];
    local open = S.more[slot] == true;
    local jobsOpen = S.jobsOpen ~= nil and S.jobsOpen[slot] == true;
    local waitSecs = S.showAdvanced and S.adv and S.adv.delay[slot];
    local rs = S.rs and S.rs[slot];   -- (1.26n) the Rules line: only from a server that reports it
    -- the first frame's height; after that the card is as high as its content was
    local height = 62 + (rs and 23 or 0) + 20;
    if jobsOpen then height = height + 4 + 23; end
    if open then height = height + 4 + 23 + (opt and 23 or 0) + ((opt and opt.size == 0) and 23 or 0); end
    if waitSecs then height = height + 25; end
    local cardId = '##sm_mate' .. slot;
    local cardOpen, cardBegan = X.card(cardId, px(height), X.canDrag());
    if cardOpen then
        local wait = S.readyAt and S.readyAt[slot] and (S.readyAt[slot] - os.time()) or 0;
        local calling = X.calling(mate, wait);
        -- ---- row 1
        local name = X.clip and X.clip(mate.name, px(X.COL.jobs - 8)) or mate.name;
        colorText(C.gold, name);
        if name ~= mate.name then tooltip(mate.name); end
        imgui.SameLine(px(X.COL.jobs), 0);
        local jobs = string.format('%s %d', mate.main, mate.mainLevel);
        if mate.sub ~= '-' then jobs = jobs .. string.format(' / %s %d', mate.sub, mate.subLevel); end
        colorText(C.text, jobs);
        imgui.SameLine(px(X.COL.status), 0);
        -- (1.29) one word: Out (the server's list says so), Calling... (sent for, not there yet), Away
        if mate.out then
            colorText(C.good, 'Out');
        elseif calling then
            colorText(C.warn, 'Calling...');
            tooltip('This mate was sent for and is not here yet. The word changes to Out when the server says it has come.');
        elseif (S.ventureSlots or {})[mate.slot] then
            colorText(C.warn, 'On a Venture');   -- (1.92, Yurial)
            tooltip('Out on a venture from the XIFO app or the Ventures window. It comes home when the venture ends, or call it home early from Ventures.');
        else
            colorText(C.dim, 'Away');
        end
        -- Call and Dismiss in the same place and of the same width, so the row does not move while a mate comes
        imgui.SameLine(X.actionX(), 0);
        if mate.out then
            -- (1.13) out: send just this one off, and how long before a dismiss and call works straight away
            if button('Dismiss', 'dismiss' .. slot, 70, 0) then
                enqueue('/say !squad dismiss ' .. slot); ask(1.5);
                if X.callAt then X.callAt[slot] = nil; end
            end
            tooltip('Sends only this mate off; the others stay');
            if wait > 0 then
                imgui.SameLine(0, 8);
                colorText(C.faint, string.format('recall in %d:%02d', math.floor(wait / 60), wait % 60));
                tooltip('If you dismiss this mate now, the call/death timer lets you call them again after this (no wait in towns). Iron, Steel, Silver and permadeath Randomized characters still wait 2 minutes after a fall, in towns too.');
            end
        elseif calling then
            button('Call', 'call' .. slot, 70, 0, 'busy');   -- (there, greyed and not clickable: it was pressed)
            tooltip('Already called: waiting for the server to say that this mate is out.');
        elseif wait > 0 then
            colorText(C.faint, string.format('ready in %d:%02d', math.floor(wait / 60), wait % 60));
            tooltip('The call/death timer: this mate can come again then, counted from its last call or its fall (the launcher\'s RULES > Squad sets how long; no wait in towns). Iron, Steel, Silver and permadeath Randomized characters still wait 2 minutes after a fall, in towns too.');
        else
            if button('Call', 'call' .. slot, 70, 0) then
                enqueue('/say !squad call ' .. slot); ask(3);
                X.markCalling(slot);
            end
        end
        -- (1.27) Apply for this mate alone
        if X.pending(mate) then
            X.fit(64, 10);
            if button('Apply', 'applyone' .. slot, 64, 0, 'go') then X.applyMate(mate); end
            tooltip(X.applyTip(mate));
        end

        -- ---- row 2: Rules (1.26n: what this mate runs now, the server's report; the selected Rule Set; Apply needed)
        -- (1.29) while a mate is being called the line says what it is EXPECTED to run ("Next call: ..."), in the
        -- muted colour; what it runs ("Gambits: ...", green) is shown only on the server's word, once it is out
        local rsStale = rs ~= nil and ROLE_INFO.rsStale(slot);
        if rs then
            dimText('Rules'); imgui.SameLine(px(X.COL.label), 0);
            local expecting = calling and rs.state == 'off';
            local parts, rulesTip = ROLE_INFO.rules(mate, rs, rsStale and not expecting, expecting);
            local whole, width = {}, 0;
            for _, part in ipairs(parts) do whole[#whole + 1] = part[2]; width = width + X.textW(part[2]); end
            local left = U.avail(imgui);
            if left ~= nil and width > left then
                -- (1.27) a long Rule Set name: the whole line wraps instead of running out of the card
                wrapped(table.concat(whole), C[parts[#parts][1]] or C.text);
                ROLE_INFO.tip(rulesTip);
            else
                for i, part in ipairs(parts) do
                    if i > 1 then imgui.SameLine(0, 0); end
                    colorText(C[part[1]] or C.text, part[2]);
                    ROLE_INFO.tip(rulesTip);
                end
            end
        end

        -- ---- row 3: the everyday buttons
        -- one click: all four action switches (melee, ranged, abilities, magic) for this mate
        S.act = S.act or {};
        -- the state is the server's: all four switches off = OFF (the mate list carries the mask). Older servers: what you last clicked.
        local actOn;
        if mate.switches ~= nil then actOn = mate.switches ~= 0; else actOn = S.act[slot] ~= false; end
        -- while any Actions change is on its way (sent, not yet confirmed by the server) every Actions button is greyed out
        local busy = S.want ~= nil and next(S.want) ~= nil;
        local noSwitches = X.stockSets();   -- (1.62) the switches are gone: no Actions button, the row begins with Jobs
        if noSwitches then
            S.want = nil;
        elseif busy then
            button(S.want[slot] and 'Working...' or (actOn and 'Actions ON' or 'Actions OFF'), 'act' .. slot, 96, 0, 'busy');
        elseif button(actOn and 'Actions ON' or 'Actions OFF', 'act' .. slot, 96, 0, actOn and 'on' or nil) then
            S.want = S.want or {}; S.want[slot] = actOn and 'off' or 'on'; S.tries = S.tries or {}; S.tries[slot] = 0;
            S.wantAt = now();
            S.act[slot] = not actOn;
            enqueue(string.format('/say !squad sw %d all %s', slot, actOn and 'off' or 'on'));
            S.actKick = now() + 2.5;   -- one `!actions` check after the change settles (see pump)
            -- turning a mate ON: her spells and abilities only take the new switches when she is called, so send her off and call her
            -- again (each line waits its turn in the queue). Turning OFF needs no recall: the server stops her at once.
            if not actOn and mate.out then
                enqueue('/say !squad dismiss ' .. slot, 2.5);
                enqueue('/say !squad call ' .. slot, 9);
            end
            ask(4);
        end
        if not noSwitches then
            tooltip('OFF means off: the mate stops fighting, following, Sneak Attack, eating and casting. ON also sends this mate off and calls her again (about 12 seconds), because spells and abilities only take the switches at a call. The button shows the real state from the server.');
        end
        -- (1.29) Jobs is a button of its own again: the main and the support job, right on the card
        if not noSwitches then X.fit(64); end
        if button(jobsOpen and 'Jobs v' or 'Jobs >', 'jobs' .. slot, 64, 0, jobsOpen and 'selected' or nil) then
            S.jobsOpen = S.jobsOpen or {};
            S.jobsOpen[slot] = not jobsOpen;
        end
        tooltip('Change this mate\'s main and support job');
        -- (1.27) the way to its Rule Sets
        if rs and X.gambitsLoaded() then
            X.fit(72);
            if button('Gambits', 'gsq' .. slot, 72, 0) then X.openGambits(slot); end
            tooltip('Opens the Gambits editor on ' .. mate.name .. '\'s Rule Sets.');
        end
        X.fit(52);
        if button('Gear', 'gear' .. slot, 52, 0) then openSheet(slot, 'gear'); end
        tooltip('Opens his profile window on Gear: what he wears, change a piece, lockstyle');
        -- (1.55) squad bags: this mate's own bag, in the XITrove window (XITrove 0.5.0: /trove bag <slot>). Only in a world
        -- at level 3 (the server's cap word bags3, D15); in other worlds the bags are not shown anywhere.
        if X.caps and X.caps.bags3 then
            X.fit(48);
            if button('Bag', 'bag' .. slot, 48, 0) then
                local chat = chatManager();
                if chat then pcall(function() chat:QueueCommand(1, string.format('/trove bag %d', slot)); end); end
            end
            tooltip('Opens ' .. mate.name .. '\'s bag in the XITrove window: put things in, take them out, move them to and from your trove.\n'
                .. 'Needs the XITrove addon (/addon load xitrove). In this world your mates eat, drink, take medicine, shoot\n'
                .. 'and wear only what is in their own bags.');
        end
        X.fit(64);
        if button('Profile', 'sheet' .. slot, 64, 0) then openSheet(slot, 'stats'); end
        tooltip('Opens his profile window: stats, HP/MP/TP, haste and jobs');
        -- (1.26f, the user) the food menu: the game's own menu opens, as for !squad food <slot>
        -- (1.55) on a server that says food1: the profile window's Food tab instead of the game's menu
        X.fit(52);
        if X.caps and X.caps.food1 then
            if button('Food', 'food' .. slot, 52, 0) then openSheet(slot, 'food'); end
            tooltip('Opens his profile window on Food: what he eats, what he ate last and how long it lasts.');
        else
            if button('Food', 'food' .. slot, 52, 0) then enqueue('/say !squad food ' .. slot); end
            tooltip('Choose what this mate eats. The game opens a menu: "As it comes" (its own pick by job and level) or a food of your choice. A food is unlocked once for about what it costs on the auction house, then it is free for every mate.');
        end
        -- (1.71, Squadmates V2) a recruit's card: Release and Merits (they were in the Bots tab's Recruits list)
        if X.recruitCardButtons then X.recruitCardButtons(mate, slot); end
        if X.recruitCardPage then X.recruitCardPage(slot); end
        -- (1.29) the button says Settings in both states; the mark after the word says whether they are open
        X.fit(88);
        if button(open and 'Settings v' or 'Settings >', 'more' .. slot, 88, 0, open and 'selected' or nil) then S.more[slot] = not open; end
        tooltip(noSwitches and 'Range, Position, weapon skills and body size' or 'Role, Mode, Range, weapon skills and body size');

        -- what the settings are, while they are folded away
        if not open then
            -- Role and Mode first, each with its own help under the mouse (the same texts as in their lists)
            -- (1.62) not with stock1: Role and Mode are gone
            if not noSwitches then
                local roleText, modeText = 'Role ' .. tostring(mate.role), '  \194\183  Mode ' .. tostring(mate.mode);
                U.same_if_fits(imgui, X.textW(roleText .. modeText) + X.sv(4), 12);
                colorText(C.faint, roleText);
                ROLE_INFO.tip(ROLE_INFO.TIPS[mate.role]);
                imgui.SameLine(0, 0);
                colorText(C.faint, modeText);
                ROLE_INFO.tip(MODE_HELP[mate.mode]);
            end
            local bits = {};
            if opt then
                bits[#bits + 1] = 'Range ' .. (X.RANGE_NAME[opt.range or 0] or 'auto');
                if X.caps and X.caps.matepos and (opt.pos or 0) > 0 then   -- (1.35) only when not Normal
                    bits[#bits + 1] = X.POSITION_LABEL[X.POSITIONS4[opt.pos + 1] or 'normal'] or '';
                end
                if not (X.caps and X.caps.wsrules) then bits[#bits + 1] = 'WS ' .. ((opt.tp or 0) > 0 and ('at ' .. opt.tp) or 'chain') .. (opt.ws and (', ' .. tostring(opt.ws):gsub('_', ' ')) or ''); end
            end
            if #bits > 0 then
                local summary = (noSwitches and '' or '  \194\183  ') .. table.concat(bits, '  \194\183  ');
                U.same_if_fits(imgui, X.textW(summary) + X.sv(4), noSwitches and 12 or 0);
                colorText(C.faint, summary);
                tooltip(noSwitches and 'Settings opens these: Range, Position and weapon skills.'
                    or ((X.caps and X.caps.matepos) and 'Settings opens these: Role, Mode, Range, Position and weapon skills.'
                    or 'Settings opens these: Role, Mode, Range and weapon skills.'));
            end
        end
        -- (role clarity) a quiet gold note when the Role restricts this job's default healing (ROLE_INFO.note)
        local note, noteRole, noteJob = ROLE_INFO.note(mate);
        if noSwitches then note = nil; end   -- (1.62) no Role any more
        if note and not (rs and rs.state == 'set' and not rsStale) then   -- (1.26n: not while a Rule Set runs)
            local noteText = '(i) ' .. noteJob .. ' - Role: ' .. noteRole;
            U.same_if_fits(imgui, X.textW(noteText) + X.sv(4), 12);
            colorText(C.gold, noteText);
            ROLE_INFO.tip(note);
        end
        -- (1.42, 2026-11-30: a PLD with a Rule Set never healed: magic was off while the button said "Actions ON") some
        -- switches off: say which, at the end of the info line (not in the button row, so the buttons stay aligned).
        -- Under a live Rule Set the server ignores them (the set decides); all off still pauses.
        -- (the owner: not needed with Gambits on) a Rule Set chosen or running: the server ignores the single switches, so
        -- nothing is shown then
        local setChosen = rs ~= nil and ((rs.live or 0) > 0 or (rs.sel or 0) > 0);
        if mate.switches ~= nil and mate.switches > 0 and mate.switches < 15 and not setChosen and not noSwitches then
            local off = {};
            for i, name in ipairs({ 'melee', 'ranged', 'abilities', 'magic' }) do
                if math.floor(mate.switches / 2 ^ (i - 1)) % 2 == 0 then off[#off + 1] = name; end
            end
            local swText = ('  \194\183  %s off'):format(table.concat(off, ', '));
            U.same_if_fits(imgui, X.textW(swText) + X.sv(4), 0);
            colorText(C.warn, swText);
            tooltip('Some of this mate\'s action switches are off (!squad sw), so its job rules leave those actions out. With a Rule Set the switches are ignored (the set decides). Actions ON/OFF switches all four at once.');
        end

        if waitSecs then
            dimText('Wait'); imgui.SameLine(px(X.COL.label), 0);
            local w = combo('wait' .. slot, tostring(waitSecs), DELAYS, 70);
            if w then
                changeMate(mate, 'delay', w);
                S.adv.delay[slot] = tonumber(w);
            end
            X.fit(210, 8);
            dimText('seconds before joining a fight');
        end

        -- ---- Jobs: the main and the support job (the server checks them, as it always did)
        if jobsOpen then
            X.group();
            local jobTip = 'A job your character has not unlocked is refused by the server (it says so in chat).';
            dimText('Job'); imgui.SameLine(px(X.COL.setLabel), 0);
            local jl = (S.jobLevels or {})[slot] or {};
            local fated = (S.fatedJobs or {})[slot];   -- (1.38) a random squad: only the jobs fate gave this mate
            local jobList = fated or JOBS;
            if fated then
                jobTip = 'A random squad mate can only be the jobs fate gave it. It gets another at 18, 33 and 65.';
            end
            local jobLabels = {};
            for _, j in ipairs(JOBS) do if jl[j] then jobLabels[j] = string.format('%s (%d)', j, jl[j]); end end
            local job = combo('job' .. slot, mate.main, jobList, 120, nil, nil, jobLabels);
            tooltip('This mate\'s main job. ' .. jobTip);
            if job then changeMate(mate, 'job', job); end
            -- (1.31) Sub in the second column: its name where Mode and WS at begin, its list where theirs begin
            local subStayed = X.column2(180);
            dimText('Sub'); imgui.SameLine(px(subStayed and X.COL.secondCtl or X.COL.setLabel), 0);
            local subs = { 'none' };
            for _, j in ipairs(jobList) do if j ~= mate.main then subs[#subs + 1] = j; end end
            local sub = combo('sub' .. slot, mate.sub == '-' and 'none' or mate.sub, subs, 120, nil, nil, jobLabels);
            tooltip('This mate\'s support job. ' .. jobTip);
            if sub then changeMate(mate, 'sub', sub); end
            if fated then
                local names = {};
                for _, j in ipairs(fated) do names[#names + 1] = jobLabels[j] or j; end
                dimText('Fated jobs: ' .. table.concat(names, ', '));
                tooltip(jobTip);
            end
        end

        -- ---- Settings: what is changed rarely. (1.30) a thin line under the buttons, then two columns: Role | Mode,
        -- Range | the weapon skill controls; Size and its button on a row of their own
        if open then
            if has('Separator') then imgui.Separator(); end
            if not noSwitches then   -- (1.62) Role and Mode are gone with stock1
                dimText('Role'); imgui.SameLine(px(X.COL.setLabel), 0);
                local role = combo('role' .. mate.slot, mate.role, ROLES, 120, ROLE_INFO.TIPS, ROLE_INFO.tip);
                if role then changeMate(mate, 'role', role); end
                local stayed = X.column2(180);
                dimText('Mode'); imgui.SameLine(px(stayed and X.COL.secondCtl or X.COL.setLabel), 0);
                local mode = combo('mode' .. slot, mate.mode, MODES, 120, MODE_HELP, ROLE_INFO.tip);
                if mode then changeMate(mate, 'mode', mode); end
            end
            if opt then styleRow(mate, opt); end
            if opt and X.caps and X.caps.autoattack then X.attackRow(mate, opt); end
            if opt and X.caps and X.caps.matepos then X.positionRow(mate, opt); end
            if opt and X.caps and X.caps.restfight then X.restFightRow(mate, opt); end
            if opt and opt.size == 0 then sizeRow(mate, opt); end
        end
        X.grabCard(mate);   -- (1.75)
    end
    X.cardEnd(cardId, cardBegan, cardOpen);
end


-- ---------------------------------------------------------------- (1.75) pages, Arrange, party presets
-- mates on a page (5 or 6), nil = all on one
function X.pageSize()
    local n = tonumber(S.cfg.mates_page);
    return (n ~= nil and n >= 1) and math.floor(n) or nil;
end
-- the mates on the page that is shown, the page, how many pages, the first mate's place
function X.pageMates()
    local list, size = X.orderedMates(), X.pageSize();
    if size == nil or #list <= size then return list, 1, 1, 1; end
    local pages = math.ceil(#list / size);
    S.page = math.max(1, math.min(pages, S.page or 1));
    local out, from = {}, (S.page - 1) * size;
    for i = from + 1, math.min(#list, from + size) do out[#out + 1] = list[i]; end
    return out, S.page, pages, from + 1;
end
-- the menu's "!squad panel" as it goes out: with pages, and a server that can (cap3 panelpage), for the page's slots only
-- (1.78) and which answer the menu still holds, so that only what changed comes back (cap3 paneldiff)
function X.panelCommand(command)
    if command ~= '/say !squad panel' then return command; end
    local slots = {};
    -- (first open) the probe on the last session's words: the whole list, slim (p1), with the short-answer word; on a server
    -- with plans off it is the whole list as the release gets it (p1 and k0 change nothing there but the answer's frame)
    local plans = (X.caps and X.caps.plans1) or X.trusts('plans1');
    -- (1.83a, plans1) the Squad tab is one table of every squadmate: no pages, the whole list is asked for
    if X.caps and X.caps.panelpage and S.open[1] and S.tab == 'Squad' and not X.caps.plans1 then
        local list, _, pages = X.pageMates();
        if pages >= 2 then
            for _, m in ipairs(list) do slots[#slots + 1] = tostring(m.slot); end
        end
    end
    -- (1.83c, plans1) p1: an answer with no page carries per squadmate only what the plans path reads (main, jl, fj, cd), and
    -- chan first; a named page (the Profile) still everything. Without plans1 known the ask is the release's
    local p1 = plans and ' p1' or '';
    if X.feed and ((X.caps and X.caps.paneldiff) or X.trusts('paneldiff')) then
        return command .. ' ' .. (#slots > 0 and table.concat(slots, ',') or 'all') .. ' ' .. X.feed:word() .. p1;
    end
    return (#slots > 0 and (command .. ' ' .. table.concat(slots, ',')) or command) .. p1;
end
-- another page is shown: its mates are asked about now (one ask, however fast the pages are turned)
function X.askPage()
    if not (X.caps and X.caps.panelpage) then return; end
    for _, item in ipairs(S.queue) do if item.command == '/say !squad panel' and item.at <= now() + 0.5 then return; end end
    ask(0.4);
end
-- the answer about one page (slots = { [slot] = true }): what it does not say about a mate on another page is kept, as long
-- as the same mate is in that slot
function X.mergePage(slots)
    local was = {};
    for _, m in ipairs(S.mates or {}) do was[m.slot] = m; end
    for _, m in ipairs(S.incoming or {}) do
        local slot, old = m.slot, was[m.slot];
        if not slots[slot] and old ~= nil and old.name == m.name then
            if S.opts and S.opts[slot] and not (S.incomingOpts and S.incomingOpts[slot]) then
                S.incomingOpts = S.incomingOpts or {};
                S.incomingOpts[slot] = S.opts[slot];
            end
            if S.incomingAdv and S.adv and S.adv.delay and S.incomingAdv.delay[slot] == nil then S.incomingAdv.delay[slot] = S.adv.delay[slot]; end
            local rs = S.rs and S.rs[slot];
            if rs and not (S.incomingRs and S.incomingRs[slot]) then
                S.incomingRs = S.incomingRs or {};
                -- (the server says the Rules line of every mate that is out, so this one is not out: it runs nothing now)
                S.incomingRs[slot] = rs.state == 'off' and rs or { state = 'off', why = '-', live = 0, liveName = '', sel = rs.sel, selName = rs.selName,
                    fb = 0, dropped = 0, job = rs.job };
            end
        end
    end
end

-- the row over the list: Arrange, the pages
function X.listHead()
    if #S.mates < 2 then return; end
    if S.adv then
        if button(S.arrange and 'Done' or 'Arrange', 'smarrange', 72, 0, S.arrange and 'selected' or nil) then S.arrange = not S.arrange; end
        tooltip(S.arrange and 'Back to the cards'
            or 'Move your mates: the order of this list is also who "Call all" brings out first.\nOr drag a mate\'s card with the mouse and let go on the card whose place it takes. Over < or > the page turns.');
    else
        S.arrange = false;
    end
    if S.arrange then
        X.fit(110, 12);
        if button('Slot order', 'smarrreset', 80, 0) then X.sendOrder(nil); end
        tooltip('Back to the order of their slots');
        return;
    end
    local list, page, pages, from = X.pageMates();
    if pages < 2 then return; end
    if S.adv then X.fit(230, 14); end
    if button('<', 'smpageprev', 26, 0, page <= 1 and 'busy' or nil) then S.page = page - 1; X.askPage(); end
    X.pageUnderDrag('prev', page - 1, pages);
    imgui.SameLine(0, 6); dimText(string.format('Page %d of %d', page, pages));
    imgui.SameLine(0, 6);
    if button('>', 'smpagenext', 26, 0, page >= pages and 'busy' or nil) then S.page = page + 1; X.askPage(); end
    X.pageUnderDrag('next', page + 1, pages);
    tooltip('How many stand on a page: Options, "Mates on a page"');
    local here, away = {}, 0;
    for _, m in ipairs(list) do here[m.slot] = true; end
    for _, m in ipairs(S.mates) do if m.out and not here[m.slot] then away = away + 1; end end
    X.fit(170, 12);
    dimText(string.format('mates %d-%d', from, from + #list - 1) .. (away > 0 and string.format(', %d out on other pages', away) or ''));
end

-- (1.75, the owner) drag & drop on the cards: press on a card beside its buttons, move it, let go: a line shows where it
-- lands, and the order is sent then (X.sendOrder). Held over "<" or ">" the page turns; let go outside the list: nothing.
-- A number from a call that may not be there, may fail, or hands back a point: which = 1 (x) or 2 (y)
function X.imNumber(name, which, ...)
    if not has(name) then return nil; end
    local ok, a, b = pcall(imgui[name], ...);
    if not ok then return nil; end
    if type(a) == 'table' then a, b = a[1] or a.x, a[2] or a.y; end
    if which == 2 then return tonumber(b); end
    return tonumber(a);
end
function X.imYes(name, ...)
    local ok, yes = pcall(imgui[name], ...);
    return ok and yes == true;
end
function X.canDrag()
    return S.adv ~= nil and #S.mates > 1 and has('IsWindowHovered') and has('IsAnyItemHovered') and has('IsMouseClicked') and has('IsMouseDown')
        and has('GetMousePos') and has('GetCursorScreenPos');
end
-- inside the card's child, after everything in it: the press
-- (on a button too, while the card's extra rows with their lists and fields are shut: the button does its work only when the
-- mouse is let go on it. Such a press needs a longer way before it is a drag)
function X.grabCard(mate)
    if not X.canDrag() or not X.imYes('IsWindowHovered', G('ImGuiHoveredFlags_AllowWhenBlockedByActiveItem') or 0) then return; end
    local item = X.imYes('IsAnyItemHovered');
    if item and (S.more[mate.slot] or S.showAdvanced or (S.jobsOpen and S.jobsOpen[mate.slot])) then return; end
    if not item and X.drag == nil and has('SetMouseCursor') and G('ImGuiMouseCursor_Hand') then pcall(imgui.SetMouseCursor, G('ImGuiMouseCursor_Hand')); end
    if not X.imYes('IsMouseClicked', 0) then return; end
    X.drag = { slot = mate.slot, name = mate.name, x = X.imNumber('GetMousePos', 1) or 0, y = X.imNumber('GetMousePos', 2) or 0, at = now(),
        need = item and X.sv(14) or 5 };
end
function X.dragging() return X.drag ~= nil and X.drag.moving == true; end
-- the mate goes to just before the one that now has this place in the order (#list + 1: last)
function X.placeMate(slot, place)
    local list = orderedMates();
    for i, m in ipairs(list) do
        if m.slot == slot then
            if i < place then place = place - 1; end
            place = math.max(1, math.min(#list, place));
            if place ~= i then
                table.insert(list, place, table.remove(list, i));
                X.sendOrder(list);
                -- (let go at the top of a page it may be the last one of the page before: the menu shows that page then)
                local size = X.pageSize();
                local page = size and math.ceil(place / size) or S.page;
                if page ~= S.page then S.page = page; X.askPage(); end
            end
            return;
        end
    end
end
-- in the list's child, after the cards: rows = { { slot, top, bottom }, ... } on the screen, from = the first one's place
function X.dragCards(rows, from)
    local d = X.drag;
    if d == nil then return; end
    local mx, my = X.imNumber('GetMousePos', 1), X.imNumber('GetMousePos', 2);
    if now() - d.at > 1 or mx == nil or my == nil or #rows == 0 then X.drag = nil; return; end   -- (the menu was shut meanwhile)
    d.at = now();
    if not d.moving and math.max(math.abs(mx - d.x), math.abs(my - d.y)) > d.need then d.moving = true; end
    local top, high, left, wide = X.imNumber('GetWindowPos', 2), X.imNumber('GetWindowHeight', 1), X.imNumber('GetWindowPos', 1), X.imNumber('GetWindowWidth', 1);
    local inside = top == nil or high == nil or (my >= top and my <= top + high);
    if inside and left and wide then inside = mx >= left and mx <= left + wide; end
    -- anywhere on another card: the held one takes its place (from above: after it; from below: before it). A card that came
    -- from another page has no side: the nearer edge
    local k, own, on = 1, nil, 0;
    for i, row in ipairs(rows) do
        if row[1] == d.slot then own = i; end
        if my >= row[2] then on = i; end
        if my > (row[2] + row[3]) / 2 then k = i + 1; end
    end
    if own ~= nil then
        if on > 0 and my > rows[on][3] then on = #rows; end   -- (below the last card)
        k = on > own and on + 1 or math.max(1, on);
    end
    local stays = own ~= nil and k == own;
    if not X.imYes('IsMouseDown', 0) then   -- let go
        X.drag = nil;
        if d.moving and inside and not stays then X.placeMate(d.slot, from + k - 1); end
        return;
    end
    if not d.moving then return; end
    -- over everything (a card is a window of its own and would hide what the list draws): the held card tinted, and a line
    -- where it lands; both only within the list
    if left and wide and top and high and has('ColorConvertFloat4ToU32') and (has('GetForegroundDrawList') or has('GetWindowDrawList')) then
        pcall(function()
            local draw = has('GetForegroundDrawList') and imgui.GetForegroundDrawList() or imgui.GetWindowDrawList();
            local function bar(y1, y2, color)
                y1, y2 = math.max(top, y1), math.min(top + high, y2);
                if y2 > y1 then draw:AddRectFilled({ left + X.sv(2), y1 }, { left + wide - X.sv(2), y2 }, imgui.ColorConvertFloat4ToU32(color)); end
            end
            if own then bar(rows[own][2], rows[own][3] - X.sv(5), { C.gold[1], C.gold[2], C.gold[3], 0.16 }); end
            if inside and not stays then
                local y = (k <= #rows and rows[k][2] or rows[#rows][3]) - X.sv(3);
                y = math.max(top + X.sv(2), math.min(top + high - X.sv(2), y));
                bar(y - X.sv(2), y + X.sv(2), C.gold);
            end
        end);
    end    if has('BeginTooltip') and has('EndTooltip') and imgui.BeginTooltip() ~= false then   -- (the name goes with the mouse)
        colorText(C.gold, d.name);
        imgui.EndTooltip();
    end
    -- held at the list's upper or lower edge: the list scrolls
    if inside and top and high and has('SetScrollY') then
        local step = (my < top + px(22) and -X.sv(8)) or (my > top + high - px(22) and X.sv(8)) or 0;
        if step ~= 0 then pcall(imgui.SetScrollY, math.max(0, (X.imNumber('GetScrollY', 1) or 0) + step)); end
    end
end
-- right after a page button: a card held over it for half a second turns the page (and again, while it stays there)
function X.pageUnderDrag(key, page, pages)
    if not X.dragging() or page < 1 or page > pages then return; end
    local mx, my = X.imNumber('GetMousePos', 1), X.imNumber('GetMousePos', 2);
    local x1, y1, x2, y2 = X.imNumber('GetItemRectMin', 1), X.imNumber('GetItemRectMin', 2), X.imNumber('GetItemRectMax', 1), X.imNumber('GetItemRectMax', 2);
    if not (mx and my and x1 and y1 and x2 and y2) then return; end
    local d = X.drag;
    if mx < x1 or mx > x2 or my < y1 or my > y2 then
        if d.over == key then d.over = nil; end
    elseif d.over ~= key then
        d.over, d.overAt = key, now();
    elseif now() - d.overAt >= 0.5 then
        d.overAt = now();
        S.page = page;
        X.askPage();
    end
end

-- Arrange: every mate on a line of its own, with the buttons that move it
function X.arrangeList()
    dimText('"Call all" brings the first ones out, as many as your party has room for.');
    for i, mate in ipairs(X.orderedMates()) do
        if i == X.PARTY_MATES + 1 and has('Separator') then imgui.Separator(); end   -- (a full party ends here)
        colorText(i <= X.PARTY_MATES and C.gold or C.text, string.format('%d. %s', i, X.clip and X.clip(mate.name, px(X.COL.jobs + 10)) or mate.name));
        imgui.SameLine(px(X.COL.jobs + 34), 0);        dimText(string.format('%s %d', mate.main, mate.mainLevel) .. (mate.out and '  Out' or ''));
        imgui.SameLine(px(X.COL.status + 24), 0);
        if button('Top', 'arrtop' .. mate.slot, 40, 0, i == 1 and 'busy' or nil) then X.moveMate(mate.slot, 'top'); end
        imgui.SameLine(0, 4);
        if button('Up', 'arrup' .. mate.slot, 40, 0, i == 1 and 'busy' or nil) then X.moveMate(mate.slot, 'up'); end
        imgui.SameLine(0, 4);
        if button('Down', 'arrdown' .. mate.slot, 48, 0, i == #S.mates and 'busy' or nil) then X.moveMate(mate.slot, 'down'); end
    end
end

-- party presets (!squad preset, cap3 presets1): a button for each, and "Edit" to save, rename and delete them
X.PRESETS_MAX = 5;
X.PRESET_NAME_MAX = 15;
function X.presetWho(preset)
    local names, who = {}, {};
    for _, m in ipairs(S.mates or {}) do names[m.slot] = m.name; end
    for _, m in ipairs(preset.members) do who[#who + 1] = (names[m.slot] or '?') .. ' ' .. m.jobs; end
    return #who > 0 and table.concat(who, ', ') or 'nobody: its mates were deleted';
end
function X.callPreset(preset)
    enqueue('/say !squad preset call ' .. preset.n);
    ask(4);
    X.presetAt = now();
    local out, inIt, left, k = {}, {}, 0, 0;
    for _, m in ipairs(S.mates or {}) do out[m.slot] = m.out; end
    for _, m in ipairs(preset.members) do inIt[m.slot] = true; end
    for slot, is in pairs(out) do if is and not inIt[slot] then left = 3; end end   -- (those go home first)
    for _, m in ipairs(preset.members) do
        local w = S.readyAt and S.readyAt[m.slot] and (S.readyAt[m.slot] - os.time()) or 0;
        if not out[m.slot] and w <= 0 then X.markCalling(m.slot, left + k * 1.5); k = k + 1; end
    end
end
-- a click that cannot be taken back is asked for twice: true at the second click within five seconds
function X.sure(key)
    local asked = X.sureKey == key and now() - (X.sureAt or -1000) < 5;
    X.sureKey, X.sureAt = (not asked) and key or nil, now();
    return asked;
end
function X.isSure(key) return X.sureKey == key and now() - (X.sureAt or -1000) < 5; end
function X.presetRow()
    if not (X.caps and X.caps.presets1) or #S.mates == 0 then return; end
    X.rowLabel('Presets');
    local indentX, busy = X.cursorX(), now() - (X.presetAt or -1000) < 5;
    local presets = S.presets or {};
    for i, preset in ipairs(presets) do
        local label = preset.name ~= '' and preset.name or ('Preset ' .. preset.n);
        local w = X.textW(label) + px(16);
        if i > 1 then X.fitAt(w, indentX, 6); end
        if button(label, 'preset' .. preset.n, 0, 0, busy and 'busy' or nil) then X.callPreset(preset); end
        tooltip(X.presetWho(preset) .. '\nClick: they come with these jobs, and the other mates go home. Not in a fight.');
    end
    if #presets > 0 then X.fitAt(px(52), indentX, 6); end
    if button(#presets == 0 and 'New preset' or 'Edit', 'presetedit', #presets == 0 and 92 or 52, 0, S.presetsOpen and 'selected' or nil) then S.presetsOpen = not S.presetsOpen; end
    tooltip('A preset is a party: who comes, in which order, with which jobs and food. Call the mates you want, then save them here.');
    if S.presetsOpen then X.presetPanel(presets); end
end
function X.presetPanel(presets)
    gap(2);
    local cardId = '##sm_presets';
    local open, began = X.card(cardId, px(40 + 24 * #presets));
    if open then
        S.presetName = S.presetName or { '' };
        local name = tostring(S.presetName[1] or ''):gsub('[^%w ]', ''):gsub('^ +', ''):sub(1, X.PRESET_NAME_MAX):gsub(' +$', '');
        local used, free, out = {}, nil, 0;
        for _, p in ipairs(presets) do used[p.n] = true; end
        for n = X.PRESETS_MAX, 1, -1 do if not used[n] then free = n; end end
        for _, m in ipairs(S.mates) do if m.out then out = out + 1; end end
        local function send(words)
            enqueue('/say !squad preset ' .. words); ask(1.5);
            S.presetName[1] = '';
        end
        if has('InputText') then
            dimText('Name'); imgui.SameLine(0, 8);
            if has('PushItemWidth') then imgui.PushItemWidth(px(130)); end
            imgui.InputText('##smpresetname', S.presetName, X.PRESET_NAME_MAX + 1);
            if has('PopItemWidth') then imgui.PopItemWidth(); end
            tooltip('Letters and numbers, at most ' .. X.PRESET_NAME_MAX);
            imgui.SameLine(0, 8);
        end
        if free then
            if button(out == 0 and 'Save' or string.format('Save the %d that are out', out), 'presetnew', 0, 0, out == 0 and 'busy' or 'go') then
                send('save ' .. free .. (name ~= '' and (' ' .. name) or ''));
            end
            tooltip(out == 0 and 'Call the mates you want first: a preset is made of the ones that are out.'
                or 'A new preset of the mates that are out now, with their jobs and food.');
        else
            dimText(string.format('%d presets is the most: save over one, or delete one.', X.PRESETS_MAX));
        end
        for _, p in ipairs(presets) do
            local n = p.n;
            colorText(C.gold, p.name ~= '' and p.name or ('Preset ' .. n));
            tooltip(X.presetWho(p));
            imgui.SameLine(px(130), 0);
            local over, del = 'presetover' .. n, 'presetdel' .. n;
            if button(X.isSure(over) and 'Sure?' or 'Save over', over, 80, 0, out == 0 and 'busy' or nil) and X.sure(over) then
                send('save ' .. n .. (name ~= '' and (' ' .. name) or ''));
            end
            tooltip('Puts the mates that are out now in this preset instead' .. (name ~= '' and (', with the name ' .. name) or '') .. '. Click twice.');
            imgui.SameLine(0, 6);
            if button('Rename', 'presetname' .. n, 64, 0, name == '' and 'busy' or nil) then send('name ' .. n .. ' ' .. name); end
            tooltip(name == '' and 'Write the new name above first' or ('Calls it ' .. name));
            imgui.SameLine(0, 6);
            if button(X.isSure(del) and 'Sure?' or 'Delete', del, 60, 0) and X.sure(del) then send('delete ' .. n); end
            tooltip('Deletes the preset. Your mates are not changed. Click twice.');
        end
    end
    X.cardEnd(cardId, began, open);
end

local function squadTab()
    -- (1.28) the commands in groups, each with its caption in the same column: the squad as a whole, the fight, the
    -- camp, and what is set up once. Every button has the usual height (only the tabs are higher).
    X.rowLabel('Squad');
    if button('Call all', 'callall', 76, 0) then
        enqueue('/say !squad call all'); ask(3);
        local k, come = 0, X.comeWithAll();
        for _, m in ipairs(X.orderedMates()) do
            local w = S.readyAt and S.readyAt[m.slot] and (S.readyAt[m.slot] - os.time()) or 0;
            if come[m.slot] and w <= 0 then X.markCalling(m.slot, k * 1.5); k = k + 1; end   -- (the server brings them one after another)
        end
    end
    tooltip('Bring your squad mates out, one after another: the first ones in your order, as many as your party has room for.\nArrange (over the list) sets the order.');
    X.fit(92);
    if button('Dismiss all', 'dismiss', 92, 0) then enqueue('/say !squad dismiss'); ask(1.5); X.callAt = nil; end
    X.fit(68);
    if button('Refresh', 'refresh', 68, 0) then ask(); X.dropGear(); end
    tooltip('Ask the server for your squad again');
    -- (1.36) Ventures: loads the venture add-on when it is not loaded, then shows its window; lit while it is shown
    if X.ventureThere() then
        X.fit(76);
        local waiting = X.vtWant ~= nil;
        local shown = not waiting and X.ventureShown();
        if button('Ventures', 'ventures', 76, 0, waiting and 'busy' or (shown and 'selected' or nil)) then X.ventureClick(); end
        tooltip(waiting and (X.vtWant.hide and 'Shutting the Ventures window...' or 'Opening the Ventures window...')
            or (shown and 'Shut the Ventures window. Mates that are away stay on their venture.'
            or 'Send squad mates off to level at an exp camp while you play, like in the XIFO app.\nOpens the Ventures window (its add-on is loaded the first time you click).'));
    end
    X.fit(60, 12);
    dimText(#S.mates == 1 and '1 mate' or (#S.mates .. ' mates'));

    -- (1.26j, Hasuko: "I'm a WHM. I shouldn't have to pull my weapon"; Yenkei) send the squad at your target while
    -- you stay out of the fight. The server reads your target itself, so nothing is drawn and nothing stands you up.
    X.rowLabel('Fight');
    if button('Attack my target', 'sqattack', 124, 0) then enqueue('/say !squad attack'); end
    tooltip('Your squad attacks the monster you have targeted: they fight, you stay out of it. You do not draw your weapon:\nstay back, sit and rest, heal. Bot players in your party go in too.\nIn a macro:  /say !squad attack');
    X.fit(52);
    if button('Stop', 'sqstop', 52, 0) then enqueue('/say !squad stop'); end
    tooltip('Calls your squad back from that fight.  In a macro:  /say !squad stop');
    if S.engage then
        -- (1.28) said as what it is (squad.lua: TrustEngageType 1 = as soon as you engage, 2 = after your first swing)
        X.fit(190, 12);
        local first = S.engage == 'first';
        if button(first and 'Engage: when you engage' or 'Engage: after first hit', 'engage', 178, 0) then
            enqueue('/say !squad engage ' .. (first and 'normal' or 'first'));
            S.engage = first and 'normal' or 'first';
            ask(1.5);
        end
        tooltip(first and 'When your mates join a fight: as soon as you engage (draw your weapon on a monster), without waiting for your first swing.\nClick: they wait for your first hit, like retail trusts.'
            or 'When your mates join a fight: after your first hit lands or misses, like retail trusts.\nClick: they join as soon as you engage, before your first swing.');
    end
    if S.fightOn ~= nil then
        -- (1.42, 2026-11-30, the owner: "too many commands to keep track of") !squad fighton as a toggle
        -- (1.74) "Defend the party": the old words ("Sheathe: squad fights on") did not say that they hit back
        X.fit(190, 12);
        local on = S.fightOn == true;
        if button(on and 'Defend the party: on' or 'Defend the party: off', 'fighton', 178, 0, on and 'on' or nil) then
            enqueue('/say !squad fighton ' .. (on and 'off' or 'on')); -- (the older word: every server knows it)
            S.fightOn = not on;
            ask(1.5);
        end
        tooltip(on and 'Your squad fights any monster that attacks you or your party (within 25 yalms of you), or one you hit with a spell or a shot, also without your weapon drawn, until none is left. Never a monster nobody has touched.\nTo call them off: walk away, Stop (30 s), or click here.\nOutside a camp only (a camp has its own fight rules).\nIn a macro:  /say !squad fighton on | off    Stop:  /say !squad stop'
            or 'Your squad fights only while your weapon is drawn (outside a camp): a mate that is attacked does not hit back, and they stop when you sheathe.\nClick: they fight any monster that attacks the party.\nIn a macro:  /say !squad fighton on | off');
    end

    campRow();
    X.presetRow();   -- (1.75)

    local setup = false;
    local function setupRow(w)
        if setup then X.fit(w); else X.rowLabel('Setup'); setup = true; end
    end
    if S.autoEquip ~= nil then
        setupRow(128);
        local on = S.autoEquip == true;
        if button(on and 'Auto-equip: on' or 'Auto-equip: off', 'autoequip', 128, 0, on and 'on' or nil) then
            enqueue('/say !squad autoequip ' .. (on and 'off' or 'on'));
            S.autoEquip = not on;
            ask(1.5);
        end
        -- (1.26g, FalconX51; the user: one button, lit while it is on) best gear once = on, then off again
        tooltip((on and 'Lit: your mates wear the best gear you gave the squad and pick again each time they are called.\nClick to switch it off: they keep what they wear now, and you can change any piece by hand.\nWith the launcher\'s "Squad gets all gear" on, the choice is from everything their jobs can wear.'
            or 'Click: every mate puts on the best gear you gave the squad for its job and level, and the button lights up.\nFor best gear just once, click it again: the gear stays and the choice is yours again.\nWith the launcher\'s "Squad gets all gear" on, the choice is from everything their jobs can wear.')
            .. ((X.caps and X.caps.gearlock) and '\nA slot locked with its padlock (Gear) is never changed by Auto-equip.' or ''));
    end
    if S.idle ~= nil then
        -- (1.43) !squad idle: emotes and /sit while you stand still out of a fight
        setupRow(86);
        local on = S.idle == true;
        if button(on and 'Idle: on' or 'Idle: off', 'idlefun', 86, 0, on and 'on' or nil) then
            enqueue('/say !squad idle ' .. (on and 'off' or 'on'));
            S.idle = not on;
            ask(1.5);
        end
        tooltip(on and 'Lit: while you stand still out of a fight, your mates do a calm emote now and then, and after half a minute or so most of them sit down. They get up when you move or a fight starts.\nClick to switch it off: they just stand.\nResting to get HP and MP back is the Rest button.\nIn a macro:  /say !squad idle on | off'
            or 'Off: your mates just stand while you wait.\nClick: while you stand still out of a fight they do a calm emote now and then and may sit down.\nResting to get HP and MP back is the Rest button.\nIn a macro:  /say !squad idle on | off');
    end
    if X.idleRest ~= nil and X.caps and X.caps.idlerest then
        -- (1.52, 2026-12-03, Discord Frost / TheGreatCacnea) !squad idlerest: resting (/heal) when you stand still, apart from Idle
        setupRow(86);
        local on = X.idleRest == true;
        if button(on and 'Rest: on' or 'Rest: off', 'idlerest', 86, 0, on and 'on' or nil) then
            enqueue('/say !squad idlerest ' .. (on and 'off' or 'on'));
            X.idleRest = not on;
        end
        tooltip(on and 'Lit: out of a fight, once you stand still a few seconds, a mate that is not at full HP or MP sits down (/heal) and rests to full. It gets up when you move.\nThis is apart from Idle (emotes and /sit).\nIn a macro:  /say !squad idlerest on | off'
            or 'Off: your mates rest only when you rest, or at a camp.\nClick: out of a fight, once you stand still, a mate that is not full rests (/heal).\nIn a macro:  /say !squad idlerest on | off');
    end
    if S.adv then
        setupRow(84);
        if button('Advanced', 'advanced', 84, 0, S.showAdvanced and 'selected' or nil) then S.showAdvanced = not S.showAdvanced; end
        tooltip('Follow distance, resting at camp, call order and each mate\'s wait before fighting');
    end
    if S.adv and S.showAdvanced then
        gap(2);
        advancedPanel();
    end

    -- (1.27) the banner shows while a mate that is out has something only its next call applies: what the server
    -- reports (a Rule Set chosen or saved in Gambits, a Role or job change: the Rules line says "Apply needed") or a
    -- change this menu sent that the server does not report (gear, sub job, range...). It goes when the mate was called.
    local waiting = 0;
    for _, mate in ipairs(S.mates) do if X.pending(mate) then waiting = waiting + 1; end end
    if waiting > 0 then
        gap(2);
        colorText(C.warn, 'Changes take effect when your mates are called again.');
        X.fit(96, 10);
        if button('Apply now', 'apply', 96, 0, 'go') then applyNow(); end
        tooltip('Dismisses the squad and calls everyone again.'
            .. ((X.caps and X.caps.reapply1) and ' To call only one mate again, use Apply on its card.' or ''));
    end
    X.group();
    X.listHead();   -- (1.75) Arrange and the pages

    local open, began = beginChild('##sm_squadlist', 0, -2, false);
    if open then
        if #S.mates == 0 then
            gap(20);
            dimText(now() < S.waitUntil and '   Asking the server...' or '   No squad mates yet (or no answer yet). Press Refresh.');
            dimText('   Make one in chat:  !squad new Bob WAR');
        end
        if S.arrange and #S.mates > 1 then
            X.arrangeList();
        else
            local list, _, _, from = X.pageMates();   -- (1.75) in your order, one page
            local rows = {};
            for _, mate in ipairs(list) do
                local y = X.drag and X.imNumber('GetCursorScreenPos', 2);
                X.mateCard(mate);
                gap(2);
                if y then rows[#rows + 1] = { mate.slot, y, X.imNumber('GetCursorScreenPos', 2) or y }; end
            end
            if #rows > 0 then X.dragCards(rows, from); end
        end
    end
    endChild(began);
end

-- (1.83p) a long line: wrapped in the new menu, whose window may be narrower than the line; without plans drawn as in the release
function X.longLine(text)
    if X.plan ~= nil and X.plan.on() then wrapped(text, C.dim); else dimText(text); end
end

-- ---------------------------------------------------------------- Dualbox tab
local function notRunning()
    gap(30);
    colorText(C.text, '   Your second character is not running.');
    X.longLine('   Press DUALBOX in the launcher. The second window needs the followme addon (0.8 or newer).');
end

local gambitsPanel;
local fit;                       -- defined with the sheet helpers below; the gambit rows use it too

local function dualboxTab()
    local duo = S.duo;
    if not duo then notRunning(); return; end

    local open, began = beginChild('##sm_duocard', 0, 108, true, true);
    if open then
        colorText(C.gold, duo.name or '?');
        imgui.SameLine(0, 10);
        local jobs = string.format('%s %s', duo.job or '?', duo.level or '?');
        if duo.sub and duo.sub ~= 'NON' and duo.sub ~= '' then jobs = jobs .. string.format(' / %s %s', duo.sub, duo.sublevel or '?'); end
        colorText(C.text, jobs);
        imgui.SameLine(0, 12);
        dimText('TP ' .. tostring(duo.tp or '?'));
        gap(2);
        local hp, mp = tonumber(duo.hp) or 0, tonumber(duo.mp) or 0;
        bar(hp / 100, C.hp, 'HP ' .. hp .. '%', 250);
        imgui.SameLine(0, 10);
        bar(mp / 100, C.mp, 'MP ' .. mp .. '%', 250);
        gap(2);
        dimText('Doing: ' .. tostring(duo.follow or ''));
    end
    endChild(began);
    gap(6);

    local on = duo.auto == 'on';
    if button(on and 'AUTO  ON' or 'AUTO  OFF', 'duoauto', 130, 34, on and 'on' or nil) then
        queueDuo({ auto = on and 'off' or 'on' });
        duo.auto = on and 'off' or 'on';
    end
    tooltip('Follow, assist and attack with you, and run his gambits');
    imgui.SameLine(0, 16);
    if has('BeginGroup') then imgui.BeginGroup(); end
    dimText('Profile');
    for i, role in ipairs(ROLES) do
        if i > 1 then imgui.SameLine(0, 4); end
        if button(role, 'duoprofile' .. role, 74, 0, duo.profile == role and 'selected' or nil) then
            queueDuo({ profile = role });
            duo.profile = role;
        end
        tooltip(ROLE_INFO.DUO[role]);
    end
    if has('EndGroup') then imgui.EndGroup(); end
    gap(8);

    -- casting on unclaimed targets is always on (no switch): if it was ever turned off, it is turned back on
    if duo.unclaimed == 'off' and not S.unclaimedFixed then
        S.unclaimedFixed = true;
        queueDuo({ unclaimed = 'on' });
    end
    if has('Separator') then imgui.Separator(); end
    dimText('Gambit engine: ' .. ((duo.master and duo.master ~= '') and duo.master or '?') .. '     ' .. ((duo.gate and duo.gate ~= '') and duo.gate or ''));
    if duo.last and duo.last ~= '' then dimText('Last action: ' .. duo.last); end

    gap(6);
    if button(S.duoGambits and 'Hide gambits' or 'Gambits', 'duogambits', 120, 26, S.duoGambits and 'selected' or nil) then
        S.duoGambits = not S.duoGambits;
        if S.duoGambits then readSheet(now()); end
    end
    tooltip('His current job\'s gambit rows; this is the dualbox character, not your squad');
    imgui.SameLine(0, 10);
    dimText(S.duoGambits and ((S.sheet and (#S.sheet.rows .. ' rows')) or 'loading...') or '');
    if S.duoGambits then
        gap(6);
        gambitsPanel(170);
    end
end

-- ---------------------------------------------------------------- Gambits panel (inside Dualbox)
gambitsPanel = function(height)
    local duo = S.duo;
    if not duo then notRunning(); return; end
    local old = duoVersion() < 0.009;

    colorText(C.gold, (duo.name or '?') .. '  -  ' .. (duo.job or '?') .. ' gambits');
    imgui.SameLine(0, 14);
    dimText('profile');
    imgui.SameLine(0, 4);
    colorText(C.text, tostring(duo.profile or '?'));
    imgui.SameLine(0, 14);
    colorText(duo.master == 'ON' and C.good or C.dim, 'engine ' .. ((duo.master and duo.master ~= '') and duo.master or '?'));
    dimText('Tick a row to use it, untick to skip it. Order is priority: the first row that can act, acts.');
    if old then colorText(C.warn, 'The second window has an older followme addon: run install_servermenu.py to switch single rows here.'); end
    if duo.sheet == 'japanese' then
        colorText(C.bad, 'These rows were made while the game language was Japanese; the engine cannot find them. Press Reset rows.');
    end
    gap(4);

    local sheet = S.sheet;
    local open, began = beginChild('##sm_rows', 0, height or 240, true);
    if open then
        if not sheet then
            gap(16);
            dimText('   His gambit sheet ' .. (S.sheetError or 'is not loaded yet') .. '.');
            if S.sheetPath then dimText('   ' .. S.sheetPath); end
        else
            for position, row in ipairs(sheet.rows) do
                if not row.empty then
                    local enabled = rowEnabled(row);
                    dimText(string.format('%2d', position));
                    imgui.SameLine(0, 8);
                    local box = { enabled };
                    local name = rowName(row);
                    local label = fit(name, 246);
                    if has('Checkbox') then
                        if imgui.Checkbox(label .. '##row' .. row.id .. position, box) and not old then setRow(row, box[1]); end
                    else
                        if button((enabled and '[x] ' or '[ ] ') .. label, 'row' .. row.id .. position, 0, 0) and not old then setRow(row, not enabled); end
                    end
                    local help = name;
                    if type(row.actions) == 'table' and #row.actions > 0 then help = help .. '  -  ' .. table.concat(row.actions, ', '); end
                    tooltip(help);
                    local layer = LAYERS[row.layer or ''];
                    imgui.SameLine(px(330), 0);
                    colorText(layer and layer[2] or C.dim, layer and layer[1] or tostring(row.layer or ''));
                    imgui.SameLine(px(430), 0);
                    dimText(TARGETS[row.target or ''] or tostring(row.target or ''));
                    imgui.SameLine(px(530), 0);
                    if button('^', 'up' .. position, 22, 0) and not old then moveRow(position, -1); end
                    tooltip('Higher priority');
                    imgui.SameLine(0, 2);
                    if button('v', 'down' .. position, 22, 0) and not old then moveRow(position, 1); end
                    tooltip('Lower priority');
                end
            end
        end
    end
    endChild(began);

    if button('Reset rows', 'resetrows', 110, 0) then queueDuo({ reset = true }); end
    tooltip('Puts this job\'s rows back to the normal sheet (the engine keeps a .bak), then re-applies the profile');
    imgui.SameLine(0, 8);
    if button('Engine window', 'titanui', 120, 0) and not old then queueDuo({ ops = { 'titanui' } }); end
    tooltip('Shows or hides the gambit engine\'s own big window in the second game window');
    imgui.SameLine(0, 12);
    dimText(S.duoPending and 'sending...' or (S.sheet and (#S.sheet.rows .. ' rows') or ''));
end

-- ---------------------------------------------------------------- Diagnostics tab
local function resultLine(line)
    if line:sub(1, 5) == 'FAIL:' then wrapped('x  ' .. line:sub(7), C.bad);
    elseif line:sub(1, 3) == 'ok:' then wrapped('o  ' .. line:sub(5), C.good);
    elseif line:sub(1, 2) == '=>' then wrapped(line, C.gold);
    else wrapped(line, C.text); end
end

local function diagnosticsTab()
    local duo = S.duo;
    if not duo then notRunning(); return; end

    local open, began = beginChild('##sm_diag', 0, -2, false);
    if open then
        heading('What the engine says');
        wrapped('State: ' .. ((duo.gate and duo.gate ~= '') and duo.gate or 'not asked yet'), C.text);
        if duo.last and duo.last ~= '' then wrapped('Last action: ' .. duo.last, C.dim); end
        local any = false;
        for _, key in ipairs({ 'why1', 'why2', 'why3' }) do
            if duo[key] and duo[key] ~= '' then
                if not any then dimText('Not firing:'); any = true; end
                wrapped('   ' .. duo[key], C.warn);
            end
        end
        if duo.actions and duo.actions ~= '' then wrapped('Actions: ' .. duo.actions, C.dim); end
        if duo.buffs and duo.buffs ~= '' then wrapped('Status data from: ' .. duo.buffs, C.dim); end
        gap(8);

        heading('Can he cast it?');
        dimText('Press Check during a fight: it tests, one by one, what he needs before he can cast.');
        if has('InputText') then
            if has('PushItemWidth') then imgui.PushItemWidth(px(180)); end
            imgui.InputText('##sm_spell', S.spell, 32);
            if has('PopItemWidth') then imgui.PopItemWidth(); end
            imgui.SameLine(0, 6);
        end
        if button('Check', 'probe', 80, 0) then
            local spell = tostring(S.spell[1] or ''):gsub('[^%w%s\'%-]', ''):gsub('^%s+', ''):gsub('%s+$', '');
            if spell == '' then spell = 'Dia'; end
            setCfg('spell', spell);
            queueDuo({ probe = spell });
        end
        for i = 1, 18 do
            local line = duo['probe' .. i];
            if line and line ~= '' then resultLine(line); end
        end
        gap(8);

        local stamp = tonumber(duo.fightat);
        local age = stamp and math.max(0, os.time() - stamp) or nil;
        local title = 'Last fight' .. (age and (' (' .. age .. ' s ago)') or '') .. '##sm_lastfight';
        local show = true;
        if has('CollapsingHeader') then show = imgui.CollapsingHeader(title); else heading('Last fight'); end
        if show then
            if duo.fight1 and duo.fight1 ~= '' then
                for i = 1, 10 do
                    local line = duo['fight' .. i];
                    if line and line ~= '' then resultLine(line); end
                end
            else
                dimText('No fight recorded yet. It is taken automatically while he is engaged.');
            end
        end
    end
    endChild(began);
end

-- ---------------------------------------------------------------- my own auto (AutoBot, the addon the second window uses)
local function myAutoOn()
    return tostring(S.cfg.auto_me) == 'true';
end

-- (1.23, 2026-11-19) the rules for your own character moved from the addon "Gambits" to "autobox" (the name Gambits
-- now belongs to the squad Rule Set editor). autobox is not loaded at start: AUTO loads it, and /autobox commands are
-- only sent while it is loaded (it keeps a flag file while it runs), so nobody sees a command error for it.
local function autoboxLoaded()
    local ok, found = pcall(function ()
        local base = AshitaCore:GetInstallPath();
        if not base:match('[/\\]$') then base = base .. '\\'; end
        local f = io.open(base .. 'config\\addons\\Gambits\\autobox_loaded.flag', 'r');
        if f then f:close(); return true; end
        return false;
    end);
    return ok and found == true;
end

-- (1.26c, 2026-11-21: Altair's Monk used Boost by itself while MY AUTO showed OFF) autobox keeps its own master switch per
-- character, across sessions, and MY AUTO switches it on. When the menu then wants it off again (MY AUTO off, Stop, or a new
-- session after the game was closed with MY AUTO on) while autobox is not running, no /autobox off could be sent: the switch
-- stayed on, and the next time autobox was loaded (by hand, for its Parser or EXP Watch) your rules ran while this menu said
-- OFF. That /autobox off is now kept, for that character only and across restarts, until autobox runs while that character
-- is logged in. It is dropped when you switch autobox yourself (/autobox on|off|toggle: your choice wins), when you switch
-- MY AUTO on, or when autobox's own saved switch for the character is already off.
-- autobox's flag file holds the time it was loaded; one older than this menu's own load is left over from an earlier game.
-- Known limit: both game windows share that flag file, so with the second window's autobox running the main window cannot
-- tell whether its own autobox runs.
local function autoboxStamp()
    local ok, stamp = pcall(function ()
        local base = AshitaCore:GetInstallPath();
        if not base:match('[/\\]$') then base = base .. '\\'; end
        local f = io.open(base .. 'config\\addons\\Gambits\\autobox_loaded.flag', 'r');
        if not f then return nil; end
        local text = f:read('*l');
        f:close();
        return tonumber(text);
    end);
    if not ok or not stamp then return nil; end
    if S.menuLoadedAt and stamp < S.menuLoadedAt - 30 then return nil; end   -- (the start script loads its addons within seconds)
    return stamp;
end

-- The kept /autobox off is one small file per character: config/addons/servermenu/autobox_off_owed_<name>.flag (a file of its
-- own, not settings.cfg: both game windows load this menu, and each rewrites the whole settings file).
-- owedAutoboxOff(name) -> is one kept;  owedAutoboxOff(name, true|false) -> keep it / drop it.
local function owedAutoboxOff(name, keep)
    local base = installPath();
    if not base or not name or name == '' or name == 'default' then return false; end
    local path = base .. 'config/addons/servermenu/autobox_off_owed_' .. name .. '.flag';
    if keep == nil then
        local f = io.open(path, 'r');
        if f then f:close(); return true; end
        return false;
    elseif keep then
        mkdir(base .. 'config/addons/servermenu/');
        local f = io.open(path, 'w');
        if f then f:write(tostring(os.time())); f:close(); end
        return true;
    end
    os.remove(path);
    return false;
end

-- autobox's own saved master switch for the character logged in now (its characters/<name>_<id>/switches.lua):
-- true, false, or nil when it cannot be read
local function savedAutoboxOn()
    local ok, on = pcall(function ()
        local party = AshitaCore:GetMemoryManager():GetParty();
        local stem = tostring(party:GetMemberName(0) or ''):gsub('[^%w_%-]', '_');
        local f = io.open(installPath() .. 'config/addons/Gambits/characters/' .. stem .. '_' .. tostring(party:GetMemberServerId(0)) .. '/switches.lua', 'r');
        if not f then return nil; end
        local value = f:read('*a'):match('Player%s*=%s*(%a+)');
        f:close();
        if value == 'true' then return true; elseif value == 'false' then return false; end
        return nil;
    end);
    if ok then return on; end
    return nil;
end

-- drops the /autobox off lines still waiting in the queue (you switched autobox yourself: your choice wins)
local function dropQueuedAutoboxOff()
    for i = #S.queue, 1, -1 do if S.queue[i].command == '/autobox off' then table.remove(S.queue, i); end end
end

-- the kept /autobox off for this character, sent once autobox runs (and a character exists: before that autobox refuses it)
local function sendOwedAutoboxOff(name)
    if myAutoOn() or not owedAutoboxOff(name) or not autoboxStamp() then return; end
    owedAutoboxOff(name, false);
    if savedAutoboxOn() == false then return; end   -- already off (switched some other way): nothing to send
    enqueue('/autobox off', 0.5, name);
    enqueue('/autobox off', 3.0, name);
end

-- AutoBot reads this file before it rests anyone. Written on every toggle and
-- forced to "off" at addon load, so resting is never on by accident.
local function auto_flag_character()
    local ok, name =
        pcall(function()
            return AshitaCore:GetMemoryManager():GetParty():GetMemberName(0)
        end)

    name = ok and tostring(name or '') or ''
    name = name:match('^%s*(.-)%s*$') or ''

    if name == '' then
        return 'default'
    end

    return (name:gsub('[^%w_]', '_'))
end

local function writeAutoFlag(on)
    pcall(function()
        local base = tostring(AshitaCore:GetInstallPath());

        if base:sub(-1) == '/' then
            base = base:sub(1, -2);
        end

        local value = on and 'on' or 'off';

        -- Write the character file and the fallback, so a moment where the
        -- character name cannot be read can never disagree with the button.
        for _, name in ipairs({ auto_flag_character(), 'default' }) do
            local file = io.open(base .. '/config/addons/AutoBot/auto_mode_' .. name .. '.flag', 'w');

            if file then
                file:write(value);
                file:close();
            end
        end
    end);
end


-- The menu is loaded at the character-select screen, where the party name cannot
-- be read: the load-time "off" then lands only in the default file and this
-- character's own file keeps an old "on" that AutoBot would believe. Once the
-- character exists, mirror the button into their own file too.
local auto_flag_synced = nil
local auto_flag_next_check = 0

local function syncAutoFlag()
    local now = os.clock()

    if now < auto_flag_next_check then
        return
    end

    auto_flag_next_check = now + 1.0

    local name = auto_flag_character()

    if name == 'default' then
        auto_flag_synced = nil
        return
    end

    sendOwedAutoboxOff(name)

    if name == auto_flag_synced then
        return
    end

    auto_flag_synced = name

    local okBase, base = pcall(function()
        return tostring(AshitaCore:GetInstallPath())
    end)

    if not okBase or not base then
        return
    end

    if base:sub(-1) == '/' then
        base = base:sub(1, -2)
    end

    local probe = io.open(base .. '/config/addons/AutoBot/auto_mode_' .. name .. '.flag', 'r')

    -- A character that never pressed the button has no file and is not ours to
    -- switch off: the second window's job sheet keeps running.
    if not probe then
        return
    end

    local lastSession = probe:read('*l')   -- what MY AUTO was when this character's last session ended
    probe:close()

    if not myAutoOn() then
        -- Gambits keeps its per-character master switch across sessions, and the
        -- startup script's /autobox off runs before a character exists, where it
        -- is refused. Send it again now that there is one.
        if autoboxLoaded() then
            enqueue('/autobox off', 0.5, name)   -- (1.26c: for this character only)
            enqueue('/autobox off', 3.0, name)
        end
        -- (1.26c) the game was closed with MY AUTO on: keep the off for this character until autobox runs; if it runs
        -- now, the two lines above are that off
        if autoboxStamp() then
            owedAutoboxOff(name, false)
        elseif lastSession == 'on' then
            owedAutoboxOff(name, true)
        end
    end

    writeAutoFlag(myAutoOn())
end

-- The job he is on right now. (Auto mode was written for MNK only: "/ab job MNK on" and the Weaponskill "Combo"
-- were sent whatever job you had changed to, so on any other job the job module and the Weaponskill were wrong.)
local AUTO_JOBS = { 'WAR', 'MNK', 'WHM', 'BLM', 'RDM', 'THF', 'PLD', 'DRK', 'BST', 'BRD', 'RNG', 'SAM', 'NIN', 'DRG', 'SMN', 'BLU', 'COR', 'PUP', 'DNC', 'SCH', 'GEO', 'RUN' };
local function myAutoJob()
    local ok, id = pcall(function ()
        return AshitaCore:GetMemoryManager():GetPlayer():GetMainJob();
    end);
    return (ok and AUTO_JOBS[tonumber(id) or 0]) or 'MNK';
end

local function setMyAuto(on)
    setCfg('auto_me', on and 'true' or 'false');
    writeAutoFlag(on);
    -- on: the job you are on now. off: the job auto was started on (you may have changed job since)
    local job = on and myAutoJob() or (S.autoJob or myAutoJob());
    S.autoJob = on and job or nil;
    if on then
        owedAutoboxOff(auto_flag_character(), false);   -- (1.26c) MY AUTO on: nothing is kept back any more
        enqueue('/addon load autobot', 0.1);
        enqueue('/addon load autobox', 0.3);   -- (its rules; loading it twice only prints a notice)
        enqueue('/ab resume', 0.9);
        enqueue('/ab combat autoengage on', 1.1);
        enqueue('/ab combat approach on', 1.3);
        enqueue('/ab combat autoface on', 1.5);
        enqueue('/ab combat autotarget on', 1.7);
        -- Configured by command, not in the profile: AutoBot saves its own
        -- in-memory config on exit, so a hand-edited settings file is written
        -- back to its old values. These commands change memory and save it.
        -- Weaponskills belong to Gambits alone: its "Best Weapon Skill" row uses the strongest one you have learned
        -- for the weapon in your hand, on any job, and moves up as you learn more. AutoBot's own autows is one
        -- fixed skill (it was set to Combo here), so it is switched off instead of on.
        enqueue('/ab autows off', 2.0);
        enqueue('/ab hprest on', 2.4);
        enqueue('/ab job ' .. job .. ' on', 2.6);
        enqueue('/autobox on', 2.8);
        -- AutoBot's own addon load can still be finishing when the first pass
        -- runs, and a /ab sent to an addon that is not listening yet is simply
        -- lost. Send the two that matter again, later, then print what the
        -- modules actually believe so a silent miss is visible.
        enqueue('/ab autows off', 4.5);
        enqueue('/ab job ' .. job .. ' on', 4.8);
        enqueue('/ab hprest on', 5.0);
        enqueue('/ab autows status', 6.2);
        enqueue('/ab job ' .. job .. ' report', 6.6);
        ask(7.0);
    else
        if autoboxLoaded() then enqueue('/autobox off', 0, auto_flag_character()); end   -- (1.26c: for this character only)
        if not autoboxStamp() then owedAutoboxOff(auto_flag_character(), true); end   -- (1.26c) autobox not running: send it when it is
        enqueue('/ab combat autotarget off', 0.2);
        enqueue('/ab combat autoengage off', 0.4);
        enqueue('/ab combat approach off', 0.6);
        enqueue('/ab combat autoface off', 0.8);
        enqueue('/ab autows off', 1.0);
        enqueue('/ab hprest off', 1.2);
        enqueue('/ab stopfollow', 1.4);
        enqueue('/ab job ' .. job .. ' off', 1.5);
        enqueue('/heal off', 1.6);
        enqueue('/addon unload autobot', 2.2);
        ask(2.8);
    end
end

local function autoTab()
    local on = myAutoOn();
    if button(on and 'MY AUTO  ON' or 'MY AUTO  OFF', 'myauto', 170, 34, on and 'on' or nil) then
        setMyAuto(not on);
    end
    tooltip('Gambits runs your job sheet: Weaponskills and abilities, the same sheet the second window uses');
    imgui.SameLine(0, 12);
    if button('Stop', 'myautostop', 80, 34) then
        setMyAuto(false);
    end
    tooltip('Gambits off, auto-attack off, stands you up if you were resting');
    gap(6);
    colorText(C.text, 'Same job sheet and rest rules as the second window.');
    X.longLine('On: attacks the target you picked, walks to it and faces it; Gambits then runs your job sheet.');
    X.longLine('While auto is on he rests below 35% HP or when party MP falls to 50%, and stands at 90%.');
    X.longLine('Your squad and the second window rest when you rest, so the healer only heals when you sit.');
    dimText('It does not follow anyone, so it never walks away from your camp.');
    gap(6);
    X.longLine('On loads AutoBot; off turns Gambits off, stands you up and unloads AutoBot entirely.');
    dimText('Nothing AutoBot owns - resting included - can run until you press the button.');
    gap(4);
    X.longLine('Your sheet: config/addons/Gambits/jobs/' .. myAutoJob() .. '.lua - the same file the second window reads.');
    X.longLine('Weaponskill: the best one you have learned for your weapon (the Best Weapon Skill row of your sheet).');
end

-- ---------------------------------------------------------------- (1.40) the Bots tab
-- The bot players in your party and the Rule Set (Gambits) each one uses while it stays in your party. The server
-- (bots.lua !bots party panel) answers squadpanel:botp|Name|JOB|lvl|SUB|slvl|set number (0 = its job rules)|set name,
-- squadpanel:bots|JOB|num|name for every Rule Set of those jobs, then squadpanel:botend|count.
X.bots = { list = {}, sets = {}, loaded = false, asked = -1000, waiting = 0 };

function X.botLine(payload)
    local oname, orole, orange = payload:match('^botopt|([^|]*)|(%d+)|(%d+)$');
    if oname then
        X.botsIn = X.botsIn or { list = {}, sets = {} };
        X.botsIn.opt = X.botsIn.opt or {};
        X.botsIn.opt[oname] = { role = tonumber(orole), range = tonumber(orange) };
        return true;
    end
    local name, job, lvl, sub, slvl, num, setName = payload:match('^botp|([^|]*)|([^|]*)|(%d+)|([^|]*)|(%d+)|(%d+)|(.*)$');
    if name then
        X.botsIn = X.botsIn or { list = {}, sets = {} };
        local o = (X.botsIn.opt or {})[name] or {};
        X.botsIn.list[#X.botsIn.list + 1] = { name = name, job = job, lvl = tonumber(lvl), sub = sub, slvl = tonumber(slvl), num = tonumber(num), setName = setName,
            role = o.role or 0, range = o.range or 0 };
        return true;
    end
    local sjob, snum, sname = payload:match('^bots|([^|]*)|(%d+)|(.*)$');
    if sjob then
        X.botsIn = X.botsIn or { list = {}, sets = {} };
        X.botsIn.sets[sjob] = X.botsIn.sets[sjob] or {};
        table.insert(X.botsIn.sets[sjob], { num = tonumber(snum), name = sname });
        return true;
    end
    if payload:match('^botend|%d+$') then
        local got = X.botsIn or { list = {}, sets = {} };
        X.bots.list, X.bots.sets, X.bots.loaded, X.bots.waiting = got.list, got.sets, true, 0;
        X.botsIn = nil;
        return true;
    end
    return false;
end

function X.askBots(delay)
    X.botsIn = nil;
    enqueue('/say !bots party panel', delay or 0);
    X.bots.asked, X.bots.waiting = now(), now() + (delay or 0) + 5;
end

function X.botsTab()
    local b = X.bots;
    if b.asked < 0 or (#S.queue == 0 and now() - b.asked > 20) then X.askBots(); end   -- current while it is shown
    if button('Refresh', 'botsrefresh', 90, 0, now() < b.waiting and 'busy' or nil) then X.askBots(); end
    tooltip('Ask the server again which bot players are in your party');
    imgui.SameLine(0, 10);
    dimText(b.loaded and (#b.list .. ' bot player' .. (#b.list == 1 and '' or 's') .. ' in your party') or 'Asking the server...');
    gap(4);
    dimText('A bot player you recruit plays like a squad mate while it stays in your party: give it a Gambits Rule Set,');
    dimText('a role and a range here, and it holds your camp (Camp row; it can pull too). When it leaves, it plays its own way again.');
    dimText('Conditions a bot cannot judge (skillchains, some newer ones) never fire.');
    gap(4);
    if X.recruitsSection then X.recruitsSection(); end   -- RECRUITS (1.69)
    if b.loaded and #b.list == 0 then
        colorText(C.text, 'No bot players in your party.');
        dimText('Invite one with /tell <Name> join my party, then press Refresh.');
        return;
    end
    for i, bot in ipairs(b.list) do
        if i > 1 and has('Separator') then imgui.Separator(); end
        do
            colorText(C.gold, bot.name);
            imgui.SameLine(0, 10);
            colorText(C.text, string.format('%s %d', bot.job, bot.lvl or 0) .. ((bot.sub ~= '-' and bot.sub ~= '') and string.format(' / %s %d', bot.sub, bot.slvl or 0) or ''));
            imgui.SameLine(0, 12);
            dimText(bot.num ~= 0 and string.format('Using Rule Set %d: %s', bot.num, bot.setName) or 'Using its own job rules');
            if X.recruitButton then X.recruitButton(bot, i); end   -- RECRUITS (1.69)
            gap(2);
            local own = bot.num == 0;
            if button('Job rules', 'botoff' .. i, 90, 0, own and 'selected' or nil) and not own then
                enqueue(string.format('/say !bots gambit %s off panel', bot.name), 0);
                X.bots.waiting = now() + 5;
            end
            tooltip('The rules every ' .. bot.job .. ' bot player uses');
            local sets = b.sets[bot.job] or {};
            for _, set in ipairs(sets) do
                local label = string.format('%d %s', set.num, set.name);
                X.fit(math.max(90, #label * 8));
                local chosen = bot.num == set.num;
                if button(label, 'botset' .. i .. '_' .. set.num, 0, 0, chosen and 'selected' or nil) and not chosen then
                    enqueue(string.format('/say !bots gambit %s %d panel', bot.name, set.num), 0);
                    X.bots.waiting = now() + 5;
                end
            end
            if #sets == 0 then
                imgui.SameLine(0, 10);
                dimText('No ' .. bot.job .. ' Rule Sets yet: make one in Gambits (SQUAD tab).');
            end
            gap(2);
            -- its role (what the squad and the other bots count it as: Tank, Melee, Mage, Ranged targets) and its range
            -- (1.62) with stock1 a bot's role is its party role in Gambits (SQUAD tab, Party roles): no buttons here
            if not X.stockSets() then dimText('Role'); end
            local roles = { { 0, 'By job', 'auto' }, { 1, 'Tank', 'tank' }, { 2, 'Melee', 'melee' }, { 3, 'Mage', 'mage' }, { 4, 'Ranged', 'ranged' } };
            for _, r in ipairs(X.stockSets() and {} or roles) do
                X.fit(80);
                local on = (bot.role or 0) == r[1];
                if button(r[2], 'botrole' .. i .. '_' .. r[1], 70, 0, on and 'selected' or nil) and not on then
                    enqueue(string.format('/say !bots set %s role %s panel', bot.name, r[3]), 0);
                    X.bots.waiting = now() + 5;
                end
            end
            if not X.stockSets() then
                tooltip('Who the squad mates and the other bots count it as (a named tank is cured and protected first). By job: what its job is.');
            end
            dimText('Range');
            local ranges = { { 0, 'By job', 'job' }, { 1, 'Melee', 'melee' }, { 2, 'Mid', 'mid' }, { 3, 'Far', 'far' } };
            for _, r in ipairs(ranges) do
                X.fit(80);
                local on = (bot.range or 0) == r[1];
                if button(r[2], 'botrange' .. i .. '_' .. r[1], 70, 0, on and 'selected' or nil) and not on then
                    enqueue(string.format('/say !bots set %s range %s panel', bot.name, r[3]), 0);
                    X.bots.waiting = now() + 5;
                end
            end
            tooltip('Melee: it fights next to the monster. Mid / Far: it keeps 15 / 20 yalms from it (casters, ranged attacks). By job: mages stay back, the rest melee.');
        end
        gap(4);
    end
end

-- ---------------------------------------------------------------- (1.69) recruits, in the Bots tab
-- RECRUITS begin (recruits stage 1; server: modules/custom/lua/squad_recruits.lua, !recruit)
-- A recruit is a bot player that belongs to you: it is listed here while it is away too. The server says cap3
-- ...,recruits and answers !recruit panel with squadpanel:rec|<id>|<name>|<JOB>|<level>|<SUB or ->|<sub level>|<status>,
-- then squadpanel:recend|<how many>|<the most>. Status: 0 away, 1 with you, 2 on its way, 3 not in this world any more.
X.recruits = { list = {}, max = 0, loaded = false, asked = -1000, waiting = 0, capAsked = -1000 };

function X.recruitsOn()
    return X.caps ~= nil and X.caps.recruits == true;
end

function X.recruitLine(payload)
    local id, name, job, lvl, sub, slvl, st = payload:match('^rec|(%d+)|([^|]*)|([^|]*)|(%d+)|([^|]*)|(%d+)|(%d+)$');
    if id then
        -- (an answer that never reached its end line is not added to: its rows are older than a few seconds)
        if X.recruitsIn == nil or now() - (X.recruitsInAt or 0) > 3 then X.recruitsIn = {}; end
        X.recruitsInAt = now();
        X.recruitsIn[#X.recruitsIn + 1] = { id = tonumber(id), name = name, job = job, lvl = tonumber(lvl), sub = sub, slvl = tonumber(slvl), st = tonumber(st) };
        return true;
    end
    -- (1.71, Squadmates V2; cap3 recrow) recslot|<id>|<slot>|<r or e>: this recruit's squad card is in that slot
    local sid, sslot, skind = payload:match('^recslot|(%d+)|(%d+)|([re])$');
    if sid then
        X.recruitSlotsIn = X.recruitSlotsIn or {};
        X.recruitSlotsIn[tonumber(sslot)] = { id = tonumber(sid), kind = skind };
        return true;
    end
    -- (1.72, Squadmates V2 step 5) recperks|<comforts | normal | mixed>|<the perks that are on, or ->: the world's perks
    local pset, pon = payload:match('^recperks|(%a+)|([^|]*)$');
    if pset then
        X.recruits.perks = { preset = pset, on = (pon ~= '-' and pon ~= '') and pon or '' };
        return true;
    end
    local count, max = payload:match('^recend|(%d+)|(%d+)$');
    if count then
        local r = X.recruits;
        r.list, r.max, r.loaded, r.waiting = (tonumber(count) > 0 and X.recruitsIn) or {}, tonumber(max), true, 0;
        r.slots = X.recruitSlotsIn or {};
        X.recruitsIn, X.recruitSlotsIn = nil, nil;
        return true;
    end
    return X.recMeritLine ~= nil and X.recMeritLine(payload) or false;   -- (1.70) a recruit's merits
end

-- (1.72, Squadmates V2 step 5) the world's perks, one line under the recruits' count (an older server sends none)
X.PERK_TITLES = { comforts = 'all on', normal = 'all off', mixed = 'some on' };   -- (2026-12-14) the launcher has a switch per perk
function X.recruitPerksText()
    local p = X.recruits.perks;
    if p == nil or X.PERK_TITLES[p.preset] == nil then return nil; end
    if p.preset == 'mixed' then
        return string.format('Perks on: %s. The launcher\'s Rules page chooses; !recruit perks lists them.',
            p.on ~= '' and p.on:gsub(',', ', ') or 'none');
    end
    return string.format('Perks: %s. The launcher\'s Rules page chooses; !recruit perks lists them.', X.PERK_TITLES[p.preset]);
end

function X.recruitPerksLine()
    local text = X.recruitPerksText();
    if text then dimText(text); end
end

function X.askRecruits(delay)
    enqueue('/say !recruit panel', delay or 0);
    X.recruits.asked, X.recruits.waiting = now() + (delay or 0), now() + (delay or 0) + 5;
end

-- one of the recruit commands; its answer ends with the list, and `again` seconds later the lists are asked once more
-- (a called recruit needs a few seconds to arrive)
function X.recruitSend(word, name, again)
    enqueue(string.format('/say !recruit %s %s panel', word, name), 0);
    X.recruits.waiting = now() + 5;
    if again then
        X.askRecruits(again);
        if X.askBots then X.askBots(again + 1); end
    end
end

-- the Recruits list at the top of the Bots tab; nothing on a server that does not say "recruits"
function X.recruitsSection()
    local r = X.recruits;
    if X.caps == nil then
        -- (the Bots tab was opened before the Squad tab's answer came in: the cap words are in that answer)
        if now() - r.capAsked > 20 and #S.queue == 0 then r.capAsked = now(); ask(); end
        return;
    end
    if not X.recruitsOn() then return; end
    -- (1.71, Squadmates V2) every recruit has a card on the Squad tab: no list here (Call, Dismiss, Release and Merits
    -- are on its card)
    if X.recrowOn() then
        -- (the list comes with the Squad tab's answer: asked here only while none came yet)
        if not r.loaded and #S.queue == 0 and now() - r.asked > 20 then r.asked = now(); ask(); end
        colorText(C.gold, 'Recruits');
        imgui.SameLine(0, 10);
        dimText(r.loaded and string.format('%d of %d: each has a card on the Squad tab.', #r.list, r.max or 0)
            or 'Your recruits have cards on the Squad tab.');
        X.recruitPerksLine();
        gap(2);
        if has('Separator') then imgui.Separator(); end
        gap(2);
        return;
    end
    if r.asked < 0 or (#S.queue == 0 and now() - r.asked > 20) then X.askRecruits(); end
    colorText(C.gold, 'Recruits');
    imgui.SameLine(0, 10);
    dimText(r.loaded and string.format('%d of %d', #r.list, r.max) or 'Asking the server...');
    X.recruitPerksLine();
    if r.loaded and #r.list == 0 then
        dimText('A recruit is a bot player that belongs to you: it stays in this list while it is away and comes when you call it.');
        dimText('A bot player in your party becomes one with its Recruit button below.');
    end
    local words = { [0] = 'Away', [1] = 'With you', [2] = 'On its way', [3] = 'Not in this world any more' };
    for i, rec in ipairs(r.list) do
        colorText(C.text, rec.name);
        imgui.SameLine(0, 10);
        dimText(string.format('%s %d', rec.job, rec.lvl or 0) .. ((rec.sub ~= '-' and rec.sub ~= '') and string.format(' / %s %d', rec.sub, rec.slvl or 0) or '') .. '   ' .. (words[rec.st] or ''));
        if rec.st == 0 then
            X.fit(80, 12);
            if button('Call', 'reccall' .. i, 70, 0) then X.recruitSend('call', rec.name, 6); end
            tooltip('It logs in beside you and joins your party. You must lead the party, and it needs a free place.');
        elseif rec.st == 1 or rec.st == 2 then
            X.fit(80, 12);
            if button('Dismiss', 'recdis' .. i, 70, 0) then X.recruitSend('dismiss', rec.name, 6); end
            tooltip('It leaves your party and logs out. It stays your recruit.');
        end
        X.fit(80, 6);
        local sure = r.confirm == rec.id and now() < (r.confirmUntil or 0);
        if button(sure and 'Sure?' or 'Release', 'recrel' .. i, 70, 0, sure and 'selected' or nil) then
            if sure then
                r.confirm = nil;
                X.recruitSend('release', rec.name, 4);
            else
                r.confirm, r.confirmUntil = rec.id, now() + 4;
            end
        end
        tooltip('It is a free bot player again and leaves this list. Press twice.');
        if X.recMeritsOn() then   -- (1.70)
            X.fit(80, 6);
            local open = X.recMerits.open == rec.id;
            if button('Merits', 'recmer' .. i, 70, 0, open and 'selected' or nil) then
                X.recMerits.open = (not open) and rec.id or nil;
                if not open then
                    X.recMerits.sheets[rec.id] = nil;
                    X.askRecMerits(rec);
                end
            end
            tooltip('Its own merit points and merits. It earns them as a player does, from level 75, and you spend them for it.');
            if X.recMerits.open == rec.id then X.recMeritsPage(rec, i); end
        end
    end
    gap(2);
    if has('Separator') then imgui.Separator(); end
    gap(2);
end

-- (1.71) does the server give every recruit a squad card? (cap3 recrow)
function X.recrowOn()
    return X.recruitsOn() and X.caps.recrow == true;
end

-- (1.71) on a squad card whose mate is a recruit: Release (and Merits). The recruit list comes with the Squad tab's
-- answer on such a server.
function X.recruitCardButtons(mate, slot)
    if not X.recrowOn() then return; end
    local r = X.recruits;
    local at = r.slots and r.slots[slot];
    if not at then return; end
    local rec, index = nil, nil;
    for i, one in ipairs(r.list) do
        if one.id == at.id then rec, index = one, i; end
    end
    if not rec then return; end
    -- (1.77) Classic: a squad mate that came as New once keeps its character, which stays at home. Nothing to release or to
    -- set here. A recruited bot player can still be set free.
    local home = X.recHome(rec);
    if home and at.kind ~= 'r' then return; end
    X.fit(80, 6);
    local sure = r.confirm == rec.id and now() < (r.confirmUntil or 0);
    if button(sure and 'Sure?' or 'Release', 'crecrel' .. slot, 70, 0, sure and 'selected' or nil) then
        if sure then
            r.confirm = nil;
            enqueue(string.format('/say !recruit release %s', rec.name));
            ask(3);
        else
            r.confirm, r.confirmUntil = rec.id, now() + 4;
        end
    end
    if at.kind == 'r' then
        tooltip(mate.name .. ' is a bot player you recruited. Release: it is a free bot player again and this card goes (its settings stay with it). Press twice.');
    else
        tooltip(mate.name .. ' keeps its card and levels. Release sets its character aside until you call this mate again. Press twice.');
    end
    if X.recMeritsOn() and not home then
        X.fit(80, 6);
        local open = X.recMerits.open == rec.id;
        if button('Merits', 'crecmer' .. slot, 70, 0, open and 'selected' or nil) then
            X.recMerits.open = (not open) and rec.id or nil;
            if not open then
                X.recMerits.sheets[rec.id] = nil;
                X.askRecMerits(rec);
            end
        end
        tooltip('Its own merit points and merits. It earns them as a player does, from level 75, and you spend them for it.');
    end
end

-- (1.71) under the card: the merits page of its recruit, when it is open
function X.recruitCardPage(slot)
    if not (X.recrowOn() and X.recMeritsOn()) then return; end
    local r = X.recruits;
    local at = r.slots and r.slots[slot];
    if not at or X.recMerits.open ~= at.id then return; end
    for i, one in ipairs(r.list) do
        if one.id == at.id and not X.recHome(one) then X.recMeritsPage(one, i); end
    end
end

-- on a party bot's row: Recruit, or "Your recruit"
function X.recruitButton(bot, i)
    if not X.recruitsOn() then return; end
    for _, rec in ipairs(X.recruits.list) do
        if rec.name == bot.name then
            imgui.SameLine(0, 12);
            dimText('Your recruit');
            return;
        end
    end
    X.fit(90, 12);
    if button('Recruit', 'recadd' .. i, 80, 0) then
        X.recruitSend('add', bot.name, 3);
        if X.recrowOn() then ask(4); end   -- (1.71) its new card
    end
    tooltip(X.recrowOn() and 'It becomes yours, with a card on the Squad tab in a free place: it comes when you call it there.'
        or 'It becomes yours: it stays in the Recruits list while it is away, and comes back when you call it.');
end

-- (1.70) a recruit's merits (server: squad_recruit_merits.lua; cap3 recmerits). !recruit merits <Name> panel answers
-- squadpanel:recm|<id>|<name>|<points>|<the most>|<limit points or -1>|<mode 0/1/-1>|<JOB>|<level>|<in the world 0/1>,
-- squadpanel:recmi|<id>|<merit id>|<group>|<NAME>|<upgrades>|<maximum>|<next cost> for each merit of its groups, then
-- squadpanel:recmend|<id>|<how many>. A raise or a lowering (!recruit merit <Name> <merit id> [down] panel) answers the same.
X.recMerits = { open = nil, group = 'hp', sheets = {}, asked = -1000, waiting = 0 };
X.REC_GROUPS = { { 'hp', 'HP / MP' }, { 'attributes', 'Attributes' }, { 'combat', 'Combat' }, { 'magic', 'Magic' },
    { 'others', 'Others' }, { 'job1', 'Job 1' }, { 'job2', 'Job 2' } };

-- (1.77) not while the perk "your merits replace its own" is on (recperks): its own do not
-- count then. It still earns points, and they are there when the perk is off. An older server does not say: shown, as before.
function X.recMeritsOn()
    if not (X.recruitsOn() and X.caps.recmerits == true) then return false; end
    local p = X.recruits.perks;
    return p == nil or (',' .. p.on .. ','):find(',ownerMerits,', 1, true) == nil;
end

-- (1.77) your squad comes as Classic, and this one's character is not out
function X.recHome(rec)
    return X.body ~= nil and X.body.mode == 'classic' and rec.st ~= 1 and rec.st ~= 2;
end

function X.recMeritName(name)
    local text = string.lower(tostring(name)):gsub('_', ' ');
    return (text:gsub('^%l', string.upper));
end

function X.recMeritLine(payload)
    local id, name, points, most, limit, mode, job, lvl, on = payload:match('^recm|(%d+)|([^|]*)|(%d+)|(%d+)|(%-?%d+)|(%-?%d+)|([^|]*)|(%d+)|(%d+)$');
    if id then
        X.recMeritsIn = { id = tonumber(id), name = name, points = tonumber(points), most = tonumber(most), limit = tonumber(limit),
            mode = tonumber(mode), job = job, lvl = tonumber(lvl), online = on == '1', items = {} };
        return true;
    end
    local mid, meritId, group, mname, count, max, cost = payload:match('^recmi|(%d+)|(%d+)|([^|]*)|([^|]*)|(%d+)|(%d+)|(%d+)$');
    if mid then
        local s = X.recMeritsIn;
        if s ~= nil and s.id == tonumber(mid) then
            s.items[#s.items + 1] = { id = tonumber(meritId), group = group, name = mname, count = tonumber(count), max = tonumber(max), next = tonumber(cost) };
        end
        return true;
    end
    local eid, n = payload:match('^recmend|(%d+)|(%d+)$');
    if eid then
        local s = X.recMeritsIn;
        -- (an answer whose lines did not all arrive is not shown: what was there stays)
        if s ~= nil and s.id == tonumber(eid) and #s.items == tonumber(n) then
            X.recMerits.sheets[s.id] = s;
        end
        X.recMeritsIn = nil;
        X.recMerits.waiting = 0;
        return true;
    end
    return false;
end

function X.askRecMerits(rec, delay)
    enqueue(string.format('/say !recruit merits %s panel', rec.name), delay or 0);
    X.recMerits.asked, X.recMerits.waiting = now() + (delay or 0), now() + (delay or 0) + 5;
end

-- raise (or lower) one merit by one; the answer is the page again
function X.recMeritSend(rec, meritId, lower)
    enqueue(string.format('/say !recruit merit %s %d %spanel', rec.name, meritId, lower and 'down ' or ''), 0);
    X.recMerits.asked, X.recMerits.waiting = now(), now() + 5;
end

-- under a recruit's row while its Merits button is lit
function X.recMeritsPage(rec, i)
    local m = X.recMerits;
    local s = m.sheets[rec.id];
    -- asked again now and then while it is open: it earns points as it fights
    if #S.queue == 0 and now() - m.asked > (s == nil and 6 or 20) then X.askRecMerits(rec); end
    if s == nil then
        dimText('   Asking the server for its merits...');
        return;
    end
    if not s.online then
        dimText(string.format('   %s is away. Call it to see and set its merits.', rec.name));
        return;
    end
    colorText(C.text, string.format('   Merit points: %d of %d', s.points, s.most));
    if s.limit >= 0 then
        imgui.SameLine(0, 12);
        dimText(string.format('Limit points: %d / 10000', s.limit));
    end
    imgui.SameLine(0, 12);
    if s.lvl < 75 then dimText('It earns limit points from level 75.');
    elseif s.mode == 1 then dimText('Earning limit points, as you are.');
    elseif s.mode == 0 then dimText('Earning exp, as you are (limit points once its exp is full).');
    else dimText(''); end
    for gi, g in ipairs(X.REC_GROUPS) do
        if gi > 1 then X.fit(84, 4); end
        if button(g[2], 'recmg' .. i .. '_' .. gi, 80, 0, m.group == g[1] and 'selected' or nil) then m.group = g[1]; end
    end
    local shown = 0;
    for _, it in ipairs(s.items) do
        if it.group == m.group then
            shown = shown + 1;
            colorText(C.text, '   ' .. X.recMeritName(it.name));
            imgui.SameLine(0, 10);
            dimText(string.format('%d / %d', it.count, it.max));
            X.fit(30, 12);
            local can = it.count < it.max and s.points >= it.next;
            if button('+', 'recmu' .. i .. '_' .. it.id, 24, 0, (not can) and 'busy' or nil) then X.recMeritSend(rec, it.id, false); end
            tooltip((it.count >= it.max and 'At its maximum.') or (can and string.format('Raise it: %d merit point%s.', it.next, it.next == 1 and '' or 's'))
                or string.format('The next upgrade costs %d merit point%s; it has %d.', it.next, it.next == 1 and '' or 's', s.points));
            X.fit(30, 4);
            local sure = m.lower == it.id and m.lowerFor == rec.id and now() < (m.lowerUntil or 0);
            if button(sure and '?' or '-', 'recmd' .. i .. '_' .. it.id, 24, 0, (it.count <= 0 and 'busy') or (sure and 'selected') or nil) then
                if sure then
                    m.lower = nil;
                    X.recMeritSend(rec, it.id, true);
                else
                    m.lower, m.lowerFor, m.lowerUntil = it.id, rec.id, now() + 4;
                end
            end
            tooltip(it.count <= 0 and 'Nothing to lower.' or 'Lower it by one. The merit points are NOT given back, as in the game\'s own menu. Press twice.');
        end
    end
    if shown == 0 then dimText('   None in this group for its job in this world.'); end
end
-- RECRUITS end

-- ---------------------------------------------------------------- the menu window
local TAB_DRAW = { Squad = squadTab, Bots = X.botsTab, Dualbox = dualboxTab, Auto = autoTab, Diagnostics = diagnosticsTab };

local function setTab(name)
    -- (1.82b, plans1) the new menu's tabs too (Friends, Plan: squadplan.lua)
    if TAB_DRAW[name] or (X.plan ~= nil and X.plan.on() and X.plan.isTab(name)) then S.tab = name; setCfg('tab', name); end
end

local function setOpen(open)
    S.open[1] = open;
    if open then
        X.syncTheme(now(), true);   -- (1.32) a menu that opens has the character's theme in its first frame
        ask();
        -- (first open, plans1) opening is the player's click: the squad ask goes before the menu's own asks
        if (X.caps and X.caps.plans1) or X.trusts('plans1') then
            for _, item in ipairs(S.queue) do
                if item.command == '/say !squad panel' and not item.click then
                    S.clickSeq = (S.clickSeq or 0) + 1;
                    item.click, item.at = S.clickSeq, math.min(item.at, now());
                end
            end
        end
    end
end

-- (1.26g, K-Andy) how see-through the Squads button and the menu's background are: 10-100 percent.
-- (1.26i) It has to stand ABOVE menuWindow: it stood below it, so the menu called a function that did not exist
-- yet and the Squads menu never opened (Hasuko: a red 'Missing PopStyleColor' box after the v0.3.0 patch).
local function opacityOf(key)
    local v = tonumber(S.cfg[key] or '100') or 100;
    return math.max(10, math.min(100, v)) / 100;
end

-- (1.32) the background of a card or panel in the menu at the menu's opacity: the theme's own colour, its alpha times
-- the opacity (one table per theme and value). Text, buttons, lists and the title bar are not made see-through.
function X.childBg(op)
    local key = tostring(X.themeName) .. ':' .. tostring(op);
    if X.childBgKey ~= key then
        local base = nil;
        for _, item in ipairs(X.menu.window) do if item[1] == 'ImGuiCol_ChildBg' then base = item[2]; end end
        X.childBgKey, X.childBgColor = key, base and { base[1], base[2], base[3], (base[4] or 1) * op } or nil;
    end
    return X.childBgColor;
end

-- (1.83a+, plans1) the main tabs and, right of them, Orders bar and Options: see menuWindow
function X.optionsButton(h)
    if button('Options', 'options', 72, h, S.showOptions and 'selected' or nil) then S.showOptions = not S.showOptions; end
    tooltip('Theme, size and opacity of the Squads windows');
end
function X.tabRow(plan)
    local btnW = px(plan.BAR_BUTTON_W) + X.sv(6) + px(72) + X.sv(10);
    local avail = U.avail(imgui) or px(plan.SIZE[1]);
    local G2 = function(n) return G(n) or 0; end
    if not (has('BeginTable') and has('TableSetupColumn') and has('TableNextRow') and has('TableNextColumn') and has('EndTable'))
        or not imgui.BeginTable('##smtabrow', 2, 0, { 0, 0 }) then
        -- (an ImGui without tables: the tabs, and the buttons on their line at the right)
        local pick = plan.style.tabs('tab', plan.TABS, S.tab);
        if pick then setTab(pick); end
        imgui.SameLine(math.max(px(320), (X.cursorX() or 0) + avail - btnW), 0);
        plan.barButton();
        imgui.SameLine(0, 6);
        X.optionsButton(U.SIZE.tab);
        return;
    end
    local ok, err = pcall(function()
        imgui.TableSetupColumn('tabs', G2('ImGuiTableColumnFlags_WidthStretch'), math.max(px(300), avail - btnW));
        imgui.TableSetupColumn('buttons', G2('ImGuiTableColumnFlags_WidthFixed'), btnW);
        imgui.TableNextRow();
        imgui.TableNextColumn();
        local pick = plan.style.tabs('tab', plan.TABS, S.tab);
        if pick then setTab(pick); end
        imgui.TableNextColumn();
        -- (as high as a tab: the tabs' frame padding, the frame's own height)
        local token = U.push(imgui, nil, { { 'ImGuiStyleVar_FramePadding', { px(8), X.sv(4) } } });
        local okB, errB = pcall(function()
            local open = plan.barOpen();
            -- (2026-12-18, the owner) shows or hides the orders bar (1.83c, F14 opened Plan > Orders bar)
            if button('Orders bar', 'ordersbar', plan.BAR_BUTTON_W, 0, open and 'on' or nil) then plan.toggleBar(); end
            tooltip(plan.BAR_TIP);
            imgui.SameLine(0, X.sv(6));
            X.optionsButton(0);
        end);
        U.pop(imgui, token);
        if not okB then error(errB, 0); end
    end);
    imgui.EndTable();
    if not ok then error(err, 0); end
end

-- (1.83p) the game's screen in pixels, or nil (as Gambits' G.display)
function X.display()
    if not has('GetIO') then return nil, nil; end
    local ok, w, h = pcall(function()
        local size = imgui.GetIO().DisplaySize;
        return tonumber(size.x or size[1]), tonumber(size.y or size[2]);
    end);
    if ok and w and h and w > 0 and h > 0 then return w, h; end
    return nil, nil;
end
-- (1.83p) the size limits of the next window, all four in PIXELS (px() already applied; never apply it again): every window of the
-- menu sets them here. Never a minimum larger than the game's screen, never one above its maximum: with those two the wrong way
-- round ImGui takes one in a frame and the other in the next, for ever (the flickering right edge at Size 100, where Members'
-- minimum was scaled twice and passed the fixed maximum). maxW / maxH nil: the screen
function X.sizeLimits(minW, minH, maxW, maxH)
    if not has('SetNextWindowSizeConstraints') then return; end
    local big = rawget(_G, 'FLT_MAX') or 3.0e38;
    local sw, sh = X.display();
    maxW, maxH = maxW or sw or big, maxH or sh or big;
    minW, minH = math.min(minW, sw or minW), math.min(minH, sh or minH);
    imgui.SetNextWindowSizeConstraints({ minW, minH }, { math.max(minW, maxW), math.max(minH, maxH) });
end
-- (1.83p) the plans window when it opens, and after a change of Size: a window that reaches past the screen's right or bottom edge
-- (saved too wide by an earlier version) moves back so that all of it is seen; the limits above have made it fit. Only then, never
-- while the player moves it
function X.keepOnScreen()
    local key = tostring(userScale());
    X.menuSeen = X.menuSeen or { frames = 0 };
    local seen = X.menuSeen;
    if seen.key ~= key then seen.key, seen.frames = key, 0; end
    if seen.frames >= 3 then return; end
    seen.frames = seen.frames + 1;
    if seen.frames < 3 then return; end   -- (the size of the first frames is still the saved one)
    local sw, sh = X.display();
    local x, y = X.imNumber('GetWindowPos', 1), X.imNumber('GetWindowPos', 2);
    local w, h = X.imNumber('GetWindowSize', 1), X.imNumber('GetWindowSize', 2);
    if not (sw and sh and x and y and w and h) then return; end
    if x + w > sw + 1 or y + h > sh + 1 then X.menuTo = { math.max(0, math.min(x, sw - w)), math.max(0, math.min(y, sh - h)) }; end
end
local function menuWindow()
    if not S.open[1] then X.menuSeen = nil; return; end
    -- (1.82b) with the server's plans1 word: the new menu (squadplan.lua), wider at first use and never narrower than its
    -- Members table needs (an existing window keeps its size, widened to that minimum); without it, as the release
    local plan = (X.plan ~= nil and X.plan.on()) and X.plan or nil;
    if plan then
        imgui.SetNextWindowSize({ px(plan.SIZE[1]), px(plan.SIZE[2]) }, G('ImGuiCond_FirstUseEver') or 4);
        -- (1.83p, the owner: "the edges are nearly impossible to grab") as the Gambits window: a low minimum, the same on every tab,
        -- and no maximum but the game's screen. At a limit ImGui keeps the edge where it is and only the corner still does something:
        -- with Members' own minimum (and 1400 x 1000) the window often stood exactly on one
        X.sizeLimits(px(plan.minWidth()), px(420));
        if X.menuTo then
            if has('SetNextWindowPos') then imgui.SetNextWindowPos(X.menuTo, G('ImGuiCond_Always') or 1); end
            X.menuTo = nil;
        end
    else
        imgui.SetNextWindowSize({ px(620), px(560) }, G('ImGuiCond_FirstUseEver') or 4);
        X.sizeLimits(px(600), px(420), px(1200), px(1000));
    end
    -- (1.27) the theme's colours and the shared metrics (xifo_ui: the Gambits editor's padding, spacing and rounding).
    -- Whatever is pushed is popped again, also when something in the window fails (1.26g left 19 pushes open).
    local token = U.push(imgui, X.menu.window, X.vars());
    -- (1.28) ImGui's own title bar, as the Gambits window and the Profile have it: the same height, the same close
    -- button, the same colours from the theme. (Until 1.27 this window drew its own heading and an X button.) The
    -- window's ImGui name is new with it, so it opens once at its first-use place and size.
    local flags = (G('ImGuiWindowFlags_NoCollapse') or 0);
    -- the menu's opacity: the window's background, and (1.32) the cards and panels in it. Until 1.31 only the window's
    -- background followed it: at 10 % the cards kept their 80 %.
    local op = opacityOf('menu_opacity');
    local faded = nil;
    if has('SetNextWindowBgAlpha') and op < 1 then
        imgui.SetNextWindowBgAlpha(op);
        local bg = X.childBg(op);
        if bg then faded = U.push(imgui, { { 'ImGuiCol_ChildBg', bg } }); end
    end
    local fontPushed = X.pushFont();   -- (1.34) the text at this Size, laid out for it (see X.pushFont)
    local shown = imgui.Begin('Squads - XI: Forever Offline###sm_menu', S.open, flags);
    local ok, err = pcall(function ()
        if not shown then return; end
        scaleWindow();
        if plan then X.keepOnScreen(); end
        -- the main tabs, and Options at the right end of their row (Theme, Size, Opacity)
        -- (1.82b, plans1) the new menu's tabs, and its Orders bar button left of Options
        if plan and plan.style then
            -- (1.83a) real tabs (squadplan's style: the selected one joins the panel under it). (1.83a+, the owner: "the line
            -- underneath the tabs intersects the Orders bar and Options buttons") The row is a table of two cells: the tab bar
            -- in the left one, so its line ends where the cell ends, and Orders bar and Options in the right one, as high as the
            -- tabs (the tabs' frame padding) and on their line, as the mockup's header has them
            X.tabRow(plan);
        else
            for i, name in ipairs(plan and plan.TABS or TABS) do
                if i > 1 then imgui.SameLine(0, X.sv(4)); end
                if X.tab(name, 'tab' .. name, S.tab == name) then setTab(name); end
            end
            if plan then
                X.right(plan.BAR_BUTTON_W + 6 + 72);
                plan.barButton();
                imgui.SameLine(0, 6);
            else
                X.right(72);
            end
            if button('Options', 'options', 72, U.SIZE.tab, S.showOptions and 'selected' or nil) then S.showOptions = not S.showOptions; end
            tooltip('Theme, size and opacity of the Squads windows');
        end
        if S.showOptions then
            X.optionsRow();
        end
        if has('Separator') and not (plan and plan.style) then imgui.Separator(); end   -- (1.83a: the tab bar draws its own line)
        gap(2);
        local draw = (plan and plan.drawer(S.tab)) or TAB_DRAW[S.tab] or squadTab;
        draw();
    end);
    S.scaledNow = false;
    imgui.End();
    if faded then U.pop(imgui, faded); end
    X.popFont(fontPushed);
    U.pop(imgui, token);
    if not ok then error(err, 0); end
end

-- ---------------------------------------------------------------- the small FFXI button
local function xy(a, b)
    if type(a) == 'table' then return tonumber(a[1] or a.x), tonumber(a[2] or a.y); end
    return tonumber(a), tonumber(b);
end

-- (1.30) Is the character in the world? Logged in (Ashita's player: login status 2, as its settings library asks),
-- not between two zones, and with a name and server id. At the title screen, at character selection and while a zone
-- loads this is false. A binding without those calls: the name and id alone decide, as they do for the theme.
function X.inWorld()
    local ok, ready = pcall(function ()
        local player = AshitaCore:GetMemoryManager():GetPlayer();
        if player:GetLoginStatus() ~= 2 then return false; end
        if type(player.GetIsZoning) == 'function' then
            local z = player:GetIsZoning();
            if z == true or (type(z) == 'number' and z ~= 0) then return false; end
        end
        return U.current_identity() ~= nil;
    end);
    if not ok then return U.current_identity() ~= nil; end
    return ready == true;
end

-- (1.43) The rest pose. A resting squad mate (with you, Rest in fights, idle rest) has the /heal pose on the server, but
-- the game client never shows a pose on a squad mate. This menu sets it in the client: the server says which mates sit
-- (squadpanel:rest|<target index>|<1 sits, 0 stands>, squad.lua SQUAD_RESTPOSE) once the menu asked for it with
-- !squad restpose on (offered as the cap word restpose; asked again in every zone, where the mates are new). A mate that
-- moves while it sits is stood up at once (it would glide along seated) until the server says it sits again.
-- The pose: 33 /heal (resting), 47 /sit (idle, !squad idle); 0 stands.
X.REST_POSE = 33;   -- (the /heal pose; "1" in a rest line means this one)
X.rest = { sit = {}, shown = {}, moved = {}, at = {}, zone = nil, onZone = nil, asked = false };
function X.restLine(payload)
    local idx, pose = payload:match('^rest|(%d+)|(%d+)$');
    if idx then
        idx, pose = tonumber(idx), tonumber(pose);
        if pose == 1 then pose = X.REST_POSE; end
        X.rest.sit[idx] = (pose ~= nil and pose > 0 and pose < 256) and pose or nil;
        X.rest.moved[idx] = nil;
        return true;
    end
    return payload:match('^restpose|[01]$') ~= nil;   -- (the answer to !squad restpose)
end

local function restSetPose(ent, idx, pose)
    pcall(function ()
        ent:SetStatusServer(idx, pose);
        ent:SetStatus(idx, pose);
    end);
end

function X.restTick(t)
    local R = X.rest;
    if not X.inWorld() then return; end
    local okM, mm = pcall(function () return AshitaCore:GetMemoryManager(); end);
    if not okM or mm == nil then return; end
    local party, ent = mm:GetParty(), mm:GetEntity();
    local okZ, zone = pcall(function () return party:GetMemberZone(0); end);
    zone = okZ and zone or nil;
    -- An area change can lose the camp-off push. Drop the old buttons and
    -- ask once on arrival, even when only the compact bar is open.
    if type(zone) == 'number' and zone > 0 and zone ~= R.campZone then
        local camp = S.camp or S.incomingCamp;
        if R.campZone and camp and (camp.on or (S.incomingCamp and S.incomingCamp.on)) then
            S.camp = { on = false, paused = false, state = 'off', pulls = 0, puller = 0,
                       pullAt = camp.pullAt, healerMp = camp.healerMp };
            S.incomingCamp = nil;
            ask(1);
        end
        R.campZone = zone;
    end
    if zone ~= R.zone then
        R.zone, R.sit, R.shown, R.moved, R.at, R.onZone = zone, {}, {}, {}, {}, nil;
    end
    -- the server offers it (cap restpose): ask in this zone. With no answer read yet, ask for the menu's panel once.
    if X.caps and X.caps.restpose then
        if R.onZone ~= zone then
            R.onZone = zone;
            enqueue('/say !squad restpose on', 2);
        end
    elseif not R.asked and next(X.caps or {}) == nil then
        R.asked = true;
        -- (first open, plans1) with the last session's words the ask is the probe, at once (the menu then holds the squad well
        -- before anyone opens it), and none when the menu's own open has asked already; else as the release, 5 s in
        if not (X.trusts('chan') and S.panelAskedAt ~= nil) then ask(X.trusts('chan') and 0.5 or 5); end
    end
    if next(R.sit) == nil and next(R.shown) == nil then return; end
    -- the mates in the party now (a dismissed one is gone: forget it)
    local here = {};
    for slot = 1, 5 do
        local okP, idx = pcall(function ()
            if party:GetMemberIsActive(slot) ~= 1 then return nil; end
            return party:GetMemberTargetIndex(slot);
        end);
        if okP and idx and idx > 0 then here[idx] = true; end
    end
    for idx in pairs(R.sit) do if not here[idx] then R.sit[idx], R.moved[idx] = nil, nil; end end
    for idx in pairs(R.shown) do if not here[idx] then R.shown[idx], R.at[idx] = nil, nil; end end
    for idx in pairs(here) do
        if R.sit[idx] and not R.moved[idx] then
            -- (Ashita's X and Y are the ground; Z is the height)
            local okX, x, y = pcall(function () return ent:GetLocalPositionX(idx), ent:GetLocalPositionY(idx); end);
            local p = R.at[idx];
            if R.shown[idx] and okX and p and ((x - p.x) ^ 2 + (y - p.y) ^ 2) > 0.04 then
                R.moved[idx] = true;   -- (moving: up until the server says it sits again)
                R.shown[idx], R.at[idx] = nil, nil;
                restSetPose(ent, idx, 0);
            else
                if not R.shown[idx] and okX then R.at[idx] = { x = x, y = y }; end
                R.shown[idx] = R.sit[idx];
                local okS, s = pcall(function () return ent:GetStatus(idx); end);
                if okS and s ~= R.sit[idx] then restSetPose(ent, idx, R.sit[idx]); end
            end
        elseif R.shown[idx] then
            local was = R.shown[idx];
            R.shown[idx], R.at[idx] = nil, nil;
            local okS, s = pcall(function () return ent:GetStatus(idx); end);
            if okS and s == was then restSetPose(ent, idx, 0); end
        end
    end
end

-- Right-click any launcher button.
function X.launcherMenu(id)
    if has('BeginPopupContextItem') and imgui.BeginPopupContextItem(id) then
        if has('MenuItem') then
            if imgui.MenuItem(S.cfg.button_locked == 'true' and 'Unlock position' or 'Lock position') then
                setCfg('button_locked', S.cfg.button_locked == 'true' and 'false' or 'true');
            end
            for _, pct in ipairs({ 100, 75, 50, 25 }) do
                if imgui.MenuItem(string.format('Opacity %d%%%s', pct, tonumber(S.cfg.button_opacity or '100') == pct and '   (now)' or '')) then
                    setCfg('button_opacity', pct);
                end
            end
            -- (1.34; 1.83a, F8: not with the plan menu, where the shortcut always shows)
            if not (X.caps and X.caps.plans1) and imgui.MenuItem(X.gambitsShortcut() and 'Hide Gambits shortcut' or 'Show Gambits shortcut') then
                setCfg('launcher_gambits', X.gambitsShortcut() and 'false' or 'true');
            end
            -- (1.82b) only while XITrove is loaded: nobody else has a Trove half to show or hide
            if X.troveLoaded() and imgui.MenuItem(X.troveShortcut() and 'Hide Trove shortcut' or 'Show Trove shortcut') then
                setCfg('launcher_trove', X.troveShortcut() and 'false' or 'true');
            end
            -- (1.93) only while Port is loaded; its own Options have the third choice, a separate button
            if X.troveMark('port.loaded') and imgui.MenuItem(X.portInRow() and 'Hide Port button' or 'Show Port button here') then
                X.portSay(X.portInRow() and '/port button hide' or '/port button row');
            end
            if X.ordersAvailable() and imgui.MenuItem(X.ordersShortcut() and 'Hide Orders shortcut' or 'Show Orders shortcut') then
                setCfg('launcher_orders', X.ordersShortcut() and 'false' or 'true');
            end
            -- (1.83u) the stacked bar (a picture over each name), or the bar as it was
            if X.barIcon('squads') ~= nil and imgui.MenuItem(X.barStacked() and 'Names only  (no pictures)' or 'Pictures over the names') then
                setCfg('launcher_icons', X.barStacked() and 'false' or 'true');
            end
            if imgui.MenuItem('Hide button  (/menu button brings it back)') then
                setCfg('button_hidden', 'true');
                say('button hidden. /menu opens the menu, /menu button shows the button again.');
            end
        end
        imgui.EndPopup();
    end
end

-- One movable launcher for Squads, Gambits, Trove, Port and Orders. Each shortcut lights while its own window is open.
-- The saved position is the top left corner. Drag any button to move the group unless locked.
X.LAUNCHER_H = 20;   -- (1.31; a button of the menu is 19 high at the usual size: the text and 3 px above and below)
-- (1.83u, 2026-12-18, the owner chose "Stacked labels" of three mock-ups) Each half shows a small picture over its
-- name from icons/bar_<name>.png beside this file (64 x 64, see-through). When a picture
-- cannot be made (no ffi or d3d8, a missing file) or a drawing call is missing, the whole bar is as it was, names only;
-- so it is with the launcher's own right-click choice "Names only" (launcher_icons = false). Dragging, the right-click
-- menu, the tooltips and the lit half are the button's own, unchanged: the picture and the name are only drawn over it.
-- (2026-12-18, the owner, with the bar circled in a screenshot: "can u make this slightly smaller") about a sixth
-- smaller all round: the picture 26 (was 32; 26 is the size the pictures were made at, so they are sharper too), the
-- bar 45 high (was 52), and the halves 58 / 62 / 54 wide (were 68 / 72 / 64)
X.BAR_ICON = 26;             -- the picture's box at the usual size
X.LAUNCHER_H_STACKED = 45;   -- 3 above, the picture, the name, 3 below
X.barIcons, X.barIconTries = {}, {};
function X.barIcon(name)
    if name == nil or ffi == nil or d3d8 == nil then return nil; end
    local cached = X.barIcons[name];
    if cached then return cached; end
    -- a picture that cannot be made is not tried again at every frame
    if cached == false and (os.time() - (X.barIconTries[name] or 0)) < 10 then return nil; end
    local ok, texture = pcall(function ()
        local base = (type(addon) == 'table' and type(addon.path) == 'string') and addon.path or '';
        if base ~= '' and not base:match('[/\\]$') then base = base .. '/'; end
        local handle = io.open(base .. 'icons/bar_' .. name .. '.png', 'rb');
        if handle == nil then return nil; end
        local data = handle:read('*a');
        handle:close();
        if data == nil or #data == 0 then return nil; end
        local device = AshitaCore:GetDirect3DDevice();
        if type(d3d8.get_device) == 'function' then
            local got, value = pcall(d3d8.get_device);
            if got and value ~= nil then device = value; end
        end
        if device == nil then return nil; end
        local raw = ffi.new('IDirect3DTexture8*[1]');
        local result = ffi.C.D3DXCreateTextureFromFileInMemoryEx(
            ffi.cast('IDirect3DDevice8*', device), data, #data,
            0xFFFFFFFF, 0xFFFFFFFF, 1, 0, ffi.C.D3DFMT_A8R8G8B8, ffi.C.D3DPOOL_MANAGED,
            ffi.C.D3DX_DEFAULT, ffi.C.D3DX_DEFAULT, 0x00000000, nil, nil, raw);
        if result ~= 0 or raw[0] == nil then return nil; end
        local image = d3d8.gc_safe_release(ffi.cast('IDirect3DTexture8*', raw[0]));
        return { image = image, ptr = tonumber(ffi.cast('uint32_t', image)) };
    end);
    texture = ok and texture or nil;
    X.barIcons[name] = texture or false;
    X.barIconTries[name] = os.time();
    return texture;
end
function X.barStacked()
    if S.cfg.launcher_icons == 'false' then return false; end
    if not (has('GetWindowDrawList') and has('ColorConvertFloat4ToU32') and has('CalcTextSize')) then return false; end
    return X.barIcon('squads') ~= nil and X.barIcon('gambits') ~= nil and X.barIcon('trove') ~= nil
        and (not X.portInRow() or X.barIcon('port') ~= nil)
        and (not X.ordersShortcut() or X.barIcon('orders') ~= nil);
end
-- one half's face: its picture, and its name centred under it (x, y: the half's top left corner; w: its width in pixels;
-- alpha: the bar's own fade, which a draw list does not apply by itself)
function X.barFace(x, y, w, name, label, color, alpha)
    pcall(function ()
        local draw = imgui.GetWindowDrawList();
        local tex = X.barIcon(name);
        local box = px(X.BAR_ICON);
        local ix, iy = math.floor(x + (w - box) / 2), math.floor(y + px(3));
        if tex ~= nil then
            draw:AddImage(tex.ptr, { ix, iy }, { ix + box, iy + box }, { 0, 0 }, { 1, 1 }, imgui.ColorConvertFloat4ToU32({ 1, 1, 1, alpha }));
        end
        local tw = xy(imgui.CalcTextSize(label));
        local c = type(color) == 'table' and color or { 1, 1, 1, 1 };
        draw:AddText({ math.floor(x + (w - (tw or 0)) / 2), iy + box - px(1) },
            imgui.ColorConvertFloat4ToU32({ c[1] or 1, c[2] or 1, c[3] or 1, (c[4] or 1) * alpha }), label);
    end);
end
local function buttonWindow()
    if S.cfg.button_hidden == 'true' then return; end
    if not X.inWorld() then S.dragging, S.dragMoved, S.buttonHot, X.launcherFor = false, false, false, nil; return; end   -- (nothing is drawn: nothing can be clicked)
    -- (1.31) The first frame in the world, and the first frame of another character: the character's theme is read
    -- NOW. (While no window of the menu is open the theme is looked at every 5 seconds only, and at the title screen
    -- there was no character to read it for: the launcher stood in the earlier colours until the next look.)
    local who = U.current_identity();
    if who ~= nil and X.launcherFor ~= who then
        if X.launcherFor ~= nil and X.draft then X.draft:undo(); end   -- (1.80) another character: its squad is another one
        X.launcherFor = who;
        X.syncTheme(now(), true);
    end
    local x, y = tonumber(S.cfg.button_x) or 18, tonumber(S.cfg.button_y) or 240;
    imgui.SetNextWindowPos({ x, y }, S.dragging and (G('ImGuiCond_Always') or 1) or (S.placeButton and (G('ImGuiCond_Always') or 1)) or (G('ImGuiCond_FirstUseEver') or 4));
    S.placeButton = false;
    -- the whole control fades to its opacity; under the mouse (or while dragged) it is solid, so it is easy to find
    local fade = (S.buttonHot or S.dragging) and 1 or opacityOf('button_opacity');
    -- (1.31) the theme's colours, in ONE shape: the window itself is the button (its face is the launcher's button
    -- colour, its border the one outline, rounded); the two halves have no face and no border of their own, only a
    -- highlight under the mouse or when lit, so there is one outline with a thin line in the middle
    local face = nil;
    for _, item in ipairs(X.menu.button) do if item[1] == 'ImGuiCol_Button' then face = item[2]; end end
    local colors = {};
    for _, item in ipairs(X.menu.button) do colors[#colors + 1] = item; end
    if face then colors[#colors + 1] = { 'ImGuiCol_WindowBg', face }; end
    colors[#colors + 1] = { 'ImGuiCol_Button', { 0, 0, 0, 0 } };
    local token = U.push(imgui, colors, { { 'ImGuiStyleVar_WindowRounding', X.sv(6) }, { 'ImGuiStyleVar_WindowBorderSize', 1 },
                                          { 'ImGuiStyleVar_WindowPadding', { 1, 1 } }, { 'ImGuiStyleVar_WindowMinSize', { 1, 1 } },
                                          { 'ImGuiStyleVar_FrameRounding', X.sv(5) }, { 'ImGuiStyleVar_FrameBorderSize', 0 },
                                          { 'ImGuiStyleVar_ItemSpacing', { 0, 0 } }, { 'ImGuiStyleVar_Alpha', fade } });
    local flags = 0;
    for _, name in ipairs({ 'ImGuiWindowFlags_NoTitleBar', 'ImGuiWindowFlags_NoResize', 'ImGuiWindowFlags_NoScrollbar', 'ImGuiWindowFlags_NoCollapse',
                            'ImGuiWindowFlags_AlwaysAutoResize', 'ImGuiWindowFlags_NoSavedSettings', 'ImGuiWindowFlags_NoFocusOnAppearing' }) do
        flags = flags + (G(name) or 0);
    end
    if S.cfg.button_locked == 'true' then flags = flags + (G('ImGuiWindowFlags_NoMove') or 0); end
    local fontPushed = X.pushFont();   -- (1.34) the text at this Size, laid out for it (see X.pushFont)
    local shown = imgui.Begin('##servermenu_button', { true }, flags);
    local ok, err = pcall(function ()
        if not shown then return; end
        scaleWindow();
        local hot = false;
        -- (1.83u) the stacked bar: taller halves, each with its picture over its name (X.barStacked says when)
        local stacked = X.barStacked();
        local H = stacked and X.LAUNCHER_H_STACKED or X.LAUNCHER_H;
        local width = 2;   -- one pixel of window padding at each edge
        local function divider()
            imgui.SameLine(0, 0);
            local pos = U.cursor(imgui);
            if pos then U.frame(imgui, pos[1], pos[2] + px(stacked and 8 or 3), 1, px(H - (stacked and 16 or 6)), C.line, nil, 0); end
            if has('Dummy') then imgui.Dummy({ 1, px(H) }); width = width + 1; end
            imgui.SameLine(0, 0);
        end
        local textColor = C.text;
        for _, item in ipairs(X.menu.button) do if item[1] == 'ImGuiCol_Text' then textColor = item[2]; end end
        -- one half: a button `w` wide (as laid out for the usual font) and X.LAUNCHER_H high: (1.31) about a menu button's height
        -- (1.83u) stacked: `wide` wide and X.LAUNCHER_H_STACKED high, with the picture `icon`
        local function half(label, id, w, lit, muted, tip, onClick, icon, wide)
            local colors = nil;
            if lit then colors = { { 'ImGuiCol_Button', C.sel }, { 'ImGuiCol_ButtonHovered', C.selHi }, { 'ImGuiCol_ButtonActive', C.selHi } };
            elseif muted then colors = { { 'ImGuiCol_Text', C.faint } }; end
            local t2 = U.push(imgui, colors);
            local corner = stacked and U.cursor(imgui) or nil;   -- (where this half's button starts)
            if corner then w = wide or w; end
            w = px(w);
            width = width + w;
            local okB, clicked = pcall(imgui.Button, (corner and '' or label) .. '##' .. id, { w, px(H) });
            U.pop(imgui, t2);
            if not okB then error(clicked, 0); end
            if corner then X.barFace(corner[1], corner[2], w, icon, label, muted and C.faint or textColor, muted and fade * 0.5 or fade); end
            if has('IsItemHovered') and imgui.IsItemHovered() then hot = true; end
            -- dragging this half moves the control (unless locked); a drag is not a click
            if S.cfg.button_locked ~= 'true' and has('IsItemActive') and has('IsMouseDragging') and has('GetMouseDragDelta') then
                if imgui.IsItemActive() and imgui.IsMouseDragging(0, 3) then
                    local dx, dy = xy(imgui.GetMouseDragDelta(0));
                    if dx and dy then
                        if not S.dragging then S.dragging, S.dragFrom = id, { x, y }; end
                        if S.dragging == id then
                            setCfg('button_x', math.floor(S.dragFrom[1] + dx));
                            setCfg('button_y', math.floor(S.dragFrom[2] + dy));
                            S.dragMoved = true;
                        end
                    end
                elseif S.dragging == id and not imgui.IsItemActive() then
                    S.dragging = false;
                end
            end
            if clicked == true then
                if S.dragMoved then S.dragMoved = false; else onClick(); end
            elseif not S.dragging then
                S.dragMoved = false;
            end
            if not S.dragging then tooltip(tip); end
            X.launcherMenu('##sm_buttonmenu_' .. id);
        end

        half('Squads', 'sm_open', 54, S.open[1] == true, false, 'Squads  (/menu)   drag to move, right-click for options', function ()
            setOpen(not S.open[1]);
        end, 'squads', 58);
        -- (1.34) Options > "Show Gambits shortcut" off: the Squads half alone, at the same saved place (the window sizes
        -- itself to what it holds, so the control is simply shorter). /gambits and the cards' Gambits buttons stay.
        if X.gambitsShortcut() then
            divider();
            local loaded = X.gambitsLoaded();
            -- (1.34) Gambits opens AND closes its window, like the Squads half, and is lit while the window is really
            -- shown, however it was opened or closed (its X, /gambits, a card's button): the editor's own word
            local shownNow = loaded and X.gambitsShown();
            half('Gambits', 'sm_gsq', 60, shownNow, not loaded,
                loaded and (shownNow and 'Gambits: close the Rule Set editor   (drag to move)'
                    or 'Gambits: the Rule Set editor, on the squad mate it had last   (drag to move)')
                    or 'Gambits is not loaded for this character (/addon load gambits).', function ()
                if not loaded then say('Gambits is not loaded: /addon load gambits'); return; end
                if X.gambitsShown() then X.closeGambits(); else X.openGambits(); end
            end, 'gambits', 62);
        end
        -- (1.82b) the Trove half: while XITrove is loaded for this character, unless Options > Show Trove shortcut is off
        if X.troveShortcut() and X.troveLoaded() then
            divider();
            local shownNow = X.troveShown();
            half('Trove', 'sm_trove', 50, shownNow, false,
                shownNow and 'Trove: close the XITrove window   (drag to move)' or 'Trove: your account-wide storage (XITrove)   (drag to move)',
                function () X.toggleTrove(); end, 'trove', 54);
        end
        -- (1.93) the Port half: while Port is loaded for this character and its button belongs in this row
        if X.portInRow() then
            divider();
            local shownNow = X.portShown();
            half('Port', 'sm_port', 50, shownNow, false,
                shownNow and 'Port: close the travel window   (drag to move)' or 'Port: travel to the places you have unlocked   (drag to move)',
                function () X.togglePort(); end, 'port', 54);
        end
        if X.ordersShortcut() then
            divider();
            local open = X.plan.barOpen();
            half('Orders', 'sm_orders', 54, open, false,
                open and 'Hide the orders bar.' or 'Show the orders bar. Customize it in Plan > Orders bar.',
                X.plan.toggleBar, 'orders', 58);
        end
        S.buttonHot = hot;
        -- when ImGui moved the window by its edge, remember where it went
        if not S.dragging and has('GetWindowPos') then
            local wx, wy = xy(imgui.GetWindowPos());
            -- A saved three-button position can put the fourth button past the right edge.
            -- Measure the buttons drawn this frame, including scale, optional Trove and names-only mode.
            local sw = X.display();
            if sw and wx and wx > 0 and wx + width > sw then
                wx = math.max(0, sw - width - px(6));
                S.placeButton = true;
            end
            if wx and wy and (math.abs(wx - x) >= 1 or math.abs(wy - y) >= 1) then
                setCfg('button_x', math.floor(wx));
                setCfg('button_y', math.floor(wy));
            end
        end
    end);
    S.scaledNow = false;
    imgui.End();
    X.popFont(fontPushed);
    U.pop(imgui, token);
    if not ok then error(err, 0); end
end

-- ---------------------------------------------------------------- the sheet window
local function number(value)
    if type(value) == 'table' then value = value[1] or value.x; end
    return tonumber(value) or 0;
end

local function contentWidth()
    if not (imgui and imgui.GetContentRegionAvail) then return 0; end
    local ok, value = pcall(imgui.GetContentRegionAvail);
    if not ok or value == nil then return 0; end
    return number(type(value) == 'table' and (value[1] or value.x) or value);
end

local function screenPos()
    if not (imgui and imgui.GetCursorScreenPos) then return nil; end
    -- (1.29) Ashita hands back two numbers (x, y); a table was all this read, so in the game there never was a position:
    -- the Gear rows of 1.28 were drawn the older way, and the Profile's band of 1.27 too
    local ok, value, second = pcall(imgui.GetCursorScreenPos);
    if not ok or value == nil then return nil; end
    if type(value) == 'table' then return { number(value[1] or value.x), number(value[2] or value.y) }; end
    if type(value) == 'number' and type(second) == 'number' then return { value, second }; end
    return nil;
end

local function windowDraw()
    if not (imgui and imgui.GetWindowDrawList) then return nil; end
    local ok, draw = pcall(imgui.GetWindowDrawList);
    return ok and draw or nil;
end

local function fillColor(rgba)
    if type(rgba) ~= 'table' or not (imgui and imgui.ColorConvertFloat4ToU32) then return nil; end
    local ok, value = pcall(imgui.ColorConvertFloat4ToU32, rgba);
    return ok and value or nil;
end

local function fillRect(draw, x, y, width, height, rgba, rounding)
    if draw == nil or width <= 0 or height <= 0 then return false; end
    local color = fillColor(rgba);
    if color == nil then return false; end
    local ok = pcall(function () draw:AddRectFilled({ x, y }, { x + width, y + height }, color, rounding or 3); end);
    return ok;
end

-- (1.38) a small padlock drawn with the window's draw list (the game font has no lock glyph), `s` pixels square with
-- its top left corner at x, y. open: the shackle lifted and to one side. Returns whether it was drawn.
function X.lockIcon(x, y, s, rgba, open)
    local draw, col = windowDraw(), fillColor(rgba);
    if draw == nil or col == nil or s <= 0 then return false; end
    return pcall(function ()
        local bw, bh = s * 0.80, s * 0.50;
        local bx, by = x + (s - bw) / 2, y + s - bh;
        local sw = s * 0.50;
        local sx = x + (s - sw) / 2 + (open and s * 0.22 or 0);
        local top = y + (open and 0 or s * 0.08);
        local bottom = by + (open and -s * 0.06 or s * 0.25);
        draw:AddRect({ sx, top }, { sx + sw, bottom }, col, sw / 2, 0, math.max(1, s / 8));
        draw:AddRectFilled({ bx, by }, { bx + bw, y + s }, col, math.max(1, s / 8));
    end) == true;
end

-- (1.38) Gear locks: a locked equipment slot is left as it is by Auto-equip (the server keeps the locks:
-- "!squad gearlock <mate> <slot> on|off", reported as lock|<mask> in the mate's sheet, offered with cap|...,gearlock).
-- A click shows its result at once; the sheet's own word takes over once it says the same, or after 8 seconds.
X.lockWant = {};
function X.slotLocked(d, mateSlot, eq)
    local w = X.lockWant[mateSlot .. ':' .. eq];
    local server = hasBit(d and d.lock or 0, 2 ^ eq);
    if w and now() < w.untilAt and w.on ~= server then return w.on; end
    X.lockWant[mateSlot .. ':' .. eq] = nil;
    return server;
end
function X.setSlotLock(mateSlot, eq, on, key)
    enqueue(string.format('/say !squad gearlock %d %s %s', mateSlot, key, on and 'on' or 'off'));
    X.lockWant[mateSlot .. ':' .. eq] = { on = on, untilAt = now() + 8 };
    X.muteLockUntil = now() + 10;
    askSheet(2);
end
-- (1.38) the server's chat lines about a gear lock, kept out of the chat log for a few seconds after the menu locked,
-- unlocked, put on or took off a piece (the padlock shows the result). A lock typed in chat still answers there.
-- (1.39) also the server's lines about a weapon type, a piece put on or taken off and a look changed from the Gear view:
-- the view itself shows the result. A line that says something went wrong (refused, nothing of that kind to wear) is
-- not lost: it is shown in the Gear view instead (X.NOTE_LINES, X.gearNote).
-- (1.40) the server's answer to a Weapon type choice: shown in the Gear view (muted colour) instead of only being hidden,
-- so what it says about the choice (and any reason it gives) is not lost
X.WEAPON_LINES = {
    '%(%a+%) Main: .+%. Now: .+%. Apply now %(or dismiss and call%) to see it%.',
    '%(%a+%) Sub: .+%. Now: .+%. Apply now %(or dismiss and call%) to see it%.',
    '%(%a+%) [MS][au][ib]n?: .+%. It is used when Auto%-equip is on',
};
X.LOCK_LINES = {
    '%(%a+%): [%w%s]+ locked%. Auto%-equip leaves it as it is%.',
    '%(%a+%): [%w%s]+ unlocked%. Auto%-equip chooses it again%.',
    'Auto%-equip stays on; %w+ is now locked, so it',
    ' now wears .+ as %a+%. Dismiss and call them again to apply%.',
    ' took off the %w+ item%. Dismiss and call them again to apply%.',
    ' took off everything %(%a+ gear%)%.',
    ' now looks like it wears .+%. Dismiss and call them again to apply%.',
    ' shows its own %w+ gear again%. Dismiss and call them again to apply%.',
    '^Lockstyle off: .+ shows the gear it wears%.',
    ' keeps this look %(%d+ pieces%) whatever it wears from now on%.',
    '^Auto%-equip is now off %(you chose gear by hand%)%.',
    ' now looks like [^%.]+%. Dismiss and call them again to apply%.',     -- (1.54) a Cipher look chosen
    ' shows its own look again%. Dismiss and call them again to apply%.',  -- (1.54) a Cipher look taken off
    '^%(This world\'s map server is from before Cipher looks: ',          -- (1.54: the Gear view says so itself)
};
X.NOTE_LINES = {
    '^%(No .+ that .+ can wear has been given to the squad yet: Main stays as it is%.%)$',
    ' cannot wear that: .+%.$',
    ' took off the Sub piece %(.+%)%.$',
    ' needs level %d+, but .+ is level %d+ as %a+%.$',
    ' cannot be worn by %a+%.$',
    ' does not fit that slot%.$',
    ' has not been given to your squad yet%.',
    '^%(.+: Sub is not .+: .+%.%)$',          -- (1.40) the server says why a second weapon was not put on
    '^%(Auto%-equip failed: .+%)$',
    '^%(Sub check failed: .+%)$',
    ' cannot look like .+: .+%.$',                                         -- (1.54) a Cipher look the server refused
};
function X.muteLock(text)
    if now() > (X.muteLockUntil or 0) then return false; end
    for _, pattern in ipairs(X.NOTE_LINES) do
        if text:find(pattern) then
            -- (1.40) right after the Weapon type answer: shown together with it, not instead of it
            local was = X.gearNote;
            local line = (text:gsub('^%((.*)%)$', '%1'));
            if was and was.color and now() - (was.untilAt - 20) < 3 then line = was.text .. '\n' .. line; end
            X.gearNote = { text = line, untilAt = now() + 20 };
            return true;
        end
    end
    for _, pattern in ipairs(X.WEAPON_LINES) do
        if text:find(pattern) then
            X.gearNote = { text = text, untilAt = now() + 20, color = C.dim };
            return true;
        end
    end
    for _, pattern in ipairs(X.LOCK_LINES) do
        if text:find(pattern) then return true; end
    end
    return false;
end

local function seek(x, y)
    if imgui and imgui.SetCursorScreenPos then pcall(imgui.SetCursorScreenPos, { x, y }); end
end

local function textWidth(text)
    if not (imgui and imgui.CalcTextSize) then return nil; end
    local ok, value = pcall(imgui.CalcTextSize, tostring(text or ''));
    if not ok then return nil; end
    if type(value) == 'table' then return number(value[1] or value.x); end
    if type(value) == 'number' then return value; end
    return nil;
end

-- (1.51, Discord performance thread) a cut text is kept: the same text at the same width and font size is not measured
-- again (the Gear table cut up to 150 rows every frame, one measurement per character taken off). And a text that is too
-- wide is cut by halves (about 7 measurements) instead of one character at a time.
X.fitKept, X.fitKeptCount, X.FIT_KEEP_MAX = {}, 0, 4000;
function X.fontSize()
    if not (imgui and imgui.GetFontSize) then return 0; end
    local ok, size = pcall(imgui.GetFontSize);
    return (ok and type(size) == 'number') and size or 0;
end

function X.fitMeasure(text, maxWidth)
    local width = textWidth(text);
    if width == nil then
        local maxChars = math.max(4, math.floor(maxWidth / 6.5));
        if #text <= maxChars then return text; end
        return text:sub(1, maxChars - 3) .. '...';
    end
    if width <= maxWidth then return text; end
    -- the longest start of the text that fits with '...' after it (a start that cannot be measured counts as fitting,
    -- as before)
    local lo, hi, best = 1, #text - 1, nil;
    while lo <= hi do
        local mid = math.floor((lo + hi) / 2);
        local w = textWidth(text:sub(1, mid) .. '...');
        if w == nil or w <= maxWidth then best = mid; lo = mid + 1; else hi = mid - 1; end
    end
    return best and (text:sub(1, best) .. '...') or '...';
end

fit = function(text, maxWidth)
    text = tostring(text or '');
    if maxWidth == nil or maxWidth <= 0 then return ''; end
    maxWidth = math.floor(maxWidth);
    if maxWidth <= 0 then return ''; end
    local key = text .. '\0' .. maxWidth .. '\0' .. X.fontSize();
    local kept = X.fitKept[key];
    if kept ~= nil then return kept; end
    local out = X.fitMeasure(text, maxWidth);
    if X.fitKeptCount >= X.FIT_KEEP_MAX then X.fitKept, X.fitKeptCount = {}, 0; end
    X.fitKept[key] = out;
    X.fitKeptCount = X.fitKeptCount + 1;
    return out;
end
X.clip = fit;   -- (1.28: the mate cards, which stand above this, cut a long name the same way)

local function tint(rgba, text)
    if imgui and imgui.TextColored then
        imgui.TextColored(rgba, tostring(text));
    else
        imgui.Text(tostring(text));
    end
end

local function wrappedColored(rgba, text) U.wrapped(imgui, rgba, text); end   -- (1.27: never read as a format)

local function newLine()
    if has('NewLine') then imgui.NewLine(); else imgui.Text(''); end
end

local itemIcons = {};
local itemIconTries = {};

local function itemIcon(itemId, itemName)
    -- Older server builds appended the item id to the name ("onion_dagger|15082").
    -- Read it from either place so the same icon lookup works on both.
    local name = itemName ~= nil and tostring(itemName) or nil;
    local embedded = name and name:match('|(%d+)$');
    if embedded ~= nil and (tonumber(itemId) or 0) <= 0 then
        itemId = tonumber(embedded);
    end
    if embedded ~= nil then name = name:gsub('|%d+$', ''); end

    local id = tonumber(itemId);
    if id ~= nil and id <= 0 then id = nil; end
    local key = id or (name ~= nil and name ~= '' and ('name:' .. name)) or nil;
    if key == nil or ffi == nil or d3d8 == nil then return nil; end
    local cached = itemIcons[key];
    if cached ~= nil and cached ~= false then return cached; end
    -- Do not hammer the game data every frame while a texture cannot be made; retry now and then.
    if cached == false and (os.time() - (itemIconTries[key] or 0)) < 10 then return nil; end

    local ok, texture = pcall(function ()
        local device = AshitaCore:GetDirect3DDevice();
        if d3d8 ~= nil and type(d3d8.get_device) == 'function' then
            local got, value = pcall(d3d8.get_device);
            if got and value ~= nil then device = value; end
        end
        if device == nil then return nil; end

        local resources = AshitaCore:GetResourceManager();
        local item = id and resources:GetItemById(id) or resources:GetItemByName(name, 0);
        if item == nil or item.Bitmap == nil or item.ImageSize == nil or item.ImageSize <= 0 then return nil; end

        local raw = ffi.new('IDirect3DTexture8*[1]');
        local result = ffi.C.D3DXCreateTextureFromFileInMemoryEx(
            ffi.cast('IDirect3DDevice8*', device), item.Bitmap, item.ImageSize,
            0xFFFFFFFF, 0xFFFFFFFF, 1, 0, ffi.C.D3DFMT_A8R8G8B8, ffi.C.D3DPOOL_MANAGED,
            ffi.C.D3DX_DEFAULT, ffi.C.D3DX_DEFAULT, 0xFF000000, nil, nil, raw);
        if result ~= 0 or raw[0] == nil then return nil; end

        local image = d3d8.gc_safe_release(ffi.cast('IDirect3DTexture8*', raw[0]));
        return { image = image, ptr = tonumber(ffi.cast('uint32_t', image)) };
    end);

    texture = ok and texture or nil;
    itemIcons[key] = texture or false;
    itemIconTries[key] = os.time();
    return texture;
end

local function emptySlot(name)
    return name == nil or name == '' or name == '-' or name == 'Empty';
end

local function itemDisplayName(itemId, name)
    local id = tonumber(itemId);
    -- (1.27) an item's name is asked from the game once, not every frame for every piece shown (56 times a frame with
    -- a full gear list); a name the game could not give yet is asked again
    if id and id > 0 and X.names[id] then return X.names[id]; end
    if id and id > 0 and AshitaCore and type(AshitaCore.GetResourceManager) == 'function' then
        local ok, item = pcall(function () return AshitaCore:GetResourceManager():GetItemById(id); end);
        if ok and item and item.Name and item.Name[1] and item.Name[1] ~= '' then
            X.names[id] = tostring(item.Name[1]);
            return X.names[id];
        end
    end
    local text = tostring(name or ''):gsub('|%d+$', ''):gsub('_', ' ');
    text = text:gsub('(%a)([%w]*)', function (first, rest) return first:upper() .. rest; end);
    return text;
end

-- (1.20, Bob) an item's stats for a tooltip: name, level and the game's own description text (the stats). From
-- Ashita's resources, so it shows whatever the game shows in its item help.
local statsCache = {};
local function itemStatsText(itemId, fallback)
    local id = tonumber(itemId);
    if id == nil or id <= 0 then return nil; end
    if statsCache[id] ~= nil then return statsCache[id] or nil; end
    local text = false;
    if AshitaCore and type(AshitaCore.GetResourceManager) == 'function' then
        local ok, item = pcall(function () return AshitaCore:GetResourceManager():GetItemById(id); end);
        if ok and item then
            local name = (item.Name and item.Name[1] and item.Name[1] ~= '') and tostring(item.Name[1]) or tostring(fallback or '');
            local lines = { name };
            local lv = tonumber(item.Level or 0) or 0;
            if lv > 0 then lines[#lines + 1] = 'Lv' .. lv; end
            local desc = item.Description and item.Description[1];
            if desc and desc ~= '' then lines[#lines + 1] = X.readableText(tostring(desc)); end
            text = table.concat(lines, '\n');
        end
    end
    statsCache[id] = text;
    return text or nil;
end

-- (1.27) one equipment slot of the Gear view: the item's icon, then one button "Slot:  Item name" that selects the
-- slot (lit while it is the selected one). `width` is in pixels. A slot that cannot be chosen (Look: a slot that does
-- not show on a character) is plain text. Returns true when it was clicked.
-- (1.28) The row is one clickable strip, `width` pixels wide: the icon's place (kept also when the slot is empty), the
-- slot's name in its own column, then the item's name ("Empty" muted). The selected slot has the theme's row frame
-- (a thin line and a light tint), which leaves the names as readable as they were. Returns true when it was clicked.
-- (Without the calls to place things on the screen the older drawing below is used.)
X.SLOT_COL = 50;
-- (1.38) lock: nil (no lock here, as in the Look view) or { on = locked, usable = the server knows gear locks, tip = text }:
-- a padlock button at the row's left edge, closed and gold while locked. Returns clicked, lockClicked.
function X.lockButton(id, w, h, lock)
    local pos = screenPos();
    local token = U.push(imgui, { { 'ImGuiCol_Button', { 0, 0, 0, 0 } }, { 'ImGuiCol_ButtonHovered', C.hover }, { 'ImGuiCol_ButtonActive', C.rowFill } },
                         { { 'ImGuiStyleVar_FrameBorderSize', 0 } });
    local ok, hit = pcall(imgui.Button, '##lock' .. id, { w, h });
    U.pop(imgui, token);
    if not ok then error(hit, 0); end
    tooltip(lock.tip);
    local s = math.max(8, math.min(w - 4, px(12)));
    local drew = pos and X.lockIcon(pos[1] + math.floor((w - s) / 2), pos[2] + math.floor((h - s) / 2), s,
        lock.on and C.gold or C.faint, not lock.on);
    if not drew and pos then
        -- (no draw list: the state as a letter on the button's place)
        seek(pos[1] + math.floor(w / 2) - 3, pos[2] + math.max(0, math.floor((h - px(13)) / 2)));
        tint(lock.on and C.gold or C.faint, lock.on and 'L' or '-');
    end
    return hit == true and lock.usable;
end

-- mark (1.80): an unsaved change in this slot: { tip, refused }; its name is drawn in gold (refused: the warning colour)
-- emptyText (1.81): what an empty slot says instead of "Empty" (a gear set: "(no change)")
function X.slotCell(mateSlot, eq, name, itemId, width, selected, enabled, lock, mark, emptyText)
    local empty = emptySlot(name);
    local display = empty and '' or itemDisplayName(itemId, name);
    local icon = (not empty) and itemIcon(itemId, display) or nil;
    local pos = screenPos();
    local lockClicked = false;
    if pos and has('SetCursorScreenPos') and has('Dummy') then
        local rowH = math.max(ICON, px(20));
        local slotName = SLOT_LABEL[eq + 1] or tostring(eq);
        -- (1.38) the padlock first, then the strip beside it
        local lockW = lock and math.max(ICON, px(20)) or 0;
        local x0 = pos[1] + (lock and (lockW + 2) or 0);
        local stripW = width - (x0 - pos[1]);
        if lock then
            seek(pos[1], pos[2]);
            lockClicked = X.lockButton(tostring(mateSlot) .. '_' .. eq, lockW, rowH, lock);
            seek(x0, pos[2]);
        end
        if selected then U.frame(imgui, x0, pos[2], stripW, rowH, C.rowFill, C.rowLine, 4); end
        local clicked = false;
        if enabled then
            -- the strip: a button without a face of its own (the frame above is the selection, the tint under the mouse its feedback)
            local token = U.push(imgui, { { 'ImGuiCol_Button', { 0, 0, 0, 0 } }, { 'ImGuiCol_ButtonHovered', C.hover }, { 'ImGuiCol_ButtonActive', C.rowFill } },
                                 { { 'ImGuiStyleVar_FrameBorderSize', 0 } });
            local ok, hit = pcall(imgui.Button, '##slot' .. tostring(mateSlot) .. '_' .. eq, { stripW, rowH });
            U.pop(imgui, token);
            if not ok then error(hit, 0); end
            clicked = hit == true;
        else
            imgui.Dummy({ stripW, rowH });
        end
        if mark and X.hovered() then
            local stats = (not empty) and itemStatsText(itemId, display) or nil;
            tooltip((stats and (stats .. '\n\n') or '') .. mark.tip);
        elseif not empty then
            local stats = itemStatsText(itemId, display);
            if stats then tooltip(stats); end
        elseif not enabled then
            tooltip('This slot does not show on a character.');
        end
        -- what the strip shows, drawn over it
        local iconY = pos[2] + math.floor((rowH - ICON) / 2);
        seek(x0, iconY);
        local drew = false;
        if icon ~= nil and imgui.Image ~= nil then drew = pcall(imgui.Image, icon.ptr, { ICON, ICON }); end
        if not drew then fillRect(windowDraw(), x0 + 2, iconY + 2, ICON - 4, ICON - 4, { 1, 1, 1, 0.05 }, 4); end
        local textY = pos[2] + math.max(0, math.floor((rowH - px(13)) / 2));
        local x = x0 + ICON + 6;
        seek(x, textY);
        tint(enabled and C.text or C.faint, slotName);   -- (1.29) the slot's name in the usual text colour
        seek(x + px(X.SLOT_COL), textY);
        -- "Empty" in the theme's colour for secondary text; an item's name in the usual one
        -- (1.80) an unsaved change: gold (the warning colour when the server refused it), with a mark behind the name
        local nameColor = (not enabled) and C.faint or (empty and C.dim or C.text);
        if mark then nameColor = mark.refused and C.warn or C.gold; end
        local markText = mark and (mark.refused and ' (!)' or ' *') or '';
        tint(nameColor, (empty and (emptyText or 'Empty') or fit(display, stripW - ICON - 6 - px(X.SLOT_COL) - 6 - (mark and px(20) or 0))) .. markText);
        -- the row itself is the last thing drawn, so what follows (the other column, the next row) is placed from it
        seek(pos[1], pos[2]);
        imgui.Dummy({ width, rowH });
        return clicked, lockClicked;
    end
    if lock then
        -- (the older drawing: the lock as a small text button in front of the slot)
        if button(lock.on and 'L' or '-', 'lock' .. tostring(mateSlot) .. '_' .. eq, 22, 0, lock.on and 'on' or nil) and lock.usable then
            lockClicked = true;
        end
        tooltip(lock.tip);
        imgui.SameLine(0, 4);
        width = width - px(26);
    end
    local shown = false;
    if icon ~= nil and imgui.Image ~= nil then
        shown = pcall(imgui.Image, icon.ptr, { ICON, ICON });
    end

    if not shown then
        local pos = screenPos();
        if pos then fillRect(windowDraw(), pos[1], pos[2], ICON, ICON, { 1, 1, 1, 0.05 }, 4); end
        imgui.Dummy({ ICON, ICON });
    end

    imgui.SameLine(0, 6);
    local buttonW = math.max(60, width - ICON - 6);
    local text = fit((SLOT_LABEL[eq + 1] or tostring(eq)) .. ':  ' .. (empty and (emptyText or 'Empty') or display), buttonW - 14 - (mark and 24 or 0))
        .. (mark and (mark.refused and ' (!)' or ' *') or '');
    local clicked = false;
    if enabled then
        local colors = selected and { { 'ImGuiCol_Button', C.sel }, { 'ImGuiCol_ButtonHovered', C.selHi }, { 'ImGuiCol_ButtonActive', C.selHi } } or nil;
        local token = U.push(imgui, colors, { { 'ImGuiStyleVar_ButtonTextAlign', { 0, 0.5 } } });
        local ok, hit = pcall(imgui.Button, text .. '##slot' .. tostring(mateSlot) .. '_' .. eq, { buttonW, ICON });
        U.pop(imgui, token);
        if not ok then error(hit, 0); end
        clicked = hit == true;
    else
        tint(C.faint, text);
    end

    if mark then
        tooltip(mark.tip);
    elseif not empty then
        local stats = itemStatsText(itemId, display);
        if stats then tooltip(stats); end
    end

    return clicked, lockClicked;
end

-- (1.19) Blue magic: a Blue Mage mate's set spells, like the Set Spells menu. Automatic until you click a spell;
-- "Fill automatically" hands it back. Changes apply when the mate is called again (Apply now).
local function askBlue(slot, delay)
    enqueue(string.format('/say !squad blu %d', slot), delay or 0);
    S.waitUntil = now() + (delay or 0) + 5;
end

local function bluePicker(slot, h)
    if slot == nil or h == nil or (h.job ~= 'BLU' and h.sub ~= 'BLU') then return; end
    if has('Separator') then imgui.Separator(); end
    colorText(C.gold, 'Blue magic');
    local b = S.blu;
    if b == nil or b.slot ~= slot then
        imgui.SameLine(0, 10);
        if button('Show', 'blushow' .. slot, 70, 0) then askBlue(slot); S.blu = { slot = slot, list = {}, done = false }; end
        tooltip('List the blue magic this mate knows and what is set (the mate has to be out)');
        return;
    end
    if not b.done then dimText('Looking... (the mate has to be out)'); return; end
    local setCount = 0;
    for _, k in ipairs(b.list) do if k.set then setCount = setCount + 1; end end
    dimText(string.format('%s  -  slots %d/%d, points %d/%d', b.auto and 'Automatic' or 'Your set', setCount, b.slots or 0, b.used or 0, b.points or 0));
    imgui.SameLine(0, 10);
    if button('Fill automatically', 'bluauto' .. slot, 0, 0, b.auto and 'selected' or nil) then
        enqueue(string.format('/say !squad blu %d auto', slot));
        X.pendMate(slot);
        askBlue(slot, 2);
        b.done = false;
    end
    tooltip('Let the mate pick its own set again');
    for k, item in ipairs(b.list) do
        if k > 1 and (k - 1) % 3 ~= 0 then imgui.SameLine(0, 6); end
        local label = string.format('%s (%d)', item.name, item.points);
        if button(label, 'blu' .. slot .. '_' .. item.id, px(150), 0, item.set and 'on' or nil) then
            enqueue(string.format('/say !squad blu %d %s %d', slot, item.set and 'unset' or 'set', item.id));
            X.pendMate(slot);
            askBlue(slot, 2);
            b.done = false;
        end
        tooltip(string.format('Lv%d, %d set points. Click to %s.', item.level, item.points, item.set and 'unset it' or 'set it'));
    end
    if #b.list == 0 then dimText('No blue magic known yet.'); end
    dimText('Changes apply when the mate is called again (Apply now).');
end

-- (1.14) Change gear: pick a slot, see the given gear this mate can wear there (from the server), click to put it on.
-- Works at home and in a friend's world (it only uses !squad commands).
-- (1.27) the Gear view of the profile window: the 16 slots are the slot picker (a click on what is worn lists the gear
-- for that slot), Equipment and Look (lockstyle) are two clearly named views instead of a "Picking:" switch, the piece
-- that is worn is marked, the list has a name filter and is kept for a while, and a change says that it shows at the
-- next call, with Apply next to it. What may be worn, what the squad owns, Auto-equip and lockstyle are the server's,
-- unchanged: the same !squad gearlist / equip / unequip / lockstyle lines as before.
local SLOT_KEY = { [0] = 'main', 'sub', 'range', 'ammo', 'head', 'body', 'hands', 'legs', 'feet', 'neck', 'waist', 'ear1', 'ear2', 'ring1', 'ring2', 'back' };
-- (1.21) lockstyle: the slots a look can be locked in (the ones you see on a character)
local LOOK_SLOTS = { [0] = true, [1] = true, [2] = true, [4] = true, [5] = true, [6] = true, [7] = true, [8] = true };

-- the gear list of one mate and slot: from the lists kept (two minutes; dropped after a job change, an Apply, Refresh
-- or Reload), else asked from the server
function X.askGear(slot, eq)
    local hit = X.gearCache[slot .. ':' .. eq];
    if hit and now() - hit.at < 120 then
        -- (1.67) its own copy and the ids it holds: a late line of an earlier answer is not added twice
        local items, seen = {}, {};
        for i, item in ipairs(hit.items) do items[i] = item; seen[item.id] = true; end
        S.gear = { slot = slot, eq = eq, items = items, seen = seen, done = true, total = hit.total };
        return false;
    end
    -- SQUADKEEP begin (1.59: the list from the kept owned set and the game's own item data, nothing asked, no cut at 150)
    if X.lab and X.lab.gear(slot, eq) then return false; end
    -- SQUADKEEP end
    S.gear = { slot = slot, eq = eq, items = {}, done = false };
    enqueue(string.format('/say !squad gearlist %d %d', slot, eq));
    S.waitUntil = now() + 5;
    return true;
end

-- after a piece was put on, taken off or shown: the mate wears it at its next call, so say so (and offer Apply); the
-- sheet is read again, and the squad list too (putting a piece on by hand switches Auto-equip off on the server)
function X.gearChanged(slot)
    X.pendMate(slot, true);
    X.gearNote = nil;   -- (1.39) a new change: an earlier note no longer applies
    X.muteLockUntil = now() + 10;   -- (1.38: with Auto-equip on, the server locks the slot and says so; the padlock shows it)
    askSheet(2);
    ask(4.5);
end

-- (1.80, the owner: "the Gear page should send nothing until I save") The Gear view's draft. A click on a piece, Take off,
-- Lock current look and Lockstyle off only change the draft (gear_draft.lua): the 16 slots show it at once, changed slots
-- are marked, and Save sends everything together: "!squad gearsave" to a server that says gearsave1 (one line for a whole
-- outfit, checked as it will be: a Rare ring can change fingers in one Save), else the lines it always got, one per
-- piece. A piece the server refuses stays marked with its reason; the others are saved. The draft is kept per mate while
-- you look at another view or another mate, and closing the window asks first. The padlock, the Weapon type and a Cipher
-- look are sent at once, as before.
function X.draftNew()
    return X.draft ~= nil and X.caps ~= nil and X.caps.gearsave1 == true;
end
-- what the server has saved in a slot (0 = nothing; look: 0 = no look locked there)
function X.draftServerId(d, look, e)
    if look then return (d.ls and d.ls[e] and d.ls[e].id) or 0; end
    return (d.eqId and d.eqId[e]) or 0;
end
-- item: { id, name, level }, or 0 = take off (look: show its own gear)
function X.draftSet(slot, look, e, item, d)
    X.draft:set(slot, look and 'l' or 'e', e, item, X.draftServerId(d, look, e), d.hdr and d.hdr.job);
    X.gearNote = nil;
end
function X.draftSave(slot)
    local t = now();
    local queued = 0;
    for _, item in ipairs(S.queue) do if item.command:find('^/say !squad gearsave') then queued = queued + 1; end end
    local old, lines = false, 0;
    for _, kind in ipairs({ 'e', 'l' }) do
        if not X.draft:waiting(slot, kind, t) then
            -- (the answer is waited for from when the line can go out: 2.2 seconds after each line before it)
            local changes = X.draft:send(slot, kind, t + 2.3 * (queued + lines));
            if changes and X.draftNew() then
                for _, line in ipairs(X.gd.lines(slot, kind, changes, S.channel and X.gd.PER_LINE_CHANNEL or X.gd.PER_LINE_TYPED)) do
                    enqueue('/say ' .. line);
                    lines = lines + 1;
                end
            elseif changes then
                for _, line in ipairs(X.gd.oldLines(slot, kind, changes)) do
                    enqueue('/say ' .. line);
                    lines = lines + 1;
                end
                X.draft:sentOld(slot, kind);
                old = true;
            end
        end
    end
    -- (1.81) the pieces of the gear sets changed in the Gear sets tab: '!squad gearset <mate> save <no> ...'. A typed chat
    -- line carries ten pieces; what is left goes out when the answer to those is in (X.gearSaved).
    for _, kind in ipairs(X.draft:kinds(slot)) do
        local setNo = tonumber(kind:match('^s(%d+)$'));
        if setNo and not X.draft:waiting(slot, kind, t) then
            local most = S.channel and 15 or X.gd.PER_LINE_TYPED;
            local changes = X.draft:send(slot, kind, t + 2.3 * (queued + lines), most);
            for _, line in ipairs(changes and X.gd.setLines(slot, setNo, changes, most) or {}) do
                enqueue('/say ' .. line);
                lines = lines + 1;
            end
            X.gsetSaving = X.gsetSaving or {};
            X.gsetSaving[slot] = kind;
        end
    end
    X.gearNote = nil;
    if old then
        -- an older server: its chat lines about each piece are kept out of the log for as long as they take to go out,
        -- and the sheet is read again after the last one
        X.gearChanged(slot);
        X.muteLockUntil = now() + 10 + 2.3 * lines;
        if lines > 1 then askSheet(2.3 * lines + 1); end
    end
end
-- the server's answer to a Save (squad_gearsave.lua): gsr a refused piece, gso a piece that came off because of another,
-- gsv the result, gsx a line it could not read
function X.gearSaveLine(payload)
    if X.draft == nil then return false; end
    local ms, kind, eq, _, why = payload:match('^gsr|(%d+)|([els])|(%d+)|(%d+)|(.*)$');
    if ms and kind == 's' then kind = (X.gsetSaving or {})[tonumber(ms)] or 's0'; end   -- (1.81) a gear set's piece
    if ms then X.draft:refused(tonumber(ms), kind, tonumber(eq), why); return true; end
    local os_, _, oeq, owhy = payload:match('^gso|(%d+)|([el])|(%d+)|(.*)$');
    if os_ then
        X.gearOff = X.gearOff or {};
        X.gearOff[#X.gearOff + 1] = { mate = tonumber(os_), eq = tonumber(oeq), why = owhy };
        return true;
    end
    local vs, vkind, saved, refused, off, shown = payload:match('^gsv|(%d+)|([els])|(%d+)|(%d+)|(%d+)|(%d+)$');
    if vs and vkind == 's' then
        -- (1.81) a gear set's pieces: what was saved leaves the draft; the server lists the sets again right after
        local mateSlot = tonumber(vs);
        local key = (X.gsetSaving or {})[mateSlot] or 's0';
        local done, n = X.draft:answered(mateSlot, key, tonumber(saved)), 0;
        for _ in pairs(done) do n = n + 1; end
        local bad = 0;
        for e = 0, 15 do if hasBit(tonumber(refused), 2 ^ e) then bad = bad + 1; end end
        if bad > 0 then
            X.draftClose = nil;
            X.gearNote = { text = string.format('%d piece%s not saved in the set: see the marked slot%s.', bad, bad == 1 and ' was' or 's were', bad == 1 and '' or 's'), untilAt = now() + 20 };
        elseif X.draft:count(mateSlot, key) > 0 then
            X.draftSave(mateSlot);   -- (a typed line carried only some of the pieces: the rest now)
        else
            X.gearNote = { text = string.format('Saved %d change%s in the set.', n, n == 1 and '' or 's'), untilAt = now() + 20, color = C.good };
        end
        return true;
    end
    if vs then X.gearSaved(tonumber(vs), vkind, tonumber(saved), tonumber(refused), tonumber(off), tonumber(shown)); return true; end
    local xs, xwhy = payload:match('^gsx|(%d+)|(.*)$');
    if xs then
        local en = X.draft:entry(tonumber(xs));
        if en then en.sent = {}; end
        X.draftClose = nil;
        X.gearNote = { text = 'The server could not read the Save (' .. tostring(xwhy) .. '). Nothing was changed: press Save again.', untilAt = now() + 20 };
        return true;
    end
    return false;
end
function X.gearSaved(slot, kind, saved, refused, off, shown)
    local done = X.draft:answered(slot, kind, saved);
    local nSaved, nRefused = 0, 0;
    for _ in pairs(done) do nSaved = nSaved + 1; end
    for e = 0, 15 do if hasBit(refused, 2 ^ e) then nRefused = nRefused + 1; end end
    -- the sheet that is shown says it at once (the server's own sheet is asked for below)
    local d = S.profile;
    if d ~= nil and d.forSlot == slot then
        for e, piece in pairs(done) do
            if kind == 'e' then
                d.eq, d.eqId = d.eq or {}, d.eqId or {};
                d.eq[e] = piece.id ~= 0 and (piece.name or tostring(piece.id)) or '';
                d.eqId[e] = piece.id ~= 0 and piece.id or nil;
            else
                d.ls = d.ls or {};
                d.ls[e] = piece.id ~= 0 and { name = piece.name or tostring(piece.id), id = piece.id } or nil;
            end
        end
        if kind == 'e' then
            for e = 0, 15 do
                if hasBit(off, 2 ^ e) and d.eq then
                    d.eq[e] = '';
                    if d.eqId then d.eqId[e] = nil; end
                end
            end
        end
    end
    local who = 'It';
    for _, m in ipairs(S.mates or {}) do if m.slot == slot then who = m.name; end end
    local lines = {};
    if nSaved > 0 then
        local when = '';
        if kind == 'l' then
            when = shown == 1 and ' It shows in a moment.' or '';
        elseif shown == 1 then
            when = ' ' .. who .. ' wears it now.';
        elseif shown == 2 then
            when = ' ' .. who .. ' puts it on when its fight is over.';
        end
        lines[#lines + 1] = string.format('Saved %d change%s%s.', nSaved, nSaved == 1 and '' or 's', kind == 'l' and ' to the look' or '') .. when;
    end
    local offs = 0;
    for _, o in ipairs(X.gearOff or {}) do
        if o.mate == slot then
            offs = offs + 1;
            lines[#lines + 1] = string.format('%s came off: %s.', SLOT_LABEL[o.eq + 1] or tostring(o.eq), o.why);
        end
    end
    X.gearOff = nil;
    if nRefused > 0 then
        lines[#lines + 1] = string.format('%d piece%s not saved: see the marked slot%s.', nRefused, nRefused == 1 and ' was' or 's were', nRefused == 1 and '' or 's');
        X.draftClose = nil;   -- (Save and close: the window stays, so the reason can be read)
    end
    local text = table.concat(lines, '\n');
    local was = X.gearNote;
    if was and was.save and now() - was.at < 8 then text = was.text .. '\n' .. text; end   -- (the look's answer right after the gear's)
    if text ~= '' then
        X.gearNote = { text = text, untilAt = now() + 20, at = now(), save = true, color = (nRefused == 0 and not (was and was.save and was.color == nil)) and C.good or nil };
    end
    -- a Classic mate (or one that is away) wears it at its next call: the "Gear changed ... Apply" line says so
    if shown == 0 and (nSaved > 0 or offs > 0) then X.pendMate(slot, true); end
    X.muteLockUntil = now() + 10;
    askSheet(1.5);
    ask(4.5);
end
-- once a frame while the profile window is drawn: a Save without an answer, and Save and close
function X.draftTick(t)
    if X.draft == nil then return; end
    for slot in pairs(X.draft.mates) do
        for _, kind in ipairs({ 'e', 'l' }) do
            local _, lost = X.draft:waiting(slot, kind, t);
            if lost then
                X.draftClose = nil;
                X.gearNote = { text = 'No answer from the server to the last Save. Your changes are still here: press Save again.', untilAt = t + 20 };
            end
        end
    end
    if X.draftClose and next(X.draft.mates) == nil then
        X.draftClose = nil;
        S.sheetOpen[1] = false;
    end
end
-- the line above the slots: how many changes wait, Save and Undo all, and why a piece was refused
function X.draftBar(slot, d, who)
    local job = d.hdr and d.hdr.job;
    if X.draft:jobChanged(slot, job) then
        X.draft:undo(slot, 'e');
        local en = X.draft:entry(slot);
        if en then en.job = job; end
        X.gearNote = { text = who .. ' changed jobs: the unsaved gear changes were for the job before and are gone.', untilAt = now() + 20 };
    end
    local t = now();
    -- (1.81: the gear sets' own changes are counted on the Gear sets tab, X.gearSetsView)
    local n = X.draft:count(slot, 'e') + X.draft:count(slot, 'l');
    local others, otherMates = X.draft:count() - X.draft:count(slot), #X.draft:who() - (X.draft:count(slot) > 0 and 1 or 0);
    local function othersLine()
        if others > 0 then
            dimText(string.format('%d unsaved change%s on %s (pick the mate above to save %s).', others, others == 1 and '' or 's',
                otherMates == 1 and 'another mate' or 'other mates', others == 1 and 'it' or 'them'));
        end
    end
    if n == 0 then
        othersLine();
        if others > 0 then gap(2); end
        return;
    end
    colorText(C.gold, string.format('%s: %d unsaved change%s', who, n, n == 1 and '' or 's'));
    if X.draft:waiting(slot, 'e', t) or X.draft:waiting(slot, 'l', t) then
        X.fit(90, 12);
        dimText('Saving...');
    else
        X.fit(64, 12);
        if button('Save', 'gdsave' .. slot, 64, 0, 'go') then X.draftSave(slot); end
        tooltip(X.draftNew() and ('Sends these changes to the server together. A piece it refuses stays marked, with the reason; the others are saved.')
            or string.format('This server takes one piece at a time: %d change%s take%s about %d seconds.', n, n == 1 and '' or 's', n == 1 and 's' or '', math.ceil(n * 2.2)));
        X.fit(84, 6);
        if button('Undo all', 'gdundo' .. slot, 84, 0) then X.draft:undo(slot); X.gearNote = nil; end
        tooltip('Throw these changes away: the view shows what ' .. who .. ' really wears again.');
    end
    local en = X.draft:entry(slot);
    for _, kind in ipairs({ 'e', 'l' }) do
        for e = 0, 15 do
            local why = en and en.why[kind][e] or nil;
            if why then wrapped(string.format('%s%s: %s.', kind == 'l' and 'Look, ' or '', SLOT_LABEL[e + 1] or tostring(e), why), C.warn); end
        end
    end
    othersLine();
    gap(2);
end
-- closing the profile window with unsaved changes: asked first (drawn at the top of the window)
function X.draftPrompt()
    local n = X.draft:count();
    colorText(C.warn, string.format('%d unsaved gear change%s.', n, n == 1 and '' or 's'));
    X.fit(118, 12);
    if button('Save and close', 'gdcsave', 118, 0, 'go') then
        for _, slot in ipairs(X.draft:who()) do X.draftSave(slot); end
        X.draftAsk, X.draftClose = nil, true;
    end
    tooltip('Saves every mate\'s changes, then closes the window. If the server refuses a piece, the window stays open and says why.');
    X.fit(160, 6);
    if button('Close without saving', 'gdcdrop', 160, 0) then
        X.draft:undo();
        X.draftAsk = nil;
        S.sheetOpen[1] = false;
    end
    tooltip('Throws the unsaved changes away.');
    X.fit(104, 6);
    if button('Keep editing', 'gdckeep', 104, 0) then X.draftAsk = nil; end
    if has('Separator') then imgui.Separator(); end
    gap(2);
end

-- (1.81, gear swaps for squads) The Gear sets tab: your named gear sets for the mate's main job (the server's
-- squad_gearset_ui.lua, capability gearsets1). A set is yours and the job's, so every mate of that job shares the list.
-- In Gambits a set is chosen for a rule (a Cure, a weapon skill ...) or for a mode (Fighting, Idle, Resting); the mate
-- then wears it over its outfit. A slot a set leaves at "(no change)" shows what the mate wears anyway.
-- The list comes with "!squad gearset <mate> list": gst (a set and its pieces), gsf (how it fits this mate), gste (end).
-- Every other form answers with the list again. Pieces are changed through the same draft as the outfit (kind
-- 's<set number>') and sent with Save.
X.gsets = {};     -- [mate slot] = { list = { { no, name, items, fits, of, why } }, max, lock, job, note, noteAt, done, askedAt }
X.gsetSel = {};   -- [mate slot] = the set number shown
function X.askGearSets(slot, what)
    enqueue(string.format('/say !squad gearset %d %s', slot, what or 'list'));
    local g = X.gsets[slot] or { list = {} };
    g.done, g.askedAt, g.incoming = false, now(), nil;
    X.gsets[slot] = g;
end
function X.gearSetLine(payload)
    local ms, no, name, pieces = payload:match('^gst|(%d+)|(%d+)|([^|]*)|(%w*)$');
    if ms then
        local g = X.gsets[tonumber(ms)];
        if g == nil then return true; end
        g.incoming = g.incoming or {};
        local items = {};
        for at = 1, #pieces - 4, 5 do
            local e, id = tonumber(pieces:sub(at, at), 16), tonumber(pieces:sub(at + 1, at + 4), 36);
            if e and id and id > 0 then items[e] = id; end
        end
        g.incoming[#g.incoming + 1] = { no = tonumber(no), name = name, items = items };
        return true;
    end
    local fs, fno, fits, of, why = payload:match('^gsf|(%d+)|(%d+)|(%d+)|(%d+)|(.*)$');
    if fs then
        local g = X.gsets[tonumber(fs)];
        for _, set in ipairs(g and g.incoming or {}) do
            if set.no == tonumber(fno) then set.fits, set.of, set.why = tonumber(fits), tonumber(of), (why ~= '-' and why or nil); end
        end
        return true;
    end
    local es, _, max, lock, job, note = payload:match('^gste|(%d+)|(%d+)|(%d+)|([01])|([^|]*)|(.*)$');
    if es then
        local g = X.gsets[tonumber(es)] or {};
        g.list, g.incoming = g.incoming or {}, nil;
        g.max, g.lock, g.job, g.done = tonumber(max), lock == '1', job, true;
        g.note, g.noteAt = (note ~= '-' and note or nil), now();
        X.gsets[tonumber(es)] = g;
        return true;
    end
    return false;
end
-- the set shown for this mate: the one picked, else the first. -> the set | nil
function X.gearSetShown(slot)
    local g = X.gsets[slot];
    local list = g and g.list or {};
    for _, set in ipairs(list) do
        if set.no == X.gsetSel[slot] then return set; end
    end
    X.gsetSel[slot] = list[1] and list[1].no or nil;
    return list[1];
end
-- The tab's own rows: the list of sets, the buttons, how the set fits this mate, its 15 slots. Returns what the piece
-- list under it works on: { kind = 's<no>', items = the set's pieces, no, name } | nil (no set to show)
function X.gearSetsView(slot, d, who)
    local job = d.hdr and d.hdr.job;
    local g = X.gsets[slot];
    local stale = g ~= nil and not g.done and now() - (g.askedAt or 0) > 8;
    if g == nil or stale or (g.done and g.job ~= nil and job ~= nil and g.job ~= job) then
        X.askGearSets(slot);
        g = X.gsets[slot];
    end
    if not g.done and #(g.list or {}) == 0 then
        dimText('Asking the server for your gear sets...');
        return nil;
    end

    local set = X.gearSetShown(slot);
    local names, byName = {}, {};
    for _, s in ipairs(g.list) do names[#names + 1] = s.name; byName[s.name] = s.no; end
    dimText('Set'); imgui.SameLine(0, 6);
    if set then
        local pick = combo('gsetpick' .. slot, set.name, names, 150);
        if pick and byName[pick] then X.gsetSel[slot] = byName[pick]; set = X.gearSetShown(slot); S.gearEq = nil; end
        tooltip(string.format('Your gear sets for %s (%d of %d). Every %s of yours shares them.', tostring(job or 'this job'), #g.list, g.max or 16, tostring(job or 'mate of this job')));
    else
        dimText('(none yet)');
    end

    -- a name, for New, New from outfit, Rename and Copy
    S.gsetName = S.gsetName or { '' };
    if has('InputText') then
        X.fit(150, 10);
        if has('PushItemWidth') then imgui.PushItemWidth(px(140)); end
        if has('InputTextWithHint') then
            pcall(imgui.InputTextWithHint, '##sm_gsetname', 'name of a set', S.gsetName, 17);
        else
            pcall(imgui.InputText, '##sm_gsetname', S.gsetName, 17);
        end
        if has('PopItemWidth') then imgui.PopItemWidth(); end
        tooltip('The name for New, New from outfit, Rename and Copy: at most 16 letters, digits and spaces.');
    end
    local typed = tostring(S.gsetName[1] or ''):gsub('^%s+', ''):gsub('%s+$', '');
    local function send(what, needsName)
        if needsName and typed == '' then
            X.gearNote = { text = 'Type a name for the set first.', untilAt = now() + 10 };
            return;
        end
        X.askGearSets(slot, what .. (needsName and (' ' .. typed:gsub(' ', '_')) or ''));
        if needsName then S.gsetName[1] = ''; end
        X.gearNote = nil;
    end
    X.fit(48, 8);
    if button('New', 'gsetnew' .. slot, 48, 0) then send('new', true); end
    tooltip('An empty set with the name you typed.');
    X.fit(120, 6);
    if button('New from outfit', 'gsetfrom' .. slot, 120, 0) then send('outfit', true); end
    tooltip('A set of what ' .. who .. ' wears now, with the name you typed. Then change only what should differ.');
    if set then
        X.fit(66, 6);
        if button('Rename', 'gsetren' .. slot, 66, 0) then send('rename ' .. set.no, true); end
        tooltip('Gives "' .. set.name .. '" the name you typed. Your Rule Sets that use it follow.');
        X.fit(52, 6);
        if button('Copy', 'gsetcopy' .. slot, 52, 0) then send('copy ' .. set.no, true); end
        tooltip('A copy of "' .. set.name .. '" with the name you typed.');
        X.fit(110, 6);
        local sure = X.gsetDel ~= nil and X.gsetDel.slot == slot and X.gsetDel.no == set.no and now() < X.gsetDel.untilAt;
        if button(sure and 'Really delete?' or 'Delete', 'gsetdel' .. slot, sure and 110 or 60, 0, sure and 'warn' or nil) then
            if sure then
                X.draft:undo(slot, 's' .. set.no);
                send('delete ' .. set.no, false);
                X.gsetDel = nil;
            else
                X.gsetDel = { slot = slot, no = set.no, untilAt = now() + 4 };
            end
        end
        tooltip('Deletes "' .. set.name .. '" (press twice). Rules that name it then wear nothing special.');
    end

    -- this mate: Lock weapons, Try on
    if button(g.lock and 'Lock weapons: on' or 'Lock weapons: off', 'gsetlock' .. slot, 150, 0, g.lock and 'on' or nil) then
        send('lock ' .. (g.lock and 'off' or 'on'), false);
    end
    tooltip('On: no gear set ever changes ' .. who .. '\'s Main, Sub or Ranged, so its TP is kept. The rest of a set still goes on.\nThis is ' .. who .. '\'s own setting: another mate of the same job can swap weapons with the same sets.');
    if set then
        imgui.SameLine(0, 8);
        if button('Try on', 'gsettry' .. slot, 64, 0) then send('try ' .. set.no, false); end
        tooltip(who .. ' wears "' .. set.name .. '" for a few seconds, while this mate is out and away from combat.');
    end
    if g.note and now() - (g.noteAt or 0) < 20 then wrapped(g.note, C.warn); end
    if set == nil then
        dimText('Type a name and press New, or New from outfit to start from what ' .. who .. ' wears.');
        return nil;
    end

    -- how it fits this mate, and the TP warning
    local kind = 's' .. set.no;
    if (set.of or 0) > 0 then
        local all = set.fits == set.of;
        colorText(all and C.good or C.warn, string.format('%s: %d of %d piece%s', who, set.fits or 0, set.of, set.of == 1 and '' or 's'));
        if set.why then imgui.SameLine(0, 8); dimText(fit(set.why, math.max(px(120), contentWidth() - px(8)))); tooltip(set.why); end
    end
    local weapon = false;
    for _, e in ipairs({ 0, 1, 2 }) do weapon = weapon or X.draft:idAt(slot, kind, e, set.items[e]) ~= 0; end
    if weapon then
        colorText(C.warn, '(!) Changing Main, Sub or Ranged resets TP' .. (g.lock and ' (not for ' .. who .. ': Lock weapons is on)' or ''));
        tooltip('As for a player: the TP is gone when a weapon changes, also when the outfit comes back. Instruments keep it. A weapon skill\'s set never changes weapons.');
    end

    -- its unsaved changes
    local n = X.draft:count(slot, kind);
    if n > 0 then
        colorText(C.gold, string.format('"%s": %d unsaved change%s', set.name, n, n == 1 and '' or 's'));
        if X.draft:waiting(slot, kind, now()) then
            X.fit(90, 12);
            dimText('Saving...');
        else
            X.fit(64, 12);
            if button('Save', 'gssave' .. slot, 64, 0, 'go') then X.draftSave(slot); end
            tooltip('Saves the set. Every mate of this job that uses it wears the new pieces from then on.');
            X.fit(84, 6);
            if button('Undo all', 'gsundo' .. slot, 84, 0) then X.draft:undo(slot, kind); X.gearNote = nil; end
        end
        local en = X.draft:entry(slot);
        for e = 0, 15 do
            local why = en and en.why[kind] and en.why[kind][e] or nil;
            if why then wrapped(string.format('%s: %s.', SLOT_LABEL[e + 1] or tostring(e), why), C.warn); end
        end
    end
    gap(2);

    -- the 15 slots of the set (ammunition is not part of a set)
    local width = contentWidth();
    if width <= 0 then width = px(540); end
    local column = math.floor(width / 2);
    for gi, group in ipairs(X.GEAR_GROUPS) do
        if gi > 1 then X.group(); end
        tint(C.faint, group[1]);
        for _, pair in ipairs(group[2]) do
            for side, e in ipairs(pair) do
                if side == 2 then imgui.SameLine(column, 0); end
                if e == 3 then
                    dimText('Ammo: chosen by the rule "Ranged attack with ..."');
                else
                    local id = set.items[e];
                    local name, shownId, changed, why = X.draft:view(slot, kind, e, id and ('#' .. id) or nil, id);
                    local mark = changed and { refused = why ~= nil, tip = why and ('Not saved: ' .. why .. '.') or 'Not saved yet: press Save.' } or nil;
                    local clicked = X.slotCell(slot, e, name, shownId, column - 8, S.gearEq == e, true, nil, mark, '(no change)');
                    if clicked then
                        S.gearEq = e;
                        X.askGear(slot, e);
                    end
                end
            end
        end
    end
    X.group();
    return { kind = kind, items = set.items, no = set.no, name = set.name };
end

-- the equipment slots as the Gear view shows them (slot numbers: 0 main, 1 sub, 2 ranged, 3 ammo, 4 head, 5 body,
-- 6 hands, 7 legs, 8 feet, 9 neck, 10 waist, 11 / 12 ears, 13 / 14 rings, 15 back)
X.GEAR_GROUPS = {
    { 'Weapons',     { { 0, 1 }, { 2, 3 } } },
    { 'Armor',       { { 4, 5 }, { 6, 7 }, { 8, 15 } } },
    { 'Accessories', { { 9, 10 }, { 11, 12 }, { 13, 14 } } },
};
-- (1.39) Weapon type: the kind of weapon Auto-equip puts in Main and what it puts in Sub (!squad weapon <slot> main | sub
-- <type>). Auto-equip still picks the best piece, but only of that kind: a softer lock than the padlock, which keeps ONE
-- piece. Choosing a kind unlocks that slot. Offered on the Equipment view when the server says cap|...,weapontype; the
-- codes are the server's (squad.lua SQUAD_WTYPE_MAIN / SQUAD_WTYPE_SUB).
X.WMAIN = { '0', '1', '2', '3', '4', '5', '6', '7', '8', '9', '10', '11', '12' };
X.WMAIN_LABEL = { ['0'] = 'Any', ['1'] = 'Hand-to-hand', ['2'] = 'Dagger', ['3'] = 'Sword', ['4'] = 'Great sword', ['5'] = 'Axe',
    ['6'] = 'Great axe', ['7'] = 'Scythe', ['8'] = 'Polearm', ['9'] = 'Katana', ['10'] = 'Great katana', ['11'] = 'Club', ['12'] = 'Staff' };
X.WMAIN_WORD = { ['0'] = 'any', ['1'] = 'h2h', ['2'] = 'dagger', ['3'] = 'sword', ['4'] = 'greatsword', ['5'] = 'axe', ['6'] = 'greataxe',
    ['7'] = 'scythe', ['8'] = 'polearm', ['9'] = 'katana', ['10'] = 'greatkatana', ['11'] = 'club', ['12'] = 'staff' };
X.WSUB = { '0', '1', '2', '3', '12', '13', '15', '19', '21' };
X.WSUB_LABEL = { ['0'] = 'Any', ['1'] = 'Shield', ['2'] = 'Grip', ['3'] = 'Empty', ['12'] = 'Dagger', ['13'] = 'Sword', ['15'] = 'Axe',
    ['19'] = 'Katana', ['21'] = 'Club' };
X.WSUB_WORD = { ['0'] = 'any', ['1'] = 'shield', ['2'] = 'grip', ['3'] = 'empty', ['12'] = 'dagger', ['13'] = 'sword', ['15'] = 'axe',
    ['19'] = 'katana', ['21'] = 'club' };
X.WMAIN_HELP = { ['0'] = 'Auto-equip puts the best weapon of any kind in Main (as before).' };
X.WSUB_HELP = {
    ['0'] = 'Auto-equip picks what goes with Main: a shield, a grip for a two-handed weapon, a second weapon for a Ninja.',
    ['1'] = 'The best shield (not beside a two-handed or hand-to-hand weapon: then the usual choice).',
    ['2'] = 'The best grip, beside a two-handed weapon (else the usual choice).',
    ['3'] = 'Sub stays empty.',
};
for k, v in pairs(X.WMAIN_LABEL) do
    if k ~= '0' then X.WMAIN_HELP[k] = 'Auto-equip puts the best ' .. v:lower() .. ' in Main. With none to wear, Main stays as it is.'; end
end
for _, k in ipairs({ '12', '13', '15', '19', '21' }) do
    X.WSUB_HELP[k] = 'A second weapon: the best ' .. X.WSUB_LABEL[k]:lower() .. ' (needs Dual Wield: a Ninja of level 10 or more, as the main or support job; else the usual choice).';
end
function X.weaponTypeRow(slot, d)
    local wt = d.wtype;
    local function pick(which, code)
        local words = which == 'main' and X.WMAIN_WORD or X.WSUB_WORD;
        enqueue(string.format('/say !squad weapon %d %s %s', slot, which, words[code]));
        wt[which] = tonumber(code);
        -- the server unlocks that slot: the padlock shows it at once (X.slotLocked), the sheet asked below confirms it
        X.lockWant[slot .. ':' .. (which == 'main' and 0 or 1)] = { on = false, untilAt = now() + 8 };
        if S.autoEquip == true then X.pendMate(slot, true); end   -- (put on now: shown at the next call)
        X.muteLockUntil = now() + 10;                              -- (the server's answer is shown here, not in chat)
        X.gearNote = nil;
        askSheet(1.5);
    end
    imgui.SameLine(0, 14);
    dimText('Main'); imgui.SameLine(0, 6);
    local cur = tostring(wt.main or 0);
    if X.WMAIN_LABEL[cur] == nil then X.WMAIN_LABEL[cur] = 'Skill ' .. cur; end
    local m = combo('wtmain' .. slot, cur, X.WMAIN, 118, X.WMAIN_HELP, nil, X.WMAIN_LABEL);
    if m then pick('main', m); end
    tooltip('The kind of weapon Auto-equip puts in Main: it still picks the best one, of this kind only. Choosing a kind unlocks Main.'
        .. (S.autoEquip == true and '' or ' Auto-equip is off now: the choice counts when you turn it on.'));
    X.fit(150, 12);
    dimText('Sub'); imgui.SameLine(0, 6);
    cur = tostring(wt.sub or 0);
    if X.WSUB_LABEL[cur] == nil then X.WSUB_LABEL[cur] = 'Kind ' .. cur; end
    local sb = combo('wtsub' .. slot, cur, X.WSUB, 100, X.WSUB_HELP, nil, X.WSUB_LABEL);
    if sb then pick('sub', sb); end
    tooltip('What Auto-equip puts in Sub: the best of this kind, when it goes with Main. Choosing a kind unlocks Sub.');
    -- (1.40) a second weapon in Sub that the server will not put on: say why, beside the choice
    local why = X.subWeaponWhy(d);
    if why then
        U.same_if_fits(imgui, X.textW('(!) not used') + X.sv(4), 8);
        colorText(C.warn, '(!) not used');
        tooltip(why);
    end
end
-- (1.40) A second weapon in Sub is put on only with Dual Wield, beside a one-handed Main, with Auto-equip on. Otherwise
-- the server falls back to the usual choice (a shield for a job that has one). The reason, or nil when nothing stops it.
X.NO_DUAL_MAIN = { [1] = true, [4] = true, [6] = true, [7] = true, [8] = true, [10] = true, [12] = true };   -- h2h and two-handed
function X.subWeaponWhy(d)
    local wt = d and d.wtype;
    if wt == nil or (wt.sub or 0) < 10 then return nil; end
    local h = d.hdr or {};
    local reasons = {};
    local dual = (h.job == 'NIN' and (tonumber(h.main) or 0) >= 10) or (h.sub == 'NIN' and (tonumber(h.subLevel) or 0) >= 10);
    if not dual then
        reasons[#reasons + 1] = 'No Dual Wield: ' .. X.jobsOf(h) .. ' is not a Ninja of level 10 or more (main job, or support job at level 10 or more).';
    end
    if X.NO_DUAL_MAIN[wt.main or 0] then
        reasons[#reasons + 1] = 'Main is set to ' .. (X.WMAIN_LABEL[tostring(wt.main)] or '?') .. ': nothing can be held beside it.';
    end
    if S.autoEquip ~= true then
        reasons[#reasons + 1] = 'Auto-equip is off: the weapon type only counts while it is on.';
    end
    if #reasons == 0 then return nil; end
    return 'The ' .. (X.WSUB_LABEL[tostring(wt.sub)] or 'weapon') .. ' set for Sub will not be put on; Auto-equip uses the usual choice (a shield) instead.\n\n'
        .. table.concat(reasons, '\n');
end
-- (1.54) A Cipher look (the server's squad_ciphers.lua, cap cipher): the mate drawn as a story character of its own race
-- and gender whose look the squad has unlocked, by a Cipher traded to a mate or by the story. It is one whole body: while
-- it is on, the mate's own race, face, gear and lockstyle do not show; its stats, gear and weapon skills stay its own.
-- The sheet says what the mate wears (cipher), what it can wear (cipheropt) and what is still to find (cipherlock). A
-- choice is "!squad cipher <slot> <model | off>" and shows at the mate's next call, like a piece of gear.
function X.cipherRow(slot, d, who)
    local c = d.cipher;
    local items, labels, help = { '0' }, { ['0'] = 'None (own look)' }, { ['0'] = who .. ' shows its own race, face and gear.' };
    for _, o in ipairs(d.cipherOpts or {}) do
        local id = tostring(o.model);
        items[#items + 1] = id;
        labels[id] = o.name;
        help[id] = who .. ' looks like ' .. o.name .. ' from head to toe. Stats, gear and weapon skills stay its own.';
    end
    local cur = tostring(c.model or 0);
    if labels[cur] == nil then labels[cur] = c.name or cur; end
    gap(2);
    colorText(C.gold, 'Cipher');
    tooltip('A Cipher look: ' .. who .. ' drawn as a story character. Trade a Cipher to any squad mate to unlock that look; some come with the story.');
    imgui.SameLine(0, 8);
    local pick = combo('cipher' .. slot, cur, items, 170, help, nil, labels);
    if pick then
        enqueue(string.format('/say !squad cipher %d %s', slot, pick == '0' and 'off' or pick));
        c.model, c.name = tonumber(pick), labels[pick];
        X.gearChanged(slot);
    end
    local locks = d.cipherLocks or {};
    if #locks > 0 then
        X.fit(120, 10);
        dimText(string.format('%d more to find', #locks));
        if has('IsItemHovered') and imgui.IsItemHovered() then   -- (the list is put together only under the mouse)
            local rows = {};
            for _, l in ipairs(locks) do rows[#rows + 1] = l.name .. ': ' .. l.how; end
            tooltip(table.concat(rows, '\n'));
        end
    end
    if #items == 1 then
        dimText('No Cipher look for a mate of this race is unlocked yet.');
    elseif (c.model or 0) ~= 0 then
        dimText('While a Cipher look is on, its own gear and lockstyle do not show.');
    end
    if c.engine == false then
        colorText(C.warn, 'This world\'s server is older: a Cipher look shows once it is updated.');
    end
end
-- The game disables Exclusive pieces in a character trade. The server offers
-- only owned AF for this job and slot. Never give on opening or on a reply.
function X.afLine(payload)
    local slot, eq, id, level, name = payload:match('^af|(%d+)|(%d+)|(%d+)|(%d+)|(.+)$');
    if not slot then slot, eq, id = payload:match('^afend|(%d+)|(%d+)|(%-?%d+)$'); end
    if not slot then return false; end
    slot, eq, id = tonumber(slot), tonumber(eq), tonumber(id);
    local g = S.gear;
    local af = g and g.slot == slot and g.eq == eq and g.af or nil;
    if name then
        if af and not af.done and not af.seen[id] then
            af.seen[id] = true;
            af.rows[#af.rows + 1] = { id = id, level = tonumber(level), name = name };
        end
    elseif id == 0 then
        if af then af.done = true; end
    elseif X.afPending and X.afPending.slot == slot and X.afPending.eq == eq and (id == -1 or X.afPending.id == id) then
        X.afPending = nil;
        if af then g.af = nil; end
        if id > 0 then
            X.dropGear(); -- shared collection, all mates
            S.gear = nil;
            if X.lab and X.lab.on then enqueue('/say !squadown stamp'); end
            X.gearNote = { text = 'AF given. You kept the original. Equip it separately when the mate is ready.', untilAt = now() + 12, color = C.good };
        else
            X.gearNote = { text = 'Check your gear and squad collection, then try Give AF again.', untilAt = now() + 12 };
        end
    elseif af and id == -1 then
        g.af = nil;
    end
    return true;
end

function X.afPicker(g)
    if not (X.caps and X.caps.af1) or X.caps.bags3 or g.eq > 8 or g.eq == 3 then return; end
    if X.afPending then
        if now() - X.afPending.at < X.ANSWER_WAIT then return; end
        X.afPending = nil;
        X.gearNote = { text = 'No reply. Reload to check the squad collection.', untilAt = now() + 12 };
    end
    X.fit(80);
    if button(g.af and 'Close AF' or 'Give AF', 'giveaf' .. g.slot, 80, 0) then
        if g.af then
            g.af = nil;
        else
            g.af = { rows = {}, seen = {}, at = now() };
            enqueue(string.format('/say !squad giveaf %d %d', g.slot, g.eq));
        end
    end
    tooltip('Check your bags for artifact gear for this job and slot. You keep the original.');
    if not g.af then return; end
    if not g.af.done then
        dimText(now() - g.af.at < X.ANSWER_WAIT and 'Checking your bags...' or 'No reply. Close AF and try again.');
    elseif #g.af.rows == 0 then
        dimText('No new artifact gear in your bags for this job and slot.');
    else
        wrapped('Give a copy to the squad now. You keep the original.');
        for _, item in ipairs(g.af.rows) do
            if button('Give', 'afpiece' .. item.id, 60, 0, 'go') then
                X.afPending = { slot = g.slot, eq = g.eq, id = item.id, at = now() };
                enqueue(string.format('/say !squad giveaf %d %d %d', g.slot, g.eq, item.id));
                break;
            end
            imgui.SameLine(0, 8);
            dimText(string.format('Lv%d  %s', item.level, itemDisplayName(item.id, item.name)));
        end
    end
end

function X.gearView(slot, d)
    local mate = nil;
    for _, m in ipairs(S.mates or {}) do if m.slot == slot then mate = m; end end
    local look = S.gearLook == true;
    local who = (mate and mate.name) or (d.hdr and d.hdr.name) or 'the mate';
    -- (1.81) the third view: your gear sets for this mate's job (a server that says gearsets1)
    local setsOffered = X.draft ~= nil and X.caps ~= nil and X.caps.gearsets1 == true;
    local setsTab = setsOffered and S.gearSets == true;
    if setsTab then look = false; end

    if X.pend and X.pend[slot] and X.pend[slot].gear then
        if mate and mate.out then
            colorText(C.warn, 'Gear changed: ' .. who .. ' shows it when called again.');
            X.fit(64, 10);
            if button('Apply', 'gearapply' .. slot, 64, 0, 'go') then X.applyMate(mate); end
            tooltip(X.applyTip(mate));
        else
            colorText(C.dim, 'Gear changed: ' .. who .. ' wears it at the next call.');
        end
        gap(2);
    end

    -- (1.80) the changes that wait for Save
    if X.draft then X.draftBar(slot, d, who); end

    -- (1.39) what the server said went wrong with the last change from this view (its chat line is kept out of the log)
    if X.gearNote and now() < X.gearNote.untilAt then
        wrapped(X.gearNote.text, X.gearNote.color or C.warn);
        gap(2);
    end

    -- (1.28) the smaller kind of tab: a choice inside the Gear view
    if X.tab('Equipment', 'gvgear' .. slot, not look and not setsTab, true) then S.gearLook, S.gearSets = false, false; end
    tooltip('What ' .. who .. ' wears. A click on a piece in the list puts it on.');
    imgui.SameLine(0, X.sv(4));
    if X.tab('Look (lockstyle)', 'gvlook' .. slot, look, true) then S.gearLook, S.gearSets = true, false; end
    tooltip('How ' .. who .. ' looks, whatever it wears. A click on a piece in the list only changes the look.');
    if setsOffered then
        imgui.SameLine(0, X.sv(4));
        if X.tab('Gear sets', 'gvsets' .. slot, setsTab, true) then
            if not setsTab then X.askGearSets(slot); S.gearEq = nil; end
            S.gearLook, S.gearSets = false, true;
        end
        tooltip('Your named gear sets for this job. In Gambits a set is chosen for a rule (a Cure, a weapon skill ...) or for in a fight, out of a fight and resting; ' .. who .. ' then wears it over its outfit.');
    end
    if look then
        X.fit(140, 14);
        if button('Lock current look', 'lsset' .. slot, 140, 0) then
            if X.draftNew() then
                -- (1.80) into the draft: every slot that shows gets the piece worn there (with the unsaved gear changes)
                for e in pairs(LOOK_SLOTS) do
                    local wornName, wornId = X.draft:view(slot, 'e', e, d.eq and d.eq[e], d.eqId and d.eqId[e]);
                    X.draftSet(slot, true, e, (wornId or 0) ~= 0 and { id = wornId, name = wornName } or 0, d);
                end
            else
                if X.draft then X.draft:undo(slot, 'l'); end
                enqueue(string.format('/say !squad lockstyle %d set', slot));
                X.gearChanged(slot);
            end
        end
        tooltip('Keep the look it has now, whatever gear it wears later');
        X.fit(112);
        if button('Lockstyle off', 'lsoff' .. slot, 112, 0) then
            if X.draftNew() then
                for e in pairs(LOOK_SLOTS) do X.draftSet(slot, true, e, 0, d); end
            else
                if X.draft then X.draft:undo(slot, 'l'); end
                enqueue(string.format('/say !squad lockstyle %d off', slot));
                X.gearChanged(slot);
            end
        end
        tooltip('Show the gear it really wears');
        -- whether a look is locked at all: without one the cells below show the gear that is worn, and nothing else said so
        local locked = 0;
        for e in pairs(LOOK_SLOTS) do
            local lockedId = d.ls and d.ls[e] and d.ls[e].id or 0;
            if X.draft then lockedId = X.draft:idAt(slot, 'l', e, lockedId); elseif d.ls and d.ls[e] then lockedId = 1; end
            if lockedId ~= 0 then locked = locked + 1; end
        end
        if locked == 0 then
            dimText('Lockstyle: off (shows the gear it wears)');
        else
            colorText(C.good, 'Lockstyle: on');
            imgui.SameLine(0, 8);
            dimText(locked >= 8 and '(every slot that shows)' or string.format('(%d of 8 slots; the others show the gear it wears)', locked));
        end
        -- (1.54) a Cipher look: the whole mate as a story character of its race (only a server that offers it: cap cipher)
        if X.caps and X.caps.cipher and d.cipher ~= nil then X.cipherRow(slot, d, who); end
    end
    gap(2);

    -- (1.81) the Gear sets view draws its own rows and slots; the piece list below then works on the set shown
    local setCtx = nil;
    if setsTab then
        setCtx = X.gearSetsView(slot, d, who);
        if setCtx == nil then return; end
    end

    -- the 16 slots, two columns: what is worn (Look: what is shown there). A click selects the slot.
    local width = contentWidth();
    if width <= 0 then width = px(540); end
    local column = math.floor(width / 2);
    local eq, ls = d.eq or {}, d.ls or {};
    -- (1.28) in three groups, two slots a row: weapons and ammunition, armour, accessories; the two ears next to
    -- each other, the two rings too. Only where a slot is drawn: its number, its commands and what is saved for it
    -- are what they were.
    for gi, group in ipairs(setCtx == nil and X.GEAR_GROUPS or {}) do
        if gi > 1 then X.group(); end
        tint(C.faint, group[1]);
        -- (1.39) beside "Weapons": the kind of weapon for Main and Sub
        if gi == 1 and not look and X.caps and X.caps.weapontype and d.wtype ~= nil then X.weaponTypeRow(slot, d); end
        for _, pair in ipairs(group[2]) do
            for side, e in ipairs(pair) do
                if side == 2 then imgui.SameLine(column, 0); end
                local name, id = eq[e], d.eqId and d.eqId[e];
                local enabled = (not look) or LOOK_SLOTS[e] == true;
                local mark = nil;
                if X.draft then
                    -- (1.80) the draft over what the server said: shown at once, marked until it is saved
                    local changed, why;
                    name, id, changed, why = X.draft:view(slot, 'e', e, name, id);
                    if look then
                        local lookName, lookId, lookChanged, lookWhy = X.draft:view(slot, 'l', e, ls[e] and ls[e].name, ls[e] and ls[e].id);
                        if (lookId or 0) ~= 0 then name, id = lookName, lookId; end
                        changed, why = lookChanged, lookWhy;
                    end
                    if changed then
                        mark = { refused = why ~= nil, tip = why and ('Not saved: ' .. why .. '.\nPick another piece for this slot, or press Undo all.')
                            or 'Not saved yet: press Save.' };
                    end
                elseif look and ls[e] then
                    name, id = ls[e].name, ls[e].id;
                end
                -- (1.38) the gear lock, in the Equipment view (a look is not something Auto-equip changes)
                local lock = nil;
                if not look then
                    local on = X.slotLocked(d, slot, e);
                    local usable = X.caps ~= nil and X.caps.gearlock == true;
                    local slotName = SLOT_LABEL[e + 1] or tostring(e);
                    lock = { on = on, usable = usable,
                        tip = not usable and ('Gear lock: not offered by this server yet. Press Refresh on the Squad tab; an older squad.lua has no gear locks.')
                            or (on and (slotName .. ' is locked: Auto-equip leaves this slot as it is (also when it is empty). You can still change it by hand.\nClick to unlock.')
                            or (slotName .. ' is not locked: Auto-equip may change it.\nClick to lock it, so Auto-equip keeps what is here now.'))
                            .. '\nLocks are kept per job. With Auto-equip on, a piece you put on (or take off) by hand locks its slot by itself.' };
                end
                local clicked, lockClicked = X.slotCell(slot, e, name, id, column - 8, S.gearEq == e, enabled, lock, mark);
                if clicked then
                    S.gearEq = e;
                    X.askGear(slot, e);
                end
                if lockClicked then X.setSlotLock(slot, e, not lock.on, SLOT_KEY[e]); end
            end
        end
    end
    if setCtx == nil then X.group(); end

    if has('Separator') then imgui.Separator(); end
    local e = S.gearEq;
    if e == nil then
        dimText('Click a slot above to see the gear your squad has for it.');
        return;
    end
    if setCtx ~= nil and e == 3 then
        dimText('Ammunition is not part of a gear set: the rule "Ranged attack with ..." chooses it.');
        return;
    end
    if look and not LOOK_SLOTS[e] then
        dimText('This slot does not show on a character: pick main, sub, range, head, body, hands, legs or feet.');
        return;
    end
    local g = S.gear;
    if g == nil or g.slot ~= slot or g.eq ~= e then
        X.askGear(slot, e);
        g = S.gear;
    end

    colorText(C.gold, (setCtx and ('"' .. setCtx.name .. '": ') or (look and 'Look: ' or 'Gear: ')) .. (SLOT_LABEL[e + 1] or tostring(e)));
    X.fit(84, 10);
    if button(setCtx and 'No change' or (look and 'Real gear' or 'Take off'), 'gpoff' .. slot, 84, 0) then
        if setCtx then
            -- (1.81) the set no longer names this slot: the mate keeps there what it wears
            X.draft:set(slot, setCtx.kind, e, 0, setCtx.items[e] or 0, d.hdr and d.hdr.job);
            X.gearNote = nil;
        elseif X.draft then
            X.draftSet(slot, look, e, 0, d);   -- (1.80) into the draft: sent with Save
        else
            if look then
                enqueue(string.format('/say !squad lockstyle %d off %s', slot, SLOT_KEY[e]));
            else
                enqueue(string.format('/say !squad unequip %d %s', slot, SLOT_KEY[e]));
            end
            X.gearChanged(slot);
        end
    end
    tooltip(setCtx and 'The set leaves this slot alone: the mate keeps there what it wears' or (look and 'Show the gear it really wears in this slot' or 'Leave this slot empty'));
    -- (1.46, the owner) a real search bar: names AND stats ("haste", "str", "acc"), and a sort choice
    S.gearFilter = S.gearFilter or { '' };
    if has('InputText') then
        X.fit(330, 14);
        dimText('Search'); imgui.SameLine(0, 6);
        if has('PushItemWidth') then imgui.PushItemWidth(px(220)); end
        if has('InputTextWithHint') then
            pcall(imgui.InputTextWithHint, '##sm_gearfilter', 'name or stat: str, haste, acc...', S.gearFilter, 32);
        else
            pcall(imgui.InputText, '##sm_gearfilter', S.gearFilter, 32);
        end
        if has('PopItemWidth') then imgui.PopItemWidth(); end
        tooltip('Show only the pieces whose name or stats have these letters: a name ("bandana"), or a stat ("str", "haste", "acc").');
    end
    X.fit(170, 12);
    dimText('Sort'); imgui.SameLine(0, 6);
    S.gearSort = S.gearSort or 'level';
    local pickSort = combo('gearsort', S.gearSort, X.GEAR_SORTS, 120, X.GEAR_SORT_HELP, nil, X.GEAR_SORT_LABEL);
    if pickSort then S.gearSort = pickSort; end
    tooltip('How the list is ordered. "Searched stat" puts the pieces with the most of the stat you searched for first.');
    X.fit(64);
    if button('Reload', 'gpreload' .. slot, 64, 0) then
        X.gearCache[slot .. ':' .. e] = nil;
        X.askGear(slot, e);
        g = S.gear;
    end
    tooltip('Ask the server for this list again (after you gave the squad a new piece).');
    if not look and not setCtx then X.afPicker(g); end
    gap(2);
    if not g.done then dimText('Looking...'); return; end
    if #g.items == 0 then
        dimText('Nothing for this slot yet: trade a piece to a mate (or !squad give) first.');
        return;
    end

    local wornId = nil;
    if look then wornId = ls[e] and ls[e].id or nil; else wornId = d.eqId and d.eqId[e] or nil; end
    if X.draft then wornId = X.draft:idAt(slot, look and 'l' or 'e', e, wornId); end   -- (1.80) what the slot shows: the draft first
    if setCtx then wornId = X.draft:idAt(slot, setCtx.kind, e, setCtx.items[e]); end   -- (1.81) the set's piece there
    local needle = tostring(S.gearFilter[1] or ''):lower():gsub('^%s+', ''):gsub('%s+$', '');
    -- (1.46, the owner: "hard to get an overview") a table: one row per piece (Lv, name, its stats on one line), filtered
    -- by name or stat, sorted, in a scrolling box; the worn piece is lit. The whole row is clicked.
    -- (1.51) the rows are kept while the list, the search and the sort stay the same (they were made again every frame),
    -- and made again now and then, for a name the game could not give at first
    local rows = X.keptGearRows(g.items, needle, S.gearSort or 'level', function(item)
        return itemDisplayName(item.id, item.name), X.statsLine(itemStatsText(item.id, item.name), item.id, item.name);
    end);
    if #rows == 0 then
        dimText('No piece in this list has "' .. tostring(S.gearFilter[1]) .. '" in its name or stats.');
    else
        -- (up to 12 rows high, then it scrolls; beginChild scales the height itself)
        local open, began = beginChild('##sm_gearlist' .. slot .. '_' .. e, 0, math.min(#rows, 12) * 24 + 8, true);
        if open then
            -- (1.47, the owner: "DEF:23..." in a narrow window) the stats column starts where the window's width allows,
            -- and gets everything to the right of it (GetContentRegionAvail after SameLine is already the width left)
            local full = contentWidth();
            local nameX = px(52);
            local statX = nameX + math.floor(math.min(px(198), math.max(px(118), (full > 0 and full or px(500)) * 0.36)));
            -- (1.51) only the rows that can be seen are drawn; the others are empty space of the same height, so the box
            -- scrolls as before (12 to 14 rows a frame instead of up to 150)
            local first, last, step, gapY = X.visibleRows(#rows);
            if first > 1 then X.rowSpace(first - 1, step, gapY); end
            for k = first, last do
                local row = rows[k];
                local item = row.item;
                local worn = wornId ~= nil and wornId ~= 0 and item.id == wornId;
                local hit = false;
                if has('Selectable') then
                    hit = imgui.Selectable('##gpi' .. slot .. '_' .. item.id .. '_' .. k, worn) == true;
                    imgui.SameLine(px(6), 0);
                    dimText('Lv' .. tostring(item.level));
                    imgui.SameLine(nameX, 0);
                    colorText(worn and C.gold or (C.text or C.dim), fit(row.name .. (worn and (setCtx and '  (in the set)' or (look and '  (shown)' or '  (worn)')) or ''), statX - nameX - px(8)));
                    imgui.SameLine(statX, 0);
                    local shown = row.shown or X.statsFirst(row.stats, needle);
                    dimText(fit(shown ~= '' and shown or '-', math.max(px(60), contentWidth() - px(8))));
                else
                    hit = button(string.format('Lv%d %s', item.level, row.name), 'gpi' .. slot .. '_' .. item.id .. '_' .. k, 0, 0, worn and 'on' or nil);
                end
                if hit and not worn then
                    if setCtx then
                        -- (1.81) into the set's draft
                        X.draft:set(slot, setCtx.kind, e, { id = item.id, name = item.name, level = item.level }, setCtx.items[e] or 0, d.hdr and d.hdr.job);
                        X.gearNote = nil;
                    elseif X.draft then
                        -- (1.80) into the draft: the slot shows it at once, nothing is sent before Save
                        X.draftSet(slot, look, e, { id = item.id, name = item.name, level = item.level }, d);
                    else
                        if look then
                            enqueue(string.format('/say !squad lockstyle %d %d %s', slot, item.id, SLOT_KEY[e]));
                        else
                            enqueue(string.format('/say !squad equip %d %d %s', slot, item.id, SLOT_KEY[e]));
                        end
                        X.gearChanged(slot);
                    end
                end
                -- (1.51) the tooltip's text is made only for the row under the mouse
                if X.hovered() then
                    local stats = itemStatsText(item.id, item.name);
                    local click = look and 'Click to look like this (only the look; it shows at the next call)' or 'Click to put it on (it shows at the next call)';
                    if X.draft then click = look and 'Click to choose this look. Nothing is sent until you press Save.' or 'Click to choose it. Nothing is sent until you press Save.'; end
                    tooltip((stats and (stats .. '\n\n') or '') .. (worn and (look and 'This is the look shown in this slot now.' or who .. ' wears this now.') or click));
                end
            end
            if last < #rows then X.rowSpace(#rows - last, step, gapY); end
        end
        endChild(began);
        dimText(string.format('%d of %d piece%s', #rows, #g.items, #g.items == 1 and '' or 's'));
    end
    if (g.total or 0) > #g.items then dimText(string.format('(%d more not shown: the server lists the best %d)', g.total - #g.items, #g.items)); end
end

-- (1.51) is the last thing drawn under the mouse? (without the call: yes, so a tooltip is never lost)
function X.hovered()
    if not has('IsItemHovered') then return true; end
    local ok, hot = pcall(imgui.IsItemHovered);
    return (not ok) or hot == true;
end

-- (1.51) the gear rows, kept: made again only when the list, its length, the search or the sort changed, or after
-- X.GEAR_ROWS_KEEP seconds (a name or stats line the game could not give at first). Each row also keeps its stats
-- line with the searched stat first (row.shown).
X.GEAR_ROWS_KEEP = 2;
function X.keptGearRows(items, needle, sortBy, labelOf)
    local k = X.gearRowsKept;
    local t = now();
    if k and k.items == items and k.count == #(items or {}) and k.needle == needle and k.sort == sortBy and t - k.at < X.GEAR_ROWS_KEEP then
        return k.rows;
    end
    local rows = X.gearRows(items, needle, sortBy, labelOf);
    for _, row in ipairs(rows) do row.shown = X.statsFirst(row.stats, needle); end
    X.gearRowsKept = { items = items, count = #(items or {}), needle = needle, sort = sortBy, at = t, rows = rows };
    return rows;
end

-- (1.51) which of n rows of one text line each can be seen in the scrolling box being drawn: first, last, the height
-- of one row with its spacing, and the spacing alone. Without the calls needed: all of them, as before.
function X.visibleRows(n)
    if n <= 0 then return 1, 0, 0, 0; end
    if not (has('GetScrollY') and has('GetWindowHeight') and has('GetTextLineHeightWithSpacing') and has('GetTextLineHeight') and has('Dummy')) then
        return 1, n, 0, 0;
    end
    local ok1, sy = pcall(imgui.GetScrollY);
    local ok2, wh = pcall(imgui.GetWindowHeight);
    local ok3, step = pcall(imgui.GetTextLineHeightWithSpacing);
    local ok4, line = pcall(imgui.GetTextLineHeight);
    if not (ok1 and ok2 and ok3 and ok4) or type(sy) ~= 'number' or type(wh) ~= 'number' or type(step) ~= 'number'
        or type(line) ~= 'number' or step <= 0 then
        return 1, n, 0, 0;
    end
    -- (a row more on each side: the box's own padding, and a row half in view)
    local first = math.max(1, math.floor(sy / step));
    local last = math.min(n, math.ceil((sy + wh) / step) + 1);
    if last < first then return 1, n, 0, 0; end
    return first, last, step, math.max(0, step - line);
end

-- (1.51) empty space as high as `count` rows (a Dummy adds the spacing after itself)
function X.rowSpace(count, step, gapY)
    local h = count * step - gapY;
    if count > 0 and step > 0 and h > 0 then imgui.Dummy({ 1, h }); end
end

-- (1.46) the sort choices of the gear list
X.GEAR_SORTS = { 'level', 'name', 'stat' };
X.GEAR_SORT_LABEL = { level = 'Level', name = 'Name', stat = 'Searched stat' };
X.GEAR_SORT_HELP = {
    level = 'Highest level first (as before)',
    name = 'A to Z',
    stat = 'The most of the stat you searched for first (type e.g. "str" or "haste" in Search)',
};

-- (1.46) an item's stats on one line ("DEF:12 HP+15 STR+2"): the description without the name and level lines
function X.statsLine(text, itemId, fallback)
    if type(text) ~= 'string' or text == '' then return ''; end
    local lines = {};
    for line in (text .. '\n'):gmatch('([^\n]*)\n') do lines[#lines + 1] = line; end
    local out = {};
    for i, line in ipairs(lines) do
        -- (itemStatsText: the name first, then "Lv<n>", then the description)
        if not (i == 1) and not line:match('^Lv%d+$') and line ~= '' then out[#out + 1] = line; end
    end
    return (table.concat(out, ' '):gsub('%s+', ' '));
end

-- (1.48, the owner: "?4" in the list) the game writes an element as a symbol (0xEF then 0x1F..0x26), which the menu's
-- font cannot show: it becomes the element's name ("Fire+4")
X.ELEMENT_SYMBOLS = { [0x1F] = 'Fire', [0x20] = 'Ice', [0x21] = 'Wind', [0x22] = 'Earth', [0x23] = 'Lightning', [0x24] = 'Water', [0x25] = 'Light', [0x26] = 'Dark' };
function X.readableText(text)
    if type(text) ~= 'string' then return text; end
    return (text:gsub('\239([\031-\038])', function(c) return X.ELEMENT_SYMBOLS[c:byte()] or '?'; end));
end

-- (1.48, the owner: searching "agi" also found "magic") a stat is found where a word starts: "agi" in "AGI+3" or "(AGI)",
-- not inside "Magic"; returns where it starts, or nil
function X.statAt(low, needle, from)
    local at = from or 1;
    while true do
        at = low:find(needle, at, true);
        if at == nil then return nil; end
        if at == 1 or not low:sub(at - 1, at - 1):match('%a') then return at; end
        at = at + 1;
    end
end

-- (1.47) the stats line with the searched stat's part first ("str": "DEF:23 HP+10 STR+7" -> "STR+7 DEF:23 HP+10"), so it is
-- seen even when a narrow window cuts the line; a search that only matches the name leaves the line as it is
function X.statsFirst(stats, needle)
    stats = tostring(stats or '');
    if needle == nil or needle == '' or stats == '' then return stats; end
    local hit, rest = {}, {};
    for part in stats:gmatch('%S+') do
        if X.statAt(part:lower(), needle) then hit[#hit + 1] = part; else rest[#rest + 1] = part; end
    end
    if #hit == 0 then return stats; end
    for _, part in ipairs(rest) do hit[#hit + 1] = part; end
    return table.concat(hit, ' ');
end

-- (1.46) the number that follows a searched stat in a stats line: "str" in "STR+2 DEX+1" -> 2; "haste" in "Haste+2%" -> 2;
-- nil when the line does not name it
function X.statValue(stats, needle)
    if needle == nil or needle == '' or type(stats) ~= 'string' then return nil; end
    local low = stats:lower();
    local at = X.statAt(low, needle);
    if at == nil then return nil; end
    local num = low:sub(at + #needle):match('^[^%d%-+]-([%-+]?%d+)');
    return num and tonumber(num) or nil;
end

-- (1.46) the rows of the gear list: { item, name, stats } for the pieces whose name or stats hold the search, in the chosen
-- order. labelOf(item) returns the shown name and the stats line.
function X.gearRows(items, needle, sortBy, labelOf)
    local rows = {};
    for k, item in ipairs(items or {}) do
        local name, stats = labelOf(item);
        name, stats = tostring(name or ''), tostring(stats or '');
        if needle == '' or name:lower():find(needle, 1, true) or X.statAt(stats:lower(), needle) then
            rows[#rows + 1] = { item = item, name = name, stats = stats, at = k, value = X.statValue(stats, needle) };
        end
    end
    table.sort(rows, function(a, b)
        if sortBy == 'name' then
            if a.name ~= b.name then return a.name < b.name; end
        elseif sortBy == 'stat' and needle ~= '' then
            local va, vb = a.value or -math.huge, b.value or -math.huge;
            if va ~= vb then return va > vb; end
        end
        -- (1.49, the owner: Level put a Lv10 piece above Lv70 ones) the server sends the pieces you gave or keep first, so
        -- Level is its own order: highest level first, then the name
        local la, lb = tonumber(a.item.level) or 0, tonumber(b.item.level) or 0;
        if la ~= lb then return la > lb; end
        if a.name ~= b.name then return a.name < b.name; end
        return a.at < b.at;
    end);
    return rows;
end

-- "MNK 5 / WAR 2" from a sheet's header (a support job the player does not have yet: "(locked)")
function X.jobsOf(h)
    local jobs = tostring(h.job or '?') .. ' ' .. tostring(h.main or 0);
    if h.sub ~= '-' and h.sub ~= '' and h.sub ~= nil then
        if (tonumber(h.subLevel) or 0) > 0 then
            jobs = jobs .. ' / ' .. tostring(h.sub) .. ' ' .. tostring(h.subLevel);
        else
            jobs = jobs .. ' / ' .. tostring(h.sub) .. ' (locked)';   -- support jobs work once you have them yourself
        end
    end
    return jobs;
end

-- (until 1.27 the Profile began with this band; 1.28 has the mate row instead. Kept: nothing else changed here.)
local function drawHeader(h)
    local role = string.lower(tostring(h.role or 'auto'));
    local rgba = ROLE_COLORS[role] or ROLE_COLORS.auto;
    local jobs = tostring(h.job or '?') .. ' ' .. tostring(h.main or 0);
    if h.sub ~= '-' and h.sub ~= '' and h.sub ~= nil then
        if (tonumber(h.subLevel) or 0) > 0 then
            jobs = jobs .. ' / ' .. tostring(h.sub) .. ' ' .. tostring(h.subLevel);
        else
            jobs = jobs .. ' / ' .. tostring(h.sub) .. ' (locked)';   -- support jobs work once you have them yourself
        end
    end

    local pos, width, draw = screenPos(), contentWidth(), windowDraw();
    local height = px(32);
    if pos and width > 0 and fillRect(draw, pos[1], pos[2], width, height, { rgba[1] * 0.82, rgba[2] * 0.82, rgba[3] * 0.82, 0.96 }, 4) then
        fillRect(draw, pos[1], pos[2], 3, height, rgba, 0);
        seek(pos[1] + 10, pos[2] + px(7));
        tint({ 1, 1, 1, 1 }, fit(h.name, width - px(180)));
        imgui.SameLine(0, 8);
        tint({ 1, 1, 1, 0.82 }, jobs);
        local roleText = ROLE_NAME[role] or role;
        local roleWidth = textWidth(roleText) or (#roleText * 7);
        if width > 220 then
            imgui.SameLine(width - roleWidth - 10, 0);
            tint({ 1, 1, 1, 0.68 }, roleText);
        end
        seek(pos[1], pos[2] + height + 5);
    else
        colorText(C.gold, string.format('%s   (%s)', h.name, jobs));
    end
end

-- One compact row of vitals, each with a thin bar under it.
local function drawVitalRow(vitals)
    if not vitals or #vitals == 0 then return; end
    local pos, width, draw = screenPos(), contentWidth(), windowDraw();
    local gapPx = 8;
    local segment = width > 0 and math.floor((width - gapPx * (#vitals - 1)) / #vitals) or 0;
    if pos and draw and segment > 40 then
        for i, vital in ipairs(vitals) do
            local x = pos[1] + (i - 1) * (segment + gapPx);
            local label, current, maximum = tostring(vital[1]), tonumber(vital[2]) or 0, tonumber(vital[3]) or 0;
            local text = label == 'TP' and string.format('TP %d', current) or string.format('%s %d / %d', label, current, maximum);
            local rgba = VITAL_COLORS[label] or { 0.55, 0.58, 0.64, 0.85 };
            fillRect(draw, x, pos[2] + 18, segment, 4, { 0, 0, 0, 0.45 }, 2);
            local ratio = maximum > 0 and math.max(0, math.min(1, current / maximum)) or 0;
            if ratio > 0 then
                fillRect(draw, x, pos[2] + 18, math.max(2, segment * ratio), 4, { rgba[1], rgba[2], rgba[3], 0.90 }, 2);
            end
            seek(x, pos[2]);
            tint(C.text, text);
        end
        seek(pos[1], pos[2] + 26);
    else
        local parts = {};
        for _, vital in ipairs(vitals) do
            local label, current, maximum = tostring(vital[1]), tonumber(vital[2]) or 0, tonumber(vital[3]) or 0;
            parts[#parts + 1] = label == 'TP' and string.format('TP %d', current) or string.format('%s %d / %d', label, current, maximum);
        end
        colorText(C.text, table.concat(parts, '     '));
    end
end

-- 1.5: the mate's exp toward their next level on the main job (their own level, not the synced one).
local function commas(n)
    local s = tostring(math.floor(tonumber(n) or 0));
    while true do
        local done;
        s, done = s:gsub('^(-?%d+)(%d%d%d)', '%1,%2');
        if done == 0 then break; end
    end
    return s;
end

local function drawExpRow(x)
    if not x then return; end
    local text;
    if (x.needed or 0) <= 0 then
        text = string.format('EXP  %s %d  -  max level', tostring(x.job), x.level or 0);
    else
        text = string.format('EXP  %s / %s   (%s to %s %d)', commas(x.cur), commas(x.needed),
            commas(math.max(0, x.needed - x.cur)), tostring(x.job), (x.level or 0) + 1);
    end
    local pos, width, draw = screenPos(), contentWidth(), windowDraw();
    if pos and draw and width > 40 then
        local rgba = VITAL_COLORS.EXP;
        local ratio = (x.needed or 0) > 0 and math.max(0, math.min(1, (x.cur or 0) / x.needed)) or 1;
        fillRect(draw, pos[1], pos[2] + 18, width, 4, { 0, 0, 0, 0.45 }, 2);
        if ratio > 0 then
            fillRect(draw, pos[1], pos[2] + 18, math.max(2, width * ratio), 4, { rgba[1], rgba[2], rgba[3], 0.90 }, 2);
        end
        seek(pos[1], pos[2]);
        tint(C.text, text);
        seek(pos[1], pos[2] + 26);
    else
        colorText(C.text, text);
    end
end

local function toggleSheetSwitch(h, name)
    local slot = S.sheetSlot;
    if slot == nil or h == nil then return; end
    local mask = tonumber(h.mask) or 15;
    local on = hasBit(mask, SW_BIT[name]);
    enqueue(string.format('/say !squad sw %d %s %s', slot, name, on and 'off' or 'on'));
    h.mask = on and (mask - SW_BIT[name]) or (mask + SW_BIT[name]);
    askSheet(0.8);
end

-- (1.30) Are the numbers of this sheet LIVE? The server reads HP / MP / TP, the attributes, the combat values and
-- haste from the mate itself, and only while it is called (squad.lua, !squad sheet: for a mate that is away it sends
-- none of them and a note instead). So they are live when: the sheet has them, it is the selected mate's sheet (it
-- always is when it is shown: X.sheetShown), the squad list says that mate is out, and the reading is fresh (the
-- window asks again every 5 seconds; after 12 without an answer it no longer says so). EXP, jobs and gear are the
-- mate's stored data: they are the same whether it is called or not.
function X.sheetLive(d)
    if d == nil or d.vitals == nil or #d.vitals == 0 or d.forSlot ~= S.sheetSlot then return false; end
    if now() - (d.at or -1000) > 12 then return false; end
    for _, m in ipairs(S.mates or {}) do
        if m.slot == S.sheetSlot then return m.out == true; end
    end
    return false;
end

-- the four switches of a mate (squad.lua SQUAD_SW: what it is allowed to do), as the Profile names them
X.SW_LABEL = { melee = 'Melee', ranged = 'Ranged', ja = 'Job abilities', magic = 'Magic' };
X.SW_TIP = {
    melee  = 'Melee: attacking with its weapon.',
    ranged = 'Ranged: ranged attacks.',
    ja     = 'Job abilities: its job abilities (Provoke, Sneak Attack, Convert ...).',
    magic  = 'Magic: casting spells.',
};

-- (1.27) the Stats view of the profile window: what the window showed before its gear part
-- (1.30) in groups, with the names said: Role / Mode / Race, Actions, the vitals, Attributes and Combat
function X.statsView(d)
    local h = d.hdr;
    local width = contentWidth();
    local statWidth = width > 0 and width or 440;

    -- Role, Mode, Race: a muted name and its value, like on the mate's card
    local function pair(label, value, first)
        if not first then U.same_if_fits(imgui, X.textW(label .. '  ' .. value) + X.sv(8), 16); end
        dimText(label); imgui.SameLine(0, 6);
        colorText(C.text, value);
    end
    -- (1.62) with stock1 Role, Mode and the action switches are gone: only Race is left here
    local noSwitches = X.stockSets();
    if not noSwitches then
        pair('Role', tostring(h.role or 'auto'), true);
        if h.mode and h.mode ~= '' then pair('Mode', tostring(h.mode)); end
    end
    if h.race and h.race ~= '' and h.race ~= '?' then pair('Race', tostring(h.race), noSwitches); end

    -- Actions: what this mate is allowed to do (the server's switches). Each one says its state; a click changes it.
    if not noSwitches then dimText('Actions'); imgui.SameLine(px(X.COL.label + 8), 0); end
    for i, name in ipairs(noSwitches and {} or SWITCHES) do
        local on = hasBit(h.mask or 15, SW_BIT[name]);
        local label = X.SW_LABEL[name] .. (on and ': on' or ': off');
        if i > 1 then U.same_if_fits(imgui, X.textW(label) + X.sv(12), 4); end
        if button(label, 'sheetsw' .. tostring(S.sheetSlot or 0) .. name, 0, 0, on and 'on' or nil) then
            toggleSheetSwitch(h, name);
        end
        tooltip(X.SW_TIP[name] .. ' Now: ' .. (on and 'allowed' or 'not allowed') .. '. Click to switch it ' .. (on and 'off.' or 'on.'));
    end
    X.group();

    -- the numbers. "Live stats" only when they are read from this mate while it is out (X.sheetLive)
    local live = X.sheetLive(d);
    colorText(C.gold, live and 'Live stats' or 'Stats');
    if live then
        tooltip('Read from this mate while it is out, every few seconds: HP, MP, TP, the attributes, the combat values and haste. They include its gear. EXP and jobs are its stored data.');
    elseif d.vitals and #d.vitals > 0 then
        imgui.SameLine(0, 10);
        dimText('(the last reading: not live now)');
    end
    drawVitalRow(d.vitals);      -- HP, MP and TP on one row
    drawExpRow(d.exp);           -- EXP below them
    if d.note then
        wrapped(d.note, C.faint);
        gap(2);
    end

    if d.stats or d.combat then
        if has('Separator') then imgui.Separator(); end
        local rows = math.max(d.stats and #d.stats or 0, d.combat and #d.combat or 0);
        local rightX = math.floor(statWidth * 0.50);
        -- every number ends at the same place in its column
        local aEnd, cEnd = px(96), rightX + px(190);
        local token = U.push(imgui, nil, { { 'ImGuiStyleVar_ItemSpacing', { X.sv(6), X.sv(8) } } });
        local ok, err = pcall(function ()
            colorText(C.gold, 'Attributes');
            imgui.SameLine(rightX, 0);
            colorText(C.gold, 'Combat');
            for i = 1, rows do
                local s = d.stats and d.stats[i];
                local c = d.combat and d.combat[i];
                if s then
                    tint(C.dim, s[1]);
                    local v = tostring(s[2]);
                    imgui.SameLine(math.max(px(40), aEnd - X.textW(v)), 0);
                    tint(C.text, v);
                else
                    imgui.Text(' ');
                end
                if c then
                    imgui.SameLine(rightX, 0);
                    tint(C.dim, c[1]);
                    local v = tostring(c[2]);
                    imgui.SameLine(math.max(rightX + px(110), cEnd - X.textW(v)), 0);
                    tint(C.text, v);
                end
            end
        end);
        U.pop(imgui, token);
        if not ok then error(err, 0); end
    end

    if d.haste and #d.haste > 0 then
        local parts = {};
        for _, v in ipairs(d.haste) do parts[#parts + 1] = string.format('%s %.2f%%', v[1], v[2] / 100); end
        tint(C.dim, 'Haste');
        imgui.SameLine(0, 12);
        tint(C.text, table.concat(parts, '     '));
    end

    if d.jobs and #d.jobs > 0 then
        local parts = {};
        for i, j in ipairs(d.jobs) do
            if i > 8 then break; end
            parts[#parts + 1] = j[1] .. ' ' .. tostring(j[2]);
        end
        wrapped('Jobs: ' .. table.concat(parts, ', '), C.text);
    end

    -- (1.26l, Frost) what this mate can cast and use, in a window of its own
    do
        local nSpells, nAbilities = d.spells and #d.spells or 0, d.abilities and #d.abilities or 0;
        local label = (nSpells + nAbilities > 0) and string.format('Spells and abilities (%d / %d)', nSpells, nAbilities)
            or 'Spells and abilities';
        if button(label, 'sheetactions', 0, 0, S.actionsOpen[1] and 'on' or nil) then
            S.actionsOpen[1] = not S.actionsOpen[1];
            S.actionsFresh = S.actionsOpen[1];
        end
        tooltip('The spells and job abilities this mate can use right now (its jobs and levels). Only while it is called.');
        gap(2);
    end

    bluePicker(S.sheetSlot, d.hdr);
end

-- ---------------------------------------------------------------- (1.53) the Automaton view of a Puppetmaster mate
-- The server's squad_puppet.lua (the cap word "puppet") answers "!squad puppet ui <slot> [change]" on squadpup: lines,
-- which never reach the chat log (text_in below):
--   slot|<n>     hdr|name|level|frame|head|custom|preset or -|chosen|role's preset|held|free|later|out|part level|on
--   cap|<used, 8 numbers>|<capacity, 8 numbers>     man|<preset, own or off>|<elements 1..8, or ->
--   opt|<f or h>|<name>|<1 = may be chosen>     presets|<names>     att|<n>|<attachment id>
--   part|<attachment id>|<name>|<element>|<cost>|<the item you trade>|<1 = the squad has it>     note|<ok or bad>|<text>
--   end
-- The parts list comes with the plain question only; the answer to a change keeps the list the menu has.
-- A change: frame <name> | head <name> | preset <name or role> | reset | attach <id> | detach <id or all> |
-- man <e1> [e2] [e3] | man off | man preset. The server puts the automaton away and calls it again with the new setup
-- (after the fight, when the mate is fighting), so nothing here waits for "Apply now".
X.PUP_ELEMENTS = { 'Fire', 'Ice', 'Wind', 'Earth', 'Thunder', 'Water', 'Light', 'Dark' };
-- an element's colour as text and as a small square, and darker as the fill of its capacity bar
X.PUP_COLOR = {
    { 0.95, 0.48, 0.38, 1 }, { 0.58, 0.82, 0.96, 1 }, { 0.52, 0.84, 0.54, 1 }, { 0.84, 0.70, 0.40, 1 },
    { 0.80, 0.62, 0.96, 1 }, { 0.44, 0.62, 0.98, 1 }, { 0.94, 0.92, 0.72, 1 }, { 0.66, 0.60, 0.80, 1 },
};
X.PUP_FILL = {
    { 0.66, 0.24, 0.18, 1 }, { 0.26, 0.50, 0.66, 1 }, { 0.24, 0.52, 0.28, 1 }, { 0.54, 0.42, 0.18, 1 },
    { 0.48, 0.32, 0.66, 1 }, { 0.18, 0.34, 0.68, 1 }, { 0.58, 0.55, 0.30, 1 }, { 0.32, 0.27, 0.44, 1 },
};
X.PUP_PICK = { '0', '1', '2', '3', '4', '5', '6', '7', '8' };
X.PUP_MAN_LABEL = { ['0'] = 'None', ['1'] = 'Fire', ['2'] = 'Ice', ['3'] = 'Wind', ['4'] = 'Earth', ['5'] = 'Thunder', ['6'] = 'Water',
    ['7'] = 'Light', ['8'] = 'Dark' };
X.PUP_EL_LABEL = { ['0'] = 'All elements', ['1'] = 'Fire', ['2'] = 'Ice', ['3'] = 'Wind', ['4'] = 'Earth', ['5'] = 'Thunder',
    ['6'] = 'Water', ['7'] = 'Light', ['8'] = 'Dark' };
X.PUP_SETUP_HELP = {
    role = 'Follows her Role (Settings on her card): Tank = the Tank preset, Healer = Healer, Support = Mage, Damage and Auto = Melee.\n'
        .. 'A preset takes in the attachments your squad gets later.',
    own = 'Her own setup: the frame, head and attachments chosen here. Pick a preset to go back to one.',
    melee = 'Valoredge frame and head: attack, haste, accuracy. Maneuvers: Fire, Thunder, Wind.',
    tank = 'Valoredge frame and head: Strobe, armor plates, shock absorber, auto-repair. Maneuvers: Fire, Earth, Light.',
    ranged = 'Sharpshot frame and head: ranged accuracy and speed. Maneuvers: Wind, Thunder, Fire.',
    healer = 'Stormwaker frame, Soulsoother head: cures and status removal. Maneuvers: Light, Light, Dark.',
    nuker = 'Stormwaker frame, Spiritreaver head: elemental magic. Maneuvers: Ice, Ice, Dark.',
    mage = 'Stormwaker frame and head: enfeebling, cures and some elemental magic. Maneuvers: Ice, Light, Dark.',
    harlequin = 'Harlequin frame and head: a bit of everything. Maneuvers: Fire, Wind, Light.',
};
X.PUP_PART_HELP = {
    f = { harlequin = 'Harlequin frame: all-round.', valoredge = 'Valoredge frame: melee and defence.',
          sharpshot = 'Sharpshot frame: ranged attacks.', stormwaker = 'Stormwaker frame: magic.' },
    h = { harlequin = 'Harlequin head: all-round.', valoredge = 'Valoredge head: melee and defence.',
          sharpshot = 'Sharpshot head: ranged attacks.', stormwaker = 'Stormwaker head: enfeebling, healing and elemental magic.',
          soulsoother = 'Soulsoother head: healing and status removal.', spiritreaver = 'Spiritreaver head: elemental and dark magic.' },
};
X.PUP_RANK = { on = 1, fits = 2, cap = 3, full = 3, locked = 4 };
X.PUP_NOTE_SECS = 12;
X.PUP_RETRY, X.PUP_REFRESH = 10, 20;   -- seconds: asked again without an answer; read again while the view is shown
X.PUP_LABEL_COL = 82;

-- the Automaton view is offered for this sheet: a Puppetmaster (main job) on a server that says "puppet"
function X.pupOffered(d)
    return X.caps ~= nil and X.caps.puppet == true and d ~= nil and d.hdr ~= nil and tostring(d.hdr.job):upper() == 'PUP';
end

-- a gold caption in front of a row, the controls after it starting at the same place in every row of this view
-- ("Maneuvers" is wider than the menu's usual label column)
function X.pupLabel(text)
    colorText(C.gold, text);
    imgui.SameLine(px(X.PUP_LABEL_COL), 0);
end

-- a line for the view (what the server answered to a change, or why a click did nothing)
function X.pupNote(slot, ok, text)
    X.pup = X.pup or {};
    X.pup.note = { ok = ok == true, text = tostring(text or ''), untilAt = now() + X.PUP_NOTE_SECS, slot = slot };
end

-- ask the server: the whole view (change nil; the parts list comes with it) or one change
function X.pupAsk(slot, change, delay)
    X.pup = X.pup or {};
    local p = X.pup;
    if p.askedSlot ~= slot then p.note = nil; end
    enqueue(string.format('/say !squad puppet ui %d%s', slot, change and (' ' .. change) or ''), delay or 0);
    p.askedSlot, p.lastAsk = slot, now() + (delay or 0);
    if change ~= nil then p.changing = true; end   -- ("Sending..." until its answer is in)
end

function X.pupChange(slot, change)
    X.pup = X.pup or {};
    X.pup.note = nil;   -- (a new change: an earlier answer no longer applies)
    X.pupAsk(slot, change);
end

-- one squadpup: line (without the prefix)
function X.pupLine(text)
    X.pup = X.pup or {};
    local p = X.pup;
    if text == 'end' then
        local data = p.incoming;
        p.incoming = nil;
        p.changing = false;
        if data == nil then return; end
        if data.note then X.pupNote(data.slot, data.note.ok, data.note.text); end
        if data.hdr == nil then return; end   -- (not a Puppetmaster: only the note)
        local old = p.data;
        if data.parts == nil and old ~= nil and old.slot == data.slot then
            data.parts, data.order = old.parts, old.order;   -- (the answer to a change has no parts list)
        end
        data.at = now();
        p.data = data;
        return;
    end
    local key, rest = text:match('^(%a+)|(.*)$');
    if not key then return; end
    if key == 'slot' then
        p.incoming = { slot = tonumber(rest), att = {}, opt = { f = {}, h = {} }, optOrder = { f = {}, h = {} }, used = {}, max = {} };
        return;
    end
    local data = p.incoming;
    if data == nil then return; end
    if key == 'hdr' then
        local f = {};
        for field in (rest .. '|'):gmatch('([^|]*)|') do f[#f + 1] = field; end
        if #f >= 13 then
            data.hdr = { name = f[1], level = tonumber(f[2]) or 1, frame = f[3], head = f[4], custom = f[5] == '1',
                preset = (f[6] ~= '-' and f[6] ~= '') and f[6] or nil, chosen = f[7] == '1', rolePreset = f[8], held = f[9] == '1',
                free = f[10] == '1', later = f[11] == '1', out = f[12] == '1', partLevel = tonumber(f[13]) or 10, on = f[14] ~= '0' };
        end
    elseif key == 'cap' then
        local u, m = rest:match('^([%d,]+)|([%d,]+)$');
        if u then
            for n in u:gmatch('%d+') do data.used[#data.used + 1] = tonumber(n); end
            for n in m:gmatch('%d+') do data.max[#data.max + 1] = tonumber(n); end
        end
    elseif key == 'man' then
        local from, list = rest:match('^(%a+)|(.*)$');
        if from then
            data.man = { from = from, list = {} };
            for n in list:gmatch('%d+') do data.man.list[#data.man.list + 1] = tonumber(n); end
        end
    elseif key == 'opt' then
        local kind, name, ok = rest:match('^([fh])|([%w_]+)|(%d)$');
        if kind then
            data.opt[kind][name] = ok == '1';
            data.optOrder[kind][#data.optOrder[kind] + 1] = name;
        end
    elseif key == 'presets' then
        data.presets = {};
        for name in rest:gmatch('[%w_]+') do data.presets[#data.presets + 1] = name; end
    elseif key == 'att' then
        local n, id = rest:match('^(%d+)|(%d+)$');
        if n then data.att[tonumber(n)] = tonumber(id); end
    elseif key == 'part' then
        local id, name, el, cost, trade, hasIt = rest:match('^(%d+)|([^|]+)|(%d+)|(%d+)|(%d+)|(%d)$');
        if id then
            id = tonumber(id);
            data.parts = data.parts or {};
            data.order = data.order or {};
            data.parts[id] = { id = id, name = name, el = tonumber(el), cost = tonumber(cost), trade = tonumber(trade), has = hasIt == '1' };
            data.order[#data.order + 1] = id;
        end
    elseif key == 'note' then
        local ok, words = rest:match('^(%a+)|(.*)$');
        if ok then data.note = { ok = ok == 'ok', text = words }; end
    end
end

-- how many attachments are on
function X.pupCount(data)
    local n = 0;
    for _ in pairs(data.att or {}) do n = n + 1; end
    return n;
end

-- what a part of the list is to this setup: 'on' (attached), 'locked' (the squad does not have it), 'full' (12 on),
-- 'cap' (not enough capacity of its element left) or 'fits'
function X.pupState(data, part)
    for _, id in pairs(data.att or {}) do
        if id == part.id then return 'on'; end
    end
    if not part.has then return 'locked'; end
    if X.pupCount(data) >= 12 then return 'full'; end
    local used, max = (data.used or {})[part.el] or 0, (data.max or {})[part.el] or 0;
    if used + part.cost > max then return 'cap'; end
    return 'fits';
end

-- the picker's rows: the parts of one element (0 = all) whose name has the letters; what is on first, then what
-- fits, what needs room, and last what the squad does not have. nameOf(part) gives the name shown.
function X.pupRows(data, element, needle, nameOf)
    local rows = {};
    for _, id in ipairs(data.order or {}) do
        local part = data.parts[id];
        local name = nameOf(part);
        if (element == 0 or part.el == element) and (needle == '' or name:lower():find(needle, 1, true) ~= nil) then
            rows[#rows + 1] = { part = part, name = name, state = X.pupState(data, part) };
        end
    end
    table.sort(rows, function (a, b)
        local ra, rb = X.PUP_RANK[a.state] or 9, X.PUP_RANK[b.state] or 9;
        if ra ~= rb then return ra < rb; end
        return a.part.id < b.part.id;
    end);
    return rows;
end

-- the rows, kept while the answer, the element and the search stay the same (not sorted again in every frame)
function X.pupKeptRows(data, element, needle, nameOf)
    local p = X.pup;
    local k = p.rowsKept;
    if k and k.data == data and k.element == element and k.needle == needle and now() - k.at < 2 then return k.rows; end
    local rows = X.pupRows(data, element, needle, nameOf);
    p.rowsKept = { data = data, element = element, needle = needle, at = now(), rows = rows };
    return rows;
end

-- a row's state in a few words and its colour name in C
function X.pupStateText(data, row)
    local part = row.part;
    if row.state == 'on' then return 'attached', 'gold'; end
    if row.state == 'fits' then return 'fits: click to attach', 'good'; end
    if row.state == 'full' then return 'all 12 slots are used', 'dim'; end
    if row.state == 'cap' then
        local left = ((data.max or {})[part.el] or 0) - ((data.used or {})[part.el] or 0);
        return string.format('needs %d %s, %d free', part.cost, X.PUP_ELEMENTS[part.el] or '?', math.max(0, left)), 'dim';
    end
    return 'your squad has none yet', 'faint';
end

-- the same in a full sentence: a row's tooltip, and the note when a click cannot do anything
function X.pupWhy(data, row, who)
    local part = row.part;
    local el = X.PUP_ELEMENTS[part.el] or '?';
    if row.state == 'on' then return 'On ' .. who .. '\'s automaton. Click to take it off.'; end
    if row.state == 'fits' then return 'Click to attach it.'; end
    if row.state == 'full' then return 'All 12 slots are used: take an attachment off first.'; end
    if row.state == 'cap' then
        return string.format('Not enough %s capacity: %d of %d used, %s needs %d. Take a %s attachment off, or choose a frame or head with more %s.',
            el, (data.used or {})[part.el] or 0, (data.max or {})[part.el] or 0, row.name, part.cost, el, el);
    end
    return 'Your squad does not have ' .. row.name .. ' yet. Trade one to a squad mate (or !squad give): every Puppetmaster of the squad can attach it then.';
end

-- the maneuvers to send after one of the three lists changed: 'man 1 5 3', or 'man off' when none is left
function X.pupManChange(list, index, element)
    local want = {};
    for i = 1, 3 do
        local e = (i == index) and element or (list[i] or 0);
        if e and e > 0 then want[#want + 1] = e; end
    end
    return #want > 0 and ('man ' .. table.concat(want, ' ')) or 'man off';
end

-- an attachment's name as the game writes it, and its help text (from the item you trade, which every client has)
function X.pupName(id, part)
    return itemDisplayName(part and part.trade or id, part and part.name or ('attachment ' .. tostring(id)));
end
function X.pupTip(id, part)
    local name = X.pupName(id, part);
    local text = itemStatsText(part and part.trade or id, name) or name;
    if part then text = text .. string.format('\n%s capacity: %d', X.PUP_ELEMENTS[part.el] or '?', part.cost); end
    return text;
end

-- an attachment's icon at the cursor (ICON pixels square), or a square in its element's colour
function X.pupIcon(id, part, x, y)
    local icon = nil;
    if id then icon = itemIcon(part and part.trade or nil) or itemIcon(id); end
    local drew = false;
    if icon ~= nil and imgui.Image ~= nil then drew = pcall(imgui.Image, icon.ptr, { ICON, ICON }); end
    if not drew then
        local c = part and X.PUP_COLOR[part.el] or nil;
        fillRect(windowDraw(), x + 2, y + 2, ICON - 4, ICON - 4, c and { c[1], c[2], c[3], 0.50 } or { 1, 1, 1, 0.05 }, 4);
    end
end

-- one of the twelve attachment slots, `width` pixels wide: icon, name, and its element and cost at the right. An
-- attachment is one clickable strip (returns true when clicked); an empty slot is not.
function X.pupCell(slot, index, id, part, width)
    local name = id and X.pupName(id, part) or nil;
    local pos = screenPos();
    if pos and has('SetCursorScreenPos') and has('Dummy') then
        local rowH = math.max(ICON, px(20));
        local clicked = false;
        if id then
            local token = U.push(imgui, { { 'ImGuiCol_Button', { 0, 0, 0, 0 } }, { 'ImGuiCol_ButtonHovered', C.hover }, { 'ImGuiCol_ButtonActive', C.rowFill } },
                                 { { 'ImGuiStyleVar_FrameBorderSize', 0 } });
            local ok, hit = pcall(imgui.Button, '##pupatt' .. tostring(slot) .. '_' .. index, { width, rowH });
            U.pop(imgui, token);
            if not ok then error(hit, 0); end
            clicked = hit == true;
            if X.hovered() then tooltip(X.pupTip(id, part) .. '\n\nClick to take it off.'); end
        else
            imgui.Dummy({ width, rowH });
        end
        local iconY = pos[2] + math.floor((rowH - ICON) / 2);
        seek(pos[1], iconY);
        X.pupIcon(id, part, pos[1], iconY);
        local textY = pos[2] + math.max(0, math.floor((rowH - px(13)) / 2));
        local x = pos[1] + ICON + 6;
        seek(x, textY);
        if id then
            local costW = part and px(74) or 0;
            tint(C.text, fit(name, width - ICON - 6 - costW - 6));
            if part then
                seek(pos[1] + width - costW, textY);
                tint(X.PUP_COLOR[part.el] or C.dim, string.format('%s %d', X.PUP_ELEMENTS[part.el] or '?', part.cost));
            end
        else
            tint(C.dim, 'Empty');
        end
        seek(pos[1], pos[2]);
        imgui.Dummy({ width, rowH });
        return clicked;
    end
    -- (the older drawing: a plain button, or the word Empty)
    if id then
        local hit = button(fit(name, math.max(60, width - 14)), 'pupatt' .. tostring(slot) .. '_' .. index, 0, 0);
        tooltip(X.pupTip(id, part) .. '\n\nClick to take it off.');
        return hit;
    end
    dimText('Empty');
    return false;
end

-- one element's capacity: a bar `width` pixels wide, "Fire 4/7" on it
function X.pupBar(e, used, max, width)
    local label = string.format('%s %d/%d', X.PUP_ELEMENTS[e], used, max);
    if has('ProgressBar') then
        local token = U.push(imgui, { { 'ImGuiCol_PlotHistogram', X.PUP_FILL[e] } });
        local ok, err = pcall(imgui.ProgressBar, max > 0 and math.min(1, used / max) or 0, { width, px(18) }, label);
        U.pop(imgui, token);
        if not ok then error(err, 0); end
    else
        tint(X.PUP_COLOR[e], label);
    end
    if X.hovered() then
        tooltip(string.format('%s capacity: %d of %d used. The frame and the head give capacity; every attachment takes some of its own element.',
            X.PUP_ELEMENTS[e], used, max));
    end
end

-- the frame or the head: a list of the server's choices; one the mate's level does not allow says so
function X.pupPartPick(slot, data, kind, word, who)
    local h = data.hdr;
    local labels = {};
    for _, name in ipairs(data.optOrder[kind]) do
        labels[name] = prettyName(name) .. (data.opt[kind][name] and '' or string.format(' (level %d)', h.partLevel));
    end
    local current = kind == 'f' and h.frame or h.head;
    local pick = combo('pup' .. word .. tostring(slot), current, data.optOrder[kind], 168, X.PUP_PART_HELP[kind], nil, labels);
    if pick == nil then return; end
    if data.opt[kind][pick] then
        X.pupChange(slot, word .. ' ' .. pick);
    else
        X.pupNote(slot, false, string.format('%s is level %d: the %s %s is for level %d and up (the Harlequin until then).',
            who, h.level, prettyName(pick), word, h.partLevel));
    end
end

-- the scrolling list an attachment is added from
function X.pupPicker(slot, data, who)
    local p = X.pup;
    p.filter = p.filter or { '' };
    colorText(C.gold, 'Add an attachment');
    X.fit(128, 12);
    local pickEl = combo('pupel' .. tostring(slot), tostring(p.el or 0), X.PUP_PICK, 128, nil, nil, X.PUP_EL_LABEL);
    if pickEl then p.el = tonumber(pickEl); end
    if has('InputText') then
        X.fit(214, 12);
        dimText('Search'); imgui.SameLine(0, 6);
        if has('PushItemWidth') then imgui.PushItemWidth(px(150)); end
        pcall(imgui.InputText, '##sm_pupfilter', p.filter, 32);
        if has('PopItemWidth') then imgui.PopItemWidth(); end
    end
    X.fit(64);
    if button('Reload', 'pupreload' .. tostring(slot), 64, 0) then X.pupAsk(slot); end
    tooltip('Ask the server for this view again (after you gave the squad a new attachment).');
    gap(2);
    if data.parts == nil then dimText('Looking...'); return; end

    local needle = tostring(p.filter[1] or ''):lower():gsub('^%s+', ''):gsub('%s+$', '');
    local rows = X.pupKeptRows(data, p.el or 0, needle, function (part) return X.pupName(part.id, part); end);
    if #rows == 0 then
        dimText(needle ~= '' and ('No attachment here has "' .. tostring(p.filter[1]) .. '" in its name.') or 'No attachment of this element in this world.');
        return;
    end
    local open, began = beginChild('##sm_puplist' .. tostring(slot), 0, math.min(#rows, 9) * 24 + 8, true);
    if open then
        local full = contentWidth();
        local elX = math.floor(math.max(px(150), math.min(px(210), (full > 0 and full or px(500)) * 0.36)));
        local stX = elX + px(84);
        local first, last, step, gapY = X.visibleRows(#rows);
        if first > 1 then X.rowSpace(first - 1, step, gapY); end
        for k = first, last do
            local row = rows[k];
            local part = row.part;
            local hit = false;
            if has('Selectable') then
                hit = imgui.Selectable('##pupp' .. tostring(slot) .. '_' .. part.id, row.state == 'on') == true;
                -- (the tooltip belongs to the whole row: asked right after the row itself, before the texts drawn on it)
                if X.hovered() then tooltip(X.pupTip(part.id, part) .. '\n\n' .. X.pupWhy(data, row, who)); end
                imgui.SameLine(px(6), 0);
                colorText(row.state == 'on' and C.gold or ((row.state == 'fits') and (C.text or C.dim) or C.dim), fit(row.name, elX - px(14)));
                imgui.SameLine(elX, 0);
                tint(X.PUP_COLOR[part.el] or C.dim, string.format('%s %d', X.PUP_ELEMENTS[part.el] or '?', part.cost));
                imgui.SameLine(stX, 0);
                local text, color = X.pupStateText(data, row);
                colorText(C[color] or C.dim, fit(text, math.max(px(60), contentWidth() - px(8))));
            else
                hit = button(row.name, 'pupp' .. tostring(slot) .. '_' .. part.id, 0, 0, row.state == 'on' and 'on' or nil);
                if X.hovered() then tooltip(X.pupTip(part.id, part) .. '\n\n' .. X.pupWhy(data, row, who)); end
            end
            if hit then
                if row.state == 'on' then X.pupChange(slot, 'detach ' .. part.id);
                elseif row.state == 'fits' then X.pupChange(slot, 'attach ' .. part.id);
                else X.pupNote(slot, false, X.pupWhy(data, row, who)); end
            end
        end
        if last < #rows then X.rowSpace(#rows - last, step, gapY); end
    end
    endChild(began);
end

function X.pupView(slot, d)
    X.pup = X.pup or {};
    local p = X.pup;
    local data = p.data;
    if data ~= nil and data.slot ~= slot then data = nil; end
    local note = (p.note ~= nil and p.note.slot == slot and now() < p.note.untilAt) and p.note or nil;
    if data == nil or data.hdr == nil then
        -- asked when the view is opened for a mate, and again every ten seconds while no answer has come
        if p.askedSlot ~= slot or (note == nil and now() - (p.lastAsk or -1000) > X.PUP_RETRY) then X.pupAsk(slot); end
        if note then
            wrapped(note.text, C.warn);
        else
            dimText(now() - (p.lastAsk or -1000) < 6 and 'Asking the server...' or 'No answer from the server yet.');
        end
        X.fit(64, 10);
        if button('Reload', 'pupreload0' .. tostring(slot), 64, 0) then X.pupAsk(slot); end
        return;
    end

    -- read again now and then while it is shown: a new attachment traded to a mate, a new Role, a level gained
    if now() - (p.lastAsk or -1000) > X.PUP_REFRESH and #S.queue == 0 then X.pupAsk(slot); end

    local h = data.hdr;
    local who = h.name;
    if not h.on then
        colorText(C.warn, 'Automatons are switched off for your squad.');
        X.fit(84, 10);
        if button('Switch on', 'pupon' .. tostring(slot), 84, 0, 'go') then
            enqueue('/say !squad puppet on');
            X.pupAsk(slot, nil, 0.4);
        end
        tooltip('Your squad\'s Puppetmasters call their automatons again (!squad puppet on | off).');
        gap(2);
    end
    if note then
        wrapped(note.text, note.ok and C.good or C.warn);
        gap(2);
    end

    -- which setup: the preset of her role, a preset you chose, or her own
    X.pupLabel('Setup');
    -- (1.62) with stock1 there is no Role any more: the first entry is the default preset
    local items, labels = { 'role' }, { role = (X.stockSets() and 'Default (' or 'By role (') .. prettyName(h.rolePreset) .. ')', own = 'Her own setup' };
    for _, name in ipairs(data.presets or {}) do
        items[#items + 1] = name;
        labels[name] = prettyName(name);
    end
    local current = h.custom and 'own' or (h.chosen and h.preset or 'role');
    local pickSetup = combo('pupsetup' .. tostring(slot), current, items, 168, X.PUP_SETUP_HELP, nil, labels);
    if pickSetup then X.pupChange(slot, 'preset ' .. pickSetup); end
    if h.custom then
        X.fit(64, 10);
        if button('Reset', 'pupreset' .. tostring(slot), 64, 0) then X.pupChange(slot, 'reset'); end
        tooltip('Back to the preset of her role. Her own setup and her own maneuvers are dropped.');
    end
    if p.changing and now() - (p.lastAsk or -1000) < 8 then
        X.fit(90, 12);
        dimText('Sending...');
    end

    X.pupLabel('Frame');
    X.pupPartPick(slot, data, 'f', 'frame', who);
    X.pupLabel('Head');
    X.pupPartPick(slot, data, 'h', 'head', who);
    if h.held then
        dimText(string.format('%s is level %d: the other heads and frames are for level %d and up.', who, h.level, h.partLevel));
    end

    -- the capacity of the frame and head, per element: four bars a row
    X.group();
    tint(C.faint, 'Element capacity (used / the frame and head give)');
    local width = contentWidth();
    if width <= 0 then width = px(540); end
    local space = X.sv(6);
    local barW = math.max(px(60), math.floor((width - 3 * space) / 4));
    for e = 1, 8 do
        if e ~= 1 and e ~= 5 then imgui.SameLine(0, space); end
        X.pupBar(e, data.used[e] or 0, data.max[e] or 0, barW);
    end

    -- the twelve slots, two a row; a click takes an attachment off
    X.group();
    local count = X.pupCount(data);
    tint(C.faint, string.format('Attachments (%d/12)', count));
    if count > 0 then
        X.fit(96, 12);
        if button('Take all off', 'pupclear' .. tostring(slot), 96, 0) then X.pupChange(slot, 'detach all'); end
        tooltip('Every attachment off. This makes it her own setup; Reset or a preset fills it again.');
    end
    local column = math.floor(width / 2);
    for i = 1, 12 do
        if i % 2 == 0 then imgui.SameLine(column, 0); end
        local id = data.att[i];
        if X.pupCell(slot, i, id, id and data.parts and data.parts[id] or nil, column - 8) and id then
            X.pupChange(slot, 'detach ' .. id);
        end
    end

    -- the maneuvers she keeps up in a fight
    X.group();
    X.pupLabel('Maneuvers');
    local list = data.man and data.man.list or {};
    local changed = nil;
    for i = 1, 3 do
        if i > 1 then imgui.SameLine(0, space); end
        local pick = combo('pupman' .. tostring(slot) .. '_' .. i, tostring(list[i] or 0), X.PUP_PICK, 92, nil, nil, X.PUP_MAN_LABEL);
        if pick then changed = X.pupManChange(list, i, tonumber(pick)); end
    end
    if changed then X.pupChange(slot, changed); end
    if data.man and data.man.from ~= 'preset' then
        X.fit(112, 10);
        if button('Preset\'s', 'pupmanpreset' .. tostring(slot), 76, 0) then X.pupChange(slot, 'man preset'); end
        tooltip('Back to the maneuvers of the preset.');
    end
    wrapped('In a fight she keeps these up (the same element twice or three times makes its attachments stronger) and waits while the '
        .. 'automaton is close to overloading. With her job abilities switched off (Actions) she uses none.', C.faint);

    if has('Separator') then imgui.Separator(); end
    X.pupPicker(slot, data, who);

    gap(2);
    wrapped(h.free and 'Squad gear is set to All gear: every attachment of this world is your squad\'s.'
        or 'Attachments are given to the squad like gear: trade one to a squad mate (or !squad give). Every Puppetmaster of the squad '
            .. 'can attach it then; what your own character has unlocked counts too.', C.faint);
    wrapped((h.out and 'The automaton is put away and called again with a new setup, after the fight when she is fighting.'
        or (who .. ' is not called: the automaton comes out with her.'))
        .. (h.later and '' or ' Attachments from after this world\'s era are left out.'), C.faint);
end

-- ---------------------------------------------------------------- (1.55) the Food view of the profile window
-- The server's squad_meals.lua (the cap word "food1") answers "!squad food ui <slot> [change]" on squadfood: lines,
-- which never reach the chat log (text_in below). Asked only while this view is shown; item ids only (the names, the
-- stats in the tooltips come from the game):
--   slot|<n>   hdr|l3|pick|mode|gil|min level|level|auto|eating|left|last|lasts|on
--   k|<kind>|<id>.<price>.<1 = unlocked>,...   (levels 1-2; kind 'given' = foods you gave)
--   b|<id>.<count>,...  or b|-                  (level 3: the foods in the mate's bag; no b line = it cannot be read)
--   note|<ok or bad>|<words>   end
-- A change: pick <id> | auto | unlock <id> | mode <0-2>.
X.FOOD_RETRY, X.FOOD_REFRESH = 10, 30;   -- seconds: asked again without an answer; read again while the view is shown
X.FOOD_NOTE_SECS = 12;
X.FOOD_KIND_LABEL = { attack = 'Fighter food', tank = 'Tank food', ranged = 'Ranged food', mage = 'Mage food',
    healer = 'Healer food', given = 'Foods you gave' };
X.FOOD_MODE_LABEL = { ['0'] = 'This one, else whatever is there', ['1'] = 'Only this one', ['2'] = 'Eat nothing' };
X.FOOD_MODE_HELP = {
    ['0'] = 'It eats the food you chose while its bag has some, then whatever other food is in its bag.',
    ['1'] = 'It eats only the food you chose. When that runs out it eats nothing, and says so once.',
    ['2'] = 'It eats nothing at all, until you choose a food again.',
};
X.FOOD_ANY_LABEL = { ['0'] = 'Whatever is in its bag', ['2'] = 'Eat nothing' };

function X.foodNote(slot, ok, text)
    X.food = X.food or {};
    X.food.note = { ok = ok == true, text = tostring(text or ''), untilAt = now() + X.FOOD_NOTE_SECS, slot = slot };
end

-- ask the server: the view (change nil) or one change
function X.foodAsk(slot, change, delay)
    X.food = X.food or {};
    local f = X.food;
    if f.askedSlot ~= slot then f.note = nil; f.confirm = nil; end
    enqueue(string.format('/say !squad food ui %d%s', slot, change and (' ' .. change) or ''), delay or 0);
    f.askedSlot, f.lastAsk = slot, now() + (delay or 0);
    if change ~= nil then f.changing = true; end
end

function X.foodChange(slot, change)
    X.food = X.food or {};
    X.food.note, X.food.confirm = nil, nil;
    X.foodAsk(slot, change);
end

-- one squadfood: line (without the prefix)
function X.foodLine(text)
    X.food = X.food or {};
    local f = X.food;
    if text == 'end' then
        local data = f.incoming;
        f.incoming = nil;
        f.changing = false;
        if data == nil then return; end
        if data.note then X.foodNote(data.slot, data.note.ok, data.note.text); end
        if data.hdr == nil then return; end   -- (no such mate: only the note)
        data.at = now();
        f.data = data;
        return;
    end
    local key, rest = text:match('^(%a+)|(.*)$');
    if not key then return; end
    if key == 'slot' then
        f.incoming = { slot = tonumber(rest), kinds = {}, kindOrder = {} };
        return;
    end
    local data = f.incoming;
    if data == nil then return; end
    if key == 'hdr' then
        local n = {};
        for field in (rest .. '|'):gmatch('([^|]*)|') do n[#n + 1] = tonumber(field) or 0; end
        if #n >= 12 then
            data.hdr = { l3 = n[1] == 1, pick = n[2], mode = n[3], gil = n[4], minLevel = n[5], level = n[6], auto = n[7],
                eating = n[8], left = n[9], last = n[10], lasts = n[11], on = n[12] == 1 };
        end
    elseif key == 'k' then
        local kind, list = rest:match('^([%w_]+)|(.*)$');
        if kind then
            if data.kinds[kind] == nil then
                data.kinds[kind] = {};
                data.kindOrder[#data.kindOrder + 1] = kind;
            end
            for id, price, mine in list:gmatch('(%d+)%.(%d+)%.(%d)') do
                local rows = data.kinds[kind];
                rows[#rows + 1] = { id = tonumber(id), price = tonumber(price), unlocked = mine == '1' };
            end
        end
    elseif key == 'b' then
        data.bag = data.bag or {};
        for id, count in rest:gmatch('(%d+)%.(%d+)') do
            data.bag[#data.bag + 1] = { id = tonumber(id), count = tonumber(count) };
        end
    elseif key == 'note' then
        local ok, words = rest:match('^(%a+)|(.*)$');
        if ok then data.note = { ok = ok == 'ok', text = words }; end
    end
end

-- "2 h 30 min", "25 min", "under a minute"
function X.foodTime(secs)
    secs = math.max(0, math.floor(tonumber(secs) or 0));
    local h, m = math.floor(secs / 3600), math.floor((secs % 3600) / 60);
    if h > 0 then return m > 0 and string.format('%d h %d min', h, m) or string.format('%d h', h); end
    if m > 0 then return string.format('%d min', m); end
    return 'under a minute';
end

-- one food row in a list: the whole row is clicked; right = the text at the end of the row (price, count)
function X.foodRow(slot, id, right, selected, tipText, label)
    local name = label or itemDisplayName(id, 'Item ' .. tostring(id));
    local hit;
    if has('Selectable') then
        hit = imgui.Selectable('##sf' .. tostring(slot) .. '_' .. tostring(id), selected) == true;
        imgui.SameLine(px(6), 0);
        local full = contentWidth();
        local rightX = math.max(px(150), (full > 0 and full or px(360)) - px(110));
        colorText(selected and C.gold or (C.text or C.dim), fit(name .. (selected and '  (chosen)' or ''), rightX - px(14)));
        imgui.SameLine(rightX, 0);
        dimText(right or '');
    else
        hit = button(name .. (right and right ~= '' and ('  ' .. right) or ''), 'sf' .. tostring(slot) .. '_' .. tostring(id), 0, 0, selected and 'on' or nil);
    end
    if X.hovered() then
        local stats = id ~= 0 and itemStatsText(id, name) or nil;
        tooltip((stats and (stats .. '\n\n') or '') .. (tipText or ''));
    end
    return hit;
end

-- (1.80) The Skills view (server cap3 skills1). "!squad sheet <slot> skills" is answered on squadskills: lines, which never
-- reach the chat log (text_in below):
--   <slot>|<called 1/0>|<main level>|<sub level>|<c, d or m>|<skill id>.<value>.<cap>,...    one line per group
--   <slot>|end
-- c = weapons and ranged, d = Guard, Evasion, Shield, Parrying, m = magic and instruments. The cap is the job's at its
-- level (the main job's, else the support job's); the value is the mate's own while it is out (gear included). While it
-- is away only the caps are shown: a Classic mate gets them when called, a New mate (a character) has skills of its own
-- that rise as it fights, read once it is out. Asked when the view is shown, and again now and then while it is out.
X.SKILL_NAMES = { [1] = 'Hand-to-Hand', [2] = 'Dagger', [3] = 'Sword', [4] = 'Great Sword', [5] = 'Axe', [6] = 'Great Axe',
    [7] = 'Scythe', [8] = 'Polearm', [9] = 'Katana', [10] = 'Great Katana', [11] = 'Club', [12] = 'Staff', [25] = 'Archery',
    [26] = 'Marksmanship', [27] = 'Throwing', [28] = 'Guard', [29] = 'Evasion', [30] = 'Shield', [31] = 'Parrying',
    [32] = 'Divine Magic', [33] = 'Healing Magic', [34] = 'Enhancing Magic', [35] = 'Enfeebling Magic', [36] = 'Elemental Magic',
    [37] = 'Dark Magic', [38] = 'Summoning Magic', [39] = 'Ninjutsu', [40] = 'Singing', [41] = 'String Instrument',
    [42] = 'Wind Instrument', [43] = 'Blue Magic', [44] = 'Geomancy', [45] = 'Handbell' };
X.SKILL_GROUPS = { { 'c', 'Combat skills' }, { 'd', 'Defense' }, { 'm', 'Magic skills' } };
X.SKILLS_RETRY, X.SKILLS_REFRESH = 10, 20;   -- seconds: asked again without an answer; read again while the mate is out

-- (2026-12-14, wildthing's review) what the panel says about a mate: out or away, and its jobs and levels. The view asks
-- again when this changes (a call, a dismiss, a job change, a level up), not over and over while the server and the
-- panel disagree (a mate the panel calls out that the server can't find in your zone)
function X.skillsMateKey(slot)
    for _, m in ipairs(S.mates or {}) do
        if m.slot == slot then
            return string.format('%s|%s%s|%s%s', m.out and 1 or 0, tostring(m.main), tostring(m.mainLevel), tostring(m.sub), tostring(m.subLevel)), m.out == true;
        end
    end
    return '?', false;
end

function X.skillsAsk(slot)
    X.skills = X.skills or {};
    local k = X.skills;
    enqueue(string.format('/say !squad sheet %d skills', slot), 0);
    k.askedSlot, k.lastAsk = slot, now();
    k.askedKey = k.askedKey or {};
    k.askedKey[slot] = X.skillsMateKey(slot);
end

-- one squadskills: line (without the prefix)
function X.skillsLine(text)
    X.skills = X.skills or {};
    local k = X.skills;
    local f = {};
    for part in (text .. '|'):gmatch('([^|]*)|') do f[#f + 1] = part; end
    local slot = tonumber(f[1]);
    if slot == nil then return; end
    -- kept per slot: the answers for another mate (asked by another window, or another copy of this menu) must not
    -- replace the one shown
    k.incoming, k.bySlot = k.incoming or {}, k.bySlot or {};
    if f[2] == 'end' then
        local data = k.incoming[slot];
        k.incoming[slot] = nil;
        if data ~= nil then
            data.at = now();
            k.bySlot[slot] = data;
        end
        return;
    end
    local inc = k.incoming[slot];
    if inc == nil then
        inc = { slot = slot, groups = {} };
        k.incoming[slot] = inc;
    end
    inc.called = f[2] == '1';
    inc.main, inc.sub = tonumber(f[3]) or 0, tonumber(f[4]) or 0;
    -- (2026-12-14, wildthing's review) a long group comes over several lines (the game cuts a chat line at 150
    -- bytes): each line adds its skills to the group
    local g = f[5] or '?';
    local rows = inc.groups[g] or {};
    for id, value, cap in (f[6] or ''):gmatch('(%d+)%.(%d+)%.(%d+)') do
        rows[#rows + 1] = { tonumber(id), tonumber(value), tonumber(cap) };
    end
    inc.groups[g] = rows;
end

function X.skillsView(slot, d)
    X.skills = X.skills or {};
    local k = X.skills;
    local data = k.bySlot and k.bySlot[slot] or nil;
    local key, out = X.skillsMateKey(slot);
    if data == nil then
        if k.askedSlot ~= slot or now() - (k.lastAsk or -1000) > X.SKILLS_RETRY then X.skillsAsk(slot); end
        dimText(now() - (k.lastAsk or -1000) < 6 and 'Asking the server...' or 'No answer from the server yet.');
        X.fit(64, 10);
        if button('Reload', 'skreload0' .. tostring(slot), 64, 0) then X.skillsAsk(slot); end
        return;
    end

    -- read again: the mate was called or dismissed, changed jobs or levelled since it was asked about (away too: its
    -- caps follow its jobs and levels), or now and then while it is out (gear changes the values). (wildthing's review:
    -- a mate the panel says is out but the server can't find was asked about every few seconds; it now waits the 20.)
    local changed = (k.askedKey or {})[slot] ~= key;
    if #S.queue == 0 and now() - (k.lastAsk or -1000) > 3
        and (changed or (out and now() - (k.lastAsk or -1000) > X.SKILLS_REFRESH)) then
        X.skillsAsk(slot);
    end

    local who = (d and d.hdr and d.hdr.name) or 'This mate';
    if data.called then
        wrapped('Read from ' .. who .. ' while out: gear and bonuses included. The cap is the one of its job at its level.', C.faint);
    else
        wrapped(who .. ' is away. Only job skill caps are shown. Call this mate to see current skills, including gear bonuses.', C.faint);
    end
    if button('Reload', 'skreload' .. tostring(slot), 64, 0) then X.skillsAsk(slot); end   -- (wildthing's review)
    gap(2);

    local width = contentWidth();
    local full = width > 0 and width or px(440);
    local valueEnd = px(250);
    local barX = valueEnd + px(14);
    local barW = math.max(px(60), full - barX - px(70));
    local any = false;
    for _, g in ipairs(X.SKILL_GROUPS) do
        local rows = data.groups[g[1]];
        if rows and #rows > 0 then
            any = true;
            if has('Separator') then imgui.Separator(); end
            colorText(C.gold, g[2]);
            for _, r in ipairs(rows) do
                local id, value, cap = r[1], r[2], r[3];
                local name = X.SKILL_NAMES[id] or ('Skill ' .. tostring(id));
                tint(C.text, name);
                if not data.called then value = -1; end   -- (away: its own skill is not known)
                local v = value < 0 and ('cap ' .. tostring(cap)) or (cap > 0 and string.format('%d / %d', value, cap) or tostring(value));
                imgui.SameLine(math.max(px(150), valueEnd - X.textW(v)), 0);
                local capped = cap > 0 and value >= cap;
                tint(capped and C.good or C.text, v);
                if X.hovered() then
                    local why;
                    if value < 0 then
                        why = string.format('%s: the cap of its job at this level is %d. Call it to read its own skill.', name, cap);
                    elseif cap == 0 then
                        why = name .. ': its jobs have no cap for this skill at their levels; gear or a bonus gives it ' .. value .. '.';
                    elseif value > cap then
                        why = string.format('%s %d: %d above the cap of %d (gear or a bonus).', name, value, value - cap, cap);
                    elseif value == cap then
                        why = string.format('%s %d: at the cap of its job at this level.', name, value);
                    else
                        why = string.format('%s %d: %d below the cap of %d.', name, value, cap - value, cap);
                    end
                    tooltip(why);
                end
                if cap > 0 and value >= 0 and has('ProgressBar') then
                    imgui.SameLine(barX, 0);
                    local token = U.push(imgui, { { 'ImGuiCol_PlotHistogram', capped and C.good or C.gold } });
                    local ok, err = pcall(imgui.ProgressBar, math.min(1, value / cap), { barW, px(6) }, '');
                    U.pop(imgui, token);
                    if not ok then error(err, 0); end
                end
            end
            gap(2);
        end
    end
    if not any then
        dimText('No skills at this job and level.');
    end
end

function X.foodView(slot, d)
    X.food = X.food or {};
    local f = X.food;
    local data = f.data;
    if data ~= nil and data.slot ~= slot then data = nil; end
    local note = (f.note ~= nil and f.note.slot == slot and now() < f.note.untilAt) and f.note or nil;
    if data == nil or data.hdr == nil then
        if f.askedSlot ~= slot or (note == nil and now() - (f.lastAsk or -1000) > X.FOOD_RETRY) then X.foodAsk(slot); end
        if note then
            wrapped(note.text, C.warn);
        else
            dimText(now() - (f.lastAsk or -1000) < 6 and 'Asking the server...' or 'No answer from the server yet.');
        end
        X.fit(64, 10);
        if button('Reload', 'sfreload0' .. tostring(slot), 64, 0) then X.foodAsk(slot); end
        return;
    end

    -- read again now and then while it is shown: a meal eaten, food put in its bag
    if now() - (f.lastAsk or -1000) > X.FOOD_REFRESH and #S.queue == 0 then X.foodAsk(slot); end

    local h = data.hdr;
    local who = (d and d.hdr and d.hdr.name) or 'This mate';
    if not h.on then
        colorText(C.warn, 'Squad food is switched off on this server.');
        return;
    end
    if note then
        wrapped(note.text, note.ok and C.good or C.warn);
        gap(2);
    end
    if f.changing and now() - (f.lastAsk or -1000) < 8 then
        dimText('Sending...');
    end

    -- what it eats now, and what it ate last (every level)
    if h.eating ~= 0 and h.left > 0 then
        colorText(C.gold, 'Eating now');
        imgui.SameLine(0, 8);
        colorText(C.text, string.format('%s, %s left', itemDisplayName(h.eating, 'Item ' .. h.eating), X.foodTime(h.left)));
    elseif h.left >= 0 then
        colorText(C.gold, 'Eating now');
        imgui.SameLine(0, 8);
        dimText(h.level < h.minLevel and string.format('nothing (mates eat from level %d)', h.minLevel) or 'nothing (it eats when the next fight starts)');
    end
    if h.last ~= 0 then
        colorText(C.gold, 'Ate last');
        imgui.SameLine(0, 8);
        colorText(C.text, itemDisplayName(h.last, 'Item ' .. h.last) .. (h.lasts > 0 and ('  (one lasts ' .. X.foodTime(h.lasts) .. ')') or ''));
    end
    if h.level < h.minLevel then
        dimText(string.format('%s eats from level %d (now %d).', who, h.minLevel, h.level));
    end
    gap(2);
    if has('Separator') then imgui.Separator(); end
    gap(2);

    if h.l3 then
        X.foodBagView(slot, data, h, who);
    else
        X.foodListView(slot, data, h, who);
    end
    gap(2);
    X.fit(64, 10);
    if button('Reload', 'sfreload' .. tostring(slot), 64, 0) then X.foodAsk(slot); end
    tooltip('Ask the server again (after a meal, or after you gave the squad a food).');
end

-- levels 1-2: as it comes, the unlocked foods, the locked ones with their price and Unlock
function X.foodListView(slot, data, h, who)
    colorText(C.gold, 'Eats');
    imgui.SameLine(0, 8);
    if h.pick ~= 0 then
        colorText(C.text, itemDisplayName(h.pick, 'Item ' .. h.pick));
        X.fit(96, 10);
        if button('As it comes', 'sfauto' .. tostring(slot), 96, 0) then X.foodChange(slot, 'auto'); end
        tooltip(who .. ' picks its own food again, by job and level.');
    else
        colorText(C.text, 'as it comes' .. (h.auto ~= 0 and (' (' .. itemDisplayName(h.auto, 'Item ' .. h.auto) .. ' now)') or ''));
    end
    dimText('Your gil: ' .. commas(h.gil) .. '. A food is unlocked once for your squad, then it is free for every mate.');
    gap(2);

    local rows = 0;
    for _, kind in ipairs(data.kindOrder) do rows = rows + 1 + #data.kinds[kind]; end
    local open, began = beginChild('##sm_foodlist' .. tostring(slot), 0, math.min(rows, 14) * 24 + 8, true);
    if open then
        for _, kind in ipairs(data.kindOrder) do
            local list = data.kinds[kind];
            if #list > 0 then
                heading(X.FOOD_KIND_LABEL[kind] or prettyName(kind));
                for _, row in ipairs(list) do
                    local right = row.unlocked and 'unlocked' or (commas(row.price) .. ' gil');
                    local tip = row.unlocked and ('Click: ' .. who .. ' eats this from the next fight.')
                        or ('Click to unlock it for ' .. commas(row.price) .. ' gil (asked first).');
                    if X.foodRow(slot, row.id, right, h.pick == row.id, tip) then
                        if row.unlocked then
                            if h.pick ~= row.id then X.foodChange(slot, 'pick ' .. row.id); end
                        else
                            X.food.confirm = { slot = slot, id = row.id, price = row.price };
                        end
                    end
                end
            end
        end
    end
    endChild(began);

    -- (1.68, 2026-12-10, Discord Jaymz "Squad food limit") forget a food you gave, to make room (cap3 foodforget); asked first
    local given = data.kinds.given or {};
    if #given > 0 and X.caps and X.caps.foodforget then
        local ids, labels = {}, {};
        for _, row in ipairs(given) do
            ids[#ids + 1] = tostring(row.id);
            labels[tostring(row.id)] = itemDisplayName(row.id, 'Item ' .. row.id);
        end
        local f = X.food.forget;
        if f == nil or f.slot ~= slot then f = { slot = slot, id = ids[1] }; X.food.forget = f; end
        dimText('Forget one you gave:');
        imgui.SameLine(0, 6);
        local pick = combo('sfforget' .. tostring(slot), f.id, ids, 170, nil, nil, labels);
        if pick then f.id = pick; f.ask = false; end
        imgui.SameLine(0, 6);
        if not f.ask then
            if button('Forget', 'sfforgetgo' .. tostring(slot), 72, 0) then f.ask = true; end
            tooltip('Your squad forgets this food: its place is free for another. Nothing is given back, and a mate told to eat it picks its own food again.');
        else
            if button('Yes, forget', 'sfforgetyes' .. tostring(slot), 96, 0, 'go') then
                X.foodChange(slot, 'forget ' .. f.id);
                X.food.forget = nil;
            end
            imgui.SameLine(0, 6);
            if button('Cancel', 'sfforgetno' .. tostring(slot), 64, 0) then f.ask = false; end
        end
    end

    -- the gil is spent only after a second click
    local c = X.food.confirm;
    if c and c.slot == slot then
        local name = itemDisplayName(c.id, 'Item ' .. c.id);
        if h.gil < c.price then
            colorText(C.warn, string.format('%s costs %s gil to unlock; you have %s.', name, commas(c.price), commas(h.gil)));
            X.fit(64, 10);
            if button('OK', 'sfnogil' .. tostring(slot), 64, 0) then X.food.confirm = nil; end
        else
            colorText(C.text, string.format('Unlock %s for %s gil?', name, commas(c.price)));
            X.fit(72, 10);
            if button('Unlock', 'sfunlock' .. tostring(slot), 72, 0, 'go') then X.foodChange(slot, 'unlock ' .. c.id); end
            tooltip('Pays the gil and unlocks it for your whole squad; ' .. who .. ' eats it from the next fight.');
            X.fit(64, 6);
            if button('Cancel', 'sfcancel' .. tostring(slot), 64, 0) then X.food.confirm = nil; end
        end
    end
end

-- level 3 (squad bags): the foods in the mate's own bag, with counts, and how it keeps to the chosen one
function X.foodBagView(slot, data, h, who)
    local inBag = {};
    for _, row in ipairs(data.bag or {}) do inBag[row.id] = row.count; end

    colorText(C.gold, 'Eats');
    imgui.SameLine(0, 8);
    if h.mode == 2 then
        colorText(C.warn, 'nothing');
    elseif h.pick ~= 0 then
        colorText(C.text, itemDisplayName(h.pick, 'Item ' .. h.pick) .. (inBag[h.pick] and '' or '  (none left in its bag)'));
    else
        colorText(C.text, 'whatever food is in its bag');
    end

    -- the mode: with a chosen food all three; without one, "whatever is there" or nothing
    local current = tostring(h.mode);
    if h.pick ~= 0 then
        X.fit(250, 10);
        local pick = combo('sfmode' .. tostring(slot), current, { '0', '1', '2' }, 236, X.FOOD_MODE_HELP, nil, X.FOOD_MODE_LABEL);
        if pick and pick ~= current then X.foodChange(slot, 'mode ' .. pick); end
    else
        if current == '1' then current = '0'; end
        X.fit(200, 10);
        local pick = combo('sfmodeany' .. tostring(slot), current, { '0', '2' }, 186, X.FOOD_MODE_HELP, nil, X.FOOD_ANY_LABEL);
        if pick and pick ~= current then X.foodChange(slot, 'mode ' .. pick); end
    end
    dimText('Every meal is one food out of ' .. who .. '\'s bag. Nothing is free in this world.');
    gap(2);

    if data.bag == nil then
        colorText(C.warn, who .. '\'s bag cannot be read right now.');
        return;
    end

    local open, began = beginChild('##sm_foodbag' .. tostring(slot), 0, math.min(#data.bag + 1, 12) * 24 + 8, true);
    if open then
        if X.foodRow(slot, 0, '', h.pick == 0 and h.mode ~= 2, 'Click: ' .. who .. ' eats whatever food is in its bag.', 'Whatever is in its bag') then
            if h.pick ~= 0 or h.mode ~= 0 then X.foodChange(slot, 'auto'); end
        end
        for _, row in ipairs(data.bag) do
            if X.foodRow(slot, row.id, 'x ' .. tostring(row.count), h.pick == row.id and h.mode ~= 2, 'Click: ' .. who .. ' eats this from the next fight.') then
                if h.pick ~= row.id or h.mode == 2 then X.foodChange(slot, 'pick ' .. row.id); end
            end
        end
    end
    endChild(began);
    if #data.bag == 0 then
        dimText('No food in ' .. who .. '\'s bag. Trade it food, or put some in with its Bag button.');
    end
end

-- ---------------------------------------------------------------- (1.55) the Rewards view of the profile window
-- Level 3 (squad bags) only: the server's squad_rewards.lua (the cap word "reward1") answers
-- "!squad reward ui <slot> [buy <id>]" on squadreward: lines, which never reach the chat log (text_in below):
--   slot|<n>   hdr|<1 = level 3>|<gil>|<bag used>|<bag capacity>|<rewards still behind a quest>
--   r|<id>.<price>.<1 = in its bag>.<1 = it can wear it now>,...   q|<id>~<quest title>^...
--   note|<ok or bad>|<words>   end
-- Asked when the view is opened, after a buy and with Reload (not every few seconds: the list can be long).
X.REWARD_RETRY = 10;

function X.rewardAsk(slot, change)
    X.reward = X.reward or {};
    local r = X.reward;
    if r.askedSlot ~= slot then r.note = nil; r.confirm = nil; r.data = nil; end
    enqueue(string.format('/say !squad reward ui %d%s', slot, change and (' ' .. change) or ''), 0);
    r.askedSlot, r.lastAsk = slot, now();
    if change ~= nil then r.changing = true; end
end

-- one squadreward: line (without the prefix)
function X.rewardLine(text)
    X.reward = X.reward or {};
    local r = X.reward;
    if text == 'end' then
        local data = r.incoming;
        r.incoming = nil;
        r.changing = false;
        if data == nil then return; end
        if data.note then
            r.note = { ok = data.note.ok, text = data.note.text, untilAt = now() + X.FOOD_NOTE_SECS, slot = data.slot };
        end
        if data.hdr == nil then return; end
        data.at = now();
        r.data = data;
        return;
    end
    local key, rest = text:match('^(%a+)|(.*)$');
    if not key then return; end
    if key == 'slot' then
        r.incoming = { slot = tonumber(rest), rows = {}, quest = {} };
        return;
    end
    local data = r.incoming;
    if data == nil then return; end
    if key == 'hdr' then
        local n = {};
        for field in (rest .. '|'):gmatch('([^|]*)|') do n[#n + 1] = tonumber(field) or 0; end
        if #n >= 5 then
            data.hdr = { l3 = n[1] == 1, gil = n[2], used = n[3], capacity = n[4], locked = n[5] };
        end
    elseif key == 'r' then
        -- (1.57) a fifth number, the item's equipment slots as bits, for the part filter (an older server sends four)
        for id, price, inBag, fits, slotBits in rest:gmatch('(%d+)%.(%d+)%.(%d)%.(%d)%.?(%d*)') do
            data.rows[#data.rows + 1] = { id = tonumber(id), price = tonumber(price), inBag = inBag == '1', fits = fits == '1',
                slot = tonumber(slotBits) or 0, order = #data.rows + 1 };
        end
    elseif key == 'q' then
        for id, title in (rest .. '^'):gmatch('(%d+)~([^%^]*)%^') do data.quest[tonumber(id)] = title; end
    elseif key == 'note' then
        local ok, words = rest:match('^(%a+)|(.*)$');
        if ok then data.note = { ok = ok == 'ok', text = words }; end
    end
end

-- (1.57, the owner: icons, and the list sorted out by part: weapons, feet ...) the parts of the filter, in the order of
-- the equipment window; `bits` = item_equipment.slot bits (1 main, 2 sub, 4 ranged, 8 ammo, 16 head, 32 body, 64 hands,
-- 128 legs, 256 feet, 512 neck, 1024 waist, 2048/4096 ears, 8192/16384 rings, 32768 back)
X.REWARD_PARTS = {
    { key = 'all',     label = 'All parts' },
    { key = 'weapon',  label = 'Weapons',   bits = 1 + 4 },
    { key = 'sub',     label = 'Shields and grips', bits = 2 },
    { key = 'ammo',    label = 'Ammo',      bits = 8 },
    { key = 'head',    label = 'Head',      bits = 16 },
    { key = 'body',    label = 'Body',      bits = 32 },
    { key = 'hands',   label = 'Hands',     bits = 64 },
    { key = 'legs',    label = 'Legs',      bits = 128 },
    { key = 'feet',    label = 'Feet',      bits = 256 },
    { key = 'neck',    label = 'Neck',      bits = 512 },
    { key = 'waist',   label = 'Waist',     bits = 1024 },
    { key = 'ears',    label = 'Earrings',  bits = 2048 + 4096 },
    { key = 'rings',   label = 'Rings',     bits = 8192 + 16384 },
    { key = 'back',    label = 'Back',      bits = 32768 },
};
X.REWARD_SORTS = { 'job', 'part', 'level', 'name' };
X.REWARD_SORT_LABEL = { job = 'Its job first', part = 'By part', level = 'Level', name = 'Name' };
X.REWARD_SORT_HELP = {
    job = 'What this mate can wear now first, then the highest level (as before)',
    part = 'Weapons, then head, body, hands, legs, feet and the rest, as in the equipment window',
    level = 'Highest level first',
    name = 'A to Z',
};

-- the part a row belongs to: the first part of X.REWARD_PARTS whose bits it has. A one-handed weapon (main + sub) is a
-- weapon, not a shield; a shield or grip is sub only.
function X.rewardPart(bits)
    bits = math.floor(tonumber(bits) or 0);
    -- (plain arithmetic, no bit library: the menu simulation runs on plain Lua too)
    local function shares(a, b)
        local v = 1;
        while v <= a and v <= b do
            if math.floor(a / v) % 2 == 1 and math.floor(b / v) % 2 == 1 then return true; end
            v = v * 2;
        end
        return false;
    end
    for i, part in ipairs(X.REWARD_PARTS) do
        if part.bits and shares(bits, part.bits) then return part.key, i; end
    end
    return nil, #X.REWARD_PARTS + 1;
end

-- the rows to show: those of the chosen part, in the chosen order (the server sends them in "its job first" order)
function X.rewardRows(data, partKey, sortKey)
    local rows = {};
    for _, row in ipairs(data.rows) do
        if row.part == nil then row.part, row.partOrder = X.rewardPart(row.slot); end
        if partKey == 'all' or row.part == partKey then rows[#rows + 1] = row; end
    end
    if sortKey ~= 'job' then
        for _, row in ipairs(rows) do
            if row.name == nil then row.name = itemDisplayName(row.id, 'Item ' .. tostring(row.id)); end
            -- (the price is the item's level x 500 gil, squad_rewards.lua R.price)
            if row.level == nil then row.level = math.floor((row.price or 0) / 500); end
        end
        table.sort(rows, function (a, b)
            if sortKey == 'part' and a.partOrder ~= b.partOrder then return a.partOrder < b.partOrder; end
            if sortKey == 'name' and a.name ~= b.name then return a.name < b.name; end
            if sortKey ~= 'name' and a.level ~= b.level then return a.level > b.level; end
            return a.order < b.order;
        end);
    end
    return rows;
end

-- one reward row, `width` pixels wide, as one clickable strip: the item's icon, its name, the price (or "in its bag") at
-- the right. Returns true when clicked. A row the mate cannot wear now is drawn dim.
function X.rewardRow(slot, row, right, tipText, width)
    local name = row.name or itemDisplayName(row.id, 'Item ' .. tostring(row.id));
    local pos = screenPos();
    if not (pos and has('SetCursorScreenPos') and has('Dummy')) then
        return X.foodRow('r' .. tostring(slot), row.id, right, false, tipText);
    end
    local rowH = math.max(ICON, px(20));
    local token = U.push(imgui, { { 'ImGuiCol_Button', { 0, 0, 0, 0 } }, { 'ImGuiCol_ButtonHovered', C.hover }, { 'ImGuiCol_ButtonActive', C.rowFill } },
                         { { 'ImGuiStyleVar_FrameBorderSize', 0 } });
    local ok, hit = pcall(imgui.Button, '##srw' .. tostring(slot) .. '_' .. tostring(row.id), { width, rowH });
    U.pop(imgui, token);
    if not ok then error(hit, 0); end
    if X.hovered() then
        local stats = itemStatsText(row.id, name);
        tooltip((stats and (stats .. '\n\n') or '') .. (tipText or ''));
    end
    local iconY = pos[2] + math.floor((rowH - ICON) / 2);
    seek(pos[1], iconY);
    local icon = itemIcon(row.id);
    local drew = false;
    if icon ~= nil and imgui.Image ~= nil then drew = pcall(imgui.Image, icon.ptr, { ICON, ICON }); end
    if not drew then fillRect(windowDraw(), pos[1] + 2, iconY + 2, ICON - 4, ICON - 4, { 1, 1, 1, 0.05 }, 4); end
    local textY = pos[2] + math.max(0, math.floor((rowH - px(13)) / 2));
    local rightW = px(96);
    seek(pos[1] + ICON + 6, textY);
    tint(row.fits and (C.text or C.dim) or C.dim, fit(name, width - ICON - 6 - rightW - 6));
    seek(pos[1] + width - rightW, textY);
    tint(row.inBag and C.good or C.dim, fit(right or '', rightW));
    seek(pos[1], pos[2]);
    imgui.Dummy({ width, rowH });
    return hit == true;
end

function X.rewardView(slot, d)
    X.reward = X.reward or {};
    local r = X.reward;
    local data = r.data;
    if data ~= nil and data.slot ~= slot then data = nil; end
    local note = (r.note ~= nil and r.note.slot == slot and now() < r.note.untilAt) and r.note or nil;
    local who = (d and d.hdr and d.hdr.name) or 'This mate';
    if data == nil or data.hdr == nil then
        if r.askedSlot ~= slot or (note == nil and now() - (r.lastAsk or -1000) > X.REWARD_RETRY) then X.rewardAsk(slot); end
        if note then
            wrapped(note.text, C.warn);
        else
            dimText(now() - (r.lastAsk or -1000) < 6 and 'Asking the server...' or 'No answer from the server yet.');
        end
        X.fit(64, 10);
        if button('Reload', 'srreload0' .. tostring(slot), 64, 0) then X.rewardAsk(slot); end
        return;
    end

    local h = data.hdr;
    if not h.l3 then
        colorText(C.warn, note and note.text or 'Rewards are not bought in this world.');
        return;
    end
    if note then
        wrapped(note.text, note.ok and C.good or C.warn);
        gap(2);
    end
    if r.changing and now() - (r.lastAsk or -1000) < 8 then dimText('Sending...'); end

    wrapped('One-time quest rewards (artifact armour and weapons, and other Rare or Ex gear a quest gives) for the quests '
        .. 'you have completed. A copy goes into ' .. who .. '\'s bag and costs the item\'s level x 500 gil. Not for '
        .. 'monster drops: those are won again.', C.faint);
    dimText(string.format('Your gil: %s.   %s\'s bag: %d of %d.', commas(h.gil), who, h.used, h.capacity));
    gap(2);

    if #data.rows == 0 then
        dimText('Nothing to buy yet: rewards come with the quests you complete.');
    else
        -- (1.57) Part: only the parts that have a row, each with its count. Sort: as the server sends them, or another way.
        r.part, r.sort = r.part or 'all', r.sort or 'job';
        local count = {};
        for _, row in ipairs(data.rows) do
            if row.part == nil then row.part, row.partOrder = X.rewardPart(row.slot); end
            count[row.part or '?'] = (count[row.part or '?'] or 0) + 1;
        end
        local parts, labels = {}, {};
        for _, part in ipairs(X.REWARD_PARTS) do
            local n = part.key == 'all' and #data.rows or (count[part.key] or 0);
            if n > 0 or part.key == r.part then
                parts[#parts + 1] = part.key;
                labels[part.key] = string.format('%s (%d)', part.label, n);
            end
        end
        dimText('Part');
        imgui.SameLine(0, px(6));
        local pickPart = combo('srpart' .. tostring(slot), r.part, parts, 150, nil, nil, labels);
        if pickPart then r.part = pickPart; end
        imgui.SameLine(0, px(14));
        dimText('Sort');
        imgui.SameLine(0, px(6));
        local pickSort = combo('srsort' .. tostring(slot), r.sort, X.REWARD_SORTS, 120, X.REWARD_SORT_HELP, nil, X.REWARD_SORT_LABEL);
        if pickSort then r.sort = pickSort; end

        local rows = X.rewardRows(data, r.part, r.sort);
        local rowH = math.max(ICON, px(20));
        local open, began = beginChild('##sm_rewards' .. tostring(slot), 0, math.min(math.max(#rows, 1), 12) * (rowH + 4) + 8, true);
        if open then
            if #rows == 0 then dimText('No reward of this part yet.'); end
            local width = math.max(px(200), contentWidth());
            local worn, lastPart = false, nil;
            for _, row in ipairs(rows) do
                -- "Its job first": the mate's own job's pieces first, a line before the rest. "By part": a line per part.
                if r.sort == 'job' and not row.fits and not worn then
                    worn = true;
                    heading('Not for its job and level now');
                elseif r.sort == 'part' and r.part == 'all' and row.part ~= lastPart then
                    lastPart = row.part;
                    local label = 'Other';
                    for _, part in ipairs(X.REWARD_PARTS) do if part.key == row.part then label = part.label; end end
                    heading(label);
                end
                local right = row.inBag and 'in its bag' or (commas(row.price) .. ' gil');
                local tip = 'From: ' .. tostring(data.quest[row.id] or 'a quest you completed') .. '.\n'
                    .. (row.inBag and (who .. ' has one in its bag.') or ('Click to buy it for ' .. commas(row.price) .. ' gil (asked first).'))
                    .. (row.fits and '' or ('\n' .. who .. ' cannot wear it as its job and level now.'));
                if X.rewardRow(slot, row, right, tip, width) and not row.inBag then
                    r.confirm = { slot = slot, id = row.id, price = row.price };
                end
            end
        end
        endChild(began);
    end
    if h.locked > 0 then
        dimText(string.format('%d more come with other quests.', h.locked));
    end

    -- the gil is spent only after a second click
    local c = r.confirm;
    if c and c.slot == slot then
        local name = itemDisplayName(c.id, 'Item ' .. c.id);
        if h.gil < c.price then
            colorText(C.warn, string.format('%s costs %s gil; you have %s.', name, commas(c.price), commas(h.gil)));
            X.fit(64, 10);
            if button('OK', 'srnogil' .. tostring(slot), 64, 0) then r.confirm = nil; end
        else
            colorText(C.text, string.format('Buy %s for %s gil into %s\'s bag?', name, commas(c.price), who));
            X.fit(72, 10);
            if button('Buy', 'srbuy' .. tostring(slot), 72, 0, 'go') then
                r.note, r.confirm = nil, nil;
                X.rewardAsk(slot, 'buy ' .. c.id);
            end
            tooltip('Pays the gil; the copy goes straight into ' .. who .. '\'s bag.');
            X.fit(64, 6);
            if button('Cancel', 'srcancel' .. tostring(slot), 64, 0) then r.confirm = nil; end
        end
    end
    gap(2);
    X.fit(64, 10);
    if button('Reload', 'srreload' .. tostring(slot), 64, 0) then X.rewardAsk(slot); end
    tooltip('Ask the server again (after you completed a quest).');
end

local function renderSheet()
    if not imgui or not S.sheetOpen[1] then return; end
    if S.sheetFresh then
        -- Opened from the menu, the sheet used to appear wherever ImGui felt like it - often behind the menu,
        -- which looks like the button did nothing. Open it centred and focused.
        S.sheetFresh = false;
        if has('SetNextWindowPos') and has('GetMainViewport') then
            local ok, center = pcall(function() return imgui.GetMainViewport():GetCenter(); end);
            if ok and center then
                imgui.SetNextWindowPos({ center.x, center.y }, G('ImGuiCond_Appearing') or 8, { 0.5, 0.5 });
            end
        end
        if has('SetNextWindowFocus') then imgui.SetNextWindowFocus(); end
    end
    local d = X.sheetShown();
    -- (1.28) one fixed title, in the theme's title colours like the menu and the Gambits window; who the window is
    -- about is its first row (until 1.27 the title, a coloured band and the Mate list all said the name)
    local title = 'Profile###sm_sheet';
    if has('SetNextWindowSize') and G('ImGuiCond_FirstUseEver') then
        imgui.SetNextWindowSize({ px(580), px(660) }, G('ImGuiCond_FirstUseEver'));
    end
    if has('SetNextWindowSizeConstraints') then
        X.sizeLimits(px(540), px(420), px(800), px(900));
    end
    local colors = X.windowColors('sheet', function ()
        return { { 'ImGuiCol_WindowBg', C.panel }, { 'ImGuiCol_Border', C.line }, { 'ImGuiCol_Separator', C.line }, { 'ImGuiCol_Text', C.text } };
    end);
    local token = U.push(imgui, colors, X.vars());
    local flags = (G('ImGuiWindowFlags_NoCollapse') or 0);
    local fontPushed = X.pushFont();   -- (1.34) the text at this Size, laid out for it (see X.pushFont)
    local shown = imgui.Begin(title, S.sheetOpen, flags);
    -- (1.80) closed with unsaved gear changes: the window stays and asks (Save and close, Close without saving, Keep editing)
    if not S.sheetOpen[1] and X.draft and X.draft:count() > 0 then
        S.sheetOpen[1] = true;
        X.draftAsk = true;
    end
    local ok, err = pcall(function ()
        if not shown then return; end
        scaleWindow();
        if X.draft then
            X.draftTick(now());
            if X.draftAsk and X.draft:count() > 0 then X.draftPrompt(); else X.draftAsk = nil; end
        end
        -- the first row, right below the title bar (the Gambits window has the same): the mate, as a list to pick
        -- another one from, then its jobs. The name in the list is the selected slot's; the jobs are the sheet's, and
        -- a sheet is only ever shown when it is that mate's (X.sheetShown).
        local names, bySlot, current = {}, {}, nil;
        for _, m in ipairs(X.orderedMates()) do   -- (1.76) in your call order, as the list
            names[#names + 1] = m.name;
            bySlot[m.name] = m.slot;
            if m.slot == S.sheetSlot then current = m.name; end
        end
        if current then
            local pick = combo('sheetmate', current, names, 150);
            if pick and bySlot[pick] and bySlot[pick] ~= S.sheetSlot then
                -- nothing more in this frame: `d` is the sheet of the mate before, the slot is the new mate's
                openSheet(bySlot[pick], S.sheetTab);
                return;
            end
            tooltip('Another squad mate, in this window (the same view and slot stay selected).');
        elseif d and d.hdr then
            colorText(C.gold, tostring(d.hdr.name));
        else
            dimText('Squad mate ' .. tostring(S.sheetSlot or ''));
        end
        if d == nil or d.hdr == nil then
            -- (1.83a, plans1, F2) what the squad list already says shows at once (its jobs, out or away); the sheet fills in the
            -- rest when it comes (its ask goes before the menu's own asks: a click)
            if X.caps and X.caps.plans1 then
                for _, m in ipairs(S.mates or {}) do
                    if m.slot == S.sheetSlot then
                        imgui.SameLine(0, 10);
                        colorText(C.text, string.format('%s%d', tostring(m.main or '?'), tonumber(m.mainLevel) or 0)
                            .. ((m.sub and m.sub ~= '-' and m.sub ~= '') and string.format(' / %s%d', m.sub, tonumber(m.subLevel) or 0) or ''));
                        imgui.SameLine(0, 10);
                        colorText(m.out and C.good or C.dim, m.out and 'Out' or 'Away');
                    end
                end
            end
            X.fit(260, 12);
            dimText(now() < (S.sheetWaitUntil or 0) and 'Asking the server...' or 'No answer from the server. Press Sheet again.');
            return;
        end
        imgui.SameLine(0, 10);
        colorText(C.text, X.jobsOf(d.hdr));

        -- the views: the main tabs of this window. (1.53) A Puppetmaster has a third, Automaton, on a server that says
        -- "puppet"; with that view selected, another mate's sheet shows its Stats (the choice itself is kept)
        local pupTab = X.pupOffered(d);
        local foodTab = X.caps ~= nil and X.caps.food1 == true;   -- (1.55) the Food view, on a server that says food1
        local rewardTab = X.caps ~= nil and X.caps.reward1 == true;   -- (1.55) the Rewards view: level 3 (squad bags) only
        local skillsTab = X.caps ~= nil and X.caps.skills1 == true;   -- (1.80) the Skills view, on a server that says skills1
        local view = S.sheetTab;
        if view == 'pup' and not pupTab then view = 'stats'; end
        if view == 'food' and not foodTab then view = 'stats'; end
        if view == 'reward' and not rewardTab then view = 'stats'; end
        if view == 'skills' and not skillsTab then view = 'stats'; end
        if X.tab('Stats', 'sheettabstats', view ~= 'gear' and view ~= 'pup' and view ~= 'food' and view ~= 'reward' and view ~= 'skills') then S.sheetTab = 'stats'; view = 'stats'; end
        tooltip('Stats, HP/MP/TP, haste, jobs, spells and abilities');
        imgui.SameLine(0, X.sv(4));
        if X.tab('Gear', 'sheettabgear', view == 'gear') then S.sheetTab = 'gear'; view = 'gear'; end
        tooltip('What the mate wears, changing a piece, and its look (lockstyle)');
        if skillsTab then
            imgui.SameLine(0, X.sv(4));
            if X.tab('Skills', 'sheettabskills', view == 'skills') then S.sheetTab = 'skills'; view = 'skills'; end
            tooltip('Its combat, defense and magic skills, and the caps of its jobs at their levels');
        end
        if foodTab then
            imgui.SameLine(0, X.sv(4));
            if X.tab('Food', 'sheettabfood', view == 'food') then S.sheetTab = 'food'; view = 'food'; end
            tooltip('What the mate eats, what it ate last and how long that lasts');
        end
        if rewardTab then
            imgui.SameLine(0, X.sv(4));
            if X.tab('Rewards', 'sheettabreward', view == 'reward') then
                if view ~= 'reward' and X.reward then X.reward.askedSlot = nil; end
                S.sheetTab = 'reward'; view = 'reward';
            end
            tooltip('Copies of one-time quest rewards (artifact gear and more) for the quests you completed, bought into its bag');
        end
        if pupTab then
            imgui.SameLine(0, X.sv(4));
            if X.tab('Automaton', 'sheettabpup', view == 'pup') then S.sheetTab = 'pup'; view = 'pup'; end
            tooltip('Her automaton: its frame, head, attachments and maneuvers');
        end
        if has('Separator') then imgui.Separator(); end
        gap(2);

        if view == 'gear' then
            X.gearView(S.sheetSlot, d);
        elseif view == 'pup' then
            X.pupView(S.sheetSlot, d);
        elseif view == 'food' then
            X.foodView(S.sheetSlot, d);
        elseif view == 'reward' then
            X.rewardView(S.sheetSlot, d);
        elseif view == 'skills' then
            X.skillsView(S.sheetSlot, d);
        else
            X.statsView(d);
        end

        if has('Separator') then imgui.Separator(); end
        wrapped('The stats are read from your squad mate while they are out, so they already include their gear. '
            .. 'Gear shown for a mate who is away is what they wear as this job.', C.faint);
        gap(2);
        tint(C.faint, 'servermenu ' .. tostring(addon.version));
    end);
    S.scaledNow = false;
    imgui.End();
    X.popFont(fontPushed);
    U.pop(imgui, token);
    if not ok then error(err, 0); end
end

-- (1.26l, Frost) the Spells and abilities window, next to the profile; it follows the sheet that is open
local function renderActions()
    if not imgui or not S.actionsOpen[1] or not S.sheetOpen[1] then return; end
    local d = X.sheetShown();
    if S.actionsFresh then
        S.actionsFresh = false;
        if has('SetNextWindowFocus') then imgui.SetNextWindowFocus(); end
    end
    if has('SetNextWindowSize') and G('ImGuiCond_FirstUseEver') then
        imgui.SetNextWindowSize({ px(360), px(460) }, G('ImGuiCond_FirstUseEver'));
    end
    local title = 'Spells and abilities###sm_actions';
    if d and d.hdr then title = string.format('%s: spells and abilities###sm_actions', d.hdr.name); end
    -- (1.27) the theme's colours and the shared metrics, like the menu and the profile
    local colors = X.windowColors('actions', function ()
        return { { 'ImGuiCol_WindowBg', C.panel }, { 'ImGuiCol_Border', C.line }, { 'ImGuiCol_Text', C.text } };
    end);
    local token = U.push(imgui, colors, X.vars());
    local fontPushed = X.pushFont();   -- (1.34) the text at this Size, laid out for it (see X.pushFont)
    local shown = imgui.Begin(title, S.actionsOpen, G('ImGuiWindowFlags_NoCollapse') or 0);
    local ok, err = pcall(function ()
        if not shown then return; end
        scaleWindow();
        if d == nil or d.hdr == nil then
            dimText('Asking the server...');
        elseif not d.vitals then
            wrappedColored(C.faint, 'Call ' .. tostring(d.hdr.name) .. ' to see the spells and abilities they can use now.');
        else
            local width = contentWidth();
            local valueX = math.max(px(200), (width > 0 and width or px(330)) - px(70));
            colorText(C.gold, 'Spells');
            gap(2);
            if not d.spells or #d.spells == 0 then
                tint(C.faint, 'None at this job and level.');
                newLine();
            else
                for _, sp in ipairs(d.spells) do
                    tint(C.text, prettyName(sp[1]));
                    imgui.SameLine(valueX, 0);
                    tint(C.dim, sp[2] > 0 and (tostring(sp[2]) .. ' MP') or '');
                    newLine();
                end
            end
            gap(4);
            if has('Separator') then imgui.Separator(); end
            colorText(C.gold, 'Job abilities');
            gap(2);
            if not d.abilities or #d.abilities == 0 then
                tint(C.faint, 'None at this job and level.');
                newLine();
            else
                for _, ab in ipairs(d.abilities) do
                    tint(C.text, prettyName(ab[1]));
                    imgui.SameLine(valueX, 0);
                    tint(C.dim, 'Lv ' .. tostring(ab[2]));
                    newLine();
                end
            end
            gap(4);
            wrappedColored(C.faint, 'Ask for one in party chat, e.g. /p cure <me>, /p provoke. A mate you call again '
                .. 'after a level up or a job change shows the new list.');
            if d.lockedRolls then
                gap(4);
                if has('Separator') then imgui.Separator(); end
                colorText(C.gold, 'Needs a die');
                gap(2);
                for _, roll in ipairs(d.lockedRolls) do
                    wrappedColored(C.text, string.format('Lv %d  %s - %s', roll[2], prettyName(roll[1]), prettyName(roll[3])));
                end
            end
        end
        -- (1.50, Hasuko: "Can we get a GUI version" of !squad spells locked) the spells this mate could cast at its
        -- levels now but still needs the scroll for (only with the launcher's spells from scrolls on), called or not
        if d and d.hdr and (d.locked ~= nil or d.lockedLater ~= nil) then
            local width = contentWidth();
            local valueX = math.max(px(200), (width > 0 and width or px(330)) - px(70));
            gap(4);
            if has('Separator') then imgui.Separator(); end
            colorText(C.gold, 'Needs a scroll');
            gap(2);
            if not d.locked or #d.locked == 0 then
                tint(C.faint, 'Nothing: every spell it can cast now is learned.');
                newLine();
            else
                for _, sp in ipairs(d.locked) do
                    tint(C.text, prettyName(sp[1]));
                    imgui.SameLine(valueX, 0);
                    tint(C.dim, (sp[3] ~= '' and (sp[3] .. ' ') or '') .. 'Lv ' .. tostring(sp[2]));
                    newLine();
                end
            end
            if (d.lockedLater or 0) > 0 then
                tint(C.faint, string.format('%d more at higher levels.', d.lockedLater));
                newLine();
            end
            gap(2);
            wrappedColored(C.faint, 'Trade the scroll to a mate, or !squad give scroll_of_<spell>. The squad learns it once, for every mate.');
        end
    end);
    S.scaledNow = false;
    imgui.End();
    X.popFont(fontPushed);
    U.pop(imgui, token);
    if not ok then error(err, 0); end
end

local function render()
    if not imgui then return; end
    buttonWindow();
    menuWindow();
    -- (1.82b, plans1) the new menu's orders bar (squadplan.lua) instead of the compact camp bar: its Camp row replaces it
    if X.plan ~= nil and X.plan.on() then X.plan.render(); else X.campBar(); end   -- (1.33) the compact camp bar, when switched on
    renderSheet();
    renderActions();
end

-- (1.78) a squadpanel: line: as it is, or the whole answer a short one stands for. A short answer to the menu's own ask that
-- it could not use (a line was lost): asked again at once, for everything.
function X.panelLine(payload)
    if X.probing() then S.probeLineAt = now(); end   -- (first open: the probe's answer has started)
    -- (1.83a, plans1) a whole answer begins (full|) or a short one is complete (dend|): the collection starts empty (X.panelCollects)
    if X.panelCollects() and (payload:find('^full|') or payload:find('^dend|')) then X.panelReset(); end
    -- (1.83e) how many short answers in a row said nothing changed (dend|<id>|0); a whole answer or a change starts again
    local fresh = payload:match('^dend|%d+|(%d+)$');
    if fresh then S.panelSame = (fresh == '0') and ((S.panelSame or 0) + 1) or 0;
    elseif payload:find('^full|') then S.panelSame = 0; end
    -- (2026-12-18) the plan's answer in parts: a part the same as last time comes as one line (squadplan.lua P.expand)
    local planLines = X.plan ~= nil and X.plan.expand ~= nil and X.plan.expand(payload) or nil;
    if planLines then for _, line in ipairs(planLines) do onLine(line); end return; end
    local lines = X.feed and X.feed:take(payload) or nil;
    if lines == nil then onLine(payload); return; end
    for _, line in ipairs(lines) do onLine(line); end
    if X.feed.lost then
        X.feed.lost = false;
        if S.panelAskedAt ~= nil then ask(0.4); end
    end
end

-- ---------------------------------------------------------------- events
ashita.events.register('load', 'servermenu_load', function ()
    S.menuLoadedAt = os.time();   -- (1.26c) an autobox flag older than this is left over from an earlier game
    local hadWide, hadCfg = loadCfg();
    -- Like the other launcher windows, manual Orders starts closed on each addon load.
    if X.plan and X.plan.orders and not X.plan.orders.autoOn() then setCfg('orders_bar', 'false'); end
    -- (1.27) the theme. A settings file from before themes has no theme line: that installation keeps the look it has
    -- (Squad is this menu's look as it always was). No settings file at all is a new installation: Crimson. Either is
    -- then written down, and from then on only the player changes it. Nothing here touches the character's shared
    -- choice (xifo_ui: made only when a theme is picked), which wins while that character is logged in.
    if not U.valid(S.cfg.theme) then
        S.cfg.theme = hadCfg and 'squad' or U.DEFAULT;
        S.cfgDirty = true;
    end
    X.follow = U.follow.new(installPath());
    X.syncTheme(now(), true);
    -- auto mode always starts off at login (phoenixsolo sends the off switches), so the tab must say OFF
    if S.cfg.auto_me ~= 'false' then S.cfg.auto_me = 'false'; S.cfgDirty = true; end
    writeAutoFlag(false);
    -- 1.2: the button grew from 58 to 76 px. A spot saved by 1.1 moves left once, so its right edge stays where it was.
    if not hadWide then
        if hadCfg then S.cfg.button_x = tostring(math.max(0, (tonumber(S.cfg.button_x) or 18) - 18)); end
        S.cfg.button_wide = 'true';
        saveCfg();
    end
    S.tab = (S.cfg.tab == 'Squad' or S.cfg.tab == 'Bots' or S.cfg.tab == 'Dualbox' or S.cfg.tab == 'Auto') and S.cfg.tab or 'Squad';
    S.spell[1] = S.cfg.spell ~= '' and S.cfg.spell or 'Dia';
    if not imgui then say('ImGui is not available, so there is no menu. The squad commands still work.'); return; end
    say('servermenu ' .. tostring(addon.version) .. ' loaded. Click the Squads button, or type /menu.');
end);

-- (1.83e, plans1) the squad asked every 15 s while the Squad tab is shown, every 30 s once two short answers in a row said nothing
-- changed (X.panelLine counts them); the release: every 15 s
function X.panelEvery()
    if X.caps and X.caps.plans1 and (S.panelSame or 0) >= 2 then return 30; end
    return 15;
end
-- (1.83e, plans1) the open Profile asked again every 5 s only while its squadmate is out (its HP, MP and TP move); one that is
-- away has nothing that moves (the release: always)
function X.sheetPolls()
    if not (X.caps and X.caps.plans1) then return true; end
    for _, m in ipairs(S.mates or {}) do if m.slot == S.sheetSlot then return m.out == true; end end
    return true;
end

ashita.events.register('unload', 'servermenu_unload', function ()
    pcall(X.portHello, nil);   -- (1.93) Port's button then stands on its own
end);

ashita.events.register('d3d_present', 'servermenu_present', function ()
    S.frameNo = (S.frameNo or 0) + 1;   -- (1.83a) X.clicked: a command queued in the frame of a click is the player's
    syncAutoFlag()
    local t = now();
    pump(t);
    ROLE_INFO.rsBurstTick(t);   -- (1.26n, M3) the few asks right after a change
    X.syncTheme(t);             -- (1.27) the character's theme, also when Gambits changed it a moment ago
    X.ventureTick(t);           -- (1.36) a click on Ventures that waits for the add-on to load or to answer
    pcall(X.portTick, t);       -- (1.93) the mark that tells Port this row draws its button
    pcall(X.restTick, t);       -- (1.43) resting squad mates sit down in the client
    -- (1.51) only when the last answer is in (X.answerIn)
    if S.open[1] and #S.queue == 0 and t - S.lastAsk > X.panelEvery() and S.tab == 'Squad' and X.answerIn(S.panelAskedAt, t) then ask(); end   -- keeps the squad current while it is shown
    if S.sheetOpen[1] and #S.queue == 0 and t - S.lastSheetAsk > 5 and X.answerIn(S.sheetAskedAt, t) and X.sheetPolls() then askSheet(); end          -- hit points and TP move
    if t - S.duoRead >= 1 then readDuo(); end
    flushDuo(t);
    if S.open[1] and S.tab == 'Dualbox' and S.duoGambits and t - S.sheetRead >= 1.5 then readSheet(t); end
    if S.cfgDirty and not S.dragging and t - S.cfgSavedAt > 1 then saveCfg(); end
    local ok, err = pcall(render);
    if X.selfcheck then pcall(X.selfcheckTick); end   -- (1.88) /menu selfcheck: one screen per frame, after the menu
    if X.plan then pcall(X.plan.tick, t); end   -- (1.82b, plans1) the plan kept current while it is shown (squadplan.lua)
    if not ok and not S.renderError then
        S.renderError = true;
        say('the menu hit a problem and was closed: ' .. tostring(err));
        S.open[1] = false;
    end
end);

ashita.events.register('text_in', 'servermenu_text_in', function (e)
    -- (1.73, Nix, ticket 71: the menu never showed his squad mates) the squad's data lines are read also when another
    -- add-on has blocked them already. squadexp (the EXP box) blocks every squadpanel: line it sees, so when it was
    -- loaded before this menu, the menu never got its mate list. Anything else is left alone once it is blocked.
    local text = strip(e.message_modified or e.message);
    local at = text:find('squadpanel:', 1, true);
    if at then
        -- (1.25, Altair and Yumainai: a wall of squadpanel: lines in the chat log) these lines are only data for this
        -- menu. They used to be hidden for a few seconds after the menu asked; a second answer, or a slow one, got through.
        e.blocked = true;
        X.panelLine(text:sub(at + 11));
        return;
    end
    local sheetAt = text:find('squadsheet:', 1, true);
    if sheetAt then
        e.blocked = true;
        onSheetLine(text:sub(sheetAt + 11));
        return;
    end
    local pupAt = text:find('squadpup:', 1, true);   -- (1.53) the Automaton view's answer
    if pupAt then
        e.blocked = true;
        X.pupLine(text:sub(pupAt + 9));
        return;
    end
    local foodAt = text:find('squadfood:', 1, true);   -- (1.55) the Food view's answer
    if foodAt then
        e.blocked = true;
        X.foodLine(text:sub(foodAt + 10));
        return;
    end
    local skillsAt = text:find('squadskills:', 1, true);   -- (1.80) the Skills view's answer
    if skillsAt then
        e.blocked = true;
        X.skillsLine(text:sub(skillsAt + 12));
        return;
    end
    local rewardAt = text:find('squadreward:', 1, true);   -- (1.55) the Rewards view's answer
    if rewardAt then
        e.blocked = true;
        X.rewardLine(text:sub(rewardAt + 12));
        return;
    end
    if e.blocked then return; end
    if X.muteLock(text) then e.blocked = true; return; end   -- (1.38) gear lock lines after a padlock click
    if X.muteOrder(text) then e.blocked = true; return; end
    -- FFXI's own chat parser prints this generic line after an addon sends a /say command, even when the
    -- server ran it. Only while one of our commands is in flight, so a real failed command is still shown.
    if now() < S.hideUntil and text:match('^%.%.%.%s*A command error occurred%.$') then e.blocked = true; return; end
    if now() < S.hideUntil and (text:match('^!squad') or text:match(':%s*!squad%s') or text:match('^!bots') or text:match(':%s*!bots%s') or text:match('^!recruit') or text:match(':%s*!recruit%s')) then e.blocked = true; end   -- the echo of the menu's own commands
end);

ashita.events.register('command', 'servermenu_command', function (e)
    local args = e.command:args();
    if #args == 0 then return; end
    local first = args[1]:lower();
    local sub = (args[2] or ''):lower();
    -- (1.32) the theme was chosen a moment ago, here or in Gambits: read it once, now (also when Gambits stopped the line first)
    if first == X.THEME_SIGNAL then
        e.blocked = true;
        X.syncTheme(now(), true);
        return;
    end
    -- (1.34) the Gambits window was just shown or hidden (Gambits 0.3.9 says so, also when it stopped the line first):
    -- the launcher's Gambits half follows at its next frame
    if first == X.GAMBITS_SIGNAL then
        e.blocked = true;
        X.gsqShownGuess = nil;
        X.gambitsShown(true);
        return;
    end
    -- (1.82b) the XITrove window was just shown or hidden (XITrove 0.6.0 says so and stops the line itself)
    if first == X.TROVE_SIGNAL then
        e.blocked = true;
        X.trvShownGuess = nil;
        X.troveLoaded(true);
        X.troveShown(true);
        return;
    end
    -- (1.93) Port's window was just shown or hidden, or its button moved (Port 1.4.0 stops the line itself too)
    if first == X.PORT_SIGNAL then
        e.blocked = true;
        X.prtGuess = nil;
        X.portLook(true);
        return;
    end
    -- (1.36) the Ventures add-on was just loaded, or its window shown or shut (it says so, and stops the line itself
    -- too): the Ventures button follows at its next frame, and a click that waits for it goes on at once
    if first == X.VENTURE_SIGNAL then
        e.blocked = true;
        if X.vtWant then X.vtWant.heard = true; end
        X.ventureLoaded(true);
        X.ventureShown(true);
        return;
    end
    -- (1.26n) a chat line another add-on or you sent (never blocked or changed: it still runs as it is):
    --   M1: the menu waits SAY_GAP after it before typing its own next line;
    --   a !squad panel asked by someone else is counted, so its answer is not credited to one of the menu's asks (M2);
    --   a squad change (!squad ruleset / reapply / job ...): the Rules line waits for a fresh answer, asked at +2, +7, +11 s (M3)
    if ROLE_INFO.RS_CHAT[first] and ROLE_INFO.rsSeenSay(e.command, now()) and first == '/say' then
        if e.command:lower():match('^/say%s+!squad%s+panel') then ROLE_INFO.rsSent(now()); end
        if ROLE_INFO.rsCommand(e.command) then return; end
    end
    -- (1.26c) you switched autobox yourself (not a line this menu sent): your choice wins, the kept /autobox off is dropped
    if first == '/autobox' and (sub == 'on' or sub == 'off' or sub == 'toggle') then
        local t, own = now(), false;
        for i = #(S.ownAutobox or {}), 1, -1 do
            local o = S.ownAutobox[i];
            if t - o.at > 5 then table.remove(S.ownAutobox, i);                      -- (the game runs it within a frame or two)
            elseif not own and o.text == e.command then table.remove(S.ownAutobox, i); own = true; end
        end
        if not own then
            owedAutoboxOff(auto_flag_character(), false);
            dropQueuedAutoboxOff();
        end
        return;
    end
    if first == '/sq' or first == '/squadpanel' then
        e.blocked = true;
        setTab('Squad');
        if sub == 'sheet' or sub == 'gear' then   -- (1.27) /sq gear [slot]: the profile window on its Gear view
            setOpen(true);
            local slot = tonumber(args[3] or '') or S.sheetSlot or (S.mates[1] and S.mates[1].slot);
            if slot then openSheet(slot, sub == 'gear' and 'gear' or nil) else S.sheetOpen[1] = true; say('no mate in the list yet; press Refresh first.'); end
        elseif sub == 'refresh' or sub == 'on' then setOpen(true);
        elseif sub == 'off' then S.open[1] = false;
        else setOpen(not S.open[1]); end
        return;
    end
    if first ~= '/menu' and first ~= '/smenu' and first ~= '/servermenu' then return; end
    e.blocked = true;
    if sub == 'button' then
        setCfg('button_hidden', 'false');
        say('the FFXI button is back.');
    elseif sub == 'resetbutton' then
        setCfg('button_x', 18); setCfg('button_y', 240); setCfg('button_hidden', 'false'); setCfg('button_locked', 'false');
        S.placeButton = true;
        say('the FFXI button is back in its first place.');
    elseif sub == 'opacity' then
        -- /menu opacity <10-100>: the Squads button.  /menu opacity menu <10-100>: the menu's background.
        local what, v = 'button_opacity', tonumber(args[3] or '');
        if string.lower(tostring(args[3] or '')) == 'menu' then what, v = 'menu_opacity', tonumber(args[4] or ''); end
        if string.lower(tostring(args[3] or '')) == 'button' then v = tonumber(args[4] or ''); end
        if v then
            v = math.floor(math.max(10, math.min(100, v)));
            setCfg(what, v);
            say(string.format('%s opacity is now %d%%.', what == 'menu_opacity' and 'menu background' or 'Squads button', v));
        else
            say(string.format('/menu opacity <10-100>   the Squads button (solid under the mouse). Now: %d%%   |   /menu opacity menu <10-100>   the menu\'s background. Now: %d%%',
                math.floor(opacityOf('button_opacity') * 100 + 0.5), math.floor(opacityOf('menu_opacity') * 100 + 0.5)));
        end
    elseif sub == 'theme' then
        -- (1.27) /menu theme classic | squad | crimson: this character's theme, here and in Gambits
        local name = string.lower(tostring(args[3] or ''));
        if X.pickTheme(name) then
            say('theme: ' .. U.THEME_NAMES[name] .. '.');
        else
            say('/menu theme classic | squad | crimson   Now: ' .. tostring(U.THEME_NAMES[X.themeName]));
        end
    elseif sub == 'scale' then
        local v = tonumber(args[3] or '');
        if v then
            v = math.max(0.75, math.min(3, v));
            setCfg('scale', v);
            say(string.format('menu size is now %.2f (1 = normal). /menu scale 1 to go back.', v));
        else
            say(string.format('/menu scale <0.75-3>   size of the Squads button, menu and mate sheets. Now: %.2f', userScale()));
        end
    elseif sub == 'gambits' then
        setTab('Dualbox');
        S.duoGambits = true;
        setOpen(true);
    elseif X.plan ~= nil and X.plan.on() and X.plan.command(sub, args) then
        setOpen(true);   -- (1.82b, plans1) /menu plan [<part>], /menu friends (squadplan.lua)
    elseif sub == 'selfcheck' and not (X.plan ~= nil and X.plan.on()) then
        -- (1.95) without the server's word (1.82b: plans1) this word did not exist in the release: give its answer for a word
        -- it does not know, so nothing alliance-only runs and the self-check writes no file
        setOpen(not S.open[1]);
    elseif TAB_DRAW[sub:sub(1, 1):upper() .. sub:sub(2)] then
        setTab(sub:sub(1, 1):upper() .. sub:sub(2));
        setOpen(true);
    elseif sub == 'selfcheck' then
        X.startSelfCheck();   -- (1.88) the alliance screens' self-check (squadcheck.lua)
    elseif sub == 'help' then
        -- (1.94) /menu selfcheck checks the alliance screens: named only when the server has plans (1.82b; else the release's line)
        local check = (X.plan ~= nil and X.plan.on()) and '  |  /menu plan [part]  |  /menu friends  |  /menu selfcheck' or '';
        say(string.format('/menu  open or close%s  |  /menu squad|dualbox  |  /menu gambits (dualbox)  |  /menu button  |  /menu resetbutton  |  /menu scale <0.75-3>  |  /menu opacity <10-100>  |  /menu theme classic|squad|crimson  |  /sq  |  /sq gear [slot]', check));
    else
        setOpen(not S.open[1]);
    end
end);
-- SQUADKEEP begin (1.59, squadkeep.lua: VirtualReality's squad gear lab; /squadlab says what it saved, /squadlab off = as before)
do
    local ok, lab = pcall(require, 'squadkeep');
    if ok and type(lab) == 'table' then
        X.lab = lab;
        pcall(lab.init, { S = S, X = X, enqueue = enqueue, now = now, onSheetLine = onSheetLine });
    end
end
-- SQUADKEEP end
-- SQUADALLY begin (1.82, squadally.lua; 1.82g: the click menus of Plan > Members and the turn orders, for squadplan.lua)
do
    local ok, mod = pcall(require, 'squadally');
    if not (ok and type(mod) == 'table') then
        local base = (type(addon) == 'table' and type(addon.path) == 'string') and addon.path or '';
        if base ~= '' and not base:match('[/\\]$') then base = base .. '/'; end
        local here = (debug and debug.getinfo and (debug.getinfo(1, 'S').source or '') or ''):match('^@(.*[/\\])') or '';
        for _, dir in ipairs({ base, here }) do
            if not (ok and type(mod) == 'table') then ok, mod = pcall(dofile, dir .. 'squadally.lua'); end
        end
    end
    if ok and type(mod) == 'table' and imgui then
        local k = { S = S, X = X, C = C, U = U, imgui = imgui, enqueue = enqueue, now = now, button = button,
            tooltip = tooltip, dimText = dimText, colorText = colorText, wrapped = wrapped, px = px, has = has, bar = bar, gap = gap, G = G,
            VITAL_COLORS = VITAL_COLORS, setCfg = setCfg, scaleWindow = scaleWindow };   -- (1.83) setCfg, scaleWindow: the Raid bar
        local inited = pcall(mod.init, k);
        if inited then X.ally, X.allyK = mod, k; end
    end
end
-- SQUADALLY end
-- SELFCHECK begin (1.88, squadcheck.lua + imstrict.lua; 1.82g the plans menu's screens: /menu selfcheck draws every screen in every state off the
-- screen, one per frame, through the strict ImGui watcher, and writes selfcheck-<Size>.txt in this add-on's folder. It sends and
-- changes nothing.)
function X.addonDir()
    local base = (type(addon) == 'table' and type(addon.path) == 'string') and addon.path or '';
    if base ~= '' and not base:match('[/\\]$') then base = base .. '/'; end
    if base ~= '' then return base; end
    return (debug and debug.getinfo and (debug.getinfo(1, 'S').source or '') or ''):match('^@(.*[/\\])') or '';
end
function X.startSelfCheck()
    if not imgui then say('the self-check needs ImGui.'); return; end
    if not (X.plan and X.plan.K) then say('the self-check needs squadplan.lua beside servermenu.lua.'); return; end
    if X.selfcheck and not X.selfcheck.done then say('the self-check is running already.'); return; end
    local dir = X.addonDir();
    local okS, strict = pcall(dofile, dir .. 'imstrict.lua');
    local okC, check = pcall(dofile, dir .. 'squadcheck.lua');
    if not (okS and type(strict) == 'table' and okC and type(check) == 'table') then
        say('the self-check needs imstrict.lua and squadcheck.lua beside servermenu.lua: ' .. tostring(okS and check or strict));
        return;
    end
    local flags = 0;
    for _, name in ipairs({ 'ImGuiWindowFlags_NoTitleBar', 'ImGuiWindowFlags_NoInputs', 'ImGuiWindowFlags_NoNav', 'ImGuiWindowFlags_NoSavedSettings',
                            'ImGuiWindowFlags_NoFocusOnAppearing', 'ImGuiWindowFlags_NoBringToFrontOnFocus', 'ImGuiWindowFlags_NoBackground' }) do
        flags = flags + (G(name) or 0);
    end
    X.selfcheckLib = check;
    X.selfcheck = check.new({ imgui = imgui, S = S, X = X, K = X.plan.K, dir = dir, now = now, say = say, version = addon.version,
        flags = flags, strict = strict, minW = X.plan.MIN_W });
    say('self-check: drawing every plans menu screen off the screen, one per frame (nothing is sent)...');
end
function X.selfcheckTick()
    local run = X.selfcheck;
    if run == nil or run.reported then return; end
    local ok, err = pcall(X.selfcheckLib.frame, run);
    if not ok then run.fail, run.done = 'the self-check itself failed: ' .. tostring(err), true; end
    if run.done then run.reported = true; pcall(X.selfcheckLib.finish, run); end
end
-- SELFCHECK end
-- SQUADPLAN begin (1.82b, squadplan.lua: the new Squads menu with the server's plans1 word, and the files that register with
-- it. Without the file, or without plans1, the menu is the release's.)
do
    local ok, mod = pcall(require, 'squadplan');
    if not (ok and type(mod) == 'table') then ok, mod = pcall(dofile, X.addonDir() .. 'squadplan.lua'); end
    if ok and type(mod) == 'table' and imgui then
        package.loaded['squadplan'] = mod;
        local k = { S = S, X = X, C = C, U = U, imgui = imgui, enqueue = enqueue, ask = ask, now = now, say = say, button = button,
            tooltip = tooltip, dimText = dimText, colorText = colorText, wrapped = wrapped, px = px, has = has, gap = gap, G = G,
            setCfg = setCfg, combo = combo, pushColors = pushColors, scaleWindow = scaleWindow, openSheet = openSheet, chatManager = chatManager,
            ally = X.ally, dir = X.addonDir() };
        local inited, err = pcall(mod.init, k);
        if inited then X.plan = mod; else say('squadplan.lua did not start: ' .. tostring(err)); end
    end
end
-- SQUADPLAN end
