-- A mod's block(see docs/modding.md): Moss Stone, stone grown over with moss, a little of it near the surface of the
-- plains. Its tile is art/tiles/mossStone.png in this mod, its item comes by itself(every block is one)
local Block = require "blocks.block"
local HPBar = require "components.hpBar"

local MossStone = Block:new()
-- Where the world makes it: like an ore, in the Plains stone from 4 tiles down where its noise is above 0.82
-- (see placeInBiomes in registry), no order so it comes after the game's ores and doesnt move them
MossStone.generates = {{biome = "Plains", minDepth = 4, threshold = 0.82}}
registerBlock("MossStone", MossStone)

function MossStone:new(x, y, width, height)
    local block = Block:new(x, y, width, height)
    setmetatable(block, self)
    self.__index = self

    block.name = "MossStone"
    block.tile = "mossStone"
    block.damageThreshold = 12      -- Like stone
    block.hpBar = HPBar(20, 20, 0)

    return block
end

return MossStone
