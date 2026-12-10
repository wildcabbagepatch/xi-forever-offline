--[[
XITrove - account-wide item storage for XI: Forever Offline (the window; the storage itself is on the server).

  /trove            show or hide the window
  /trove refresh    ask the server again
  /trove help

The addon only shows things and sends requests ("/say !trove ...", hidden from your chat log). Every transfer is decided
and carried out by the server; this addon never changes an item, a slot or a packet itself. It works on its own: it
needs neither Gambits nor FFXIPort.

Files: XITrove.lua (this shell: Ashita events, game data, files), client.lua (requests and state), protocol.lua (the
chat protocol), ui.lua (the window), view.lua (search, categories, order, stacks shown as one line), icons.lua (the
game's item pictures), theme.lua and xifo_ui.lua (the look: the same three themes as the Squads menu and Gambits;
xifo_ui.lua is XITrove's own identical copy, so XITrove still loads alone).
Its own folder: config/addons/XITrove/ (the window size and list choices, and a small note about a transfer that is
still being checked). The theme a character picked is shared with the other XI: Forever Offline windows
(config/addons/xiforever/<Name>_<ServerId>/ui.cfg, written only when a theme is picked).
]]

addon.name    = 'XITrove'
addon.author  = 'XI: Forever Offline'
addon.version = '0.5.2'
addon.desc    = 'XITrove: account-wide item storage.'
addon.link    = ''

pcall(require, 'common')

local X = { open = { false }, errors = {}, frames = { n = 0, sum = 0, max = 0, loadN = 0, loadMax = 0 } }
_G.XITrove = X

local function base_path()
    local p = (type(addon) == 'table' and type(addon.path) == 'string') and addon.path or ''
    if p ~= '' and not p:match('[/\\]$') then
        p = p .. '/'
    end

    return p
end

-- a file next to this one, always from the addon's own folder (never another addon's file of the same name)
local function load_local(name)
    local ok, mod = pcall(dofile, base_path() .. name .. '.lua')
    if ok and type(mod) == 'table' then
        return mod
    end

    error('XITrove: ' .. name .. '.lua could not be loaded: ' .. tostring(ok and 'not a module' or mod))
end

local P      = load_local('protocol')
local Client = load_local('client')
local Xifo   = load_local('xifo_ui')
local Theme  = load_local('theme')
local View   = load_local('view')
local Icons  = load_local('icons')
local Ui     = load_local('ui')
Theme.init(Xifo)

-- (the item pictures need these two; without them the window simply has none)
local ffi, d3d8
do
    local ok, mod = pcall(require, 'ffi')
    if ok then
        ffi = mod
    end

    local ok2, mod2 = pcall(require, 'd3d8')
    if ok2 then
        d3d8 = mod2
    end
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

local function report(name, err)
    local t = now()
    local last = X.errors[name]
    if last == nil or t - last > 10 then
        X.errors[name] = t
        print('[XITrove] ' .. name .. ' error: ' .. tostring(err))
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

-- ---------------------------------------------------------------- the game
local function memory()
    return AshitaCore:GetMemoryManager()
end

local function character()
    local party = memory():GetParty()
    if party == nil or (party:GetMemberServerId(0) or 0) == 0 then
        return nil
    end

    local name = party:GetMemberName(0)
    if type(name) ~= 'string' or not name:match('^%a+$') then
        return nil
    end

    return name
end

local function engaged()
    local party = memory():GetParty()
    local index = party and party:GetMemberTargetIndex(0) or 0
    if index == 0 then
        return false
    end

    return memory():GetEntity():GetStatus(index) == 1
end

local function hex(bytes)
    return (string.gsub(bytes, '.', function(ch) return string.format('%02x', string.byte(ch)) end))
end

-- (2026-12-10) `container`: 0 / nil = the inventory, else the Mog Satchel (5), Sack (6) or Case (7) - the bags the
-- left list can show (Ashita numbers them as the game does)
local function container_of(container)
    container = tonumber(container) or 0
    return (container == 5 or container == 6 or container == 7) and container or 0
