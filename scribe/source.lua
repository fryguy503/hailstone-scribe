-- The MQ script state has mq.TLO and require("hailstone"), not the pack's hs.UI.
-- Copy values out of the host. A merchant or inventory TLO may change under us.
local M = {}

local function positive(n)
    return type(n) == "number" and n > 0
end

local function named(s)
    return type(s) == "string" and s:find("%S") ~= nil
end

local function spellId(id)
    -- game/spells.h is_spell_id excludes the two reserved combat values.
    return positive(id) and id <= 0x7fffffff and id ~= 0xfffe and id ~= 0xffff
end

local function carried(it)
    if not it or not spellId(it.scroll_spell) then return nil end
    return {
        item = it.id, icon = it.icon, mask = it.classes, label = it.name,
        count = positive(it.stack) and it.stack or 1,
    }
end

local function classMask(it)
    -- Item.Class(n) indexes the set bits, not the class IDs.
    local n = it.Classes()
    if not n then return nil end
    local mask = 0
    for i = 1, n do
        local id = it.Class(i).ID()
        if not positive(id) or id > 16 then return nil end
        mask = mask | (1 << (id - 1))
    end
    return mask
end

function M.new(mq, h)
    local src = {}

    function src.identity()
        local p = h.player()
        -- GameState remains INGAME during zone transfers. in_zone does not.
        if not p or not p.in_zone or not named(p.name) or not positive(p.class)
            or not positive(p.level) or not positive(p.zone_id) then return nil end
        local s = h.server()
        if not s or not named(s.world) then return nil end
        -- A profile may list several worlds. This key never contains address fields.
        local profile = s.name or ""
        return {
            scope = #profile .. ":" .. profile .. s.world, server = s.world, unsaved = not named(profile),
            name = p.name, class = p.class, level = p.level, zone = p.zone_id,
        }
    end

    local function unchanged(start)
        local now = src.identity()
        return now and now.scope == start.scope and now.name == start.name
            and now.zone == start.zone and now.class == start.class and now.level == start.level
    end

    function src.book()
        local p = src.identity()
        local me = mq.TLO.Me
        -- A server can deny the Me root. That is different from an empty book.
        if not p or me.Name() ~= p.name then return nil end
        local book = {}
        for i = 1, 720 do -- Me.Book is one-based and sparse (game/spells.h kSpellBookSize).
            local id = me.Book(i).ID()
            if spellId(id) then book[id] = true end
        end
        -- Me.CombatAbility exposes the 300 sparse profile slots, including ranks
        -- the window hides. Keep an exact ID once even if both lists contain it.
        for i = 1, 300 do
            local id = me.CombatAbility(i).ID()
            if spellId(id) then book[id] = "discipline" end
        end
        if me.Name() == p.name and unchanged(p) then return book end
        return nil
    end

    function src.bags()
        local p = src.identity()
        if not p then return nil end
        local bags = {}
        local function add(it)
            local row = carried(it)
            if not row then return end
            local prev = bags[it.scroll_spell]
            if prev then
                prev.count = prev.count + row.count
                if prev.mask ~= row.mask then prev.mask = nil end
            else
                bags[it.scroll_spell] = row
            end
        end
        -- docs/scripting-reference.md "Inventory slots". Exclude bank and cursor.
        for slot = 23, 32 do
            local top = h.item(slot)
            if top then
                add(top)
                for sub = 0, (top.bag_slots or 0) - 1 do add(h.item(slot, sub)) end
            end
        end
        if unchanged(p) then return bags end
        return nil
    end

    function src.cursor()
        local p = h.player()
        if not p or not p.in_zone then return nil end
        local it = h.item(33)
        local row = carried(it)
        if row then row.id = it.scroll_spell end
        return row
    end

    function src.merchant()
        local p = src.identity()
        local m = mq.TLO.Merchant
        if not p or not m.Open() or not m.ItemsReceived() then return nil end
        local npc, n = m.ID(), m.Items()
        local name = m.CleanName() or m.Name()
        if not positive(npc) or not positive(n) or not named(name) then return nil end
        local zone = mq.TLO.Zone.Name()
        if not named(zone) then zone = h.zone_name(p.zone) end
        local items = {}
        for i = 1, n do
            local it = m.Item(i)
            -- Item.Spell may select a click effect even when a scroll effect exists.
            local id = it.Scroll.SpellID()
            if spellId(id) then
                local qty = it.MerchQuantity()
                -- The stock UI displays "--" for a nonpositive signed quantity.
                if not positive(qty) or qty > 0x7fffffff then qty = nil end
                items[#items + 1] = {
                    id = id, item = it.ID(), icon = it.Icon(), mask = classMask(it),
                    label = it.Name(), price = it.BuyPrice(), qty = qty,
                }
            end
        end
        if m.Open() and m.ItemsReceived() and m.ID() == npc and m.Items() == n and unchanged(p) then
            return { name = name, zone = named(zone) and zone or tostring(p.zone), items = items }
        end
        return nil
    end

    function src.spell(id)
        if not spellId(id) then return nil end
        local s = h.spell(id)
        if not s then return nil end
        local rank
        -- Both spells and disciplines can have ranks. Skip inaccessible effects.
        for _, level in ipairs(s.class_level) do
            if level > 0 and level < 255 then
                rank = mq.TLO.Spell(id).Rank()
                break
            end
        end
        return {
            id = id, name = s.name, icon = s.spell_icon, levels = s.class_level,
            -- Hailstone uses is_skill for combat abilities and category 27 for Disciplines.
            discipline = s.is_skill or s.category == 27, rank = rank,
        }
    end

    return src
end

return M
