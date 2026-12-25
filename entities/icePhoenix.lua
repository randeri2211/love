local Boss = require "entities.boss"
local Entity = require "entities.entity"
local Players = require "entities.players"
local Movement = require "components.movement"
local Popups = require "world_utils.popups"
local Spell = require "magic.spell"
local SpellLook = require "magic.spellLook"
local Sound = require "world_utils.sound"

-- The Ice Phoenix(see docs/game-design: Bosses): called with a Frozen Egg at the top of its fortress in the tundra(see
-- structures/phoenixFortress), whose glyph wall teaches Frost once it is beaten. It flies, blocks dont stop it, and uses
-- five attacks, faster and more of each under half its health(so always once it hatched again):
--   dive: a line shows its swoop, down through its player and up again on the other side
--   shards: a cast circle, then a fan of ice shards, and a second one through the gaps of the first
--   icicles: ice grows on the ceiling over every player and beside them, then falls, a few times over
--   ring: shards hang around every player, open to one side, then close in. Get out through the gap
--   blizzard: pillars of ice come up, then the wind blows down the hall. Stand behind one, out of the wind. Under half
--     its health the wind turns around once, then the other side is the safe one. Afterwards it hangs low, spent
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
IcePhoenix.lowRest = PHOENIX_LOW_REST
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
local AIM_AGAIN_TIME = 0.6         -- The tell of its second dive, under half health
local DIVE_TIME = 1.1
local SHARD_FAN = math.rad(13)
local SHARD_WAIT = 0.4              -- Between the two fans
local ICICLE_TELL = 0.9
local ICICLE_WAVES = 2
local ICICLE_GAP = 2.2 * TILE_SIZE  -- Never closer than this, so there is room to stand between two however many players
local CEILING = 24                  -- Most tiles over a player the ceiling is looked for, its hall's spire is 21 high
local RING_TELL = 1.05              -- Seconds the shards hang around a player
local RING_AGAIN_TELL = 0.85        -- The second time, under half health
local RING_CLOSE = 0.32             -- Seconds they take to the middle
local RING_RADIUS = 4.2 * TILE_SIZE
local RING_STEP = math.rad(20)      -- Between two shards, from the floor on one side over the player to the other
local RING_GAP = 3                  -- Shards missing on the open side
local RING_REACH = 0.45 * TILE_SIZE -- How far from a shard it still hits
local CHILL_TELL = 1.8              -- Seconds from the pillars coming up to the wind
local CHILL_AGAIN_TELL = 1.35       -- And until it blows the other way
local GALE_TIME = 1.2
local GALE_HIT_TIME = 0.4           -- Between two hits of the wind
local GALE_FROM = 8 * TILE_SIZE     -- From its player it blows from
local PILLAR_TALL = 3 * TILE_SIZE
local PILLAR_WIDE = 1.1 * TILE_SIZE
local LEE = 2.4 * TILE_SIZE         -- How far behind a pillar is out of the wind
local SPENT_TIME = 1.8              -- Seconds it hangs low after a blizzard
local STREAKS = 170                 -- Of snow in the wind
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
    phoenix.rings = {}          -- Middles of the shards around players {x, y, gap}, gap is the open side
    phoenix.pillars = {}        -- Feet of its pillars {x, y}
    phoenix.wind = 1            -- The way its wind blows
    return phoenix
end


function IcePhoenix:netState()
    local state = Boss.netState(self)
    state.marks = {}
    for i, mark in ipairs(self.marks) do
        state.marks[i] = {math.floor(mark.x), math.floor(mark.y)}
    end
    state.path = self.path
    state.rings, state.pillars, state.wind = {}, {}, self.wind
    for i, ring in ipairs(self.rings) do
        state.rings[i] = {math.floor(ring.x), math.floor(ring.y), ring.gap}
    end
    for i, pillar in ipairs(self.pillars) do
        state.pillars[i] = {math.floor(pillar.x), math.floor(pillar.y)}
    end
    return state
end


