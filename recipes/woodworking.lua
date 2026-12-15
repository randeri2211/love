-- Woodworking station: rods for wands and large rods for staves(see docs/game-design), and the first chest
registerRecipe({output = "ScribesDesk", inputs = {{group = "Wood", count = 10}, {item = "PlantFiber", count = 4}},
    station = "WoodworkingStation", tier = 1, category = "Stations"})
registerRecipe({output = "WoodenChest", inputs = {{group = "Wood", count = 12}}, station = "WoodworkingStation", tier = 1, category = "Storage"})
-- Rods by the item their wood is(each wood gives its rod a trait, see items/wandParts), cactus from the desert
local WOODS = {{name = "Oak", item = "OakWood"}, {name = "Pine", item = "PineWood"}, {name = "Cactus", item = "Cactus"}}

for i, wood in ipairs(WOODS) do
    registerRecipe({output = wood.name .. "Rod", inputs = {{item = wood.item, count = 4}},
        station = "WoodworkingStation", tier = 1, category = "Wand parts"})
    registerRecipe({output = "Large" .. wood.name .. "Rod", inputs = {{item = wood.item, count = 8}},
        station = "WoodworkingStation", tier = 1, category = "Wand parts"})
end

-- Wooden parts: the first core(dig cap 15, enough for stone and copper), a plain cap and tip
registerRecipe({output = "WoodenCore", inputs = {{group = "Wood", count = 6}}, station = "WoodworkingStation", tier = 1, category = "Wand parts"})
registerRecipe({output = "WoodenCap", inputs = {{group = "Wood", count = 2}}, station = "WoodworkingStation", tier = 1, category = "Wand parts"})
registerRecipe({output = "WoodenTip", inputs = {{group = "Wood", count = 4}}, station = "WoodworkingStation", tier = 1, category = "Wand parts"})

-- Bone armor, bones bound with plant fiber: the first set, before the forge(see items/armor and items/sets)
local BONE_PIECES = {{word = "Helmet", bones = 3}, {word = "Chestplate", bones = 5}, {word = "Leggings", bones = 4}, {word = "Boots", bones = 3}}
for i, piece in ipairs(BONE_PIECES) do
    registerRecipe({output = "Bone" .. piece.word, inputs = {{item = "Bone", count = piece.bones}, {item = "PlantFiber", count = 2}},
        station = "WoodworkingStation", tier = 1, category = "Armor"})
end

-- The Gel Ring, slime gel set into a wooden band
registerRecipe({output = "GelRing", inputs = {{item = "SlimeGel", count = 8}, {group = "Wood", count = 2}},
    station = "WoodworkingStation", tier = 1, category = "Trinkets"})

-- Off hand items(see items/offHands): tomes are scrolls bound together, the first shield is plain oak
registerRecipe({output = "WardingTome", inputs = {{item = "BlankScroll", count = 4}, {item = "SlimeGel", count = 4}},
    station = "WoodworkingStation", tier = 1, category = "Off hand"})
registerRecipe({output = "ArcaneTome", inputs = {{item = "BlankScroll", count = 4}, {item = "ArcaneDust", count = 6}},
    station = "WoodworkingStation", tier = 3, category = "Off hand"})
registerRecipe({output = "WoodenShield", inputs = {{item = "OakWood", count = 12}},
    station = "WoodworkingStation", tier = 1, category = "Off hand"})

-- The Thorn Charm, cactus spines bound with bone
registerRecipe({output = "ThornCharm", inputs = {{item = "Cactus", count = 6}, {item = "Bone", count = 2}},
    station = "WoodworkingStation", tier = 1, category = "Trinkets"})

-- Hay for the Unicorn's summoning(see structures/unicornLair), and the Infusion Table that soaks it in mana: it only
-- works on a mana network, so the first boss waits for the mana network
registerRecipe({output = "HayBale", inputs = {{item = "PlantFiber", count = 9}}, station = "WoodworkingStation", tier = 1, category = "Summoning"})
registerRecipe({output = "InfusionTable", inputs = {{group = "Wood", count = 20}, {item = "IronBar", count = 4}},
    station = "WoodworkingStation", tier = 3, category = "Stations"})
registerProcess({station = "InfusionTable", input = {item = "HayBale", count = 1}, output = {item = "ManaInfusedHayBale", count = 1},
    time = INFUSE_TIME * STATION_POWERED_SPEED, needsMana = true, mana = INFUSE_MANA})

-- The arcane table puts wands and staves together, it needs no stone(bare hands cant dig stone)
registerRecipe({output = "ArcaneTable", inputs = {{group = "Wood", count = 15}}, station = "WoodworkingStation", tier = 1, category = "Stations"})

-- The first Spell Turrets(see blocks/spellTurret), the metal ones are made at the Forge
for _, kind in ipairs({"Arcane", "Rapid", "Attuned"}) do
    registerRecipe({output = "Wood" .. kind .. "Turret", inputs = {{group = "Wood", count = 10}, {item = "PlantFiber", count = 4}},
        station = "WoodworkingStation", tier = 1, category = "Turrets"})
end
