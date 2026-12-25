local ElementFx = require "magic.elementFx"
local Players = require "entities.players"
local Statuses = require "magic.statuses"
local Crit = require "magic.crit"

-- Elements(see docs/game-design): Fire burns, Frost slows, Poison stacks damage over time, Lightning jumps to enemies nearby
-- Each element rune switches its params on(BASE_SPELL_PARAMS has them at 0), scaled by its settings:
-- power makes it stronger, duration makes it last longer(or jump further), runes before it in the flow change both
local Elements = {}

-- In the order they show, every element sets a strength param from power and a time param from duration
Elements.LIST = {
    {name = "Fire", power = {"burnDps", 4}, duration = {"burnTime", 3}, carry = {{"burnKindle", 0}, {"burnSpread", 0}},
        -- Flames flare(faster, shorter), waves smoulder(slower, longer), spirals kindle, sparks spread(see the Fire rune marks)
        tune = function(params, settings)
            local flare = FLARE_STEP ^ settings.flare
            params.burnDps = params.burnDps * flare
            params.burnTime = params.burnTime / flare
            params.burnKindle = settings.kindle
            params.burnSpread = settings.spread
        end},
    {name = "Frost", power = {"frostSlow", 0.4}, duration = {"frostTime", 3}, extra = {"frostShatter", FROST_SHATTER},
        -- Dots freeze deeper for less time, cracks freeze shorter and shatter harder(see the Frost rune marks)
        tune = function(params, settings)
            params.frostSlow = params.frostSlow + FREEZE_STEP * settings.freeze
            params.frostTime = params.frostTime * FREEZE_TIME ^ settings.freeze * SHATTER_TIME ^ settings.shatter
            params.frostShatter = params.frostShatter * SHATTER_STEP ^ settings.shatter
        end},
    {name = "Poison", power = {"poisonDps", 2}, duration = {"poisonTime", 8}, carry = {{"poisonMax", POISON_MAX_STACKS}},
        -- Dots allow more stacks, every stack a little weaker(see the Poison rune marks)
        tune = function(params, settings)
            params.poisonMax = POISON_MAX_STACKS + settings.stacks
            params.poisonDps = params.poisonDps * POISON_DOT_SCALE ^ settings.stacks
        end},
    {name = "Lightning", power = {"chainDamage", 0.5}, duration = {"chainRange", 6 * TILE_SIZE}, carry = {{"chainTargets", CHAIN_TARGETS}},
        -- Forks jump to more enemies, every jump a little weaker(see the Lightning rune marks)
        tune = function(params, settings)
            params.chainTargets = CHAIN_TARGETS + settings.forks
            params.chainDamage = params.chainDamage * LIGHTNING_FORK_SCALE ^ settings.forks
        end},
}
-- carry lists more values an element hit takes along({param, value for a creature touch}), tune changes them by marks
Elements.BY_NAME = {}
for i, element in ipairs(Elements.LIST) do
    Elements.BY_NAME[element.name] = element
end


function Elements.apply(name, params, settings)
    -- An element rune effect: sets its params from its settings(power and duration multipliers)
    local element = Elements.BY_NAME[name]
    params[element.power[1]] = element.power[2] * settings.power
    params[element.duration[1]] = element.duration[2] * settings.duration
    -- A third value some elements have(Frost shatter), stronger with power too
    if element.extra ~= nil then
        params[element.extra[1]] = element.extra[2] * settings.power
    end
    if element.tune ~= nil then
        element.tune(params, settings)
    end
end


function Elements.of(params)
    -- Names of the elements a spell has, nil when it has none
    local list = nil
    for i, element in ipairs(Elements.LIST) do
        if (params[element.power[1]] or 0) > 0 then
            list = list or {}
            table.insert(list, element.name)
        end
    end
    return list
end


function Elements.valuesFor(powers)
    -- Element values for something that isnt a spell(a creature with a burning touch): {Fire = 1, Poison = 0.5}
    -- gives each listed element its base strength times the number, with its base duration
    local values = {}
    for i, element in ipairs(Elements.LIST) do
        local power = powers[element.name]
        values[element.power[1]] = power and element.power[2] * power or 0
        values[element.duration[1]] = power and element.duration[2] or 0
        if element.extra ~= nil then
            values[element.extra[1]] = power and element.extra[2] * power or 0
        end
        for j, carried in ipairs(element.carry or {}) do
            values[carried[1]] = power and carried[2] or 0
        end
    end
    return values
end


function Elements.pick(params)
    -- The element params a spell instance carries to its hits
    local picked = {}
    for i, element in ipairs(Elements.LIST) do
        picked[element.power[1]] = params[element.power[1]]
        picked[element.duration[1]] = params[element.duration[1]]
        if element.extra ~= nil then
            picked[element.extra[1]] = params[element.extra[1]]
        end
        for j, carried in ipairs(element.carry or {}) do
            picked[carried[1]] = params[carried[1]]
        end
    end
    return picked
end


local function chain(form, hit, x, y)
    -- Lightning: part of the hit jumps to the nearest enemies around the one that was hit
    local values = form.elementParams
    -- Every creature can be jumped to(the players too, from an enemy spell), never the caster's side or the one hit
    local found = {}
    local creatures = Players.alive()
    for i, enemy in pairs(map.enemies.enemies) do
        table.insert(creatures, enemy)
    end
    for i, enemy in ipairs(creatures) do
        if enemy ~= hit and not form:isCaster(enemy) and not enemy.dying and not (enemy.isDead and enemy:isDead())
            and enemy.body ~= nil and not enemy.body:isDestroyed() then
            local ex, ey = enemy.body:getWorldCenter()
            local d = distance(x, y, ex, ey)
            if d <= values.chainRange then
                table.insert(found, {enemy = enemy, d = d, x = ex, y = ey})
            end
        end
    end
    table.sort(found, function(a, b) return a.d < b.d end)
    local targets = (values.chainTargets or 0) > 0 and values.chainTargets or CHAIN_TARGETS
    for i = 1, math.min(targets, #found) do
        local target = found[i]
        ElementFx.bolt(x, y, target.x, target.y)
        local amount = Crit.roll(form, form.damage * (form.heat or 1) * values.chainDamage * Statuses.shatterFactor(target.enemy), target.x, target.y)
        if Players.isPlayer(form.player) then
            target.enemy.lastHitBy = form.player     -- A chain that kills counts for the player who cast it(see Entity:killer)
        end
        target.enemy:damage(amount, nil, "Lightning")
    end
end


function Elements.onHit(form, entity, x, y)
    -- A hit of a spell with elements: statuses go on creatures, Lightning jumps on from them, blocks only get sparks
    local values = form.elementParams
    if values == nil then
        return
    end
    if form.elements ~= nil and form.impactSize == nil then      -- An impact brings its own(see Form:showImpact)
        for i, name in ipairs(form.elements) do
            ElementFx.emit(name, x, y, 6, 10)
        end
    end
    if entity == nil or entity.type == "Block" or entity.hpBar == nil then
        return
    end
    Statuses.apply(entity, values, form)
    if values.chainDamage > 0 and not entity.body:isDestroyed() then      -- A reaction can have killed it
        local ex, ey = entity.body:getWorldCenter()
        chain(form, entity, ex, ey)
    end
end

return Elements
