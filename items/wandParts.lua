-- Parts wands and staves are built from at the arcane table(see items/tools and docs/game-design)
-- part.kind is the slot it goes in, bonus is what it does to every spell cast with the tool:
-- damage, cooldown and manaCost multiply, knockback and complexity add(an off hand wand gives OFF_HAND_SHARE of them)
-- Cores set the dig cap too: a spell cast with the tool can damage blocks softer than it(see Form:digReach)

-- enemyLevels = {from, to} puts a part in the pool enemies build their wands and staves from at those levels(no to: and
-- up, no enemyLevels: never), see Tools.roll. Higher levels leave the weak parts behind

-- Rods from the woodworking station, the wood names the tool("Oak Wand") and gives it a small trait, a large rod
-- has it twice over(trait(power), power 1 for a rod and 2 for a large one, like the horns below)
-- Oak is hard: stronger spells, the only wood part that adds damage. Pine is light: faster bullets. Cactus is thorny:
-- bullets go through one more
-- item is what the rods are carved from at the Woodworking Station, a large rod takes twice as much
local WOODS = {
    {name = "Oak", item = "OakWood", tint = {0.78, 0.58, 0.38, 1}, trait = function(power)
        return {damage = 1.15 ^ power}, nil, {}
    end},
    {name = "Pine", item = "PineWood", tint = {0.62, 0.42, 0.3, 1}, trait = function(power)
        local speed = 1.15 ^ power
        return {}, {{form = "Bullet", param = "speed", mult = speed}},
            {string.format("Bullets fly %d%% faster", math.floor((speed - 1) * 100 + 0.5))}
    end},
    {name = "Cactus", item = "Cactus", tint = {0.45, 0.7, 0.38, 1}, trait = function(power)
        return {}, {{form = "Bullet", param = "pierce", add = power}},
            {power == 1 and "Bullets pierce one more" or string.format("Bullets pierce %d more", power)}
    end},
}
for i, wood in ipairs(WOODS) do
    for power, size in ipairs({{kind = "rod", prefix = "", word = ""}, {kind = "largeRod", prefix = "Large", word = "Large "}}) do
        local bonus, spells, text = wood.trait(power)
        registerItem(size.prefix .. wood.name .. "Rod", {displayName = size.word .. wood.name .. " Rod", icon = size.kind,
            recipes = {{station = "WoodworkingStation", tier = 1, category = "Wand parts", inputs = {{item = wood.item, count = 4 * power}}}},
            tint = wood.tint, part = {kind = size.kind, enemyLevels = {1}, wood = wood.name, tint = wood.tint, bonus = bonus, spells = spells, text = text}})
    end
end

-- Unicorn horns, the Unicorn's drop(see entities/unicorn): rods made for Lasers, cheaper spells, stronger beams and a
-- cheaper held beam. The large one does the rod's effect twice over(squared), a staff takes both hands
local HORNS = {
    {name = "UnicornHornRod", displayName = "Unicorn Horn Rod", kind = "rod", icon = "rod", power = 1},
    {name = "LargeUnicornHornRod", displayName = "Large Unicorn Horn Rod", kind = "largeRod", icon = "largeRod", power = 2},
}
local HORN_TINT = {0.96, 0.9, 1, 1}
for i, horn in ipairs(HORNS) do
    local damage, hold = 1.1 ^ horn.power, 0.8 ^ horn.power
    registerItem(horn.name, {displayName = horn.displayName, icon = horn.icon, tint = HORN_TINT, spriteIcon = true,
        part = {kind = horn.kind, enemyLevels = {14}, wood = "Unicorn Horn", tint = HORN_TINT, bonus = {manaCost = 0.9 ^ horn.power},
            spells = {
                {form = "Laser", param = "damage", mult = damage},
                {form = "Laser", param = "holdCost", mult = hold},
            },
            text = {string.format("+%d%% beam damage", math.floor((damage - 1) * 100 + 0.5)),
                string.format("-%d%% held beam mana cost", math.floor((1 - hold) * 100 + 0.5))}}})
end

-- Wooden and metal parts are made the same way: wood at the Woodworking Station, a metal's bars at the Forge at the
-- metal's tier(count: how much a core or a mote takes)
local function madeOf(material, count)
    if material.bar == nil then
        return {{station = "WoodworkingStation", tier = 1, category = "Wand parts", inputs = {{group = "Wood", count = count}}}}
    end
    return {{station = "Forge", tier = material.tier, category = "Wand parts", inputs = {{item = material.bar, count = count}}}}
end

