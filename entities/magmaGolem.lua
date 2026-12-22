local Boss = require "entities.boss"
local Entity = require "entities.entity"
local Players = require "entities.players"
local Movement = require "components.movement"
local Spell = require "magic.spell"
local SpellLook = require "magic.spellLook"
local Statuses = require "magic.statuses"
local Structures = require "world_utils.structures"

-- The Magma Golem, the second boss(see docs/game-design: Bosses): summoned with a Molten Heart in its lair far under the
-- ground(see structures/golemLair). It holds the Fire rune. Slow, it walks at the player and uses three attacks, each
-- with a tell:
--   slam: it raises its fists with a cast circle between them, and lands a burning wave running along the floor both ways
--   throw: a circle over its head, then three molten rocks in arcs around the player that burst into flame
--   eruption: every magma pool in the lair glows, then throws up fire that rains down around it
-- Its crust lets only GOLEM_CRUST of a hit through. After a slam or an eruption it cracks open for GOLEM_CRACK_TIME, and
-- Frost on it holds it open for longer. Beaten, every player in the fight gets a Magmatic Core
local MagmaGolem = Boss:new()
registerEntity("MagmaGolem", MagmaGolem)
MagmaGolem.entityName = "MagmaGolem"
MagmaGolem.displayName = "Magma Golem"
MagmaGolem.loot = {}
MagmaGolem.lootChoice = {"MagmaticCore"}    -- One for every player in the fight(see dropLoot)
MagmaGolem.xpReward = GOLEM_XP
MagmaGolem.resistances = GOLEM_RESIST
MagmaGolem.contactElement = "Fire"
MagmaGolem.arena, MagmaGolem.leash = GOLEM_ARENA, GOLEM_LEASH
MagmaGolem.ringTime, MagmaGolem.runeTime = 0.35, 0.1      -- Quick circles, its spells have many runes
MagmaGolem.leaveText = "The Magma Golem sinks back into the rock"

-- Frames from creatures/magmaGolem.png(tools/partart/golemArt.py makes it), facing right
local SHEET_CELL = {64, 64}         -- Cell size at the 16 pixel layout, the feet at the bottom middle
local FRAMES = {idle = 1, walkA = 2, walkB = 3, raise = 4, slam = 5, throw = 6, erupt = 7, cracked = 8}
local sheet, quad = nil, nil

local BODY_W, BODY_H = TILE_SIZE * 2.2, TILE_SIZE * 2.7
local WALK_FRAME_TIME = 0.35
local RAISE_TIME = 0.9              -- Fists up at least this long before the slam
local SLAM_TIME = 0.3               -- Fists on the ground before the crust cracks
local ERUPT_TIME = 0.6              -- Seconds the pools throw fire
local ERUPT_VOLLEY = 0.15           -- Between two volleys of it
local ROCK_SPREAD = 3 * TILE_SIZE   -- How far beside the player the outer two rocks are aimed
local REST_TIME = {0.9, 1.6}        -- Seconds between attacks
local THROW_GROW = 0.8              -- Seconds the rock over its head grows before it is thrown
local MAGMA = {elements = {"Fire"}, color = {1, 0.45, 0.1}, lookSeed = 3}       -- What its fire looks like(see SpellLook)


local function spell(form, runes)
    local slots = {}
    for i = 1, SPELL_SLOTS do
        slots[i] = runes[i] or false
    end
    return Spell:new(form, slots)
end


function MagmaGolem:new(x, y)
    local golem = Entity:new(x, y, GOLEM_HP)
    setmetatable(golem, self)
    self.__index = self
    if x == nil or y == nil then
        return golem
    end

    golem.name = "MagmaGolem"
    golem.movement = Movement(GOLEM_SPEED, BASE_JUMP_HEIGHT)
    golem.contactDamage = GOLEM_TOUCH
    golem.wave = spell("Bullet", {"Size", "Size", "Fire", "Damage"})
    golem.rock = spell("Bullet", {"Fire", "Gravity", "Speed", {"OnHit", spell("Area", {"Fire", "Weaken"})}})
    golem.fountain = spell("Bullet", {"Fire", "Gravity"})
    golem.wave.lookKind, golem.rock.lookKind, golem.fountain.lookKind = "wave", "rock", "rock"        -- See SpellLook.projectile
    golem:setup(BODY_W, BODY_H, 6)
    return golem
