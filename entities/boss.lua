local Enemy = require "entities.enemy"
local Entity = require "entities.entity"
local ManaBar = require "components.manaBar"
local MagicCircle = require "magic.magicCircle"
local Structures = require "world_utils.structures"
local Players = require "entities.players"
local Popups = require "world_utils.popups"
local Knowledge = require "magic.knowledge"
local Sound = require "world_utils.sound"

-- What every boss shares(see docs/game-design: Bosses, entities/unicorn, entities/magmaGolem): summoned at the altar of
-- its lair, it stays in its arena, leaves when the player dies or goes far from the altar, isnt saved, and opens its
-- lair when it is beaten. A boss is a list of states(self.state, self.clock the seconds left in it) its update goes through
-- Its class sets: displayName, arena and leash(tiles from its altar it stays within, and the player can go before it
-- leaves), lootChoice(its set of wand parts, see dropLoot), guides(the runes it gives the tracing guide of, see giveGuides), leaveText, ringTime and runeTime(how slow its cast circles build), and adds stopAttacks to let go of
-- anything it is holding
local Boss = Enemy:new()
Boss.voice = "boss"
Boss.tellSound = "bossCast"      -- Before an attack(see startCast), each boss its own, a spell can have another. What it fires has castSound on the spell
Boss.boss = true
Boss.scales = false
Boss.mireProof = true       -- Bog doesnt slow it(see Entity:updateMire)
Boss.loot = {}
Boss.arena = 18.5
Boss.leash = 45
Boss.ringTime, Boss.runeTime = 0.5, 0.25
Boss.deathTime = 1.2
Boss.lowRest = 1            -- See restTime
Boss.pushed = 1             -- Part of a knockback it takes, less for heavy ones(see push)
Boss.flies = false          -- One in the air is shoved up and down too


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
    -- The bottom corners are cut: a sharp one catches on the seams between the floor's hitboxes and holds it in place
    local w, h, cut = width / 2, height / 2, TILE_SIZE / 5
    local shape = love.physics.newPolygonShape(-w, -h, w, -h, w, h - cut, w - cut, h, -w + cut, h, -w, h - cut)
    self.fixture = love.physics.newFixture(self.body, shape, density or 3)
    self.fixture:setCategory(ENEMY_CATEGORY)
    self.fixture:setGroupIndex(-ENEMY_CATEGORY)
    self.fixture:setFriction(0.2)
    self.fixture:setUserData(self)
end


function Boss:restTime(time)
    -- A rest between attacks, shorter the lower its health is under half, down to lowRest of the time when it is almost dead
    local health = self.hpBar.currentHP / self.hpBar.maxHP
    return time * (self.lowRest + (1 - self.lowRest) * math.max(0, math.min(1, health / 0.5)))
end


function Boss:push(vx, vy)
    -- Knockback by its weight, never faster than BOSS_PUSH_CAP
    local function capped(speed)
        return math.max(-BOSS_PUSH_CAP, math.min(BOSS_PUSH_CAP, speed))
    end
    self.movement.pushX = capped((self.movement.pushX or 0) + vx * self.pushed)
    if self.flies then
        self.pushY = capped((self.pushY or 0) + vy * self.pushed)
    else
        local x, y = self.body:getLinearVelocity()
        self.body:setLinearVelocity(x, y + vy * self.pushed)
    end
end


function Boss:shove(dt)
    -- The speed a knockback gives it now, to add to its own. Not out of its arena
    self.pushY = (self.pushY or 0) * math.exp(-PUSH_DECAY * dt)
    local push = self.movement.pushX or 0
    local x = self.body:getWorldCenter()
    local out = self.altarX ~= nil and push * (x - self.altarX) > 0
    if out and not self:inArena(x + (push > 0 and 1 or -1) * (self.width / 2 + 6)) then
        push = 0
    end
    return push, self.pushY
end


function Boss:runSpeed(speed)
    -- A run(a charge, a dash) at speed: hits from the front slow it down, to half at most, so it always arrives
    local push = self.movement.pushX or 0
    if push * speed >= 0 then
        return speed
    end
    local slowed = math.min(math.abs(push), math.abs(speed) / 2)
    return speed > 0 and speed - slowed or speed + slowed
end


function Boss:runThrough(damage, knockback, reaches)
    -- Hits everyone its body runs through(or that reaches(self, player) says it reaches), once a run: a run starts with
    -- self.rushed = {}
    local x, y = self.body:getWorldCenter()
    for i, player in ipairs(Players.alive()) do
        local px, py = player.body:getWorldCenter()
        local touched = math.abs(px - x) <= (self.width + player.width) / 2 + 4
            and math.abs(py - y) <= (self.height + player.height) / 2
        if not self.rushed[player] and (touched or (reaches ~= nil and reaches(self, player))) then
            self.rushed[player] = player:meleeHit(self, damage, knockback)
        end
    end
end