end

local inventory = {
    max = function(container)
        return memory():GetInventory():GetContainerCountMax(container_of(container)) or 0
    end,
    -- does the game show this character an open Mog Satchel, Sack or Case? (then the server is asked which it takes)
    open_bags = function()
        local inv = memory():GetInventory()
        for _, c in ipairs({ 5, 6, 7 }) do
            if (inv:GetContainerCountMax(c) or 0) > 0 then
                return true
            end
        end

        return false
    end,
    -- one inventory slot as the game client holds it. extra: the first 24 of the item's 28 extra bytes (the part the
    -- server keeps), or nil when this Ashita does not give them.
    get = function(slot, container)
        local item = memory():GetInventory():GetContainerItem(container_of(container), slot)
        if item == nil or (item.Id or 0) == 0 or item.Id == 65535 then
            return nil
        end

        local extra
        if type(item.Extra) == 'string' and #item.Extra >= 24 then
            extra = hex(string.sub(item.Extra, 1, 24))
        end

        return { id = item.Id, count = item.Count, flags = item.Flags, extra = extra }
    end,
}

local function item_resource(id)
    return AshitaCore:GetResourceManager():GetItemById(id)
end

local function item_name(id)
    local res = item_resource(id)
    if res and res.Name and res.Name[1] and res.Name[1] ~= '' then
        return tostring(res.Name[1])
    end

    return nil
end

-- ---------------------------------------------------------------- files (config/addons/XITrove/)
local function root()
    local ok, base = pcall(function() return AshitaCore:GetInstallPath() end)
    if not ok or type(base) ~= 'string' or base == '' then
        return nil
    end

    if not base:match('[/\\]$') then
        base = base .. '/'
    end

    local dir = base .. 'config/addons/XITrove/'
    if not X.rootMade then
        X.rootMade = true
        if ashita and ashita.fs and type(ashita.fs.create_directory) == 'function' then
            pcall(ashita.fs.create_directory, dir)
        end
    end

    return dir
end

-- One note per character AND scope (the 16 hex characters with which the server names its world and that character):
-- the same character name in another world, or on another account, has another file and never sees this one.
local function pending_path(char, scope)
    local dir = root()
    if dir == nil or type(char) ~= 'string' or not char:match('^%a+$') or type(scope) ~= 'string' or not scope:match('^%x+$')
        or #scope ~= 16 then
        return nil
    end

    return dir .. 'pending_' .. char .. '_' .. scope .. '.lua'
end

-- "there may be a note for this name" (any scope): only a hint to ask the server at login with the window closed
local function marker_path(char)
    local dir = root()
    if dir == nil or type(char) ~= 'string' or not char:match('^%a+$') then
        return nil
    end

    return dir .. 'pending_' .. char .. '.flag'
end

-- The note about a transfer whose outcome is not known yet. Written before the request is sent (to a .tmp file, then
-- renamed), removed when the outcome is known. Read back as data: the file is run in an empty environment and its
-- fields are checked by client.lua.
local store = {}

