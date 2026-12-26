local Popups = require "world_utils.popups"
local Sound = require "world_utils.sound"

-- Potions(see docs/game-design: Alchemy): brewed in a Cauldron(see blocks/cauldron), drunk from the hotbar with the place
-- button. Strong and short, for the middle of a fight. All of them share one wait(POTION_REST), next to a meal(items/meals)
-- What goes in the cauldron says which potion it is, the runes of the spell cast at it say which version(Potions.version), as many as the caster's level lets count(Potions.slots):
-- every version is an item of its own, so they stack and save like anything else
-- who.potion = {item = the one that still works(false for none), from, ends, ready = when it can drink again, last = the
-- one it drank last}, times on the world's clock, saved with the player
-- item.potion = {kind, version, rank = runes in it, heal, mana, time, over = heals and gives mana over its time instead of at once, effect(see items/sets)}
local Potions = {}

Potions.KINDS = {}      -- By name: {name, title, inputs, tint, order}
Potions.LIST = {}       -- The same in order, for the cauldron's screen

-- The versions: the rune that makes it, and what every rune of it that counts multiplies(BREW_RUNE_POWER): its power or its time
local VERSIONS = {{name = "Strong", rune = "Damage"}, {name = "Lasting", rune = "Decelerate"}}
local ROMAN = {"I", "II", "III", "IV", "V", "VI"}


function Potions.slots(level)
    -- How many runes of a spell count on a brew, by the level of who casts it. A circle has no room for more than SPELL_SLOTS
    return math.min(SPELL_SLOTS, 1 + math.floor((level or 1) / BREW_SLOT_LEVELS))
end


function Potions.nextSlot(level)
    -- The level that gives the next one, nil after the last
    local at = Potions.slots(level) * BREW_SLOT_LEVELS
    return Potions.slots(level) < Potions.slots(MAX_LEVEL) and at or nil
end


function Potions.itemName(kind, version, rank)
    return version .. kind .. (rank > 1 and rank or "")
end


local function registerVersion(name, kind, version, rank)
    -- One item: the plain potion(rank 0), or a version with that many runes in it
    local scale = BREW_RUNE_POWER ^ rank
    local strong, lasting = version == "Strong", version == "Lasting"
    local power, time = strong and scale or 1, lasting and scale or 1
    local potion = {kind = name, version = version, rank = rank}
    local lines = {}
    if kind.effect ~= nil then
        potion.time = math.floor(kind.time * time + 0.5)
        potion.effect = kind.effect(power)
        for j, text in ipairs(potion.effect.text) do
            table.insert(lines, {text = text, good = potion.effect.bad ~= j})
        end
        table.insert(lines, {text = string.format("For %d seconds", potion.time)})
    else
        -- A lasting one gives more, slowly
        potion.over = lasting
        potion.time = lasting and POTION_OVER or nil
        for j, what in ipairs({"heal", "mana"}) do
            if kind[what] ~= nil then
                potion[what] = math.floor(kind[what] * scale * (lasting and POTION_SLOW or 1) + 0.5)
                table.insert(lines, {text = string.format("+%d %s%s", potion[what], what == "heal" and "health" or "mana",
                    lasting and " over " .. POTION_OVER .. " s" or ""), good = true})
            end
        end
    end
    if rank > 0 then
        table.insert(lines, {text = string.format("Brewed with %d %s rune%s", rank, strong and "Damage" or "Decelerate", rank > 1 and "s" or "")})
    end
    table.insert(lines, {text = "Place button: drink it"})
    registerItem(Potions.itemName(name, version, rank), {
        displayName = (rank > 0 and version .. " " or "") .. kind.title .. (rank > 1 and " " .. (ROMAN[rank] or rank) or ""),
        icon = kind.icon and kind.icon .. version or "potion" .. version, tint = kind.icon == nil and kind.tint or nil,
        marks = rank, maxStack = 20, potion = potion, tooltipLines = function() return lines end})
end


