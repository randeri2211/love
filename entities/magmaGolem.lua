local Boss = require "entities.boss"
local Entity = require "entities.entity"
local Players = require "entities.players"
local Movement = require "components.movement"
local Spell = require "magic.spell"
local SpellLook = require "magic.spellLook"
local Statuses = require "magic.statuses"
local Elements = require "magic.elements"
local Sound = require "world_utils.sound"
local Structures = require "world_utils.structures"

-- The Magma Golem, the second boss(see docs/game-design: Bosses): summoned with a Molten Heart in its lair far under the
-- ground(see structures/golemLair). It holds the Fire rune. Slow, it walks at the player, every attack has a tell and its
-- own answer:
--   slam: it raises its fists with a cast circle between them, and lands a burning wave running along the floor both ways,
--     twice under half its health. Jump over it
--   throw: a circle over its head, then three molten rocks in arcs around the player that burst into flame
--   eruption: every magma pool in the lair glows, then throws up fire that rains down around it
--   breath: at a player close to it, it breathes in, then pours fire over the side it faces. Get behind it: its core is
--     open as long as it breathes
--   cave-in: it pounds the floor and rocks come down from the roof where the players are, one after the other. Keep moving
-- Its crust lets only GOLEM_CRUST of a hit through. After a slam, an eruption or a cave-in it cracks open for GOLEM_CRACK_TIME, and
-- Frost on it holds it open for longer. Beaten, every player in the fight gets a Magmatic Core
local MagmaGolem = Boss:new()
registerEntity("MagmaGolem", MagmaGolem)
MagmaGolem.entityName = "MagmaGolem"
MagmaGolem.displayName = "Magma Golem"
MagmaGolem.tellSound = "golemTell"
MagmaGolem.loot = {}
MagmaGolem.lootChoice = {"MagmaticCore", "ObsidianRod", "LargeObsidianRod", "EmberMote"}     -- See Boss:dropLoot
MagmaGolem.guides = {"Fire", "Area", "Gravity", "Repel"}     -- See Boss:giveGuides
MagmaGolem.xpReward = GOLEM_XP
MagmaGolem.resistances = GOLEM_RESIST
MagmaGolem.contactElement = "Fire"
MagmaGolem.arena, MagmaGolem.leash = GOLEM_ARENA, GOLEM_LEASH
MagmaGolem.ringTime, MagmaGolem.runeTime = 0.35, 0.1      -- Quick circles, its spells have many runes
MagmaGolem.lowRest = GOLEM_LOW_REST
MagmaGolem.pushed = BOSS_PUSHED.golem
MagmaGolem.leaveText = "The Magma Golem sinks back into the rock"

-- Frames from creatures/magmaGolem.png(tools/partart/creatureArt.py makes it), facing right
local SHEET_CELL = {64, 64}         -- Cell size at the 16 pixel layout, the feet at the bottom middle
local FRAMES = {idle = 1, walkA = 2, walkB = 3, raise = 4, slam = 5, throw = 6, erupt = 7, cracked = 8,
    inhale = 7, breath = 8, pound = 4}
local sheet, quad = nil, nil

