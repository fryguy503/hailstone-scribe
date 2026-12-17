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
local function hit(id)
    if id ~= "##s_"..tostring(clicked) then return false end
    clicked = nil
    return true
end
local function none() end
local bridge = {
    revision=function() return model.revision end,
    view=function(q)
        if not q.tab then q={tab="inspector",session=1} end
        local v = model:view(q)
        query, v.query = q,q
        return v
    end,
    action=function(session, kind, id)
        assert(session==1)
        if kind=="display" then inspected=id
        elseif kind=="close" then closed=true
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
    Cond={},WindowFlags={},GetIO=function() return {width=1280,height=720,uiScale=1} end,
    GetCursorScreenPos=function() return 0,0 end,
    Begin=function() return true,true end, Seconds=function() return now end,
    InputTextWithHint=function(_,_,s) return s,false end,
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
local function frame(id)
    clicked, seen, labels, now = id, {}, {}, now+1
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
ui.Begin=function() return false,false end
frame()
assert(closed)
print("Scribe window tests passed")
