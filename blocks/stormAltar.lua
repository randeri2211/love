local Block = require "blocks.block"
local BigBlock = require "blocks.bigBlock"
local TorchBlock = require "blocks.torchBlock"
local ArcaniteGlow = require "world_utils.arcaniteGlow"
local HPBar = require "components.hpBar"
local ElementFx = require "magic.elementFx"
local Popups = require "world_utils.popups"
local Weather = require "world_utils.weather"
local Sound = require "world_utils.sound"

-- What calls the Storm Elemental(see entities/stormElemental): a Lightning Rod standing on an Arcanite Stone, with one
-- on each side of its foot and one under each of those(the rod is 3 tiles high):
--        R
--        R
--      A R A
--      A A A
-- Under the open sky in a thunderstorm it draws lightning down after STORM_SUMMON_TIME seconds, and the elemental with
-- it. The strike melts the rod, the stones stay for the next time
-- A spare rod near the fight draws one of the elemental's strikes and stuns it(see StormElemental:strike)

local ArcaniteStone = Block:new()
ArcaniteStone.light = ARCANITE_LIGHT
ArcaniteStone.recipes = {{station = "Forge", tier = 5, category = "Summoning",
    inputs = {{item = "ArcaniteBar", count = 1}, {item = "Stone", count = 4}}}}
registerBlock("ArcaniteStone", ArcaniteStone)


function ArcaniteStone:new(x, y, width, height)
    local block = Block:new(x, y, width, height)
    setmetatable(block, self)
    self.__index = self
    if x == nil then
        return block
    end

    block.name = "ArcaniteStone"
    block.tile = "stone" .. block:variant(3)     -- Stone, with light in its cracks(see drawGlow)
    block.damageThreshold = 30      -- A Gold Core takes it back
    block.hpBar = HPBar(35, 35, 0)
    return block
end


function ArcaniteStone:draw()
    -- Just the tile, but a draw of its own keeps it out of the sprite batch, so the map hands it to drawGlow
    Block.draw(self)
end


function ArcaniteStone:drawGlow()
    ArcaniteGlow.draw(self.x, self.y, self.width, self.height)
end


function ArcaniteStone:drawIcon(x, y, size)
    self.x, self.y, self.width, self.height = x, y, size, size
    Block.draw(self)
    ArcaniteGlow.draw(x, y, size, size, 3, 5)
end


-- 3 tiles high(see blocks/bigBlock), its picture is assets/art*/machines/lightningRod.png. Walk-through, held up by the block under it and picked back up like a torch
local LightningRod = BigBlock:new()
LightningRod.footprint = {1, 3}
LightningRod.art = "lightningRod"
LightningRod.solid = false
LightningRod.needsSupport = true
LightningRod.damage, LightningRod.interact = TorchBlock.damage, TorchBlock.interact
LightningRod.recipes = {{station = "Forge", tier = 2, category = "Summoning", inputs = {{item = "CopperBar", count = 2}}}}
registerBlock("LightningRod", LightningRod)
LightningRod.STONES = {{-1, 0}, {1, 0}, {-1, -1}, {0, -1}, {1, -1}}     -- From its foot, map cells(y up)


function LightningRod:new(x, y, width, height)
    local block = BigBlock.new(self, x, y, width, height)
    setmetatable(block, self)
    self.__index = self
    if x == nil then
        return block
    end

    block.name = "LightningRod"
    block.damageThreshold = math.huge
    block.charge = 0            -- Seconds it has been drawing the storm
    return block
end


function LightningRod:isAltar()
    -- True with its five stones around it
    for i, cell in ipairs(LightningRod.STONES) do
        local block = map:get(self.mx + cell[1], self.my + cell[2])
        if block == nil or block.name ~= "ArcaniteStone" then
            return false
        end
    end
    return true
end


function LightningRod:tile2d()
    -- The love tile its foot is in
    return map:mapToTile(self.mx, self.my)
end


function LightningRod:isReady()
    -- True while it can call the elemental: whole, in a storm, under the open sky, and none is here already
    if not Weather.isStorm() or not self:isAltar() then
        return false
    end
    for i, enemy in ipairs(map.enemies.enemies) do
        if enemy.name == "StormElemental" then
            return false
        end
    end
    return Weather.openSky(self:tile2d())
end


function LightningRod:tip()
    local x, y, w = self:box()
    return x + w / 2, y + 2
end


function LightningRod:melt()
    -- Struck: the bolt goes into it and it is gone
    Weather.strike(self:tip())
    self:destroy()
end


function LightningRod:update(dt)
    -- Runs on the host near players(see world_utils/simulation)
    if not self:isReady() then
        self.charge = 0
        return
    end
    local x, y = self:tip()
    if self.charge == 0 then
        Popups.add("The storm gathers", x, y - TILE_SIZE, ElementFx.COLORS.Lightning)     -- Popups show on every computer
    end
    self.charge = self.charge + dt
    if self.charge >= STORM_SUMMON_TIME then
        self:melt()
        local boss = ENTITY_REGISTRY.StormElemental:new(x, y - 7 * TILE_SIZE)
        boss.altarX, boss.altarY = x, self.y + self.height
        map.enemies:addEnemy(boss)
        Sound.at("bossWake", x, y, {reach = 2})
    end
end


function LightningRod:draw()
    BigBlock.draw(self)
    -- Sparks run along it while it draws the storm, on every computer(each looks at its own blocks and weather)
    if Weather.isStorm() and self:isReady() then
        local x, y = self:tip()
        love.graphics.push("all")
        love.graphics.setBlendMode("add")
        love.graphics.setLineWidth(2)
        for i, cell in ipairs(LightningRod.STONES) do
            if love.math.random() < 0.35 then
                love.graphics.setColor(1, 0.95, 0.5, 0.5 + 0.5 * love.math.random())
                local sx, sy = x + cell[1] * TILE_SIZE, self.y + TILE_SIZE / 2 - cell[2] * TILE_SIZE
                local jx, jy = (love.math.random() - 0.5) * 14, (love.math.random() - 0.5) * 14
                love.graphics.line(x, y, (x + sx) / 2 + jx, (y + sy) / 2 + jy, sx, sy)
            end
        end
        love.graphics.pop()
        ElementFx.trail({"Lightning"}, x, y, 6, 20, love.timer.getDelta())
    end
end


function LightningRod:hasOwnState()
    return false        -- The charge starts over in a loaded world
end

return LightningRod
