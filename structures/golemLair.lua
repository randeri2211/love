-- The Magma Golem's lair(see docs/game-design: Bosses), the second boss: an unbreakable basalt hall in the deep layer,
-- with pools of magma in its floor. Its altar summons the golem with a Molten Heart, and its glyph wall teaches Fire once
-- the golem is beaten(never taught anywhere else, see Structures.bossRunes). The way in is on the right, from a small
-- landing the player digs or falls into. A Molten Heart says where the nearest one is(see items/materials)
registerStructure("GolemLair", {
    title = "golem lair",
    where = "cave",
    cell = GOLEM_LAIR_CELL,
    chance = 1,
    priority = 3,
    version = 3,                -- Worlds from before it dont get them
    depth = {DEEP_DEPTH + 20, DEEP_DEPTH + 60},     -- Past the wobble of the deep layer's top
    -- L basalt, M magma, m magma in the walls and roof that only lights the hall(only M erupts, see entities/magmaGolem),
    -- G the glyph wall(sealed until the golem is beaten), A the summoning altar, D the way in(sealed
    -- during the fight), . air outside, , air inside with the basalt wall behind it
    blueprint = {
        "LLLLLmmLLLLLmmLLLLLLLLLLLmmLLLLLmmLLLLLL    ",
        "L,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,L    ",
        "L,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,L    ",
        "m,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,m    ",
        "m,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,m    ",
        "L,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,L... ",
        "L,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,L....",
        "L,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,D....",
        "G,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,D....",
        "L,,,,,,,,,,,,,,,,,,A,,,,,,,,,,,,,,,,,,,D....",
        "LLLLLMMMLLLLMMMLLLLLLLLLMMMLLLLMMMLLLLLLLLLL",
        "LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL",
    },
    -- The shapes new worlds have(see layouts in world_utils/structures)
    layouts = {
        -- A jagged dome with magma in its roof
        {blueprint = {
            "              LLLLLLLLLLLLL                 ",
            "         LLLLLm,,,,,,,L,,,LLLLL             ",
            "        LL,,,L,,,,,,,,m,,,,LL,LLLL          ",
            "     LLLL,,,,L,,,,,,,,,,,,,Lm,,,,L          ",
            "    LL,mL,,,,L,,,,,,,,,,,,,L,,,,,LLL        ",
            "   LL,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,LL       ",
            "  LL,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,LL      ",
            "  L,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,L      ",
            "LLL,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,LLL    ",
            "L,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,L    ",
            "L,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,L    ",
            "m,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,m    ",
            "m,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,m    ",
            "L,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,L... ",
            "L,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,L....",
            "L,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,D....",
            "G,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,D....",
            "L,,,,,,,,,,,,,,,,,,A,,,,,,,,,,,,,,,,,,,D....",
            "LLLLLMMMLLLLMMMLLLLLLLLLMMMLLLLMMMLLLLLLLLLL",
            "LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL",
        }},
    },
    legend = {
        ["."] = false,
        [","] = false,
        ["L"] = "LairBasalt",
        ["M"] = "Magma",
        ["m"] = "Magma",
        ["G"] = {glyph = true},
        ["A"] = {altar = true},
        ["D"] = {door = true},
    },
    backWall = {[","] = true, ["A"] = true},
    backWallTile = "lairBasalt",
    guards = {},
    glyph = "Fire",
    boss = "MagmaGolem",
    summon = "MoltenHeart",
})
