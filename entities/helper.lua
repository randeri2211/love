local Entity = require "entities.entity"
local Humanoid = require "animations.humanoid"
local Pathfinder = require "world_utils.pathfinder"
local Players = require "entities.players"
local Zombie = require "entities.zombie"
local ApprenticeMage = require "entities.apprenticeMage"
local Equipment = require "components.equipment"
local Equipments = require "items.equipments"
local EnemyCasting = require "magic.enemyCasting"
local HelperWork = require "entities.helperWork"
local Inventories = require "items.inventories"
local Items = require "items.items"
local Levels = require "components.stats.levels"
local CombatStats = require "components.stats.combatStats"
local HPBar = require "components.hpBar"
local ManaBar = require "components.manaBar"
local Movement = require "components.movement"
local Statuses = require "magic.statuses"
local binser = require "libraries.binser.binser"

-- A bound helper(see docs/game-design: Bound helpers): walks its stone's area on real routes(see world_utils/pathfinder)
-- It follows a route move by move: a step to the side, a ride in a lift, or a jump whose arc was checked when the route
-- was made and is followed exactly, so it gets where the search said it can
-- Between fights it makes what its stone was told to(see entities/helperWork)
-- Without a job it walks between the points its owner set(see patrol), without those it picks somewhere it can come
-- back from, goes there, waits and picks again. Only blocks touch it then
-- A spell with the Damage rune among those its stone was taught makes it a guard: it casts them at enemies like a mage
-- does(see magic/enemyCasting), and enemies fight back. Its level, gear and mana count like a player's, its spells never
-- break blocks, and when it falls its stone makes it again
local Helper = Entity:new()
registerEntity("Helper", Helper)
Helper.helper = true
Helper.mireProof = true
Helper.voice = "player"
Helper.alliedWithPlayer = true      -- Its spells pass through players and helpers(see Players.spares)
Helper.WALK_CYCLE = HELPER_WALK_CYCLE
Helper.holdsLasers = true           -- Its Laser stays on its enemy(see beaming)
Helper.castRingTime, Helper.castRuneTime, Helper.castRestTime = PLAYER_CAST_RING_TIME, PLAYER_CAST_RUNE_TIME, HELPER_CAST_REST

local CLOSE = 2             -- Pixels from a spot that count as there
local LATE = 0.4            -- Seconds a jump can take longer than planned before it is given up
local STUCK = 0.8           -- Seconds a step or ride can go nowhere before it is given up
local KNOCKED = 0.35        -- Seconds a hit throws it off its route
local SHOT_ROOM = 2         -- Pixels a shot needs clear on each side over its own size
local CROWDED = 25          -- Tiles further it goes to fight from somewhere without enemies
local GIVE_UP = {2, 16}     -- Seconds it leaves an enemy alone that it found no place to fight from, for the others:
                            -- the first time, and the most after doubling each time. Until the enemy goes somewhere else
local NEAREST = 2.5         -- Tiles from an enemy it goes when there is no shot from further away
local CARRY_SIZE = 15       -- Pixels, the item in its hands
local STUCK_COLOR = {1, 0.8, 0.3}
local BEAM_SECONDS = 1.5    -- Seconds of a held laser it wants the mana for before it starts one
local LOOKS = 200            -- Most lines of sight checked for one place to fight from


function Helper:new(x, y)
    local helper = Entity:new(x, y, HELPER_HP)
    setmetatable(helper, self)
    self.__index = self
    if x == nil then
        return helper
    end
    helper.name = "Helper"
    helper.width, helper.height, helper.radius = PLAYER_WIDTH, PLAYER_HEIGHT, PLAYER_WIDTH / 2
    helper.direction, helper.walkTime = "right", 0
    helper.wait = HELPER_REST[1]
    helper.lost = 0         -- Seconds it has been without a way home
    helper.arrivals, helper.failures, helper.rescues = 0, 0, 0     -- Counted for the tests
    helper:setBody()
    helper.anim = Humanoid.build(helper.width, helper.height, HELPER_SKIN)
    helper.animations = {
        right = Humanoid.walk(helper.anim, HELPER_WALK_CYCLE, PLAYER_WALK.right),
        left = Humanoid.walk(helper.anim, HELPER_WALK_CYCLE, PLAYER_WALK.left),
    }
    local transformer = helper.anim.actor:GetTransformer()
    transformer:SetTransform("walk", helper.animations.right.animation)
    transformer:SetPower("walk", 0)
    ApprenticeMage.armSetup(helper)     -- Its arms cast and hold things like a mage's
    transformer:SetPower("arms", 0)
    helper:face("right")
    helper.hpBar.regen, helper.hpBar.baseRegen = 0, 0       -- It heals between fights(see update)
    helper.manaBar.baseManaRegen = HELPER_MANA_REGEN
    helper.equipment, helper.guard = Equipment(), false
    helper.contactImmunity, helper.sinceHurt, helper.lookIn, helper.planIn = 0, 0, 0, 0
    return helper
end


