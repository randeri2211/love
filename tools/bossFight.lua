local Structures = require "world_utils.structures"
local Players = require "entities.players"
local Levels = require "components.stats.levels"
local Inventories = require "items.inventories"
local Equipments = require "items.equipments"
local Tools = require "items.tools"
local Knowledge = require "magic.knowledge"
local Spellbooks = require "magic.spellbooks"
local Spell = require "magic.spell"
local Generator = require "world_utils.generator"
local Weather = require "world_utils.weather"
local Biomes = require "world_utils.biomes"

-- Trying a boss without playing up to it: --boss KnightLord starts a new world at that boss's lair, with its guards dead,
-- a character of the level and gear players meet it with, and its summoning items in the bag
-- The world has no name, so it is never saved and touches no other world. Starting it again starts the fight over
local BossFight = {}

local SUMMONS = 5               -- Summoning items in the bag, for bosses that need one
local BACK = 3                  -- Tiles in front of the gate or beside the altar the player starts at

-- By boss: level and build(see Levels.setLevel), what is worn, the tools(parts in slot order) in the hands and in the
-- bag, items in the bag, runes known besides the starting ones, and spells
BossFight.SETUPS = {
    -- The first boss: its bale needs a mana network and iron, so an iron wand and copper armor, and only runes from the
    -- first towers
    Unicorn = {
        level = 5,
        build = {intelligence = 1, wisdom = 1, constitution = 1},
        worn = {head = "CopperHelmet", chest = "CopperChestplate", legs = "CopperLeggings", feet = "CopperBoots",
            offHand = "WoodenShield", trinket1 = "GelRing"},
        hand = {"Wand", {"OakRod", "IronCore", "CopperMote"}},
        tools = {{"Staff", {"LargeOakRod", "IronCore", "IronCore", "CopperMote"}}},
        items = {{"Torch", 20}, {"OakWood", 50}},
        runes = {"Speed", "Size", "Repel", "Light"},
        spells = {
            {"Heavy bullet", "Bullet", {"Damage", "Damage", "Damage", "Damage", "Damage", "Damage"}},
            {"Fast bullet", "Bullet", {"Damage", "Damage", "Damage", "Damage", "Speed", "Speed"}},
            {"Light bullet", "Bullet", {"Damage", "Damage"}},
            {"Digging bullet", "Bullet", {"Dig"}},
        },
    },
    -- Between the unicorn and the golem: iron armor, gold tools, no elements yet
    KnightLord = {
        level = 7,
        build = {intelligence = 2, wisdom = 2, constitution = 1},
        worn = {head = "IronHelmet", chest = "IronChestplate", legs = "IronLeggings", feet = "IronBoots",
            offHand = "IronShield", trinket1 = "WingBrace", trinket2 = "MagpieCharm"},
        hand = {"Wand", {"OakRod", "GoldCore", "GoldMote"}},
        tools = {{"Staff", {"LargeOakRod", "GoldCore", "GoldCore", "GoldMote"}}, {"Wand", {"UnicornHornRod", "RadiantCore", "RadiantMote"}}},
        items = {{"LancerFocus", 1}, {"Torch", 20}, {"OakWood", 50}},
        runes = {"Laser", "Speed", "Size", "Repel", "Pierce", "Area"},
        spells = {
            {"Heavy bullet", "Bullet", {"Damage", "Damage", "Damage", "Damage", "Damage", "Damage"}},
            {"Fast bullet", "Bullet", {"Damage", "Damage", "Damage", "Damage", "Speed", "Speed"}},
            {"Laser", "Laser", {"Damage", "Damage", "Damage", "Damage", "Size", "Size"}},
            {"Blast", "Area", {"Damage", "Damage", "Damage", "Damage", "Size", "Size"}},
            {"Digging bullet", "Bullet", {"Dig"}},
        },
    },
    -- The end of the early game: still iron armor(arcanite takes its core), the Knight Lord's wand, no elements yet
    MagmaGolem = {
        level = 10,
        build = {intelligence = 2, wisdom = 2, constitution = 1},
        worn = {head = "IronHelmet", chest = "IronChestplate", legs = "IronLeggings", feet = "IronBoots",
            offHand = "IronShield", trinket1 = "WingBrace", trinket2 = "MagpieCharm"},
        hand = {"Wand", {"LancewoodRod", "OathCore", "BannerMote"}},
        tools = {{"Staff", {"LargeOakRod", "GoldCore", "GoldCore", "GoldMote"}}, {"Wand", {"UnicornHornRod", "RadiantCore", "RadiantMote"}}},
        items = {{"LancerFocus", 1}, {"Torch", 20}, {"OakWood", 50}},
        runes = {"Laser", "Speed", "Size", "Repel", "Pierce", "Area", "Block"},
        spells = {
            {"Heavy bullet", "Bullet", {"Damage", "Damage", "Damage", "Damage", "Damage", "Damage"}},
            {"Fast bullet", "Bullet", {"Damage", "Damage", "Damage", "Damage", "Speed", "Speed"}},
            {"Laser", "Laser", {"Damage", "Damage", "Damage", "Damage", "Size", "Size"}},
            {"Blast", "Area", {"Damage", "Damage", "Damage", "Damage", "Size", "Size"}},
            {"Digging bullet", "Bullet", {"Dig"}},
        },
    },
    -- The first of what arcanite opens: the golem's core and rune, its trinkets, still iron armor
    -- It has no lair, its altar is built under the open sky(see stormSite)
    StormElemental = {
        level = 13,
        build = {intelligence = 2, wisdom = 2, constitution = 1},
        site = "storm",
        summon = "LightningRod",
        worn = {head = "IronHelmet", chest = "IronChestplate", legs = "IronLeggings", feet = "IronBoots",
            offHand = "IronShield", trinket1 = "WingBrace", trinket2 = "UndyingCoal"},
        hand = {"Wand", {"ObsidianRod", "MagmaticCore", "EmberMote"}},
        tools = {{"Wand", {"LancewoodRod", "OathCore", "BannerMote"}}, {"Staff", {"LargeObsidianRod", "MagmaticCore", "MagmaticCore", "EmberMote"}}},
        items = {{"LancerFocus", 1}, {"EmberFocus", 1}, {"Torch", 20}, {"OakWood", 50}},
        runes = {"Laser", "Speed", "Size", "Repel", "Pierce", "Area", "Block", "Fire"},
        spells = {
            {"Fire bullet", "Bullet", {"Damage", "Damage", "Damage", "Damage", "Speed", "Fire"}},
            {"Fast bullet", "Bullet", {"Damage", "Damage", "Damage", "Damage", "Speed", "Speed"}},
            {"Laser", "Laser", {"Damage", "Damage", "Damage", "Damage", "Speed", "Speed"}},
            {"Blast", "Area", {"Damage", "Damage", "Damage", "Damage", "Size", "Size"}},
            {"Digging bullet", "Bullet", {"Dig"}},
        },
    },
}