function store.save(char, r)
    local path = type(r) == 'table' and pending_path(char, r.scope) or nil
    if path == nil then
        return false
    end

    local args = {}
    for _, a in ipairs(r.args or {}) do
        args[#args + 1] = string.format('%q', tostring(a))
    end

    local text = string.format('-- XITrove: a transfer that is still being checked with the server. Do not edit.\n'
        .. 'return { v = 2, char = %q, scope = %q, reqid = %q, op = %q, itemId = %d, qty = %d, row = %d, slot = %d, created = %d, state = %q, src = %d, args = { %s } }\n',
        r.char, r.scope, r.reqid, r.op, r.itemId, r.qty, r.row or 0, r.slot or 0, r.created or 0, tostring(r.state), tonumber(r.src) or 0,
        table.concat(args, ', '))
    local f = io.open(path .. '.tmp', 'wb')
    if not f then
        return false
    end

    local wrote = f:write(text)
    f:close()
    if not wrote then
        return false
    end

    os.remove(path)
    if os.rename(path .. '.tmp', path) ~= true then
        return false
    end

    local marker = marker_path(char)
    local m = marker and io.open(marker, 'wb')
    if m then
        m:write('1')
        m:close()
    end

    return true
end

function store.has(char)
    local marker = marker_path(char)
    local m = marker and io.open(marker, 'rb')
    if m then
        m:close()
        return true
    end

    return false
end

function store.load(char, scope)
    local path = pending_path(char, scope)
    if path == nil then
        return nil
    end

    -- (save() removes the old note and then renames the new one: if the game closed between the two, the complete new
    -- note is still there as .tmp)
    local f = io.open(path, 'rb') or io.open(path .. '.tmp', 'rb')
    if not f then
        return nil
    end

    local text = f:read('*a')
    f:close()
    local chunk = loadstring(text or '', 'xitrove-pending')
    if not chunk then
        return nil
    end

    setfenv(chunk, {})
    local ok, r = pcall(chunk)
    if not ok or type(r) ~= 'table' then
        return nil
    end

    -- numbers written as text in args stay text; the ones client.lua compares are numbers
    return r
end

function store.clear(char, scope)
    local path = pending_path(char, scope)
    if path then
        os.remove(path)
        os.remove(path .. '.tmp')
    end

    -- (a note of this name under another scope, if there is one, is then found when the window is opened there)
    local marker = marker_path(char)
    if marker then
        os.remove(marker)
    end
end

-- ---------------------------------------------------------------- settings (the window size)
local settingsLib
do
    local ok, mod = pcall(require, 'settings')
    if ok and type(mod) == 'table' and type(mod.load) == 'function' then
        settingsLib = mod
    end
end

-- what is kept besides the window size: the theme ('' = none picked here: the character's shared choice, else the
-- default) and each list's category and order
local PREFS = { theme = '', inv_cat = 'all', inv_sort = 'order', trove_cat = 'all', trove_sort = 'order' }

local function load_settings()
    local s
    if settingsLib then
        local d = { win_w = 0, win_h = 0 }
        for k, v in pairs(PREFS) do
            d[k] = v
        end

        local makeT = rawget(_G, 'T')
        if type(makeT) == 'function' then
            d = makeT(d)
        end

        local ok, loaded = pcall(settingsLib.load, d)
        s = ok and loaded or nil
    end

    if type(s) ~= 'table' then
        s = { win_w = 0, win_h = 0 }
    end

    s.win_w = math.max(0, math.floor(tonumber(s.win_w) or 0))
    s.win_h = math.max(0, math.floor(tonumber(s.win_h) or 0))
    for k, v in pairs(PREFS) do
        if type(s[k]) ~= 'string' then
            s[k] = v
        end
    end

    X.settings = s
end

-- The look: the theme this character picked in any XI: Forever Offline window (xifo_ui's shared file) comes first, then
-- the one picked here, then the default (Crimson). Read at most once a second.
local function apply_theme(t)
    local shared = X.follow and X.follow:poll(t) or nil
    local want = shared or (Xifo.valid(X.settings.theme) and X.settings.theme or Xifo.DEFAULT)
    if want ~= Theme.name then
        Theme.set(want)
    end
end

local function save_settings()
    if settingsLib and type(settingsLib.save) == 'function' then
        pcall(settingsLib.save)
    end
end

-- ---------------------------------------------------------------- the window
X.MIN_W, X.MIN_H = 700, 440

local function remember_size()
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
    if math.abs(w - X.settings.win_w) <= 1 and math.abs(h - X.settings.win_h) <= 1 then
        X.pendingSize = nil
        return
    end

    if X.pendingSize == nil or X.pendingSize.w ~= w or X.pendingSize.h ~= h then
        X.pendingSize = { w = w, h = h, at = t }
    elseif t - X.pendingSize.at >= 1.0 then
        X.settings.win_w, X.settings.win_h = w, h
        X.pendingSize = nil
        save_settings()
    end
end

local function render()
    X.client.set_open(X.open[1] == true)
    if not X.open[1] or imgui == nil then
        return
    end

    -- the colours and spacing are pushed for this window only and popped right after it, whatever happens inside
    apply_theme(now())
    X.icons.frame()
    local token = Theme.push(imgui)
    local began = false
    local ok, err = pcall(function()
        if imgui.SetNextWindowSizeConstraints then
            local big = rawget(_G, 'FLT_MAX') or 3.0e38
            imgui.SetNextWindowSizeConstraints({ Theme.s(X.MIN_W), Theme.s(X.MIN_H) }, { big, big })
        end

        if not X.sizeApplied and imgui.SetNextWindowSize then
            local w, h = X.settings.win_w, X.settings.win_h
            imgui.SetNextWindowSize({ w > 0 and w or Theme.s(860), h > 0 and h or Theme.s(560) }, rawget(_G, 'ImGuiCond_Always') or 1)
            X.sizeApplied = true
        end

        local shown = imgui.Begin('XITrove##XITrove', X.open, rawget(_G, 'ImGuiWindowFlags_NoCollapse') or 0)
        began = true
        if shown then
            remember_size()
            -- (how long drawing the window takes, for "/trove perf": two clock readings a frame, nothing is logged)
            local t0 = os.clock()
            Ui.draw()
            local spent = os.clock() - t0
            local F = X.frames
            F.n, F.sum, F.max = F.n + 1, F.sum + spent, math.max(F.max, spent)
            local cat = X.client and X.client.S.cat
            if cat and cat.loading then
                F.loadN, F.loadMax = F.loadN + 1, math.max(F.loadMax, spent)
            end
        end
    end)

    if began then
        pcall(imgui.End)
    end

    Theme.pop(imgui, token)
    if not ok then
        report('window', err)
    end
end

-- ---------------------------------------------------------------- start
local function chat()
    local ok, c = pcall(function() return AshitaCore:GetChatManager() end)
    return ok and c or nil
end

local function start()
    load_settings()
    math.randomseed(os.time() + math.floor(now() * 1000) % 100000 + (tonumber(string.match(tostring({}), '%x+$'), 16) or 0) % 100000)
    X.client = Client.new({
        protocol = P, now = now, time = os.time,
        send = function(line)
            local c = chat()
            if c then
                pcall(function() c:QueueCommand(1, line) end)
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
        character = character, engaged = engaged, inventory = inventory, store = store, item_name = item_name,
        -- (Merge Stacks) how many of an item one stack holds, from the game's own item data: only for the estimate
        -- shown before a merge - the server works with its own
        stack_size = function(id)
            local res = item_resource(id)
            return res and tonumber(res.StackSize) or nil
        end,
        -- ...and the item's flags (Rare, Exclusive: such items are not counted in that estimate)
        item_flags = function(id)
            local res = item_resource(id)
            return res and tonumber(res.Flags) or nil
        end,
    })
    X.client.set_catalog(true) -- (1.1) the window lists, searches and sorts the WHOLE trove
    X.icons = Icons.new({
        item = item_resource, ffi = ffi, d3d8 = d3d8, time = os.time,
        device = function()
            local device = AshitaCore:GetDirect3DDevice()
            if d3d8 ~= nil and type(d3d8.get_device) == 'function' then
                local got, value = pcall(d3d8.get_device)
                if got and value ~= nil then
                    device = value
                end
            end

            return device
        end,
    })
    local okPath, install = pcall(function() return AshitaCore:GetInstallPath() end)
    X.follow = Xifo.follow.new(okPath and install or '')
    apply_theme(now())
    Ui.init({
        imgui = imgui, theme = Theme, client = X.client, protocol = P, view = View, xifo = Xifo, inventory = inventory,
        item_name = item_name, item = item_resource, icon = X.icons.get,
        prefs = X.settings, on_prefs = save_settings,
        on_theme = function(name)
            if not Xifo.valid(name) then
                return
            end

            -- picked here: kept in XITrove's own settings, and written as this character's shared choice (so the
            -- Squads menu and Gambits follow, as XITrove follows a theme picked there)
            X.settings.theme = name
            save_settings()
            local mkdir = (ashita and ashita.fs and type(ashita.fs.create_directory) == 'function') and ashita.fs.create_directory or nil
            pcall(function() X.follow:pick(name, mkdir) end)
            Theme.set(name)
        end,
    })
end

ashita.events.register('load', 'xitrove_load', guarded('load', start))

ashita.events.register('unload', 'xitrove_unload', guarded('unload', save_settings))

ashita.events.register('command', 'xitrove_command', guarded('command', function(e)
    if e.blocked or type(e.command) ~= 'string' then
        return
    end

    local words = {}
    for word in e.command:gmatch('%S+') do
        words[#words + 1] = word
    end

    local first = string.lower(words[1] or '')
    if first == '/trove' or first == '/xitrove' then
        e.blocked = true
        local sub = string.lower(words[2] or '')
        if sub == '' or sub == 'toggle' then
            X.open[1] = not X.open[1]
        elseif sub == 'show' or sub == 'open' then
            X.open[1] = true
        elseif sub == 'hide' or sub == 'close' then
            X.open[1] = false
        elseif sub == 'refresh' then
            X.open[1] = true
            if X.client then
                X.client.refresh()
            end
        elseif sub == 'bag' or sub == 'bags' then
            -- (0.5.0, squad bags) /trove bag <slot>: the window, showing the bag of the squad mate in that slot
            -- (the Squads menu's Bag button sends this); /trove bag 0 or /trove bag: the trove, with the selector
            X.open[1] = true
            if X.client then
                local slot = tonumber(words[3] or '') or 0
                if slot < 0 or slot > 9 or slot ~= math.floor(slot) then
                    slot = 0
                end

                X.client.set_bag(slot)
                X.client.refresh_bags()
            end
        elseif sub == 'perf' then
            -- timing counters of this session, printed for the player only (nothing is sent or written to a file)
            if string.lower(words[3] or '') == 'reset' then
                if X.client then
                    X.client.diag_reset()
                end

                X.frames = { n = 0, sum = 0, max = 0, loadN = 0, loadMax = 0 }
                print('[XITrove] timing counters reset')
            elseif X.client then
                for _, line in ipairs(X.client.diag_lines()) do
                    print('[XITrove] ' .. line)
                end

                local F = X.frames
                if F.n > 0 then
                    print(string.format('[XITrove] drawing the window: %.2f ms on average, %.1f ms at most over %d frames; at most %.1f ms while the trove was being read (%d frames)',
                        1000 * F.sum / F.n, 1000 * F.max, F.n, 1000 * F.loadMax, F.loadN))
                end
            end
        else
            print('[XITrove] /trove - show or hide the window;  /trove refresh - ask the server again;  /trove bag <slot> - a squad mate\'s bag;  /trove perf [reset] - timing counters')
        end

        return
    end

    if X.client then
        X.client.command_seen(e.command)
    end
end))

ashita.events.register('text_in', 'xitrove_text_in', guarded('text_in', function(e)
    -- only lines the game itself received count: text another addon put into the chat log (injected) is never an answer
    if X.client == nil or e.injected == true then
        return
    end

    if X.client.text_in(e.message, e.message_modified) then
        e.blocked = true
    end
end))

ashita.events.register('packet_in', 'xitrove_packet_in', guarded('packet_in', function(e)
    if X.client == nil then
        return
    end

    if e.id == 0x00B then
        X.client.zone(true)
    elseif e.id == 0x00A then
        X.client.zone(false)
    end
end))

ashita.events.register('d3d_present', 'xitrove_present', guarded('present', function()
    if X.client == nil then
        return
    end

    X.client.tick()
    render()
end))

return X
