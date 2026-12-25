local Boss = require "entities.boss"
local Entity = require "entities.entity"
local Zombie = require "entities.zombie"
local Players = require "entities.players"
local Movement = require "components.movement"
local Levels = require "components.stats.levels"
local Humanoid = require "animations.humanoid"
local BlockForm = require "forms.blockForm"
local Spell = require "magic.spell"
local SpellLook = require "magic.spellLook"
local Sound = require "world_utils.sound"

-- The Knight Lord(see docs/game-design: Bosses), an optional boss: he sits in the hall of a castle(see
-- structures/knightCastle) and stands up when a player walks in(see blocks/throne), nothing summons him. The body of the
-- zombies, LORD_SIZE times as big, in armor of his own with a greatsword
-- Every attack has its own answer:
--   cleave: the sword goes up, then comes down on everyone in front of him. Whoever is still near gets another one, he
--     turns to them first, and a third at low health. Get away from him
--   leap: at a player further away, he comes down where they were when he jumped. Run out from under him
--   fires: his sword goes into the floor, and fire comes up in a row through the hall, one of them under his player, then
--     another row in the gaps of the first. Too high to jump, step between them
--   wall: a cast circle, a wall of mana blocks comes up behind his player, then by turns
--     rush: he charges at it, through everyone in his way. Jump over him. Whatever stops him leaves him dazed for a moment
--     bolt: he sends a cut of light at whoever the wall keeps there
--   bolt: a cast circle, a big fast cut of light along the hall. Also without a wall
-- His sword tells what comes: light gathers in it before an attack and every attack comes from it. While it is dark he is
-- dazed, the time to hit him(see drawTells)
-- At half his health he calls a shield knight and a lancer, once. They leave with him
local KnightLord = Boss:new()
registerEntity("KnightLord", KnightLord)
KnightLord.entityName = "KnightLord"
KnightLord.displayName = "Knight Lord"
KnightLord.tellSound = "lordTell"
KnightLord.xpReward = LORD_XP
KnightLord.lootChoice = {"OathCore", "LancewoodRod", "LargeLancewoodRod", "BannerMote"}     -- See Boss:dropLoot
KnightLord.guides = {"Block"}       -- See Boss:giveGuides
KnightLord.arena, KnightLord.leash = LORD_ARENA, LORD_LEASH
KnightLord.ringTime, KnightLord.runeTime = 0.4, 0.08
KnightLord.leaveText = "The Knight Lord sits down again"
KnightLord.lowRest = LORD_LOW_REST
KnightLord.pushed = BOSS_PUSHED.lord
KnightLord.runStates = {rush = true, leap = true}          -- See Boss:passThrough
KnightLord.skin = "zombie"
KnightLord.ARMOR = "knightLord"     -- His own armor sheet, not an item

local REST_TIME = {0.6, 1.1}
local RAISE_TIME = 0.75
local AGAIN_TIME = 0.4              -- The sword up again for another cleave
local SWING_TIME = 0.16
local CROUCH_TIME = 0.45            -- Before a leap
local LEAP_RISE = math.sqrt(2 * LORD_LEAP_HEIGHT / GRAVITY)     -- Seconds up, and as long down again
local LEAP_SPARE = 0.5              -- Left on the clock when he lands
-- Seconds from the top of a leap until his sword starts down, and what it takes. Try others with --tune-leap(see
-- tools/leapTune)
KnightLord.leapHang, KnightLord.leapSwing = 0.35, 0.2
-- His whole body through a leap(see Humanoid.bend): down over his legs, thrown back on the way up with his legs behind
-- him, then folded over the sword as it comes down, and low over it where it is stuck
local STAND = {lean = 0, front = 0, back = 0, ground = 1}
local COIL = {lean = 0.6, front = 0.75, back = -0.7, ground = 1}
local ARCH = {lean = -0.45, front = -0.35, back = -0.95, ground = 0}
local FOLD = {lean = 0.8, front = 0.85, back = 0.25, ground = 0}
local STUCK = {lean = 0.75, front = 0.85, back = -0.8, ground = 1}
local BEND_SPEED = 13               -- How fast he goes from one to the next
local GET_UP = 0.3                  -- Left of the landing when he straightens
local LAND_TIME = 0.9               -- His sword stuck in the floor after one, the time to hit him
local FIRE_TELL = {0.95, 0.8}       -- The floor glows before each row of fires
local FIRE_TIME = 0.4               -- And how long they burn
local RUSH_TELL = 0.35
local RUSH_TIME = 2.2
local DAZE_TIME = 1.3
local CALL_TIME = 1
local FOLLOW_TIME = 0.5             -- The sword stays down after a cleave
local SWING_FROM, SWING_TURN = -0.4, 2.5    -- Radians forward from straight up the cleave starts at, and how far it goes
local SWORD_GRIP = 14               -- Pixels of creatures/greatsword.png from its left end to the hand
local SWORD_GUARD, SWORD_TIP = 24, 88       -- And to where its blade starts and ends
local SWORD_POMMEL = 2              -- The end of its handle, his hands rest on it while it stands in the floor
local PLANT_TIME, PLANT_LIFT = 0.22, 26     -- Seconds it takes to go into the floor, and pixels it is held up before
local PLANT_ARM = 1.8               -- His arms then, 0 is hanging down and a quarter turn is level ahead
local SWORD_THICK = 4                -- Pixels on the screen to each side of its middle that cut
local OATH = {color = LORD_LIGHT, lookSeed = 3}     -- What his light looks like(see SpellLook)
local LANCE = {color = LORD_LIGHT, lookSeed = 5, look = {1, 0, 3, 0, 0, 0, 2}}      -- Around the point of his sword in a rush
local sword, planted = nil, nil      -- Its picture, and the part of it above the floor

