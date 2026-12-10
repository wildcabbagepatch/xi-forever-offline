--[[
XITrove client: requests, answers and the state the window shows. Pure Lua (no game, no ImGui): everything it needs
from the game comes in through `deps`, so the same code runs in the tests.

  deps = {
    protocol   = require('protocol'),
    now        = function() -> seconds (monotonic),
    time       = function() -> os.time(),
    send       = function(line),                 -- queue one chat line ("/say !trove ...")
    input_open = function() -> bool,             -- the chat input is open (never send then)
    character  = function() -> name or nil,      -- the logged-in character
    engaged    = function() -> bool or nil,      -- optional: only to ask the server again when it changes
    inventory  = { max = function() -> n, get = function(slot) -> { id, count, extra (48 hex chars or nil), flags } or nil },
    store      = { load = function(char, scope) -> record or nil, save = function(char, record) -> ok (record.scope names
                   the file), clear = function(char, scope), has = function(char) -> bool (optional: is there any note) },
    item_name  = function(id) -> text,           -- optional
    random     = function(n) -> 1..n,            -- optional (math.random)
  }

Rules this file keeps (the server stays the authority for everything else):
  * One chat line at a time, at least `interval` seconds apart; one request in flight; an answer counts only when it is
    complete (protocol.lua).
  * Reading requests (info, page, item, inv, stat) may be sent again. A deposit or withdrawal is NEVER sent again by
    itself: without a clear answer it becomes "unresolved", transfers stop, and the server is asked what became of that
    exact request id (stat). Only when the server says it never saw it may the player send it again - the same request
    id, the same words.
  * A deposit or withdrawal is written to the store before it is sent, and removed only when its outcome is known. A
    record found at start-up (the addon was reloaded, the game closed) is resolved the same way before anything else.
  * A record belongs to one world and one character: the server names both in every "info" answer (scope), the record
    is stored under that scope, and it is only ever looked for, asked about, sent again or cancelled under the same
    scope. Until the server has named itself (again, after every change of area or login) nothing but "info" is sent.
  * Cancelling is done by the server ("void"): it writes the request id down and refuses it from then on, so a line
    that arrives late cannot carry the transfer out after all.
  * A deposit is sent only for the stack the player selected: what the game client shows in that slot must still be
    what was selected, and must equal what the server sees there. The server's fingerprint of that view goes with the
    request, and the server checks it again.
]]

local C = {}

C.DEFAULTS = {
    interval    = 1.0,   -- s between two chat lines
    timeout     = 5.0,   -- s without (more of) an answer
    retries     = 2,     -- a reading request without an answer is sent again this often
    rejects     = 3,     -- a line the game refused to send is tried again this often
    backoff     = 1.25,
    maxInterval = 2.0,
    settle      = 2.0,   -- s after zoning in or logging in before the next line
    pageSize    = 20,
    catalogPage = 20,    -- rows asked for at a time while the whole trove is read (the server gives at most its own page size)
    bulkSize    = 200,   -- rows asked for at a time with the "rows" request (a server that does not know it: catalogPage and "page")
    catPatience = 3,     -- a request of the whole-trove reading is passed over at most this often by selections and "info"
    infoEvery   = 10.0,  -- s between two "info" refreshes while the window is open
    infoMax     = 120.0, -- ...growing to this while the server does not answer
    infoHold    = 5.0,   -- ...and put off this long after the server described a selected stack (a transfer may follow)
    statusFirst = 0.5,   -- s before the first status question for an unresolved transfer
    statusEvery = 6.0,   -- then every this many s, doubling up to statusMax
    statusMax   = 30.0,
    hideEcho    = true,
    direct      = true,  -- a plain stack is moved without asking the server about it first (it checks the transfer itself)
}

local B36 = '0123456789abcdefghijklmnopqrstuvwxyz'
local function base36(n)
    n = math.floor(math.abs(tonumber(n) or 0))
    local out = ''
    repeat
        local d = n % 36
        out = string.sub(B36, d + 1, d + 1) .. out
        n = (n - d) / 36
    until n < 1

    return out
end
C.base36 = base36

