local Block = require "blocks.block"
local HPBar = require "components.hpBar"
local Items = require "items.items"

-- A platform: bodies stand on it and pass up through it, a player drops through it holding AIM_DOWN_KEY
-- Light and spells go through, so it isnt solid, but it has a thin hitbox at its top(see Map:refreshHitbox) that
-- lets bodies through unless holds says otherwise(see preSolve and groundRay in system_utils)
-- Another block can be placed against one, so they go across a room without anything under them(see Building.target)
local PlatformBlock = Block:new()
PlatformBlock.sound = "Wood"
Block.asBackground(PlatformBlock)
PlatformBlock.platform = true
PlatformBlock.THICK = TILE_SIZE * 0.2       -- Of its hitbox
local LANDING = TILE_SIZE * 0.25            -- How far under its top the feet can be and still land on it


function PlatformBlock:new(x, y, width, height)
    local block = Block:new(x, y, width, height)
    setmetatable(block, self)
    self.__index = self
    if x == nil then
        return block
    end

    block.name = "Platform"
    block.tile = "platform"
    block.hpBar = HPBar(5, 5, 0)

    return block
end


function PlatformBlock:tooltip()
    return Items.displayName(self.name) .. "\n" .. Block.pickUpHint()
end


function PlatformBlock:generateHitbox(body)
    if self.fixture == nil then
        self.shape = love.physics.newRectangleShape(self.x + self.width / 2, self.y + self.THICK / 2, self.width, self.THICK)
        self.fixture = love.physics.newFixture(body, self.shape, 1)
        self.fixture:setCategory(BLOCKS_CATEGORY)
        self.fixture:setGroupIndex(-BLOCKS_CATEGORY)
        self.fixture:setMask(SPELLS_CATEGORY)
        self.fixture:setUserData(self)
    end
end


function PlatformBlock:holds(who, fixture)
    -- Whether it holds up a body now: one coming down on it or standing on it, not one on its way up or down through it
    -- who is the creature the body belongs to(nil for a dropped item, fixture is then its shape)
    local body = who ~= nil and who.body or fixture:getBody()
    local _, vy = body:getLinearVelocity()
    if vy < -10 then
        return false
    end
    local bottom
    if who ~= nil and who.height ~= nil then
        local _, y = body:getWorldCenter()
        bottom = y + who.height / 2
    else
        local _, _, _, y2 = fixture:getBoundingBox()
        bottom = y2
    end
    if bottom > self.y + LANDING then
        return false
    end
    if who ~= nil then
        if who.landRow ~= nil then
            return math.floor(self.y / TILE_SIZE) == who.landRow      -- An automaton on a planned jump(see entities/automaton)
        elseif who.command ~= nil and who.command.aimDown then
            return false
        end
        -- An enemy comes down to whoever it is after, or a platform would be a safe place from everything above it
        local foe = who.foePlayer
        if foe ~= nil and foe.body ~= nil and not foe.body:isDestroyed() and foe.body:getY() > self.y + TILE_SIZE then
            return false
        end
    end
    return true
end


PlatformBlock.recipes = {{tier = 1, category = "Building", count = 2, inputs = {{group = "Wood", count = 1}}}}
registerBlock("Platform", PlatformBlock)

return PlatformBlock
