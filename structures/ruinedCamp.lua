-- A ruined camp on the surface: broken stone walls, a plank lean-to over a campfire, a wooden chest, three guards
-- The everyday structure, about one every 250 tiles(see world_utils/structures)
registerStructure("RuinedCamp", {
    title = "ruined camp",
    where = "surface",
    cell = 250,
    chance = 0.95,
    priority = 1,
    ground = 6,         -- The stone floor sits on the surface
    maxSlope = 4,       -- The foundation fills dips under the floor, the air rows clear bumps over it
    -- # cracked walls(some missing), B the floor, P planks, F campfire, C chest, z a guard, d foundation
    -- . air(clears trees and hills inside), a space keeps what the world has
    blueprint = {
        ".#.............#.",
        ".#....PPPPPP...#.",
        "##...P......P..##",
        "##...P......P..##",
        "##.zCP.z.F..Pz.##",
        "BBBBBBBBBBBBBBBBB",
        "ddddddddddddddddd",
        "ddddddddddddddddd",
        "ddddddddddddddddd",
        "ddddddddddddddddd",
    },
    legend = {
        ["."] = false,
        ["#"] = "CrackedStoneBricks",
        ["B"] = "StoneBricks",
        ["P"] = "Planks",
        ["F"] = "Campfire",
        ["C"] = {chest = "WoodenChest"},
        ["z"] = {guard = true},
        ["d"] = "Dirt",
    },
    decays = {["#"] = 0.35, ["P"] = 0.15},
    -- Zombies of the biome or skeleton archers
    guards = {
        default = {{"Zombie", 3}, {"SkeletonArcher", 2}},
        Desert = {{"ScorchedZombie", 3}, {"SkeletonArcher", 2}},
        Snow = {{"FrostbittenZombie", 3}, {"SkeletonArcher", 2}},
    },
    -- Copper mostly, a step ahead of the player but not past the forge: near spawn no core(it would open iron before
    -- the player smelts copper), further out one in a pool with the charms
    loot = {
        {
            levels = {1, 4},
            always = {{"Torch", 4, 8}, {"OakWood", 5, 12, 0.6}, {"CopperBar", 2, 5, 0.6}},
            pools = {
                {chance = 0.6, {"CopperMote", 1, 1, 3}, {"SlimeInk", 1, 2, 3}, {"Feather", 1, 1, 2}, {"SandHourglass", 1, 1, 1}},
            },
        },
        {
            levels = {5},
            always = {{"Torch", 6, 10}, {"CopperBar", 3, 6}, {"IronBar", 1, 2, 0.4}},
            pools = {
                {chance = 0.8, {"CopperCore", 1, 1, 2}, {"CopperMote", 1, 1, 2}, {"BoneInk", 1, 2, 2}, {"Feather", 1, 1, 2},
                    {"SandHourglass", 1, 1, 2}},
            },
        },
    },
})
