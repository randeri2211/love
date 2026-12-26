local Block = require "blocks.block"
local BigBlock = require "blocks.bigBlock"
local HPBar = require "components.hpBar"

-- The mana battery(see docs/game-design: Mana network): a 2x2 block storing up to MANA_BATTERY_CAPACITY mana,
-- its glass window shows the mana in it(the mana effect, drawn after the light so it glows at night)
-- A full player's regen fills it, and with feedPlayer on it pays the player's spells first(see world_utils/manaNetwork)
-- Interacting opens its screen next to the inventory(see ui/batteryPanel)
local ManaBattery = BigBlock:new()
ManaBattery.panel = "ui.batteryPanel"      -- What interacting opens(see CharacterScreen:blockPanel)
ManaBattery.footprint = {2, 2}
Block.asBackground(ManaBattery)
ManaBattery.art = "manaBattery"
Block.asManaNode(ManaBattery, {6, 5, 20, 22, of = {32, 32}})
Block.live(ManaBattery, "mana")
ManaBattery.capacity = MANA_BATTERY_CAPACITY

function ManaBattery:new(x, y, width, height)
    local block = BigBlock.new(self, x, y, width, height)
    setmetatable(block, self)
    self.__index = self
    if x == nil then
        return block
    end

    block.name = "ManaBattery"
    block.damageThreshold = 1
    block.hpBar = HPBar(MANA_BATTERY_HP, MANA_BATTERY_HP, 0)
    block.mana = 0
    block.feedPlayer = false    -- Pays the player's spells while they are in reach

    return block
end


function ManaBattery:fillAmount()
    -- How full it is, 0 to 1
    return self.mana / MANA_BATTERY_CAPACITY
end


function ManaBattery:beamPoint()
    -- Where network beams leave it: the top of its window
    local x, y, w = self:box()
    return x + w / 2, y + TILE_SIZE / 2
end


function ManaBattery:interact()
    uihandler:openStation(self)
end


function ManaBattery:tooltip()
    return string.format("Mana Battery\n%d / %d mana\nFeeding you: %s%s\n%s", math.floor(self.mana), MANA_BATTERY_CAPACITY,
        self.feedPlayer and "on" or "off (" .. INTERACT_KEY:upper() .. " to open)", require("world_utils.manaNetwork").offHint(self), Block.pickUpHint())
end


function ManaBattery:drawGlow()
    -- The mana in the window, after the light(see Map:drawGlow)
    local x, y, w, h = self:box()
    self.fillGlass(x, y, w, h, self:fillAmount())
end


function ManaBattery:drawIcon(x, y, size)
    BigBlock.drawIcon(self, x, y, size)
    self.fillGlass(x, y, size, size, 0.6)    -- An item shows a battery with some mana in it
end


function ManaBattery:hasOwnState()
    return BigBlock.hasOwnState(self) or self.mana > 0 or self.feedPlayer
end


function ManaBattery:load(data)
    BigBlock.load(self, data)
    self.mana = data.mana or 0
    self.feedPlayer = data.feedPlayer == true
end


ManaBattery.recipes = {{station = "Forge", tier = 3, category = "Mana", inputs = {{item = "IronBar", count = 8}, {item = "Stone", count = 16}}}}
registerBlock("ManaBattery", ManaBattery)

return ManaBattery
