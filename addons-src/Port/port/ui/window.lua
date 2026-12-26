--[[
* Port (independent frontend) - main window (read-only)
* Project: XI: Forever Offline
* Copyright (C) 2026 wildthing
* SPDX-License-Identifier: GPL-3.0-only
* Licensed under the GNU General Public License v3.0 only; see LICENSE.
*
* Window "Port" with a header (Refresh, search, Clear, "Only what I can
* use", status line) and the tabs. Rows come from ui/rows.lua.
*
* Balance rules: Begin() is always followed by End(); every other Begin*
* whose call returned true is closed by its End* through rows.guarded(),
* which runs the body under pcall, closes, then re-raises. The theme token
* is popped after End(). A render error therefore unwinds every scope,
* closes the window, and is reported once per distinct message; protocol,
* zone and sync keep running (they tick before render() in Port.lua).
*
* Milestone 5A: rows are selectable (one session-only selection per tab) and
* a footer shows the selection, "Pay with" (saved per character), balances
* and a Teleport button with the server-provided price.
* Milestone 5B: the Teleport button calls travel.go() (the only send path),
* which revalidates at click time; while a trip is queued, sent, accepted
* or unknown the button is disabled with the trip's reason.
* Milestone 6A: a fifth "Favorites" tab lists the starred destinations of
* all four categories. Its selection is '<tab>:<id>' and the footer resolves
* it to the real category, so methods, price, unlock checks and travel are
* exactly those of the destination's own tab.
* 1.4.0: header on top, footer below, and between them the tabs with the
* list on the left and the map (ui/mapview.lua) on the right. A row shows its
* place on the map; a destination on the map is selected in the list.
--]]

local imgui = require('imgui')

local W = {}

W.TABS = {
    { 'hp', 'Home Points' },
    { 'sg', 'Survival Guides' },
    { 'sp', 'Gate Crystals' },
    { 'rp', 'Runic Portals' },
    { 'fav', 'Favorites' }, -- Milestone 6A: favourites of all four categories
}

W.FAV_EMPTY = 'No favourites yet. Click the star next to a destination.'

local D = {} -- catalog, model, config, syncctl, protocol, zone, theme, rows, travel

local S = {
    open        = { false },
    search      = { '' },
    only        = { false },
    split       = nil, -- 1.4.0: the list's share of the width while its edge is dragged
    reported    = {},
    override    = {},  -- 1.2.0: UI preferences set before login (session only)
    closeBuf    = { false }, -- 1.3.0: "Close after travel"
    float       = { open = { true }, pos = nil, drag = nil, moved = false },
    note        = nil, -- { text, at }: short message after a refused Refresh
    selected    = {},  -- [tab] = row id (session only)
    activeTab   = nil, -- tab shown this frame
    activeList  = nil, -- its filtered list
}

W.handlers = {} -- onError(text)

function W.init(deps)
    D = deps
    D.widgets = D.widgets or require('port.ui.widgets')
    D.widgets.init(D.theme)
    D.maps    = D.maps or require('port.maps')
    D.mapview = D.mapview or require('port.ui.mapview')
    D.barbutton = D.barbutton or require('port.ui.barbutton')
    D.mapview.init({ maps = D.maps, catalog = D.catalog, zone = D.zone, theme = D.theme, rows = D.rows, pref = W.pref, setPref = W.setPref, fits = W.sameLineIfFits })

    -- rc.2: the settings library switched to another character's file (or to
    -- the logged-out defaults): drop the previous character's runtime state.
    if type(D.config.onChange) == 'function' then
        D.config.onChange(function ()
            W.resetCharacterState()
        end)
    end
end

-----------------------------------------------------------------------------
-- Selection (session only; cleared on logout / character change / unload)
-----------------------------------------------------------------------------

function W.select(tab, id)
    S.selected[tab] = id
end

function W.selection(tab)
    return S.selected[tab]
end

-- Sets the search text (tests and future commands; the UI types into it).
function W.setSearch(text)
    S.search[1] = tostring(text or '')
end

function W.resetSelection()
    S.selected   = {}
    S.activeTab  = nil
    S.activeList = nil

    if D.mapview ~= nil then
        D.mapview.reset()
    end
end

-- Matches on BOTH category and id (ids collide across categories, which
-- matters on the mixed Favorites list).
local function findItem(list, tab, id)
    if id == nil or list == nil then
        return nil
    end

    for _, item in ipairs(list) do
        if item.row.tab == tab and item.row.id == id then
            return item
        end
    end

    return nil
end

