-- The stone under every surface biome, from UNDERGROUND_DEPTH down to the deep layer
registerBiome("Caves", {
    kind = "underground",
    fromDepth = UNDERGROUND_DEPTH,      -- Tiles under the surface where this layer starts
    blocks = {stone = "Stone"},
    -- Caves(see world_utils/caveNetwork): hubs, the tunnels and tendrils between them, entrances and small pockets
    caves = {startDepth = 0, hubChance = 0.7, hubSize = {9, 16}, tunnelWidth = {2.5, 4.5}, tendrils = 3, entranceChance = 0, pockets = 0.8},
})
