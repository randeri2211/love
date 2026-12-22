local Structures = require "world_utils.structures"

-- A castle in the plains(see docs/game-design: Bosses), an optional stop between the unicorn and the golem: two floors
-- held by zombie knights in pairs, a shield in front and a lance behind(see entities/castleKnights). Once every guard is dead the
-- gate into the hall opens(see blocks/lairGate), where the Knight Lord sits on his throne(see blocks/throne). Its glyph
-- wall teaches Block once he is beaten
local FOOT = {0, 61}    -- The blueprint columns that stand on the ground

registerStructure("KnightCastle", {
    title = "castle",
    where = "surface",
    cell = CASTLE_CELL,
    chance = 1,                 -- Every cell with plains in it has one(see find)
    priority = 2.2,             -- After the lairs, before mage towers and camps
    version = 6,                -- Worlds from before it dont get them
    away = CASTLE_AWAY,
    ground = 22,                -- Its floor sits on the surface
    minLevel = CASTLE_LEVEL,
    find = function(def, cell, seed, settings)
        return Structures.flattest(def, cell, seed, settings, "Plains", FOOT)
    end,
    -- B castle stone, i a ledge to climb by, l a sconce, b a banner, S a shield knight, L a lancer, z an archer, H the gate
    -- into the hall(sealed again during the fight), T the throne, G the glyph wall, C a chest, s the ground outside
    -- the way in, . air outside(cut through any hill), , air inside with the stone wall behind it. Stone fills down to the ground
    blueprint = {
        "  B B B B                                             B B B B   ",
        "  BBBBBBBB                                            BBBBBBBB  ",
        "  B,,,,,,B                                            B,,,,,,B  ",
        "  B,,l,,,B                                            B,,,,,,B  ",
        "  B,,,,,,B                                            B,,,,,,B  ",
        "  B,,,,,,B                                            B,,,,,,B  ",
        "  BC,,,,,BBB  BB  BB  BB  BB  BB  BB  BB  BB  BB  BB  B,,,,,,B  ",
        "  BBB,,,BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB,,,,,,B  ",
        "  B,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,B,,,,,,,,,,,,,,,,,,,,,,,,,,B  ",
        "  B,,,,,,,,,,,,,,,,,,,,,b,,,,,,,,,B,,,,,,,,,,,,,,,,,,,,,,,,,,B  ",
        "  B,,,,,l,,,,,,,,,l,,,,,,,,,,l,,,,B,,,,,,,,,,,,,,,,,,,,,,,,,,B  ",
        "  Bii,,,,,,,,,,,,,,,,,,,,,,,,,,,,,B,,,,,,b,,,,,,,b,,,,,,,b,,,B  ",
        "  B,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,B,,,,,,,,,,,,,,,,,,,,,,,,,,B  ",
        "  B,,,,,,C,,L,S,,,,,,,,,,,,,,,z,,,B,,,,,,,,,,,,,,,,,,,,,,,,,,B  ",
        "  BBBBBBBBBBBBBBBBBBB,,,,,BBBBBBBBB,,,,,,,,,,,,,,,,,,,,,,,,,,B  ",
        "..B,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,B,,l,,,,,,,l,,,,,,,l,,,,,,,B  ",
        "..B,,,,,,,,b,,,,,,,,,,,,,,,,,,,,,,B,,,,,,,,,,,,,,,,,,,,,,,,,,B  ",
        "..B,,,l,,,,,,,,,,,,l,,,,ii,,,,,l,,B,,,,,,,,,,,,,,,,,,,,,,,,,,B  ",
        "..,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,H,,,,,,,,,,,,,,,,,,,,,,,,,,G  ",
        "..,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,H,,,,,,,,,,,,,,,,,,,,,,,,,,B  ",
        "..,,,,,,,,,,,,S,L,,,,,,,,,,,S,L,,,H,,,,,,,,,,,,,,,,,,,,,T,,,,B  ",
        "ssBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB  ",
    },
    legend = {
        ["."] = false,
        [","] = false,
        ["B"] = "CastleStone",
        ["i"] = "CastleStone",
        ["l"] = "CastleSconce",
        ["b"] = "CastleBanner",
        ["s"] = "Dirt",
        ["H"] = {gate = true},
        ["G"] = {glyph = true},
        ["T"] = {throne = true},
        ["S"] = {guard = "ShieldKnight"},
        ["L"] = {guard = "LanceKnight"},
        ["z"] = {guard = true},
        ["C"] = {chest = "IronChest"},
    },
    backWall = {[","] = true, ["T"] = true, ["S"] = true, ["L"] = true, ["z"] = true, ["C"] = true, ["H"] = true,
        ["i"] = true, ["l"] = true, ["b"] = true},
    fill = {["B"] = "CastleStone", ["s"] = "Dirt"},
    backWallTile = "castleStone",
    guards = {{"SkeletonArcher", 1}},
    -- The knights' armory: iron and gold, now and then a shield, a focus or a trinket. No arcanite, that is the golem's
    loot = {
        {
            levels = {1},
            always = {{"IronBar", 4, 8}, {"GoldBar", 2, 5}, {"Torch", 6, 10}},
            pools = {
                {{"GoldMote", 1, 1, 2}, {"GoldCore", 1, 1, 1}, {"IronShield", 1, 1, 2}, {"IronCore", 1, 1, 2}},
                {chance = 0.6, {"LancerFocus", 1, 1, 2}, {"EmberFocus", 1, 1, 1}, {"ArcaneFocus", 1, 1, 1}, {"MagpieCharm", 1, 1, 1},
                    {"ProspectorsLoupe", 1, 1, 1}, {"ScholarsLens", 1, 1, 1}},
                {chance = 0.5, {"BlankScroll", 2, 5, 2}, {"ArcaneInk", 1, 3, 1}, {"CuredFlesh", 2, 5, 2}},
            },
        },
    },
    glyph = "Block",
    boss = "KnightLord",
})
