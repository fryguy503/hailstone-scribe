-- Run the shipped Modern window against a deterministic script bridge and one
-- simulated click per frame. Actual Hailstone rendering is checked separately.
local ledger = require("scribe.ledger")
local now = 220000
local c = {name="Elen", level=61, class=6, server="Frostmere"}
local model = ledger.new(c, {}, function() return now end)
local src = {spell=function(id)
    return {id=id, name="Spell "..id, levels={[6]=61}, icon=id, rank=1, discipline=id==3}
end}
model:record(c, {[1]="discipline"}, {[2]={item=50,count=1}}, src)
model:visit({name="Seller", zone="Hill", items={{id=3, item=51, price=1030}}}, src)
local clicked, closed, query, seen, registered, inspected, labels
local controls, search, removed
local epoch, visible = 1, true
local viewport = {width=1280,height=720,uiScale=1}
local function hit(id,x,y,right,bottom)
    assert(x>=0 and y>=0 and right<=viewport.width and bottom<=viewport.height, id)
    controls[id:sub(5)] = true
    if id ~= "##s_"..tostring(clicked) then return false end
    clicked = nil
    return true
end
local function none() end
local bridge = {
    revision=function() return visible and epoch.."/"..model.revision end,
    view=function(q)
        if q.session~=epoch then q={tab="inspector",session=epoch} end
        local v = model:view(q)
        q.page = v.page
        query, v.query = q,q
        return v
    end,
    action=function(session, kind, id, bookAt, bagsAt)
        assert(session==epoch)
        if kind=="display" then inspected=id
        elseif kind=="close" then closed=true
        elseif kind=="removeCharacter" then
            local row = model.data.people[id]
            assert(row.bookAt==bookAt and row.bagsAt==bagsAt)
            assert(model:removeCharacter(id))
            removed=id
        else model:edit(kind,id) end
    end
}
hs = {UI={
    plugins={Get=function(key) assert(key=="script:scribe"); return bridge end},
    spells={Icon=function(id) seen[id]=true; return true,0,0,1,1 end},
    character={ClassName=function() return "Druid" end},
    session={InGame=function() return true end},
    inventory={DisplayItemData=function(i)
        if i==6 then return {scrollSpell=3,id=51,icon=7} end
    end}
}}
ui = setmetatable({
    window=function(name,f) assert(name=="Scribe"); registered=f end,
    Cond={},WindowFlags={},GetIO=function() return viewport end,
    GetCursorScreenPos=function() return 0,0 end,
    Begin=function() return true,true end, Seconds=function() return now end,
    InputTextWithHint=function(id,_,s)
        if id=="##scribe_search" and search then return search,true end
        return s,false
    end,
}, {__index=function() return none end})

local theme = {
    color=setmetatable({}, {__index=function() return {1,1,1,1} end}),font={},
    Fit=function(s) return s end, Hit=hit, Button=hit, ClassColor=none, Icon=none,
    Text=function(_,_,s) labels[s]=(labels[s] or 0)+1 end
}
local load = dofile
function dofile(file)
    if file=="lib/style.lua" then return {Push=none,Pop=none} end
    if file=="lib/theme.lua" then return theme end
    return load("scribe/ui/modern/"..file)
end
dofile("scribe.lua")
local function frame(id,filter)
    clicked, seen, labels, now = id, {}, {}, now+1
    controls, search = {}, filter
    registered()
    assert(not clicked,"Unreachable widget "..tostring(id))
end

frame()
frame()
assert(inspected==3 and seen[1] and seen[2])
assert(labels.Discipline==2 and labels["Already known"] and labels["Discipline    #1    Rank 1"])
frame("person1")
frame()
assert(query.tab=="book" and query.kind=="Missing")
assert(labels.Discipline==1 and labels.Missing==2)
frame("list2")
frame()
assert(model.data.list[3].qty==1)
frame("tabshop")
frame()
assert(query.tab=="shop")
assert(labels.Discipline==1)
frame("more1")
frame("done1")
frame()
assert(model.data.list[3].qty==2 and model.data.list[3].done)
frame("vendors")
frame()
assert(query.browse)
assert(labels.Discipline==1)
frame("shop1")
frame()
assert(query.tab=="inspector" and query.selected==3)
assert(labels["Discipline    #3    Rank 1"] and labels["Can learn"])

-- The roster remains accessible even with no spells in the catalog.
epoch = 2
viewport = {width=735,height=480,uiScale=1.25}
model = ledger.new(c, {}, function() return now end)
local function add(name)
    model:record({name=name,level=53,class=6,server=c.server}, {}, {}, src)
    local person = model.data.people[name]
    person.bookAt, person.bagsAt = now-7200, now-300
    model:record(c, {}, {}, src)
end
for _,name in ipairs({"Alera","Bram","Celia","Dane","Frey","Gale","Hari","Iris"}) do add(name) end
frame("tabcharacters")
frame()
assert(query.tab=="characters" and labels["9 characters"] and labels["2h ago"] and labels["5m ago"])
assert(labels["Elen (You)"] and not controls.removeCharacterElen and not labels.Iris)
frame("removeCharacterBram")
assert(labels["Remove Bram from Scribe?"] and not removed)
frame("pagenext")
frame()
assert(labels.Iris and not controls.confirmRemoveBram and not labels.Bram)
frame(nil,"brAm")
frame()
assert(query.page==1 and labels.Bram and labels["1 character"])
frame("removeCharacterBram")
frame("cancelRemove")
frame()
assert(not removed and not controls.confirmRemoveBram)
frame("removeCharacterBram")
frame(nil,"")
frame()
assert(not controls.confirmRemoveBram and labels.Alera)
frame("removeCharacterBram")
frame("openBookAlera")
frame()
assert(query.tab=="book" and query.character=="Alera")
frame("tabcharacters")
frame()
assert(not controls.confirmRemoveBram)
frame("removeCharacterBram")
model.readOnly=true
model:changed()
frame()
assert(labels["Read only"] and not controls.removeCharacterBram and not controls.confirmRemoveBram)
model.readOnly=false
model:changed()
frame("removeCharacterBram")
visible=false
frame()
visible=true
frame()
assert(not controls.confirmRemoveBram)
frame("removeCharacterBram")
epoch = 3
frame("tabcharacters")
frame()
assert(not controls.confirmRemoveBram and not removed)

-- A background refresh must neither retarget a pending removal by row
-- number nor let a confirmation for a vanished record linger.
frame("removeCharacterAlera")
assert(model:removeCharacter("Alera"))
frame()
assert(not controls.confirmRemoveAlera and not controls.confirmRemoveBram)
frame("removeCharacterBram")
model.data.people.Bram.bagsAt=now
model:changed()
frame()
assert(not controls.confirmRemoveBram)
frame("removeCharacterBram")
add("Aster")
frame("confirmRemoveBram")
frame()
assert(removed=="Bram" and not labels.Bram and labels.Aster and not controls.confirmRemoveBram)
frame("removeCharacterAster")
ui.Begin=function() return false,false end
frame()
assert(closed)
ui.Begin=function() return true,true end
frame()
assert(not controls.confirmRemoveAster and labels.Aster)
print("Scribe window tests passed")
