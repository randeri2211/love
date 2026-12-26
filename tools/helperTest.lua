local Players = require "entities.players"
local Inventories = require "items.inventories"
local Levels = require "components.stats.levels"
local Spellbooks = require "magic.spellbooks"
local Spell = require "magic.spell"
local Tools = require "items.tools"
local Orders = require "items.orders"
local WorldClock = require "world_utils.worldClock"

-- Trying the bound helper(see entities/helper) without playing up to it: --helper starts a new world with a small base,
-- a Binding Stone whose helper guards it and makes things from the chest upstairs, blocks and gear in the bag, and night so enemies come
-- The world has no name, so it is never saved
local HelperTest = {}
local NIGHT = 0.86          -- The time of day it starts at(see WorldClock.phase)

-- # stone bricks, - platform, L lift, B binding stone, t torch, C and O chests, W and F stations, d dirt with w, m and p crops on it, everything else is cleared. The last row is the ground
HelperTest.BASE = {
    "##############################",
    "#............................#",
    "#............................#",
    "#....t.........t........t....#",
    "#######---######..######.#####",
    "#........#...................#",
    "#..t.....#...t...........t...#",
    "#C............O.......W......#",
    "####..##########---#####.#####",
    "#............................#",
    "#.....t............t........t#",
    "#............................#",
    "....###.........##............",
    "...#####wwwBmmm####pppF.......",
    "########ddd#ddd####ddd##L#####",
}
local LEGEND = {["#"] = "StoneBricks", ["-"] = "Platform", L = "Lift", B = "IronBindingStone", t = "Torch",
    C = "WoodenChest", O = "WoodenChest", W = "WoodworkingStation", F = "Forge",
    d = "Dirt", w = "WheatCrop", m = "ManarootCrop", p = "PepperCrop"}
local ITEMS = {{"Platform", 50}, {"Lift", 10}, {"StoneBricks", 100}, {"CopperBindingStone", 1}, {"IronBindingStone", 1}, {"ArcaniteBindingStone", 1}, {"Torch", 20},
    {"IronHelmet", 1}, {"IronChestplate", 1}, {"IronLeggings", 1}, {"IronBoots", 1}, {"ManaBattery", 2}, {"ManaConduit", 10},
    {"WheatSeeds", 10}, {"ManarootSeeds", 10}, {"PepperSeeds", 10}, {"Acorn", 5}, {"PineCone", 5}, {"WillowCutting", 5}, {"CookingPot", 1}, {"Cauldron", 1}, {"RottenFlesh", 15}, {"Wheat", 9}, {"SlimeGel", 15}, {"Cactus", 6}, {"Manaroot", 8}, {"Bread", 2}, {"ManaStew", 2}, {"SpicyStew", 2}}
local STORED = {{"IronOre", 40}, {"CopperOre", 40}, {"OakWood", 150}, {"Stone", 100}, {"ArcaneDust", 20}}   -- In the first chest
local LEVEL = 10            -- The player's, and half of it the helper's
local POINTS = {{-6, -2}, {12, 0}, {8, -6}}     -- What its helper walks between when it has nothing to do, tiles from the stone
local ORDERS = {{"IronBar", 20}, {"WoodenChest", 3}}      -- What its helper is told to make, and how many to keep
local COMERS = {{-14, 3}, {-18, 3}, {44, 3}}        -- Zombies that are on their way at the start: tile from the left wall, level
local STORED_MANA = 3000    -- In the battery next to the second stone
local SECOND = 26           -- The second stone: tile from the left wall, on the ground floor
local SAPLING = {-3, "OakSapling"}    -- Outside: tile from the left wall, about to be a tree
-- The player's spells. A helper knows one: the first stone's guards with the first, the second stone's farms with the second
local BOOK = {
    {"Damage laser", {"Laser", {"Damage", "Damage"}}},
    {"Tend the field", {"Area", {"Harvest", "Grow"}}},
    {"Harvest bullet", {"Bullet", {"Harvest"}}},
    {"Grow laser", {"Laser", {"Grow"}}},
    {"Damage bullet", {"Bullet", {"Damage", "Damage"}}},
    {"Fire bullet", {"Bullet", {"Fire", "Damage"}}},
    {"Damage blast", {"Area", {"Damage", "Size"}}},
}


function HelperTest.build(rows, left, top, owner)
    -- Makes a drawn base in the world, its top left tile at left, top. Returns its binding stones
    local stones = {}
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
                    block.boundTo = owner or false
                    table.insert(stones, block)
                end
            end
        end
    end
    return stones
end


function HelperTest.start(calm)
    -- calm leaves the helper without a job and the enemies out(for the tests)
    initVars()
    currentWorld = nil
    local player = Players.localPlayer
    local rows = HelperTest.BASE
    local left = 6
    local top = math.floor(map:surfaceY(left + 15) / TILE_SIZE) - (#rows - 1)
    for x = left - 3, left + #rows[1] + 2 do        -- Open sky over it, whole ground under it
        for y = top - 6, top + #rows + 2 do
            local mx, my = x + map.center.x + 1, map.center.y + 1 - y
            map:set(mx, my, y >= top + #rows - 1 and map:newBlock("Dirt", mx, my) or nil)
        end
    end
    local stones = HelperTest.build(rows, left, top, player.name)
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
        return stones
    end
    local sx = left + SECOND + map.center.x + 1
    local second = map:newBlock("IronBindingStone", sx, my)
    second.boundTo = player.name or false
    map:set(sx, my, second)
    stones[1].free = true
    local battery = map:newBlock("ManaBattery", sx + 2, my)      -- The second helper has an upkeep
    battery.mana = STORED_MANA
    map:set(sx + 2, my, battery)
    battery:placeParts()
    table.insert(stones, second)
    Levels.setLevel(player, LEVEL, {intelligence = 2, constitution = 2, concentration = 1})
    local wand = Tools.roll("Wand", LEVEL)
    if wand then
        Inventories.addStack(player.inventory, wand)
    end
    for i, each in ipairs(BOOK) do
        local entry = Spellbooks.add(player.spellbook, each[1], Spell:new(each[2][1], each[2][2]))
        if stones[i] ~= nil then
            stones[i]:teach(entry.name, entry.spell)
        end
    end
    for i, each in ipairs(ORDERS) do
        for j, make in ipairs(Orders.all()) do
            if make.output == each[1] then
                local order = Orders.new(make)
                order.keep = each[2]
                table.insert(stones[1].orders, order)
                break
            end
        end
    end
    for i, point in ipairs(POINTS) do
        local cx, cy = stones[1]:tilePos()
        stones[1]:mark(cx + point[1], cy + point[2])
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
    return stones
end

return HelperTest
