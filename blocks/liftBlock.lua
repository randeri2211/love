local Block = require "blocks.block"
local HPBar = require "components.hpBar"
local Players = require "entities.players"

-- A lift: in the column over it, up to LIFT_HEIGHT tiles or the first solid block, nothing falls. A player floats there
-- and goes up with JUMP_KEY or AIM_UP_KEY and down with AIM_DOWN_KEY(see Player:move), automatons ride it on their routes
-- (see world_utils/pathfinder). Platforms in the column are passed through, so floors can have one across it
-- Every computer moves its own player, and the column is only read from the blocks, so nothing about it is sent
local LiftBlock = Block:new()


function LiftBlock:new(x, y, width, height)
    local block = Block:new(x, y, width, height)
    setmetatable(block, self)
    self.__index = self
    if x == nil then
        return block
    end

    block.name = "Lift"
    block.tile = "lift"
    block.damageThreshold = 1
    block.hpBar = HPBar(25, 25, 0)

    return block
end
LiftBlock.lift = true       -- Kept in map.lifts while loaded(see Map:trackNode)


function LiftBlock.over(tx, ty)
    -- The lift whose column a tile is in, nil when it is in none
    for down = 1, LIFT_HEIGHT do
        local block = map:blockAt(tx * TILE_SIZE, (ty + down) * TILE_SIZE)
        if block ~= nil and block.lift then
            return block
        elseif block ~= nil and block.solid then
            return nil
        end
    end
    return nil
end


function LiftBlock:top()
    -- The highest row of its column
    local tx, row = math.floor(self.x / TILE_SIZE), math.floor(self.y / TILE_SIZE)
    local highest = row
    for up = 1, LIFT_HEIGHT do
        local block = map:blockAt(tx * TILE_SIZE, (row - up) * TILE_SIZE)
        if block ~= nil and block.solid then
            break
        end
        highest = row - up
    end
    return highest
end


function LiftBlock.carry(who, up, down)
    -- The speed up or down a lift gives a body whose feet are in a column, nil when they are in none
    -- At the top it stops with the feet at the bottom of the highest tile, level with a floor beside it
    local x, y = who.body:getWorldCenter()
    local feet = y + who.height / 2
    local tx, ty = math.floor(x / TILE_SIZE), math.floor((feet - 2) / TILE_SIZE)
    local lift = LiftBlock.over(tx, ty)
    if lift == nil then
        return nil
    end
    local speed = 0
    if up then
        local ceiling = (lift:top() + 1) * TILE_SIZE
        local head = math.ceil(who.height / TILE_SIZE) - 1      -- Its head needs room under a roof
        local above = map:blockAt(tx * TILE_SIZE, (lift:top() - 1) * TILE_SIZE)
        if above ~= nil and above.solid then
            ceiling = ceiling + head * TILE_SIZE
        end
        speed = -math.min(LIFT_SPEED, math.max(0, (feet - ceiling) / TICK))
    elseif down then
        speed = LIFT_SPEED
    end
    return speed
end


local fade = nil        -- A strip going from clear at its top to white at its bottom, stretched over a column

local function fadeImage()
    if fade == nil then
        local data = love.image.newImageData(1, 64)
        data:mapPixel(function(x, y) return 1, 1, 1, y / 63 end)
        fade = love.graphics.newImage(data)
        fade:setFilter("linear", "linear")
    end
    return fade
end


function LiftBlock:drawBeam()
    -- The column, brighter at its edges and fading to nothing at its top, with motes going up in it. World space, after the light
    local rows = math.floor(self.y / TILE_SIZE) - self:top()
    if rows <= 0 then
        return
    end
    local h, t = rows * TILE_SIZE, love.timer.getTime()
    local r, g, b = LIFT_COLOR[1], LIFT_COLOR[2], LIFT_COLOR[3]
    local strip, edge = fadeImage(), ART_SCREEN * 2
    local tall = h / strip:getHeight()
    love.graphics.setColor(r, g, b, 0.10)
    love.graphics.draw(strip, self.x, self.y - h, 0, self.width, tall)
    love.graphics.setColor(r, g, b, 0.35)
    love.graphics.draw(strip, self.x, self.y - h, 0, edge, tall)
    love.graphics.draw(strip, self.x + self.width - edge, self.y - h, 0, edge, tall)
    for i = 1, rows do
        local part = (t * (0.18 + (i % 3) * 0.05) + i * 0.618) % 1
        love.graphics.setColor(r, g, b, 0.8 * (1 - part))
        local x = self.x + 4 + ((i * 37) % (self.width - 10))
        love.graphics.rectangle("fill", math.floor(x / 2) * 2, math.floor((self.y - part * h) / 2) * 2, 3, 3)
    end
    love.graphics.setColor(1, 1, 1, 1)
end


LiftBlock.recipes = {{station = "Forge", tier = 3, category = "Building", inputs = {{item = "Stone", count = 8}, {item = "IronBar", count = 2}}}}
registerBlock("Lift", LiftBlock)

return LiftBlock
