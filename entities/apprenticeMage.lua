local Zombie = require "entities.zombie"
local Entity = require "entities.entity"
local Movement = require "components.movement"
local ManaBar = require "components.manaBar"
local Spell = require "magic.spell"
local Tools = require "items.tools"
local EnemyCasting = require "magic.enemyCasting"
local Humanoid = require "animations.humanoid"

-- Apprentice mages, the first enemies that fight with real spells(see magic/enemyCasting): they guard mage towers,
-- keep their distance like an archer and build a cast circle at the player, a full freeze breaks it
-- Each one knows a fire or a frost bullet, its mana and Intelligence decide how often and how hard it casts
-- From MAGE_WAND_LEVEL some hold a wand, later staves too, built from better parts the higher their level(see
-- Zombie:rollTool). It works for them like for the player, and a better core lets them put more runes in their spell
local ApprenticeMage = Zombie:new()
registerEntity("ApprenticeMage", ApprenticeMage)
ApprenticeMage.entityName = "ApprenticeMage"
ApprenticeMage.skin = "apprentice_mage"
ApprenticeMage.hp = MAGE_HP
ApprenticeMage.footstep = {length = 1.25, volume = 0.7}
-- Arcane dust for Arcane Ink, now and then a blank scroll it was writing on
ApprenticeMage.loot = {{item = "ArcaneDust", min = 1, max = 2, chance = 0.7}, {item = "BlankScroll", chance = 0.2}}
ApprenticeMage.xpReward = MAGE_XP
-- Where its level's stat points go: spell damage, then mana regen and cast speed, then more mana
ApprenticeMage.build = {intelligence = 4, concentration = 3, wisdom = 2, constitution = 1}

-- The wands and staves it can hold, from what level, weight against each other(see Zombie:rollTool)
ApprenticeMage.holds = {
    tools = {{kind = "Wand", level = MAGE_WAND_LEVEL, weight = 3}, {kind = "Staff", level = MAGE_STAFF_LEVEL, weight = 2}},
    chance = MAGE_TOOL_CHANCE, perLevel = MAGE_TOOL_CHANCE_LEVEL, max = MAGE_TOOL_CHANCE_MAX, drop = MAGE_TOOL_DROP,
}

local SPELLS = {"Fire", "Frost"}
-- Runes added to its bullet in this order, every one that fits in the complexity its cores give
local EXTRA_RUNES = {"Damage", "Split", "Pierce", "Speed", "Damage"}

-- How the arms hang while it holds something, degrees forward from hanging down: {upper arm, elbow}
local WAND_ARM = {30, 25}
local FREE_ARM = {8, 12}
local FREE_SWING = 14       -- The empty hand swings this far with the steps
local GEAR_ARM_BONES = {"right_hand", "left_hand", "right_forearm", "left_forearm"}


