local Bars = require "components.bars"
local ManaBar = require "components.manaBar"
local Spellbooks = require "magic.spellbooks"
local Entity = require "entities.entity"
local Humanoid = require "animations.humanoid"
local Inventory = require "components.inventory"
local Equipment = require "components.equipment"
local Statuses = require "magic.statuses"
local Knowledge = require "magic.knowledge"
local GearEvents = require "magic.gearEvents"
local Popups = require "world_utils.popups"
local Slab = require "libraries.Slab"
local Meals = require "items.meals"
local Potions = require "items.potions"
local DeathRules = require "world_utils.deathRules"
local Sleep = require "world_utils.sleep"
local Players = require "entities.players"
local Sound = require "world_utils.sound"

local Player = Entity:new()
Player.voice = "player"
Player.footstep = {length = 1.55}       -- Tiles between steps(half a walk cycle at the plain speed), how loud and high(see world_utils/footsteps)
AS = 25
AD = 1

-- Cast pose(see Player:castAt)
CAST_HAND_BONES = {"right_hand", "left_hand", "right_forearm", "left_forearm"}
CAST_HAND_SPREAD = math.rad(8)  -- Small angle between the two hands so they dont draw on top of each other
CAST_POSE_HOLD = 0.3            -- Seconds the hands stay up after the last cast
CAST_POSE_OUT_SPEED = 4         -- How fast it blends back to the walk
-- AS / (self.movement.currentSpeed * AD) = 0.3

-- Walk cycle, {part of the cycle, {bone = degrees}}(see Humanoid.walk), hands swing against the legs
PLAYER_WALK = {
    right = {
        {0, {}},
        {0.25, {right_hand = 45, left_hand = -45, right_leg = 30, left_leg = -30}},
        {0.75, {right_hand = -45, left_hand = 45, right_leg = -30, left_leg = 30}},
        {1, {}},
    },
    left = {
        {0, {}},
        {0.25, {right_hand = -45, left_hand = 45, right_leg = 30, left_leg = -30}},
        {0.75, {right_hand = 45, left_hand = -45, right_leg = -30, left_leg = 30}},
        {1, {}},
    },
}

function Player:new(x, y, name)
    local player = Entity:new(x, y, BASE_HP)
    setmetatable(player,self)
    self.__index = self

    player.name = name
    player.spawnX, player.spawnY = x, y     -- Where the player comes back after dying

    player.grounded = false
    player.jumping = false
    player.direction = ""
    player.last_direction = player.direction

    player:setScale(1)
    
    player.manaBar = ManaBar(100, 100, 10)
    player.spellbook = Spellbooks.default()    -- Loading a world replaces it with the saved one
    player.inventory = Inventory(INVENTORY_SIZE)    -- Saved in its own file like the spellbook
    player.equipment = Equipment()      -- Worn armor, adds to the stats(see CombatStats)
    player.level = 1                    -- Experience and stat points to spend(see components/stats/levels)
    player.xp = 0
    player.bossCores = {}               -- Bosses whose core it was given, by name(see Boss:rollLoot)
    player.statPoints = 0
    player.hotbarSlot = 1               -- Selected hotbar slot, the first row of the inventory
    player.knowledge = Knowledge.new()  -- Runes it knows(see magic/knowledge), saved with the player

    -- Player Init
    player.body:setGravityScale(1)
    player.body:setSleepingAllowed(false)
    player.body:setFixedRotation(true)
    player.body:setLinearDamping(LINEAR_DAMPING)
    player.up = true
    
    player:animationSetup()

    return player
end

-- Player Functions
function Player:debugDraw()
    local bx, by = self.body:getWorldCenter()
    local x, y = self.shapes[2]:getPoint()
    love.graphics.circle("line", bx, by + y, self.radius)
    local x, y = self.shapes[3]:getPoint()
    love.graphics.circle("line", bx, by + y, self.radius)
end

