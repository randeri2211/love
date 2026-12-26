local Hands = require "entities.automatonHands"
local OrderWork = require "entities.automatonOrders"
local Inventories = require "items.inventories"
local Items = require "items.items"
local Orders = require "items.orders"
local Processing = require "items.processing"
local Sound = require "world_utils.sound"

-- An automaton makes things(see docs/game-design: Bound automatons), every one can. It takes the ingredients from a chest, makes them
-- at the station and brings them away. What a station does over time it only brings to it with its fuel, and comes back
-- for the result
local Crafting = {title = "Craft", order = 50, orders = true}


local function makeOne(automaton, make)
    -- One batch of a recipe out of what it carries, false when something is missing after all
    local carried = automaton.core.carried
    local used = Inventories.fromData(nil, carried.size)
    for i, input in ipairs(make.inputs) do
        if Hands.move(carried, used, input, input.count) < input.count then
            for j, slot in ipairs(used.slots) do
                if slot then
                    Inventories.add(carried, slot.item, slot.count)
                end
            end
            return false
        end
    end
    local left = Inventories.add(carried, make.output, make.count)
    if left > 0 then
        Hands.drop(automaton, make.output, left)
    end
    return true
end


local function stationPlan(automaton, order, make, station, sources, most)
    -- What there is to do at a station that works on its own: {job} or {text, kind}
    local process = make.process
    local name = Items.displayName(station.name)
    local input, out = station.input, station.output
    local each = process.input.count
    local loaded = input and input.item == process.input.item and math.floor(input.count / each) or 0
    if most <= 0 and loaded == 0 and not (out and out.item == make.output) then
        return nil, "Enough, it keeps " .. order.keep, "good"
    end
    if out and out.item ~= make.output then
        return nil, "Waiting for the " .. name .. ", it has " .. Items.displayName(out.item) .. " in it", "wait"
    end
    local starved = loaded > 0 and station.state == "Needs fuel"
    if out and (loaded == 0 or starved or out.count >= AUTOMATON_BATCH * make.count) then
        return {stage = "collect", needs = {}, times = 0}
    end
    if input and input.item ~= process.input.item then
        return nil, "Waiting for the " .. name .. ", it has " .. Items.displayName(input.item) .. " in it", "wait"
    end
    if loaded > 0 and not starved then
        return nil, "The " .. name .. " is working on it", "good"
    end
    local powered = station.powered == true
    if (process.needsMana or process.mana ~= nil or station.info.manaOnly) and not powered then
        return nil, "The " .. name .. " needs a mana network", "bad"
    end
    local inventories = Hands.inventoriesOf(sources)
    local times = 0
    local needs = {}
    if not starved then
        local missing = each - (input and input.count or 0)     -- Some of one may be in it already
        local have = Orders.have(inventories, process.input)
        if have < missing then
            return nil, string.format("Needs %d %s", each, Items.displayName(process.input.item)), "bad"
        end
        times = math.min(AUTOMATON_BATCH, most, 1 + math.floor((have - missing) / each))
        if times <= 0 then
            return nil, "Enough, it keeps " .. order.keep, "good"
        end
        needs[1] = {item = process.input.item, count = missing + (times - 1) * each}
    end
    if not powered then
        local seconds = (starved and loaded or times) * process.time - station.burn
        local fuel, there = station.fuel and station.fuel.item or nil, 0
        if fuel ~= nil then
            seconds = seconds - station.fuel.count * (Processing.fuel(fuel) or 0)
            there = Orders.have(inventories, {item = fuel})
        else
            fuel, there = Orders.fuelIn(inventories, process.input.item)
        end
        if seconds > 0.01 then
            local empty = station.burn <= 0 and not station.fuel
            if there > 0 and Processing.fuel(fuel) then
                table.insert(needs, {item = fuel, count = math.min(there, math.ceil(seconds / Processing.fuel(fuel))), fuel = true})
            elseif empty then
                return nil, "Needs wood to burn", "bad"
            end
        end
        if #needs == 0 then
            return nil, "The " .. name .. " is working on it", "good"
        end
    end
    return {stage = "fetch", needs = needs, times = times}
end


function Crafting.plan(automaton, order, make, stations, sources, most)
    -- One batch: from what is in the chests now, no more than it can carry
    if make.process ~= nil then
        local text, kind
        for i, station in ipairs(stations) do
            local job, why, how = stationPlan(automaton, order, make, station, sources, most)
            if job ~= nil then
                job.station = station
                return job
            end
            if text == nil or how == "good" then
                text, kind = why, how
            end
        end
        return nil, text, kind
    end

    if most <= 0 then
        return nil, "Enough, it keeps " .. order.keep, "good"
    end
    local times = math.min(AUTOMATON_BATCH, most, math.max(1, math.floor(#automaton.core.carried.slots / 2 * Items.maxStack(make.output) / make.count)))
    local inventories = Hands.inventoriesOf(sources)
    for i, input in ipairs(make.inputs) do
        local can = math.floor(Orders.have(inventories, input) / input.count)
        if can <= 0 then
            return nil, string.format("Needs %d %s", input.count, Orders.inputName(input)), "bad"
        end
        times = math.min(times, can)
    end
    local needs = {}
    for i, input in ipairs(make.inputs) do
        needs[i] = {item = input.item, group = input.group, count = input.count * times}
    end
    return {stage = "fetch", needs = needs, times = times, station = stations and stations[1] or nil}
end


function Crafting.underway(make, station)
    -- What is on its way in a station
    local count = 0
    if make.process ~= nil and station.input and station.input.item == make.process.input.item then
        count = math.floor(station.input.count / make.process.input.count) * make.count
    end
    if make.process ~= nil and station.output and station.output.item == make.output then
        count = count + station.output.count
    end
    return count
end


function Crafting.find(automaton, places)
    return OrderWork.find(automaton, places, "craft")
end


Crafting.stages = {}


function Crafting.stages.work(automaton, job, dt)
    local make, carried = job.make, automaton.core.carried
    if job.station ~= nil then
        if map:peek(job.station.mx, job.station.my) ~= job.station then
            return false
        end
        local how = Hands.goTo(automaton, job.station, dt)
        if how ~= "there" then
            return how == "going"
        end
    end
    if make.process ~= nil then
        -- The station does the rest
        local station = job.station
        for i, need in ipairs(job.needs) do
            if need.fuel then
                station.fuel = Hands.intoSlot(station.fuel, carried, need, need.count)
            else
                station.input = Hands.intoSlot(station.input, carried, need, need.count)
            end
        end
        return false
    end
    job.working = (job.working or 0) + dt
    if job.working < AUTOMATON_CRAFT_TIME then
        return true
    end
    job.working = 0
    if not makeOne(automaton, make) then
        return false
    end
    automaton.made = (automaton.made or 0) + make.count
    job.times = job.times - 1
    local x, y = automaton.body:getWorldCenter()
    Sound.at("craft", x, y)
    return job.times > 0
end


registerAutomatonJob("craft", Crafting)

return Crafting
