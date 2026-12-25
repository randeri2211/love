local Form = require "forms.form"
local SpellLook = require "magic.spellLook"
local Tending = require "magic.tending"

local Bullet = Form:new()

function Bullet:new(caster, params, x, y, dirX, dirY)
    local bullet = Form:new(caster)
    setmetatable(bullet,self)
    self.__index = self

    if caster == nil then
        return bullet
    end

    -- Values from the compiled spell params
    bullet.mass = 1
    bullet.form = "bullet"
    bullet.radius = params.radius
    bullet.speed = params.speed
    bullet.lifetime = params.lifetime
    bullet.damage = params.damage
    bullet.terrainDamage = params.terrainDamage
    bullet.color = params.color
    bullet.impactSize = math.max(18, params.radius * 3)
    bullet.gravityScale = params.gravityScale   -- Gravity makes the bullet fall in an arc
    bullet.gravityX, bullet.gravityY = params.gravityX, params.gravityY  -- Way it falls, down unless Gravity has an arrow
    bullet.bounces = params.bounces             -- Rebound, contacts left before the bullet breaks
    bullet.pierce = params.pierce               -- Enemies and blocks left it can pass through(Pierce rune)
    bullet.pierced = {}                         -- Fixtures it is passing through, their contacts stay off
    bullet.piercedBlocks = {}                   -- Blocks already pierced, so a block is only hit once
    bullet.inTerrain = nil                      -- Last checked position once it pierced a block(see pierceTerrain)
    bullet.fromBlock = Form.sourceBlock(params) -- Starts inside the mana block that sent it off, it flies out of it

    bullet:shoot(x, y, dirX, dirY)
    return bullet
end


function Bullet:updateVel()
    -- multiply by speed
    self.vel = {self.direction[1] * self.speed, self.direction[2] * self.speed}
    -- print("velx "..tostring(self.vel[1]).."\nvely "..tostring(self.vel[2]))
    self.body:setLinearVelocity(self.vel[1], self.vel[2])
end


function Bullet:shoot(x, y, dirX, dirY)
    -- Direction comes normalized from the spell
    self.direction = {dirX, dirY}
    self.body = love.physics.newBody(p_world, x + self.radius * self.direction[1], y + self.radius * self.direction[2], "dynamic")
    self.body:setBullet(true)
    -- Falling down uses the world gravity, any other way is pushed every frame instead(see update)
    self.customGravity = self.gravityX ~= 0 or self.gravityY ~= 1
    self.body:setGravityScale(self.customGravity and 0 or self.gravityScale)
    self.body:setLinearDamping(0)
    self.body:setMass(self.mass)

    self.shape = love.physics.newCircleShape(self.radius)
    self.fixture = love.physics.newFixture(self.body, self.shape, 1)
    self.fixture:setCategory(SPELLS_CATEGORY)
    self.fixture:setGroupIndex(-SPELLS_CATEGORY)

    -- Bouncing bullets keep their speed off every surface
    if self.bounces > 0 then
        self.fixture:setRestitution(1)
        self.fixture:setFriction(0)
    end

    -- Multiply the direction by speed
    self:updateVel()

    -- Spawned inside the ground(a child spell deep in terrain, casting into a wall), blocks in there have no hitboxes
    -- so the bullet follows the map from the start, a plain bullet stops at the block it is in
    local bx, by = self.body:getWorldCenter()
    local inside = map:solidAt(bx, by)
    if inside ~= nil and not self:isCaster(inside) then
        self.inTerrain = {bx, by}
    end
end


function Bullet:update(dt)
    -- Gravity the Gravity rune turned, as strong as the world gravity would be
    if self.customGravity and self.gravityScale ~= 0 then
        local force = self.body:getMass() * GRAVITY * self.gravityScale
        self.body:applyForce(self.gravityX * force, self.gravityY * force)
    end
    if self.tends ~= nil and self:tendCrops() then
        return
    end
    if self.digs and self:digDecor() then
        return
    end
    -- Only blocks next to air have physics bodies, so once inside terrain the tiles are checked on the map instead
    if self.inTerrain ~= nil and self:pierceTerrain() then
        return
    end
    self.lifetime = self.lifetime - dt
    if self.lifetime <= 0 then
        self:expire()
    end
end


function Bullet:tendCrops()
    -- The crops it flew over since the last step. Grow and Harvest are spent on the first that needs them, Pierce goes on
    -- to more. Returns true when that was the end of it
    local x, y = self.body:getWorldCenter()
    local fromX, fromY = self.tends.x or x, self.tends.y or y      -- Where it was the last step
    self.tends.x, self.tends.y = x, y
    return Tending.sweep(self, fromX, fromY, x, y, function(crop, cx, cy)
        local dx, dy = self:getDirection()
        self:showImpact(cx, cy)
        spells:trigger(self, "onHit", dx, dy, cx, cy)
        if self.pierce > 0 then
            self.pierce = self.pierce - 1
            return false
        end
        spells:destroy(self)
        return true
    end)
end


