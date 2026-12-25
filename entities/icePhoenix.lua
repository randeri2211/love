local Boss = require "entities.boss"
local Entity = require "entities.entity"
local Players = require "entities.players"
local Movement = require "components.movement"
local Popups = require "world_utils.popups"
local Spell = require "magic.spell"
local SpellLook = require "magic.spellLook"

-- The Ice Phoenix(see docs/game-design: Bosses): called with a Frozen Egg at the top of its fortress in the tundra(see
-- structures/phoenixFortress), whose glyph wall teaches Frost once it is beaten. It flies, blocks dont stop it, and uses
-- three attacks:
--   dive: a line shows its swoop, down through its player and up again on the other side
--   shards: a cast circle, then a fan of ice shards, and a second one through the gaps of the first
--   icicles: ice grows on the ceiling over every player and beside them, then falls, two times over
-- Out of health it falls as an egg. Broken in PHOENIX_EGG_TIME seconds that is the end of it, or else it hatches with
-- part of its health, less every time
local IcePhoenix = Boss:new()
registerEntity("IcePhoenix", IcePhoenix)
IcePhoenix.entityName = "IcePhoenix"
IcePhoenix.displayName = "Ice Phoenix"
IcePhoenix.tellSound = "phoenixTell"
IcePhoenix.xpReward = PHOENIX_XP
IcePhoenix.lootChoice = {"FrozenCore", "PhoenixFeatherRod", "LargePhoenixFeatherRod", "RimeMote"}     -- See Boss:dropLoot
IcePhoenix.guides = {"Frost", "Decelerate", "Split", "Self", "OnExpire"}     -- See Boss:giveGuides
IcePhoenix.resistances = PHOENIX_RESIST
IcePhoenix.contactElement = "Frost"
IcePhoenix.arena, IcePhoenix.leash = PHOENIX_ARENA, PHOENIX_LEASH
IcePhoenix.ringTime, IcePhoenix.runeTime = 0.35, 0.15
IcePhoenix.pushed, IcePhoenix.flies = BOSS_PUSHED.phoenix, true
IcePhoenix.leaveText = "The Ice Phoenix flies off into the snow"

-- Frames from creatures/icePhoenix.png(tools/partart/creatureArt.py makes it), facing right
local SHEET_CELL = {64, 64}
local FRAMES = {flyA = 1, flyB = 2, flyC = 3, dive = 4, cast = 5, egg = 6, eggCracked = 7}
local FLAP = {"flyA", "flyB", "flyC", "flyB"}
local DIVE_LEAN = 0.55              -- How far down the dive frame already points
local EGG_FOOT = 58 * ART_UNIT / 2 * ART_SCREEN     -- From the middle of its frame down to the foot of the egg
local sheet, quad = nil, nil

local BODY_W, BODY_H = TILE_SIZE * 2, TILE_SIZE * 2
local REST_TIME = {0.8, 1.4}
local AIM_TIME = 0.75               -- Its line shows before a dive
local DIVE_TIME = 1.1
local SHARD_FAN = math.rad(13)
local SHARD_WAIT = 0.4              -- Between the two fans
local ICICLE_TELL = 0.9
local ICICLE_WAVES = 2
local ICICLE_GAP = 2.2 * TILE_SIZE  -- Never closer than this, so there is room to stand between two however many players
local CEILING = 24                  -- Most tiles over a player the ceiling is looked for, its hall's spire is 21 high
local HATCH_SHARDS = 10             -- Flying out of the egg when it hatches
local ICE = {elements = {"Frost"}, color = {0.6, 0.85, 1}, lookSeed = 2}    -- What its ice looks like(see SpellLook)
local GUST = {elements = {"Frost"}, color = {0.6, 0.85, 1}, lookSeed = 5, look = {3, 0, 0, 0, 0, 0, 1}}     -- Around it in a dive


function IcePhoenix:new(x, y)
    local phoenix = Entity:new(x, y, PHOENIX_HP)
    setmetatable(phoenix, self)
    self.__index = self
    if x == nil or y == nil then
        return phoenix
    end

    phoenix.name = "IcePhoenix"
    phoenix.movement = Movement(PHOENIX_SPEED, 0)
    phoenix.contactDamage = PHOENIX_TOUCH
    phoenix.shard = Spell:new("Bullet", {"Frost", "Speed", "Damage", false, false, false})
    phoenix.shard.castSound = "phoenixFire"
    phoenix:setup(BODY_W, BODY_H, 2)
    phoenix.body:setGravityScale(0)
    phoenix.fixture:setMask(BLOCKS_CATEGORY, ITEM_CATEGORY)     -- Its hall holds it by the arena(see clampSpot)
    phoenix.marks = {}          -- Icicles growing on the ceiling {x, y}
    phoenix.path = nil          -- Its dive: {x1, y1, x2, low}, the start, the end and how low it goes
    phoenix.rebirths = 0
    return phoenix