-- The real (category, id) of a tab's selection. On 'fav' the selection is
-- the composite key '<tab>:<id>'; elsewhere it is the row id of that tab.
function W.resolveSelection(tab)
    local sel = S.selected[tab]

    if sel == nil then
        return nil, nil
    end

    if tab == 'fav' then
        local realTab, idText = string.match(tostring(sel), '^(%a%a):(%d+)$')

        if realTab == nil then
            return nil, nil
        end

        return realTab, tonumber(idText)
    end

    return tab, sel
end

-- Everything the footer shows for a tab, from its selection and the
-- currently visible (filtered) list. No side effects. On 'fav' everything
-- (methods, price, unlock, command, travel) uses the real category.
function W.footerModel(tab, list)
    local realTab, id = W.resolveSelection(tab)
    local row  = (realTab ~= nil) and D.catalog.get(realTab, id) or nil
    local item = findItem(list, realTab, id)

    if realTab == nil then
        realTab = (tab ~= 'fav') and tab or nil
    end

    -- `item and item.unlocked` keeps false as false (locked) and gives nil
    -- only when the row is not visible.
    local unlocked = nil

    if item ~= nil then
        unlocked = item.unlocked
    end

    local zoneId = D.zone.current()
    local here   = row ~= nil and zoneId ~= nil and row.zone == zoneId
    -- realTab is nil only on 'fav' with nothing selected: canSubmit then
    -- reports "Select a destination." (row is nil) and nothing is priced.
    local method = D.travel.method(realTab)
    local quote  = D.travel.quote(realTab, row, zoneId, method)

    local blocked = D.travel.isBlocked()
    local ok, reason = D.travel.canSubmit(realTab, row, unlocked, {
        visible = item ~= nil,
        here    = here,
        zoning  = D.zone.inProgress(),
        busy    = D.protocol.isBusy(),
        pending = blocked,
    })

    if not ok and blocked and row ~= nil and item ~= nil and unlocked == true then
        reason = D.travel.blockReason() or reason
    end

    local command = nil

    if ok then
        command = D.travel.commandFor(realTab, row, method)

        if command == nil then
            ok, reason = false, D.travel.commandProblem(realTab, row, method) or 'This destination is not valid.'
        end
    end

    return {
        tab      = realTab, -- the real category (never 'fav')
        view     = tab,     -- the window tab the footer belongs to
        row      = row,
        unlocked = unlocked,
        method   = method,
        quote    = quote,
        price    = D.travel.priceText(quote),
        low      = ok and D.travel.lowBalance(quote) or false,
        ok       = ok,
        reason   = reason,
        command  = command,
    }
end

function W.isOpen()
    return S.open[1] == true
end

-- Opens the window, optionally on a tab (also saved as the last tab), or with
-- 'map' on the player's own place on the map.
function W.open(tab)
    if tab == 'map' then
        D.mapview.showPlayer()
    elseif tab ~= nil then
        W.setPref('tab', tab)
    end

    S.open[1] = true
end

-- 1.4.0: a destination clicked on the map becomes the list's selection. The
-- Favorites tab keeps it when it is a favourite; else its own tab is shown.
function W.selectOnMap(row)
    if W.pref('tab') == 'fav' and D.config.isFavourite(row.tab, row.id) then
        S.selected.fav = D.rows.key(row)
    else
        W.setPref('tab', row.tab)
        S.selected[row.tab] = row.id
    end

    D.rows.scrollTo(D.rows.key(row))
end

function W.close()
    S.open[1] = false
end

function W.toggle()
    if W.isOpen() then
        W.close()
    else
        W.open()
    end
end

-----------------------------------------------------------------------------
-- Header
-----------------------------------------------------------------------------

W.NOTE_MS = 5000

local function statusLine(now)
    local c = D.theme.colors

    if D.zone.inProgress() then
        return 'Zone change in progress...', c.muted
    end

    if D.protocol.isBusy() then
        return 'Synchronizing...', c.muted
    end

    if S.note ~= nil and (now - S.note.at) < W.NOTE_MS then
        return S.note.text, c.muted
    end

    local st = D.model.status()

    if st.text ~= nil then
        return st.text, st.bad and c.bad or c.ok
    end

    if not D.model.hasData() then
        return 'Waiting for sync. Press Refresh.', c.muted
    end

    return 'Synchronized.', c.ok
end

-- Width of the rest of the current line (or nil when unknown).
local function remainingWidth()
    local ok, w = pcall(imgui.GetContentRegionAvail)

    if ok and type(w) == 'table' then
        w = w[1] or w.x
    end

    return (ok and type(w) == 'number') and w or nil
end

local function textW(text)
    local ok, w = pcall(imgui.CalcTextSize, text)

    if ok and type(w) == 'table' then
        w = w[1] or w.x
    end

    return (ok and type(w) == 'number') and w or #text * 7
