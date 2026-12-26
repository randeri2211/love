local Flora = require "world_utils.flora"
local Biomes = require "world_utils.biomes"
local Bars = require "components.bars"
local Enemies = require "entities.enemies"
local Automatons = require "entities.automatons"
local Generator = require "world_utils.generator"
local Drops = require "world_utils.drops"
local Projectiles = require "world_utils.projectiles"
local Structures = require "world_utils.structures"
local Players = require "entities.players"
local Map = {}

-- How each loaded chunk is drawn(see Map:draw), by chunk table: {batch, loose, dirty}
-- batch is a SpriteBatch of the tilesheet with its plain tile blocks(see Block:addToBatch), made again only when a block
-- in the chunk changes(Map:set marks it dirty), loose the blocks that draw themselves every frame(machines, mana blocks)
local chunkDraws = setmetatable({}, {__mode = "k"})

local function newSeed(settings)
    -- A random world where wood grows around its start(column 0 of the land, see Map:mapToTile), the first thing a new player needs. Another seed is drawn
    -- until one fits, the land of a seed is never changed for it
    local seed
    for try = 1, 200 do
        seed = love.math.random(1, 1000000)
        local wood = settings ~= nil
        for away = -START_WOOD, START_WOOD, START_WOOD / 2 do
            wood = wood and Flora.growsWood((Biomes.surface(away, seed, settings)))
        end
        if wood or settings == nil then
            break
        end
    end
    return seed
end


function Map:new(height, seed, settings)
    -- Infinite sideways map, a chunk is generated from the seed the first time it is visited,
    -- after that the whole chunk is saved and loaded as it is(generator changes only affect unvisited places)
    -- settings are the world generation choices, saved with the seed({biomeWidth, dayLength, friendlyFire})
    map = {}
    setmetatable(map,self)
    self.__index = self
    map.height = height
    map.settings = settings
    map.time = 0        -- Seconds of game time, the time of day comes from it(see world_utils/worldClock)
    map.lightVersion = 0    -- Goes up with every block change, the light reads the map again(see world_utils/lighting)
    if settings ~= nil then
        map.time = DAY_START * (settings.dayLength or DAY_LENGTH)
    end
    map.center = {x = math.floor(MAP_X * SPAWN_X + 0.5),
                    y = math.floor(map.height * SPAWN_Y + 0.5)}
    map.seed = seed or newSeed(settings)
    map:emptyMap()
    return map
end


-- Map Functions
function Map:emptyMap()
    -- Forgets every chunk, the map starts over from its seed
    self.enemies = Enemies:new()
    self.automatons = Automatons.new()        -- Bound automatons(see entities/automatons)
    self.watchers = {}          -- Told about every block placed or removed: watchers[owner] = fn(x, y)(see AutomatonCore:plan)
    self.hurt = {}              -- Damaged blocks and the seconds since each was hit(see healBlocks)
    self.lifts = {}             -- Loaded lifts, their columns are drawn(see drawGlow)
    if self.drops ~= nil then
        self.drops:clear()
    end
    self.drops = Drops:new()    -- Items lying in the world(see world_utils/drops)
    self.projectiles = Projectiles:new()    -- Arrows in flight or stuck in blocks(see world_utils/projectiles)
    self.structures = {}        -- What is remembered about structures by id: guards, how many died, cleared(see world_utils/structures)
    self.pendingGuards = {}     -- Guards of chunks just made, spawned on the next update
    self.chunks = {}    -- Chunks with real blocks, chunks["cx,cy"][cell index] = block
    self.saved = {}     -- Visited chunks from a save, kept as data until they are needed again
    -- Hitboxes: one static body per chunk holds the fixtures of its blocks that touch air
    -- Clearing the map(loading a save) removes the old hitboxes from the physics world too
    for key, body in pairs(self.chunkBodies or {}) do
        if not body:isDestroyed() then
            body:destroy()
        end
    end
    self.chunkBodies = {}
    -- Map areas that have hitboxes by owner, {x1, y1, x2, y2}: every player and enemies that are awake(see updateHitboxes)
    self.hitboxWindows = {}
    self.pendingHitboxes = {}   -- Cells changed during a physics callback, refreshed on the next update
    -- Mana network nodes that exist as blocks(batteries, conduits), their chunks never unload so a network works
    -- wherever it reaches(see world_utils/manaNetwork), nodesVersion goes up with every node added or removed
    -- (the version only ever goes up, a loaded world can have as many nodes as before but they are new blocks)
    self.manaNodes = {}
    self.nodesVersion = (self.nodesVersion or 0) + 1
    self.tickers = {}       -- Loaded blocks with an update, run every frame(see world_utils/simulation)
    self.simChunks = {}     -- Chunks simulated wherever the player is, by key: "free" or "anchor"(see world_utils/simulation)
