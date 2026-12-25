-- The bound helpers in the world(see entities/helper), kept apart from the enemies so nothing that looks for enemies
-- finds them. Each is moved by its binding stone's update, the ones whose stone didnt run this step freeze where they are
local Hud = require "ui.hud"
local EnemyCasting = require "magic.enemyCasting"

local Helpers = {}
Helpers.__index = Helpers


function Helpers.new()
    return setmetatable({list = {}}, Helpers)
end


function Helpers:add(helper)
    table.insert(self.list, helper)
end


function Helpers:remove(helper)
    for i, each in ipairs(self.list) do
        if each == helper then
            table.remove(self.list, i)
            return true
        end
    end
    return false
end


function Helpers:nearestGuard(x, y)
    -- The living guard nearest to a love point and how far it is, nil for none(see Enemy:foe)
    local best, bestFar = nil, math.huge
    for i, helper in ipairs(self.list) do
        if helper:isGuard() and not helper:isDead() then
            local hx, hy = helper.body:getWorldCenter()
            local far = distance(x, y, hx, hy)
            if far < bestFar then
                best, bestFar = helper, far
            end
        end
    end
    return best, best ~= nil and bestFar or nil
end


function Helpers:update()
    -- After the blocks ran(see Simulation.update)
    for i = #self.list, 1, -1 do
        local helper = self.list[i]
        local stone = helper.stone
        if map:peek(stone.mx, stone.my) ~= stone then
            stone:release()
        elseif not helper.ran and helper.body:isActive() then
            helper:freeze()
        end
        helper.ran = false
    end
end


function Helpers:draw()
    for i, helper in ipairs(self.list) do
        local x, y = game_cam:cameraCoords(helper.body:getWorldCenter())
        if x > -CAMERA_RENDER_OFFSET and x < SCREEN_X + CAMERA_RENDER_OFFSET and y > -CAMERA_RENDER_OFFSET
            and y < SCREEN_Y + CAMERA_RENDER_OFFSET then
            helper:draw()
            if helper:isGuard() and not helper.dying then
                helper.hud = helper.hud or Hud:new(helper)
                local hx, hy = helper.body:getWorldCenter()
                helper.hud:drawOverhead(hx, hy - helper.height / 2)
            end
        end
    end
end


function Helpers:drawCasting()
    -- The circles guards are building, after the light like the enemies'(see Enemies:drawCasting)
    for i, helper in ipairs(self.list) do
        if helper.casting ~= nil then
            EnemyCasting.draw(helper)
        end
    end
end

return Helpers
