local Boss = require "entities.boss"
local Entity = require "entities.entity"
local Movement = require "components.movement"
local Spell = require "magic.spell"
local SpellLook = require "magic.spellLook"
local Sound = require "world_utils.sound"

-- The Unicorn, the first boss(see docs/game-design: Bosses): a ley beast summoned at the altar of its lair(see
-- structures/unicornLair and blocks/summoningAltar). It holds the Laser rune and fights with three attacks, each with a
-- tell, and the same answer to all of them, jump over it or put a block in the way:
--   charge: it scrapes its front right hoof twice, then runs horn first across the arena until it hits a wall, and
--     stands dazed for a moment after
--   beam: a cast circle builds at its horn, then a plain damage Laser is held from its horn tip across the arena for a second
--   stomp: it rears with a cast circle at its hooves, and lands sending a ground wave both ways(a Bullet with Size,
--     Repel and Damage running along the floor)
-- Between attacks it keeps a middle distance, always within UNICORN_ARENA tiles of its altar, so it never charges out
-- of the lair's door. It leaves when the player dies or goes far from its altar, and isnt saved
-- Dying it drops a Unicorn Horn Rod or a Large Unicorn Horn Rod, and its lair is cleared(its glyph wall opens)
local Unicorn = Boss:new()
registerEntity("Unicorn", Unicorn)
Unicorn.entityName = "Unicorn"
Unicorn.displayName = "Unicorn"
Unicorn.tellSound = "unicornSnort"
Unicorn.loot = {}
Unicorn.lootChoice = {"RadiantCore", "UnicornHornRod", "LargeUnicornHornRod", "RadiantMote"}     -- See Boss:dropLoot
Unicorn.guides = {"Laser", "Speed", "Size", "Light", "Recoil", "Grow", "Harvest"}     -- See Boss:giveGuides
Unicorn.xpReward = UNICORN_XP
Unicorn.arena, Unicorn.leash = UNICORN_ARENA, UNICORN_LEASH
Unicorn.ringTime, Unicorn.runeTime = UNICORN_RING_TIME, UNICORN_RUNE_TIME
Unicorn.leaveText = "The Unicorn fades back into the ley lines"
Unicorn.lowRest = UNICORN_LOW_REST
Unicorn.runStates = {charge = true}         -- See Boss:passThrough

-- Frames from its look's sheet(creatures/unicorn_<UNICORN_LOOK>.png), facing right
local SHEET_CELL = {56, 56}         -- Cell size at the 16 pixel layout, the feet at the bottom middle(room above to rear)
local FRAMES = {idle = 1, walkA = 2, walkB = 3, scrape = 4, charge = 5, rear = 6}
-- Where its horn tip is in the charge frame(also drawn while it beams), 16 layout pixels ahead of and above its feet's
-- middle, per look. The beam fires from it and its light glows there
local HORN_TIPS = {ley = {20.5, 29}, noble = {20.5, 26}}
local sheet, quad = nil, nil

local BODY_W, BODY_H = TILE_SIZE * 2.4, TILE_SIZE * 1.9
local WALK_FRAME_TIME = 0.18
local GALLOP_TIME = 0.4            -- One stride of a charge, three beats and a pause
local SCRAPE_TIME = 0.28            -- One scrape of the hoof, it scrapes twice
local STUN_TIME = 0.8               -- Dazed after a charge hits a wall
local REAR_TIME = 0.75              -- Up on its hind legs before the stomp lands
local BEAM_TIME = 1                 -- Seconds the beam is held
local REST_TIME = {1.1, 1.9}        -- Seconds between attacks
local LANCE = {color = UNICORN_LIGHT, prism = true, lookSeed = 2, look = {0, 0, 3, 0, 0, 0, 2}}     -- Around its horn in a charge(see SpellLook)


local function beamSpell()
    -- The horn beam, held(see Laser:hold), its damage and hit rate are set when it fires(see fireBeam)
    -- Speed makes it reach across the arena, a plain Laser ends after 14 tiles
    return Spell:new("Laser", {"Speed", "Speed", "Damage", false, false, false})
end


