local Equipment = require "components.equipment"
local Items = require "items.items"
local Tools = require "items.tools"
local Sets = require "items.sets"
local GearEvents = require "magic.gearEvents"

-- Functions for equipment components(see components/equipment), the equipment itself is only data
local Equipments = {}


function Equipments.fits(slotName, stack, equipment)
    -- True when a stack can go in a slot, or false and why not
    -- Armor only goes in its own slot, the main hand takes a wand or a staff, the off hand a wand next to a wand or
    -- an off hand item(a focus, tome or shield, see items/offHands). A staff takes both hands, so it needs the off hand empty
    if not stack then
        return false
    end
    local item = ITEM_REGISTRY[stack.item]
    if item == nil then
        return false
    end
    if slotName == "offHand" and item.offHand ~= nil then
        local main = equipment and equipment.mainHand
        if main and ITEM_REGISTRY[main.item].twoHanded then
            return false, "The staff takes both hands"
        end
        return true
    end
    if slotName == "mainHand" or slotName == "offHand" then
        if item.tool == nil or not Tools.isValid(stack) then
            return false, slotName == "offHand" and "Only a wand, focus, tome or shield goes in the off hand"
                or "Only wands and staves go in the hands"
        end
        local other = equipment and equipment[slotName == "mainHand" and "offHand" or "mainHand"]
        if slotName == "mainHand" and item.twoHanded and other then
            return false, "A staff takes both hands, empty the off hand first"
        end
        if slotName == "offHand" then
            if not item.offHandTool then
                return false, "Only a wand, focus, tome or shield goes in the off hand"
            end
            if other and ITEM_REGISTRY[other.item].twoHanded then
                return false, "The staff takes both hands"
            end
        end
        return true
    end
    -- Trinkets in the trinket slots, two different ones
    if slotName == "trinket1" or slotName == "trinket2" then
        if not item.trinket then
            return false, "Only trinkets go there"
        end
        local other = equipment and equipment[slotName == "trinket1" and "trinket2" or "trinket1"]
        if other and other.item == stack.item then
            return false, "You already wear that trinket"
        end
        return true
    end
    return item.armor ~= nil and item.armor.slot == slotName
end


function Equipments.effects(equipment)
    -- Every effect worn: the trinkets, the off hand item(a focus, tome or shield) and the set bonuses turned on
    -- (see items/sets for the format)
    local list = {}
    local off = equipment.offHand and ITEM_REGISTRY[equipment.offHand.item]
    if off and off.offHand ~= nil and off.effect ~= nil then
        table.insert(list, off.effect)
    end
    for i, slot in ipairs(ACCESSORY_SLOTS) do
        local stack = equipment[slot.name]
        local item = stack and ITEM_REGISTRY[stack.item]
        if item and item.effect ~= nil then      -- An empty slot is false, not nil
            table.insert(list, item.effect)
        end
    end
    for i, bonus in ipairs(Sets.active(equipment)) do
        table.insert(list, bonus.effect)
    end
    return list
end


function Equipments.has(equipment, key, effects)
    -- True when anything worn has an effect with this flag on(echoSight, see Enemies:drawEcho)
    -- effects is Equipments.effects(equipment) when the caller has it already(see combatStats)
    if equipment == nil then
        return false
    end
    for i, effect in ipairs(effects or Equipments.effects(equipment)) do
        if effect[key] then
            return true
        end
    end
    return false
end


function Equipments.defense(equipment, effects)
    local total = 0
    for i, slot in ipairs(ARMOR_SLOTS) do
        local stack = equipment[slot.name]
        if stack then
            total = total + ITEM_REGISTRY[stack.item].armor.defense
        end
    end
    for i, effect in ipairs(effects or Equipments.effects(equipment)) do
        total = total + (effect.defense or 0)
    end
    return total
end


local EFFECT_NUMBERS = {"castSpeed", "critChance", "critDamage", "hp", "hpRegen", "block"}    -- Plain numbers an effect can add(see Equipments.stats)


