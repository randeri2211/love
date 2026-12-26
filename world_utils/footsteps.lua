local Sound = require "world_utils.sound"
local Players = require "entities.players"

-- Footsteps: a step for every so far a creature walks on the ground, and a heavier one when it comes down from a height
-- Every computer hears them from where it shows everyone(Sound.near), nothing is sent for them
-- Who is heard says so on its class: footstep = {length = tiles between steps, volume, pitch}, none is silent
-- The ground is the step of the block under the feet, else its sound: step<Ground>1, 2, 3...(assets/sounds), one of them each time
local Footsteps = {}

local LEVEL = 0.3               -- How loud steps are next to the other sounds
local FALLBACK = "Stone"        -- Ground with no sound of its own
local FALL = 1.2                -- Tiles it comes down before the landing is heard
local REST = 0.15               -- Seconds without moving that end a walk, the next one starts with a short step
local JUMPED = 2                -- Tiles in one frame that are no walk(came back at a bed, was put somewhere)

local walks = setmetatable({}, {__mode = "k"})      -- who -> where its last step was, kept here so no save has it
local counts = {}                                   -- ground -> how many steps it has files for


local function variants(ground)
    if counts[ground] == nil then
        local count = 0
        while Sound.path("step" .. ground .. (count + 1)) ~= nil do
            count = count + 1
        end
        counts[ground] = count
    end
    return counts[ground]
end


function Footsteps.under(who)
    -- The block it stands on, nil in the air. Looks under both feet, over the edge of a block only one has ground
    local x, y = who.body:getWorldCenter()
    local feet = y + who.height / 2 + 4
    local side = (who.width or who.height / 2) * 0.35
    for i, dx in ipairs({0, -side, side}) do
        local block = map:blockAt(x + dx, feet)
        if block ~= nil and (block.platform or block.solid and block:contains(x + dx, feet)) then
            return block
        end
    end
    return nil
end


function Footsteps.ground(who, block)
    -- What a step on a block sounds like, in a bog it is always mud
    local x, y = who.body:getWorldCenter()
    local inside = map:blockAt(x, y + who.height / 2 - 2)
    if inside ~= nil and inside.mire ~= nil then
        return "Mud"
    end
    for i, ground in ipairs({block.step or false, block.sound or false}) do
        if ground and variants(ground) > 0 then
            return ground
        end
    end
    return FALLBACK
end


local function step(who, walk, block, volume, pitch)
    local ground = Footsteps.ground(who, block)
    -- Never the same one twice in a row
    local count = variants(ground)
    local pick = love.math.random(math.max(1, count))
    if pick == walk.last then
        pick = pick % count + 1
    end
    walk.last = pick
    local info = who.footstep
    local x, y = who.body:getWorldCenter()
    Sound.near("step" .. ground .. pick, x, y + who.height / 2,
        {volume = LEVEL * (info.volume or 1) * volume, pitch = (info.pitch or 1) * pitch})
end


function Footsteps.follow(who, dt)
    -- One creature this frame
    if who.footstep == nil or who:isDead() then
        walks[who] = nil
        return
    end
    local x, y = who.body:getWorldCenter()
    if Sound.heard(x, y) <= 0 then
        walks[who] = nil        -- Too far to be heard
        return
    end
    local walk = walks[who]
    if walk == nil or distance(x, y, walk.x, walk.y) > JUMPED * TILE_SIZE then
        walk = {x = x, y = y, from = x, top = y, still = REST}
        walks[who] = walk
    end
    walk.still = math.abs(x - walk.x) < 0.05 and walk.still + dt or 0
    walk.x, walk.y = x, y
    local block = Footsteps.under(who)
    if block == nil then
        walk.top = math.min(walk.top, y)
        walk.air = true
        return
    end
    if walk.air then
        if y - walk.top > FALL * TILE_SIZE then
            step(who, walk, block, 1.7, 0.85)
            walk.from = x
        end
        walk.air = false
    end
    walk.top = y
    -- From where the last step was, not everything it moved: a joined player's copy trembles a little in place
    if walk.still >= REST then
        walk.from, walk.short = x, true
    end
    local length = who.footstep.length * TILE_SIZE * (walk.short and 0.5 or 1)
    if math.abs(x - walk.from) >= length then
        step(who, walk, block, 1, 1)
        walk.from, walk.short = x, false
    end
end


function Footsteps.update(dt)
    -- Everyone in the world, every frame
    if SERVER or map == nil then
        return
    end
    for i, player in ipairs(Players.all) do
        Footsteps.follow(player, dt)
    end
    for i, enemy in pairs(map.enemies.enemies) do
        Footsteps.follow(enemy, dt)
    end
    for i, automaton in ipairs(map.automatons.list) do
        Footsteps.follow(automaton, dt)
    end
end


return Footsteps