local BODY_W, BODY_H = TILE_SIZE * 2.2, TILE_SIZE * 2.7
local WALK_FRAME_TIME = 0.35
local RAISE_TIME = 0.9              -- Fists up at least this long before the slam
local SLAM_TIME = 0.3               -- Fists on the ground before the crust cracks
local ERUPT_TIME = 0.6              -- Seconds the pools throw fire
local ERUPT_VOLLEY = 0.15           -- Between two volleys of it
local ROCK_SPREAD = 3 * TILE_SIZE   -- How far beside the player the outer two rocks are aimed
local REST_TIME = {0.9, 1.6}        -- Seconds between attacks
local AGAIN_TIME = 0.6              -- Its fists up for a second slam
local BREATH_TIME = 1.7             -- Seconds it breathes fire
local BREATH_GROW = 0.35            -- Until the fire reaches all the way
local BREATH_HALF = 1.5 * TILE_SIZE     -- Half its height at the far end(see SpellLook.breath)
local BREATH_DROP = 0.75 * TILE_SIZE    -- How much lower its fire is at the far end, on the floor
local MOUTH = {1.05, 1.75}          -- Tiles in front of its middle and over the floor, with its head down
local POUND_TIME = 0.9              -- Fists up before the first rock breaks loose
local ROCK_BEAT = 0.42              -- Between two rocks
local ROCK_DROP = 10 * TILE_SIZE    -- How high over the floor they come from
local BURN = Elements.valuesFor({Fire = 1})     -- Its breath sets on fire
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
    golem.wave.hits, golem.rock.hits, golem.fountain.hits = GOLEM_WAVE_DAMAGE, GOLEM_THROW_DAMAGE, GOLEM_VENT_DAMAGE
    golem.wave.castSound, golem.rock.castSound, golem.fountain.castSound = "golemFire", "golemFire", "golemFire"
    golem.wave.lookKind, golem.rock.lookKind, golem.fountain.lookKind = "wave", "rock", "rock"        -- See SpellLook.projectile
    golem.falling = {}      -- Rocks on their way down: x, and left the seconds until they land
    golem:setup(BODY_W, BODY_H, 6)
    return golem
end


function MagmaGolem:isCracked()
    -- Open to full damage: after its heavy attacks, and while it breathes fire
    return self.state == "cracked" or self.state == "breath"
end


function MagmaGolem:mouth()
    -- Love position its fire comes out of
    local x = self.body:getWorldCenter()
    return x + self.side * MOUTH[1] * TILE_SIZE, self:floorY() - MOUTH[2] * TILE_SIZE
end


function MagmaGolem:breathReach()
    -- How far its fire goes now, 0 to 1 of GOLEM_BREATH_RANGE
    return math.max(0, math.min(1, (BREATH_TIME - self.clock) / BREATH_GROW))
end


function MagmaGolem:breatheOn()
    -- Everyone in the fire, again each time their moment of safety is over(see Player:meleeHit)
    local mx, my = self:mouth()
    for i, player in ipairs(Players.alive()) do
        local px, py = player.body:getWorldCenter()
        local along = (px - mx) * self.side
        local part = along / GOLEM_BREATH_RANGE
        -- A little smaller than it looks, it widens on the way(see BREATH in magic/spellLook)
        if along > -TILE_SIZE / 2 and part < self:breathReach() * 0.95 then
            local half = BREATH_HALF * SpellLook.breathWidth(math.max(0, part)) * 0.85
            if math.abs(py - my - BREATH_DROP * part) < half + player.height / 2 and player:meleeHit(self, GOLEM_BREATH_DAMAGE, CONTACT_KNOCKBACK * 0.6) then
                Statuses.apply(player, BURN)
            end
        end
    end
end


function MagmaGolem:dropRocks()
    -- One over every player in its hall
    for i, player in ipairs(Players.alive()) do
        local px = player.body:getWorldCenter()
        if self:inArena(px) then
            table.insert(self.falling, {x = px, left = GOLEM_ROCK_TIME})
        end
    end
    Sound.at("slam", self.body:getWorldCenter(), self:floorY(), {pitch = 1.3, reach = 1.5})
end


function MagmaGolem:updateRocks(dt, hits)
    -- hits is false on a joined computer, there they only fall
    for i = #self.falling, 1, -1 do
        local rock = self.falling[i]
        rock.left = rock.left - dt
        if rock.left <= 0 then
            table.remove(self.falling, i)
            if hits then
                local floor = self:floorY()
                SpellLook.impact(MAGMA.elements, MAGMA.color, rock.x, floor - 10, GOLEM_ROCK_SIZE * 1.3)
                for j, player in ipairs(Players.alive()) do
                    local px, py = player.body:getWorldCenter()
                    if math.abs(px - rock.x) < GOLEM_ROCK_SIZE + player.width / 2 and py + player.height / 2 > floor - TILE_SIZE * 4.5 then
                        player:meleeHit(self, GOLEM_ROCK_DAMAGE, CONTACT_KNOCKBACK)
                    end
                end
            end
        end
    end
