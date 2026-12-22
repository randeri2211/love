local Block = require "blocks.block"
local Players = require "entities.players"
local HPBar = require "components.hpBar"
local Statuses = require "magic.statuses"
local Elements = require "magic.elements"

-- Magma: a floor that glows and sets whoever stands on it on fire, fire resistance blocks part of the burn
-- Solid, so creatures walk over it, and nothing breaks it. The golem's lair has pools of it(see structures/golemLair)
local MagmaBlock = Block:new()
MagmaBlock.noItem = true
MagmaBlock.drop = false
MagmaBlock.light = MAGMA_LIGHT
registerBlock("Magma", MagmaBlock)

local BURN = Elements.valuesFor({Fire = MAGMA_BURN})
local REACH = 4         -- Pixels above it feet still count as standing on it


function MagmaBlock:new(x, y, width, height)
    local block = Block:new(x, y, width, height)
    setmetatable(block, self)
    self.__index = self
    if x == nil then
        return block
    end

    block.name = "Magma"
    block.tile = "magma"
    block.hpBar = HPBar(1, 1, 0)
    block.damageThreshold = math.huge
    return block
end


function MagmaBlock:damage()
    -- Nothing breaks it
end


function MagmaBlock:update(dt)
    -- Runs on the host near players(see world_utils/simulation)
    for i, player in ipairs(Players.alive()) do
        local x, y = player.body:getWorldCenter()
        local feet = y + player.height / 2
        if math.abs(feet - self.y) <= REACH and x + player.width / 2 > self.x and x - player.width / 2 < self.x + self.width then
            Statuses.apply(player, BURN)
        end
    end
end

return MagmaBlock