function registerPotion(name, kind)
    -- kind: title, inputs = {{item, count}...}, tint, heal or mana(given at once), or time and
    -- effect(power) -> its effect at that many times its power
    -- Every strength up to what the highest level can brew is an item
    kind.name = name
    if Potions.KINDS[name] == nil then
        table.insert(Potions.LIST, kind)
    end
    Potions.KINDS[name] = kind
    registerVersion(name, kind, "", 0)
    for i, version in ipairs(VERSIONS) do
        for rank = 1, Potions.slots(MAX_LEVEL) do
            registerVersion(name, kind, version.name, rank)
        end
    end
end


-- Brewing
function Potions.match(stacks)
    -- The kind those stacks(false for an empty slot) make, nil for none: all it needs and nothing else, in any order
    local has, kinds = {}, 0
    for i, stack in ipairs(stacks) do
        if stack then
            kinds = kinds + (has[stack.item] == nil and 1 or 0)
            has[stack.item] = (has[stack.item] or 0) + stack.count
        end
    end
    for i, kind in ipairs(Potions.LIST) do
        local fits = kinds == #kind.inputs
        for j, input in ipairs(kind.inputs) do
            fits = fits and (has[input.item] or 0) >= input.count
        end
        if fits then
            return kind
        end
    end
    return nil
end


function Potions.runesOf(spell)
    -- How many runes of each kind a spell's own circle has
    local runes = {}
    for i, slot in ipairs(spell.slots) do
        local name = spell:readSlot(slot)
        if name then
            runes[name] = (runes[name] or 0) + 1
        end
    end
    return runes
end


function Potions.version(runes, slots)
    -- What a spell with those runes makes of a brew when that many of them count: the version, how many runes are in it and
    -- how many bottles. Strong or Lasting, never both: the one with more runes. The slots they leave are for Size
    local strong, lasting = runes.Damage or 0, runes.Decelerate or 0
    local rank = math.min(slots, math.max(strong, lasting))
    local version = rank == 0 and "" or strong >= lasting and "Strong" or "Lasting"
    return version, rank, math.min(BREW_MAX_BOTTLES, BREW_BOTTLES + math.min(runes.Size or 0, slots - rank))
end


function Potions.brewed(kind, brew)
    -- The item a spell(brew, see Tending.of) makes of a kind, and how many
    local version, rank, count = Potions.version(brew.runes, brew.slots)
    return Potions.itemName(kind.name, version, rank), count
end


-- Drinking
function Potions.held(who)
    -- The potion in the selected hotbar slot: its stack and what it is, nil for anything else
    local stack = who.inventory and who.inventory.slots[who.hotbarSlot]
    local item = stack and ITEM_REGISTRY[stack.item]
    if not item or item.potion == nil then
        return nil
    end
    return stack, item.potion
end


function Potions.of(who)
    -- What it drank that still works and the seconds left, nil for nothing
    local had = who.potion
    local item = had and had.item and ITEM_REGISTRY[had.item]
    if not item or item.potion == nil or map == nil or (map.time or 0) >= had.ends then
        return nil
    end
    return item.potion, had.ends - (map.time or 0)
end


function Potions.wait(who)
    -- Seconds until it can drink again
    return who.potion ~= nil and map ~= nil and math.max(0, who.potion.ready - (map.time or 0)) or 0
end


local function give(who, potion, part)
    who.hpBar.currentHP = math.min(who.hpBar.maxHP, who.hpBar.currentHP + (potion.heal or 0) * part)
    who.manaBar.currentMana = math.min(who.manaBar.maxMana, who.manaBar.currentMana + (potion.mana or 0) * part)
end