-- The body, its walk and the arm pose are the zombies'
for i, name in ipairs({"animationSetup", "armSetup", "face", "swipeArmAngle"}) do
    KnightLord[name] = Zombie[name]
end


function KnightLord:new(x, y)
    local lord = Entity:new(x, y, LORD_HP)
    setmetatable(lord, self)
    self.__index = self
    if x == nil or y == nil then
        return lord
    end

    lord.name = "KnightLord"
    lord.movement = Movement(LORD_SPEED, 0)
    lord.contactDamage = LORD_TOUCH
    lord.wallSpell = Spell:new("Block", {false, false, false, false, false, false})
    lord.bolt = Spell:new("Bullet", {"Size", "Damage", "Damage", "Damage", "Speed", "Speed"})
    lord.bolt.castSound = "lordFire"
    lord.bolt.lookKind, lord.bolt.lookColor = "crescent", LORD_LIGHT        -- See SpellLook.projectile
    lord:setup(PLAYER_WIDTH * LORD_SIZE, PLAYER_HEIGHT * LORD_SIZE, 4)
    lord.walkTime = 0
    lord.direction = "left"
    lord.side = -1
    lord:animationSetup()
    for i, slot in ipairs(ARMOR_SLOTS) do
        Humanoid.setArmor(lord.anim, slot.name, self.ARMOR)
    end
    lord.called = false         -- His knights came
    lord.knights = {}
    return lord
end


function KnightLord:castOrigin()
    local x, y = self.body:getWorldCenter()
    return x + self.side * self.width * 0.8, y + self.height * 0.15
end


function KnightLord:castCirclePosition()
    -- Around the middle of his blade
    local x1, y1, x2, y2 = self:blade()
    return (x1 + x2) / 2, (y1 + y2) / 2
end


function KnightLord:turnTo(foe)
    local x = self.body:getWorldCenter()
    self.side = foe.body:getWorldCenter() < x and -1 or 1
end


function KnightLord:nextAttack(foe)
    self:turnTo(foe)
    if not self.called and self.hpBar.currentHP < self.hpBar.maxHP / 2 then
        self.called = true
        self.state, self.clock = "call", CALL_TIME
        return
    end
    local x = self.body:getWorldCenter()
    local near = math.abs(foe.body:getWorldCenter() - x) <= LORD_CLEAVE_RANGE
    local attack = self:pickAttack(near and {"cleave", "cleave", "wall", "fires"} or {"wall", "bolt", "leap", "fires"})
    if attack == "cleave" then
        self.cuts = 0
        self.state, self.clock = "raise", RAISE_TIME
    elseif attack == "leap" then
        self.spot = foe.body:getWorldCenter()
        self.state, self.clock = "crouch", CROUCH_TIME
    elseif attack == "fires" then
        self.spot = foe.body:getWorldCenter()
        self.state, self.clock = "fires", FIRE_TELL[1]
        Sound.at(self.tellSound, self.body:getX(), self.body:getY(), {reach = 1.5})
    elseif attack == "wall" then
        self:startCast(self.wallSpell, "wall")
    else
        self:startCast(self.bolt, "bolt")
    end
