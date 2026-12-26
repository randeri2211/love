local Entity = require "entities.entity"
local Players = require "entities.players"
local EnemyCasting = require "magic.enemyCasting"

local Enemy = Entity:new()
registerEntity("Enemy",Enemy)
-- What it drops when it dies: {item, min, max, chance(0-1, 1 when left out)} per entry, rolled one by one
Enemy.loot = {}
-- Elemental enemies: resistances = {Fire = 20} blocks that element like armor(below 0 is a weakness),
-- contactElement makes its touch deal that element, contactElements(Elements.valuesFor) leaves statuses on the player
Enemy.resistances = nil
Enemy.contactElement = nil
Enemy.contactElements = nil
Enemy.passive = false       -- A creature that never attacks, only the wiki reads it so far(see tools/wiki)
Enemy.climb = ENEMY_CLIMB   -- Blocks high it can jump up
Enemy.scales = true         -- Its level makes it tougher and hit harder past its stat points(see CombatStats), not a boss

function Enemy:new(x, y)
    -- Enemy Attributes
    local enemy = Entity:new(x, y, 20)
    setmetatable(enemy,self)
    self.__index = self

    if x == nil or y == nil then
        return enemy
    end
    print("enemy")
    enemy.radius = 50
    enemy.height = enemy.radius * 2
    enemy.hpBar.regen = 1   -- Enemies do not regen health by default?
    enemy.hpBar.baseRegen = enemy.hpBar.regen     -- What stat changes start from(see CombatStats)
    enemy.name = "Enemy"
    enemy.lastPos = {x, y}

    enemy.shape = love.physics.newCircleShape(enemy.radius)
    enemy.fixture = love.physics.newFixture(enemy.body, enemy.shape, 1)
    enemy.fixture:setCategory(ENEMY_CATEGORY)
    enemy.fixture:setGroupIndex(-ENEMY_CATEGORY)
    enemy.fixture:setUserData(enemy)    -- Contacts find the enemy straight from its fixture
    
    -- Enemy Init
    enemy.body:setGravityScale(1)
    enemy.body:setSleepingAllowed(false)
    return enemy
end

-- Across the network(see network/entitySync): the host sends what an enemy looks like a few times a second, and a
-- joined computer shows a copy that moves and animates from that but never thinks, moves itself or deals damage
-- An enemy type with more to show(an attack swing) adds its own fields to netState and reads them in applyNetState
function Enemy:netState()
    -- What a copy needs to look like this enemy now
    return {
        facing = self.facing, flash = (self.flashTime or 0) > 0, level = self.level,
        hp = self.hpBar.currentHP, maxHp = self.hpBar.maxHP,
        casting = EnemyCasting.netState(self),      -- The circle it is building
    }
end


function Enemy:applyNetState(state)
    -- A copy takes on what the host sent(position and speed are set by the caller)
    if type(state.facing) == "string" and self.face ~= nil then
        self:face(state.facing)
    end
    if state.flash == true then
        self.flashTime = HIT_FLASH_TIME
    end
    EnemyCasting.applyNetState(self, state.casting)
    self.level = tonumber(state.level) or self.level
    self.hpBar.currentHP = tonumber(state.hp) or self.hpBar.currentHP
    self.hpBar.maxHP = tonumber(state.maxHp) or self.hpBar.maxHP
end


function Enemy:remoteUpdate(dt)
    -- A copy each step: only its animation, walking while it moves, and the circle it is building
    EnemyCasting.remoteUpdate(self, dt)
    if self.updateAnimation ~= nil then
        local vx = self.body:getLinearVelocity()
        self:updateAnimation(dt, math.abs(vx) > 1)
    end
end


-- Enemy Functions
function Enemy:dropLoot()
    -- Rolls the loot table, every entry that comes up drops min to max of its item where the enemy died
    local x, y = self.body:getWorldCenter()
    for i, entry in ipairs(self.loot) do
        if love.math.random() < (entry.chance or 1) then
            map.drops:spawn(entry.item, love.math.random(entry.min or 1, entry.max or entry.min or 1), x, y)
        end
    end
end


function Enemy:draw()
    local x, y = self.body:getWorldCenter()
    love.graphics.circle("fill",x, y,self.radius)
end

function Enemy:move(x, y)
    self.body:setLinearVelocity(x, y)
end    


function Enemy:load(enemyTable)
    -- Loads the enemy from a loaded table
    self.hpBar = enemyTable.hpBar
    self.radius = enemyTable.radius
    self.statsDirty = true  -- Recalculate combat stats with the loaded values
end

function Enemy:wakeUp()
    if self.body:isAwake() == false then
        self.body:wakeUp()
    end
end


function Enemy:isFixture(fixture)
    return fixture == self.fixture
end

function Enemy:destroy()
    Entity.destroy(self)
    map:releaseHitboxes(self)
    map.enemies:removeEnemy(self)
end


