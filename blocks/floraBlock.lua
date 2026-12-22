local Block = require "blocks.block"
local HPBar = require "components.hpBar"
local Players = require "entities.players"
local Inventories = require "items.inventories"
local Items = require "items.items"

-- Trees and plants(see world_utils/flora): scenery you walk through, spells and dropped items pass through them too
-- They cant be hit, they come down when the ground block they grow on breaks, every part dropping its item
local FloraBlock = Block:new()
FloraBlock.solid = false
FloraBlock.noItem = true    -- Not placeable, they drop materials instead(see items/materials)

-- Parts by block name: the species they belong to(Flora.SPECIES), their tile, what they drop(false for nothing)
-- rootScale makes the ground block under them that many times slower to break, so a tree base isnt plain dirt
-- gives is an item a player can take from it(the interact key), it is the part becomes after
-- replaceable parts make way for a placed block(see world_utils/building)
local PARTS = {
    {name = "OakLog", species = "Oak", tile = "oakLog", drop = "OakWood", rootScale = ROOT_HP_SCALE},
    {name = "OakLeaves", species = "Oak", tile = "oakLeaves", drop = false},
    {name = "PineLog", species = "Pine", tile = "pineLog", drop = "PineWood", rootScale = ROOT_HP_SCALE},
    {name = "PineLeaves", species = "Pine", tile = "pineLeaves", drop = false},
    {name = "PineCore", species = "Pine", tile = "pineLeaves", drop = "PineWood"},     -- The trunk inside the needles
    {name = "BirdNest", species = "Pine", tile = "birdNest", drop = "Egg", gives = "Egg", becomes = "PineLeaves",
        tooltip = "Bird's Nest"},      -- Its egg can be taken with the tree still standing
    {name = "Cactus", species = "Cactus", tile = "cactus", drop = "Cactus", rootScale = ROOT_HP_SCALE},
    {name = "TallGrass", species = "TallGrass", tile = "tallGrass", drop = "PlantFiber", replaceable = true},
}


function FloraBlock:new(x, y, width, height)
    local block = Block:new(x, y, width, height)
    setmetatable(block, self)
    self.__index = self
    if x == nil then
        return block
    end

    block.name = self.part.name
    block.species = self.part.species
    block.tile = self.part.tile
    block.hpBar = HPBar(1, 1, 0)
    block.damageThreshold = math.huge

    return block
end


function FloraBlock:damage()
    -- Spells pass through, the tree comes down with its ground block instead
end


local function take(self, who)
    -- Hands what the part holds to the player using it(onto the ground without room), the plain part stays
    who = who or Players.localPlayer
    if Inventories.add(who.inventory, self.part.gives, 1) > 0 then
        map.drops:spawn(self.part.gives, 1, self.x + self.width / 2, self.y + self.height / 2)
    end
    map:set(self.mx, self.my, map:newBlock(self.part.becomes, self.mx, self.my))
end


local function takeTooltip(self)
    return string.format("%s\n%s to take the %s", self.part.tooltip, INTERACT_KEY:upper(), Items.displayName(self.part.gives):lower())
end


-- One block class per part, they only differ in their part table
for i, part in ipairs(PARTS) do
    local class = FloraBlock:new()
    class.part = part
    class.drop = part.drop
    class.rootScale = part.rootScale
    class.replaceable = part.replaceable
    if part.gives ~= nil then
        class.interact, class.tooltip = take, takeTooltip
    end
    registerBlock(part.name, class)
end

return FloraBlock
