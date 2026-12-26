local Hands = require "entities.automatonHands"
local OrderWork = require "entities.automatonOrders"
local Items = require "items.items"
local Orders = require "items.orders"
local Potions = require "items.potions"

-- An automaton brews potions(see docs/game-design: Alchemy), any spell will do: it brings what a potion takes from a chest to a cauldron,
-- casts its spell at it like a player would and brings the bottles away. Its runes say which version it is and how many, as
-- many of them count as its level allows. As any spell will do it is off until its owner turns it on. What is in the cauldron stays there when it is called away, it goes on with that
local Brewing = {title = "Brew", order = 40, orders = true, chosen = true, unlock = "Any spell to brew potions",
    locked = "It needs a spell to brew", says = {work = "Filling the cauldron", brew = "Casting at the cauldron", collect = "Taking the potions"}}


function Brewing.can(core)
    return #core.spells > 0
end


function Brewing.makes()
    local list = {}
    for i, kind in ipairs(Potions.LIST) do
        table.insert(list, {output = kind.name, count = BREW_BOTTLES, inputs = kind.inputs, station = "Cauldron", category = "Potions",
            potion = kind.name, isOutput = function(item)
                local potion = ITEM_REGISTRY[item] and ITEM_REGISTRY[item].potion
                return potion ~= nil and potion.kind == kind.name
            end})
    end
    return list
end


function Brewing.result(make, spells, level)
    -- The version its spell makes
    if spells[1] == nil then
        return make
    end
    local result = {}
    for key, value in pairs(make) do
        result[key] = value
    end
    result.output, result.count = Potions.brewed(Potions.KINDS[make.potion], {runes = Potions.runesOf(spells[1].spell), slots = Potions.slots(level)})
    return result
end


local function loaded(make, pot)
    -- How many brews of it are in a cauldron, how much there is of each ingredient, and something else that is in it
    local has, other = {}, nil
    for i, stack in ipairs(pot.inputs) do
        if stack then
            has[stack.item] = (has[stack.item] or 0) + stack.count
        end
    end
    local times = math.huge
    local wanted = {}
    for i, input in ipairs(make.inputs) do
        wanted[input.item] = true
        times = math.min(times, math.floor((has[input.item] or 0) / input.count))
    end
    for item in pairs(has) do
        other = other or (not wanted[item] and item or nil)
    end
    return times, has, other
end


function Brewing.underway(make, pot)
    local times, has, other = loaded(make, pot)
    return (other == nil and times * make.count or 0) + (pot.output and pot.output.item == make.output and pot.output.count or 0)
end


local function planAt(automaton, order, make, pot, sources, most)
    -- What there is to do at one cauldron: a job, or nil, why and how bad that is
    local spell = automaton.core.spells[1].spell
    local times, has, other = loaded(make, pot)
    local out = pot.output
    if other ~= nil or (out and not make.isOutput(out.item)) then
        return nil, "Waiting for the Cauldron, it has " .. Items.displayName(other or out.item) .. " in it", "wait"
    end
    if out and (times == 0 or pot:problem(make.output, make.count) ~= nil) then
        return {stage = "collect", station = pot}
    end
    if times == 0 and most <= 0 then
        return nil, "Enough, it keeps " .. order.keep, "good"
    end
    if not spell:canCast(automaton) then
        if spell:getParams().complexity > automaton.combatStats.maxComplexity then
            return nil, "Its spell is too complex for it now", "bad"
        end
        return nil, "Waiting for mana", "wait"
    end
    if times > 0 then
        return {stage = "brew", station = pot, spell = spell, brews = true}
    end
    -- As many as there is enough for, and as many bottles as fit in it
    local inventories = Hands.inventoriesOf(sources)
    local brews = math.min(AUTOMATON_BATCH, most, math.floor(Items.maxStack(make.output) / make.count))
    for i, input in ipairs(make.inputs) do
        local can = math.floor((Orders.have(inventories, input) + (has[input.item] or 0)) / input.count)
        if can <= 0 then
            return nil, string.format("Needs %d %s", input.count, Orders.inputName(input)), "bad"
        end
        brews = math.min(brews, can, math.floor(Items.maxStack(input.item) / input.count))
    end
    local needs = {}
    for i, input in ipairs(make.inputs) do
        needs[i] = {item = input.item, count = math.max(0, input.count * brews - (has[input.item] or 0))}
    end
    return {stage = "fetch", station = pot, needs = needs, spell = spell, brews = true}
end


function Brewing.plan(automaton, order, make, stations, sources, most)
    local text, kind = nil, nil
    for i, pot in ipairs(stations) do
        local job, why, how = planAt(automaton, order, make, pot, sources, most)
        if job ~= nil then
            return job
        end
        if text == nil or how == "good" then
            text, kind = why, how
        end
    end
    return nil, text, kind
end


function Brewing.find(automaton, places)
    return OrderWork.find(automaton, places, "brew")
end


local function isThere(pot)
    return map:peek(pot.mx, pot.my) == pot
end


Brewing.stages = {}


function Brewing.stages.work(automaton, job, dt)
    -- Puts in what it brought, unless somebody started another brew in it meanwhile
    local pot = job.station
    if not isThere(pot) then
        return false
    end
    local how = Hands.goTo(automaton, pot, dt)
    if how ~= "there" then
        return how == "going"
    end
    local times, has, other = loaded(job.make, pot)
    if other ~= nil then
        return false
    end
    for i, need in ipairs(job.needs) do
        local at = nil
        for j, stack in ipairs(pot.inputs) do
            if stack and stack.item == need.item then
                at = j
            elseif not stack and (at == nil or pot.inputs[at] == false) then
                at = at or j
            end
        end
        if at ~= nil then
            pot.inputs[at] = Hands.intoSlot(pot.inputs[at], automaton.core.carried, need, need.count)
        end
    end
    pot:look()
    map:blockChanged(pot.mx, pot.my)
    job.stage = "brew"
    return true
end


function Brewing.stages.brew(automaton, job, dt)
    -- Casts until all of it is brewed, the potions are taken out by the next job(see planAt)
    local pot = job.station
    if not isThere(pot) then
        return false
    end
    if job.seen ~= nil and pot.brews > job.seen then
        job.casts, job.lands = 0, 0
        automaton.made = (automaton.made or 0) + job.make.count
    end
    job.seen = pot.brews
    if automaton.casting == nil then
        local times, has, other = loaded(job.make, pot)
        if times == 0 or other ~= nil or pot:problem(job.make.output, job.make.count) ~= nil then
            return false
        elseif (map.time or 0) < pot.restUntil then
            return true
        end
    end
    return Hands.castAt(automaton, pot, job.spell, dt)
end


registerAutomatonJob("brew", Brewing)

return Brewing
