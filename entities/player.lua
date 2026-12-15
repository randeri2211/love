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

local Player = Entity:new()
AS = 25
AD = 1

-- Cast pose(see Player:castAt)
CAST_HAND_BONES = {"right_hand", "left_hand", "right_forearm", "left_forearm"}
-- Each hand's hold pose(see Player:updateHeld): the arm bent to hold its item, over the walk swing
HOLD_BONES = {main = {"right_hand", "right_forearm"}, off = {"left_hand", "left_forearm"}}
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


local function held(key)
    -- A movement key that is down, unless it is being typed into a text box(the item list filter, a spell name)
    return love.keyboard.isDown(key) and not Slab.IsAnyInputFocused()
end


function Player:move()
    -- Increase linear velocity according to speed(doesn't depend on time since its using world)
    local moved = false
    local x,y = self.body:getLinearVelocity()
    if held(RIGHT_KEY) then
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
    if held(LEFT_KEY) then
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
    if held(JUMP_KEY) then
        self.moving = true
        if self.grounded then
            self.jumping = true
            self.body:setLinearVelocity(x, - self.movement.jumpHeight)
        elseif self.jumping and self.up then
            self.body:setGravityScale(JUMP_GRAVITY_SCALE * self:gravityScale())
        else
            self.body:setGravityScale(self:gravityScale())
        end
    else
        self.jumping = false
        self.body:setGravityScale(self:gravityScale())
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

function Player:interact()
    -- Get mouse position in block coordinates
    local mx, my = mouseToMap()
    -- Get player position in world coordinates
    local px, py = self:mapCenter()
    py = py + 1
    if distance(px, py, mx, my) < INTERACT_DISTANCE then
        local block = map:get(mx, my)
        -- Check if the block implements the interact function
        if block ~= nil and type(block.interact) == "function" then
            block:interact()
        end
    end
end


function Player:update(dt)
    -- Dead it waits where it fell for the respawn countdown
    if self.deathTimer ~= nil then
        self.deathTimer = self.deathTimer - dt
        self.body:setLinearVelocity(0, 0)
        self.body:setGravityScale(0)
        if self.deathTimer <= 0 then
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
    self:updateHeld()
end


local function heldOf(stack)
    -- What a hand shows for an equipment stack: the pieces(see Humanoid.HELD) and the kind of item, wands and staves
    -- built from their parts in the parts' colors
    if not stack then
        return nil, nil
    end
    local item = ITEM_REGISTRY[stack.item]
    if item == nil then
        return nil, nil
    end
    local function tintOf(name)
        local part = name and ITEM_REGISTRY[name]
        return part and part.tint or {1, 1, 1}
    end
    local parts = type(stack.data) == "table" and stack.data.parts or {}
    if item.tool == "Wand" then
        return {{piece = "wandRod", tint = tintOf(parts[1])}, {piece = "wandCore", tint = tintOf(parts[2])},
            {piece = "wandCap", tint = tintOf(parts[3])}}, "wand"
    elseif item.tool == "Staff" then
        return {{piece = "staffRod", tint = tintOf(parts[1])}, {piece = "staffCore", tint = tintOf(parts[2])},
            {piece = "staffTip", tint = tintOf(parts[4])}}, "staff"
    elseif item.offHand ~= nil then
        local kind = item.offHand:lower()       -- "focus", "tome", "shield"
        return {{piece = kind, tint = item.tint}}, kind
    end
    return nil, nil
end


local function heldKey(stack)
    -- Changes whenever what a hand holds looks different(another item, other parts)
    if not stack then
        return ""
    end
    local parts = type(stack.data) == "table" and stack.data.parts
    return stack.item .. (parts and (":" .. table.concat(parts, ",")) or "")
end


function Player:updateHeld()
    -- The wand or staff and the off hand item in the hands(see Humanoid.setHeld), built again when the equipment
    -- changes, held loosely while walking and in the cast pose while casting(see castAt)
    local equipment = self.equipment or {}
    local key = heldKey(equipment.mainHand) .. "|" .. heldKey(equipment.offHand)
    if key ~= self.heldKey then
        self.heldKey = key
        self.heldKinds = {}
        for slot, name in pairs({main = "mainHand", off = "offHand"}) do
            local pieces, kind = heldOf(equipment[name])
            Humanoid.setHeld(self.anim, slot, pieces)
            self.heldKinds[slot] = kind
        end
    end
    local poses = self.castPower > 0.5 and HELD_POSES.cast or HELD_POSES.walk
    local transformer = self.anim.actor:GetTransformer()
    local forward = self.anim.facing == "left" and 1 or -1     -- Turning an arm this way points it forward
    for slot, bones in pairs(HOLD_BONES) do
        local kind = self.heldKinds[slot]
        if kind ~= nil then
            Humanoid.setHeldPose(self.anim, slot, poses[kind])
        end
        -- Walking, an item that needs the arm bent(a shield, a staff) holds it bent: upper arm and elbow
        local hold = kind and HELD_POSES.walk[kind]
        if hold ~= nil and hold.arm ~= nil then
            self.holdPoses[slot][bones[1]].rotation = forward * math.rad(hold.arm)
            self.holdPoses[slot][bones[2]].rotation = forward * math.rad(hold.elbow or 0)
            transformer:SetPower("hold_" .. slot, 1)
        else
            transformer:SetPower("hold_" .. slot, 0)
        end
    end
    -- Where in the walk cycle the body is, what a staff steps with(see Humanoid.updateHeld)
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
    -- Player base movement comes from the constants, so saves made with older values get the current ones
    self.movement.baseMaxSpeed = BASE_MOVE_SPEED
    self.movement.baseJumpHeight = BASE_JUMP_HEIGHT
    self.direction = playerTable.last_direction
    self.last_direction = playerTable.last_direction
    self.hpBar = playerTable.hpBar
    self.manaBar = playerTable.manaBar
    self.knowledge = Knowledge.fromData(playerTable.knowledge)     -- Saves from before rune knowledge know the starting runes
    -- Level, experience and the stats the points went into, saves from before levels start at level 1
    self.level = math.max(1, math.floor(tonumber(playerTable.level) or 1))
    self.xp = math.max(0, tonumber(playerTable.xp) or 0)
    self.statPoints = math.max(0, math.floor(tonumber(playerTable.statPoints) or 0))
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
    -- A hand holding a shield or staff keeps its arm bent instead of swinging(see updateHeld), off until it holds one
    self.holdPoses = {}
    for slot, bones in pairs(HOLD_BONES) do
        self.holdPoses[slot] = {[bones[1]] = {rotation = 0}, [bones[2]] = {rotation = 0}}
        transformer:SetTransform("hold_" .. slot, self.holdPoses[slot], bones)
        transformer:SetPriority("hold_" .. slot, 1, bones)
    end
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
    if self.deathTimer ~= nil or DEBUG_GOD then
        return
    end
    -- A shield can block the whole hit, then the mana shield takes what is left after armor(see updateShield)
    local combat = self.combatStats
    if combat and (combat.blockChance or 0) > 0 and damage > 0 and love.math.random() < combat.blockChance then
        local x, y = self.body:getWorldCenter()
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
    self.hpBar.currentHP = math.max(0, self.hpBar.currentHP - taken)
    self:selfHit()
    if self.hpBar.currentHP <= 0 then
        Statuses.died(self)     -- A wildfire burn passes on
        self:die()
    elseif taken > 0 then
        GearEvents.fire(self, "hurt", {damage = taken, source = source})   -- Its gear reacts(see magic/gearEvents)
    end
end

function Player:die()
    -- The respawn countdown starts(see update and the countdown in UIHandler:draw), what burned or poisoned it stops
    self.hpBar.currentHP = 0
    self.deathTimer = RESPAWN_TIME
    self.statuses = nil
    self.statsDirty = true      -- A frost slow goes with the statuses
end


function Player:isDead()
    return self.deathTimer ~= nil
end


function Player:respawn()
    -- Back to the spawn with full hp and mana, nothing else is lost for now
    self.deathTimer = nil
    self.body:setPosition(self.spawnX, self.spawnY)
    self.body:setLinearVelocity(0, 0)
    self.body:setGravityScale(self:gravityScale())
    self.hpBar.currentHP = self.hpBar.maxHP
    self.manaBar.currentMana = self.manaBar.maxMana
end


return Player