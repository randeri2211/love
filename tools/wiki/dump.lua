-- Wiki export: started with --wiki the game loads its registries, writes everything the wiki shows to tools/wiki/data.js
-- and tools/wiki/img, and quits. tools/wiki/index.html is the wiki, open it in a browser
-- Nothing is decided here, only read(items, recipes and loot come from tools/lootGraph/dump), so new content and mods
-- get their pages by themselves. The text written by hand is in tools/wiki/text.js, this never touches it
-- Pictures are taken in a world made for it that is never saved, with the game's own drawing
local LootGraph = require "tools.lootGraph.dump"
local Structures = require "world_utils.structures"
local Generator = require "world_utils.generator"
local Biomes = require "world_utils.biomes"
local Background = require "world_utils.background"
local WorldClock = require "world_utils.worldClock"
local MagicCircle = require "magic.magicCircle"
local Reactions = require "magic.reactions"
local Knowledge = require "magic.knowledge"
local Levels = require "components.stats.levels"
local CombatStats = require "components.stats.combatStats"
local Spell = require "magic.spell"
local Controls = require "ui.controls"

local Dump = {}

local FOLDER = "tools/wiki/"
local SEED = 4242               -- The world the pictures are taken in
local SEARCH = 30000            -- Tiles each way from spawn a structure or biome is looked for
local GLYPH_SIZE = 96
local CREATURE_SIZE = 420       -- Pixels of the canvas a creature is drawn in, cut down to it after
local LEVELS = {1, 5, 10, 20}   -- Enemy levels the health and damage are shown for
local BIOME_VIEW = {40, 22}     -- Tiles of a biome's picture
local HIDDEN = {DebugCaster = true, Enemy = true, Enemy1 = true, Automaton = true}    -- Only for testing, or not in the game yet
Dump.HIDDEN = HIDDEN


local function title(name)
    return (name:gsub("(%l)(%u)", "%1 %2"))
end


local function savePicture(name, data)
    LootGraph.write(FOLDER .. "img/" .. name .. ".png", data:encode("png"):getString())
    return {file = "img/" .. name .. ".png", w = data:getWidth(), h = data:getHeight()}
end


local function crop(data)
    -- The part of a picture that has something in it, nil when all of it is clear
    local w, h = data:getDimensions()
    local x1, y1, x2, y2 = w, h, -1, -1
    data:mapPixel(function(x, y, r, g, b, a)
        if a > 0.02 then
            x1, y1, x2, y2 = math.min(x1, x), math.min(y1, y), math.max(x2, x), math.max(y2, y)
        end
        return r, g, b, a
    end)
    if x2 < x1 then
        return nil
    end
    local cut = love.image.newImageData(x2 - x1 + 1, y2 - y1 + 1)
    cut:paste(data, 0, 0, x1, y1, x2 - x1 + 1, y2 - y1 + 1)
    return cut
end


local function photograph(name, tx, ty, w, h)
    -- The world from tile tx, ty, w x h tiles, in full light, at half size
    -- Everything draws around the camera and the window's size, so both are swapped for ones that fit the picture
    local canvas = love.graphics.newCanvas(w * TILE_SIZE, h * TILE_SIZE)
    canvas:setFilter("linear", "linear")
    local small = love.graphics.newCanvas(w * TILE_SIZE / 2, h * TILE_SIZE / 2)
    local camX, camY = (tx + w / 2) * TILE_SIZE, (ty + h / 2) * TILE_SIZE
    local realCamera, realSize = game_cam, love.graphics.getDimensions
    game_cam = {position = function() return camX, camY end}
    love.graphics.getDimensions = function() return w * TILE_SIZE, h * TILE_SIZE end
    love.graphics.push("all")
    local ok, err = pcall(function()
        love.graphics.setCanvas({canvas, stencil = true})
        love.graphics.origin()
        love.graphics.clear(0, 0, 0, 1)
        Background.drawSky(camX, camY)
        love.graphics.translate(-tx * TILE_SIZE, -ty * TILE_SIZE)
        Background.drawWalls(camX, camY)
        love.graphics.setColor(1, 1, 1, 1)
        Structures.drawBackWalls(camX, camY)
        map:draw()
        map:drawFront()
        love.graphics.setCanvas(small)
        love.graphics.origin()
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(canvas, 0, 0, 0, 0.5, 0.5)
    end)
    love.graphics.pop()
    game_cam, love.graphics.getDimensions = realCamera, realSize
    if not ok then
        print("Wiki: no picture of " .. name .. ": " .. tostring(err))
        return nil
    end
    return savePicture(name, small:newImageData())
