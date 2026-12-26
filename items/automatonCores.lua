-- Automaton Cores by item name: what goes in the slots of a Mana Controller(see blocks/manaController), each one runs an
-- automaton(see entities/automatonCore). There is one of every metal, each is the one before it bound in metal, like chests
-- automatonCore: how many tiles each way its automaton may go, the orders it remembers, the stacks it carries
local CORES = {
    {name = "CopperAutomatonCore", displayName = "Copper Automaton Core", icon = "copperAutomatonCore", range = 10, orders = 2, carry = 6,
        recipes = {{station = "Forge", tier = 2, category = "Magic",
            inputs = {{item = "Stone", count = 10}, {item = "CopperBar", count = 4}, {item = "ArcaneDust", count = 2}}}}},
    {name = "IronAutomatonCore", displayName = "Iron Automaton Core", icon = "ironAutomatonCore", range = 24, orders = 4, carry = 12,
        recipes = {{station = "Forge", tier = 3, category = "Magic",
            inputs = {{item = "CopperAutomatonCore", count = 1}, {item = "IronBar", count = 4}, {item = "ArcaneDust", count = 2}}}}},
    {name = "ArcaniteAutomatonCore", displayName = "Arcanite Automaton Core", icon = "arcaniteAutomatonCore", range = 32, orders = 6, carry = 20,
        recipes = {{station = "Forge", tier = 5, category = "Magic",
            inputs = {{item = "IronAutomatonCore", count = 1}, {item = "ArcaniteBar", count = 4}, {item = "ArcaneDust", count = 4}}}}},
}

for i, core in ipairs(CORES) do
    registerItem(core.name, {
        displayName = core.displayName, icon = core.icon, recipes = core.recipes,
        automatonCore = {range = core.range, orders = core.orders, carry = core.carry},
        tooltipLines = function()
            return {{text = "Goes in a Mana Controller"}, {text = "Its automaton goes " .. core.range .. " tiles away,"},
                {text = "takes " .. core.orders .. " crafting orders"}, {text = "and carries " .. core.carry .. " stacks"}}
        end,
    })
end
