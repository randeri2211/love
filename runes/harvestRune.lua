local Rune = require "runes.rune"

local HarvestRune = Rune:new("Harvest", "modifier", 2, 2, {1, 0.82, 0.35})
registerRune("Harvest", HarvestRune)
HarvestRune.lore = "It takes what is ready and always puts something back."    -- A line of lore, the grimoire shows it

-- A sickle: a wide blade and its handle
HarvestRune.glyph = {
    {"line", -0.75, -0.1, -0.6, -0.6, -0.1, -0.85, 0.45, -0.7, 0.75, -0.2, 0.6, 0.25, 0.25, 0.4},
    {"line", 0.25, 0.4, -0.1, 0.9},
}

-- Ripe crops it touches are picked and planted again(see blocks/cropBlock and magic/tending), more runes give more
HarvestRune.effects = {
    Self = false, Block = false, Trap = false,
    default = function(params)
        params.harvest = params.harvest + 1
    end,
}

return HarvestRune
