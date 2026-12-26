-- Dark hard stone far down, wide caverns and more ore
registerBiome("Deep", {
    kind = "underground",
    music = "deep",     -- See world_utils/music
    fromDepth = DEEP_DEPTH,
    blocks = {stone = "Deepstone"},
    -- Caves(see world_utils/caveNetwork): hubs, the tunnels and tendrils between them, entrances and small pockets
    caves = {startDepth = 0, hubChance = 0.75, hubSize = {12, 21}, tunnelWidth = {3, 5}, tendrils = 3, entranceChance = 0, pockets = 0.78},
})
