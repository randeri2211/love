local Hands = require "entities.automatonHands"
local Flora = require "world_utils.flora"

-- An automaton looks after the crops and trees in its area(see docs/game-design: Farming) with the Harvest or Grow spell it was taught:
-- it casts it at the nearest one that needs it. What it harvests goes straight in what it carries(see Automaton:receive)
local SAYS = {harvest = "Harvesting", grow = "Making crops grow"}


local function find(automaton, places, kind)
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
    for i, entry in ipairs(automaton.core.spells) do
        local spell = entry.spell
        local params = spell:getParams()
        local tends = {grow = kind == "grow" and params.grow or 0, harvest = kind == "harvest" and params.harvest or 0}
        local best, bestFar = nil, math.huge
        if params[kind] <= 0 then
            -- Another job's
        elseif kind == "grow" and params.harvest > 0 and not automaton.core:does("harvest") then
            waiting, how = waiting or "Its spell harvests too, and that is turned off", how or "bad"
        else
            for j, crop in ipairs(kind == "harvest" and room < 2 and {} or Hands.open(automaton, places.crops)) do
                if crop:wants(tends) then
                    local cx, cy = Hands.centerOf(crop)
                    local far = distance(x, y, cx, cy)
                    if far < bestFar then
                        best, bestFar = crop, far
                    end
                end
            end
        end
        if best ~= nil and spell:canCast(automaton) then
            return {stage = "tend", crop = best, spell = spell, tends = tends}, SAYS[kind], "good"
        elseif best ~= nil then
            waiting = waiting or (params.complexity > automaton.combatStats.maxComplexity and "Its spell is too complex for it now"
                or "Waiting for mana")
            how = how or "wait"
        end
    end
    return nil, waiting or (kind == "harvest" and "Nothing is ripe" or "Everything is growing fast"), how or "good"
end


local function tend(automaton, job, dt)
    -- Until its spell did something to the crop
    local crop = job.crop
    if automaton.casting == nil and (map:peek(crop.mx, crop.my) ~= crop or not crop:wants(job.tends)) then
        return false
    end
    return Hands.castAt(automaton, crop, job.spell, dt)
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


local function isPlant(block)
    -- A crop, or a tree: the lowest block of its trunk
    return block.isCrop or block.species ~= nil and Flora.isBase(map, block)
end


registerAutomatonJob("harvest", {
    title = "Harvest", order = 20, unlock = "Harvest for ripe crops and trees",
    uses = function(spell) return spell:getParams().harvest > 0 end,
    find = function(automaton, places) return find(automaton, places, "harvest") end,
    stages = {tend = tend},
    seeks = {crops = isPlant},
    gathers = isHarvest,
})
registerAutomatonJob("grow", {
    title = "Grow", order = 30, unlock = "Grow for crops and saplings",
    uses = function(spell) return spell:getParams().grow > 0 end,
    find = function(automaton, places) return find(automaton, places, "grow") end,
    stages = {tend = tend},
    seeks = {crops = isPlant},
})