local function points(list)
    -- What another computer sent as spots, only the ones that are numbers
    local result = {}
    for i, entry in ipairs(type(list) == "table" and list or {}) do
        local x, y = type(entry) == "table" and tonumber(entry[1]), type(entry) == "table" and tonumber(entry[2])
        if x and y and i <= 40 then
            table.insert(result, {x = x, y = y, gap = entry[3] == -1 and -1 or 1})
        end
    end
    return result
end


function IcePhoenix:applyNetState(state)
    Boss.applyNetState(self, state)
    self.marks, self.rings, self.pillars = points(state.marks), points(state.rings), points(state.pillars)
    self.wind = state.wind == -1 and -1 or 1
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
    local attack = self:pickAttack({"dive", "shards", "icicles", "ring", "blizzard"})
    self.wave = 0
    if attack == "dive" then
        self.dives = self:isLow() and 2 or 1
        self:aimDive(foe, AIM_TIME)
    elseif attack == "shards" then
        self:startCast(self.shard, "shards")
    elseif attack == "ring" then
        self:hangRings(RING_TELL)
    elseif attack == "blizzard" then
        self:raisePillars()
    else
        self:growIcicles()
    end
end


function IcePhoenix:isLow()
    return self.hpBar.currentHP <= self.hpBar.maxHP / 2
end


function IcePhoenix:aimDive(foe, tell)
    local x, y = self.body:getWorldCenter()
    local px, py = foe.body:getWorldCenter()
    local x2 = self:clampSpot(px * 2 - x, y)
    local _, low = self:clampSpot(px, py)
    self.dives = self.dives - 1
    self.path = {x, y, x2, low}
    self.side = px < x and -1 or 1
    self.state, self.clock = "aim", tell
    Sound.at("phoenixScreech", x, y, {reach = 1.5})
end


function IcePhoenix:inHall(player)
    local px, py = player.body:getWorldCenter()
    return self:inArena(px) and (self.altarY == nil or py < self.altarY)
end


function IcePhoenix:hangRings(tell)
    -- Shards around every player in the hall, open to a side with room to run to, the second time where they are going
    self.wave = self.wave + 1
    self.state, self.clock = "ring", tell
    self.rings, self.pierced = {}, {}
    for i, player in ipairs(Players.alive()) do
        if self:inHall(player) then
            local x, y = player.body:getWorldCenter()
            local lead = self.wave % 2 == 0 and player.body:getLinearVelocity() * tell * 0.4 or 0
            local gap = love.math.random(2) == 1 and 1 or -1
            if not self:inArena(x + lead + gap * RING_RADIUS) then
                gap = -gap
            end
            table.insert(self.rings, {x = x + lead, y = y, gap = gap})
            Sound.at("phoenixIce", x, y, {reach = 1.5})
        end
    end
end


function IcePhoenix.ringShards(ring, closed)
    -- Where the shards of a ring are, closed from 0 to 1: {x, y, the way they fly}
    local list = {}
    local radius = RING_RADIUS * (1 - 0.9 * closed)
    for i = RING_GAP, math.floor(math.pi / RING_STEP + 0.5) do
        local angle = i * RING_STEP
        local dx, dy = math.cos(angle) * ring.gap, -math.sin(angle)
        table.insert(list, {ring.x + dx * radius, ring.y + dy * radius, -dx, -dy})
    end
    return list
end


function IcePhoenix:pierce(closed)
    -- Everyone a closing shard touches, once a ring
    for i, player in ipairs(Players.alive()) do
        local px, py = player.body:getWorldCenter()
        for j, ring in ipairs(self.rings) do
            for k, shard in ipairs(IcePhoenix.ringShards(ring, closed)) do
                if not self.pierced[player] and math.abs(shard[1] - px) <= player.width / 2 + RING_REACH
                    and math.abs(shard[2] - py) <= player.height / 2 + RING_REACH then
                    self.pierced[player] = true
                    player:damage(PHOENIX_RING_DAMAGE, nil, "Frost", self)
                end
            end
        end
    end
end


