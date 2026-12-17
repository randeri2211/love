-- Tomes and shields: off hand items(see Equipments.fits) next to the focuses(see items/trinkets), one in the off hand
-- instead of a second wand, none with a staff. Each carries an effect(see items/sets for the format)
-- Focuses shape the spells, tomes guard with mana, shields guard with health
-- Tomes: manaShield = {max, rate, cost}, a bar over the HP that hits drain first, refilled rate a second for cost mana
-- a point, MANA_SHIELD_DELAY seconds after the last hit(see Player:updateShield)
-- Shields: defense like armor, hp and hpRegen added, block a chance to stop a whole hit(see Player:damage)
local TOMES = {
    -- Scrolls bound with slime
    {name = "WardingTome", displayName = "Tome of Warding", tint = {0.6, 0.8, 1, 1},
        recipes = {{station = "WoodworkingStation", tier = 1, category = "Off hand",
            inputs = {{item = "BlankScroll", count = 4}, {item = "SlimeGel", count = 4}}}},
        effect = {manaShield = {max = 25, rate = 8, cost = 1},
            text = {"A 25 point mana shield", "Refills 8 a second for 1 mana a point", "after 2 seconds without a hit"}}},
    -- Written with arcane dust: a bigger shield, cheaper to refill
    {name = "ArcaneTome", displayName = "Arcane Tome", tint = {0.7, 0.55, 1, 1},
        recipes = {{station = "WoodworkingStation", tier = 3, category = "Off hand",
            inputs = {{item = "BlankScroll", count = 4}, {item = "ArcaneDust", count = 6}}}},
        effect = {manaShield = {max = 50, rate = 12, cost = 0.8},
            text = {"A 50 point mana shield", "Refills 12 a second for 0.8 mana a point", "after 2 seconds without a hit"}}},
}

-- The first shield is plain oak, the metal ones are bars on an oak frame
local SHIELDS = {
    {name = "WoodenShield", displayName = "Wooden Shield", tint = {0.78, 0.58, 0.38, 1},
        recipes = {{station = "WoodworkingStation", tier = 1, category = "Off hand", inputs = {{item = "OakWood", count = 12}}}},
        effect = {defense = 2, hp = 10, hpRegen = 0.2, block = 0.05,
            text = {"Defense 2", "+10 max HP", "+0.2 HP a second", "5% chance to block a hit"}}},
    {name = "CopperShield", displayName = "Copper Shield", tint = {0.95, 0.6, 0.35, 1},
        recipes = {{station = "Forge", tier = 2, category = "Off hand", inputs = {{item = "CopperBar", count = 6}, {item = "OakWood", count = 4}}}},
        effect = {defense = 4, hp = 20, hpRegen = 0.3, block = 0.08,
            text = {"Defense 4", "+20 max HP", "+0.3 HP a second", "8% chance to block a hit"}}},
    {name = "IronShield", displayName = "Iron Shield", tint = {0.8, 0.8, 0.86, 1},
        recipes = {{station = "Forge", tier = 3, category = "Off hand", inputs = {{item = "IronBar", count = 6}, {item = "OakWood", count = 4}}}},
        effect = {defense = 6, hp = 30, hpRegen = 0.5, block = 0.12,
            text = {"Defense 6", "+30 max HP", "+0.5 HP a second", "12% chance to block a hit"}}},
}

for i, info in ipairs(TOMES) do
    registerItem(info.name, {displayName = info.displayName, maxStack = 1, icon = "tome", tint = info.tint,
        offHand = "Tome", effect = info.effect, recipes = info.recipes})
end
for i, info in ipairs(SHIELDS) do
    registerItem(info.name, {displayName = info.displayName, maxStack = 1, icon = "shield", tint = info.tint,
        offHand = "Shield", effect = info.effect, recipes = info.recipes})
end
