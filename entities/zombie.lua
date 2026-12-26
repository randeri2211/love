local Enemy = require "entities.enemy"
local Entity = require "entities.entity"
local Movement = require "components.movement"
local Humanoid = require "animations.humanoid"
local Elements = require "magic.elements"
local ElementFx = require "magic.elementFx"
local EnemyCasting = require "magic.enemyCasting"
local Levels = require "components.stats.levels"
local Equipment = require "components.equipment"
local Equipments = require "items.equipments"
local Tools = require "items.tools"
local binser = require "libraries.binser.binser"

-- A slow humanoid that shambles toward the player with its arms out, the same body as the player
local Zombie = Enemy:new()
registerEntity("Zombie", Zombie)
Zombie.loot = {{item = "RottenFlesh", chance = 0.6}}     -- Every variant drops it too(see Enemy.loot)
-- Where it appears(see placeInBiomes in registry): biome, where("surface" or "cave"), weight against the others there,
-- group size, and time("day" or "night", any time when left out). Read with rawget, the variants have their own
Zombie.spawns = {
    {biome = "Plains", where = "surface", weight = 10, group = {2, 4}, time = "night"},
    {biome = "Desert", where = "surface", weight = 3, group = {1, 3}, time = "night"},
    {biome = "Snow", where = "surface", weight = 3, group = {1, 3}, time = "night"},
    {biome = "Marsh", where = "surface", weight = 3, group = {1, 3}, time = "night"},
    {biome = "Caves", where = "cave", weight = 6, group = {1, 2}},
    {biome = "Deep", where = "cave", weight = 4, group = {2, 3}},
}
Zombie.skin = ZOMBIE_SKIN
Zombie.hp = ZOMBIE_HP
Zombie.footstep = {length = 1.25, volume = 0.9, pitch = 0.85}       -- As far as a step of its shuffle goes
Zombie.xpReward = ZOMBIE_XP     -- Times its level, to the player when it dies
-- Where its level's stat points go: mostly tougher, then a harder touch, a little faster
Zombie.build = {constitution = 5, strength = 3, swiftness = 2}
local AURA_RATE = 5     -- Element particles a second around an elemental zombie, so it can be told apart from far

local ARM_BONES = {"right_hand", "left_hand"}
local ARM_REACH = math.rad(12)      -- Arms point a little below level, reaching for the player
local ARM_SPREAD = math.rad(6)      -- Small angle between the arms so they dont draw on top of each other
local ARM_BOB = math.rad(7)         -- How far the arms sway while it walks
local WALK_CYCLE = 1.4              -- Seconds per shuffling step cycle
Zombie.WALK_CYCLE = WALK_CYCLE      -- For enemies that step what they hold with it(see ApprenticeMage)
-- Swipe shown when a touch hits the player: arms snap up, swing down past level, then settle back
local SWIPE_RAISE = math.rad(65)    -- How far the arms go up
local SWIPE_STRIKE = math.rad(40)   -- How far past level they swing down
local SWIPE_UP_TIME = 0.08
local SWIPE_DOWN_TIME = 0.1
local SWIPE_RECOVER_TIME = 0.3

-- Short dragging steps with a nodding head, the arms come from the arm pose instead(see armSetup)
local WALK = {
    right = {
        {0, {head = 6}},
        {0.25, {head = 12, right_leg = 20, left_leg = -20}},
        {0.5, {head = 6}},
        {0.75, {head = 12, right_leg = -20, left_leg = 20}},
        {1, {head = 6}},
    },
    left = {
        {0, {head = -6}},
        {0.25, {head = -12, right_leg = 20, left_leg = -20}},
        {0.5, {head = -6}},
        {0.75, {head = -12, right_leg = -20, left_leg = 20}},
        {1, {head = -6}},
    },
}


