local Crafting = require "items.crafting"
local Items = require "items.items"
local Processing = require "items.processing"

-- What a bound automaton can be told to make(see entities/automatonWork, set in ui/controllerPanel, kept by entities/automatonCore)
-- An order is {make = key of what to make, from = the chest its ingredients come from, to = the chest it brings it to,
-- keep = how many there should be}: a chest is its map cell {x, y} or false for any in the area, keep is false for as
-- long as the ingredients last. Recipes and what stations do over time(see items/processing) are ordered the same way:
-- both become {key, job, output, count, inputs, station, category, process(only over time)} here. job is the kind of job
-- that does it(see registerAutomatonJob), other jobs than crafting add theirs(job.makes): potions(see jobs/brewing)
-- Saved by key, not by place in the list, so a new recipe or a mod doesnt turn an order into another one
local Orders = {}

local list, byKey, counted = {}, {}, -1


local function fill()
    -- Again only when recipes were added
    if counted == #RECIPE_REGISTRY + #PROCESS_REGISTRY then
        return
    end
    counted = #RECIPE_REGISTRY + #PROCESS_REGISTRY
    list, byKey = {}, {}
    local stations = {}
    for i, recipe in ipairs(RECIPE_REGISTRY) do
        if recipe.station ~= nil then
            stations[recipe.station] = true
        end
    end
    for i, recipe in ipairs(Crafting.available(stations)) do
        table.insert(list, {output = recipe.output, count = recipe.count, inputs = recipe.inputs, station = recipe.station,
            category = recipe.category or "Other"})
    end
    for i, process in ipairs(PROCESS_REGISTRY) do
        table.insert(list, {output = process.output.item, count = process.output.count or 1, inputs = {process.input},
            station = process.station, category = Items.displayName(process.station) .. " work", process = process})
    end
    for i, make in ipairs(list) do
        make.job = "craft"
    end
    for i, job in ipairs(AUTOMATON_JOB_LIST) do
        for j, make in ipairs(job.makes ~= nil and job.makes() or {}) do
            make.job = job.kind
            table.insert(list, make)
        end
    end
    for i, make in ipairs(list) do
        make.key = Crafting.keyOf(make)
        byKey[make.key] = make
    end
end


function Orders.all()
    fill()
    return list
end


function Orders.find(key)
    -- What an order makes, nil when there is no such recipe anymore
    fill()
    return byKey[key]
end


function Orders.result(make, spells, level)
    -- What an automaton with those spells({name, spell} each) and level gets out of it: the same thing with another output and
    -- count when its job says so
    local job = AUTOMATON_JOB_REGISTRY[make.job]
    return job.result ~= nil and job.result(make, spells, level) or make
end


function Orders.isOutput(make, item)
    -- Whether an item is what it makes, whoever made it
    return item == make.output or (make.isOutput ~= nil and make.isOutput(item))
end


function Orders.new(make)
    return {make = make.key, from = false, to = false, keep = false}
end


local function cell(value)
    if type(value) ~= "table" or type(value.x) ~= "number" or type(value.y) ~= "number" then
        return false
    end
    return {x = math.floor(value.x), y = math.floor(value.y)}
end


function Orders.fromData(data, most)
    -- Saved orders, or a joined player's: the ones that still make sense, no more than its core remembers
    local orders = {}
    for i, order in ipairs(type(data) == "table" and data or {}) do
        if #orders < most and type(order) == "table" and Orders.find(order.make) ~= nil then
            local keep = tonumber(order.keep)
            if keep ~= nil and not (keep >= 1 and keep <= 9999) then
                keep = nil
            end
            table.insert(orders, {make = order.make, from = cell(order.from), to = cell(order.to),
                keep = keep and math.floor(keep) or false})
        end
    end
    return orders
end


function Orders.toData(orders)
    local data = {}
    for i, order in ipairs(orders) do
        data[i] = {make = order.make, from = cell(order.from), to = cell(order.to), keep = order.keep}
    end
    return data
end


function Orders.same(a, b)
    local function sameCell(p, q)
        return p == q or (p and q and p.x == q.x and p.y == q.y) or false
    end
    return a.make == b.make and a.keep == b.keep and sameCell(a.from, b.from) and sameCell(a.to, b.to)
end


function Orders.places(core)
    -- The chests and stations(and other blocks things are made at) in a core's area, nearest first: {chests = {block...},
    -- stations = {name = {block...}}}, and what its jobs look for there by name(job.seeks), in no order
    local places = {chests = {}, stations = {}}
    for name in pairs(AUTOMATON_SEEKS) do
        places[name] = {}
    end
    for dx = -core.radius, core.radius do
        for dy = -core.radius, core.radius do
            local block = map:peek(core.mx + dx, core.my + dy)
            if block ~= nil and block.chest and block.inventory ~= nil then
                table.insert(places.chests, block)
            elseif block ~= nil and (block.station or block.workplace) then
                places.stations[block.name] = places.stations[block.name] or {}
                table.insert(places.stations[block.name], block)
            end
            for name, wanted in pairs(block ~= nil and AUTOMATON_SEEKS or {}) do
                if wanted(block) then
                    table.insert(places[name], block)
                end
            end
        end
    end
    local function nearer(a, b)
        local farA = math.abs(a.mx - core.mx) + math.abs(a.my - core.my)
        local farB = math.abs(b.mx - core.mx) + math.abs(b.my - core.my)
        if farA ~= farB then
            return farA < farB
        end
        return a.mx < b.mx or (a.mx == b.mx and a.my < b.my)
    end
    table.sort(places.chests, nearer)
    for name, blocks in pairs(places.stations) do
        table.sort(blocks, nearer)
    end
    return places
end


function Orders.chestAt(places, at)
    for i, chest in ipairs(places.chests) do
        if chest.mx == at.x and chest.my == at.y then
            return chest
        end
    end
    return nil
end


function Orders.inputName(input)
    return input.group and "any " .. input.group or Items.displayName(input.item)
end


function Orders.counts(slot, input)
    -- Whether a stack can be used for an input. One with data(a wand somebody built) is never an ingredient
    return slot and slot.data == nil and Crafting.matches(slot.item, input)
end


function Orders.have(inventories, input)
    local total = 0
    for i, inventory in ipairs(inventories) do
        for j, slot in ipairs(inventory.slots) do
            if Orders.counts(slot, input) then
                total = total + slot.count
            end
        end
    end
    return total
end


function Orders.fuelIn(inventories, avoid)
    -- The fuel there is most of(not the item being worked on), nil for none
    local totals, best = {}, nil
    for i, inventory in ipairs(inventories) do
        for j, slot in ipairs(inventory.slots) do
            if slot and slot.data == nil and slot.item ~= avoid and Processing.fuel(slot.item) then
                totals[slot.item] = (totals[slot.item] or 0) + slot.count
                if best == nil or totals[slot.item] > totals[best] then
                    best = slot.item
                end
            end
        end
    end
    return best, best and totals[best] or 0
end

return Orders