end


function MagmaGolem:isCracked()
    return self.state == "cracked"
end


function MagmaGolem:castOrigin(dx, dy)
    -- Over its head, where it holds the rocks it throws
    local x, y = self.body:getWorldCenter()
    return x + self.side * TILE_SIZE * 0.6, y - BODY_H * 0.62
end


function MagmaGolem:castCirclePosition()
    -- Over its head for a throw or a slam, at its chest while the magma rises
    local x, y = self.body:getWorldCenter()
    if self.state == "erupt" then
        return x + self.side * TILE_SIZE * 0.3, y - BODY_H * 0.1
    end
    return x + self.side * TILE_SIZE * 0.4, y - BODY_H * 0.75
end


function MagmaGolem:findVents()
    -- The magma tiles of its lair, as the love x of their middle and the y of their top
    if self.vents == nil then
        self.vents = {}
        local found = self.lairId ~= nil and Structures.byId(self.lairId) or nil
        for i, cell in ipairs(found and Structures.cellsOf(found, "M") or {}) do
            table.insert(self.vents, {(cell.tx + 0.5) * TILE_SIZE, cell.ty * TILE_SIZE})
        end
    end
    return self.vents
end


function MagmaGolem:netState()
    local state = Boss.netState(self)
    state.lair = self.lairId        -- A copy lights up its lair's magma too
    return state
end


function MagmaGolem:applyNetState(state)
    Boss.applyNetState(self, state)
    if type(state.lair) == "string" and state.lair ~= self.lairId then
        self.lairId, self.vents = state.lair, nil
    end
end


function MagmaGolem:nextAttack(foe)
    local x = self.body:getWorldCenter()
    local px = foe.body:getWorldCenter()
    local options = {"throw"}
    if math.abs(px - x) < GOLEM_SLAM_RANGE then
        table.insert(options, "slam")
    end
    if #self:findVents() > 0 then
        table.insert(options, "erupt")
    end
    local attack = self:pickAttack(options)
    if attack == "slam" then
        self:startCast(self.wave, "raise", RAISE_TIME)
    elseif attack == "throw" then
        self:startCast(self.rock, "throw")
    else
        self:startCast(self.fountain, "erupt", GOLEM_ERUPT_TELL)
    end
end


function MagmaGolem:fire(what, x, y, dx, dy)
    -- One bullet of an attack, however many it takes
    what.cooldownEnd = nil
    self.castBuilt = true
    what:shoot(self, x, y, dx, dy)
    self.castBuilt = nil
end


function MagmaGolem:fireWave()
    local x = self.body:getWorldCenter()
    local y = self:floorY() - self.wave:getParams().radius - 3
    for i, side in ipairs({-1, 1}) do
        self:fire(self.wave, x + side * BODY_W * 0.6, y, side, 0)
        SpellLook.impact(MAGMA.elements, MAGMA.color, x + side * BODY_W * 0.5, self:floorY() - 8, TILE_SIZE * 1.6)     -- Shows on every computer
    end
end


function MagmaGolem.arc(dx, dy, speed, gravity)
    -- The direction to throw at speed so it comes down dx, dy away(y down), the flatter of the two ways
    -- At 45 degrees when that is out of reach
    local across, up = math.abs(dx), -dy
    local side = dx < 0 and -1 or 1
    local under = speed ^ 4 - gravity * (gravity * across ^ 2 + 2 * up * speed ^ 2)
    local angle = math.pi / 4
    if under >= 0 and across > 1 then
        angle = math.atan((speed ^ 2 - math.sqrt(under)) / (gravity * across))
    end
    return side * math.cos(angle), -math.sin(angle)
end


