local Inventories = require "items.inventories"
local Items = require "items.items"
local Orders = require "items.orders"
local Pathfinder = require "world_utils.pathfinder"
local Processing = require "items.processing"
local Sound = require "world_utils.sound"
local EnemyCasting = require "magic.enemyCasting"

-- A bound helper's work(see docs/game-design: Bound helpers): between its rounds it does the first of its stone's jobs
-- (stone.jobs) there is something to do for. It finishes what it is at before it looks again, only guarding goes in
-- between: at once when it comes first, else when there is no work before it(helper.busy) or it was hurt
-- Crafting(see items/orders) does its stone's orders, the first one that can be done now
-- Every item is a real one: it walks to a chest and takes the ingredients, walks to the station and makes the thing
-- there, and walks to a chest with it. What a station does over time it only brings to it with its fuel, and comes back
-- for the result. What it carries is kept by its stone(stone.carried), so nothing is lost when it falls or the world is
-- saved: whatever it carries without a job for it, it puts away first
-- Its farm work: a spell with Grow or Harvest it was taught is cast at the crops in its area that
-- need it(the tend stage), in the order it was taught them. What it harvests goes straight in what it carries
-- helper.job = {stage = "fetch"|"work"|"collect"|"put", order, make, needs = {input with the count in all...}, times,
-- station, rank}, rank is where its kind of work comes in the stone's jobs. helper.orderStates = {{text, kind = "good"|"bad"|
-- "wait"}...} is what its stone's screen says of each order, helper.jobStates the same by kind of job
local HelperWork = {}

local AGAIN = 1             -- Seconds until it looks for something to do again
local HANDLE = 0.4          -- Seconds it takes to put something in or out
local AVOID = 10            -- Seconds it leaves alone what it found no way to
local TRIES = 6             -- Times it sets out for one place before it counts as no way
-- What its stone's screen says while it is at it
local FARM_SAYS = {harvest = "Harvesting", grow = "Making crops grow"}
local LANDS = 0.9           -- Seconds a spell has to get to its crop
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


local function isHarvest(item)
    for name, crop in pairs(CROP_REGISTRY) do
        if item == crop.seeds or item == crop.gives then
            return true
        end
        for element, other in pairs(crop.changes or {}) do
            if item == other then
                return true
            end
        end
    end
    return false
end


local function inOrders(stone, item)
    -- Whether one of its orders makes or takes it, wood can be both harvest and ingredient
    for i, order in ipairs(stone.orders) do
        local make = Orders.find(order.make)
        if make.output == item then
            return true
        end
        for j, input in ipairs(make.inputs) do
            if Orders.counts({item = item, count = 1}, input) then
                return true
            end
        end
    end
    return false
end


