local Block = require "blocks.block"
local HPBar = require "components.hpBar"
local Items = require "items.items"

-- Blocks structures are built from(see world_utils/structures): stone bricks need an iron level dig cap,
-- so early on a structure is entered through its door, cracked ones(ruins) and planks give way sooner
-- A campfire is walk-through and lights the camp around it like a torch
-- Lair stone holds boss lairs together, nothing breaks it(see structures/unicornLair)
local StructureBlock = Block:new()
local DECOR_THRESHOLD, DECOR_HP = 5, 10     -- Decorations give way like planks, a little sooner

-- Blocks by name: tile, hardness(damageThreshold), hp, and the campfire's own values
local BLOCKS = {
    {name = "StoneBricks", tile = "stoneBricks", threshold = 22, hp = 35},
    {name = "CrackedStoneBricks", tile = "crackedStoneBricks", threshold = 12, hp = 20},
    {name = "Planks", tile = "planks", threshold = 5, hp = 15, sound = "Wood"},
    {name = "Campfire", tile = "campfire", decor = true, sound = "Wood", light = CAMPFIRE_LIGHT},
    {name = "LairStone", tile = "lairStone", threshold = math.huge, hp = 1, noItem = true},
    {name = "LairBasalt", tile = "lairBasalt", threshold = math.huge, hp = 1, noItem = true},      -- The golem's lair
    -- The phoenix's fortress, the lamp is ice with a cold light in it
    {name = "LairIce", tile = "lairIce", threshold = math.huge, hp = 1, noItem = true},
    {name = "LairIceLamp", tile = "lairIceLamp", threshold = math.huge, hp = 1, noItem = true, light = LAIR_ICE_LIGHT},
    -- The toad's hollow. A lily pad is a dry spot in a pool, a glowcap grows on the wall behind like the crystal below
    {name = "LairMud", tile = "lairMud", step = "Mud", threshold = math.huge, hp = 1, noItem = true},
    {name = "LairMudRoots", tile = "lairMudRoots", step = "Mud", threshold = math.huge, hp = 1, noItem = true},
    {name = "LairLilyPad", tile = "lairLilyPad", step = "Grass", threshold = math.huge, hp = 1, noItem = true},
    {name = "LairGlowcap", tile = "lairGlowcap", decor = true, held = true,
        light = GLOWCAP_LIGHT},
    -- The knights' castle, a sconce and a banner on the wall behind
    {name = "CastleStone", tile = "castleStone", threshold = math.huge, hp = 1, noItem = true},
    {name = "CastleSconce", tile = "castleSconce", decor = true, held = true,
        light = CASTLE_LIGHT},
    {name = "CastleBanner", tile = "castleBanner", decor = true, held = true},
    -- A crystal on the wall behind, it lights a room and holds on by itself
    {name = "LairCrystal", tile = "lairCrystal", decor = true, held = true,
        light = LAIR_ICE_LIGHT},
    -- Decorations(decor, drawn by tools/partart/structureArt.py): blocks like any other, only walk-through. Dig spells break
    -- them, they are carried and placed, the ones that arent on a wall behind(held) fall off with what holds them
    {name = "CampThatch", tile = "campThatch", threshold = 5, hp = 15, sound = "Wood", step = "Grass", drop = "PlantFiber"},
    {name = "CampPost", tile = "campPost", decor = true, sound = "Wood"},
    {name = "CampBedroll", tile = "campBedroll", decor = true, sound = "Wood"},
    {name = "CampCrates", tile = "campCrates", decor = true, sound = "Wood"},
    {name = "CampBones", tile = "campBones", decor = true, displayName = "Old Bones"},
    {name = "SlimeDrip", tile = "slimeDrip", decor = true, light = SLIME_LIGHT},
    {name = "SlimePuddle", tile = "slimePuddle", decor = true, light = SLIME_LIGHT},
    {name = "SlimeShroom", tile = "slimeShroom", decor = true, light = SLIME_SHROOM_LIGHT},
    {name = "MineLintel", tile = "mineLintel", decor = true, sound = "Wood", held = true},
    {name = "MinePick", tile = "minePick", decor = true, displayName = "Old Pickaxe"},
    {name = "TowerRoof", tile = "towerRoof", threshold = 22, hp = 35},
    {name = "TowerRoofLeft", tile = "towerRoofLeft", threshold = 22, hp = 35, drop = "TowerRoof"},
    {name = "TowerRoofRight", tile = "towerRoofRight", threshold = 22, hp = 35, drop = "TowerRoof"},
    {name = "TowerRoofTip", tile = "towerRoofTip", threshold = 22, hp = 35, drop = "TowerRoof"},
    {name = "TowerFinial", tile = "towerFinial", decor = true, light = TOWER_CRYSTAL_LIGHT},
    {name = "TowerWindow", tile = "towerWindow", decor = true, held = true, light = TOWER_WINDOW_LIGHT},
    {name = "TowerShelf", tile = "towerShelf", decor = true, sound = "Wood", displayName = "Bookshelf", held = true},
    {name = "TowerDesk", tile = "towerDesk", decor = true, sound = "Wood"},
    {name = "TowerBanner", tile = "towerBanner", decor = true, held = true},
    {name = "LairPillar", tile = "lairPillar", decor = true, held = true},
    {name = "LairPillarTop", tile = "lairPillarTop", decor = true, held = true},
    {name = "LairPillarBase", tile = "lairPillarBase", decor = true, held = true},
    {name = "LairMoonlamp", tile = "lairMoonlamp", decor = true, held = true, light = LAIR_MOON_LIGHT},
    {name = "LairTapestry", tile = "lairTapestry", decor = true, held = true},
    {name = "LairMoon1", tile = "lairMoon1", decor = true, displayName = "Moon Window Top Left", held = true, light = LAIR_MOON_LIGHT},
    {name = "LairMoon2", tile = "lairMoon2", decor = true, displayName = "Moon Window Top Right", held = true, light = LAIR_MOON_LIGHT},
    {name = "LairMoon3", tile = "lairMoon3", decor = true, displayName = "Moon Window Bottom Left", held = true, light = LAIR_MOON_LIGHT},
    {name = "LairMoon4", tile = "lairMoon4", decor = true, displayName = "Moon Window Bottom Right", held = true, light = LAIR_MOON_LIGHT},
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
    if info.decor then
        info.threshold, info.hp = DECOR_THRESHOLD, DECOR_HP
    end
    local class = StructureBlock:new()
    class.info = info
    class.light = info.light
    class.sound = info.sound        -- Stone when it doesnt say(see Block)
    class.step = info.step
    class.displayName = info.displayName
    if info.drop ~= nil then
        class.drop = info.drop
    end
    if info.noItem then
        class.noItem = true     -- Part of a lair, not something to carry
        class.drop = false
    end
    if info.decor then
        -- Only Dig spells touch it(see Form:reaches), others fly past, and it can be picked up by hand
        Block.asBackground(class)
        class.decor = true
        class.needsSupport = not info.held
        function class:tooltip()
            return Items.displayName(self.name) .. "\n" .. Block.pickUpHint()
        end
    end
    registerBlock(info.name, class)
end

return StructureBlock
