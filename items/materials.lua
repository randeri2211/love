-- Crafting materials that arent blocks, drawn with a tile of the block they come from
-- Wood from trees, cactus from the desert, fiber from tall grass(see blocks/floraBlock)
registerItem("OakWood", {displayName = "Oak Wood", tile = "oakLog"})
registerItem("PineWood", {displayName = "Pine Wood", tile = "pineLog"})
registerItem("WillowWood", {displayName = "Willow Wood", tile = "willowLog"})
registerItem("Cactus", {tile = "cactus"})
registerItem("PlantFiber", {displayName = "Plant Fiber", tile = "tallGrass"})

-- Enemy drops(see the loot of each enemy): slime gel for torches and the first ink, bones for later crafting,
-- rotten flesh for regeneration potions once alchemy exists
registerItem("SlimeGel", {displayName = "Slime Gel", icon = "gel", tint = {0.5, 0.95, 0.5, 1}})
registerItem("Bone", {icon = "bone", tint = {0.95, 0.92, 0.84, 1}})
registerItem("RottenFlesh", {displayName = "Rotten Flesh", icon = "flesh", tint = {0.62, 0.72, 0.42, 1}})
-- Rotten flesh dried over the forge's fire, like smelting it takes fuel and time, for the Ghoul Charm
registerItem("CuredFlesh", {displayName = "Cured Flesh", icon = "flesh", tint = {0.72, 0.5, 0.36, 1},
    recipes = {{station = "Forge", inputs = {{item = "RottenFlesh", count = 3}}, time = SMELT_TIME}}})
-- Cave bats' wings(see entities/bat), for the Echo Charm
registerItem("BatWing", {displayName = "Bat Wing", icon = "wing", tint = {0.55, 0.48, 0.58, 1}})
-- What is left of an apprentice mage's spells(see entities/apprenticeMage), for Arcane Ink
registerItem("ArcaneDust", {displayName = "Arcane Dust", icon = "dust", tint = {0.7, 0.55, 1, 1}})
-- Shards of the elemental zombies(see entities/zombie), for the elemental charms
registerItem("Cinder", {icon = "shard", tint = {1, 0.5, 0.22, 1}})
registerItem("RimeShard", {displayName = "Rime Shard", icon = "shard", tint = {0.6, 0.86, 1, 1}})
registerItem("BlightShard", {displayName = "Blight Shard", icon = "shard", tint = {0.55, 0.85, 0.35, 1}})

-- Hay from plant fiber, and the hay a mana network soaked at the Infusion Table: what summons the Unicorn at the altar
-- of its lair(see structures/unicornLair)
registerItem("HayBale", {displayName = "Hay Bale", icon = "hay", tint = {0.95, 0.82, 0.45, 1},
    recipes = {{station = "WoodworkingStation", tier = 1, category = "Summoning", inputs = {{item = "PlantFiber", count = 9}}}}})
-- The Infusion Table only works on a mana network, so the first boss waits for the mana network
registerItem("ManaInfusedHayBale", {displayName = "Mana-Infused Hay Bale", icon = "hay", tint = {0.78, 0.62, 1, 1},
    recipes = {{station = "InfusionTable", inputs = {{item = "HayBale", count = 1}}, time = INFUSE_TIME * STATION_POWERED_SPEED,
        needsMana = true, mana = INFUSE_MANA}},
    tooltipLines = function()
        return {{text = "Summons the Unicorn", good = true}, {text = "Use it on the altar of a unicorn lair"}}
    end})
-- What summons the Magma Golem(see structures/golemLair): deep gold ore, so it takes a Gold Core to get, set in deepstone
-- and soaked in mana. It says which way the nearest golem lair is, they are far under the ground
registerItem("StoneHeart", {displayName = "Stone Heart", icon = "core", tint = {0.45, 0.42, 0.5, 1},
    recipes = {{station = "Forge", tier = 4, category = "Summoning",
        inputs = {{item = "DeepGoldOre", count = 6}, {item = "Deepstone", count = 10}}}}})