local function homeOf(helper, item, places)
    -- Where something it carries goes: what an order makes to that order's chest, an ingredient back where it is from
    local stone = helper.stone
    if stone.harvestTo and isHarvest(item) then
        return targetOf(helper, {to = stone.harvestTo}, places, item)
    end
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
    local times = math.min(HELPER_BATCH, most, math.max(1, math.floor(#helper.stone.carried.slots / 2 * Items.maxStack(make.output) / make.count)))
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


-- Farming
local function castFrom(helper, x, y, crop, spell)
    -- Whether a spell cast by a body at x, y gets to a crop: it is in reach with nothing solid in between, from where
    -- the circle would be
    local cx, cy = centerOf(crop)
    local side = cx < x and -1 or 1
    local fromX, fromY = x + side * ENEMY_CAST_OFFSET * TILE_SIZE, y - TILE_SIZE * 0.3
    if (cx - fromX) * side < TILE_SIZE * 0.25 then
        return false        -- Under it or behind the circle
    end
    local params = spell:getParams()
    local reach = HELPER_TEND_REACH * TILE_SIZE
    if spell.core == "Area" then
        reach = math.min(reach, params.areaRadius * 1.9)      -- It appears in front of the circle and reaches this far
    elseif spell.core == "Laser" then
        reach = math.min(reach, params.reach * 0.95)
    elseif params.speed ~= nil then
        reach = math.min(reach, params.speed * params.lifetime * 0.9)
    end
    return distance(fromX, fromY, cx, cy) <= reach and map:castRay(x, y, fromX, fromY) == nil
        and map:castRay(fromX, fromY, cx, cy) == nil
end


local function farmJob(helper, places, kind)
    -- The next crop to cast at for harvesting or growing, or nil with what its stone's screen says and how bad that is
    if #places.crops == 0 then
        return nil, "No crops in its area", "wait"
    end
    local x, y = helper.body:getWorldCenter()
    local room = 0
    for i, slot in ipairs(helper.stone.carried.slots) do
        room = room + (slot and 0 or 1)
    end
    local waiting, how = nil, nil
    for i, farm in ipairs(helper.farming) do
        local params = farm.spell:getParams()
        local tends = {grow = kind == "grow" and params.grow or 0, harvest = kind == "harvest" and params.harvest or 0}
        local best, bestFar = nil, math.huge
        if farm.kind ~= kind then
            -- Another job's
        elseif kind == "grow" and params.harvest > 0 and not helper.stone:does("harvest") then
            waiting, how = waiting or "Its spell harvests too, and that is turned off", how or "bad"
        else
            for j, crop in ipairs(kind == "harvest" and room < 2 and {} or open(helper, places.crops)) do
                if crop:wants(tends) then
                    local cx, cy = centerOf(crop)
                    local far = distance(x, y, cx, cy)
                    if far < bestFar then
                        best, bestFar = crop, far
                    end
                end
            end
        end
        if best ~= nil and farm.spell:canCast(helper) then
            return {stage = "tend", crop = best, spell = farm.spell, kind = kind, tends = tends, needs = {}, casts = 0}, FARM_SAYS[kind], "good"
        elseif best ~= nil then
            waiting = waiting or (params.complexity > helper.combatStats.maxComplexity and "Its spell is too complex for it now"
                or "Waiting for mana")
            how = how or "wait"
        end
    end
    return nil, waiting or (kind == "harvest" and "Nothing is ripe" or "Everything is growing fast"), how or "good"
end


local function craftJob(helper, places)
    -- The first order that can be done, or nil. Fills helper.orderStates
    local stone = helper.stone
    local found, bad, states = nil, 0, {}
    for i, order in ipairs(stone.orders) do
        local job, text, kind = jobFor(helper, order, places)
        if job ~= nil and found == nil then
            found, job.index = job, i
            states[i] = {text = "Next", kind = "wait"}
        elseif job ~= nil then
            states[i] = {text = "Next", kind = "wait"}
        else
            states[i] = {text = text, kind = kind}
            bad = bad + (kind == "bad" and 1 or 0)
        end
    end
    helper.orderStates = states
    local none = found == nil and bad > 0 and bad == #stone.orders
    if #stone.orders == 0 then
        return nil, "No orders, give it some on the Crafting page", "wait"
    end
    return found, found ~= nil and "Making things" or none and "Cant do its orders, see the Crafting page" or "Nothing to make now",
        none and "bad" or "good"
end


local function carriedRank(stone)
    -- Where putting away what it carries comes in the jobs: with the work it is from. nil with empty hands
    local rank = nil
    for i, slot in ipairs(stone.carried.slots) do
        if slot then
            local harvest = isHarvest(slot.item)
            rank = math.min(rank or math.huge, harvest and stone:rank("harvest") or math.huge,
                (not harvest or inOrders(stone, slot.item)) and stone:rank("craft") or math.huge)
        end
    end
    return rank
end


local function nextJob(helper)
    -- What to do now: the first of the stone's jobs there is something to do for, after what it carries is put away
    -- Fills helper.jobStates and helper.orderStates
    local stone = helper.stone
    local places = Orders.places(stone)
    helper.places, helper.stuck, helper.jobStates = places, false, {}
    local first = nil
    local carrying, putJob, holds = carriedRank(stone), nil, nil
    for i, slot in ipairs(carrying and stone.carried.slots or {}) do
        if slot then
            local chest, why = homeOf(helper, slot.item, places)
            if chest ~= nil then
                putJob = {stage = "put", needs = {}, rank = carrying}
            else
                holds = "Holds " .. Items.displayName(slot.item) .. ". " .. why
            end
            break
        end
    end
    for i, entry in ipairs(stone.jobs) do
        local kind = entry.kind
        local job, text, how = nil, nil, nil
        if kind == "craft" and not entry.on then
            helper.orderStates = {}
            for j, order in ipairs(stone.orders) do
                helper.orderStates[j] = {text = "Crafting is turned off", kind = "wait"}
            end
        elseif kind == "craft" and holds ~= nil then
            helper.orderStates, helper.stuck = {}, true
            for j, order in ipairs(stone.orders) do
                helper.orderStates[j] = {text = holds, kind = "bad"}
            end
            text, how = holds, "bad"
        elseif kind == "craft" then
            job, text, how = craftJob(helper, places)
            helper.stuck = how == "bad"
        elseif kind ~= "guard" and stone:does(kind) then
            job, text, how = farmJob(helper, places, kind)
            if kind == "harvest" and holds ~= nil and job == nil then
                text, how = holds, "bad"
            end
        end
        if job ~= nil then
            job.rank = i
            if first == nil then
                first = job
            else
                text, how = "Next", "wait"
            end
        end
        helper.jobStates[kind] = text ~= nil and {text = text, kind = how} or nil
    end
    if putJob ~= nil and not (first ~= nil and first.kind == "harvest" and first.rank <= carrying) then
        return putJob       -- A whole field first, then to the chest
    end
    if first ~= nil then
        helper.stuck = helper.stuck and holds ~= nil
    end
    return first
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


function STAGES.tend(helper, job, dt)
    -- Goes where it can cast at a crop from, casts, and sees whether it did something
    local crop = job.crop
    if helper.casting ~= nil then
        return true
    end
    if job.lands ~= nil then
        job.lands = job.lands - dt
    end
    if map:peek(crop.mx, crop.my) ~= crop or not crop:wants(job.tends) then
        return false        -- Done
    elseif (job.lands or 0) > 0 then
        return true
    end
    if job.casts >= HELPER_TEND_TRIES then
        helper.avoid[crop] = helper.age + AVOID
        return false
    end
    local tx, ty = helper:locate()
    local finder = helper.stone.finder
    local x, y = helper.body:getWorldCenter()
    local cx, cy = centerOf(crop)
    if finder:onFloor(tx, ty) and castFrom(helper, x, y, crop, job.spell) then
        if not job.spell:canCast(helper) then
            return false
        end
        helper:face(cx >= x and "right" or "left")
        job.casts, job.lands = job.casts + 1, LANDS
        EnemyCasting.begin(helper, job.spell, {x = cx, y = cy})
        return true
    end
    job.walks = (job.walks or 0) + 1
    local spots = {}
    for i, spot in ipairs(job.walks <= TRIES and helper.stone.survey.spots or {}) do
        local sx, sy = (spot.tx + 0.5) * TILE_SIZE, (spot.ty + 1) * TILE_SIZE - PLAYER_HEIGHT / 2
        if math.abs(sx - cx) <= HELPER_TEND_REACH * TILE_SIZE and math.abs(sy - cy) <= HELPER_TEND_REACH * TILE_SIZE
            and finder:onFloor(spot.tx, spot.ty) and castFrom(helper, sx, sy, crop, job.spell) then
            table.insert(spots, {spot = spot, far = math.abs(spot.tx - tx) + math.abs(spot.ty - ty)})
        end
    end
    table.sort(spots, function(a, b) return a.far < b.far end)
    for i = 1, math.min(4, #spots) do
        local spot = spots[i].spot
        local route = finder:route(tx, ty, spot.tx, spot.ty, helper.stone:area())
        if route ~= nil and #route > 0 then
            helper.route, helper.goal = route, spot
            return true
        end
    end
    helper.avoid[crop] = helper.age + AVOID
    return false
end


function HelperWork.stop(helper)
    helper.job, helper.lookForWork = nil, 0
end


function HelperWork.step(helper, dt, before)
    -- Between two moves: true while it is at work(else it walks its rounds, see Helper:choose)
    -- before is asked first, with enemies still to be looked at: only the work its stone has before guarding
    local stone = helper.stone
    local guard = before and stone:rank("guard") or math.huge
    if before then
        helper.busy = false
        local any = false
        for i, job in ipairs(stone.jobs) do
            any = any or (i < guard and stone:does(job.kind))
        end
        if not any then
            return false
        end
    end
    if #stone.orders == 0 and #(helper.farming or {}) == 0 and Inventories.isEmpty(stone.carried) then
        helper.job, helper.stuck, helper.orderStates, helper.jobStates = nil, false, nil, nil
        return false
    end
    local tx, ty = helper:locate()
    if stone.survey == nil or tx == nil or not stone.survey.safe[Pathfinder.key(tx, ty)] then
        return false
    end
    helper.lost = 0
    helper.avoid = helper.avoid or setmetatable({}, {__mode = "k"})
    local job = helper.job
    if job ~= nil and (job.order ~= nil and not (stone:hasOrder(job.order) and stone:does("craft")) or job.kind ~= nil and not stone:does(job.kind)) then
        job, helper.job = nil, nil      -- Its owner changed their mind
    end
    if job == nil or job.rank > guard then
        helper.lookForWork = (helper.lookForWork or 0) - dt
        if helper.lookForWork <= 0 then
            helper.lookForWork = AGAIN
            local found = nextJob(helper)
            if job == nil or (found ~= nil and found.rank < guard) then
                job = found         -- Something it was at stays for after the fight
            end
            helper.job = job
        end
        if job == nil or job.rank > guard then
            return false
        end
    end
    helper.busy = before == true
    local states = helper.orderStates
    if job.index ~= nil and states ~= nil and states[job.index] ~= nil then
        states[job.index].text, states[job.index].kind = SAYS[job.stage], "good"
    end
    if not STAGES[job.stage](helper, job, dt) then
        HelperWork.stop(helper)
        return before == true or helper.route ~= nil      -- It looks for more before it turns to an enemy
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
