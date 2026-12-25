local Rune = require "runes.rune"

local DigRune = Rune:new("Dig", "modifier", 3, 2, {0.8, 0.65, 0.45})
registerRune("Dig", DigRune)
DigRune.lore = "Miners carved this into their picks long before there were wands."    -- A line of lore, the grimoire shows it
DigRune.look = {grit = 1}     -- Chunks turning around it(see magic/spellLook)

-- A pickaxe
DigRune.glyph = {
    {"line", -0.65, -0.4, -0.15, -0.68, 0.4, -0.62, 0.8, -0.25},
    {"line", 0.1, -0.66, -0.5, 0.82},
}

DigRune.effects = {
    -- Trades damage to enemies for damage to terrain, every form has both so it works on all of them
    Self = false,   -- Nothing to dig with
    -- A sturdier mana block
    Block = function(params)
        params.blockHP = params.blockHP * MANA_BLOCK_DIG_HP
    end,
    default = function(params)
        params.damage = params.damage * 0.5
        params.terrainDamage = params.terrainDamage * 4
        params.digs = true      -- Tells its caster when a block is too hard(see Block:tooHard)
    end,
}

return DigRune