end


function IcePhoenix:netState()
    local state = Boss.netState(self)
    state.marks = {}
    for i, mark in ipairs(self.marks) do
        state.marks[i] = {math.floor(mark.x), math.floor(mark.y)}
    end
    state.path = self.path
    return state
end


function IcePhoenix:applyNetState(state)
    Boss.applyNetState(self, state)
    self.marks = {}
    for i, entry in ipairs(type(state.marks) == "table" and state.marks or {}) do
        local x, y = type(entry) == "table" and tonumber(entry[1]), type(entry) == "table" and tonumber(entry[2])
        if x and y and i <= 40 then
            table.insert(self.marks, {x = x, y = y})
        end
    end
    self.path = nil
    if type(state.path) == "table" then
        local path = {}
        for i = 1, 4 do
            path[i] = tonumber(state.path[i])
        end
        self.path = path[1] and path[2] and path[3] and path[4] and path or nil
    end
end


function IcePhoenix:remoteUpdate(dt)
    Boss.remoteUpdate(self, dt)
    self.body:setGravityScale(0)
end


function IcePhoenix:castCirclePosition()
    local x, y = self.body:getWorldCenter()
    return x + self.side * TILE_SIZE * 1.2, y - TILE_SIZE * 0.4
end


function IcePhoenix:castOrigin()
    return self:castCirclePosition()
end


function IcePhoenix:clampSpot(x, y)
    -- A point moved inside its hall: within its arena, over the floor
    if self.altarX ~= nil then
        local reach = self.arena * TILE_SIZE
        x = math.max(self.altarX - reach, math.min(self.altarX + reach, x))
        y = math.min(y, self.altarY - BODY_H / 2)
    end
    return x, y
end


function IcePhoenix:isEgg()
    return self.state == "egg"
end


function IcePhoenix:nextAttack(foe)
    local attack = self:pickAttack({"dive", "shards", "icicles"})
    if attack == "dive" then
        local x, y = self.body:getWorldCenter()
        local px, py = foe.body:getWorldCenter()
        local x2 = self:clampSpot(px * 2 - x, y)
        local _, low = self:clampSpot(px, py)
        self.path = {x, y, x2, low}
        self.side = px < x and -1 or 1
        self.state, self.clock = "aim", AIM_TIME
    elseif attack == "shards" then
        self:startCast(self.shard, "shards")
    else
        self.wave = 0
        self:growIcicles()
    end
end


function IcePhoenix.divePoint(path, t)
    -- Where a dive is at t(0 to 1): evenly across, down to its lowest point in the middle and up again
    return path[1] + (path[3] - path[1]) * t, path[2] + (path[4] - path[2]) * 4 * t * (1 - t)
end


local function ceilingOver(tx, ty)
    -- The row under the first solid tile over a tile, CEILING tiles up when it is open
    for row = ty, ty - CEILING, -1 do
        if map:isSolid(tx + map.center.x + 1, map.center.y + 1 - row) then
            return row + 1
        end
    end
    return ty - CEILING
end


function IcePhoenix:growIcicles()
    -- The next icicles: over every player in the hall and beside them, the second time where they are going
    self.wave = self.wave + 1
    self.state, self.clock = "icicles", ICICLE_TELL
    self.marks = {}
    for i, player in ipairs(Players.alive()) do
        local px, py = player.body:getWorldCenter()
        if self:inArena(px) and (self.altarY == nil or py < self.altarY) then
            local lead = self.wave % 2 == 0 and player.body:getLinearVelocity() * ICICLE_TELL * 0.6 or 0
            local gap = (2.6 + love.math.random()) * TILE_SIZE
            for step = -2, 2 do
                local x = px + lead + step * gap
                local room = self:inArena(x)
                for j, mark in ipairs(self.marks) do
                    room = room and math.abs(mark.x - x) >= ICICLE_GAP
                end
                if room then
                    local row = ceilingOver(math.floor(x / TILE_SIZE), math.floor(py / TILE_SIZE))
                    table.insert(self.marks, {x = x, y = row * TILE_SIZE})
                end
            end
        end
    end
end


function IcePhoenix:fire(x, y, angle)
    self.shard.cooldownEnd = nil
    self.castBuilt = true
    self.shard:shoot(self, x, y, math.cos(angle), math.sin(angle))
    self.castBuilt = nil
end