end


function KnightLord:cutsAgain(foe)
    -- Another cleave when his player is still near him, on either side
    local most = self.hpBar.currentHP < self.hpBar.maxHP / 2 and 3 or 2
    local away = math.abs(foe.body:getWorldCenter() - self.body:getWorldCenter())
    return self.cuts < most and away <= LORD_CLEAVE_RANGE * 1.15
end


function KnightLord:leap()
    -- Up and over to the spot, in as long as it takes to come down again
    local x = self.body:getWorldCenter()
    local edge = (self.arena or 14) * TILE_SIZE - self.width
    if self.altarX ~= nil then
        self.spot = math.max(self.altarX - edge, math.min(self.altarX + edge, self.spot))
    end
    local rise = math.sqrt(2 * GRAVITY * LORD_LEAP_HEIGHT)
    self.leapFloor = self:floorY()
    self.leapSpeed = (self.spot - x) / (2 * LEAP_RISE)     -- Forward the whole way, down on the spot
    self.leapTime, self.blocked = 2 * LEAP_RISE + LEAP_SPARE, false
    self.state, self.clock = "leap", self.leapTime       -- It ends when he lands(see update)
    self.body:setLinearVelocity(self.leapSpeed, -rise)
    Sound.at("lordSwing", x, self.body:getY(), {pitch = 0.8})
end


function KnightLord:land()
    -- Everyone near the floor around him
    local x = self.body:getWorldCenter()
    local floor = self:floorY()
    Sound.at("lordHit", x, floor, {reach = 1.8, pitch = 0.85})
    SpellLook.impact({}, LORD_LIGHT, x, floor - 8, LORD_LEAP_RANGE)
    for i, player in ipairs(Players.alive()) do
        local px, py = player.body:getWorldCenter()
        if math.abs(px - x) <= LORD_LEAP_RANGE + player.width / 2 and math.abs(py + player.height / 2 - floor) < TILE_SIZE * 1.5 then
            player:meleeHit(self, LORD_LEAP_DAMAGE, CONTACT_KNOCKBACK * 1.6)
        end
    end
end


function KnightLord:fireSpots()
    -- Love x of every fire in the row that comes up now: LORD_FIRE_GAP tiles apart, the first row with one at the spot his
    -- player stood, the second between them
    local gap = LORD_FIRE_GAP * TILE_SIZE
    local first = self.spot + ((self.state == "firesTwo" or self.state == "burnTwo") and gap / 2 or 0)
    local spots = {}
    for k = -8, 8 do
        if self:inArena(first + k * gap - LORD_FIRE_WIDTH / 2) and self:inArena(first + k * gap + LORD_FIRE_WIDTH / 2) then
            table.insert(spots, first + k * gap)
        end
    end
    return spots
end


function KnightLord:burn()
    -- Everyone in a fire, once a row
    local floor = self:floorY()
    for i, player in ipairs(Players.alive()) do
        local px, py = player.body:getWorldCenter()
        for j, x in ipairs(self:fireSpots()) do
            -- A little narrower than it looks
            if not self.rushed[player] and math.abs(px - x) < LORD_FIRE_WIDTH * 0.4 + player.width / 2
                and py + player.height / 2 > floor - LORD_FIRE_HEIGHT * 0.8 then
                self.rushed[player] = player:meleeHit(self, LORD_FIRE_DAMAGE, CONTACT_KNOCKBACK * 0.5)
            end
        end
    end
end


function KnightLord:netState()
    -- Where his leap or his fires are, for the marks on a joined computer
    local state = Boss.netState(self)
    state.pose.spot, state.pose.floor = self.spot, self.leapFloor
    state.pose.hall = {self.altarX, self.arena}     -- So no fire shows in its walls
    return state
end


function KnightLord:applyNetState(state)
    Boss.applyNetState(self, state)
    if type(state.pose) == "table" then
        self.spot, self.leapFloor = tonumber(state.pose.spot) or self.spot, tonumber(state.pose.floor) or self.leapFloor
        local hall = state.pose.hall
        if type(hall) == "table" and tonumber(hall[1]) and tonumber(hall[2]) then
            self.altarX, self.arena = tonumber(hall[1]), tonumber(hall[2])
        end
    end
end


