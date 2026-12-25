-- What farming gives(see blocks/cropBlock): the seeds of every crop and what it is picked for
-- Seeds place their crop like a block item places its block, the icon is their own
local PRODUCE = {
    Wheat = {icon = "wheat", tint = {1, 0.86, 0.45, 1}},
    Manaroot = {icon = "manaroot", tint = {0.55, 0.65, 1, 1}},
    Pepper = {icon = "pepper", tint = {0.95, 0.42, 0.3, 1}},
    FirePepper = {displayName = "Fire Pepper", icon = "pepper", tint = {1, 0.6, 0.12, 1}},
    FrostPepper = {displayName = "Frost Pepper", icon = "pepper", tint = {0.6, 0.9, 1, 1}},
    PoisonPepper = {displayName = "Poison Pepper", icon = "pepper", tint = {0.55, 0.85, 0.3, 1}},
    LightningPepper = {displayName = "Lightning Pepper", icon = "pepper", tint = {1, 0.95, 0.4, 1}},
}
for name, item in pairs(PRODUCE) do
    registerItem(name, item)
end

for name, crop in pairs(CROP_REGISTRY) do
    if ITEM_REGISTRY[crop.seeds] == nil then
        local food = ITEM_REGISTRY[crop.gives]
        registerItem(crop.seeds, {block = crop.block, icon = crop.icon or "seeds", tint = crop.icon == nil and food and food.tint or nil,
            tooltipLines = function()
                return {{text = "Plant on " .. (crop.soilText or "dirt, grass or mud")},
                    {text = string.format((crop.tree and "A tree" or "Ripe") .. " in about %d min", math.floor(crop.time / 60 + 0.5))}}
            end})
    end
end
