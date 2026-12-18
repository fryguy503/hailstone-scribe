-- Exercise the real entry point across pulses. Never access a real profile or network.
package.path = "scribe/?.lua;" .. package.path
local t = 200000
local bridge, saved, bind = {}, {}
local actor = {name="Vell", level=65, class=2, zone=1, scope="server-one", server="Frostmere"}
local cursor, offer, denied, resolved, learned
local function clone(data)
    if type(data) ~= "table" then return data end
    local out = {}
    for k,v in pairs(data) do out[k] = clone(v) end
    return out
end

os.time = function() return t end
local mq = {
    gettime = function() return t * 1000 end,
    bind = function(name, handler) assert(name == "/scribe"); bind = handler end,
    delay = function(ms) coroutine.yield(ms) end
}
package.loaded.mq = mq
package.loaded.hailstone = {
    ui_function = function(key, fn) bridge[key] = fn end,
    menu = function(label,command) assert(label == "Scribe" and command == "/scribe") end,
}
local source = {
    identity = function() return clone(actor) end,
    book = function() if not denied then return {[7]=true,[8]=learned and "discipline" or nil} end end,
    bags = function() if not denied then return {[9]={item=80, count=1}} end end,
    spell = function(id)
        if id == 8 then return {id=id,name="Guard",levels={[2]=60},discipline=true,rank=1} end
        if id == 60002 and resolved then return {id=id,name="Effect",levels={[2]=255}} end
        if id < 13 or id == 60001 then return {id=id,name="Spell "..id,levels={[2]=60},rank=1} end
    end,
    merchant = function() return clone(offer) end,
    cursor = function() return cursor end,
}
package.loaded.source = {new = function() return source end}
local store = {}
function store.load(scope) return clone(saved[scope] or {}) end
local busy
function store.save(scope, row)
    if busy then return nil, "locked" end
    saved[scope]=clone(row)
    return true
end
local windows, settings, writes = {}, {}, 0
function windows.load(key) return clone(settings[key] or {}) end
function windows.save(key, row)
    if busy then return nil, "locked" end
    writes = writes + 1
    settings[key] = clone(row)
    return true
end
package.loaded.storage = {new=function(_, prefix) return prefix == "window" and windows or store end}
local script = coroutine.create(assert(loadfile("scribe/init.lua")))
local function pulse(seconds)
    t = t + (seconds or 1)
    local ok, ms = coroutine.resume(script)
    assert(ok, ms)
    assert(ms ~= 5000 and coroutine.status(script) == "suspended", "poll failed")
end

pulse()
assert(bridge.revision() and saved[actor.scope].people.Vell.book[7])
local v = bridge.view({})
assert(v.query.tab == "inspector" and v.count==2)
bind()
assert(bridge.revision()==false)
bind("book")
v = bridge.view(v.query)
assert(v.query.tab=="book" and v.total==12 and v.actual==1 and v.count==11)

-- Learning a tome changes ownership on the next book poll without reopening Scribe.
learned = true
pulse(10)
v = bridge.view(v.query)
assert(v.actual==2 and v.count==10)
bind("refresh")
pulse()
local snapshot = saved[actor.scope].people.Vell
assert(snapshot.combatScanned and snapshot.book[8]=="discipline")
bind("8")
pulse()
v = bridge.view(v.query)
assert(v.detail.discipline and v.people[1].status=="Already known")
learned = false
bind("refresh")
pulse()
v = bridge.view(v.query)
assert(v.people[1].status=="Can learn")