end


function MagmaGolem:stopAttacks()
    self.falling = {}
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
    state.falling = {}
    for i, rock in ipairs(self.falling) do
        state.falling[i] = {rock.x, rock.left}
    end
    return state
end


function MagmaGolem:applyNetState(state)
    Boss.applyNetState(self, state)
    if type(state.lair) == "string" and state.lair ~= self.lairId then
        self.lairId, self.vents = state.lair, nil
    end
    if type(state.falling) == "table" then
        self.falling = {}
        for i, rock in ipairs(state.falling) do
            if type(rock) == "table" and tonumber(rock[1]) and tonumber(rock[2]) then
                table.insert(self.falling, {x = tonumber(rock[1]), left = tonumber(rock[2])})
            end
        end
    end
end


function MagmaGolem:remoteUpdate(dt)
    Boss.remoteUpdate(self, dt)
    self:updateRocks(dt, false)
end


function MagmaGolem:isLow()
    return self.hpBar.currentHP < self.hpBar.maxHP / 2
end


function MagmaGolem:nextAttack(foe)
    local x = self.body:getWorldCenter()
    local px = foe.body:getWorldCenter()
    local options = {"throw", "pound"}
    if math.abs(px - x) < GOLEM_BREATH_RANGE then
        table.insert(options, "breath")
    end
    if math.abs(px - x) < GOLEM_SLAM_RANGE then
        table.insert(options, "slam")
    end
    if #self:findVents() > 0 then
        table.insert(options, "erupt")
    end
    local attack = self:pickAttack(options)
    if attack == "slam" then
        self.slams = self:isLow() and 2 or 1
        self:startCast(self.wave, "raise", RAISE_TIME)
    elseif attack == "breath" then
        self.side = px > x and 1 or -1      -- It doesnt turn until it is out of breath
        self.state, self.clock = "inhale", GOLEM_BREATH_TELL
        Sound.at(self.tellSound, x, self:floorY(), {reach = 1.5, pitch = 0.85})
    elseif attack == "pound" then
        self.state, self.clock = "pound", POUND_TIME
        Sound.at(self.tellSound, x, self:floorY(), {reach = 1.5})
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
    local before = #spells.spells
    what:shoot(self, x, y, dx, dy)
    self.castBuilt = nil
    for i = before + 1, #spells.spells do
        spells.spells[i].instance.damage = what.hits
    end
end


function MagmaGolem:fireWave()
    local x = self.body:getWorldCenter()
    local y = self:floorY() - self.wave:getParams().radius - 3
    for i, side in ipairs({-1, 1}) do
        self:fire(self.wave, x + side * BODY_W * 0.6, y, side, 0)
        SpellLook.impact(MAGMA.elements, MAGMA.color, x + side * BODY_W * 0.5, self:floorY() - 8, TILE_SIZE * 1.6)     -- Shows on every computer
    end
end