function KnightLord:cleave()
    -- Everyone in front of him within the sword's reach
    local x, y = self.body:getWorldCenter()
    Sound.at("lordHit", x + self.side * LORD_CLEAVE_RANGE * 0.75, self:floorY(), {reach = 1.5})
    SpellLook.impact({}, LORD_LIGHT, x + self.side * LORD_CLEAVE_RANGE * 0.75, self:floorY() - 8, TILE_SIZE * 1.4)
    for i, player in ipairs(Players.alive()) do
        local px, py = player.body:getWorldCenter()
        local ahead = (px - x) * self.side
        if ahead > -player.width / 2 and ahead <= LORD_CLEAVE_RANGE + player.width / 2 and math.abs(py - y) <= self.height * 0.9 then
            player:meleeHit(self, LORD_CLEAVE_DAMAGE, CONTACT_KNOCKBACK * 1.6)
        end
    end
end


function KnightLord:spares(entity)
    -- His spells pass through the knights he called(see Form:isCaster)
    return entity.lord == self
end


function KnightLord:bladeHits(player)
    -- True when his blade touches a player, up to the first block in its way
    local x1, y1, x2, y2 = self:blade()
    local wall = map:castRay(x1, y1, x2, y2)
    local reach = wall ~= nil and wall.fraction or 1
    local px, py = player.body:getWorldCenter()
    local steps = math.ceil(distance(x1, y1, x2, y2) / (TILE_SIZE / 4))
    for i = 0, steps do
        local along = reach * i / steps
        if math.abs(x1 + (x2 - x1) * along - px) <= player.width / 2 + SWORD_THICK
            and math.abs(y1 + (y2 - y1) * along - py) <= player.height / 2 + SWORD_THICK then
            return true
        end
    end
    return false
end


function KnightLord:rushHit()
    -- Everyone his blade or his body runs through, once a rush
    self:runThrough(LORD_RUSH_DAMAGE, CONTACT_KNOCKBACK * 1.6, KnightLord.bladeHits)
end


function KnightLord:raiseWall(foe)
    -- LORD_WALL_HEIGHT mana blocks up from the floor, LORD_WALL_GAP tiles behind his player, inside the arena
    -- Real Block spells like a player's, so they break, run out and reach the other computers the same way
    local px = foe.body:getWorldCenter()
    local wx = px + self.side * LORD_WALL_GAP * TILE_SIZE
    if not self:inArena(wx) then
        return      -- The hall's own wall is behind them
    end
    local params = self.wallSpell:getParams()
    for row = 1, LORD_WALL_HEIGHT do
        local y = self:floorY() - (row - 0.5) * TILE_SIZE
        local placement = BlockForm.place(self, params, wx, y, self.side, 0, true)
        if placement ~= nil then
            local cast = setmetatable({damage = 0, knockback = 0, holdCost = 1, triggered = true, placement = placement,
                spell = self.wallSpell, lifetime = LORD_WALL_TIME, blockHP = LORD_WALL_HP}, {__index = params})
            self.wallSpell:spawnVolley(self, cast, wx, y, self.side, 0)
        end
    end
end


function KnightLord:knightSpot(i)
    -- Love x his first or second knight comes up at, one on each side of him
    local x = self.body:getWorldCenter()
    local kx = x + self.side * (i == 1 and 2.5 or -2) * TILE_SIZE
    return self:inArena(kx) and kx or x
end


function KnightLord:callKnights()
    -- A pair like his others. They guard no structure, so they dont count as its guards
    for i, name in ipairs({"ShieldKnight", "LanceKnight"}) do
        local kx = self:knightSpot(i)
        local knight = ENTITY_REGISTRY[name]:new(kx, self:floorY() - PLAYER_HEIGHT / 2 - 2)
        Levels.setLevel(knight, Levels.roll(self.guardLevel or CASTLE_LEVEL, CASTLE_LEVEL), knight.build)
        knight:rollGear()
        knight.hpPart = LORD_KNIGHT_HP
        knight.lord = self
        knight.spawned = true       -- Not saved, like him
        map.enemies:addEnemy(knight)
        knight:update(0)
        table.insert(self.knights, knight)
        SpellLook.impact({}, LORD_LIGHT, kx, self:floorY() - TILE_SIZE, TILE_SIZE * 1.5)
    end
end


function KnightLord:stopAttacks()
    self.contactDamage = self.dying == nil and LORD_TOUCH or 0
end