end


-- Creatures
local function drawCreature(enemy)
    -- One creature as it stands, cut out
    local canvas = love.graphics.newCanvas(CREATURE_SIZE, CREATURE_SIZE)
    local x, y = enemy.body:getWorldCenter()
    love.graphics.push("all")
    love.graphics.setCanvas({canvas, stencil = true})
    love.graphics.origin()
    love.graphics.clear(0, 0, 0, 0)
    love.graphics.translate(math.floor(CREATURE_SIZE / 2 - x), math.floor(CREATURE_SIZE / 2 - y))
    love.graphics.setColor(1, 1, 1, 1)
    local ok, err = pcall(enemy.draw, enemy)
    love.graphics.pop()
    if not ok then
        print("Wiki: no picture of " .. tostring(enemy.name) .. ": " .. tostring(err))
        return nil
    end
    return crop(canvas:newImageData())
end


local function enemyPage(name, class, x)
    -- x is the column it is made in, some take the color of the biome there
    local floor = Generator.surfaceRow(x, map.seed, map.settings) * TILE_SIZE
    local enemy = class:new(x * TILE_SIZE, floor - TILE_SIZE * 2)
    enemy.direction, enemy.facing = "right", "right"
    if type(enemy.side) == "number" then
        enemy.side = 1          -- The way a boss faces
    end
    local page = {name = name, title = class.displayName or title(name), boss = class.boss or false, passive = class.passive or false, xp = enemy.xpReward,
        resistances = class.resistances, element = class.contactElement, guides = class.guides, teaches = class.teaches,
        build = class.build, spawns = {}, levels = {}, summon = class.summon}
    for i, spawn in ipairs(rawget(class, "spawns") or {}) do
        table.insert(page.spawns, {biome = spawn.biome, where = spawn.where, weight = spawn.weight, group = spawn.group, time = spawn.time})
    end
    for i, level in ipairs(class.boss and {1} or LEVELS) do
        if class.build ~= nil then
            Levels.setLevel(enemy, level, class.build)
        end
        enemy.combatStats = CombatStats(enemy)
        table.insert(page.levels, {level = level, hp = enemy.hpBar.maxHP, touch = enemy.touchDamage and enemy:touchDamage() or enemy.contactDamage})
    end
    if enemy.updateAnimation ~= nil then
        enemy:updateAnimation(0, false)     -- A body of bones stands where it was posed last
    end
    local data = drawCreature(enemy)
    page.picture = data and savePicture("enemy-" .. name, data)
    if not enemy.body:isDestroyed() then
        enemy:destroy()
    end
    return page
end


-- Runes
local function drawGlyph(rune)
    local canvas = love.graphics.newCanvas(GLYPH_SIZE, GLYPH_SIZE)
    local c = GLYPH_SIZE / 2
    love.graphics.push("all")
    love.graphics.setCanvas({canvas, stencil = true})
    love.graphics.origin()
    love.graphics.clear(0, 0, 0, 0)
    love.graphics.setColor(MagicCircle.SLOT_BG_COLOR)
    love.graphics.circle("fill", c, c, c * 0.92, 64)
    love.graphics.setColor(rune.color)
    love.graphics.setLineWidth(3)
    love.graphics.circle("line", c, c, c * 0.92, 64)
    MagicCircle.drawGlyph(rune.glyph, c, c, c * 0.55, 3)
    love.graphics.pop()
    return canvas:newImageData()
end


local function numbers(params)
    -- Only the plain values of a spell's params, what the page can compare
    local list = {}
    for key, value in pairs(params) do
        if type(value) == "number" then
            list[key] = value
        end
    end
    return list
