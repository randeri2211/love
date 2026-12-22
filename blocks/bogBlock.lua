local Block = require "blocks.block"
local HPBar = require "components.hpBar"

-- Bog: pools of the marsh you sink into(see Generator.poolDepth). Walked through like a plant, everything in it is slowed
-- and jumps lower(mire, see Entity:updateMire). Spells pass through, a block placed in it fills it
-- It is drawn behind creatures and once more over them, so legs disappear in it
local BogBlock = Block:new()
BogBlock.solid = false
BogBlock.noItem = true
BogBlock.drop = false
BogBlock.replaceable = true         -- Makes way for a placed block(see world_utils/building)
BogBlock.catchesRain = true         -- Rain lands on it(see Lighting.skyFloor)
BogBlock.mire = {speed = BOG_SPEED, jump = BOG_JUMP}

local TILES = {Bog = "bog", DeepBog = "deepBog"}    -- The surface of a pool, and what is under it
local BUBBLE_TIME = 3               -- Seconds between the bubbles of a tile


function BogBlock:new(x, y, width, height)
    local block = Block:new(x, y, width, height)
    setmetatable(block, self)
    self.__index = self
    if x == nil then
        return block
    end

    block.name = self.bogName
    block.tile = TILES[self.bogName]
    block.hpBar = HPBar(1, 1, 0)
    block.damageThreshold = math.huge
    return block
end


function BogBlock:damage()
    -- Spells pass through it
end


function BogBlock:addToBatch()
    -- Drawn every frame, its front goes over the creatures in it
    return false
end


function BogBlock:drawFront()
    -- Over whoever stands in it(see Map:drawFront), with a bubble on the surface now and then
    local quad = BLOCK_TILES[self.tile]
    local _, _, qw, qh = quad:getViewport()
    love.graphics.setColor(1, 1, 1, BOG_COVER)
    love.graphics.draw(TILESHEET, quad, self.x, self.y, 0, self.width / qw, self.height / qh)
    if self.bogName == "Bog" and self:variant(3, 1) == 1 then
        local t = (love.timer.getTime() / BUBBLE_TIME + self:variant(100, 2) / 100) % 1
        if t < 0.3 then
            local size = 2 + math.floor(t * 10) * 2
            love.graphics.setColor(0.55, 0.62, 0.34, 0.9)
            love.graphics.rectangle("fill", self.x + self:variant(11, 3) * 2 + 4, self.y + 10 - size, size, size)
        end
    end
    love.graphics.setColor(1, 1, 1, 1)
end


for name in pairs(TILES) do
    local class = BogBlock:new()
    class.bogName = name
    registerBlock(name, class)
end

return BogBlock