function Player:setBody()
    local x, y = self.body:getWorldCenter()
    self.body = love.physics.newBody(p_world, x, y, "dynamic")
    
    self.shapes = {}
    self.shapes[1] = love.physics.newRectangleShape(self.width * 0.9, self.height - self.radius * 2)
    self.shapes[2] = love.physics.newCircleShape(0, -(self.height - self.width) / 2, self.radius)
    self.shapes[3] = love.physics.newCircleShape(0, (self.height - self.width) / 2, self.radius)

    self.fixtures = {}
    self.fixtures[1] = love.physics.newFixture(self.body, self.shapes[1], 1)
    self.fixtures[1]:setCategory(PLAYER_CATEGORY)
    self.fixtures[1]:setGroupIndex(-PLAYER_CATEGORY)
    self.fixtures[1]:setMask(PLAYER_CATEGORY)
    self.fixtures[2] = love.physics.newFixture(self.body, self.shapes[2], 1)
    self.fixtures[2]:setCategory(PLAYER_CATEGORY)
    self.fixtures[2]:setGroupIndex(-PLAYER_CATEGORY)
    self.fixtures[2]:setMask(PLAYER_CATEGORY)
    self.fixtures[3] = love.physics.newFixture(self.body, self.shapes[3], 1)
    self.fixtures[3]:setCategory(PLAYER_CATEGORY)
    self.fixtures[3]:setGroupIndex(-PLAYER_CATEGORY)
    self.fixtures[3]:setMask(PLAYER_CATEGORY)

    -- Spells touch the player too(enemy spells hit it, its own pass through, see Bullet:onContact),
    -- the fixtures know the player so a spell can tell who it touched
    for i, fixture in pairs(self.fixtures) do
        fixture:setRestitution(0)
        fixture:setUserData(self)
    end

    self.fixture_check = {}
    -- self.fixture_check[self.fixtures[1]] = true
    self.fixture_check[self.fixtures[2]] = true
    self.fixture_check[self.fixtures[3]] = true

end

function Player:setScale(scale)
    self.scale = scale
    self.width = PLAYER_WIDTH * self.scale
    self.height = PLAYER_HEIGHT * self.scale
    self.radius = self.width / 2
    self:setBody()
end

function Player:updateAnimation()
    Humanoid.face(self.anim, self.direction)
end


function Player:perk(name, none)
    -- What its gear gives of a perk(see Equipments.perks), none when nothing worn gives it
    local perks = self.combatStats and self.combatStats.perks
    local value = perks and perks[name]
    if value == nil then
        return none
    end
    return value
end


function Player:push(vx, vy)
    -- Gear can make it stand firmer(pushTaken), before a joined player's computer is told(see Entity:push)
    local taken = self:perk("pushTaken", 1)
    Entity.push(self, vx * taken, vy * taken)
end


function Player:updateStill(dt)
    -- Standing still on the ground for STILL_TIME makes its mana come back faster(stillRegen)
    local vx = self.body:getLinearVelocity()
    if not self.grounded or math.abs(vx) > 1 or self:perk("stillRegen") == nil then
        self.stillFor = 0
        return
    end
    self.stillFor = (self.stillFor or 0) + dt
    if self.stillFor >= STILL_TIME then
        Bars.addMana(self.manaBar, self.manaBar.manaRegen * (self:perk("stillRegen") - 1) * dt)
    end
end


