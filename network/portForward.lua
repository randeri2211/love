local Net = require "network.net"
local Chat = require "ui.chat"

-- Opening the host's port to the internet(see docs/multiplayer-network.md): while hosting, the home router is asked to
-- forward the port to this computer, so friends can join without anyone setting the router up. The asking is done by
-- network/portForwardThread, this side starts it and tells the player how it went. Hosting works either way: a port
-- that couldnt be opened only means players outside the home network need another way in
local PortForward = {}

PortForward.LEASE = 3600        -- Seconds the router keeps the port open without being asked again
local QUIT_WAIT = 3             -- Seconds closing the game waits for the router to close the port

PortForward.lines = {}          -- What the player list shows about it(see main.lua: drawNetStatus)
local thread, commands, answers = nil, nil, nil
local id = 0                    -- Counts opens, an answer to an older one is ignored
local told = nil                -- What was last said, a renewal that changed nothing isnt told again


function PortForward.describe(answer)
    -- An answer of the thread in words: a line for the chat and log, and the lines of the player list
    if answer.ok then
        local address = answer.address or "your public address"
        return "Port " .. answer.port .. " is open to the internet",
            {"Friends join at " .. address, "Port " .. answer.port}
    end
    if answer.reason == "rule" then
        -- Usually forwarded by hand on the router's page, then friends can join already
        return "The router already has a rule for port " .. answer.port .. ", friends can join if it leads to this computer",
            {"The router has its own rule for port " .. answer.port, "Address " .. (answer.address or "not known")}
    end
    local why = "the router didnt answer or has UPnP off"
    if answer.reason == "refused" then
        why = "the router refused"
    elseif answer.reason == "taken" then
        why = "it already leads to " .. tostring(answer.by) .. ", try another port"
    elseif answer.reason == "shared" then
        why = "your router has no internet address of its own, use a tool like Tailscale"
    end
    return "Port " .. answer.port .. " is not open to the internet: " .. why, {"Not open to the internet"}
end


function PortForward.open(port)
    -- Asks the router to forward a port to this computer, the answer comes later(see PortForward.update)
    if thread == nil or not thread:isRunning() then
        commands, answers = love.thread.newChannel(), love.thread.newChannel()
        thread = love.thread.newThread("network/portForwardThread.lua")
        thread:start(commands, answers, GAME_NAME, PortForward.LEASE)
    end
    id = id + 1
    told = nil
    PortForward.lines = {"Asking the router..."}
    commands:push({type = "open", id = id, port = port})
end


function PortForward.close()
    -- Stops forwarding, without waiting for the router
    id = id + 1
    told = nil
    PortForward.lines = {}
    if thread ~= nil and thread:isRunning() then
        commands:push({type = "close"})
    end
end


function PortForward.update()
    -- Tells the host how the asking went
    if thread == nil then
        return
    end
    local problem = thread:getError()
    if problem ~= nil then
        Net.say("Opening the port failed: " .. problem)
        thread = nil
        PortForward.lines = Net.role == "host" and {"Not open to the internet"} or {}
        return
    end
    local answer = answers:pop()
    while answer ~= nil do
        if answer.type == "opened" and answer.id == id then
            local text, lines = PortForward.describe(answer)
            PortForward.lines = lines
            if text ~= told then
                told = text
                -- The address goes in the log and the player list only, not in the chat where a stream would show it
                Net.say(answer.ok and text .. ", friends join at " .. (answer.address or "your public address") or text)
                Chat.add("Internet", answer.ok and text .. ", hold " .. PLAYER_LIST_KEY:upper() .. " for the address" or text)
            end
        end
        answer = answers:pop()
    end
end


function PortForward.finish()
    -- The game is closing: the thread would end with it, so it gets a moment to close the port first
    if thread == nil or not thread:isRunning() then
        return
    end
    commands:push({type = "quit"})
    local giveUp = love.timer.getTime() + QUIT_WAIT
    while thread:isRunning() and love.timer.getTime() < giveUp do
        local answer = answers:demand(0.1)
        if answer ~= nil and answer.type == "quit" then
            break
        end
    end
end


Net.onStop(function(reason, role)
    if role == "host" then
        PortForward.close()
    end
end)


return PortForward
