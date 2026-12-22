local Biomes = require "world_utils.biomes"
local Generator = require "world_utils.generator"
local WorldClock = require "world_utils.worldClock"
local Players = require "entities.players"
local Levels = require "components.stats.levels"

-- Enemies appearing around the players: every SPAWN_INTERVAL a spot just off the screen of each player is tried,
-- the biome there(its surface or underground layer) picks what comes from its spawns list, filled from what every
-- enemy says about where it appears(entity.spawns, see placeInBiomes in registry)
-- Spawned enemies are temporary: far from every player for a while they are gone, and they are not saved
-- Nights on the surface bring more of them, at a higher level. A creature of the day or the night leaves when its time
-- is over, once it is off every screen
-- A spawns entry is {entity, weight, where = "surface" or "cave", group = {min, max}, time = "day", "night" or nil for any}
local Spawner = {}

local SURFACE_DEPTH = 3     -- Rows under the ground surface that still count as the surface(dips and hillsides)
local GROUND_TRIES = 24     -- Rows looked above and below the starting row for a floor

local waited = setmetatable({}, {__mode = "k"})      -- Seconds since each player's last try


local function solid(tx, ty)
    local block = map:blockAt(tx * TILE_SIZE, ty * TILE_SIZE)
    return block ~= nil and block.solid
end


local function canStand(tx, ty, height)
    -- True when a creature height rows tall can stand in row ty: solid below, air for its body
    if not solid(tx, ty + 1) then
        return false
    end
    for k = 0, height - 1 do
        if solid(tx, ty - k) then
            return false
        end
    end
    return true
end


local function floorAt(tx, startRow, height)
    -- The nearest row to startRow(above or below) where a creature can stand, nil when there is none close
    for offset = 0, GROUND_TRIES do
        if canStand(tx, startRow + offset, height) then
            return startRow + offset
        end
        if offset > 0 and canStand(tx, startRow - offset, height) then
            return startRow - offset
        end
    end
    return nil
end


local function timeFits(entry, night)
    return entry.time == nil or entry.time == "any" or (entry.time == "night") == night
end


