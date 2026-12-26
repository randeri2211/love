local Inventories = require "items.inventories"
local Items = require "items.items"
local Orders = require "items.orders"
local Pathfinder = require "world_utils.pathfinder"
local Processing = require "items.processing"
local Sound = require "world_utils.sound"
local EnemyCasting = require "magic.enemyCasting"

-- A bound automaton's work(see docs/game-design: Bound automatons): between its rounds it does the first of its core's jobs
-- (core.jobs) there is something to do for. It finishes what it is at before it looks again, only guarding goes in
-- between: at once when it comes first, else when there is no work before it(automaton.busy) or it was hurt
-- Crafting(see items/orders) does its core's orders, the first one that can be done now
-- Every item is a real one: it walks to a chest and takes the ingredients, walks to the station and makes the thing
-- there, and walks to a chest with it. What a station does over time it only brings to it with its fuel, and comes back
-- for the result. What it carries is kept by its core(core.carried), so nothing is lost when it falls or the world is
-- saved: whatever it carries without a job for it, it puts away first
-- Its farm work: a spell with Grow or Harvest it was taught is cast at the crops in its area that
-- need it(the tend stage), in the order it was taught them. What it harvests goes straight in what it carries
-- automaton.job = {stage = "fetch"|"work"|"collect"|"put", order, make, needs = {input with the count in all...}, times,
-- station, rank}, rank is where its kind of work comes in the core's jobs. automaton.orderStates = {{text, kind = "good"|"bad"|
-- "wait"}...} is what its core's screen says of each order, automaton.jobStates the same by kind of job
local AutomatonWork = {}

local AGAIN = 1             -- Seconds until it looks for something to do again
local HANDLE = 0.4          -- Seconds it takes to put something in or out
local AVOID = 10            -- Seconds it leaves alone what it found no way to
local TRIES = 6             -- Times it sets out for one place before it counts as no way
-- What its core's screen says while it is at it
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
    if distance(x, y, bx, by) > AUTOMATON_REACH * TILE_SIZE then
        return false
    end
    local hit = map:castRay(x, y, bx, by)
    return hit == nil or hit.block == block
end


local function placeFor(automaton, block)
    -- The nearest place to use a block from, nil for none
    local tx, ty = automaton:locate()
    local spots = {}
    local bx, by = centerOf(block)
    local btx, bty = bx / TILE_SIZE, by / TILE_SIZE
    for i, spot in ipairs(automaton.core.survey.spots) do
        if math.abs(spot.tx + 0.5 - btx) <= AUTOMATON_REACH + 1 and math.abs(spot.ty + 0.5 - bty) <= AUTOMATON_REACH + 1
            and automaton.core.finder:onFloor(spot.tx, spot.ty) and touches(spot.tx, spot.ty, block) then
            table.insert(spots, {spot = spot, far = math.abs(spot.tx - tx) + math.abs(spot.ty - ty)})
        end
    end
    table.sort(spots, function(a, b) return a.far < b.far end)
    return spots
end


local function goTo(automaton, block, dt)
    -- "there" when it stands by a block and has had the time to use it, "going" on the way, "never" for no way
    local job = automaton.job
    local tx, ty = automaton:locate()
    if job.at ~= block then
        job.at, job.tries, job.handle = block, 0, HANDLE
    end
    if touches(tx, ty, block) and automaton.core.finder:onFloor(tx, ty) then
        automaton:face(centerOf(block) >= automaton.body:getX() and "right" or "left")
        job.handle = job.handle - dt
        return job.handle <= 0 and "there" or "going"
    end
    job.tries = job.tries + 1
    if job.tries <= TRIES then
        for i, each in ipairs(placeFor(automaton, block)) do
            if i > 4 then
                break
            end
            local route = automaton.core.finder:route(tx, ty, each.spot.tx, each.spot.ty, automaton.core:area())
            if route ~= nil and #route > 0 then
                automaton.route, automaton.goal = route, each.spot
                return "going"
            end
        end
    end
    automaton.avoid[block] = automaton.age + AVOID
    return "never"
