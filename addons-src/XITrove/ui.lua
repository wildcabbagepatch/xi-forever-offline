--[[
XITrove window contents (drawn inside the window XITrove.lua opens, with theme.lua's colours already pushed).
Everything it shows comes from client.lua's state and from the game's own inventory; every action is a call into
client.lua. Nothing here decides whether a transfer is allowed: buttons are disabled from the server's answers, and the
server checks every request again.

  ui.init({ imgui, theme, client, protocol, view, xifo (xifo_ui), inventory = { max, get }, item_name = function(id),
            item = function(id), icon = function(id) -> texture or nil (optional), prefs = table (optional),
            on_prefs = function() (optional: prefs changed), on_theme = function(name) (optional) })
  ui.draw()

(1.1) Both lists can be searched by name, filtered by the game's item categories and sorted; equal plain stacks are
shown as ONE line with the sum of their quantities and can be opened to see each stack. That is display only: a
deposit or a withdrawal is always for ONE stack (one bag slot, one trove row), exactly as before. The trove list is the
WHOLE trove (client.lua reads it page after page), so a search or a sort is never about one page only; while it is
still being read, the list says so.

(0.5.1, DD1) Drag & drop: a row dragged onto the other list is stored or taken out, a stored row dropped on a place of
the strip below the lists is moved there, and a double-click sends the whole stack to the other side. Every drop calls
the same client functions as the buttons (see "drag & drop" below).
]]

local U = {}
local A = {}

-- what the player has typed and chosen in the two lists (search text is not kept between sessions; the rest is, in
-- A.prefs when XITrove.lua gives one)
local L = {
    inv = { search = { '' }, expanded = {} },
    trove = { search = { '' }, expanded = {} },
}
U.lists = L

function U.init(api)
    A = api or {}
    A.prefs = A.prefs or {}
end

local function g()
    return A.imgui
end

local function c()
    return A.theme.colors
end

local function s(px)
    return A.theme.s(px)
end

local function colored(color, text)
    if g().TextColored then
        g().TextColored(color, text)
    else
        g().Text(text)
    end
end

local function wrapped(color, text)
    if not g().TextWrapped then
        colored(color, text)
        return
    end

    -- (TextWrapped reads its text as a format in Ashita: a '%' in an item name must not be one)
    local safe = string.gsub(tostring(text or ''), '%%', '%%%%')
    A.theme.with_colors(g(), { { 'ImGuiCol_Text', color } }, function() g().TextWrapped(safe) end)
end

local function same(spacing)
    g().SameLine(0, spacing or s(6))
end

local function avail()
    local a, b = g().GetContentRegionAvail()
    if type(a) == 'table' then
        return tonumber(a[1] or a.x) or s(600), tonumber(a[2] or a.y) or s(400)
    end

    return tonumber(a) or s(600), tonumber(b) or s(400)
end

-- runs fn between Begin... and End...; the End always runs (ImGui's stacks must stay balanced after an error)
local function scoped(close, fn)
    local ok, err = pcall(fn)
    close()
    if not ok then
        error(err, 0)
    end
end

local function child(id, size, fn)
    local shown = g().BeginChild(id, size, rawget(_G, 'ImGuiChildFlags_Borders') or 1)
    scoped(function() g().EndChild() end, function()
        if shown then
            fn()
        end
    end)
end

-- a button that is inert (and looks it) when `enabled` is false
local function button(label, enabled, colors, w)
    local clicked = false
    local disable = (not enabled) and g().BeginDisabled ~= nil
    if disable then
        g().BeginDisabled(true)
    end

    scoped(function()
        if disable then
            g().EndDisabled()
        end
    end, function()
        A.theme.with_colors(g(), colors or {}, function()
            clicked = g().Button(label, { w or 0, 0 }) == true
        end)
    end)

    return clicked and enabled
end

local function primary()
    local t = A.theme.times
    return { { 'ImGuiCol_Button', c().goGold }, { 'ImGuiCol_ButtonHovered', t(c().goGold, 1.15) },
             { 'ImGuiCol_ButtonActive', t(c().goGold, 1.25) }, { 'ImGuiCol_Text', c().goText } }
end

local function name_of(id)
    local ok, text = pcall(A.item_name, id)
    return (ok and type(text) == 'string' and text ~= '') and text or ('Item ' .. tostring(id))
end

local function resource(id)
    local ok, res = pcall(A.item, id)
    -- (the game hands its item resources out as userdata, not as Lua tables: anything that can hold fields is one)
    local kind = type(res)
    return (ok and (kind == 'table' or kind == 'userdata' or kind == 'cdata')) and res or nil
end

local function category_of(id)
    return A.view.category(resource(id))
end

-- a tooltip that never reads its text as a format
local function tip(text)
    if text == nil or not (g().IsItemHovered and g().IsItemHovered()) then
        return
    end

    if A.xifo and A.xifo.tooltip then
        A.xifo.tooltip(g(), text)
    elseif g().SetTooltip then
        g().SetTooltip((string.gsub(tostring(text), '%%', '%%%%')))
    end
end

-- the item's picture, or an empty square of the same size (rows stay aligned with or without one)
local function icon(id, size)
    local shown = false
    if A.icon and g().Image then
        local ok, texture = pcall(A.icon, id)
        if ok and texture ~= nil then
            shown = pcall(g().Image, texture, { size, size })
        end
    end

    if not shown and g().Dummy then
        g().Dummy({ size, size })
    end
end

local function pref(key, fallback)
    local v = A.prefs[key]
    return v ~= nil and v or fallback
end

local function set_pref(key, value)
    if A.prefs[key] ~= value then
        A.prefs[key] = value
        if A.on_prefs then
            pcall(A.on_prefs)
        end
    end
end

-- a drop-down over { { key, label }, ... }; returns the key picked this frame, or nil
local function combo(id, current, options, width)
    if not (g().BeginCombo and g().EndCombo) then
        return nil
    end

    local label = '?'
    for _, o in ipairs(options) do
        if o.key == current then
            label = o.label
        end
    end

    if g().SetNextItemWidth then
        g().SetNextItemWidth(width)
    end

    local picked
    if g().BeginCombo('##' .. id, label) then
        scoped(function() g().EndCombo() end, function()
            for _, o in ipairs(options) do
                if g().Selectable(o.label .. '##' .. id .. o.key, o.key == current) then
                    picked = o.key
                end
            end
        end)
    end

    return picked
end

local LEVEL = { ok = 'ok', bad = 'bad', warn = 'gold', muted = 'muted', info = 'secondary' }

-- ------------------------------------------------------------------ drag & drop (DD1, 2026-12-07)
-- A row of one list dragged onto the other list does what the buttons do: inventory -> trove (or the bag shown) =
-- select + Deposit, trove (or bag) -> inventory = select + Withdraw; a stored row dropped on a place in the strip that
-- appears below the lists = select + Move. A double-click on a row = the whole stack to the other side. Every drop
-- only calls the client functions the buttons call, so the server, the protocol and every check stay exactly as
-- they are: one transfer at a time, the confirm step, the refusals. Nothing starts a drag while a transfer is being
-- checked or transfers are blocked.
-- The drag is drawn by hand (as XIUI's satchel does it): the press on a row, then IsMouseDragging; the target is found
-- from the mouse position and the rectangles of the two lists and of the strip's places, recorded while they are drawn.
-- An ImGui without the functions this needs simply has no drag & drop (the buttons work as before).
U.drag = nil      -- { side = 'inv' | 'trove', slot | row, id, qty, name, place } while a row is dragged
U.dropMove = nil  -- { sel, to, at }: a dropped Move that waits for the server to describe the stack
U.note = nil      -- { text, at }: what a drop that sent nothing has to say

local DROP_WAIT = 15      -- seconds a dropped Move waits for the server's description
local NOTE_SECS = 5

local zones = { inv = nil, trove = nil, places = {} }

local function clock()
    return os.time()
end

local function can_drag()
    local im = g()
    return im.IsItemActive ~= nil and im.IsMouseDragging ~= nil and im.IsMouseReleased ~= nil and im.GetMousePos ~= nil
        and im.GetWindowPos ~= nil and im.GetWindowSize ~= nil
end

-- two numbers from an ImGui call that gives either a table { x, y } or two numbers
local function pair(fn)
    local ok, a, b = pcall(fn)
    if not ok then
        return nil, nil
    end

    if type(a) == 'table' then
        a, b = a[1] or a.x, a[2] or a.y
    end

    return tonumber(a), tonumber(b)
end

-- the rectangle of the window (child) being drawn now
local function window_rect()
    local x, y = pair(g().GetWindowPos)
    local w, h = pair(g().GetWindowSize)
    if x == nil or w == nil then
        return nil
    end

    return { x, y, x + w, y + h }
end

local function inside(rect, x, y)
    return rect ~= nil and x ~= nil and x >= rect[1] and x <= rect[3] and y >= rect[2] and y <= rect[4]
end

local function note(text)
    U.note = { text = text, at = clock() }
end

-- may a drag begin now? (the same conditions under which a transfer button can be pressed at all)
local function drag_allowed()
    local S = A.client.S
    return S.pending == nil and S.mergeAsk == nil and S.confirm == nil and S.allAsk == nil and S.avail == nil and A.client.blocked() == nil
end

local function start_drag(side, stack)
    if U.drag ~= nil or stack == nil or stack.dim or not drag_allowed() then
        return
    end

    U.drag = { side = side, slot = stack.slot, row = stack.row, id = stack.id, qty = stack.qty, name = stack.name, place = A.client.S.bag,
               src = A.client.S.src or 0 }
    U.dropMove, U.note = nil, nil
end

-- the inventory (or bag) stack in `slot` is still the one that was dragged (nothing moved it meanwhile), and the left
-- list still shows that bag
local function same_inventory_stack(d)
    local src = d.src or 0
    if (A.client.S.src or 0) ~= src then
        return false
    end

    local ok, item = pcall(A.inventory.get, d.slot, src)
    return ok and type(item) == 'table' and item.id == d.id and (tonumber(item.count) or 0) == d.qty
end

-- inventory -> the place shown: select (unless that very stack is selected: then its quantity field counts) + Deposit
local function drop_deposit(d)
    if not same_inventory_stack(d) then
        note('That stack changed while you dragged it. Nothing was sent.')
        return
    end

    local sel = A.client.S.sel
    if not (sel ~= nil and sel.side == 'inv' and sel.slot == d.slot and (sel.src or 0) == (d.src or 0)) then
        A.client.select_inventory(d.slot)
    end

    A.client.deposit()
end

-- the stored row of the drag, selected (unless it is selected already); false when the list shows another place now
local function select_dragged_row(d)
    local S = A.client.S
    if S.bag ~= d.place or type(d.row) ~= 'table' then
        note('The list shows another place now. Nothing was sent.')
        return false
    end

    local sel = S.sel
    if not (sel ~= nil and sel.side == 'trove' and sel.row == d.row.id) then
        A.client.select_row(d.row)
    end

    return true
end

-- the place shown -> inventory: select + Withdraw
local function drop_withdraw(d)
    if select_dragged_row(d) then
        A.client.withdraw()
    end
end

-- the place shown -> another place: select + Move. When the server has not described the stack yet, the drop waits
-- for that (a few seconds) instead of asking the player to press again.
local function drop_move(d, to)
    if A.client.move == nil or not select_dragged_row(d) then
        return
    end

    local verdict = A.client.check_move(to)
    if verdict == 'ahead' then
        U.dropMove = { sel = A.client.S.sel, to = to, at = clock() }
        return
    end

    A.client.move(to) -- ('ok': sent; anything else: the client says why)
end

-- a dropped Move whose stack has been described meanwhile
local function follow_drop_move()
    local w = U.dropMove
    if w == nil then
        return
    end

    local S = A.client.S
    if S.sel ~= w.sel or S.pending ~= nil or clock() - w.at > DROP_WAIT then
        U.dropMove = nil
        return
    end

    local verdict = A.client.check_move(w.to)
    if verdict ~= 'ahead' then
        U.dropMove = nil
        A.client.move(w.to)
    end
end

-- a double-click on a row: the whole stack to the other side
local function quick(side, stack)
    if stack ~= nil then
        U.note = nil
    end

    if stack == nil or not drag_allowed() then
        if stack ~= nil and A.client.blocked() ~= nil then
            note(A.client.blocked())
        end

        return
    end

    if side == 'inv' then
        if not stack.dim then
            drop_deposit({ slot = stack.slot, id = stack.id, qty = stack.qty, src = A.client.S.src or 0 })
        end
    else
        drop_withdraw({ row = stack.row, place = A.client.S.bag })
    end
end

-- where the mouse is over now: 'inv', 'trove', a place key of the strip, or nil
local function target_under_mouse()
    local x, y = pair(g().GetMousePos)
    for _, p in ipairs(zones.places) do
        if inside(p.rect, x, y) then
            return p.key, p.label
        end
    end

    if inside(zones.inv, x, y) then
        return 'inv'
    elseif inside(zones.trove, x, y) then
        return 'trove'
    end

    return nil
end

-- what a release over `target` would do, as words; nil when nothing
local function drop_words(d, target, label)
    if d.side == 'inv' and target == 'trove' then
        return 'Release to store it'
    elseif d.side == 'trove' and target == 'inv' then
        return 'Release to take it out'
    elseif d.side == 'trove' and type(target) == 'number' then
        return 'Release to move it to ' .. tostring(label)
    end

    return nil
end

-- the picture and the name follow the mouse, with what a release here would do
local function ghost(d, words)
    if not g().BeginTooltip then
        return
    end

    g().BeginTooltip()
    scoped(function() g().EndTooltip() end, function()
        icon(d.id, s(24))
        same()
        colored(c().gold, string.format('%s x%d', d.name or name_of(d.id), d.qty or 1))
        colored(words and c().ok or c().muted, words or (d.side == 'inv' and 'Drop it on the list on the right'
            or 'Drop it on your inventory, or on a place below'))
    end)
end

-- at the end of a frame: the ghost, and the drop when the button was let go
local function finish_drag()
    local d = U.drag
    if d == nil then
        return
    end

    local target, label = target_under_mouse()
    local words = drop_words(d, target, label)
    if g().IsMouseReleased(0) then
        U.drag = nil
        if words == nil then
            return
        end

        if not drag_allowed() then
            note(A.client.blocked() or 'A transfer is still being checked. Nothing was sent.')
        elseif target == 'trove' then
            drop_deposit(d)
        elseif target == 'inv' then
            drop_withdraw(d)
        else
            drop_move(d, target)
        end

        return
    end

    if g().IsMouseDown and not g().IsMouseDown(0) then
        U.drag = nil -- (the release happened where this window did not see it)
        return
    end

    ghost(d, words)
end

-- ------------------------------------------------------------------ the two lists
-- search field, category and order of one list. Returns the options for view.build.
-- width and height of a text as this ImGui draws it now (font and UI scale included); an estimate where it cannot say
local function text_size(text)
    if g().CalcTextSize then
        local ok, a, b = pcall(g().CalcTextSize, text)
        if ok then
            if type(a) == 'table' then
                a, b = a[1] or a.x, a[2] or a.y
            end

            if tonumber(a) and tonumber(a) > 0 then
                return tonumber(a), tonumber(b) or s(14)
            end
        end
    end

    return #text * s(7), s(14)
end

-- the width a drop-down needs to show its longest entry in full, with room between the text and its arrow
local function combo_width(options)
    local widest, height = 0, s(14)
    for _, o in ipairs(options) do
        local tw, th = text_size(o.label)
        widest, height = math.max(widest, tw), math.max(height, th)
    end

    return math.ceil(widest + height + s(26)) -- (text + the arrow's square + the frame's padding on both sides and a gap)
end

-- How one list's controls are laid out for a panel `w` wide: the search field, its clear button, the category and
-- the order on one row where everything fits in full; otherwise the search field on a row of its own and the two
-- drop-downs side by side under it. A drop-down is never narrower than its longest entry needs unless the panel
-- itself is narrower than both of them.
local function toolbar_layout(w)
    local catW, sortW = combo_width(A.view.CATEGORIES), combo_width(A.view.SORTS)
    local clearW = math.ceil(text_size('x') + s(12))
    local gap = s(6)
    local searchMin = s(120)
    local one = searchMin + s(2) + clearW + gap + catW + gap + sortW
    if w >= one then
        return { rows = 1, searchW = w - (one - searchMin), catW = catW, sortW = sortW, gap = gap }
    end

    local room = w - gap
    if catW + sortW > room then -- (a very narrow panel: they share what there is, in proportion)
        catW = math.max(s(60), math.floor(room * catW / (catW + sortW)))
        sortW = math.max(s(60), room - catW)
    else -- (spare room goes to both, so the row ends where the search row ends)
        local spare = room - catW - sortW
        catW = catW + math.floor(spare / 2)
        sortW = room - catW
    end

    return { rows = 2, searchW = math.max(s(60), w - s(2) - clearW), catW = catW, sortW = sortW, gap = gap }
end

-- the height the controls of one list take beyond the first row
local function toolbar_extra(layout)
    if layout.rows < 2 then
        return 0
    end

    local _, th = text_size('Ag')
    return math.ceil(th + s(12))
end

local function toolbar(side, layout)
    local state = L[side]
    local catW, sortW, searchW = layout.catW, layout.sortW, layout.searchW
    if g().SetNextItemWidth then
        g().SetNextItemWidth(searchW)
    end

    -- (the field with a grey "Search" in it where this ImGui has one; else the plain field the Squads menu uses)
    local hinted = false
    if g().InputTextWithHint and not L.noHint then
        hinted = pcall(g().InputTextWithHint, '##xt-find-' .. side, 'Search', state.search, 48)
        L.noHint = not hinted or nil
    end

    if not hinted and g().InputText then
        g().InputText('##xt-find-' .. side, state.search, 48)
    end

    tip('Shows the items whose name contains this text.')
    same(s(2))
    if button('x##xt-clear-' .. side, (state.search[1] or '') ~= '') then
        state.search[1] = ''
    end

    if layout.rows < 2 then
        same(layout.gap)
    end

    local cat = combo('xt-cat-' .. side, pref(side .. '_cat', 'all'), A.view.CATEGORIES, catW)
    if cat then
        set_pref(side .. '_cat', cat)
    end

    tip('Shows only this kind of item.')
    same(layout.gap)
    local sort = combo('xt-sort-' .. side, pref(side .. '_sort', 'order'), A.view.SORTS, sortW)
    if sort then
        set_pref(side .. '_sort', sort)
    end

    tip('The order of the list.')
end

-- what one list shows now: its search text, category, order and opened groups (for view.build)
local function list_options(side)
    local state = L[side]
    return { search = state.search[1], category = pref(side .. '_cat', 'all'), sort = pref(side .. '_sort', 'order'),
             group = true, expanded = state.expanded }
end

-- One list. entries: from view.build. selectedKey: the key of the selected stack. Returns the stack that was clicked
-- (a click on a group opens or closes it and, when it opens, picks its first stack), then the stack whose drag began
-- this frame and the stack that was double-clicked (DD1; a group line is neither dragged nor double-clicked).
local function list(id, side, entries, selectedKey, h)
    local clicked, dragged, doubled
    local dragging = can_drag() and U.drag == nil
    local flags = 0
    for _, name in ipairs({ 'ImGuiTableFlags_RowBg', 'ImGuiTableFlags_BordersInnerH', 'ImGuiTableFlags_ScrollY', 'ImGuiTableFlags_SizingStretchProp' }) do
        flags = flags + (rawget(_G, name) or 0)
    end

    local t = A.theme.times
    local size = s(20)
    A.theme.with_colors(g(), { { 'ImGuiCol_Header', c().rowSel }, { 'ImGuiCol_HeaderHovered', t(c().rowSel, 1.25) },
                               { 'ImGuiCol_HeaderActive', c().rowSel } }, function()
        if g().BeginTable(id, 3, flags, { 0, h }) then
            scoped(function() g().EndTable() end, function()
                g().TableSetupColumn('Icon', rawget(_G, 'ImGuiTableColumnFlags_WidthFixed') or 0, size)
                g().TableSetupColumn('Item', rawget(_G, 'ImGuiTableColumnFlags_WidthStretch') or 0)
                g().TableSetupColumn('Qty', rawget(_G, 'ImGuiTableColumnFlags_WidthFixed') or 0, s(54))
                local span = rawget(_G, 'ImGuiSelectableFlags_SpanAllColumns') or 0
                for _, e in ipairs(entries) do
                    g().TableNextRow() -- (every row is as high as its picture or the empty square in its place)
                    g().TableSetColumnIndex(0)
                    local stack = e.stack
                    local label, qty, dim, selected, key, note
                    if e.kind == 'group' then
                        key = e.key
                        label = (e.open and '- ' or '+ ') .. e.name
                        qty = 'x' .. e.qty
                        note = string.format('%d stacks of this item, %d in all. Click to %s them. Each stack is moved on its own.', #e.members, e.qty,
                            e.open and 'hide' or 'show')
                        selected = false
                        if not e.open then
                            for _, member in ipairs(e.members) do
                                selected = selected or member.key == selectedKey
                            end
                        end

                        icon(e.id, size)
                    elseif e.kind == 'member' then
                        key = stack.key
                        label = string.format('      stack %d of %d', e.index, #e.group.members)
                        qty, dim, selected, note = tostring(stack.qty), stack.dim, stack.key == selectedKey, stack.tip
                        if g().Dummy then
                            g().Dummy({ size, size })
                        end
                    else
                        key = stack.key
                        label = stack.name .. (stack.marked and ' *' or '')
                        qty, dim, selected, note = tostring(stack.qty), stack.dim, stack.key == selectedKey, stack.tip
                        icon(stack.id, size)
                    end

                    g().TableSetColumnIndex(1)
                    A.theme.with_colors(g(), { { 'ImGuiCol_Text', dim and c().muted or nil } }, function()
                        if g().Selectable(label .. '##' .. id .. key, selected, span) then
                            clicked = e
                        end

                        if e.kind ~= 'group' then
                            if dragging and dragged == nil and g().IsItemActive() and g().IsMouseDragging(0, s(6)) then
                                dragged = stack
                            end

                            if g().IsMouseDoubleClicked and g().IsItemHovered and g().IsItemHovered() and g().IsMouseDoubleClicked(0) then
                                doubled = stack
                            end
                        end
                    end)

                    tip(note)
                    g().TableSetColumnIndex(2)
                    colored(e.kind == 'group' and c().text or c().secondary, qty)
                end
            end)
        end
    end)

    if clicked == nil then
        return nil, dragged, doubled
    end

    if clicked.kind == 'group' then
        local state = L[side]
        local open = not (state.expanded[clicked.key] == true)
        state.expanded[clicked.key] = open or nil
        if open then
            local already = false
            for _, member in ipairs(clicked.members) do
                already = already or member.key == selectedKey
            end

            return (not already) and clicked.members[1] or nil, dragged, doubled
        end

        return nil, dragged, doubled
    end

    return clicked.stack, dragged, doubled
end

-- the game's own flags of an inventory item (5 = equipped, 19 = linkshell worn, 25 = in the bazaar)
local BUSY_FLAGS = { [5] = 'equipped', [19] = 'worn linkshell', [25] = 'in your bazaar' }
local NO_DATA = string.rep('0', 48)

local function inventory_stacks()
    local stacks, used = {}, 0
    local src = A.client.S.src or 0 -- (2026-12-10) the inventory, or the Mog Satchel / Sack / Case picked above the list
    local okMax, max = pcall(A.inventory.max, src)
    max = (okMax and tonumber(max)) or 0
    for slot = 1, max do
        local ok, item = pcall(A.inventory.get, slot, src)
        if ok and type(item) == 'table' and (item.id or 0) ~= 0 then
            used = used + 1
            local busy = BUSY_FLAGS[item.flags or 0]
            -- plain: nothing of its own that the game client can see (no signature, augments, charges...) and not in
            -- use. A stack whose own data the client does not give is never taken for plain.
            local plain = busy == nil and item.extra == NO_DATA
            stacks[#stacks + 1] = { key = 'i' .. slot, slot = slot, id = item.id, name = name_of(item.id), qty = tonumber(item.count) or 0,
                                    cat = category_of(item.id), plain = plain, order = slot, dim = busy ~= nil,
                                    marked = item.extra ~= nil and item.extra ~= NO_DATA,
                                    tip = busy and ('This item is ' .. busy .. '.') or nil }
        end
    end

    return stacks, used, max
end

-- "12 shown" beside a list's heading while a search or a category hides some of its stacks. It stands with the heading
-- so that the controls keep their row to themselves; the number is the one of the list as it was last drawn.
local function shown_count(side)
    if L[side].shown ~= nil then
        same()
        colored(c().muted, string.format('%d shown', L[side].shown))
    end
end

local function inventory_panel(w, h)
    local S = A.client.S
    local stacks, used, max = inventory_stacks()
    -- (2026-12-10, Minx) the bags a player carries everywhere, where the server takes a deposit from them
    local sources = A.client.sources and A.client.sources() or { { id = 0, name = 'Inventory' } }
    if #sources > 1 then
        local options = {}
        for _, o in ipairs(sources) do
            options[#options + 1] = { key = o.id, label = o.name }
        end

        local picked = combo('xt-src', S.src or 0, options, s(120))
        if picked ~= nil and picked ~= (S.src or 0) then
            A.client.set_source(picked)
        end

        tip('Store straight from your inventory, Mog Satchel, Mog Sack or Mog Case.')
    else
        colored(c().gold, 'Inventory')
    end

    same()
    colored(c().secondary, string.format('%d / %d', used, max))
    shown_count('inv')
    local layout = toolbar_layout(w)
    toolbar('inv', layout)
    local entries, stats = A.view.build(stacks, list_options('inv'))
    L.inv.shown = stats.stacks < stats.total and stats.stacks or nil
    local sel = S.sel
    local picked, dragged, doubled = list('xt-inv', 'inv', entries, (sel and sel.side == 'inv') and ('i' .. tostring(sel.slot)) or nil,
                                          h - s(52) - toolbar_extra(layout))
    if picked then
        A.client.select_inventory(picked.slot)
    end

    start_drag('inv', dragged)
    quick('inv', doubled)
    return entries
end

-- the rows of the trove the window may show, and how complete they are
local function trove_rows()
    local S = A.client.S
    local cat = S.cat
    if type(cat) ~= 'table' or cat.on ~= true then
        return S.rows or {}, S.pageLoaded == true, nil -- (one page only: a client that does not read the whole trove)
    end

    if cat.loaded then
        return cat.rows, true, cat
    end

    return (cat.build and cat.build.rows) or {}, false, cat
end

local function trove_stacks(rows)
    local stacks = {}
    for _, row in ipairs(rows) do
        local name = row.unknown and ('Unknown item ' .. row.itemId) or name_of(row.itemId)
        stacks[#stacks + 1] = {
            key = 't' .. tostring(row.id), row = row, id = row.itemId, name = name, qty = tonumber(row.qty) or 0,
            cat = row.unknown and 'other' or category_of(row.itemId), order = row.id,
            -- plain: the server marks nothing on this row (not signed, no own data, known, undamaged)
            plain = not (row.signed or row.extra or row.unknown or row.corrupt or row.fresh),
            marked = row.signed == true or row.extra == true, dim = row.unknown or row.corrupt,
            tip = row.corrupt and A.protocol.message('corrupt') or (row.unknown and A.protocol.message('unknown')
                or ((row.signed or row.extra) and 'Signed, or with data of its own (augments, charges): always shown as its own line.' or nil)),
        }
    end

    return stacks
end

local function trove_panel(w, h)
    local S = A.client.S
    local rows, complete, cat = trove_rows()
    local placeName = 'Trove'
    if A.client.where then
        local _, name = A.client.where()
        placeName = name or placeName
    end

    colored(c().gold, placeName)
    same()
    if not S.pageLoaded and #rows == 0 then
        colored(c().muted, 'Loading...')
        return {}
    end

    local total = S.info and tonumber(S.info.used) or nil
    if A.client.where then
        local _, _, usedHere = A.client.where()
        total = tonumber(usedHere)
    end

    if complete then
        colored(c().secondary, string.format('%d stack%s', #rows, #rows == 1 and '' or 's'))
    elseif cat and cat.failed then
        colored(c().bad, string.format('%d of %s read. Press Refresh.', #rows, total and tostring(total) or '?'))
    else
        colored(c().gold, string.format('Reading %d of %s...', #rows, total and tostring(total) or '?'))
        tip('The whole trove is being read from the server. Until that is done, the list, the search and the order cover only what has been read.')
    end

    -- Merge Stacks: offered where the server can do it; usable once the whole trove is read and the list shows
    -- something to join. The press only opens the question below the lists (nothing is sent by it).
    if cat ~= nil and A.client.check_merge ~= nil then
        local verdict, text, est = A.client.check_merge()
        if verdict ~= 'off' then
            same(s(10))
            if button('Merge stacks##xt-merge', verdict == 'ok' and A.client.blocked() == nil) then
                A.client.merge()
            end

            if verdict == 'ok' and est then
                tip(string.format('Joins stored stacks of the same item so that they take fewer slots (about %d could be freed).', est.freed))
            else
                tip(text)
            end
        end
    end

    if cat == nil then
        -- one page at a time (no whole-trove reading): the page buttons, as before
        same()
        colored(c().secondary, 'Page ' .. A.client.page_number())
        same()
        if button('<##xt-prev', A.client.page_number() > 1) then
            A.client.page_prev()
        end

        same(s(2))
        if button('>##xt-next', S.more == true) then
            A.client.page_next()
        end
    end

    shown_count('trove')
    local layout = toolbar_layout(w)
    toolbar('trove', layout)
    L.trove.shown = nil
    if #rows == 0 then
        colored(c().muted, complete and 'Nothing stored yet.' or 'Reading your trove...')
        return {}
    end

    local entries, stats = A.view.build(trove_stacks(rows), list_options('trove'))
    L.trove.shown = stats.stacks < stats.total and stats.stacks or nil
    if #entries == 0 then
        colored(c().muted, complete and 'No stored item matches.' or 'No item read so far matches.')
        return entries
    end

    local sel = S.sel
    local picked, dragged, doubled = list('xt-trove', 'trove', entries, (sel and sel.side == 'trove') and ('t' .. tostring(sel.row)) or nil,
                                          h - s(52) - toolbar_extra(layout))
    if picked then
        A.client.select_row(picked.row)
    end

    start_drag('trove', dragged)
    quick('trove', doubled)
    return entries
end

-- ------------------------------------------------------------------ the selected stack
-- what tells this stack from another one with the same name
local function instance_lines(view, itemId)
    local lines = {}
    if view == nil then
        return lines
    end

    if view.signature and view.signature ~= '' then
        lines[#lines + 1] = 'Signed: ' .. view.signature
    end

    local res = resource(itemId)
    local extra = view.extra
    if extra and extra ~= NO_DATA then
        if res and (tonumber(res.MaxCharges) or 0) > 0 then
            lines[#lines + 1] = string.format('Charges: %d / %d', tonumber(string.sub(extra, 3, 4), 16) or 0, res.MaxCharges)
        else
            lines[#lines + 1] = 'Has its own data (augments or similar).'
        end
    end

    if view.fp then
        lines[#lines + 1] = 'Stack code: ' .. string.sub(view.fp, 1, 8)
    end

    return lines
end

local function quantity(sel, most)
    if most <= 1 then
        colored(c().secondary, 'Quantity: 1')
        return
    end

    colored(c().secondary, 'Quantity:')
    same()
    if button('-##xt-q', sel.qty > 1) then
        A.client.set_quantity(sel.qty - 1)
    end

    same(s(2))
    if g().SetNextItemWidth then
        g().SetNextItemWidth(s(60))
    end

    local buf = { sel.qty }
    if g().InputInt and g().InputInt('##xt-qty', buf, 0, 0) then
        A.client.set_quantity(buf[1])
    end

    same(s(2))
    if button('+##xt-q', sel.qty < most) then
        A.client.set_quantity(sel.qty + 1)
    end

    same()
    if button('All##xt-q', sel.qty ~= most) then
        A.client.set_quantity(most)
    end

    same()
    colored(c().muted, 'of ' .. most)
end

-- the first line of the details: picture, name, how many, where; then what is its own
local function headline(itemId, title, count, where, view, group)
    icon(itemId, s(24))
    same()
    colored(c().gold, title)
    same()
    colored(c().secondary, string.format('x %d  (%s)', count, where))
    if group ~= nil then
        same()
        colored(c().muted, string.format('one of %d stacks, x%d in all', #group.members, group.qty))
        tip('Stacks of the same item are shown as one line. A deposit or a withdrawal is always for the one stack selected here.')
    end

    for _, line in ipairs(instance_lines(view, itemId)) do
        same(s(10))
        colored(c().secondary, line)
    end
end

-- Squad bags: the places a stored stack can be moved to from the place shown ({ key, label }; empty without bags)
local function move_options()
    local S = A.client.S
    local options = {}
    if not (A.client.move and S.bagsOff == nil and S.bags ~= nil) then
        return options
    end

    if (S.bag or 0) ~= 0 then
        options[#options + 1] = { key = 0, label = 'Trove' }
    end

    for _, b in ipairs(S.bags) do
        if b.slot ~= (S.bag or 0) then
            options[#options + 1] = { key = b.slot, label = string.format('%d %s', b.slot, b.name) }
        end
    end

    return options
end

-- (DD1) while a row is dragged the details say where it can go; a stored row gets a strip of the other places
local function drag_details()
    local d = U.drag
    colored(c().gold, d.side == 'inv' and 'Drop it on the list on the right to store it.' or 'Drop it on your inventory to take it out.')
    if d.side ~= 'trove' or not (g().GetItemRectMin and g().GetItemRectMax) then
        return
    end

    local options = move_options()
    if #options == 0 then
        return
    end

    colored(c().muted, 'Or move it to')
    for _, o in ipairs(options) do
        same()
        button(o.label .. '##xt-drop' .. o.key, true, nil)
        local x1, y1 = pair(g().GetItemRectMin)
        local x2, y2 = pair(g().GetItemRectMax)
        if x1 ~= nil and x2 ~= nil then
            zones.places[#zones.places + 1] = { key = o.key, label = o.label, rect = { x1, y1, x2, y2 } }
        end
    end
end

local function details(invEntries, troveEntries)
    local S = A.client.S
    local sel = S.sel
    local p = S.pending
    if U.drag ~= nil then
        drag_details()
        return
    end

    if p ~= nil then
        -- one transfer whose outcome is not known yet: nothing else may be sent
        colored(c().gold, p.op == 'merge' and 'Merging stacks'
            or ((p.op == 'put' and 'Storing ' or (p.op == 'move' and 'Moving ' or 'Withdrawing ')) .. p.qty .. ' x ' .. name_of(p.itemId)))
        if p.state == 'absent' then
            if button('Send again##xt-retry', true, primary()) then
                A.client.retry_pending()
            end

            same()
            if button('Cancel transfer##xt-cancel', true) then
                A.client.cancel_pending()
            end
        elseif p.state == 'unresolved' or p.state == 'conflict' then
            if button('Check now##xt-check', not A.client.busy()) then
                A.client.check_pending()
            end

            same()
            colored(c().muted, 'No other transfer can start until the server has answered.')
        else
            colored(c().muted, 'Waiting for the server...')
        end

        return
    end

    -- Merge Stacks was pressed: the question, with what the list here suggests. The numbers are an estimate; what the
    -- server did is shown when it has answered.
    local ask = S.mergeAsk
    if ask ~= nil and ask.estimate ~= nil then
        local e = ask.estimate
        colored(c().gold, 'Merge stacks?')
        same()
        colored(c().secondary, string.format('About %d stacks would become %d, freeing about %d slot%s.', e.stacks, e.into, e.freed, e.freed == 1 and '' or 's'))
        same(s(12))
        if button('Merge##xt-merge-yes', A.client.blocked() == nil, primary(), s(96)) then
            A.client.confirm_merge()
        end

        same()
        if button('Cancel##xt-merge-no', true) then
            A.client.cancel_merge()
        end

        wrapped(c().muted, 'An estimate from the list shown here. The server joins what its own rules allow and then says how many slots it freed. Signed, augmented and charged stacks are never joined.')
        return
    end

    -- (2026-12-10, Akiraheaven) Store all was pressed: one question for every stack of the item
    local all = S.allAsk
    if all ~= nil then
        local placeName = 'the trove'
        if A.client.where then
            local _, name = A.client.where()
            placeName = (name == 'Trove' or name == nil) and 'the trove' or name
        end

        local fromName = select(2, A.client.source())
        icon(all.itemId, s(24))
        same()
        colored(c().gold, string.format('Store all %d stacks of %s?', #all.slots, name_of(all.itemId)))
        same()
        colored(c().secondary, string.format('%d in all, from your %s into %s.', all.total, fromName, placeName))
        same(s(12))
        if button('Store all##xt-all-yes', A.client.blocked() == nil, primary(), s(96)) then
            A.client.confirm_store_all()
        end

        same()
        if button('Cancel##xt-all-no', true) then
            A.client.cancel_store_all()
        end

        local more = (S.bag or 0) == 0 and ' Then the stacks in the trove are merged (Merge stacks).' or ''
        if all.skipped > 0 then
            more = more .. string.format(' %d stack%s with data of its own (signed, augmented, charged) or in use stay%s.', all.skipped,
                all.skipped == 1 and '' or 's', all.skipped == 1 and 's' or '')
        end

        wrapped(c().muted, 'One stack after the other. If the server refuses one, the rest stay where they are.' .. more)
        return
    end

    if S.batch ~= nil then
        local b = S.batch
        colored(c().gold, string.format('Storing all: %d of %d stacks...', b.stored, #b.slots))
        return
    end

    if sel == nil then
        colored(c().muted, 'Select an item on the left to store it, or on the right to take it out.')
        return
    end

    local why = A.client.blocked()
    if sel.side == 'inv' then
        local fromName = A.client.source and string.lower(select(2, A.client.source())) or 'inventory'
        headline(sel.id, name_of(sel.id), sel.count, fromName, sel.view, A.view.group_of(invEntries, 'i' .. tostring(sel.slot)))
        local verdict, text = A.client.check_deposit()
        -- (a plain stack can be stored in part before the server has described it: the server decides at the deposit)
        local canSplit = (sel.view ~= nil and sel.view.canSplit) or (A.client.can_split ~= nil and A.client.can_split() == true)
        if canSplit then
            quantity(sel, sel.count)
        else
            -- this stack goes as a whole (or the server has not described it yet): show what a deposit would move
            if sel.qty ~= sel.count then
                A.client.set_quantity(sel.count)
            end

            colored(c().secondary, sel.count > 1 and string.format('Quantity: %d (the whole stack)', sel.count) or 'Quantity: 1')
        end

        if S.confirm ~= nil then
            same(s(12))
            if button('Confirm deposit##xt-confirm', why == nil, primary()) then
                A.client.confirm_deposit()
            end

            same()
            if button('Cancel##xt-noconfirm', true) then
                A.client.cancel_confirm()
            end

            wrapped(c().gold, 'This is how the server describes the stack in that slot. Store it?')
            return
        end

        -- 'ahead': the server has not described this stack yet - the press is remembered and carried out when it has.
        -- 'armed': such a press was made; the button rests until the server has answered (one press, one deposit).
        local can = why == nil and (verdict == 'ok' or verdict == 'confirm' or verdict == 'ahead')
        same(s(12))
        if button('Deposit##xt-put', can, primary(), s(96)) then
            A.client.deposit()
        end

        -- (2026-12-10) Store all: every plain stack of this item in the list on the left, after one question
        if A.client.check_store_all then
            local allVerdict, allText, plan = A.client.check_store_all()
            if allVerdict == 'ok' or allVerdict == 'ask' then
                same()
                if button('Store all##xt-all', why == nil and allVerdict == 'ok', nil, s(96)) then
                    A.client.store_all()
                end

                tip(string.format('Stores all %d stacks of this item (%d in all), one after the other.', #plan.slots, plan.total))
            end
        end

        local reason = why or ((verdict ~= 'ok' and verdict ~= 'confirm' and verdict ~= 'ahead') and text or nil)
        if reason then
            wrapped(c().muted, reason)
        end
    else
        local v = sel.view
        headline(sel.itemId, v and v.unknown and ('Unknown item ' .. sel.itemId) or name_of(sel.itemId), sel.count, 'trove', v,
            A.view.group_of(troveEntries, 't' .. tostring(sel.row)))
        local most = sel.count
        if v and v.stack then
            most = math.min(most, v.stack)
        end

        quantity(sel, most)
        local verdict, text = A.client.check_withdraw()
        same(s(12))
        if button('Withdraw##xt-take', why == nil and (verdict == 'ok' or verdict == 'ahead'), primary(), s(96)) then
            A.client.withdraw()
        end

        -- Squad bags: the same stack to another place (the trove or a bag), without going through the inventory.
        -- Offered once the player has asked for the bags (the selector in the header).
        if A.client.move and S.bagsOff == nil and S.bags ~= nil then
            local options = move_options()
            if #options > 0 then
                local target, known = U.moveTo, false
                for _, o in ipairs(options) do
                    known = known or o.key == target
                end

                if not known then
                    target = options[1].key
                end

                colored(c().muted, 'Move to')
                same()
                local picked = combo('xt-moveto', target, options, s(130))
                if picked ~= nil then
                    target = picked
                end

                U.moveTo = target
                same()
                local can = A.client.check_move(target)
                if button('Move##xt-move', why == nil and (can == 'ok' or can == 'ahead'), nil, s(72)) then
                    A.client.move(target)
                end

                tip('Moves this stack (the quantity chosen) straight to the place chosen, without putting it into your inventory.')
            end
        end

        if U.dropMove ~= nil and U.dropMove.sel == sel then
            wrapped(c().gold, 'Moving it as soon as the server has checked this item...')
            return
        end

        local reason = why or ((verdict ~= 'ok' and verdict ~= 'ahead') and text or nil)
        if reason then
            wrapped(c().muted, reason)
        end
    end
end

-- ------------------------------------------------------------------ the window
function U.draw()
    local S = A.client.S
    local P = A.protocol

    -- header: how full the place shown is (the trove, or a squad mate's bag), Refresh, and the look
    local place, _, used, capacity = 0, 'Trove', S.info and S.info.used or nil, S.info and S.info.capacity or nil
    if A.client.where then
        place, _, used, capacity = A.client.where()
    end

    if used ~= nil and capacity ~= nil then
        local full = used >= capacity
        colored(full and c().gold or c().secondary, string.format('%d / %d slots', used, capacity))
        if full then
            tip(place == 0 and 'Your trove is full: take something out before you store more.' or 'This bag is full: take something out before you put more in.')
        end

        same(s(12))
    end

    local reading = type(S.cat) == 'table' and S.cat.loading == true
    if button('Refresh##xt-refresh', S.char ~= nil and (not A.client.busy() or reading)) then
        A.client.refresh()
    end

    -- Squad bags: which place the list shows. The mates are asked for only when the player wants them (a button
    -- first), so a player who never uses bags sends nothing for them. Not offered where the server has no bags.
    if A.client.refresh_bags and S.bagsOff == nil and S.char ~= nil and S.avail == nil then
        same(s(12))
        if S.bags == nil then
            if button('Squad bags##xt-bags', true) then
                A.client.refresh_bags()
            end

            tip('Show the bags of your squad mates here: look into one, put things in, take them out, or move them between a bag and the trove.')
        else
            local options = { { key = 0, label = 'Trove' } }
            for _, b in ipairs(S.bags) do
                options[#options + 1] = { key = b.slot, label = string.format('%d %s  %d/%d', b.slot, b.name, b.used, b.capacity) }
            end

            colored(c().muted, 'Show')
            same()
            local picked = combo('xt-place', S.bag or 0, options, s(170))
            if picked ~= nil and picked ~= (S.bag or 0) then
                A.client.set_bag(picked)
            end

            if #S.bags == 0 then
                tip('This character has no squad mates.')
            elseif S.bagMode == false then
                tip('Your mates do not use what is in their bags in this world (an older server). You can still look into a bag and empty it.')
            else
                tip('The trove, or the bag of one squad mate. Your mates eat, drink and take medicine only out of their own bags.')
            end
        end
    end

    if A.on_theme and A.theme.ORDER then
        local options = {}
        for _, name in ipairs(A.theme.ORDER) do
            options[#options + 1] = { key = name, label = A.theme.NAMES[name] or name }
        end

        same(s(12))
        colored(c().muted, 'Theme')
        same()
        local picked = combo('xt-theme', A.theme.name, options, s(92))
        if picked and picked ~= A.theme.name then
            A.on_theme(picked)
        end
    end

    if S.char == nil or S.avail ~= nil then
        U.drag, U.dropMove = nil, nil -- (no lists: nothing can be dragged or dropped)
    end

    if S.char == nil then
        wrapped(c().muted, 'Log in to use your trove.')
        return
    end

    if S.avail ~= nil then
        -- this character cannot use the trove at all (visiting another world, switched off, ...): no lists, no buttons
        g().Separator()
        wrapped(S.avail == 'visitor' and c().text or c().bad, P.message(S.avail))
        return
    end

    if S.info and P.LOCKS[S.info.locked] then
        wrapped(c().gold, P.message(S.info.locked) .. ' You can look at it, but nothing can be moved until the server owner has checked it.')
    end

    g().Separator()
    local w, h = avail()
    local statusH = s(24)
    -- the details take the room they need: one line while nothing is selected, three while something is
    local busyDetails = S.sel ~= nil or S.pending ~= nil or S.mergeAsk ~= nil or U.drag ~= nil or S.allAsk ~= nil or S.batch ~= nil
    local detailH = busyDetails and s(84) or s(34)
    local panelH = math.max(s(140), h - detailH - statusH - s(12))
    local leftW = math.floor((w - s(6)) / 2)
    local invEntries, troveEntries
    local drag = can_drag()
    zones.inv, zones.trove, zones.places = nil, nil, {}
    if drag then
        follow_drop_move()
    else
        U.drag, U.dropMove = nil, nil
    end

    child('##xt-left', { leftW, panelH }, function()
        zones.inv = drag and window_rect() or nil
        invEntries = inventory_panel(leftW - s(16), panelH - s(16))
    end)
    same()
    child('##xt-right', { 0, panelH }, function()
        zones.trove = drag and window_rect() or nil
        troveEntries = trove_panel(w - leftW - s(22), panelH - s(16))
    end)

    child('##xt-detail', { 0, detailH }, function() details(invEntries or {}, troveEntries or {}) end)

    if drag then
        finish_drag()
    end

    local st = S.status or {}
    local mine = U.note ~= nil and clock() - U.note.at <= NOTE_SECS and U.note.text or nil
    if mine then
        wrapped(c().bad, mine)
    elseif st.text and st.text ~= '' then
        wrapped(c()[LEVEL[st.level] or 'muted'], st.text)
    elseif A.client.busy() and not reading then
        colored(c().muted, 'Talking to the server...')
    end
end

return U