end

-- Continues the current line and moves the cursor so that `width` pixels end
-- at the right edge; when the line is too full, starts a new line instead
-- (narrow windows, large scales). Returns true when it stayed on the line.
local function rightAligned(width)
    imgui.SameLine()

    local avail = remainingWidth()

    if avail == nil then
        return true
    end

    if avail < width then
        imgui.NewLine()
        avail = remainingWidth() or width
    end

    local x = imgui.GetCursorPosX()
    imgui.SetCursorPosX(x + math.max(0, avail - width))
    return true
end

-- Continues the current line when `width` pixels still fit, else starts a
-- new line (so nothing overflows at small window sizes or large scales).
local function sameLineIfFits(width)
    imgui.SameLine()

    local avail = remainingWidth()

    if avail ~= nil and avail < width then
        imgui.NewLine()
    end
end

W.sameLineIfFits = sameLineIfFits

local function buttonW(label)
    return textW(label) + 2 * D.theme.s(6)
end

-- Applies a UI preference: saved per character when a character is logged
-- in; otherwise kept for this session only (the settings library refuses
-- writes before login).
local function setPref(key, value)
    if D.config.persistable() then
        D.config.set(key, value)
        S.override[key] = nil
    else
        S.override[key] = value
    end
end

-- rc.2: session-only overrides apply ONLY while no character is logged in.
-- As soon as a character's settings are active they are authoritative, so a
-- choice made before login can never replace a character's saved theme,
-- scale, filter or floating-button setting (and is never saved to it).
local function pref(key)
    if not D.config.persistable() then
        local v = S.override[key]

        if v ~= nil then
            return v
        end
    end

    return D.config.get(key)
end

W.pref = pref
W.setPref = setPref

-- rc.2: forget all runtime per-character UI state: pre-login overrides and
-- the floating button's unsaved position and drag. Called whenever the
-- settings library switches files (login, logout, character switch) and on
-- a session reset, so the next character starts from its OWN saved values.
function W.resetCharacterState()
    S.override    = {}
    S.float.pos   = nil
    S.float.drag  = nil
    S.float.moved = false
    S.split       = nil
end

-- Theme dots (Classic, Squad, Crimson) and the "UI" options button.
local function drawThemeControls()
    local th     = D.theme
    local size   = imgui.GetTextLineHeight()
    local gap    = th.s(3)
    local uiW    = textW('Options') + th.s(12) -- 1.3.0: "Options" (was "UI"), as in the Squads menu and Gambits
    local width  = 3 * size + 2 * gap + th.s(8) + uiW

    rightAligned(width)

    for i, name in ipairs(th.ORDER) do
        if i > 1 then
            imgui.SameLine(0, gap)
        end

        local clicked, hovered = D.widgets.dot('##port_theme_' .. name, size, th.THEMES[name].dot, th.current == name)

        if hovered then
            imgui.SetTooltip(th.NAMES[name] .. ' theme')
        end

        if clicked then
            setPref('theme', name)
            th.use(name)

            -- 1.3.0: the character's shared choice too (Squads menu, Gambits), only for a logged-in character
            if D.shared ~= nil and D.config.persistable() then
                pcall(D.shared.pick, name)
            end
        end
    end

    imgui.SameLine(0, th.s(8))

    if imgui.SmallButton('Options##port_options_btn') then
        imgui.OpenPopup('##port_options')
    end

    if imgui.IsItemHovered() then
        imgui.SetTooltip('Size, close after travel and the Port button (sort: click a column header)')
    end
end

W.SCALE_STEP = 10
W.BUTTON_TIPS = {
    row    = 'Beside Squads, Gambits and Trove. Without the Squads menu it stands on its own.',
    own    = 'A button of its own. Drag it to move it.',
    hidden = 'No button. /port opens the window.',
}

