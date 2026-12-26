-- The bound automatons in the world(see entities/automaton), kept apart from the enemies so nothing that looks for enemies
-- finds them. Each is moved by its core's update(see entities/automatonCore), the ones whose core didnt run this step freeze where they are
local Hud = require "ui.hud"
local EnemyCasting = require "magic.enemyCasting"

local Automatons = {}
Automatons.__index = Automatons


function Automatons.new()
    return setmetatable({list = {}}, Automatons)
end


function Automatons:add(automaton)
    table.insert(self.list, automaton)
end


function Automatons:remove(automaton)
    for i, each in ipairs(self.list) do
        if each == automaton then
            table.remove(self.list, i)
            return true
        end
    end
    return false
end


function Automatons:nearestGuard(x, y)
    -- The living guard nearest to a love point and how far it is, nil for none(see Enemy:foe)
    local best, bestFar = nil, math.huge
    for i, automaton in ipairs(self.list) do
        if automaton:isGuard() and not automaton:isDead() then
            local hx, hy = automaton.body:getWorldCenter()
            local far = distance(x, y, hx, hy)
            if far < bestFar then
                best, bestFar = automaton, far
            end
        end
    end
    return best, best ~= nil and bestFar or nil
end


function Automatons:update()
    -- After the blocks ran(see Simulation.update)
    for i = #self.list, 1, -1 do
        local automaton = self.list[i]
        local core = automaton.core
        if not core:isPlaced() then
            core:release()
        elseif not automaton.ran and automaton.body:isActive() then
            automaton:freeze()
        end
        automaton.ran = false
    end
end


function Automatons:draw()
    for i, automaton in ipairs(self.list) do
        local x, y = game_cam:cameraCoords(automaton.body:getWorldCenter())
        if x > -CAMERA_RENDER_OFFSET and x < SCREEN_X + CAMERA_RENDER_OFFSET and y > -CAMERA_RENDER_OFFSET
            and y < SCREEN_Y + CAMERA_RENDER_OFFSET then
            automaton:draw()
        end
    end
end


function Automatons:drawOverheads()
    -- The bars and level of guards, after the light like the enemies'(see Enemies:drawOverheads)
    for i, automaton in ipairs(self.list) do
        local x, y = game_cam:cameraCoords(automaton.body:getWorldCenter())
        if x > -CAMERA_RENDER_OFFSET and x < SCREEN_X + CAMERA_RENDER_OFFSET and y > -CAMERA_RENDER_OFFSET
            and y < SCREEN_Y + CAMERA_RENDER_OFFSET then
            if automaton:isGuard() and not automaton.dying then
                automaton.hud = automaton.hud or Hud:new(automaton)
                local hx, hy = automaton.body:getWorldCenter()
                automaton.hud:drawOverhead(hx, hy - automaton.height / 2)
            end
        end
    end
end


function Automatons:drawCasting()
    -- The circles guards are building, after the light like the enemies'(see Enemies:drawCasting)
    for i, automaton in ipairs(self.list) do
        if automaton.casting ~= nil then
            EnemyCasting.draw(automaton)
        end
    end
end

return Automatons
