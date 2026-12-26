-- Loot graph export: started with --loot-graph the game loads its registries, writes everything that makes or gives an
-- item to tools/lootGraph/data.js and quits. tools/lootGraph/index.html draws it as a graph sorted by progression
-- Nothing is decided here, only read: recipes, processes, block drops and hardness, wand core dig caps, enemy loot and
-- structure chests. The page works out the order(see tierOf in index.html)
local Dump = {}
local Boss = require "entities.boss"

local OUT_FILE = "tools/lootGraph/data.js"
local ICON_SIZE = 32        -- Pixels each icon is drawn at, the page shows them pixelated


local function encode(value, out)
    -- A small JSON writer: tables with only 1..n keys are arrays, the rest objects(sorted keys, so diffs stay small)
    local t = type(value)
    if t == "nil" then
        table.insert(out, "null")
    elseif t == "boolean" then
        table.insert(out, tostring(value))
    elseif t == "number" then
        table.insert(out, (value == math.huge or value ~= value) and "null" or string.format("%.14g", value))
    elseif t == "string" then
        table.insert(out, '"' .. value:gsub('[%c"\\]', function(c)
            return string.format("\\u%04x", c:byte())
        end) .. '"')
    elseif t == "table" then
        if #value > 0 or next(value) == nil then
            table.insert(out, "[")
            for i, v in ipairs(value) do
                if i > 1 then table.insert(out, ",") end
                encode(v, out)
            end
            table.insert(out, "]")
        else
            local keys = {}
            for k in pairs(value) do
                table.insert(keys, tostring(k))
            end
            table.sort(keys)
            table.insert(out, "{")
            for i, k in ipairs(keys) do
                if i > 1 then table.insert(out, ",") end
                encode(k, out)
                table.insert(out, ":")
                encode(value[k], out)
            end
            table.insert(out, "}")
        end
    end
    return out
end


local function lootList(entries)
    -- Enemy loot as {item, min, max, chance}
    local list = {}
    for i, e in ipairs(entries or {}) do
        table.insert(list, {item = e.item, min = e.min or 1, max = e.max or e.min or 1, chance = e.chance or 1})
    end
    return list
end


local function structureLoot(loot)
    -- Structure loot(see world_utils/structures: loot) flattened to {item, min, max, chance, levels = {min, max}},
    -- biomes = the names a pool is kept to
    -- A pool entry's chance is about how often a chest has it: the pool's chance times its share of the picks
    local list = {}
    if loot == nil or loot[1] == nil then
        return list
    end
    local bands = loot[1].levels == nil and {{levels = {1}, always = loot}} or loot
    for i, band in ipairs(bands) do
        local levels = {band.levels[1], band.levels[2]}
        for j, e in ipairs(band.always or {}) do
            table.insert(list, {item = e[1], min = e[2], max = e[3], chance = e[4] or 1, levels = levels})
        end
        for j, pool in ipairs(band.pools or {}) do
            local total, biomes = 0, nil
            for name in pairs(pool.biomes or {}) do
                biomes = biomes or {}
                table.insert(biomes, name)
            end
            if biomes ~= nil then
                table.sort(biomes)
            end
            for k, e in ipairs(pool) do
                total = total + (e[4] or 1)
            end
            for k, e in ipairs(pool) do
                local share = math.min(1, (pool.picks or 1) * (e[4] or 1) / total)
                table.insert(list, {item = e[1], min = e[2], max = e[3], chance = (pool.chance or 1) * share,
                    levels = levels, pool = j, biomes = biomes})
            end
        end
    end
    return list
end


local function withStandInMap(f, ...)
    -- Blocks find their map coordinates when they are made, no world is loaded here so a stand-in map gives them a center
    local realMap = map
    map = realMap or {center = {x = 0, y = 0}}
    local result = {pcall(f, ...)}
    map = realMap
    return unpack(result)
end