function KnightLord:destroy()
    -- His knights go with him
    for i, knight in ipairs(self.knights or {}) do
        if knight.dying == nil and not knight.body:isDestroyed() then
            knight:destroy()
        end
    end
    self.knights = {}
    Boss.destroy(self)
end


function KnightLord:rest(time)
    self.state = "rest"
    self.clock = self:restTime(time or REST_TIME[1] + love.math.random() * (REST_TIME[2] - REST_TIME[1]))
end


function KnightLord:update(dt)
    if self.dying ~= nil then
        self:updateDying(dt)
        return
    end
    local foe = self:foe()
    if self:fightOver(foe) or not self:keepLoaded() then
        return
    end
    Entity.update(self, dt)
    groundRay(self)
    self.flashTime = math.max(0, (self.flashTime or 0) - dt)
    self.clock = self.clock - dt
    if self.casting ~= nil then
        self.casting.clock = self.casting.clock + dt
    end

    local x, y = self.body:getWorldCenter()
    local px, py = foe.body:getWorldCenter()
    local vx = self:shove(dt)
    self.walking = false
    if self.state == "rest" then
        self:turnTo(foe)
        if math.abs(px - x) > LORD_CLEAVE_RANGE * 0.7 then
            vx, self.walking = vx + self.side * self.movement.maxSpeed, true
        end
        if self.clock <= 0 then
            self:nextAttack(foe)
        end
    elseif self.state == "raise" or self.state == "again" then
        if self.clock <= 0 then
            self.state, self.clock = "swing", SWING_TIME
            Sound.at("lordSwing", self.body:getX(), self.body:getY())
        end
    elseif self.state == "swing" then
        if self.clock <= 0 then
            self:cleave()
            self.cuts = (self.cuts or 0) + 1
            self.state, self.clock = "follow", FOLLOW_TIME
        end
    elseif self.state == "follow" then
        if self.clock <= 0 then
            if self:cutsAgain(foe) then
                self:turnTo(foe)
                self.state, self.clock = "again", AGAIN_TIME
            else
                self:rest()
            end
        end
    elseif self.state == "crouch" then
        self:turnTo(foe)
        self.spot = px
        if self.clock <= 0 then
            self:leap()
        end
    elseif self.state == "leap" then
        vx = (self.spot - x) * self.leapSpeed > 0 and self.leapSpeed or 0
        local moved, falling = self.body:getLinearVelocity()
        -- A wall in the way: he drops beside it, pushing on would hold him up against it
        self.blocked = self.blocked or (vx ~= 0 and self.clock < self.leapTime - 0.1 and math.abs(moved) < math.abs(vx) * 0.3)
        if self.blocked then
            vx = 0
        end
        if self.clock <= 0 or (self.grounded and math.abs(falling) < 1 and self.clock < 1) then
            vx = 0
            self:land()
            self.state, self.clock = "land", LAND_TIME
        end
    elseif self.state == "fires" or self.state == "firesTwo" then
        if self.clock <= 0 then
            self.rushed = {}
            self.state, self.clock = self.state == "fires" and "burnOne" or "burnTwo", FIRE_TIME
            Sound.at("slam", x, y, {reach = 1.5})
        end
    elseif self.state == "burnOne" or self.state == "burnTwo" then
        self:burn()
        if self.clock <= 0 then
            if self.state == "burnOne" then
                self.state, self.clock = "firesTwo", FIRE_TELL[2]
            else
                self:rest()
            end
        end
    elseif self.state == "wall" then
        if self.clock <= 0 then
            self.casting = nil
            self:raiseWall(foe)
            self.slashNext = not self.slashNext
            if self.slashNext then
                self:turnTo(foe)
                self:startCast(self.bolt, "bolt")
            else
                self.state, self.clock = "ready", RUSH_TELL
            end
        end
    elseif self.state == "ready" then
        if self.clock <= 0 then
            self.rushed, self.stall = {}, 0
            self.state, self.clock = "rush", RUSH_TIME
        end
    elseif self.state == "rush" then
        vx, self.walking = self:runSpeed(self.side * LORD_RUSH_SPEED), true
        self:rushHit()
        local front = x + self.side * (self.width / 2 + 6)
        -- Held by something the checks below miss: he stops there too
        self.stall = math.abs(self.body:getLinearVelocity()) < LORD_RUSH_SPEED * 0.3 and self.stall + dt or 0
        if self.clock <= 0 or self.stall > 0.15 or map:solidAt(front, y) ~= nil or map:solidAt(front, self:floorY() - TILE_SIZE / 2) ~= nil
            or not self:inArena(front) then
            vx, self.walking = 0, false
            self:stopAttacks()
            SpellLook.impact({}, LORD_LIGHT, front, y, TILE_SIZE * 1.6)
            self.state, self.clock = "daze", DAZE_TIME
            Sound.at("lordHit", x, y, {reach = 1.5})
        end
    elseif self.state == "bolt" then
        if self.clock <= 0 then
            self.casting = nil
            local ox, oy = self:castOrigin()
            self.bolt.cooldownEnd = nil
            self.bolt:shoot(self, ox, oy, self.side, 0)
            self:rest()
        end
    elseif self.state == "call" then
        if self.clock <= 0 then
            self:callKnights()
            self:rest()
        end
    elseif self.clock <= 0 then
        self:rest()
    end

    -- He never leaves the hall
    if not self:inArena(x + vx * dt + (vx > 0 and 1 or -1) * self.width / 2) then
        vx, self.walking = 0, false
    end
    local _, vy = self.body:getLinearVelocity()
    self.body:setLinearVelocity(vx, vy)
    self:passThrough()
    if self.walking then
        self:footsteps(dt, "lordStep", self.state == "rush" and 0.2 or 0.45, {volume = self.state == "rush" and 1.6 or 1})
    end
    self:updateAnimation(dt, self.walking)
