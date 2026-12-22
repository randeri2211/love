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
--   cleave: the sword goes up, then comes down on everyone in front of him. His back is safe
--   wall and rush: a cast circle, a wall of mana blocks comes up behind his player and he charges at it. Jump over him or
--     break the wall. Whatever stops him leaves him dazed for a moment
--   bolt: a cast circle, a big slow bullet along the hall
-- At half his health he calls a shield knight and a lancer, once. They leave with him
local KnightLord = Boss:new()
registerEntity("KnightLord", KnightLord)
KnightLord.entityName = "KnightLord"
KnightLord.displayName = "Knight Lord"
KnightLord.xpReward = LORD_XP
KnightLord.lootChoice = {"OathCore", "LancewoodRod", "LargeLancewoodRod", "BannerMote"}     -- See Boss:dropLoot
KnightLord.guides = {"Block"}       -- See Boss:giveGuides
KnightLord.arena, KnightLord.leash = LORD_ARENA, LORD_LEASH
KnightLord.ringTime, KnightLord.runeTime = 0.4, 0.2
KnightLord.leaveText = "The Knight Lord sits down again"
KnightLord.skin = "zombie"
KnightLord.ARMOR = "knightLord"     -- His own armor sheet, not an item

local REST_TIME = {0.6, 1.1}
local RAISE_TIME = 0.75
local SWING_TIME = 0.16
local RUSH_TELL = 0.35
local RUSH_TIME = 2.2
local DAZE_TIME = 1.3
local CALL_TIME = 1
local SWORD_GRIP = 14               -- Pixels of creatures/greatsword.png from its left end to the hand
local sword = nil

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
    lord.bolt = Spell:new("Bullet", {"Size", "Size", "Damage", "Repel", false, false})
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
    local x, y = self:castOrigin()
    return x + self.side * TILE_SIZE * 0.8, y - TILE_SIZE * 0.6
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
    local attack = self:pickAttack(near and {"cleave", "cleave", "wall"} or {"wall", "bolt"})
    if attack == "cleave" then
        self.state, self.clock = "raise", RAISE_TIME
    elseif attack == "wall" then
        self:startCast(self.wallSpell, "wall")
    else
        self:startCast(self.bolt, "bolt")
    end
end


function KnightLord:cleave()
    -- Everyone in front of him within the sword's reach
    local x, y = self.body:getWorldCenter()
    SpellLook.impact({}, {0.9, 0.85, 0.75}, x + self.side * LORD_CLEAVE_RANGE * 0.75, self:floorY() - 8, TILE_SIZE * 1.4)
    for i, player in ipairs(Players.alive()) do
        local px, py = player.body:getWorldCenter()
        local ahead = (px - x) * self.side
        if ahead > -player.width / 2 and ahead <= LORD_CLEAVE_RANGE + player.width / 2 and math.abs(py - y) <= self.height * 0.9 then
            player:meleeHit(self, LORD_CLEAVE_DAMAGE, CONTACT_KNOCKBACK * 1.6)
        end
    end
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
                spell = self.wallSpell, lifetime = LORD_WALL_TIME}, {__index = params})
            self.wallSpell:spawnVolley(self, cast, wx, y, self.side, 0)
        end
    end
end


