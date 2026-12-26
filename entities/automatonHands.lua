local Inventories = require "items.inventories"
local Items = require "items.items"
local Orders = require "items.orders"
local EnemyCasting = require "magic.enemyCasting"

-- What a bound automaton's jobs(see registerAutomatonJob and jobs/) do with its body: walk to a block and use it, move items, cast
-- its spell at a block. Every one is called again each step until it says it is done, a job keeps where it is in its own table
local Hands = {}

local TRIES = 6             -- Times it sets out for one place before it counts as no way
local HANDLE = 0.4          -- Seconds it takes to put something in or out
local AVOID = 10            -- Seconds it leaves alone what it found no way to
local LANDS = 0.9           -- Seconds a spell has to get to what it was cast at


-- Getting to a block
function Hands.centerOf(block)
    local x, y, w, h = block.x, block.y, block.width, block.height
    if block.footprint ~= nil and block.box ~= nil then
        x, y, w, h = block:box()
    end
    return x + w / 2, y + h / 2
end


function Hands.touches(tx, ty, block)
    -- Whether it can use a block standing at a tile
    local x, y = (tx + 0.5) * TILE_SIZE, (ty + 1) * TILE_SIZE - PLAYER_HEIGHT / 2
    local bx, by = Hands.centerOf(block)
    if distance(x, y, bx, by) > AUTOMATON_REACH * TILE_SIZE then
        return false
    end
    local hit = map:castRay(x, y, bx, by)
    return hit == nil or hit.block == block
end


function Hands.placeFor(automaton, block)
    -- The nearest place to use a block from, nil for none
    local tx, ty = automaton:locate()
    local spots = {}
    local bx, by = Hands.centerOf(block)
    local btx, bty = bx / TILE_SIZE, by / TILE_SIZE
    for i, spot in ipairs(automaton.core.survey.spots) do
        if math.abs(spot.tx + 0.5 - btx) <= AUTOMATON_REACH + 1 and math.abs(spot.ty + 0.5 - bty) <= AUTOMATON_REACH + 1
            and automaton.core.finder:onFloor(spot.tx, spot.ty) and Hands.touches(spot.tx, spot.ty, block) then
            table.insert(spots, {spot = spot, far = math.abs(spot.tx - tx) + math.abs(spot.ty - ty)})
        end
    end
    table.sort(spots, function(a, b) return a.far < b.far end)
    return spots
end


function Hands.goTo(automaton, block, dt)
    -- "there" when it stands by a block and has had the time to use it, "going" on the way, "never" for no way
    local job = automaton.job
    local tx, ty = automaton:locate()
    if job.at ~= block then
        job.at, job.tries, job.handle = block, 0, HANDLE
    end
    if Hands.touches(tx, ty, block) and automaton.core.finder:onFloor(tx, ty) then
        automaton:face(Hands.centerOf(block) >= automaton.body:getX() and "right" or "left")
        job.handle = job.handle - dt
        return job.handle <= 0 and "there" or "going"
    end
    job.tries = job.tries + 1
    if job.tries <= TRIES then
        for i, each in ipairs(Hands.placeFor(automaton, block)) do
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


function Hands.open(automaton, blocks)
    -- The ones it hasnt just found no way to
    local list = {}
    for i, block in ipairs(blocks or {}) do
        if (automaton.avoid[block] or 0) <= automaton.age then
            table.insert(list, block)
        end
    end
    return list
end


function Hands.inventoriesOf(chests)
    local list = {}
    for i, chest in ipairs(chests) do
        list[i] = chest.inventory
    end
    return list
end


-- Moving items
function Hands.move(from, to, input, count)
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


function Hands.intoSlot(slot, carried, input, count)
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


function Hands.drop(automaton, item, count)
    local x, y = automaton.body:getWorldCenter()
    map.drops:spawn(item, count, x, y, false)
end


-- Casting
function Hands.castFrom(automaton, x, y, block, spell)
    -- Whether a spell cast by a body at x, y gets to a block: it is in reach with nothing solid in between, from where
    -- the circle would be
    local cx, cy = Hands.centerOf(block)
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


function Hands.castAt(automaton, block, spell, dt)
    -- Goes where it can cast at a block from and casts. True while it is at it, false when it cant: no mana, no way, or it
    -- cast AUTOMATON_TEND_TRIES times. A job that sees its spell work sets job.casts back to 0
    local job = automaton.job
    if automaton.casting ~= nil then
        return true
    end
    job.casts, job.lands = job.casts or 0, (job.lands or 0) - dt
    if job.lands > 0 then
        return true
    end
    if job.casts >= AUTOMATON_TEND_TRIES then
        automaton.avoid[block] = automaton.age + AVOID
        return false
    end
    local tx, ty = automaton:locate()
    local finder = automaton.core.finder
    local x, y = automaton.body:getWorldCenter()
    local cx, cy = Hands.centerOf(block)
    if finder:onFloor(tx, ty) and Hands.castFrom(automaton, x, y, block, spell) then
        if not spell:canCast(automaton) then
            return false
        end
        automaton:face(cx >= x and "right" or "left")
        job.casts, job.lands = job.casts + 1, LANDS
        EnemyCasting.begin(automaton, spell, {x = cx, y = cy})
        return true
    end
    job.walks = (job.walks or 0) + 1
    local spots = {}
    for i, spot in ipairs(job.walks <= TRIES and automaton.core.survey.spots or {}) do
        local sx, sy = (spot.tx + 0.5) * TILE_SIZE, (spot.ty + 1) * TILE_SIZE - PLAYER_HEIGHT / 2
        if math.abs(sx - cx) <= AUTOMATON_TEND_REACH * TILE_SIZE and math.abs(sy - cy) <= AUTOMATON_TEND_REACH * TILE_SIZE
            and finder:onFloor(spot.tx, spot.ty) and Hands.castFrom(automaton, sx, sy, block, spell) then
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
    automaton.avoid[block] = automaton.age + AVOID
    return false
end


return Hands
