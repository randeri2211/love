local Form = require "forms.form"
local Players = require "entities.players"
local SpellLook = require "magic.spellLook"

local Area = Form:new()
Area.aroundShields = true      -- See Form:hit

function Area:new(caster, params, x, y, dirX, dirY)
    local area = Form:new(caster)
    setmetatable(area,self)
    self.__index = self

    area.form = "area"
    if caster == nil then
        return area
    end

    -- Values from the compiled spell params
    area.damage = params.damage
    area.terrainDamage = params.terrainDamage
    area.areaRadius = params.areaRadius
    area.expandTime = params.expandTime     -- Seconds to grow to full size
    area.lifetime = params.lifetime
    area.pull = params.pull                 -- Gravity, pulls enemies toward the center
    area.color = params.color

    -- Cast directly it appears in front of the cast point, from a trigger it centers on the hit point
    -- Split copies spread further out either way
    local dist = params.areaRadius * 0.6 * (params.count - 1)
    if not params.triggered then
        dist = dist + params.areaRadius
    end
    area.x, area.y = x + dirX * dist, y + dirY * dist
    area.direction = {dirX, dirY}
    area.time = 0
    area.hits = {}      -- Everything already hit, the burst hits each thing once

    return area
end


function Area:currentRadius()
    return self.areaRadius * math.min(1, self.time / self.expandTime)
end


local function overlapsBox(cx, cy, radius, x1, y1, x2, y2)
    -- True when a circle touches a box, using the point of the box closest to the circle center
    local px = math.max(x1, math.min(cx, x2))
    local py = math.max(y1, math.min(cy, y2))
    return distance(cx, cy, px, py) <= radius
end


function Area:query(radius)
    -- Blocks and enemies overlapping the circle not hit yet(collected first, so nothing is destroyed mid query)
    -- Returns {entity, fixture(enemies only), x, y}
    local found = {}

    -- Creatures: every enemy and the player, not the caster. Their fixtures are checked straight from the enemy list,
    -- a physics query would call back for every block hitbox in the box too, many times the cost with hundreds of areas
    local reach = radius + CREATURE_REACH
    local function creature(entity, fixture)
        -- Far ones are left out by where they were this frame(plain numbers) before asking physics anything
        if entity.x ~= nil and (math.abs(entity.x - self.x) > reach or math.abs(entity.y - self.y) > reach) then
            return
        end
        if fixture ~= nil and not fixture:isDestroyed() and fixture:getBody():isActive() and not self:isCaster(entity) then
            local category = fixture:getCategory()
            if category == ENEMY_CATEGORY or category == PLAYER_CATEGORY or category == AUTOMATON_CATEGORY then
                local x1, y1, x2, y2 = fixture:getBoundingBox()
                if overlapsBox(self.x, self.y, radius, x1, y1, x2, y2) then
                    table.insert(found, {entity = entity, fixture = fixture, x = (x1 + x2) / 2, y = (y1 + y2) / 2})
                end
            end
        end
    end
    for i, enemy in pairs(map.enemies.enemies) do
        if enemy.body ~= nil and not enemy.body:isDestroyed() then
            creature(enemy, enemy.fixture)
        end
    end
    for i, each in ipairs(Players.all) do
        for j, fixture in ipairs(each.fixtures or {}) do
            creature(each, fixture)
        end
    end
    for i, automaton in ipairs(map.automatons ~= nil and map.automatons.list or {}) do
        for j, fixture in ipairs(automaton:isGuard() and automaton.fixtures or {}) do
            creature(automaton, fixture)
        end
    end

    -- Blocks come from the map tiles under the circle, blocks inside the ground have no hitbox for physics to find
    -- Only while it grows: blocks dont move and each is hit once, a full grown area has found every block it will
    if radius <= (self.blocksScanned or -1) then
        return found
    end
    self.blocksScanned = radius
    for tx = math.floor((self.x - radius) / TILE_SIZE), math.floor((self.x + radius) / TILE_SIZE) do
        for ty = math.floor((self.y - radius) / TILE_SIZE), math.floor((self.y + radius) / TILE_SIZE) do
            local block = map:blockAt(tx * TILE_SIZE, ty * TILE_SIZE)
            if self:reaches(block) and not self.hits[block] and not self:isCaster(block)
                and overlapsBox(self.x, self.y, radius, block.x, block.y, block.x + block.width, block.y + block.height) then
                table.insert(found, {entity = block, x = block.x + block.width / 2, y = block.y + block.height / 2})
            elseif block ~= nil and block.tendable and self.tends ~= nil and not self.hits[block]
                and overlapsBox(self.x, self.y, radius, block.x, block.y, block.x + block.width, block.y + block.height) then
                self.hits[block] = true
                block:tend(self.tends, self.player)
            end
        end
    end
    return found
end


function Area:update(dt)
    self.time = self.time + dt
    local radius = self:currentRadius()

    for i, found in ipairs(self:query(radius)) do
        local fixture = found.fixture
        -- Enemies hit earlier in this loop may already be gone
        if fixture == nil or not fixture:isDestroyed() then
            local entity = found.entity or getEntityFromFixture(fixture)
            local key = entity or fixture
            -- Direction from the center outward, for child spells
            local dx, dy = found.x - self.x, found.y - self.y
            local size = math.sqrt(dx * dx + dy * dy)
            if size > 0.001 then
                dx, dy = dx / size, dy / size
            else
                dx, dy = self.direction[1], self.direction[2]
            end

            if not self.hits[key] then
                self.hits[key] = true
                self:hit(entity, found.x, found.y, dx, dy)
            end

            -- Gravity pulls enemies that survived toward the center
            if self.pull > 0 and fixture ~= nil and not fixture:isDestroyed() then
                local body = fixture:getBody()
                local bx, by = body:getPosition()
                local step = math.min(size, AREA_PULL_SPEED * self.pull * dt)
                body:setPosition(bx - dx * step, by - dy * step)
            end
        end
    end

    if self.time >= self.lifetime then
        self:expire()
    end
end


function Area:light(add)
    -- A burst lights more while it grows, then fades with it
    if self:currentRadius() <= 0 then
        return
    end
    local fadeTime = math.max(0.001, self.lifetime - self.expandTime)
    local fade = 1 - math.max(0, (self.time - self.expandTime) / fadeTime)
    add(self.x, self.y, self.color or {1, 1, 1}, self:lightStrength(AREA_LIGHT) * fade)
end


function Area:fxSpot()
    -- A random spot on the edge of the burst as it grows
    local radius = self:currentRadius()
    local angle = love.math.random() * math.pi * 2
    return self.x + math.cos(angle) * radius, self.y + math.sin(angle) * radius, 4, 80
end


function Area:draw()
    local radius = self:currentRadius()
    if radius <= 0 then
        return
    end
    -- Fades out after it finished growing
    local fadeTime = math.max(0.001, self.lifetime - self.expandTime)
    local fade = 1 - math.max(0, (self.time - self.expandTime) / fadeTime)
    SpellLook.burst(self, self.x, self.y, radius, math.max(0, fade), self.pull > 0)
end

return Area
