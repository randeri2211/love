local Block = require "blocks.block"
local HPBar = require "components.hpBar"
local Players = require "entities.players"
local Inventories = require "items.inventories"
local Items = require "items.items"
local WorldClock = require "world_utils.worldClock"
local SaplingBlock = require "blocks.saplingBlock"
local Flora = require "world_utils.flora"

-- Trees and plants(see world_utils/flora): scenery you walk through, spells and dropped items pass through them too
-- They cant be hit, they come down when the ground block they grow on breaks, every part dropping its item
local FloraBlock = Block:new()
FloraBlock.sound = "Wood"
FloraBlock.solid = false
FloraBlock.tendable = true  -- See wants and tend
FloraBlock.noItem = true    -- Not placeable, they drop materials instead(see items/materials)

-- Parts by block name: the species they belong to(Flora.SPECIES), their tile, what they drop(false for nothing)
-- rootScale makes the ground block under them that many times slower to break, so a tree base isnt plain dirt
-- gives is an item a player can take from it(the interact key), it is the part becomes after
-- night parts only have it after dark, fireflies then circle over them(fireflies)
-- replaceable parts make way for a placed block(see world_utils/building)
local PARTS = {
    {name = "OakLog", species = "Oak", tile = "oakLog", drop = "OakWood", rootScale = ROOT_HP_SCALE},
    {name = "OakLeaves", species = "Oak", tile = "oakLeaves", drop = false},
    {name = "PineLog", species = "Pine", tile = "pineLog", drop = "PineWood", rootScale = ROOT_HP_SCALE},
    {name = "PineLeaves", species = "Pine", tile = "pineLeaves", drop = false},
    {name = "PineCore", species = "Pine", tile = "pineLeaves", drop = "PineWood"},     -- The trunk inside the needles
    {name = "BirdNest", species = "Pine", tile = "birdNest", drop = "Egg", gives = "Egg", becomes = "PineLeaves",
        tooltip = "Bird's Nest"},      -- Its egg can be taken with the tree still standing
    {name = "WillowLog", species = "Willow", tile = "willowLog", drop = "WillowWood", rootScale = ROOT_HP_SCALE},
    {name = "WillowLeaves", species = "Willow", tile = "willowLeaves", drop = false},
    {name = "WillowVines", species = "Willow", tile = "willowVines", drop = false},
    {name = "Reeds", species = "Reeds", tile = "reeds", drop = "PlantFiber", replaceable = true},
    {name = "FireflyReeds", species = "Reeds", tile = "reeds", drop = "PlantFiber", replaceable = true, gives = "Firefly",
        becomes = "Reeds", tooltip = "Fireflies", night = true, fireflies = true, light = FIREFLY_LIGHT},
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


function FloraBlock:wants(tends)
    -- Harvest cuts trees down, the kinds that have a sapling(see blocks/saplingBlock). Nothing else does anything to them
    return tends.harvest > 0 and Flora.saplingOf(self.species) ~= nil and Flora.baseOf(map, self) ~= nil
end


function FloraBlock:tend(tends, who)
    if self:wants(tends) then
        SaplingBlock.cut(self, tends, who)
    end
end


function FloraBlock:dropItem()
    -- Some hold the seeds of a crop instead(see registerCrop in blocks/cropBlock)
    local roll = love.math.random()
    for i, seeds in ipairs(FloraBlock.seedsIn(self.name)) do
        roll = roll - seeds.chance
        if roll < 0 then
            return seeds.item
        end
    end
    return Block.dropItem(self)
end


local wildSeeds, cropsKnown = {}, 0

function FloraBlock.seedsIn(name)
    -- The seeds a wild plant can hold: {{item, chance}...}, in a fixed order
    local count = 0
    for crop in pairs(CROP_REGISTRY or {}) do
        count = count + 1
    end
    if count ~= cropsKnown then
        wildSeeds, cropsKnown = {}, count
        for crop, info in pairs(CROP_REGISTRY) do
            for plant, chance in pairs(info.wild or {}) do
                wildSeeds[plant] = wildSeeds[plant] or {}
                table.insert(wildSeeds[plant], {item = info.seeds, chance = chance})
            end
        end
        for plant, list in pairs(wildSeeds) do
            table.sort(list, function(a, b) return a.item < b.item end)
        end
    end
    return wildSeeds[name] or {}
end


local function take(self, who)
    -- Hands what the part holds to the player using it(onto the ground without room), the plain part stays
    if self.part.night and not WorldClock.isNight() then
        return
    end
    who = who or Players.localPlayer
    if Inventories.add(who.inventory, self.part.gives, 1) > 0 then
        map.drops:spawn(self.part.gives, 1, self.x + self.width / 2, self.y + self.height / 2)
    end
    map:set(self.mx, self.my, map:newBlock(self.part.becomes, self.mx, self.my))
end


local function takeTooltip(self)
    if self.part.night and not WorldClock.isNight() then
        return "Reeds\nSomething glows here at night"
    end
    return string.format("%s\n%s to take the %s", self.part.tooltip, INTERACT_KEY:upper(), Items.displayName(self.part.gives):lower())
end


local function drawFireflies(self)
    -- After the light(see Map:drawGlow), so they shine: a few blinking dots on lazy loops
    if not WorldClock.isNight() then
        return
    end
    local time = love.timer.getTime()
    for i = 1, 4 do
        local phase = self:variant(628, i) / 100
        local x = self.x + self.width / 2 + math.sin(time * (0.5 + i * 0.13) + phase) * TILE_SIZE * 0.8
        local y = self.y + math.sin(time * (0.8 + i * 0.11) + phase * 2) * TILE_SIZE * 0.45
        local blink = 0.35 + 0.65 * math.max(0, math.sin(time * 1.7 + phase * 3))
        x, y = math.floor(x / 2) * 2, math.floor(y / 2) * 2
        love.graphics.setColor(0.8, 0.95, 0.3, blink * 0.25)
        love.graphics.rectangle("fill", x - 2, y - 2, 6, 6)
        love.graphics.setColor(0.95, 1, 0.55, blink)
        love.graphics.rectangle("fill", x, y, 2, 2)
    end
    love.graphics.setColor(1, 1, 1, 1)
end


-- One block class per part, they only differ in their part table
for i, part in ipairs(PARTS) do
    local class = FloraBlock:new()
    class.part = part
    class.drop = part.drop
    class.rootScale = part.rootScale
    class.replaceable = part.replaceable
    class.light = part.light
    if part.fireflies then
        class.drawGlow = drawFireflies
        class.addToBatch = function() return false end      -- Drawn on its own, only those get their glow drawn
    end
    if part.gives ~= nil then
        class.interact, class.tooltip = take, takeTooltip
    end
    registerBlock(part.name, class)
end

return FloraBlock
