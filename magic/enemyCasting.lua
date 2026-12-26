local MagicCircle = require "magic.magicCircle"
local Statuses = require "magic.statuses"
local Reactions = require "magic.reactions"
local ElementFx = require "magic.elementFx"
local Spell = require "magic.spell"
local binser = require "libraries.binser.binser"

-- Enemies casting real spells(see docs: enemy spellcasting): an enemy with a spell list and a mana bar
-- builds a circle in front of itself part by part(MagicCircle.timeline: the ring spirals in, then every rune in flow order,
-- trigger children in between), and when it is done the spell goes off toward the player
-- Only a full freeze breaks a cast(Statuses.isFrozen), the mana is paid when the spell goes off
-- A bound automaton that guards casts the same way at its enemy(see entities/automaton), with times of its own(castRingTime,
-- castRuneTime, castRestTime)
-- An enemy's Laser is one short flash, one with holdsLasers(an automaton) keeps it on its target and lets go itself
-- An enemy keeps enemy.spells(a list, the first one it can cast is used) and enemy.casting({spell, timeline, clock, ring, rune})
-- while it builds, ring and rune the seconds each takes. A joined computer's copy of it shows the same circle, from
-- where the host last said(netState, applyNetState), whatever kind of enemy it is
local EnemyCasting = {}

local shownSpells = {}      -- Spells of the host's enemies on a joined computer, by their data


local function rest(enemy)
    -- Seconds between casts, a wand rests less and a staff more(the cooldown of the tool it holds)
    local tool = enemy.combatStats and enemy.combatStats.tool
    return (enemy.castRestTime or ENEMY_CAST_REST) * (tool and tool.cooldown or 1)
end


function EnemyCasting.netState(enemy)
    -- The circle it is building, for its copies, nil for none
    local casting = enemy.casting
    if casting == nil then
        return nil
    end
    local x, y = EnemyCasting.circlePosition(enemy)
    return {spell = casting.spell:toData(), clock = casting.clock, ring = casting.ring, rune = casting.rune, x = x, y = y}
end


function EnemyCasting.applyNetState(enemy, state)
    -- A copy builds the circle the host's enemy is building
    if type(state) ~= "table" or type(state.spell) ~= "table" then
        enemy.casting = nil
        return
    end
    local clock, x, y = tonumber(state.clock), tonumber(state.x), tonumber(state.y)
    local ring, rune = tonumber(state.ring), tonumber(state.rune)
    if not (clock and x and y and ring and rune) or ring <= 0 or rune <= 0 then
        enemy.casting = nil
        return
    end
    local key = binser.serialize(state.spell)
    local casting = enemy.casting
    if casting == nil or casting.key ~= key then
        if shownSpells[key] == nil then
            local ok, spell = pcall(Spell.fromData, state.spell)
            shownSpells[key] = ok and spell or false
        end
        local spell = shownSpells[key]
        if not spell then
            enemy.casting = nil
            return
        end
        casting = {key = key, spell = spell, timeline = MagicCircle.timeline(spell, ring, rune)}
    end
    casting.clock, casting.x, casting.y = math.min(clock, casting.timeline.total), x, y
    enemy.casting = casting
end


function EnemyCasting.remoteUpdate(enemy, dt)
    -- A copy's circle builds on between what the host says
    local casting = enemy.casting
    if casting ~= nil then
        casting.clock = math.min(casting.clock + dt, casting.timeline.total)
    end
end


function EnemyCasting.begin(enemy, spell, at)
    -- Starts the circle of a spell. at is the point it goes to, its foe when left out(an automaton casts at crops)
    local speed = enemy.combatStats and enemy.combatStats.castSpeed or 1
    local ring, rune = (enemy.castRingTime or CAST_RING_TIME) / speed, (enemy.castRuneTime or CAST_RUNE_TIME) / speed
    enemy.casting = {spell = spell, timeline = MagicCircle.timeline(spell, ring, rune), clock = 0, ring = ring, rune = rune, at = at}
end


