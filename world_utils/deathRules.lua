local Players = require "entities.players"

-- What dying costs in a world(see docs/game-design: Death), picked when the world is made and saved in its settings(death)
-- A rule: {name, title, text(for the new world window), weakens(slow mana for a while, and back with less health and mana),
-- dropsBag(the bag falls where the player died, what it wears stays on), final(the character is lost, with its world when
-- it is the world's owner)}. A mod can add its own with DeathRules.add
-- Only the host decides, a joined computer is told how its player stands(see network/stateSync)
local DeathRules = {}

DeathRules.LIST = {}


function DeathRules.add(rule)
    table.insert(DeathRules.LIST, rule)
end

DeathRules.add({name = "Gentle", title = "Gentle", text = "Nothing is lost"})
DeathRules.add({name = "Normal", title = "Normal", text = "You come back weakened for a while", weakens = true})
DeathRules.add({name = "Hard", title = "Hard", text = "Weakened, and your bag falls where you died", weakens = true, dropsBag = true})
DeathRules.add({name = "Hardcore", title = "Hardcore", text = "Final: the character and the world are lost", final = true})


function DeathRules.byName(name)
    for i, rule in ipairs(DeathRules.LIST) do
        if rule.name == name then
            return rule
        end
    end
    return nil
end


function DeathRules.of(settings)
    -- A world without a rule of its own(a test base) is gentle
    return DeathRules.byName(settings and settings.death) or DeathRules.LIST[1]
end


-- The weakness: who.weakness = {ends = on the world's clock}, saved with the player
function DeathRules.clean(saved)
    -- who.weakness from a save or the network, nil for anything that isnt one
    if type(saved) ~= "table" or not tonumber(saved.ends) then
        return nil
    end
    return {ends = tonumber(saved.ends)}
end


function DeathRules.weakFor(who)
    -- Seconds it is still weakened, 0 when it isnt
    if who.weakness == nil or map == nil then
        return 0
    end
    return math.max(0, who.weakness.ends - (map.time or 0))
end


function DeathRules.update(who)
    if who.weakness ~= nil and DeathRules.weakFor(who) <= 0 then
        who.weakness = nil
        who.statsDirty = true
    end
end


local function dropBag(who)
    -- Every stack where it died. They lie there until someone takes them, unlike other drops(see Drops:update)
    local x, y = who.body:getWorldCenter()
    for i, stack in pairs(who.inventory.slots) do
        if stack then
            map.drops:spawn(stack.item, stack.count, x, y, true, nil, stack.data, true)
            who.inventory.slots[i] = false
        end
    end
end


function DeathRules.died(who)
    -- The host: what this death costs(see Player:die)
    if map == nil or map.remote then
        return
    end
    local rule = DeathRules.of(map.settings)
    if rule.weakens then
        -- From the moment it died, so leaving the game before it is back doesnt save it from this
        who.weakness = {ends = (map.time or 0) + RESPAWN_TIME + DEATH_WEAK_TIME}
    end
    if rule.dropsBag then
        if who == Players.localPlayer and uihandler ~= nil and uihandler.characterScreen ~= nil then
            uihandler:toggleCharacterScreen()       -- A stack held by the mouse goes back in the bag first
        end
        dropBag(who)
    end
    if rule.final then
        who.lost = true     -- It never comes back and is never saved again(see world_utils/scene)
        if currentWorld ~= nil then
            if who == Players.localPlayer then
                deleteWorld(currentWorld)
                currentWorld = nil
            else
                deletePlayer(currentWorld, who)
            end
        end
    end
end


return DeathRules