-- Options popover: UI scale and the Port button.
local function drawOptions()
    D.rows.guarded(imgui.BeginPopup('##port_options'), function ()
        local th    = D.theme
        local scale = tonumber(pref('scale')) or 100

        imgui.TextColored(th.colors.gold, 'UI scale')
        imgui.SameLine()

        imgui.BeginDisabled(scale <= 70)
        D.rows.guarded(true, function ()
            if imgui.SmallButton('-##port_scale_down') then
                setPref('scale', math.max(70, scale - W.SCALE_STEP))
            end
        end, imgui.EndDisabled)

        imgui.SameLine()
        imgui.Text(string.format('%d%%', scale))
        imgui.SameLine()

        imgui.BeginDisabled(scale >= 200)
        D.rows.guarded(true, function ()
            if imgui.SmallButton('+##port_scale_up') then
                setPref('scale', math.min(200, scale + W.SCALE_STEP))
            end
        end, imgui.EndDisabled)

        imgui.SameLine()

        if imgui.SmallButton('100%##port_scale_reset') then
            setPref('scale', 100)
        end

        imgui.TextDisabled('70% - 200%, saved per character.')

        if th.fontScaling == false then
            imgui.TextColored(th.colors.bad, 'Text size could not be scaled here; sizes still scale.')
        end

        imgui.Separator()

        -- 1.4.0: with the other buttons, separate or hidden
        imgui.TextColored(th.colors.gold, 'Port button')

        for _, mode in ipairs(W.BUTTON_MODES) do
            imgui.SameLine()

            if imgui.RadioButton(W.BUTTON_NAMES[mode] .. '##port_button_' .. mode, W.buttonMode() == mode) then
                W.setButtonMode(mode)
            end

            if imgui.IsItemHovered() then
                imgui.SetTooltip(W.BUTTON_TIPS[mode])
            end
        end

        if pref('button') == true then
            imgui.SameLine()

            if imgui.SmallButton('Reset position##port_float_reset') then
                D.config.resetButtonPos()
                S.float.pos = nil
            end
        end

        imgui.Separator()

        -- 1.3.0 (Discord "port autohide"): close the window once the server accepted a trip
        S.closeBuf[1] = pref('close_after_travel') == true

        if imgui.Checkbox('Close after travel##port_close_after', S.closeBuf) then
            setPref('close_after_travel', S.closeBuf[1] == true)
        end

        if imgui.IsItemHovered() then
            imgui.SetTooltip('Closes Port when a trip is accepted. A refused trip keeps it open, so you can read why.')
        end

        imgui.TextDisabled('Theme: ' .. th.NAMES[th.current] .. ' (dots at the top right; shared with the Squads menu and Gambits)')
    end, imgui.EndPopup)
end

W.EXPANSIONS = { 'all', 'base', 'roz', 'cop', 'toau' }

function W.expansionLabel(key)
    if key == 'all' or key == nil then
        return 'All expansions'
    end

    return D.catalog.expansionLabel(key)
end

-- Expansion filter (one compact combo, right-aligned on the status line).
local function drawExpansionFilter()
    local current = pref('expansion') or 'all'
    local widest  = 0

    for _, key in ipairs(W.EXPANSIONS) do
        widest = math.max(widest, textW(W.expansionLabel(key)))
    end

    local width = widest + imgui.GetFrameHeight() + D.theme.s(16)

    rightAligned(width)
    imgui.SetNextItemWidth(width)

    D.rows.guarded(imgui.BeginCombo('##port_expansion', W.expansionLabel(current)), function ()
        for _, key in ipairs(W.EXPANSIONS) do
            if imgui.Selectable(W.expansionLabel(key) .. '##port_exp_' .. key, key == current) then
                setPref('expansion', key)
            end
        end
    end, imgui.EndCombo)

    if imgui.IsItemHovered() then
        imgui.SetTooltip('Show destinations of one expansion only')
    end
end

local function drawHeader(now)
    local busy = D.protocol.isBusy()

    -- Refresh = manual sync through the existing controller (disabled while
    -- a sync is queued, sent or arriving).
    imgui.BeginDisabled(busy)
    D.rows.guarded(true, function ()
        if imgui.Button('Refresh') and not busy then
            local ok, why = D.syncctl.request('manual', now)

            if ok then
                S.note = nil
            else
                S.note = { text = 'A sync is already in progress (' .. tostring(why) .. ').', at = now }
            end
        end
    end, imgui.EndDisabled)

    sameLineIfFits(D.theme.s(220))
    imgui.SetNextItemWidth(D.theme.s(220))
    imgui.InputTextWithHint('##port_search', 'Search all tabs', S.search, 64)

    if S.search[1] ~= '' then
        sameLineIfFits(buttonW('Clear'))

        if imgui.Button('Clear') then
            S.search[1] = ''
        end
    end

    sameLineIfFits(imgui.GetFrameHeight() + D.theme.s(8) + textW('Only what I can use'))
    S.only[1] = D.config.get('only_usable') == true

    if imgui.Checkbox('Only what I can use', S.only) then
        D.config.set('only_usable', S.only[1] == true)
    end

    drawThemeControls()
    drawOptions()

    local text, color = statusLine(now)
    imgui.AlignTextToFramePadding()
    imgui.TextColored(color, text)
    drawExpansionFilter()
    imgui.Separator()
end
-----------------------------------------------------------------------------
-- Tabs
-----------------------------------------------------------------------------

