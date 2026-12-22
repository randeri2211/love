-- A slime pit underground: a cave pocket with six slimes in it, an ore vein in its walls and floor, and
-- the chest of someone who dug too far, under what is left of their mine
-- Copper higher up, iron deeper down, the ore is most of the reward(see world_utils/structures)
registerStructure("SlimePit", {
    title = "slime pit",
    where = "cave",
    cell = 250,
    chance = 0.75,
    priority = 1,
    depth = {25, 100},
    -- . air, S stone, o ore, z a slime, C chest, T a torch the miner left, a space keeps what the world has
    -- v slime hanging from the ceiling, u a puddle of it, m and g glowing mushrooms, L and | the mine's beams, p a pickaxe
    blueprint = {
        "      SSSSoSSSSS      ",
        "   SSSv...v..v..SSS   ",
        "  SS.v..........v.SS  ",
        " SSv....LLLLLL....vSS ",
        "........|....|........",
        "o.......|....|.......o",
        "oomzTuzp|zCgz|uzTuzmoo",
        "SoSSSSSSSSoSSSSSSSSoSS",
        " SSoSSSSSSSSSSSSSoSSS ",
    },
    -- The shapes new worlds have(see layouts in world_utils/structures)
    layouts = {
        -- A winding shaft of three ledges, the chest at the bottom
        {blueprint = {
            "       SSoSSS       ",
            "    SSSSv..vSSS     ",
            "  SSSv........vSS   ",
            " SS.............SS  ",
            "................oS  ",
            "..u.z..m.z.......SS ",
            "SSSSSSSoSSSSS....oS ",
            " SSSSooSSSSv......S ",
            "  SSSv.......SS...S ",
            " SSv..............S ",
            " S................S ",
            " S.....zu....zTm..S ",
            " S....SSSSoSSSSSSSS ",
            " Soo...vSSSv..vSSSS ",
            " SS.............vSS ",
            " SSSS............SS ",
            "  SS.............SS ",
            "  Som.pzgCuz.u..moS ",
            "  SSSoSSSSSSoSSSSS  ",
            "    SSSoSSSoSSS     ",
        }},
        -- Two caverns joined by what is left of a mine
        {blueprint = {
            "     SSSSoSS                SSSSS     ",
            "   SSSv..v.SSS           SSSv..vSSS   ",
            "  SSv........vSSS     SSSSv.......SSo ",
            " SS............vSSSoSSSSv..........oS ",
            " S..............vLLLLLLv............S ",
            "................|....|................",
            "....uz..........|....|.....z.Cg.......",
            "om..SSSSS.......|....|....SSSSSS...m.o",
            "SSSSSSoSSSS.uz.g|z..p|zTz.SSSSSoSSSSSS",
            " SSSoSSSSSoSSSSSSSSSSSoSSSSSSSSSoSSSS ",
            "    SSSSS  SSSSoSSSSSSSS   SSSSSS     ",
        }},
        -- A round cavern, the chest up on the rock in its middle
        {blueprint = {
            "         SSSSoSSSSS         ",
            "      SSSSv......vSSSS      ",
            "    SSSv............vSSS    ",
            "   SSv................vSS   ",
            "  So....................oS  ",
            "  S........zgCz..........S  ",
            " SS........SSSSSS........SS ",
            " S.........vSooSv.........S ",
            "............SSSS............",
            "............LLLL............",
            "SSS...SSS...|..|...SSS...SSS",
            "oSS.........|..|.........SSo",
            "SSSS........|..|........SSSS",
            "SSSSSm.uz.z.|gp|T.z.zu.mSSSS",
            " SSoSSSSSSoSSSSSSSSoSSSSoSS ",
            "    SSSSoSSS   SSSSSoSS     ",
        }},
    },
    mirror = {},
    legend = {
        ["."] = false,
        ["S"] = "Stone",
        ["o"] = {ore = true},
        ["z"] = {guard = true},
        ["C"] = {chest = "WoodenChest"},
        ["T"] = "Torch",
        ["v"] = "SlimeDrip",
        ["u"] = "SlimePuddle",
        ["m"] = "SlimeShroom",
        ["g"] = "SlimeShroom",
        ["L"] = "MineLintel",
        ["|"] = "CampPost",
        ["p"] = "MinePick",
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
