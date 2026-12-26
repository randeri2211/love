local Zombie = require "entities.zombie"
local Entity = require "entities.entity"
local Movement = require "components.movement"
local Humanoid = require "animations.humanoid"
local Players = require "entities.players"
local Popups = require "world_utils.popups"
local Lance = require "animations.lance"
local Sound = require "world_utils.sound"

-- The zombie knights of a castle(see structures/knightCastle), in full iron armor and fighting in pairs:
--   ShieldKnight: walks in front behind a raised shield that stops most of a hit coming at it(see shielded). It turns
--     slowly, and lowers the shield to bash, so it is hurt from behind, from above, by areas and burns, or around a bash
--   LanceKnight: stays behind the nearest shield knight and thrusts a lance that stretches out past it. The lance stops
--     following its player a moment before it comes. Without a shield knight it keeps its distance alone
-- Both are a list of states(self.state, self.clock the seconds left in it). They wake up when they see a player and
-- stay after them for KNIGHT_ALERT seconds
local ARM_BONES = {"right_hand", "left_hand", "right_forearm", "left_forearm"}

local Knight = Zombie:new()
Knight.xpReward = KNIGHT_XP
Knight.footstep = {length = 1, volume = 1.3, pitch = 0.75}
Knight.loot = {{item = "RottenFlesh", chance = 0.5}, {item = "IronBar", chance = 0.25}}
Knight.climb = 1            -- Too heavy for more in all that iron
Knight.spawns = nil         -- Only where a structure puts them
Knight.wears = {set = "Iron", chance = 1, drop = KNIGHT_ARMOR_DROP}
Knight.build = {constitution = 4, strength = 4, swiftness = 1}


function Knight:new(x, y)
    local knight = Zombie.new(self, x, y)
    if x == nil or y == nil then
        return knight
    end
    knight.movement = Movement(KNIGHT_SPEED, BASE_JUMP_HEIGHT)
    knight.contactDamage = KNIGHT_TOUCH
    knight.state, knight.clock = "guard", 0
    knight.alert = 0            -- Seconds it stays after a player it saw
    knight.statsDirty = true
    return knight
end


function Knight:armSetup()
    -- Its arms bend at the elbow, for what it holds
    Zombie.armSetup(self)
    local transformer = self.anim.actor:GetTransformer()
    for i, bone in ipairs(ARM_BONES) do
        self.armPose[bone] = self.armPose[bone] or {rotation = 0}
    end
    transformer:SetTransform("arms", self.armPose, ARM_BONES)
    transformer:SetPriority("arms", 1, ARM_BONES)
    transformer:SetPower("arms", 1)
end


function Knight:side()
    return self.facing == "left" and -1 or 1
end


function Knight:setState(state, clock)
    self.state, self.clock = state, clock
end


function Knight:netState()
    local state = Zombie.netState(self)
    state.knight = {self.state, self.clock, self.aim}
    return state
end


function Knight:applyNetState(state)
    Zombie.applyNetState(self, state)
    local told = state.knight
    if type(told) == "table" and type(told[1]) == "string" and tonumber(told[2]) then
        self.state, self.clock, self.aim = told[1], tonumber(told[2]), tonumber(told[3]) or self.aim
    end
end


function Knight:remoteUpdate(dt)
    self.clock = math.max(0, self.clock - dt)
    Zombie.remoteUpdate(self, dt)
end


function Knight:setArms(right, rightElbow, left, leftElbow)
    -- Degrees each arm is turned forward from hanging down, and its elbow from there
    local forward = -self:side()
    local pose = self.armPose
    pose.right_hand.rotation = forward * math.rad(right)
    pose.right_forearm.rotation = forward * math.rad(rightElbow)
    pose.left_hand.rotation = forward * math.rad(left)
    pose.left_forearm.rotation = forward * math.rad(leftElbow)
end


function Knight:update(dt)
    local foe = self:foe()     -- The player it is after(see Enemy:foe)
    if self.dying ~= nil then
        self:updateDying(dt)
        return
    end
    if not self:keepLoaded() then
        return
    end
    Entity.update(self, dt)
    self:hitManaBlocks(dt)
    groundRay(self)
    self.body:setGravityScale(self:gravityScale())

    local x, y = self.body:getWorldCenter()
    local px, py = foe.body:getWorldCenter()
    local vx, vy = self.body:getLinearVelocity()
    local headY = y - self.height * 0.3
    local sees = not foe:isDead() and self:notices(px - x, py - y) and map:castRay(x, headY, px, py) == nil
    local hurt = self.lastHitTime ~= nil and spells.time - self.lastHitTime < 0.5
    self.alert = (sees or hurt) and KNIGHT_ALERT or math.max(0, self.alert - dt)
    self.clock = math.max(0, self.clock - dt)

    local move = 0      -- Times its speed, the way it goes
    if foe:isDead() or self.alert <= 0 then
        self:setState("guard", 0)
        self.contactDamage = KNIGHT_TOUCH
    else
        move = self:fight(foe, px - x, py - y, sees, dt)
    end
    if move ~= 0 then
        vy = self:stepUp(move > 0 and 1 or -1) or vy        -- Jumps up what is in its way
    end
    self.body:setLinearVelocity((self.movement.pushX or 0) + move * self.movement.maxSpeed, vy)
    self:updateAnimation(dt, move ~= 0)
