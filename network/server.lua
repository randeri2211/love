local Net = require "network.net"
local Players = require "entities.players"
local Chat = require "ui.chat"
local DeathRules = require "world_utils.deathRules"
local PortForward = require "network.portForward"

-- A dedicated server(see docs/multiplayer-network.md, milestone 2 step 3): the game started with --server runs one
-- world for the players who join, with no player of its own and nothing drawn. Its settings are in server.txt in the
-- save folder, one "key = value" a line(written with the defaults the first time), launch options win over them.
-- It saves on its own every SERVER_SAVE_INTERVAL seconds and when it stops, and takes commands typed in its console
local Server = {}

Server.SETTINGS_FILE = "server.txt"
local DEFAULTS = {world = "Server world", port = DEFAULT_PORT, players = MAX_PLAYERS, name = "Server",
    friendlyFire = false, death = DEFAULT_DEATH, openPort = true}      -- openPort: ask the router to forward the port(see network/portForward)
local ORDER = {"world", "port", "players", "name", "friendlyFire", "death", "openPort"}
local HELP = "Commands: players, say <text>, save, kick <name>, stop"

local settings = nil
local sinceSave = 0
local console = nil         -- The channel the console thread puts typed lines in


function Server.parse(text)
    -- Settings from the text of server.txt: unknown keys and broken values keep the defaults
    local parsed = {}
    for key, value in pairs(DEFAULTS) do
        parsed[key] = value
    end
    for line in (text or ""):gmatch("[^\r\n]+") do
        local key, value = line:match("^%s*([%w]+)%s*=%s*(.-)%s*$")
        if key ~= nil and DEFAULTS[key] ~= nil and not line:match("^%s*#") then
            local kind = type(DEFAULTS[key])
            if kind == "number" and tonumber(value) ~= nil then
                parsed[key] = math.floor(tonumber(value))
            elseif kind == "boolean" and (value == "true" or value == "false") then
                parsed[key] = value == "true"
            elseif kind == "string" and value ~= "" then
                parsed[key] = value
            end
        end
    end
    if DeathRules.byName(parsed.death) == nil then
        parsed.death = DEFAULT_DEATH
    end
    parsed.players = math.max(1, math.min(MAX_PLAYERS, parsed.players))      -- Players who can join, the server isnt one
    return parsed
end


local function writeDefaults()
    local lines = {"# " .. GAME_NAME .. " dedicated server, read when it starts(launch options --host <world> and --port win)"}
    for i, key in ipairs(ORDER) do
        table.insert(lines, key .. " = " .. tostring(DEFAULTS[key]))
    end
    love.filesystem.write(Server.SETTINGS_FILE, table.concat(lines, "\n") .. "\n")
end


Server.LOG_FILE = "server.log"

local function say(text)
    -- In the console and the log, for a server nobody is watching
    local line = "[" .. os.date("%Y-%m-%d %H:%M:%S") .. "] " .. text
    print(line)
    love.filesystem.append(Server.LOG_FILE, line .. "\n")
end


function Server.save()
    saveScene(settings.world)
    sinceSave = 0
    say("Saved " .. settings.world)
end


function Server.start()
    -- Loads or makes the world and starts listening, false and why when it cant
    Net.say = say
    Chat.onLine = function(name, said) say(name .. ": " .. said) end   -- What players say is in the log too
    if love.filesystem.getInfo(Server.SETTINGS_FILE) == nil then
        writeDefaults()
    end
    settings = Server.parse(love.filesystem.read(Server.SETTINGS_FILE))
    settings.world = LAUNCH_HOST or settings.world
    settings.port = LAUNCH_PORT or settings.port
    if worldNameProblem(settings.world) ~= nil and not hasSave(settings.world) then
        return false, "Cant use the world name " .. settings.world .. ": " .. worldNameProblem(settings.world)
    end
    if hasSave(settings.world) then
        loadScene(settings.world)
    else
        initVars({biomeWidth = BIOME_SIZES[DEFAULT_BIOME_SIZE][2], dayLength = DAY_LENGTH,
            friendlyFire = settings.friendlyFire, death = settings.death})
        saveScene(settings.world)
        say("Made a new world: " .. settings.world)
    end
    currentWorld = settings.world
    -- No player of its own: the world's owner stays in its folder, untouched
    local owner = Players.localPlayer
    Players.remove(owner)
    owner:destroy()
    Players.localPlayer = nil
    -- The network counts its host as a player, a server's has no body
    local ok, problem = Net.host({name = settings.name, port = settings.port, maxPlayers = settings.players + 1})
    if not ok then
        return false, problem
    end
    game_state = IN_WORLD_STATE
    say(string.format("%s is running on port %d for up to %d players", settings.world, settings.port, settings.players))
    say(HELP)
    if settings.openPort then
        PortForward.open(settings.port)
    end

    -- Typed lines come from a thread, reading the console would stop the game while it waits
    console = love.thread.getChannel("serverConsole")
    love.thread.newThread([[
        local channel = love.thread.getChannel("serverConsole")
        while true do
            local line = io.read("*l")
            if line == nil then break end
            channel:push(line)
        end
    ]]):start()
    return true
end


function Server.command(line)
    -- One typed command, returns what it says
    local word, rest = line:match("^%s*(%S+)%s*(.-)%s*$")
    word = word and word:lower()
    if word == "players" then
        local names = {}
        for i, each in ipairs(Players.all) do
            table.insert(names, each.name)
        end
        return #names == 0 and "Nobody is playing" or (#names .. " playing: " .. table.concat(names, ", "))
    elseif word == "say" then
        if Chat.clean(rest) == nil then
            return "say what?"
        end
        Chat.say(rest)
        return settings.name .. ": " .. Chat.clean(rest)
    elseif word == "save" then
        Server.save()
        return nil
    elseif word == "kick" then
        if rest == "" then
            return "kick who?"
        end
        return Net.kick(rest) and ("Kicked " .. rest) or ("Nobody named " .. rest .. " is playing")
    elseif word == "stop" then
        love.event.quit()
        return "Stopping"
    elseif word ~= nil then
        return HELP
    end
end


function Server.update(dt)
    sinceSave = sinceSave + dt
    if sinceSave >= SERVER_SAVE_INTERVAL then
        Server.save()
    end
    while console ~= nil and console:getCount() > 0 do
        local answer = Server.command(console:pop())
        if answer ~= nil then
            say(answer)
        end
    end
end


function Server.stop()
    -- Saved before the players are let go, so their folders hold where they were
    if settings ~= nil and game_state == IN_WORLD_STATE then
        Server.save()
    end
end


return Server