end


local function chunkOf(x, y)
    -- Chunk key, chunk position and the cell index inside the chunk for map coordinates
    local cx = math.floor((x - 1) / CHUNK_SIZE)
    local cy = math.floor((y - 1) / CHUNK_SIZE)
    local index = (x - 1 - cx * CHUNK_SIZE) * CHUNK_SIZE + (y - 1 - cy * CHUNK_SIZE) + 1
    return cx .. "," .. cy, cx, cy, index
end


local function cellOf(cx, cy, index)
    -- Map coordinates of a cell index inside a chunk(the inverse of chunkOf)
    local lx = math.floor((index - 1) / CHUNK_SIZE)
    local ly = (index - 1) % CHUNK_SIZE
    return cx * CHUNK_SIZE + lx + 1, cy * CHUNK_SIZE + ly + 1
end


function Map:mapToTile(x, y)
    -- Map coordinates to tile column and row(the inverse of loveToMap for a block at tx, ty times TILE_SIZE)
    return x - self.center.x - 1, self.center.y + 1 - y
end


function Map:surfaceY(tx)
    -- Love y of the top of the ground in a tile column, used for spawning on the surface
    return Generator.surfaceRow(tx, self.seed, self.settings) * TILE_SIZE
end


function Map.blockFromData(data)
    -- Rebuilds a saved block through the block registry, nil if that block type doesnt exist anymore
    local blockClass = BLOCK_REGISTRY[data.name]
    if blockClass == nil then
        return nil
    end
    local block = blockClass:new(data.x, data.y, data.width, data.height)
    block:load(data)
    return block
end


function Map:newBlock(name, x, y)
    -- Fresh block of a type filling the map cell x, y, nil if the type doesnt exist
    local blockClass = BLOCK_REGISTRY[name]
    if blockClass == nil then
        return nil
    end
    local tx, ty = self:mapToTile(x, y)
    return blockClass:new(tx * TILE_SIZE, ty * TILE_SIZE, TILE_SIZE, TILE_SIZE)
end


function Map:generateChunk(cx, cy)
    -- Fills a chunk the first time it is visited
    local chunk = {}
    for index = 1, CHUNK_SIZE * CHUNK_SIZE do
        local x, y = cellOf(cx, cy, index)
        if y >= 1 and y <= self.height then
            local tx, ty = self:mapToTile(x, y)
            local name = Generator.tile(tx, ty, self.seed, self.center.y, self.settings)
            if name ~= nil then
                chunk[index] = self:newBlock(name, x, y)
            end
        end
    end
    self:stampStructures(chunk, cx, cy)
    return chunk
end


function Map:stampStructures(chunk, cx, cy)
    -- Writes in this chunk's part of every structure overlapping it(see world_utils/structures)
    -- Chests get their loot, glyph walls their rune, guard spots queue their guard
    local x1, y1 = cellOf(cx, cy, 1)
    local x2, y2 = cellOf(cx, cy, CHUNK_SIZE * CHUNK_SIZE)
    local tx1, ty2 = self:mapToTile(x1, y1)
    local tx2, ty1 = self:mapToTile(x2, y2)
    for i, found in ipairs(Structures.inArea(tx1, ty1, tx2, ty2)) do
        local state = Structures.state(found.id, found)
        for j, cell in ipairs(Structures.cells(found, tx1, ty1, tx2, ty2)) do
            local x, y = cell.tx + self.center.x + 1, self.center.y + 1 - cell.ty
            if y >= 1 and y <= self.height then
                local key, ccx, ccy, index = chunkOf(x, y)
                local entry = cell.entry
                local block = nil
                if type(entry) == "string" then
                    block = self:newBlock(entry, x, y)
                elseif type(entry) == "table" then
                    if entry.chest ~= nil then
                        block = self:newBlock(entry.chest, x, y)
                        Structures.fillChest(found, block, cell.tx * 1000 + cell.ty)
                    elseif entry.glyph then
                        block = self:newBlock("GlyphWall", x, y)
                        if found.def.glyph ~= nil then
                            block.rune = found.def.glyph        -- A lair's boss rune
                        else
                            -- A tower's teaches each reader one they dont know(see GlyphWall:runeFor)
                            block.towerId, block.towerCell, block.towerLevel = found.id, found.cell, state.level
                        end
                        if found.def.boss ~= nil then
                            block.lairId = found.id     -- Sealed until the lair's boss is beaten
                        end
                    elseif entry.door then
                        block = nil     -- The way in, a Lair Seal closes it during a boss fight
                    elseif entry.gate then
                        -- Closed until its guards are dead
                        if state.killed < state.guards then
                            block = self:newBlock("LairGate", x, y)
                            block.lairId = found.id
                        end
                    elseif entry.altar then
                        block = self:newBlock("SummoningAltar", x, y)
                        block.lairId, block.boss, block.summon = found.id, found.def.boss, found.def.summon
                    elseif entry.throne then
                        block = self:newBlock("Throne", x, y)
                        block.lairId, block.boss = found.id, found.def.boss
                    elseif entry.ore then
                        block = self:newBlock(found.def.ore(found.depth), x, y)
                    elseif entry.guard and not state.cleared then
                        table.insert(self.pendingGuards, {entity = type(entry.guard) == "string" and entry.guard
                            or Structures.guardFor(found, cell.tx * 1000 + cell.ty),
                            tx = cell.tx, ty = cell.ty, id = found.id, level = state.level, least = found.def.minLevel})
                    end
                end
                chunk[index] = block
            end
        end
    end