function Player:move()
    -- Increase linear velocity according to speed(doesn't depend on time since its using world)
    -- What is held comes from its command(see entities/playerInput)
    local command = self.command or {}
    local moved = false
    local x,y = self.body:getLinearVelocity()
    if command.right then
        self.body:setLinearVelocity(self.movement.maxSpeed, y)
        moved = true
        if self.direction ~= 'right' then
            self.direction = 'right'
            self.last_direction = self.direction
            self.anim.actor:GetTransformer():SetTransform("player", self.animations["right"].animation)
            -- self.anim.bones['right_hand']:SetLayer(1)
            -- self.anim.bones['left_hand']:SetLayer(4)
            -- self.anim.bones['right_leg']:SetLayer(1)
            -- self.anim.bones['left_leg']:SetLayer(3)
            self.anim.actor:GetTransformer():SetPower("player", 1)
        end
    end
    local x,y = self.body:getLinearVelocity()
    if command.left then
        self.body:setLinearVelocity(-self.movement.maxSpeed, y)
        moved = true
        if self.direction ~= 'left' then
            self.direction = 'left'
            self.last_direction = self.direction
            self.anim.actor:GetTransformer():SetTransform("player", self.animations["left"].animation)
            -- self.anim.bones['right_hand']:SetLayer(4)
            -- self.anim.bones['left_hand']:SetLayer(1)
            -- self.anim.bones['right_leg']:SetLayer(3)
            -- self.anim.bones['left_leg']:SetLayer(1)
            self.anim.actor:GetTransformer():SetPower("player", 1)
        end
    end


    local x,y = self.body:getLinearVelocity()
    if self.grounded then
        self.airJumped = 0
    end
    local pressed = command.jump and not self.jumpHeld      -- A jump in the air takes a new press
    self.jumpHeld = command.jump == true
    if command.jump then
        self.moving = true
        if self.grounded or (pressed and (self.airJumped or 0) < self:perk("airJumps", 0)) then
            if not self.grounded then
                self.airJumped = (self.airJumped or 0) + 1
            end
            self.jumping = true
            self.body:setLinearVelocity(x, - self.movement.jumpHeight)
            Sound.near("jump", self.body:getX(), self.body:getY())     -- Every computer moves its own player
        elseif self.jumping and self.up then
            self.body:setGravityScale(JUMP_GRAVITY_SCALE * self:gravityScale())
        else
            self.body:setGravityScale(self:gravityScale())
            -- Gliding: with jump held it never falls faster than that(a push down fades into it too)
            local glide = self:perk("glide")
            if glide ~= nil and y > glide * TILE_SIZE then
                self.body:setLinearVelocity(x, glide * TILE_SIZE)
            end
        end
    else
        self.jumping = false
        self.body:setGravityScale(self:gravityScale())
    end

    -- In a lift nothing pulls it down, jump and the aim keys move it(see blocks/liftBlock). Standing on the ground it
    -- only starts with a key, so walking through one changes nothing
    local rise = command.jump or command.aimUp
    local lift = (rise or not self.grounded) and BLOCK_REGISTRY.Lift.carry(self, rise, command.aimDown) or nil
    if lift ~= nil then
        self.jumping = false
        self.body:setGravityScale(0)
        self.body:setLinearVelocity(self.body:getLinearVelocity(), lift)
    end

    self:moveControl(moved)

    -- Knockback(like spell recoil) on top of walking
    if self.movement.pushX ~= nil and self.movement.pushX ~= 0 then
        local vx, vy = self.body:getLinearVelocity()
        self.body:setLinearVelocity(vx + self.movement.pushX, vy)
    end

    self:upDown()
    -- self:linearDamping(moved)
    self:resetSmallVel()
end

Player.askHost = nil        -- fn(x, y, pick) true when another computer uses the block(a joined player, see network/screenSync)


function Player:interact(pick)
    -- The block under the mouse. pick: take it up instead of using it(see Block:pickUp)
    local mx, my = mouseToMap()
    self:interactAt(mx, my, pick)
end


function Player:interactAt(mx, my, pick)
    -- Uses the block in a map cell when it is in reach
    -- A block that opens a screen opens it here, any other use(an altar, picking up a torch) is the host's when joined
    local px, py = self:mapCenter()
    py = py + 1
    if distance(px, py, mx, my) < INTERACT_DISTANCE then
        local block = map:get(mx, my)
        if pick and block ~= nil then
            local main = type(block.owner) == "function" and block:owner() or block
            if main.background then
                if Player.askHost == nil or not Player.askHost(mx, my, true) then
                    main:pickUp(self)
                end
                return
            end
        end
        -- Check if the block implements the interact function
        if block ~= nil and type(block.interact) == "function" then
            local main = type(block.owner) == "function" and block:owner() or block
            if main.panel == nil and not main.opensCrafting and Player.askHost ~= nil and Player.askHost(mx, my) then
                return
            end
            block:interact(self)    -- Blocks can tell which player used them
        end
    end
end


function Player:update(dt)
    -- Dead it waits where it fell for the respawn countdown
    if self.deathTimer ~= nil then
        self.deathTimer = self.deathTimer - dt
        self.body:setLinearVelocity(0, 0)
        self.body:setGravityScale(0)
        -- The host says when a joined computer's player is back, and a lost one never is
        if self.deathTimer <= 0 and not self.lost and not (map ~= nil and map.remote) then
            self:respawn()
        end
        return
    end
    Entity.update(self, dt)
    self:move()
    groundRay(self)
    self:updateCastPose(dt)
    self:checkContactDamage(dt)
    self:updateShield(dt)
    self:updateStill(dt)
    Meals.update(self, dt)
    Potions.update(self, dt)
    DeathRules.update(self)
    self:updateHeld()
end


function Player:updateHeld()
    -- The wand or staff and the off hand item in the hands(see Humanoid.showEquipment), held loosely while walking
    -- and in the cast pose while casting(see castAt)
    local poses = self.castPower > 0.5 and HELD_POSES.cast or HELD_POSES.walk
    self.heldKinds = Humanoid.showEquipment(self.anim, self.equipment or {}, poses)
    -- Where in the walk cycle the body is, what a staff steps with(see Humanoid.updateHeld)
    local transformer = self.anim.actor:GetTransformer()
    if self.direction ~= "" and self.walkCycle ~= nil then
        local time = transformer:GetVariables("player").time or 0
        self.anim.stride = 2 * math.pi * time / self.walkCycle
    else
        self.anim.stride = nil
    end
end


function Player:updateShield(dt)
    -- A tome's mana shield({max, rate, cost}, see items/offHands): a bar hits drain before the HP, it refills rate a
    -- second by spending cost mana for each point, MANA_SHIELD_DELAY seconds after the last hit
    local info = self.combatStats and self.combatStats.manaShield
    if info == nil then
        self.shield = nil       -- Taking the tome off takes the shield with it
        return
    end
    self.shield = self.shield or {current = 0, wait = 0}
    local shield = self.shield
    shield.max = info.max
    shield.current = math.min(shield.current, shield.max)
    if shield.wait > 0 then
        shield.wait = shield.wait - dt
        return
    end
    local room = shield.max - shield.current
    if room <= 0 then
        return
    end
    local cost = info.cost or 1
    local add = math.min(info.rate * dt, room, cost > 0 and self.manaBar.currentMana / cost or room)
    shield.current = shield.current + add
    self.manaBar.currentMana = self.manaBar.currentMana - add * cost
end


-- Melee Damage
function Player:checkContactDamage(dt)
    -- Anything touching the player with contactDamage hurts it(see meleeHit)
    self.contactImmunity = math.max(0, (self.contactImmunity or 0) - dt)
    if self.contactImmunity == 0 then
        for i, contact in ipairs(self.body:getContacts()) do
            if contact:isTouching() then
                local a, b = contact:getFixtures()
                local other = a:getBody() == self.body and b or a
                local attacker = other:getUserData()
                if attacker ~= nil and (attacker.contactDamage or 0) > 0 then
                    -- The attacker can show the hit, like a zombie swiping
                    if self:meleeHit(attacker, attacker:touchDamage(), CONTACT_KNOCKBACK) and attacker.onMeleeHit ~= nil then
                        attacker:onMeleeHit(self)
                    end
                    break
                end
            end
        end
    end

    -- Blinks while immune
    local visible = self.contactImmunity == 0 or math.floor(self.contactImmunity * CONTACT_BLINK_RATE) % 2 == 0
    Humanoid.setAlpha(self.anim, visible and 1 or 0.35)
end


function Player:meleeHit(attacker, damage, knockback)
    -- Enemy bodies hitting the player, a touch or a swing, then no melee hit lands for a moment
    -- The immunity is for melee only, spells and other damage still land, returns true when the hit landed
    if (self.contactImmunity or 0) > 0 or self.deathTimer ~= nil then
        return false
    end
    -- A creature with an elemental touch(contactElement) hits with that element and leaves its statuses
    self:damage(damage, nil, attacker.contactElement, attacker)
    if attacker.contactElements ~= nil then
        Statuses.apply(self, attacker.contactElements)
    end
    self.contactImmunity = CONTACT_IMMUNITY_TIME
    -- Knocked away from the attacker and a little up
    local x = self.body:getWorldCenter()
    local ax = attacker.body:getWorldCenter()
    local side = x >= ax and 1 or -1
    self:push(side * knockback, -knockback * 0.5)
    return true
end


function Player:moveControl(moved)
    -- Handles movement after keypress
    if moved == false then
        self.anim.actor:GetTransformer():SetPower("player", 0)
        self.direction = ''
        local x, y = self.body:getLinearVelocity()
        self.body:setLinearVelocity(0, y)
    end
    local x, y = self.body:getWorldCenter()
    Humanoid.place(self.anim, x, y, self.height)
    
end


function Player:upDown()
    -- Figuring up direction
    local x,y_after = loveToWorld(self.body:getLinearVelocity())
    if y_after < 0.1 then
        if self.up == true then
            self.up = false
            local x, y = loveToWorld(self.body:getWorldCenter())
            -- print("y:"..y)
        end
    elseif y_after > 0.1 then
        if self.up == false then
            self.up = true
        end            
    end
end


function Player:linearDamping(moved)
    -- Determines linear damping at every moment
    if moved == false and self.grounded == true then
        self.body:setLinearDamping(2)
    else
        self.body:setLinearDamping(LINEAR_DAMPING)
    end
end


function Player:resetSmallVel()
    -- Resets small velocity values to stop flickering at low speeds
    local x, y = self.body:getLinearVelocity()
    if math.abs(x) < 0.001 then
        x = 0
    end
    if math.abs(y) < 0.001 then
        y = 0
    end
    self.body:setLinearVelocity(x, y)
end


function Player:mapCenter()
    local x, y = self.body:getWorldCenter()
    return loveToMap(x, y)
end


function Player:load(playerTable)
    -- Gets a table with all the values from the recursiveLoad and sets the player with them
    self.body:setPosition(playerTable.x, playerTable.y)
    self.movement = playerTable.movement
    -- The spawn point is where the world first put the player, on its surface
    self.spawnX = playerTable.spawnX or self.spawnX
    self.spawnY = playerTable.spawnY or self.spawnY
    -- Player base movement comes from the constants, so a save always gets the current ones
    self.movement.baseMaxSpeed = BASE_MOVE_SPEED
    self.movement.baseJumpHeight = BASE_JUMP_HEIGHT
    self.direction = playerTable.last_direction
    self.last_direction = playerTable.last_direction
    self.hpBar = playerTable.hpBar
    self.manaBar = playerTable.manaBar
    self.knowledge = Knowledge.fromData(playerTable.knowledge)
    -- Level, experience and the stats the points went into
    self.level = math.max(1, math.floor(tonumber(playerTable.level) or 1))
    self.xp = math.max(0, tonumber(playerTable.xp) or 0)
    self.statPoints = math.max(0, math.floor(tonumber(playerTable.statPoints) or 0))
    self.meal = Meals.clean(playerTable.meal)
    self.potion = Potions.clean(playerTable.potion)
    self.weakness = DeathRules.clean(playerTable.weakness)
    local bed = playerTable.bed
    self.bed = type(bed) == "table" and tonumber(bed.x) and tonumber(bed.y) and {x = tonumber(bed.x), y = tonumber(bed.y)} or nil
    if self.hpBar.currentHP <= 0 then
        self.deathTimer = 0     -- Saved while it was dead, it comes back once the world is there(see update)
    end
    self.bossCores = {}
    for boss, got in pairs(type(playerTable.bossCores) == "table" and playerTable.bossCores or {}) do
        self.bossCores[boss] = got == true or nil
    end
    for stat, value in pairs(self.stats) do
        local saved = playerTable.stats and tonumber(playerTable.stats[stat])
        self.stats[stat] = saved and math.floor(saved) or value
    end
    self.statsDirty = true  -- Recalculate combat stats with the loaded values
end

-- Animations

function Player:animationSetup()
    -- The shared humanoid body(see animations/humanoid), spells start at the hand tips(see castOrigin)
    self.anim, self.handLength = Humanoid.build(self.width, self.height, PLAYER_SKIN)
    local x, y = self.body:getWorldCenter()
    self.anim.actor:GetTransformer():GetRoot().translation = {x , y}

    -- One walk cycle per direction, timed by the walking speed
    local cycleTime = 4 * AS / (self.movement.currentSpeed * AD)
    self.animations = {}
    self.animations["right"] = Humanoid.walk(self.anim, cycleTime, PLAYER_WALK.right)
    self.animations["left"] = Humanoid.walk(self.anim, cycleTime, PLAYER_WALK.left)
    self.walkCycle = cycleTime

    -- Choosing animation to display
    self.anim.actor:GetTransformer():SetTransform("player", self.animations["left"].animation)

    -- Cast pose on top of the walk
    self:castSetup()
end


-- Cast Pose
function Player:castSetup()
    -- Hands point where the spell goes, layered over the walk on the hand bones only
    local transformer = self.anim.actor:GetTransformer()
    self.castPose = {right_hand = {rotation = 0}, left_hand = {rotation = 0}, right_forearm = {rotation = 0},
        left_forearm = {rotation = 0}}
    transformer:SetTransform("cast", self.castPose, CAST_HAND_BONES)
    -- Higher priority than the walk("player") and the hold poses on the arms, so the cast takes them over as it blends in
    transformer:SetPriority("cast", 2, CAST_HAND_BONES)
    -- A hand holding a shield or staff keeps its arm bent instead of swinging(see Humanoid.holdSetup)
    Humanoid.holdSetup(self.anim)
    self.castPower = 0      -- How much of the cast pose shows, 0 to 1
    self.castHold = 0       -- Seconds the pose stays up after the last cast
end


local function mainTurn(kinds)
    -- How far the main arm points off the aim: straight on with one wand(like a staff), to one side when the other hand
    -- points too(bare hands, two wands) so the two dont draw on top of each other
    if kinds.main == "wand" and kinds.off ~= "wand" then
        return 0
    end
    return -CAST_HAND_SPREAD
end


function Player:castAt(dirX, dirY, phase)
    -- Called for every cast the player makes, aims the hands along the cast direction
    -- phase is "build" while the circle builds(see magic/playerCasting), nothing when the spell goes off or is held
    -- The off arm poses for what it holds(HELD_POSES), a staff is raised while the circle builds and thrust when it fires
    -- Bone angle 0 points down because the skeleton root is rotated 90 degrees
    local angle = math.atan2(dirY, dirX) - math.pi / 2
    -- Shortest way round from hanging down, so aiming up and left doesnt swing the hands all the way around
    if angle < -math.pi then
        angle = angle + 2 * math.pi
    end
    -- Standing still it turns to face the cast, while walking the walk decides
    if self.direction == "" then
        Humanoid.face(self.anim, dirX < 0 and "left" or "right")
    end
    local kinds = self.heldKinds or {}
    local forward = self.anim.facing == "left" and 1 or -1     -- Turning an arm this way points it forward
    if kinds.main == "staff" then
        local staffAngle = angle
        if phase == "build" then
            staffAngle = forward * math.rad(STAFF_RAISE)
        end
        self.castPose.right_hand.rotation = staffAngle
        self.castPose.left_hand.rotation = staffAngle - forward * math.rad(STAFF_GRIP)    -- Lower on the staff
        self.castPose.right_forearm.rotation, self.castPose.left_forearm.rotation = 0, 0
    else
        self.castPose.right_hand.rotation = angle + mainTurn(kinds)
        self.castPose.right_forearm.rotation = 0
        local pose = kinds.off and HELD_POSES.cast[kinds.off]
        if pose ~= nil and pose.arm ~= nil then
            -- Holding the focus, tome or shield up, bent at the elbow
            self.castPose.left_hand.rotation = forward * math.rad(pose.arm)
            self.castPose.left_forearm.rotation = forward * math.rad(pose.elbow or 0)
        else
            self.castPose.left_hand.rotation = angle + CAST_HAND_SPREAD
            self.castPose.left_forearm.rotation = 0
        end
    end
    self.castHold = CAST_POSE_HOLD
    -- Hands snap up right away, so the spell comes out of them on the first frame(blending out stays smooth)
    self.castPower = 1
    self.anim.actor:GetTransformer():SetPower("cast", 1)
end


function Player:castOrigin(dirX, dirY)
    -- Where spells start: the tip of the wand, between the tips of two wands, the tip of a staff, or between the two
    -- bare hands(closer to the body)
    -- Worked out from the cast pose(see castAt) instead of read from the animation, which is still blending in on the
    -- first cast: a staff or a lone wand points straight at the aim, two pointing hands CAST_HAND_SPREAD to each side
    local x, y = self.body:getWorldCenter()
    local shoulderY = Humanoid.rootY(self.anim, y, self.height)     -- Hands hang from the top of the torso
    local kinds = self.heldKinds or {}
    local aim = math.atan2(dirY, dirX)
    local tips = {}
    local function tip(slot, turn)
        local length = self.handLength + Humanoid.heldReach(self.anim, slot, HELD_POSES.cast[kinds[slot]])
        table.insert(tips, {math.cos(aim + turn) * length, math.sin(aim + turn) * length})
    end
    if kinds.main == "staff" then
        tip("main", 0)
    elseif kinds.main == "wand" or kinds.off == "wand" then
        -- Only the hands with wands, a focus, tome or shield arm isnt pointing
        if kinds.main == "wand" then
            tip("main", mainTurn(kinds))
        end
        if kinds.off == "wand" then
            tip("off", CAST_HAND_SPREAD)
        end
    else
        tip("main", -CAST_HAND_SPREAD)
        if kinds.off == nil then
            tip("off", CAST_HAND_SPREAD)        -- Both bare hands point
        end
    end
    local ox, oy = 0, 0
    for i, t in ipairs(tips) do
        ox, oy = ox + t[1] / #tips, oy + t[2] / #tips
    end
    return x + ox, shoulderY + oy
end


function Player:updateCastPose(dt)
    -- Keeps the pose up while casting and blends it out after the last cast, the walk takes the hands back
    if self.castHold > 0 then
        self.castHold = self.castHold - dt
    else
        self.castPower = math.max(0, self.castPower - CAST_POSE_OUT_SPEED * dt)
    end
    self.anim.actor:GetTransformer():SetPower("cast", self.castPower)
end


function Player:damage(damage, power, kind, source)
    -- Takes damage like any entity, but dying respawns instead of destroying the body
    -- source is who did it when that is known(a touch, an arrow's archer, a spell's caster), for the gear's thorns
    if self.deathTimer ~= nil or DEBUG_GOD or love.timer.getTime() < (self.graceUntil or 0) then
        return
    end
    -- A shield can block the whole hit, then the mana shield takes what is left after armor(see updateShield)
    -- Only a hit from someone is blocked: a burn or poison tick and a lightning chain have no source
    local combat = self.combatStats
    if source ~= nil and combat and (combat.blockChance or 0) > 0 and damage > 0 and love.math.random() < combat.blockChance then
        local x, y = self.body:getWorldCenter()
        Sound.at("block", x, y)
        Popups.add("Blocked", x, y - PLAYER_HEIGHT * 0.75, BLOCK_COLOR)
        return
    end
    local taken = damage * (1 - self:damageReduction(kind))
    if self.shield ~= nil and taken > 0 then
        local soaked = math.min(self.shield.current, taken)
        self.shield.current = self.shield.current - soaked
        self.shield.wait = MANA_SHIELD_DELAY
        taken = taken - soaked
    end
    local lastStand = self:perk("lastStand")
    if lastStand ~= nil and taken >= self.hpBar.currentHP and love.timer.getTime() >= (self.lastStandAt or 0) then
        -- The hit would kill it: left standing with some health, what burned it goes out, and a moment to get away
        -- The cooldown stays with the player, so taking it off and on doesnt reset it
        self.lastStandAt = love.timer.getTime() + lastStand.cooldown
        self.graceUntil = love.timer.getTime() + LAST_STAND_GRACE
        self.hpBar.currentHP = self.hpBar.maxHP * lastStand.heal
        self.statuses = nil
        self.statsDirty = true
        local x, y = self.body:getWorldCenter()
        Popups.add("Not yet", x, y - PLAYER_HEIGHT * 0.75, LAST_STAND_COLOR)
        return
    end
    self.hpBar.currentHP = math.max(0, self.hpBar.currentHP - taken)
    self:selfHit()
    if taken > 0 then
        Sleep.wake(self)
        self:hurtSound()
    end
    if self.hpBar.currentHP <= 0 then
        Statuses.died(self)     -- A wildfire burn passes on
        self:die()
    elseif taken > 0 then
        GearEvents.fire(self, "hurt", {damage = taken, source = source})   -- Its gear reacts(see magic/gearEvents)
    end
end

function Player:die()
    -- The respawn countdown starts(see update and the countdown in UIHandler:draw), what burned or poisoned it stops
    -- The world's rule says what else it costs(see world_utils/deathRules)
    self.hpBar.currentHP = 0
    self.deathTimer = RESPAWN_TIME
    self.statuses = nil
    self.meal, self.potion = nil, nil
    self.statsDirty = true      -- A frost slow goes with the statuses
    DeathRules.died(self)
end


function Player:isDead()
    return self.deathTimer ~= nil
end


function Player:setBed(bed)
    -- bed is the map cell of a Bed(see blocks/bedBlock), nil for none
    local new = bed ~= nil and (self.bed == nil or self.bed.x ~= bed.x or self.bed.y ~= bed.y)
    self.bed = bed
    if new and self == Players.localPlayer and uihandler ~= nil then
        uihandler:toast("You come back to this bed after dying", BLOCK_COLOR)
    end
end


function Player:returnPoint()
    -- Where it comes back after dying: its bed when that still stands and has room, else where the world started
    -- A joined computer is told by the host, which has the whole world(see network/stateSync)
    if self.returnAt ~= nil then
        return self.returnAt.x, self.returnAt.y
    end
    local block = self.bed and map and map:get(self.bed.x, self.bed.y)
    if block and block.bed then
        local x, y = block:standPoint()
        if x ~= nil then
            return x, y
        end
    end
    return self.spawnX, self.spawnY
end


function Player:respawn()
    -- Back at its bed or the spawn, with full hp and mana unless the world's rule weakens it
    self.deathTimer = nil
    self.body:setPosition(self:returnPoint())
    self.body:setLinearVelocity(0, 0)
    self.body:setGravityScale(self:gravityScale())
    local weak = DeathRules.weakFor(self)
    local part = weak > 0 and DEATH_WEAK_START or 1
    if weak > 0 and self == Players.localPlayer and uihandler ~= nil then
        uihandler:toast(string.format("Weakened: your mana comes back slowly for %d minutes", math.floor(weak / 60 + 0.5)), BLOCK_COLOR)
    end
    self.hpBar.currentHP = self.hpBar.maxHP * part
    self.manaBar.currentMana = self.manaBar.maxMana * part
end


return Player