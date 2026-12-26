-- Trees and plants: where the generator grows them and how they come down
-- They are walk-through blocks(solid = false, see blocks/floraBlock) that grow on a ground block,
-- breaking that ground block fells everything growing on it(see Block:breakApart)
-- A biome says what grows in it: flora = {tree, treeChance, plant, plantChance}
local Flora = {}

local TREE_EDGE = 2     -- Columns kept free at each side of a tree spot(TREE_CELL), the widest canopy reaches this far

-- What grows, by species: the blocks it is made of, how tall it gets, how far its blocks reach from the trunk
-- shape(dx, up, height, rand) says which part a cell is: dx is the columns from the trunk, up the rows above the ground,
-- it returns the part("trunk", "leaves", "vines", "core", "nest") or nil, rand(0-1) is the same for the whole tree so trees of a species differ
Flora.SPECIES = {
    Oak = {
        trunk = "OakLog", leaves = "OakLeaves", height = {4, 6}, radius = 2,
        shape = function(dx, up, height, rand)
            if dx == 0 and up < height - 1 then
                return "trunk"
            end
            -- A round crown around the top of the trunk, its corners cut by rand
            local cy = height - 0.5
            local d = (dx / 2.4) ^ 2 + ((up - cy) / 1.8) ^ 2
            if d <= 1 and not (math.abs(dx) == 2 and up >= height + 1 and rand < 0.5) then
                return "leaves"
            end
            return nil
        end,
    },
    Pine = {
        trunk = "PineLog", leaves = "PineLeaves", core = "PineCore", nest = "BirdNest", height = {6, 9}, radius = 2,
        shape = function(dx, up, height, rand)
            -- Some hold a bird's nest on a low branch, on either side
            if rand < NEST_CHANCE and up == 3 and dx == (rand < NEST_CHANCE / 2 and -1 or 1) then
                return "nest"
            end
            -- A cone of needles from the third row up, the bare trunk shows under it
            -- Inside the cone the trunk is a core: needles to look at, wood when felled
            if dx == 0 and up < 2 then
                return "trunk"
            end
            if dx == 0 and up < height then
                return "core"
            end
            if up >= 2 and up <= height then
                local half = math.min(2, math.floor((height - up) / 2.2 + 0.5))
                if math.abs(dx) <= half then
                    return "leaves"
                end
            end
            return nil
        end,
    },
    Willow = {
        trunk = "WillowLog", leaves = "WillowLeaves", vines = "WillowVines", height = {5, 7}, radius = 2,
        shape = function(dx, up, height, rand)
            if dx == 0 and up < height - 1 then
                return "trunk"
            end
            -- A flat crown, from its edges the branches hang down, a different length on each side
            local out = math.abs(dx)
            if up >= height - 1 and (up <= height and out <= 2 or up == height + 1 and out <= 1) then
                return "leaves"
            end
            local lowest = (dx < 0) == (rand < 0.5) and 1 or 2
            if up < height - 1 and (out == 2 and up >= lowest or out == 1 and up >= height - 3) then
                return "vines"
            end
            return nil
        end,
    },
    Reeds = {
        -- Some have fireflies over them(rare, see blocks/floraBlock)
        trunk = "Reeds", rare = "FireflyReeds", rareChance = FIREFLY_CHANCE, height = {1, 1}, radius = 0,
        shape = function(dx, up)
            return dx == 0 and up == 0 and "trunk" or nil
        end,
    },
    Cactus = {
        -- A single column for now, arms need a tile that joins them to the trunk
        trunk = "Cactus", height = {2, 4}, radius = 0,
        shape = function(dx, up, height)
            return dx == 0 and up < height and "trunk" or nil
        end,
    },
    TallGrass = {
        trunk = "TallGrass", height = {1, 1}, radius = 0,
        shape = function(dx, up)
            return dx == 0 and up == 0 and "trunk" or nil
        end,
    },
}
local MAX_REACH = 10    -- Most rows any species reaches above the ground

