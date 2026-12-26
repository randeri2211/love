local Block = require "blocks.block"
local BigBlock = require "blocks.bigBlock"
local HPBar = require "components.hpBar"

-- The Remote Node(see docs/game-design: Mana network): a network node that joins its owner's Mana Controller from any
-- distance, with everything linked to it, so a far base is part of the same network
-- That takes mana from the controller's side, more the further it is(REMOTE_NODE_UPKEEP, see ManaNetwork.payRemotes). Without
-- it the far side is off until there is some again. Next to its controller's own network it is a node like any other
local RemoteNode = BigBlock:new()
RemoteNode.displayName = "Remote Node"
RemoteNode.panel = "ui.remotePanel"     -- What interacting opens(see CharacterScreen:blockPanel)
RemoteNode.footprint = {1, 2}
Block.asBackground(RemoteNode)
RemoteNode.art = "remoteNode"
Block.asManaNode(RemoteNode, {11, 8, 10, 14, of = {32, 64}})
RemoteNode.remoteNode = true
Block.live(RemoteNode, "linked", "remoteState", "upkeep", "away")
RemoteNode.netVolatile.linkedAs = true

local RINGS = 3                     -- Rings going out from it while it reaches its controller
local RING_TIME = 2.4               -- Seconds a ring takes
local RING_SIZE = 1.1               -- Tiles across at its end


function RemoteNode:new(x, y, width, height)
    local block = BigBlock.new(self, x, y, width, height)
    setmetatable(block, self)
    self.__index = self
    if x == nil then
        return block
    end

    block.name = "RemoteNode"
    block.hpBar = HPBar(CHUNK_ANCHOR_HP, CHUNK_ANCHOR_HP, 0)
    block.linked = false            -- Whether its upkeep is paid
    -- "none" without a controller, "near" when it is joined without going far, "on" when it is paid, "off" when it isnt
    block.remoteState = "none"
    block.upkeep = 0                -- Mana a second
    block.away = 0                  -- Tiles to its controller

    return block
end


function RemoteNode:drawGlow()
    -- After the light(see Map:drawGlow)
    local on = self.remoteState == "on"
    local x, y, w, h = self:box()
    self.fillGlass(x, y, w, h, (on or self.remoteState == "near") and 1 or 0.15)
    if not on then
        return
    end
    local cx, cy = self:beamPoint()
    local c = MANA_BRIGHT_COLOR
    love.graphics.setLineWidth(1.5)
    for i = 1, RINGS do
        local t = (love.timer.getTime() / RING_TIME + i / RINGS) % 1
        love.graphics.setColor(c[1], c[2], c[3], (1 - t) * 0.6)
        love.graphics.circle("line", cx, cy, (0.2 + t * (RING_SIZE - 0.2)) * TILE_SIZE)
    end
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.setLineWidth(1)
end


function RemoteNode:interact()
    uihandler:openStation(self)
end


function RemoteNode:stateText()
    -- What it is doing in a few words, and whether that is good
    if self.remoteState == "none" then
        return "Needs your Mana Controller", false
    elseif self.remoteState == "near" then
        return "Joined through your other nodes", true
    elseif self.remoteState == "on" then
        return "Joined to your controller", true
    end
    return "Off: your controller has no mana for it", false
end


function RemoteNode:tooltip()
    local far = self.remoteState == "on" or self.remoteState == "off"
    return string.format("Remote Node\n%s%s\n%s", self:stateText(),
        far and string.format("\n%d tiles away, %.1f mana/s", self.away, self.upkeep) or "", Block.pickUpHint())
end


function RemoteNode:load(data)
    BigBlock.load(self, data)
    self.linked = data.linked == true
end


RemoteNode.recipes = {{station = "Forge", tier = 5, category = "Mana",
    inputs = {{item = "ArcaniteBar", count = 4}, {item = "GoldBar", count = 2}, {item = "ManaConduit", count = 2}, {item = "Stone", count = 10}}}}
registerBlock("RemoteNode", RemoteNode)

return RemoteNode