function Enemy:stepUp(side)
    -- The jump(an upward speed) to get on top of what is in front of its feet on that side(1 right, -1 left): stronger the
    -- higher it is, up to climb blocks. nil with nothing in the way, a wall too high or no room for it on top
    local x, y = self.body:getWorldCenter()
    local frontX, feetY = x + side * (self.width / 2 + 4), y + self.height / 2 - 4
    if not self.grounded or not map:solidAt(frontX, feetY) then
        return nil
    end
    for high = 1, self.climb do
        if not map:solidAt(frontX, feetY - TILE_SIZE * high) and not map:solidAt(frontX, feetY - TILE_SIZE * (high + 1)) then
            if high == 1 then
                return -self.movement.jumpHeight
            end
            -- Bog doesnt hold it back here, or it would never get out of a pool with a high bank
            local rise = 2 * GRAVITY * math.max(0.1, self:gravityScale()) * (high + 0.6) * TILE_SIZE
            return -math.max(self.movement.jumpHeight, math.sqrt(rise))
        end
    end
    return nil
end


function Enemy:notices(dx, dy)
    -- True when a player this far away is close enough to go after(on the screen with it, see ENEMY_SIGHT)
    -- Walls dont matter here, the ones that need a clear line check it themselves
    -- One of the night hunts: it knows where the player is from anywhere(see Spawner.tryAt)
    return self.hunts == true or (math.abs(dx) <= ENEMY_SIGHT[1] and math.abs(dy) <= ENEMY_SIGHT[2])
end


function Enemy:alerted()
    -- Hit a moment ago, so it goes after its player from any distance instead of standing there being shot
    return self.lastHitTime ~= nil and spells.time - self.lastHitTime < ENEMY_AWAKE_TIME
end


function Enemy:isAwake()
    -- Something is happening to it: a Self spell is on it, it was hit a moment ago, or it is still flying from that
    if next(self.selfEffects or {}) ~= nil then
        return true
    end
    if self.lastHitTime ~= nil and spells.time - self.lastHitTime < ENEMY_AWAKE_TIME then
        return true
    end
    return self.awake == true and not self.grounded
end


function Enemy:keepLoaded()
    -- Blocks only have hitboxes around the player, an awake enemy keeps an area of its own so it can fly and land anywhere
    -- Once nothing is happening and it is on the ground it lets go of it, and freezes there if the player is far
    -- Returns true when it can move this frame
    local x, y = self.body:getWorldCenter()
    local mx, my = loveToMap(math.floor(x / TILE_SIZE) * TILE_SIZE, math.floor(y / TILE_SIZE) * TILE_SIZE)
    self.awake = self:isAwake()
    if self.awake then
        local r = ENEMY_LOAD_RADIUS
        map:updateHitboxes(mx - r, my - r, mx + r, my + r, self)
    else
        map:releaseHitboxes(self)
    end
    local active = map:inHitboxWindow(mx, my)
    if self.body:isActive() ~= active then
        self.body:setActive(active)
    end
    return active
end

function Enemy:hitManaBlocks(dt)
    -- Its touch hurts mana blocks it pushes against like it hurts the player, once per CONTACT_IMMUNITY_TIME,
    -- setting off their onHit(see ManaBlock:damage), the damage scaled down like a spell hitting terrain
    self.blockHitTime = math.max(0, (self.blockHitTime or 0) - dt)
    if (self.contactDamage or 0) <= 0 or self.blockHitTime > 0 then
        return
    end
    for i, contact in ipairs(self.body:getContacts()) do
        if contact:isTouching() then
            local a, b = contact:getFixtures()
            local other = a:getBody() == self.body and b or a
            local block = other:getUserData()
            if block ~= nil and block.name == "ManaBlock" then
                block:damage(self:touchDamage() * MANA_BLOCK_CONTACT_SCALE, self.contactDamage, self)
                self.blockHitTime = CONTACT_IMMUNITY_TIME
                if self.onMeleeHit ~= nil then
                    self:onMeleeHit(block)
                end
                return
            end
        end
    end
end

function Enemy:foe()
    -- The player this enemy is after, or a bound automaton that guards(not for a boss): the nearest living one, looked for
    -- again every ENEMY_RETARGET_TIME and as soon as it dies or leaves, so it doesnt flip between two every frame
    -- With nobody alive it keeps the one it had(enemies already wait over a dead player, see each enemy's update)
    local foe = self.foePlayer
    local now = love.timer.getTime()
    if foe == nil or foe:isDead() or now >= (self.retargetAt or 0) or not (foe.automaton or Players.isPlayer(foe)) then
        local x, y = self.body:getWorldCenter()
        local nearest, d = Players.nearest(x, y)
        if not self.boss then
            local guard, guardD = map.automatons:nearestGuard(x, y)
            if guard ~= nil and guardD < (d or math.huge) then
                nearest = guard
            end
        end
        if nearest ~= nil then
            foe = nearest
        elseif foe == nil or not Players.isPlayer(foe) then
            foe = Players.all[1]
        end
        self.foePlayer = foe
        self.retargetAt = now + ENEMY_RETARGET_TIME
    end
    return foe
end


function Enemy:update(dt)
    local foe = self:foe()     -- The player it is after(see Enemy:foe)
    Entity.update(self,dt)
    groundRay(self)
    local vx, vy = self.body:getLinearVelocity()
    local px, py = foe.body:getWorldCenter()
    local x, y = self.body:getWorldCenter()
    
    if px - x > 0 then
        vx = self.movement.maxSpeed
    else
        vx = -self.movement.maxSpeed
    end

    if (y - py > TILE_SIZE * 2 and self.grounded) or -- Player too high and can jump
    x == self.lastPos[1] then                        -- Havent moved,might be stuck on a block
        vy = -self.movement.jumpHeight
    end

    self.body:setLinearVelocity(vx, vy)

    self.lastPos = {x, y}


end

return Enemy