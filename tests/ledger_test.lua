-- Run from the checkout root with lua tests/ledger_test.lua.
package.path = "scribe/?.lua;" .. package.path
local Ledger = require("ledger")

local now = 200000
local function clock() return now end
local function actor(name, class, level)
    return { name = name, class = class, level = level, server = "Frostmere" }
end
local me = actor("Aster", 2, 65)
local source = {}
function source.spell(id)
    if id == 99 then return nil end
    if id <= 2 then
        return { id=id, name="Ice Ward", rank=id, levels={[2]=65, [6]=63, [12]=255} }
    end
    if id == 3 then return { id=id, name="Leaf [Fall]", rank=1, levels={[2]=0, [6]=50} } end
    return { id=id, name=("Sky %02d"):format(id), levels={[2]=60+id} }
end

local function new()
    local l = Ledger.new(me, nil, clock)
    l:record(me, {[1]=true}, {[2]={count=1, item=102}}, source)
    return l
end

-- Exact spell IDs matter, even when two ranks share a title.
do
    local l = new()
    now = now - 86400
    l:record(actor("Old", 2, 65), {[2]=true}, nil, source)
    now = now + 86400
    l:record(actor("Knows", 6, 63), {[2]=true}, nil, source)
    l:record(actor("Later", 6, 62), {}, nil, source)
    l:record(actor("Wizard", 12, 70), {}, nil, source)
    l:record(actor("Unseen", 2, 65), nil, {}, source)
    l:record(me, nil, nil, source)
    local v = l:view{tab="inspector", selected=2}
    assert(v.detail.id == 2 and v.detail.rank == 2 and #v.people == 6)
    local expected = {
        {"Aster", "Can learn"}, {"Knows", "Already known"}, {"Later", "Learn later"},
        {"Wizard", "Ineligible"}, {"Old", "Stale"}, {"Unseen", "Unknown"},
    }
    for i, row in ipairs(v.people) do
        assert(row.name == expected[i][1] and row.status == expected[i][2], row.name)
    end
    assert(v.people[1].required == 65 and v.people[3].required == 63)
    assert(v.people[4].required == nil)
    local wizard = l:view{tab="book", character="Wizard", hi=255}
    assert(wizard.count == 0 and wizard.total == 0 and #wizard.ranks == 0)
    local known = l:view{tab="inspector", selected=1, status="Already known"}
    assert(#known.people == 1 and known.people[1].name == me.name)
    for _, i in ipairs({5, 6}) do
        local book = l:view{tab="book", character=expected[i][1], kind="Missing"}
        assert(book.unavailable == expected[i][2])
        for _, row in ipairs(book.rows) do assert(row.status == book.unavailable) end
    end
    -- An item's class restriction can narrow the scroll's recipients.
    l:observe({id=2, item=102, mask=2}, source, true)
    local restricted = l:view{tab="inspector", selected=l.selected, status="Ineligible"}
    assert(#restricted.people == 3)
    l:observe({id=99, item=199}, source, true)
    local unresolved = l:view{tab="inspector", selected=l.selected, status="Unknown"}
    assert(#unresolved.people == 6)
end

-- Level 255 rules out a class, even on a direct lookup or a previously saved scroll.
do
    local spells = {}
    function spells.spell(id)
        local levels = {}
        for i = 1, 16 do levels[i] = 255 end
        if id == 255 then levels[16] = 254 end
        return {id=id, name="Ward "..id, levels=levels}
    end
    local l = Ledger.new(me, nil, clock)
    l:record(me, {[20]=true}, {[21]={item=121,count=3}}, spells)
    l:observe({id=22,item=122}, spells, true)
    l:register(spells.spell(23), true)
    l:visit({name="Ira", zone="Grove", items={{id=24,price=100},{id=255,price=12}}}, spells)
    local v = l:view{tab="inspector", source="Catalog"}
    assert(v.count == 1 and v.detail.id == 255 and l.focus == 0)
    assert(not l.data.people.Aster.book[20] and not l.data.people.Aster.bags[21])
    assert(not l.data.scrolls[21] and not l.data.scrolls[22] and not l.data.scrolls[24])
    assert(not l.data.vendors["Grove / Ira"].stock[24])
    assert(l:view{tab="shop", browse=true}.count == 1)
    l:record(actor("Bryn", 16, 253), {}, {}, spells)
    local book = l:view{tab="book", kind="Learn later", hi=255}
    assert(book.count == 1 and book.rows[1].level == 254 and book.rows[1].id == 255)

    l:merge({
        scrolls={[25]={item=125,at=now}},
        list={[25]={qty=3},[26]={qty=2},[255]={qty=1}},
        vendors={["Port / Sol"]={name="Sol",zone="Port",at=now,stock={[25]={price=10,at=now}}}},
    })
    l:restore(spells)
    local shop = l:view{tab="shop"}
    assert(shop.count == 1 and shop.listCount == 1 and shop.need == 1)
    assert(shop.cost == 12 and shop.missingPrice == 0 and #shop.vendors == 1)
    assert(l:view{source="Vendors"}.count == 1 and l:view{tab="inspector"}.count == 1)
end

do
    local l = new()
    for id = 3, 15 do l:register(source.spell(id)) end
    l:register({id=16, name="No metadata"})
    l:register({id=17, name="NPC", levels={[2]=255}})
    local v = l:view{tab="book", kind="Missing", rank=2, search="iCE", lo=65, hi=65}
    assert(v.total == 4 and v.actual == 1 and v.count == 1 and v.rows[1].id == 2)
    assert(l:view{tab="book", kind="Learn later"}.count == 10)
    assert(l:view{tab="book", observed=true}.total == 2)
    assert(l:view{tab="book", search="Leaf"}.count == 0)
    assert(l:view{tab="book", rank=-1, hi=65}.count == 2)
    assert(l:view{source="Catalog", search="[fall]"}.rows[1].id == 3)
    assert(l:view{source="Catalog", search="14"}.count == 1)
    assert(l:view{source="In bags"}.count == 1)
    local last = l:view{tab="inspector", source="Catalog", locate=15, selected=15}
    assert(last.count == 15 and last.pages == 2 and last.page == 2 and #last.rows == 5)
    assert(last.detail.id == 15 and l:view{source="Catalog", page=99}.page == 2)
    local empty = l:view{tab="inspector", page=9, search="no match"}
    assert(empty.page == 1 and empty.pages == 1 and empty.count == 0 and not empty.detail)
    for i = 1, 9 do l:record(actor("Druid"..i, 6, 63), {}, nil, source) end
    l:record(me, nil, nil, source)
    local roster = l:view{tab="inspector", selected=2, rosterPage=2}
    assert(roster.rosterPages == 2 and #roster.people == 2)
    local druid = l:view{tab="book", character="Druid1", kind="Missing", lo=50, hi=50}
    assert(druid.class == 6 and druid.total == 3 and druid.count == 1 and druid.rows[1].id == 3)
end

-- Old spellbook snapshots have no evidence for missing disciplines. Membership
-- in Combat Abilities also identifies custom disciplines without the stock flag.
do
    local warrior = actor("Rook", 1, 65)
    local alt = actor("Vale", 1, 65)
    local saved = {people={Vale={name=alt.name,class=1,level=65,bookAt=now,book={[43]=true}}}}
    local src = {spell=function(id)
        return {id=id, name=id==43 and "Ward" or "Riposte", rank=id-39,
            levels={[1]=id==44 and 255 or 60}, discipline=id==40 or id==41}
    end}
    local l = Ledger.new(warrior, saved, clock)
    l:restore(src)
    l:register(src.spell(41))
    l:record(warrior, {[40]="discipline",[42]="discipline",[43]=true,[44]="discipline"}, {}, src)
    local book = l:view{tab="book"}
    assert(book.count==4 and book.total==4 and book.actual==3 and not l.catalog[44])
    local missing = l:view{tab="book",kind="Missing"}
    assert(missing.count==1 and missing.rows[1].id==41 and missing.rows[1].discipline)
    local known = l:view{tab="book",kind="Known",rank=3}
    assert(known.count==1 and known.rows[1].id==42 and known.rows[1].discipline)
    local v = l:view{tab="inspector",selected=40}
    assert(v.detail.discipline and v.people[1].status=="Already known")
    assert(v.people[2].name=="Vale" and v.people[2].status=="Unknown" and not v.people[2].at)
    local prior = l:view{tab="book",character="Vale",kind="Missing"}
    assert(prior.noCombat and prior.total==1 and prior.actual==1 and prior.count==0)
    assert(l:view{tab="book",character="Vale",search="42"}.rows[1].status=="Unknown")
    l:record(warrior, nil, {}, src)
    assert(l:view{tab="book",kind="Known"}.count==3)

    local restored = Ledger.new(alt, l.data, clock)
    restored:restore(src)
    restored:register(src.spell(41)) -- Unobserved catalog entries return with the scan.
    restored:record(alt, {}, {}, src)
    assert(restored:view{tab="book",kind="Missing"}.count==4)
    assert(restored:view{tab="inspector",selected=42}.detail.discipline)
    assert(restored:view{tab="book",character="Rook",kind="Known"}.count==3)
    -- The concurrent save kept Rook and updated Vale's book.
    restored:merge({people={Rook=restored.data.people.Rook,
        Vale={name="Vale",class=1,level=65,bookAt=now+1,book={[43]=true}}}})
    now = now + 1
    assert(restored:view{tab="book"}.noCombat)
    now = now + 86400
    assert(restored:view{tab="inspector",selected=42,status="Stale"}.people[1].name=="Rook")
end

do
    local l = new()
    l:record(actor("Merrin", 6, 64), nil, {[2]={count=5, item=102}}, source)
    l:record(me, nil, nil, source)
    l:visit({name="Ira", zone="Grove", items={
        {id=2, price=400}, {id=2, price=250, qty=3}, {id=1, price=0},
    }}, source)
    now = now + 5
    l:visit({name="Sol", zone="Port", items={{id=2, price=250, qty=1}, {id=3}}}, source)
    local shop = l:view{tab="shop", browse=true, vendor="Grove / Ira", search="2"}
    assert(shop.count == 1 and shop.rows[1].vendor.price == 250 and shop.rows[1].vendor.qty == 3)
    assert(l:view{source="Vendors"}.count == 3)
    local alt = l:view{source="Alt stock"}.rows[1]
    assert(alt.vendor.name == "Sol" and alt.vendor.at == now)
    assert(alt.bags == 1 and #alt.alts == 1 and alt.alts[1].count == 5 and alt.alts[1].at == now-5)
    for id = 1, 3 do l:edit("toggle", id) end
    l:edit("more", 2)
    l:edit("more", 2)
    l:edit("more", 3)
    local list = l:view{tab="shop"}
    -- Deduct only the current bag. A zero quote is known and an absent one stays unknown.
    assert(list.listCount == 3 and list.need == 5 and list.cost == 500 and list.missingPrice == 2)
    l:edit("done", 2)
    assert(l:view{tab="shop"}.cost == 0)
    for _ = 1, 100 do l:edit("more", 1); l:edit("less", 3) end
    assert(l.data.list[1].qty == 99 and l.data.list[3].qty == 1)
    local quoted = now
    now = now + 20
    l:visit({name="Sol", zone="Port", items={{id=3}}}, source)
    assert(l:view{tab="shop", search="2"}.rows[1].vendor.at == quoted)
    l:visit({name="Sol", zone="Port", items={{id=2,price=400}}}, source)
    assert(l:view{tab="shop", search="2"}.rows[1].vendor.name == "Ira")
end

do
    local l = new()
    l:edit("toggle", 1)
    l:edit("toggle", 1) -- Local deletion must win over a concurrent edit.
    l:edit("toggle", 2)
    l:edit("more", 2)
    local remote = {
        list = {[1]={qty=2}, [2]={qty=7}, [3]={qty=4}},
        people = { Aster = {name="Aster", class=2, level=65,
            bookAt=now-1, book={}, bagsAt=now+1, bags={[2]=3}} },
    }
    l:merge(remote)
    now = now + 1
    l:restore(source)
    assert(not l.data.list[1] and l.data.list[2].qty == 2 and l.data.list[3].qty == 4)
    assert(l.data.people.Aster.book[1] and l.data.people.Aster.bags[2] == 3)
    local list = l:view{tab="shop"}
    assert(list.count == 2 and list.need == 4 and list.missingPrice == 4)
end
-- Character management works before a single spell has been observed. Its
-- paged bridge records must not send the spellbook or bag tables to the UI.
do
    local l = Ledger.new(me, nil, clock)
    for i = 1, 9 do l:record(actor("Alt"..i, 6, 60+i), {}, {}, source) end
    l:record(me, {}, {}, source)
    local q = {tab="characters", search="aLT", page=2}
    local v = l:view(q)
    assert(v.pages==2 and v.count==9 and #v.rows==1 and v.rows[1].name=="Alt9")
    local row = v.rows[1]
    assert(row.class==6 and row.level==69 and row.bookAt==now and row.bagsAt==now)
    assert(not row.book and not row.bags)
    assert(l:view{tab="characters",search="["}.count==0)
    assert(not l:removeCharacter(me.name) and not l:removeCharacter("Missing"))
    l.readOnly = true
    assert(l:view(q).readOnly and not l:removeCharacter("Alt9"))
    l.readOnly = false
    assert(l:removeCharacter("Alt9") and not l:removeCharacter("Alt9"))
    v = l:view(q)
    assert(v.page==1 and #v.rows==8 and v.rows[1].name=="Alt1")
end

do
    local l, alt = new(), actor("Merrin", 6, 64)
    l:record(alt, {[3]="discipline"}, {[2]={count=5, item=102}}, source)
    l:record(me, nil, nil, source)
    l:visit({name="Ira", zone="Grove", items={{id=2,price=250}}}, source)
    l:edit("toggle", 2)
    assert(l:view{tab="shop"}.rows[1].alts[1].name==alt.name)
    assert(l:view{tab="inspector",selected=3}.detail.discipline)
    l.dirty = false
    assert(l:removeCharacter(alt.name) and l.dirty)
    assert(not l.data.people.Merrin and l.data.people.Aster.book[1])
    local v = l:view{tab="shop"}
    assert(not v.rows[1].alts and v.rows[1].vendor.price==250 and v.rows[1].qty==1)
    assert(l:view{tab="book",character=alt.name}.character==me.name)
    assert(l:view{tab="inspector",source="Alt stock"}.count==0)
    assert(#l:view{tab="inspector",selected=1}.people==1)
    assert(l:view{tab="inspector",selected=3,source="Catalog"}.detail.discipline~=true)
    l:record(alt, {[1]=true}, {}, source)
    assert(l.data.people.Merrin.book[1] and not l.data.people.Merrin.book[3])
end
print("Scribe ledger tests passed")
