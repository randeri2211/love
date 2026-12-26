local Block = require "blocks.block"
local HPBar = require "components.hpBar"

-- The soft ground of the marsh(see biomes/marsh): mud, and mud with moss on top that drops plain mud
local MUDS = {
    {name = "Mud", tile = "mud"},
    {name = "MossyMud", tile = "mossyMud", drop = "Mud"},
}

for i, mud in ipairs(MUDS) do
    local class = Block:new()
    class.drop = mud.drop
    class.sound = "Dirt"
    class.step = "Mud"
    class.soil = true

    function class:new(x, y, width, height)
        local block = Block:new(x, y, width, height)
        setmetatable(block, self)
        self.__index = self

        block.name = mud.name
        block.tile = mud.tile
        block.damageThreshold = 1
        block.hpBar = HPBar(10, 10, 0)

        return block
    end

    registerBlock(mud.name, class)
end
