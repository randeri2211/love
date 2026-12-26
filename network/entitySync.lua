local Net = require "network.net"
local WorldSync = require "network.worldSync"

-- Enemies and drops on every computer(see docs/multiplayer-network.md, step 5)
-- The host gives each enemy and drop a number(netId), and a few times a second tells each joined computer about the
-- ones near its player: where they are, how fast they go, and what an enemy looks like(Enemy:netState)
-- A joined computer keeps a copy of each: made the first time it is told about it, moved and animated from what the
-- host says(Enemy:applyNetState, Enemy:remoteUpdate), and gone when the host stops telling it(dead, picked up, or out
-- of sight). Copies never think, move on their own, deal damage, drop loot or get picked up: only the host does that
local EntitySync = {}

local nextId = 0            -- Host: the last number given
local sinceSnapshot = 0     -- Host: seconds since the last snapshot
local snapshots = 0         -- Host: snapshots sent, so a late one is ignored
local lastSnapshot = 0      -- Client: the newest snapshot number
local enemyCopies = {}      -- Client: netId -> enemy copy
local automatonCopies = {}     -- Client: netId -> bound automaton copy
local dropCopies = {}       -- Client: netId -> drop copy


local function numbered(thing)
    if thing.netId == nil then
        nextId = nextId + 1
        thing.netId = nextId
    end
    return thing.netId
end


local function near(x, y, px, py)
    local range = NET_VIEW_DISTANCE * TILE_SIZE
    return math.abs(x - px) <= range and math.abs(y - py) <= range
end


function EntitySync.snapshotFor(viewer)
    -- What a joined computer whose player is viewer is told: the living enemies and the drops near them
    local px, py = viewer.body:getWorldCenter()
    local enemies, automatons, drops = {}, {}, {}
    local function tell(list, creature)
        if not creature.dying and creature.body ~= nil and not creature.body:isDestroyed() then
            local x, y = creature.body:getPosition()
            if near(x, y, px, py) then
                local vx, vy = creature.body:getLinearVelocity()
                table.insert(list, {id = numbered(creature), name = creature.name, x = x, y = y, vx = vx, vy = vy,
                    state = creature:netState()})
            end
        end
    end
    for i, enemy in ipairs(map.enemies.enemies) do
        tell(enemies, enemy)
    end
    for i, automaton in ipairs(map.automatons.list) do
        tell(automatons, automaton)
    end
    for i, drop in ipairs(map.drops.list) do
        local x, y = drop.body:getPosition()
        if near(x, y, px, py) then
            local vx, vy = drop.body:getLinearVelocity()
            table.insert(drops, {id = numbered(drop), item = drop.item, count = drop.count, data = drop.data,
                x = x, y = y, vx = vx, vy = vy, magnet = drop.magnet})
        end
    end
    -- Arrows in flight near them, drawn here and flying on between snapshots(see Projectiles:update)
    local arrows = {}
    for i, arrow in ipairs(map.projectiles.list) do
        if near(arrow.x, arrow.y, px, py) then
            table.insert(arrows, {x = arrow.x, y = arrow.y, vx = arrow.vx, vy = arrow.vy, stuck = arrow.stuck})
        end
    end
    return {enemies = enemies, automatons = automatons, drops = drops, arrows = arrows}
end


function EntitySync.hostStep(dt)
    sinceSnapshot = sinceSnapshot + dt
    if sinceSnapshot < 1 / SNAPSHOT_RATE then
        return
    end
    sinceSnapshot = 0
    snapshots = snapshots + 1
    for peer, viewer in pairs(WorldSync.remotes()) do
        local snapshot = EntitySync.snapshotFor(viewer)
        snapshot.type, snapshot.n = "things", snapshots
        Net.send(peer, snapshot, true)
    end
end


local function numbers(entry)
    local x, y, vx, vy = tonumber(entry.x), tonumber(entry.y), tonumber(entry.vx), tonumber(entry.vy)
    if x and y and vx and vy then
        return x, y, vx, vy
    end
end