local function iconOf(name, canvas)
    -- The item's icon as the game draws it(Items.drawIcon), as a PNG data URL, nil when it cant be drawn here
    local Items = require "items.items"
    love.graphics.push("all")
    love.graphics.setCanvas(canvas)
    love.graphics.clear(0, 0, 0, 0)
    love.graphics.origin()
    love.graphics.setColor(1, 1, 1, 1)
    local ok, err = withStandInMap(Items.drawIcon, name, 0, 0, ICON_SIZE)
    love.graphics.pop()
    if not ok then
        print("Loot graph: no icon for " .. name .. ": " .. tostring(err))
        return nil
    end
    local png = canvas:newImageData():encode("png")
    return "data:image/png;base64," .. love.data.encode("string", "base64", png)
end


local function tooltipOf(name)
    -- What the item's tooltip says in the game(ItemTooltip.lines: bonuses, armor and its set, effects), as
    -- {text, good}(good true green, false red, nil plain), nil when it says nothing or cant be made here
    local ItemTooltip = require "ui.itemTooltip"
    local ok, lines = withStandInMap(ItemTooltip.lines, {item = name, count = 1})
    if not ok then
        print("Loot graph: no tooltip for " .. name .. ": " .. tostring(lines))
        return nil
    end
    local list = {}
    for i, line in ipairs(lines or {}) do
        -- The set line counts the pieces the player wears("Bone set (0/4)"), no player here
        table.insert(list, {text = (line.text:gsub("^(.- set) %(%d+/%d+%)$", "%1")), good = line.good})
    end
    return #list > 0 and list or nil
end


local function hardnessOf(class)
    -- A block's hardness is set when one is made, so a throwaway one is made to read it
    local ok, block = withStandInMap(class.new, class, 0, 0, TILE_SIZE, TILE_SIZE)
    if ok and type(block) == "table" then
        return block.damageThreshold
    end
    print("Loot graph: no hardness for a block: " .. tostring(block))
    return nil
end


