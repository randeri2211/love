-- Wands and staves(see docs/game-design): one item each, its parts are in the stack data(data.parts, in slot order)
-- A wand is a rod, a core and a mote, a staff a large rod, two cores and a mote(it circles the cores)
-- Tools.effect turns what is in the hands into what every spell gets(read through the combat stats)
local Tools = {}
local ToolLook = require "animations.toolLook"

-- Tool kinds, one item each(its name): what a new kind needs is here, and its numbers in TOOL_KINDS(constants.lua:
-- damage, cooldown, manaRegen)
--   parts: the part kind each slot takes, in order. sockets: the rod socket each part sits in, the rod itself first
--   (see animations/toolLook). hold: how it is held and cast with, "wand" or "staff"(HELD_POSES and Player's casting
--   poses), a new kind takes one of them. twoHanded: nothing goes in the off hand with it(a mote does its staffBonus
--   on it). offHand: it can go in the off hand, giving OFF_HAND_SHARE of its parts. order: its place at the arcane
--   table, bench: its slots there(spots, centers on the canvas in slot order) and the outline drawn behind them
--   (lines through canvas points, see ui/arcanePanel)
Tools.KINDS = {
    -- A wand lies from its mote up to its core
    Wand = {order = 1, parts = {"rod", "core", "mote"}, sockets = {false, "core", "orbit"}, hold = "wand", offHand = true,
        bench = {spots = {{120, 160}, {178, 92}, {62, 228}}, outline = {{62, 228, 178, 92}}}},
    -- A staff stands with its mote on top and a core on each side of it
    Staff = {order = 2, parts = {"largeRod", "core", "core", "mote"}, sockets = {false, "core", "core2", "orbit"},
        hold = "staff", twoHanded = true,
        bench = {spots = {{120, 230}, {64, 112}, {176, 112}, {120, 50}},
            outline = {{120, 260, 120, 50}, {64, 112, 120, 50, 176, 112}}}},
}
-- The part kind each slot takes, by tool kind
Tools.LAYOUTS = {}
for kind, def in pairs(Tools.KINDS) do
    Tools.LAYOUTS[kind] = def.parts
end


local function partOf(name)
    local item = name and ITEM_REGISTRY[name]
    return item and item.part
end


local function rodOf(stack)
    -- The rod part of a tool stack, it names the tool and colors its icon
    local parts = stack.data and stack.data.parts
    return parts and partOf(parts[1])
end


for kind, def in pairs(Tools.KINDS) do
    registerItem(kind, {
        maxStack = 1,
        icon = kind:lower(),
        tool = kind,
        -- What the rest of the game reads off the item(see Tools.KINDS)
        hold = def.hold,
        twoHanded = def.twoHanded,
        offHandTool = def.offHand,
        sockets = def.sockets,
        describe = function(stack)
            local rod = rodOf(stack)
            return rod and (rod.wood .. " " .. kind) or kind
        end,
        stackTint = function(stack)
            local rod = rodOf(stack)
            return rod and rod.tint
        end,
        -- A built tool's icon is its own parts put together(see animations/toolLook)
        drawStack = function(stack, x, y, size)
            return ToolLook.drawIcon(stack, x, y, size)
        end,
    })
end


function Tools.fits(kind, index, name)
    -- True when an item can go in slot index of a tool kind
    local part = partOf(name)
    return part ~= nil and part.kind == Tools.LAYOUTS[kind][index]
end


function Tools.build(kind, parts)
    -- The tool made from parts(item names in slot order), nil when a slot is empty or holds the wrong part
    local layout = Tools.LAYOUTS[kind]
    for i = 1, #layout do
        if not parts[i] or not Tools.fits(kind, i, parts[i]) then
            return nil
        end
    end
    local names = {}
    for i = 1, #layout do
        names[i] = parts[i]
    end
    return {item = kind, count = 1, data = {parts = names}}
end


function Tools.partPool(kind, level)
    -- Names of the parts of a kind("core") enemies of that level carry(part.enemyLevels, see items/wandParts)
    local pool = {}
    for name, item in pairs(ITEM_REGISTRY) do
        local levels = item.part and item.part.kind == kind and item.part.enemyLevels
        if levels and level >= levels[1] and level <= (levels[2] or math.huge) then
            table.insert(pool, name)
        end
    end
    return pool
end


