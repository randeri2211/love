-- A slime pit underground: a cave pocket with six slimes in it, an ore vein in its walls and floor, and
-- the chest of someone who dug too far
-- Copper higher up, iron deeper down, the ore is most of the reward(see world_utils/structures)
registerStructure("SlimePit", {
    title = "slime pit",
    where = "cave",
    cell = 250,
    chance = 0.75,
    priority = 1,
    depth = {25, 100},
    -- . air, S stone, o ore, z a slime, C chest, T a torch the miner left, a space keeps what the world has
    blueprint = {
        "      ..........      ",
        "   ................   ",
        "  ..................  ",
        " .................... ",
        "......................",
        "o....................o",
        "oo.zT.z..zC.z..zT.z.oo",
        "SoSSSSSSSSoSSSSSSSSoSS",
        " SSoSSSSSSSSSSSSSoSSS ",
    },
    legend = {
        ["."] = false,
        ["S"] = "Stone",
        ["o"] = {ore = true},
        ["z"] = {guard = true},
        ["C"] = {chest = "WoodenChest"},
        ["T"] = "Torch",
    },
    ore = function(depth)
        return depth < 70 and "CopperOre" or "IronOre"
    end,
    guards = {{"SmallSlime", 3}, {"Slime", 4}, {"BigSlime", 2}},
    -- What a miner would carry and what the slimes and bats left. The Slime Core only further out, near spawn it would
    -- open iron before copper(slimes drop it too, rarely)
    loot = {
        {
            levels = {1, 3},
            always = {{"Torch", 3, 6}, {"SlimeGel", 3, 6}, {"CopperBar", 1, 3, 0.4}},
            pools = {
                {chance = 0.6, {"SlimeInk", 1, 3, 3}, {"BatWing", 2, 4, 2}, {"GelRing", 1, 1, 2}, {"EchoCharm", 1, 1, 1},
                    {"ProspectorsLoupe", 1, 1, 2}},
            },
        },
        {
            levels = {4},
            always = {{"Torch", 4, 8}, {"SlimeGel", 5, 10}, {"IronBar", 1, 3, 0.5}},
            pools = {
                {chance = 0.75, {"BoneInk", 1, 3, 3}, {"BatWing", 3, 5, 2}, {"GelRing", 1, 1, 2}, {"EchoCharm", 1, 1, 2},
                    {"ProspectorsLoupe", 1, 1, 2}, {"SlimeCore", 1, 1, 1}},
            },
        },
    },
})