end


-- Animation
function KnightLord:burning()
    -- True from his sword going into the floor to the last of his fires
    return self.state == "fires" or self.state == "burnOne" or self.state == "firesTwo" or self.state == "burnTwo"
end


function KnightLord:lifted()
    -- Pixels(of the rig) his sword is still up before it goes into the floor for the fires
    if self.state ~= "fires" then
        return 0
    end
    local left = math.max(0, math.min(1, 1 - (FIRE_TELL[1] - self.clock) / PLANT_TIME))
    return PLANT_LIFT * left
end


function KnightLord:swordAngle()
    -- How far his sword is turned forward from straight up, in radians, so 0 is up and a quarter turn is level ahead
    if self.state == "raise" then
        return -0.7 * math.min(1, (RAISE_TIME - self.clock) / (RAISE_TIME * 0.5)) + 0.3
    elseif self.state == "again" then
        return SWING_FROM + SWING_TURN * math.max(0, self.clock / AGAIN_TIME * 2 - 1)
    elseif self.state == "crouch" then
        return -0.4
    elseif self.state == "leap" then
        -- Up on the way up, and down late in the fall, just before he lands
        local falling = LEAP_SPARE + LEAP_RISE - self.leapHang - self.clock
        return SWING_FROM + SWING_TURN * math.max(0, math.min(1, falling / self.leapSwing))
    elseif self.state == "land" then
        return SWING_FROM + SWING_TURN
    elseif self:burning() then
        return math.pi      -- Standing in the floor in front of him
    elseif self.state == "swing" then
        return SWING_FROM + SWING_TURN * (1 - math.max(0, self.clock) / SWING_TIME)
    elseif self.state == "daze" or self.state == "follow" then
        return SWING_FROM + SWING_TURN
    elseif self.state == "ready" or self.state == "rush" or self.state == "bolt" then
        return math.pi / 2
    elseif self.state == "call" or self.state == "wall" then
        return 0
    end
    return 0.5
end


function KnightLord:shoulder()
    -- Love position his arms turn around
    local x, y = self.body:getWorldCenter()
    return x + (self.leanX or 0) * LORD_SIZE, y + self.height / 2 + ((self.leanY or 0) - PLAYER_HEIGHT * 0.7) * LORD_SIZE
end


function KnightLord:blade()
    -- Love positions of the guard and the tip of his sword(the same place draw puts it)
    local x, y = self:shoulder()
    local arm, reach = self.holding or 0, self.anim.handLength * 0.85 * LORD_SIZE
    x, y = x - math.sin(arm) * reach, y + math.cos(arm) * reach
    local angle = self:swordAngle()
    local dx, dy = self.side * math.sin(angle), -math.cos(angle)
    local held = self:burning() and SWORD_POMMEL or SWORD_GRIP
    local from, to = (SWORD_GUARD - held) * ART_SCREEN * LORD_SIZE, (SWORD_TIP - held) * ART_SCREEN * LORD_SIZE
    if self:burning() then
        y = y - self:lifted() * LORD_SIZE
        to = math.max(from, math.min(to, self:floorY() - y))        -- What is in the floor doesnt show
    end
    return x + dx * from, y + dy * from, x + dx * to, y + dy * to
