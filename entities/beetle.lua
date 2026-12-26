local Enemy = require "entities.enemy"
local Entity = require "entities.entity"
local Movement = require "components.movement"
local Biomes = require "world_utils.biomes"
local Levels = require "components.stats.levels"

-- Beetles, the easy creature of the day: they wander about, run at a player they notice and nip by touch
-- A hit throws one on its back, where it kicks its legs and hurts nobody until it rights itself
-- Their shell takes the color of the biome they appear in
local Beetle = Enemy:new()
registerEntity("Beetle", Beetle)
Beetle.loot = {{item = "PlantFiber", chance = 0.5}}
-- Where it appears(see Zombie.spawns): the surface by day, not the marsh, where its bog would hide one
Beetle.spawns = {
    {biome = "Plains", where = "surface", weight = 8, group = {1, 2}, time = "day"},
    {biome = "Desert", where = "surface", weight = 7, group = {1, 2}, time = "day"},
    {biome = "Snow", where = "surface", weight = 6, group = {1, 2}, time = "day"},
}
Beetle.xpReward = BEETLE_XP
Beetle.footstep = {length = 0.5, volume = 0.35, pitch = 1.5}
-- Where its level's stat points go: mostly its shell
Beetle.build = {constitution = 5, swiftness = 3, strength = 2}

local WANDER_SPEED = 0.4        -- Of its running speed while no player is near
local WANDER_TIME = {1.5, 4}    -- Seconds it goes on(or rests) before it does something else
local STEP_TIME = 0.1           -- Seconds a leg frame shows at a full run
local KICK_TIME = 0.12          -- And a kick on its back

-- Frames from the beetle sheet(creatures/beetle.png): two steps and two kicks in columns, a shell color per row
local SHEET_CELL = {14, 9}      -- Cell size at the 16 pixel layout, the frame sits at the bottom middle
local ROWS = {Plains = 1, Desert = 2, Snow = 3}
local sheet, quad = nil, nil


function Beetle:new(x, y)
    local beetle = Entity:new(x, y, BEETLE_HP)
    setmetatable(beetle, self)
    self.__index = self
    if x == nil or y == nil then
        return beetle
    end

    beetle.name = "Beetle"
    beetle.radius = TILE_SIZE * 0.3
    beetle.width = TILE_SIZE * 0.85
    beetle.height = beetle.radius * 2
    beetle.movement = Movement(BEETLE_SPEED, BASE_JUMP_HEIGHT * 0.6)
    beetle.hpBar.regen, beetle.hpBar.baseRegen = 0, 0
    beetle.contactDamage = BEETLE_TOUCH
    beetle.direction = love.math.random() < 0.5 and "left" or "right"
    beetle.walkTime = 0
    beetle.flipTime = 0         -- Seconds left on its back
    beetle.wanderTime = 0
    beetle.wandering = false
    local biome = Biomes.surface(math.floor(x / TILE_SIZE), map.seed, map.settings)
    beetle.row = ROWS[biome.name] or 1
    Levels.setLevel(beetle, Levels.roll(Levels.forPosition(x, y)), self.build)

    beetle.body:setFixedRotation(true)
    beetle.body:setSleepingAllowed(false)
    beetle.body:setLinearDamping(LINEAR_DAMPING)
    local shape = love.physics.newCircleShape(beetle.radius)
    beetle.fixture = love.physics.newFixture(beetle.body, shape, 1)
    beetle.fixture:setCategory(ENEMY_CATEGORY)
    beetle.fixture:setGroupIndex(-ENEMY_CATEGORY)
    beetle.fixture:setFriction(0)
    beetle.fixture:setUserData(beetle)
    return beetle
end


function Beetle:face(direction)
    self.direction = direction
    self.facing = direction
end