end


local function open(automaton, blocks)
    -- The ones it hasnt just found no way to
    local list = {}
    for i, block in ipairs(blocks or {}) do
        if (automaton.avoid[block] or 0) <= automaton.age then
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


local function drop(automaton, item, count)
    local x, y = automaton.body:getWorldCenter()
    map.drops:spawn(item, count, x, y, false)
end


local function makeOne(automaton, make)
    -- One batch of a recipe out of what it carries, false when something is missing after all
    local carried = automaton.core.carried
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
        drop(automaton, make.output, left)
    end
    return true
end


-- Finding something to do
local function sourcesOf(automaton, order, places)
    -- The chests an order takes from, nil when its chest is gone
    if order.from then
        local chest = Orders.chestAt(places, order.from)
        return chest and open(automaton, {chest}) or nil
    end
    return open(automaton, places.chests)
end


local function targetOf(automaton, order, places, item)
    -- The chest an order brings an item to: its own, else one with some of it already, else any. nil and why for none
    if order.to then
        local chest = Orders.chestAt(places, order.to)
        if chest == nil then
            return nil, "The chest it goes to is gone"
        elseif #open(automaton, {chest}) == 0 then
            return nil, "No way to " .. (chest.customName or "the chest it goes to")
        elseif not Inventories.canAdd(chest.inventory, item) then
            return nil, (chest.customName or "The chest it goes to") .. " is full"
        end
        return chest
    end
    local any = nil
    for i, chest in ipairs(open(automaton, places.chests)) do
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


local function inOrders(core, item)
    -- Whether one of its orders makes or takes it, wood can be both harvest and ingredient
    for i, order in ipairs(core.orders) do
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


local function homeOf(automaton, item, places)
    -- Where something it carries goes: what an order makes to that order's chest, an ingredient back where it is from
    local core = automaton.core
    if core.harvestTo and isHarvest(item) then
        return targetOf(automaton, {to = core.harvestTo}, places, item)
    end
    for i, order in ipairs(core.orders) do
        if Orders.find(order.make).output == item then
            local gone = order.to and Orders.chestAt(places, order.to) == nil
            if not gone then
                return targetOf(automaton, order, places, item)
            end
        end
    end
    for i, order in ipairs(core.orders) do
        for j, input in ipairs(order.from and Orders.find(order.make).inputs or {}) do
            local chest = Orders.counts({item = item, count = 1}, input) and Orders.chestAt(places, order.from) or nil
            if chest ~= nil and #open(automaton, {chest}) > 0 and Inventories.canAdd(chest.inventory, item) then
                return chest
            end
        end
    end
    return targetOf(automaton, {to = false}, places, item)
end


local function stationJob(automaton, order, make, station, sources, most)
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
    local inventories = inventoriesOf(sources)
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


