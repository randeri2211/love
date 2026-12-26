local Players = require "entities.players"
local Inventories = require "items.inventories"
local Levels = require "components.stats.levels"
local Spellbooks = require "magic.spellbooks"
local Spell = require "magic.spell"
local Tools = require "items.tools"
local Orders = require "items.orders"
local WorldClock = require "world_utils.worldClock"

-- Trying the bound automaton(see entities/automaton) without playing up to it: --automaton starts a new world with a small base,
-- a Mana Controller whose automaton guards it and makes things from the chest upstairs, blocks and gear in the bag, and night so enemies come
-- The world has no name, so it is never saved
local AutomatonTest = {}
local NIGHT = 0.86          -- The time of day it starts at(see WorldClock.phase)

-- # stone bricks, - platform, L lift, B Mana Controller(two tiles each way), t torch, C and O chests, W and F stations, K a cauldron, d dirt with w, m and p crops on it, everything else is cleared. The last row is the ground
AutomatonTest.BASE = {
    "##############################",
    "#............................#",
    "#............................#",
    "#....t.........t........t....#",
    "#######---######..######.#####",
    "#........#...................#",
    "#..t.....#...t...........t...#",
    "#C............O.....K.W......#",
    "####..##########---#####.#####",
    "#............................#",
    "#.....t............t........t#",
    "#............................#",
    "....###.........##............",
    "...#####wwwB.mmm###pppF.......",
    "########ddd##ddd###ddd##L#####",
}
local LEGEND = {["#"] = "StoneBricks", ["-"] = "Platform", L = "Lift", B = "ManaController", t = "Torch",
    C = "WoodenChest", O = "WoodenChest", W = "WoodworkingStation", F = "Forge", K = "Cauldron",
    d = "Dirt", w = "WheatCrop", m = "ManarootCrop", p = "PepperCrop"}
local ITEMS = {{"Platform", 50}, {"Lift", 10}, {"StoneBricks", 100}, {"CopperAutomatonCore", 1}, {"IronAutomatonCore", 1}, {"ArcaniteAutomatonCore", 1}, {"Torch", 20},
    {"IronHelmet", 1}, {"IronChestplate", 1}, {"IronLeggings", 1}, {"IronBoots", 1}, {"ManaBattery", 2}, {"ManaConduit", 10},
    {"WheatSeeds", 10}, {"ManarootSeeds", 10}, {"PepperSeeds", 10}, {"Acorn", 5}, {"PineCone", 5}, {"WillowCutting", 5}, {"CookingPot", 1}, {"Cauldron", 1}, {"RottenFlesh", 15}, {"Wheat", 9}, {"SlimeGel", 15}, {"Cactus", 6}, {"Manaroot", 8}, {"Bread", 2}, {"ManaStew", 2}, {"SpicyStew", 2}}
local STORED = {{"IronOre", 40}, {"CopperOre", 40}, {"OakWood", 150}, {"Stone", 100}, {"ArcaneDust", 20}}   -- In the first chest
local BREWS = {{"RottenFlesh", 30}, {"Wheat", 20}}       -- And what the potions it is told to brew take
local LEVEL = 10            -- The player's, and half of it the automaton's
local POINTS = {{-6, -2}, {12, 0}, {8, -6}}     -- What its automaton walks between when it has nothing to do, tiles from its spot
local ORDERS = {{"IronBar", 20}, {"WoodenChest", 3}, {"HealingPotion", 6}}      -- What its automaton is told to make, and how many to keep
local COMERS = {{-14, 3}, {-18, 3}, {44, 3}}        -- Zombies that are on their way at the start: tile from the left wall, level
local STORED_MANA = 3000    -- In the battery
local CORE = "IronAutomatonCore"
local SECOND = 26           -- The second core's spot: tile from the left wall, on the ground floor, next to the battery
local SAPLING = {-3, "OakSapling"}    -- Outside: tile from the left wall, about to be a tree
-- The player's spells. An automaton knows one: the first core's guards with the first, the second core's farms with the second
local BOOK = {
    {"Damage laser", {"Laser", {"Damage", "Damage"}}},
    {"Tend the field", {"Area", {"Harvest", "Grow"}}},
    {"Harvest bullet", {"Bullet", {"Harvest"}}},
    {"Grow laser", {"Laser", {"Grow"}}},
    {"Damage bullet", {"Bullet", {"Damage", "Damage"}}},
    {"Fire bullet", {"Bullet", {"Fire", "Damage"}}},
    {"Damage blast", {"Area", {"Damage", "Size"}}},
}