function Dump.data()
    local Items = require "items.items"
    local data = {tiers = CRAFT_TIERS, bareHandsDigCap = BARE_HANDS_DIG_CAP, items = {}, groups = {}, recipes = {},
        processes = {}, blocks = {}, enemies = {}, structures = {}}

    local canvas = love.graphics.newCanvas(ICON_SIZE, ICON_SIZE)
    canvas:setFilter("nearest", "nearest")
    for name, item in pairs(ITEM_REGISTRY) do
        if not (item.potion and item.potion.rank > 1) then      -- The stronger ones are the same with more runes
            local kind = (item.part and "part") or (item.armor and "armor") or (item.trinket and "trinket") or (item.meal and "meal")
                or (item.potion and "potion")
                or (BLOCK_REGISTRY[item.block] and BLOCK_REGISTRY[item.block].isCrop and "seeds")
                or (item.offHand and item.offHand:lower()) or (item.ink and "ink") or (item.block and "block") or "item"
            data.items[name] = {name = name, display = Items.displayName(name), kind = kind,
                digCap = item.part and item.part.digCap, group = item.group, icon = iconOf(name, canvas),
                tooltip = tooltipOf(name)}
            if item.group ~= nil then
                data.groups[item.group] = data.groups[item.group] or {}
                table.insert(data.groups[item.group], name)
            end
        end
    end
    for _, list in pairs(data.groups) do
        table.sort(list)
    end

    for i, r in ipairs(RECIPE_REGISTRY) do
        local inputs = {}
        for j, input in ipairs(r.inputs) do
            table.insert(inputs, {item = input.item, group = input.group, count = input.count})
        end
        table.insert(data.recipes, {output = r.output, count = r.count, inputs = inputs, station = r.station,
            tier = r.tier or 1, category = r.category})
    end

    -- Brewing(see items/potions) reads like crafting at the cauldron, each potion's tooltip says what the spell needs
    local Potions = require "items.potions"
    for name, item in pairs(ITEM_REGISTRY) do
        local kind = item.potion and Potions.KINDS[item.potion.kind]
        if kind ~= nil and item.potion.rank <= 1 then
            table.insert(data.recipes, {output = name, count = BREW_BOTTLES, inputs = kind.inputs, station = "Cauldron", tier = 1,
                category = "Potions"})
        end
    end

    -- What farming gives(see blocks/cropBlock): seeds from wild plants, food from the seeds. {item, from = the seeds or nil, text}
    data.grown = {}
    for name, crop in pairs(CROP_REGISTRY) do
        for plant, chance in pairs(crop.wild or {}) do
            table.insert(data.grown, {item = crop.seeds, plant = plant, chance = chance})
        end
        table.insert(data.grown, {item = crop.gives, from = crop.seeds, minutes = crop.time / 60, min = crop.count[1], max = crop.count[2]})
        for element, item in pairs(crop.changes or {}) do
            table.insert(data.grown, {item = item, from = crop.seeds, element = element, minutes = crop.time / 60, min = crop.count[1], max = crop.count[2]})
        end
    end
    table.sort(data.grown, function(a, b) return a.item .. (a.plant or "") < b.item .. (b.plant or "") end)

    for i, p in ipairs(PROCESS_REGISTRY) do
        table.insert(data.processes, {station = p.station, input = p.input.item, inputCount = p.input.count,
            output = p.output.item, outputCount = p.output.count, needsMana = p.needsMana or false})
    end

    -- Every block: what breaking it drops and how hard it is(a spell digs it when its dig cap is above that)
    for name, class in pairs(BLOCK_REGISTRY) do
        if not rawget(class, "abstract") then
            local drop = class.drop
            if drop == nil then
                drop = ITEM_REGISTRY[name] and name or false
            end
            table.insert(data.blocks, {name = name, drop = drop or nil, hardness = hardnessOf(class)})
        end
    end
    table.sort(data.blocks, function(a, b) return a.name < b.name end)

    for name, class in pairs(ENTITY_REGISTRY) do
        if type(class) == "table" and (class.loot ~= nil or class.lootChoice ~= nil) then
            local loot = lootList(class.loot)
            if #loot > 0 or class.lootChoice ~= nil then
                -- A boss gives one part of its set, every kind as likely(see Boss:rollLoot)
                local choice, kinds = nil, Boss.lootKinds(class.lootChoice)
                for i, kind in ipairs(kinds) do
                    for j, item in ipairs(kind.items) do
                        choice = choice or {}
                        table.insert(choice, {item = item, chance = 1 / #kinds / #kind.items})
                    end
                end
                table.insert(data.enemies, {name = name, loot = loot, choice = choice, boss = class.boss or false, summon = class.summon})
            end
        end
    end
    table.sort(data.enemies, function(a, b) return a.name < b.name end)

    for i, def in ipairs(STRUCTURE_REGISTRY) do
        table.insert(data.structures, {name = def.name, title = def.title, where = def.where,
            loot = structureLoot(def.loot), boss = def.boss, summon = def.summon})
    end

    return data
end


function Dump.write(name, text)
    -- Writes a file of the project(name from its folder), the wiki's too(see tools/wiki/dump)
    local path = love.filesystem.getSource() .. "/" .. name
    local file = io.open(path, "wb")
    if file == nil then
        -- io cant open every path(non ASCII folders on Windows), the save folder always works
        local other = name:gsub("/", "-")
        love.filesystem.write(other, text)
        print("Couldnt write " .. name .. ", wrote " .. love.filesystem.getSaveDirectory() .. "/" .. other .. " instead")
    else
        file:write(text)
        file:close()
    end
end


function Dump.json(value)
    return table.concat(encode(value, {}))
end


Dump.withStandInMap = withStandInMap


function Dump.run()
    Dump.write(OUT_FILE, "// Made by the game with --loot-graph(see tools/lootGraph/dump.lua), dont edit by hand\nwindow.LOOT_DATA = "
        .. Dump.json(Dump.data()) .. ";\n")
    print("Loot graph: done")
end

return Dump
