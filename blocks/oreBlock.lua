local Block = require "blocks.block"
local HPBar = require "components.hpBar"

-- Every ore is the same block: a stone tile with nuggets drawn over it in the ore color
-- The stone variant and the nugget pattern are picked from the block position, so neighbors look different
local OreBlock = Block:new()

-- Ores by block name: nugget color, the stone they sit in, and how hard they are to dig
-- generates: the biomes it is found in(see placeInBiomes in registry), how deep it starts there(tiles under the surface,
-- or under the top of an underground layer) and how rare it is(the noise it needs, higher is rarer). order is its
-- place in the biome's ores: the first wins where two would both be, and it seeds the ore's noise, so changing it
-- moves the ore in saved worlds
local ORES = {
    {name = "CopperOre", color = {0.85, 0.5, 0.25, 1}, host = "stone", threshold = 14, hp = 30, generates = {
        {biome = "Plains", order = 1, minDepth = ORE_START_DEPTH, threshold = ORE_THRESHOLD},
        {biome = "Desert", order = 1, minDepth = ORE_START_DEPTH, threshold = 0.77},
        {biome = "Snow", order = 2, minDepth = 25, threshold = 0.8},
        {biome = "Marsh", order = 2, minDepth = 20, threshold = 0.79},
        {biome = "Caves", order = 1, minDepth = 0, threshold = 0.74},
    }},
    {name = "IronOre", color = {0.82, 0.74, 0.68, 1}, host = "stone", threshold = 20, hp = 35, generates = {
        {biome = "Plains", order = 2, minDepth = 28, threshold = 0.79},
        {biome = "Snow", order = 1, minDepth = ORE_START_DEPTH, threshold = ORE_THRESHOLD},
        {biome = "Marsh", order = 1, minDepth = ORE_START_DEPTH, threshold = 0.77},
        {biome = "Caves", order = 2, minDepth = 0, threshold = 0.77},
    }},
    {name = "GoldOre", color = {1, 0.82, 0.25, 1}, host = "stone", threshold = 25, hp = 38, generates = {
        {biome = "Desert", order = 2, minDepth = 30, threshold = 0.8},
        {biome = "Caves", order = 3, minDepth = 0, threshold = 0.83},
    }},
    {name = "DeepGoldOre", color = {1, 0.82, 0.25, 1}, host = "deepstone", threshold = 30, hp = 45, generates = {
        {biome = "Deep", order = 1, minDepth = 0, threshold = 0.75},
    }},
    {name = "ArcaniteOre", color = {0.4, 0.85, 1, 1}, host = "deepstone", threshold = 35, hp = 50, light = ARCANITE_LIGHT,
        generates = {
            {biome = "Deep", order = 2, minDepth = 0, threshold = 0.8},
        }},
}
local PATTERNS = 4      -- ore1 to ore4 in the tilesheet
local HOST_VARIANTS = 3 -- stone1 to stone3, deepstone1 to deepstone3


function OreBlock:new(x, y, width, height)
    local block = Block:new(x, y, width, height)
    setmetatable(block, self)
    self.__index = self
    if x == nil then
        return block
    end

    local ore = self.ore
    block.name = ore.name
    block.tile = ore.host .. block:variant(HOST_VARIANTS, 1)
    block.pattern = "ore" .. block:variant(PATTERNS, 2)
    block.damageThreshold = ore.threshold
    block.hpBar = HPBar(ore.hp, ore.hp, 0)

    return block
end


function OreBlock:draw()
    -- The stone, then the nuggets tinted with the ore color(the pattern tile is grayscale)
    Block.draw(self)
    local quad = BLOCK_TILES[self.pattern]
    local _, _, qw, qh = quad:getViewport()
    love.graphics.setColor(self.ore.color)
    love.graphics.draw(TILESHEET, quad, self.x, self.y, 0, self.width / qw, self.height / qh)
    love.graphics.setColor(1, 1, 1, 1)
end


function OreBlock:addToBatch(batch)
    -- The stone and the nuggets, both from the tilesheet, so an ore still goes in its chunk's sprite batch
    local stone, pattern = BLOCK_TILES[self.tile], BLOCK_TILES[self.pattern]
    local _, _, qw, qh = stone:getViewport()
    batch:add(stone, self.x, self.y, 0, self.width / qw, self.height / qh)
    local c = self.ore.color
    batch:setColor(c[1], c[2], c[3], c[4] or 1)
    batch:add(pattern, self.x, self.y, 0, self.width / qw, self.height / qh)
    batch:setColor(1, 1, 1, 1)
    return true
end


-- One block class per ore, they only differ in their ore table
for i, ore in ipairs(ORES) do
    local class = OreBlock:new()
    class.ore = ore
    class.generates = ore.generates
    class.light = ore.light     -- Glowing ores light the tiles around them(see world_utils/lighting)
    registerBlock(ore.name, class)
end

return OreBlock
