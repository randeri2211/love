local Crafting = require "items.crafting"
local Items = require "items.items"
local Processing = require "items.processing"
local Flora = require "world_utils.flora"

-- What a bound helper can be told to make(see entities/helperWork, set in ui/bindingPanel, kept by blocks/bindingStone)
-- An order is {make = key of what to make, from = the chest its ingredients come from, to = the chest it brings it to,
-- keep = how many there should be}: a chest is its map cell {x, y} or false for any in the area, keep is false for as
-- long as the ingredients last. Recipes and what stations do over time(see items/processing) are ordered the same way:
-- both become {key, output, count, inputs, station, category, process(only over time)} here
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
    -- Saved orders, or a joined player's: the ones that still make sense, no more than its stone remembers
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


function Orders.places(stone)
    -- The chests and stations in a stone's area, nearest first: {chests = {block...}, stations = {name = {block...}}}, and the
    -- crops and trees there(crops, a tree is the lowest block of its trunk)
    local places = {chests = {}, stations = {}, crops = {}}
    for dx = -stone.radius, stone.radius do
        for dy = -stone.radius, stone.radius do
            local block = map:peek(stone.mx + dx, stone.my + dy)
            if block ~= nil and block.chest and block.inventory ~= nil then
                table.insert(places.chests, block)
            elseif block ~= nil and (block.isCrop or block.species ~= nil and Flora.isBase(map, block)) then
                table.insert(places.crops, block)
            elseif block ~= nil and block.station then
                places.stations[block.name] = places.stations[block.name] or {}
                table.insert(places.stations[block.name], block)
            end
        end
    end
    local function nearer(a, b)
        local farA = math.abs(a.mx - stone.mx) + math.abs(a.my - stone.my)
        local farB = math.abs(b.mx - stone.mx) + math.abs(b.my - stone.my)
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