end


function Map:chunkFromData(cx, cy, data)
    -- Rebuilds a saved chunk: blocks from the palette, or from their full data when they had their own state
    local chunk = {}
    for index, id in ipairs(data.cells) do
        if id ~= 0 then
            local full = data.extra and data.extra[index]
            if full ~= nil then
                chunk[index] = Map.blockFromData(full)
            else
                local x, y = cellOf(cx, cy, index)
                chunk[index] = self:newBlock(data.palette[id], x, y)
            end
        end
    end
    return chunk
end


function Map:getChunk(key, cx, cy)
    -- Loaded chunk, a saved one rebuilt now, or a new one from the generator
    local chunk = self.chunks[key]
    if chunk == nil then
        if self.saved[key] ~= nil then
            chunk = self:chunkFromData(cx, cy, self.saved[key])
            self.saved[key] = nil
        else
            chunk = self:generateChunk(cx, cy)
        end
        self.chunks[key] = chunk
        for index, block in pairs(chunk) do
            self:trackNode(block, true)
            if block.hpBar.currentHP < block.hpBar.maxHP then
                self:blockHurt(block)       -- Saved damaged, it heals from here
            end
        end
    end
    return chunk
end


function Map:trackNode(block, added)
    -- Keeps manaNodes and tickers up to date as blocks come and go, other blocks are ignored
    if block == nil then
        return
    end
    if block.update ~= nil then
        self.tickers[block] = added or nil
    end
    if block.lift then
        self.lifts[block] = added or nil
    end
    if not block.manaNode or (self.manaNodes[block] ~= nil) == added then
        return
    end
    self.manaNodes[block] = added or nil
    self.nodesVersion = self.nodesVersion + 1
end


function Map.chunkKey(x, y)
    -- The key of the chunk a map cell is in and the chunk position
    local key, cx, cy = chunkOf(x, y)
    return key, cx, cy
end


function Map.chunkArea(cx, cy)
    -- Map cells of a chunk: x1, y1, x2, y2
    return cx * CHUNK_SIZE + 1, cy * CHUNK_SIZE + 1, (cx + 1) * CHUNK_SIZE, (cy + 1) * CHUNK_SIZE
end


local function holdsNode(chunk)
    for index, block in pairs(chunk) do
        if block.manaNode then
            return true
        end
    end
    return false
end


function Map:get(x, y)
    -- Block at map coordinates or nil, loads its chunk if needed
    if y < 1 or y > self.height then
        return nil
    end
    local key, cx, cy, index = chunkOf(x, y)
    return self:getChunk(key, cx, cy)[index]
end


function Map:peek(x, y)
    -- Block at map coordinates only if its chunk is loaded: the block or nil, and false for the second value when the
    -- chunk isnt loaded(the minimap looks without making chunks)
    if y < 1 or y > self.height then
        return nil, true
    end
    local key, cx, cy, index = chunkOf(x, y)
    local chunk = self.chunks[key]
    if chunk == nil then
        return nil, false
    end
    return chunk[index], true
end


function Map:isSolid(x, y)
    -- True when the map cell holds a solid block(not air, not a tree or plant)
    local block = self:get(x, y)
    return block ~= nil and block.solid
end


function Map:blockAt(x, y)
    -- Block in the tile a love point is in, nil for air
    -- Found from the tile corner the same way blocks are placed(loveToMap of a point inside a tile can land a row off)
    return self:get(loveToMap(math.floor(x / TILE_SIZE) * TILE_SIZE, math.floor(y / TILE_SIZE) * TILE_SIZE))
end


function Map:solidAt(x, y)
    -- Block whose box a love point is inside, nil for air(the top of a tile with a short block is air, trees are air too)
    local block = self:blockAt(x, y)
    if block ~= nil and block.solid and block:contains(x, y) then
        return block
    end
    return nil
end