local function waveSpell()
    -- The stomp's ground wave: big, shoving and hard
    return Spell:new("Bullet", {"Size", "Size", "Repel", "Damage", "Damage", "Damage"})
end


function Unicorn:new(x, y)
    local unicorn = Entity:new(x, y, UNICORN_HP)
    setmetatable(unicorn, self)
    self.__index = self
    if x == nil or y == nil then
        return unicorn
    end

    unicorn.name = "Unicorn"
    unicorn.movement = Movement(UNICORN_SPEED, BASE_JUMP_HEIGHT)
    unicorn.contactDamage = UNICORN_TOUCH
    unicorn.beam = beamSpell()
    unicorn.wave = waveSpell()
    unicorn.wave.tellSound = "unicornWhinny"       -- Rearing up
    unicorn.beam.castSound, unicorn.wave.castSound = "unicornFire", "unicornStomp"
    unicorn.wave.lookKind = "wave"      -- See SpellLook.projectile
    unicorn.beam.prism, unicorn.wave.prism = true, true
    unicorn:setup(BODY_W, BODY_H)
    return unicorn
end


function Unicorn:castOrigin(dx, dy)
    -- The tip of its horn, held forward for the beam
    local x = self.body:getWorldCenter()
    local tip = HORN_TIPS[UNICORN_LOOK]
    return x + self.side * tip[1] * TILE_SIZE / 16, self:floorY() - tip[2] * TILE_SIZE / 16
end


function Unicorn:castCirclePosition()
    -- Where its cast circle builds(see EnemyCasting.draw): before the horn for the beam, at its hooves for the stomp
    local x, y = self.body:getWorldCenter()
    if self.casting ~= nil and self.casting.spell == self.wave then
        return x, self:floorY() - TILE_SIZE * 0.4
    end
    local hx, hy = self:castOrigin(self.side, 0)
    return hx + self.side * TILE_SIZE * 0.9, hy
end


function Unicorn:releaseBeam()
    for i, beam in ipairs(self.beams or {}) do
        beam:release()
    end
    self.beams = nil
end


function Unicorn:stopAttacks()
    self:releaseBeam()
end


function Unicorn:rest(time)
    -- Until its next attack
    self.state, self.clock = "rest", self:restTime(time)
end


function Unicorn:nextAttack()
    local foe = self:foe()     -- The player it is after(see Enemy:foe)
    -- Any attack but the last one, the stomp only when the player is close enough for the wave to matter, and the charge
    -- only with room to run toward the player(not into the edge of its arena when the player stands in the door)
    local x = self.body:getWorldCenter()
    local px = foe.body:getWorldCenter()
    local side = px > x and 1 or -1
    local room = self.altarX == nil and math.huge or math.abs(self.altarX + side * UNICORN_ARENA * TILE_SIZE - x)
    local options = {}
    for i, attack in ipairs({"charge", "beam", "stomp"}) do
        local fits = (attack ~= "stomp" or math.abs(px - x) < UNICORN_STOMP_RANGE)
            and (attack ~= "charge" or room > BODY_W / 2 + UNICORN_CHARGE_ROOM * TILE_SIZE)
        if fits then
            table.insert(options, attack)
        end
    end
    local attack = self:pickAttack(options)
    if attack == "charge" then
        self.state, self.clock = "scrape", SCRAPE_TIME * 2
        Sound.at("unicornScrape", x, self:floorY(), {reach = 1.5, pitch = 1.25})
    elseif attack == "beam" then
        self:startCast(self.beam, "beam")
    else
        self:startCast(self.wave, "rear", REAR_TIME)
    end
end


function Unicorn:fireBeam()
    -- The beam held from its horn tip across the arena the way it faces, a plain hit every UNICORN_BEAM_INTERVAL
    local side = self.side
    self.channel, self.channelCast, self.castBuilt = nil, true, true
    self.beam:shoot(self, nil, nil, side, 0)
    self.channelCast, self.castBuilt = nil, nil
    self.beams = self.channel or {}
    self.channel = nil
    for i, beam in ipairs(self.beams) do
        beam.aim = function() return side, 0 end
        beam.damage = UNICORN_BEAM_DAMAGE
        beam.steady, beam.heat = true, 1        -- Doesnt warm up
        beam.interval = UNICORN_BEAM_INTERVAL
        beam.manaCost = 0
        beam.width = TILE_SIZE * 0.35
    end
