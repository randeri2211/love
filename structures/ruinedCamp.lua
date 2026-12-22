-- A ruined camp on the surface: broken stone walls, a thatched shelter open at the sides over a campfire, a wooden chest, three guards
-- The everyday structure, about one every 250 tiles(see world_utils/structures)
registerStructure("RuinedCamp", {
    title = "ruined camp",
    where = "surface",
    cell = 250,
    chance = 0.95,
    priority = 1,
    ground = 6,         -- The stone floor sits on the surface
    maxSlope = 4,       -- The foundation fills dips under the floor, the air rows clear bumps over it
    -- # cracked walls(some missing), B the floor, ^ thatch, | posts, w the plank wall behind it, F campfire, C chest, z a
    -- guard, y one under the roof, k crates, b a bedroll, o bones, d foundation, of the ground around it
    -- S walls that all still stand, P planks, f and e a campfire and a bedroll in the open, T a torch
    -- . air(clears trees and hills inside), a space keeps what the world has
    blueprint = {
        ".#.............#.",
        ".#...^^^^^^^^..#.",
        "##...|wwwwww|..##",
        "##...|wwwwww|..##",
        "##kzC|bywFwo|z.##",
        "BBBBBBBBBBBBBBBBB",
        "ddddddddddddddddd",
        "ddddddddddddddddd",
        "ddddddddddddddddd",
        "ddddddddddddddddd",
    },
    -- The shapes new worlds have(see layouts in world_utils/structures)
    layouts = {
        -- A house of two floors with half its wall gone, the chest upstairs
        {ground = 12, blueprint = {
            ".......^^^...........",
            ".....^^^w^^^.........",
            "...^^^wwwww^^^.......",
            "...SwwwwwwwwwS.......",
            "...Swwwwwwwww........",
            "...SCkwywwwww........",
            "...SPPPPPPPww........",
            "...wwwwwwwwww........",
            "...wwwwwwwwPP........",
            ".#.wwwwwwwwww....#...",
            "##zwwFwwbwwkw..z.##..",
            "BBBBBBBBBBBBBBBBBBBBB",
            "ddddddddddddddddddddd",
            "ddddddddddddddddddddd",
            "ddddddddddddddddddddd",
            "ddddddddddddddddddddd",
        }},
        -- A lookout on stilts, the chest up in it, and a shelter next to it
        {ground = 14, blueprint = {
            "...^^^^^................",
            "..^^^^^^^...............",
            "...|...|................",
            "...|...|................",
            "...|Cz.|................",
            "..PPPPPPP...............",
            "...|...|................",
            "...|...|.PP.............",
            "...|...|..|......^^^....",
            "...|...|..|.....^^^^^^..",
            "...|...|..|PP...|ww^^^^.",
            ".#.|...|..|.|...|www^^^#",
            "##.|k.k|z.|.|f..|bywo^##",
            "BBBBBBBBBBBBBBBBBBBBBBBB",
            "dddddddddddddddddddddddd",
            "dddddddddddddddddddddddd",
            "dddddddddddddddddddddddd",
            "dddddddddddddddddddddddd",
        }},
        -- What is left of a tower, a hole in the floor leads down to the cellar with the chest
        {ground = 7, blueprint = {
            "................#...#....",
            ".#..............SwwwS....",
            ".#..............Swwww....",
            ".##....^^^^^^...SwwwS....",
            ".##....|..|.....wwwwS#...",
            "###.z..|fe|.....wywkS##..",
            "BBBBBBBBBBB..BBBBBBBBBBBB",
            "ddddddBwwwwwwwwwwwwBddddd",
            "ddddddBwwwwwwwwwwwwBddddd",
            "ddddddBwwwwPwwwwwwwBddddd",
            "ddddddBCkwwwwwTywowBddddd",
            "ddddddBBBBBBBBBBBBBBddddd",
            "ddddddddddddddddddddddddd",
        }},
    },
    mirror = {},
    legend = {
        ["."] = false,
        ["#"] = "CrackedStoneBricks",
        ["B"] = "StoneBricks",
        ["^"] = "CampThatch",
        ["|"] = "CampPost",
        ["w"] = false,
        ["S"] = "CrackedStoneBricks",
        ["P"] = "Planks",
        ["f"] = "Campfire",
        ["e"] = "CampBedroll",
        ["T"] = "Torch",
        ["k"] = "CampCrates",
        ["b"] = "CampBedroll",
        ["o"] = "CampBones",
        ["F"] = "Campfire",
        ["C"] = {chest = "WoodenChest"},
        ["z"] = {guard = true},
        ["y"] = {guard = true},
        ["d"] = {filler = true},
    },
    decays = {["#"] = 0.35, ["^"] = 0.12},
    backWall = {["w"] = true, ["b"] = true, ["y"] = true, ["F"] = true, ["o"] = true, ["C"] = true,
        ["k"] = true, ["T"] = true},
    backWallTile = "planks",
    -- Zombies of the biome or skeleton archers
    guards = {
        default = {{"Zombie", 3}, {"SkeletonArcher", 2}},
        Desert = {{"ScorchedZombie", 3}, {"SkeletonArcher", 2}},
        Snow = {{"FrostbittenZombie", 3}, {"SkeletonArcher", 2}},
        Marsh = {{"RottingZombie", 3}, {"SkeletonArcher", 2}},
    },
    -- A step ahead of the player but not past the forge: near spawn no core and no iron(they would open iron before the
    -- player smelts copper), further out copper gear, then iron gear. Each band has something to use, something to
    -- wear or hold about half the time, and what the biome's own charm is made of
    loot = {
        {
            levels = {1, 4},
            always = {{"Torch", 4, 8}, {"OakWood", 5, 12, 0.6}, {"CopperBar", 2, 5, 0.7}},
            pools = {
                {{"Bone", 2, 4, 3}, {"SlimeInk", 1, 2, 3}, {"PlantFiber", 4, 8, 2}, {"BlankScroll", 1, 2, 2}, {"BatWing", 2, 4, 1}},
                {chance = 0.6, {"CopperMote", 1, 1, 3}, {"Feather", 1, 1, 2}, {"WoodenShield", 1, 1, 2}, {"GelRing", 1, 1, 2},
                    {"MagpieCharm", 1, 1, 2}, {"SandHourglass", 1, 1, 1}, {"BoneHelmet", 1, 1, 1}, {"BoneBoots", 1, 1, 1}},
                {biomes = {Desert = true}, chance = 0.6, {"Cinder", 1, 3}},
                {biomes = {Snow = true}, chance = 0.6, {"RimeShard", 1, 3}},
                {biomes = {Marsh = true}, chance = 0.6, {"BlightShard", 1, 3}},
            },
        },
        {
            levels = {5, 9},
            always = {{"Torch", 6, 10}, {"CopperBar", 3, 6}, {"IronBar", 1, 3, 0.5}},
            pools = {
                {{"BoneInk", 1, 3, 3}, {"BlankScroll", 2, 3, 2}, {"CuredFlesh", 2, 4, 1}, {"BatWing", 2, 4, 1}, {"ArcaneDust", 1, 3, 1}},
                {chance = 0.75, {"CopperCore", 1, 1, 4}, {"CopperMote", 1, 1, 3}, {"CopperShield", 1, 1, 2}, {"Feather", 1, 1, 2},
                    {"SandHourglass", 1, 1, 2}, {"ThornCharm", 1, 1, 1}, {"DriftSeed", 1, 1, 2}, {"MagpieCharm", 1, 1, 1}, {"CopperHelmet", 1, 1, 1}, {"CopperBoots", 1, 1, 1}},
                {biomes = {Desert = true}, chance = 0.7, {"Cinder", 2, 4, 3}, {"CinderCharm", 1, 1, 1}},
                {biomes = {Snow = true}, chance = 0.7, {"RimeShard", 2, 4, 3}, {"RimeCharm", 1, 1, 1}},
                {biomes = {Marsh = true}, chance = 0.7, {"BlightShard", 2, 4, 3}, {"BlightCharm", 1, 1, 1}},
            },
        },
        {
            levels = {10},
            always = {{"Torch", 6, 10}, {"IronBar", 2, 5}, {"GoldBar", 1, 2, 0.35}},
            pools = {
                {{"BoneInk", 2, 4, 2}, {"ArcaneInk", 1, 2, 2}, {"BlankScroll", 2, 4, 2}, {"ArcaneDust", 2, 4, 2}},
                {chance = 0.75, {"IronMote", 1, 1, 3}, {"IronShield", 1, 1, 2}, {"GhoulCharm", 1, 1, 2}, {"DriftSeed", 1, 1, 2}, {"SandHourglass", 1, 1, 1},
                    {"Feather", 1, 1, 2}, {"IronHelmet", 1, 1, 1}, {"IronBoots", 1, 1, 1}},
                {biomes = {Desert = true}, chance = 0.7, {"Cinder", 3, 5, 2}, {"CinderCharm", 1, 1, 1}},
                {biomes = {Snow = true}, chance = 0.7, {"RimeShard", 3, 5, 2}, {"RimeCharm", 1, 1, 1}},
                {biomes = {Marsh = true}, chance = 0.7, {"BlightShard", 3, 5, 2}, {"BlightCharm", 1, 1, 1}},
            },
        },
    },
})