function Bullet:digDecor()
    -- The decorations it flew over since the last step: they have no hitbox, so a digging bullet looks for them on the map
    -- It is spent on the first one unless it pierces or bounces. Returns true when that was the end of it
    local x, y = self.body:getWorldCenter()
    local fromX, fromY = self.decorX or x, self.decorY or y
    self.decorX, self.decorY = x, y
    local steps = math.max(1, math.ceil(distance(fromX, fromY, x, y) / (TILE_SIZE / 4)))
    for i = 0, steps do
        local px, py = fromX + (x - fromX) * i / steps, fromY + (y - fromY) * i / steps
        local block = map:blockAt(px, py)
        if block ~= nil and block.decor and not self.piercedBlocks[block] then
            self.piercedBlocks[block] = true
            local dx, dy = self:getDirection()
            self:hit(block, px, py, dx, dy)
            if self.pierce > 0 then
                self.pierce = self.pierce - 1
            elseif self.bounces > 0 then
                self.bounces = self.bounces - 1
            else
                spells:destroy(self)
                return true
            end
        end
    end
    return false
end


function Bullet:pierceTerrain()
    -- Hits every block between the last checked position and now, in small steps so fast bullets dont skip tiles
    -- The last checked position is checked again so the block a bullet spawned in is hit too(blocks are only hit once)
    -- Returns true when the bullet ran out of pierce and stopped
    local fromX, fromY = self.inTerrain[1], self.inTerrain[2]
    local x, y = self.body:getWorldCenter()
    local dx, dy = self:getDirection()
    local steps = math.max(1, math.ceil(distance(fromX, fromY, x, y) / (TILE_SIZE / 4)))
    for i = 0, steps do
        local px, py = fromX + (x - fromX) * i / steps, fromY + (y - fromY) * i / steps
        local block = map:solidAt(px, py)
        if block ~= nil and not self.piercedBlocks[block] and not self:isCaster(block) then
            self.piercedBlocks[block] = true
            self:hit(block, px, py, dx, dy)
            if self.pierce > 0 then
                self.pierce = self.pierce - 1
            else
                spells:destroy(self)
                return true
            end
        end
    end
    self.inTerrain = {x, y}
    return false
end


function Bullet:getDirection()
    -- Current flight direction, gravity and bounces change it from the cast direction
    local vx, vy = self.body:getLinearVelocity()
    local size = math.sqrt(vx * vx + vy * vy)
    if size < 0.001 then
        return self.direction[1], self.direction[2]
    end
    return vx / size, vy / size
end


function Bullet:onContact(fixture, entity, contact)
    -- It flies through whoever cast it
    if self:isCaster(entity) then
        contact:setEnabled(false)
        return
    end
    if self.pierced[fixture] then
        return
    end
    -- A block already pierced through the map(see pierceTerrain) keeps letting the bullet through
    if entity ~= nil and self.piercedBlocks[entity] then
        self.pierced[fixture] = true
        contact:setEnabled(false)
        return
    end
    local dx, dy = self:getDirection()

    -- Pierce, enemies and blocks are hit and passed through(children keep the bullet direction)
    -- Blocks take the terrain damage as usual, every block or enemy passed uses one pierce
    if self.pierce > 0 and entity ~= nil then
        self.pierce = self.pierce - 1
        self.pierced[fixture] = true
        contact:setEnabled(false)
        local x, y = self.body:getWorldCenter()
        self:hit(entity, x, y, dx, dy)
        if entity.type == "Block" then
            -- Inside the terrain the blocks have no bodies, the bullet follows the map from here
            self.piercedBlocks[entity] = true
            self.inTerrain = self.inTerrain or {x, y}
        end
        return
    end

    -- Child spells bounce off the hit surface(reflect the direction across the normal, works for either normal sign)
    local nx, ny = contact:getNormal()
    local dot = dx * nx + dy * ny
    -- Children start off the hit surface: the contact point moved out a bullet radius(the normal turned to face
    -- the way the bullet came from), starting on the surface they would hit it again right away or start inside it
    local x, y = contact:getPositions()
    if x == nil then
        x, y = self.body:getWorldCenter()
    else
        local out = dot > 0 and -1 or 1
        x, y = x + out * nx * self.radius, y + out * ny * self.radius
    end
    self:hit(entity, x, y, dx - 2 * dot * nx, dy - 2 * dot * ny, dx, dy)

    if self.bounces > 0 then
        -- Rebound, the physics bounces the body off the surface
        self.bounces = self.bounces - 1
    else
        spells:destroy(self)
    end
end


function Bullet:preSolve(fixture, contact)
    -- Physics turns contacts back on every step, so the ones it is piercing(and its caster) are turned off again
    if self.pierced[fixture] or self:isCaster(getEntityFromFixture(fixture)) then
        contact:setEnabled(false)
    end
end


function Bullet:fxSpot()
    -- Where its element particles come from: the orb, and how many a second
    local x, y = self.body:getWorldCenter()
    return x, y, self.radius * 0.8, 45
end


function Bullet:draw()
    -- The body of its elements shaped by its runes, or an orb in the spell color
    local x, y = self.body:getWorldCenter()
    local dx, dy = self:getDirection()
    SpellLook.projectile(self, x, y, dx, dy, self.radius)
end


function Bullet:isFixture(fixture)
    return self.fixture == fixture
end


function Bullet:destroy()
    self.body:destroy()
end

return Bullet
