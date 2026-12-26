-- Projectiles that arent spells: a skeleton's arrows(see entities/skeletonArcher)
-- They are moved by hand instead of by physics: every frame an arrow falls a little and checks the path it covered
-- for a solid block(it sticks in it for a while, a mana block takes the hit and fires back) or a player(plain damage)
local Players = require "entities.players"
local Sound = require "world_utils.sound"
local Projectiles = {}


function Projectiles:new()
    local projectiles = {}
    setmetatable(projectiles, self)
    self.__index = self
    projectiles.list = {}
    return projectiles
end


function Projectiles:shoot(owner, x, y, vx, vy, damage)
    -- An arrow from owner(who it doesnt hit), flying at vx, vy
    table.insert(self.list, {owner = owner, x = x, y = y, vx = vx, vy = vy, damage = damage, life = 6})
    Sound.at("bow", x, y)
end


local function playerAt(x, y)
    -- The living player or guarding automaton whose body a point is inside, nil for none
    local function inside(each)
        if each:isDead() then
            return false
        end
        local px, py = each.body:getWorldCenter()
        return math.abs(x - px) <= each.width / 2 and math.abs(y - py) <= each.height / 2
    end
    for i, each in ipairs(Players.all) do
        if inside(each) then
            return each
        end
    end
    for i, automaton in ipairs(map.automatons ~= nil and map.automatons.list or {}) do
        if automaton:isGuard() and inside(automaton) then
            return automaton
        end
    end
    return nil
end


function Projectiles:update(dt)
    -- On a joined computer the arrows are what the host sends(see network/entitySync), they only fly between
    -- snapshots and never hit
    if self.remote then
        for i, arrow in ipairs(self.list) do
            if arrow.stuck == nil then
                arrow.vy = arrow.vy + GRAVITY * ARROW_GRAVITY * dt
                arrow.x, arrow.y = arrow.x + arrow.vx * dt, arrow.y + arrow.vy * dt
            end
        end
        return
    end
    for i = #self.list, 1, -1 do
        local arrow = self.list[i]
        if arrow.stuck ~= nil then
            arrow.stuck = arrow.stuck - dt
            if arrow.stuck <= 0 then
                table.remove(self.list, i)
            end
        else
            arrow.vy = arrow.vy + GRAVITY * ARROW_GRAVITY * dt
            local nx, ny = arrow.x + arrow.vx * dt, arrow.y + arrow.vy * dt
            -- The path in small steps, so a fast arrow never skips a tile or a player
            local steps = math.max(1, math.ceil(distance(arrow.x, arrow.y, nx, ny) / (TILE_SIZE / 4)))
            local done = false
            for s = 1, steps do
                local px, py = arrow.x + (nx - arrow.x) * s / steps, arrow.y + (ny - arrow.y) * s / steps
                local hit = playerAt(px, py)
                if hit ~= nil then
                    hit:damage(arrow.damage, nil, nil, arrow.owner)
                    hit:push(arrow.vx * 0.3, -TILE_SIZE * 2)
                    table.remove(self.list, i)
                    done = true
                    break
                end
                local block = map:solidAt(px, py)
                if block ~= nil then
                    -- A mana block takes a hit like from a touch and fires back at the archer(see ManaBlock:damage)
                    if block.name == "ManaBlock" then
                        block:damage(arrow.damage * MANA_BLOCK_CONTACT_SCALE, arrow.damage, arrow.owner)
                    end
                    arrow.x, arrow.y = px, py
                    arrow.stuck = ARROW_STUCK_TIME
                    done = true
                    break
                end
            end
            if not done then
                arrow.x, arrow.y = nx, ny
                arrow.life = arrow.life - dt
                if arrow.life <= 0 then
                    table.remove(self.list, i)
                end
            end
        end
    end
end


function Projectiles:draw()
    -- An arrow along the way it flies: the shaft, a head and the fletching
    love.graphics.push("all")
    for i, arrow in ipairs(self.list) do
        local angle = math.atan2(arrow.vy, arrow.vx)
        local alpha = arrow.stuck ~= nil and math.min(1, arrow.stuck / 0.5) or 1
        love.graphics.push()
        love.graphics.translate(arrow.x, arrow.y)
        love.graphics.rotate(angle)
        love.graphics.setLineWidth(2)
        love.graphics.setColor(0.55, 0.42, 0.28, alpha)
        love.graphics.line(-TILE_SIZE * 0.7, 0, 0, 0)
        love.graphics.setColor(0.75, 0.76, 0.8, alpha)
        love.graphics.polygon("fill", 0, -3, 6, 0, 0, 3)
        love.graphics.setColor(0.9, 0.9, 0.85, alpha)
        love.graphics.line(-TILE_SIZE * 0.7, -3, -TILE_SIZE * 0.55, 0, -TILE_SIZE * 0.7, 3)
        love.graphics.pop()
    end
    love.graphics.pop()
end


function Projectiles:clear()
    self.list = {}
end

return Projectiles
