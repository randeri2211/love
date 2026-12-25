local Rune = require "runes.rune"

local GrowRune = Rune:new("Grow", "modifier", 2, 3, GROW_COLOR)
registerRune("Grow", GrowRune)
GrowRune.lore = "Plants know how to do this already. It only asks them to hurry."    -- A line of lore, the grimoire shows it

-- A sprout: a stem with a leaf on each side
GrowRune.glyph = {
    {"line", 0, 0.85, 0, -0.2},
    {"line", 0, 0.15, -0.65, -0.1, -0.7, -0.7, -0.15, -0.45, 0, 0.15},
    {"line", 0, 0.15, 0.65, -0.1, 0.7, -0.7, 0.15, -0.45, 0, 0.15},
}

-- Crops it touches grow faster for a while(see blocks/cropBlock and magic/tending), every rune more so
GrowRune.effects = {
    Self = false, Block = false, Trap = false,      -- Nothing it touches while it grows
    default = function(params)
        params.grow = params.grow + 1
    end,
}

return GrowRune
