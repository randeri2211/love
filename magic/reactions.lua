local ElementFx = require "magic.elementFx"
local SpellLook = require "magic.spellLook"
local Players = require "entities.players"
local Popups = require "world_utils.popups"
local Sound = require "world_utils.sound"

-- Element reactions(see docs/game-design: After the elementals): an element landing on a creature that still has another
-- one's status uses that status up and sets something off. The element that lands is used up too, so the next reaction
-- takes two hits again, and a creature reacts at most once every REACTION_COOLDOWN
-- A circle never reacts with itself, however many elements it holds: the second one comes from another circle, a spell cast
-- by a trigger, another spell, a friend's, an enemy's or the world(magma, a burning touch)
-- Only the host runs them(like every hit), at REACTION_ON_PLAYERS of their strength on players
--
-- A reaction: {name, elements = {first, second}(in any order), color, text(the grimoire's), solo(ctx) = false when it has
-- nothing to do(then nothing is used up), run(ctx)}
--   ctx: entity(the one hit), x, y, caster(who cast the hit, nil for a touch or magma), hit(its damage before armor),
--     burn, poison = the whole damage of the burn and the poison that met here
-- Lightning leaves no status, so it is always the one that lands
local Reactions = {}

local clouds = {}               -- Steam in the air {x, y, r, time, seed}
Reactions.onCloud = nil         -- Called with every cloud(the host tells the other computers, see network/spellSync)


local function creaturesNear(ctx, range)
    -- Every creature a reaction can hurt within range of it, nearest first: not its caster or who the caster's spells spare
    local list = {}
    local function add(creature)
        if creature == ctx.caster or creature.dying or creature.body == nil or creature.body:isDestroyed()
            or Players.spares(ctx.caster, creature) then
            return
        end
        local x, y = creature.body:getWorldCenter()
        local d = distance(ctx.x, ctx.y, x, y)
        if d <= range then
            table.insert(list, {creature = creature, x = x, y = y, d = d})
        end
    end
    for i, player in ipairs(Players.alive()) do add(player) end
    for i, automaton in ipairs(map.automatons ~= nil and map.automatons.list or {}) do
        if automaton:isGuard() then
            add(automaton)
        end
    end
    for i, enemy in ipairs(map.enemies.enemies) do add(enemy) end
    table.sort(list, function(a, b) return a.d < b.d end)
    return list
end


local function strengthOn(creature)
    return Players.isPlayer(creature) and REACTION_ON_PLAYERS or 1
end


local function hurt(ctx, creature, amount, kind)
    -- No source goes along, so shields and thorns leave it alone like a chain or a burn, a kill counts for the caster
    if Players.isPlayer(ctx.caster) then
        creature.lastHitBy = ctx.caster
    end
    creature:damage(amount * strengthOn(creature), nil, kind)
end


Reactions.LIST = {
    {name = "Steam", elements = {"Fire", "Frost"}, color = {0.85, 0.92, 1},
        text = "Scalds everything close and leaves a cloud nobody can see or aim through",
        run = function(ctx)
            Reactions.cloud(ctx.x, ctx.y, STEAM_RANGE)
            for i, near in ipairs(creaturesNear(ctx, STEAM_RANGE)) do
                hurt(ctx, near.creature, ctx.burn * STEAM_BURN + ctx.hit * STEAM_HIT, "Fire")
            end
        end},
    {name = "Overload", elements = {"Fire", "Lightning"}, color = {1, 0.65, 0.2},
        text = "The whole burn goes off at once as a blast that throws everything back",
        run = function(ctx)
            for i, near in ipairs(creaturesNear(ctx, OVERLOAD_RANGE)) do
                hurt(ctx, near.creature, (ctx.burn + ctx.hit * OVERLOAD_HIT) * (1 - 0.5 * near.d / OVERLOAD_RANGE), "Fire")
                if near.creature.push ~= nil and not near.creature.dying and not near.creature.body:isDestroyed() then
                    local side = near.x >= ctx.x and 1 or -1
                    local push = OVERLOAD_PUSH * strengthOn(near.creature)
                    near.creature:push(side * push, -push * 0.5)
                end
            end
        end},
    {name = "Blight fire", elements = {"Fire", "Poison"}, color = {0.75, 0.95, 0.2},
        text = "All the poison left in it, and the burn, land in one hit",
        run = function(ctx)
            hurt(ctx, ctx.entity, ctx.poison + ctx.burn * BLIGHT_BURN, "Poison")
        end},
    {name = "Conduct", elements = {"Frost", "Lightning"}, color = {0.65, 0.95, 1},
        text = "Strikes it again, and jumps to every frosted creature near it",
        run = function(ctx)
            local struck = 0
            for i, near in ipairs(creaturesNear(ctx, CONDUCT_RANGE)) do
                local statuses = near.creature.statuses
                if struck < CONDUCT_TARGETS and (near.creature == ctx.entity or (statuses and statuses.frost)) then
                    struck = struck + 1
                    if near.creature ~= ctx.entity then
                        ElementFx.bolt(ctx.x, ctx.y, near.x, near.y)
                    end
                    hurt(ctx, near.creature, ctx.hit * CONDUCT_HIT, "Lightning")
                end
            end
        end},
    {name = "Brittle", elements = {"Frost", "Poison"}, color = {0.6, 0.9, 0.75},
        text = "Armor and resistances drop for a while, without any it takes more damage",
        run = function(ctx)
            local statuses = ctx.entity.statuses
            statuses.brittle = {time = BRITTLE_TIME, amount = BRITTLE_AMOUNT * strengthOn(ctx.entity)}
        end},
    {name = "Septic arc", elements = {"Poison", "Lightning"}, color = {0.7, 1, 0.45},
        text = "Its poison jumps to the creatures near it, every stack",
        solo = function(ctx)
            return #creaturesNear(ctx, SEPTIC_RANGE) > 1       -- Alone it keeps its poison
        end,
        run = function(ctx)
            local passed = 0
            for i, near in ipairs(creaturesNear(ctx, SEPTIC_RANGE)) do
                if near.creature ~= ctx.entity and passed < SEPTIC_TARGETS then
                    passed = passed + 1
                    ElementFx.bolt(ctx.x, ctx.y, near.x, near.y)
                    ElementFx.emit("Poison", near.x, near.y, TILE_SIZE / 2, 12)
                    local statuses = near.creature.statuses or {}
                    near.creature.statuses = statuses
                    local from, on = ctx.status, statuses.poison or {dps = 0, stacks = 0, tick = 0}
                    on.dps = math.max(on.dps, from.dps * strengthOn(near.creature))
                    on.stacks, on.max = math.max(on.stacks, from.stacks), math.max(on.max or 0, from.max or 0)
                    on.time = math.max(on.time or 0, from.time)
                    on.critChance, on.critMultiplier = from.critChance, from.critMultiplier
                    on.setBy = Players.isPlayer(ctx.caster) and ctx.caster or from.setBy
                    statuses.poison = on
                end
            end
        end},
}

-- The status an element leaves and the value a hit has when it brings that element
local STATUS = {Fire = "burn", Frost = "frost", Poison = "poison"}
local VALUE = {Fire = "burnDps", Frost = "frostSlow", Poison = "poisonDps", Lightning = "chainDamage"}


local function meeting(entity, values, circle)
    -- The first reaction between a status it has and an element that lands: the reaction, the status's element and the
    -- element that lands, nil for none. Never with a status the same circle left
    for i, reaction in ipairs(Reactions.LIST) do
        for one = 1, 2 do
            local old, new = reaction.elements[one], reaction.elements[3 - one]
            local status = STATUS[old] and entity.statuses[STATUS[old]]
            if status ~= nil and (values[VALUE[new]] or 0) > 0 and (circle == nil or status.leftBy ~= circle) then
                return reaction, old, new
            end
        end
    end
    return nil
end


function Reactions.try(entity, values, source)
    -- A hit with element values on a creature(see Statuses.apply), before they go on it
    -- Sets off at most one reaction and returns the element that was used up in it, nil when nothing happened
    if entity.statuses == nil or entity.dying or (entity.reactionWait or 0) > 0 or (entity.isDead and entity:isDead())
        or entity.body == nil or entity.body:isDestroyed() then
        return nil
    end
    local reaction, old, new = meeting(entity, values, source and source.spell)
    if reaction == nil then
        return nil
    end
    local statuses = entity.statuses
    local status = statuses[STATUS[old]]
    local x, y = entity.body:getWorldCenter()
    local ctx = {entity = entity, x = x, y = y, caster = source and source.player or nil, status = status,
        hit = source and source.damage or 0, burn = 0, poison = 0}
    if old == "Fire" then
        ctx.burn = status.dps * (status.duration or status.time)
    elseif new == "Fire" then
        ctx.burn = values.burnDps * values.burnTime
    end
    if old == "Poison" then
        ctx.poison = status.dps * status.stacks * status.time
    elseif new == "Poison" then
        ctx.poison = values.poisonDps * values.poisonTime
    end
    if reaction.solo ~= nil and not reaction.solo(ctx) then
        return nil
    end
    statuses[STATUS[old]] = nil
    if old == "Frost" then
        if status.slow >= 1 then
            entity.freezeImmuneTime = FREEZE_IMMUNITY       -- Breaking a full freeze cant start a new one right away
        end
        entity.statsDirty = true
    end
    entity.reactionWait = REACTION_COOLDOWN
    Popups.add(reaction.name, x, y - (entity.height or TILE_SIZE) * 0.75, reaction.color)
    SpellLook.impact(reaction.elements, reaction.color, x, y, REACTION_LOOK)
    -- Who set it off, and a player it happened to, have it in their grimoire from now on
    for i, player in ipairs(Players.all) do
        if (player == ctx.caster or player == entity) and player.knowledge ~= nil then
            player.knowledge.reactions[reaction.name] = true
        end
    end
    reaction.run(ctx)
    return new
end


-- Steam
function Reactions.cloud(x, y, r)
    Sound.near("steam", x, y)
    table.insert(clouds, {x = x, y = y, r = r, time = STEAM_TIME, seed = love.math.random() * 100})
    if Reactions.onCloud ~= nil then
        Reactions.onCloud(x, y, r)
    end
end


function Reactions.hides(x1, y1, x2, y2)
    -- True when a cloud is in the way between two love points, so a creature cant aim from one to the other
    for i, cloud in ipairs(clouds) do
        local dx, dy = x2 - x1, y2 - y1
        local t = math.max(0, math.min(1, ((cloud.x - x1) * dx + (cloud.y - y1) * dy) / math.max(1, dx * dx + dy * dy)))
        if distance(x1 + dx * t, y1 + dy * t, cloud.x, cloud.y) <= cloud.r * 0.8 then
            return true
        end
    end
    return false
end


function Reactions.update(dt)
    for i = #clouds, 1, -1 do
        clouds[i].time = clouds[i].time - dt
        if clouds[i].time <= 0 then
            table.remove(clouds, i)
        end
    end
end


local PUFFS = 22
local puff = nil

local function puffImage()
    -- A round puff in art pixels, lighter on top and thinner in steps to its edge, so puffs melt together
    local size = 14
    local data = love.image.newImageData(size, size)
    for px = 0, size - 1 do
        for py = 0, size - 1 do
            local dx, dy = px + 0.5 - size / 2, py + 0.5 - size / 2
            local out = math.sqrt(dx * dx + dy * dy) / (size / 2)
            if out <= 1 then
                local shade = py < size * 0.45 and 1 or 0.88
                data:setPixel(px, py, shade, shade, shade, math.ceil((1 - out) * 4) / 4)
            end
        end
    end
    local image = love.graphics.newImage(data)
    image:setFilter("nearest", "nearest")
    return image
end


function Reactions.draw()
    -- World space, over the spells: puffs drifting around in the cloud, gone from the outside in at its end
    if #clouds == 0 then
        return
    end
    puff = puff or puffImage()
    love.graphics.push("all")
    for i, cloud in ipairs(clouds) do
        local age = STEAM_TIME - cloud.time
        local grown = math.min(1, age / 0.25)
        local fade = math.min(1, cloud.time / 1)
        for n = 1, PUFFS do
            local angle = n * 2.4 + cloud.seed + age * 0.25 * (n % 2 == 0 and 1 or -1)
            local d = math.sqrt((n - 0.5) / PUFFS) * cloud.r * 0.85 * grown
            local px = math.floor((cloud.x + math.cos(angle) * d) / ART_SCREEN) * ART_SCREEN
            local py = math.floor((cloud.y + math.sin(angle) * d * 0.8 - age * 5) / ART_SCREEN) * ART_SCREEN
            love.graphics.setColor(0.8, 0.86, 0.93, 0.42 * fade)
            love.graphics.draw(puff, px, py, 0, ART_SCREEN * 3, ART_SCREEN * 3, 7, 7)
        end
    end
    love.graphics.pop()
end


function Reactions.clear()
    clouds = {}
end


function Reactions.cloudCount()
    return #clouds
end

return Reactions