local function pick(entries)
    local total = 0
    for i, entry in ipairs(entries) do
        total = total + entry.weight
    end
    local roll = love.math.random() * total
    for i, entry in ipairs(entries) do
        roll = roll - entry.weight
        if roll < 0 then
            return entry
        end
    end
    return entries[#entries]
end


local function nearbySpawned(px, py)
    -- Spawned enemies close enough to count for the cap
    local count = 0
    for i, enemy in ipairs(map.enemies.enemies) do
        if enemy.spawned and not enemy.dying then
            local x, y = enemy.body:getWorldCenter()
            if distance(px, py, x, y) <= SPAWN_CAP_DISTANCE * TILE_SIZE then
                count = count + 1
            end
        end
    end
    return count
end


function Spawner.tryAt(tx, startRow, room)
    -- Tries to spawn a group from the biome at column tx, looking down from startRow for ground, returns how many came
    -- room is how many more fit under the cap, a group never goes over it
    local height = math.ceil(PLAYER_HEIGHT / TILE_SIZE)
    local floor = floorAt(tx, startRow, height)
    if floor == nil then
        return 0
    end
    local surface = Generator.surfaceRow(tx, map.seed, map.settings)
    local depth = floor + 1 - surface
    local where = depth <= SURFACE_DEPTH and "surface" or "cave"
    -- Day keeps the surface calmer, caves dont see the sky
    local night = WorldClock.isNight()
    if where == "surface" and not night and love.math.random() >= SPAWN_DAY_CHANCE then
        return 0
    end
    local biome = Biomes.underground(depth, map.settings) or Biomes.surface(tx, map.seed, map.settings)
    local entries = {}
    for i, entry in ipairs(biome.spawns or {}) do
        if entry.where == where and timeFits(entry, night) and ENTITY_REGISTRY[entry.entity] ~= nil then
            table.insert(entries, entry)
        end
    end
    if #entries == 0 then
        return 0
    end

    local entry = pick(entries)
    local count = math.min(room or math.huge, love.math.random(entry.group[1], entry.group[2]))
    local made = 0
    for i = 0, count - 1 do
        -- The group stands side by side, each on its own ground
        local column = tx + (i % 2 == 0 and 1 or -1) * math.ceil(i / 2) * 2
        local row = floorAt(column, floor - 2, height)
        if row ~= nil then
            local x = column * TILE_SIZE + TILE_SIZE / 2
            local y = (row + 1) * TILE_SIZE - PLAYER_HEIGHT / 2 - 2
            local enemy = ENTITY_REGISTRY[entry.entity]:new(x, y)
            enemy.spawned = true
            enemy.hours = entry.time        -- When it is about, nil for any time
            if night and where == "surface" then
                enemy.hunts = true          -- Comes for the player from off the screen
                local level = Levels.forPosition(x, y)
                Levels.place(enemy, level + math.max(1, math.floor(level * NIGHT_LEVELS + 0.5)))
            end
            map.enemies:addEnemy(enemy)
            made = made + 1
        end
    end
    return made
end


local function closestPlayerDistance(x, y)
    -- Distance to the closest player, dead ones count too(they come back where they fell)
    local best = math.huge
    for i, each in ipairs(Players.all) do
        local px, py = each.body:getWorldCenter()
        best = math.min(best, distance(px, py, x, y))
    end
    return best
end


function Spawner.limits(px, py)
    -- Seconds between tries for a player here, how many enemies can be around them and the furthest column they appear at
    -- More of them and closer on the surface at night
    local depth = math.floor(py / TILE_SIZE) - Generator.surfaceRow(math.floor(px / TILE_SIZE), map.seed, map.settings)
    if WorldClock.isNight() and depth <= SURFACE_DEPTH then
        return NIGHT_SPAWN_INTERVAL, NIGHT_SPAWN_CAP, NIGHT_SPAWN_MAX_DISTANCE
    end
    return SPAWN_INTERVAL, SPAWN_CAP, SPAWN_MAX_DISTANCE
end


function Spawner.despawn(dt)
    -- Spawned enemies far from every player for long enough are gone(nothing is happening to them, see Enemy:isAwake)
    local gone = {}
    local night = WorldClock.isNight()
    for i, enemy in ipairs(map.enemies.enemies) do
        if enemy.spawned and not enemy.dying then
            local x, y = enemy.body:getWorldCenter()
            -- One whose half of the day is over goes as soon as nobody sees it
            local over = not timeFits({time = enemy.hours}, night)
            local away = closestPlayerDistance(x, y)
            if enemy.hunts then
                -- One that gets no closer(down a hole, behind a cliff) makes room for another the same way
                if enemy.closest == nil or away < enemy.closest - 2 * TILE_SIZE then
                    enemy.closest, enemy.lostTime = away, 0
                end
                enemy.lostTime = enemy.lostTime + dt
                over = over or enemy.lostTime > HUNT_GIVE_UP_TIME
            end
            local far = over and SPAWN_MIN_DISTANCE or DESPAWN_DISTANCE
            if away > far * TILE_SIZE and not enemy:isAwake() then
                enemy.farTime = (enemy.farTime or 0) + dt
                if enemy.farTime >= (over and SPAWN_LEAVE_TIME or DESPAWN_TIME) then
                    table.insert(gone, enemy)
                end
            else
                enemy.farTime = 0
            end
        end
    end
    for i, enemy in ipairs(gone) do
        enemy:destroy()
    end
end


function Spawner.update(dt)
    Spawner.despawn(dt)
    if not SPAWNING then
        return
    end
    -- Each player gets a try, the cap counts what is already around them(so players together dont double it)
    for i, each in ipairs(Players.all) do
        local px, py = each.body:getWorldCenter()
        local interval, cap, furthest = Spawner.limits(px, py)
        waited[each] = (waited[each] or 0) + dt
        local room = 0
        if waited[each] >= interval then
            waited[each] = 0
            room = cap - nearbySpawned(px, py)
        end
        if room > 0 then
            -- A spot off the screen to one side, a little above or below the player
            local side = love.math.random() < 0.5 and -1 or 1
            local tx = math.floor(px / TILE_SIZE) + side * love.math.random(SPAWN_MIN_DISTANCE, furthest)
            local startRow = math.floor(py / TILE_SIZE) + love.math.random(-SPAWN_HEIGHT, SPAWN_HEIGHT)
            Spawner.tryAt(tx, startRow, room)
        end
    end
end

return Spawner