-- Height reserved below the list and the map: separator, selection line, Pay-with
-- line, Teleport line.
function W.footerHeight()
    return imgui.GetTextLineHeightWithSpacing() + 2 * imgui.GetFrameHeightWithSpacing() + D.theme.s(8)
end

-- The tabs as buttons, on as many lines as the left side needs (an ImGui tab
-- bar would hide the last ones when it is narrow). Returns the tab shown.
local function drawTabButtons(lists, filtering)
    local c       = D.theme.colors
    local current = pref('tab') or 'hp'

    for i, t in ipairs(W.TABS) do
        local tab, label = t[1], t[2]

        if filtering then
            label = string.format('%s (%d)', label, #lists[tab])
        end

        if i > 1 then
            sameLineIfFits(buttonW(label))
        end

        local on = tab == current

        D.rows.withColors({
            { ImGuiCol_Button,        on and c.tabSel or c.header },
            { ImGuiCol_ButtonHovered, D.theme.times(c.tabSel, 1.25) },
            { ImGuiCol_ButtonActive,  c.tabSel },
        }, function ()
            if imgui.Button(label .. '###port_tab_' .. tab) and not on then
                setPref('tab', tab)
            end
        end)
    end

    return current -- a click shows the other tab from the next frame
end

local function drawList(query, only, now, expansion, filtering)
    local lists = {}
    local sort  = pref('sort') or 'catalog'

    if string.sub(sort, 1, 9) == 'expansion' then
        sort = 'catalog' -- 1.4.0: saved in 1.3.0; there is no such column any more
    end

    for _, t in ipairs(W.TABS) do
        lists[t[1]] = D.rows.list(t[1], query, only, now, expansion, sort)
    end

    local tab  = drawTabButtons(lists, filtering)
    local list = lists[tab]

    S.activeTab, S.activeList = tab, list

    local emptyText = nil

    if tab == 'fav' and #D.config.favourites() == 0 then
        emptyText = W.FAV_EMPTY
    end

    local clicked, starRow, newSort = D.rows.draw(tab, list, 0, S.selected[tab], emptyText, sort)

    -- 1.3.0: a column header was clicked: the new order, saved per character
    if newSort ~= nil then
        setPref('sort', newSort)
    end

    if starRow ~= nil then
        -- Star toggle (config validates; refused before login).
        D.config.setFavourite(starRow.tab, starRow.id, not D.config.isFavourite(starRow.tab, starRow.id))
    elseif clicked ~= nil then
        S.selected[tab] = clicked

        local realTab, id = W.resolveSelection(tab)
        D.mapview.show(D.catalog.get(realTab, id))
    end
end

W.MAP_MIN = 300 -- unscaled least width of the map

-- Least width of the list: a long name with its number still shows beside the status.
function W.listMin()
    return textW("Southern San d'Oria #1 (E)") + D.rows.statusWidth() + D.rows.starSize() + D.theme.s(40)
end

-- The edge between the list and the map; dragging it is saved per character,
-- a double click lets the window's shape decide again.
local function drawEdge(leftW, width, total, height)
    imgui.InvisibleButton('##port_split', { width, height })

    local active, hovered = imgui.IsItemActive() == true, imgui.IsItemHovered() == true
    local x, y = D.widgets.vec(imgui.GetItemRectMin())

    if hovered and type(imgui.IsMouseDoubleClicked) == 'function' and imgui.IsMouseDoubleClicked(0) then
        S.split, S.edgeReset = nil, true
        setPref('list_share', 0)
    elseif active and S.edgeReset then
        S.split = nil -- the second press of the double click is no drag
    elseif active then
        local mx = D.widgets.vec(imgui.GetMousePos())
        S.split = math.max(0.2, math.min(0.8, (mx - (x - leftW) - width / 2) / total))
    elseif S.split ~= nil then
        setPref('list_share', S.split)
        S.split = nil
    end

    if not active then
        S.edgeReset = nil
    end

    if hovered and not active then
        imgui.SetTooltip('Drag: more room for the list or the map. Double-click: automatic.')
    end

    if active or hovered then
        imgui.GetWindowDrawList():AddRectFilled({ x + width * 0.3, y }, { x + width * 0.7, y + height }, D.theme.u32(D.theme.colors.gold), 0)

        if type(imgui.SetMouseCursor) == 'function' and ImGuiMouseCursor_ResizeEW ~= nil then
            pcall(imgui.SetMouseCursor, ImGuiMouseCursor_ResizeEW)
        end
    end
end

-- One side. EndChild() belongs to every BeginChild(), whatever it returned.
local function pane(id, width, height, body)
    local shown = imgui.BeginChild(id, { width, height }, ImGuiChildFlags_None or 0,
        bit.bor(ImGuiWindowFlags_NoScrollbar, ImGuiWindowFlags_NoScrollWithMouse))

    D.rows.guarded(true, function ()
        if shown ~= false then
            body()
        end
    end, imgui.EndChild)
end

local function drawMiddle(now)
    local s         = D.theme.s
    local query     = S.search[1] or ''
    local expansion = pref('expansion') or 'all'
    local only      = D.config.get('only_usable') == true
    local filtering = D.catalog.normalize(query) ~= '' or expansion ~= 'all'

    S.activeTab, S.activeList = nil, nil

    local w, h  = D.widgets.vec(imgui.GetContentRegionAvail())
    local edge  = s(8)
    local half  = (w - edge) / 2
    local share = S.split or pref('list_share') or 0
    local left

    h = math.max(h - W.footerHeight(), s(80))

    if share > 0 then
        left = w * share
    else
        -- The map is square, so it gets the width that its height can use; the list takes the rest.
        left = w - edge - (h - imgui.GetFrameHeightWithSpacing())
    end

    left = math.floor(math.max(math.min(W.listMin(), w * 0.6), math.min(w - edge - math.min(s(W.MAP_MIN), half), left)))

    pane('##port_left', left, h, function ()
        drawList(query, only, now, expansion, filtering)
    end)

    imgui.SameLine(0, 0)
    drawEdge(left, edge, w, h)
    imgui.SameLine(0, 0)

    pane('##port_right', w - left - edge, h, function ()
        local realTab, id = W.resolveSelection(S.activeTab)
        local row = realTab ~= nil and D.catalog.get(realTab, id) or nil
        local picked = D.mapview.draw(D.rows.list('map', query, only, now, expansion), row and D.rows.key(row))

        if picked ~= nil then
            W.selectOnMap(picked)
        end
    end)
end

-----------------------------------------------------------------------------
-- Footer (Milestone 5A: preview only)
-----------------------------------------------------------------------------

local function brighter(col, f)
    return { math.min(col[1] * f, 1), math.min(col[2] * f, 1), math.min(col[3] * f, 1), col[4] }
end

local function contentWidth()
    local ok, w = pcall(imgui.GetContentRegionAvail)

    if ok and type(w) == 'table' then
        w = w[1] or w.x
    end

    return (ok and type(w) == 'number') and w or nil
end

local function drawFooter(now)
    local c = D.theme.colors

    imgui.Separator()

    local tab = S.activeTab

    if tab == nil then
        imgui.TextDisabled('Select a destination.')
        return
    end

    local f = W.footerModel(tab, S.activeList)

    -- Line 1: selection
    if f.row ~= nil then
        local text = 'Selected: ' .. D.rows.displayName(f.row)
        local secondary = D.rows.secondaryText(f.row, true)

        if secondary ~= nil then
            text = text .. '  ' .. secondary
        end

        imgui.Text(D.rows.fitText(text, contentWidth()))
    else
        imgui.TextDisabled('Select a destination.')
    end

    -- Line 2: Pay with + balances
    imgui.AlignTextToFramePadding()
    imgui.Text('Pay with:')

    local balances = {}
    local payTab   = f.tab -- the real category (Favorites resolve to it)

    if payTab == nil then
        imgui.SameLine()
        imgui.TextDisabled('select a destination')
    else
        for _, m in ipairs(D.travel.methodsFor(payTab)) do
            sameLineIfFits(imgui.GetFrameHeight() + D.theme.s(8) + textW(D.travel.METHOD_LABEL[m]))

            if imgui.RadioButton(D.travel.METHOD_LABEL[m] .. '##port_pay_' .. tab .. '_' .. m, f.method == m) then
                D.travel.setMethod(payTab, m)
            end

            balances[#balances + 1] = D.travel.balanceText(m) .. ' ' .. D.travel.CURRENCY[m]
        end
    end

    if #balances > 0 then
        local have = 'You have: ' .. table.concat(balances, ' / ')
        sameLineIfFits(textW(have))
        imgui.TextDisabled(D.rows.fitText(have, remainingWidth()))
    end

    -- Line 3: Teleport
    local label = 'Teleport'

    if f.price ~= nil then
        label = label .. '  -  ' .. f.price
    end

    local colors

    if f.low then
        -- P4: dimmed but still clickable; the server re-checks the balance.
        colors = { { ImGuiCol_Button, c.button }, { ImGuiCol_ButtonHovered, brighter(c.button, 1.25) },
                   { ImGuiCol_ButtonActive, brighter(c.button, 1.40) }, { ImGuiCol_Text, c.muted } }
    else
        colors = { { ImGuiCol_Button, c.goGold }, { ImGuiCol_ButtonHovered, brighter(c.goGold, 1.15) },
                   { ImGuiCol_ButtonActive, brighter(c.goGold, 1.25) }, { ImGuiCol_Text, c.goText } }
    end

    imgui.BeginDisabled(not f.ok)
    D.rows.guarded(true, function ()
        D.rows.withColors(colors, function ()
            if imgui.Button(label .. '###port_teleport') and f.ok and f.command ~= nil then
                -- Explicit user action: the only place a trip is requested.
                local sent, why = D.travel.go(f.tab, f.row.id, f.method)

                if not sent then
                    S.note = { text = tostring(why), at = now }
                end
            end
        end)

        if f.low and imgui.IsItemHovered() then
            imgui.SetTooltip('Your last known balance looks too low; the server checks again.')
        end
    end, imgui.EndDisabled)

    local hint = (not f.ok and f.reason ~= nil) and f.reason or 'The server checks the unlock and your balance.'
    sameLineIfFits(textW(hint))

    local shown = D.rows.fitText(hint, remainingWidth())
    imgui.TextColored(c.muted, shown)

    if shown ~= hint and imgui.IsItemHovered() then
        imgui.SetTooltip(hint)
    end
end

-----------------------------------------------------------------------------
-- Render
-----------------------------------------------------------------------------

local function report(err)
    local text = tostring(err)

    if S.reported[text] then
        return
    end

    S.reported[text] = true

    if type(W.handlers.onError) == 'function' then
        pcall(W.handlers.onError, text)
    end
end

-- Error unwinding (every step is reached whatever fails before it):
--   1. theme push, window setup, Begin() and the body run under one pcall;
--      `began` is set only after Begin() returned;
--   2. End() runs (under pcall) exactly when Begin() returned - also when
--      the body failed - and never after a failed Begin();
--   3. the theme token is popped (under pcall) whenever a token exists;
--   4. any failure closes the window and is reported once.
-- Applies the per-character theme and scale (cheap; every frame, so changes
-- and character switches take effect at once without a reload).
-- 1.3.0: the character's shared theme (the Squads menu's and Gambits' ui.cfg, port/shared_ui.lua) wins while the
-- player has picked one; without it Port's own saved theme is used, as before. Only for a logged-in character.
function W.applySettings(now)
    local shared = nil

    if D.shared ~= nil and D.config.persistable() then
        local ok, th = pcall(D.shared.poll, now)
        shared = ok and th or nil
    end

    D.theme.use(shared or pref('theme'))
    D.theme.setScale(pref('scale'))
end

-----------------------------------------------------------------------------
-- The separate button (1.2.0; 1.4.0: in the style of the Squads menu's row)
-----------------------------------------------------------------------------

W.FLOAT_DEFAULT = { 40, 300 } -- unscaled default position (top-left area)
W.FLOAT_DRAG_PX = 4           -- movement before a press counts as a drag

-- Current floating-button position (screen pixels).
function W.floatPos()
    if S.float.pos ~= nil then
        return S.float.pos[1], S.float.pos[2]
    end

    local x, y = D.config.buttonPos()

    if x ~= nil then
        return x, y
    end

    return W.FLOAT_DEFAULT[1], W.FLOAT_DEFAULT[2]
end

-- One frame of the button. Clicking toggles the main window;
-- dragging moves it and saves the position per character on release.
-- The window never takes keyboard focus or navigation and is not saved to
-- imgui.ini; when the setting is off nothing at all is drawn.
local function drawFloatBody(now)
    local th = D.theme
    local w, h = D.barbutton.size(th)
    local withPicture = D.barbutton.picture() ~= nil

    local pressed = imgui.Button((withPicture and '' or 'Port') .. '##port_float_btn', { w, h })
    local active  = imgui.IsItemActive()

    if withPicture then
        local x, y = D.widgets.vec(imgui.GetItemRectMin())
        D.barbutton.face(imgui, th, x, y, w, 'Port')
    end

    if imgui.IsItemHovered() and not active then
        imgui.SetTooltip('Port: click to open or close, drag to move   (Options: put it with the other buttons, or hide it)')
    end

    if active then
        local dx, dy = D.widgets.vec(imgui.GetMouseDragDelta(0))

        if S.float.drag == nil then
            local x, y = W.floatPos()
            S.float.drag = { x = x, y = y }
        end

        if math.abs(dx) >= W.FLOAT_DRAG_PX or math.abs(dy) >= W.FLOAT_DRAG_PX then
            S.float.moved = true
        end

        if S.float.moved then
            S.float.pos = { S.float.drag.x + dx, S.float.drag.y + dy }
        end
    end

    if pressed and not S.float.moved then
        W.toggle()
    end

    if not active and S.float.drag ~= nil then
        if S.float.moved and D.config.persistable() then
            -- Saved to the CURRENT character; from now on the saved value is
            -- used, so no runtime position can leak to another character.
            local x, y = W.floatPos()
            D.config.setButtonPos(x, y)
            S.float.pos = nil
        end
        -- Before login the moved position stays for this session only.

        S.float.drag  = nil
        S.float.moved = false
    end
end

-- 1.4.0: where the button is: 'row' (beside Squads, Gambits and Trove, drawn by the Squads menu), 'own' or 'hidden'.
W.BUTTON_MODES = { 'row', 'own', 'hidden' }
W.BUTTON_NAMES = { row = 'With the other buttons', own = 'Separate', hidden = 'Hidden' }

function W.buttonMode()
    if pref('button') == true then
        return 'own'
    end

    return pref('button_row') ~= false and 'row' or 'hidden'
end

function W.setButtonMode(mode)
    setPref('button', mode == 'own')
    setPref('button_row', mode == 'row')
end

-- Port draws the button itself when it is separate, and when it belongs in the row but no Squads menu is there.
function W.drawsButton(now)
    local mode = W.buttonMode()
    return mode == 'own' or (mode == 'row' and D.presence ~= nil and D.presence.alone(now))
end

local function pushFloatStyle(token)
    local colors, vars = D.barbutton.style(D.theme, W.isOpen())

    for _, item in ipairs(colors) do
        if item[1] ~= nil then
            imgui.PushStyleColor(item[1], item[2])
            token.colors = token.colors + 1
        end
    end

    for _, item in ipairs(vars) do
        if item[1] ~= nil then
            imgui.PushStyleVar(item[1], item[2])
            token.vars = token.vars + 1
        end
    end
end

function W.renderButton(now)
    if not W.drawsButton(now) then
        S.float.drag, S.float.moved = nil, false
        return
    end

    local token, began = nil, false

    local ok, err = pcall(function ()
        token = D.theme.push()

        if not token.ok then
            error('theme push failed', 0)
        end

        pushFloatStyle(token)

        local x, y = W.floatPos()
        imgui.SetNextWindowPos({ x, y }, ImGuiCond_Always)

        local flags = bit.bor(ImGuiWindowFlags_NoTitleBar, ImGuiWindowFlags_NoResize, ImGuiWindowFlags_NoScrollbar,
            ImGuiWindowFlags_NoCollapse, ImGuiWindowFlags_AlwaysAutoResize, ImGuiWindowFlags_NoFocusOnAppearing,
            ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoSavedSettings, ImGuiWindowFlags_NoMove,
            ImGuiWindowFlags_NoScrollWithMouse)

        S.float.open[1] = true
        local visible = imgui.Begin('###port_float', S.float.open, flags)
        began = true

        if visible then
            drawFloatBody(now)
        end
    end)

    if began then
        local okEnd, errEnd = pcall(imgui.End)

        if not okEnd and ok then
            ok, err = false, errEnd
        end
    end

    if token ~= nil then
        local okPop, errPop = pcall(D.theme.pop, token)

        if not okPop and ok then
            ok, err = false, errPop
        end
    end

    if not ok then
        report(err)
    end
end

function W.render(now)
    W.applySettings(now)
    W.renderButton(now)

    if not S.open[1] then
        if D.maps.cached() > 0 then
            D.maps.release() -- 1.4.0: no map picture stays in memory while Port is closed
        end

        return
    end

    local token = nil
    local began = false

    local ok, err = pcall(function ()
        local s = D.theme.s

        token = D.theme.push()

        if not token.ok then
            error('theme push failed', 0)
        end

        imgui.SetNextWindowSize({ s(1060), s(590) }, ImGuiCond_FirstUseEver)
        -- Minimum size grows with the scale (1.4.0: 700 x 480 at 100 %, was 480 x 300: room for the map).
        imgui.SetNextWindowSizeConstraints({ s(700), s(480) }, { FLT_MAX, FLT_MAX })

        local visible = imgui.Begin('Port', S.open, ImGuiWindowFlags_None)
        began = true

        if visible then
            drawHeader(now)
            drawMiddle(now)
            drawFooter(now)
        end
    end)

    if began then
        local okEnd, errEnd = pcall(imgui.End)

        if not okEnd and ok then
            ok, err = false, errEnd
        end
    end

    if token ~= nil then
        local okPop, errPop = pcall(D.theme.pop, token)

        if not okPop and ok then
            ok, err = false, errPop
        end
    end

    if not ok then
        S.open[1] = false
        report(err)
    end
end

return W