local cache = {}        -- Tree spots worked out so far(the generator asks for the same spot for every tile near it)
local cacheSeed, cacheSettings, cacheSize = nil, nil, 0


local function hash(seed, i, salt)
    -- Repeatable number from 0 to 1 for a spot
    local v = math.sin(i * 12.9898 + (seed % 10007) * 0.731 + salt * 78.233) * 43758.5453
    return v - math.floor(v)
end


function Flora.growsWood(biome)
    -- True where the trees drop wood(a desert only has cactus)
    local species = biome.flora and biome.flora.tree and Flora.SPECIES[biome.flora.tree]
    local trunk = species and BLOCK_REGISTRY[species.trunk]
    return trunk ~= nil and trunk.drop and ITEM_REGISTRY[trunk.drop] ~= nil and ITEM_REGISTRY[trunk.drop].group == "Wood" or false
end


local function treeSpot(cell, seed, settings, biomeAt, surfaceRow, isBare)
    -- The tree of a spot: {column, ground row, species, height, rand}, or false when nothing grows there
    if cacheSeed ~= seed or cacheSettings ~= settings or cacheSize > 4096 then
        cache, cacheSeed, cacheSettings, cacheSize = {}, seed, settings, 0
    end
    local spot = cache[cell]
    if spot ~= nil then
        return spot
    end
    spot = false
    local column = cell * TREE_CELL + TREE_EDGE + math.floor(hash(seed, cell, 1) * (TREE_CELL - TREE_EDGE * 2))
    local flora = biomeAt(column).flora
    if flora ~= nil and flora.tree ~= nil and hash(seed, cell, 2) < flora.treeChance and not isBare(column) then
        local species = Flora.SPECIES[flora.tree]
        local low, high = species.height[1], species.height[2]
        spot = {
            column = column,
            ground = surfaceRow(column),
            species = species,
            height = low + math.floor(hash(seed, cell, 3) * (high - low + 1)),
            rand = hash(seed, cell, 4),
        }
    end
    cache[cell] = spot
    cacheSize = cacheSize + 1
    return spot
end


function Flora.tile(tx, ty, surface, seed, settings, biomeAt, surfaceRow, isBare)
    -- Block name of a tree or plant in an air tile above the ground, nil for none
    -- surface is the ground row of this column, biomeAt, surfaceRow and isBare(no ground to grow on: a pool,
    -- or a cave opening to the surface) come from the generator
    if surface - ty > MAX_REACH then
        return nil
    end
    for cell = math.floor((tx - TREE_EDGE) / TREE_CELL), math.floor((tx + TREE_EDGE) / TREE_CELL) do
        local tree = treeSpot(cell, seed, settings, biomeAt, surfaceRow, isBare)
        if tree then
            local dx = tx - tree.column
            local up = tree.ground - 1 - ty
            if math.abs(dx) <= tree.species.radius and up >= 0 then
                local part = tree.species.shape(dx, up, tree.height, tree.rand)
                if part ~= nil then
                    return tree.species[part]
                end
            end
        end
    end

    -- Small plants sit right on the ground
    if ty == surface - 1 then
        local flora = biomeAt(tx).flora
        if flora ~= nil and flora.plant ~= nil and hash(seed, tx, 5) < flora.plantChance and not isBare(tx) then
            local species = Flora.SPECIES[flora.plant]
            return species.rare ~= nil and hash(seed, tx, 6) < species.rareChance and species.rare or species.trunk
        end
    end
    return nil
end