-- What arcanite opens can be fought in any order, so these two are met with the storm's gear, in lairs of their own. The
-- Ice Phoenix is weak to its Fire bullet
for i, boss in ipairs({"IcePhoenix", "MarshToad"}) do
    local setup = {}
    for key, value in pairs(BossFight.SETUPS.StormElemental) do
        setup[key] = value
    end
    setup.site, setup.summon = nil, nil
    BossFight.SETUPS[boss] = setup
end


local function lairOf(boss)
    for i, def in ipairs(STRUCTURE_REGISTRY) do
        if def.boss == boss then
            return def
        end
    end
    return nil
end


local function outfit(player, setup, summon)
    -- The character: level, runes, spells, gear and bag
    Levels.setLevel(player, setup.level, setup.build)
    for i, name in ipairs(setup.runes) do
        Knowledge.discover(player.knowledge, name)
        Knowledge.unlockGuide(player.knowledge, name)
    end
    local book = Spellbooks.fromData({spells = {}})
    for i = #book.spells, 1, -1 do      -- An empty book comes with the starting spells
        table.remove(book.spells, i)
    end
    book.bindings = {}
    for i, each in ipairs(setup.spells) do
        local slots = {}
        for j = 1, 6 do
            slots[j] = each[3][j] or false
        end
        local entry = Spellbooks.add(book, each[1], Spell:new(each[2], slots))
        book.bindings[tostring(i)] = entry.id
        book.selected = i == 1 and entry.id or book.selected
    end
    player.spellbook = book

    local function wear(slot, stack)
        assert(Equipments.fits(slot, stack, player.equipment), slot .. " cant hold " .. tostring(stack and stack.item))
        player.equipment[slot] = stack
    end
    wear("mainHand", Tools.build(setup.hand[1], setup.hand[2]))
    for slot, item in pairs(setup.worn) do
        wear(slot, {item = item, count = 1})
    end
    if summon ~= nil then
        Inventories.add(player.inventory, summon, SUMMONS)
    end
    for i, tool in ipairs(setup.tools) do
        local stack = Tools.build(tool[1], tool[2])
        assert(stack, "a tool in the bag has a wrong part")
        Inventories.addStack(player.inventory, stack)
    end
    for i, item in ipairs(setup.items) do
        assert(ITEM_REGISTRY[item[1]], "no item " .. item[1])
        Inventories.add(player.inventory, item[1], item[2])
    end
    player.statsDirty = true
    player:update(0)        -- Its stats, then full health and mana to go with them
    player.hpBar.currentHP, player.manaBar.currentMana = player.hpBar.maxHP, player.manaBar.maxMana
end


local FLAT = 12                 -- Tiles of even ground to each side of a storm altar

