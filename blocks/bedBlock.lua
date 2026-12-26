local BigBlock = require "blocks.bigBlock"
local Block = require "blocks.block"
local HPBar = require "components.hpBar"
local Players = require "entities.players"

-- A bed: using it makes it the place the player comes back to after dying(see Player:returnPoint). Every player picks their
-- own, more than one can use the same bed. Broken or walled in, its players come back where the world started
local BedBlock = BigBlock:new()
BedBlock.displayName = "Bed"
BedBlock.footprint = {2, 1}
BedBlock.art = "bed"
BedBlock.bed = true
Block.asBackground(BedBlock)


function BedBlock:new(x, y, width, height)
    local block = BigBlock.new(self, x, y, width, height)
    setmetatable(block, self)
    self.__index = self
    if x == nil then
        return block
    end

    block.name = "Bed"
    block.hpBar = HPBar(15, 15, 0)
    return block
end


function BedBlock:isOf(who)
    return who ~= nil and who.bed ~= nil and who.bed.x == self.mx and who.bed.y == self.my
end


function BedBlock:standPoint()
    -- Where someone stands on it, nil when it is walled in
    for i, cell in ipairs(self:cells()) do
        for up = 0, 1 do
            if map:isSolid(cell[1], cell[2] + up) then
                return nil
            end
        end
    end
    local x, y, w, h = self:box()
    return x + w / 2, y + h - PLAYER_HEIGHT / 2 - 1
end


function BedBlock:interact(who)
    -- The host's part, a joined computer hears of it with its player's vitals(see network/stateSync)
    if who == nil then
        return
    end
    who:setBed({x = self.mx, y = self.my})
end


function BedBlock:tooltip()
    local mine = self:isOf(Players.localPlayer)
    return "Bed\n" .. (mine and "You come back here after dying" or INTERACT_KEY:upper() .. " to come back here after dying")
        .. "\n" .. Block.pickUpHint()
end


BedBlock.recipes = {{station = "WoodworkingStation", tier = 1, category = "Building",
    inputs = {{group = "Wood", count = 10}, {item = "PlantFiber", count = 8}}}}
registerBlock("Bed", BedBlock)

return BedBlock
