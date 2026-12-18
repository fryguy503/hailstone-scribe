package.path = 'scribe/?.lua;' .. package.path

-- Model Hailstone's settings-only loadfile and atomic pickle without touching player data.
local files, locks = {}, {}
local lastPath, unreadable, writeError, duringWrite
local mq = {configDir = 'mock/settings'}
local function copy(t)
    if type(t) ~= 'table' then return t end
    local out = {}
    for k, v in pairs(t) do out[k] = copy(v) end
    return out
end
function mq.pickle(path, record)
    if duringWrite then duringWrite() end
    if writeError then error(writeError) end
    files[path], lastPath = copy(record), path
end
local function mockLoad(path)
    if files[path] == 'broken' then return nil, 'Invalid settings syntax' end
    return function() return copy(files[path]) end
end
package.preload.lfs = function()
    return {
        symlinkattributes = function(path, key)
            assert(key == 'mode')
            if unreadable then return nil, 'Access denied', 13 end
            if not files[path] then return nil, 'Missing', 2 end
            if files[path] == 'link' then return 'link' end
            return 'file'
        end,
        mkdir = function(path)
            if locks[path] then return nil, 'Exists', 17 end
            locks[path] = true
            return true
        end,
        rmdir = function(path)
            assert(locks[path])
            locks[path] = nil
            return true
        end,
    }
end
local Store = require('storage')
local realLoad = loadfile
loadfile = mockLoad
local store, other = Store.new(mq), Store.new(mq)
local world = 'Profile/../: ?*|<1>\0Frostmere'
assert(next(assert(store.load(world))) == nil)
assert(next(assert(other.load(world))) == nil)
local roster = {Aelira = {book = {[102] = true, [105] = "discipline"}, combatScanned = true, seen = 42}}
assert(store.save(world, roster))
local file = lastPath
assert(file:match('^mock/settings/snapshot%-%x+%.lua$'))
local windows = Store.new(mq, 'window')
assert(windows.save(world, {visible = false}))
assert(lastPath:match('^mock/settings/window%-%x+%.lua$'))
assert(Store.new(mq, 'window').load(world).visible == false)
roster.Aelira.seen = 43
local loaded = assert(store.load(world))
assert(loaded.Aelira.seen == 42 and loaded.Aelira.book[102])
assert(loaded.Aelira.combatScanned and loaded.Aelira.book[105] == "discipline")
assert(store.save(world .. ' B', {another = true}))
assert(lastPath ~= file and assert(store.load(world .. ' B')).another)

-- A second client cannot replace a newer version or enter another client's critical section.
local result, err = other.save(world, {})
assert(result == nil and err == 'conflict')
loaded = assert(other.load(world))
loaded.Liora = {level = 62}
duringWrite = function()
    duringWrite = nil
    local ok, message = store.save(world, {})
    assert(not ok and message:find('Cannot lock'))
end
assert(other.save(world, loaded))
result, err = store.save(world, {})
assert(result == nil and err == 'conflict')
assert(assert(store.load(world)).Liora.level == 62)

local good = files[file]
local function refuses()
    local data, why = store.load(world)
    assert(data == nil and why)
    local before = files[file]
    local ok, msg = store.save(world, {})
    assert(ok == nil and msg and before == files[file] and not next(locks))
end
unreadable = true
refuses()
unreadable = false
for _, bad in ipairs({'link', 'broken', {}, {version = 1, data = {}, revision = 2, scope = 'wrong'}}) do
    files[file] = bad
    refuses()
end
files[file] = good
writeError = 'File too large'
assert(not store.save(world, {}) and files[file] == good and not next(locks))
writeError = nil
assert(store.save(world, loaded))
assert(not store.save('', {}) and not store.load('') and not store.save(world, 'invalid'))
loadfile = realLoad
print('Scribe storage tests passed')
