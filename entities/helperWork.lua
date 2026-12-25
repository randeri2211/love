local Inventories = require "items.inventories"
local Items = require "items.items"
local Orders = require "items.orders"
local Pathfinder = require "world_utils.pathfinder"
local Processing = require "items.processing"
local Sound = require "world_utils.sound"

-- A bound helper's crafting(see docs/game-design: Bound helpers and items/orders): between its rounds and fights it
-- does its stone's orders, the first one that can be done now
-- Every item is a real one: it walks to a chest and takes the ingredients, walks to the station and makes the thing
-- there, and walks to a chest with it. What a station does over time it only brings to it with its fuel, and comes back
-- for the result. What it carries is kept by its stone(stone.carried), so nothing is lost when it falls or the world is
-- saved: whatever it carries without a job for it, it puts away first
-- helper.job = {stage = "fetch"|"work"|"collect"|"put", order, make, needs = {input with the count in all...}, times,
-- station}. helper.orderStates = {{text, kind = "good"|"bad"|"wait"}...} is what its stone's screen says of each order
local HelperWork = {}

local AGAIN = 1             -- Seconds until it looks for something to do again
local HANDLE = 0.4          -- Seconds it takes to put something in or out
local AVOID = 10            -- Seconds it leaves alone what it found no way to
local TRIES = 6             -- Times it sets out for one place before it counts as no way
-- What its stone's screen says while it is at it
local SAYS = {fetch = "Fetching what it needs", work = "Making it", collect = "Getting it from the station", put = "Putting it away"}


-- Getting to a block
local function centerOf(block)
    local x, y, w, h = block.x, block.y, block.width, block.height
    if block.footprint ~= nil and block.box ~= nil then
        x, y, w, h = block:box()
    end
    return x + w / 2, y + h / 2
end


local function touches(tx, ty, block)
    -- Whether it can use a block standing at a tile
    local x, y = (tx + 0.5) * TILE_SIZE, (ty + 1) * TILE_SIZE - PLAYER_HEIGHT / 2
    local bx, by = centerOf(block)
    if distance(x, y, bx, by) > HELPER_REACH * TILE_SIZE then
        return false
    end
    local hit = map:castRay(x, y, bx, by)
    return hit == nil or hit.block == block
end


local function placeFor(helper, block)
    -- The nearest place to use a block from, nil for none
    local tx, ty = helper:locate()
    local spots = {}
    local bx, by = centerOf(block)
    local btx, bty = bx / TILE_SIZE, by / TILE_SIZE
    for i, spot in ipairs(helper.stone.survey.spots) do
        if math.abs(spot.tx + 0.5 - btx) <= HELPER_REACH + 1 and math.abs(spot.ty + 0.5 - bty) <= HELPER_REACH + 1
            and helper.stone.finder:onFloor(spot.tx, spot.ty) and touches(spot.tx, spot.ty, block) then
            table.insert(spots, {spot = spot, far = math.abs(spot.tx - tx) + math.abs(spot.ty - ty)})
        end
    end
    table.sort(spots, function(a, b) return a.far < b.far end)
    return spots
end


local function goTo(helper, block, dt)
    -- "there" when it stands by a block and has had the time to use it, "going" on the way, "never" for no way
    local job = helper.job
    local tx, ty = helper:locate()
    if job.at ~= block then
        job.at, job.tries, job.handle = block, 0, HANDLE
    end
    if touches(tx, ty, block) and helper.stone.finder:onFloor(tx, ty) then
        helper:face(centerOf(block) >= helper.body:getX() and "right" or "left")
        job.handle = job.handle - dt
        return job.handle <= 0 and "there" or "going"
    end
    job.tries = job.tries + 1
    if job.tries <= TRIES then
        for i, each in ipairs(placeFor(helper, block)) do
            if i > 4 then
                break
            end
            local route = helper.stone.finder:route(tx, ty, each.spot.tx, each.spot.ty, helper.stone:area())
            if route ~= nil and #route > 0 then
                helper.route, helper.goal = route, each.spot
                return "going"
            end
        end
    end
    helper.avoid[block] = helper.age + AVOID
    return "never"
end


