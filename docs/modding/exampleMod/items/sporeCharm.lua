-- A mod's item(see docs/modding.md): a trinket made from Moss Stone, with its own icon(art/icons/sporeCharm.png)
-- and its recipe on itself, so the Woodworking Station lists it with the game's
registerItem("SporeCharm", {
    displayName = "Spore Charm",
    maxStack = 1,
    icon = "sporeCharm",
    trinket = true,
    effect = {on = {kill = {{heal = 2}}}, text = {"Heal 2 HP on every kill"}},
    recipes = {{station = "WoodworkingStation", tier = 1, category = "Trinkets",
        inputs = {{item = "MossStone", count = 6}, {item = "PlantFiber", count = 2}}}},
})