local function flatSpot()
    -- The column nearest to the start with even, open ground around it, and its row. nil when there is none near
    for away = 0, 240 do
        for i, tx in ipairs({away, -away}) do
            local row = Generator.surfaceRow(tx, map.seed, map.settings)
            local flat = Biomes.surface(tx, map.seed, map.settings).drizzle == nil     -- No marsh, its bog slows
            for dx = -FLAT, FLAT do
                flat = flat and math.abs(Generator.surfaceRow(tx + dx, map.seed, map.settings) - row) <= 1
            end
            -- Whole ground around it(no cave mouth) and no tree over it
            for dx = -5, 5 do
                for up = 2, 10 do
                    flat = flat and map:get(tx + dx + map.center.x + 1, map.center.y + 1 - row + up) == nil
                end
                flat = flat and Weather.groundUnder(tx + dx, row) == Generator.surfaceRow(tx + dx, map.seed, map.settings)
            end
            if flat then
                return tx, row
            end
        end
    end
    return nil
end


local function stormSite()
    -- The altar of the Storm Elemental in a thunderstorm, waiting for its rod(see blocks/stormAltar)
    -- Returns where the player starts, nil when this world has no place for it
    local tx, row = flatSpot()
    if tx == nil then
        return nil
    end
    local mx, my = tx + map.center.x + 1, map.center.y + 1 - row
    for i = -2, 2 do        -- The lower stones are in the ground, even it out beside them
        map:set(mx + i, my + 1, nil)
        map:set(mx + i, my, map:newBlock("Dirt", mx + i, my))
    end
    for i, cell in ipairs(BLOCK_REGISTRY.LightningRod.STONES) do
        map:set(mx + cell[1], my + 1 + cell[2], map:newBlock("ArcaniteStone", mx + cell[1], my + 1 + cell[2]))
    end
    map.forcedWeather = "storm"
    return (tx - BACK + 0.5) * TILE_SIZE, Generator.surfaceRow(tx - BACK, map.seed, map.settings) * TILE_SIZE
end


local function begin(setup, summon, x, floor)
    -- The player at a spot, in their gear
    local player = Players.localPlayer
    local y = floor - player.height / 2 - 1
    player.body:setPosition(x, y)
    player.spawnX, player.spawnY = x, y     -- Back here after dying
    outfit(player, setup, summon)
    manageHitbox()
    game_state = IN_WORLD_STATE
    return true
end


function BossFight.flatWorld()
    -- A new world with the player on even, open ground and nothing else(see tools/leapTune)
    for try = 1, 40 do
        initVars()
        local tx, row = flatSpot()
        if tx ~= nil then
            currentWorld = nil      -- Never saved
            local player = Players.localPlayer
            player.body:setPosition((tx + 0.5) * TILE_SIZE, row * TILE_SIZE - player.height / 2 - 1)
            manageHitbox()
            game_state = IN_WORLD_STATE
            return true
        end
    end
    return false, "No world with even ground"
end


function BossFight.start(boss)
    -- False and why when there is no such fight
    local setup, def = BossFight.SETUPS[boss], lairOf(boss)
    if setup ~= nil and setup.site == "storm" then
        for try = 1, 40 do
            initVars()
            local x, floor = stormSite()
            if x ~= nil then
                currentWorld = nil      -- Never saved
                return begin(setup, setup.summon, x, floor)
            end
        end
        return false, "No world with a flat place for the altar"
    end
    if setup == nil or def == nil then
        local names = {}
        for name in pairs(BossFight.SETUPS) do
            table.insert(names, name)
        end
        table.sort(names)
        return false, "No fight set up for " .. tostring(boss) .. ", there is: " .. table.concat(names, ", ")
    end
    local found = nil
    for try = 1, 40 do      -- Not every world has every lair near its start
        initVars()
        found = Structures.nearest(def.name, 0)
        if found ~= nil then
            break
        end
    end
    if found == nil then
        return false, "No world with a " .. (def.title or def.name)
    end
    currentWorld = nil      -- Never saved

    -- The whole lair is made now with its guards dead, so their gates are open
    local state = Structures.state(found.id, found)
    state.killed = state.guards
    for ty = found.ty, found.ty + found.h - 1 do
        for tx = found.tx, found.tx + found.w - 1 do
            map:get(tx + map.center.x + 1, map.center.y + 1 - ty)
        end
    end
    local others = {}
    for i, guard in ipairs(map.pendingGuards) do
        if guard.id ~= found.id then
            table.insert(others, guard)
        end
    end
    map.pendingGuards = others

    -- In front of the gate, or beside the altar
    local gate, altar = nil, nil
    for char, entry in pairs(def.legend) do
        if type(entry) == "table" and (entry.gate or entry.altar) then
            for i, cell in ipairs(Structures.cellsOf(found, char)) do
                if entry.altar then
                    altar = cell
                elseif gate == nil or cell.ty > gate.ty then
                    gate = cell     -- The lowest tile of the gate, on the floor
                end
            end
        end
    end
    local at = altar or gate
    return begin(setup, def.summon, (at.tx - BACK + 0.5) * TILE_SIZE, (at.ty + 1) * TILE_SIZE)
end

return BossFight
