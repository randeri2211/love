local Net = require "network.net"
local Players = require "entities.players"
local Player = require "entities.player"
local binser = require "libraries.binser.binser"

-- Joining a hosted world(see docs/multiplayer-network.md): the host makes the joining player from their folder in the
-- world and sends them the world, the joining computer builds it and stands its player in it
-- The world is sent whole, as a save is(map:toData, compressed): the seed, the settings, every chunk anyone changed
-- and the drops, so the joiner's terrain is the host's. Later changes come as their own messages
local WorldSync = {}

local remotePlayers = {}    -- On the host, each joined computer's player: peer -> player


local function pack(data)
    return love.data.compress("string", "zlib", binser.serialize(data))
end


local function unpack(text)
    local ok, results = pcall(function()
        return binser.deserialize(love.data.decompress("string", "zlib", text))
    end)
    return ok and results ~= nil and results[1] or nil
end


function WorldSync.spawnPoint()
    -- Where a player new to this world starts, standing on the ground of column 1 like the first player
    return TILE_SIZE, map:surfaceY(1) - PLAYER_HEIGHT - TILE_SIZE
end


function WorldSync.playerOf(peer)
    return remotePlayers[peer]
end


function WorldSync.remotes()
    -- Every joined computer and its player: peer -> player
    return remotePlayers
end


-- The world's players' names are taken too, a joiner cant play as the host's character
function Net.takenNames()
    local names = {}
    for i, each in ipairs(Players.all) do
        table.insert(names, each.name)
        if each.folder ~= nil then
            table.insert(names, each.folder)    -- The owner's folder name too, a joiner by that name would get its files
        end
    end
    table.insert(names, OWNER_NAME)
    return names
end


-- The host: a player is let in
Net.onJoin(function(peer, name)
    local x, y = WorldSync.spawnPoint()
    local who = Player:new(x, y, name)
    -- Their own folder in this world, a player new here starts like any new player
    local files = readPlayerFiles(playerFolder(currentWorld, who))
    if files[PLAYER_FILENAME] ~= nil then
        loadPlayer(files[PLAYER_FILENAME], who)
    end
    loadPlayerItems(files, who)
    Players.add(who, false)
    remotePlayers[peer] = who
    return {world = pack(map:toData()), player = pack(playerFilesData(who))}
end)


-- The host: a player left, they are saved in their folder and leave the world
Net.onLeave(function(peer, name)
    local who = remotePlayers[peer]
    remotePlayers[peer] = nil
    if who == nil then
        return
    end
    if currentWorld ~= nil then
        savePlayerTo(currentWorld, who)
    end
    Players.remove(who)
    who:destroy()
end)


-- The joining computer: the welcome holds the world and its player
Net.on("welcome", function(message)
    if Net.role ~= "client" then
        return
    end
    local world, files = unpack(message.world), unpack(message.player)
    if type(world) ~= "table" or type(files) ~= "table" then
        Net.stop("The host sent a world this game cant read")
        return
    end
    initVars()
    loadMap(world)
    -- The drops come from the host with their ids(see network/entitySync), the copies in the world data would be extra
    map.drops:clear()
    map.drops.remote = true
    map.remote = true
    map.projectiles.remote = true
    local me = Players.localPlayer
    me.name = Net.name
    if files[PLAYER_FILENAME] ~= nil then
        loadPlayer(files[PLAYER_FILENAME], me)
    end
    loadPlayerItems(files, me)
    currentWorld = nil      -- Not this computer's world, it is never saved here
    game_state = IN_WORLD_STATE
end)


-- This computer left the host or stopped hosting
Net.onStop(function(reason, role)
    if role == "host" then
        remotePlayers = {}
    elseif role == "client" and game_state == IN_WORLD_STATE then
        uihandler:leaveWorld(false, reason or "Left the host")     -- Back to the multiplayer screen, saying why
    end
end)

return WorldSync