end


function KnightLord:charge()
    -- How much light is in his sword, 0 to 1. None while he is dazed
    local state = self.state
    if state == "raise" then
        return math.max(0, math.min(1, 1 - self.clock / RAISE_TIME))
    elseif state == "call" then
        return math.max(0, math.min(1, 1 - self.clock / CALL_TIME))
    elseif state == "again" then
        return 1 - math.max(0, self.clock) / AGAIN_TIME
    elseif state == "crouch" then
        return 1 - math.max(0, self.clock) / CROUCH_TIME
    elseif state == "fires" then
        return math.max(0, math.min(1, 1 - self.clock / FIRE_TELL[1]))
    elseif state == "swing" or state == "ready" or state == "rush" or state == "leap" or self:burning() then
        return 1
    elseif (state == "wall" or state == "bolt") and self.casting ~= nil then
        return math.min(1, self.casting.clock / self.casting.timeline.total)
    elseif state == "daze" or state == "follow" or state == "land" then
        return 0
    end
    return 0.12
end


function KnightLord:bodyPose()
    -- How his body should be now
    if self.state == "crouch" then
        return COIL
    elseif self.state == "leap" then
        return self.clock > LEAP_SPARE + LEAP_RISE - self.leapHang and ARCH or FOLD
    elseif self.state == "land" and self.clock > GET_UP then
        return STUCK
    end
    return STAND
end


function KnightLord:updateBend(dt)
    -- Eases his body to that pose, so nothing snaps whatever he does next
    local pose, left = self:bodyPose(), 0
    self.bend = self.bend or {lean = 0, front = 0, back = 0, ground = 1}
    for part, angle in pairs(self.bend) do
        self.bend[part] = pose[part] + (angle - pose[part]) * math.exp(-BEND_SPEED * dt)
        left = math.max(left, math.abs(self.bend[part] - STAND[part]))
    end
    self.leanX, self.leanY, self.turned = Humanoid.bend(self.anim, self.side, left > 0.01 and self.bend or nil)
end


function KnightLord:holdSword(right, left)
    -- Turns his arms, the angles are on the screen(0 points down), his back already turned them a little
    self.holding = right
    self.armPose.right_hand.rotation, self.armPose.left_hand.rotation = right - self.turned, left - self.turned
end


function KnightLord:updateAnimation(dt, walking)
    if self.anim == nil then
        return
    end
    self:face(self.side > 0 and "right" or "left")
    self:updateBend(dt)
    Zombie.updateAnimation(self, dt * (self.state == "rush" and 2.5 or 1), walking)
    -- Both hands on the sword. Bone angle 0 points down
    local arm = math.max(0.5, math.min(2.6, math.pi - self:swordAngle() - 0.5))
    local forward = -self.side
    if self:burning() then
        -- Both hands on the end of it, following it down
        arm = PLANT_ARM + self:lifted() / PLANT_LIFT * 0.7
        self:holdSword(forward * arm, forward * (arm - 0.05))
        return
    end
    self:holdSword(forward * arm, forward * (arm - 0.12))
end


function KnightLord:updateDying(dt)
    Zombie.updateDying(self, dt)
end


function KnightLord:die()
    local x, y = self.body:getWorldCenter()
    Boss.die(self)
    if self.anim ~= nil then
        Humanoid.bend(self.anim, self.side, nil)        -- He falls over straight(see Humanoid.tilt)
    end
    self.deathFeet = {x, y + self.height / 2}
    self.deathSide = -self.side
    for i, knight in ipairs(self.knights) do
        if knight.dying == nil and not knight.body:isDestroyed() then
            knight:die()        -- They fall with him
        end
    end
end


