local Movement = require "components.movement"
local Players = require "entities.players"
local HPBar = require "components.hpBar"
local Stats = require "components.stats.stats"
local CombatStats = require "components.stats.combatStats"
local Statuses = require "magic.statuses"
local ManaBar = require "components.manaBar"
local Levels = require "components.stats.levels"
local GearEvents = require "magic.gearEvents"
local Sound = require "world_utils.sound"

local Entity = {}
Entity.voice = "enemy"      -- What it sounds like hurt and killed(see Entity:hurtSound)

function Entity:new(x, y, maxHP)
    local entity = {}
    setmetatable(entity,self)
    self.__index = self

    entity.type = "Entity"
    if x == nil then
        return entity
    end

    entity.hpBar = HPBar(maxHP, maxHP, BASE_HP_REGEN)
    entity.manaBar = ManaBar(BASE_MANA, BASE_MANA, BASE_MANA_REGEN)
    entity.movement = Movement(BASE_MOVE_SPEED, BASE_JUMP_HEIGHT)
    entity.stats = Stats()
    entity.statsDirty = true    -- Calculate combat stats on the first update
    entity.body = love.physics.newBody(p_world, x, y, "dynamic")

    return entity
end

function Entity:update(dt)
    self:updateMire()
    -- Recalculate combat stats only when a stat changed
    if self.statsDirty then
        self.combatStats = CombatStats(self)
        self.statsDirty = false
    end
    self:regen(dt)
    Statuses.update(self, dt)       -- Burning, frozen, poisoned(see magic/statuses)

    -- Horizontal knockback fades out(old saves dont have pushX)
    local pushX = self.movement.pushX or 0
    pushX = pushX * math.exp(-PUSH_DECAY * dt)
    if math.abs(pushX) < 1 then
        pushX = 0
    end
    self.movement.pushX = pushX

    -- Terminal velocity for gravity only: above MAX_FALL_SPEED the speed gravity added this step is taken back,
    -- so spells and effects can still push an entity into a faster fall, gravity just wont speed it up further
    if self.body ~= nil and not self.body:isDestroyed() then
        local vx, vy = self.body:getLinearVelocity()
        if vy > MAX_FALL_SPEED then
            local gravityAdded = GRAVITY * self.body:getGravityScale() * dt
            self.body:setLinearVelocity(vx, math.max(MAX_FALL_SPEED, vy - gravityAdded))
        end
    end
end

function Entity:updateMire()
    -- What its feet are in: a block with a mire(bog, see blocks/bogBlock) slows it and lowers its jumps, the combat stats
    -- apply it. Every computer does this for its own player, the host for the rest. Fliers and bosses are mireProof
    local mire = nil
    if not self.mireProof and self.height ~= nil and map ~= nil and self.body ~= nil and not self.body:isDestroyed() then
        local x, y = self.body:getWorldCenter()
        local block = map:blockAt(x, y + self.height / 2 - 2)
        mire = block ~= nil and block.mire or nil
        if mire ~= nil and self.perk ~= nil and self:perk("sureFooted") then
            mire = nil
        end
    end
    if mire ~= self.mire then
        self.mire = mire
        self.statsDirty = true
    end
end


function Entity:push(vx, vy)
    -- Knockback, vertical goes straight into the body and gravity slows it,
    -- horizontal goes into the movement component since movement code sets the horizontal velocity every frame
    self.movement.pushX = (self.movement.pushX or 0) + vx
    local x, y = self.body:getLinearVelocity()
    self.body:setLinearVelocity(x, y + vy)
    if self.onPush ~= nil then
        self:onPush(vx, vy)     -- A joined player moves itself, so its computer is told(see network/stateSync)
    end
end

function Entity:addStat(stat, amount)
    -- Changes a stat(negative amounts allowed) and marks combat stats for recalculation
    self.stats[stat] = self.stats[stat] + amount
    self.statsDirty = true
end

function Entity:prepSave()
    -- Prep the x and y values for saving(easier than trying to save the box and whatever user data)
    self.x, self.y = self.body:getWorldCenter()
end

function Entity:regen(dt)
    if self.hpBar ~= nil and self.hpBar.regen ~= 0 then
        self.hpBar.currentHP = math.min(self.hpBar.currentHP + self.hpBar.regen * dt,self.hpBar.maxHP)
    end

    if self.manaBar ~= nil and self.manaBar.manaRegen ~= 0 then
        self.manaBar.currentMana = math.min(self.manaBar.currentMana + self.manaBar.manaRegen * dt,self.manaBar.maxMana)
    end
end