function IcePhoenix:raisePillars()
    -- A pillar a few steps from every player, room behind it inside the hall. The wind comes from the side it is on
    local x, y = self.body:getWorldCenter()
    self.wave = 1
    self.pillars = {}
    self.wind = (self.altarX ~= nil and x > self.altarX) and -1 or 1
    for i, player in ipairs(Players.alive()) do
        if self:inHall(player) then
            local px, py = player.body:getWorldCenter()
            local spot = px + (love.math.random(2) == 1 and 1 or -1) * (2.5 + love.math.random() * 2) * TILE_SIZE
            if self.altarX ~= nil then
                local reach = self.arena * TILE_SIZE - LEE * 1.5
                spot = math.max(self.altarX - reach, math.min(self.altarX + reach, spot))
            end
            table.insert(self.pillars, {x = spot, y = self.altarY or py + player.height / 2})
            Sound.at("phoenixIce", spot, py, {reach = 1.5, pitch = 0.8})
        end
    end
    self.state, self.clock = "chill", CHILL_TELL
    Sound.at("phoenixScreech", x, y, {reach = 1.5, pitch = 0.8})
end


function IcePhoenix:sheltered(x, y)
    -- Whether a spot is out of the wind: behind a pillar and not over it
    for i, pillar in ipairs(self.pillars) do
        local behind = (x - pillar.x) * self.wind
        if behind >= -PILLAR_WIDE * 0.3 and behind <= LEE and y > pillar.y - PILLAR_TALL and y <= pillar.y + TILE_SIZE then
            return true
        end
    end
    return false
end


function IcePhoenix:blow(dt)
    -- The wind hits everyone in the hall who isnt behind a pillar and carries them along
    self.gust = self.gust - dt
    if self.gust > 0 then
        return
    end
    self.gust = GALE_HIT_TIME
    for i, player in ipairs(Players.alive()) do
        if self:inHall(player) and not self:sheltered(player.body:getWorldCenter()) then
            player:damage(PHOENIX_GALE_DAMAGE, nil, "Frost", self)
            player:push(self.wind * 4 * TILE_SIZE, 0)
        end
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
        if self:inHall(player) then
            Sound.at("phoenixIce", px, py, {reach = 1.5})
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
    local before = #spells.spells
    self.shard:shoot(self, x, y, math.cos(angle), math.sin(angle))
    self.castBuilt = nil
    for i = before + 1, #spells.spells do
        spells.spells[i].instance.damage = PHOENIX_SHARD_DAMAGE
    end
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
    self.state = "rest"
    self.clock = self:restTime(REST_TIME[1] + love.math.random() * (REST_TIME[2] - REST_TIME[1]))
    self.contactDamage = PHOENIX_TOUCH
    self:stopAttacks()
end


function IcePhoenix:stopAttacks()
    self.marks, self.rings, self.pillars, self.path = {}, {}, {}, nil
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
            Sound.at("phoenixSwoop", x, y, {reach = 1.5})
        end
    elseif state == "dive" then
        if self.clock <= 0 then
            if self.dives > 0 then
                self.contactDamage = PHOENIX_TOUCH
                self:aimDive(foe, AIM_AGAIN_TIME)
            else
                self:rest()
            end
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
            self.wave = self.wave + 1
            self:fireFan(foe, self.wave % 2 == 1 and 4 or 5)        -- An even fan goes through the gaps of an odd one
            if self:isLow() and self.wave < 2 then
                self.clock = SHARD_WAIT
            else
                self:rest()
            end
        end
    elseif state == "icicles" then
        pull = 1
        if self.clock <= 0 then
            self:dropIcicles()
            if self.wave < ICICLE_WAVES + (self:isLow() and 1 or 0) then
                self:growIcicles()
            else
                self:rest()
            end
        end
    elseif state == "ring" then
        pull = 1
        if self.clock <= 0 then
            self.state, self.clock = "closing", RING_CLOSE
            for i, ring in ipairs(self.rings) do
                Sound.at("phoenixFire", ring.x, ring.y, {reach = 1.5})
            end
        end
    elseif state == "closing" then
        pull = 1
        self:pierce(1 - math.max(0, self.clock) / RING_CLOSE)
        if self.clock <= 0 then
            for i, ring in ipairs(self.rings) do
                SpellLook.impact(ICE.elements, ICE.color, ring.x, ring.y, TILE_SIZE * 1.4)
            end
            if self:isLow() and self.wave < 2 then
                self:hangRings(RING_AGAIN_TELL)
            else
                self:rest()
            end
        end
    elseif state == "chill" or state == "gale" then
        -- Over the side the wind comes from
        wantX, wantY = self:clampSpot(px - self.wind * GALE_FROM, py)
        wantY, pull, speed = (self.altarY or py) - PHOENIX_HEIGHT * 0.75 * TILE_SIZE, 4, speed * 1.7
        if state == "gale" then
            self:blow(dt)
        end
        if self.clock <= 0 and state == "chill" then
            self.state, self.clock, self.gust = "gale", GALE_TIME, 0
            Sound.at("phoenixGale", px, py, {reach = 1.5})
        elseif self.clock <= 0 and self:isLow() and self.wave < 2 then
            self.wave, self.wind = self.wave + 1, -self.wind
            self.state, self.clock = "chill", CHILL_AGAIN_TELL
            Sound.at("phoenixScreech", x, y, {reach = 1.5, pitch = 0.8})
        elseif self.clock <= 0 then
            self:stopAttacks()
            self.state, self.clock = "spent", SPENT_TIME
        end
    elseif state == "spent" then
        wantX, wantY, pull = x, (self.altarY or py) - PHOENIX_HEIGHT * 0.45 * TILE_SIZE, 2
        if self.clock <= 0 then
            self:rest()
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
    elseif state == "shards" or state == "volley" or state == "icicles" or state == "aim" or state == "ring" or state == "closing" then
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


