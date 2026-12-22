local Block = require "blocks.block"
local HPBar = require "components.hpBar"
local Structures = require "world_utils.structures"

-- A gate in a boss lair that has guards({gate = true} in its blueprint, see world_utils/structures): closed until every
-- guard is dead, then it is gone for good and its cells are a way in like any other(a Lair Seal closes them in a fight)
-- Nothing breaks it. It keeps lairId, the lair whose guards it waits on
local LairGate = Block:new()
LairGate.noItem = true
LairGate.drop = false
LairGate.light = ALTAR_LIGHT
registerBlock("LairGate", LairGate)


function LairGate:new(x, y, width, height)
    local block = Block:new(x, y, width, height)
    setmetatable(block, self)
    self.__index = self
    if x == nil then
        return block
    end

    block.name = "LairGate"
    block.tile = "lairStone"
    block.hpBar = HPBar(1, 1, 0)
    block.damageThreshold = math.huge
    block.lairId = nil          -- Set when its lair is made(see Map:stampStructures)
    return block
end


function LairGate:damage()
    -- Nothing breaks it
end


function LairGate:update(dt)
    if Structures.guardsLeft(self.lairId) <= 0 then
        self:destroy()
    end
end


function LairGate:tooltip()
    local left = Structures.guardsLeft(self.lairId)
    return string.format("Sealed Gate\n%d guard%s left", left, left == 1 and "" or "s")
end


function LairGate:draw()
    -- Bars of light over the dark stone
    local pulse = 0.5 + 0.5 * math.sin(love.timer.getTime() * 2 + self.x * 0.05)
    love.graphics.push("all")
    love.graphics.setColor(0.35, 0.5, 0.65, 1)
    love.graphics.draw(TILESHEET, BLOCK_TILES[self.tile], self.x, self.y, 0, self.width / (16 * ART_UNIT), self.height / (16 * ART_UNIT))
    love.graphics.setBlendMode("add")
    love.graphics.setColor(0.4, 0.8, 1, 0.3 + 0.2 * pulse)
    for i = 0, 2 do
        love.graphics.rectangle("fill", self.x + self.width * (i + 0.35) / 3, self.y, self.width * 0.1, self.height)
    end
    love.graphics.pop()
end


function LairGate:hasOwnState()
    return true     -- Its lair has to be saved
end


function LairGate:load(data)
    Block.load(self, data)
    self.lairId = type(data.lairId) == "string" and data.lairId or nil
end

return LairGate