function Entity:killer(source)
    -- The player a death counts for: the one whose hit killed it, the one who placed the turret that killed it, or for
    -- a hit with no known source(a burn, poison or lightning chain) the last player that hit it(see lastHitBy),
    -- else the nearest
    -- Nobody when another enemy's spell killed it
    if Players.isPlayer(source) then
        return source
    end
    if source ~= nil and source.alliedWithPlayer == true and Players.isPlayer(source.owner) then
        return source.owner     -- A turret's kill counts for the player who placed it
    end
    if source == nil or source.alliedWithPlayer == true then
        if self.lastHitBy ~= nil and Players.isPlayer(self.lastHitBy) then
            return self.lastHitBy
        end
        local x, y = 0, 0
        if self.body ~= nil then
            x, y = self.body:getWorldCenter()
        end
        return Players.nearest(x, y) or Players.all[1]
    end
    return nil
end

function Entity:damage(damage, power, kind, source)
    -- kind is the element of the damage(nil for plain damage), armor blocks plain damage and resistances their element
    -- power is only for blocks(their hardness), source is who hit it when that is known(a spell's caster)
    -- Dying entities dont take more hits
    if self.dying then
        return
    end
    if Players.isPlayer(source) then
        self.lastHitBy = source     -- Who gets the kill if a burn or poison finishes it(see killer)
    end
    self.hpBar.currentHP = self.hpBar.currentHP - damage * (1 - self:damageReduction(kind))
    self:selfHit()
    self:hurtSound()
    if self.hpBar.currentHP <= 0 then
        if self.dropLoot ~= nil then
            self:dropLoot()
        end
        Statuses.died(self)     -- A wildfire burn passes on
        -- Enemies that give experience give it only to the player that killed them, more the higher their level,
        -- and count as its kill for its gear(see magic/gearEvents)
        local killer = self:killer(source)
        self.killedBy = killer      -- A boss tells its lair who beat it(see Unicorn:die)
        if self.xpReward ~= nil and killer ~= nil then
            Levels.gain(killer, self.xpReward * (self.level or 1))
            GearEvents.fire(killer, "kill", {target = self})
        end
        -- A structure's guard counts toward clearing it, the one who kills the last guard clears it
        if self.structureId ~= nil then
            require("world_utils.structures").guardDied(self, killer)
        end
        self:die()
    end
end

function Entity:hurtSound()
    -- Hurt or killed. voice picks the sounds: <voice>Hurt and <voice>Die
    -- Not for every tick of a burn or a held laser, but always when it dies
    local dead = self.hpBar.currentHP <= 0
    local now = love.timer.getTime()
    if self.body == nil or (not dead and now < (self.quietUntil or 0)) then
        return
    end
    self.quietUntil = now + HURT_SOUND_GAP
    local x, y = self.body:getWorldCenter()
    Sound.at(self.voice .. (dead and "Die" or "Hurt"), x, y, {reach = self.boss and dead and 2 or nil})
end

function Entity:touchDamage()
    -- What its touch hits for(zombies), Strength makes it stronger
    local touch = self.contactDamage or 0
    return touch * (self.combatStats and self.combatStats.touchScale or 1)
end

function Entity:selfBuff(key)
    -- Product of a buff over every Self spell active on this entity(haste, lightness), 1 without any
    local value = 1
    for effect in pairs(self.selfEffects or {}) do
        value = value * effect[key]
    end
    return value
end

function Entity:damageReduction(kind)
    -- Part of incoming damage its armor blocks, or its resistance to the element of the damage
    -- Brittle takes some of it off(see magic/reactions), below 0 it takes more damage
    local combat = self.combatStats
    local brittle = Statuses.brittle(self)
    if combat == nil then
        return -brittle
    end
    if kind ~= nil then
        return (combat.resistReduction[kind] or 0) - brittle
    end
    return (combat.damageReduction or 0) - brittle
end

function Entity:gravityScale()
    -- How strongly gravity pulls it, from its combat stats(Self spells can make it lighter)
    return self.combatStats and self.combatStats.gravityScale or 1
end

function Entity:selfHit()
    -- Tells the Self spells on this entity it was hurt, their onHit children fire
    for effect in pairs(self.selfEffects or {}) do
        effect:casterHit()
    end
end

function Entity:isDead()
    return self.dying ~= nil and self.dying ~= false or self.body == nil or self.body:isDestroyed()
end

function Entity:die()
    -- Entities with a death animation override this, by default they are just removed
    self:destroy()
end

function Entity:destroy()
    self.body:destroy()
end

function Entity:applyStats()

end

function Entity:isFixture(fixture)
end

return Entity