function Boss:passThrough()
    -- Players dont hold it up while it runs(runStates on its class), nor get carried along and hit again and again
    -- By its state, so a joined computer's copy does it too
    local passes = self.runStates ~= nil and self.runStates[self.state] == true and self.dying == nil
    if passes ~= (self.passes or false) then
        self.passes = passes
        if passes then
            self.fixture:setMask(PLAYER_CATEGORY)
        else
            self.fixture:setMask()
        end
    end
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
    self:passThrough()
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


function Boss:footsteps(dt, name, every, options)
    -- A step every so many seconds while it is called, the first at once after standing still
    self.stepClock = (self.stepClock or 0) - dt
    if spells.time - (self.steppedAt or -1) > every + 0.1 then
        self.stepClock = 0
    end
    if self.stepClock <= 0 then
        self.stepClock, self.steppedAt = every, spells.time
        Sound.at(name, self.body:getX(), self:floorY(), options)
    end
end


function Boss:startCast(spell, state, least)
    -- Its circle builds while it holds still(the tell), the attack goes off when the circle is done, after least
    -- seconds at the soonest
    local x, y = self.body:getWorldCenter()
    Sound.at(spell.tellSound or self.tellSound, x, y, {reach = 1.5})
    self.casting = {spell = spell, timeline = MagicCircle.timeline(spell, self.ringTime, self.runeTime), clock = 0,
        ring = self.ringTime, rune = self.runeTime}
    self.state = state
    self.clock = math.max(self.casting.timeline.total, least or 0)
end


function Boss.arc(dx, dy, speed, gravity)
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
    self:giveGuides()
end


function Boss:giveGuides()
    -- The tracing guides of its runes(see magic/knowledge) to every player in the fight that misses any
    for i, player in ipairs(Players.all) do
        if self:wasFoughtBy(player) then
            local new = 0
            for j, name in ipairs(self.guides or {}) do
                if Knowledge.unlockGuide(player.knowledge, name) then
                    new = new + 1
                end
            end
            if new > 0 then
                local text = Knowledge.guideText(new)
                local x, y = player.body:getWorldCenter()
                Popups.add(text, x, y - PLAYER_HEIGHT * 1.3, BOSS_COLOR)     -- Shows on every computer
                if uihandler ~= nil and player == Players.localPlayer then
                    uihandler:toast("You got " .. text .. ", see the grimoire", BOSS_COLOR)
                end
            end
        end
    end
end


-- What each part of a boss's set counts as when it is rolled: a wand rod and a staff rod are one kind, so a set with
-- both doesnt drop rods twice as often
local LOOT_KINDS = {core = "core", rod = "rod", largeRod = "rod", mote = "mote"}


function Boss.lootKinds(choice)
    -- A boss's set by kind: a list of {kind, items}, in the order the set names them
    local kinds, byKind = {}, {}
    for i, item in ipairs(choice or {}) do
        local part = ITEM_REGISTRY[item] and ITEM_REGISTRY[item].part
        local kind = part and LOOT_KINDS[part.kind] or item
        if byKind[kind] == nil then
            byKind[kind] = {kind = kind, items = {}}
            table.insert(kinds, byKind[kind])
        end
        table.insert(byKind[kind].items, item)
    end
    return kinds
end


function Boss:rollLoot(player)
    -- One part of its set: every kind as likely, then one of that kind. A player's first win against it is always its
    -- core(player.bossCores, saved), so nobody is kept from what only that core digs by bad luck
    local kinds = Boss.lootKinds(self.lootChoice)
    if #kinds == 0 then
        return nil
    end
    local pick = kinds[love.math.random(#kinds)]
    if player ~= nil and not player.bossCores[self.entityName] then
        for i, kind in ipairs(kinds) do
            if kind.kind == "core" then
                pick = kind
                player.bossCores[self.entityName] = true
            end
        end
    end
    return pick.items[love.math.random(#pick.items)]
end


function Boss:wasFoughtBy(player)
    -- True for a player that gets a share of its loot: near its altar when it dies, fallen or not
    local x, y = self.body:getWorldCenter()
    local px, py = player.body:getWorldCenter()
    return distance(px, py, self.altarX or x, self.altarY or y) <= self.leash * TILE_SIZE
end


function Boss:dropLoot()
    -- One part of its set for every player in the fight, straight into the bag so nobody has to race for it
    -- On the ground at their feet when their bag is full, or where it fell when nobody is near
    local given = false
    for i, player in ipairs(Players.all) do
        if self:wasFoughtBy(player) then
            local item = self:rollLoot(player)
            given = true
            if item ~= nil then
                local px, py = player.body:getWorldCenter()
                Popups.add(ITEM_REGISTRY[item].displayName, px, py - PLAYER_HEIGHT * 0.7, BOSS_COLOR)    -- Shows on every computer
                if not map.drops:collect({item = item, count = 1}, player) then
                    map.drops:spawn(item, 1, px, py)
                end
            end
        end
    end
    local item = not given and self:rollLoot() or nil
    if item ~= nil then
        local x, y = self.body:getWorldCenter()
        map.drops:spawn(item, 1, x, y)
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
