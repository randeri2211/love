local Players = require "entities.players"
local Explored = require "world_utils.explored"
local binser = require "libraries.binser.binser"
local Spellbooks = require "magic.spellbooks"
local Inventories = require "items.inventories"
local Equipments = require "items.equipments"
local Levels = require "components.stats.levels"

-- Saves are written with binser, which keeps numbers, booleans, strings and nested tables exactly
local SAVEABLE = {string = true, number = true, boolean = true, table = true}
-- Fields that are rebuilt by code instead of saved(animations, and the spellbook which has its own file)
-- Enemy spells and a cast being built are made again when an enemy loads(see entities/debugCaster)
local SKIP_KEYS = {anim = true, animations = true, spellbook = true, inventory = true, equipment = true, hud = true, __index = true,
    spells = true, casting = true, channel = true, foePlayer = true, retargetAt = true,
    lastHitBy = true, killedBy = true, setBy = true, leftBy = true, placedBy = true, owner = true,
    casterPlayer = true, command = true, remoteCommand = true, placeTimer = true}


currentWorld = "world"     -- Name of the open world, save and load use it


-- Main Functions
function newWorldName()
    -- First "World N" that doesnt have a save folder yet
    local n = 1
    while love.filesystem.getInfo(SAVE_FOLDER .. "/World " .. n) ~= nil do
        n = n + 1
    end
    return "World " .. n
end

function hasSave(worldName)
    return love.filesystem.getInfo(SAVE_FOLDER .. "/" .. worldName .. "/" .. MAP_FILENAME) ~= nil
end


local function folderName(name)
    -- A player's name made safe for a folder name: letters, numbers, spaces, - and _ only
    local safe = tostring(name or ""):gsub("[^%w%-_ ]", "_")
    if safe:match("^[%s_]*$") then
        return "player"
    end
    return safe
end


function playerFolder(worldName, who)
    -- Where a player's own files are kept in a world: saves/<world>/players/<name>
    -- The world's owner keeps its folder whatever name it hosts under(who.folder, see network/session)
    return SAVE_FOLDER .. "/" .. worldName .. "/" .. PLAYERS_FOLDER .. "/" .. folderName(who.folder or who.name)
end

function worldNameProblem(name)
    -- Why a new world cant use this name, nil when the name is fine
    if name:match("^%s*$") then
        return "Enter a name"
    end
    if #name > 32 then
        return "Name is too long"
    end
    if name:find('[\\/:%*%?"<>|]') then
        return 'Names cant use \\ / : * ? " < > |'
    end
    if name:match("^%s") or name:match("%s$") or name:match("%.$") then
        return "Name cant start or end with a space or end with a dot"
    end
    if love.filesystem.getInfo(SAVE_FOLDER .. "/" .. name) ~= nil then
        return "A world with that name already exists"
    end
    return nil
end

local function deleteFolder(path)
    -- love.filesystem.remove only removes empty folders, so files and subfolders go first
    for i, item in ipairs(love.filesystem.getDirectoryItems(path)) do
        local itemPath = path .. "/" .. item
        if love.filesystem.getInfo(itemPath, "directory") ~= nil then
            deleteFolder(itemPath)
        else
            love.filesystem.remove(itemPath)
        end
    end
    love.filesystem.remove(path)
end

function deleteWorld(worldName)
    -- Never with an empty name or a path, that could remove the whole saves folder
    if worldName == nil or worldName:match("^%s*$") or worldName:find("[/\\]") or worldName:find("%.%.") then
        return false
    end
    local path = SAVE_FOLDER .. "/" .. worldName
    if love.filesystem.getInfo(path, "directory") == nil then
        return false
    end
    deleteFolder(path)
    return true
end

-- A player's own files, the same in their folder(see playerFolder) as at the world folder of an old save
local PLAYER_FILES = {PLAYER_FILENAME, SPELLS_FILENAME, INVENTORY_FILENAME, EQUIPMENT_FILENAME}


