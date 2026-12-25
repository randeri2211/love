local Block = require "blocks.block"
local HPBar = require "components.hpBar"

local DirtBlock = Block:new()
DirtBlock.sound = "Dirt"
DirtBlock.soil = true       -- Crops grow on it(see blocks/cropBlock)
registerBlock("Dirt", DirtBlock)

function DirtBlock:new(x, y, width, height)
    -- The few layers under the grass, anything can dig it
    local block = Block:new(x, y, width, height)
    setmetatable(block, self)
    self.__index = self

    block.name = "Dirt"
    block.tile = "dirt"
    block.damageThreshold = 1
    block.hpBar = HPBar(12, 12, 0)

    return block
end

return DirtBlock