-- a record read back from disk is checked like any other input
local function valid_record(r, char, scope)
    if type(r) ~= 'table' or r.v ~= 2 or r.char ~= char or type(scope) ~= 'string' or r.scope ~= scope or type(r.reqid) ~= 'string' or not string.match(r.reqid, '^[%w_%-]+$')
        or #r.reqid > 32 or (r.op ~= 'put' and r.op ~= 'take' and r.op ~= 'merge' and r.op ~= 'move') or type(r.args) ~= 'table'
        or (r.op == 'merge' and #r.args ~= 1) or (r.op == 'move' and #r.args ~= 6)
        or (r.op ~= 'merge' and r.op ~= 'move' and (#r.args < 4 or #r.args > 6)) then
        return false
    end

    -- (2026-12-10) the bag a deposit came from: 0 / nothing = the inventory, else the Mog Satchel, Sack or Case
    if r.src ~= nil and r.src ~= 0 and r.src ~= 5 and r.src ~= 6 and r.src ~= 7 then
        return false
    end

    -- (squad bags) the place a deposit or withdrawal was made for: 0 / nothing = the trove, else a squad slot
    if r.bag ~= nil and (type(r.bag) ~= 'number' or r.bag < 0 or r.bag > 9 or r.bag ~= math.floor(r.bag)) then
        return false
    end

    for _, a in ipairs(r.args) do
        if not string.match(tostring(a), '^[%w_%-]+$') or #tostring(a) > 32 then
            return false
        end
    end

    return r.args[1] == r.reqid and type(r.qty) == 'number' and type(r.itemId) == 'number'
end

function C.new(deps)
    local P = deps.protocol
    local cfg = {}
    for k, v in pairs(C.DEFAULTS) do
        cfg[k] = v
    end

    for k, v in pairs(deps.config or {}) do
        if C.DEFAULTS[k] ~= nil and type(v) == type(C.DEFAULTS[k]) then
            cfg[k] = v
        end
    end

    local M = { cfg = cfg }
    local now = deps.now
    -- Timing counters for "/trove perf" (performance 1.2). Numbers only, kept in memory, nothing is written or sent.
    --   ops[op] = { n, wait (s in the queue before the line went out), answer (s from the line to the complete answer),
    --               maxWait, maxAnswer, lines (answer lines), maxLines }
    M.D = { ops = {}, transfers = 0, kept = 0, loads = 0, lastTransfer = nil, lastLoad = nil, lastSelect = nil, direct = 0, armed = 0, refused = {} }
    -- when the add-on's last line went out, when another command was last seen, when the area was entered (for the
    -- record of lines the game refused; times only)
    local T = { own = nil, other = nil, area = nil }
    local rnd = deps.random or math.random

    local S -- the state; reset() makes it
    local function reset()
        local catalogOn = S ~= nil and S.cat ~= nil and S.cat.on == true
        S = {
            -- the whole trove, read page after page (see "the whole trove" below). rows: every stored stack that has
            -- been read; loaded: rows is complete for revision rev; loading / got: a reading is under way
            cat = { on = catalogOn, rows = {}, loaded = false, loading = false, failed = false, rev = nil, got = 0 },
            queue = {}, cur = nil, owned = {}, said = {}, reject = nil,
            lastChat = -1000, gap = cfg.interval, paused = false, resumeAt = -1000, tagSeq = 0,
            avail = nil,          -- nil = usable, else the code why this character cannot use the trove
            scope = nil,          -- the world and character the server says it is (from "info")
            scopeFresh = false,   -- ...and it has said so since the last login or change of area
            info = nil, lastInfoAt = -1000,
            rows = {}, more = false, pageRev = nil, pages = { 0 }, pageLoaded = false,
            sel = nil, confirm = nil, pending = nil,
            armed = nil,          -- a press made before the server described the selection: { sel, op }
            mergeAsk = nil,       -- Merge Stacks was pressed and waits for the player's yes: { estimate }
            mergeOff = nil,       -- this server cannot merge (the code it answered): not offered in this session
            bag = 0,              -- (squad bags) the place the list shows: 0 = the trove, 1-9 = the bag of the mate in that slot
            bags = nil,           -- the character's mates and their bags, as the server listed them: { { slot, name, used, capacity } }
            bagMode = nil,        -- the character's own choice "mates use their bags" (shown only)
            bagInfo = nil,        -- how full the bag shown is: { slot, name, used, capacity }
            bagsOff = nil,        -- this server has no squad bags (the code it answered): not offered in this session
            src = 0,              -- (2026-12-10) where the left list comes from: 0 inventory, 5 Mog Satchel, 6 Mog Sack, 7 Mog Case
            srcs = nil,           -- ...the open bags the server takes a deposit from (its "srcs" answer); nil = not known yet
            srcsOff = nil,        -- ...this server takes deposits from the inventory only (the code it answered)
            allAsk = nil,         -- (Store all) pressed: the question is open: the plan (see store_all_plan)
            batch = nil,          -- (Store all) under way: one deposit after the other
            mergeAfter = nil,     -- (Store all) Merge Stacks follows once the list allows it: { untilAt }
            noDirect = {},        -- stacks whose direct transfer the server refused as stale / gone: asked about first from then on
            refused = {},         -- item id -> the code with which the server refuses that kind of item (this session)
            status = { text = '', level = 'muted' },
            open = false, engaged = nil,
            stats = { sent = 0, answers = 0, spoiled = 0, timeouts = 0, refused = 0, ignored = 0 },
        }
        M.S = S
    end
    reset()

    local function say(text, level)
        S.status = { text = text or '', level = level or 'muted' }
    end

    local function name_of(id)
        local ok, text = pcall(function() return deps.item_name and deps.item_name(id) end)
        return (ok and type(text) == 'string' and text ~= '') and text or ('item ' .. tostring(id))
    end

    -- ------------------------------------------------------------ requests
    local function key(op, args)
        local parts = { op }
        for _, a in ipairs(args or {}) do
            parts[#parts + 1] = tostring(a)
        end

        return table.concat(parts, ' ')
    end

    local function prepare(job)
        S.tagSeq = S.tagSeq + 1
        local tag = ''
        for _ = 1, 4 do
            local i = rnd(36)
            tag = tag .. string.sub(B36, i, i)
        end

        job.tag = tag .. base36(S.tagSeq % 1296)
        -- put, take, stat and void go out under the scope the server named last (never without one)
        -- (squad bags) a request about a bag goes out under the bag's own name, with the mate's slot in it
        local wireOp, wireArgs = P.wire(job.op, job.args, job.bag)
        local body, why = P.body(job.tag, wireOp, wireArgs, S.scopeFresh and S.scope or nil)
        if body == nil then
            return false, why
        end

        job.line, job.asm, job.state = P.line(body), P.assembler(job.tag), 'ready'
        return true
    end

    local function enqueue(op, args, kind, on_result, on_fail, front)
        local job = { op = op, args = args or {}, kind = kind or 'read', on_result = on_result, on_fail = on_fail, tries = 0,
                      rejects = 0, key = key(op, args), queuedAt = now() }
        -- (squad bags) what is read or moved is the place shown when the request is made
        job.bag = (P.BAG_OPS[op] ~= nil) and S.bag or 0
        if job.bag ~= 0 then
            job.key = job.key .. ' @' .. job.bag
        end
        if job.kind ~= 'mut' then
            -- the same question twice in a row is one question
            if S.cur and S.cur.key == job.key and S.cur.kind == job.kind then
                return S.cur
            end

            for _, q in ipairs(S.queue) do
                if q.key == job.key and q.kind == job.kind then
                    return q
                end
            end
        end

        if front then
            table.insert(S.queue, 1, job)
        else
            S.queue[#S.queue + 1] = job
        end

        return job
    end

    -- Which waiting request goes next (performance 1.2). Still one line at a time and one request in flight; only the
    -- order of what waits changes:
    --   1  a transfer, the status question about one, a cancellation
    --   2  the question about a stack the player selected (what a transfer needs before it can start)
    --   3  "info" and a single page
    --   4  the reading of the whole trove (kind 'cat')
    -- Within a class: first come, first served. So that "info" and the reading of the trove are never put off for
    -- good, a request of class 3 or 4 that was passed over cfg.catPatience times by selections goes before them
    -- (never before class 1).
    local CLASS = { mut = 1, stat = 1, cat = 4 }
    local function class_of(q)
        if q.selRead then
            return 2
        end

        local c = CLASS[q.kind] or 3
        if c >= 3 and (q.passed or 0) >= cfg.catPatience then
            return 1.5
        end

        return c
    end

    local function take_next()
        local best, bestClass
        for i, q in ipairs(S.queue) do
            local c = class_of(q)
            if bestClass == nil or c < bestClass then
                best, bestClass = i, c
            end
        end

        if bestClass == 2 then
            for i, q in ipairs(S.queue) do
                if i ~= best and class_of(q) >= 3 then
                    q.passed = (q.passed or 0) + 1
                end
            end
        end

        return table.remove(S.queue, best)
    end

    -- A request that was picked but whose line has not gone out yet (it waits for the second since the last line)
    -- gives way when something more urgent arrives meanwhile: it goes back to the head of the queue. A line that has
    -- been sent is never taken back - there is still exactly one request in flight.
    local function yield_ready()
        local cur = S.cur
        if cur == nil or cur.state ~= 'ready' or not S.scopeFresh then
            return
        end

        local mine = class_of(cur)
        for _, q in ipairs(S.queue) do
            if class_of(q) < mine then
                if mine >= 3 and class_of(q) == 2 then
                    cur.passed = (cur.passed or 0) + 1
                end

                cur.state = nil
                table.insert(S.queue, 1, cur)
                S.cur = nil
                return
            end
        end
    end

    local function busy_with(kind)
        if S.cur and S.cur.kind == kind then
            return true
        end

        for _, q in ipairs(S.queue) do
            if q.kind == kind then
                return true
            end
        end

        return false
    end

    -- ------------------------------------------------------------ what the answers mean
    local refresh_info, refresh_page, mark_unresolved, catalog_seed, scope_lost, refresh_bags
    local refresh_sources, batch_stop -- (2026-12-10: other bags, Store all)

    -- the first `n` of a list (the one page the window shows without the whole-trove reading)
    local function first(rows, n)
        local out = {}
        for i = 1, math.min(#rows, n) do
            out[i] = rows[i]
        end

        return out
    end

    local function unavailable(code)
        S.avail, S.rows, S.more, S.pageLoaded, S.sel, S.confirm = code, {}, false, false, nil, nil
        S.cat.rows, S.cat.loaded, S.cat.loading, S.cat.failed, S.cat.build, S.cat.rev, S.cat.got = {}, false, false, false, nil, nil, 0
        say(P.message(code), code == 'visitor' and 'muted' or 'bad')
    end

    -- The server has said which world and character it is. A different answer than before means another world or
    -- another account's character under the same name: nothing of the old one is kept or acted on. The note about an
    -- unfinished transfer is looked for under this scope only.
    local function adopt_scope(scope)
        if S.scope ~= nil and S.scope ~= scope then
            local char, open, lastChat, gap = S.char, S.open, S.lastChat, S.gap
            reset()
            S.char, S.open, S.lastChat, S.gap, S.lastInfoAt = char, open, lastChat, gap, now()
        end

        if S.scope == nil then
            S.scope = scope
            local ok, record = pcall(deps.store.load, S.char, scope)
            if ok and valid_record(record, S.char, scope) then
                -- a transfer from before the addon was reloaded or the game closed: its outcome is not known here
                record.state, record.checks, record.nextCheck = 'unresolved', 0, now()
                S.pending = record
                say('A transfer from your last session is being checked with the server.', 'warn')
            end
        end

        S.scopeFresh = true
    end

    -- Nothing but "info" is sent before the server has named itself. When it does not, what waited is given up (a
    -- transfer that waited was never sent: it becomes unresolved and is asked about later).
    local function fail_waiting()
        if S.scopeFresh then
            return
        end

        local waiting = S.queue
        S.queue = {}
        for _, q in ipairs(waiting) do
            if q.op == 'info' then
                S.queue[#S.queue + 1] = q
            elseif q.on_fail then
                q.on_fail('no scope')
            end
        end

        local p = S.pending
        if p and p.state == 'unresolved' then
            p.nextCheck = now() + cfg.statusEvery
        end
    end

    local function note_rev(rev)
        if type(rev) ~= 'number' then
            return
        end

        if S.info then
            S.info.rev = math.max(S.info.rev or 0, rev)
        end

        if S.pageLoaded and S.pageRev ~= nil and rev ~= S.pageRev then
            refresh_page() -- the trove changed since the page was read: read it again (the selection is kept by row id)
        end
    end

    refresh_info = function()
        S.lastInfoAt = now()
        enqueue('info', {}, 'read', function(r)
            S.infoGap = cfg.infoEvery
            if r.ok then
                adopt_scope(r.scope)
                local was = S.avail
                S.avail, S.info = nil, r
                -- (2026-12-03 evening) the server says whether this world has squad bags (level 3): below it nothing
                -- about bags is shown, not even the button (D15). nil = a server that does not say: as before.
                if r.bags == false then
                    S.bagsOff, S.bags = 'nobags', nil
                    if (S.bag or 0) ~= 0 then
                        M.set_bag(0)
                    end
                elseif r.bags == true and S.bagsOff == 'nobags' then
                    S.bagsOff = nil
                end

                if P.LOCKS[r.locked] then
                    say(P.message(r.locked), 'warn')
                elseif was ~= nil then
                    say('', 'muted')
                end

                if was ~= nil or not S.pageLoaded then
                    refresh_page()
                else
                    note_rev(r.rev)
                end
            elseif P.UNAVAILABLE[r.code] then
                unavailable(r.code)
                fail_waiting()
            else
                say(P.message(r.code), 'bad')
                fail_waiting()
            end
        end, function()
            -- a server that does not answer is asked less and less often (Refresh asks at once)
            S.lastInfoAt = now()
            S.infoGap = math.min(cfg.infoMax, (S.infoGap or cfg.infoEvery) * 2)
            say('No answer from the server. Press Refresh to try again.', 'bad')
            fail_waiting()
        end)
    end

    refresh_page = function()
        if S.avail ~= nil then
            return
        end

        local after = S.pages[#S.pages] or 0
        local place = S.bag -- (squad bags) an answer counts only for the place the list still shows when it arrives
        -- The whole trove is read with "rows" (many stacks to a request) where the server knows it; a server that
        -- does not answers err|badreq, and from then on "page" is used as before. (A bag is always read with "rows".)
        local bulk = (S.cat.on or place ~= 0) and not S.noBulk and after == 0
        local op, args, kind = 'page', { after, cfg.pageSize }, 'read'
        if bulk then
            op, args, kind = 'rows', { 0, cfg.bulkSize }, 'cat'
        end

        if after == 0 and S.cat.on and S.cat.startedAt == nil then
            S.cat.startedAt, S.cat.requests, S.cat.restarts = now(), 0, 0
        end

        enqueue(op, args, kind, function(r)
            if S.bag ~= place then
                return -- the list shows another place now
            end

            if not r.ok and place ~= 0 and (r.code == 'nobags' or r.code == 'nomate' or r.code == 'badreq') then
                -- no such bag (or no bags at all on this server): back to the trove
                if r.code ~= 'nomate' then
                    S.bagsOff, S.bags = r.code, nil
                end

                M.set_bag(0)
                say(P.message(r.code == 'badreq' and 'nobags' or r.code), 'bad')
                return
            end

            if r.ok then
                S.rows, S.more, S.pageRev, S.pageLoaded = r.rows, r.more, r.rev, true
                if bulk then
                    S.rows, S.more = first(r.rows, cfg.pageSize), r.more or #r.rows > cfg.pageSize
                end

                if after == 0 then
                    catalog_seed(r) -- (the first page is also the first part of the whole trove)
                end

                if #r.rows == 0 and #S.pages > 1 then
                    table.remove(S.pages) -- the last page emptied: back one page
                    refresh_page()
                end

                if S.info and r.rev ~= S.info.rev then
                    refresh_info()
                end
            elseif bulk and r.code == 'badreq' then
                S.noBulk = true -- an older server: the same reading, page by page
                refresh_page()
            elseif r.code == 'epoch' then
                S.cat.loading, S.cat.build = false, nil
                scope_lost() -- (the server is another world or character than the one this list would be for)
            elseif P.UNAVAILABLE[r.code] then
                unavailable(r.code)
            elseif P.LOCKS[r.code] then
                S.rows, S.more, S.pageLoaded = {}, false, true
                S.cat.rows, S.cat.loaded, S.cat.loading, S.cat.build, S.cat.got = {}, true, false, nil, 0
                say(P.message(r.code), 'warn')
            else
                if bulk then
                    S.cat.loading, S.cat.failed, S.cat.build = false, true, nil
                end

                say(P.message(r.code), 'bad')
            end
        end, function()
            if bulk then
                S.cat.loading, S.cat.failed, S.cat.build = false, true, nil
            end

            say('No answer from the server. Press Refresh to try again.', 'bad')
        end)
    end

    function M.refresh()
        if S.bags ~= nil or S.bag ~= 0 then
            refresh_bags() -- (squad bags: asked only once the player has looked at them - no line for those who never do)
        end

        refresh_info()
        if S.srcsOff == nil and S.srcsAsked then
            refresh_sources() -- (a bag opened meanwhile)
        end

        if S.pageLoaded then
            refresh_page()
        end
    end

    -- ------------------------------------------------------------ the whole trove
    -- For searching, sorting and grouping the window needs every stored stack, not one page of 20. Nothing new is
    -- asked of the server: the same "page" request, one after the other (each starts after the last row id of the one
    -- before), one chat line each, like every other reading request. Every answer names the trove's revision; when
    -- that changes while pages are still being read, the reading starts again from the first page. While a newer
    -- reading is under way the rows of the last complete one stay (S.cat.rows), so the list does not empty and fill
    -- again after every transfer. A stack shown here is still only a picture: selecting it asks the server about that
    -- exact row (select_row), and the server decides every transfer as before.
    local function catalog_fail()
        S.cat.loading, S.cat.failed, S.cat.build = false, true, nil
    end

    local function catalog_publish(b)
        S.cat.rows, S.cat.rev, S.cat.loaded, S.cat.loading, S.cat.failed, S.cat.build, S.cat.got = b.rows, b.rev, true, false, false, nil, #b.rows
        if S.cat.startedAt ~= nil then
            M.D.lastLoad = { seconds = now() - S.cat.startedAt, rows = #b.rows, requests = S.cat.requests or 0, restarts = S.cat.restarts or 0,
                             bulk = S.noBulk ~= true }
            M.D.loads = M.D.loads + 1
            S.cat.startedAt = nil
        end
    end

    local function catalog_more()
        local b = S.cat.build
        if b == nil or #b.rows == 0 then
            return
        end

        local after = b.rows[#b.rows].id
        local bulk = not S.noBulk
        local place = S.bag
        enqueue(bulk and 'rows' or 'page', { after, bulk and cfg.bulkSize or cfg.catalogPage }, 'cat', function(r)
            -- (the answer continues whatever reading is under way NOW, if it is the page that reading waits for)
            local cur = S.cat.build
            if S.bag ~= place or cur == nil or #cur.rows == 0 or cur.rows[#cur.rows].id ~= after then
                return
            end

            if not r.ok then
                if bulk and r.code == 'badreq' then
                    S.noBulk, S.cat.build = true, nil -- an older server after all: from the first page, page by page
                    refresh_page()
                    return
                end

                catalog_fail()
                if r.code == 'epoch' then
                    scope_lost()
                elseif P.UNAVAILABLE[r.code] then
                    unavailable(r.code)
                end

                return
            end

            if r.rev ~= cur.rev then
                S.cat.build = nil
                S.cat.restarts = (S.cat.restarts or 0) + 1
                refresh_page() -- the trove changed while it was being read: from the first page again
                return
            end

            -- what continues a reading starts after its last row and rises: anything else is not this trove's next part
            if r.after ~= after or (r.rows[1] ~= nil and r.rows[1].id <= after) then
                catalog_fail()
                return
            end

            for _, row in ipairs(r.rows) do
                cur.rows[#cur.rows + 1] = row
            end

            S.cat.got = #cur.rows
            if r.more and #r.rows > 0 then
                catalog_more()
            else
                catalog_publish(cur)
            end
        end, function()
            local cur = S.cat.build
            if cur ~= nil and #cur.rows > 0 and cur.rows[#cur.rows].id == after then
                catalog_fail()
            end
        end)
    end

    catalog_seed = function(r)
        if not S.cat.on then
            return
        end

        local b = { rows = {}, rev = r.rev }
        for i, row in ipairs(r.rows) do
            b.rows[i] = row
        end

        S.cat.build, S.cat.loading, S.cat.failed, S.cat.got = b, true, false, #b.rows
        if r.more and #r.rows > 0 then
            catalog_more()
        else
            catalog_publish(b)
        end
    end

    -- the window switches this on; without it nothing more than one page is ever read
    function M.set_catalog(on)
        on = on == true
        if on == S.cat.on then
            return
        end

        S.cat.on = on
        if on and S.pageLoaded and S.avail == nil then
            S.pages = { 0 }
            refresh_page()
        end
    end

    -- A transfer that the server has carried out, applied to the picture of the whole trove at once (the reading that
    -- follows confirms or corrects it): a withdrawal leaves `left` in its row, a deposit made row `row`.
    local function catalog_note(p, r)
        if not (S.cat.on and S.cat.loaded) or type(r) ~= 'table' or type(r.row) ~= 'number' then
            return
        end

        local rows = S.cat.rows
        if p.op == 'take' then
            for i, row in ipairs(rows) do
                if row.id == r.row then
                    if (r.left or 0) > 0 then
                        row.qty = r.left
                    else
                        table.remove(rows, i)
                    end

                    return
                end
            end
        elseif p.op == 'put' then
            for _, row in ipairs(rows) do
                if row.id == r.row then
                    return -- (already there: the reading that follows has the right numbers)
                end
            end

            local at = #rows + 1
            for i, row in ipairs(rows) do
                if row.id > r.row then
                    at = i
                    break
                end
            end

            table.insert(rows, at, { id = r.row, itemId = p.itemId, qty = p.qty, flags = '', signed = false, extra = false, unknown = false,
                                     corrupt = false, fresh = true })
        end
    end

    -- Performance 1.2: after a transfer of this addon's own the complete list is KEPT instead of read again - but only
    -- when the server's answer proves that nothing else can have changed, and says itself what did:
    --   * the list is complete (no reading under way or waiting, none failed) for revision N, in the world and for the
    --     character the server named last;
    --   * the answer is the first answer to this very request (not a replay, not learned later through "stat") and
    --     carries revision N + 1 - every transfer raises the revision by exactly one, so no other one lies between;
    --   * the changed row comes from the answer: its id, the quantity moved and what is left. A withdrawal must fit the
    --     row the list has (same item, quantity = moved + left); a deposit makes a row that is not there yet, and only
    --     a stack the server itself described as plain (no signature, no data of its own) is added this way.
    -- Anything else: false, and the caller reads everything again as before. Nothing here is taken from the window.
    local ZERO_EXTRA = string.rep('0', 48)
    -- refusals that are about the KIND of item, whatever stack of it: remembered for the session (a direct deposit
    -- learns them only from the server's answer)
    local ITEM_POLICY = { ex = true, nodelivery = true, script = true, linkshell = true, furnishing = true, slip = true, gil = true }
    local function catalog_patch(p, r, confirmedLater)
        local cat = S.cat
        if not (cat.on and cat.loaded and not cat.loading and not cat.failed and cat.build == nil) or busy_with('cat') then
            return false
        end

        if confirmedLater or type(r) ~= 'table' or r.replay ~= false or not S.scopeFresh or S.info == nil then
            return false
        end

        -- (squad bags) only a deposit or withdrawal of the place the list shows; a move is read again
        if (p.bag or 0) ~= S.bag or (p.op ~= 'put' and p.op ~= 'take') then
            return false
        end

        if type(r.rev) ~= 'number' or type(cat.rev) ~= 'number' or r.rev ~= cat.rev + 1 or S.pageRev ~= cat.rev then
            return false
        end

        if type(r.row) ~= 'number' or r.row < 1 or r.qty ~= p.qty or type(r.left) ~= 'number' then
            return false
        end

        local rows, used = cat.rows, 0
        if p.op == 'take' then
            local at
            for i, row in ipairs(rows) do
                if row.id == r.row then
                    at = i
                    break
                end
            end

            local row = at and rows[at]
            if row == nil or r.row ~= p.row or row.itemId ~= p.itemId or row.qty ~= r.qty + r.left then
                return false
            end

            if r.left > 0 then
                row.qty = r.left
            else
                table.remove(rows, at)
                used = -1
            end
        elseif p.op == 'put' then
            if p.plain ~= true then
                return false
            end

            local at = #rows + 1
            for i, row in ipairs(rows) do
                if row.id == r.row then
                    return false
                elseif row.id > r.row and at > i then
                    at = i
                end
            end

            table.insert(rows, at, { id = r.row, itemId = p.itemId, qty = r.qty, flags = '', signed = false, extra = false, unknown = false,
                                     corrupt = false })
            used = 1
        else
            return false
        end

        cat.rev, cat.got, S.pageRev = r.rev, #rows, r.rev
        S.rows, S.more = first(rows, cfg.pageSize), #rows > cfg.pageSize
        S.info.rev = r.rev
        if S.bag ~= 0 then
            if S.bagInfo ~= nil then
                S.bagInfo.used = math.max(0, (S.bagInfo.used or 0) + used)
            end
        else
            S.info.used = math.max(0, (S.info.used or 0) + used)
        end

        return true
    end

    -- ------------------------------------------------------------ transfers
    local function new_reqid()
        local a, b = rnd(2176782336), rnd(2176782336) -- 36^6
        S.tagSeq = S.tagSeq + 1
        return 'x' .. base36((deps.time or os.time)()) .. '-' .. base36(a) .. base36(b) .. '-' .. base36(S.tagSeq)
    end
    M.new_reqid = new_reqid

    local function save_pending()
        local ok, saved = pcall(deps.store.save, S.char, S.pending)
        return ok and saved == true
    end

    local function clear_pending()
        pcall(deps.store.clear, S.char, S.scope)
        S.pending = nil
    end

    local function describe(p, verb)
        return string.format('%s %d x %s.', verb, p.qty, name_of(p.itemId))
    end

    -- (2026-12-10) a slot is named with its bag: slot 3 of the inventory is not slot 3 of the Mog Satchel
    local function direct_key(src, slot, id)
        return 'i' .. tostring(src or 0) .. ':' .. tostring(slot) .. ':' .. tostring(id)
    end

    local function resolved_done(r, confirmedLater)
        local p = S.pending
        clear_pending()
        S.sel, S.confirm = nil, nil
        if S.batch ~= nil and p.op == 'put' then
            S.batch.stored, S.batch.qty = S.batch.stored + 1, S.batch.qty + (p.qty or 0) -- (Store all: the next one follows on the next tick)
        end
        if p.op == 'merge' then
            -- what the SERVER did (never the estimate shown before): from its answer, or from its status answer
            local freed = type(r) == 'table' and (r.freed or r.qty) or nil
            local after = type(r) == 'table' and (r.after or r.left) or nil
            say((freed and string.format('Merged: %d slot%s freed%s.', freed, freed == 1 and '' or 's', after and (', ' .. after .. ' stacks now') or '')
                or 'Merged.') .. (confirmedLater and ' (confirmed by the server)' or ''), 'ok')
            M.D.merges = (M.D.merges or 0) + 1
        else
            say(describe(p, p.op == 'put' and 'Stored' or (p.op == 'move' and 'Moved' or 'Withdrew')) .. (confirmedLater and ' (confirmed by the server)' or ''), 'ok')
        end

        if p.op == 'move' or (p.bag or 0) ~= 0 then
            refresh_bags() -- (squad bags) how full the bags are changed
        end
        local okPatch, kept = pcall(catalog_patch, p, r, confirmedLater)
        kept = okPatch and kept == true
        if p.startedAt ~= nil then
            M.D.lastTransfer = { op = p.op, seconds = now() - p.startedAt, kept = kept, later = confirmedLater == true, direct = p.direct == true }
            M.D.direct = M.D.direct + (p.direct and 1 or 0)
            M.D.transfers = M.D.transfers + 1
            M.D.kept = M.D.kept + (kept and 1 or 0)
        end

        if kept then
            return -- the list is complete for the new revision: nothing is read again
        end

        pcall(catalog_note, p, r)
        if r and type(r.rev) == 'number' and S.info then
            S.info.rev = r.rev
        end

        refresh_info()
        refresh_page()
    end

    -- The server refused a request because its scope is not the server's any more ("epoch": the world was restored, or
    -- this is another world or character). What the server said before counts for nothing now: it is asked who it is
    -- again, and nothing is sent again by itself - a refused transfer was not carried out.
    scope_lost = function()
        S.scopeFresh = false
        refresh_info()
    end

    local function resolved_refused(code)
        local p = S.pending
        clear_pending()
        S.armed = nil
        say(P.message(code), 'bad')
        if p ~= nil and p.op == 'merge' and (code == 'badreq' or code == 'nomerge') then
            -- this server cannot merge (it is older, or its database is): not offered again in this session
            S.mergeOff = code
            say(code == 'nomerge' and P.message('nomerge') or 'This server cannot merge stacks. Nothing was changed.', 'bad')
        end

        if p ~= nil then
            -- what this refusal teaches about the stack or the item (see "selecting" below)
            if p.direct and (code == 'stale' or code == 'gone') then
                S.noDirect[p.op == 'put' and direct_key(p.src, p.slot, p.itemId) or ('t' .. tostring(p.row))] = true
            end

            if p.op == 'put' and ITEM_POLICY[code] then
                S.refused[p.itemId] = code
                if S.sel ~= nil and S.sel.side == 'inv' and S.sel.id == p.itemId then
                    S.sel.err = code
                end
            end
        end

        if S.batch ~= nil then
            batch_stop(P.message(code)) -- (Store all: the first refusal stops the rest)
        end

        if code == 'epoch' then
            S.sel, S.confirm = nil, nil
            scope_lost()
            return
        end

        if P.UNAVAILABLE[code] then
            unavailable(code)
        elseif code == 'stale' or code == 'gone' or code == 'empty' or code == 'sync' then
            S.sel, S.confirm = nil, nil
            refresh_page()
        end

        refresh_info()
    end

    local send_transfer

    local function ask_status()
        local p = S.pending
        if p == nil or busy_with('stat') then
            return
        end

        enqueue('stat', { p.reqid }, 'stat', function(r)
            if S.pending ~= p then
                return
            end

            if r.ok and r.found then
                -- (a merge has no quantity of its own to compare: the request id and the kind of request name it)
                if r.reqid == p.reqid and r.op == p.op and (p.op == 'merge' or r.qty == p.qty) and (p.op ~= 'take' or r.row == p.row) then
                    resolved_done(r, true)
                else
                    p.state = 'conflict'
                    save_pending()
                    say('The server holds a different transfer under this request. Transfers stay stopped; nothing more was sent.', 'bad')
                end
            elseif r.ok then
                p.state = 'absent'
                save_pending()
                say('The server has not received that transfer. Send it again or cancel it.', 'warn')
            else
                p.checks = (p.checks or 0) + 1
                p.nextCheck = now() + math.min(cfg.statusMax, cfg.statusEvery * 2 ^ (p.checks - 1))
                say('Transfer status is uncertain. ' .. P.message(r.code) .. ' Checking again shortly.', 'warn')
                if r.code == 'epoch' then
                    scope_lost() -- (a new scope drops this note from memory: adopt_scope; the same scope asks again)
                end
            end
        end, function()
            if S.pending == p then
                p.checks = (p.checks or 0) + 1
                p.nextCheck = now() + math.min(cfg.statusMax, cfg.statusEvery * 2 ^ (p.checks - 1))
                say('Transfer status is uncertain. The server did not answer; checking again shortly.', 'warn')
            end
        end, true)
    end

    mark_unresolved = function()
        local p = S.pending
        if p == nil then
            return
        end

        p.state, p.checks, p.nextCheck = 'unresolved', 0, now() + cfg.statusFirst
        save_pending()
        say('Transfer status is uncertain. Checking the server before allowing another transfer.', 'warn')
        if S.batch ~= nil then
            -- (Store all: nothing more goes while one is uncertain)
            batch_stop('The last stack is being checked with the server.')
        end
    end

    send_transfer = function()
        local p = S.pending
        local job = enqueue(p.op, p.args, 'mut', function(r)
            if S.pending ~= p then
                return
            end

            if r.ok then
                if r.reqid == p.reqid and r.op == p.op then
                    resolved_done(r, false)
                else
                    mark_unresolved() -- an answer for something else: do not believe it
                end
            elseif P.UNCERTAIN[r.code] then
                mark_unresolved()
            else
                resolved_refused(r.code)
            end
        end, function()
            if S.pending == p then
                mark_unresolved()
            end
        end, true)
        -- (squad bags) the place the transfer was MADE for, whatever the list shows now (a note from an earlier session)
        job.bag = (P.BAG_OPS[p.op] ~= nil) and (p.bag or 0) or 0
    end

    local function begin_transfer(record)
        record.v, record.char, record.scope, record.created, record.state = 2, S.char, S.scope, (deps.time or os.time)(), 'sent'
        record.startedAt = now() -- (for the timing shown by "/trove perf" only)
        S.pending = record
        if not save_pending() then
            S.pending = nil
            say('XITrove could not write its recovery note, so nothing was sent.', 'bad')
            return false
        end

        if record.op == 'merge' then
            say('Merging stacks...', 'muted')
        else
            say((record.op == 'put' and 'Storing ' or (record.op == 'move' and 'Moving ' or 'Withdrawing ')) .. record.qty .. ' x ' .. name_of(record.itemId) .. '...', 'muted')
        end
        send_transfer()
        return true
    end

    -- why a transfer cannot start now (nil = it can). ignorePending: for sending the pending transfer itself again.
    -- ignoreBatch: for the next deposit of Store all itself (nothing else may start while it runs).
    local function blocked(ignorePending, ignoreBatch)
        if S.char == nil then
            return 'Log in first.'
        elseif S.avail ~= nil then
            return P.message(S.avail)
        elseif S.pending ~= nil and not ignorePending then
            return 'A transfer is still being checked.'
        elseif (S.batch ~= nil or S.mergeAfter ~= nil) and not ignoreBatch then
            return 'Store all is under way.'
        elseif S.info == nil or not S.scopeFresh then
            return 'Waiting for the server...' -- (it has not said yet which world and character this is)
        elseif S.info.locked ~= '' then
            return P.message(S.info.locked)
        elseif not S.info.canTransfer then
            return P.message(S.info.block ~= '' and S.info.block or 'state')
        elseif S.paused then
            return 'Changing area...'
        end

        return nil
    end
    M.blocked = blocked

    -- questions about a selection that wait in the queue and are not about `keep` (the selection made now) are dropped:
    -- their answers would not be used. The one already sent stays; its answer is ignored if it no longer fits.
    local function drop_selection_reads(keep)
        local kept = {}
        for _, q in ipairs(S.queue) do
            if not (q.selRead and q.key ~= keep) then
                kept[#kept + 1] = q
            end
        end

        S.queue = kept
    end

    local function same_slot(a, b)
        return a ~= nil and b ~= nil and a.id == b.id and a.count == b.count and a.extra == b.extra
    end

    -- ------------------------------------------------------------ selecting, and what may be sent without asking first
    -- (Responsiveness.) Selecting a stack used to ask the server about it, and Deposit / Withdraw waited for the answer.
    -- The server makes every check again when the transfer itself arrives, so:
    --   * A PLAIN stack is moved with the transfer alone ("direct"), nothing is asked first:
    --       - in the inventory: the game client shows the stack with all 24 bytes of own data zero (so: no signature,
    --         no augments, no charges) and not in use. The deposit carries the fingerprint of exactly that - item, the
    --         quantity in the slot, no signature, zero data - worked out here as the server works it out
    --         (protocol.lua, P.fingerprint). The server compares it with the item it holds: any difference between what
    --         the game shows and what the server has is a refusal ("stale"), and nothing moves.
    --       - in the trove: the row stands without any mark in a list that is complete for the revision the server
    --         named last (the same condition under which the list is kept after a transfer).
    --   * Every other stack is asked about first, as before. The button does not wait: a press is remembered
    --     ("armed") and carried out when the answer for that very selection has come and allows it. Selecting
    --     something else, a change of area or any refusal drops it; nothing is sent on a guess.
    -- What a direct transfer cannot know in advance (an item the server does not store, for instance) comes back as the
    -- server's refusal a moment after the press. A stack whose direct transfer was refused as "stale" or "gone" is
    -- asked about first from then on, and an item the server refuses for what it is is remembered for the session.
    local function direct_put(sel)
        return cfg.direct == true and sel.side == 'inv' and sel.view == nil and sel.extra == ZERO_EXTRA and (sel.flags or 0) == 0
            and not S.noDirect[direct_key(sel.src, sel.slot, sel.id)]
    end

    -- the words of "inv" (and the end of a deposit's words): the bag only when it is not the inventory, so a deposit
    -- from the inventory goes out exactly as before
    local function with_src(args, src)
        if (src or 0) ~= 0 then
            args[#args + 1] = src
        end

        return args
    end

    -- the row of the selection in a list that can be trusted as it stands, or nil
    local function trusted_row(sel)
        local cat = S.cat
        if cfg.direct ~= true or sel.side ~= 'trove' or sel.view ~= nil or S.noDirect['t' .. tostring(sel.row)] then
            return nil
        end

        if not (cat.on and cat.loaded and not cat.loading and not cat.failed and cat.build == nil) or type(cat.rev) ~= 'number'
            or S.pageRev ~= cat.rev or busy_with('cat') then
            return nil
        end

        for _, row in ipairs(cat.rows) do
            if row.id == sel.row then
                if row.itemId == sel.itemId and row.qty == sel.count and not (row.signed or row.extra or row.unknown or row.corrupt or row.fresh) then
                    return row
                end

                return nil
            end
        end

        return nil
    end

    local fire_armed

    -- the remembered press is given up, with the reason
    local function disarm(text, level)
        if S.armed ~= nil then
            S.armed = nil
            if text then
                say(text, level or 'bad')
            end
        end
    end

    function M.select_inventory(slot)
        S.confirm, S.armed, S.mergeAsk, S.allAsk = nil, nil, nil, nil
        local src = S.src or 0
        local ok, item = pcall(deps.inventory.get, slot, src)
        if not ok or type(item) ~= 'table' or (item.id or 0) == 0 then
            S.sel = nil
            return
        end

        local sel = { side = 'inv', slot = slot, src = src, id = item.id, count = item.count, extra = item.extra, flags = item.flags, qty = item.count }
        S.sel = sel
        if S.avail ~= nil then
            return
        end

        -- The answer belongs to whatever is selected when it arrives, not to the selection object that asked: the same
        -- slot selected again before the answer reuses the question already on its way (enqueue), and must get its
        -- answer. An answer for a slot that is no longer selected is dropped. Whether the server's view still fits the
        -- stack the player sees is decided afterwards, in check_deposit.
        local function current()
            local now_sel = S.sel
            return (now_sel ~= nil and now_sel.side == 'inv' and now_sel.slot == slot and (now_sel.src or 0) == src) and now_sel or nil
        end

        local askedAt = now()
        local words = with_src({ slot }, src)
        sel.ask = function()
            local job = enqueue('inv', words, 'read', function(r)
                local cur = current()
                if cur == nil then
                    return
                end

                M.D.lastSelect = now() - askedAt
                if r.ok then
                    cur.view, cur.err, cur.readyAt = r, nil, now()
                    fire_armed()
                else
                    cur.view, cur.err = nil, r.code
                    disarm(P.message(r.code))
                    if P.UNAVAILABLE[r.code] then
                        unavailable(r.code)
                    end
                end
            end, function()
                local cur = current()
                if cur ~= nil and cur.view == nil then
                    cur.err = 'noanswer'
                    disarm('No answer from the server. Nothing was sent.')
                end
            end)
            job.selRead = true
        end

        drop_selection_reads(key('inv', words))
        if S.refused[item.id] ~= nil then
            sel.err = S.refused[item.id] -- (the server refused this kind of item earlier in this session: not asked again)
        elseif direct_put(sel) then
            sel.direct, sel.readyAt = true, now()
            M.D.lastSelect = 0
        else
            sel.ask()
        end
    end

    function M.select_row(row)
        S.confirm, S.armed, S.mergeAsk = nil, nil, nil
        if type(row) ~= 'table' or type(row.id) ~= 'number' then
            S.sel = nil
            return
        end

        local rowId = row.id
        local sel = { side = 'trove', row = rowId, itemId = row.itemId, count = row.qty, qty = row.qty, flags = row.flags }
        S.sel = sel
        if S.avail ~= nil then
            return
        end

        -- (as in select_inventory: the answer goes to the selection that is current when it arrives)
        local place = S.bag -- (squad bags) row ids of the trove and of a bag can be the same number
        local function current()
            local now_sel = S.sel
            return (S.bag == place and now_sel ~= nil and now_sel.side == 'trove' and now_sel.row == rowId) and now_sel or nil
        end

        local askedAt = now()
        sel.ask = function()
            local job = enqueue('item', { rowId }, 'read', function(r)
                local cur = current()
                if cur == nil then
                    return
                end

                M.D.lastSelect = now() - askedAt
                if r.ok then
                    if r.id ~= cur.row or r.itemId ~= cur.itemId then
                        S.sel, S.armed = nil, nil
                        say(P.message('stale'), 'bad')
                        refresh_page()
                        return
                    end

                    cur.view, cur.err, cur.count, cur.readyAt = r, nil, r.qty, now()
                    if not (S.armed ~= nil and S.armed.sel == cur and cur.qty > math.min(r.qty, r.stack or r.qty)) then
                        cur.qty = math.min(cur.qty, r.qty, r.stack or r.qty)
                    end

                    fire_armed()
                else
                    cur.view, cur.err = nil, r.code
                    if r.code == 'gone' then
                        S.sel, S.armed = nil, nil
                        say(P.message('gone'), 'bad')
                        refresh_page()
                    else
                        disarm(P.message(r.code))
                        if P.UNAVAILABLE[r.code] then
                            unavailable(r.code)
                        end
                    end
                end
            end, function()
                local cur = current()
                if cur ~= nil and cur.view == nil then
                    cur.err = 'noanswer'
                    disarm('No answer from the server. Nothing was sent.')
                end
            end)
            job.selRead = true
        end

        drop_selection_reads('item ' .. tostring(rowId))
        if trusted_row(sel) ~= nil then
            sel.direct, sel.readyAt = true, now()
            M.D.lastSelect = 0
        else
            sel.ask()
        end
    end

    function M.clear_selection()
        S.sel, S.confirm, S.armed = nil, nil, nil
        drop_selection_reads(nil)
    end

    function M.set_quantity(n)
        local sel = S.sel
        if sel == nil or (S.armed ~= nil and S.armed.sel == sel) then
            return -- (a press that waits for the server keeps the quantity it was made with)
        end

        local most = sel.count or 1
        if sel.side == 'trove' and sel.view and sel.view.stack then
            most = math.min(most, sel.view.stack)
        end

        n = math.floor(tonumber(n) or 1)
        sel.qty = math.max(1, math.min(most, n))
    end

    -- may a part of the selected inventory stack be stored? (the server's word once it has described the stack; before
    -- that, for a plain stack of more than one: the server decides when the deposit arrives)
    function M.can_split()
        local sel = S.sel
        if sel == nil or sel.side ~= 'inv' then
            return false
        end

        if sel.view ~= nil then
            return sel.view.canSplit == true
        end

        return sel.err == nil and direct_put(sel) and (sel.count or 1) > 1
    end

    -- Is the selected inventory stack still the one the player chose, and does the server see the same stack?
    -- -> 'ok' | 'confirm' (the game client cannot show the instance data: the player must confirm the server's view) |
    --    'ahead' (the server has not described the stack yet: a press is remembered and carried out when it has) |
    --    'armed' (such a press was made) | 'wait' | 'stale' | 'mismatch' | 'refused', and the reason text
    function M.check_deposit()
        local sel = S.sel
        if sel == nil or sel.side ~= 'inv' then
            return 'wait', 'Select an item in your inventory.'
        end

        local ok, current = pcall(deps.inventory.get, sel.slot, sel.src or 0)
        if not ok or not same_slot(current, sel) then
            return 'stale', P.message('stale')
        end

        if sel.err then
            return 'refused', sel.err == 'noanswer' and 'No answer from the server. Select the item again.' or P.message(sel.err)
        end

        local v = sel.view
        if v == nil then
            if S.armed ~= nil and S.armed.sel == sel then
                return 'armed', 'Storing it as soon as the server has checked this item...'
            elseif direct_put(sel) then
                return 'ok' -- a plain stack: the deposit itself carries what the server needs to check it
            end

            return 'ahead', 'Asking the server about this item...'
        end

        if v.itemId ~= sel.id or v.qty ~= sel.count or v.slot ~= sel.slot then
            return 'stale', P.message('stale')
        end

        if v.policy ~= '' then
            return 'refused', P.message(v.policy)
        end

        if sel.qty < sel.count and not v.canSplit then
            return 'refused', P.message('split')
        end

        if sel.extra ~= nil and v.extra ~= nil then
            if sel.extra ~= v.extra then
                return 'mismatch', 'The game and the server show different details for this item. Select it again in a moment.'
            end

            return 'ok'
        end

        return 'confirm', 'Check the item details below, then confirm.'
    end

    local function start_put(sel)
        local v = sel.view
        local id = new_reqid()
        if v == nil then
            -- direct: the fingerprint of the stack as the game client shows it (see above); never without one
            local fp = direct_put(sel) and P.fingerprint(sel.id, sel.count, '', ZERO_EXTRA) or nil
            if fp == nil then
                say('This item has to be checked by the server first. Select it again.', 'bad')
                return false
            end

            return begin_transfer({ reqid = id, op = 'put', itemId = sel.id, qty = sel.qty, slot = sel.slot, row = 0, plain = true, direct = true,
                                    bag = S.bag, src = sel.src or 0, args = with_src({ id, sel.slot, sel.id, sel.qty, fp }, sel.src) })
        end

        -- plain: the SERVER described this stack as having no signature and no data of its own (its "inv" answer)
        return begin_transfer({ reqid = id, op = 'put', itemId = v.itemId, qty = sel.qty, slot = sel.slot, row = 0,
                                plain = v.signature == '' and v.extra == ZERO_EXTRA,
                                bag = S.bag, src = sel.src or 0, args = with_src({ id, sel.slot, v.itemId, sel.qty, v.fp }, sel.src) })
    end

    local function start_take(sel)
        local id = new_reqid()
        return begin_transfer({ reqid = id, op = 'take', itemId = sel.itemId, qty = sel.qty, row = sel.row, slot = 0, direct = sel.view == nil,
                                bag = S.bag, args = { id, sel.row, sel.itemId, sel.qty } })
    end

    -- a press made before the server had described the selection: remembered, and the server is asked (if it was not)
    local function arm(op)
        local sel = S.sel
        S.armed = { sel = sel, op = op }
        M.D.armed = M.D.armed + 1
        say(op == 'put' and 'Storing it as soon as the server has checked this item...' or 'Withdrawing it as soon as the server has checked this item...', 'muted')
        if sel.ask then
            sel.ask()
        end
    end

    -- The answer for the selection came: carry the remembered press out - if it is still about this very selection and
    -- everything a press would be checked against now allows it. Otherwise nothing is sent and the reason is shown.
    fire_armed = function()
        local a = S.armed
        if a == nil then
            return
        end

        S.armed = nil
        if a.sel ~= S.sel or S.sel == nil then
            return
        end

        local why = blocked()
        if why then
            say(why, 'bad')
            return
        end

        if a.op == 'put' then
            local verdict, text = M.check_deposit()
            if verdict == 'ok' then
                start_put(S.sel)
            elseif verdict == 'confirm' then
                S.confirm = { sel = S.sel }
                say(text, 'warn')
            else
                say(text, 'bad')
                if verdict == 'stale' then
                    S.sel = nil
                end
            end
        else
            local verdict, text = M.check_withdraw()
            if verdict == 'ok' then
                start_take(S.sel)
            else
                say(text, 'bad')
            end
        end
    end

    -- Deposit the selected stack (sel.qty of it). Returns true when the request was recorded and queued.
    function M.deposit()
        local why = blocked()
        if why then
            say(why, 'bad')
            return false
        end

        local verdict, text = M.check_deposit()
        if verdict == 'ok' then
            return start_put(S.sel)
        elseif verdict == 'confirm' then
            S.confirm = { sel = S.sel }
            say(text, 'warn')
            return false
        elseif verdict == 'ahead' then
            arm('put')
            return false
        elseif verdict == 'armed' then
            return false -- (pressed again while the first press waits: still one deposit)
        end

        say(text, verdict == 'wait' and 'muted' or 'bad')
        if verdict == 'stale' then
            S.sel = nil
        end

        return false
    end

    -- the player confirmed the server's description of the stack (only offered when the game client has no instance data)
    function M.confirm_deposit()
        local c = S.confirm
        S.confirm = nil
        if c == nil or c.sel ~= S.sel or blocked() then
            return false
        end

        local verdict = M.check_deposit()
        if verdict ~= 'confirm' then
            return false
        end

        return start_put(S.sel)
    end

    function M.cancel_confirm()
        S.confirm = nil
    end

    -- -> 'ok' | 'ahead' | 'armed' | 'wait' | 'refused', and the reason text (see check_deposit)
    function M.check_withdraw()
        local sel = S.sel
        if sel == nil or sel.side ~= 'trove' then
            return 'wait', 'Select an item in your trove.'
        end

        if sel.err then
            return 'refused', sel.err == 'noanswer' and 'No answer from the server. Select the item again.' or P.message(sel.err)
        end

        local v = sel.view
        if v == nil then
            if S.armed ~= nil and S.armed.sel == sel then
                return 'armed', 'Withdrawing it as soon as the server has checked this item...'
            elseif trusted_row(sel) ~= nil and sel.qty <= sel.count then
                return 'ok' -- a plain row of a complete list: the server checks the withdrawal itself
            end

            return 'ahead', 'Asking the server about this item...'
        end

        if v.corrupt then
            return 'refused', P.message('corrupt')
        elseif v.unknown then
            return 'refused', P.message('unknown')
        elseif v.policy ~= '' then
            return 'refused', P.message(v.policy)
        elseif sel.qty > v.qty then
            return 'refused', P.message('qty')
        elseif v.stack and sel.qty > v.stack then
            return 'refused', P.message('stack')
        end

        return 'ok'
    end

    function M.withdraw()
        local why = blocked()
        if why then
            say(why, 'bad')
            return false
        end

        local verdict, text = M.check_withdraw()
        if verdict == 'ahead' then
            arm('take')
            return false
        elseif verdict == 'armed' then
            return false
        elseif verdict ~= 'ok' then
            say(text, verdict == 'wait' and 'muted' or 'bad')
            return false
        end

        return start_take(S.sel)
    end

    -- ------------------------------------------------------------ Merge Stacks
    -- One request joins the account's plain partial stacks on the SERVER (it decides which, and reports what it did).
    -- What stands here is only what the window needs around it: an estimate for the button and the question, the
    -- question itself, and the request - sent, recorded, recovered and cancelled exactly like a transfer (the same
    -- note, the same "uncertain" handling, one at a time). After a merge the whole trove is read again: rows went
    -- and quantities changed.
    --
    -- The estimate: over a list that is complete for the revision the server named last, the unmarked stacks below
    -- their item's stack size (deps.stack_size, from the game's own item data), per item - how many there are and how
    -- many their sum needs. It is a guess at what the server will do: the server has rules the game client cannot
    -- see (an item it does not store at all, for instance), so the number may come out smaller.
    -- nil: no estimate can be made now (the list is not complete, or the stack sizes are not known).
    function M.merge_estimate()
        local cat = S.cat
        if S.bag ~= 0 then
            return nil -- (squad bags) Merge Stacks joins the trove's stacks; a bag is not merged
        end

        if not (cat.on and cat.loaded and not cat.loading and not cat.failed and cat.build == nil) or type(cat.rev) ~= 'number'
            or S.pageRev ~= cat.rev or busy_with('cat') or type(deps.stack_size) ~= 'function' then
            return nil
        end

        local byItem = {}
        for _, row in ipairs(cat.rows) do
            if not (row.signed or row.extra or row.unknown or row.corrupt or row.fresh) then
                local g = byItem[row.itemId]
                if g == nil then
                    local ok, size = pcall(deps.stack_size, row.itemId)
                    g = { stack = (ok and tonumber(size)) or 0, count = 0, total = 0 }
                    -- (the server joins neither Rare nor Exclusive items: where the game's item data says so, they
                    -- are not counted. Ammunition is counted like every other stackable - the server joins it.)
                    if type(deps.item_flags) == 'function' then
                        local okF, flags = pcall(deps.item_flags, row.itemId)
                        flags = (okF and tonumber(flags)) or 0
                        local function has(bit)
                            return math.floor(flags / bit) % 2 == 1
                        end

                        if has(0x8000) or (has(0x0040) and has(0x2000) and has(0x4000)) then
                            g.stack = 0
                        end
                    end

                    byItem[row.itemId] = g
                end

                if g.stack > 1 and row.qty >= 1 and row.qty < g.stack then
                    g.count, g.total = g.count + 1, g.total + row.qty
                end
            end
        end

        local est = { stacks = 0, into = 0, freed = 0, items = 0 }
        for _, g in pairs(byItem) do
            local needed = math.ceil(g.total / math.max(g.stack, 1))
            if g.count >= 2 and needed < g.count then
                est.stacks, est.into, est.freed, est.items = est.stacks + g.count, est.into + needed, est.freed + g.count - needed, est.items + 1
            end
        end

        return est
    end

    -- -> 'off' (this server cannot merge: nothing is offered) | 'wait' (the trove is not read completely yet) |
    --    'none' (nothing to join, as far as the list shows) | 'ask' (pressed: the question is open) | 'ok', the
    --    text for the player, and the estimate
    function M.check_merge()
        if S.mergeOff ~= nil or not S.cat.on then
            return 'off', 'This server cannot merge stacks.'
        end

        if S.bag ~= 0 then
            return 'off', 'Merge stacks works on the trove, not on a squad mate\'s bag.'
        end

        local est = M.merge_estimate()
        if est == nil then
            return 'wait', 'The trove has to be read completely before stacks can be merged.'
        elseif est.freed < 1 then
            return 'none', 'No stored stacks can be joined into fewer.', est
        elseif S.mergeAsk ~= nil then
            return 'ask', nil, est
        end

        return 'ok', nil, est
    end

    -- the button: opens the question (nothing is sent)
    function M.merge()
        local why = blocked()
        if why then
            say(why, 'bad')
            return false
        end

        local verdict, text, est = M.check_merge()
        if verdict ~= 'ok' then
            if text and verdict ~= 'ask' then
                say(text, 'muted')
            end

            return false
        end

        S.sel, S.confirm, S.armed = nil, nil, nil
        S.mergeAsk = { estimate = est }
        return true
    end

    function M.cancel_merge()
        S.mergeAsk = nil
    end

    -- the player's yes: the request is recorded and sent, once
    function M.confirm_merge()
        local ask = S.mergeAsk
        S.mergeAsk = nil
        if ask == nil then
            return false
        end

        local why = blocked()
        if why then
            say(why, 'bad')
            return false
        end

        local verdict, text = M.check_merge()
        if verdict ~= 'ok' then
            say(text or 'The trove changed. Press Merge stacks again.', 'muted')
            return false
        end

        local id = new_reqid()
        return begin_transfer({ reqid = id, op = 'merge', itemId = 0, qty = 0, row = 0, slot = 0, args = { id } })
    end

    -- ------------------------------------------------------------ other bags (2026-12-10, Minx on Discord)
    -- The left list shows the inventory or one of the bags a player carries everywhere: the Mog Satchel, Sack or Case
    -- (S.src). A deposit from a bag is the same request with the bag as its last word; the server makes every check
    -- against that bag. Which bags it accepts (and which are open for this character) it says with "srcs"; a server from
    -- before this answers badreq, and only the inventory is offered.
    refresh_sources = function()
        if S.avail ~= nil or S.srcsOff ~= nil or S.char == nil then
            return
        end

        enqueue('srcs', {}, 'read', function(r)
            if r.ok then
                S.srcs = r.sources
                local still = (S.src or 0) == 0
                for _, c in ipairs(r.sources) do
                    still = still or c == S.src
                end

                if not still then
                    M.set_source(0)
                    say(P.message('closed'), 'bad')
                end
            elseif r.code == 'badreq' then
                S.srcsOff, S.srcs = r.code, nil
                if (S.src or 0) ~= 0 then
                    M.set_source(0)
                end
            end
        end)
    end

    -- the places the left list can show: { { id, name } }, the inventory first (only the inventory on an older server)
    function M.sources()
        local out = { { id = 0, name = P.SOURCES[0] } }
        for _, c in ipairs(S.srcs or {}) do
            out[#out + 1] = { id = c, name = P.SOURCES[c] or ('Bag ' .. c) }
        end

        return out
    end

    function M.source()
        return S.src or 0, P.SOURCES[S.src or 0] or 'Inventory'
    end

    -- Show another bag on the left. Refused while Store all is under way (it works through the bag it started in).
    function M.set_source(c)
        c = tonumber(c) or -1
        if P.SOURCES[c] == nil then
            return false
        end

        if c == (S.src or 0) then
            return true
        end

        if S.batch ~= nil then
            say('Store all is still under way.', 'bad')
            return false
        end

        S.src = c
        if S.sel ~= nil and S.sel.side == 'inv' then
            S.sel = nil
        end

        S.confirm, S.armed, S.allAsk = nil, nil, nil
        drop_selection_reads(nil)
        return true
    end

    -- ------------------------------------------------------------ Store all (2026-12-10, Akiraheaven on Discord)
    -- Every stack of the selected item in the bag shown on the left goes into the place shown on the right, one deposit
    -- after the other - each one an ordinary deposit with all its checks and its recovery note. Only plain stacks go
    -- (the ones a single deposit also moves without asking first); any other stack of that item stays and is counted
    -- as left out. One question for all of them. The first refusal stops the rest (what went in stays in). In the
    -- trove, Merge Stacks follows (owner 2026-12-10), so the deposited stacks end up full.
    local function plain_stack(item)
        return type(item) == 'table' and (item.id or 0) ~= 0 and item.extra == ZERO_EXTRA and (item.flags or 0) == 0
    end

    -- -> { itemId, src, slots = { { slot, count } }, total, skipped } or nil (no stack of the item is selected)
    function M.store_all_plan()
        local sel = S.sel
        if sel == nil or sel.side ~= 'inv' then
            return nil
        end

        local src = sel.src or 0
        local okMax, max = pcall(deps.inventory.max, src)
        if not okMax or type(max) ~= 'number' then
            return nil
        end

        local plan = { itemId = sel.id, src = src, slots = {}, total = 0, skipped = 0 }
        for slot = 1, max do
            local ok, item = pcall(deps.inventory.get, slot, src)
            if ok and type(item) == 'table' and item.id == sel.id then
                if cfg.direct == true and plain_stack(item) and not S.noDirect[direct_key(src, slot, item.id)] then
                    plan.slots[#plan.slots + 1] = { slot = slot, count = item.count }
                    plan.total = plan.total + (item.count or 0)
                else
                    plan.skipped = plan.skipped + 1
                end
            end
        end

        return plan
    end

    -- -> 'off' (nothing selected on the left) | 'refused' (the server refuses this item) | 'none' (fewer than two stacks
    --    to move: Store does it) | 'busy' (under way) | 'ask' (the question is open) | 'ok', the text, the plan
    function M.check_store_all()
        local sel = S.sel
        if sel == nil or sel.side ~= 'inv' then
            return 'off', 'Select an item on the left.'
        elseif S.batch ~= nil then
            return 'busy', 'Store all is under way.'
        elseif S.refused[sel.id] ~= nil then
            return 'refused', P.message(S.refused[sel.id])
        end

        local plan = M.store_all_plan()
        if plan == nil or #plan.slots < 2 then
            return 'none', 'There is only one stack of this item to store.', plan
        elseif S.allAsk ~= nil then
            return 'ask', nil, plan
        end

        return 'ok', nil, plan
    end

    -- the button: opens the question (nothing is sent)
    function M.store_all()
        local why = blocked()
        if why then
            say(why, 'bad')
            return false
        end

        local verdict, text, plan = M.check_store_all()
        if verdict ~= 'ok' then
            if text and verdict ~= 'ask' then
                say(text, 'muted')
            end

            return false
        end

        S.confirm, S.armed, S.mergeAsk = nil, nil, nil
        S.allAsk = plan
        return true
    end

    function M.cancel_store_all()
        S.allAsk = nil
    end

    local function batch_text(b)
        local text = string.format('Stored %d of %d stack%s (%d x %s)', b.stored, #b.slots, #b.slots == 1 and '' or 's', b.qty, name_of(b.itemId))
        if b.skipped > 0 then
            text = text .. string.format('; %d left out (not a plain stack, or changed meanwhile)', b.skipped)
        end

        return text .. '.'
    end

    -- the run stops: what is under way is finished by the ordinary recovery, nothing more is sent
    batch_stop = function(reason)
        local b = S.batch
        S.batch = nil
        if b ~= nil then
            say('Store all stopped. ' .. batch_text(b) .. (reason and (' ' .. reason) or ''), 'bad')
        end
    end

    local step_batch
    step_batch = function()
        local b = S.batch
        if b == nil or S.pending ~= nil then
            return
        end

        if S.bag ~= b.bag then
            return batch_stop('The place on the right changed.')
        end

        local why = blocked(false, true)
        if why then
            return batch_stop(why)
        end

        while b.next <= #b.slots do
            local one = b.slots[b.next]
            b.next = b.next + 1
            local ok, item = pcall(deps.inventory.get, one.slot, b.src)
            if ok and plain_stack(item) and item.id == b.itemId and not S.noDirect[direct_key(b.src, one.slot, item.id)] then
                local sel = { side = 'inv', slot = one.slot, src = b.src, id = item.id, count = item.count, extra = item.extra, flags = item.flags,
                              qty = item.count }
                S.sel = sel
                if start_put(sel) then
                    return
                end

                return batch_stop()
            end

            b.skipped = b.skipped + 1 -- (the stack moved or changed since the question)
        end

        -- all done
        S.batch, S.sel = nil, nil
        say(batch_text(b) .. ((b.merge and b.stored > 0) and ' Merging stacks...' or ''), 'ok')
        if b.merge and b.stored > 0 and S.mergeOff == nil then
            S.mergeAfter = { untilAt = now() + 20 }
        end
    end

    -- the player's yes
    function M.confirm_store_all()
        local plan = S.allAsk
        S.allAsk = nil
        if plan == nil then
            return false
        end

        local why = blocked()
        if why then
            say(why, 'bad')
            return false
        end

        S.confirm, S.armed = nil, nil
        S.batch = { itemId = plan.itemId, src = plan.src, slots = plan.slots, next = 1, stored = 0, qty = 0, skipped = plan.skipped,
                    bag = S.bag, merge = S.bag == 0 }
        step_batch()
        return true
    end

    -- Merge Stacks after Store all: as soon as the list allows it (it is read again after the deposits); given up
    -- after a while, or when there is nothing to join
    local function merge_after()
        local m = S.mergeAfter
        if m == nil or S.pending ~= nil or S.batch ~= nil then
            return
        end

        local verdict = M.check_merge()
        if verdict == 'ok' and blocked(false, true) == nil then
            S.mergeAfter = nil
            local id = new_reqid()
            begin_transfer({ reqid = id, op = 'merge', itemId = 0, qty = 0, row = 0, slot = 0, args = { id } })
        elseif verdict == 'none' or verdict == 'off' or now() > m.untilAt then
            S.mergeAfter = nil
            if verdict == 'wait' then
                say('Stored. The trove was not read in time to merge: press Merge stacks.', 'muted')
            end
        end
    end

    -- the unresolved transfer: ask the server again now
    function M.check_pending()
        local p = S.pending
        if p and (p.state == 'unresolved' or p.state == 'conflict') then
            p.state, p.nextCheck = 'unresolved', now()
        end
    end

    -- the server said it never saw the transfer: send the very same request again (same request id, same words)
    function M.retry_pending()
        local p = S.pending
        if p == nil or p.state ~= 'absent' then
            return false
        end

        local why = blocked(true)
        if why then
            say(why, 'bad')
            return false
        end

        p.state = 'sent'
        if not save_pending() then
            p.state = 'absent'
            return false
        end

        say('Sending the same transfer again...', 'muted')
        send_transfer()
        return true
    end

    -- ...or cancel it. "Not seen so far" is not "can never arrive": the cancellation is made by the server, which writes
    -- the request id down and refuses it from then on. Only its answer drops the transfer here. If the transfer turns
    -- out to have been carried out in the meantime, the server says so and it is resolved like any other.
    function M.cancel_pending()
        local p = S.pending
        if p == nil or p.state ~= 'absent' then
            return false
        end

        if S.avail ~= nil or not S.scopeFresh or S.paused then
            say('Waiting for the server...', 'muted')
            return false
        end

        p.state = 'voiding'
        say('Cancelling the transfer on the server...', 'muted')
        enqueue('void', { p.reqid }, 'stat', function(r)
            if S.pending ~= p then
                return
            end

            if r.ok and r.reqid == p.reqid and r.voided then
                clear_pending()
                say('Transfer cancelled. Nothing was moved.', 'muted')
                refresh_info()
            elseif r.ok and r.reqid == p.reqid then
                mark_unresolved() -- it was carried out after all: ask what became of it
            else
                p.state = 'absent'
                say('The server did not confirm the cancellation, so the transfer is kept.' .. (r.ok and '' or (' ' .. P.message(r.code))), 'warn')
                if not r.ok and r.code == 'epoch' then
                    scope_lost()
                end
            end
        end, function()
            if S.pending == p then
                p.state = 'absent'
                say('The server did not confirm the cancellation, so the transfer is kept. Try again.', 'warn')
            end
        end, true)
        return true
    end

    -- ------------------------------------------------------------ pages
    -- ------------------------------------------------------------ squad bags
    -- Every squad mate of the character has a bag of its own on the server, beside the account's trove. The list in
    -- the window shows ONE place at a time (S.bag: 0 = the trove, 1-9 = the bag of the mate in that slot), and every
    -- reading, deposit and withdrawal is made for that place - with the same requests, rules and recovery as for the
    -- trove (P.wire names the bag's request). "Move" carries a stored stack from the place shown to another one
    -- without touching the inventory. Which mates there are and how full their bags are is asked with "bags".
    -- A server from before squad bags answers badreq: bags are then not offered in this session.
    refresh_bags = function()
        if S.avail ~= nil or S.bagsOff ~= nil or S.char == nil then
            return
        end

        enqueue('bags', {}, 'read', function(r)
            if r.ok then
                S.bags, S.bagMode = r.bags, r.mode
                S.bagInfo = nil
                for _, one in ipairs(r.bags) do
                    if one.slot == S.bag then
                        S.bagInfo = one
                    end
                end

                if S.bag ~= 0 and S.bagInfo == nil then
                    M.set_bag(0) -- there is no mate in that slot (any more): back to the trove, and say so
                    say(P.message('nomate'), 'bad')
                end
            elseif r.code == 'badreq' or r.code == 'nobags' then
                S.bagsOff, S.bags = r.code, nil
                if S.bag ~= 0 then
                    M.set_bag(0)
                end
            end
        end)
    end

    function M.refresh_bags()
        refresh_bags()
    end

    -- the place the list shows: its number, a name for it, how many stacks it holds and may hold (nil while unknown)
    function M.where()
        if S.bag == 0 then
            return 0, 'Trove', S.info and S.info.used or nil, S.info and S.info.capacity or nil
        end

        local b = S.bagInfo
        return S.bag, b and (b.name .. '\'s bag') or ('Bag ' .. S.bag), b and b.used or nil, b and b.capacity or nil
    end

    -- Show another place. Refused while a transfer is being checked (its note names the place it was made for).
    function M.set_bag(slot)
        slot = math.floor(tonumber(slot) or -1)
        if slot < 0 or slot > 9 then
            return false
        end

        if slot == S.bag then
            return true
        end

        if S.pending ~= nil then
            say('A transfer is still being checked.', 'bad')
            return false
        end

        if slot ~= 0 and S.bagsOff ~= nil then
            say(P.message('nobags'), 'bad')
            return false
        end

        S.bag = slot
        S.sel, S.confirm, S.armed, S.mergeAsk = nil, nil, nil, nil
        S.rows, S.more, S.pageRev, S.pages, S.pageLoaded = {}, false, nil, { 0 }, false
        S.cat.rows, S.cat.loaded, S.cat.loading, S.cat.failed, S.cat.build, S.cat.rev, S.cat.got = {}, false, false, false, nil, nil, 0
        S.noDirect = {}
        S.bagInfo = nil
        for _, one in ipairs(S.bags or {}) do
            if one.slot == slot then
                S.bagInfo = one
            end
        end

        -- what waits to be read about the other place is not asked any more
        local kept = {}
        for _, q in ipairs(S.queue) do
            if not (q.kind == 'cat' or q.op == 'rows' or q.op == 'page' or q.op == 'item') then
                kept[#kept + 1] = q
            end
        end

        S.queue = kept
        say('', 'muted')
        if slot ~= 0 and S.bagInfo == nil then
            refresh_bags() -- whose bag this is and how full
        end

        if S.avail == nil and S.scopeFresh and S.info ~= nil then
            refresh_page()
        else
            refresh_info()
        end

        return true
    end

    -- Move the selected stored stack (the quantity chosen) from the place shown to another: 0 = the trove, 1-9 = the
    -- bag of the mate in that slot. Sent, recorded, recovered and cancelled like a deposit or withdrawal.
    function M.check_move(to)
        to = tonumber(to)
        if S.bagsOff ~= nil then
            return 'off', P.message('nobags')
        elseif to == nil or to < 0 or to > 9 or to == S.bag then
            return 'wait', 'Choose where to move it.'
        end

        return M.check_withdraw() -- the same stack, the same checks as taking it out
    end

    function M.move(to)
        local why = blocked()
        if why then
            say(why, 'bad')
            return false
        end

        local verdict, text = M.check_move(to)
        if verdict == 'ahead' then
            -- the server has not described this stack yet: it is asked, and the press is not remembered
            if S.sel ~= nil and S.sel.ask then
                S.sel.ask()
            end

            say('Asking the server about this item. Press Move again in a moment.', 'muted')
            return false
        elseif verdict ~= 'ok' then
            say(text or '', verdict == 'wait' and 'muted' or 'bad')
            return false
        end

        local sel, id = S.sel, new_reqid()
        to = math.floor(tonumber(to))
        return begin_transfer({ reqid = id, op = 'move', itemId = sel.itemId, qty = sel.qty, row = sel.row, slot = 0, from = S.bag, to = to,
                                bag = S.bag, args = { id, S.bag, to, sel.row, sel.itemId, sel.qty } })
    end

    function M.page_next()
        if S.more and #S.rows > 0 and not busy_with('read') then
            S.pages[#S.pages + 1] = S.rows[#S.rows].id
            S.sel = (S.sel and S.sel.side == 'trove') and nil or S.sel
            refresh_page()
        end
    end

    function M.page_prev()
        if #S.pages > 1 and not busy_with('read') then
            table.remove(S.pages)
            S.sel = (S.sel and S.sel.side == 'trove') and nil or S.sel
            refresh_page()
        end
    end

    function M.page_first()
        if #S.pages > 1 then
            S.pages = { 0 }
            S.sel = (S.sel and S.sel.side == 'trove') and nil or S.sel
            refresh_page()
        end
    end

    function M.page_number()
        return #S.pages
    end

    -- ------------------------------------------------------------ the window
    function M.set_open(open)
        open = open == true
        if open and not S.open and S.char ~= nil then
            refresh_info()
        end

        S.open = open
    end

    -- ------------------------------------------------------------ the wire

    local function unanswered(job)
        S.cur = nil
        if job.kind == 'mut' then
            if job.on_fail then
                job.on_fail('unknown')
            end
        elseif job.tries < cfg.retries then
            job.tries = job.tries + 1
            table.insert(S.queue, 1, job) -- asked again under a new tag: a late answer to the old one is ignored
        elseif job.on_fail then
            job.on_fail('unknown')
        end
    end

    local function send(job)
        local t = now()
        S.owned[job.line] = t
        job.said = string.match(job.line, '^/say%s+(.*)$') or job.line
        S.said[job.said] = t
        S.lastChat = t
        job.state, job.sentAt, job.lastLineAt = 'sent', t, nil
        job.firstSentAt = job.firstSentAt or t
        job.sinceOwn, job.sinceOther, job.sinceArea = T.own and (t - T.own) or nil, T.other and (t - T.other) or nil, T.area and (t - T.area) or nil
        T.own = t
        if S.cat.startedAt ~= nil and (job.op == 'rows' or job.op == 'page') then
            S.cat.requests = (S.cat.requests or 0) + 1
        end

        S.stats.sent = S.stats.sent + 1
        deps.send(job.line)
    end

    local function on_character(name)
        local keepOpen = S.open
        reset()
        S.open = keepOpen
        S.char = name
        if name == nil then
            return
        end

        S.resumeAt = now() + cfg.settle
        T.area = now()
        -- A note about an unfinished transfer can only be read once the server has said which world and character this
        -- is (adopt_scope). If there is any note under this name, ask now, also with the window closed.
        local okHas, has = pcall(function() return deps.store.has ~= nil and deps.store.has(name) end)
        if S.open or (okHas and has == true) then
            refresh_info()
        end
    end

    function M.tick()
        local t = now()
        local okName, name = pcall(deps.character)
        name = (okName and type(name) == 'string' and name ~= '') and name or nil
        if name ~= S.char then
            on_character(name)
        end

        if S.char == nil then
            return
        end

        for line, at in pairs(S.owned) do
            if t - at > 10 then
                S.owned[line] = nil
            end
        end

        for said, at in pairs(S.said) do
            if t - at > 10 then
                S.said[said] = nil
            end
        end

        if S.reject and t - S.reject.at > 1.0 then
            S.reject = nil
        end

        local cur = S.cur
        if cur and not S.paused and (cur.state == 'sent' or cur.state == 'accepted')
            and t - (cur.lastLineAt or cur.sentAt) > cfg.timeout then
            S.stats.timeouts = S.stats.timeouts + 1
            unanswered(cur)
        end

        -- the unresolved transfer comes before everything else
        local p = S.pending
        if p and p.state == 'unresolved' and t >= (p.nextCheck or 0) and not S.paused then
            if S.scopeFresh then
                ask_status()
            else
                refresh_info() -- first: is this still the world and character the transfer was made in?
            end
        end

        -- (the regular look at the server waits while the player has a stack selected and ready: the line it takes
        -- would be the second the transfer has to wait)
        local aboutToMove = S.sel ~= nil and S.sel.readyAt ~= nil and t - S.sel.readyAt < cfg.infoHold
        if S.open and S.pending == nil and t - S.lastInfoAt >= (S.infoGap or cfg.infoEvery) and S.cur == nil and #S.queue == 0
            and not aboutToMove then
            refresh_info()
        end

        -- (2026-12-10) which bags a deposit may come from: asked once, when nothing else waits (the trove is read first,
        -- as fast as before) and only when the game shows this character a Mog Satchel, Sack or Case at all
        if S.open and not S.srcsAsked and S.srcsOff == nil and S.info ~= nil and S.scopeFresh and S.avail == nil and S.cur == nil
            and #S.queue == 0 and type(deps.inventory.open_bags) == 'function' then
            local okB, any = pcall(deps.inventory.open_bags)
            if okB and any == true then
                S.srcsAsked = true
                refresh_sources()
            end
        end

        if deps.engaged then
            local okE, engaged = pcall(deps.engaged)
            engaged = okE and engaged == true
            if S.engaged ~= nil and engaged ~= S.engaged and S.open then
                refresh_info() -- the server decides; this only asks it again at once
            end

            S.engaged = engaged
        end

        -- (Store all) the next deposit once the last one is settled, and Merge Stacks after the last
        if S.batch ~= nil and S.pending == nil then
            step_batch()
        end

        if S.mergeAfter ~= nil then
            merge_after()
        end

        yield_ready()
        while S.cur == nil and #S.queue > 0 and not S.paused do
            local job
            if S.scopeFresh then
                job = take_next()
            else
                -- the server has not named itself (since the last login or change of area): only "info" may go
                for pass = 1, 2 do
                    for i, q in ipairs(S.queue) do
                        if q.op == 'info' then
                            job = table.remove(S.queue, i)
                            break
                        end
                    end

                    if job then
                        break
                    end

                    refresh_info()
                end
            end

            if job == nil then
                break
            end

            if prepare(job) then
                S.cur = job
            elseif job.on_fail then
                job.on_fail('bad request')
            end
        end

        cur = S.cur
        if cur and cur.state == 'ready' and not S.paused and t >= S.resumeAt and t - S.lastChat >= S.gap
            and not (deps.input_open and deps.input_open()) then
            send(cur)
        end
    end

    local function spoiled(job)
        S.stats.spoiled = S.stats.spoiled + 1
        unanswered(job)
    end

    -- text_in. Returns true when the line is XITrove's own traffic and should be hidden.
    function M.text_in(original, modified)
        local text = P.plain(original ~= nil and original or modified)
        local p, ptag = P.parse(text)
        if p ~= nil then
            local cur = S.cur
            local tag = p and p.tag or ptag
            if cur and (cur.state == 'sent' or cur.state == 'accepted') and tag == cur.tag then
                cur.state, cur.lastLineAt = 'accepted', now()
                if p == false then
                    spoiled(cur)
                    return true
                end

                local verdict = cur.asm.add(p)
                if verdict == 'bad' then
                    spoiled(cur)
                elseif verdict == 'done' then
                    local result = P.decode(cur.op, cur.asm.result())
                    if result == nil then
                        spoiled(cur)
                    else
                        S.cur = nil
                        S.stats.answers = S.stats.answers + 1
                        local e = M.D.ops[cur.op] or { n = 0, wait = 0, answer = 0, maxWait = 0, maxAnswer = 0, lines = 0, maxLines = 0 }
                        local waited = (cur.firstSentAt or cur.sentAt) - (cur.queuedAt or cur.sentAt)
                        local answered, count = now() - cur.sentAt, cur.asm.count or 0
                        e.n, e.wait, e.answer, e.lines = e.n + 1, e.wait + waited, e.answer + answered, e.lines + count
                        e.maxWait, e.maxAnswer, e.maxLines = math.max(e.maxWait, waited), math.max(e.maxAnswer, answered), math.max(e.maxLines, count)
                        M.D.ops[cur.op] = e
                        for _, rec in ipairs(cur.refusals or {}) do
                            if rec.outcome == 'sent again, no answer yet' then
                                rec.outcome = 'sent again and answered'
                            end
                        end
                        if cur.on_result then
                            cur.on_result(result)
                        end
                    end
                end
            else
                S.stats.ignored = S.stats.ignored + 1 -- late, repeated or not ours: never used
            end

            return true
        end

        local t = now()
        local cur = S.cur
        if string.sub(text, 1, 3) == '>> ' then
            local line = string.sub(text, 4)
            if S.owned[line] then
                S.reject = { at = t }
                if cur and cur.state == 'sent' and cur.line == line then
                    -- the game refused to send it: it never left this PC, so the same line may go again
                    S.stats.refused = S.stats.refused + 1
                    cur.rejects = cur.rejects + 1
                    -- what is known about this line (no text of it): for "/trove perf"
                    local rec = { op = cur.op, sinceOwn = cur.sinceOwn, sinceOther = cur.sinceOther, sinceArea = cur.sinceArea, spacing = S.gap,
                                  try = cur.rejects, outcome = 'sent again, no answer yet' }
                    local list = M.D.refused
                    list[#list + 1] = rec
                    if #list > 20 then
                        table.remove(list, 1)
                    end

                    cur.refusals = cur.refusals or {}
                    cur.refusals[#cur.refusals + 1] = rec
                    S.gap = math.min(cfg.maxInterval, math.max(S.gap, cfg.interval) * cfg.backoff)
                    if cur.rejects > cfg.rejects then
                        rec.outcome = 'given up after ' .. cur.rejects .. ' refusals'
                        unanswered(cur)
                    else
                        cur.state = 'ready'
                    end
                end

                return true
            end

            return false
        end

        if S.reject and t - S.reject.at <= 1.0 and string.match(text, '^%.%.%.%s*A command error occurred%.$') then
            S.reject = nil
            return true
        end

        local said = string.match(text, '^%S+ : (.+)$')
        if said and S.said[said] then
            if cur and cur.state == 'sent' and cur.said == said then
                cur.state = 'accepted'
            end

            return cfg.hideEcho == true
        end

        return false
    end

    -- any command the game is about to run: chat lines of the player or other addons count for the interval
    function M.command_seen(line)
        local text = P.plain(line)
        if text == '' or S.owned[text] then
            return
        end

        local first = string.match(text, '^(%S+)') or ''
        T.other = now()
        if string.sub(first, 1, 1) ~= '/' or ({ ['/say'] = 1, ['/s'] = 1, ['/party'] = 1, ['/p'] = 1, ['/linkshell'] = 1, ['/l'] = 1,
            ['/linkshell2'] = 1, ['/l2'] = 1, ['/tell'] = 1, ['/t'] = 1, ['/shout'] = 1, ['/sh'] = 1, ['/yell'] = 1, ['/emote'] = 1,
            ['/em'] = 1, ['/unity'] = 1, ['/u'] = 1 })[string.lower(first)] then
            S.lastChat = math.max(S.lastChat, now())
        end
    end

    -- zoning or logging out (true), zoned in (false)
    function M.zone(out)
        if out then
            S.paused = true
            disarm('Changing area: nothing was sent.', 'muted')
            S.mergeAsk = nil
            local cur = S.cur
            if cur and (cur.state == 'sent' or cur.state == 'accepted') then
                unanswered(cur) -- a transfer in flight becomes unresolved and is asked about after the zone
            end
        else
            S.paused = false
            T.area = now()
            S.resumeAt = now() + cfg.settle
            S.scopeFresh = false -- a new area can be another world: the server names itself again before anything else
            if S.open or S.pending ~= nil then
                refresh_info()
            end
            if S.pending and S.pending.state == 'unresolved' then
                S.pending.nextCheck = now() + cfg.settle
            end
        end
    end

    function M.busy()
        return S.cur ~= nil or #S.queue > 0
    end

    -- the timing counters as lines of text ("/trove perf"); M.diag_reset() starts them over
    function M.diag_lines()
        local D, out = M.D, {}
        local st = S.stats
        out[#out + 1] = string.format('lines sent %d, answers %d, timeouts %d, damaged answers %d, lines the game refused %d', st.sent, st.answers,
            st.timeouts, st.spoiled, st.refused)
        for _, op in ipairs({ 'info', 'rows', 'page', 'inv', 'item', 'put', 'take', 'merge', 'stat', 'void' }) do
            local e = D.ops[op]
            if e and e.n > 0 then
                out[#out + 1] = string.format('%s x%d: waited %.2f s (most %.2f), answered in %.2f s (most %.2f), %d answer lines at most', op, e.n,
                    e.wait / e.n, e.maxWait, e.answer / e.n, e.maxAnswer, e.maxLines)
            end
        end

        local l = D.lastLoad
        if l then
            out[#out + 1] = string.format('last full reading: %d stacks in %.1f s, %d requests%s%s', l.rows, l.seconds, l.requests,
                l.restarts > 0 and (', started over ' .. l.restarts .. ' times') or '', l.bulk and '' or ' (older server: page by page)')
        end

        local t = D.lastTransfer
        if t then
            if t.op == 'merge' then
                out[#out + 1] = string.format('last request (merge): %.2f s from the confirmation to the result; the trove is read again', t.seconds)
            else
                out[#out + 1] = string.format('last transfer (%s): %.2f s from the button to the result; list %s; %s', t.op, t.seconds,
                    t.kept and 'kept' or 'read again', t.direct and 'sent without asking first' or 'the server was asked about the stack first')
            end
        end

        if D.lastSelect then
            out[#out + 1] = string.format('last selection: ready after %.2f s', D.lastSelect)
        end

        out[#out + 1] = string.format('transfers %d (list kept %d times, %d sent without asking first, %d presses that waited for the server), full readings %d',
            D.transfers, D.kept, D.direct, D.armed, D.loads)
        local function secs(v)
            return v and string.format('%.2f s', v) or 'not known'
        end

        for i = math.max(1, #D.refused - 4), #D.refused do
            local r = D.refused[i]
            out[#out + 1] = string.format('refused line %d: %s (try %d), %s after this add-on\'s line before it, %s after another command, %s after login or a change of area, spacing then %.2f s; %s',
                i, r.op, r.try, secs(r.sinceOwn), secs(r.sinceOther), secs(r.sinceArea), r.spacing or 0, r.outcome)
        end
        return out
    end

    function M.diag_reset()
        M.D.ops, M.D.transfers, M.D.kept, M.D.loads, M.D.lastTransfer, M.D.lastLoad, M.D.lastSelect = {}, 0, 0, 0, nil, nil, nil
        M.D.direct, M.D.armed, M.D.refused, M.D.merges = 0, 0, {}, 0
    end

    return M
end

return C