function playerFilesData(who)
    -- Plain data of a player's files, by file name: what their folder holds, and what a host sends a joining player
    return {
        [PLAYER_FILENAME] = savePlayer(who),
        [SPELLS_FILENAME] = Spellbooks.toData(who.spellbook),
        [INVENTORY_FILENAME] = Inventories.toData(who.inventory),
        [EQUIPMENT_FILENAME] = Equipments.toData(who.equipment),
    }
end


function readPlayerFiles(folder)
    -- A player's files in a folder, by file name, missing ones nil
    local files = {}
    for i, file in ipairs(PLAYER_FILES) do
        files[file] = readData(folder .. "/" .. file)
    end
    return files
end


local function savePlayerFiles(folder, who)
    love.filesystem.createDirectory(folder)
    for file, data in pairs(playerFilesData(who)) do
        writeData(folder .. "/" .. file, data)
    end
end


function savePlayerTo(worldName, who)
    -- Saves one player in their folder of a world, a player leaving a hosted world(see network/worldSync)
    love.filesystem.createDirectory(SAVE_FOLDER .. "/" .. worldName .. "/" .. PLAYERS_FOLDER)
    savePlayerFiles(playerFolder(worldName, who), who)
end


function saveScene(worldName)
    -- Creates the world folder too(saves/<world>), not only the saves folder
    -- The world's own files at its folder, each player's in their own(see playerFolder)
    local folder = SAVE_FOLDER .. "/" .. worldName
    love.filesystem.createDirectory(folder)

    writeData(folder .. "/" .. ENTITIES_FILENAME, saveEntities())
    writeData(folder .. "/" .. MAP_FILENAME, saveMap())
    love.filesystem.createDirectory(folder .. "/" .. PLAYERS_FOLDER)
    for i, each in ipairs(Players.all) do
        savePlayerFiles(playerFolder(worldName, each), each)
    end
    if Players.localPlayer ~= nil then
        writeData(playerFolder(worldName, Players.localPlayer) .. "/" .. EXPLORED_FILENAME, Explored.toData())
    end
    -- A save from before players had folders had the player at the world folder, now in its own it goes
    for i, file in ipairs(PLAYER_FILES) do
        if love.filesystem.getInfo(folder .. "/" .. file) ~= nil then
            love.filesystem.remove(folder .. "/" .. file)
        end
    end
end