function IcePhoenix:drawRings()
    if self.state ~= "ring" and self.state ~= "closing" then
        return
    end
    local closing = self.state == "closing"
    local grown = closing and 1 or 1 - math.max(0, math.min(1, self.clock / RING_TELL))
    local closed = closing and 1 - math.max(0, self.clock) / RING_CLOSE or 0
    for i, ring in ipairs(self.rings) do
        for j, shard in ipairs(IcePhoenix.ringShards(ring, closed)) do
            ICE.lookSeed = j * 1.7
            SpellLook.orb(ICE, shard[1], shard[2], shard[3], shard[4], TILE_SIZE * (0.12 + 0.26 * grown), 0.5 + 0.5 * grown)
        end
    end
    ICE.lookSeed = 2
end


local function scatter(i)
    -- 0 to 1, the same every time for a number and nothing like the next one's
    return (math.sin(i * 127.1) * 43758.5453) % 1
end


function IcePhoenix:drawWind()
    -- Its pillars, and snow blowing down the hall: thin while it gathers, so it shows which way it will blow, then thick
    -- None of it where a pillar keeps it out
    if self.state ~= "chill" and self.state ~= "gale" then
        return
    end
    local power = 1
    if self.state == "chill" then
        power = math.max(0, math.min(1, (CHILL_TELL - self.clock) / 0.6))
    end
    for i, pillar in ipairs(self.pillars) do
        SpellLook.column(ICE, pillar.x, pillar.y, PILLAR_WIDE * 1.6, PILLAR_TALL * 1.15, power, 1)
    end
    local blowing = self.state == "gale"
    local floor = self.altarY or (self.pillars[1] and self.pillars[1].y)
    if floor == nil then
        return
    end
    local middle = self.altarX or self.pillars[1].x
    local width, height = self.arena * 2 * TILE_SIZE, 9 * TILE_SIZE
    local pixel = ART_SCREEN
    local time = love.timer.getTime() * (blowing and 34 or 9) * TILE_SIZE * self.wind
    love.graphics.push("all")
    love.graphics.setColor(0.85, 0.95, 1, blowing and 0.85 or 0.65)
    for i = 1, STREAKS * (blowing and 1 or 0.5) do
        local along, up = scatter(i), scatter(i + 0.5)
        local x = middle - width / 2 + (along * width + time * (0.7 + 0.6 * scatter(i + 0.25))) % width
        local y = floor - up * height
        if not self:sheltered(x, y) then
            love.graphics.rectangle("fill", math.floor(x / pixel) * pixel, math.floor(y / pixel) * pixel,
                (blowing and 22 or 9) * pixel, (i % 3 == 0 and 3 or 2) * pixel)
        end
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
    self:drawRings()
    self:drawWind()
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
