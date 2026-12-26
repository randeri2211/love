local CropBlock = require "blocks.cropBlock"
local Flora = require "world_utils.flora"
local Sound = require "world_utils.sound"

-- Saplings: slow crops that become a real tree(see world_utils/flora) instead of getting ripe, the same blocks a wild one
-- is made of. Grow quickens them like any crop, Harvest cuts a tree down, wild ones too, and plants its sapling again
-- (see SaplingBlock.cut). A crop with tree = a species is one, count is how much wood to expect(the tree's size decides)
local SaplingBlock = CropBlock:new()
local LOOK = 1      -- Seconds between looking whether it can grow up


function SaplingBlock:isRipe()
    return false        -- It is a tree by then
end


function SaplingBlock:isGrown()
    -- Done growing: a tree as soon as there is room for one
    return self:growth() >= self.crop.time
end


function SaplingBlock:wants(tends)
    return not self:isGrown() and CropBlock.wants(self, tends)
end


function SaplingBlock:update(dt)
    -- Only near a player or where the world runs(see world_utils/simulation), one that got its time elsewhere is a tree
    -- soon after somebody comes by
    self.look = (self.look or love.math.random() * LOOK) - dt
    if self.look > 0 then
        return
    end
    self.look = LOOK
    if self:isGrown() and Flora.grow(map, self.mx, self.my, self.crop.tree) then
        Sound.at("breakWood", self.x, self.y, {volume = 0.4, pitch = 0.7})
    end
end


function SaplingBlock.placeProblem(mx, my, class)
    -- Trees need room between them, or one coming down would take the other's leaves along
    return CropBlock.placeProblem(mx, my, class) or Flora.crowded(map, mx, my) and "Too close to another tree" or nil
end


function SaplingBlock:tooltip()
    if self:isGrown() then
        return self.crop.title .. "\nNo room to grow up"
    end
    return CropBlock.tooltip(self)
end


function SaplingBlock.cut(part, tends, who)
    -- Harvest touched a part of a tree: all of it comes down and its sapling stands there again
    local crop = Flora.saplingOf(part.species)
    local mx, my = Flora.baseOf(map, part)
    if crop == nil or mx == nil then
        return
    end
    local x, y = part.x + part.width / 2, part.y + part.height / 2
    local automaton = who ~= nil and who.receive ~= nil and who or nil     -- A player picks it up from the ground
    local wood = 0
    Flora.takeDown(map, mx, my - 1, function(block)
        local item = block.part.drop
        if item == crop.gives then
            wood = wood + 1
        end
        if item and automaton ~= nil then
            CropBlock.give(automaton, item, 1, x, y)
        elseif item then
            CropBlock.give(nil, item, 1, block.x + block.width / 2, block.y + block.height / 2)
        end
    end)
    -- More runes give more, a chance for every few logs
    for i = 1, math.ceil(wood / 3) do
        CropBlock.give(automaton, crop.gives, love.math.random() < (tends.harvest - 1) * HARVEST_MORE and 1 or 0, x, y)
    end
    CropBlock.give(automaton, crop.seeds, love.math.random() < HARVEST_SEED_CHANCE and 1 or 0, x, y)
    Sound.at("breakWood", x, y)
    if CropBlock.soilAt(mx, my, crop) then
        local sapling = map:newBlock(crop.block, mx, my)
        map:set(mx, my, sapling)
        sapling:tend({grow = tends.grow, harvest = 0}, who)
    end
end


-- The game's own, a little faster in the order their biomes are met
registerCrop("Oak", {tree = "Oak", block = "OakSapling", title = "Oak Sapling", seeds = "Acorn", gives = "OakWood", count = {3, 5},
    time = 20 * 60, tile = "oakSapling", icon = "acorn", wild = {OakLeaves = 0.08}}, SaplingBlock)
registerCrop("Pine", {tree = "Pine", block = "PineSapling", title = "Pine Sapling", seeds = "PineCone", gives = "PineWood", count = {6, 9},
    time = 30 * 60, tile = "pineSapling", icon = "pineCone", wild = {PineLeaves = 0.08}, soil = {Snow = true},
    soilText = "dirt, grass, mud or snow"}, SaplingBlock)
registerCrop("Willow", {tree = "Willow", block = "WillowSapling", title = "Willow Sapling", seeds = "WillowCutting", gives = "WillowWood",
    count = {4, 6}, time = 25 * 60, tile = "willowSapling", icon = "willowCutting", wild = {WillowLeaves = 0.08}}, SaplingBlock)

return SaplingBlock
