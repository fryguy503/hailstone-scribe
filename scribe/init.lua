-- Scribe reads client state. Its only command toggles or filters this add-on.
local mq = require("mq")
local h = require("hailstone")
local src = require("source").new(mq, h)
local Storage = require("storage")
local store, windows = Storage.new(mq), Storage.new(mq, "window")
local Ledger = require("ledger")

local model, session, visible = nil, 0, true
local command, request, lastCursor, display
local refresh = false
local scanLimit = 45000 -- Stock RoF2. Observations and direct lookups accept higher IDs.
local nextSpell, nextBook, nextBags, nextVendor, nextSave, nextCursor
local saveSoon, pending = false, {}
local unsaved, retryAt = {}, 0
local windowScope, windowDirty
local early, pendingWindows = {}, {}

local function same(a,b)
    return a and b and a.scope == b.scope and a.name == b.name and a.zone == b.zone
end

local function window(action)
    -- A command can arrive before the first book scan finishes. Toggle the
    -- character's restored choice, even if the previous character differed.
    if not model then
        early[#early+1] = action
        return
    end
    local show = action == "open" or action == "toggle" and not visible
    if show == visible then return end
    visible = show
    if not model.actor.unsaved then
        pendingWindows[windowScope], windowDirty = show, true
    end
end

local function restoreWindow(actor)
    -- The ledger is shared between characters. A window belongs to just one.
    local key = #actor.name .. ":" .. actor.name .. actor.scope
    if key ~= windowScope then
        windowScope = key
        visible = pendingWindows[key]
        if visible == nil then
            local settings = not actor.unsaved and windows.load(key)
            visible = not settings or settings.visible ~= false
        end
    end
end

local function saveWindows()
    windowDirty = false
    for key, show in pairs(pendingWindows) do
        local settings = {visible = show}
        local ok, err = windows.save(key, settings)
        if not ok and err == "conflict" and windows.load(key) then
            ok = windows.save(key, settings)
        end
        if ok and pendingWindows[key] == show then pendingWindows[key] = nil end
    end
end

local function save(m)
    if not m or not m.dirty or m.readOnly then return true end
    local scope = m.actor.scope
    local ok, err = store.save(scope, m.data)
    if not ok and err == "conflict" then
        local current = store.load(scope)
        if current then
            m:merge(current)
            if m == model then m:restore(src) end
            ok, err = store.save(scope, m.data)
        end
    end
    if ok then
        m.dirty, m.edits, m.characterEdits = false, {}, {}
        if m.error then m.error = nil; m:changed() end
    elseif not m.error then
        m.error = "Save failed. Retrying."
        m:changed()
        print("Scribe could not save its observations. Check the script config folder.")
    end
    return ok
end

local function start(actor)
    local data, problem
    local waiting = unsaved[actor.scope]
    if waiting then data = waiting.data
    elseif not actor.unsaved then data, problem = store.load(actor.scope) end
    local m = Ledger.new(actor, data)
    m.deferSort = true
    if waiting then m.edits, m.characterEdits = waiting.edits, waiting.characterEdits end
    if actor.unsaved or problem then
        m.readOnly = true
        m.error = actor.unsaved and "No saved server profile. Session only." or "Snapshot unreadable. Session only."
    end
    m:restore(src)
    local book, bags = src.book(), src.bags()
    if not same(src.identity(), actor) then return end
    -- An inaccessible current book must not be passed off as a fresh observation.
    m.noBook, m.noBags = not book, not bags
    m:record(actor, book, bags, src)
    m:sort()
    unsaved[actor.scope] = nil
    restoreWindow(actor)
    session, model = session + 1, m
    for _, action in ipairs(early) do window(action) end
    early = {}
    nextSpell, nextBook, nextBags = 1, os.time() + 10, os.time() + 4
    nextVendor, nextSave, nextCursor = 0, 0, 0
    lastCursor, display, pending = nil, nil, {}
end

local function open(tab, text)
    window("open")
    command = {tab = tab, search = text or ""}
    if model then model:changed() end
end

mq.bind("/scribe", function(first, ...)
    local key = first and first:lower()
    if not key or key == "" then window("toggle")
    elseif key == "book" or key == "shop" or key == "characters" then open(key)
    elseif key == "refresh" then refresh = true; window("open")
    elseif key == "scan" then
        local n = tonumber((...))
        if n and n >= 45000 and n <= 1000000 then
            scanLimit = math.floor(n)
            if model then model:changed() end
        else print("Usage: /scribe scan <last spell ID, 45000 to 1000000>") end
    elseif key == "show" or key == "inspector" then open("inspector")
    else
        local text = table.concat({first, ...}, " ")
        local id = tonumber(text)
        if id and id > 0 and id % 1 == 0 and id <= 2147483647 then request = id end
        open("inspector", text)
    end
end)
h.menu("Scribe", "/scribe")

-- The Modern pack asks for a page only on a revision or user input. No host
-- objects, unbounded spell tables or disk operations cross this bridge.
h.ui_function("revision", function()
    if not model or not visible then return false end
    return session .. "/" .. model.revision
end)
h.ui_function("view", function(q)
    local m = model
    if not m or not visible then return nil end
    if q.session ~= session then q = {tab="inspector"} end
    if command then
        q = {tab=command.tab, search=command.search}
        if q.tab == "book" then q.kind = "Missing" end
        if q.search ~= "" then q.source = "Catalog" end
        command = nil
    elseif q.tab ~= "characters" and m.focus > (q.focus or 0) then
        q = {tab="inspector", selected=m.selected, locate=m.selected}
    end
    -- A cached spellbook page may still point at a removed character.
    if q.tab == "book" and q.character and not m.data.people[q.character] then
        q.character, q.role, q.page = m.actor.name, nil, 1
    end
    q.focus, q.session = m.focus, session
    local v = m:view(q)
    q.locate, q.page, q.rosterPage = nil, v.page, v.rosterPage
    if v.detail then q.selected = v.detail.id end
    v.query = q
    return v
end)
h.ui_function("action", function(epoch, action, id, ...)
    if not model or epoch ~= session then return end
    if action == "close" then window("close")
    elseif action == "refresh" then refresh = true
    elseif action == "removeCharacter" then
        if visible and type(id) == "string" and model.data.people[id] then
            local bookAt, bagsAt = ...
            pending[#pending+1] = {action, id, {bookAt=bookAt, bagsAt=bagsAt}}
        end
    elseif action == "display" then
        if type(id) == "number" and id > 0 then
            local item, icon = ...
            display = {id=id, item=item, icon=icon}
        end
    elseif type(id) == "number" then
        -- Queue list edits while a save or a long scan is suspended between pulses.
        pending[#pending+1] = {action, id}
    end
end)

local function poll()
    -- Save on the next pulse, outside the UI callback and before changing actors.
    local retry = os.time() >= retryAt
    if windowDirty or retry then saveWindows() end
    local actor = src.identity()
    if model then
        for _, edit in ipairs(pending) do
            if edit[1] == "removeCharacter" then
                if model:removeCharacter(edit[2], edit[3]) then saveSoon = true end
            else
                model:edit(edit[1], edit[2])
                saveSoon = true
            end
        end
        pending = {}
    end
    if model and not same(actor, model.actor) then
        local previous = model
        model = nil
        if not save(previous) then unsaved[previous.actor.scope] = previous end
        command, request = nil, nil
    end
    if retry then
        for scope, waiting in pairs(unsaved) do
            if save(waiting) then unsaved[scope] = nil end
        end
        retryAt = os.time() + 10
    end
    if not actor then return 300 end
    if not model then start(actor) end
    local m = model
    if not m then return 250 end
    local now = os.time()
    if refresh then
        nextBook, nextBags, nextVendor, nextCursor, nextSave = 0, 0, 0, 0, 0
        refresh = false
    end
    if display then
        local r = display
        display = nil
        m:observe(r, src, true)
    end
    if request then
        local s = src.spell(request)
        request = nil
        if s then
            m:register(s, true)
            command = {tab="inspector", search=tostring(s.id)}
            m:changed()
        end
    end
    if mq.gettime() >= nextCursor then
        local held = src.cursor()
        if held and held.item ~= lastCursor then m:observe(held, src, visible) end
        lastCursor = held and held.item
        nextCursor = mq.gettime() + 300
    end
    if now >= nextBook or now >= nextBags then
        local book, bags
        if now >= nextBook then
            book = src.book()
            m.noBook = not book
            nextBook = now + 10
        end
        if now >= nextBags then
            bags = src.bags()
            m.noBags = not bags
            nextBags = now + 4
        end
        if not same(actor, src.identity()) then return 100 end
        m:record(actor, book, bags, src)
    end
    if now >= nextVendor then
        local merchant = src.merchant()
        if merchant and same(actor, src.identity()) then m:visit(merchant, src) end
        nextVendor = now + (merchant and 5 or 1)
    end
    if now >= nextSave or saveSoon then
        saveSoon = false
        nextSave = now + (save(m) and 60 or 10)
    end
    if nextSpell <= scanLimit then
        -- Build the local class catalog incrementally, not in a UI callback.
        -- Only publish finished chunks. The host may pause this coroutine mid-loop.
        local batch = {}
        local stop = math.min(scanLimit, nextSpell + 149)
        for id = nextSpell, stop do
            if not m.catalog[id] then batch[#batch + 1] = src.spell(id) end
        end
        if not same(actor, src.identity()) then return 100 end
        for _, s in ipairs(batch) do m:register(s) end
        nextSpell = stop + 1
        local progress = math.floor(stop * 10 / scanLimit) * 10
        if progress ~= m.progress then
            m:sort()
            m.progress = progress
            m:changed()
        end
        return 0
    end
    if not m.sorted then m:sort(); m:changed() end
    return 150
end

while true do
    local ok, delay = pcall(poll)
    if not ok then
        if model then model.error = "Read failed. Retrying."; model:changed() end
        print("Scribe: " .. tostring(delay))
        delay = 5000
    end
    mq.delay(delay)
end