function loadPlayerItems(files, who)
    -- A player's spells, bag and gear from their files(see readPlayerFiles)
    -- Saves without a spells file keep the default spells the new player starts with
    local spellData = files[SPELLS_FILENAME]
    if spellData ~= nil then
        who.spellbook = Spellbooks.fromData(spellData)
    end

    -- Saves made before items start with an empty inventory
    local inventoryData = files[INVENTORY_FILENAME]
    if inventoryData ~= nil then
        who.inventory = Inventories.fromData(inventoryData)
    end
    local equipmentData = files[EQUIPMENT_FILENAME]
    if equipmentData ~= nil then
        local leftover
        who.equipment, leftover = Equipments.fromData(equipmentData)
        for i, stack in ipairs(leftover) do
            -- A piece that doesnt fit its slot anymore, with its data(a wand's parts), at the feet when the bag is full
            if Inventories.addStack(who.inventory, stack) > 0 and map ~= nil and map.drops ~= nil then
                local x, y = who.body:getWorldCenter()
                map.drops:spawn(stack.item, stack.count, x, y, false, nil, stack.data)
            end
        end
        who.statsDirty = true    -- The armor adds to the stats
    end
end


function loadScene(worldName)
    initVars()
    local folder = SAVE_FOLDER .. "/" .. worldName

    -- The local player is the host: their own folder, or the world folder in a save from before player folders
    -- A player with no files there starts new in this world
    local host = Players.localPlayer
    local hostFolder = playerFolder(worldName, host)
    if love.filesystem.getInfo(hostFolder .. "/" .. PLAYER_FILENAME) == nil
        and love.filesystem.getInfo(folder .. "/" .. PLAYER_FILENAME) ~= nil then
        hostFolder = folder
    end
    local hostFiles = readPlayerFiles(hostFolder)
    if hostFiles[PLAYER_FILENAME] ~= nil then
        loadPlayer(hostFiles[PLAYER_FILENAME], host)
    end

    local mapData = readData(folder .. "/" .. MAP_FILENAME)
    if mapData ~= nil then
        loadMap(mapData)
    end

    Explored.fromData(readData(playerFolder(worldName, host) .. "/" .. EXPLORED_FILENAME))

    local entityData = readData(folder .. "/" .. ENTITIES_FILENAME)
    if entityData ~= nil then
        loadEntities(entityData)
    end

    loadPlayerItems(hostFiles, host)
end


-- File Functions
function writeData(path, data)
    love.filesystem.write(path, binser.serialize(data))
end

function readData(path)
    -- The saved table, or nil when the file is missing or isnt a binser save
    if love.filesystem.getInfo(path) == nil then
        return nil
    end
    local contents = love.filesystem.read(path)
    local ok, results = pcall(binser.deserialize, contents)
    -- Old text saves and broken files are skipped instead of crashing the load
    if not ok or type(results) ~= "table" or type(results[1]) ~= "table" then
        print("Couldnt read save file " .. path)
        return nil
    end
    return results[1]
end

function plainCopy(value, seen)
    -- Copy of a table with only saveable data(no physics bodies, images, functions or classes)
    seen = seen or {}
    if seen[value] then
        return nil      -- Already copied higher up, skips loops like a class pointing at itself
    end
    seen[value] = true

    local copy = {}
    for key, val in pairs(value) do
        local keyType = type(key)
        if (keyType == "string" or keyType == "number") and SAVEABLE[type(val)] and not SKIP_KEYS[key] then
            if type(val) == "table" then
                copy[key] = plainCopy(val, seen)
            else
                copy[key] = val
            end
        end
    end
    seen[value] = nil
    return copy
end


-- Helper Functions
function savePlayer(who)
    -- Plain data of a player(the local one by default)
    who = who or Players.localPlayer
    who:prepSave()
    return plainCopy(who)
end


function saveEntities()
    -- Plain data of every entity in the world
    local data = {}
    for i, entity in pairs(map.enemies.enemies) do
        -- Dying entities are gone by the time the save loads, spawned ones are temporary(see world_utils/spawner), and a
        -- boss fight isnt picked up again(the boss goes back to its lair, see blocks/summoningAltar)
        if not entity.dying and not entity.spawned and not entity.boss then
            entity:prepSave()
            local copy = plainCopy(entity)
            if entity.equipment ~= nil then
                copy.equipment = Equipments.toData(entity.equipment)    -- A guard keeps its gear(see Zombie:load)
            end
            table.insert(data, copy)
        end
    end
    return data
end

function saveMap()
    -- The world seed and only the blocks the player changed, the rest regenerates from the seed
    return map:toData()
end

function loadPlayer(playerData, who)
    (who or Players.localPlayer):load(playerData)
end

function loadMap(mapData)
    -- Maps saved before world generation have no seed, they are skipped
    if mapData.seed == nil then
        print("Map save has no seed, it was made before world generation")
        return
    end
    map:loadData(mapData)
end

function loadEntities(entityData)
    -- Rebuilds every entity through the entity registry
    for i, data in ipairs(entityData) do
        local entityClass = ENTITY_REGISTRY[data.name]
        if entityClass ~= nil then
            local entity = entityClass:new(data.x, data.y)
            entity:load(data)
            -- A structure guard keeps its structure and the level it had
            entity.structureId = data.structureId
            if type(data.level) == "number" and entity.build ~= nil then
                Levels.setLevel(entity, data.level, entity.build)
            end
            map.enemies:addEnemy(entity)
        end
    end
end