local function rayBox(x1, y1, dx, dy, bx1, by1, bx2, by2)
    -- Where a segment enters a box(the slab test), as a fraction of the segment and the normal of the face it enters
    -- A segment starting inside the box enters at 0 with no face(0, 0), nil when it misses
    local enter, leave, nx, ny = 0, 1, 0, 0
    if dx == 0 then
        if x1 < bx1 or x1 > bx2 then
            return nil
        end
    else
        local t1, t2, n = (bx1 - x1) / dx, (bx2 - x1) / dx, -1
        if t1 > t2 then
            t1, t2, n = t2, t1, 1
        end
        if t1 > enter then
            enter, nx, ny = t1, n, 0
        end
        leave = math.min(leave, t2)
    end
    if dy == 0 then
        if y1 < by1 or y1 > by2 then
            return nil
        end
    else
        local t1, t2, n = (by1 - y1) / dy, (by2 - y1) / dy, -1
        if t1 > t2 then
            t1, t2, n = t2, t1, 1
        end
        if t1 > enter then
            enter, nx, ny = t1, 0, n
        end
        leave = math.min(leave, t2)
    end
    if enter > leave then
        return nil
    end
    return enter, nx, ny
end


function Map:castRay(x1, y1, x2, y2, skip, decor)
    -- First block on the segment from x1, y1 to x2, y2(love coordinates), walking the tiles it crosses one by one
    -- Sees every block, buried ones have no hitbox so physics raycasts miss them
    -- Each tile block is checked against its real box, so a ray can pass over a block shorter than a tile
    -- skip(block) returning true lets the ray pass a block(blocks a laser already pierced)
    -- decor makes it stop at decorations too, what a digging laser does(see Form:reaches)
    -- Returns {block, x, y, nx, ny, fraction} with the face normal it entered through, or nil
    local dx, dy = x2 - x1, y2 - y1
    local tx, ty = math.floor(x1 / TILE_SIZE), math.floor(y1 / TILE_SIZE)
    local function hitIn(cx, cy)
        local block = self:blockAt(cx * TILE_SIZE, cy * TILE_SIZE)
        if block == nil or not (block.solid or decor and block.decor) or (skip and skip(block)) then
            return nil
        end
        local fraction, nx, ny = rayBox(x1, y1, dx, dy, block.x, block.y, block.x + block.width, block.y + block.height)
        if fraction == nil then
            return nil
        end
        if nx == 0 and ny == 0 then
            -- Started inside the block, it faces back along the ray
            if math.abs(dx) >= math.abs(dy) then
                nx = dx > 0 and -1 or 1
            else
                ny = dy > 0 and -1 or 1
            end
        end
        return {block = block, x = x1 + dx * fraction, y = y1 + dy * fraction, nx = nx, ny = ny, fraction = fraction}
    end

    -- The tile the ray starts in first
    local hit = hitIn(tx, ty)
    if hit ~= nil then
        return hit
    end

    -- Fraction of the segment to the next tile edge on each axis, and per whole tile
    local stepX, stepY = dx > 0 and 1 or -1, dy > 0 and 1 or -1
    local nextX, nextY, perX, perY = math.huge, math.huge, math.huge, math.huge
    if dx ~= 0 then
        nextX = ((dx > 0 and (tx + 1) * TILE_SIZE or tx * TILE_SIZE) - x1) / dx
        perX = TILE_SIZE / math.abs(dx)
    end
    if dy ~= 0 then
        nextY = ((dy > 0 and (ty + 1) * TILE_SIZE or ty * TILE_SIZE) - y1) / dy
        perY = TILE_SIZE / math.abs(dy)
    end

    while true do
        -- Step into whichever neighbor tile the ray reaches first
        local fraction
        if nextX < nextY then
            fraction = nextX
            tx = tx + stepX
            nextX = nextX + perX
        else
            fraction = nextY
            ty = ty + stepY
            nextY = nextY + perY
        end
        if fraction > 1 then
            return nil
        end
        hit = hitIn(tx, ty)
        if hit ~= nil then
            return hit
        end
    end
end


-- Told about every block placed, removed or damaged: fn(map, x, y), the host sends them on(see network/blockSync)
Map.onChange = nil


function Map:blockChanged(x, y)
    -- A block at x, y changed without being replaced(damaged), see Map.onChange
    if Map.onChange ~= nil then
        Map.onChange(self, x, y)
    end
end


function Map:blockHurt(block)
    -- The block was damaged, its wait before healing starts over(a joined computer hears it from the host)
    if block.heals and not self.remote then
        self.hurt[block] = 0
    end
end