function AutomatonTest.build(rows, left, top, owner)
    -- Makes a drawn base in the world, its top left tile at left, top. Returns its Mana Controllers
    local controllers = {}
    for i, row in ipairs(rows) do
        for j = 1, #row do
            local char = row:sub(j, j)
            if char ~= " " then
                local mx, my = left + j - 1 + map.center.x + 1, map.center.y + 1 - (top + i - 1)
                local block = LEGEND[char] ~= nil and map:newBlock(LEGEND[char], mx, my) or nil
                map:set(mx, my, block)
                if block ~= nil and block.chest then
                    block:rename(char == "C" and "Materials" or "Goods")
                end
                if block ~= nil and block.isCrop then
                    block.grown = block.crop.time * (0.55 + 0.15 * (j % 4))     -- Some ripe, some nearly
                end
                if char == "C" then
                    for k, item in ipairs(STORED) do
                        Inventories.add(block.inventory, item[1], item[2])
                    end
                end
                if char == "B" then
                    block.networkOwner = owner
                    table.insert(controllers, block)
                end
            end
        end
    end
    for i, controller in ipairs(controllers) do     -- Over the cleared tiles around it
        controller:placeParts()
    end
    return controllers
end


function AutomatonTest.start(calm)
    -- calm leaves the automaton without a job and the enemies out(for the tests). Returns the cores in its controller
    initVars()
    currentWorld = nil
    local player = Players.localPlayer
    local rows = AutomatonTest.BASE
    local left = 6
    local top = math.floor(map:surfaceY(left + 15) / TILE_SIZE) - (#rows - 1)
    for x = left - 3, left + #rows[1] + 2 do        -- Open sky over it, whole ground under it
        for y = top - 6, top + #rows + 2 do
            local mx, my = x + map.center.x + 1, map.center.y + 1 - y
            map:set(mx, my, y >= top + #rows - 1 and map:newBlock("Dirt", mx, my) or nil)
        end
    end
    player.name = player.name or "Player"
    local controller = AutomatonTest.build(rows, left, top, player.name)[1]
    local cores = {controller:putIn(1, CORE)}
    local mx, my = left + SAPLING[1] + map.center.x + 1, map.center.y + 1 - (top + #rows - 2)
    local sapling = map:newBlock(SAPLING[2], mx, my)
    map:set(mx, my, sapling)
    sapling.grown = sapling.crop.time - 60
    player.body:setPosition((left + 13.5) * TILE_SIZE, (top + #rows - 1) * TILE_SIZE - player.height / 2 - 1)
    player.spawnX, player.spawnY = player.body:getPosition()
    for i, item in ipairs(ITEMS) do
        Inventories.add(player.inventory, item[1], item[2])
    end
    if calm then
        manageHitbox()
        game_state = IN_WORLD_STATE
        return cores
    end
    Levels.setLevel(player, LEVEL, {intelligence = 2, constitution = 2, concentration = 1})
    local sx = left + SECOND + map.center.x + 1
    local battery = map:newBlock("ManaBattery", sx + 2, my)      -- The second automaton has an upkeep
    battery.mana, battery.networkOwner = STORED_MANA, player.name
    map:set(sx + 2, my, battery)
    battery:placeParts()
    for tx = controller.mx + 5, sx, 4 do         -- Joined to the controller
        local conduit = map:newBlock("ManaConduit", tx, my + 3)
        conduit.networkOwner = player.name
        map:set(tx, my + 3, conduit)
    end
    controller.ownerLevel = LEVEL
    cores[2] = controller:putIn(2, CORE)
    cores[2]:setSpot(sx, my)
    local wand = Tools.roll("Wand", LEVEL)
    if wand then
        Inventories.addStack(player.inventory, wand)
    end
    for i, each in ipairs(BOOK) do
        local entry = Spellbooks.add(player.spellbook, each[1], Spell:new(each[2][1], each[2][2]))
        if cores[i] ~= nil then
            cores[i]:teach(entry.name, entry.spell)
        end
    end
    for i, chest in ipairs(Orders.places(cores[1]).chests) do
        for j, item in ipairs(chest.customName == "Materials" and BREWS or {}) do
            Inventories.add(chest.inventory, item[1], item[2])
        end
    end
    for i, each in ipairs(ORDERS) do
        for j, make in ipairs(Orders.all()) do
            if make.output == each[1] then
                local order = Orders.new(make)
                order.keep = each[2]
                table.insert(cores[1].orders, order)
                break
            end
        end
    end
    cores[1]:turn("brew", true)
    for i, point in ipairs(POINTS) do
        local cx, cy = cores[1]:tilePos()
        cores[1]:mark(cx + point[1], cy + point[2])
    end
    map.time = NIGHT * WorldClock.dayLength()
    for i, comer in ipairs(COMERS) do
        local x = (left + comer[1]) * TILE_SIZE
        local enemy = ENTITY_REGISTRY.Zombie:new(x, map:surfaceY(left + comer[1]) - PLAYER_HEIGHT)
        Levels.setLevel(enemy, comer[2], enemy.build)
        enemy.hunts = true
        map.enemies:addEnemy(enemy)
    end
    manageHitbox()
    game_state = IN_WORLD_STATE
    return cores
end

return AutomatonTest
