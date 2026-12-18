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
local busy, conflict
function store.save(scope, row)
    if busy then return nil, "locked" end
    if conflict then conflict=false; return nil, "conflict" end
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

-- A removal belongs to the named alt in the current session. Keep it queued
-- until the next pulse, even if the script was in the middle of a save.
bind("characters")
local roster = bridge.view({})
local session = roster.query.session
assert(roster.query.tab=="characters" and #roster.rows==2 and roster.me=="Kess")
assert(roster.listCount==1 and not roster.readOnly)
bridge.action(session, "display", 7, 107, 1)
local alt = saved[actor.scope].people.Vell
local me = saved[actor.scope].people.Kess
bridge.action(session-1, "removeCharacter", "Vell", alt.bookAt, alt.bagsAt)
bridge.action(session, "removeCharacter", "Kess", me.bookAt, me.bagsAt)
bridge.action(session, "removeCharacter", "Missing")
bridge.action(session, "removeCharacter", 7)
pulse()
roster = bridge.view(roster.query)
assert(roster.query.tab=="characters" and #roster.rows==2)
bridge.action(session, "removeCharacter", "Vell", alt.bookAt, alt.bagsAt-1)
pulse()
assert(#bridge.view(roster.query).rows==2 and bridge.view(roster.query).error:find("Vell"))
bridge.action(session, "removeCharacter", "Vell", alt.bookAt, alt.bagsAt)
assert(#bridge.view(roster.query).rows==2 and saved[actor.scope].people.Vell)
-- A simultaneous save added a different alt. A busy folder delays the
-- deletion through a zone change and the retry must merge both edits.
local remote = saved[actor.scope]
remote.people.Nell = clone(remote.people.Vell)
remote.people.Nell.name = "Nell"
busy, conflict = true, true
actor.zone = actor.zone + 1
pulse()
assert(saved[actor.scope].people.Vell)
busy = false
pulse(12)
local stored = saved[actor.scope]
assert(not stored.people.Vell and stored.people.Kess and stored.people.Nell)
assert(stored.list[9].qty==3 and stored.vendors["Hall / Teller"].stock[9].price==1150)
restart()
local stale = bridge.view({session=1,tab="book",character="Vell",role=6,page=3})
assert(stale.character=="Kess" and stale.query.character=="Kess" and not stale.query.role and stale.page==1)
-- Another session removed Nell. Updating our own book must not put her back.
saved[actor.scope].people.Nell = nil
conflict = true
bind("refresh")
pulse()
assert(not saved[actor.scope].people.Nell)
bind("characters")
assert(#bridge.view({}).rows==1)
actor.name = "Vell"
pulse()
assert(saved[actor.scope].people.Vell.book[7])
actor.name = "Kess"
pulse()
bind("characters")
roster = bridge.view({})
assert(#roster.rows==2)
-- A second session checked the target after the confirmation was shown.
-- The pending removal cannot replace that newer snapshot on a conflict.
alt = saved[actor.scope].people.Vell
bridge.action(roster.query.session, "removeCharacter", "Vell", alt.bookAt, alt.bagsAt)
alt.bookAt = t + 1
alt.book[11] = true
conflict = true
pulse()
local refreshed = bridge.view(roster.query)
assert(#refreshed.rows==2 and refreshed.error:find("Vell") and saved[actor.scope].people.Vell.book[11])

local before = writes
actor.scope, actor.unsaved = "temporary", true
pulse()
bind("characters")
assert(bridge.view({}).readOnly)
bind()
actor.zone = 4
pulse()
assert(not bridge.revision() and writes==before)
restart()
assert(bridge.revision() and writes==before)
print("Scribe runtime tests passed")