function Map:healBlocks(dt)
    -- Blocks left alone for BLOCK_HEAL_DELAY seconds get their health back, their cracks close one by one
    for block, since in pairs(self.hurt) do
        since = since + dt
        self.hurt[block] = since
        if self:peek(block.mx, block.my) ~= block then
            self.hurt[block] = nil      -- Broken, replaced or unloaded
        elseif since >= BLOCK_HEAL_DELAY then
            local bar, cracks = block.hpBar, block:cracks()
            Bars.heal(bar, bar.maxHP * dt / BLOCK_HEAL_TIME)
            if bar.currentHP >= bar.maxHP then
                self.hurt[block] = nil
            end
            -- The other computers only need to know when it looks different or is whole again
            if block:cracks() ~= cracks or self.hurt[block] == nil then
                self:blockChanged(block.mx, block.my)
                self:redraw(block.mx, block.my)
            end
        end
    end
end


function Map:redraw(x, y)
    -- The look of the block at x, y changed(its cracks), its chunk is put together again the next time it is drawn
    local key = chunkOf(x, y)
    local draw = self.chunks[key] and chunkDraws[self.chunks[key]]
    if draw ~= nil then
        draw.dirty = true
    end
end


function Map.blockEntry(block)
    -- A block as plain data, the way a save keeps it: nil for air, the name alone for a fresh block of its type,
    -- and its full data when it differs(see encodeChunk)
    if block == nil then
        return nil
    end
    local entry = {name = block.name}
    if block:hasOwnState() then
        entry.data = block.saveData ~= nil and block:saveData() or plainCopy(block)
    end
    return entry
end


function Map:blockOfEntry(entry, x, y)
    -- The block a blockEntry describes, at map cell x, y, nil for air or a block type this game doesnt have
    if type(entry) ~= "table" or type(entry.name) ~= "string" then
        return nil
    end
    if type(entry.data) == "table" then
        return Map.blockFromData(entry.data)
    end
    return self:newBlock(entry.name, x, y)
end


function Map:set(x, y, block)
    -- Places a block or removes it(nil), the chunk is saved as it is so nothing else needs to remember it
    if y < 1 or y > self.height then
        return
    end
    self:blockChanged(x, y)
    local key, cx, cy, index = chunkOf(x, y)
    local chunk = self:getChunk(key, cx, cy)
    if chunk[index] ~= nil and chunk[index] ~= block then
        chunk[index]:destroyHitbox()
        self:trackNode(chunk[index], false)
    end
    chunk[index] = block
    self:trackNode(block, true)
    if chunkDraws[chunk] ~= nil then
        chunkDraws[chunk].dirty = true      -- Its sprite batch is made again the next time it is drawn
    end
    self.lightVersion = self.lightVersion + 1

    -- The block and its neighbors may have started or stopped touching air
    self:refreshHitbox(x, y)
    self:refreshHitbox(x - 1, y)
    self:refreshHitbox(x + 1, y)
    self:refreshHitbox(x, y - 1)
    self:refreshHitbox(x, y + 1)
    for owner, watcher in pairs(self.watchers) do
        watcher(x, y)
    end
end


-- Hitboxes
function Map:chunkBody(x, y)
    -- Static body of the chunk a map cell is in, made when its first block gets a hitbox
    local key = chunkOf(x, y)
    local body = self.chunkBodies[key]
    if body == nil then
        body = love.physics.newBody(p_world, 0, 0, "static")
        self.chunkBodies[key] = body
    end
    return body
end


function Map:inHitboxWindow(x, y)
    -- True when a cell is inside any area with hitboxes
    for owner, w in pairs(self.hitboxWindows) do
        if x >= w[1] and x <= w[3] and y >= w[2] and y <= w[4] then
            return true
        end
    end
    return false
end


local function dropHitboxes(map, w)
    -- Cells of an area that are no longer in any area lose their hitbox
    for x = w[1], w[3] do
        for y = w[2], w[4] do
            if not map:inHitboxWindow(x, y) then
                local block = map:get(x, y)
                if block ~= nil then
                    block:destroyHitbox()
                end
            end
        end
    end
end


function Map:refreshHitbox(x, y)
    -- Gives a block a hitbox when it is near the player and touches air(or the top or bottom of the map),
    -- blocks inside the ground cant be touched so they go without
    if not self:inHitboxWindow(x, y) then
        return
    end
    -- Fixtures cant be made while the physics world is in a callback(a spell breaking a block on contact)
    if p_world:isLocked() then
        table.insert(self.pendingHitboxes, {x, y})
        return
    end
    local block = self:get(x, y)
    if block == nil then
        return
    end
    -- Trees and plants never get hitboxes, and a block next to one touches air
    -- A platform is open too, but its top holds bodies up
    if block.platform then
        block:generateHitbox(self:chunkBody(x, y))
        return
    elseif not block.solid then
        block:destroyHitbox()
        return
    end
    local exposed = y <= 1 or y >= self.height
        or not self:isSolid(x - 1, y) or not self:isSolid(x + 1, y)
        or not self:isSolid(x, y - 1) or not self:isSolid(x, y + 1)
    if exposed then
        block:generateHitbox(self:chunkBody(x, y))
    else
        block:destroyHitbox()
    end
