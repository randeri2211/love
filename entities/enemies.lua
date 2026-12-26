local Hud = require "ui.hud"
local Players = require "entities.players"
local EnemyCasting = require "magic.enemyCasting"
local Lighting = require "world_utils.lighting"

local Enemies = {}

function Enemies:new()
    local enemies = {}
    setmetatable(enemies, self)
    self.__index = self

    enemies.enemies = {}

    return enemies
end


function Enemies:update(dt)
    for i, enemy in pairs(self.enemies) do
        enemy:update(dt)
    end
end


function Enemies:draw()
    for i, enemy in pairs(self.enemies) do
        local x, y = enemy.body:getWorldCenter()
        local x, y = game_cam:cameraCoords(x, y)
        if x > - CAMERA_RENDER_OFFSET and x < SCREEN_X + CAMERA_RENDER_OFFSET and y > - CAMERA_RENDER_OFFSET and y < SCREEN_Y + CAMERA_RENDER_OFFSET then
            enemy:draw()
        end
    end
end


function Enemies:drawOverheads()
    -- Bars and levels over them, after the time of day light so a cave doesnt dim them(see main)
    for i, enemy in pairs(self.enemies) do
        local x, y = game_cam:cameraCoords(enemy.body:getWorldCenter())
        if x > - CAMERA_RENDER_OFFSET and x < SCREEN_X + CAMERA_RENDER_OFFSET and y > - CAMERA_RENDER_OFFSET and y < SCREEN_Y + CAMERA_RENDER_OFFSET then
            -- The same hp bar as the player hud, small over the head(the hud keeps the trail per enemy)
            -- Dead enemies drop their bar, a boss has its own across the top of the screen(see Hud:drawBoss)
            if not enemy.dying and not enemy.boss then
                enemy.hud = enemy.hud or Hud:new(enemy)
                local ex, ey = enemy.body:getWorldCenter()
                enemy.hud:drawOverhead(ex, ey - (enemy.height or 0) / 2)
            end
        end
    end
end

function Enemies:drawCasting()
    -- Cast circles of enemies building a spell, drawn after the time of day light like the spells(see main)
    for i, enemy in pairs(self.enemies) do
        if enemy.casting ~= nil then
            EnemyCasting.draw(enemy)
        end
        if enemy.drawTells ~= nil then
            enemy:drawTells()       -- Where its attack will land(the Storm Elemental)
        end
    end
end


function Enemies:drawEcho()
    -- While the player wears the Echo Charm: a ring growing out of every enemy near it that stands in the dark,
    -- drawn after the light so the dark doesnt hide it, fainter further away
    -- (only this computer's player sees its own echoes)
    local viewer = Players.localPlayer
    if viewer == nil or viewer:isDead() or not (viewer.combatStats and viewer.combatStats.echoSight) then
        return
    end
    local px, py = viewer.body:getWorldCenter()
    local range = ECHO_RANGE * TILE_SIZE
    local t = love.timer.getTime()
    love.graphics.push("all")
    love.graphics.setLineWidth(2)
    for i, enemy in ipairs(self.enemies) do
        if not enemy.dying and enemy.body ~= nil and not enemy.body:isDestroyed() then
            local x, y = enemy.body:getWorldCenter()
            local d = distance(px, py, x, y)
            local r, g, b = Lighting.at(x, y)
            if d <= range and math.max(r, g, b) <= ECHO_DARK then
                local fade = 1 - d / range
                local size = math.max(enemy.width or TILE_SIZE, enemy.height or TILE_SIZE) / 2
                local phase = (t / ECHO_PULSE + i * 0.37) % 1   -- Every enemy on its own beat
                love.graphics.setColor(ECHO_COLOR[1], ECHO_COLOR[2], ECHO_COLOR[3], 0.9 * fade * (1 - phase))
                love.graphics.circle("line", x, y, size * (0.6 + phase))
                love.graphics.setColor(ECHO_COLOR[1], ECHO_COLOR[2], ECHO_COLOR[3], 0.8 * fade)
                love.graphics.circle("fill", x, y, 2)
            end
        end
    end
    love.graphics.pop()
end


function Enemies:boss()
    -- The boss being fought, nil when there is none
    for i, enemy in ipairs(self.enemies) do
        if enemy.boss and not enemy.dying then
            return enemy
        end
    end
    return nil
end


function Enemies:moveEnemies(x, y)
    for i, enemy in pairs(self.enemies) do
        enemy.move(x, y)
        enemy.wakeUp()
    end
end

function Enemies:addEnemy(enemy)
    table.insert(self.enemies, enemy)
end

function Enemies:removeEnemy(enemy)
    for i, e in ipairs(self.enemies) do
        if e == enemy then
            table.remove(self.enemies, i)
            return true
        end
    end
    return false
end


function Enemies:getEnemyByFixture(fixture)
    for i, enemy in pairs(self.enemies) do
        if enemy:isFixture(fixture) then
            return enemy
        end
    end
end

return Enemies