-- Cores: how powerful the tool is, every ore makes a core that opens the next ore(see the dig cap table in the design doc)
-- The wooden core(dig cap 15) is enough for stone and copper
local CORES = {
    {name = "Wooden", tint = {0.78, 0.58, 0.38, 1}, digCap = 15, complexity = 0, enemyLevels = {1, 7}},
    {name = "Copper", tint = {0.95, 0.6, 0.35, 1}, digCap = 21, complexity = 5, bar = "CopperBar", tier = 2, enemyLevels = {4, 12}},
    {name = "Iron", tint = {0.8, 0.8, 0.86, 1}, digCap = 26, complexity = 10, bar = "IronBar", tier = 3, enemyLevels = {8, 18}},
    {name = "Gold", tint = {1, 0.84, 0.3, 1}, digCap = 31, complexity = 15, bar = "GoldBar", tier = 4, enemyLevels = {13}},
}
for i, core in ipairs(CORES) do
    -- spriteIcon: its icon is its sprite on the tools sheet(see ToolLook.drawPartIcon), icon is for when it has none
    registerItem(core.name .. "Core", {displayName = core.name .. " Core", icon = "core", tint = core.tint, spriteIcon = true,
        recipes = madeOf(core, core.bar and 4 or 6),
        part = {kind = "core", enemyLevels = core.enemyLevels, digCap = core.digCap, bonus = {complexity = core.complexity}}})
end

-- The Slime Core, a rare slime drop(see entities/slime) between copper and iron: the spells of the main circle fall
-- in an arc and bounce once more, like a slime(the spells they trigger dont)
-- Enemies dont carry it, they aim straight and its arc would make them miss
registerItem("SlimeCore", {displayName = "Slime Core", icon = "core", tint = {0.45, 0.9, 0.45, 1}, spriteIcon = true,
    part = {kind = "core", digCap = 23, bonus = {complexity = 7},
        spells = {
            {form = "Bullet", param = "gravityScale", add = 1, main = true},
            {form = "Bullet", param = "bounces", add = 1, main = true},
            {form = "Laser", param = "bend", add = 1, main = true},
        },
        text = {"Main circle spells arc with gravity", "Bullets bounce once more"}}})

-- The Magmatic Core, the Magma Golem's drop(see entities/magmaGolem): the only core that digs arcanite
-- Enemies dont carry it, their drop would skip the boss
registerItem("MagmaticCore", {displayName = "Magmatic Core", icon = "core", tint = {1, 0.42, 0.15, 1}, spriteIcon = true,
    part = {kind = "core", tint = {1, 0.42, 0.15, 1}, digCap = 36, bonus = {complexity = 20},
        spells = {{param = "burnDps", mult = 1.15, when = "burnDps"}},
        text = {"Fire burns 15% hotter"}}})

-- The rest of the bosses' sets: every boss has a core, a rod(for wands and staves) and a mote, a win gives one of them
-- (lootChoice, see Boss:dropLoot). The Unicorn's rods are the horns above, the Golem's core is the Magmatic Core
-- Each set suits a way to play instead of being better than the last: beams, big hits, fast casting, saving mana
-- Enemies carry none of them
local BOSS_CORES = {
    -- The Knight Lord is optional and comes before the golem: his core digs like gold
    {name = "OathCore", displayName = "Oath Core", tint = {0.95, 0.78, 0.4, 1}, digCap = 31, complexity = 17,
        spells = {{form = "Block", param = "blockHP", mult = 3}, {form = "Block", param = "lifetime", mult = 1.5}},
        text = {"Mana blocks take 3 times as much", "Mana blocks last 50% longer"}},
    -- The Unicorn comes before gold, so its core digs what iron does
    {name = "RadiantCore", displayName = "Radiant Core", tint = {1, 0.85, 1, 1}, digCap = 26, complexity = 14,
        spells = {{form = "Laser", param = "damage", mult = 1.15}}, text = {"+15% beam damage"}},
    {name = "StormCore", displayName = "Storm Core", tint = {1, 0.92, 0.4, 1}, digCap = 36, complexity = 20,
        spells = {{param = "chainTargets", add = 1, when = "chainTargets"}}, text = {"Lightning jumps to one more"}},
    {name = "FrozenCore", displayName = "Frozen Core", tint = {0.6, 0.88, 1, 1}, digCap = 36, complexity = 20,
        spells = {{param = "frostTime", mult = 1.25, when = "frostSlow"}, {param = "frostSlow", mult = 1.15, when = "frostSlow"}},
        text = {"Frost slows 15% more", "Frost lasts 25% longer"}},
    {name = "VenomCore", displayName = "Venom Core", tint = {0.6, 0.9, 0.3, 1}, digCap = 36, complexity = 20,
        spells = {{param = "poisonMax", add = 2, when = "poisonDps"}}, text = {"Poison stacks 2 higher"}},
}
for i, core in ipairs(BOSS_CORES) do
    registerItem(core.name, {displayName = core.displayName, icon = "core", tint = core.tint, spriteIcon = true,
        part = {kind = "core", tint = core.tint, digCap = core.digCap, bonus = {complexity = core.complexity},
            spells = core.spells, text = core.text}})
end