function IcePhoenix:dropIcicles()
    for i, mark in ipairs(self.marks) do
        self:fire(mark.x, mark.y + TILE_SIZE * 0.6, math.pi / 2)
    end
    self.marks = {}
end


function IcePhoenix:fireFan(foe, count)
    local x, y = self:castOrigin()
    local px, py = foe.body:getWorldCenter()
    local angle = math.atan2(py - y, px - x)
    for i = 1, count do
        self:fire(x, y, angle + (i - (count + 1) / 2) * SHARD_FAN)
    end
end


function IcePhoenix:rest()
    self.state, self.clock = "rest", REST_TIME[1] + love.math.random() * (REST_TIME[2] - REST_TIME[1])
    self.contactDamage = PHOENIX_TOUCH
    self.path = nil
end


function IcePhoenix:stopAttacks()
    self.marks, self.path = {}, nil
end


function IcePhoenix:setHealth(most, current)
    self.hpBar.baseMaxHP, self.hpBar.maxHP, self.hpBar.currentHP = most, most, current
end


function IcePhoenix:layEgg()
    -- Out of health: it falls as an egg that has health of its own
    self:stopAttacks()
    self.casting = nil
    self.contactDamage = 0
    self.state, self.clock = "egg", PHOENIX_EGG_TIME
    self:setHealth(PHOENIX_EGG_HP, PHOENIX_EGG_HP)
    self.shedStatuses = true        -- Not here, a burn may be what brought it down
    local x, y = self.body:getWorldCenter()
    SpellLook.impact(ICE.elements, ICE.color, x, y, BODY_W * 1.6)
    Popups.add("Break the egg!", x, y - BODY_H, BOSS_COLOR)      -- Shows on every computer
end


function IcePhoenix:hatch()
    self.rebirths = self.rebirths + 1
    self:setHealth(PHOENIX_HP, PHOENIX_HP * PHOENIX_REBIRTH ^ self.rebirths)
    local x, y = self.body:getWorldCenter()
    SpellLook.impact(ICE.elements, ICE.color, x, y, BODY_W * 2)
    for i = 0, HATCH_SHARDS do
        self:fire(x, y, -math.pi * i / HATCH_SHARDS)     -- The upper half, the floor is under it
    end
    self:rest()
end


function IcePhoenix:damage(damage, power, kind, source)
    if self.dying == nil and not self:isEgg()
        and self.hpBar.currentHP - damage * (1 - self:damageReduction(kind)) <= 0 then
        if Players.isPlayer(source) then
            self.lastHitBy = source
        end
        self:layEgg()
        return
    end
    Boss.damage(self, damage, power, kind, source)
end


function IcePhoenix:update(dt)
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
    if self.shedStatuses then
        self.statuses, self.shedStatuses, self.statsDirty = nil, nil, true
    end
    self.body:setGravityScale(0)
    self.flashTime = math.max(0, (self.flashTime or 0) - dt)
    self.clock = self.clock - dt
    self.walkClock = self.walkClock + dt
    if self.casting ~= nil then
        self.casting.clock = self.casting.clock + dt
    end

    local x, y = self.body:getWorldCenter()
    local px, py = foe.body:getWorldCenter()
    local state = self.state
    local speed = self.movement.maxSpeed
    local pull = 2.5            -- How hard it goes to its spot
    -- Between attacks: to a side of its player, high up in the hall
    local wantX, wantY = self:clampSpot(px + (x < px and -6 or 6) * TILE_SIZE, py)
    wantY = (self.altarY or py) - PHOENIX_HEIGHT * TILE_SIZE + math.sin(self.walkClock * 2) * TILE_SIZE * 0.6
    if state ~= "aim" and state ~= "dive" and state ~= "egg" then
        self.side = px > x and 1 or -1
    end

    if state == "rest" then
        if self.clock <= 0 then
            self:nextAttack(foe)
        end
    elseif state == "aim" then
        wantX, wantY, pull = self.path[1], self.path[2], 4
        if self.clock <= 0 then
            self.path[1], self.path[2] = x, y       -- From where it really is
            self.state, self.clock = "dive", DIVE_TIME
            self.contactDamage = PHOENIX_DIVE_DAMAGE
        end
    elseif state == "dive" then
        if self.clock <= 0 then
            self:rest()
        else
            -- To where the swoop is a step from now
            local nx, ny = IcePhoenix.divePoint(self.path, math.min(1, 1 - (self.clock - dt) / DIVE_TIME))
            self.body:setLinearVelocity((nx - x) / dt, (ny - y) / dt)
            return
        end
    elseif state == "shards" then
        pull = 0
        if self.clock <= 0 then
            self.casting = nil
            self:fireFan(foe, 5)
            self.state, self.clock = "volley", SHARD_WAIT
        end
    elseif state == "volley" then
        pull = 0
        if self.clock <= 0 then
            self:fireFan(foe, 4)        -- An even fan goes through the gaps of an odd one
            self:rest()
        end
    elseif state == "icicles" then
        pull = 1
        if self.clock <= 0 then
            self:dropIcicles()
            if self.wave < ICICLE_WAVES then
                self:growIcicles()
            else
                self:rest()
            end
        end
    elseif state == "egg" then
        wantX, wantY, pull = x, (self.altarY or y + BODY_H / 2) - BODY_H / 2, 5
        if self.clock <= 0 then
            self:hatch()
        end
    end
    local vx, vy = (wantX - x) * pull, (wantY - y) * pull
    local v = math.sqrt(vx * vx + vy * vy)
    if v > speed then
        vx, vy = vx / v * speed, vy / v * speed
    end
    local pushX, pushY = self:shove(dt)
    self.body:setLinearVelocity(vx + pushX, vy + pushY)