function Equipments.stats(equipment, effects)
    -- Stats every worn piece adds up to, by stat name, and what the effects add(castSpeed, crits, hp, hpRegen, block)
    local total = {}
    for i, slot in ipairs(ARMOR_SLOTS) do
        local stack = equipment[slot.name]
        if stack then
            for stat, amount in pairs(ITEM_REGISTRY[stack.item].armor.stats or {}) do
                total[stat] = (total[stat] or 0) + amount
            end
        end
    end
    for i, effect in ipairs(effects or Equipments.effects(equipment)) do
        for stat, amount in pairs(effect.stats or {}) do
            total[stat] = (total[stat] or 0) + amount
        end
        -- And the plain numbers an effect adds(hp, hpRegen and block from shields, see items/offHands)
        for j, key in ipairs(EFFECT_NUMBERS) do
            if effect[key] ~= nil then
                total[key] = (total[key] or 0) + effect[key]
            end
        end
    end
    return total
end


function Equipments.casting(equipment, effects)
    -- What the effects do to casting: mana cost and cooldown multipliers, complexity and mana regen added,
    -- and every spell modifier(see Spell:shoot)
    -- and what the gear does when something happens(events, see magic/gearEvents)
    local casting = {manaCost = 1, cooldown = 1, complexity = 0, manaRegen = 0, castSlots = 0, spells = {},
        events = GearEvents.empty()}
    for i, effect in ipairs(effects or Equipments.effects(equipment)) do
        GearEvents.collect(casting.events, effect)
        casting.manaCost = casting.manaCost * (effect.manaCost or 1)
        casting.cooldown = casting.cooldown * (effect.cooldown or 1)
        casting.complexity = casting.complexity + (effect.complexity or 0)
        casting.manaRegen = casting.manaRegen + (effect.manaRegen or 0)
        casting.castSlots = casting.castSlots + (effect.castSlots or 0)     -- More casts at once(see magic/playerCasting)
        for j, mod in ipairs(effect.spells or {}) do
            table.insert(casting.spells, mod)
        end
    end
    return casting
end


-- How the perks of several effects add up(see items/sets for what each does): "add" and "multiply" count them all,
-- "min" is the best of the ones where less is better, "first" is a flag or a table only one item gives at a time
local PERKS = {airJumps = "add", reach = "add", pushTaken = "multiply", magnet = "multiply", xpGain = "multiply",
    stillRegen = "multiply", statusTime = "multiply", glide = "min", bloodCast = "min", freeCast = "min",
    sureFooted = "first", light = "first", oreSight = "first", lastStand = "first"}

function Equipments.perks(equipment, effects)
    -- Every perk the worn effects give, by name, nothing for the ones nobody gives(see Player:perk)
    local total = {}
    for i, effect in ipairs(effects or Equipments.effects(equipment)) do
        for name, how in pairs(PERKS) do
            local value, had = effect[name], total[name]
            if value ~= nil then
                if had == nil then
                    total[name] = value
                elseif how == "add" then
                    total[name] = had + value
                elseif how == "multiply" then
                    total[name] = had * value
                elseif how == "min" then
                    total[name] = math.min(had, value)
                end
            end
        end
    end
    return total
end


