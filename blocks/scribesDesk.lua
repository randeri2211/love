local Block = require "blocks.block"
local HPBar = require "components.hpBar"

-- The Scribe's Desk(see docs/game-design: Spell scrolls): binds the player's spells into Blank Scrolls
-- Its slot holds Blank Scrolls, its screen lists the player's spells to bind one(see ui/scribePanel)
-- What is in the slot stays in it and is saved, the desk breaks only when the slot is empty
local ScribesDesk = Block:new()
ScribesDesk.scribe = true
Block.asBackground(ScribesDesk)
ScribesDesk.panel = "ui.scribePanel"    -- What interacting opens(see CharacterScreen:blockPanel)

local image = nil   -- assets/art*/machines/scribesDesk.png, loaded with the first desk


function ScribesDesk:new(x, y, width, height)
    local block = Block:new(x, y, width, height)
    setmetatable(block, self)
    self.__index = self
    if x == nil then
        return block
    end

    block.name = "ScribesDesk"
    block.damageThreshold = 1
    block.hpBar = HPBar(15, 15, 0)
    block.slot = false      -- The Blank Scrolls in it
    if image == nil then
        image = artImage(ART_FOLDER .. "machines/scribesDesk.png")
    end

    return block
end


function ScribesDesk:draw()
    love.graphics.draw(image, self.x, self.y, 0, self.width / image:getWidth(), self.height / image:getHeight())
end


function ScribesDesk:drawIcon(x, y, size)
    love.graphics.draw(image, x, y, 0, size / image:getWidth(), size / image:getHeight())
end


function ScribesDesk:interact()
    uihandler:openStation(self)
end


function ScribesDesk:tooltip()
    -- Like a station's(see blocks/stationBlock): its name, the scrolls in its slot, the key to open it
    local scrolls = self.slot and string.format("%d Blank Scroll%s", self.slot.count, self.slot.count == 1 and "" or "s")
        or "No scrolls"
    return "Scribe's Desk\n" .. scrolls .. "\n" .. INTERACT_KEY:upper() .. " to open\n" .. Block.pickUpHint()
end


function ScribesDesk:hasContents()
    return self.slot ~= false
end


function ScribesDesk:damage(dmg, power, source)
    -- It holds together while scrolls are in it
    if self.slot then
        return
    end
    Block.damage(self, dmg, power, source)
end


function ScribesDesk:hasOwnState()
    return Block.hasOwnState(self) or self.slot ~= false
end


function ScribesDesk:load(data)
    Block.load(self, data)
    self.slot = require("items.inventories").stackFromData(data.slot)     -- Dropped when its item doesnt exist anymore
end


ScribesDesk.recipes = {{station = "WoodworkingStation", tier = 1, category = "Stations",
    inputs = {{group = "Wood", count = 10}, {item = "PlantFiber", count = 4}}}}
registerBlock("ScribesDesk", ScribesDesk)

return ScribesDesk
