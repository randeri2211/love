local Net = require "network.net"

-- What blocks change on their own, on every computer: the mana in a battery, how far along a forge is, whether an anchor
-- runs. Only the host runs them, a joined player's screens, tooltips and mana network(see ManaNetwork.follow) show its values
-- A block type says what to send: netLive = {field, ...}, plain values only. Anything that updates(map.tickers) or is
-- part of a mana network(map.manaNodes) can have one
local LiveSync = {}

local RATE = 4          -- Times a second changes are sent
local AGAIN = 2         -- Seconds until everything is sent again, for chunks a joined computer got since
local since, again = 0, 0
local sent = setmetatable({}, {__mode = "k"})       -- Host: block -> what was last sent, as text


function LiveSync.stateOf(block)
    -- Its live values as plain data, and as text to compare. Numbers are rounded, nobody sees a thousandth of a second
    local state, text = {}, {}
    for i, field in ipairs(block.netLive) do
        local value = block[field]
        if type(value) == "number" then
            value = math.floor(value * 10 + 0.5) / 10
        end
        state[field] = value
        text[i] = tostring(value)
    end
    return state, table.concat(text, "|")
end


function LiveSync.collect(all)
    -- The blocks whose values changed since they were last collected, all of them with all
    local list, seen = {}, {}
    local function look(block)
        if block.netLive == nil or seen[block] then
            return
        end
        seen[block] = true
        local state, text = LiveSync.stateOf(block)
        if all or sent[block] ~= text then
            sent[block] = text
            table.insert(list, {x = block.mx, y = block.my, state = state})
        end
    end
    for block in pairs(map.tickers) do
        look(block)
    end
    for block in pairs(map.manaNodes) do
        look(block)
    end
    return list
end


function LiveSync.hostStep(dt)
    since, again = since + dt, again + dt
    if since < 1 / RATE then
        return
    end
    since = 0
    local all = again >= AGAIN
    if all then
        again = 0
    end
    local list = LiveSync.collect(all)
    if #list > 0 then
        Net.broadcast({type = "live", list = list})
    end
end


function LiveSync.apply(list)
    for i, each in ipairs(list) do
        local x, y = tonumber(each.x), tonumber(each.y)
        local block = x and y and map:peek(x, y) or nil
        if block ~= nil and block.netLive ~= nil and type(each.state) == "table" then
            for j, field in ipairs(block.netLive) do
                local value = each.state[field]
                -- Of the kind it has, or its first value
                if value ~= nil and (block[field] == nil or type(value) == type(block[field])) then
                    block[field] = value
                end
            end
        end
    end
end


Net.on("live", function(message)
    if Net.role == "client" and game_state == IN_WORLD_STATE and type(message.list) == "table" then
        LiveSync.apply(message.list)
    end
end)

return LiveSync
