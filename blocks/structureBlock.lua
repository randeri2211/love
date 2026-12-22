local Block = require "blocks.block"
local HPBar = require "components.hpBar"

-- Blocks structures are built from(see world_utils/structures): stone bricks need an iron level dig cap,
-- so early on a structure is entered through its door, cracked ones(ruins) and planks give way sooner
-- A campfire is walk-through and lights the camp around it like a torch
-- Lair stone holds boss lairs together, nothing breaks it(see structures/unicornLair)
local StructureBlock = Block:new()

-- Blocks by name: tile, hardness(damageThreshold), hp, and the campfire's own values
local BLOCKS = {
    {name = "StoneBricks", tile = "stoneBricks", threshold = 22, hp = 35},
    {name = "CrackedStoneBricks", tile = "crackedStoneBricks", threshold = 12, hp = 20},
    {name = "Planks", tile = "planks", threshold = 5, hp = 15, sound = "Wood"},
    {name = "Campfire", tile = "campfire", threshold = math.huge, hp = 1, solid = false, light = CAMPFIRE_LIGHT},
    {name = "LairStone", tile = "lairStone", threshold = math.huge, hp = 1, noItem = true},
    {name = "LairBasalt", tile = "lairBasalt", threshold = math.huge, hp = 1, noItem = true},      -- The golem's lair
    -- The phoenix's fortress, the lamp is ice with a cold light in it
    {name = "LairIce", tile = "lairIce", threshold = math.huge, hp = 1, noItem = true},
    {name = "LairIceLamp", tile = "lairIceLamp", threshold = math.huge, hp = 1, noItem = true, light = LAIR_ICE_LIGHT},
    -- The toad's hollow. A lily pad is a dry spot in a pool, a glowcap grows on the wall behind like the crystal below
    {name = "LairMud", tile = "lairMud", threshold = math.huge, hp = 1, noItem = true},
    {name = "LairMudRoots", tile = "lairMudRoots", threshold = math.huge, hp = 1, noItem = true},
    {name = "LairLilyPad", tile = "lairLilyPad", threshold = math.huge, hp = 1, noItem = true},
    {name = "LairGlowcap", tile = "lairGlowcap", threshold = math.huge, hp = 1, noItem = true, solid = false, held = true,
        light = GLOWCAP_LIGHT},
    -- The knights' castle, a sconce and a banner on the wall behind
    {name = "CastleStone", tile = "castleStone", threshold = math.huge, hp = 1, noItem = true},
    {name = "CastleSconce", tile = "castleSconce", threshold = math.huge, hp = 1, noItem = true, solid = false, held = true,
        light = CASTLE_LIGHT},
    {name = "CastleBanner", tile = "castleBanner", threshold = math.huge, hp = 1, noItem = true, solid = false, held = true},
    -- A crystal on the wall behind, it lights a room and holds on by itself
    {name = "LairCrystal", tile = "lairCrystal", threshold = math.huge, hp = 1, noItem = true, solid = false, held = true,
        light = LAIR_ICE_LIGHT},
}


function StructureBlock:new(x, y, width, height)
    local block = Block:new(x, y, width, height)
    setmetatable(block, self)
    self.__index = self
    if x == nil then
        return block
    end

    block.name = self.info.name
    block.tile = self.info.tile
    block.damageThreshold = self.info.threshold
    block.hpBar = HPBar(self.info.hp, self.info.hp, 0)
    return block
end


-- One block class per kind, they only differ in their info table
for i, info in ipairs(BLOCKS) do
    local class = StructureBlock:new()
    class.info = info
    class.light = info.light
    class.sound = info.sound        -- Stone when it doesnt say(see Block)
    if info.noItem then
        class.noItem = true     -- Part of a lair, not something to carry
        class.drop = false
    end
    if info.solid == false then
        -- Walk-through and out of the way of spells like a torch, it falls off with the block under it
        class.solid = false
        class.needsSupport = not info.held
        function class:damage() end
    end
    registerBlock(info.name, class)
end

return StructureBlock