end


function Map:updateHitboxes(x1, y1, x2, y2, owner)
    -- Moves an area with hitboxes, only the cells that left or joined it change
    -- owner is who the area is for: each player(see manageHitbox), awake enemies(see Enemy:keepLoaded),
    -- simulated chunks(see world_utils/simulation)
    -- (placing and breaking blocks inside it is handled by set)
    y1, y2 = math.max(y1, 1), math.min(y2, self.height)
    local pending = self.pendingHitboxes
    self.pendingHitboxes = {}
    for i, cell in ipairs(pending) do
        self:refreshHitbox(cell[1], cell[2])
    end

    local old = self.hitboxWindows[owner]
    if old ~= nil and old[1] == x1 and old[2] == y1 and old[3] == x2 and old[4] == y2 then
        return
    end
    self.hitboxWindows[owner] = {x1, y1, x2, y2}

    if old ~= nil then
        dropHitboxes(self, old)
    end
    for x = x1, x2 do
        for y = y1, y2 do
            if old == nil or x < old[1] or x > old[3] or y < old[2] or y > old[4] then
                self:refreshHitbox(x, y)
            end
        end
    end
end


function Map:insert(block)
    -- Convert to map coordinates
    local x, y = loveToMap(block.x, block.y)
    self:set(x, y, block)
end


-- Saving
local function encodeChunk(chunk)
    -- Compact chunk data: a palette of block names and one palette number per cell(0 is air),
    -- blocks that differ from a fresh block of their type(like damaged ones) keep their full data
    local palette, lookup, cells, extra = {}, {}, {}, {}
    for index = 1, CHUNK_SIZE * CHUNK_SIZE do
        local block = chunk[index]
        if block == nil or (block.isTemporary ~= nil and block:isTemporary()) then
            -- Temporary blocks(a timed mana block) arent saved, they are air in the save
            cells[index] = 0
        else
            local id = lookup[block.name]
            if id == nil then
                table.insert(palette, block.name)
                id = #palette
                lookup[block.name] = id
            end
            cells[index] = id
            if block:hasOwnState() then
                -- Blocks that keep links to other things(a mana block and its spell) say what to save themselves
                extra[index] = block.saveData ~= nil and block:saveData() or plainCopy(block)
            end
        end
    end
    return {palette = palette, cells = cells, extra = extra}
end


function Map:releaseHitboxes(owner)
    -- Removes an area with hitboxes, its cells keep theirs only if another area covers them
    local old = self.hitboxWindows[owner]
    if old ~= nil then
        self.hitboxWindows[owner] = nil
        dropHitboxes(self, old)
    end
end


function Map.playerChunks()
    -- The chunk every player stands in, {cx, cy} each
    local list = {}
    for i, each in ipairs(Players.all) do
        local _, cx, cy = chunkOf(loveToMap(each.body:getWorldCenter()))
        table.insert(list, {cx, cy})
    end
    return list
end


function Map.nearAnyChunk(cx, cy, chunks)
    -- True when chunk cx, cy is at most CHUNK_UNLOAD_DISTANCE chunks from any of chunks({cx, cy} each)
    for i, c in ipairs(chunks) do
        if math.max(math.abs(cx - c[1]), math.abs(cy - c[2])) <= CHUNK_UNLOAD_DISTANCE then
            return true
        end
    end
    return false
end


function Map:unloadFarChunks(centers)
    -- Turns chunks far from every chunk of centers({cx, cy} each, see playerChunks) back into compact data and
    -- frees their blocks, they are rebuilt exactly as they were when a player comes back
    -- Chunks under an awake enemy area stay, so a launched enemy doesnt lose the ground under it
    local kept = {}
    for owner, w in pairs(self.hitboxWindows) do
        local _, cx1, cy1 = chunkOf(w[1], w[2])
        local _, cx2, cy2 = chunkOf(w[3], w[4])
        for cx = cx1, cx2 do
            for cy = cy1, cy2 do
                kept[cx .. "," .. cy] = true
            end
        end
    end
    for key, chunk in pairs(self.chunks) do
        local cx, cy = key:match("^(-?%d+),(-?%d+)$")
        cx, cy = tonumber(cx), tonumber(cy)
        -- Chunks with a mana network node and simulated chunks stay, the network works wherever it reaches
        if not kept[key] and not Map.nearAnyChunk(cx, cy, centers)
                and not holdsNode(chunk) and self.simChunks[key] == nil then
            -- Hitboxes go first, nothing far away should stay in the physics world
            for index, block in pairs(chunk) do
                block:destroyHitbox()
                self:trackNode(block, false)
            end
            if self.chunkBodies[key] ~= nil then
                self.chunkBodies[key]:destroy()
                self.chunkBodies[key] = nil
            end
            if chunkDraws[chunk] ~= nil then
                chunkDraws[chunk].batch:release()
                chunkDraws[chunk] = nil
            end
            self.saved[key] = encodeChunk(chunk)
            self.chunks[key] = nil      -- Clearing a field while looping over the table is fine in Lua
        end
    end
