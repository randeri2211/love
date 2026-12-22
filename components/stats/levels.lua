local Generator = require "world_utils.generator"
local Players = require "entities.players"
local Sound = require "world_utils.sound"

-- Experience and levels(see docs/game-design: Early game): the player earns XP, a level up gives stat points to spend,
-- enemies get the points a player of their level would have, spread by their build(fixed weights per enemy type)
-- An entity with levels keeps level, xp and statPoints, the points it spent are in its stats
local Levels = {}

Levels.STATS = {"strength", "intelligence", "wisdom", "concentration", "swiftness", "constitution"}


function Levels.xpToNext(level)
    -- XP from this level to the next one
    return math.floor(XP_BASE * level ^ XP_EXPONENT + 0.5)
end


function Levels.gain(entity, amount)
    -- Adds XP, levelling up as many times as it fills, every level gives STAT_POINTS_PER_LEVEL points to spend
    if entity == nil or entity.xp == nil or amount <= 0 then
        return
    end
    if entity.perk ~= nil then
        amount = math.floor(amount * entity:perk("xpGain", 1) + 0.5)     -- The Scholar's Lens
    end
    entity.xp = entity.xp + amount
    while entity.xp >= Levels.xpToNext(entity.level) and entity.level < MAX_LEVEL do
        entity.xp = entity.xp - Levels.xpToNext(entity.level)
        entity.level = entity.level + 1
        entity.statPoints = entity.statPoints + STAT_POINTS_PER_LEVEL
        Sound.to(entity, "levelUp")
        if entity == Players.localPlayer and uihandler ~= nil then     -- Only this computer's player gets the message
            uihandler:toast(string.format("Level %d, %d stat points to spend", entity.level, entity.statPoints), LEVEL_COLOR)
        end
    end
end


function Levels.spend(entity, stat)
    -- One stat point into a stat, true when there was a point to spend
    if (entity.statPoints or 0) <= 0 or entity.stats[stat] == nil then
        return false
    end
    entity.statPoints = entity.statPoints - 1
    entity.stats[stat] = entity.stats[stat] + 1
    entity.statsDirty = true
    return true
end


function Levels.forPosition(x, y)
    -- Enemy level at a love point: one more every LEVEL_DISTANCE tiles from spawn and every LEVEL_DEPTH tiles underground
    -- Spawn is the host's, the first player(every player starts there)
    local host = Players.all[1]
    local spawnX = host ~= nil and host.spawnX or 0
    local tx, ty = math.floor(x / TILE_SIZE), math.floor(y / TILE_SIZE)
    local away = math.abs(x - spawnX) / TILE_SIZE
    local depth = math.max(0, ty - Generator.surfaceRow(tx, map.seed, map.settings))
    local level = 1 + math.floor(away / LEVEL_DISTANCE) + math.floor(depth / LEVEL_DEPTH)
    return math.max(1, math.min(MAX_LEVEL, level))
end


function Levels.range(level, least)
    -- The lowest and highest level of an enemy where the level is this one, never under least(a structure's minLevel)
    local spread = math.max(1, math.floor(level * LEVEL_SPREAD + 0.5))
    return math.max(least or 1, level - spread), math.min(MAX_LEVEL, level + spread)
end


function Levels.roll(level, least)
    -- A new enemy's own level, any in the range as likely
    return love.math.random(Levels.range(level, least))
end


function Levels.place(enemy, level, least)
    -- An enemy put somewhere with a level of its own(a structure, the night): one in the range, and gear for it
    if enemy.build == nil then
        return
    end
    Levels.setLevel(enemy, Levels.roll(level, least), enemy.build)
    if enemy.rollGear ~= nil then
        enemy:rollGear()        -- Gear for that level, not the one of where it stands
    end
end


function Levels.setLevel(entity, level, build)
    -- Gives an enemy its level and the points of that level, spread by build({stat = weight}) like a player would
    -- Whole points go by the weights, the ones left over to the stats with the biggest remainders
    entity.level = level
    local points = (level - 1) * STAT_POINTS_PER_LEVEL
    local total = 0
    for i, stat in ipairs(Levels.STATS) do
        total = total + (build[stat] or 0)
    end
    if total <= 0 then
        return
    end
    -- Level 1 has none, an enemy that rolled a higher one when it was made gives them back
    local given, rest = 0, {}
    for i, stat in ipairs(Levels.STATS) do
        local share = points * (build[stat] or 0) / total
        local whole = math.floor(share)
        entity.stats[stat] = whole
        given = given + whole
        table.insert(rest, {stat = stat, part = share - whole})
    end
    table.sort(rest, function(a, b) return a.part > b.part end)
    for i = 1, points - given do
        local stat = rest[i].stat
        entity.stats[stat] = entity.stats[stat] + 1
    end
    entity.statsDirty = true
end

return Levels
