local Biomes = require "world_utils.biomes"
local Flora = require "world_utils.flora"
local CaveNetwork = require "world_utils.caveNetwork"

-- Picks the block for every tile from the world seed and settings, the same seed always gives the same world
-- Tile coordinates: tx is the column, ty the row(rows grow downward like love coordinates)
-- What the ground looks like comes from the biome(see world_utils/biomes and the biomes folder)
local Generator = {}

local POOL_FLOOR = 4        -- Tiles under the surface that stay closed around a pool


local function offset(seed, salt)
    -- Moves each noise layer to its own spot in the noise field so the layers dont line up
    return (seed % 10007) * 0.913 + salt
end


local function biomeRow(biome, tx, seed)
    -- Surface row a biome would have in this column, two layers of noise make rolling hills(smaller rows are higher)
    -- Every biome reads the same noise, so blending two of them at a border stays smooth
    local terrain = biome.terrain
    local hills = love.math.noise(tx * 0.012 * terrain.roughness, offset(seed, 0)) * 0.7
        + love.math.noise(tx * 0.05 * terrain.roughness, offset(seed, 11.3)) * 0.3
    return SURFACE_ROW + terrain.baseRow - hills * terrain.hillHeight
end


function Generator.surfaceRow(tx, seed, settings)
    -- Row of the top block in a column, blended with the next biome near a border
    local biome, neighbor, share = Biomes.surface(tx, seed, settings)
    local row = biomeRow(biome, tx, seed) * share + biomeRow(neighbor, tx, seed) * (1 - share)
    return math.floor(row + 0.5)
end


local function biomeAt(tx, ty, seed, settings, surface)
    -- The biome whose blocks a tile has: an underground layer deep down, the surface biome above it
    -- Returns the biome and whether it is a surface biome
    local depth = ty - surface
    -- Deep down the underground layers decide, the border wobbles so it isnt a straight line
    local wobble = math.floor(love.math.noise(tx * 0.08, offset(seed, 91.3)) * UNDERGROUND_WOBBLE)
    local biome = Biomes.underground(depth - wobble, settings)
    if biome ~= nil then
        return biome, false
    end
    -- Blocks switch biome a few tiles left or right of the border on every row, so biomes dont meet in a straight wall
    local shift = math.floor((love.math.noise(ty * 0.15, offset(seed, 43.9)) * 2 - 1) * BIOME_BLOCK_WOBBLE + 0.5)
    return Biomes.surface(tx + shift, seed, settings), true
end


local worlds = {}   -- What the cave network asks about a world, by settings table(see CaveNetwork.isCave)

local function networkWorld(seed, settings)
    local world = worlds[settings]
    if world == nil or world.seed ~= seed then
        world = {seed = seed}
        world.surface = function(tx) return Generator.surfaceRow(tx, seed, settings) end
        world.caves = function(tx, ty)
            local biome = biomeAt(tx, ty, seed, settings, world.surface(tx))
            return biome.caves
        end
        worlds[settings] = world
    end
    return world
end


function Generator.isCave(tx, ty, depth, seed, caves)
    -- The caves of worlds made before the cave network(no caves setting, see CaveNetwork for the new ones)
    -- Open space underground: long tunnels where a noise layer crosses its middle, and rounder caverns
    -- caves comes from the biome: {startDepth, tunnel width, cavern threshold, and optionally scale and network}
    -- scale stretches the tunnels(below 1 is wider tunnels further apart), network adds a second set of tunnels
    -- at another angle and size that crosses the first one, joining the tunnels into big connected networks
    if depth < caves.startDepth then
        return false
    end
    local scale = caves.scale or 1
    local tunnel = math.abs(love.math.noise(tx * 0.03 * scale, ty * 0.05 * scale, offset(seed, 31.7)) * 2 - 1)
    if tunnel < caves.tunnel then
        return true
    end
    if caves.network ~= nil then
        local crossing = math.abs(love.math.noise(tx * 0.045 * scale, ty * 0.03 * scale, offset(seed, 210.3)) * 2 - 1)
        if crossing < caves.network then
            return true
        end
    end
    return love.math.noise(tx * 0.025, ty * 0.035, offset(seed, 77.1)) > caves.cavern
end


local function nameSalt(name)
    -- A noise layer's spot from a name, so it stays put whatever else is in the list
    local hash = 0
    for i = 1, #name do
        hash = (hash * 31 + name:byte(i)) % 100003
    end
    return 57.9 + hash * 0.013
end