function KnightLord:draw()
    local x, y = self.body:getWorldCenter()
    local feet = self.deathFeet and self.deathFeet[2] or y + self.height / 2
    x = self.deathFeet and self.deathFeet[1] or x
    if self.poseStale then
        self.anim.actor:Update(0)
        self.poseStale = false
    end
    love.graphics.push("all")
    -- The rig is as big as a player, drawn bigger from the feet up
    love.graphics.translate(x, feet)
    love.graphics.scale(LORD_SIZE, LORD_SIZE)
    if self.dying == nil then
        if sword == nil then
            sword = artImage(findArt("creatures/greatsword.png") or ART_FOLDER .. "creatures/greatsword.png")
        end
        -- In his hands: at the end of the arms from the shoulders
        local arm = self.holding or 0
        local hx = (self.leanX or 0) - math.sin(arm) * self.anim.handLength * 0.85
        local hy = (self.leanY or 0) - PLAYER_HEIGHT * 0.7 + math.cos(arm) * self.anim.handLength * 0.85
        love.graphics.push()
        if self:burning() then
            -- Upright under his hands, only the part above the floor
            hy = hy - self:lifted()
            local length = math.max(1, math.min(sword:getWidth(), SWORD_POMMEL - hy / ART_SCREEN))
            planted = planted or love.graphics.newQuad(0, 0, 1, 1, sword:getDimensions())
            planted:setViewport(0, 0, length, sword:getHeight())
            love.graphics.translate(hx, hy)
            love.graphics.rotate(math.pi / 2)
            love.graphics.draw(sword, planted, 0, 0, 0, ART_SCREEN, ART_SCREEN, SWORD_POMMEL, sword:getHeight() / 2)
        else
            love.graphics.translate(hx, hy)
            love.graphics.scale(self.side, 1)
            love.graphics.rotate(self:swordAngle() - math.pi / 2)
            love.graphics.draw(sword, 0, 0, 0, ART_SCREEN, ART_SCREEN, SWORD_GRIP, sword:getHeight() / 2)
        end
        love.graphics.pop()
    end
    love.graphics.translate(-x, -feet)
    self.anim.actor:Draw()
    love.graphics.pop()
end


function KnightLord:drawTells()
    -- After the light(see Enemies:drawCasting)
    if self.dying ~= nil then
        return
    end
    local charge = self:charge()
    local x1, y1, x2, y2 = self:blade()
    if charge > 0 then
        SpellLook.beam(OATH, {x1, y1, x2, y2}, 2 + 6 * charge, 0.35 + 0.6 * charge)
    end
    if self.state == "swing" or self.state == "follow" then
        -- The cut, as far as it reaches
        local x, y = self:shoulder()
        local age = self.state == "follow" and math.min(1, 1 - self.clock / FOLLOW_TIME) or 0
        SpellLook.slash(OATH, x, y, self.side, LORD_CLEAVE_RANGE + PLAYER_WIDTH / 2, SWING_FROM, math.max(SWING_FROM + 0.05, self:swordAngle()), math.max(0, age))
    elseif self.state == "ready" or self.state == "rush" then
        local ready = self.state == "rush" and 1 or 1 - math.max(0, math.min(1, self.clock / RUSH_TELL))
        SpellLook.orb(LANCE, x2, y2, self.side, 0, 5 + 9 * ready, 0.4 + 0.5 * ready)
    elseif self.state == "leap" and self.spot ~= nil then
        -- Where he comes down
        SpellLook.column(OATH, self.spot, self.leapFloor or self:floorY(), LORD_LEAP_RANGE * 2, TILE_SIZE * 1.6, 0.6, 0.8)
    elseif self:burning() and self.spot ~= nil then
        -- A glow on the floor, then the fire
        local tell = self.state == "fires" and FIRE_TELL[1] or FIRE_TELL[2]
        local up = (self.state == "burnOne" or self.state == "burnTwo") and 1 or 0.12 + 0.16 * math.min(1, 1 - self.clock / tell)
        for i, x in ipairs(self:fireSpots()) do
            SpellLook.column(OATH, x, self:floorY(), LORD_FIRE_WIDTH, LORD_FIRE_HEIGHT, up)
        end
    elseif self.state == "call" then
        -- Where his knights come up
        for i = 1, 2 do
            SpellLook.column(OATH, self:knightSpot(i), self:floorY(), TILE_SIZE * 1.4, TILE_SIZE * 3, charge)
        end
    end
end


function KnightLord:light(add)
    -- His sword lights the hall, more the closer an attack is
    local x1, y1, x2, y2 = self:blade()
    add(x2, y2, LORD_LIGHT, 0.25 + 0.75 * self:charge())
    if self.dying == nil and (self.state == "burnOne" or self.state == "burnTwo") and self.spot ~= nil then
        for i, x in ipairs(self:fireSpots()) do
            add(x, self:floorY() - LORD_FIRE_HEIGHT / 3, LORD_LIGHT, 0.7)
        end
    end
end

return KnightLord
