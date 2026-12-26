-- Low flat mud with pools of bog that slow whoever wades in, drooping willows, reeds and a lot of rain
registerBiome("Marsh", {
    kind = "surface",
    music = "marsh",    -- By day, see world_utils/music
    weight = 3,
    drizzle = 0.6,              -- How often it rains here while the rest of the world is clear(see world_utils/weather)
    terrain = {baseRow = 0, hillHeight = 4, roughness = 0.7},
    blocks = {top = "MossyMud", filler = "Mud", fillerDepth = DIRT_DEPTH + 2, stone = "Stone"},
    -- Pools in its flat stretches(see Generator.poolDepth): the block at the top, the one under it, how common(0 to 1, lower is more)
    pools = {top = "Bog", deep = "DeepBog", threshold = 0.56},
    -- Caves(see world_utils/caveNetwork), few entrances: the ground is too soft
    caves = {startDepth = CAVE_START_DEPTH + 2, hubChance = 0.5, hubSize = {7.5, 12}, tunnelWidth = {2, 4}, tendrils = 2, entranceChance = 0.25, pockets = 0.82},
    flora = {tree = "Willow", treeChance = 0.5, plant = "Reeds", plantChance = 0.45},
    -- The sky and the trees behind it, far to near(see biomes/plains)
    background = {
        folder = "marsh",
        layers = {
            {file = "far", parallax = 0.1, rise = 110, baseline = 70},
            {file = "middle", parallax = 0.25, rise = 40, baseline = 60},
            {file = "near", parallax = 0.45, rise = -10, baseline = 40},
        },
    },
})
