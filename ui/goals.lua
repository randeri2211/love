local Players = require "entities.players"
local Inventories = require "items.inventories"
local Crafting = require "items.crafting"
local Items = require "items.items"
local Settings = require "world_utils.settings"
local Sound = require "world_utils.sound"
local Theme = require "ui.theme"
local Biomes = require "world_utils.biomes"
local Flora = require "world_utils.flora"

-- The first steps(see docs/game-design: First steps): one small goal at a time under the health bars, from the first tree
-- to a spell of the player's own. A goal looks at the player and what is around them, so any order works, and what is done
-- already(or stands in a friend's base) is skipped. What is done is kept with the player's knowledge(knowledge.goals)
-- A goal is {name, title, after = names of the goals it is past, done = fn(player), step = fn(player) -> what to do now,
-- how many there are, how many it takes}. A mod adds its own with Goals.add
local Goals = {}

Goals.list = {}
Goals.shown = true          -- The player's setting(see ui/settingsRows)

local LOOK_TIME = 0.4       -- Seconds between looks at the player
local TICK_TIME = 2         -- Seconds a finished goal stays before the next one
local LAST_TIME = 15        -- And the last message
local W = 330
local PAD = 10
local sinceLook = 0
local current = nil         -- {goal, text, have, need, finished = seconds since it was done}
local owner = nil           -- The player it is about

-- Where the materials of the first steps come from
local FROM = {
    Wood = "Dig out the ground right under a tree with the Digging bullet, and it falls",
    Stone = "Dig down with a wand in your hand, stone is too hard for bare hands",
    CopperBar = "Smelt copper ore in the Forge",
    SlimeGel = "Slimes drop it, they are out by day",
}


function Goals.add(goal, before)
    -- Puts a goal at the end, or before the named one
    for i, each in ipairs(Goals.list) do
        if each.name == before then
            table.insert(Goals.list, i, goal)
            return
        end
    end
    table.insert(Goals.list, goal)
end


function Goals.toTrees(player)
    -- Blocks from the player to the nearest place where wood grows, less than 0 to the left. 0 when it grows here
    local tx = math.floor(player.body:getX() / TILE_SIZE)     -- A column of the land, not of the map(see Map:mapToTile)
    for away = 0, 2000, 5 do
        for side = 1, -1, -2 do
            if Flora.growsWood(Biomes.surface(tx + away * side, map.seed, map.settings)) then
                return away * side
            end
        end
    end
    return 0
end


local function key(name)
    return require("ui.controls").keyName(name)      -- Not at the top: the controls screen shows the settings, which show this
end


-- What the goals ask
local function carries(player, test)
    -- True with a stack in the bag that passes test(item, stack)
    for i, stack in ipairs(player.inventory.slots) do
        if stack and ITEM_REGISTRY[stack.item] ~= nil and test(ITEM_REGISTRY[stack.item], stack) then
            return true
        end
    end
    return false
end


local function named(name)
    return function(item) return item.name == name end
end


local function ofKind(kind)
    return function(item) return item.part ~= nil and item.part.kind == kind end
end


local function standsNear(player, name)
    return #Crafting.nearbyBlocks(player, function(block) return block.name == name end) > 0
end


local function digCapOf(stack)
    -- The best dig cap of the cores in a tool
    local best = 0
    for i, name in ipairs(stack and stack.data and stack.data.parts or {}) do
        local part = ITEM_REGISTRY[name] and ITEM_REGISTRY[name].part
        best = math.max(best, part and part.digCap or 0)
    end
    return best
end


local function toolWith(player, digCap)
    -- True with a tool in the hand or the bag whose core digs that well
    return digCapOf(player.equipment.mainHand) >= digCap
        or carries(player, function(item, stack) return item.tool ~= nil and digCapOf(stack) >= digCap end)
end


local function make(player, test)
    -- The next thing to do to craft an item that passes the test: what is missing, or where to make it
    local sources = Crafting.sources(player)
    local best, bestShare = nil, -1
    for i, recipe in ipairs(RECIPE_REGISTRY) do
        if test(ITEM_REGISTRY[recipe.output]) then
            -- The recipe the player is closest to, of the simplest ones
            local share = -recipe.tier * 10
            for j, input in ipairs(recipe.inputs) do
                share = share + math.min(1, Crafting.have(sources, input) / input.count) / #recipe.inputs
            end
            if best == nil or share > bestShare then
                best, bestShare = recipe, share
            end
        end
    end
    if best == nil then
        return "Look for one"
    end
    for i, input in ipairs(best.inputs) do
        local have = Crafting.have(sources, input)
        if have < input.count then
            local what = input.item or input.group
            local group = ITEM_REGISTRY[what] and ITEM_REGISTRY[what].group
            local name = input.item and Items.displayName(input.item) or input.group:lower()
            return string.format("It takes %d %s. %s", input.count, name, FROM[what] or FROM[group] or ""), have, input.count
        end
    end
    local open = "Open Crafting (" .. key(CRAFTING_KEY) .. ") and make " .. Items.displayName(best.output)
    if best.station ~= nil and not Crafting.nearbyStations(player)[best.station] then
        return "Stand near a " .. Items.displayName(best.station) .. ". " .. open
    end
    return open
end


local function build(name)
    -- The done and step of a goal that is a block to make and put down
    return function(player)
        return standsNear(player, name)
    end, function(player)
        if carries(player, named(name)) then
            return "Pick it in the hotbar with its number, then click the ground with the right mouse button"
        end
        return make(player, named(name))
    end
end


-- The goals
local function addBuild(name, title, block, after)
    local done, step = build(block)
    Goals.add({name = name, title = title, after = after, done = done, step = step})
end

Goals.add({name = "wood", title = "Gather wood",
    done = function(player) return Crafting.have(Crafting.sources(player), {group = "Wood"}) >= 10 end,
    step = function(player)
        local away = Goals.toTrees(player)
        if away ~= 0 then
            return string.format("No wood grows here. Head %s, trees start about %d blocks away", away < 0 and "left" or "right", math.max(10, math.floor(math.abs(away) / 10 + 0.5) * 10))
        end
        return "Aim at the ground right under the trunk and hold the left mouse button, until the tree falls", Crafting.have(Crafting.sources(player), {group = "Wood"}), 10
    end})
addBuild("station", "Build a Woodworking Station", "WoodworkingStation", {"wood"})
addBuild("table", "Build an Arcane Table", "ArcaneTable", {"wood", "station"})

local PARTS = {{"rod", "a rod"}, {"core", "a core"}, {"mote", "a mote"}}
Goals.add({name = "parts", title = "Make the parts of a wand", after = {"wood", "station"},
    done = function(player)
        for i, part in ipairs(PARTS) do
            if not carries(player, ofKind(part[1])) then
                return false
            end
        end
        return true
    end,
    step = function(player)
        for i, part in ipairs(PARTS) do
            if not carries(player, ofKind(part[1])) then
                local text, have, need = make(player, ofKind(part[1]))
                return "Now " .. part[2] .. ". " .. text, have, need
            end
        end
    end})
Goals.add({name = "wand", title = "Put your wand together", after = {"wood", "station", "table", "parts"},
    done = function(player) return player.equipment.mainHand ~= false and player.equipment.mainHand ~= nil end,
    step = function(player)
        if toolWith(player, 1) then
            return "Open your bag (" .. key(CHARACTER_KEY) .. ") and Shift+click the wand to hold it"
        end
        return "Open the Arcane Table (" .. key(INTERACT_KEY) .. "), put the rod, core and mote in it and take the wand"
    end})
Goals.add({name = "torches", title = "Make torches for the night",
    done = function(player) return carries(player, named("Torch")) end,
    step = function(player) return make(player, named("Torch")) end})
addBuild("forge", "Build a Forge", "Forge", {"wood", "station", "table", "parts", "wand"})

local function copperCap()
    return ITEM_REGISTRY.CopperCore.part.digCap
end
Goals.add({name = "copper", title = "Give your wand a Copper Core", after = {"wood", "station", "table", "parts", "wand", "torches", "forge"},
    done = function(player) return digCapOf(player.equipment.mainHand) >= copperCap() end,
    step = function(player)
        if toolWith(player, copperCap()) then
            return "Open your bag (" .. key(CHARACTER_KEY) .. ") and Shift+click the new wand to hold it"
        elseif carries(player, named("CopperCore")) then
            return "Open the Arcane Table (" .. key(INTERACT_KEY) .. ") and put your wand in the output. It comes apart, so you can swap the core"
        end
        local text, have, need = make(player, named("CopperCore"))
        if have == nil then
            return text
        end
        -- Bars are missing: what is in the Forge counts, else enough ore for them
        for i, forge in ipairs(Crafting.nearbyBlocks(player, function(block) return block.name == "Forge" end)) do
            if forge.output and forge.output.item == "CopperBar" then
                return "Take the bars out of the Forge (" .. key(INTERACT_KEY) .. ")", have, need
            elseif forge.input and forge.input.item == "CopperOre" then
                local burns = forge.fuel or (forge.burn or 0) > 0
                return burns and "The Forge is smelting, give it a moment" or "Put some wood in the Forge to burn", have, need
            end
        end
        local perBar = 3
        for i, process in ipairs(PROCESS_REGISTRY) do
            if process.output.item == "CopperBar" then
                perBar = process.input.count / process.output.count
            end
        end
        local ore, oreNeed = Crafting.have(Crafting.sources(player), {item = "CopperOre"}), (need - have) * perBar
        if ore < oreNeed then
            return "Dig for copper ore, about " .. ORE_START_DEPTH .. " blocks down", ore, oreNeed
        end
        return "Put the ore and some wood in the Forge (" .. key(INTERACT_KEY) .. ")", have, need
    end})

local function wrote(player)
    -- A spell with a rune the player drew and wrote with ink
    for i, entry in ipairs(player.spellbook.spells) do
        for j, drawing in ipairs(entry.spell:drawings()) do
            if drawing.ink ~= nil then
                return true
            end
        end
    end
    return false
end

function Goals.hasInk(player)
    return carries(player, function(item) return item.ink ~= nil end)
end

Goals.add({name = "spell", title = "Write a spell of your own",
    done = wrote,
    step = function(player)
        if Goals.hasInk(player) then
            return "Open the spell editor (" .. key(SPELL_EDITOR_KEY) .. ")"
        end
        return make(player, function(item) return item.ink ~= nil end)
    end})


-- Following them
local function goalsOf(player)
    return player.knowledge.goals
end


function Goals.finish(player, goal)
    -- Done for good, and everything it is past
    goalsOf(player)[goal.name] = true
    for i, name in ipairs(goal.after or {}) do
        goalsOf(player)[name] = true
    end
end


function Goals.next(player)
    -- Marks what is done now, and returns the first goal that isnt, nil after the last
    for i, goal in ipairs(Goals.list) do
        if not goalsOf(player)[goal.name] and goal.done(player) then
            Goals.finish(player, goal)
        end
    end
    for i, goal in ipairs(Goals.list) do
        if not goalsOf(player)[goal.name] then
            return goal
        end
    end
    return nil
end


function Goals.update(dt)
    local player = Players.localPlayer
    if player == nil or map == nil or not Goals.shown then
        current = nil
        return
    end
    if owner ~= player then
        owner, current, sinceLook = player, nil, LOOK_TIME
    end
    if current ~= nil and current.finished ~= nil then
        current.finished = current.finished + dt
        if current.finished < TICK_TIME then
            return
        end
        sinceLook = LOOK_TIME
        -- After the last one, where to go from here
        current = Goals.next(player) == nil and not current.over and {over = true, finished = TICK_TIME - LAST_TIME,
            goal = {title = "The world is yours"}, text = "Mage towers hold new runes, the grimoire (" .. key(GRIMOIRE_KEY)
            .. ") lists yours. Better cores dig deeper. " .. key(CONTROLS_KEY) .. " shows every key"} or nil
    end
    sinceLook = sinceLook + dt
    if sinceLook < LOOK_TIME or player:isDead() then
        return
    end
    sinceLook = 0
    local goal = Goals.next(player)
    if current ~= nil and current.goal ~= goal then
        -- The one shown is done, it is ticked off before the next one shows
        current.finished = 0
        Sound.ui("learn")
    elseif goal ~= nil then
        local text, have, need = goal.step(player)
        current = {goal = goal, text = text or "", have = have, need = need}
    end
end


function Goals.draw(hud)
    -- Screen space: under the bars, or beside them while the bag is open there
    if current == nil or uihandler.spellEditor ~= nil or uihandler.grimoire ~= nil then
        return      -- Those cover it, and the editor has its own steps
    end
    local x, y = 20, hud.bottom + 10
    if hud.inventoryOpen then
        x, y = 380, 20
    end
    local font = love.graphics.getFont()
    local line = font:getHeight() + 2
    local done = current.finished ~= nil and not current.over
    local _, lines = font:getWrap(done and "Done" or current.text, W - PAD * 2)
    local counted = not done and current.need ~= nil
    local h = PAD * 2 + line * (1 + #lines) + 4 + (counted and 12 or 0)
    love.graphics.push("all")
    local panel = Theme.COLORS.overlay
    Theme.panel(x, y, W, h, panel, done and Theme.COLORS.good or Theme.COLORS.edge)
    love.graphics.setColor(done and Theme.COLORS.good or {1, 0.85, 0.45, 1})
    love.graphics.print(current.goal.title, x + PAD, y + PAD)
    if counted then
        love.graphics.printf(math.min(current.have, current.need) .. " / " .. current.need, x + PAD, y + PAD, W - PAD * 2, "right")
    end
    love.graphics.setColor(1, 1, 1, 0.9)
    for i, text in ipairs(lines) do
        love.graphics.print(text, x + PAD, y + PAD + 4 + line * i)
    end
    if counted then
        local barY = y + h - PAD - 4
        love.graphics.setColor(Theme.COLORS.barBack)
        love.graphics.rectangle("fill", x + PAD, barY, W - PAD * 2, 5)
        love.graphics.setColor(1, 0.85, 0.45, 1)
        love.graphics.rectangle("fill", x + PAD, barY, (W - PAD * 2) * math.min(1, current.have / current.need), 5)
    end
    love.graphics.pop()
end


-- The walkthrough of the first spell(see SpellEditor:lesson)
function Goals.teachesSpell(player)
    return Goals.shown and not goalsOf(player).spell and not goalsOf(player).lesson and Goals.hasInk(player)
end


function Goals.skipLesson(player)
    goalsOf(player).lesson = true
end


function Goals.setShown(on)
    Goals.shown = on
    Settings.save({goals = on})
end


function Goals.loadSettings()
    if AUTOMATON_TEST or BOSS_FIGHT then
        Goals.shown = false     -- Not in the way of a test
        return
    end
    local saved = Settings.load()
    if type(saved.goals) == "boolean" then
        Goals.shown = saved.goals
    end
end


return Goals
