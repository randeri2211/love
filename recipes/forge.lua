-- Forge: smelts ore into bars, and works bars into armor
local ORE_PER_BAR = 3

-- Ore, the bar it smelts into and its tier(CRAFT_TIERS)
local SMELTING = {
    {ore = "CopperOre", bar = "CopperBar", tier = 2},
    {ore = "IronOre", bar = "IronBar", tier = 3},
    {ore = "GoldOre", bar = "GoldBar", tier = 4},
    {ore = "DeepGoldOre", bar = "GoldBar", tier = 4},
    {ore = "ArcaniteOre", bar = "ArcaniteBar", tier = 5},
}
-- Smelting happens inside the Forge over time(see items/processing), arcanite only with a mana network powering it
for i, s in ipairs(SMELTING) do
    registerProcess({station = "Forge", input = {item = s.ore, count = ORE_PER_BAR}, output = {item = s.bar, count = 1},
        time = SMELT_TIME, needsMana = s.ore == "ArcaniteOre"})
end

-- Rotten flesh dried over the fire into cured flesh, like smelting it takes fuel and time
registerProcess({station = "Forge", input = {item = "RottenFlesh", count = 3}, output = {item = "CuredFlesh", count = 1},
    time = SMELT_TIME})

-- Bars per armor piece, the same for every metal(see items/armor)
local PIECES = {{word = "Helmet", bars = 5}, {word = "Chestplate", bars = 8}, {word = "Leggings", bars = 6}, {word = "Boots", bars = 4}}
local METALS = {{name = "Copper", tier = 2}, {name = "Iron", tier = 3}}
for i, metal in ipairs(METALS) do
    for j, piece in ipairs(PIECES) do
        registerRecipe({output = metal.name .. piece.word, inputs = {{item = metal.name .. "Bar", count = piece.bars}},
            station = "Forge", tier = metal.tier, category = "Armor"})
    end
end

-- Metal wand and staff parts: cores open the next ore, caps and tips change how spells cast(see items/wandParts)
local PART_METALS = {{name = "Copper", tier = 2}, {name = "Iron", tier = 3}, {name = "Gold", tier = 4}}
local PART_BARS = {Core = 4, Cap = 2, Tip = 4}
for i, metal in ipairs(PART_METALS) do
    for _, part in ipairs({"Core", "Cap", "Tip"}) do
        registerRecipe({output = metal.name .. part, inputs = {{item = metal.name .. "Bar", count = PART_BARS[part]}},
            station = "Forge", tier = metal.tier, category = "Wand parts"})
    end
end

-- Elemental charms: shards of the elemental zombies set in copper, between the copper and iron tiers(see items/trinkets)
registerRecipe({output = "CinderCharm", inputs = {{item = "Cinder", count = 4}, {item = "CopperBar", count = 2}},
    station = "Forge", tier = 2, category = "Trinkets"})
-- Metal shields on an oak frame(see items/offHands)
registerRecipe({output = "CopperShield", inputs = {{item = "CopperBar", count = 6}, {item = "OakWood", count = 4}},
    station = "Forge", tier = 2, category = "Off hand"})
registerRecipe({output = "IronShield", inputs = {{item = "IronBar", count = 6}, {item = "OakWood", count = 4}},
    station = "Forge", tier = 3, category = "Off hand"})
registerRecipe({output = "SiphonFocus", inputs = {{item = "ArcaneDust", count = 6}, {item = "IronBar", count = 2}},
    station = "Forge", tier = 3, category = "Trinkets"})
registerRecipe({output = "EchoCharm", inputs = {{item = "BatWing", count = 4}, {item = "CopperBar", count = 2}},
    station = "Forge", tier = 2, category = "Trinkets"})
registerRecipe({output = "GhoulCharm", inputs = {{item = "CuredFlesh", count = 4}, {item = "CopperBar", count = 2}},
    station = "Forge", tier = 2, category = "Trinkets"})
registerRecipe({output = "BlightCharm", inputs = {{item = "BlightShard", count = 4}, {item = "CopperBar", count = 2}},
    station = "Forge", tier = 2, category = "Trinkets"})
registerRecipe({output = "RimeCharm", inputs = {{item = "RimeShard", count = 4}, {item = "CopperBar", count = 2}},
    station = "Forge", tier = 2, category = "Trinkets"})

-- Chests: each one is the chest before it bound in metal, so a chest grows with the ores
registerRecipe({output = "IronChest", inputs = {{item = "WoodenChest", count = 1}, {item = "IronBar", count = 8}},
    station = "Forge", tier = 3, category = "Storage"})
registerRecipe({output = "ArcaniteChest", inputs = {{item = "IronChest", count = 1}, {item = "ArcaniteBar", count = 8}},
    station = "Forge", tier = 5, category = "Storage"})

-- The mana network(see docs/game-design: Mana network)
registerRecipe({output = "ManaBattery", inputs = {{item = "IronBar", count = 8}, {item = "Stone", count = 16}},
    station = "Forge", tier = 3, category = "Mana"})
registerRecipe({output = "LeyGoggles", inputs = {{item = "CopperBar", count = 4}, {item = "PlantFiber", count = 2}},
    station = "Forge", tier = 2, category = "Mana"})
registerRecipe({output = "ChunkAnchor", inputs = {{item = "IronBar", count = 6}, {item = "GoldBar", count = 2}, {item = "Stone", count = 12}},
    station = "Forge", tier = 4, category = "Mana"})
registerRecipe({output = "ManaConduit", count = 2, inputs = {{item = "IronBar", count = 2}, {item = "Stone", count = 4}},
    station = "Forge", tier = 3, category = "Mana"})

-- Spell Turrets, every kind of a tier costs the same(see blocks/spellTurret), the wooden ones are made at the Woodworking Station
local TURRET_BARS = {{tier = "Copper", tierLevel = 2}, {tier = "Iron", tierLevel = 3}, {tier = "Gold", tierLevel = 4}, {tier = "Arcanite", tierLevel = 5}}
for i, t in ipairs(TURRET_BARS) do
    for _, kind in ipairs({"Arcane", "Rapid", "Attuned"}) do
        registerRecipe({output = t.tier .. kind .. "Turret", inputs = {{item = t.tier .. "Bar", count = 6}, {item = "Stone", count = 6}},
            station = "Forge", tier = t.tierLevel, category = "Turrets"})
    end
end