end


-- The shield knight
local ShieldKnight = Knight:new()
registerEntity("ShieldKnight", ShieldKnight)
ShieldKnight.entityName = "ShieldKnight"
ShieldKnight.hp = KNIGHT_HP
ShieldKnight.holds = {tools = {}}       -- No wand, its shield is put on with its armor


function ShieldKnight:rollArmor()
    Knight.rollArmor(self)
    self.equipment.offHand = {item = "IronShield", count = 1}
end


function ShieldKnight:dropLoot()
    Knight.dropLoot(self)
    if love.math.random() < KNIGHT_ARMOR_DROP then
        local x, y = self.body:getWorldCenter()
        map.drops:spawn("IronShield", 1, x, y)
    end
end


function ShieldKnight:fight(foe, dx, dy, sees, dt)
    local side = dx > 0 and 1 or -1
    if self.state == "guard" then
        if side ~= self:side() then
            -- Slow to turn: jumping over it leaves its back open for a moment
            self.turning = (self.turning or 0) + dt
            if self.turning >= KNIGHT_TURN_TIME then
                self:face(side > 0 and "right" or "left")
                self.turning = nil
            end
            return 0
        end
        self.turning = nil
        if self.clock <= 0 and sees and math.abs(dx) <= KNIGHT_BASH_RANGE and math.abs(dy) <= self.height then
            self:setState("raise", KNIGHT_BASH_TELL)
            return 0
        end
        return math.abs(dx) > KNIGHT_BASH_RANGE * 0.7 and side or 0
    elseif self.state == "raise" then
        if self.clock <= 0 then
            -- Its touch is the bash while it lunges(see Player:checkContactDamage)
            self.contactDamage = KNIGHT_BASH_DAMAGE
            self:setState("bash", KNIGHT_BASH_TIME)
            Sound.at("swing", self.body:getX(), self.body:getY())
        end
        return 0
    elseif self.state == "bash" then
        if self.clock <= 0 then
            self.contactDamage = KNIGHT_TOUCH
            self:setState("open", KNIGHT_OPEN_TIME)
        end
        return self:side() * KNIGHT_BASH_SPEED
    end
    if self.clock <= 0 then
        self:setState("guard", KNIGHT_BASH_REST)
    end
    return 0
end


function ShieldKnight:shielded(wayX, wayY)
    -- True when its raised shield meets a hit going wayX, wayY(see Form:hit): coming at its front, more level than
    -- from above. Areas, burns and anything else without a way go around it
    return self.state == "guard" and wayX ~= nil and wayX * self:side() < 0 and math.abs(wayX) > math.abs(wayY or 0)
end


function ShieldKnight:damage(damage, power, kind, source, wayX, wayY)
    if self.dying == nil and self:shielded(wayX, wayY) then
        damage = damage * KNIGHT_SHIELD
        if spells.time >= (self.blockedAt or -1) + 0.5 then      -- Not for every hit of a held laser
            self.blockedAt = spells.time
            local x, y = self.body:getWorldCenter()
            Sound.at("block", x, y)
            Popups.add("Blocked", x, y - self.height * 0.6, BLOCK_COLOR)
        end
    end
    Knight.damage(self, damage, power, kind, source)
end


function ShieldKnight:push(vx, vy)
    -- Knocked back less behind its shield
    local take = self.state == "guard" and KNIGHT_SHIELD_PUSH or 1
    Knight.push(self, vx * take, vy * take)
end


function ShieldKnight:updateAnimation(dt, walking)
    Knight.updateAnimation(self, dt, walking)
    if self.state == "raise" then
        self:setArms(-15, 30, -35, 70)      -- Drawn back, its front open
    elseif self.state == "bash" then
        self:setArms(-25, 30, 75, 10)
    elseif self.state == "open" then
        self:setArms(5, 10, 10, 10)
    else
        self:setArms(5, 25, 15, 90)
    end
end


-- The lancer
local LanceKnight = Knight:new()
registerEntity("LanceKnight", LanceKnight)
LanceKnight.entityName = "LanceKnight"
LanceKnight.hp = LANCER_HP


function LanceKnight:new(x, y)
    local knight = Knight.new(self, x, y)
    if x ~= nil and y ~= nil then
        knight.aim = 0          -- How far down its lance points, in radians
    end
    return knight
end


