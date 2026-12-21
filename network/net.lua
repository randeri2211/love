local enet = require "enet"
local binser = require "libraries.binser.binser"

-- The connection between computers(see docs/multiplayer-network.md): this computer is offline(the game as it always
-- was), a host(runs the world and listens for players) or a client(joined a host). The host decides everything
-- Every message is a table {type = ..., ...} sent with binser, a part of the game handles its own types with Net.on,
-- like the registries, so no one file knows them all
local Net = {}

Net.role = "offline"        -- "offline", "host" or "client"
Net.name = nil              -- This computer's player name on the network
Net.roster = {}             -- The names of everyone connected, the host first, as the host last said
Net.status = nil            -- A line saying what the connection is doing, for the screen(nil offline)

local RELIABLE, UNRELIABLE = 0, 1       -- enet channels: in order and sure to arrive, or only the newest matters
local CHANNELS = 2
local CONNECT_TIMEOUT = 5               -- Seconds a client waits for the host to answer

local enetHost = nil        -- This computer's enet host(a client has one too, it connects out of it)
local server = nil          -- A client's connection to its host
local clients = {}          -- The host's connected players: peer -> {name, joined}
local handlers = {}         -- Message type -> list of handlers
local joinHooks = {}        -- On the host, when a player is let in: fn(peer, name) returns fields for their welcome
local leaveHooks = {}       -- On the host, when a player who joined leaves: fn(peer, name)
local stopHooks = {}        -- When this computer stops hosting or leaves a host: fn(reason, role)
local port = nil
local maxPlayers = nil
local connectingSince = nil


function Net.on(messageType, handler)
    -- handler(message, peer) runs for each message of that type(peer is who sent it, on the host)
    handlers[messageType] = handlers[messageType] or {}
    table.insert(handlers[messageType], handler)
end


function Net.onJoin(hook)
    table.insert(joinHooks, hook)
end


function Net.onLeave(hook)
    table.insert(leaveHooks, hook)
end


function Net.onStop(hook)
    table.insert(stopHooks, hook)
end


-- Names taken besides those connected, the world's players(see network/worldSync), a joiner cant take one
function Net.takenNames()
    return {}
end


local function encode(message)
    return binser.serialize(message)
end


local function decode(data)
    -- The message table, nil when it isnt one(a broken or foreign packet)
    local ok, message = pcall(binser.deserialize, data)
    if not ok or type(message) ~= "table" or type(message[1]) ~= "table" or type(message[1].type) ~= "string" then
        return nil
    end
    return message[1]
end


function Net.send(peer, message, unreliable)
    peer:send(encode(message), unreliable and UNRELIABLE or RELIABLE, unreliable and "unsequenced" or "reliable")
end


function Net.toHost(message, unreliable)
    -- A client's message to its host
    if server ~= nil then
        Net.send(server, message, unreliable)
    end
end


function Net.broadcast(message, unreliable)
    -- The host's message to every player who has joined
    for peer, client in pairs(clients) do
        if client.joined then
            Net.send(peer, message, unreliable)
        end
    end
end


local function modNames()
    local names = {}
    for i, mod in ipairs(MODS) do
        table.insert(names, mod.name)
    end
    return names
end