function Flora.fell(map, x, y)
    -- Map cell x, y lost its block: whatever grew on it comes down, every part dropping its item
    -- Only when its trunk stood there, leaves of a tree on a slope can rest on the hill beside it without growing from it
    local base = map:get(x, y + 1)
    local species = base ~= nil and Flora.SPECIES[base.species]
    if not species or (base.name ~= species.trunk and base.name ~= species.rare) then
        return
    end
    Flora.takeDown(map, x, y, function(block)
        local item = block:dropItem()
        if item ~= nil then
            map.drops:spawn(item, 1, block.x + block.width / 2, block.y + block.height / 2)
        end
    end)
end


function Flora.takeDown(map, x, y, each)
    -- Takes away the tree or plant growing on the ground at map cell x, y, each(block) is called for every part first
    -- Tree spots are TREE_CELL apart, planted ones TREE_SPACE, and their parts stay within radius, so this box only
    -- holds this tree
    local base = map:get(x, y + 1)
    local species = Flora.SPECIES[base.species]
    for dx = -species.radius, species.radius do
        for up = 1, MAX_REACH + 1 do
            local block = map:get(x + dx, y + up)
            if block ~= nil and block.species == base.species then
                each(block)
                map:set(x + dx, y + up, nil)
            end
        end
    end
end


-- Planted trees(see blocks/saplingBlock)
function Flora.saplingOf(species)
    -- The crop that grows into a species, nil for one that cant be planted
    for name, crop in pairs(CROP_REGISTRY) do
        if crop.tree == species then
            return crop
        end
    end
    return nil
end


function Flora.isBase(map, block)
    -- Whether it is the lowest block of the trunk of a tree that can be planted
    if block.species == nil or Flora.saplingOf(block.species) == nil or block.name ~= Flora.SPECIES[block.species].trunk then
        return false
    end
    local below = map:peek(block.mx, block.my - 1)
    return below ~= nil and below.solid and below.species == nil
end


function Flora.baseOf(map, part)
    -- Map cell of the lowest block of the trunk a part belongs to, nil for leaves without one
    local radius = Flora.SPECIES[part.species].radius
    for out = 0, radius do
        for i, dx in ipairs(out == 0 and {0} or {-out, out}) do
            for down = 0, MAX_REACH do
                local block = map:peek(part.mx + dx, part.my - down)
                if block ~= nil and block.species == part.species and Flora.isBase(map, block) then
                    return block.mx, block.my
                end
            end
        end
    end
    return nil
end


function Flora.crowded(map, x, y)
    -- Whether a tree at map cell x, y would touch another, grown or a sapling
    for dx = -TREE_SPACE + 1, TREE_SPACE - 1 do
        for dy = -MAX_REACH, MAX_REACH do
            local block = map:peek(x + dx, y + dy)
            if block ~= nil and (dx ~= 0 or dy ~= 0) and (block.isCrop and block.crop.tree ~= nil or Flora.isBase(map, block)) then
                return true
            end
        end
    end
    return false
end


function Flora.grow(map, x, y, name)
    -- A tree in place of its sapling at map cell x, y, as tall as there is room for its trunk. False without any
    -- Only the trunk needs room, leaves go where nothing is in the way
    local species = Flora.SPECIES[name]
    local rand = love.math.random()
    local function free(cx, cy)
        local block = map:get(cx, cy)
        return block == nil or block.replaceable == true or (cx == x and cy == y)
    end
    local parts
    for height = love.math.random(species.height[1], species.height[2]), species.height[1], -1 do
        parts = {}
        for dx = -species.radius, species.radius do
            for up = 0, MAX_REACH do
                local part = species.shape(dx, up, height, rand)
                if part ~= nil and free(x + dx, y + up) then
                    table.insert(parts, {x + dx, y + up, species[part]})
                elseif part ~= nil and dx == 0 then
                    parts = nil
                    break
                end
            end
            if parts == nil then
                break
            end
        end
        if parts ~= nil then
            break
        end
    end
    if parts == nil then
        return false
    end
    for i, part in ipairs(parts) do
        map:set(part[1], part[2], map:newBlock(part[3], part[1], part[2]))
    end
    return true
end

return Flora
