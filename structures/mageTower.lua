-- A mage tower on the surface: three floors of stone bricks with apprentice mages on every floor, a stairwell of ledges
-- on the right to hop up through, and at the top an iron chest and a glyph wall that teaches a rune
-- Rare, about one every 800 tiles, and placed before camps where both would fit(see world_utils/structures)
registerStructure("MageTower", {
    title = "mage tower",
    where = "surface",
    cell = 800,
    chance = 0.95,
    priority = 2,
    ground = 20,        -- The ground floor sits on the surface
    maxSlope = 3,
    -- B stone bricks, b ledges in the stairwell, T torch, G glyph wall, C chest, z a mage, d foundation, . air,
    -- , air inside with a brick wall behind it(backWall)
    blueprint = {
        "B.B.B.B.B.B",
        "BBBBBBBBBBB",
        "B,,,,,,,,,B",
        "BT,,,,,,,,B",
        "G,,,,,,,,,B",
        "B,,,,,,,,,B",
        "B,C,,z,,,,B",
        "BBBBBBB,,,B",
        "B,,,,,,b,,B",
        "BT,,,,,,,,B",
        "B,,,,,,,,bB",
        "B,,,,,,,,,B",
        "B,,z,z,,,,B",
        "BBBBBBB,,,B",
        "B,,,,,,b,,B",
        "BT,,,,,,,,B",
        "B,,,,,,,,bB",
        ".,,,,,,,,,B",
        ".,,z,,,,,,B",
        "BBBBBBBBBBB",
        "ddddddddddd",
        "ddddddddddd",
        "ddddddddddd",
    },
    legend = {
        ["."] = false,
        [","] = false,
        ["B"] = "StoneBricks",
        ["b"] = "StoneBricks",
        ["T"] = "Torch",
        ["G"] = {glyph = true},
        ["C"] = {chest = "IronChest"},
        ["z"] = {guard = true},
        ["d"] = "Dirt",
    },
    backWall = {[","] = true, ["z"] = true, ["C"] = true, ["T"] = true},  -- Cells with the brick wall behind them
    backWallTile = "stoneBricks",
    guards = {{"ApprenticeMage", 1}},
    -- A tower always gives one wand part and one trinket or focus(they are rare, a tower is worth the climb),
    -- further out the focuses come up more and gold is surer. The mages' own supplies are on top: scrolls, dust and ink,
    -- sometimes one of their tomes
    loot = {
        {
            levels = {1, 5},
            always = {{"Torch", 6, 10}, {"IronBar", 3, 6}, {"GoldBar", 1, 2, 0.3}},
            pools = {
                {{"IronCore", 1, 1, 2}, {"IronMote", 1, 1, 5}},
                {{"GlassLens", 1, 1, 3}, {"Prism", 1, 1, 2}, {"EmberFocus", 1, 1, 1}, {"LancerFocus", 1, 1, 1},
                    {"ArcaneFocus", 1, 1, 1}, {"ScholarsLens", 1, 1, 2}, {"StillwaterPendant", 1, 1, 2}},
                {{"BlankScroll", 2, 4, 3}, {"ArcaneDust", 2, 4, 3}, {"ArcaneInk", 1, 2, 2}},
                {chance = 0.2, {"WardingTome", 1, 1, 1}},
            },
        },
        {
            levels = {6},
            always = {{"Torch", 6, 10}, {"IronBar", 4, 8}, {"GoldBar", 1, 3, 0.6}},
            pools = {
                {{"IronCore", 1, 1, 2}, {"IronMote", 1, 1, 2}, {"GoldMote", 1, 1, 1}},
                {{"GlassLens", 1, 1, 2}, {"Prism", 1, 1, 2}, {"EmberFocus", 1, 1, 2}, {"LancerFocus", 1, 1, 2},
                    {"ArcaneFocus", 1, 1, 2}, {"ScholarsLens", 1, 1, 2}, {"StillwaterPendant", 1, 1, 2}},
                {{"BlankScroll", 3, 5, 2}, {"ArcaneDust", 3, 6, 3}, {"ArcaneInk", 2, 3, 3}},
                {chance = 0.25, {"WardingTome", 1, 1, 1}, {"ArcaneTome", 1, 1, 2}, {"SiphonFocus", 1, 1, 1}},
                {chance = 0.25, {"GlassLens", 1, 1, 1}, {"Prism", 1, 1, 1}, {"Feather", 1, 1, 1}, {"SandHourglass", 1, 1, 1}},
            },
        },
    },
})