local function open(helper, blocks)
    -- The ones it hasnt just found no way to
    local list = {}
    for i, block in ipairs(blocks or {}) do
        if (helper.avoid[block] or 0) <= helper.age then
            table.insert(list, block)
        end
    end
    return list
end


local function inventoriesOf(chests)
    local list = {}
    for i, chest in ipairs(chests) do
        list[i] = chest.inventory
    end
    return list
end


-- Moving items
local function move(from, to, input, count)
    -- Up to count of what counts for an input from one inventory to another, returns how many went
    local moved = 0
    for i, slot in ipairs(from.slots) do
        if moved >= count then
            break
        end
        if Orders.counts(slot, input) then
            local want = math.min(count - moved, slot.count)
            local went = want - Inventories.add(to, slot.item, want)
            slot.count = slot.count - went
            moved = moved + went
            if slot.count <= 0 then
                from.slots[i] = false
            end
            if went < want then
                break
            end
        end
    end
    return moved
end


local function intoSlot(slot, carried, input, count)
    -- Up to count of an item it carries into a station's slot, returns the slot
    local room = Items.maxStack(input.item) - (slot and slot.count or 0)
    if slot and slot.item ~= input.item then
        return slot
    end
    local moved = Inventories.remove(carried, input.item, math.min(room, count))
    if moved <= 0 then
        return slot
    end
    return {item = input.item, count = (slot and slot.count or 0) + moved}
end


local function drop(helper, item, count)
    local x, y = helper.body:getWorldCenter()
    map.drops:spawn(item, count, x, y, false)
end


local function makeOne(helper, make)
    -- One batch of a recipe out of what it carries, false when something is missing after all
    local carried = helper.stone.carried
    local used = Inventories.fromData(nil, carried.size)
    for i, input in ipairs(make.inputs) do
        if move(carried, used, input, input.count) < input.count then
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
        drop(helper, make.output, left)
    end
    return true
end


-- Finding something to do
local function sourcesOf(helper, order, places)
    -- The chests an order takes from, nil when its chest is gone
    if order.from then
        local chest = Orders.chestAt(places, order.from)
        return chest and open(helper, {chest}) or nil
    end
    return open(helper, places.chests)
end


local function targetOf(helper, order, places, item)
    -- The chest an order brings an item to: its own, else one with some of it already, else any. nil and why for none
    if order.to then
        local chest = Orders.chestAt(places, order.to)
        if chest == nil then
            return nil, "The chest it goes to is gone"
        elseif #open(helper, {chest}) == 0 then
            return nil, "No way to " .. (chest.customName or "the chest it goes to")
        elseif not Inventories.canAdd(chest.inventory, item) then
            return nil, (chest.customName or "The chest it goes to") .. " is full"
        end
        return chest
    end
    local any = nil
    for i, chest in ipairs(open(helper, places.chests)) do
        if Inventories.canAdd(chest.inventory, item) then
            if Inventories.count(chest.inventory, item) > 0 then
                return chest
            end
            any = any or chest
        end
    end
    return any, any == nil and "No chest has room for it" or nil
end


local function homeOf(helper, item, places)
    -- Where something it carries goes: what an order makes to that order's chest, an ingredient back where it is from
    local stone = helper.stone
    for i, order in ipairs(stone.orders) do
        if Orders.find(order.make).output == item then
            local gone = order.to and Orders.chestAt(places, order.to) == nil
            if not gone then
                return targetOf(helper, order, places, item)
            end
        end
    end
    for i, order in ipairs(stone.orders) do
        for j, input in ipairs(order.from and Orders.find(order.make).inputs or {}) do
            local chest = Orders.counts({item = item, count = 1}, input) and Orders.chestAt(places, order.from) or nil
            if chest ~= nil and #open(helper, {chest}) > 0 and Inventories.canAdd(chest.inventory, item) then
                return chest
            end
        end
    end
    return targetOf(helper, {to = false}, places, item)
end


local function stationJob(helper, order, make, station, sources, most)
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
    if out and (loaded == 0 or starved or out.count >= HELPER_BATCH * make.count) then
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
    local inventories = inventoriesOf(sources)
    local times = 0
    local needs = {}
    if not starved then
        local missing = each - (input and input.count or 0)     -- Some of one may be in it already
        local have = Orders.have(inventories, process.input)
        if have < missing then
            return nil, string.format("Needs %d %s", each, Items.displayName(process.input.item)), "bad"
        end
        times = math.min(HELPER_BATCH, most, 1 + math.floor((have - missing) / each))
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