function KnightLord:callKnights()
    -- One on each side of him, a pair like his others. They guard no structure, so they dont count as its guards
    local x = self.body:getWorldCenter()
    for i, name in ipairs({"ShieldKnight", "LanceKnight"}) do
        local kx = x + self.side * (i == 1 and 2.5 or -2) * TILE_SIZE
        if not self:inArena(kx) then
            kx = x
        end
        local knight = ENTITY_REGISTRY[name]:new(kx, self:floorY() - PLAYER_HEIGHT / 2 - 2)
        Levels.setLevel(knight, Levels.roll(self.guardLevel or CASTLE_LEVEL, CASTLE_LEVEL), knight.build)
        knight:rollGear()
        knight.spawned = true       -- Not saved, like him
        map.enemies:addEnemy(knight)
        knight:update(0)
        table.insert(self.knights, knight)
        SpellLook.impact({}, BOSS_COLOR, kx, self:floorY() - TILE_SIZE, TILE_SIZE * 1.5)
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
    self.clock = time or REST_TIME[1] + love.math.random() * (REST_TIME[2] - REST_TIME[1])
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
    local vx = self.movement.pushX or 0
    self.walking = false
    if self.state == "rest" then
        self:turnTo(foe)
        if math.abs(px - x) > LORD_CLEAVE_RANGE * 0.7 then
            vx, self.walking = vx + self.side * self.movement.maxSpeed, true
        end
        if self.clock <= 0 then
            self:nextAttack(foe)
        end
    elseif self.state == "raise" then
        if self.clock <= 0 then
            self.state, self.clock = "swing", SWING_TIME
            Sound.at("swing", self.body:getX(), self.body:getY(), {pitch = 0.75})
        end
    elseif self.state == "swing" then
        if self.clock <= 0 then
            self:cleave()
            self.state, self.clock = "daze", 0.5
        end
    elseif self.state == "wall" then
        if self.clock <= 0 then
            self.casting = nil
            self:raiseWall(foe)
            self.state, self.clock = "ready", RUSH_TELL
        end
    elseif self.state == "ready" then
        if self.clock <= 0 then
            self.contactDamage = LORD_RUSH_DAMAGE
            self.state, self.clock = "rush", RUSH_TIME
        end
    elseif self.state == "rush" then
        vx, self.walking = self.side * LORD_RUSH_SPEED, true
        local front = x + self.side * (self.width / 2 + 6)
        if self.clock <= 0 or map:solidAt(front, y) ~= nil or map:solidAt(front, self:floorY() - TILE_SIZE / 2) ~= nil
            or not self:inArena(front) then
            vx, self.walking = 0, false
            self:stopAttacks()
            self.state, self.clock = "daze", DAZE_TIME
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
    self:updateAnimation(dt, self.walking)
end


-- Animation
function KnightLord:swordAngle()
    -- How far his sword is turned forward from straight up, in radians, so 0 is up and a quarter turn is level ahead
    if self.state == "raise" then
        return -0.7 * math.min(1, (RAISE_TIME - self.clock) / (RAISE_TIME * 0.5)) + 0.3
    elseif self.state == "swing" then
        return -0.4 + 2.5 * (1 - math.max(0, self.clock) / SWING_TIME)
    elseif self.state == "daze" then
        return 2.1
    elseif self.state == "ready" or self.state == "rush" then
        return math.pi / 2
    elseif self.state == "call" or self.state == "wall" then
        return 0
    end
    return 0.5
end


function KnightLord:updateAnimation(dt, walking)
    if self.anim == nil then
        return
    end
    self:face(self.side > 0 and "right" or "left")
    Zombie.updateAnimation(self, dt * (self.state == "rush" and 2.5 or 1), walking)
    -- Both hands on the sword. Bone angle 0 points down
    local arm = math.max(0.5, math.min(2.6, math.pi - self:swordAngle() - 0.5))
    local forward = -self.side
    self.armPose.right_hand.rotation = forward * arm
    self.armPose.left_hand.rotation = forward * (arm - 0.12)
end


function KnightLord:updateDying(dt)
    Zombie.updateDying(self, dt)
end


function KnightLord:die()
    local x, y = self.body:getWorldCenter()
    Boss.die(self)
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
        local arm = self.armPose.right_hand.rotation
        local hx = -math.sin(arm) * self.anim.handLength * 0.85
        local hy = -PLAYER_HEIGHT * 0.7 + math.cos(arm) * self.anim.handLength * 0.85
        love.graphics.push()
        love.graphics.translate(hx, hy)
        love.graphics.scale(self.side, 1)
        love.graphics.rotate(self:swordAngle() - math.pi / 2)
        love.graphics.draw(sword, 0, 0, 0, ART_SCREEN, ART_SCREEN, SWORD_GRIP, sword:getHeight() / 2)
        love.graphics.pop()
    end
    love.graphics.translate(-x, -feet)
    self.anim.actor:Draw()
    love.graphics.pop()
end

return KnightLord