end


local function formParams(form)
    local params = {}
    for key, value in pairs(BASE_SPELL_PARAMS) do params[key] = value end
    for key, value in pairs(form:defaults()) do params[key] = value end
    params.complexity, params.manaCost = form.complexity, form.manaCost     -- See Spell:compile
    return params
end


local function runePage(name, rune, bossRunes)
    local page = {name = name, title = title(name), kind = rune.kind, complexity = rune.complexity, mana = rune.manaCost, lore = rune.lore,
        color = rune.color, element = rune.element, marks = {}, affects = rune.affectsHelp, towerLevel = rune.towerLevel or 1,
        guide = Knowledge.guideFrom(name), boss = bossRunes[name] or false, effects = {}, stats = {}}
    for i, start in ipairs(STARTING_RUNES) do
        page.start = page.start or start == name
    end
    for i, line in ipairs(rune.markHelp or {}) do
        table.insert(page.marks, type(line) == "table" and {shape = line[1], text = line[2]} or {text = line})
    end
    page.picture = savePicture("rune-" .. name, drawGlyph(rune))
    if rune.kind == "form" then
        page.params = numbers(formParams(rune))
        for i, stat in ipairs(rune.stats or {}) do
            table.insert(page.stats, {label = stat[1], param = stat[2]})
        end
    elseif rune.kind == "modifier" then
        -- What one of it changes on each form it works with, by trying it
        for formName, form in pairs(RUNE_REGISTRY) do
            if form.kind == "form" and rune:worksWith(formName) and not Spell.isBlocked(formName, name) then
                local before, after = formParams(form), formParams(form)
                local ok, err = pcall(rune.apply, rune, after, formName, nil, rune:settings(nil))
                if not ok then
                    print("Wiki: couldnt try " .. name .. " on " .. formName .. ": " .. tostring(err))
                end
                local changes = {}
                for key, value in pairs(numbers(after)) do
                    if value ~= before[key] then
                        table.insert(changes, {param = key, from = before[key], to = value})
                    end
                end
                table.sort(changes, function(a, b) return a.param < b.param end)
                table.insert(page.effects, {form = formName, changes = changes})
            end
        end
        table.sort(page.effects, function(a, b) return a.form < b.form end)
    end
    return page
end


-- Structures
local function guardList(guards)
    local list = {}
    for i, entry in ipairs(guards or {}) do
        table.insert(list, {enemy = entry[1], weight = entry[2]})
    end
    return list
end