function Generator.ore(tx, ty, depth, seed, ores)
    -- First ore of the biome whose noise is high enough here, nil for none. The biome's ores come from the ores
    -- themselves(block.generates, see placeInBiomes in registry). Each ore's noise is seeded by its name, so adding or
    -- removing an ore(a mod's) never moves the others; the order only decides who wins where two overlap
    for i, o in ipairs(ores) do
        o.salt = o.salt or nameSalt(o.block)
        if depth >= o.minDepth and love.math.noise(tx * 0.21, ty * 0.21, offset(seed, o.salt)) > o.threshold then
            return o.block
        end
    end
    return nil
end


local function wet(tx, surface, pools, seed, settings)
    -- True when a column of a biome with pools is part of one: the ground on both sides is at least as high, so a pool
    -- never hangs open at its side
    return love.math.noise(tx * 0.09, offset(seed, 150.7)) > pools.threshold
        and Generator.surfaceRow(tx - 1, seed, settings) <= surface and Generator.surfaceRow(tx + 1, seed, settings) <= surface
end


function Generator.poolDepth(tx, seed, settings)
    -- How many tiles of the ground are pool in a column(see biomes/marsh): 0 for none, 1 at a pool's edge, 2 further in
    local biome = Biomes.surface(tx, seed, settings)
    if biome.pools == nil then
        return 0, biome
    end
    local surface = Generator.surfaceRow(tx, seed, settings)
    if not wet(tx, surface, biome.pools, seed, settings) then
        return 0, biome
    end
    for side = -1, 1, 2 do
        if Biomes.surface(tx + side, seed, settings) ~= biome
            or not wet(tx + side, Generator.surfaceRow(tx + side, seed, settings), biome.pools, seed, settings) then
            return 1, biome
        end
    end
    return 2, biome
end


function Generator.nearPool(tx, seed, settings)
    -- True for the columns of a pool and the ones beside it
    for side = -1, 1 do
        if Generator.poolDepth(tx + side, seed, settings) > 0 then
            return true
        end
    end
    return false
end


local function isOpen(tx, ty, depth, biome, seed, settings)
    -- True when a cave takes this tile of the ground
    -- Worlds made before the cave network keep their noise caves, so their unvisited chunks match the saved ones
    local open
    if settings ~= nil and settings.caves ~= nil then
        open = CaveNetwork.isCave(tx, ty, depth, seed, biome.caves, networkWorld(seed, settings))
    else
        open = Generator.isCave(tx, ty, depth, seed, biome.caves)
    end
    -- A cave never opens into a pool, its bog would hang in the air
    return open and not (depth <= POOL_FLOOR and Generator.nearPool(tx, seed, settings))
end


local function isBare(tx, seed, settings)
    -- True for a column with no ground for a tree or plant: a pool, or where a cave opens to the surface
    if Generator.poolDepth(tx, seed, settings) > 0 then
        return true
    end
    local surface = Generator.surfaceRow(tx, seed, settings)
    return isOpen(tx, surface, 0, biomeAt(tx, surface, seed, settings, surface), seed, settings)
end


function Generator.tile(tx, ty, seed, bottomRow, settings)
    -- Block name for a tile, nil for air
    if ty > bottomRow - BEDROCK_ROWS then
        return "Bedrock"
    end

    local surface = Generator.surfaceRow(tx, seed, settings)
    if ty < surface then
        -- Worlds made before trees(no flora setting) stay bare, their saved chunks were made that way
        if settings ~= nil and settings.flora ~= nil then
            return Flora.tile(tx, ty, surface, seed, settings,
                function(column) return (Biomes.surface(column, seed, settings)) end,
                function(column) return Generator.surfaceRow(column, seed, settings) end,
                function(column) return isBare(column, seed, settings) end)
        end
        return nil
    end
    local depth = ty - surface
    if depth < 2 then
        local pool, wetBiome = Generator.poolDepth(tx, seed, settings)
        if depth < pool then
            return depth == 0 and wetBiome.pools.top or wetBiome.pools.deep
        end
    end
    local biome, surfaceBiome = biomeAt(tx, ty, seed, settings, surface)

    if isOpen(tx, ty, depth, biome, seed, settings) then
        return nil
    end
    if surfaceBiome then
        if depth == 0 then
            return biome.blocks.top
        elseif depth <= biome.blocks.fillerDepth then
            return biome.blocks.filler
        end
    end
    return Generator.ore(tx, ty, depth, seed, biome.ores) or biome.blocks.stone
end

return Generator