function Net.refusal(hello, takenNames, playerCount, limit)
    -- Why the host turns a joining player away, nil when they can join
    -- hello is what they sent, takenNames the names already playing(host included), playerCount the players now
    if type(hello) ~= "table" or type(hello.name) ~= "string" then
        return "Not a player of this game"
    end
    if hello.version ~= GAME_VERSION then
        return "The host runs version " .. GAME_VERSION .. ", you run " .. tostring(hello.version)
    end
    local mods, theirs = modNames(), type(hello.mods) == "table" and hello.mods or {}
    if table.concat(mods, ", ") ~= table.concat(theirs, ", ") then
        return "The host's mods are: " .. (#mods > 0 and table.concat(mods, ", ") or "none")
    end
    if playerCount >= limit then
        return "The world is full(" .. limit .. " players)"
    end
    local name = hello.name
    if name:match("^%s*$") or #name > 16 or name:find("[^%w%-_ ]") then
        return "That name cant be used"
    end
    for i, taken in ipairs(takenNames) do
        if taken:lower() == name:lower() then
            return name .. " is already playing"
        end
    end
    return nil
end


local function roster()
    -- Everyone connected, the host first
    local names = {Net.name}
    local joined = {}
    for peer, client in pairs(clients) do
        if client.joined then
            table.insert(joined, client.name)
        end
    end
    table.sort(joined)
    for i, name in ipairs(joined) do
        table.insert(names, name)
    end
    return names
end


local function sendRoster()
    Net.roster = roster()
    Net.status = "Hosting on port " .. port .. ": " .. #Net.roster .. "/" .. maxPlayers .. " players"
    Net.broadcast({type = "roster", names = Net.roster})
end


function Net.host(request)
    -- Starts listening for players, request is what the multiplayer screen asks for(see ui/multiplayerMenu)
    -- Returns false and why when the port cant be opened
    Net.stop()
    enetHost = enet.host_create("*:" .. request.port, request.maxPlayers - 1, CHANNELS)
    if enetHost == nil then
        return false, "Port " .. request.port .. " is in use"
    end
    Net.role = "host"
    Net.name = request.name
    port, maxPlayers = request.port, request.maxPlayers
    clients = {}
    sendRoster()
    print("Hosting on port " .. port)
    return true
end


function Net.join(request)
    -- Connects to a host, the hello goes once the connection is up
    Net.stop()
    enetHost = enet.host_create(nil, 1, CHANNELS)
    local ok, peer = pcall(enetHost.connect, enetHost, request.address .. ":" .. request.port, CHANNELS)
    if not ok or peer == nil then
        Net.stop()
        return false, "Cant reach " .. request.address
    end
    server = peer
    Net.role = "client"
    Net.name = request.name
    Net.roster = {}
    Net.status = "Connecting to " .. request.address .. ":" .. request.port
    connectingSince = love.timer.getTime()
    return true
end


function Net.stop(reason)
    -- Leaves or stops hosting, everyone connected is told
    if enetHost ~= nil then
        if server ~= nil then
            server:disconnect_now()
        end
        for peer in pairs(clients) do
            peer:disconnect_now()
        end
        enetHost:flush()
        enetHost:destroy()
    end
    local role = Net.role
    enetHost, server, clients, port, maxPlayers, connectingSince = nil, nil, {}, nil, nil, nil
    Net.role, Net.name, Net.roster = "offline", nil, {}
    Net.status = reason
    if role ~= "offline" then
        for i, hook in ipairs(stopHooks) do
            hook(reason, role)
        end
    end
end


-- The host's side of joining
Net.on("hello", function(message, peer)
    local client = clients[peer]
    if Net.role ~= "host" or client == nil or client.joined then
        return
    end
    local taken = roster()
    local count = #taken
    for i, name in ipairs(Net.takenNames()) do
        table.insert(taken, name)
    end
    local reason = Net.refusal(message, taken, count, maxPlayers)
    if reason ~= nil then
        Net.send(peer, {type = "refused", reason = reason})
        peer:disconnect_later()
        print("Refused " .. tostring(message.name) .. ": " .. reason)
        return
    end
    client.name, client.joined = message.name, true
    local welcome = {type = "welcome", host = Net.name}
    for i, hook in ipairs(joinHooks) do
        for key, value in pairs(hook(peer, message.name) or {}) do
            welcome[key] = value
        end
    end
    Net.send(peer, welcome)
    print(message.name .. " joined")
    sendRoster()
end)


-- The client's side
Net.on("welcome", function(message)
    connectingSince = nil
    Net.status = "Connected to " .. tostring(message.host)
end)

Net.on("refused", function(message)
    Net.stop("Refused: " .. tostring(message.reason))
end)

Net.on("roster", function(message)
    if Net.role == "client" and type(message.names) == "table" then
        Net.roster = message.names
        Net.status = "Connected to " .. tostring(message.names[1]) .. ": " .. #message.names .. " players"
    end
end)


local function receive(event)
    local message = decode(event.data)
    if message == nil then
        return
    end
    for i, handler in ipairs(handlers[message.type] or {}) do
        handler(message, event.peer)
    end
end


function Net.update()
    -- Everything that arrived since the last frame, before the game step uses it
    if enetHost == nil then
        return
    end
    local event = enetHost:service(0)
    while event ~= nil do
        if event.type == "receive" then
            receive(event)
        elseif event.type == "connect" then
            if Net.role == "host" then
                clients[event.peer] = {joined = false}
            else
                Net.toHost({type = "hello", name = Net.name, version = GAME_VERSION, mods = modNames()})
                Net.status = "Joining..."
            end
        elseif event.type == "disconnect" then
            if Net.role == "host" then
                local client = clients[event.peer]
                clients[event.peer] = nil
                if client ~= nil and client.joined then
                    print(client.name .. " left")
                    for i, hook in ipairs(leaveHooks) do
                        hook(event.peer, client.name)
                    end
                    sendRoster()
                end
            elseif event.peer == server then
                Net.stop(Net.roster[1] ~= nil and "The host closed the connection" or "Cant reach the host")
                return
            end
        end
        if enetHost == nil then
            return      -- A handler stopped the connection
        end
        event = enetHost:service(0)
    end
    if connectingSince ~= nil and love.timer.getTime() - connectingSince > CONNECT_TIMEOUT then
        Net.stop("The host didnt answer")
    end
end

return Net