end


function IcePhoenix:frame()
    local state = self.state
    if self.dying ~= nil or state == "egg" then
        return self.clock < PHOENIX_EGG_TIME * 0.4 and FRAMES.eggCracked or FRAMES.egg
    elseif state == "dive" then
        return FRAMES.dive
    elseif state == "shards" or state == "volley" or state == "icicles" or state == "aim" then
        return FRAMES.cast
    end
    return FRAMES[FLAP[math.floor(love.timer.getTime() * 7) % #FLAP + 1]]
end


function IcePhoenix:draw()
    local x, y = self.body:getWorldCenter()
    if sheet == nil then
        sheet, quad = creatureSheet("icePhoenix", SHEET_CELL[1], SHEET_CELL[2])
    end
    local w, h = SHEET_CELL[1] * ART_UNIT, SHEET_CELL[2] * ART_UNIT
    local alpha = self.dying ~= nil and math.max(0, 1 - self.dying / self.deathTime) or 1
    local q = quad(self:frame(), 1)
    local tilt, side = 0, self.side
    love.graphics.push("all")
    if self.state == "dive" then
        local vx, vy = self.body:getLinearVelocity()
        local v = math.sqrt(vx * vx + vy * vy)
        if v > 1 then
            tilt = (math.atan2(vy, math.abs(vx)) - DIVE_LEAN) * side
            SpellLook.orb(GUST, x, y, vx / v, vy / v, BODY_W * 0.5)
        end
    elseif self:isEgg() or self.dying ~= nil then
        side = 1
        y = y + BODY_H / 2 - EGG_FOOT           -- Standing on the floor
        if self.dying == nil and self.clock < PHOENIX_EGG_TIME * 0.4 then
            x = x + math.sin(love.timer.getTime() * 40) * 1.5     -- It shakes before it hatches
        end
    end
    x, y = math.floor(x + 0.5), math.floor(y + 0.5)
    love.graphics.setColor(1, 1, 1, alpha)
    love.graphics.draw(sheet, q, x, y, tilt, ART_SCREEN * side, ART_SCREEN, w / 2, h / 2)
    if (self.flashTime or 0) > 0 then
        love.graphics.setBlendMode("add")
        love.graphics.setColor(0.3, 0.35, 0.4, alpha)
        love.graphics.draw(sheet, q, x, y, tilt, ART_SCREEN * side, ART_SCREEN, w / 2, h / 2)
    end
    love.graphics.pop()
end


function IcePhoenix:drawTells()
    -- After the light(see Enemies:drawCasting), so the dark doesnt hide them: the line of a dive and icicles growing
    if self.dying ~= nil then
        return
    end
    if self.state == "aim" and self.path ~= nil then
        local ready = 1 - math.max(0, math.min(1, self.clock / AIM_TIME))
        local line = {}
        for i = 0, 16 do
            line[#line + 1], line[#line + 2] = IcePhoenix.divePoint(self.path, i / 16)
        end
        SpellLook.beam(ICE, line, BODY_W * (0.1 + 0.2 * ready), 0.35 + 0.5 * ready)
    end
    local grown = 1 - math.max(0, math.min(1, self.clock / ICICLE_TELL))
    for i, mark in ipairs(self.marks) do
        ICE.lookSeed = i * 1.7
        SpellLook.orb(ICE, mark.x, mark.y + TILE_SIZE * 0.4, 0, 1, TILE_SIZE * (0.15 + 0.35 * grown), 0.5 + 0.5 * grown)
    end
    ICE.lookSeed = 2
end


function IcePhoenix:light(add)
    local x, y = self.body:getWorldCenter()
    add(x, y, PHOENIX_LIGHT, 1)
end

return IcePhoenix