function Tools.roll(kind, level)
    -- A random tool of a kind for an enemy of that level, every slot picked from its part pool
    -- nil when a slot has nothing to pick from
    local parts = {}
    for i, partKind in ipairs(Tools.LAYOUTS[kind] or {}) do
        local pool = Tools.partPool(partKind, level)
        if #pool == 0 then
            return nil
        end
        parts[i] = pool[love.math.random(1, #pool)]
    end
    return Tools.LAYOUTS[kind] and Tools.build(kind, parts)
end


function Tools.isValid(stack)
    -- True for a tool stack whose parts all still exist and fit(checked when a save loads)
    -- Empty slots are false, not nil
    local item = stack and ITEM_REGISTRY[stack.item]
    if not item or item.tool == nil or type(stack.data) ~= "table" or type(stack.data.parts) ~= "table" then
        return false
    end
    return Tools.build(item.tool, stack.data.parts) ~= nil
end


local MULTIPLIED = {damage = true, cooldown = true, manaCost = true}

local function addParts(effect, stack, share)
    -- Adds what every part of a tool does, share is how much of it counts(an off hand wand gives part of it)
    -- The dig cap is the highest core in the hands, it doesnt get weaker in the off hand
    local staff = ITEM_REGISTRY[stack.item].twoHanded == true     -- Motes do their staffBonus
    for i, name in ipairs(stack.data.parts) do
        local part = partOf(name)
        if part.digCap ~= nil then
            effect.digCap = math.max(effect.digCap, part.digCap)
        end
        -- Spell modifiers of a part(the Slime Core's Gravity) come from the main hand only, an off hand doesnt cast
        if share >= 1 then
            for j, mod in ipairs(part.spells or {}) do
                table.insert(effect.spells, mod)
            end
        end
        -- A mote does more on a staff(staffBonus)
        for key, value in pairs(staff and part.staffBonus or part.bonus or {}) do
            if MULTIPLIED[key] then
                effect[key] = effect[key] * (1 + (value - 1) * share)
            else
                effect[key] = effect[key] + value * share
            end
        end
    end
end


local function single(tool)
    -- What one tool does on its own in the main hand: its kind(wands faster and weaker) and all of its parts
    local effect = {digCap = BARE_HANDS_DIG_CAP, damage = 1, cooldown = 1, manaCost = 1, knockback = 0, complexity = 0, manaRegen = 0,
        spells = {}}
    local kind = TOOL_KINDS[ITEM_REGISTRY[tool.item].tool]
    effect.damage = effect.damage * kind.damage
    effect.cooldown = effect.cooldown * kind.cooldown
    effect.manaRegen = kind.manaRegen or 0
    addParts(effect, tool, 1)
    return effect
end


function Tools.effect(equipment)
    -- What the hands do to every spell: {digCap, damage, cooldown, manaCost(multipliers), knockback, complexity, manaRegen(added)}
    -- Only the main hand casts, an off hand wand adds OFF_HAND_SHARE of everything it would do on its own
    -- (-20% damage on its own is -10% more on top of the main wand), empty hands cast with BARE_HANDS_DIG_CAP
    -- A wand left alone in the off hand adds its share to the bare hands
    local main = equipment and equipment.mainHand
    local effect
    if Tools.isValid(main) then
        effect = single(main)
    else
        effect = {digCap = BARE_HANDS_DIG_CAP, damage = 1, cooldown = 1, manaCost = 1, knockback = 0, complexity = 0, manaRegen = 0,
            spells = {}}
    end
    local off = equipment and equipment.offHand
    if Tools.isValid(off) then
        local extra = single(off)
        -- The dig cap is the higher core in the hands, it doesnt get weaker in the off hand
        effect.digCap = math.max(effect.digCap, extra.digCap)
        for key in pairs(MULTIPLIED) do
            effect[key] = effect[key] * (1 + (extra[key] - 1) * OFF_HAND_SHARE)
        end
        effect.knockback = effect.knockback + extra.knockback * OFF_HAND_SHARE
        effect.complexity = effect.complexity + extra.complexity * OFF_HAND_SHARE
        effect.manaRegen = effect.manaRegen + extra.manaRegen * OFF_HAND_SHARE
    end
    return effect
end


-- Describing parts and tools for tooltips and the arcane table: lists of {text, good}
-- good is true for a line that helps, false for one that costs, nil for plain information
local PART_KINDS = {rod = "Wand rod", largeRod = "Staff rod", core = "Core, for wands and staves", mote = "Mote, circles the core of a wand or staff"}
local KIND_LINES = {
    Wand = "Wand: faster, weaker spells, two can be held",
    Staff = "Staff: slower, stronger spells, takes both hands",
}


local function percentChange(value)
    -- 0.85 is -15, 1.3 is +30(rounded to the nearest, 0.85 - 1 is a hair under -0.15 in floating point)
    return math.floor((value - 1) * 100 + 0.5)
end


function Tools.bonusLines(bonus)
    -- What a part bonus changes, as changes("-10% spell cooldown")
    local lines = {}
    if bonus.damage ~= nil and bonus.damage ~= 1 then
        table.insert(lines, {text = string.format("%+d%% spell damage", percentChange(bonus.damage)), good = bonus.damage > 1})
    end
    if bonus.cooldown ~= nil and bonus.cooldown ~= 1 then
        table.insert(lines, {text = string.format("%+d%% spell cooldown", percentChange(bonus.cooldown)), good = bonus.cooldown < 1})
    end
    if bonus.manaCost ~= nil and bonus.manaCost ~= 1 then
        table.insert(lines, {text = string.format("%+d%% mana cost", percentChange(bonus.manaCost)), good = bonus.manaCost < 1})
    end
    if bonus.knockback ~= nil and bonus.knockback ~= 0 then
        table.insert(lines, {text = string.format("%+.1f knockback", bonus.knockback), good = bonus.knockback > 0})
    end
    if bonus.complexity ~= nil and bonus.complexity ~= 0 then
        table.insert(lines, {text = string.format("%+d max complexity", bonus.complexity), good = bonus.complexity > 0})
    end
    return lines
end


local function better(value, plain, higherIsBetter)
    -- good for a total: true when it is better than plain, false when worse, nil when the same
    if value == plain then
        return nil
    end
    return (value > plain) == higherIsBetter
end


function Tools.effectLines(effect)
    -- What a whole tool does to every spell(Tools.effect), as totals("Spell cooldown 72%")
    local lines = {
        {text = string.format("Dig cap  %d", effect.digCap), good = better(effect.digCap, BARE_HANDS_DIG_CAP, true)},
        {text = string.format("Spell damage  %d%%", math.floor(effect.damage * 100 + 0.5)), good = better(effect.damage, 1, true)},
        {text = string.format("Spell cooldown  %d%%", math.floor(effect.cooldown * 100 + 0.5)), good = better(effect.cooldown, 1, false)},
        {text = string.format("Mana cost  %d%%", math.floor(effect.manaCost * 100 + 0.5)), good = better(effect.manaCost, 1, false)},
    }
    if effect.knockback ~= 0 then
        table.insert(lines, {text = string.format("Knockback  %+.1f", effect.knockback), good = effect.knockback > 0})
    end
    if effect.complexity ~= 0 then
        table.insert(lines, {text = string.format("Max complexity  %+d", effect.complexity), good = effect.complexity > 0})
    end
    if (effect.manaRegen or 0) ~= 0 then
        table.insert(lines, {text = string.format("Mana regen  %+.1f/s", effect.manaRegen), good = effect.manaRegen > 0})
    end
    return lines
end


function Tools.describe(stack)
    -- Tooltip lines of a part or a tool, nil for other items
    local item = ITEM_REGISTRY[stack.item]
    if item == nil then
        return nil
    end
    if item.part ~= nil then
        local part = item.part
        local lines = {{text = PART_KINDS[part.kind]}}
        if part.digCap ~= nil then
            table.insert(lines, {text = string.format("Dig cap  %d", part.digCap), good = true})
        end
        for i, text in ipairs(part.text or {}) do
            table.insert(lines, {text = text, good = true})     -- What its spell modifiers do(the Slime Core)
        end
        for i, line in ipairs(Tools.bonusLines(part.bonus or {})) do
            table.insert(lines, line)
        end
        -- What a mote does on a staff instead
        if part.staffBonus ~= nil and next(part.staffBonus) ~= nil then
            table.insert(lines, {text = "On a staff:"})
            for i, line in ipairs(Tools.bonusLines(part.staffBonus)) do
                table.insert(lines, {text = "  " .. line.text, good = line.good})
            end
        end
        if #lines == 1 then
            table.insert(lines, {text = "No special effect"})
        end
        return lines
    end
    if item.tool ~= nil and Tools.isValid(stack) then
        local lines = {{text = KIND_LINES[item.tool]}}
        for i, line in ipairs(Tools.effectLines(Tools.effect({mainHand = stack}))) do
            table.insert(lines, line)
        end
        local names = {}
        for i, name in ipairs(stack.data.parts) do
            local partItem = ITEM_REGISTRY[name]
            table.insert(names, partItem.displayName or name)
        end
        table.insert(lines, {text = "Parts: " .. table.concat(names, ", ")})
        if item.offHandTool then
            table.insert(lines, {text = string.format("In the off hand it adds %d%% of all of this", OFF_HAND_SHARE * 100)})
        end
        return lines
    end
    return nil
end

return Tools
