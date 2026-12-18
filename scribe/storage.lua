-- The full scope in each settings file guards against hash collisions.
local lfs = require('lfs')
local Store = {}

local function filename(prefix, scope)
    local hash = 2166136261
    for i = 1, #scope do
        hash = ((hash ~ scope:byte(i)) * 16777619) & 0xffffffff
    end
    return ('%s-%08x.lua'):format(prefix, hash)
end

local function read(path, scope)
    local mode, why, code = lfs.symlinkattributes(path, 'mode')
    if not mode and code == 2 then return {revision = 0, data = {}} end -- ENOENT
    assert(mode, why)
    assert(mode == 'file', 'Snapshot must be a regular file')

    -- Hailstone's settings-only loadfile validates the returned data in an empty environment.
    local record = assert(loadfile(path))()
    assert(type(record) == 'table' and record.version == 1 and type(record.data) == 'table'
        and math.type(record.revision) == 'integer' and record.revision > 0, 'Invalid snapshot')
    assert(record.scope == scope, 'Snapshot belongs to a different server')
    return record
end

function Store.new(mq, prefix)
    local store, revisions = {}, {}
    local function pathFor(scope)
        assert(type(scope) == 'string' and scope ~= '', 'Missing server scope')
        return mq.configDir .. '/' .. filename(prefix or 'snapshot', scope)
    end

    function store.load(scope)
        local ok, record = pcall(function() return read(pathFor(scope), scope) end)
        if not ok then return nil, tostring(record) end
        revisions[scope] = record.revision
        return record.data
    end

    local function replace(path, scope, data)
        local current = read(path, scope).revision
        if current ~= (revisions[scope] or 0) then return nil, 'conflict' end
        assert(current < math.maxinteger, 'Invalid snapshot revision')
        mq.pickle(path, {version = 1, scope = scope, revision = current + 1, data = data})
        revisions[scope] = current + 1
        return true
    end

    function store.save(scope, data)
        if type(data) ~= 'table' then return nil, 'Expected snapshot data' end
        local valid, path = pcall(pathFor, scope)
        if not valid then return nil, tostring(path) end

        -- mkdir is exclusive across clients. Always release it even if loadfile or pickle fails.
        local lock = path .. '.lock'
        local held, why = lfs.mkdir(lock)
        if not held then return nil, 'Cannot lock ' .. lock .. ' (' .. tostring(why) .. ')' end
        local ok, saved, err = pcall(replace, path, scope, data)
        local released, message = lfs.rmdir(lock)
        if not released then return nil, 'Cannot release ' .. lock .. ' (' .. tostring(message) .. ')' end
        if not ok then return nil, tostring(saved) end
        return saved, err
    end
    return store
end

return Store