local function target(enemy)
    -- The player an enemy casts at(see Enemy:foe), nil while there is nothing to cast at
    local who = enemy:foe()
    if who == nil or who:isDead() then
        return nil
    end
    return who
end


function EnemyCasting.canSee(enemy, who)
    -- In range with nothing solid in between
    local x, y = enemy.body:getWorldCenter()
    local tx, ty = who.body:getWorldCenter()
    if distance(x, y, tx, ty) > ENEMY_CAST_RANGE * TILE_SIZE then
        return false
    end
    return map:castRay(x, y, tx, ty) == nil and not Reactions.hides(x, y, tx, ty)     -- Nor steam
end


function EnemyCasting.circlePosition(enemy)
    -- Where the circle builds: a little in front of the enemy toward its target, at chest height
    -- An enemy can say where its own circles go(the Unicorn's at its horn or its hooves), a copy's is where the host's is
    if enemy.casting ~= nil and enemy.casting.x ~= nil then
        return enemy.casting.x, enemy.casting.y
    end
    if enemy.castCirclePosition ~= nil then
        return enemy:castCirclePosition()
    end
    local x, y = enemy.body:getWorldCenter()
    local who = target(enemy)
    local side = enemy.facing == "left" and -1 or 1
    if enemy.casting ~= nil and enemy.casting.at ~= nil then
        side = enemy.casting.at.x < x and -1 or 1
    elseif who ~= nil then
        side = who.body:getX() < x and -1 or 1
    end
    return x + side * ENEMY_CAST_OFFSET * TILE_SIZE, y - TILE_SIZE * 0.3
end


function EnemyCasting.update(enemy, dt)
    if enemy.spells == nil or enemy.dying then
        return
    end
    local casting = enemy.casting
    if casting ~= nil then
        -- Frozen solid breaks the cast, the circle shatters
        if Statuses.isFrozen(enemy) then
            local cx, cy = EnemyCasting.circlePosition(enemy)
            ElementFx.emit("Frost", cx, cy, TILE_SIZE, 24)
            enemy.casting = nil
            enemy.castRest = rest(enemy)
            return
        end
        casting.clock = casting.clock + dt
        if casting.clock >= casting.timeline.total then
            local cx, cy = EnemyCasting.circlePosition(enemy)
            enemy.casting = nil
            enemy.castRest = rest(enemy)
            local who = target(enemy)
            if who ~= nil or casting.at ~= nil then
                -- From the circle toward where the target is now
                local tx, ty
                if casting.at ~= nil then
                    tx, ty = casting.at.x, casting.at.y
                else
                    cx, cy = EnemyCasting.circlePosition(enemy)
                    tx, ty = who.body:getWorldCenter()
                end
                enemy.castBuilt = true      -- The circle is already built, the cast circle doesnt draw in again
                enemy.channelCast = enemy.holdsLasers == true and casting.at == nil and casting.spell.core == "Laser"     -- See Automaton:beaming
                casting.spell:shoot(enemy, cx, cy, tx - cx, ty - cy)
                enemy.castBuilt, enemy.channelCast = nil, nil
            end
        end
        return
    end

    enemy.castRest = math.max(0, (enemy.castRest or 0) - dt)
    local who = target(enemy)
    if enemy.castRest > 0 or who == nil or Statuses.isFrozen(enemy) or not EnemyCasting.canSee(enemy, who) then
        return
    end
    -- The first spell it has the mana and the cooldown for
    for i, spell in ipairs(enemy.spells) do
        if spell:canCast(enemy) and (enemy.canReach == nil or enemy:canReach(spell, who)) then
            EnemyCasting.begin(enemy, spell)
            return
        end
    end
end


function EnemyCasting.draw(enemy)
    -- World space, the circle building in front of the enemy
    local casting = enemy.casting
    if casting == nil then
        return
    end
    local cx, cy = EnemyCasting.circlePosition(enemy)
    MagicCircle.draw(casting.spell, cx, cy, ENEMY_CAST_SCALE, {
        timeline = casting.timeline,
        clock = casting.clock,
        spiral = true,
    })
end

return EnemyCasting