end


function Unicorn:fireWave()
    -- Lands: a ground wave runs out each way along the floor
    local x = self.body:getWorldCenter()
    local radius = self.wave:getParams().radius
    local y = self:floorY() - radius - 3
    self.castBuilt = true
    for i, side in ipairs({-1, 1}) do
        self.wave.cooldownEnd = nil     -- Both waves are one stomp
        self.wave:shoot(self, x + side * BODY_W * 0.6, y, side, 0)
    end
    self.castBuilt = nil
end


function Unicorn:update(dt)
    local foe = self:foe()     -- The player it is after(see Enemy:foe)
    if self.dying ~= nil then
        self:updateDying(dt)
        return
    end
    if self:fightOver(foe) then
        return
    end
    local x, y = self.body:getWorldCenter()
    local px, py = foe.body:getWorldCenter()
    self:keepLoaded()
    Entity.update(self, dt)
    groundRay(self)
    self.flashTime = math.max(0, (self.flashTime or 0) - dt)
    self.clock = self.clock - dt
    local vx, vy = self.body:getLinearVelocity()
    local push = self:shove(dt)
    local toPlayer = px > x and 1 or -1
    local state = self.state

    if self.casting ~= nil then
        self.casting.clock = self.casting.clock + dt
    end

    if state == "rest" then
        -- Keeps a middle distance, facing the player, then picks an attack
        self.side = toPlayer
        local far = math.abs(px - x)
        vx = 0
        if far > UNICORN_RANGE[2] then
            vx = toPlayer * self.movement.maxSpeed
        elseif far < UNICORN_RANGE[1] then
            vx = -toPlayer * self.movement.maxSpeed
            -- Not into a wall behind it
            if map:solidAt(x - toPlayer * (BODY_W / 2 + 6), y) then
                vx = 0
            end
        end
        if vx ~= 0 and not self:inArena(x + (vx > 0 and 1 or -1) * (BODY_W / 2 + 6)) then
            vx = 0      -- Never out of its arena
        end
        self.walking = vx ~= 0
        if self.clock <= 0 and self.grounded then
            self.walking = false
            self:nextAttack()
        end
        self.body:setLinearVelocity(vx + push, vy)
    elseif state == "scrape" then
        -- The tell: still, facing the player, scraping its hoof twice
        self.side = toPlayer
        self.body:setLinearVelocity(push, vy)
        if self.clock <= 0 then
            self.state, self.clock = "charge", UNICORN_CHARGE_TIME
            self.chargeSide = self.side
            self.chargeStall = 0
            self.rushed = {}
        end
    elseif state == "charge" then
        -- Horn first until a wall stops it(or it ran its whole time)
        local speed = UNICORN_CHARGE_SPEED * self.chargeSide
        self.body:setLinearVelocity(self:runSpeed(speed), vy)
        self:footsteps(dt, "unicornGallop", GALLOP_TIME, {reach = 1.5})
        self:runThrough(UNICORN_CHARGE_DAMAGE, CONTACT_KNOCKBACK * 1.6)
        local frontX = x + self.chargeSide * (BODY_W / 2 + 4)
        local blocked = map:solidAt(frontX, y) or map:solidAt(frontX, y + BODY_H * 0.35) or not self:inArena(frontX)
        self.chargeStall = math.abs(vx) < UNICORN_CHARGE_SPEED * 0.3 and self.chargeStall + dt or 0
        if blocked or self.chargeStall > 0.15 then
            self.state, self.clock = "stunned", STUN_TIME
            Sound.at("slam", frontX, y, {reach = 1.5})
            self.body:setLinearVelocity(-self.chargeSide * TILE_SIZE * 3, -TILE_SIZE * 4)    -- Bounces off the wall
        elseif self.clock <= 0 then
            self:rest(REST_TIME[1])
        end
    elseif state == "stunned" then
        self.body:setLinearVelocity(push + vx * math.exp(-6 * dt), vy)
        if self.clock <= 0 then
            self:rest(REST_TIME[1])
        end
    elseif state == "beam" then
        self.body:setLinearVelocity(push, vy)
        if self.casting ~= nil and self.clock <= 0 then
            self.casting = nil
            self:fireBeam()
            self.state, self.clock = "beaming", BEAM_TIME
        end
    elseif state == "beaming" then
        self.body:setLinearVelocity(push, vy)
        if self.clock <= 0 then
            self:releaseBeam()
            self:rest(REST_TIME[1] + love.math.random() * (REST_TIME[2] - REST_TIME[1]))
        end
    elseif state == "rear" then
        self.body:setLinearVelocity(push, vy)
        if self.clock <= 0 then
            self.casting = nil
            self:fireWave()
            self:rest(REST_TIME[1] + love.math.random() * (REST_TIME[2] - REST_TIME[1]))
        end
    end
    if self.walking then
        self.walkClock = self.walkClock + dt
        self:footsteps(dt, "unicornHoof", WALK_FRAME_TIME * 2)
    end
    self:passThrough()