end


function Map:update(dt)
    -- A joined computer's map(remote) is a copy of the host's: the host spawns the guards and sends them
    if #self.pendingGuards > 0 then
        if self.remote then
            self.pendingGuards = {}
        else
            Structures.spawnGuards()
        end
    end
    if not self.remote then
        self:healBlocks(dt)
    end
    self.drops:update(dt)
    self.projectiles:update(dt)
    -- Unloads faraway chunks every few seconds instead of every frame
    self.unloadTimer = (self.unloadTimer or 0) + dt
    if self.unloadTimer >= CHUNK_UNLOAD_INTERVAL then
        self.unloadTimer = 0
        self:unloadFarChunks(Map.playerChunks())
    end
end


function Map:toData()
    -- Every visited chunk, the ones not loaded this session are kept as they were saved
    local chunks = {}
    for key, data in pairs(self.saved) do
        chunks[key] = data
    end
    for key, chunk in pairs(self.chunks) do
        chunks[key] = encodeChunk(chunk)
    end
    -- The chunks holding network nodes, loaded with the world so the network works from the start
    local nodeChunks = {}
    for block in pairs(self.manaNodes) do
        nodeChunks[chunkOf(block.mx, block.my)] = true
    end
    return {seed = self.seed, settings = self.settings, time = self.time, drops = self.drops:toData(), chunks = chunks,
        structures = self.structures, nodeChunks = nodeChunks}
end


function Map:loadData(data)
    -- Saved chunks stay data until they are visited
    self:emptyMap()
    self.seed = data.seed
    self.settings = data.settings
    self.time = data.time
    self.saved = data.chunks or {}
    self.drops:loadData(data.drops)
    self.structures = type(data.structures) == "table" and data.structures or {}
    for key in pairs(type(data.nodeChunks) == "table" and data.nodeChunks or {}) do
        local cx, cy = key:match("^(-?%d+),(-?%d+)$")
        self:getChunk(key, tonumber(cx), tonumber(cy))
    end
end


local function chunkDraw(chunk)
    -- The chunk's sprite batch and loose blocks, made again when it changed
    local draw = chunkDraws[chunk]
    if draw == nil then
        draw = {batch = love.graphics.newSpriteBatch(TILESHEET, CHUNK_SIZE * CHUNK_SIZE * 2, "static"), loose = {}, cracked = {}, dirty = true}
        chunkDraws[chunk] = draw
    end
    if draw.dirty then
        draw.batch:clear()
        draw.loose = {}
        draw.cracked = {}       -- Its damaged blocks(see drawCracks)
        for index, block in pairs(chunk) do
            if not block:addToBatch(draw.batch) then
                table.insert(draw.loose, block)
            end
            if block:cracks() > 0 then
                table.insert(draw.cracked, block)
            end
        end
        draw.dirty = false
    end
    return draw
end


local bodyMask = nil


local function drawnPixels()
    -- A shader for stencils: only the drawn pixels of a picture, not the empty ones around it
    bodyMask = bodyMask or love.graphics.newShader([[
        vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen) {
            if (Texel(tex, uv).a < 0.5) { discard; }
            return vec4(1.0);
        }
    ]])
    return bodyMask
end


function Map:drawCracks(blocks)
    -- Cracks over damaged blocks, more the less health they have(see Block:cracks), only on the pixels a block draws
    if #blocks == 0 then
        return
    end
    love.graphics.push("all")
    love.graphics.stencil(function()
        for i, block in ipairs(blocks) do
            love.graphics.setShader(drawnPixels())
            block:draw()
        end
    end, "replace", 1)
    love.graphics.setShader()
    love.graphics.setStencilTest("equal", 1)
    love.graphics.setColor(1, 1, 1, 1)
    for i, block in ipairs(blocks) do
        local quad = BLOCK_TILES["crack" .. block:cracks()]
        if quad ~= nil then
            local _, _, qw = quad:getViewport()
            local scale = TILE_SIZE / qw
            local flip = block:variant(2, 9) == 1 and 1 or -1      -- Neighbors dont crack the same way
            -- A block bigger than a tile cracks on each tile of it
            for x = block.x, block.x + block.width - 1, TILE_SIZE do
                for y = block.y, block.y + block.height - 1, TILE_SIZE do
                    love.graphics.draw(TILESHEET, quad, x + TILE_SIZE / 2, y, 0, scale * flip, scale, qw / 2, 0)
                end
            end
        end
    end
    love.graphics.pop()
