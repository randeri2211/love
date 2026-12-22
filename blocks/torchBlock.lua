local Block = require "blocks.block"
local Players = require "entities.players"
local HPBar = require "components.hpBar"
local Inventories = require "items.inventories"

-- A torch: a walk-through block that lights the tiles around it(see world_utils/lighting)
-- Placed against a solid block like any block, it falls off when nothing holds it any more(see Block:breakApart)
-- Spells pass through it, interacting picks it back up
local TorchBlock = Block:new()
TorchBlock.sound = "Wood"
TorchBlock.solid = false
TorchBlock.needsSupport = true
TorchBlock.light = TORCH_LIGHT

function TorchBlock:new(x, y, width, height)
    local block = Block:new(x, y, width, height)
    setmetatable(block, self)
    self.__index = self
    if x == nil then
        return block
    end

    block.name = "Torch"
    block.tile = "torch"
    block.hpBar = HPBar(1, 1, 0)
    block.damageThreshold = math.huge

    return block
end


function TorchBlock:damage()
    -- Spells pass through, it comes off with the block holding it
end


function TorchBlock:interact(who)
    -- Back into the inventory of the player using it, or onto the ground when there is no room
    who = who or Players.localPlayer
    if Inventories.add(who.inventory, self.name, 1) > 0 then
        map.drops:spawn(self.name, 1, self.x + self.width / 2, self.y + self.height / 2)
    end
    self:destroy()
end


-- By hand from wood, slime gel makes it burn for twice as many
TorchBlock.recipes = {
    {tier = 1, category = "Light", count = 4, inputs = {{group = "Wood", count = 1}}},
    {tier = 1, category = "Light", count = 8, inputs = {{group = "Wood", count = 1}, {item = "SlimeGel", count = 1}}},
}
registerBlock("Torch", TorchBlock)

return TorchBlock
