local Players = require "entities.players"

-- The Prospector's Loupe(oreSight, see items/trinkets): ores near the wearer glint through the rock in their own color
-- Only this computer's player sees its own. The ores are looked up every ORE_SIGHT_REFRESH, not every frame
local OreSight = {}

local found = {}            -- {x, y(love, the tile's center), color, d(tiles away)}
local lookedAt = nil        -- When, by love.timer
local lookedOn = nil        -- The map they are from


function OreSight.look(px, py)
    -- Every ore within ORE_SIGHT_RANGE tiles of a love point, only in chunks that are loaded already
    local list = {}
    local tx, ty = math.floor(px / TILE_SIZE), math.floor(py / TILE_SIZE)
    for dx = -ORE_SIGHT_RANGE, ORE_SIGHT_RANGE do
        for dy = -ORE_SIGHT_RANGE, ORE_SIGHT_RANGE do
            local d = math.sqrt(dx * dx + dy * dy)
            if d <= ORE_SIGHT_RANGE then
                local block = map:peek(loveToMap((tx + dx) * TILE_SIZE, (ty + dy) * TILE_SIZE))
                if block and block.ore ~= nil then
                    table.insert(list, {x = (tx + dx + 0.5) * TILE_SIZE, y = (ty + dy + 0.5) * TILE_SIZE, color = block.ore.color, d = d})
                end
            end
        end
    end
    return list
end


function OreSight.draw()
    -- World space, over the light so the dark doesnt hide it: a glint on every ore that runs outward from the wearer
    local viewer = Players.localPlayer
    if viewer == nil or viewer:isDead() or not viewer:perk("oreSight") then
        lookedAt = nil
        return
    end
    local now = love.timer.getTime()
    if lookedAt == nil or lookedOn ~= map or now - lookedAt >= ORE_SIGHT_REFRESH then
        found = OreSight.look(viewer.body:getWorldCenter())
        lookedAt, lookedOn = now, map
    end
    love.graphics.push("all")
    love.graphics.setBlendMode("add")
    for i, ore in ipairs(found) do
        local beat = (now / ORE_SIGHT_PULSE - ore.d / ORE_SIGHT_RANGE) % 1
        local alpha = (0.2 + 0.8 * (1 - beat) ^ 3) * (1 - 0.6 * ore.d / ORE_SIGHT_RANGE)
        local c = ore.color
        local px = TILE_SIZE / 16
        love.graphics.setColor(c[1], c[2], c[3], alpha)
        -- A four pointed glint in steps of art pixels
        love.graphics.rectangle("fill", ore.x - px, ore.y - 4 * px, 2 * px, 8 * px)
        love.graphics.rectangle("fill", ore.x - 4 * px, ore.y - px, 8 * px, 2 * px)
        love.graphics.rectangle("fill", ore.x - 2 * px, ore.y - 2 * px, 4 * px, 4 * px)
    end
    love.graphics.pop()
end

return OreSight
