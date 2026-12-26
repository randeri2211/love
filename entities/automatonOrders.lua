local Hands = require "entities.automatonHands"
local Inventories = require "items.inventories"
local Items = require "items.items"
local Orders = require "items.orders"

-- How a bound automaton does its orders(see items/orders), for every job that makes something(job.orders, see
-- registerAutomatonJob): which chests it takes from and brings to, how many are still wanted, and the first order that can be
-- done. What there is to do at the station is the job's own(job.plan)
local OrderWork = {}


function OrderWork.sourcesOf(automaton, order, places)
    -- The chests an order takes from, nil when its chest is gone
    if order.from then
        local chest = Orders.chestAt(places, order.from)
        return chest and Hands.open(automaton, {chest}) or nil
    end
    return Hands.open(automaton, places.chests)
end


function OrderWork.targetOf(automaton, order, places, item)
    -- The chest an order brings an item to: its own, else one with some of it already, else any. nil and why for none
    if order.to then
        local chest = Orders.chestAt(places, order.to)
        if chest == nil then
            return nil, "The chest it goes to is gone"
        elseif #Hands.open(automaton, {chest}) == 0 then
            return nil, "No way to " .. (chest.customName or "the chest it goes to")
        elseif not Inventories.canAdd(chest.inventory, item) then
            return nil, (chest.customName or "The chest it goes to") .. " is full"
        end
        return chest
    end
    local any = nil
    for i, chest in ipairs(Hands.open(automaton, places.chests)) do
        if Inventories.canAdd(chest.inventory, item) then
            if Inventories.count(chest.inventory, item) > 0 then
                return chest
            end
            any = any or chest
        end
    end
    return any, any == nil and "No chest has room for it" or nil
end


function OrderWork.jobOf(order)
    -- The kind of job that does an order
    return Orders.find(order.make).job
end


function OrderWork.about(core, kind, item)
    -- Whether an order of that job makes or takes an item, wood can be both harvest and ingredient
    for i, order in ipairs(core.orders) do
        local make = Orders.find(order.make)
        if make.job == kind then
            if Orders.isOutput(make, item) then
                return true
            end
            for j, input in ipairs(make.inputs) do
                if Orders.counts({item = item, count = 1}, input) then
                    return true
                end
            end
        end
    end
    return false
end


function OrderWork.homeOf(automaton, item, places)
    -- Where something it carries goes: what an order makes to that order's chest, an ingredient back where it is from
    local core = automaton.core
    for i, job in ipairs(AUTOMATON_JOB_LIST) do
        if core.bringTo[job.kind] and job.gathers ~= nil and job.gathers(item) then
            return OrderWork.targetOf(automaton, {to = core.bringTo[job.kind]}, places, item)
        end
    end
    for i, order in ipairs(core.orders) do
        if Orders.isOutput(Orders.find(order.make), item) then
            local gone = order.to and Orders.chestAt(places, order.to) == nil
            if not gone then
                return OrderWork.targetOf(automaton, order, places, item)
            end
        end
    end
    for i, order in ipairs(core.orders) do
        for j, input in ipairs(order.from and Orders.find(order.make).inputs or {}) do
            local chest = Orders.counts({item = item, count = 1}, input) and Orders.chestAt(places, order.from) or nil
            if chest ~= nil and #Hands.open(automaton, {chest}) > 0 and Inventories.canAdd(chest.inventory, item) then
                return chest
            end
        end
    end
    return OrderWork.targetOf(automaton, {to = false}, places, item)
end


function OrderWork.jobFor(automaton, order, places)
    -- The next thing to do for an order, or nil with what its screen says and how bad that is
    local make = Orders.result(Orders.find(order.make), automaton.core.spells, automaton.core.level)
    local sources = OrderWork.sourcesOf(automaton, order, places)
    if sources == nil then
        return nil, "The chest it takes from is gone", "bad"
    elseif #sources == 0 then
        return nil, order.from and "No way to the chest it takes from" or "No chest it can get to", "bad"
    end
    local to, why = OrderWork.targetOf(automaton, order, places, make.output)
    if to == nil then
        return nil, why, "bad"
    end
    local stations = make.station and places.stations[make.station] or nil
    if make.station ~= nil then
        local name = Items.displayName(make.station)
        if stations == nil then
            return nil, "No " .. name .. " in its area", "bad"
        end
        stations = Hands.open(automaton, stations)
        if #stations == 0 then
            return nil, "No way to the " .. name, "bad"
        end
    end

    -- How many are still wanted, with what is on its way in a station
    local most = math.huge
    if order.keep then
        local have = 0
        for i, chest in ipairs(order.to and {to} or places.chests) do
            have = have + Inventories.count(chest.inventory, make.output)
        end
        local underway = AUTOMATON_JOB_REGISTRY[make.job].underway
        for i, station in ipairs(underway ~= nil and stations or {}) do
            have = have + underway(make, station)
        end
        most = math.max(0, math.ceil((order.keep - have) / make.count))
    end

    local job, text, kind = AUTOMATON_JOB_REGISTRY[make.job].plan(automaton, order, make, stations, sources, most)
    if job ~= nil then
        job.order, job.make = order, make
    end
    return job, text, kind
end


function OrderWork.find(automaton, places, kind)
    -- The first order of a job that can be done, or nil with what the core's screen says of the job and how bad that is
    -- Fills automaton.orderStates for its orders
    local found, bad, count = nil, 0, 0
    for i, order in ipairs(automaton.core.orders) do
        if OrderWork.jobOf(order) == kind then
            count = count + 1
            local job, text, how = OrderWork.jobFor(automaton, order, places)
            if job ~= nil then
                text, how = "Next", "wait"
                if found == nil then
                    found, job.index = job, i
                end
            end
            automaton.orderStates[i] = {text = text, kind = how}
            bad = bad + (how == "bad" and 1 or 0)
        end
    end
    if count == 0 then
        return nil, "No orders, give it some on the Orders page", "wait"
    end
    local none = found == nil and bad == count
    return found, found ~= nil and "Making things" or none and "Cant do its orders, see the Orders page" or "Nothing to make now",
        none and "bad" or "good"
end

return OrderWork