local function jobFor(helper, order, places)
    -- The next thing to do for an order, or nil with what its screen says and how bad that is
    local make = Orders.find(order.make)
    local sources = sourcesOf(helper, order, places)
    if sources == nil then
        return nil, "The chest it takes from is gone", "bad"
    elseif #sources == 0 then
        return nil, order.from and "No way to the chest it takes from" or "No chest it can get to", "bad"
    end
    local to, why = targetOf(helper, order, places, make.output)
    if to == nil then
        return nil, why, "bad"
    end
    local stations = make.station and places.stations[make.station] or nil
    if make.station ~= nil then
        local name = Items.displayName(make.station)
        if stations == nil then
            return nil, "No " .. name .. " in its area", "bad"
        end
        stations = open(helper, stations)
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
        for i, station in ipairs(make.process and stations or {}) do
            local input = station.input
            if input and input.item == make.process.input.item then
                have = have + math.floor(input.count / make.process.input.count) * make.count
            end
            if station.output and station.output.item == make.output then
                have = have + station.output.count
            end
        end
        most = math.max(0, math.ceil((order.keep - have) / make.count))
    end

    if make.process ~= nil then
        local text, kind
        for i, station in ipairs(stations) do
            local job, why, how = stationJob(helper, order, make, station, sources, most)
            if job ~= nil then
                job.station, job.order, job.make = station, order, make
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
    local times = math.min(HELPER_BATCH, most, math.max(1, math.floor(HELPER_CARRY / 2 * Items.maxStack(make.output) / make.count)))
    local inventories = inventoriesOf(sources)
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
    return {stage = "fetch", needs = needs, times = times, station = stations and stations[1] or nil, order = order, make = make}
end


local function nextJob(helper)
    -- What to do now: put away what it carries, else the first order that can be done. Fills helper.orderStates
    local stone = helper.stone
    local places = Orders.places(stone)
    helper.places, helper.stuck = places, false
    for i, slot in ipairs(stone.carried.slots) do
        if slot then
            local chest, why = homeOf(helper, slot.item, places)
            if chest ~= nil then
                return {stage = "put", needs = {}}
            end
            helper.stuck = true
            helper.orderStates = {}
            for j, order in ipairs(stone.orders) do
                helper.orderStates[j] = {text = "Holds " .. Items.displayName(slot.item) .. ". " .. why, kind = "bad"}
            end
            return nil
        end
    end
    local found, bad, states = nil, 0, {}
    for i, order in ipairs(stone.orders) do
        local job, text, kind = jobFor(helper, order, places)
        if job ~= nil and found == nil then
            found, job.index = job, i
            states[i] = {text = SAYS[job.stage], kind = "good"}
        elseif job ~= nil then
            states[i] = {text = "Next", kind = "wait"}
        else
            states[i] = {text = text, kind = kind}
            bad = bad + (kind == "bad" and 1 or 0)
        end
    end
    helper.orderStates = states
    helper.stuck = found == nil and bad > 0 and bad == #stone.orders
    return found
end


-- Doing it
local STAGES = {}


function STAGES.fetch(helper, job, dt)
    -- Chest by chest, until it has everything or no chest has more
    local carried = helper.stone.carried
    local missing = nil
    local sources = sourcesOf(helper, job.order, helper.places) or {}
    for i, need in ipairs(job.needs) do
        local short = need.count - Orders.have({carried}, need)
        if short > 0 and missing == nil then
            for j, chest in ipairs(sources) do
                if map:peek(chest.mx, chest.my) == chest and Orders.have({chest.inventory}, need) > 0 then
                    missing = {chest = chest}
                    break
                end
            end
        end
    end
    if missing == nil then
        job.stage = "work"
        return true
    end
    local how = goTo(helper, missing.chest, dt)
    if how == "never" then
        return false
    elseif how == "there" then
        local took = 0
        for i, need in ipairs(job.needs) do
            took = took + move(missing.chest.inventory, carried, need, need.count - Orders.have({carried}, need))
        end
        job.at = nil
        if took == 0 then
            job.stage = "work"      -- Its hands are full, it makes what it can of that
        end
    end
    return true
