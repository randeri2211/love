local Net = require "network.net"
local Players = require "entities.players"
local PortForward = require "network.portForward"

-- Starting a multiplayer game(see docs/multiplayer-network.md, milestone 2): what the multiplayer screen asks for
-- (MultiplayerMenu.request) and the launch options(--host, --join) both come here
local Session = {}


function Session.host(request)
    -- Plays request.world and listens for players, the local player shown as request.name
    -- Returns false and why when it cant
    if request.world == nil or not hasSave(request.world) then
        return false, "No world named " .. tostring(request.world)
    end
    currentWorld = request.world
    loadScene(request.world)
    local owner = Players.localPlayer
    owner.folder = OWNER_NAME       -- Its files stay the owner's, whatever name it hosts under(see playerFolder)
    owner.name = request.name
    local ok, problem = Net.host({name = request.name, port = request.port, maxPlayers = request.maxPlayers})
    if not ok then
        currentWorld = nil
        return false, problem
    end
    game_state = IN_WORLD_STATE
    if request.forward then
        PortForward.open(request.port)      -- So friends outside the home network can join(see network/portForward)
    end
    return true
end


function Session.join(request)
    -- Connects to a host, the world comes with its welcome(see network/worldSync), until then the screen that asked
    -- shows Net.status
    return Net.join({name = request.name, address = request.address, port = request.port})
end


function Session.start(request)
    if request.mode == "host" then
        return Session.host(request)
    end
    return Session.join(request)
end


return Session