-- A merchant and an item display arrive after startup, including an extended ID.
offer = {name="Teller",zone="Hall",items={{id=9,item=80,price=1150,qty=3}}}
bridge.action(v.query.session,"display",60001,160,43)
pulse()
v = bridge.view(v.query)
assert(v.detail.id==60001 and v.query.tab=="inspector")
cursor = {id=9,item=80,mask=2}
pulse()
v = bridge.view(v.query)
assert(v.detail.id==9 and v.detail.vendor.price==1150 and v.detail.bags==1)
bridge.action(v.query.session,"toggle",9)
bridge.action(v.query.session,"more",9)
pulse()
bind("shop")
v = bridge.view(v.query)
assert(v.query.tab=="shop" and v.need==1 and v.cost==1150 and saved[actor.scope].list[9].qty==2)
denied = true
bind("refresh")
pulse()
v = bridge.view(v.query)
assert(v.cost==2300 and v.unavailable=="Unknown" and v.rows[1].bags==nil)
denied, cursor, offer = false, nil, nil
bind("refresh")
pulse()
local firstSession = v.query.session
actor.name = "Kess"
pulse()
v = bridge.view(v.query)
assert(v.me=="Kess" and #v.people==2 and v.listCount==1)
local back = clone(actor)
actor.scope, actor.server = "server-two", "Springwatch"
pulse()
v = bridge.view(v.query)
assert(v.listCount==0 and #v.characters==1 and #v.vendors==0)
bridge.action(firstSession,"toggle",9)
pulse()
assert(bridge.view(v.query).listCount==0)
actor = nil
pulse()
assert(bridge.revision()==false)
actor = back
pulse()
v = bridge.view(v.query)
assert(v.listCount==1 and v.query.session~=firstSession)
bind("60001")
pulse()
v = bridge.view(v.query)
assert(v.detail.id==60001)
-- A direct lookup can resolve an unknown scroll to an unusable effect.
bridge.action(v.query.session,"display",60002,161,44)
pulse()
v = bridge.view(v.query)
assert(v.detail.id==60002 and v.people[1].status=="Unknown")
resolved = true
bind("60002")
pulse()
v = bridge.view(v.query)
assert(v.count==0 and not v.detail)
bind("book")
v = bridge.view(v.query)
cursor = {id=60002,item=161}
pulse()
v = bridge.view(v.query)
assert(v.query.tab=="book")
for _=1,301 do pulse(0) end
assert(bridge.view(v.query).progress==100)
-- An edit queued in the same pulse as zoning must survive a busy snapshot.
busy = true
bridge.action(v.query.session,"more",9)
actor = nil
pulse()
busy = false
pulse(12)
assert(saved["server-one"].list[9].qty==3)
-- A saved book cannot substitute for a denied read when starting a new session.
actor, denied = back, true
pulse()
local unknown = bridge.view({})
assert(unknown.unavailable=="Unknown" and unknown.need==3)

-- Recreate the entire script, keeping only the simulated config folder.
local function restart()
    script = coroutine.create(assert(loadfile("scribe/init.lua")))
    pulse()
end
denied, cursor = false, nil
settings, writes = {}, 0
restart()
local epoch = bridge.view({}).query.session
assert(writes==0)
bridge.action(epoch, "close")
assert(not bridge.revision() and not bridge.view({}) and writes==0)
actor.name = "Vell"
pulse()
assert(bridge.revision() and writes==1) -- close saved to Kess before the switch
bridge.action(epoch, "close")
assert(bridge.revision()) -- stale close cannot affect the new character
actor.name = "Kess"
actor.scope = "server-two"
pulse()
assert(bridge.revision())
actor.scope = "server-one"
restart()
assert(not bridge.revision())
actor.zone = 2
pulse(60)
assert(not bridge.revision() and writes==1)
bind()
pulse()
restart()
assert(bridge.revision() and writes==2)
for _, arg in ipairs({"show", "book", "shop", "refresh", "Spell 7"}) do
    bind()
    pulse()
    restart()
    assert(not bridge.revision())
    bind(arg)
    pulse()
    restart()
    assert(bridge.revision())
end

-- A transient failure must not reshow the window when changing zones.
busy = true
bind()
actor.zone = 3
pulse()
assert(not bridge.revision())
busy = false
pulse(12)
restart()
assert(not bridge.revision())
-- A toggle sent before the player is available applies to the saved state.
actor = nil
restart()
bind()
actor = back
pulse()
assert(bridge.revision())
pulse()
restart()
assert(bridge.revision())

local key = next(settings)
assert(key and not next(settings, key))
settings[key] = {visible = "false"}
restart()
assert(bridge.revision()) -- only a boolean false can hide Scribe
local before = writes
actor.scope, actor.unsaved = "temporary", true
pulse()
bind()
actor.zone = 4
pulse()
assert(not bridge.revision() and writes==before)
restart()
assert(bridge.revision() and writes==before)
print("Scribe runtime tests passed")
