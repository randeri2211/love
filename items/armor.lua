-- Armor sets: every piece's defense, stats and resist(element resistances, {Fire = 5}, see Equipments.resistances)
-- and the set's bonuses, registered with registerArmorSet(see registry) which makes an item of every piece
-- The icon is the slot's shape(assets/items.png) tinted by the set, on the body it is the set's own armor sheet

local Elements = require "magic.elements"

-- Every element, for bonuses that resist them all
local function allResist(amount)
    local resist = {}
    for i, element in ipairs(Elements.LIST) do
        resist[element.name] = amount
    end
    return resist
end

-- How a piece is made, per slot: the same count of a material for every set made of it
local BONES = {head = 3, chest = 5, legs = 4, feet = 3}     -- Bone, with plant fiber to bind them
local BARS = {head = 5, chest = 8, legs = 6, feet = 4}      -- Metal bars
local function boneRecipe(slot)
    return {{station = "WoodworkingStation", tier = 1, category = "Armor",
        inputs = {{item = "Bone", count = BONES[slot]}, {item = "PlantFiber", count = 2}}}}
end
local function forgedRecipe(bar, tier, slot)
    return {{station = "Forge", tier = tier, category = "Armor", inputs = {{item = bar, count = BARS[slot]}}}}
end

-- Woodworking sets: Bullets, a lighter way to play than the forge sets(crit stays the tanning table's)
-- Both tiers count with 4 pieces worn, so the 4 piece one adds what takes the 2 piece one to its total

-- Bone, from skeleton archers before the forge: less defense than copper, Swiftness instead of Constitution
registerArmorSet("Bone", {
    tint = {0.95, 0.92, 0.84, 1},
    pieces = {
        head = {defense = 1, stats = {swiftness = 1}, recipes = boneRecipe("head")},
        chest = {defense = 2, stats = {swiftness = 2}, recipes = boneRecipe("chest")},
        legs = {defense = 1, stats = {swiftness = 2}, recipes = boneRecipe("legs")},
        feet = {defense = 1, stats = {swiftness = 2}, recipes = boneRecipe("feet")},
    },
    tiers = {
        [2] = {spells = {{form = "Bullet", param = "speed", mult = 1.1}, {form = "Bullet", param = "damage", mult = 1.05}},
            text = {"Bullets fly 10% faster", "Bullets deal 5% more damage"}},
        [4] = {spells = {{form = "Bullet", param = "speed", mult = 1.2 / 1.1}, {form = "Bullet", param = "damage", mult = 1.1 / 1.05},
            {form = "Bullet", param = "radius", mult = 1.25}},
            text = {"Bullets 20% faster, 10% more damage in all", "Bullets 25% bigger"}},
    },
})

-- Forge sets: resistances and Area spells(see docs/game-design: Armor sets by crafting station)
registerArmorSet("Copper", {
    tint = {0.95, 0.6, 0.35, 1},
    pieces = {
        head = {defense = 1, stats = {constitution = 2}, recipes = forgedRecipe("CopperBar", 2, "head")},
        chest = {defense = 3, stats = {constitution = 4}, recipes = forgedRecipe("CopperBar", 2, "chest")},
        legs = {defense = 2, stats = {constitution = 2}, recipes = forgedRecipe("CopperBar", 2, "legs")},
        feet = {defense = 1, stats = {swiftness = 2}, recipes = forgedRecipe("CopperBar", 2, "feet")},
    },
    tiers = {
        [2] = {resist = allResist(8), text = {"+8 every resistance"}},
        [4] = {spells = {{form = "Area", param = "areaRadius", mult = 1.2}}, text = {"Area spells 20% bigger"}},
    },
})

registerArmorSet("Iron", {
    tint = {0.8, 0.8, 0.86, 1},
    pieces = {
        head = {defense = 2, stats = {constitution = 4}, recipes = forgedRecipe("IronBar", 3, "head")},
        chest = {defense = 6, stats = {constitution = 8}, recipes = forgedRecipe("IronBar", 3, "chest")},
        legs = {defense = 4, stats = {constitution = 4}, recipes = forgedRecipe("IronBar", 3, "legs")},
        feet = {defense = 2, stats = {swiftness = 3}, recipes = forgedRecipe("IronBar", 3, "feet")},
    },
    tiers = {
        [2] = {defense = 4, text = {"+4 defense"}},
        [4] = {resist = allResist(12), spells = {{form = "Area", param = "areaRadius", mult = 1.3}},
            text = {"+12 every resistance", "Area spells 30% bigger"}},
    },
})