function Beetle:update(dt)
    local foe = self:foe()     -- The player it is after(see Enemy:foe)
    if self.dying ~= nil then
        self:updateDying(dt)
        return
    end
    if not self:keepLoaded() then
        return
    end
    Entity.update(self, dt)
    self:hitManaBlocks(dt)
    groundRay(self)
    self.body:setGravityScale(self:gravityScale())
    self.flipTime = math.max(0, self.flipTime - dt)
    self.contactDamage = self.flipTime > 0 and 0 or BEETLE_TOUCH      -- Harmless on its back

    local x, y = self.body:getWorldCenter()
    local px, py = foe.body:getWorldCenter()
    local vx, vy = self.body:getLinearVelocity()
    local dx = px - x
    vx = self.movement.pushX or 0
    local walking = false
    if self.flipTime <= 0 then
        local near = self:notices(dx, py - y) and not foe:isDead()
        local speed = self.movement.maxSpeed
        if near or self:alerted() then
            walking = math.abs(dx) > self.width / 2
            self:face(dx > 0 and "right" or "left")
        else
            -- Wanders: goes one way for a while, then rests or turns
            self.wanderTime = self.wanderTime - dt
            if self.wanderTime <= 0 then
                self.wanderTime = WANDER_TIME[1] + love.math.random() * (WANDER_TIME[2] - WANDER_TIME[1])
                self.wandering = not self.wandering
                if love.math.random() < 0.5 then
                    self:face(self.direction == "right" and "left" or "right")
                end
            end
            walking = self.wandering
            speed = speed * WANDER_SPEED
        end
        if walking then
            local side = self.direction == "right" and 1 or -1
            vx = vx + side * speed
            -- Hops up a block in its way, turns around at a wall
            if self.grounded and map:solidAt(x + side * (self.width / 2 + 4), y) then
                if not map:solidAt(x + side * (self.width / 2 + 4), y - TILE_SIZE) then
                    vy = -self.movement.jumpHeight
                elseif not near then
                    self:face(side > 0 and "left" or "right")
                end
            end
        end
    end
    self.body:setLinearVelocity(vx, vy)
    self:updateAnimation(dt, walking)
end


function Beetle:updateAnimation(dt, walking)
    -- Also what a copy on a joined computer runs(see Enemy:remoteUpdate)
    self.flashTime = math.max(0, (self.flashTime or 0) - dt)
    if walking or self.flipTime > 0 then
        self.walkTime = self.walkTime + dt
    end
end


function Beetle:netState()
    local state = Enemy.netState(self)
    state.flipped = self.flipTime > 0
    return state
end


function Beetle:applyNetState(state)
    Enemy.applyNetState(self, state)
    self.flipTime = state.flipped == true and BEETLE_FLIP_TIME or 0
end


function Beetle:damage(damage, power, kind, source)
    if self.dying ~= nil then
        return
    end
    self.flashTime = HIT_FLASH_TIME
    self.lastHitTime = spells.time
    self.flipTime = BEETLE_FLIP_TIME
    self.contactDamage = 0
    Entity.damage(self, damage, power, kind, source)
end


function Beetle:die()
    self.dying = 0
    self.contactDamage = 0
    self.flipTime = BEETLE_FLIP_TIME        -- On its back while it fades
end


function Beetle:updateDying(dt)
    if self.body:isActive() then
        self.body:setActive(false)
    end
    self.dying = self.dying + dt
    if self.dying >= DEATH_FADE_TIME then
        self:destroy()
    end
end


function Beetle:draw()
    local x, y = self.body:getWorldCenter()
    if sheet == nil then
        sheet, quad = creatureSheet("beetle", SHEET_CELL[1], SHEET_CELL[2])
    end
    local flipped = self.flipTime > 0
    local column = math.floor(self.walkTime / (flipped and KICK_TIME or STEP_TIME)) % 2 + (flipped and 3 or 1)
    local alpha = self.dying ~= nil and math.max(0, 1 - self.dying / DEATH_FADE_TIME) or 1
    local side = self.direction == "left" and -1 or 1
    local q = quad(column, self.row)
    local ox, oy = SHEET_CELL[1] * ART_UNIT / 2, SHEET_CELL[2] * ART_UNIT
    local bottom = math.floor(y + self.radius + 0.5)
    love.graphics.push("all")
    love.graphics.setColor(1, 1, 1, alpha)
    love.graphics.draw(sheet, q, math.floor(x + 0.5), bottom, 0, ART_SCREEN * side, ART_SCREEN, ox, oy)
    if (self.flashTime or 0) > 0 then
        love.graphics.setBlendMode("add")
        love.graphics.setColor(0.55, 0.12, 0.1, alpha)
        love.graphics.draw(sheet, q, math.floor(x + 0.5), bottom, 0, ART_SCREEN * side, ART_SCREEN, ox, oy)
    end
    love.graphics.pop()
end


function Beetle:load(data)
    self.hpBar = data.hpBar or self.hpBar
    self.row = data.row or self.row
    self.statsDirty = true
    self.lastHitTime = nil
end

return Beetle
