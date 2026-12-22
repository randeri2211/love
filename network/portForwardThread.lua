-- The thread that talks to the router(see network/portForward, which starts it, and network/upnp): asking takes seconds
-- and would stop the game. It does one command at a time in the order they came, so closing a port and opening it again
-- right after cant cross. Commands: {type = "open", id, port}, {type = "close"}, {type = "quit"}
-- Every open is answered with {type = "opened", id, port, ok, address, reason, by}, and again after each renewal
local commands, answers, name, lease = ...
local Upnp = require "network.upnp"

local current = nil         -- The open command the port is open for
local service = nil         -- The router service that forwards it, nil when the forwarding isnt ours to remove


local function close()
    if service ~= nil then
        Upnp.unmap(service, current.port)
    end
    current, service = nil, nil
end


local function open(command)
    current, service = command, nil
    local result = {ok = false, reason = "none"}
    -- A newer command waiting(the host already stopped) ends the search
    for i, each in ipairs(Upnp.discover(function() return commands:getCount() > 0 end)) do
        result = Upnp.map(each, command.port, name, lease)
        if result.ok then
            service = result.ours and each or nil
            break
        end
    end
    answers:push({type = "opened", id = command.id, port = command.port, ok = result.ok, address = result.address,
        reason = result.reason, by = result.by})
end


while true do
    local command = nil
    if current ~= nil then
        -- The router forgets the port after lease seconds, so a game that crashed doesnt leave it open. Asked again
        -- well before that, which also brings it back after the router restarted
        command = commands:demand(lease / 3)
        if command == nil then
            open(current)
        end
    else
        command = commands:demand()
    end
    if command ~= nil then
        if command.type == "open" then
            close()
            open(command)
        elseif command.type == "close" then
            close()
        elseif command.type == "quit" then
            close()
            answers:push({type = "quit"})
            break
        end
    end
end