registerItem("MoltenHeart", {displayName = "Molten Heart", icon = "core", tint = {1, 0.5, 0.2, 1},
    recipes = {{station = "InfusionTable", inputs = {{item = "StoneHeart", count = 1}}, time = INFUSE_TIME * STATION_POWERED_SPEED,
        needsMana = true, mana = INFUSE_MANA}},
    tooltipLines = function()
        local Structures = require "world_utils.structures"
        local viewer = require("entities.players").localPlayer
        local lines = {{text = "Summons the Magma Golem", good = true}, {text = "Use it on the altar of a golem lair"}}
        if map ~= nil and viewer ~= nil and viewer.body ~= nil then
            local x, y = viewer.body:getWorldCenter()
            table.insert(lines, {text = Structures.pointTo("GolemLair", x / TILE_SIZE, y / TILE_SIZE) or "It feels no lair in this world"})
        end
        return lines
    end})
-- What summons the Ice Phoenix(see structures/phoenixFortress): eggs from the nests in the tundra's pines(see
-- blocks/floraBlock) packed in snow and arcanite by hand. Arcanite takes the golem's core, so the golem comes first
registerItem("Egg", {icon = "egg", tint = {1, 0.95, 0.85, 1}})
registerItem("FrozenEgg", {displayName = "Frozen Egg", icon = "egg", tint = {0.5, 0.85, 1, 1},
    recipes = {{tier = 5, category = "Summoning",
        inputs = {{item = "Egg", count = 3}, {item = "Snow", count = 12}, {item = "ArcaniteBar", count = 2}}}},
    tooltipLines = function()
        local Structures = require "world_utils.structures"
        local viewer = require("entities.players").localPlayer
        local lines = {{text = "Summons the Ice Phoenix", good = true}, {text = "Use it on the altar on top of a frozen fortress"}}
        if map ~= nil and viewer ~= nil and viewer.body ~= nil then
            local x, y = viewer.body:getWorldCenter()
            table.insert(lines, {text = Structures.pointTo("PhoenixFortress", x / TILE_SIZE, y / TILE_SIZE) or "It feels no fortress in this world"})
        end
        return lines
    end})
-- Caught at night over the reeds of the marsh(see blocks/floraBlock)
registerItem("Firefly", {icon = "firefly"})
-- What summons the Marsh Toad(see structures/toadHollow): fireflies in a woven cage, its bars take arcanite so the golem
-- comes first
registerItem("BugTrap", {displayName = "Bug Trap", icon = "bugTrap",
    recipes = {{tier = 5, category = "Summoning", inputs = {{item = "Firefly", count = 5}, {item = "PlantFiber", count = 8},
        {group = "Wood", count = 6}, {item = "ArcaniteBar", count = 2}}}},
    tooltipLines = function()
        local Structures = require "world_utils.structures"
        local viewer = require("entities.players").localPlayer
        local lines = {{text = "Summons the Marsh Toad", good = true}, {text = "Use it on the altar of a toad hollow"}}
        if map ~= nil and viewer ~= nil and viewer.body ~= nil then
            local x, y = viewer.body:getWorldCenter()
            table.insert(lines, {text = Structures.pointTo("ToadHollow", x / TILE_SIZE, y / TILE_SIZE) or "It feels no hollow in this world"})
        end
        return lines
    end})
-- Wood of any tree counts where a recipe asks for the "Wood" group(see items/crafting), and burns in a station
-- that has no mana(fuel, seconds of work, see items/processing)
for i, wood in ipairs({"OakWood", "PineWood", "WillowWood"}) do
    ITEM_REGISTRY[wood].group = "Wood"
    ITEM_REGISTRY[wood].fuel = WOOD_FUEL
end

-- Bars smelted from ore inside the forge over time(see items/processing), one bar icon tinted per metal like the armor
-- ores are the ores that smelt into it, arcanite only with a mana network powering the forge
local ORE_PER_BAR = 3
local BARS = {
    {name = "CopperBar", tint = {0.95, 0.6, 0.35, 1}, ores = {"CopperOre"}},
    {name = "IronBar", tint = {0.8, 0.8, 0.86, 1}, ores = {"IronOre"}},
    {name = "GoldBar", tint = {1, 0.84, 0.3, 1}, ores = {"GoldOre", "DeepGoldOre"}},
    {name = "ArcaniteBar", tint = {0.45, 0.88, 1, 1}, ores = {"ArcaniteOre"}, needsMana = true},
}
for i, bar in ipairs(BARS) do
    local recipes = {}
    for j, ore in ipairs(bar.ores) do
        table.insert(recipes, {station = "Forge", inputs = {{item = ore, count = ORE_PER_BAR}}, time = SMELT_TIME,
            needsMana = bar.needsMana})
    end
    registerItem(bar.name, {icon = "bar", tint = bar.tint, recipes = recipes})
end

