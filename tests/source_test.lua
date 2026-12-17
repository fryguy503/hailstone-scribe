-- Run from the checkout root with lua tests/source_test.lua.
local source = require("scribe.source")
local function value(x) return function() return x end end

local p = { in_zone = true, name = "Merrin", level = 66, class = 6, zone_id = 12 }
local world = { name = "Test", world = "Frostmere", host = "unused", world_host = "unused" }
local h = { player = value(p), server = value(world), zone_name = value("Hall") }
local tlo = {}
local src = source.new({ TLO = tlo }, h)

local who = src.identity()
assert(who.server == world.world and who.name == p.name and who.class == 6 and who.level == 66 and who.zone == 12)
assert(not who.scope:find("unused", 1, true))
world.name, world.world = "TestFrost", "mere"
assert(src.identity().scope ~= who.scope)
world.name, world.world = "Test", ""
assert(src.identity() == nil)
world.world = "Frostmere"
p.in_zone = false
assert(src.identity() == nil and src.cursor() == nil and src.bags() == nil)
p.in_zone = true

-- A missing slot still has a TLO proxy. Only the terminal call returns nil.
local slots = { [1] = 77, [720] = 48001 }
local combat = { [1] = 77, [2] = 0, [3] = 65534, [4] = 65535, [300] = 48002 }
tlo.Me = { Name = value(p.name), Book = function(i)
    assert(i >= 1 and i <= 720)
    return { ID = value(slots[i]) }
end, CombatAbility = function(i)
    assert(i >= 1 and i <= 300)
    return { ID = value(combat[i]) }
end }
local book = src.book()
assert(book[77] == "discipline" and book[48001] and book[48002] == "discipline")
assert(not book[1] and not book[0] and not book[65534] and not book[65535])
combat = setmetatable({}, {__index=function(_, i)
    if i == 300 then p.zone_id = 13 end
end})
assert(src.book() == nil)
p.zone_id = 12
slots, combat = {}, {}
assert(next(src.book()) == nil)
tlo.Me.Name = value(nil)
assert(src.book() == nil)

local function scroll(id, n)
    return { scroll_spell = id, id = 101, icon = 34, classes = 32, name = "Test scroll", stack = n }
end
local pack = { [0] = scroll(77, 2), [3] = scroll(78, 1) }
local gear = {
    [22] = scroll(100, 1), [23] = scroll(77, 0), [24] = { click_spell = 100 },
    [32] = { bag_slots = 4 }, [33] = scroll(80, 3),
}
function h.item(slot, sub)
    if sub == nil then return gear[slot] end
    assert(slot == 32 and sub >= 0 and sub < 4)
    return pack[sub]
end
local bags = src.bags()
assert(bags[77].count == 3 and bags[78].count == 1 and not bags[80] and not bags[100])
assert(bags[77].mask == 32 and bags[77].item == 101 and bags[77].icon == 34)
local held = src.cursor()
assert(held.id == 80 and held.count == 3 and held.label == "Test scroll")
gear[33] = { scroll_spell = 0 }
assert(src.cursor() == nil)

local ranks = 0
function tlo.Spell(id)
    ranks = ranks + 1
    assert(id == 77 or id == 80 or id == 81)
    return { Rank = value(2) }
end
function h.spell(id)
    if id == 79 then return end -- the host returns no values for a missing record
    return { name = "Test spell", spell_icon = 42, is_skill = id == 80, category = id == 81 and 27 or 0,
             class_level = { 255, 0, id == 78 and 255 or 63 } }
end
local spell = src.spell(77)
assert(spell.id == 77 and spell.levels[3] == 63 and spell.icon == 42 and spell.rank == 2)
assert(not spell.discipline and src.spell(78).rank == nil and src.spell(79) == nil and ranks == 1)
local disc = src.spell(80)
assert(disc.discipline and disc.rank == 2 and src.spell(81).discipline and ranks == 3)

local npc, stockSize = 1000, 3
local function offer(id, price, qty)
    return {
        Scroll = { SpellID = value(id) }, ID = value(101), Icon = value(34), Name = value("Test scroll"),
        BuyPrice = value(price), MerchQuantity = value(qty), Classes = value(2),
        Class = function(i) return { ID = value(({ 2, 6 })[i]) } end,
    }
end
local stock = { offer(77, 0, 4), offer(0, 120, 8), offer(78, nil, 0xffffffff) }
tlo.Zone = { Name = value(nil) }
local merchant = {
    Open = value(true), ItemsReceived = value(false), CleanName = value("Maris"),
    ID = function() return npc end, Items = function() return stockSize end,
    Item = function(i) return stock[i] end,
}
tlo.Merchant = merchant
assert(src.merchant() == nil)
merchant.ItemsReceived = value(true)
local shop = src.merchant()
assert(shop.name == "Maris" and shop.zone == "Hall" and #shop.items == 2)
local a, b = table.unpack(shop.items)
assert(a.id == 77 and a.mask == 34 and a.price == 0 and a.qty == 4)
assert(b.id == 78 and b.qty == nil and b.price == nil)

-- Stock changes and zone/merchant switches invalidate the entire scan.
for _, change in ipairs({
    function() npc = npc + 1 end,
    function() stockSize = stockSize + 1 end,
    function() p.zone_id = p.zone_id + 1 end,
    function() world.world = "Elsewhere" end,
    function() merchant.Open = value(false) end,
}) do
    merchant.Item = function(i)
        if i == 3 then change() end
        return stock[i]
    end
    assert(src.merchant() == nil)
    stockSize = #stock
end
print("Scribe source tests passed")