end


function Unicorn:frame()
    -- Its frame for what it is doing
    local state = self.state
    if self.dying ~= nil or state == "stunned" then
        return FRAMES.idle
    elseif state == "scrape" then
        -- Hoof up, down, up, down
        local t = SCRAPE_TIME * 2 - self.clock
        return (math.floor(t / (SCRAPE_TIME / 2)) % 2 == 0) and FRAMES.scrape or FRAMES.idle
    elseif state == "charge" or state == "beam" or state == "beaming" then
        return FRAMES.charge        -- Head down, horn forward
    elseif state == "rear" then
        return FRAMES.rear
    elseif self.walking then
        return (math.floor(self.walkClock / WALK_FRAME_TIME) % 2 == 0) and FRAMES.walkA or FRAMES.walkB
    end
    return FRAMES.idle
end


function Unicorn:draw()
    local x, y = self.body:getWorldCenter()
    if sheet == nil then
        sheet, quad = creatureSheet("unicorn_" .. UNICORN_LOOK, SHEET_CELL[1], SHEET_CELL[2])
    end
    local w, h = SHEET_CELL[1] * ART_UNIT, SHEET_CELL[2] * ART_UNIT
    local bottom = math.floor(self:floorY() + 0.5)
    local alpha = self.dying ~= nil and math.max(0, 1 - self.dying / self.deathTime) or 1
    local q = quad(self:frame(), 1)
    love.graphics.push("all")
    -- Dazed, it wobbles
    local tilt = self.state == "stunned" and math.sin(love.timer.getTime() * 18) * 0.04 or 0
    love.graphics.setColor(1, 1, 1, alpha)
    love.graphics.draw(sheet, q, math.floor(x + 0.5), bottom, tilt, ART_SCREEN * self.side, ART_SCREEN, w / 2, h)
    if (self.flashTime or 0) > 0 then
        love.graphics.setBlendMode("add")
        love.graphics.setColor(0.55, 0.12, 0.1, alpha)
        love.graphics.draw(sheet, q, math.floor(x + 0.5), bottom, tilt, ART_SCREEN * self.side, ART_SCREEN, w / 2, h)
    end
    love.graphics.pop()
end


function Unicorn:drawTells()
    -- After the light(see Enemies:drawCasting): light gathers on its horn while it scrapes, and leads the charge
    if self.dying ~= nil or (self.state ~= "scrape" and self.state ~= "charge") then
        return
    end
    local x, y = self:castOrigin(self.side, 0)
    local ready = self.state == "charge" and 1 or 1 - math.max(0, math.min(1, self.clock / (SCRAPE_TIME * 2)))
    SpellLook.orb(LANCE, x + self.side * 14 * ready, y, self.side, 0, 5 + 8 * ready, 0.4 + 0.5 * ready)
end


function Unicorn:light(add)
    -- Its horn glows, so the fight is never in the dark
    local hx, hy = self:castOrigin(self.side, 0)
    add(hx, hy, UNICORN_LIGHT, 1)
end

return Unicorn
