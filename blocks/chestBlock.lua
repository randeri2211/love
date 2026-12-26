local Block = require "blocks.block"
local HPBar = require "components.hpBar"
local Inventory = require "components.inventory"
local Inventories = require "items.inventories"
local utf8 = require "utf8"

-- Chests: blocks with an inventory of their own, opened with the interact key next to the player inventory(see ui/chestPanel)
-- What is in them stays in them, crafting takes from every chest in reach(see Crafting.sources)
-- A player can name it(customName, false for none), a bound automaton's screen shows its chests by name
-- A chest only breaks once it is empty, so a stray spell never scatters what it holds
local ChestBlock = Block:new()
ChestBlock.sound = "Wood"
ChestBlock.chest = true
ChestBlock.panel = "ui.chestPanel"      -- What interacting opens(see CharacterScreen:blockPanel)

-- Chests by block name: rows of CHEST_COLUMNS slots, their tile, how sturdy they are, and a light for the ones that glow
-- recipes: each one is the chest before it bound in metal, so a chest grows with the ores
local CHESTS = {
    {name = "WoodenChest", tile = "woodenChest", rows = 4, hp = 15,
        recipes = {{station = "WoodworkingStation", tier = 1, category = "Storage", inputs = {{group = "Wood", count = 12}}}}},
    {name = "IronChest", tile = "ironChest", rows = 6, hp = 25,
        recipes = {{station = "Forge", tier = 3, category = "Storage",
            inputs = {{item = "WoodenChest", count = 1}, {item = "IronBar", count = 8}}}}},
    {name = "ArcaniteChest", tile = "arcaniteChest", rows = 10, hp = 35, light = {0.12, 0.3, 0.4},
        recipes = {{station = "Forge", tier = 5, category = "Storage",
            inputs = {{item = "IronChest", count = 1}, {item = "ArcaniteBar", count = 8}}}}},
}


function ChestBlock:new(x, y, width, height)
    local block = Block:new(x, y, width, height)
    setmetatable(block, self)
    self.__index = self
    if x == nil then
        return block
    end

    block.name = self.info.name
    block.tile = self.info.tile
    block.damageThreshold = 1
    block.hpBar = HPBar(self.info.hp, self.info.hp, 0)
    block.inventory = Inventory(self.info.rows * CHEST_COLUMNS)
    block.customName = false

    return block
end


function ChestBlock.cleanName(name)
    -- What a name may hold: one line of text no longer than CHEST_NAME_LENGTH, false when nothing is left
    if type(name) ~= "string" or utf8.len(name) == nil then
        return false
    end
    name = name:gsub("%c", " "):gsub("^%s+", "")
    if utf8.len(name) > CHEST_NAME_LENGTH then
        name = name:sub(1, utf8.offset(name, CHEST_NAME_LENGTH + 1) - 1)
    end
    name = name:gsub("%s+$", "")
    return name ~= "" and name or false
end


ChestBlock.onNamed = nil    -- fn(chest) when a chest in the world got another name(told to joined players, see network/blockSync)


function ChestBlock:rename(name)
    -- An empty name gives it its own back
    name = ChestBlock.cleanName(name)
    if name == self.customName then
        return
    end
    self.customName = name
    if ChestBlock.onNamed ~= nil and map ~= nil and map:peek(self.mx, self.my) == self then
        ChestBlock.onNamed(self)
    end
end


function ChestBlock:title()
    return self.customName or require("items.items").displayName(self.name)
end


function ChestBlock:interact()
    uihandler:openStation(self)
end


function ChestBlock:tooltip()
    -- Like a station's(see blocks/stationBlock): its name, whether anything is in it, the key to open it
    local name = self:title()
    local filled = Inventories.isEmpty(self.inventory) and "Empty" or "Has items in it"
    return name .. "\n" .. filled .. "\n" .. INTERACT_KEY:upper() .. " to open"
end


function ChestBlock:damage(dmg, power, source)
    -- It holds together while anything is inside
    if not Inventories.isEmpty(self.inventory) then
        return
    end
    Block.damage(self, dmg, power, source)
end


function ChestBlock:hasOwnState()
    -- Saved whole while it holds items or has a name
    return Block.hasOwnState(self) or self.customName ~= false or not Inventories.isEmpty(self.inventory)
end


function ChestBlock:saveData()
    -- Its items saved like the player inventory(the plain save skips every field named inventory, see SKIP_KEYS)
    return {
        name = self.name, x = self.x, y = self.y, width = self.width, height = self.height,
        hpBar = {currentHP = self.hpBar.currentHP, maxHP = self.hpBar.maxHP, regen = 0},
        inventory = Inventories.toData(self.inventory), customName = self.customName,
    }
end


function ChestBlock:load(data)
    Block.load(self, data)
    self.inventory = Inventories.fromData(data.inventory, self.info.rows * CHEST_COLUMNS)
    self:rename(data.customName)
end


-- One block class per chest, they only differ in their info table
for i, info in ipairs(CHESTS) do
    local class = ChestBlock:new()
    class.info = info
    class.recipes = info.recipes
    class.light = info.light
    registerBlock(info.name, class)
end

return ChestBlock