function Helper:setBody()
    -- The player's capsule, touching only blocks
    Zombie.setBody(self)
    self.body:setLinearDamping(0)       -- A jump is planned without it
    for i, fixture in ipairs(self.fixtures) do
        fixture:setCategory(HELPER_CATEGORY)
        fixture:setGroupIndex(-HELPER_CATEGORY)
    end
    self:setGuard(false)
end


function Helper:setGuard(guard)
    -- Spells hit a guard(the enemies' ones, see Form:isCaster), they pass through a helper that doesnt fight
    self.guard = guard
    for i, fixture in ipairs(self.fixtures) do
        if guard then
            fixture:setMask(PLAYER_CATEGORY, ENEMY_CATEGORY, ITEM_CATEGORY)
        else
            fixture:setMask(PLAYER_CATEGORY, SPELLS_CATEGORY, ENEMY_CATEGORY, ITEM_CATEGORY)
        end
    end
end


function Helper:isGuard()
    return self.guard == true
end


function Helper.statsAt(level, equipment)
    -- The combat stats of a helper of that level wearing that, before there is one(its stone's screen)
    local one = {
        hpBar = HPBar(HELPER_HP, HELPER_HP, 0), manaBar = ManaBar(BASE_MANA, BASE_MANA, HELPER_MANA_REGEN),
        movement = Movement(BASE_MOVE_SPEED, BASE_JUMP_HEIGHT), stats = {}, equipment = equipment,
        selfBuff = function() return 1 end,
    }
    for i, stat in ipairs(Levels.STATS) do
        one.stats[stat] = 0
    end
    Levels.setLevel(one, level, HELPER_BUILD)
    return CombatStats(one), one
end


function Helper:learn(level, equipment, spells, guard)
    -- Takes on what its stone holds: its level, gear and spells({name, spell} each), and whether it guards
    Levels.setLevel(self, level, HELPER_BUILD)
    self.equipment = equipment
    self.spells, self.farming = {}, {}
    for i, entry in ipairs(spells) do
        -- Its farm work, in the order it was taught(see entities/helperWork)
        local params, fights = entry.spell:getParams(), Helper.fights(entry.spell)
        local farms = false
        for j, kind in ipairs({"harvest", "grow"}) do
            if params[kind] > 0 then
                farms = true
                table.insert(self.farming, {kind = kind, spell = entry.spell})
            end
        end
        if fights or not farms then
            table.insert(self.spells, entry.spell)      -- What it casts at enemies
        end
    end
    self.casting = nil
    if self.job ~= nil and self.job.stage == "tend" then
        HelperWork.stop(self)
    end
    self:letGo()
    if guard ~= self.guard then
        self:setGuard(guard)
    end
    self:showGear()
    self.statsDirty = true
end


function Helper.fights(spell)
    -- True for a spell with the Damage rune in it or in a circle it triggers, what makes a helper a guard
    for i = 1, SPELL_SLOTS do
        local name, child = spell:readSlot(spell.slots[i])
        if name == "Damage" or (child ~= nil and Helper.fights(child)) then
            return true
        end
    end
    return false
end


function Helper:receive(item, count)
    -- What it harvests goes in what it carries(see CropBlock:hand), returns what didnt fit
    return Inventories.add(self.stone.carried, item, count)
end


function Helper.reachOf(spell)
    -- About how far a spell gets, in pixels
    local params = spell:getParams()
    if spell.core == "Bullet" then
        return params.speed * params.lifetime
    end
    return params.reach or (params.radius or TILE_SIZE) + TILE_SIZE
end


function Helper:canReach(spell, who)
    if not self.sees then
        return false
    end
    if spell.core == "Laser" then
        -- Not until it can keep it on for a moment, with every bit of mana it would only flicker
        local mana, rate = self.manaBar, spell:getManaCost(self) / math.max(spell:getCooldown(self), 1 / 60)
        if mana.currentMana < math.min(rate * BEAM_SECONDS, mana.maxMana * 0.5) then
            return false
        end
    end
    local x, y = self.body:getWorldCenter()
    local tx, ty = who.body:getWorldCenter()
    return distance(x, y, tx, ty) <= Helper.reachOf(spell) * 0.95
end


function Helper:showGear()
    self.heldKinds = Humanoid.showEquipment(self.anim, self.equipment, HELD_POSES.walk)
end
Helper.castAt = ApprenticeMage.castAt
Helper.poseArms = ApprenticeMage.poseArms
Helper.isFixture = Zombie.isFixture
Helper.face = Zombie.face


function Helper:feet()
    local x, y = self.body:getWorldCenter()
    return x, y + self.height / 2
end


function Helper:locate()
    -- The node it stands at, nil in the air or where there is no room to stand
    local finder = self.stone.finder
    local x, feet = self:feet()
    local tx, ty = math.floor(x / TILE_SIZE), math.floor((feet - 6) / TILE_SIZE)
    if finder.grid.solid(tx, ty) then
        ty = ty - 1         -- On a block shorter than a tile
    end
    if finder:stands(tx, ty) then
        return tx, ty
    end
    local side = x - (tx + 0.5) * TILE_SIZE > 0 and 1 or -1     -- Over an edge, held by the tile beside it
    for i, dx in ipairs({side, -side}) do
        if finder:stands(tx + dx, ty) then
            return tx + dx, ty
        end
    end
    return nil
end


-- Following a route
function Helper:drop(failed)
    -- Forgets the route it is on, a new one is picked after a moment
    if failed then
        self.failures = self.failures + 1
    end
    self.route, self.move, self.flight, self.landRow, self.retreat = nil, nil, nil, nil, nil
    self.wait = failed and 0.3 or self.wait
end


function Helper:finishMove()
    self.move, self.flight, self.landRow, self.still = nil, nil, nil, 0
    if #self.route == 0 then
        self.route = nil
        self.arrivals = self.arrivals + 1
        self.retreat = nil
        self.wait = HELPER_REST[1] + love.math.random() * (HELPER_REST[2] - HELPER_REST[1])
    end
end


function Helper:nextMove()
    -- The next move of its route, as the world is now: a block may have changed since it was planned
    local tx, ty = self:locate()
    local want = self.route[1]
    if tx == nil then
        self:drop(true)
        return
    end
    local move = self.stone.finder:moveTo(tx, ty, want.tx, want.ty)
    if move == nil then
        self:drop(true)
        return
    end
    table.remove(self.route, 1)
    self.move, self.from = move, {tx = tx, ty = ty}
    self.still = 0
end


function Helper:steer(dt)
    -- The speed for this step toward the end of its move
    local move, finder = self.move, self.stone.finder
    local x, feet = self:feet()
    local vx, vy = self.body:getLinearVelocity()
    local goalX, goalFeet = (move.tx + 0.5) * TILE_SIZE, (move.ty + 1) * TILE_SIZE
    local function toward(from, to, speed)
        return math.max(-speed, math.min(speed, (to - from) / dt))
    end

    if move.arc ~= nil then
        local startX = (self.from.tx + 0.5) * TILE_SIZE
        if self.flight == nil then
            -- From the middle of its tile, where the arc was checked from
            if math.abs(x - startX) > CLOSE then
                self:walkStill(dt, x)
                return toward(x, startX, HELPER_SPEED), vy, 1
            end
            self.flight = 0
            self.landRow = move.ty + 1      -- The only platform that holds it until it lands(see PlatformBlock:holds)
            vy = -move.arc.launch * TILE_SIZE - GRAVITY * dt / 2
        end
        self.flight = self.flight + dt
        local ax = Pathfinder.arcAt(move.arc, self.flight)
        if self.flight > move.arc.time and self.grounded then
            self:finishMove()
            return 0, vy, 1
        elseif self.flight > move.arc.time + LATE then
            self:drop(true)
            return 0, vy, 1
        end
        return toward(x, startX + ax * TILE_SIZE, HELPER_SPEED * 2), vy, 1
    end

    local floating = not finder:onFloor(move.tx, move.ty) or not finder:onFloor(self.from.tx, self.from.ty)
    if move.lift then
        if math.abs(x - goalX) > CLOSE then
            self:walkStill(dt, x)
            return toward(x, goalX, HELPER_SPEED), floating and toward(feet, (self.from.ty + 1) * TILE_SIZE, LIFT_SPEED) or vy, 0
        end
        self:walkStill(dt, feet)
        if math.abs(feet - goalFeet) <= CLOSE then
            self:finishMove()
            if self.route ~= nil and self.route[1].lift then
                self:nextMove()     -- Straight on, without stopping at every tile
                if self.move ~= nil and self.move.lift then
                    goalFeet = (self.move.ty + 1) * TILE_SIZE
                end
            end
        end
        self.landRow = self.move ~= nil and self.move.lift and self.move.ty + 1 or nil
        return 0, toward(feet, goalFeet, LIFT_SPEED), 0
    end

    -- A step, running away from an enemy it hurries
    self:walkStill(dt, x)
    local speed = HELPER_SPEED * (self.retreat and HELPER_HURRY or 1) * Statuses.speedFactor(self)
    if math.abs(x - goalX) <= speed * dt then
        self:finishMove()
    end
    if floating then
        return toward(x, goalX, speed), toward(feet, goalFeet, LIFT_SPEED), 0
    end
    return toward(x, goalX, speed), vy, 1
end


function Helper:walkStill(dt, at)
    -- Gives a move up when it goes nowhere: at is where it is along it
    if self.lastAt ~= nil and math.abs(at - self.lastAt) < 0.2 then
        self.still = (self.still or 0) + dt
    else
        self.still = 0
    end
    self.lastAt = at
end


-- Choosing where to go
function Helper:patrol(tx, ty)
    -- Sets off to its next point, true when it has any it can get to. The one it was on its way to when something came
    -- up stays the next. Points it cant get to are passed, their numbers are told in its stone's screen
    local stone = self.stone
    local points = stone.points
    local here = false
    if #points == 0 then
        return false
    end
    local from = (self.point or 1) <= #points and self.point or 1
    for i = 0, #points - 1 do
        local index = (from - 1 + i) % #points + 1
        local px, py = stone:pointTile(points[index])
        if px == tx and py == ty then
            here = true
        elseif self:canStandAt(px, py) then
            self.route = stone.finder:route(tx, ty, px, py, stone:area())
            if self.route ~= nil and #self.route > 0 then
                self.point, self.goal = index, {tx = px, ty = py}
                return true
            end
            self.route = nil
        end
    end
    return here     -- At its only one it stays
end


function Helper:canStandAt(tx, ty)
    -- Whether a place is one it can go to and come back from
    local survey = self.stone.survey
    return survey ~= nil and survey.safe[Pathfinder.key(tx, ty)] == true and self.stone.finder:onFloor(tx, ty)
end


function Helper:lostPoints()
    -- The numbers of its points it cant get to, for its stone's screen(see BindingPanel). None while it still looks around
    local lost = {}
    if self.stone.survey ~= nil then
        for i, point in ipairs(self.stone.points) do
            if not self:canStandAt(self.stone:pointTile(point)) then
                table.insert(lost, i)
            end
        end
    end
    return lost
end


function Helper:choose(dt)
    -- The next place to be, when it has waited long enough: its next point, else any spot of its area it can come back from
    local stone = self.stone
    local survey = stone.survey
    local tx, ty = self:locate()
    if survey == nil or tx == nil then
        self.lost = self.lost + dt
        return
    end
    if not survey.safe[Pathfinder.key(tx, ty)] then
        -- Somewhere it wasnt expected(the way back was dug away or built over): home first, if there is a way
        self.route = stone.finder:route(tx, ty, stone.home.tx, stone.home.ty, stone:area())
        if self.route == nil or #self.route == 0 then
            self.route = nil
            self.lost = self.lost + dt
        end
        return
    end
    self.lost = 0
    self.wait = self.wait - dt
    if self.wait > 0 then
        return
    end
    if self:patrol(tx, ty) then
        return
    end
    for try = 1, 8 do
        local spot = survey.spots[love.math.random(#survey.spots)]
        if (spot.tx ~= tx or spot.ty ~= ty) and stone.finder:onFloor(spot.tx, spot.ty) then
            self.route = stone.finder:route(tx, ty, spot.tx, spot.ty, stone:area())
            if self.route ~= nil and #self.route > 0 then
                self.goal = spot
                return
            end
            self.route = nil
        end
    end
    self.wait = 1
end


-- Guarding
function Helper:foe()
    -- The enemy it fights(what magic/enemyCasting casts at), nil for none
    local enemy = self.enemy
    if enemy ~= nil and enemy:isDead() then
        self.enemy, self.sees = nil, false
        return nil
    end
    return enemy
end


local function clearShot(x, y, ex, ey, room)
    -- Whether a spell gets there from a body at x, y: from where its circle would be, with room on both sides for the
    -- shot(a thin line of sight past a corner would have it shoot the corner). The body has to see it too, to cast at all
    -- (see EnemyCasting.canSee), or it would go somewhere it then does nothing from
    local fromX = x + (ex < x and -1 or 1) * ENEMY_CAST_OFFSET * TILE_SIZE
    local fromY = y - TILE_SIZE * 0.3
    if map:castRay(x, y, ex, ey) ~= nil or map:castRay(x, y, fromX, fromY) ~= nil then
        return false
    end
    local dx, dy = ex - fromX, ey - fromY
    local size = math.max(1, math.sqrt(dx * dx + dy * dy))
    local sideX, sideY = -dy / size * room, dx / size * room
    return map:castRay(fromX + sideX, fromY + sideY, ex + sideX, ey + sideY) == nil
        and map:castRay(fromX - sideX, fromY - sideY, ex - sideX, ey - sideY) == nil
end


function Helper:shotRoom()
    -- How much room its widest shot needs on each side
    local room = 0
    for i, spell in ipairs(self.spells) do
        if spell.core == "Bullet" then
            room = math.max(room, spell:getParams().radius)
        end
    end
    return math.min(room, TILE_SIZE / 2) + SHOT_ROOM
end


function Helper:gaveUp(enemy)
    local known = self.hopeless ~= nil and self.hopeless.enemies[enemy] or nil
    if known == nil then
        return false
    end
    local x, y = enemy.body:getWorldCenter()
    if distance(x, y, known.x, known.y) > 2 * TILE_SIZE then
        self.hopeless.enemies[enemy] = nil      -- It moved, maybe it can be fought now
        return false
    end
    return known.over > self.age
end


function Helper:giveUp(enemy)
    self.hopeless = self.hopeless or {enemies = setmetatable({}, {__mode = "k"})}
    local before = self.hopeless.enemies[enemy]
    local wait = before ~= nil and math.min(before.wait * 2, GIVE_UP[2]) or GIVE_UP[1]
    local x, y = enemy.body:getWorldCenter()
    self.hopeless.enemies[enemy] = {over = self.age + wait, wait = wait, x = x, y = y}
    self.lookIn, self.planIn = 0, 0.1       -- Who else is there
end


function Helper:look()
    -- Picks its enemy: the nearest it sees, else the nearest in its area. One it just found no place to fight from waits,
    -- or it would stand there for an enemy behind a wall while others walk in
    local x, y = self.body:getWorldCenter()
    local reach, room = self:reach(), self:shotRoom()
    local box = self.stone:area()
    local near = {}
    for i, enemy in ipairs(map.enemies.enemies) do
        if not enemy:isDead() and enemy.body:isActive() then
            local ex, ey = enemy.body:getWorldCenter()
            local tx, ty = math.floor(ex / TILE_SIZE), math.floor(ey / TILE_SIZE)
            local far = distance(x, y, ex, ey)
            local inside = tx >= box[1] and tx <= box[3] and ty >= box[2] and ty <= box[4]
            if inside or far <= ENEMY_CAST_RANGE * TILE_SIZE then
                table.insert(near, {enemy = enemy, far = far, inside = inside})
            end
        end
    end
    table.sort(near, function(a, b) return a.far < b.far end)
    self.near = near        -- Everyone it steps back from(see goFight)
    if self.channel ~= nil and self:foe() ~= nil and EnemyCasting.canSee(self, self.enemy) then
        -- A held laser stays on the one it is on, hopping between them it would finish none
        local ex, ey = self.enemy.body:getWorldCenter()
        if clearShot(x, y, ex, ey, room) then
            return
        end
    end
    self.enemy, self.sees = nil, false
    for i, each in ipairs(near) do
        local ex, ey = each.enemy.body:getWorldCenter()
        if (each.far <= reach or not self:gaveUp(each.enemy)) and EnemyCasting.canSee(self, each.enemy)
            and clearShot(x, y, ex, ey, room) then
            self.enemy, self.sees = each.enemy, true
            return
        end
    end
    for i, each in ipairs(near) do
        if each.inside and not self:gaveUp(each.enemy) then
            self.enemy = each.enemy
            return
        end
    end
end


function Helper:reach()
    -- The furthest it fights from, by its longest spell
    local reach = 0
    for i, spell in ipairs(self.spells) do
        reach = math.max(reach, Helper.reachOf(spell))
    end
    return math.min(reach * 0.85, ENEMY_CAST_RANGE * TILE_SIZE * 0.95)
end


function Helper:goFight(least, most, away)
    -- away: only to get away from it, somewhere without a shot will do
    -- Sets off to the nearest place of its area that sees its enemy from between least and most pixels, true when there is one
    local tx, ty = self:locate()
    local survey, finder = self.stone.survey, self.stone.finder
    if tx == nil or survey == nil or not survey.safe[Pathfinder.key(tx, ty)] then
        return false
    end
    local ex, ey = self.enemy.body:getWorldCenter()
    local fromX = self.body:getX()
    local function crowded(x, y)
        -- How close the place is to any other enemy(1 on top of one, 0 far enough), and past the one it fights
        local worst = (x - ex) * (fromX - ex) < 0 and 1 or 0
        for i, each in ipairs(self.near or {}) do
            if not each.enemy:isDead() then
                local far = distance(x, y, each.enemy.body:getWorldCenter())
                worst = math.max(worst, 1 - far / least)
            end
        end
        return worst
    end
    local room = self:shotRoom()
    local places = {}
    for i, spot in ipairs(survey.spots) do
        local x, y = (spot.tx + 0.5) * TILE_SIZE, (spot.ty + 1) * TILE_SIZE - self.height / 2
        local far = distance(x, y, ex, ey)
        if far >= least and far <= most and (spot.tx ~= tx or spot.ty ~= ty) and finder:onFloor(spot.tx, spot.ty) then
            table.insert(places, {spot = spot, x = x, y = y, walk = math.abs(spot.tx - tx)
                + math.abs(spot.ty - ty) * 2 + crowded(x, y) * CROWDED})
        end
    end
    table.sort(places, function(a, b) return a.walk < b.walk end)
    for i = 1, math.min(#places, LOOKS) do
        local place = places[i]
        if away or clearShot(place.x, place.y, ex, ey, room) then
            self.route = finder:route(tx, ty, place.spot.tx, place.spot.ty, self.stone:area())
            if self.route ~= nil and #self.route > 0 then
                self.goal = place.spot
                return true
            end
            self.route = nil
        end
    end
    return false
end


function Helper:closest()
    -- How far the nearest enemy is, not only the one it fights: another can come up behind it
    local x, y = self.body:getWorldCenter()
    local best = math.huge
    for i, each in ipairs(self.near or {}) do
        if not each.enemy:isDead() then
            best = math.min(best, distance(x, y, each.enemy.body:getWorldCenter()))
        end
    end
    return best
end


function Helper:fight(dt)
    -- Between two moves: true while it has something to do about its enemy
    local enemy = self:foe()
    if enemy == nil or #self.spells == 0 then
        return false
    end
    local x, y = self.body:getWorldCenter()
    local far = distance(x, y, enemy.body:getWorldCenter())
    local reach, keep = self:reach(), math.min(HELPER_KEEP * TILE_SIZE, self:reach() * 0.6)
    if self.sees and far <= reach and self.grounded then       -- Never from the air of a lift, out of everyone's reach
        if self.route ~= nil and not self.retreat then
            self:drop(false)        -- Close enough, it fights from here
        end
        -- Steps back while it waits for its next cast
        local closest = self:closest()
        if self.route == nil and closest < keep and self.casting == nil and self.planIn <= 0 then
            self.planIn = 0.3
            self.retreat = self:goFight(keep + TILE_SIZE, reach)
                or (closest < NEAREST * TILE_SIZE and self:goFight(keep, math.huge, true)) or nil
        end
        return true
    end
    if self.planIn <= 0 then
        self.planIn = 1
        local route = self.route
        self.route = nil
        if self:goFight(keep, reach) or self:goFight(math.min(keep, NEAREST * TILE_SIZE), reach) then
            self.retreat = nil
        else
            self.route = route
            self:giveUp(enemy)
        end
    end
    return self.route ~= nil
end


function Helper:touched()
    -- Enemies hurt it by touching it, like a player(nothing collides with it, so it looks itself)
    if self.contactImmunity > 0 then
        return
    end
    local x, y = self.body:getWorldCenter()
    for i, enemy in ipairs(map.enemies.enemies) do
        if (enemy.contactDamage or 0) > 0 and not enemy:isDead() and enemy.body:isActive() then
            local ex, ey = enemy.body:getWorldCenter()
            local size = (enemy.radius or TILE_SIZE / 2) * 2
            if math.abs(ex - x) <= ((enemy.width or size) + self.width) / 2 + 1
                and math.abs(ey - y) <= ((enemy.height or size) + self.height) / 2 + 1 then
                if self:meleeHit(enemy, enemy:touchDamage(), CONTACT_KNOCKBACK) and enemy.onMeleeHit ~= nil then
                    enemy:onMeleeHit(self)
                end
                return
            end
        end
    end
end


function Helper:meleeHit(attacker, damage, knockback)
    return require("entities.player").meleeHit(self, attacker, damage, knockback)
end


function Helper:damage(damage, power, kind, source)
    if not self.guard then
        return
    end
    self.sinceHurt = 0
    Zombie.damage(self, damage, power, kind, source)
end


function Helper:push(vx, vy)
    -- Thrown off its route, a jump it is in goes on(its arc was checked, a push would land it anywhere)
    if self.flight ~= nil or self.dying then
        return
    end
    Entity.push(self, vx, vy)
    self:drop(false)
    self.knocked = KNOCKED
end


-- Holding a laser(see Laser:hold and blocks/spellTurret, which does the same): it stands still and the beam follows its
-- enemy, costing mana all the while
function Helper:aimPoint()
    -- Where its held laser aims, nothing once it lost its enemy or its stone stopped running
    local enemy = self:foe()
    if enemy == nil or not self.sees or self.dying or spells.time - (self.beamTime or -1) > 0.25 then
        return nil
    end
    return enemy.body:getWorldCenter()
end


function Helper:castOrigin(dirX, dirY)
    -- A held laser comes out of its hands, or the tip of what it holds, on the way it aims: its circle is gone by then
    -- The arms point straight at the aim(see poseArms)
    local x, y = self.body:getWorldCenter()
    local length = self.anim.handLength
    local kind = self.heldKinds and self.heldKinds.main
    if kind == "wand" or kind == "staff" then
        length = length + Humanoid.heldReach(self.anim, "main", HELD_POSES.cast[kind])
    end
    return x + dirX * length, Humanoid.rootY(self.anim, y, self.height) + dirY * length
end


function Helper:letGo()
    for i, beam in ipairs(self.channel or {}) do
        beam:release()
    end
    self.channel = nil
end


function Helper:beaming()
    -- True while it holds a laser. It lets go when its enemy is gone or out of sight, when it is frozen or thrown by a hit.
    -- It doesnt step back from who comes close, the beam pushes them off. Without mana a beam ends on its own
    self.beamTime = spells.time
    if self.channel == nil then
        return false
    end
    local held = false
    for i, beam in ipairs(self.channel) do
        held = held or beam.held
        beam.knockback = math.max(beam.knockback, HELPER_BEAM_PUSH)
    end
    if held and self:foe() ~= nil and self.sees and self.grounded and (self.knocked or 0) <= 0
        and not Statuses.isFrozen(self) then
        return true
    end
    self:letGo()
    return false
end


function Helper:die()
    self:letGo()
    Zombie.die(self)
    self:drop(false)
    HelperWork.stop(self)       -- Its stone keeps what it carried
    self.casting, self.enemy = nil, nil
end


function Helper:goHome()
    -- No way back on foot: its stone calls it home
    local home = self.stone.home
    if home == nil then
        return
    end
    self:drop(false)
    self.lost, self.rescues = 0, self.rescues + 1
    self.body:setPosition((home.tx + 0.5) * TILE_SIZE, (home.ty + 1) * TILE_SIZE - self.height / 2)
    self.body:setLinearVelocity(0, 0)
    self.wait = 1
end


function Helper:freeze()
    -- Its stone doesnt run now: it stays where it is, without keeping blocks around it ready
    self.body:setActive(false)
    map:releaseHitboxes(self)
end


function Helper:update(dt)
    -- From its stone's update
    self.ran = true
    if self.dying then
        Zombie.updateDying(self, dt)
        return
    end
    self.age = (self.age or 0) + dt
    self.contactImmunity = math.max(0, self.contactImmunity - dt)
    self.sinceHurt, self.lookIn, self.planIn = self.sinceHurt + dt, self.lookIn - dt, self.planIn - dt
    self.hpBar.baseRegen = self.sinceHurt >= HELPER_HEAL_WAIT and HELPER_HEAL or 0
    Entity.update(self, dt)
    self.hpBar.currentHP = math.min(self.hpBar.maxHP, self.hpBar.currentHP + self.hpBar.baseRegen * dt)
    self.combatStats.digCap = 0         -- Its spells never dig into the base it guards, whatever it holds
    if self.guard then
        self:touched()
    end
    if self.dying then
        return      -- A burn or a touch finished it
    end
    local x, y = self.body:getWorldCenter()
    local mx, my = loveToMap(math.floor(x / TILE_SIZE) * TILE_SIZE, math.floor(y / TILE_SIZE) * TILE_SIZE)
    local r = ENEMY_LOAD_RADIUS
    map:updateHitboxes(mx - r, my - r, mx + r, my + r, self)
    if not self.body:isActive() then
        self.body:setActive(true)
    end
    groundRay(self)

    if self.guard and self.lookIn <= 0 then
        self.lookIn = HELPER_LOOK
        self:look()
    end
    local beaming = self:beaming()
    if (self.knocked or 0) > 0 then
        self.knocked = self.knocked - dt
        local _, vy = self.body:getLinearVelocity()
        self.body:setGravityScale(1)
        self.body:setLinearVelocity(self.movement.pushX or 0, vy)
        self:updateAnimation(dt, false)
        return
    end
    local frozen = Statuses.isFrozen(self)
    -- It runs until it has some room, then casts
    -- With other work before guarding it leaves enemies alone while there is some, until one hurts it
    local hurt = self.sinceHurt < HELPER_FIGHT_BACK
    local duty = self.guard and (hurt or not self.busy)
    local fleeing = duty and self.retreat and self.route ~= nil and self.casting == nil and self:foe() ~= nil
        and self:closest() < math.min(HELPER_KEEP * TILE_SIZE, self:reach() * 0.6) * 0.7
    if beaming then
        self.castRest = self.castRest or 0
    elseif self.casting ~= nil and self.casting.at ~= nil then
        EnemyCasting.update(self, dt)       -- At a crop
    elseif self.move == nil and (duty or self.casting ~= nil) and not fleeing and (self.grounded or self.casting ~= nil) then
        EnemyCasting.update(self, dt)
    elseif self.guard then
        self.castRest = math.max(0, (self.castRest or 0) - dt)
    end
    -- Not beaming alone: a laser it just started this step holds it here too
    if self.move == nil and self.casting == nil and not frozen and not beaming and self.channel == nil then
        local working = self.guard and not hurt and (self.busy and self.route ~= nil or HelperWork.step(self, dt, true))
        local fighting = self.guard and not working and self:fight(dt)
        if self.route == nil and not working and not fighting and not HelperWork.step(self, dt) and self.route == nil then
            self:choose(dt)
        end
        if self.route ~= nil then
            self:nextMove()
        end
    end
    local _, vy = self.body:getLinearVelocity()
    local vx, scale = 0, 1
    if self.move ~= nil and frozen and self.flight == nil and not self.move.lift and self.grounded then
        vx = 0      -- Frozen solid on the ground, it goes on when that ends
    elseif self.move ~= nil then
        vx, vy, scale = self:steer(dt)
        if (self.still or 0) > STUCK then
            self.still = 0
            self:drop(true)
        end
    else
        -- Waiting in the air of a lift it stays there
        local lift = not self.grounded and BLOCK_REGISTRY.Lift.carry(self, false, false) or nil
        if lift ~= nil then
            vy, scale = lift, 0
        end
    end
    self.body:setGravityScale(scale)
    self.body:setLinearVelocity(vx, vy)
    if self.lost > HELPER_LOST_TIME then
        self:goHome()
    end
    if math.abs(vx) > 1 then
        self:face(vx > 0 and "right" or "left")
    elseif duty and self:foe() ~= nil and self.sees then
        self:face(self.enemy.body:getX() >= x and "right" or "left")
    end
    self:updateAnimation(dt, math.abs(vx) > 1)
end


function Helper:destroy()
    self:letGo()
    map:releaseHitboxes(self)
    map.helpers:remove(self)
    if not self.body:isDestroyed() then
        self.body:destroy()
    end
end


-- How it looks, on every computer(see network/entitySync)
function Helper:updateAnimation(dt, walking)
    local transformer = self.anim.actor:GetTransformer()
    transformer:SetPower("walk", walking and 1 or 0)
    if walking then
        local vars = transformer:GetVariables("walk")
        vars.time = vars.time + dt
        self.walkTime = self.walkTime + dt
    end
    transformer:SetPower("arms", self:poseArms(dt, walking) and 1 or 0)
    self.flashTime = math.max(0, (self.flashTime or 0) - dt)
    if self.flashTime > 0 then
        Humanoid.setTint(self.anim, HIT_TINT[1], HIT_TINT[2], HIT_TINT[3])
    else
        Humanoid.setTint(self.anim, 1, 1, 1)
    end
    self.poseStale = true
    if self.dying then
        return      -- Falling over(see Zombie:updateDying)
    end
    local x, y = self.body:getWorldCenter()
    Humanoid.place(self.anim, x, y, self.height)
end


function Helper:draw()
    if self.poseStale then
        self.anim.actor:Update(0)
        self.poseStale = false
        Humanoid.updateHeld(self.anim, love.timer.getTime())
    end
    self.anim.actor:Draw()
    if self.dying then
        return
    end
    local x, y = self.body:getWorldCenter()
    local item = self.carry
    if item == nil and self.stone ~= nil and not self.remote then
        item = HelperWork.carries(self)
    end
    if item ~= nil and ITEM_REGISTRY[item] ~= nil then
        -- What it carries, in front of it
        love.graphics.setColor(1, 1, 1, 1)
        Items.drawIcon(item, x + (self.facing == "left" and -CARRY_SIZE or 0), y - 2, CARRY_SIZE)
    end
    if self.stuck then
        -- None of its orders can be done, its stone's screen says why
        love.graphics.setColor(STUCK_COLOR)
        love.graphics.printf("!", x - TILE_SIZE, y - self.height / 2 - 34, TILE_SIZE * 2, "center")
        love.graphics.setColor(1, 1, 1, 1)
    end
end


function Helper:netState()
    -- land and floating: what holds up a copy between two snapshots
    local gear = {}
    for slot, stack in pairs(self.equipment) do
        if stack then
            gear[slot] = {item = stack.item, count = 1, data = stack.data}
        end
    end
    local beam = self.channel and self.channel[1]
    return {aim = beam and beam.held and {x = beam.direction[1], y = beam.direction[2]} or nil,     -- Where its arms point
        carry = HelperWork.carries(self), stuck = self.stuck == true, orders = self.orderStates, jobs = self.jobStates, pointsLost = self:lostPoints(),
        at = {x = self.stone.mx, y = self.stone.my},
        facing = self.facing, land = self.landRow, floating = self.body:getGravityScale() == 0, gear = gear,
        guard = self.guard, level = self.level, flash = (self.flashTime or 0) > 0, casting = EnemyCasting.netState(self),
        hp = self.hpBar.currentHP, maxHp = self.hpBar.maxHP, mana = self.manaBar.currentMana, maxMana = self.manaBar.maxMana}
end


function Helper:applyNetState(state)
    if state.facing == "right" or state.facing == "left" then
        self:face(state.facing)
    end
    self.landRow = tonumber(state.land)
    self.carry = type(state.carry) == "string" and state.carry or nil
    self.stuck = state.stuck == true
    self.orderStates = type(state.orders) == "table" and state.orders or nil
    if type(state.aim) == "table" and tonumber(state.aim.x) and tonumber(state.aim.y) then
        self:castAt(tonumber(state.aim.x), tonumber(state.aim.y))       -- Kept up while the host's holds its laser
    end
    self.jobStates = type(state.jobs) == "table" and state.jobs or nil
    self.pointsLost = type(state.pointsLost) == "table" and state.pointsLost or {}
    self.stoneAt = type(state.at) == "table" and state.at or nil
    if state.flash == true then
        self.flashTime = HIT_FLASH_TIME
    end
    self.guard = state.guard == true
    self.spells = self.guard and (self.spells or {}) or nil     -- Shows its mana bar(see Hud:drawOverhead)
    self.level = tonumber(state.level) or self.level
    self.hpBar.currentHP, self.hpBar.maxHP = tonumber(state.hp) or self.hpBar.currentHP, tonumber(state.maxHp) or self.hpBar.maxHP
    self.manaBar.currentMana = tonumber(state.mana) or self.manaBar.currentMana
    self.manaBar.maxMana = tonumber(state.maxMana) or self.manaBar.maxMana
    EnemyCasting.applyNetState(self, state.casting)
    if type(state.gear) == "table" then
        local key = binser.serialize(state.gear)
        if key ~= self.gearKey then
            self.gearKey = key
            self.equipment = Equipments.fromData(state.gear)
            self:showGear()
        end
    end
    self.body:setGravityScale(state.floating == true and 0 or 1)
end


function Helper:remoteUpdate(dt)
    EnemyCasting.remoteUpdate(self, dt)
    local vx = self.body:getLinearVelocity()
    self:updateAnimation(dt, math.abs(vx) > 1)
end

return Helper