function Zombie:new(x, y)
    local zombie = Entity:new(x, y, self.hp)
    setmetatable(zombie, self)
    self.__index = self

    if x == nil or y == nil then
        return zombie
    end
    zombie.name = self.entityName or "Zombie"
    zombie.width = PLAYER_WIDTH
    zombie.height = PLAYER_HEIGHT
    zombie.radius = zombie.width / 2
    zombie.movement = Movement(ZOMBIE_SPEED, BASE_JUMP_HEIGHT)
    zombie.hpBar.regen = 0
    zombie.hpBar.baseRegen = 0
    zombie.contactDamage = ZOMBIE_CONTACT_DAMAGE    -- Hurts the player by touching them(see Player:checkContactDamage)
    -- Stronger the further from spawn and the deeper it is, its points spread by its build(see components/stats/levels)
    Levels.setLevel(zombie, Levels.roll(Levels.forPosition(x, y)), self.build)
    zombie.direction = "right"
    zombie.walkTime = 0     -- Drives the arm sway

    zombie:setBody()
    zombie:animationSetup()
    zombie:rollGear()
    return zombie
end


function Zombie:rollGear()
    -- What it wears and holds for its level, rolled when it is made and again when a structure gives it another level
    -- It is real equipment: defense, set bonuses and what a wand does to spells all count(see CombatStats)
    self.equipment = nil
    self:rollArmor()
    self:rollTool()
    self:showGear()
end


function Zombie.gearChance(gear, level)
    -- Chance of a piece of gear at a level: chance at level 1, perLevel more for each level after, at most max
    return math.min(gear.max or 1, (gear.chance or 1) + (gear.perLevel or 0) * ((level or 1) - 1))
end


