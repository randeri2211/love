local Generator = require "world_utils.generator"
local Biomes = require "world_utils.biomes"

-- The Ice Phoenix's fortress(see docs/game-design: Bosses): a tower of unbreakable ice in the tundra, its ledges winding
-- up from side to side past guards and chests, and the hall with the altar on top. The gate into the hall opens once
-- every guard is dead(see blocks/lairGate). A Frozen Egg calls the phoenix, and says where the nearest fortress is(see
-- items/materials). Its glyph wall teaches Frost once the phoenix is beaten
local STEP = 6          -- Columns between the spots looked at for it
local FOOT = {8, 36}    -- The blueprint columns that stand on the ground

registerStructure("PhoenixFortress", {
    title = "frozen fortress",
    where = "surface",
    cell = FORTRESS_CELL,
    chance = 1,                 -- Every cell with tundra in it has one(see find)
    priority = 2.5,             -- After the unicorn's lair, before mage towers and camps
    version = 4,                -- Worlds from before it dont get them
    ground = 50,                -- The tower's floor sits on the surface
    minLevel = PHOENIX_GUARD_LEVEL,
    find = function(def, cell, seed, settings)
        -- The flattest spot of the cell's tundra, so its doors arent buried in a hill or high over a valley
        -- Kept off the cell edges like the unicorn's lair
        local w = #def.blueprint[1]
        local best, bestSlope = nil, math.huge
        for tx = cell * def.cell + w, (cell + 1) * def.cell - w * 2, STEP do
            local center = tx + math.floor(w / 2)
            if math.abs(center) >= STRUCTURE_SPAWN_CLEAR and Biomes.surface(center, seed, settings).name == "Snow" then
                local ground = Generator.surfaceRow(center, seed, settings)
                local slope = 0
                for column = tx + FOOT[1], tx + FOOT[2], 4 do
                    slope = math.max(slope, math.abs(Generator.surfaceRow(column, seed, settings) - ground))
                end
                if slope < bestSlope then
                    best, bestSlope = tx, slope
                end
            end
        end
        return best
    end,
    -- I ice, l ice with a light in it, c a crystal that lights the room, i a ledge to climb by, H the gate into the hall(and the way in, sealed during the
    -- fight), G the glyph wall, A the summoning altar, z a guard, C and K chests, s the snow outside the doors,
    -- . air outside(cut through any hill), , air inside with the ice wall behind it. Ice fills down to the ground under
    -- the tower, dirt under the snow
    blueprint = {
        "II..II..II..II..II..II..II..II..II..II..II..",
        "IIIIIIllIIIIIIllIIIIIIIIIIIIllIIIIIIllIIIIII",
        "I,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,I",
        "I,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,I",
        "I,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,I",
        "I,,,c,,,,,,,c,,,,,,,,,,,,,,,,,,c,,,,,,,c,,,I",
        "l,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,l",
        "I,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,I",
        "I,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,I",
        "I,,,,,,,c,,,,,,,,c,,,,,,,,c,,,,,,,,c,,,,,,,I",
        "I,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,I",
        "G,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,I",
        "I,,,,,,,,,,,,,,,,,,,,A,,,,,,,,,,,,,,,,,,,,,I",
        "IIIIIIIIIIIIIIIIIIIIIIIIIIIHHHHIIIIIIIIIIIII",
        "        IIIIII,,,,,,,,,,,,,,,,,IIIIII       ",
        "           III,,,,c,,,,,,,c,,,,III          ",
        "             l,,,,,,,,,,,,,,,iiI            ",
        "             I,,,,,,,,,,,,,,,,,I            ",
        "             I,,,,,,z,,,,z,,,K,I            ",
        "             I,,,,IIIIIIIIIIIIII            ",
        "             I,,,,,,,,,,,,,,,,,I            ",
        "             I,,,,c,,,,,,,c,,,,I            ",
        "             Iii,,,,,,,,,,,,,,,l            ",
        "             I,,,,,,,,,,,,,,,,,I            ",
        "             I,,C,,z,,,z,,,,,,,I            ",
        "             IIIIIIIIIIIIII,,,,I            ",
        "             I,,,,,,,,,,,,,,,,,I            ",
        "             I,,,,c,,,,,,,c,,,,I            ",
        "             l,,,,,,,,,,,,,,,iiI            ",
        "             I,,,,,,,,,,,,,,,,,I            ",
        "             I,,,,,,,,z,,,,z,,,I            ",
        "             I,,,,IIIIIIIIIIIIII            ",
        "             I,,,,,,,,,,,,,,,,,I            ",
        "             I,,,,c,,,,,,,c,,,,I            ",
        "             Iii,,,,,,,,,,,,,,,l            ",
        "             I,,,,,,,,,,,,,,,,,I            ",
        "             I,,C,,,z,,,z,,,,,,I            ",
        "             IIIIIIIIIIIIII,,,,I            ",
        "             I,,,,,,,,,,,,,,,,,I            ",
        "             I,,,,c,,,,,,,c,,,,I            ",
        "             l,,,,,,,,,,,,,,,iiI            ",
        "             I,,,,,,,,,,,,,,,,,I            ",
        "             I,,,,,,,,,,z,,,,,,I            ",
        "             I,,,,IIIIIIIIIIIIII            ",
        "        .....I,,,,,,,,,,,,,,,,,I.....       ",
        "        .....I,,,,c,,,,,,,c,,,,I.....       ",
        "        .....,ii,,,,,,,,,,,,,,,,.....       ",
        "        .....,,,,,,,,,,,,,,,,,,,.....       ",
        "        .....,,,,,,,,,,,,,,,,,,,.....       ",
        "        sssssIIIIIIIIIIIIIIIIIIIsssss       ",
    },
    legend = {
        ["."] = false,
        [","] = false,
        ["I"] = "LairIce",
        ["i"] = "LairIce",
        ["l"] = "LairIceLamp",
        ["c"] = "LairCrystal",
        ["s"] = "Snow",
        ["H"] = {gate = true},
        ["G"] = {glyph = true},
        ["A"] = {altar = true},
        ["z"] = {guard = true},
        ["C"] = {chest = "IronChest"},
        ["K"] = {chest = "ArcaniteChest"},
    },
    backWall = {[","] = true, ["A"] = true, ["z"] = true, ["C"] = true, ["K"] = true, ["H"] = true, ["i"] = true, ["c"] = true},
    fill = {["I"] = "LairIce", ["s"] = "Dirt"},
    backWallTile = "lairIce",
    guards = {{"FrostbittenZombie", 4}, {"ApprenticeMage", 3}, {"SkeletonArcher", 2}},
    -- Supplies for the fight ahead: arcanite for the summoning, ink and scrolls, now and then a gold part
    loot = {
        {
            levels = {1},
            always = {{"ArcaniteBar", 1, 3}, {"GoldBar", 2, 4}, {"Egg", 1, 2, 0.6}, {"RimeShard", 2, 5}},
            pools = {
                {{"GoldMote", 1, 1, 2}, {"GoldCore", 1, 1, 1}, {"ArcaneDust", 4, 8, 3}, {"BlankScroll", 2, 4, 3}},
                {chance = 0.5, {"EmberFocus", 1, 1, 2}, {"LancerFocus", 1, 1, 1}, {"ArcaneFocus", 1, 1, 1}, {"Prism", 1, 1, 1},
                    {"GlassLens", 1, 1, 1}},
            },
        },
    },
    glyph = "Frost",
    boss = "IcePhoenix",
    summon = "FrozenEgg",
})