function Potions.drink(who)
    -- Drinks the potion it holds, true when it did. The host does it for a joined player(see PlayerInput.apply)
    local stack, potion = Potions.held(who)
    if stack == nil or who:isDead() then
        return false
    end
    local x, y = who.body:getWorldCenter()
    local refused = nil
    if Potions.wait(who) > 0 then
        refused = string.format("Next potion in %d s", math.ceil(Potions.wait(who)))
    elseif potion.heal ~= nil and who.hpBar.currentHP >= who.hpBar.maxHP then
        refused = "Health is full"
    elseif potion.mana ~= nil and who.manaBar.currentMana >= who.manaBar.maxMana then
        refused = "Mana is full"
    end
    if refused ~= nil then
        Popups.add(refused, x, y - PLAYER_HEIGHT * 0.75, BLOCK_COLOR)
        return false
    end
    local now, had = map.time or 0, who.potion
    if potion.time ~= nil then
        who.potion = {item = stack.item, from = now, ends = now + potion.time}
    else
        -- Done at once, what still works goes on
        give(who, potion, 1)
        who.potion = {item = had ~= nil and had.item or false, from = had ~= nil and had.from or now, ends = had ~= nil and had.ends or now}
    end
    who.potion.ready, who.potion.last = now + POTION_REST, stack.item
    who.statsDirty = true
    stack.count = stack.count - 1
    if stack.count <= 0 then
        who.inventory.slots[who.hotbarSlot] = false
    end
    Sound.at("pickup", x, y, {pitch = 1.5})
    return true
end


function Potions.update(who, dt)
    if who.potion == nil then
        return
    end
    local potion = Potions.of(who)
    if potion == nil then
        if who.potion.item then
            who.potion.item = false
            who.statsDirty = true
        end
        if Potions.wait(who) <= 0 then
            who.potion = nil
        end
        return
    end
    if potion.over then
        give(who, potion, dt / potion.time)
    end
end


function Potions.clean(saved)
    -- who.potion from a save or the network, nil for anything that isnt one
    if type(saved) ~= "table" or not tonumber(saved.from) or not tonumber(saved.ends) or not tonumber(saved.ready) then
        return nil
    end
    return {item = type(saved.item) == "string" and saved.item or false, from = tonumber(saved.from), ends = tonumber(saved.ends),
        ready = tonumber(saved.ready), last = type(saved.last) == "string" and saved.last or false}
end


-- The potions, mostly from what enemies drop and little else needs
registerPotion("HealingPotion", {title = "Healing Potion", icon = "potionHealing", tint = {0.95, 0.25, 0.3, 1}, heal = 40,
    inputs = {{item = "RottenFlesh", count = 5}, {item = "Wheat", count = 3}}})
registerPotion("ManaPotion", {title = "Mana Potion", icon = "potionMana", tint = {0.35, 0.5, 1, 1}, mana = 60,
    inputs = {{item = "Manaroot", count = 4}, {item = "SlimeGel", count = 2}}})
registerPotion("LeapingPotion", {title = "Leaping Potion", icon = "potionLeaping", tint = {0.45, 0.9, 0.4, 1}, time = 30,
    inputs = {{item = "SlimeGel", count = 5}, {item = "Cactus", count = 3}},
    effect = function(power)
        return {jump = 1 + 0.5 * power, text = {string.format("Jumps %d%% higher", math.floor(50 * power + 0.5))}}
    end})
registerPotion("NightSightPotion", {title = "Night Sight Potion", icon = "potionNightSight", tint = {0.75, 0.5, 1, 1}, time = 60,
    inputs = {{item = "BatWing", count = 4}, {item = "Manaroot", count = 2}},
    effect = function(power)
        return {nightSight = power, text = {power > 1 and "Dark places are light, brighter and further" or "Dark places are light"}}
    end})
registerPotion("StoneSkinPotion", {title = "Stone Skin Potion", icon = "potionStoneSkin", tint = {0.68, 0.66, 0.62, 1}, time = 20,
    inputs = {{item = "Bone", count = 6}, {item = "Stone", count = 10}},
    effect = function(power)
        local defense = math.floor(8 * power + 0.5)
        return {defense = defense, pace = 0.85, bad = 2, text = {string.format("+%d defense", defense), "-15% speed"}}
    end})
registerPotion("FuryPotion", {title = "Fury Potion", icon = "potionFury", tint = {1, 0.55, 0.15, 1}, time = 20,
    inputs = {{item = "Cinder", count = 3}, {item = "Pepper", count = 4}},
    effect = function(power)
        return {power = 1 + 0.25 * power, text = {string.format("+%d%% spell damage", math.floor(25 * power + 0.5))}}
    end})

return Potions