end


function STAGES.work(helper, job, dt)
    local make, carried = job.make, helper.stone.carried
    if job.station ~= nil then
        if map:peek(job.station.mx, job.station.my) ~= job.station then
            return false
        end
        local how = goTo(helper, job.station, dt)
        if how ~= "there" then
            return how == "going"
        end
    end
    if make.process ~= nil then
        -- The station does the rest
        local station = job.station
        for i, need in ipairs(job.needs) do
            if need.fuel then
                station.fuel = intoSlot(station.fuel, carried, need, need.count)
            else
                station.input = intoSlot(station.input, carried, need, need.count)
            end
        end
        return false
    end
    job.working = (job.working or 0) + dt
    if job.working < HELPER_CRAFT_TIME then
        return true
    end
    job.working = 0
    if not makeOne(helper, make) then
        return false
    end
    helper.made = (helper.made or 0) + make.count
    job.times = job.times - 1
    local x, y = helper.body:getWorldCenter()
    Sound.at("craft", x, y)
    return job.times > 0
end


function STAGES.collect(helper, job, dt)
    local station = job.station
    if map:peek(station.mx, station.my) ~= station then
        return false
    end
    local how = goTo(helper, station, dt)
    if how ~= "there" then
        return how == "going"
    end
    local out = station.output
    if out then
        local left = Inventories.addStack(helper.stone.carried, out)
        station.output = left > 0 and {item = out.item, count = left, data = out.data} or false
    end
    return false
end


function STAGES.put(helper, job, dt)
    -- Everything it carries that goes in the same chest
    local carried = helper.stone.carried
    local first = nil
    for i, slot in ipairs(carried.slots) do
        first = first or slot or nil
    end
    local chest = first and homeOf(helper, first.item, helper.places) or nil
    if chest == nil or map:peek(chest.mx, chest.my) ~= chest then
        return false
    end
    local how = goTo(helper, chest, dt)
    if how ~= "there" then
        return how == "going"
    end
    for i, slot in ipairs(carried.slots) do
        if slot and homeOf(helper, slot.item, helper.places) == chest then
            Inventories.moveSlot(carried, i, chest.inventory)
        end
    end
    job.at = nil
    return not Inventories.isEmpty(carried)
end


function HelperWork.stop(helper)
    helper.job, helper.lookForWork = nil, 0
end


function HelperWork.step(helper, dt)
    -- Between two moves, when it isnt fighting: true while it is at work(else it walks its rounds, see Helper:choose)
    local stone = helper.stone
    if #stone.orders == 0 and Inventories.isEmpty(stone.carried) then
        helper.job, helper.stuck, helper.orderStates = nil, false, nil
        return false
    end
    local tx, ty = helper:locate()
    if stone.survey == nil or tx == nil or not stone.survey.safe[Pathfinder.key(tx, ty)] then
        return false
    end
    helper.lost = 0
    helper.avoid = helper.avoid or setmetatable({}, {__mode = "k"})
    local job = helper.job
    if job ~= nil and job.order ~= nil and not stone:hasOrder(job.order) then
        job, helper.job = nil, nil      -- Its owner changed their mind
    end
    if job == nil then
        helper.lookForWork = (helper.lookForWork or 0) - dt
        if helper.lookForWork > 0 then
            return false
        end
        helper.lookForWork = AGAIN
        job = nextJob(helper)
        helper.job = job
        if job == nil then
            return false
        end
    end
    local states = helper.orderStates
    if job.index ~= nil and states ~= nil and states[job.index] ~= nil then
        states[job.index].text = SAYS[job.stage]
    end
    if not STAGES[job.stage](helper, job, dt) then
        HelperWork.stop(helper)
        return helper.route ~= nil
    end
    return true
end


function HelperWork.carries(helper)
    -- The item it shows in its hands, nil for none
    for i, slot in ipairs(helper.stone.carried.slots) do
        if slot then
            return slot.item
        end
    end
    return nil
end

return HelperWork
