-- Local observations are scoped by the server profile and world. Spell metadata is
-- resolved from the current client each session and never copied into a save.
local L = {}
L.__index = L
local DAY = 86400

function L.new(actor, saved, clock)
    saved = saved or {}
    for _, key in ipairs({"people", "scrolls", "vendors", "list"}) do
        saved[key] = saved[key] or {}
    end
    return setmetatable({
        actor = actor, data = saved, clock = clock or os.time, catalog = {}, index = {},
        revision = 1, edits = {}, progress = 0, focus = 0, selected = 0
    }, L)
end

function L:changed(save)
    self.revision = self.revision + 1
    if save then self.dirty = true end
end

local function valid(id)
    return type(id) == "number" and id > 0 and id ~= 65535 and id ~= 65534 and id <= 2147483647
end

local function required(spell, class)
    local n = spell.levels and spell.levels[class]
    if n and n > 0 and n < 255 then return n end
end

function L:register(spell, force)
    if not spell or not valid(spell.id) then return end
    if not force then
        if spell.skill then return end
        local caster = false
        for i = 1, 16 do
            if required(spell, i) then caster = true break end
        end
        if not caster then return end
    end
    if not self.catalog[spell.id] then
        self.index[#self.index + 1] = spell.id
        self.sorted = false
    end
    spell.find = spell.name:lower()
    self.catalog[spell.id] = spell
end

function L:resolve(id, source)
    if not valid(id) or self.catalog[id] then return end
    self:register(source.spell(id) or {id = id, name = "Unresolved spell #" .. id}, true)
end

function L:observe(r, source, focus)
    if not r or not valid(r.id) then return end
    self:resolve(r.id, source)
    local old = self.data.scrolls[r.id]
    local mask = r.mask
    if old and old.mask and not mask and old.item == r.item then mask = old.mask end
    if not old or old.item ~= r.item or old.icon ~= r.icon or old.mask ~= mask then
        self.data.scrolls[r.id] = {item = r.item, icon = r.icon, mask = mask, at = self.clock()}
        self:changed(true)
    end
    if focus then
        self.focus = self.focus + 1
        self.selected = r.id
        self:changed()
    end
end

function L:record(actor, book, bags, source)
    local now = self.clock()
    local prev = self.data.people[actor.name] or {}
    local c = {name = actor.name, class = actor.class, level = actor.level, book = prev.book,
        bookAt = prev.bookAt, bags = prev.bags, bagsAt = prev.bagsAt}
    if self.noBook then c.book, c.bookAt = nil, nil end
    if self.noBags then c.bags, c.bagsAt = nil, nil end
    if book then
        for id in pairs(book) do self:resolve(id, source) end
        c.book, c.bookAt = book, now
    end
    if bags then
        c.bags, c.bagsAt = {}, now
        for id, r in pairs(bags) do
            r.id = id
            self:observe(r, source)
            c.bags[id] = r.count
        end
    end
    self.data.people[c.name] = c
    self.actor = actor
    self:changed(true)
end

function L:visit(m, source)
    if not m then return end
    local key = m.zone .. " / " .. m.name
    local stock, now = {}, self.clock()
    for _, r in ipairs(m.items) do
        if valid(r.id) then
            self:observe(r, source)
            local last = stock[r.id]
            if not last or (r.price and (not last.price or r.price < last.price)) then
                stock[r.id] = {price = r.price, qty = r.qty, item = r.item, at = now}
            end
        end
    end
    if next(stock) then
        -- ItemsReceived can turn true before the final merchant row arrives.
        -- Retain previous observations with their own timestamps until re-seen.
        local prior = self.data.vendors[key]
        if prior then
            for id, item in pairs(prior.stock) do
                if not stock[id] then stock[id] = item end
            end
        end
        self.data.vendors[key] = {name = m.name, zone = m.zone, at = now, stock = stock}
        self:changed(true)
    end
end

function L:restore(source)
    for id in pairs(self.data.scrolls) do self:resolve(id, source) end
    for id in pairs(self.data.list) do self:resolve(id, source) end
    for _, c in pairs(self.data.people) do
        for id in pairs(c.book or {}) do self:resolve(id, source) end
    end
    self:changed()
end

-- A simultaneous session may have saved another character, vendor, or list edit.
function L:merge(remote)
    for _, key in ipairs({"people", "vendors", "scrolls"}) do
        for id, row in pairs(remote[key] or {}) do
            local old = self.data[key][id]
            if not old then self.data[key][id] = row
            elseif key == "people" then
                if (row.bookAt or 0) > (old.bookAt or 0) then
                    old.bookAt, old.book, old.level, old.class = row.bookAt, row.book, row.level, row.class
                end
                if (row.bagsAt or 0) > (old.bagsAt or 0) then old.bagsAt, old.bags = row.bagsAt, row.bags end
            elseif key == "vendors" then
                for spell, item in pairs(row.stock) do
                    if not old.stock[spell] or item.at > old.stock[spell].at then old.stock[spell] = item end
                end
                old.at = math.max(old.at,row.at)
            elseif row.at > old.at then self.data[key][id] = row end
        end
    end
    local list = remote.list or {}
    for id in pairs(self.edits) do list[id] = self.data.list[id] end
    self.data.list = list
    self:changed(true)
end

function L:edit(action, id)
    if not self.catalog[id] then return end
    local e = self.data.list[id]
    if action == "toggle" then
        if e then self.data.list[id] = nil
        else self.data.list[id] = {qty = 1, done = false} end
    elseif not e then return
    elseif action == "done" then e.done = not e.done
    elseif action == "more" then e.qty = math.min(99, e.qty + 1)
    elseif action == "less" then e.qty = math.max(1, e.qty - 1)
    else return end
    self.edits[id] = true
    self:changed(true)
end

local function freshness(c, now)
    if not c.bookAt or not c.book or c.bookAt > now then return "Unknown" end
    if now - c.bookAt >= DAY then return "Stale" end
end

local function status(s, c, now, mask)
    if not s.levels or c.class > 16 then return "Unknown" end
    local n = required(s, c.class)
    if not n or (mask and mask > 0 and mask & (1 << (c.class - 1)) == 0) then return "Ineligible" end
    local why = freshness(c, now)
    if why then return why end
    if c.book[s.id] then return "Already known" end
    return c.level >= n and "Can learn" or "Learn later"
end

local function offer(v, item)
    return {name = v.name, zone = v.zone, at = item.at, price = item.price, qty = item.qty}
end

local function page(rows, num, size)
    local last = math.max(1, math.ceil(#rows / size))
    num = math.max(1, math.min(num or 1, last))
    local result = {}
    for i = (num - 1) * size + 1, math.min(num * size, #rows) do result[#result + 1] = rows[i] end
    return result, num, last
end

local order = {["Can learn"]=1, ["Already known"]=2, ["Learn later"]=3, Ineligible=4, Stale=5, Unknown=6}
function L:inspect(v, q, id)
    local s, r = self.catalog[id], self.data.scrolls[id]
    if not s then return end
    local people = {}
    for _, c in pairs(self.data.people) do
        local key = status(s, c, v.now, r and r.mask)
        if not q.status or key == q.status then
            people[#people + 1] = {name=c.name, class=c.class, level=c.level, at=c.bookAt,
                required=required(s,c.class), status=key}
        end
    end
    table.sort(people, function(a,b)
        if a.status == b.status then return a.name < b.name end
        return order[a.status] < order[b.status]
    end)
    v.people, v.rosterPage, v.rosterPages = page(people, q.rosterPage, 8)
    v.detail = self:row(s)
    v.detail.levels = s.levels
end

function L:sort()
    if not self.sorted then
        -- Work on a copy. The script can yield mid-sort while the UI is still reading.
        local ordered = {}
        for i,id in ipairs(self.index) do ordered[i] = id end
        table.sort(ordered, function(a,b)
            local x, y = self.catalog[a].find, self.catalog[b].find
            if x == y then return a < b end
            return x < y
        end)
        self.index = ordered
        self.sorted = true
    end
end

function L:reindex()
    if not self.deferSort then self:sort() end
    self.seen, self.alts, self.best = {}, {}, {}
    for id in pairs(self.data.scrolls) do self.seen[id] = true end
    for _, c in pairs(self.data.people) do
        for id in pairs(c.book or {}) do self.seen[id] = true end
        if c.name ~= self.actor.name then
            for id, count in pairs(c.bags or {}) do
                local rows = self.alts[id] or {}
                rows[#rows + 1] = {name = c.name, count = count, at = c.bagsAt}
                self.alts[id] = rows
            end
        end
    end
    for _, rows in pairs(self.alts) do
        table.sort(rows, function(a,b) return a.at > b.at end)
    end
    for _, v in pairs(self.data.vendors) do
        for id, item in pairs(v.stock) do
            local best = self.best[id]
            local cost, prior = item.price or math.huge, best and best.price or math.huge
            if not best or cost < prior or (cost == prior and item.at > best.at) then self.best[id] = offer(v,item) end
        end
    end
    self.indexRevision = self.revision
end

function L:row(s, vendor)
    local id = s.id
    local c, item = self.data.people[self.actor.name], self.data.scrolls[id]
    local bags = not self.noBags and c and c.bags and (c.bags[id] or 0) or nil
    local e = self.data.list[id]
    return {id=id, name=s.name, icon=s.icon, itemIcon=item and item.icon, rank=s.rank,
        observed=self.seen[id] or false, vendor=vendor or self.best[id], bags=bags,
        alts=self.alts[id], qty=e and e.qty, done=e and e.done,
        need=e and not e.done and math.max(0, e.qty - (bags or 0)) or 0}
end

function L:view(q)
    if self.indexRevision ~= self.revision then self:reindex() end
    local active = self.data.people[self.actor.name]
    local c = self.data.people[q.character] or active
    local v = {server=self.actor.server, me=self.actor.name, now=self.clock(), progress=self.progress,
        listCount=0, cost=0, missingPrice=0, need=0, actual=0, total=0, error=self.error,
        characters={}, vendors={}, rows={}, ranks={}, character=c.name, class=c.class, level=c.level,
        bookAt=c.bookAt, bagsAt=active.bagsAt, unavailable=freshness(c, self.clock())}
    for name, person in pairs(self.data.people) do
        v.characters[#v.characters+1] = {name=name, class=person.class}
    end
    table.sort(v.characters, function(a,b) return a.name < b.name end)
    for key, m in pairs(self.data.vendors) do
        if next(m.stock) then v.vendors[#v.vendors+1] = key end
    end
    table.sort(v.vendors)
    for id, e in pairs(self.data.list) do
        local price = self.best[id] and self.best[id].price
        v.listCount = v.listCount + 1
        local n = e.done and 0 or math.max(0, e.qty - (not self.noBags and active.bags and active.bags[id] or 0))
        v.need = v.need + n
        if price then v.cost = v.cost + n * price else v.missingPrice = v.missingPrice + n end
    end

    local rows, rankSet = {}, {}
    local query = (q.search or ""):lower()
    local function matches(s)
        return query == "" or s.find:find(query, 1, true) or tostring(s.id) == query
    end
    if q.tab == "book" then
        for _, id in ipairs(self.index) do
            local s = self.catalog[id]
            local level = required(s, c.class)
            if level and (not q.observed or self.seen[id]) then
                if level <= c.level then
                    v.total = v.total + 1
                    if not v.unavailable and c.book[id] then v.actual = v.actual + 1 end
                end
                local rank = s.rank or -1
                if not rankSet[rank] then v.ranks[#v.ranks+1] = rank; rankSet[rank] = true end
                if matches(s) and (not q.rank or rank == q.rank) and level >= (q.lo or 1) and level <= (q.hi or 254) then
                    local key = status(s, c, v.now)
                    if key == "Can learn" then key = "Missing" end
                    if key == "Already known" then key = "Known" end
                    if v.unavailable or not q.kind or q.kind == key then
                        rows[#rows+1] = {id=id, level=level, status=key}
                    end
                end
            end
        end
        table.sort(v.ranks)
        if not q.byName then
            table.sort(rows, function(a,b)
                if a.level == b.level then
                    local x, y = self.catalog[a.id].find, self.catalog[b.id].find
                    if x == y then return a.id < b.id end
                    return x < y
                end
                return a.level < b.level
            end)
        end
    elseif q.tab == "shop" then
        if q.browse then
            for _, key in ipairs(v.vendors) do
                if not q.vendor or q.vendor == key then
                    local m = self.data.vendors[key]
                    for id, item in pairs(m.stock) do
                        if self.catalog[id] and matches(self.catalog[id]) then
                            rows[#rows+1] = {id=id, offer=offer(m, item), key=key}
                        end
                    end
                end
            end
        else
            for id in pairs(self.data.list) do
                if self.catalog[id] and matches(self.catalog[id]) then rows[#rows+1] = {id=id} end
            end
        end
        table.sort(rows, function(a,b)
            local x,y = self.catalog[a.id].find,self.catalog[b.id].find
            if x ~= y then return x < y end
            if a.id ~= b.id then return a.id < b.id end
            return (a.key or "") < (b.key or "")
        end)
    else
        for _, id in ipairs(self.index) do
            local s = self.catalog[id]
            if matches(s) and (q.source == "Catalog" or (not q.source and self.seen[id])
                or (q.source == "In bags" and active.bags and active.bags[id])
                or (q.source == "Alt stock" and self.alts[id])
                or (q.source == "Vendors" and self.best[id])) then
                rows[#rows+1] = {id=id}
            end
        end
    end
    local size = q.tab == "shop" and 8 or 10
    local num = q.page
    if q.locate then
        for i, value in ipairs(rows) do
            if value.id == q.locate then num = math.ceil(i / size); break end
        end
    end
    local visible
    visible, v.page, v.pages = page(rows, num, size)
    v.count = #rows
    local picked
    for _, value in ipairs(visible) do
        local row = self:row(self.catalog[value.id], value.offer)
        row.status, row.level = value.status, value.level
        v.rows[#v.rows+1] = row
        if row.id == q.selected then picked = row.id end
    end
    if q.tab == "inspector" and visible[1] then self:inspect(v, q, picked or visible[1].id) end
    return v
end
return L