function LanceKnight:partner()
    -- The nearest living shield knight, the one it stays behind
    local x, y = self.body:getWorldCenter()
    local best, nearest = nil, LANCER_PARTNER_RANGE
    for i, enemy in ipairs(map.enemies.enemies) do
        if enemy.name == "ShieldKnight" and enemy.dying == nil and not enemy.body:isDestroyed() then
            local ex, ey = enemy.body:getWorldCenter()
            local d = distance(x, y, ex, ey)
            if d < nearest then
                best, nearest = enemy, d
            end
        end
    end
    return best
end


function LanceKnight:hand()
    -- Where it holds the lance
    local x, y = self.body:getWorldCenter()
    return x + self:side() * self.width * 0.35, y - self.height * 0.08
end


function LanceKnight:reach()
    -- How far its lance is out now, from the hand to the tip
    if self.state == "aim" then
        return LANCE_LENGTH * 0.8
    elseif self.state == "thrust" then
        local out = 1 - math.max(0, self.clock - LANCE_HOLD) / LANCE_TIME
        return LANCE_LENGTH + (LANCE_REACH - LANCE_LENGTH) * math.min(1, out)
    elseif self.state == "pull" then
        return LANCE_LENGTH + (LANCE_REACH - LANCE_LENGTH) * self.clock / LANCE_PULL
    end
    return LANCE_LENGTH
end


function LanceKnight:aimAt(foe)
    local hx, hy = self:hand()
    local px, py = foe.body:getWorldCenter()
    self.aim = math.max(-LANCE_PITCH, math.min(LANCE_PITCH, math.atan2(py - hy, math.max(1, math.abs(px - hx)))))
end


function LanceKnight:strike()
    -- Everyone along the lance, up to the first block
    local hx, hy = self:hand()
    local reach = self:reach()
    local dx, dy = self:side() * math.cos(self.aim), math.sin(self.aim)
    local wall = map:castRay(hx, hy, hx + dx * reach, hy + dy * reach)
    if wall ~= nil then
        reach = reach * wall.fraction
    end
    for i, player in ipairs(Players.targets()) do
        if not self.struck[player] then
            local px, py = player.body:getWorldCenter()
            for along = 0, reach, TILE_SIZE / 4 do
                if math.abs(hx + dx * along - px) <= player.width / 2 and math.abs(hy + dy * along - py) <= player.height / 2 then
                    self.struck[player] = player:meleeHit(self, LANCE_DAMAGE * (self.combatStats and self.combatStats.touchScale or 1),
                        CONTACT_KNOCKBACK)
                    break
                end
            end
        end
    end
end


function LanceKnight:fight(foe, dx, dy, sees, dt)
    local side = dx > 0 and 1 or -1
    if self.state == "guard" then
        self:face(side > 0 and "right" or "left")
        if self.clock <= 0 and sees and math.abs(dx) <= LANCE_REACH and math.abs(dy) <= self.height * 1.5 then
            self:setState("aim", LANCE_TELL)
            self:aimAt(foe)
            return 0
        end
        -- Behind its shield knight, on the side away from the player
        local x = self.body:getWorldCenter()
        local partner = self:partner()
        local off
        if partner ~= nil then
            local sx = partner.body:getWorldCenter()
            local px = foe.body:getWorldCenter()
            off = sx - (px > sx and 1 or -1) * LANCER_GAP - x
        else
            off = dx - side * LANCER_ALONE
        end
        return math.abs(off) > TILE_SIZE * 0.4 and (off > 0 and 1 or -1) or 0
    elseif self.state == "aim" then
        if self.clock > LANCE_LOCK then
            self:face(side > 0 and "right" or "left")
            self:aimAt(foe)
        elseif self.clock <= 0 then
            self.struck = {}
            self:setState("thrust", LANCE_TIME + LANCE_HOLD)
            Sound.at("swing", self.body:getX(), self.body:getY())
        end
        return 0
    elseif self.state == "thrust" then
        self:strike()
        if self.clock <= 0 then
            self:setState("pull", LANCE_PULL)
        end
        return 0
    end
    if self.clock <= 0 then
        self:setState("guard", LANCE_REST)
    end
    return 0
end


function LanceKnight:updateAnimation(dt, walking)
    -- Both hands on the lance, drawn back while it aims
    Knight.updateAnimation(self, dt, walking)
    local down = math.deg(self.aim or 0)
    if self.state == "aim" then
        self:setArms(-20 - down, 95, 30 - down, 50)
    elseif self.state == "thrust" or self.state == "pull" then
        self:setArms(70 - down, 10, 75 - down, 10)
    else
        self:setArms(10, 75, 40, 40)
    end
end


function LanceKnight:draw()
    Knight.draw(self)
    if self.dying == nil then
        local hx, hy = self:hand()
        -- It shakes while it is about to come, once it stopped following
        if self.state == "aim" and self.clock <= LANCE_LOCK then
            hx = hx + math.sin(love.timer.getTime() * 60) * 1.5
        end
        Lance.draw(hx, hy, self:side(), self.state == "guard" and -math.rad(8) or self.aim, self:reach())
    end
end

return {shield = ShieldKnight, lance = LanceKnight}