local function jobFor(automaton, order, places)
    -- The next thing to do for an order, or nil with what its screen says and how bad that is
    local make = Orders.find(order.make)
    local sources = sourcesOf(automaton, order, places)
    if sources == nil then
        return nil, "The chest it takes from is gone", "bad"
    elseif #sources == 0 then
        return nil, order.from and "No way to the chest it takes from" or "No chest it can get to", "bad"
    end
    local to, why = targetOf(automaton, order, places, make.output)
    if to == nil then
        return nil, why, "bad"
    end
    local stations = make.station and places.stations[make.station] or nil
    if make.station ~= nil then
        local name = Items.displayName(make.station)
        if stations == nil then
            return nil, "No " .. name .. " in its area", "bad"
        end
        stations = open(automaton, stations)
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
            local job, why, how = stationJob(automaton, order, make, station, sources, most)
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
    local times = math.min(AUTOMATON_BATCH, most, math.max(1, math.floor(#automaton.core.carried.slots / 2 * Items.maxStack(make.output) / make.count)))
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
local function castFrom(automaton, x, y, crop, spell)
    -- Whether a spell cast by a body at x, y gets to a crop: it is in reach with nothing solid in between, from where
    -- the circle would be
    local cx, cy = centerOf(crop)
    local side = cx < x and -1 or 1
    local fromX, fromY = x + side * ENEMY_CAST_OFFSET * TILE_SIZE, y - TILE_SIZE * 0.3
    if (cx - fromX) * side < TILE_SIZE * 0.25 then
        return false        -- Under it or behind the circle
    end
    local params = spell:getParams()
    local reach = AUTOMATON_TEND_REACH * TILE_SIZE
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


local function farmJob(automaton, places, kind)
    -- The next crop to cast at for harvesting or growing, or nil with what its core's screen says and how bad that is
    if #places.crops == 0 then
        return nil, "No crops in its area", "wait"
    end
    local x, y = automaton.body:getWorldCenter()
    local room = 0
    for i, slot in ipairs(automaton.core.carried.slots) do
        room = room + (slot and 0 or 1)
    end
    local waiting, how = nil, nil
    for i, farm in ipairs(automaton.farming) do
        local params = farm.spell:getParams()
        local tends = {grow = kind == "grow" and params.grow or 0, harvest = kind == "harvest" and params.harvest or 0}
        local best, bestFar = nil, math.huge
        if farm.kind ~= kind then
            -- Another job's
        elseif kind == "grow" and params.harvest > 0 and not automaton.core:does("harvest") then
            waiting, how = waiting or "Its spell harvests too, and that is turned off", how or "bad"
        else
            for j, crop in ipairs(kind == "harvest" and room < 2 and {} or open(automaton, places.crops)) do
                if crop:wants(tends) then
                    local cx, cy = centerOf(crop)
                    local far = distance(x, y, cx, cy)
                    if far < bestFar then
                        best, bestFar = crop, far
                    end
                end
            end
        end
        if best ~= nil and farm.spell:canCast(automaton) then
            return {stage = "tend", crop = best, spell = farm.spell, kind = kind, tends = tends, needs = {}, casts = 0}, FARM_SAYS[kind], "good"
        elseif best ~= nil then
            waiting = waiting or (params.complexity > automaton.combatStats.maxComplexity and "Its spell is too complex for it now"
                or "Waiting for mana")
            how = how or "wait"
        end
    end
    return nil, waiting or (kind == "harvest" and "Nothing is ripe" or "Everything is growing fast"), how or "good"
end


local function craftJob(automaton, places)
    -- The first order that can be done, or nil. Fills automaton.orderStates
    local core = automaton.core
    local found, bad, states = nil, 0, {}
    for i, order in ipairs(core.orders) do
        local job, text, kind = jobFor(automaton, order, places)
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
    automaton.orderStates = states
    local none = found == nil and bad > 0 and bad == #core.orders
    if #core.orders == 0 then
        return nil, "No orders, give it some on the Crafting page", "wait"
    end
    return found, found ~= nil and "Making things" or none and "Cant do its orders, see the Crafting page" or "Nothing to make now",
        none and "bad" or "good"
end


local function carriedRank(core)
    -- Where putting away what it carries comes in the jobs: with the work it is from. nil with empty hands
    local rank = nil
    for i, slot in ipairs(core.carried.slots) do
        if slot then
            local harvest = isHarvest(slot.item)
            rank = math.min(rank or math.huge, harvest and core:rank("harvest") or math.huge,
                (not harvest or inOrders(core, slot.item)) and core:rank("craft") or math.huge)
        end
    end
    return rank
end


local function nextJob(automaton)
    -- What to do now: the first of the core's jobs there is something to do for, after what it carries is put away
    -- Fills automaton.jobStates and automaton.orderStates
    local core = automaton.core
    local places = Orders.places(core)
    automaton.places, automaton.stuck, automaton.jobStates = places, false, {}
    local first = nil
    local carrying, putJob, holds = carriedRank(core), nil, nil
    for i, slot in ipairs(carrying and core.carried.slots or {}) do
        if slot then
            local chest, why = homeOf(automaton, slot.item, places)
            if chest ~= nil then
                putJob = {stage = "put", needs = {}, rank = carrying}
            else
                holds = "Holds " .. Items.displayName(slot.item) .. ". " .. why
            end
            break
        end
    end
    for i, entry in ipairs(core.jobs) do
        local kind = entry.kind
        local job, text, how = nil, nil, nil
        if kind == "craft" and not entry.on then
            automaton.orderStates = {}
            for j, order in ipairs(core.orders) do
                automaton.orderStates[j] = {text = "Crafting is turned off", kind = "wait"}
            end
        elseif kind == "craft" and holds ~= nil then
            automaton.orderStates, automaton.stuck = {}, true
            for j, order in ipairs(core.orders) do
                automaton.orderStates[j] = {text = holds, kind = "bad"}
            end
            text, how = holds, "bad"
        elseif kind == "craft" then
            job, text, how = craftJob(automaton, places)
            automaton.stuck = how == "bad"
        elseif kind ~= "guard" and core:does(kind) then
            job, text, how = farmJob(automaton, places, kind)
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
        automaton.jobStates[kind] = text ~= nil and {text = text, kind = how} or nil
    end
    if putJob ~= nil and not (first ~= nil and first.kind == "harvest" and first.rank <= carrying) then
        return putJob       -- A whole field first, then to the chest
    end
    if first ~= nil then
        automaton.stuck = automaton.stuck and holds ~= nil
    end
    return first
end


-- Doing it
local STAGES = {}


function STAGES.fetch(automaton, job, dt)
    -- Chest by chest, until it has everything or no chest has more
    local carried = automaton.core.carried
    local missing = nil
    local sources = sourcesOf(automaton, job.order, automaton.places) or {}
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
    local how = goTo(automaton, missing.chest, dt)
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


function STAGES.work(automaton, job, dt)
    local make, carried = job.make, automaton.core.carried
    if job.station ~= nil then
        if map:peek(job.station.mx, job.station.my) ~= job.station then
            return false
        end
        local how = goTo(automaton, job.station, dt)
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


function STAGES.collect(automaton, job, dt)
    local station = job.station
    if map:peek(station.mx, station.my) ~= station then
        return false
    end
    local how = goTo(automaton, station, dt)
    if how ~= "there" then
        return how == "going"
    end
    local out = station.output
    if out then
        local left = Inventories.addStack(automaton.core.carried, out)
        station.output = left > 0 and {item = out.item, count = left, data = out.data} or false
    end
    return false
end


function STAGES.put(automaton, job, dt)
    -- Everything it carries that goes in the same chest
    local carried = automaton.core.carried
    local first = nil
    for i, slot in ipairs(carried.slots) do
        first = first or slot or nil
    end
    local chest = first and homeOf(automaton, first.item, automaton.places) or nil
    if chest == nil or map:peek(chest.mx, chest.my) ~= chest then
        return false
    end
    local how = goTo(automaton, chest, dt)
    if how ~= "there" then
        return how == "going"
    end
    for i, slot in ipairs(carried.slots) do
        if slot and homeOf(automaton, slot.item, automaton.places) == chest then
            Inventories.moveSlot(carried, i, chest.inventory)
        end
    end
    job.at = nil
    return not Inventories.isEmpty(carried)
end


function STAGES.tend(automaton, job, dt)
    -- Goes where it can cast at a crop from, casts, and sees whether it did something
    local crop = job.crop
    if automaton.casting ~= nil then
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
    if job.casts >= AUTOMATON_TEND_TRIES then
        automaton.avoid[crop] = automaton.age + AVOID
        return false
    end
    local tx, ty = automaton:locate()
    local finder = automaton.core.finder
    local x, y = automaton.body:getWorldCenter()
    local cx, cy = centerOf(crop)
    if finder:onFloor(tx, ty) and castFrom(automaton, x, y, crop, job.spell) then
        if not job.spell:canCast(automaton) then
            return false
        end
        automaton:face(cx >= x and "right" or "left")
        job.casts, job.lands = job.casts + 1, LANDS
        EnemyCasting.begin(automaton, job.spell, {x = cx, y = cy})
        return true
    end
    job.walks = (job.walks or 0) + 1
    local spots = {}
    for i, spot in ipairs(job.walks <= TRIES and automaton.core.survey.spots or {}) do
        local sx, sy = (spot.tx + 0.5) * TILE_SIZE, (spot.ty + 1) * TILE_SIZE - PLAYER_HEIGHT / 2
        if math.abs(sx - cx) <= AUTOMATON_TEND_REACH * TILE_SIZE and math.abs(sy - cy) <= AUTOMATON_TEND_REACH * TILE_SIZE
            and finder:onFloor(spot.tx, spot.ty) and castFrom(automaton, sx, sy, crop, job.spell) then
            table.insert(spots, {spot = spot, far = math.abs(spot.tx - tx) + math.abs(spot.ty - ty)})
        end
    end
    table.sort(spots, function(a, b) return a.far < b.far end)
    for i = 1, math.min(4, #spots) do
        local spot = spots[i].spot
        local route = finder:route(tx, ty, spot.tx, spot.ty, automaton.core:area())
        if route ~= nil and #route > 0 then
            automaton.route, automaton.goal = route, spot
            return true
        end
    end
    automaton.avoid[crop] = automaton.age + AVOID
    return false
end


function AutomatonWork.stop(automaton)
    automaton.job, automaton.lookForWork = nil, 0
end


function AutomatonWork.step(automaton, dt, before)
    -- Between two moves: true while it is at work(else it walks its rounds, see Automaton:choose)
    -- before is asked first, with enemies still to be looked at: only the work its core has before guarding
    local core = automaton.core
    local guard = before and core:rank("guard") or math.huge
    if before then
        automaton.busy = false
        local any = false
        for i, job in ipairs(core.jobs) do
            any = any or (i < guard and core:does(job.kind))
        end
        if not any then
            return false
        end
    end
    if #core.orders == 0 and #(automaton.farming or {}) == 0 and Inventories.isEmpty(core.carried) then
        automaton.job, automaton.stuck, automaton.orderStates, automaton.jobStates = nil, false, nil, nil
        return false
    end
    local tx, ty = automaton:locate()
    if core.survey == nil or tx == nil or not core.survey.safe[Pathfinder.key(tx, ty)] then
        return false
    end
    automaton.lost = 0
    automaton.avoid = automaton.avoid or setmetatable({}, {__mode = "k"})
    local job = automaton.job
    if job ~= nil and (job.order ~= nil and not (core:hasOrder(job.order) and core:does("craft")) or job.kind ~= nil and not core:does(job.kind)) then
        job, automaton.job = nil, nil      -- Its owner changed their mind
    end
    if job == nil or job.rank > guard then
        automaton.lookForWork = (automaton.lookForWork or 0) - dt
        if automaton.lookForWork <= 0 then
            automaton.lookForWork = AGAIN
            local found = nextJob(automaton)
            if job == nil or (found ~= nil and found.rank < guard) then
                job = found         -- Something it was at stays for after the fight
            end
            automaton.job = job
        end
        if job == nil or job.rank > guard then
            return false
        end
    end
    automaton.busy = before == true
    local states = automaton.orderStates
    if job.index ~= nil and states ~= nil and states[job.index] ~= nil then
        states[job.index].text, states[job.index].kind = SAYS[job.stage], "good"
    end
    if not STAGES[job.stage](automaton, job, dt) then
        AutomatonWork.stop(automaton)
        return before == true or automaton.route ~= nil      -- It looks for more before it turns to an enemy
    end
    return true
end


function AutomatonWork.carries(automaton)
    -- The item it shows in its hands, nil for none
    for i, slot in ipairs(automaton.core.carried.slots) do
        if slot then
            return slot.item
        end
    end
    return nil
end

return AutomatonWork