-- trait(power) is what a rod does, twice over on a large one like the woods
local BOSS_RODS = {
    -- The shaft of a lance: goes through who it hits
    {name = "Lancewood", wood = "Lancewood", tint = {0.62, 0.3, 0.26, 1}, trait = function(power)
        return {damage = 1.1 ^ power}, {{form = "Bullet", param = "pierce", add = power}},
            {string.format("Bullets go through %d more", power)}
    end},
    -- Heavy volcanic glass: fewer, bigger hits
    {name = "Obsidian", wood = "Obsidian", tint = {0.42, 0.3, 0.52, 1}, trait = function(power)
        return {damage = 1.3 ^ power, cooldown = 1.15 ^ power}, nil, {}
    end},
    -- Sand a lightning strike melted into glass
    {name = "Fulgurite", wood = "Fulgurite", tint = {0.95, 0.88, 0.6, 1}, trait = function(power)
        local speed, range = 1.2 ^ power, 1.25 ^ power
        return {damage = 1.15 ^ power}, {{form = "Bullet", param = "speed", mult = speed}, {param = "chainRange", mult = range, when = "chainTargets"}},
            {string.format("Bullets fly %d%% faster", math.floor((speed - 1) * 100 + 0.5)),
                string.format("Lightning jumps %d%% further", math.floor((range - 1) * 100 + 0.5))}
    end},
    {name = "PhoenixFeather", wood = "Phoenix Feather", tint = {0.55, 0.8, 1, 1}, trait = function(power)
        local speed = 1.15 ^ power
        return {damage = 1.1 ^ power, manaCost = 0.88 ^ power}, {{form = "Bullet", param = "speed", mult = speed}},
            {string.format("Bullets fly %d%% faster", math.floor((speed - 1) * 100 + 0.5))}
    end},
    {name = "Toadbone", wood = "Toadbone", tint = {0.86, 0.88, 0.68, 1}, trait = function(power)
        local time = 1.3 ^ power
        return {damage = 1.2 ^ power}, {{param = "poisonTime", mult = time, when = "poisonDps"}},
            {string.format("Poison lasts %d%% longer", math.floor((time - 1) * 100 + 0.5))}
    end},
}
for i, rod in ipairs(BOSS_RODS) do
    for power, size in ipairs({{kind = "rod", prefix = "", word = ""}, {kind = "largeRod", prefix = "Large", word = "Large "}}) do
        local bonus, spells, text = rod.trait(power)
        registerItem(size.prefix .. rod.name .. "Rod", {displayName = size.word .. rod.wood .. " Rod", icon = size.kind, tint = rod.tint, spriteIcon = true,
            part = {kind = size.kind, wood = rod.wood, tint = rod.tint, bonus = bonus, spells = spells, text = text}})
    end
end

local BOSS_MOTES = {
    {name = "Banner", tint = {0.85, 0.25, 0.25, 1}, wand = {damage = 1.1, knockback = 0.5}, staff = {damage = 1.18, knockback = 1}},
    {name = "Radiant", tint = {1, 0.85, 1, 1}, wand = {complexity = 6, manaCost = 0.92}, staff = {complexity = 12, manaCost = 0.85}},
    {name = "Ember", tint = {1, 0.5, 0.2, 1}, wand = {damage = 1.15, manaCost = 1.2}, staff = {damage = 1.25, manaCost = 1.35}},
    {name = "Storm", tint = {1, 0.92, 0.4, 1}, wand = {cooldown = 0.65}, staff = {cooldown = 0.45}},
    {name = "Rime", tint = {0.6, 0.88, 1, 1}, wand = {manaCost = 0.75}, staff = {manaCost = 0.55}},
    -- A bit of the storm's and the phoenix's, for a tool that does both
    {name = "Venom", tint = {0.6, 0.9, 0.3, 1}, wand = {cooldown = 0.83, manaCost = 0.88}, staff = {cooldown = 0.7, manaCost = 0.77}},
}
for i, mote in ipairs(BOSS_MOTES) do
    registerItem(mote.name .. "Mote", {displayName = mote.name .. " Mote", icon = "mote", tint = mote.tint, spriteIcon = true,
        part = {kind = "mote", tint = mote.tint, bonus = mote.wand, staffBonus = mote.staff}})
end

-- Motes: a spark of wood or metal that circles the core of a wand or staff, one per material(they took the place of
-- wand caps and staff tips, see ITEM_RENAMES). On a staff it does twice what it does on a wand(staffBonus)
local MOTES = {
    {name = "Wooden", tint = {0.78, 0.58, 0.38, 1}, wand = {}, staff = {}, enemyLevels = {1, 7}},
    {name = "Copper", tint = {0.95, 0.6, 0.35, 1}, wand = {cooldown = 0.9}, staff = {cooldown = 0.8}, bar = "CopperBar", tier = 2, enemyLevels = {3, 12}},
    {name = "Iron", tint = {0.8, 0.8, 0.86, 1}, wand = {knockback = 0.5}, staff = {knockback = 1}, bar = "IronBar", tier = 3, enemyLevels = {7, 18}},
    {name = "Gold", tint = {1, 0.84, 0.3, 1}, wand = {manaCost = 0.85}, staff = {manaCost = 0.7}, bar = "GoldBar", tier = 4, enemyLevels = {12}},
}
for i, mote in ipairs(MOTES) do
    registerItem(mote.name .. "Mote", {displayName = mote.name .. " Mote", icon = "mote", tint = mote.tint,
        recipes = madeOf(mote, 3),
        part = {kind = "mote", enemyLevels = mote.enemyLevels, bonus = mote.wand, staffBonus = mote.staff}})
end