local function structurePage(def, all)
    local page = {name = def.name, title = title(def.name), where = def.where, cell = def.cell, chance = def.chance, minLevel = def.minLevel,
        away = def.away, depth = def.depth, boss = def.boss, summon = def.summon, glyph = def.glyph, guards = {}, pictures = {}}
    -- How many guards the shape new worlds have, named ones(the castle's knights) by themselves
    local shape = def.layouts and def.layouts[1] or def
    local named, count = {}, 0
    for r, row in ipairs(shape.blueprint) do
        for c = 1, #row do
            local entry = def.legend[row:sub(c, c)]
            if type(entry) == "table" and type(entry.guard) == "string" then
                named[entry.guard] = (named[entry.guard] or 0) + 1
            elseif type(entry) == "table" and entry.guard then
                count = count + 1
            end
        end
    end
    page.guardCount, page.named = count, {}
    for enemy, n in pairs(named) do
        table.insert(page.named, {enemy = enemy, count = n})
    end
    table.sort(page.named, function(a, b) return a.enemy < b.enemy end)
    if def.guards ~= nil and def.guards[1] ~= nil then
        page.guards = {{list = guardList(def.guards)}}
    else
        for biome, guards in pairs(def.guards or {}) do
            table.insert(page.guards, {biome = biome ~= "default" and biome or nil, list = guardList(guards)})
        end
        table.sort(page.guards, function(a, b) return (a.biome or "") < (b.biome or "") end)
    end
    -- One picture of every shape, not of the ones that are another the other way around(see registerStructure)
    local shapes = def.layouts or {def}
    for i = 1, #shapes, def.mirror ~= nil and 2 or 1 do
        local best = nil
        for j, found in ipairs(all) do
            if found.def == def and found.layout == shapes[i] and (best == nil or math.abs(found.tx) < math.abs(best.tx)) then
                best = found
            end
        end
        if best ~= nil then
            table.insert(page.pictures, photograph("structure-" .. def.name .. "-" .. #page.pictures + 1, best.tx - 4, best.ty - 3, best.w + 8, best.h + 7))
        else
            print("Wiki: no " .. def.name .. " with shape " .. i .. " to photograph")
        end
    end
    return page
end


-- Biomes
local function airShare(tx, ty, w, h)
    local air = 0
    for x = tx, tx + w - 1 do
        for y = ty, ty + h - 1 do
            air = air + (Generator.tile(x, y, map.seed, map.center.y, map.settings) == nil and 1 or 0)
        end
    end
    return air / (w * h)
end


local function biomePicture(name, biome)
    local w, h = BIOME_VIEW[1], BIOME_VIEW[2]
    if biome.kind == "surface" then
        for i = 1, SEARCH / 20 do
            for side = -1, 1, 2 do
                local tx = side * i * 20
                if Biomes.surface(tx - 40, map.seed, map.settings) == biome and Biomes.surface(tx + 80, map.seed, map.settings) == biome
                    and #Structures.inArea(tx - 5, -200, tx + w + 5, 200) == 0 then
                    return photograph("biome-" .. name, tx, Generator.surfaceRow(tx + w / 2, map.seed, map.settings) - math.floor(h * 0.62), w, h)
                end
            end
        end
        return nil
    end
    -- Underground: of a few places, the one with the most open cave that isnt all cave
    local best, bestX, bestY = -1, 0, 0
    for i = 1, 40 do
        local tx = i * 47
        local ty = Generator.surfaceRow(tx, map.seed, map.settings) + math.floor(biome.fromDepth) + 25 + (i * 13) % 50
        local air = airShare(tx, ty, w, h)
        if air < 0.55 and air > best and #Structures.inArea(tx - 5, ty - 5, tx + w + 5, ty + h + 5) == 0 then
            best, bestX, bestY = air, tx, ty
        end
    end
    return photograph("biome-" .. name, bestX, bestY, w, h)
end


local function biomePage(name, biome)
    local page = {name = name, kind = biome.kind, fromDepth = biome.fromDepth, blocks = biome.blocks, flora = biome.flora
        and {tree = biome.flora.tree, plant = biome.flora.plant}, pools = biome.pools and {biome.pools.top, biome.pools.deep}, ores = {}, spawns = {}}
    for i, ore in ipairs(biome.ores or {}) do
        table.insert(page.ores, {block = ore.block, minDepth = ore.minDepth, threshold = ore.threshold})
    end
    for i, spawn in ipairs(biome.spawns or {}) do
        table.insert(page.spawns, {enemy = spawn.entity, where = spawn.where, weight = spawn.weight, group = spawn.group, time = spawn.time})
    end
    page.picture = biomePicture(name, biome)
    return page
end


function Dump.data()
    local data = LootGraph.data()
    -- What the graph doesnt need: how long a process takes, stack sizes, which wand part an item is, blocks' health
    for i, process in ipairs(PROCESS_REGISTRY) do
        data.processes[i].time = process.time
    end
    for name in pairs(data.items) do
        local item = ITEM_REGISTRY[name]
        data.items[name].stack = require("items.items").maxStack(name)
        data.items[name].lore = item.lore
        data.items[name].places = item.block
        data.items[name].part = item.part and item.part.kind
    end
    for i, entry in ipairs(data.blocks) do
        local class = BLOCK_REGISTRY[entry.name]
        local ok, block = LootGraph.withStandInMap(class.new, class, 0, 0, TILE_SIZE, TILE_SIZE)
        entry.hp = ok and block.hpBar and block.hpBar.maxHP or nil
        entry.gives = class.part and class.part.gives or nil      -- Taken from it by hand(fireflies)
    end

    -- A world of its own, by day, for the pictures and for making enemies
    initVars()
    map.seed = SEED
    map.time = 0.5 * WorldClock.dayLength()
    local all = Structures.inArea(-SEARCH, -3000, SEARCH, 3000)

    data.creatures, data.runes, data.places, data.biomes, data.reactions = {}, {}, {}, {}, {}
    local plains = 0
    while Biomes.surface(plains, map.seed, map.settings).name ~= "Plains" do
        plains = plains + 10
    end
    for name, class in pairs(ENTITY_REGISTRY) do
        if not HIDDEN[name] then
            love.math.setRandomSeed(SEED)       -- The same gear every time, so a picture only changes when the game does
            data.creatures[name] = enemyPage(name, class, plains)
        end
    end
    local bossRunes = Structures.bossRunes()
    for name, rune in pairs(RUNE_REGISTRY) do
        data.runes[name] = runePage(name, rune, bossRunes)
    end
    for i, def in ipairs(STRUCTURE_REGISTRY) do
        data.places[def.name] = structurePage(def, all)
    end
    for name, biome in pairs(BIOME_REGISTRY) do
        data.biomes[name] = biomePage(name, biome)
    end
    for i, reaction in ipairs(Reactions.LIST) do
        table.insert(data.reactions, {name = reaction.name, elements = reaction.elements, text = reaction.text, color = reaction.color})
    end
    data.controls = Controls.sections()
    -- Numbers the page itself uses, then the ones the hand written text names(see Dump.number)
    data.numbers = {DAY_MINUTES = DAY_LENGTH / 60, TILE_SIZE = TILE_SIZE}
    for name in pairs(Dump.numbersIn(love.filesystem.read(FOLDER .. "text.js") or "")) do
        data.numbers[name] = data.numbers[name] or Dump.number(name)
        if data.numbers[name] == nil then
            print("text.js: no number " .. name)
        end
    end
    data.version = os.date("%Y-%m-%d")
    return data
end


local function classValue(class, name)
    -- A value of a creature's class: a field of it, or a local of its file that one of its functions uses
    -- Its own file first, then the class it is made from
    while type(class) == "table" do
        if rawget(class, name) ~= nil then
            return rawget(class, name)
        end
        for _, method in pairs(class) do
            if type(method) == "function" then
                local i = 1
                local found, value = debug.getupvalue(method, i)
                while found ~= nil do
                    if found == name then
                        return value
                    end
                    i = i + 1
                    found, value = debug.getupvalue(method, i)
                end
            end
        end
        local parent = getmetatable(class)
        class = parent and parent.__index
    end
    return nil
end


function Dump.number(name)
    -- The number text.js calls name: BASE_HP is a constant, SKELETON_RANGE.1 the first of a constant's list, and
    -- Unicorn.STUN_TIME a value of a creature's class(see classValue). nil when there is none
    local value = nil
    for part in name:gmatch("[^.]+") do
        if value == nil then
            value = ENTITY_REGISTRY[part] or rawget(_G, part)
        elseif ENTITY_REGISTRY[value.name] == value or getmetatable(value) ~= nil then
            value = classValue(value, part)
        else
            value = value[tonumber(part) or part]
        end
        if value == nil then
            return nil
        elseif type(value) ~= "table" then
            break
        end
    end
    return type(value) == "number" and value or nil
end


function Dump.numbersIn(text)
    -- The names of the numbers a text uses, {{BASE_HP}} or with a unit {{tiles BAT_SPEED}}, its header aside
    local names = {}
    for inside in text:gsub("^.-window%.WIKI_TEXT", ""):gmatch("{{(.-)}}") do
        names[inside:match("[%w_.]+$") or inside] = true
    end
    return names
end


function Dump.run()
    local text = LootGraph.json(Dump.data())
    LootGraph.write(FOLDER .. "data.js", "// Made by the game with --wiki(see tools/wiki/dump.lua), dont edit by hand\nwindow.WIKI_DATA = " .. text .. ";\n")
    print("Wiki: done, open " .. FOLDER .. "index.html")
end

return Dump
