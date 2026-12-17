local draw = dofile("lib/scribe_window.lua")
local API = hs.UI
local items, stamp, previous = {}, -1

ui.window("Scribe", function()
    if not API.session.InGame() then
        previous, stamp, items = nil, -1, {}
        return
    end
    local plugin = API.plugins.Get("script:scribe")
    if not plugin or not plugin.revision then return end

    -- An inspected scroll is a separate source from a cursor item. Report each
    -- change once so an open display never steals a subsequent manual selection.
    local second = ui.Seconds()
    if previous and stamp ~= second then
        stamp = second
        for i = 1, 6 do
            local item = API.inventory.DisplayItemData(i)
            local spell = item and item.scrollSpell
            if spell and spell > 0 then
                if items[i] ~= item.id then
                    plugin.action(previous, "display", spell, item.id, item.icon)
                    items[i] = item.id
                end
            else items[i] = nil end
        end
    end
    local epoch = draw(plugin)
    if epoch and epoch ~= previous then
        previous, items, stamp = epoch, {}, -1
    end
end)
