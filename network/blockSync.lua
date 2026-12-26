local Net = require "network.net"
local Map = require "world_utils.map"
local ChestBlock = require "blocks.chestBlock"

-- Blocks changing on every computer(see docs/multiplayer-network.md, step 4)
-- Only the host changes the world: a joined player's digging and building are their commands, acted on there
-- The host notes every cell that changed in a step(placed, removed or damaged, see Map.onChange) and at the end of the
-- step sends what each of those cells holds now, the way a save keeps a block(Map.blockEntry). A cell changed many
-- times in one step(a laser) is sent once
local BlockSync = {}

local changed = {}      -- Host: cells changed this step, "x,y" -> {x, y}


Map.onChange = function(changedMap, x, y)
    -- Only the host's own world is sent, a world being made or loaded isnt anyone else's yet
    if Net.role == "host" and changedMap == map then
        changed[x .. "," .. y] = {x, y}
    end
end


function BlockSync.pending()
    -- Cells waiting to be sent, for tests
    local count = 0
    for key in pairs(changed) do
        count = count + 1
    end
    return count
end


function BlockSync.hostStep()
    -- The changed cells as they are now, to every joined computer
    if next(changed) == nil then
        return
    end
    local list = {}
    for key, cell in pairs(changed) do
        local x, y = cell[1], cell[2]
        -- A chunk unloaded since(far from everyone, kept running by an anchor) is read back for it
        local block, loaded = map:peek(x, y)
        if loaded == false then
            block = map:get(x, y)
        end
        table.insert(list, {x = x, y = y, block = Map.blockEntry(block)})
    end
    changed = {}
    Net.broadcast({type = "blocks", list = list})
end


-- A joined computer: the cells are what the host says
Net.on("blocks", function(message)
    if Net.role ~= "client" or game_state ~= IN_WORLD_STATE or type(message.list) ~= "table" then
        return
    end
    for i, cell in ipairs(message.list) do
        local x, y = tonumber(cell.x), tonumber(cell.y)
        if x ~= nil and y ~= nil and x == math.floor(x) and y == math.floor(y) then
            map:set(x, y, map:blockOfEntry(cell.block, x, y))
        end
    end
end)


-- A chest's name goes to everyone at once: whoever isnt looking into the chest sees it too(a bound automaton's screen)
ChestBlock.onNamed = function(chest)
    if Net.role == "host" then
        Net.broadcast({type = "named", x = chest.mx, y = chest.my, name = chest.customName})
    end
end


Net.on("named", function(message)
    local x, y = tonumber(message.x), tonumber(message.y)
    if Net.role ~= "client" or game_state ~= IN_WORLD_STATE or x == nil or y == nil then
        return
    end
    local chest = map:peek(x, y)
    if chest ~= nil and chest.chest then
        chest:rename(message.name)
    end
end)


Net.onStop(function()
    changed = {}
end)

return BlockSync