function Equipments.manaShield(equipment, effects)
    -- The mana shield worn({max, rate, cost}, a tome's, see Player:updateShield), nil without one
    if equipment == nil then
        return nil
    end
    for i, effect in ipairs(effects or Equipments.effects(equipment)) do
        if effect.manaShield ~= nil then
            return effect.manaShield
        end
    end
    return nil
end


function Equipments.damageReduction(defense)
    -- Part of the damage defense blocks: more defense always helps, but it never blocks everything
    -- Resistances use the same curve, below 0 it is a weakness and the damage grows the same way
    if defense < 0 then
        return -(-defense / (-defense + DEFENSE_SCALE))
    end
    return defense / (defense + DEFENSE_SCALE)
end


function Equipments.resistances(equipment, effects)
    -- Element resistances every worn piece adds up to, by element name(armor.resist)
    local total = {}
    for i, slot in ipairs(ARMOR_SLOTS) do
        local stack = equipment[slot.name]
        if stack then
            for element, amount in pairs(ITEM_REGISTRY[stack.item].armor.resist or {}) do
                total[element] = (total[element] or 0) + amount
            end
        end
    end
    for i, effect in ipairs(effects or Equipments.effects(equipment)) do
        for element, amount in pairs(effect.resist or {}) do
            total[element] = (total[element] or 0) + amount
        end
    end
    return total
end


function Equipments.toData(equipment)
    local data = {}
    for i, slot in ipairs(ARMOR_SLOTS) do
        local stack = equipment[slot.name]
        data[slot.name] = stack and {item = stack.item, count = 1} or false
    end
    -- Tools keep their parts
    for i, slot in ipairs(HAND_SLOTS) do
        local stack = equipment[slot.name]
        data[slot.name] = stack and Items.copy(stack, 1) or false
    end
    for i, slot in ipairs(ACCESSORY_SLOTS) do
        local stack = equipment[slot.name]
        data[slot.name] = stack and {item = stack.item, count = 1} or false
    end
    return data
end


function Equipments.slotFor(stack, equipment)
    -- The slot a shift+click puts a stack in(see CharacterScreen:shiftClick): the first empty slot it fits, else the
    -- first it fits(what is worn there is swapped out), in the order of the character screen: armor, hands, trinkets.
    -- nil when it is no gear
    local swap = nil
    for i, list in ipairs({ARMOR_SLOTS, HAND_SLOTS, ACCESSORY_SLOTS}) do
        for j, slot in ipairs(list) do
            local worn = equipment[slot.name]
            -- Checked with that slot empty, so a trinket can take the place of itself and a wand of a staff
            equipment[slot.name] = false
            local fits = Equipments.fits(slot.name, stack, equipment)
            equipment[slot.name] = worn
            if fits then
                if not worn then
                    return slot.name
                end
                swap = swap or slot.name
            end
        end
    end
    return swap
end


function Equipments.fromData(data)
    -- Pieces that dont exist anymore are left out
    -- Returns the equipment and the stacks that lost their slot(pieces that dont fit it anymore, a focus from the old
    -- focus slot), for the inventory
    local equipment = Equipment()
    local leftover = {}
    local function wear(slotName)
        -- The saved piece goes in its slot when it fits, back to the bag when it exists but doesnt fit there anymore
        -- (a focus next to a staff, a second of the same trinket), and is left out when it doesnt exist anymore
        local stack = Items.renameOld(type(data) == "table" and data[slotName])
        if type(stack) ~= "table" or ITEM_REGISTRY[stack.item] == nil then
            return
        end
        if ITEM_REGISTRY[stack.item].tool ~= nil and not Tools.isValid(stack) then
            return      -- A tool whose parts dont exist anymore
        end
        if Equipments.fits(slotName, stack, equipment) then
            equipment[slotName] = Items.copy(stack, 1)
        else
            table.insert(leftover, Items.copy(stack, 1))
        end
    end
    for i, slot in ipairs(ARMOR_SLOTS) do
        wear(slot.name)
    end
    -- The main hand first, the off hand checks it(a wand cant sit next to a staff)
    for i, slot in ipairs(HAND_SLOTS) do
        wear(slot.name)
    end
    for i, slot in ipairs(ACCESSORY_SLOTS) do
        wear(slot.name)
    end
    -- The focus slot is gone: a focus worn there goes to an empty off hand, or back to the bag
    local focus = Items.renameOld(type(data) == "table" and data.focus)
    if type(focus) == "table" and ITEM_REGISTRY[focus.item] ~= nil then
        if not equipment.offHand and Equipments.fits("offHand", focus, equipment) then
            equipment.offHand = {item = focus.item, count = 1}
        else
            table.insert(leftover, {item = focus.item, count = 1})
        end
    end
    return equipment, leftover
end

return Equipments
