local Popups = require "world_utils.popups"
local Sound = require "world_utils.sound"

-- Meals(see docs/game-design: Farming): cooked from crops at a Cooking Pot, eaten from the hotbar with the place button
-- One heals a little over MEAL_HEAL_TIME seconds and gives an effect(the same kind trinkets have, see items/sets) for a
-- while. One at a time: a new one takes the place of the last, and only after MEAL_FULL seconds, so nobody eats
-- their way through a fight. Nobody ever has to eat
-- who.meal = {item, from, ends = times on the world's clock}, saved with the player
-- item.meal = {time = seconds, heal, effect}
local Meals = {}


function Meals.held(who)
    -- The meal in the selected hotbar slot: its stack and what it is, nil for anything else
    local stack = who.inventory and who.inventory.slots[who.hotbarSlot]
    local item = stack and ITEM_REGISTRY[stack.item]
    if not item or item.meal == nil then
        return nil
    end
    return stack, item.meal
end


function Meals.of(who)
    -- What it ate that still works, nil for nothing
    local meal = who.meal
    local item = meal and ITEM_REGISTRY[meal.item]
    if not item or item.meal == nil or map == nil or (map.time or 0) >= meal.ends then
        return nil
    end
    return item.meal, meal.ends - (map.time or 0)
end


function Meals.eat(who)
    -- Eats the meal it holds, true when it did. The host does it for a joined player(see PlayerInput.apply)
    local stack, meal = Meals.held(who)
    if stack == nil or who:isDead() then
        return false
    end
    local now = map.time or 0
    local x, y = who.body:getWorldCenter()
    if who.meal ~= nil and Meals.of(who) ~= nil and now - who.meal.from < MEAL_FULL then
        Popups.add("Still full", x, y - PLAYER_HEIGHT * 0.75, BLOCK_COLOR)
        return false
    end
    who.meal = {item = stack.item, from = now, ends = now + meal.time}
    who.statsDirty = true
    stack.count = stack.count - 1
    if stack.count <= 0 then
        who.inventory.slots[who.hotbarSlot] = false
    end
    Sound.at("pickup", x, y, {pitch = 0.7})
    return true
end


function Meals.update(who, dt)
    -- The healing, and the end of it
    if who.meal == nil then
        return
    end
    local meal = Meals.of(who)
    if meal == nil then
        who.meal = nil
        who.statsDirty = true
        return
    end
    if (map.time or 0) - who.meal.from < MEAL_HEAL_TIME and (meal.heal or 0) > 0 then
        who.hpBar.currentHP = math.min(who.hpBar.maxHP, who.hpBar.currentHP + meal.heal / MEAL_HEAL_TIME * dt)
    end
end


function Meals.clean(saved)
    -- who.meal from a save or the network, nil for anything that isnt one
    if type(saved) ~= "table" or type(saved.item) ~= "string" or not tonumber(saved.from) or not tonumber(saved.ends) then
        return nil
    end
    return {item = saved.item, from = tonumber(saved.from), ends = tonumber(saved.ends)}
end


local function registerMeal(name, item)
    local meal = item.meal
    item.maxStack = 20
    item.tooltipLines = function()
        local lines = {}
        for i, text in ipairs(meal.effect.text) do
            table.insert(lines, {text = text, good = true})
        end
        table.insert(lines, {text = string.format("For %d min, heals %d", meal.time / 60, meal.heal)})
        table.insert(lines, {text = "Place button: eat it"})
        return lines
    end
    registerItem(name, item)
end


local function cooked(inputs)
    return {{station = "CookingPot", tier = 1, category = "Meals", inputs = inputs}}
end

registerMeal("Bread", {icon = "bread", tint = {0.95, 0.72, 0.42, 1}, recipes = cooked({{item = "Wheat", count = 3}}),
    meal = {time = 300, heal = 30, effect = {defense = 3, hp = 20, text = {"+3 defense", "+20 health"}}}})
registerMeal("ManaStew", {displayName = "Mana Stew", icon = "bowl", tint = {0.55, 0.65, 1, 1},
    recipes = cooked({{item = "Manaroot", count = 2}, {item = "Wheat", count = 1}}),
    meal = {time = 300, heal = 20, effect = {manaRegen = 2, text = {"+2 mana a second"}}}})
registerMeal("SpicyStew", {displayName = "Spicy Stew", icon = "bowl", tint = {0.95, 0.42, 0.3, 1},
    recipes = cooked({{item = "Pepper", count = 2}, {item = "Wheat", count = 1}}),
    meal = {time = 300, heal = 20, effect = {castSpeed = 0.15, text = {"+15% cast speed"}}}})
-- One for each element, from the pepper it changed
for element, tint in pairs({Fire = {1, 0.6, 0.12, 1}, Frost = {0.6, 0.9, 1, 1}, Poison = {0.55, 0.85, 0.3, 1},
    Lightning = {1, 0.95, 0.4, 1}}) do
    registerMeal(element .. "Curry", {displayName = element .. " Curry", icon = "bowl",
        tint = tint,
        recipes = cooked({{item = element .. "Pepper", count = 2}, {item = "Wheat", count = 1}}),
        meal = {time = 300, heal = 20, effect = {resist = {[element] = 30}, castSpeed = 0.05,
            text = {"+30 " .. element:lower() .. " resistance", "+5% cast speed"}}}})
end

return Meals
