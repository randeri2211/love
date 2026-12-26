local Players = require "entities.players"
local Potions = require "items.potions"

-- What spells do to crops(see blocks/cropBlock) and trees(blocks/saplingBlock): Grow, Harvest and the elements, and to a cauldron
-- (blocks/cauldron): any player's spell finishes its brew, and an automaton's while that is its work(see jobs/brewing). They arent solid, so nothing hits them:
-- a bullet and a laser look at the tiles they pass(sweep), an area at the ones in it(see Area:query)
-- form.tends = {grow, harvest = how much of each, elements, brew = {runes by name, slots = how many count}}, nil for a spell that does nothing for them
local Tending = {}

local STEP = TILE_SIZE / 4


function Tending.of(params, caster, elements, spell)
    -- Only a player's elements change a crop, or one cast with Grow: a fight over a field leaves it as it was planted
    local grow, harvest = params.grow or 0, params.harvest or 0
    local brew = spell ~= nil and (Players.isPlayer(caster) or caster ~= nil and caster.job ~= nil and caster.job.brews) and {runes = Potions.runesOf(spell), slots = Potions.slots(caster.level)} or nil
    if grow <= 0 and harvest <= 0 and brew == nil and (elements == nil or not Players.isPlayer(caster)) then
        return nil
    end
    return {grow = grow, harvest = harvest, elements = elements, brew = brew}
end


function Tending.cropAt(x, y)
    local block = map:blockAt(x, y)
    return block ~= nil and block.tendable and block or nil
end


function Tending.sweep(form, x1, y1, x2, y2, touched)
    -- Every crop between two points. touched(crop, x, y) is called for the ones Grow or Harvest did something for, it
    -- returns true to stop there
    local steps = math.max(1, math.ceil(distance(x1, y1, x2, y2) / STEP))
    local last = nil
    for i = 0, steps do
        local x, y = x1 + (x2 - x1) * i / steps, y1 + (y2 - y1) * i / steps
        local crop = Tending.cropAt(x, y)
        if crop ~= nil and crop ~= last then
            last = crop
            local wanted = crop:wants(form.tends)
            crop:tend(form.tends, form.player)
            if wanted and touched ~= nil and touched(crop, x, y) then
                return true
            end
        end
    end
    return false
end

return Tending