end


function Map:draw()
    -- The chunks the camera sees: each one's sprite batch in one draw, then its blocks that draw themselves(only the ones
    -- on the screen), the blocks that also shine after the light are kept for drawGlow
    local camX, camY = game_cam:position()
    local w, h = love.graphics.getDimensions()
    local left, right = camX - w / 2 - TILE_SIZE, camX + w / 2 + TILE_SIZE
    -- A tall block draws from its bottom tile, so blocks a bit under the screen count too
    local top, bottom = camY - h / 2 - TILE_SIZE, camY + h / 2 + TILE_SIZE * 2
    local x1, y1 = loveToMap(left, bottom)      -- Map y goes up, the bottom of the screen is the lowest row
    local x2, y2 = loveToMap(right, top)
    local _, cx1, cy1 = chunkOf(x1, math.max(1, y1))
    local _, cx2, cy2 = chunkOf(x2, math.min(self.height, y2))
    self.glowing = {}       -- Blocks with a part drawn after the light(see drawGlow)
    self.front = {}         -- And with a part over the creatures(see drawFront)
    local cracked = {}
    for cx = cx1, cx2 do
        for cy = cy1, cy2 do
            local draw = chunkDraw(self:getChunk(cx .. "," .. cy, cx, cy))
            love.graphics.draw(draw.batch)
            for i, block in ipairs(draw.cracked) do
                table.insert(cracked, block)
            end
            for i, block in ipairs(draw.loose) do
                if block.x < right and block.x + block.width * 2 > left and block.y < bottom and block.y + block.height * 2 > top then
                    block:draw()
                    if block.drawGlow ~= nil then
                        table.insert(self.glowing, block)
                    end
                    if block.drawFront ~= nil then
                        table.insert(self.front, block)
                    end
                end
            end
        end
    end

    self:drawCracks(cracked)

    self.drops:draw()
    self.automatons:draw()
    map.enemies:draw()
    self.projectiles:draw()
end


function Map:drawFront()
    -- The parts of blocks that go over creatures and players(bog), under the light
    for i, block in ipairs(self.front or {}) do
        block:drawFront()
    end
end


local function inFront(block)
    -- The players and enemies standing in front of a background block, by what draws them
    local x, y, w, h = block.x, block.y, block.width, block.height
    if block.box ~= nil then
        x, y, w, h = block:box()
    end
    local found = {}
    local function look(creature, draw)
        local cx, cy = creature.body:getWorldCenter()
        local reachX, reachY = (creature.width or TILE_SIZE) + TILE_SIZE, (creature.height or TILE_SIZE) + TILE_SIZE
        if cx > x - reachX and cx < x + w + reachX and cy > y - reachY and cy < y + h + reachY then
            table.insert(found, draw)
        end
    end
    for i, player in ipairs(require("entities.players").alive()) do
        look(player, function() player.anim.actor:Draw() end)
    end
    for i, enemy in ipairs(map.enemies.enemies) do
        if not enemy.body:isDestroyed() then
            look(enemy, function() enemy:draw() end)
        end
    end
    for i, automaton in ipairs(map.automatons.list) do
        look(automaton, function() automaton:draw() end)
    end
    return found
end


function Map:drawGlow()
    -- The parts of blocks that shine through the dark(the mana in a battery), drawn over the world light
    for i, block in ipairs(self.glowing or {}) do
        local bodies = block.background and inFront(block) or {}
        if #bodies > 0 then
            -- The light is over the bodies already, so whoever stands in front is cut out of the glow
            love.graphics.push("all")
            love.graphics.stencil(function()
                love.graphics.setShader(drawnPixels())
                for j, draw in ipairs(bodies) do
                    draw()
                end
            end, "replace", 1)
            love.graphics.setShader()
            love.graphics.setStencilTest("equal", 0)
            block:drawGlow()
            love.graphics.setStencilTest()
            love.graphics.pop()
        else
            block:drawGlow()
        end
    end
    -- The columns of lifts, from map.lifts as the lift itself can be far under the screen
    local camX, camY = game_cam:position()
    local w, h = love.graphics.getDimensions()
    for lift in pairs(self.lifts) do
        if math.abs(lift.x - camX) < w / 2 + TILE_SIZE and lift.y > camY - h / 2 and lift.y < camY + h / 2 + LIFT_HEIGHT * TILE_SIZE then
            lift:drawBeam()
        end
    end
end

return Map