function ApprenticeMage:new(x, y)
    local mage = Zombie.new(self, x, y)
    if x == nil or y == nil then
        return mage
    end
    mage.movement = Movement(MAGE_SPEED, BASE_JUMP_HEIGHT)
    mage.contactDamage = MAGE_TOUCH
    mage.manaBar = ManaBar(MAGE_MANA, MAGE_MANA, MAGE_MANA_REGEN)
    -- Its own spell, made new for every mage so each has its own cooldown
    mage.element = SPELLS[love.math.random(1, #SPELLS)]
    mage:learnSpell()
    mage.statsDirty = true
    return mage
end


local function bullet(runes)
    local slots = {}
    for i = 1, SPELL_SLOTS do
        slots[i] = runes[i] or false
    end
    return Spell:new("Bullet", slots)
end


function ApprenticeMage:learnSpell()
    -- Its bullet of its element, with the extra runes the cores of its wand or staff have the complexity for
    local runes = {self.element}
    local spell = bullet(runes)
    local tool = self.equipment and self.equipment.mainHand
    local limit = spell:getParams().complexity + (tool and Tools.effect(self.equipment).complexity or 0)
    for i, rune in ipairs(EXTRA_RUNES) do
        runes[#runes + 1] = rune
        local bigger = #runes <= SPELL_SLOTS and bullet(runes) or nil
        if bigger ~= nil and bigger:getParams().complexity <= limit then
            spell = bigger
        else
            runes[#runes] = nil
        end
    end
    self.spells = {spell}
end


function ApprenticeMage:setGear(data)
    Zombie.setGear(self, data)
    self:learnSpell()
end


function ApprenticeMage:rollGear()
    Zombie.rollGear(self)
    if self.element ~= nil then
        self:learnSpell()       -- Another wand, another spell(new rolls before it has its element)
    end
end


function ApprenticeMage:armSetup()
    -- Its arms bend at the elbow too, for what it holds
    Zombie.armSetup(self)
    local transformer = self.anim.actor:GetTransformer()
    for i, bone in ipairs(GEAR_ARM_BONES) do
        self.armPose[bone] = self.armPose[bone] or {rotation = 0}
    end
    transformer:SetTransform("arms", self.armPose, GEAR_ARM_BONES)
    transformer:SetPriority("arms", 1, GEAR_ARM_BONES)
    transformer:SetPower("arms", 1)
end


function ApprenticeMage:castAt(dirX, dirY)
    -- Its spell just went off that way(see Spell:shoot, on a joined computer see network/spellSync), the arms point there
    self.thrust = {time = MAGE_THRUST_TIME, x = dirX, y = dirY}
end


function ApprenticeMage:update(dt)
    local foe = self:foe()     -- The player it is after(see Enemy:foe)
    if self.dying ~= nil then
        self:updateDying(dt)
        return
    end
    if not self:keepLoaded() then
        return
    end
    Entity.update(self, dt)
    EnemyCasting.update(self, dt)
    self:hitManaBlocks(dt)
    groundRay(self)
    self.body:setGravityScale(self:gravityScale())

    -- Keeps its distance while it can see the player, stands still while it builds a circle
    local x, y = self.body:getWorldCenter()
    local px, py = foe.body:getWorldCenter()
    local vx, vy = self.body:getLinearVelocity()
    local dx = px - x
    local side = dx > 0 and 1 or -1
    local far = math.abs(dx)
    local walking = false
    vx = self.movement.pushX or 0
    if self:notices(dx, py - y) or self:alerted() then
        self:face(side > 0 and "right" or "left")
        if self.casting == nil then
            if far < MAGE_RANGE[1] then
                vx, walking = vx - side * self.movement.maxSpeed, true
            elseif far > MAGE_RANGE[2] then
                vx, walking = vx + side * self.movement.maxSpeed, true
            end
        end
    end
    if walking then
        vy = self:stepUp(vx > 0 and 1 or -1) or vy      -- Jumps up what is in its way
    end
    self.body:setLinearVelocity(vx, vy)
    self:updateAnimation(dt, walking)
end


local function armAlong(dx, dy)
    -- The arm angle that points along dx, dy, bone angle 0 points down
    return math.atan2(-dx, dy)
end


function ApprenticeMage:updateAnimation(dt, walking)
    -- The zombie walk, with the arms raised toward its circle while it casts
    -- With a wand or staff it holds that the way the player does: at its side while it walks, the wand pointed at the
    -- circle or the staff raised while it builds, and both thrust at the player when the spell goes off
    Zombie.updateAnimation(self, dt, walking)
    self:poseArms(dt, walking)
end


function ApprenticeMage:poseArms(dt, walking)
    -- The arms for its circle, its cast and what it holds, true when there is anything to pose them for(bound automatons
    -- hold and cast the same way, see entities/automaton)
    if self.thrust ~= nil then
        self.thrust.time = self.thrust.time - dt
        if self.thrust.time <= 0 then
            self.thrust = nil
        end
    end
    local pose = self.armPose
    local kind = self.heldKinds and self.heldKinds.main
    local forward = self.facing == "left" and 1 or -1      -- Turning an arm this way points it forward
    local stride = self.walkTime * 2 * math.pi / self.WALK_CYCLE
    pose.right_forearm.rotation, pose.left_forearm.rotation = 0, 0

    local aim = nil
    if self.casting ~= nil then
        local x, y = self.body:getWorldCenter()
        local cx, cy = EnemyCasting.circlePosition(self)
        aim = armAlong(cx - x, cy - (y - self.height * 0.2))
    elseif self.thrust ~= nil then
        aim = armAlong(self.thrust.x, self.thrust.y)
    end

    if aim ~= nil and kind == "staff" then
        local angle = self.casting ~= nil and forward * math.rad(STAFF_RAISE) or aim
        pose.right_hand.rotation = angle
        pose.left_hand.rotation = angle - forward * math.rad(STAFF_GRIP)       -- Lower on the staff
    elseif aim ~= nil and kind == "wand" then
        pose.right_hand.rotation = aim
        pose.left_hand.rotation = aim + 0.3
    elseif aim ~= nil then
        pose.right_hand.rotation = aim - 0.15
        pose.left_hand.rotation = aim + 0.15
    elseif kind ~= nil then
        local hold = HELD_POSES.walk[kind]
        local arm, elbow = hold.arm or WAND_ARM[1], hold.elbow or WAND_ARM[2]
        local swing = walking and math.sin(stride) * FREE_SWING or 0
        pose.right_hand.rotation = forward * math.rad(arm)
        pose.right_forearm.rotation = forward * math.rad(elbow)
        pose.left_hand.rotation = forward * math.rad(FREE_ARM[1] + swing)
        pose.left_forearm.rotation = forward * math.rad(FREE_ARM[2])
    end
    if kind ~= nil then
        Humanoid.setHeldPose(self.anim, "main", (aim ~= nil and HELD_POSES.cast or HELD_POSES.walk)[kind])
        self.anim.stride = walking and stride or nil     -- A staff steps with it
    end
    return aim ~= nil or kind ~= nil
end


function ApprenticeMage:load(data)
    self.element = data.element or self.element     -- A save keeps the element, the spell is made new
    Zombie.load(self, data)
    self.manaBar = data.manaBar or self.manaBar
    self:learnSpell()
end

return ApprenticeMage