function MagmaGolem:throwRocks(foe)
    local x, y = self:castOrigin()
    local px, py = foe.body:getWorldCenter()
    local params = self.rock:getParams()
    for i = -1, 1 do
        local dx, dy = MagmaGolem.arc(px + i * ROCK_SPREAD - x, py - y, params.speed, GRAVITY * params.gravityScale)
        self:fire(self.rock, x, y, dx, dy)
    end
end


function MagmaGolem:fireVents()
    -- A bullet of fire from one tile of every pool(pools are three wide), up and a little to a side
    local vents = self:findVents()
    for i = 1, #vents, 3 do
        local vent = vents[math.min(#vents, i + love.math.random(0, 2))]
        local tilt = (love.math.random() * 2 - 1) * math.rad(28)
        self:fire(self.fountain, vent[1], vent[2] - TILE_SIZE * 0.4, math.sin(tilt), -math.cos(tilt))
    end
end


function MagmaGolem:rest()
    self.state, self.clock = "rest", REST_TIME[1] + love.math.random() * (REST_TIME[2] - REST_TIME[1])
end


function MagmaGolem:crack()
    -- Its crust splits, open to full damage
    self.state, self.clock = "cracked", GOLEM_CRACK_TIME
    self.held = 0
end


function MagmaGolem:update(dt)
    if self.dying ~= nil then
        self:updateDying(dt)
        return
    end
    local foe = self:foe()     -- The player it is after(see Enemy:foe)
    if self:fightOver(foe) then
        return
    end
    self:keepLoaded()
    Entity.update(self, dt)
    if self.dying ~= nil then
        return      -- A burn or poison finished it
    end
    groundRay(self)
    self.flashTime = math.max(0, (self.flashTime or 0) - dt)
    self.clock = self.clock - dt
    if self.casting ~= nil then
        self.casting.clock = self.casting.clock + dt
    end
    local x = self.body:getWorldCenter()
    local px = foe.body:getWorldCenter()
    local _, vy = self.body:getLinearVelocity()
    local toPlayer = px > x and 1 or -1
    local walk = 0
    local state = self.state

    if state == "rest" then
        self.side = toPlayer
        if math.abs(px - x) > GOLEM_NEAR and self:inArena(x + toPlayer * (BODY_W / 2 + 6)) then
            walk = toPlayer * self.movement.maxSpeed
        end
        if self.clock <= 0 and self.grounded then
            walk = 0
            self:nextAttack(foe)
        end
    elseif state == "raise" and self.clock <= 0 then
        self.casting = nil
        self:fireWave()
        self.state, self.clock = "slam", SLAM_TIME
    elseif state == "slam" and self.clock <= 0 then
        self:crack()
    elseif state == "throw" and self.clock <= 0 then
        self.casting = nil
        self:throwRocks(foe)
        self:rest()
    elseif state == "erupt" and self.clock <= 0 then
        self.casting = nil
        self.state, self.clock, self.volley = "erupting", ERUPT_TIME, 0
    elseif state == "erupting" then
        self.volley = self.volley - dt
        if self.volley <= 0 then
            self.volley = self.volley + ERUPT_VOLLEY
            self:fireVents()
        end
        if self.clock <= 0 then
            self:crack()
        end
    elseif state == "cracked" then
        -- Frost holds it open, up to GOLEM_FROST_HOLD seconds more
        if Statuses.has(self, "frost") and self.held < GOLEM_FROST_HOLD then
            self.held = self.held + dt
            self.clock = self.clock + dt
        end
        if self.clock <= 0 then
            self:rest()
        end
    end
    self.walking = walk ~= 0
    if self.walking then
        self.walkClock = self.walkClock + dt
    end
    -- Heavy: knockback barely moves it
    self.body:setLinearVelocity(walk + (self.movement.pushX or 0) * 0.15, math.max(vy, 0))
end


function MagmaGolem:damage(damage, power, kind, source)
    -- Its crust takes most of a hit while it is whole
    Boss.damage(self, damage * (self:isCracked() and 1 or GOLEM_CRUST), power, kind, source)
end


function MagmaGolem:dropLoot()
    -- A Magmatic Core straight into the bag of every player in the fight(fallen ones too), so nobody has to race for it
    -- On the ground at their feet when their bag is full, or where it fell when nobody is near
    local x, y = self.body:getWorldCenter()
    local given = false
    for i, player in ipairs(Players.all) do
        local px, py = player.body:getWorldCenter()
        if distance(px, py, self.altarX or x, self.altarY or y) <= self.leash * TILE_SIZE then
            given = true
            if not map.drops:collect({item = "MagmaticCore", count = 1}, player) then
                map.drops:spawn("MagmaticCore", 1, px, py)
            end
        end
    end
    if not given then
        map.drops:spawn("MagmaticCore", 1, x, y)
    end
end


function MagmaGolem:frame()
    local state = self.state
    if self.dying ~= nil or state == "cracked" then
        return FRAMES.cracked
    elseif state == "erupt" or state == "erupting" then
        return FRAMES.erupt
    elseif FRAMES[state] ~= nil then
        return FRAMES[state]        -- raise, slam and throw
    elseif self.walking then
        return (math.floor(self.walkClock / WALK_FRAME_TIME) % 2 == 0) and FRAMES.walkA or FRAMES.walkB
    end
    return FRAMES.idle
end


function MagmaGolem:draw()
    local x = self.body:getWorldCenter()
    if sheet == nil then
        sheet, quad = creatureSheet("magmaGolem", SHEET_CELL[1], SHEET_CELL[2])
    end
    local w, h = SHEET_CELL[1] * ART_UNIT, SHEET_CELL[2] * ART_UNIT
    local bottom = math.floor(self:floorY() + 0.5)
    local alpha = self.dying ~= nil and math.max(0, 1 - self.dying / self.deathTime) or 1
    local q = quad(self:frame(), 1)
    love.graphics.push("all")
    if self:isCracked() and self.dying == nil then
        SpellLook.column(MAGMA, x, bottom, BODY_W * 1.25, BODY_H * 1.35, 0.8, 0.9)      -- Burning out of its cracks
    end
    love.graphics.setColor(1, 1, 1, alpha)
    love.graphics.draw(sheet, q, math.floor(x + 0.5), bottom, 0, ART_SCREEN * self.side, ART_SCREEN, w / 2, h)
    if (self.flashTime or 0) > 0 then
        -- Bright when it is open, a dull spark off the crust
        love.graphics.setBlendMode("add")
        if self:isCracked() then
            love.graphics.setColor(0.6, 0.3, 0.1, alpha)
        else
            love.graphics.setColor(0.14, 0.14, 0.18, alpha)
        end
        love.graphics.draw(sheet, q, math.floor(x + 0.5), bottom, 0, ART_SCREEN * self.side, ART_SCREEN, w / 2, h)
    end
    love.graphics.pop()
end


function MagmaGolem:drawTells()
    -- After the light(see Enemies:drawCasting): the magma about to throw fire, higher the closer it is, and the rock
    -- growing over its head
    if self.dying ~= nil then
        return
    end
    if self.state == "erupt" or self.state == "erupting" then
        local erupting = self.state == "erupting"
        local rising = erupting and 1 or 1 - math.max(0, math.min(1, self.clock / GOLEM_ERUPT_TELL))
        local vents = self:findVents()
        for i = 1, #vents, 3 do         -- A pool is three wide
            local left, right = vents[i], vents[math.min(#vents, i + 2)]
            SpellLook.column(MAGMA, (left[1] + right[1]) / 2, left[2] + 4, right[1] - left[1] + TILE_SIZE,
                TILE_SIZE * (erupting and 3.2 or 2), rising)
        end
    elseif self.state == "throw" then
        local grown = 1 - math.max(0, math.min(1, self.clock / THROW_GROW))
        local x, y = self:castOrigin()
        if grown > 0.1 then
            SpellLook.rock(MAGMA, x, y, self.side * 0.3, -0.95, self.rock:getParams().radius * 1.5 * grown)
        end
    end
end


function MagmaGolem:light(add)
    -- The fire inside it, brighter while it is open
    local x, y = self.body:getWorldCenter()
    add(x, y, GOLEM_LIGHT, self:isCracked() and 1 or 0.7)
end

return MagmaGolem
