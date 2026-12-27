local BigBlock = require "blocks.bigBlock"
local Block = require "blocks.block"
local HPBar = require "components.hpBar"
local Players = require "entities.players"
local Sleep = require "world_utils.sleep"
local WorldClock = require "world_utils.worldClock"

-- A bed: using it makes it the place the player comes back to after dying(see Player:returnPoint). Every player picks their
-- own, more than one can use the same bed. Broken or walled in, its players come back where the world started
-- At night using it also lies the player down(see world_utils/sleep)
local BedBlock = BigBlock:new()
BedBlock.displayName = "Bed"
BedBlock.footprint = {2, 1}
BedBlock.art = "bed"
BedBlock.bed = true
local BLANKET = {20 / 64, 13 / 32}      -- Where the blanket starts in the picture, from its left and top
local blanket = nil                     -- Its part of the picture, made once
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
    local new = not self:isOf(who)
    who:setBed({x = self.mx, y = self.my})
    -- By day the first use only makes it theirs
    if not new or WorldClock.isNight() then
        Sleep.try(who, self)
    end
end


function BedBlock:drawBlanket()
    -- The part of its picture from the blanket to the foot, over whoever lies in it
    local x, y, w, h = self:box()
    local image = self:artPicture()
    local iw, ih = image:getDimensions()
    blanket = blanket or love.graphics.newQuad(iw * BLANKET[1], ih * BLANKET[2], iw * (1 - BLANKET[1]), ih * (1 - BLANKET[2]), iw, ih)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(image, blanket, x + w * BLANKET[1], y + h * BLANKET[2], 0, w / iw, h / ih)
end


function BedBlock:tooltip()
    local mine = self:isOf(Players.localPlayer)
    return "Bed\n" .. (mine and "You come back here after dying" or INTERACT_KEY:upper() .. " to come back here after dying")
        .. "\n" .. (mine and WorldClock.isNight() and INTERACT_KEY:upper() .. " to sleep until morning" or "Sleep in it at night")
        .. "\n" .. Block.pickUpHint()
end


BedBlock.recipes = {{station = "WoodworkingStation", tier = 1, category = "Building",
    inputs = {{group = "Wood", count = 10}, {item = "PlantFiber", count = 8}}}}
registerBlock("Bed", BedBlock)

return BedBlock
