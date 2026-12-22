local Enemy = require "entities.enemy"
local Entity = require "entities.entity"
local ManaBar = require "components.manaBar"
local MagicCircle = require "magic.magicCircle"
local Structures = require "world_utils.structures"

-- What every boss shares(see docs/game-design: Bosses, entities/unicorn, entities/magmaGolem): summoned at the altar of
-- its lair, it stays in its arena, leaves when the player dies or goes far from the altar, isnt saved, and opens its
-- lair when it is beaten. A boss is a list of states(self.state, self.clock the seconds left in it) its update goes through
-- Its class sets: displayName, arena and leash(tiles from its altar it stays within, and the player can go before it
-- leaves), leaveText, ringTime and runeTime(how slow its cast circles build), and adds stopAttacks to let go of
-- anything it is holding
local Boss = Enemy:new()
Boss.boss = true
Boss.loot = {}
Boss.arena = 18.5
Boss.leash = 45
Boss.ringTime, Boss.runeTime = 0.5, 0.25
Boss.deathTime = 1.2


function Boss:setup(width, height, density)
    -- The body and bars of a new boss, called by its class's new
    self.boss = true
    self.width, self.height = width, height
    self.hpBar.regen, self.hpBar.baseRegen = 0, 0
    self.manaBar = ManaBar(1000, 1000, 1000)    -- Its spells never run dry, the attack pattern paces them
    self.side = 1                   -- 1 facing right, -1 left
    self.state, self.clock = "rest", 0.8
    self.walkClock = 0
    self.lastAttack = nil

    self.body:setFixedRotation(true)
    self.body:setSleepingAllowed(false)
    self.fixture = love.physics.newFixture(self.body, love.physics.newRectangleShape(width, height), density or 3)
    self.fixture:setCategory(ENEMY_CATEGORY)
    self.fixture:setGroupIndex(-ENEMY_CATEGORY)
    self.fixture:setFriction(0.2)
    self.fixture:setUserData(self)
end


function Boss:netState()
    -- What it is doing, so a joined computer's copy shows the same frame
    local state = Enemy.netState(self)
    state.pose = {state = self.state, clock = self.clock, side = self.side, walking = self.walking == true}
    return state
end


function Boss:applyNetState(state)
    Enemy.applyNetState(self, state)
    local pose = state.pose
    if type(pose) == "table" and type(pose.state) == "string" and tonumber(pose.clock) then
        self.state, self.clock = pose.state, tonumber(pose.clock)
        self.side = pose.side == -1 and -1 or 1
        self.walking = pose.walking == true
    end
end


function Boss:remoteUpdate(dt)
    -- A copy's clocks run on between what the host says
    Enemy.remoteUpdate(self, dt)
    self.flashTime = math.max(0, (self.flashTime or 0) - dt)
    self.clock = self.clock - dt
    if self.walking then
        self.walkClock = self.walkClock + dt
    end
end


function Boss:isAwake()
    return true     -- A boss fight keeps its area loaded
end


function Boss:floorY()
    -- Love y of the floor under its feet
    local x, y = self.body:getWorldCenter()
    return y + self.height / 2
end


function Boss:inArena(x)
    -- True while a love x is inside its arena, around the altar that called it
    return self.altarX == nil or math.abs(x - self.altarX) <= self.arena * TILE_SIZE
end


function Boss:stopAttacks()
end


function Boss:leave()
    -- Gone, the altar can call it again
    self:stopAttacks()
    if uihandler ~= nil and self.leaveText ~= nil then
        uihandler:toast(self.leaveText, BOSS_COLOR)
    end
    self:destroy()
end


function Boss:fightOver(foe)
    -- It leaves when there is no fight: the player died or went far from its altar. True when it did
    local px, py = foe.body:getWorldCenter()
    if foe:isDead() or (self.altarX ~= nil and distance(px, py, self.altarX, self.altarY) > self.leash * TILE_SIZE) then
        self:leave()
        return true
    end
    return false
end


function Boss:startCast(spell, state, least)
    -- Its circle builds while it holds still(the tell), the attack goes off when the circle is done, after least
    -- seconds at the soonest
    self.casting = {spell = spell, timeline = MagicCircle.timeline(spell, self.ringTime, self.runeTime), clock = 0,
        ring = self.ringTime, rune = self.runeTime}
    self.state = state
    self.clock = math.max(self.casting.timeline.total, least or 0)
end


function Boss:pickAttack(options)
    -- Any attack that fits but the last one, unless it is the only one
    local others = {}
    for i, attack in ipairs(options) do
        if attack ~= self.lastAttack then
            table.insert(others, attack)
        end
    end
    local list = #others > 0 and others or options
    self.lastAttack = list[love.math.random(1, #list)]
    return self.lastAttack
end


function Boss:damage(damage, power, kind, source)
    if self.dying ~= nil then
        return
    end
    self.flashTime = HIT_FLASH_TIME
    self.lastHitTime = spells.time
    Entity.damage(self, damage, power, kind, source)
end


function Boss:die()
    self.dying = 0
    self.contactDamage = 0
    self.casting = nil
    self:stopAttacks()
    if self.lairId ~= nil then
        local x, y = self.body:getWorldCenter()
        Structures.bossDefeated(self.lairId, self.killedBy, x, y)
    end
    if uihandler ~= nil then
        uihandler:toast("The " .. self.displayName .. " is beaten", BOSS_COLOR)
    end
end


function Boss:updateDying(dt)
    if self.body:isActive() then
        self.body:setActive(false)
    end
    self.dying = self.dying + dt
    if self.dying >= self.deathTime then
        self:destroy()
    end
end


function Boss:destroy()
    self:stopAttacks()
    Enemy.destroy(self)
end

return Boss
