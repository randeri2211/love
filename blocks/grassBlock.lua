local Block = require "blocks.block"
local HPBar = require "components.hpBar"

local GrassBlock = Block:new()
GrassBlock.sound = "Dirt"
GrassBlock.step = "Grass"
GrassBlock.soil = true      -- Crops grow on it(see blocks/cropBlock)
registerBlock("Grass", GrassBlock)
GrassBlock.drop = "Dirt"    -- The grass doesnt come along

function GrassBlock:new(x, y, width, height)
    -- Top layer of the ground, anything can dig it
    local block = Block:new(x, y, width, height)
    setmetatable(block, self)
    self.__index = self

    block.name = "Grass"
    block.tile = "grass"
    block.damageThreshold = 1
    block.hpBar = HPBar(12, 12, 0)

    return block
end

return GrassBlock