function MagmaGolem:throwRocks(foe)
    local x, y = self:castOrigin()
    local px, py = foe.body:getWorldCenter()
    local params = self.rock:getParams()
    for i = -1, 1 do
        local dx, dy = Boss.arc(px + i * ROCK_SPREAD - x, py - y, params.speed, GRAVITY * params.gravityScale)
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
    self.state, self.clock = "rest", self:restTime(REST_TIME[1] + love.math.random() * (REST_TIME[2] - REST_TIME[1]))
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
    self:updateRocks(dt, true)
    -- Climbing over it while it breathes doesnt hurt, behind it is where to be
    self.contactDamage = (self.state == "inhale" or self.state == "breath") and 0 or GOLEM_TOUCH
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
        self.slams = (self.slams or 1) - 1
    elseif state == "slam" and self.clock <= 0 then
        if self.slams > 0 then
            self.state, self.clock = "raise", AGAIN_TIME
        else
            self:crack()
        end
    elseif state == "inhale" and self.clock <= 0 then
        self.state, self.clock = "breath", BREATH_TIME
        Sound.at("golemBreath", x, self:floorY(), {reach = 1.5})
    elseif state == "breath" then
        self:breatheOn()
        if self.clock <= 0 then
            self:rest()
        end
    elseif state == "pound" and self.clock <= 0 then
        self.state, self.beats = "quake", GOLEM_ROCKS[self:isLow() and 2 or 1]
        self.clock = 0
    elseif state == "quake" then
        if self.clock <= 0 and self.beats > 0 then
            self:dropRocks()
            self.beats, self.clock = self.beats - 1, ROCK_BEAT
        elseif self.beats == 0 and #self.falling == 0 then
            self:crack()
        end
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
    -- Heavy: a knockback slides it back a little(see Boss:push), it never leaves the floor
    self.body:setLinearVelocity(walk + self:shove(dt), math.max(vy, 0))
end


function MagmaGolem:damage(damage, power, kind, source)
    -- Its crust takes most of a hit while it is whole
    Boss.damage(self, damage * (self:isCracked() and 1 or GOLEM_CRUST), power, kind, source)
end


function MagmaGolem:frame()
    local state = self.state
    if self.dying ~= nil or state == "cracked" then
        return FRAMES.cracked
    elseif state == "quake" then
        return self.clock > ROCK_BEAT / 2 and FRAMES.slam or FRAMES.raise       -- A fist down for every rock
    elseif state == "erupt" or state == "erupting" then
        return FRAMES.erupt
    elseif FRAMES[state] ~= nil then
        return FRAMES[state]        -- raise, slam, throw, inhale, breath and pound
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
    for i, rock in ipairs(self.falling) do
        -- The floor glows where it lands, and it falls faster and faster
        local down = 1 - math.max(0, math.min(1, rock.left / GOLEM_ROCK_TIME))
        local floor = self:floorY()
        SpellLook.column(MAGMA, rock.x, floor, GOLEM_ROCK_SIZE * 2, TILE_SIZE * 1.3, 0.35 + 0.35 * down, 0.8)
        SpellLook.rock(MAGMA, rock.x, floor - ROCK_DROP * (1 - down * down), 0, 1, GOLEM_ROCK_SIZE * 0.6, math.min(1, down * 5))
    end
    if self.state == "inhale" then
        -- Fire gathers in its mouth
        local x, y = self.body:getWorldCenter()
        local full = 1 - math.max(0, math.min(1, self.clock / GOLEM_BREATH_TELL))
        SpellLook.burst(MAGMA, x + self.side * TILE_SIZE, self:floorY() - TILE_SIZE * 2.3, 6 + 12 * full, 1)
        SpellLook.breath(MAGMA, x + self.side * TILE_SIZE, self:floorY() - MOUTH[2] * TILE_SIZE, self.side, GOLEM_BREATH_RANGE, BREATH_HALF, BREATH_DROP, full, 0.16)
    elseif self.state == "breath" then
        local x, y = self:mouth()
        SpellLook.breath(MAGMA, x, y, self.side, GOLEM_BREATH_RANGE, BREATH_HALF, BREATH_DROP, self:breathReach(), math.min(1, self.clock / 0.2))
    elseif self.state == "erupt" or self.state == "erupting" then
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
    if self.dying ~= nil then
        return
    end
    if self.state == "breath" then
        local mx, my = self:mouth()
        for i, part in ipairs({0.35, 0.8}) do
            add(mx + self.side * GOLEM_BREATH_RANGE * part * self:breathReach(), my, GOLEM_LIGHT, 0.9)
        end
    end
    for i, rock in ipairs(self.falling) do
        add(rock.x, self:floorY() - TILE_SIZE, GOLEM_LIGHT, 0.6)
    end
end

return MagmaGolem
