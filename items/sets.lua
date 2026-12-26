-- Item sets: armor pieces name their set(armor.set), wearing enough pieces of one set turns on its bonuses(tiers)
-- A bonus is an effect, the same kind of table trinkets and focuses carry(see Effects in items/equipments):
--   stats = {intelligence = 2}, defense, resist = {Fire = 10}, castSpeed, critChance, critDamage,
--   manaCost and cooldown(multipliers), complexity and manaRegen(added),
--   spells = {{form, param, mult, add, when, above}} changes the spells cast(see Spell:shoot),
--   on = {hit = {...}, kill = {...}, hurt = {...}} what it does when something happens(see magic/gearEvents),
--   perks, what changes how the wearer moves, sees and lives instead of its numbers(see Equipments.perks for how two add up):
--     airJumps = jumps in the air(added), glide = the fastest it falls with jump held(tiles a second),
--     sureFooted = true(bog doesnt slow it), pushTaken = how much of every push it takes(multiplier),
--     light = {r, g, b} it gives off, reach = tiles further it builds(added), magnet = how much further drops fly to it
--     (multiplier), oreSight = true(see world_utils/oreSight), xpGain = multiplier,
--     stillRegen = mana regen multiplier after standing still STILL_TIME, statusTime = how long burns, poison and frost
--     stay on it(multiplier), bloodCast = HP a missing point of mana costs, freeCast = every how many casts one is free,
--     jump = how much higher it jumps, pace = how fast it walks, power = its spells' damage(multipliers, potions have
--     them), nightSight = how strong its player's light in the dark is(1 for a plain potion, see world_utils/lighting),
--     lastStand = {heal = part of max HP, cooldown = seconds} a killing hit leaves it at instead of dying
--   text = {"..."} what the tooltip says about it
local Sets = {}

-- The sets themselves are registered with their pieces(see registerArmorSet in registry and items/armor)


function Sets.worn(equipment)
    -- How many pieces of every set are worn, by set name
    local counts = {}
    for i, slot in ipairs(ARMOR_SLOTS) do
        local stack = equipment[slot.name]
        local set = stack and ITEM_REGISTRY[stack.item].armor.set
        if set ~= nil then
            counts[set] = (counts[set] or 0) + 1
        end
    end
    return counts
end


function Sets.active(equipment)
    -- The set bonuses turned on: {set, pieces, effect} for every tier reached
    local list = {}
    for name, pieces in pairs(Sets.worn(equipment)) do
        local set = ARMOR_SET_REGISTRY[name]
        if set ~= nil then
            for need, effect in pairs(set.tiers) do
                if pieces >= need then
                    table.insert(list, {set = set, pieces = need, effect = effect})
                end
            end
        end
    end
    table.sort(list, function(a, b) return a.set.title < b.set.title or (a.set.title == b.set.title and a.pieces < b.pieces) end)
    return list
end

return Sets