local function updateCreatures(list, copies, automatons)
    -- The enemies, or the bound automatons(kept in a list of their own, see entities/automatons)
    local seen = {}
    for i, entry in ipairs(list) do
        local x, y, vx, vy = numbers(entry)
        local class = type(entry.name) == "string" and ENTITY_REGISTRY[entry.name] or nil
        if type(entry.id) == "number" and x ~= nil and class ~= nil and (class.automaton == true) == automatons then
            seen[entry.id] = true
            local copy = copies[entry.id]
            if copy == nil then
                copy = class:new(x, y)
                copy.netId, copy.remote = entry.id, true
                -- Touching it here hurts no one: the host's enemy touching that player does(see Player:update)
                copy.contactDamage = 0
                if automatons then
                    map.automatons:add(copy)
                else
                    map.enemies:addEnemy(copy)
                end
                copies[entry.id] = copy
            end
            copy.body:setPosition(x, y)
            copy.body:setLinearVelocity(vx, vy)
            if type(entry.state) == "table" then
                copy:applyNetState(entry.state)
            end
        end
    end
    for id, copy in pairs(copies) do
        if not seen[id] then
            copies[id] = nil
            map.enemies:removeEnemy(copy)
            copy:destroy()
        end
    end
end


local function updateDrops(list)
    local seen = {}
    for i, entry in ipairs(list) do
        local x, y, vx, vy = numbers(entry)
        if type(entry.id) == "number" and x ~= nil and type(entry.item) == "string" and ITEM_REGISTRY[entry.item] ~= nil
            and type(entry.count) == "number" then
            seen[entry.id] = true
            local copy = dropCopies[entry.id]
            if copy == nil then
                copy = map.drops:make({item = entry.item, count = entry.count, x = x, y = y, popped = false,
                    data = type(entry.data) == "table" and entry.data or nil})
                copy.netId = entry.id
                dropCopies[entry.id] = copy
            end
            copy.count = entry.count
            copy.body:setPosition(x, y)
            copy.body:setLinearVelocity(vx, vy)
            -- Flying to a player it passes through blocks, like the host's
            if (entry.magnet == true) ~= copy.magnet then
                copy.magnet = entry.magnet == true
                copy.fixture:setSensor(copy.magnet)
                copy.body:setGravityScale(copy.magnet and 0 or 1)
            end
        end
    end
    for id, copy in pairs(dropCopies) do
        if not seen[id] then
            dropCopies[id] = nil
            map.drops:removeDrop(copy)
        end
    end
end


function EntitySync.apply(message)
    -- Client: the enemies and drops near its player are what the host says
    if type(message.n) ~= "number" or message.n <= lastSnapshot or type(message.enemies) ~= "table"
        or type(message.drops) ~= "table" then
        return
    end
    lastSnapshot = message.n
    updateCreatures(message.enemies, enemyCopies, false)
    updateCreatures(type(message.automatons) == "table" and message.automatons or {}, automatonCopies, true)
    updateDrops(message.drops)
    local arrows = {}
    for i, entry in ipairs(type(message.arrows) == "table" and message.arrows or {}) do
        local x, y, vx, vy = numbers(entry)
        if x ~= nil then
            table.insert(arrows, {x = x, y = y, vx = vx, vy = vy, stuck = tonumber(entry.stuck), life = 6})
        end
    end
    map.projectiles.list = arrows
end

Net.on("things", function(message)
    if Net.role == "client" and game_state == IN_WORLD_STATE then
        EntitySync.apply(message)
    end
end)


function EntitySync.clientStep(dt)
    -- Client: the copies animate between snapshots
    for id, copy in pairs(enemyCopies) do
        copy:remoteUpdate(dt)
    end
    for id, copy in pairs(automatonCopies) do
        copy:remoteUpdate(dt)
    end
end


function EntitySync.copyOf(id)
    -- Client: the copy of the host's enemy with that number, nil when it isnt here
    return enemyCopies[id] or automatonCopies[id]
end


function EntitySync.copies()
    -- Client: how many copies it has, for tests
    local enemies, drops = 0, 0
    for id in pairs(enemyCopies) do
        enemies = enemies + 1
    end
    for id in pairs(dropCopies) do
        drops = drops + 1
    end
    return enemies, drops
end


-- A new world or connection starts over: the copies went with the old world
function EntitySync.reset()
    sinceSnapshot, snapshots, lastSnapshot, enemyCopies, automatonCopies, dropCopies = 0, 0, 0, {}, {}, {}
end
local function reset()
    EntitySync.reset()
end
Net.onStop(reset)
Net.on("welcome", reset)

return EntitySync