function Zombie:rollTool()
    -- A class that holds wands or staves(class.holds = {tools = {{kind, level, weight}}, chance, perLevel, max, drop})
    -- gets one with its chance: a kind its level is high enough for, built from the parts of its level(see Tools.roll)
    local holds = self.holds
    if holds == nil then
        return
    end
    local level = self.level or 1
    local kinds, total = {}, 0
    for i, tool in ipairs(holds.tools) do
        if level >= (tool.level or 1) then
            table.insert(kinds, tool)
            total = total + (tool.weight or 1)
        end
    end
    if #kinds == 0 or love.math.random() >= Zombie.gearChance(holds, level) then
        return
    end
    local roll, picked = love.math.random() * total, kinds[#kinds]
    for i, tool in ipairs(kinds) do
        roll = roll - (tool.weight or 1)
        if roll < 0 then
            picked = tool
            break
        end
    end
    self.equipment = self.equipment or Equipment()
    self.equipment.mainHand = Tools.roll(picked.kind, level) or false
end


function Zombie:rollArmor()
    -- A class that wears armor(class.wears = {set, chance, perLevel, max, drop}) puts on each piece of the set with its
    -- chance(see gearChance), so no two look the same, and each piece can drop when it dies(see dropLoot)
    -- Any humanoid enemy, a mod's too, can wear any armor set
    local wears = self.wears
    if wears == nil or ARMOR_SET_REGISTRY[wears.set] == nil then
        return
    end
    self.equipment = self.equipment or Equipment()
    for i, slot in ipairs(ARMOR_SLOTS) do
        local name = wears.set .. slot.word
        if ITEM_REGISTRY[name] ~= nil and love.math.random() < Zombie.gearChance(wears, self.level) then
            self.equipment[slot.name] = {item = name, count = 1}
        end
    end
end


function Zombie:showGear()
    -- Puts what it wears on the body and what it holds in its hands(see Humanoid.showEquipment)
    self.statsDirty = true
    if self.anim == nil or (self.wears == nil and self.holds == nil) then
        return
    end
    self.heldKinds = Humanoid.showEquipment(self.anim, self.equipment or {}, HELD_POSES.walk)
end


function Zombie:setGear(data)
    -- Wears saved gear, or the gear its original on the host wears(see Equipments.toData)
    self.equipment = Equipments.fromData(data)
    self:showGear()
end


function Zombie:dropLoot()
    -- Its loot table, then each armor piece it wore and the tool it held with the class's drop chances
    Enemy.dropLoot(self)
    if self.equipment == nil then
        return
    end
    local x, y = self.body:getWorldCenter()
    local tool = self.equipment.mainHand
    if tool and self.holds ~= nil and love.math.random() < (self.holds.drop or 0) then
        map.drops:spawn(tool.item, 1, x, y, true, nil, tool.data)      -- With its parts
    end
    if self.wears == nil then
        return
    end
    for i, slot in ipairs(ARMOR_SLOTS) do
        local stack = self.equipment[slot.name]
        if stack and love.math.random() < (self.wears.drop or 0) then
            map.drops:spawn(stack.item, 1, x, y)
        end
    end
end


function Zombie:setBody()
    -- Same capsule as the player: a box with a circle at the top and bottom, so it slides up over block edges
    self.body:setFixedRotation(true)
    self.body:setSleepingAllowed(false)
    self.body:setGravityScale(1)
    self.body:setLinearDamping(LINEAR_DAMPING)

    local shapes = {
        love.physics.newRectangleShape(self.width * 0.9, self.height - self.radius * 2),
        love.physics.newCircleShape(0, -(self.height - self.width) / 2, self.radius),
        love.physics.newCircleShape(0, (self.height - self.width) / 2, self.radius),
    }
    self.fixtures = {}
    for i, shape in ipairs(shapes) do
        local fixture = love.physics.newFixture(self.body, shape, 1)
        fixture:setCategory(ENEMY_CATEGORY)
        fixture:setGroupIndex(-ENEMY_CATEGORY)
        fixture:setRestitution(0)
        fixture:setFriction(0)          -- Walking into a wall in the air would hold it there
        fixture:setUserData(self)       -- Contacts and queries find the zombie straight from its fixtures
        self.fixtures[i] = fixture
    end
end


function Zombie:isFixture(fixture)
    for i, own in ipairs(self.fixtures) do
        if own == fixture then
            return true
        end
    end
    return false
end


-- Animation
function Zombie:animationSetup()
    self.anim = Humanoid.build(self.width, self.height, self.skin)
    self.animations = {
        right = Humanoid.walk(self.anim, WALK_CYCLE, WALK.right),
        left = Humanoid.walk(self.anim, WALK_CYCLE, WALK.left),
    }
    local transformer = self.anim.actor:GetTransformer()
    transformer:SetTransform("walk", self.animations.right.animation)
    transformer:SetPower("walk", 0)
    self:armSetup()
    self:face(self.direction)
end


function Zombie:armSetup()
    -- Arms held out in front over the walk, on the hand bones only(like the player cast pose)
    local transformer = self.anim.actor:GetTransformer()
    self.armPose = {right_hand = {rotation = 0}, left_hand = {rotation = 0}}
    transformer:SetTransform("arms", self.armPose, ARM_BONES)
    transformer:SetPriority("arms", 1, ARM_BONES)
    transformer:SetPower("arms", 1)
end


function Zombie:face(direction)
    if direction ~= self.facing then
        self.facing = direction
        self.anim.actor:GetTransformer():SetTransform("walk", self.animations[direction].animation)
        Humanoid.face(self.anim, direction)
    end
end


function Zombie:swipeArmAngle()
    -- Extra arm angle for the swipe, positive is down in front for a zombie facing right, mirrored when facing left
    local swipe = self.swipe
    if swipe == nil then
        return 0
    end
    local t = swipe.time
    local angle
    if t < SWIPE_UP_TIME then
        angle = -SWIPE_RAISE * t / SWIPE_UP_TIME
    elseif t < SWIPE_UP_TIME + SWIPE_DOWN_TIME then
        local p = (t - SWIPE_UP_TIME) / SWIPE_DOWN_TIME
        angle = -SWIPE_RAISE + (SWIPE_STRIKE + SWIPE_RAISE) * p
    else
        local p = math.min(1, (t - SWIPE_UP_TIME - SWIPE_DOWN_TIME) / SWIPE_RECOVER_TIME)
        angle = SWIPE_STRIKE * (1 - p)
    end
    return swipe.side * angle
end


function Zombie:onMeleeHit(target)
    -- Its touch just hurt the target(the player, or a mana block it clawed at), the arms swipe at them
    local x = self.body:getWorldCenter()
    local targetX = target.body ~= nil and target.body:getWorldCenter() or target.x + target.width / 2
    local side = targetX >= x and 1 or -1
    self:face(side > 0 and "right" or "left")
    self.swipe = {time = 0, side = side}
end


function Zombie:updateAnimation(dt, walking)
    local transformer = self.anim.actor:GetTransformer()
    transformer:SetPower("walk", walking and 1 or 0)
    if walking then
        local vars = transformer:GetVariables("walk")
        vars.time = vars.time + dt
        self.walkTime = self.walkTime + dt
    end

    -- Bone angle 0 points down(the skeleton is turned to stand up), so reaching right is -90 degrees and left is 90
    local forward = self.facing == "right" and -math.pi / 2 + ARM_REACH or math.pi / 2 - ARM_REACH
    local sway = math.sin(self.walkTime * 2 * math.pi / WALK_CYCLE) * ARM_BOB
    if self.swipe ~= nil then
        sway = 0
        self.swipe.time = self.swipe.time + dt
        if self.swipe.time >= SWIPE_UP_TIME + SWIPE_DOWN_TIME + SWIPE_RECOVER_TIME then
            self.swipe = nil
        end
    end
    local swing = self:swipeArmAngle()
    self.armPose.right_hand.rotation = forward - ARM_SPREAD + sway + swing
    self.armPose.left_hand.rotation = forward + ARM_SPREAD - sway + swing

    -- Red flash after a hit
    self.flashTime = math.max(0, (self.flashTime or 0) - dt)
    if self.flashTime > 0 then
        Humanoid.setTint(self.anim, HIT_TINT[1], HIT_TINT[2], HIT_TINT[3])
    else
        Humanoid.setTint(self.anim, 1, 1, 1)
    end

    if self.dying == nil then
        local x, y = self.body:getWorldCenter()
        Humanoid.place(self.anim, x, y, self.height)
    end
    self.poseStale = true       -- The bones are worked out when it is drawn, so one off screen costs nothing(see draw)
end


-- Behavior
function Zombie:netState()
    -- A copy swings its arms when this one does(see Enemy:netState)
    local state = Enemy.netState(self)
    state.swipe = self.swipe ~= nil and self.swipe.side or nil
    if self.wears ~= nil or self.holds ~= nil then
        -- Only the slots with something in them
        state.gear = {}
        for slot, stack in pairs(self.equipment or {}) do
            if stack then
                state.gear[slot] = {item = stack.item, count = 1, data = stack.data}
            end
        end
    end
    return state
end


function Zombie:applyNetState(state)
    Enemy.applyNetState(self, state)
    local side = tonumber(state.swipe)
    if side ~= nil and self.swipe == nil then
        self.swipe = {time = 0, side = side < 0 and -1 or 1}
    end
    -- It wears what the host's one wears(a copy rolled its own when it was made), put on when that changes
    if type(state.gear) == "table" then
        local key = binser.serialize(state.gear)
        if key ~= self.gearKey then
            self.gearKey = key
            self:setGear(state.gear)
        end
    end
end


function Zombie:update(dt)
    local foe = self:foe()     -- The player it is after(see Enemy:foe)
    if self.dying ~= nil then
        self:updateDying(dt)
        return
    end

    -- Far from the player it freezes on the ground, unless something is happening to it(see Enemy:keepLoaded)
    if not self:keepLoaded() then
        return
    end
    local x, y = self.body:getWorldCenter()
    if self.contactElement ~= nil then
        ElementFx.trail({self.contactElement}, x, y, self.width / 2, AURA_RATE, dt)
    end

    Entity.update(self, dt)
    EnemyCasting.update(self, dt)      -- Zombies that know spells cast them(see magic/enemyCasting)
    self:hitManaBlocks(dt)             -- Clawing at mana blocks in its way
    groundRay(self)
    self.body:setGravityScale(self:gravityScale())     -- Self spells on it can make it lighter

    local px, py = foe.body:getWorldCenter()
    local vx, vy = self.body:getLinearVelocity()
    local dx = px - x
    local side = dx > 0 and 1 or -1

    -- Shambles toward the player once it is close enough to notice them
    local near = self:notices(dx, py - y)
    local chasing = (near or self:alerted()) and math.abs(dx) > self.width / 2
    vx = self.movement.pushX or 0
    -- It stands still while it builds a cast circle, turned toward the player
    if self.casting ~= nil then
        self:face(side > 0 and "right" or "left")
    elseif chasing then
        self:face(side > 0 and "right" or "left")
        vx = vx + side * self.movement.maxSpeed
        vy = self:stepUp(side) or vy        -- Jumps up what is in its way
    end
    self.body:setLinearVelocity(vx, vy)

    self:updateAnimation(dt, chasing)
end


-- Hit and Death
function Zombie:damage(damage, power, kind, source)
    if self.dying ~= nil then
        return
    end
    self.flashTime = HIT_FLASH_TIME
    self.lastHitTime = spells.time      -- Keeps it awake for a while(see Enemy:isAwake)
    Entity.damage(self, damage, power, kind, source)
end


function Zombie:die()
    -- Falls over backwards from where it faced, then fades out(see updateDying)
    local x, y = self.body:getWorldCenter()
    self.dying = 0
    self.swipe = nil
    self.contactDamage = 0
    self.deathFeet = {x, y + self.height / 2}
    self.deathSide = self.facing == "right" and -1 or 1     -- Way the head falls
end


function Zombie:updateDying(dt)
    -- Bodies cant be turned off inside the physics callback that killed it, so it happens here
    if self.body:isActive() then
        self.body:setActive(false)
    end
    self.dying = self.dying + dt

    local fall = math.min(1, self.dying / DEATH_FALL_TIME)
    fall = fall * fall      -- Speeds up as it tips over
    Humanoid.tilt(self.anim, self.deathFeet[1], self.deathFeet[2], self.deathSide * fall * math.pi / 2)

    local fade = math.max(0, (self.dying - DEATH_FALL_TIME) / DEATH_FADE_TIME)
    Humanoid.setAlpha(self.anim, 1 - fade)
    self:updateAnimation(dt, false)

    if fade >= 1 then
        self:destroy()
    end
end


function Zombie:draw()
    -- Enemies:draw only draws the ones on screen. Nothing else reads the bones, so working them out here instead of in
    -- updateAnimation gives the same picture
    if self.poseStale then
        self.anim.actor:Update(0)
        self.poseStale = false
        if self.holds ~= nil then
            Humanoid.updateHeld(self.anim, love.timer.getTime())      -- What the hands hold follows the arms
        end
    end
    self.anim.actor:Draw()
end


function Zombie:load(data)
    -- Position comes from new(x, y), the rest from the save
    self.hpBar = data.hpBar or self.hpBar
    -- A structure guard keeps the gear it had(new rolled its own first)
    if (self.wears ~= nil or self.holds ~= nil) and type(data.equipment) == "table" then
        self:setGear(data.equipment)
    end
    self.statsDirty = true
    self.lastHitTime = nil      -- The game clock starts over when a world loads
end


-- Elemental zombies: the same body and walk, their own skin, a touch of their element and resistances(see Enemy)
-- touch is how strong the statuses their touch leaves are(Elements.valuesFor), resistances block their own element
-- and leave them weak to its opposite. drop is a shard of their element on top of the rotten flesh(the elemental
-- charms are made from them, see items/trinkets)
local VARIANTS = {
    {name = "ScorchedZombie", skin = "zombie_scorched", hp = 50, element = "Fire", touch = {Fire = 0.75}, resistances = {Fire = 50, Frost = -50},
        drop = {item = "Cinder", chance = 0.35},
        spawns = {{biome = "Desert", where = "surface", weight = 8, group = {2, 3}, time = "night"}, {biome = "Deep", where = "cave", weight = 4, group = {1, 2}}}},
    {name = "FrostbittenZombie", skin = "zombie_frostbitten", hp = 50, element = "Frost", touch = {Frost = 1}, resistances = {Frost = 50, Fire = -50},
        drop = {item = "RimeShard", chance = 0.35},
        spawns = {{biome = "Snow", where = "surface", weight = 8, group = {2, 3}, time = "night"}, {biome = "Deep", where = "cave", weight = 4, group = {1, 2}}}},
    {name = "RottingZombie", skin = "zombie_rotting", hp = 42, element = "Poison", touch = {Poison = 1}, resistances = {Poison = 50, Fire = -25},
        drop = {item = "BlightShard", chance = 0.35},
        spawns = {{biome = "Marsh", where = "surface", weight = 7, group = {2, 3}, time = "night"}, {biome = "Caves", where = "cave", weight = 8, group = {1, 2}}, {biome = "Deep", where = "cave", weight = 6, group = {2, 3}}}},
}
for i, variant in ipairs(VARIANTS) do
    local class = Zombie:new()
    class.entityName = variant.name
    class.skin = variant.skin
    class.hp = variant.hp
    class.contactElement = variant.element
    class.contactElements = Elements.valuesFor(variant.touch)
    class.resistances = variant.resistances
    class.spawns = variant.spawns
    if variant.drop ~= nil then
        class.loot = {Zombie.loot[1], variant.drop}
    end
    registerEntity(variant.name, class)
end

return Zombie
