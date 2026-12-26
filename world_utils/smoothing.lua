local Humanoid = require "animations.humanoid"
local Players = require "entities.players"

-- Smooth drawing between game steps(see the fixed tick in main.lua)
-- The game runs in steps of TICK seconds, the screen draws more often: each frame moving bodies are shown part of the
-- way from where they were before the latest step to where they are now, then put back before the next step
-- remember: before each step, where every moving body is
-- apply: before drawing, each body that moved in the latest step is set between the two(alpha 0 is the old place,
-- 1 the new), and the rigs of players and humanoid enemies are hung on them again
-- restore: after drawing, every body goes back to where the game has it
local Smoothing = {}

local step = 0      -- Steps remembered so far, a body is blended only when it was remembered before the latest one
-- The bodies of the latest step only, emptied before each step. Not weak tables: Lua 5.1 lets the garbage collector
-- release a body(its LOVE object) before it takes it out of a weak table, and touching it then crashes
local lastX = {}
local lastY = {}
local stepOf = {}
local moved = {}        -- Bodies set between their two places while drawing, with where the game has them
local realX, realY = {}, {}
local count = 0
local world = nil       -- The physics world the bodies are in, a new one(a world loaded) has released every old body


local function sameWorld()
    -- False once the physics world changed, then everything remembered is forgotten, its bodies cant be touched
    if world == p_world then
        return true
    end
    world = p_world
    step, count = step + 1, 0
    moved, realX, realY = {}, {}, {}
    lastX, lastY, stepOf = {}, {}, {}
    return false
end


function Smoothing.remember()
    -- Before a step: where every awake, moving body is
    Smoothing.restore()
    sameWorld()
    step = step + 1
    for body in pairs(stepOf) do
        lastX[body], lastY[body], stepOf[body] = nil, nil, nil
    end
    for i, body in ipairs(p_world:getBodies()) do
        if body:getType() ~= "static" and body:isAwake() then
            lastX[body], lastY[body] = body:getPosition()
            stepOf[body] = step
        end
    end
end


local function placeRigs()
    -- Rigs hang from their bodies(see Humanoid.place), so they follow the bodies just moved
    local function place(entity)
        local anim = entity.anim
        if anim ~= nil and anim.feetDrop ~= nil and entity.body ~= nil and not entity.body:isDestroyed()
            and entity.dying == nil then
            local x, y = entity.body:getWorldCenter()
            Humanoid.place(anim, x, y, entity.height)
        end
    end
    for i, each in ipairs(Players.all) do
        place(each)
    end
    if map ~= nil and map.enemies ~= nil and map.automatons ~= nil then
        for i, enemy in ipairs(map.enemies.enemies) do
            place(enemy)
        end
        for i, automaton in ipairs(map.automatons.list) do
            place(automaton)
        end
    end
end


function Smoothing.apply(alpha)
    -- Before drawing: bodies that moved in the latest step between their two places
    Smoothing.restore()
    if not sameWorld() then
        return
    end
    for body, at in pairs(stepOf) do
        if at == step and not body:isDestroyed() then
            local x, y = body:getPosition()
            local fromX, fromY = lastX[body], lastY[body]
            if x ~= fromX or y ~= fromY then
                count = count + 1
                moved[count], realX[count], realY[count] = body, x, y
                body:setPosition(fromX + (x - fromX) * alpha, fromY + (y - fromY) * alpha)
            end
        end
    end
    if count > 0 then
        placeRigs()
    end
end


function Smoothing.restore()
    -- After drawing(and before any step): every body back where the game has it
    if count == 0 or not sameWorld() then
        return
    end
    for i = 1, count do
        local body = moved[i]
        if not body:isDestroyed() then
            body:setPosition(realX[i], realY[i])
        end
        moved[i] = nil
    end
    count = 0
    placeRigs()
end

return Smoothing
