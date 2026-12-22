local Generator = require "world_utils.generator"
local Players = require "entities.players"
local Biomes = require "world_utils.biomes"
local Levels = require "components.stats.levels"
local Inventories = require "items.inventories"
local Popups = require "world_utils.popups"
local Sound = require "world_utils.sound"

-- Structures placed by world generation(see docs/game-design: Early game), from the structures folder(registerStructure)
-- Every type has its own grid of cells along the world: the seed decides if a cell has one and where in the cell,
-- like tree spots(see world_utils/flora). A chunk being made asks which structures overlap it and writes in its part
-- of their blueprints, so a structure across several chunks always comes out whole and the same
-- A structure is {def, layout(the def itself or one of its layouts), id, tx, ty(top left tile), w, h, level}, its guards spawn when their chunk is made,
-- the map remembers how many died(map.structures[id]), when the last one does the structure is cleared for good
--
-- A def is registered with:
--   where = "surface" or "cave", cell = tiles per grid cell, chance = how often a cell has one, priority(rarer first)
--   biomes = {Plains = true...} or nil for any(surface ones), depth = {min, max} tiles underground(cave ones)
--   ground = the blueprint row that sits on the surface, maxSlope = how uneven the ground under it may be
--   blueprint = rows of characters, legend = what each character is:
--     a block name, false for air(carved out), nothing for keeping what the world has there,
--     {filler = true}(the ground of the biome it stands in), {chest = block name}, {glyph = true}, {guard = true}(air with a guard standing in it, {guard = entity} always that one), {ore = true}(def.ore(depth))
--   layouts = {{blueprint, ground, maxSlope}...}: other shapes of it with the same legend, each place picks one that fits its
--     ground(in worlds from STRUCTURE_LAYOUT_VERSION, older ones keep the def's own blueprint). With a find they are all as
--     wide as the blueprint. mirror = {[character] = the one it turns into}: every layout is also there the other way around
--   decays = {[character] = chance} blocks of ruins left out, guards = {{entity, weight}} or by biome name,
--   backWall = {[character] = true} cells with a wall drawn behind them(backWallTile, see Structures.drawBackWalls),
--   loot = what its chests hold, by the structure's level(see Structures.lootBand), title = its name in messages:
--     {{levels = {min, max}(no max: and up), always = {{item, min, max, chance}...},
--       pools = {{picks = 1, chance = 1, {item, min, max, weight}...}...}}...}
--     always entries each roll their own chance, a pool(when its chance comes up) gives picks different entries by
--     weight, so a chest never holds two of a pool's rare items. A pool with biomes = {Desert = true...} is only in
--     structures that stand in one of them. A plain {{item, min, max, chance}...} is every level
--   find(def, cell, seed, settings) = the column it starts at, nil when its cell has none: for a structure placed by
--     something other than chance(a lair on a ley line crossing), it then sits on the surface like a surface one
--   version = the lowest STRUCTURES_VERSION a world needs to have it(older worlds already saved chunks without it)
--   glyph = the rune its glyph walls teach(a boss rune, never taught anywhere else, see Structures.bossRunes)
--   boss, summon = the boss its altar({altar = true}) summons and the item that does it(see blocks/summoningAltar),
--     beating the boss clears the structure and unseals its glyph walls, {door = true} cells are air that a Lair Seal
--     closes while the boss is fought(see blocks/lairSeal)
--     {gate = true} cells are doors too, closed by a Lair Gate until every guard is dead(see blocks/lairGate). In a
--     structure with a boss the guards only open the gate, the boss is what clears it
--     {throne = true}: a boss that isnt summoned, it waits there until a player comes in(see blocks/throne)
--   minLevel = its guards and loot are never of a lower level than this
--   away = tiles from where the world starts that never have one, for the ones a new player cant take on(STRUCTURE_SPAWN_CLEAR
--     for the rest, and for all of them in worlds from before STRUCTURE_AWAY_VERSION)
--   fill = {[character] = block name}: under a column whose bottom blueprint cell is that character, the block fills
--     down to the ground, so it never stands over a slope with air under it(found.fill = the ground row per column,
--     found.extra = how many rows the deepest one goes past the blueprint)
local Structures = {}

local cache = {}            -- Structures worked out so far by def name and cell, false for an empty cell
local cacheSeed, cacheVersion = nil, nil


local function hash(seed, i, salt)
    -- Repeatable number from 0 to 1
    local v = math.sin(i * 12.9898 + (seed % 10007) * 0.731 + salt * 78.233) * 43758.5453
    return v - math.floor(v)
end


local function clearOf(def, settings)
    -- How many tiles around where the world starts never have this type
    if def.away ~= nil and settings ~= nil and (settings.structures or 0) >= STRUCTURE_AWAY_VERSION then
        return math.max(def.away, STRUCTURE_SPAWN_CLEAR)
    end
    return STRUCTURE_SPAWN_CLEAR
end


local FLAT_STEP = 6         -- Columns between the spots flattest looks at

function Structures.flattest(def, cell, seed, settings, biome, foot)
    -- For the find of a boss lair: the column it starts at on the flattest spot a cell has in a biome, so its way in isnt
    -- buried in a hill or high over a valley. nil when the cell has none of it
    -- foot is the first and last blueprint column that meet the ground
    -- Kept off the cell edges, so a lair is always found by the chunks it overlaps(see inArea)
    local w = #def.blueprint[1]
    local best, bestSlope = nil, math.huge
    local clear = clearOf(def, settings)
    for tx = cell * def.cell + w, (cell + 1) * def.cell - w * 2, FLAT_STEP do
        local center = tx + math.floor(w / 2)
        if math.abs(center) >= clear and Biomes.surface(center, seed, settings).name == biome then
            local ground = Generator.surfaceRow(center, seed, settings)
            local slope = 0
            for column = tx + foot[1], tx + foot[2], 4 do
                slope = math.max(slope, math.abs(Generator.surfaceRow(column, seed, settings) - ground))
            end
            if slope < bestSlope then
                best, bestSlope = tx, slope
            end
        end
    end
    return best
end


local function overlaps(a, b)
    return a.tx < b.tx + b.w and b.tx < a.tx + a.w and a.ty < b.ty + b.h + (b.extra or 0) and b.ty < a.ty + a.h + (a.extra or 0)
end


local function inWorld(def)
    -- Whether this world has the type, one newer than the world isnt in it
    return (def.version or 1) <= (map.settings and map.settings.structures or 0)
end


local function saltOf(index)
    -- The place of a type among the ones this world has, so a type added later never moves the others of an older world
    local place = 0
    for i = 1, index do
        if inWorld(STRUCTURE_REGISTRY[i]) then
            place = place + 1
        end
    end
    return place * 17.3
end


local place

local function build(def, index, cell)
    -- The structure of one grid cell, false when the cell has none
    local seed, settings = map.seed, map.settings
    local salt = saltOf(index)
    if hash(seed, cell, salt) >= def.chance then
        return false
    end
    if def.layouts == nil or (settings.structures or 0) < STRUCTURE_LAYOUT_VERSION then
        return place(def, def, cell, salt)
    end
    -- The layout this place picks, or the next one that fits its ground
    local first = math.floor(hash(seed, cell, salt + 3) * #def.layouts)
    for i = 0, #def.layouts - 1 do
        local found = place(def, def.layouts[(first + i) % #def.layouts + 1], cell, salt)
        if found then
            return found
        end
    end
    return false
end


function place(def, layout, cell, salt)
    -- A structure with this layout in a grid cell, false when it doesnt fit there
    local seed, settings = map.seed, map.settings
    local w, h = #layout.blueprint[1], #layout.blueprint
    local maxSlope = layout.maxSlope or def.maxSlope
    local margin = 4
    local tx = cell * def.cell + margin + math.floor(hash(seed, cell, salt + 1) * math.max(1, def.cell - w - margin * 2))
    if def.find ~= nil then
        tx = def.find(def, cell, seed, settings)
        if tx == nil then
            return false
        end
    end
    local center = tx + math.floor(w / 2)
    -- Never on top of where the world starts, the late ones not near it either
    if math.abs(center) < clearOf(def, settings) then
        return false
    end
    local ground = Generator.surfaceRow(center, seed, settings)
    local ty
    if def.where == "surface" then
        if def.biomes ~= nil and not def.biomes[Biomes.surface(center, seed, settings).name] then
            return false
        end
        -- Only where the ground is flat enough under it
        for column = tx, tx + w - 1 do
            if maxSlope ~= nil and math.abs(Generator.surfaceRow(column, seed, settings) - ground) > maxSlope then
                return false
            end
        end
        ty = ground - (layout.ground - 1)
    else
        local depth = def.depth[1] + math.floor(hash(seed, cell, salt + 2) * (def.depth[2] - def.depth[1]))
        ty = ground + depth
    end
    local found = {def = def, layout = layout, id = def.name .. ":" .. cell, tx = tx, ty = ty, w = w, h = h, cell = cell,
        biome = Biomes.surface(center, seed, settings).name, depth = ty - ground, extra = 0}
    if def.fill ~= nil then
        -- Where the ground is under every column, the fill goes down to it
        found.fill = {}
        for c = 1, w do
            local row = Generator.surfaceRow(tx + c - 1, seed, settings)
            found.fill[c] = row
            found.extra = math.max(found.extra, row - (ty + h - 1))
        end
    end
    return found
end


local function structure(def, index, cell)
    -- The structure of a cell from the cache, rarer types placed first win where two would overlap
    local version = map.settings and map.settings.structures
    if cacheSeed ~= map.seed or cacheVersion ~= version then
        cache, cacheSeed, cacheVersion = {}, map.seed, version
    end
    cache[def.name] = cache[def.name] or {}
    local found = cache[def.name][cell]
    if found ~= nil then
        return found
    end
    found = build(def, index, cell)
    if found then
        for j, other in ipairs(STRUCTURE_REGISTRY) do
            if other.priority > def.priority and other.where == def.where and inWorld(other) then
                for c = math.floor((found.tx - 64) / other.cell), math.floor((found.tx + found.w + 64) / other.cell) do
                    local rival = structure(other, j, c)
                    if rival and overlaps(found, rival) then
                        found = false
                        break
                    end
                end
            end
            if not found then
                break
            end
        end
    end
    cache[def.name][cell] = found
    return found
end


function Structures.inArea(tx1, ty1, tx2, ty2)
    -- Every structure overlapping the tiles tx1, ty1 to tx2, ty2
    local list = {}
    if map.settings == nil or map.settings.structures == nil then
        return list     -- Worlds made before structures dont get them, their saved chunks were made without
    end
    for index, def in ipairs(STRUCTURE_REGISTRY) do
        local w = def.widest
        -- A type newer than the world isnt in it
        local cells = inWorld(def) and math.floor(tx2 / def.cell) or math.floor((tx1 - w) / def.cell) - 1
        for cell = math.floor((tx1 - w) / def.cell), cells do
            local found = structure(def, index, cell)
            if found and found.tx <= tx2 and found.tx + found.w > tx1 and found.ty <= ty2 and found.ty + found.h + found.extra > ty1 then
                table.insert(list, found)
            end
        end
    end
    return list
end


local function decayed(found, c, r)
    -- True when the ruin is missing this blueprint cell: by its own chance, or because the block under it in the same
    -- wall is missing, so ruins crumble from the top down instead of leaving bricks floating in the air
    local def = found.def
    local char = found.layout.blueprint[r]:sub(c, c)
    local decay = def.decays and def.decays[char]
    if decay == nil then
        return false
    end
    if hash(map.seed, (found.tx + c) * 311 + found.ty + r, 7.7) < decay then
        return true
    end
    local below = found.layout.blueprint[r + 1]
    return below ~= nil and below:sub(c, c) == char and decayed(found, c, r + 1)
end


function Structures.cells(found, tx1, ty1, tx2, ty2)
    -- Every blueprint cell of a structure inside the tiles tx1, ty1 to tx2, ty2 that changes the world:
    -- {tx, ty, entry}, entry is a block name, false for air or a table for something special
    local cells = {}
    local def = found.def
    for r = math.max(1, ty1 - found.ty + 1), math.min(found.h, ty2 - found.ty + 1) do
        local row = found.layout.blueprint[r]
        for c = math.max(1, tx1 - found.tx + 1), math.min(found.w, tx2 - found.tx + 1) do
            local char = row:sub(c, c)
            local entry = def.legend[char]
            if entry ~= nil then
                local tx, ty = found.tx + c - 1, found.ty + r - 1
                -- Ruins miss some of their blocks, always the same ones
                if decayed(found, c, r) then
                    entry = false
                elseif type(entry) == "table" and entry.filler then
                    entry = BIOME_REGISTRY[found.biome].blocks.filler
                end
                table.insert(cells, {tx = tx, ty = ty, entry = entry})
            end
        end
    end
    -- The fill under it, down to the ground
    if found.fill ~= nil then
        local bottom = found.layout.blueprint[found.h]
        for c = math.max(1, tx1 - found.tx + 1), math.min(found.w, tx2 - found.tx + 1) do
            local block = def.fill[bottom:sub(c, c)]
            if block ~= nil then
                for ty = math.max(ty1, found.ty + found.h), math.min(ty2, found.fill[c]) do
                    table.insert(cells, {tx = found.tx + c - 1, ty = ty, entry = block})
                end
            end
        end
    end
    return cells
end


function Structures.byId(id)
    -- The structure with an id("UnicornLair:-3"), nil when there is none
    local name, cell = tostring(id):match("^(.-):(%-?%d+)$")
    for index, def in ipairs(STRUCTURE_REGISTRY) do
        if def.name == name then
            return structure(def, index, tonumber(cell)) or nil
        end
    end
    return nil
end


function Structures.nearest(name, tx)
    -- The structure of a type nearest to a column, nil when there is none close by or the world is older than the type
    for index, def in ipairs(STRUCTURE_REGISTRY) do
        if def.name == name and inWorld(def) then
            local home = math.floor(tx / def.cell)
            local best, far = nil, math.huge
            for cell = home - 4, home + 4 do
                local found = structure(def, index, cell)
                local away = found and math.abs(found.tx + found.w / 2 - tx)
                if found and away < far then
                    best, far = found, away
                end
            end
            return best
        end
    end
    return nil
end


function Structures.pointTo(name, tx, ty)
    -- "120 tiles east, 300 down" from a tile to the nearest structure of a type, nil when there is none
    local found = Structures.nearest(name, tx)
    if found == nil then
        return nil
    end
    local dx, dy = math.floor(found.tx + found.w / 2 - tx + 0.5), math.floor(found.ty + found.h / 2 - ty + 0.5)
    return string.format("It pulls %d tiles %s, %d %s", math.abs(dx), dx < 0 and "west" or "east", math.abs(dy), dy < 0 and "up" or "down")
end


function Structures.cellsOf(found, char)
    -- The tiles of a blueprint character, {tx, ty}
    local list = {}
    for r, row in ipairs(found.layout.blueprint) do
        for c = 1, #row do
            if row:sub(c, c) == char then
                table.insert(list, {tx = found.tx + c - 1, ty = found.ty + r - 1})
            end
        end
    end
    return list
end


function Structures.doors(found)
    -- The tiles of its {door = true} and {gate = true} cells, {tx, ty}
    local list = {}
    for r, row in ipairs(found.layout.blueprint) do
        for c = 1, #row do
            local entry = found.def.legend[row:sub(c, c)]
            if type(entry) == "table" and (entry.door or entry.gate) then
                table.insert(list, {tx = found.tx + c - 1, ty = found.ty + r - 1})
            end
        end
    end
    return list
end


function Structures.bossOf(id)
    -- The living boss of a lair, nil when it isnt summoned
    for i, enemy in ipairs(map.enemies.enemies) do
        if enemy.lairId == id and enemy.boss and not enemy.dying then
            return enemy
        end
    end
    return nil
end


function Structures.sealDoors(id)
    -- Closes a lair's way in with Lair Seals while its boss is fought, they open on their own when it is gone
    local found = Structures.byId(id)
    if found == nil then
        return
    end
    for i, door in ipairs(Structures.doors(found)) do
        local x, y = door.tx + map.center.x + 1, map.center.y + 1 - door.ty
        if map:get(x, y) == nil then
            local seal = map:newBlock("LairSeal", x, y)
            seal.lairId = id
            map:set(x, y, seal)
            Sound.at("gate", seal.x, seal.y)
        end
    end
end


function Structures.drawBackWalls(camX, camY)
    -- World space, before the blocks like the cave walls: the dark wall behind the inside of a building, so its rooms
    -- dont show the sky through them(the light over the world darkens it more away from the torches)
    local w, h = love.graphics.getDimensions()
    local tx1, tx2 = math.floor((camX - w / 2) / TILE_SIZE) - 1, math.floor((camX + w / 2) / TILE_SIZE) + 1
    local ty1, ty2 = math.floor((camY - h / 2) / TILE_SIZE) - 1, math.floor((camY + h / 2) / TILE_SIZE) + 1
    local list = Structures.inArea(tx1, ty1, tx2, ty2)
    if #list == 0 then
        return
    end
    love.graphics.push("all")
    love.graphics.setColor(STRUCTURE_WALL_SHADE, STRUCTURE_WALL_SHADE, STRUCTURE_WALL_SHADE * 1.1, 1)
    for i, found in ipairs(list) do
        local def = found.def
        local quad = def.backWall ~= nil and BLOCK_TILES[def.backWallTile]
        if quad then
            for r = math.max(1, ty1 - found.ty + 1), math.min(found.h, ty2 - found.ty + 1) do
                local row = found.layout.blueprint[r]
                for c = math.max(1, tx1 - found.tx + 1), math.min(found.w, tx2 - found.tx + 1) do
                    if def.backWall[row:sub(c, c)] then
                        love.graphics.draw(TILESHEET, quad, (found.tx + c - 1) * TILE_SIZE, (found.ty + r - 1) * TILE_SIZE, 0, ART_SCREEN, ART_SCREEN)
                    end
                end
            end
        end
    end
    love.graphics.pop()
end


function Structures.level(found)
    -- How strong its guards are, from where it is like any enemy
    local level = Levels.forPosition((found.tx + found.w / 2) * TILE_SIZE, (found.ty + found.h / 2) * TILE_SIZE)
    return math.max(level, found.def.minLevel or 1)
end


local function rng(found, salt)
    -- A random generator that always gives this structure the same numbers
    local n = 0
    for i = 1, #found.id do
        n = (n * 31 + found.id:byte(i)) % 2147483647
    end
    return love.math.newRandomGenerator((n + map.seed * 7 + salt) % 2147483647)
end


function Structures.lootBand(loot, level)
    -- The part of a loot table for a structure of this level(see Loot tables at the top), nil when none fits
    -- A plain list of entries is one band for every level
    if loot == nil or loot[1] == nil then
        return nil
    end
    if loot[1].levels == nil then
        return {always = loot}
    end
    for i, band in ipairs(loot) do
        if level >= band.levels[1] and (band.levels[2] == nil or level <= band.levels[2]) then
            return band
        end
    end
    return nil
end


local function addEntry(r, chest, entry)
    if ITEM_REGISTRY[entry[1]] ~= nil then
        Inventories.add(chest.inventory, entry[1], r:random(entry[2], entry[3]))
    end
end


local function rollPool(r, chest, pool)
    -- A pool gives nothing at all unless its chance comes up, then picks different entries by their weight
    if r:random() >= (pool.chance or 1) then
        return
    end
    local left = {}
    for i, entry in ipairs(pool) do
        table.insert(left, entry)
    end
    for pick = 1, math.min(pool.picks or 1, #left) do
        local total = 0
        for i, entry in ipairs(left) do
            total = total + (entry[4] or 1)
        end
        local roll = r:random() * total
        for i, entry in ipairs(left) do
            roll = roll - (entry[4] or 1)
            if roll < 0 or i == #left then
                addEntry(r, chest, entry)
                table.remove(left, i)
                break
            end
        end
    end
end


function Structures.fillChest(found, chest, index)
    -- Its loot, rolled the same way every time for this chest of this structure: the band of its level, every
    -- always entry by its own chance, then each pool
    local r = rng(found, index * 101)
    local band = Structures.lootBand(found.def.loot, Structures.level(found))
    if band == nil then
        return
    end
    for i, entry in ipairs(band.always or {}) do
        if r:random() < (entry[4] or 1) then
            addEntry(r, chest, entry)
        end
    end
    for i, pool in ipairs(band.pools or {}) do
        if pool.biomes == nil or pool.biomes[found.biome] then
            rollPool(r, chest, pool)
        end
    end
end


function Structures.bossRunes()
    -- The runes only a boss teaches, name -> true: a lair's glyph, or the boss's own(teaches, see
    -- entities/stormElemental, that has no lair)
    local runes = {}
    for name, class in pairs(ENTITY_REGISTRY) do
        if class.teaches ~= nil then
            runes[class.teaches] = true
        end
    end
    for i, def in ipairs(STRUCTURE_REGISTRY) do
        if def.glyph ~= nil and (map == nil or inWorld(def)) then     -- A world without the lair learns it from towers
            runes[def.glyph] = true
        end
    end
    return runes
end


local dealt = {}            -- towerRunes worked out so far by level, for the world in dealtFor(a wall asks every frame)
local dealtFor = nil

function Structures.towerRunes(level)
    -- The runes the glyph wall of a mage tower of this level can teach, in the order this world deals them: not the ones
    -- the player starts with or a boss teaches, the strong ones only from their towerLevel(see runes/rune)
    local world = map.seed .. ":" .. tostring(map.settings and map.settings.structures)
    if dealtFor ~= world then
        dealt, dealtFor = {}, world
    end
    if dealt[level] ~= nil then
        return dealt[level]
    end
    local boss = Structures.bossRunes()
    local names = {}
    for name, rune in pairs(RUNE_REGISTRY) do
        local left = not boss[name] and (rune.towerLevel or 1) <= level
        for i, start in ipairs(STARTING_RUNES) do
            left = left and start ~= name
        end
        if left then
            table.insert(names, name)
        end
    end
    table.sort(names)
    local deal = love.math.newRandomGenerator((map.seed * 7 + 13) % 2147483647)
    for i = #names, 2, -1 do
        local j = deal:random(1, i)
        names[i], names[j] = names[j], names[i]
    end
    dealt[level] = names
    return names
end


function Structures.glyphFor(cell, level, knows)
    -- The rune the wall of the mage tower in this grid cell teaches a reader: the first one dealt from its place on that
    -- knows(name) says they dont know, so no tower is wasted on a rune they have. Towers next to each other start one
    -- further. The one at its place when they know them all
    local names = Structures.towerRunes(level)
    for i = 0, #names - 1 do
        local name = names[(cell + i) % #names + 1]
        if not knows(name) then
            return name
        end
    end
    return names[cell % math.max(1, #names) + 1]
end


function Structures.guardFor(found, index)
    -- Which enemy guards a spot, from the guard list(by biome when it has one), the same one every time
    local list = found.def.guards
    if list[found.biome] ~= nil then
        list = list[found.biome]
    elseif list.default ~= nil then
        list = list.default
    end
    local total = 0
    for i, entry in ipairs(list) do
        total = total + entry[2]
    end
    local roll = rng(found, 1000 + index):random() * total
    for i, entry in ipairs(list) do
        roll = roll - entry[2]
        if roll < 0 then
            return entry[1]
        end
    end
    return list[#list][1]
end


function Structures.state(id, found)
    -- What the map remembers about a structure: how many guards it has, how many died, whether it is cleared
    local state = map.structures[id]
    if state == nil and found ~= nil then
        state = {guards = found.layout.guardCount, killed = 0, cleared = false, title = found.def.title, level = Structures.level(found)}
        map.structures[id] = state
    end
    return state
end


local function clearedBy(who, x, y)
    -- The player that finished a structure, the nearest one when no player did(another enemy killed the last guard)
    if who ~= nil then
        return who
    end
    return Players.nearest(x, y) or Players.all[1]
end


function Structures.guardDied(enemy, killer)
    -- One of its guards is dead, the last one clears it: experience only for the player who killed it, and a message
    local state = Structures.state(enemy.structureId)
    if state == nil or state.cleared then
        return
    end
    state.killed = state.killed + 1
    local found = Structures.byId(enemy.structureId)
    if found ~= nil and found.def.boss ~= nil then
        -- The boss is still up there, its guards only open the gate to it
        if state.killed == state.guards and enemy.body ~= nil then
            local x, y = enemy.body:getWorldCenter()
            Sound.at("gate", x, y)
            Popups.add("The gate opens", x, y - PLAYER_HEIGHT, BOSS_COLOR)      -- Shows on every computer
        end
        return
    end
    if state.killed >= state.guards then
        state.cleared = true
        local x, y = 0, 0
        if enemy.body ~= nil then
            x, y = enemy.body:getWorldCenter()
        end
        local who = clearedBy(killer, x, y)
        if who ~= nil then
            Levels.gain(who, STRUCTURE_XP * (state.level or 1))
        end
        if uihandler ~= nil and who == Players.localPlayer then
            uihandler:toast(string.format("Cleared the %s, +%d XP", state.title or "structure", STRUCTURE_XP * (state.level or 1)), LEVEL_COLOR)
        end
    end
end


function Structures.guardsLeft(id)
    -- How many guards of a structure still live, 0 for one the map knows nothing about
    local state = map.structures[id]
    return state ~= nil and math.max(0, state.guards - state.killed) or 0
end


function Structures.lairStates()
    -- What a joined computer has to know about the boss lairs(gates, sealed glyphs): {id = {guards, killed, cleared}}
    local list = {}
    for id, state in pairs(map.structures) do
        local found = Structures.byId(id)
        if found ~= nil and found.def.boss ~= nil then
            list[id] = {state.guards, state.killed, state.cleared == true}
        end
    end
    return list
end


function Structures.applyLairStates(list)
    for id, entry in pairs(type(list) == "table" and list or {}) do
        local guards, killed = type(entry) == "table" and tonumber(entry[1]), type(entry) == "table" and tonumber(entry[2])
        if type(id) == "string" and guards and killed then
            local state = map.structures[id] or {}
            state.guards, state.killed, state.cleared = guards, killed, entry[3] == true
            map.structures[id] = state
        end
    end
end


function Structures.isCleared(id)
    -- True once a structure is cleared(a lair once its boss was beaten)
    local state = map.structures[id]
    return state ~= nil and state.cleared == true
end


function Structures.bossDefeated(id, killer, x, y)
    -- A lair's boss is dead: the lair is cleared and its glyph walls open, experience the first time
    -- for the player who beat it(x, y where it fell, for the nearest player when no player did)
    local state = map.structures[id]
    if state == nil then
        return
    end
    if not state.cleared then
        state.cleared = true
        local who = clearedBy(killer, x or 0, y or 0)
        if who ~= nil then
            Levels.gain(who, STRUCTURE_XP * (state.level or 1))
        end
        if uihandler ~= nil and who == Players.localPlayer then
            uihandler:toast(string.format("The %s is open, +%d XP", state.title or "lair", STRUCTURE_XP * (state.level or 1)), LEVEL_COLOR)
        end
    end
end


function Structures.spawnGuards()
    -- Guards queued while chunks were made(bodies cant be made inside a physics step), spawned at their spot
    -- Each has a level of its own around the structure's(see Levels.roll) and is saved like any enemy, never despawned
    local queue = map.pendingGuards
    map.pendingGuards = {}
    for i, guard in ipairs(queue) do
        local class = ENTITY_REGISTRY[guard.entity]
        if class ~= nil then
            local x = (guard.tx + 0.5) * TILE_SIZE
            local y = (guard.ty + 1) * TILE_SIZE - PLAYER_HEIGHT / 2 - 2
            local enemy = class:new(x, y)
            Levels.place(enemy, guard.level, guard.least)
            enemy.structureId = guard.id
            map.enemies:addEnemy(enemy)
            enemy:update(0)     -- Its animation is set up before it is first drawn(enemies already updated this frame)
        end
    end
end

return Structures
